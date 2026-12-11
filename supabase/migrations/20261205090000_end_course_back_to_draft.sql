-- End of course puts the course back to a draft (owner request 2026-12-05).
--
-- Ending a course used to unpublish it and leave it approved, so the lecturer
-- could publish it again without anyone looking. It now goes back to the start
-- of the review: draft, submit, approve, publish.
--
-- A creator may delete a course that is not approved, and deleting a course
-- deletes its end-of-course reports. Without the second part, a lecturer could
-- delete the ended draft and the bill with it.

create or replace function public.admin_end_course_term(p_course_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := (select auth.uid());
  course public.platform_courses;
  settings public.course_billing_settings;
  stats jsonb;
  price numeric;
  used integer;
  report_id uuid;
  next_term integer;
  previous_end timestamptz;
  students_removed integer;
  coupons_stopped integer;
  back_to_draft boolean;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  -- One end at a time per course.
  select * into course from public.platform_courses where id = p_course_id for update;
  if not found then
    raise exception 'COURSE_NOT_FOUND' using errcode = 'P0002';
  end if;

  select * into settings from public.course_billing_settings where id;
  stats := private.course_term_stats(p_course_id);
  price := private.course_coupon_price(p_course_id);
  used := (stats ->> 'coupons_used')::integer;

  select coalesce(max(term_number), 0) + 1, max(ended_at)
    into next_term, previous_end
  from public.course_term_reports where course_id = p_course_id;

  -- 1. Back to a draft, which also unpublishes it. The lecturer submits it and
  -- an admin approves it again before it can be sold. Only a creator can
  -- submit, so a course with no creator behind it keeps its approval.
  back_to_draft := exists (
    select 1 from public.profiles p
    where p.id = course.owner_id and p.role = 'creator'
  );
  if back_to_draft then
    update public.platform_courses
    set is_published = false,
        review_status = 'draft',
        submitted_at = null,
        reviewed_by = null,
        reviewed_at = null,
        review_note = null
    where id = p_course_id;
  else
    update public.platform_courses
    set is_published = false
    where id = p_course_id and is_published is true;
  end if;

  -- 2. Nobody keeps access to the course.
  delete from public.platform_course_module_entitlements where course_id = p_course_id;
  delete from public.platform_course_enrollments where course_id = p_course_id;
  get diagnostics students_removed = row_count;
  delete from public.course_device_bindings where course_id = p_course_id;

  -- 3. Unused coupons stop working.
  update public.platform_course_coupons
  set is_enabled = false, disabled_by = actor, disabled_at = now()
  where course_id = p_course_id
    and term_report_id is null
    and redeemed_at is null
    and is_enabled is true;
  get diagnostics coupons_stopped = row_count;

  stats := stats || jsonb_build_object(
    'students_removed', students_removed,
    'coupons_stopped', coupons_stopped,
    'was_published', course.is_published,
    'back_to_draft', back_to_draft
  );

  insert into public.course_term_reports (
    course_id, owner_id, term_number, course_name, term_started_at,
    ended_by, stats, coupons_used, coupon_price, currency, amount_due,
    instapay_link
  ) values (
    p_course_id, course.owner_id, next_term, course.course_name,
    coalesce(previous_end, (stats ->> 'first_coupon_at')::timestamptz, course.created_at),
    actor, stats, used, price, coalesce(settings.currency, 'EGP'),
    round(used * price, 2), settings.instapay_link
  )
  returning id into report_id;

  -- The live numbers start again from zero.
  update public.platform_course_coupons
  set term_report_id = report_id
  where course_id = p_course_id and term_report_id is null;

  return jsonb_build_object('ok', true, 'report_id', report_id);
end;
$function$;

create or replace function private.keep_course_with_term_report()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.owner_id = (select auth.uid())
     and not (select private.is_admin_user())
     and exists (select 1 from public.course_term_reports r where r.course_id = old.id)
  then
    raise exception 'COURSE_HAS_TERM_REPORT' using errcode = '23503';
  end if;
  return old;
end;
$$;
revoke all on function private.keep_course_with_term_report() from public, anon, authenticated;

drop trigger if exists platform_courses_keep_with_term_report on public.platform_courses;
create trigger platform_courses_keep_with_term_report
before delete on public.platform_courses
for each row execute function private.keep_course_with_term_report();
