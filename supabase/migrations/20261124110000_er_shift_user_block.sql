-- ER Shift per account can now also block, not only allow (owner request
-- 2026-11-20: "turned off, I still see it").
--
-- public.user_er_shift_access gains `allowed`:
--   no row        → the usual rules (college, stage, organization, admin,
--                   "ER Shift for everyone")
--   allowed true  → may play, whatever the usual rules say
--   allowed false → may not play, whatever the usual rules say — admins too
--
-- private.can_play_er_shift stays the single gate, so a block reaches the
-- case list, runs, results and the profile RPC at once. Runs already played
-- are kept.

alter table public.user_er_shift_access
  add column if not exists allowed boolean not null default true;

grant update on public.user_er_shift_access to authenticated;

drop policy if exists "Admins change ER Shift access" on public.user_er_shift_access;
create policy "Admins change ER Shift access"
  on public.user_er_shift_access for update to authenticated
  using ((select private.is_admin_user()))
  with check ((select private.is_admin_user()));

drop policy if exists user_er_shift_access_area_guard_update on public.user_er_shift_access;
create policy user_er_shift_access_area_guard_update
  on public.user_er_shift_access as restrictive for update to authenticated
  using ((select private.admin_write_allowed('people')))
  with check ((select private.admin_write_allowed('people')));

create or replace function private.can_play_er_shift(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select p_user_id is not null
  and not exists (
    select 1 from public.user_er_shift_access a
    where a.user_id = p_user_id and not a.allowed
  )
  and (
    exists (
      select 1 from public.profiles p
      where p.id = p_user_id and p.role = 'admin'
    )
    or (
      exists (
        select 1 from public.app_feature_flags f
        where f.feature_key = 'er_shift_everyone' and f.enabled
      )
      and exists (select 1 from public.profiles p where p.id = p_user_id)
    )
    or exists (
      select 1 from public.user_er_shift_access a
      where a.user_id = p_user_id and a.allowed
    )
    or exists (
      select 1
      from public.organization_members om
      join public.organizations o on o.id = om.organization_id
      where om.user_id = p_user_id
        and o.er_shift_enabled
        and o.is_active
    )
    or exists (
      select 1 from public.profiles p
      where p.id = p_user_id
        and p.role = 'student'
        and p.approved
        and p.college = 'medicine'
        and p.training_stage is not null
    )
  );
$$;
