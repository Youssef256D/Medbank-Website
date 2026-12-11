-- Lecturers copy their course's coupons inside Creator Studio (owner request
-- 2026-12-07).
--
-- A coupon is stored only as a hash, so a code exists in plain text only in
-- the admin's "codes generated" dialog. From there the admin can now send the
-- batch to the course's lecturer: the codes are checked against their hashes
-- and kept in `course_coupon_shares`, readable only by that lecturer (through
-- `creator_list_course_coupons`) and admins. Coupons generated before this,
-- or never sent, stay hash-only and never show in the app.
--
-- The lecturer is told once per batch, from a trigger (depth 2, so the
-- notifications guard lets it through whichever admin area the admin has):
--
--   course-coupons::<course id>::<epoch seconds>   → Creator Studio → Coupons
--
-- SQL scenarios: supabase/tests/course_orders/run.sh (creator_coupons.sql).

create table if not exists public.course_coupon_shares (
  coupon_id uuid primary key
    references public.platform_course_coupons (id) on delete cascade,
  course_id uuid not null
    references public.platform_courses (id) on delete cascade,
  code text not null,
  shared_at timestamptz not null default now(),
  shared_by uuid references auth.users (id) on delete set null
);
create index if not exists course_coupon_shares_course_idx
  on public.course_coupon_shares (course_id, shared_at desc);

-- No direct access: the functions below read and write it.
alter table public.course_coupon_shares enable row level security;
revoke all on public.course_coupon_shares from anon, authenticated;

-- The admin sends a just-generated batch to the course's lecturer.
-- p_coupons: [{"id": <coupon id>, "code": <plain code>}, ...]. A code that
-- does not match its coupon's hash, or a coupon of another course, is skipped.
create or replace function public.admin_share_coupons_with_creator(
  p_course_id uuid,
  p_coupons jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  owner uuid;
  shared integer := 0;
begin
  if actor is null or not (select private.is_admin_user()) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  select c.owner_id into owner from public.platform_courses c where c.id = p_course_id;
  if not found then
    raise exception 'COURSE_UNAVAILABLE' using errcode = '22023';
  end if;
  if owner is null then
    raise exception 'NO_LECTURER' using errcode = '22023';
  end if;
  if p_coupons is null or jsonb_typeof(p_coupons) <> 'array'
     or jsonb_array_length(p_coupons) = 0 or jsonb_array_length(p_coupons) > 500 then
    raise exception 'INVALID_QUANTITY' using errcode = '22023';
  end if;

  insert into public.course_coupon_shares (coupon_id, course_id, code, shared_by)
  select c.id, c.course_id, btrim(e ->> 'code'), actor
  from jsonb_array_elements(p_coupons) e
  join public.platform_course_coupons c
    on c.id = (e ->> 'id')::uuid
   and c.course_id = p_course_id
   and c.code_hash = extensions.digest(
         private.normalize_platform_coupon_code(e ->> 'code'), 'sha256')
  on conflict (coupon_id) do nothing;
  get diagnostics shared = row_count;

  return jsonb_build_object('ok', true, 'shared', shared);
end;
$$;
revoke all on function public.admin_share_coupons_with_creator(uuid, jsonb) from public, anon;
grant execute on function public.admin_share_coupons_with_creator(uuid, jsonb) to authenticated;

-- One notification per course per batch.
create or replace function private.notify_owner_on_coupon_share()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  batch record;
begin
  for batch in
    select a.course_id, count(*) as n, max(a.shared_by::text)::uuid as actor,
           c.owner_id, c.course_name
    from added a
    join public.platform_courses c on c.id = a.course_id
    where c.owner_id is not null
    group by a.course_id, c.owner_id, c.course_name
  loop
    begin
      insert into public.notifications (
        external_id, recipient_user_id, title, message, created_by, created_by_name
      ) values (
        'course-coupons::' || batch.course_id::text || '::'
          || floor(extract(epoch from clock_timestamp()))::bigint::text,
        batch.owner_id,
        'New coupons: ' || coalesce(batch.course_name, 'your course'),
        case when batch.n = 1 then '1 new coupon is'
             else batch.n::text || ' new coupons are' end
          || ' ready. Tap to copy them and send them to your students.',
        batch.actor,
        'MedBank'
      )
      on conflict (external_id) do nothing;
    exception when others then
      raise warning 'coupon share alert failed: %', sqlerrm;
    end;
  end loop;
  return null;
end;
$$;
revoke all on function private.notify_owner_on_coupon_share() from public;

drop trigger if exists course_coupon_shares_notify_owner on public.course_coupon_shares;
create trigger course_coupon_shares_notify_owner
  after insert on public.course_coupon_shares
  referencing new table as added
  for each statement execute function private.notify_owner_on_coupon_share();

-- The lecturer's coupons, every course of theirs in one read: the code,
-- what it unlocks, and whether it was used, stopped or expired. Never who
-- used it.
create or replace function public.creator_list_course_coupons()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', c.id,
      'course_id', c.course_id,
      'course_name', pc.course_name,
      'code', s.code,
      'coupon_type', c.coupon_type,
      'chapters', coalesce((
        select jsonb_agg(m.title order by m.position, m.title)
        from public.platform_course_coupon_modules cm
        join public.platform_course_modules m on m.id = cm.module_id
        where cm.coupon_id = c.id), '[]'::jsonb),
      'is_enabled', c.is_enabled,
      'expires_at', c.expires_at,
      'redeemed_at', c.redeemed_at,
      'shared_at', s.shared_at
    ) order by s.shared_at desc, s.code), '[]'::jsonb)
  from public.course_coupon_shares s
  join public.platform_course_coupons c on c.id = s.coupon_id
  join public.platform_courses pc on pc.id = s.course_id
  where pc.owner_id = (select auth.uid());
$$;
revoke all on function public.creator_list_course_coupons() from public, anon;
grant execute on function public.creator_list_course_coupons() to authenticated;
