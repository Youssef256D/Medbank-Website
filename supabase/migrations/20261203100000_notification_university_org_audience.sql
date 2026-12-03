-- Announcements for one university or one organization.
--
-- The audience of an announcement is carried by `external_id`, never a
-- column (see lib/features/notifications/models/notification_audience.dart):
--
--   university:<university id>::<unique suffix>   → that university's students
--   organization:<organization id>::<unique suffix> → that organization's students
--
-- Unlike the `yearN::` audience, which each client filters for itself, these
-- are decided here, in the read policy. A build or a website version that
-- has never heard of the prefix would otherwise show a university's notice
-- to every student, and an organization is often one lecturer's students.
--
-- Push goes to approved students only, as for a year audience; the read
-- policy lets any account of that university, or any member of that
-- organization (a lecturer included), read it.

create or replace function private.notification_audience_allows(
  p_external_id text,
  p_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select case
    when p_external_id ~* '^university:[0-9a-f-]{36}::' then exists (
      select 1
      from public.profiles p
      where p.id = p_user_id
        and p.university_id::text = lower(substring(p_external_id from 12 for 36))
    )
    when p_external_id ~* '^organization:[0-9a-f-]{36}::' then exists (
      select 1
      from public.organization_members m
      where m.user_id = p_user_id
        and m.organization_id::text = lower(substring(p_external_id from 14 for 36))
    )
    else true
  end;
$$;

revoke all on function private.notification_audience_allows(text, uuid)
  from public, anon;
grant execute on function private.notification_audience_allows(text, uuid)
  to authenticated;

drop policy if exists notifications_select on public.notifications;
create policy notifications_select
  on public.notifications
  for select
  to authenticated
  using (
    (select private.is_admin_user())
    or (
      is_active = true
      and (
        recipient_user_id is null
        or recipient_user_id = (select auth.uid())
      )
      and exists (
        select 1
        from public.profiles as notification_profile
        where notification_profile.id = (select auth.uid())
          and notification_profile.created_at <= notifications.created_at
      )
      and (
        external_id !~* '^(university|organization):'
        or private.notification_audience_allows(external_id, (select auth.uid()))
      )
    )
  );

comment on policy notifications_select on public.notifications is
  'Admins read all. Others read active notifications created after their profile, addressed to everyone or to them, and only their own university''s or organization''s targeted ones.';

-- The push dispatcher: the same audiences, approved students only.

create or replace function public.pending_push_targets(p_limit integer default 500)
returns table(notification_id uuid, title text, message text, target_route text, target_mcq_subject text, target_mcq_topic text, target_video_course_id uuid, push_token_id uuid, token text, platform text)
language sql
security definer
set search_path to ''
as $function$
  with config as (
    select enabled, max_age from private.push_dispatch_config where id
  ),
  recent as (
    select n.*
    from public.notifications n, config c
    where c.enabled
      and n.is_active
      and n.push_enabled
      and n.created_at > now() - c.max_age
  ),
  audience as (
    select r.id as notification_id, p.id as user_id
    from recent r
    join public.profiles p on
      case
        when r.recipient_user_id is not null then p.id = r.recipient_user_id
        when r.external_id ~* '^year[1-5]::' then
          p.role::text = 'student'
          and p.approved
          and p.academic_year = substring(r.external_id from 5 for 1)::smallint
        when r.external_id ~* '^(university|organization):' then
          p.role::text = 'student'
          and p.approved
          and p.created_at <= r.created_at
          and private.notification_audience_allows(r.external_id, p.id)
        else p.created_at <= r.created_at
      end
  )
  select
    r.id,
    r.title,
    r.message,
    r.target_route,
    r.target_mcq_subject,
    r.target_mcq_topic,
    r.target_video_course_id,
    t.id,
    t.token,
    t.platform
  from recent r
  join audience a on a.notification_id = r.id
  join public.push_device_tokens t on t.user_id = a.user_id
  where t.updated_at > now() - interval '120 days'
    and not exists (
      select 1
      from public.push_notification_deliveries d
      where d.notification_id = r.id
        and d.push_token_id = t.id
        and d.status = 'sent'
    )
  order by r.created_at, t.id
  limit greatest(p_limit, 0);
$function$;

create or replace function public.claim_pending_push_targets(
  p_limit integer default 500,
  p_notification_id uuid default null
)
returns table(notification_id uuid, title text, message text, target_route text, target_mcq_subject text, target_mcq_topic text, target_video_course_id uuid, push_token_id uuid, token text, platform text)
language sql
security definer
set search_path to ''
as $function$
  with config as (
    select enabled, max_age from private.push_dispatch_config where id
  ),
  recent as (
    select n.*
    from public.notifications n, config c
    where c.enabled
      and n.is_active
      and n.push_enabled
      and (p_notification_id is not null or n.created_at > now() - c.max_age)
      and (p_notification_id is null or n.id = p_notification_id)
  ),
  audience as (
    select r.id as notification_id, p.id as user_id
    from recent r
    join public.profiles p on
      case
        when r.recipient_user_id is not null then p.id = r.recipient_user_id
        when r.external_id ~* '^year[1-5]::' then
          p.role::text = 'student'
          and p.approved
          and p.academic_year = substring(r.external_id from 5 for 1)::smallint
        when r.external_id ~* '^(university|organization):' then
          p.role::text = 'student'
          and p.approved
          and p.created_at <= r.created_at
          and private.notification_audience_allows(r.external_id, p.id)
        else p.created_at <= r.created_at
      end
  ),
  candidates as materialized (
    select
      r.id as notification_id,
      r.title,
      r.message,
      r.target_route,
      r.target_mcq_subject,
      r.target_mcq_topic,
      r.target_video_course_id,
      t.id as push_token_id,
      t.token,
      t.platform
    from recent r
    join audience a on a.notification_id = r.id
    join public.push_device_tokens t on t.user_id = a.user_id
    where t.updated_at > now() - interval '120 days'
      -- Skip pairs that are already owned before the limit is applied.
      -- Filtering only in the ON CONFLICT below lets already-sent pairs fill
      -- every batch, so once the window holds more than p_limit of them the
      -- remaining devices, and every later notification, are never reached.
      and not exists (
        select 1
        from public.push_notification_deliveries d
        where d.notification_id = r.id
          and d.push_token_id = t.id
          and (
            d.status = 'sent'
            or (
              d.status = 'processing'
              and d.last_attempt_at >= now() - interval '5 minutes'
            )
          )
      )
    order by r.created_at, t.id
    limit greatest(p_limit, 0)
  ),
  claimed as (
    insert into public.push_notification_deliveries (
      notification_id,
      push_token_id,
      status,
      provider_message_id,
      last_error,
      last_attempt_at
    )
    select
      c.notification_id,
      c.push_token_id,
      'processing',
      null,
      null,
      now()
    from candidates c
    on conflict (notification_id, push_token_id) do update
    set
      status = 'processing',
      provider_message_id = null,
      last_error = null,
      last_attempt_at = excluded.last_attempt_at
    where public.push_notification_deliveries.status = 'failed'
       or (
         public.push_notification_deliveries.status = 'processing'
         and public.push_notification_deliveries.last_attempt_at
           < now() - interval '5 minutes'
       )
    returning notification_id, push_token_id
  )
  select
    c.notification_id,
    c.title,
    c.message,
    c.target_route,
    c.target_mcq_subject,
    c.target_mcq_topic,
    c.target_video_course_id,
    c.push_token_id,
    c.token,
    c.platform
  from candidates c
  join claimed d using (notification_id, push_token_id)
  order by c.notification_id, c.push_token_id;
$function$;
