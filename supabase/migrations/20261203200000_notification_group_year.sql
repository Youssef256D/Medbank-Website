-- A university or organization announcement can be narrowed to one year.
--
-- The audience still rides on `external_id`
-- (lib/features/notifications/models/notification_audience.dart):
--
--   university:<university id>::<suffix>          → that university
--   university:<university id>:year3::<suffix>    → its year-3 accounts
--   organization:<organization id>:year3::<suffix> → its year-3 members
--
-- Only this function changes. The read policy and both push dispatchers
-- already send every `university:` / `organization:` row through it
-- (20261203100000_notification_university_org_audience), so the year is
-- decided on the server for older builds and the website too.
--
-- A row that starts with one of the two prefixes but does not parse now
-- reaches nobody (it used to reach everyone): none existed when this ran,
-- and a broken targeted notice must not turn into a broadcast.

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
    when lower(coalesce(p_external_id, '')) !~ '^(university|organization):'
      then true
    when m.g is null then false
    when m.g[1] = 'university' then exists (
      select 1
      from public.profiles p
      where p.id = p_user_id
        and p.university_id::text = m.g[2]
        and (m.g[3] is null or p.academic_year = m.g[3]::smallint)
    )
    else exists (
      select 1
      from public.organization_members om
      join public.profiles p on p.id = om.user_id
      where om.user_id = p_user_id
        and om.organization_id::text = m.g[2]
        and (m.g[3] is null or p.academic_year = m.g[3]::smallint)
    )
  end
  from (
    select regexp_match(
      lower(coalesce(p_external_id, '')),
      '^(university|organization):([0-9a-f-]{36})(?::year([1-5]))?::'
    ) as g
  ) as m;
$$;

revoke all on function private.notification_audience_allows(text, uuid)
  from public, anon;
grant execute on function private.notification_audience_allows(text, uuid)
  to authenticated;
