-- ER Shift for one account: an admin switch on the user page that lets a
-- single person play, whatever their college, stage, organization or
-- approval.
--
-- One row in public.user_er_shift_access = that account may play. Admins
-- read it; only an admin with the "people" area adds or removes rows (the
-- same rules as user_device_exemptions). Players never see the table.
--
-- private.can_play_er_shift is the single gate (RLS on cases and runs, the
-- profile RPC, run submission, daily results), so this adds one more way in
-- and touches nothing else. No row (the default) leaves the rules exactly as
-- they were. Turning it off never deletes the player's runs.

create table if not exists public.user_er_shift_access (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid() references auth.users (id) on delete set null
);

alter table public.user_er_shift_access enable row level security;

revoke all on public.user_er_shift_access from anon;
grant select, insert, delete on public.user_er_shift_access to authenticated;

drop policy if exists "Admins read ER Shift access" on public.user_er_shift_access;
create policy "Admins read ER Shift access"
  on public.user_er_shift_access for select to authenticated
  using ((select private.is_admin_user()));

drop policy if exists "Admins give ER Shift access" on public.user_er_shift_access;
create policy "Admins give ER Shift access"
  on public.user_er_shift_access for insert to authenticated
  with check ((select private.is_admin_user()));

drop policy if exists "Admins remove ER Shift access" on public.user_er_shift_access;
create policy "Admins remove ER Shift access"
  on public.user_er_shift_access for delete to authenticated
  using ((select private.is_admin_user()));

drop policy if exists user_er_shift_access_area_guard_insert on public.user_er_shift_access;
create policy user_er_shift_access_area_guard_insert
  on public.user_er_shift_access as restrictive for insert to authenticated
  with check ((select private.admin_write_allowed('people')));

drop policy if exists user_er_shift_access_area_guard_delete on public.user_er_shift_access;
create policy user_er_shift_access_area_guard_delete
  on public.user_er_shift_access as restrictive for delete to authenticated
  using ((select private.admin_write_allowed('people')));

create or replace function private.can_play_er_shift(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select p_user_id is not null and (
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
      where a.user_id = p_user_id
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
