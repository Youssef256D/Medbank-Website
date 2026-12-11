-- A module with activation coupons can be deleted (owner report 2026-12-05).
--
-- platform_course_coupon_modules.module_id has no ON DELETE action, so one
-- unused coupon opening a module was enough to refuse deleting it, with a bare
-- foreign key error. Now:
--   * a module some student opened with access of its own is kept, and the
--     answer says so (MODULE_HAS_STUDENTS);
--   * otherwise it goes. An unused coupon that opened only this module is
--     switched off, since it would open nothing; one that also opens other
--     modules keeps those.
-- Deleting a whole course is not affected: its row is already gone by the time
-- its modules are.

create or replace function private.release_module_coupons()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
begin
  if not exists (select 1 from public.platform_courses c where c.id = old.course_id) then
    return old;
  end if;

  if exists (
    select 1 from public.platform_course_module_entitlements e where e.module_id = old.id
  ) then
    raise exception 'MODULE_HAS_STUDENTS' using errcode = '23503';
  end if;

  -- is_enabled = false needs a disabled_by. Without one (a server-side script)
  -- the coupon is left with no module, which redeeming refuses anyway.
  if actor is not null then
    update public.platform_course_coupons c
    set is_enabled = false, disabled_by = actor, disabled_at = now()
    where c.course_id = old.course_id
      and c.redeemed_at is null
      and c.is_enabled is true
      and exists (
        select 1 from public.platform_course_coupon_modules cm
        where cm.coupon_id = c.id and cm.module_id = old.id
      )
      and not exists (
        select 1 from public.platform_course_coupon_modules cm
        where cm.coupon_id = c.id and cm.module_id <> old.id
      );
  end if;

  delete from public.platform_course_coupon_modules cm where cm.module_id = old.id;
  return old;
end;
$$;
revoke all on function private.release_module_coupons() from public, anon, authenticated;

drop trigger if exists platform_course_modules_release_coupons on public.platform_course_modules;
create trigger platform_course_modules_release_coupons
before delete on public.platform_course_modules
for each row execute function private.release_module_coupons();
