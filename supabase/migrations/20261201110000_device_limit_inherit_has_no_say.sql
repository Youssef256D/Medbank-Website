-- A scope left on "Follow the global setting" no longer competes with one
-- an admin set.
--
-- A student's university and organizations default to 'inherit'. Each
-- inherit row counted as the global limit (1 by default), and the strictest
-- scope wins, so raising an organization to 3 still left a student whose
-- university inherits at 1: min(3, global 1) = 1. "Check again" on the device
-- screen could never pass.
--
-- Now only scopes with their own setting (custom or off) decide:
--   1. the student's own rule, if any;
--   2. otherwise the strictest custom limit among their organizations and
--      university; if those are all "off", no limit;
--   3. otherwise (nothing set anywhere) the global setting.

create or replace function private.effective_device_limit(p_user uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  with global_limit as (
    select case when s.limit_enabled then s.device_limit end as lim
    from public.device_access_settings s
    where s.id
  ),
  own as (
    select case u.device_limit_mode when 'off' then null else u.device_limit end as lim
    from public.user_device_limits u
    where u.user_id = p_user
  ),
  scope_limits as (
    select o.device_limit_mode as mode, o.device_limit as lim
    from public.organization_members m
    join public.organizations o on o.id = m.organization_id
    where m.user_id = p_user
      and o.is_active is true
    union all
    select u.device_limit_mode, u.device_limit
    from public.profiles p
    join public.universities u on u.id = p.university_id
    where p.id = p_user
  ),
  -- 'inherit' has no say; 'off' is a vote for no limit, which any custom
  -- limit beats (min ignores nulls).
  decided as (
    select case mode when 'off' then null else lim end as lim
    from scope_limits
    where mode in ('custom', 'off')
  )
  select case
    when exists (select 1 from own) then (select lim from own)
    when exists (select 1 from decided) then (select min(lim) from decided)
    else (select lim from global_limit)
  end;
$$;

revoke all on function private.effective_device_limit(uuid) from public;
