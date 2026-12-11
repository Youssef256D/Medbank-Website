-- A creator's organization is locked once it is set.
--
-- "The creator cannot change the organization once it is done; only an admin
-- can change it for him." A creator joins an organization with a code (or an
-- admin adds them when making the account a creator). From then on:
--
--   * `join_organization` answers ORGANIZATION_LOCKED to a creator who
--     already belongs to an organization, before the code is even looked up
--     (no wrong try is counted). A creator with no organization yet (older
--     accounts) can still join one, once.
--   * A trigger on `organization_members` refuses, for anyone but an admin or
--     the service role, adding a creator to a second organization, moving a
--     creator's membership, or removing one. RLS already keeps those writes
--     to admins; the trigger holds even if a future function or policy
--     forgets. Account and organization deletion still cascade.
--   * Admins change it as before: /admin/organizations and the user page
--     (add the new organization, then remove the old one; a creator keeps at
--     least one, `trg_organization_members_creator_last`).
--
-- Students are unchanged: they add organization codes whenever they like.
--
-- Rollback: re-create private.join_organization_as from
-- 20261011150000_one_organization_code_for_everyone.sql (Medad:
-- 20261024130000) and
--   drop trigger trg_organization_members_creator_locked on public.organization_members;
--   drop function private.guard_creator_organization_locked();

begin;

create or replace function private.join_organization_as(p_user_id uuid, p_code text)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  normalized text := upper(btrim(coalesce(p_code, '')));
  profile_row public.profiles%rowtype;
  code_row public.organization_codes%rowtype;
  failed_recently integer;
  org_name text;
  org_name_ar text;
  attempts_limit constant integer := 5;
begin
  if p_user_id is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHORIZED');
  end if;

  select * into profile_row from public.profiles p where p.id = p_user_id;
  if not found or profile_row.role::text not in ('student', 'creator') then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHORIZED');
  end if;

  -- A creator's organization is set once; after that only an admin changes
  -- it. Answered before the code is looked at, so a locked creator learns
  -- nothing about other organizations' codes and spends no tries.
  if profile_row.role::text = 'creator' and exists (
    select 1 from public.organization_members om where om.user_id = p_user_id
  ) then
    return jsonb_build_object('ok', false, 'code', 'ORGANIZATION_LOCKED');
  end if;

  select count(*) into failed_recently
  from private.organization_code_attempts a
  where a.user_id = p_user_id
    and not a.succeeded
    and a.attempted_at > now() - interval '1 hour';

  if failed_recently >= attempts_limit then
    return jsonb_build_object('ok', false, 'code', 'TOO_MANY_ATTEMPTS');
  end if;

  select c.* into code_row
  from public.organization_codes c
  join public.organizations o on o.id = c.organization_id
  where c.code = normalized
    and o.is_active
    and c.revoked_at is null
    and (c.expires_at is null or c.expires_at > now())
    and (c.max_uses is null or c.use_count < c.max_uses)
  for update of c;

  if not found then
    insert into private.organization_code_attempts (user_id, succeeded)
    values (p_user_id, false);

    return jsonb_build_object(
      'ok', false,
      'code', 'INVALID_CODE',
      'attempts_left', greatest(attempts_limit - failed_recently - 1, 0)
    );
  end if;

  select o.name, o.name_ar into org_name, org_name_ar
  from public.organizations o where o.id = code_row.organization_id;

  if exists (
    select 1 from public.organization_members om
    where om.organization_id = code_row.organization_id and om.user_id = p_user_id
  ) then
    return jsonb_build_object(
      'ok', true, 'code', 'ALREADY_MEMBER',
      'organization_id', code_row.organization_id,
      'organization_name', org_name, 'organization_name_ar', org_name_ar
    );
  end if;

  if exists (
    select 1 from private.organization_removals r
    where r.organization_id = code_row.organization_id and r.user_id = p_user_id
  ) then
    return jsonb_build_object('ok', false, 'code', 'REMOVED');
  end if;

  insert into public.organization_members (organization_id, user_id, source, code_id)
  values (code_row.organization_id, p_user_id, 'code', code_row.id);

  update public.organization_codes
  set use_count = use_count + 1
  where id = code_row.id;

  insert into private.organization_code_attempts (user_id, succeeded)
  values (p_user_id, true);

  return jsonb_build_object(
    'ok', true, 'code', 'SUCCESS',
    'organization_id', code_row.organization_id,
    'organization_name', org_name, 'organization_name_ar', org_name_ar
  );
end;
$function$;

revoke all on function private.join_organization_as(uuid, text) from public, anon, authenticated;

create or replace function private.guard_creator_organization_locked()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  member_id uuid := case when tg_op = 'INSERT' then new.user_id else old.user_id end;
begin
  -- Admins and the service role (no signed-in user: Edge Functions,
  -- migrations, cascades from deleting an account) change it freely.
  if (select auth.uid()) is null or private.is_admin_user() then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = member_id and p.role::text = 'creator'
  ) then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  if tg_op = 'INSERT' then
    -- Joining is fine only while the creator belongs to nothing yet.
    if exists (
      select 1 from public.organization_members om
      where om.user_id = new.user_id and om.organization_id <> new.organization_id
    ) then
      raise exception 'A creator''s organization is set. Only an admin can change it.'
        using errcode = '42501', hint = 'CREATOR_ORGANIZATION_LOCKED';
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' and new.organization_id is not distinct from old.organization_id
     and new.user_id is not distinct from old.user_id then
    return new;
  end if;

  -- Moving or leaving. Deleting the organization itself still cascades.
  if tg_op = 'DELETE'
     and not exists (select 1 from public.organizations o where o.id = old.organization_id) then
    return old;
  end if;

  raise exception 'A creator''s organization is set. Only an admin can change it.'
    using errcode = '42501', hint = 'CREATOR_ORGANIZATION_LOCKED';
end;
$function$;

revoke all on function private.guard_creator_organization_locked() from public, anon, authenticated;

drop trigger if exists trg_organization_members_creator_locked on public.organization_members;
create trigger trg_organization_members_creator_locked
  before insert or update or delete on public.organization_members
  for each row execute function private.guard_creator_organization_locked();

commit;
