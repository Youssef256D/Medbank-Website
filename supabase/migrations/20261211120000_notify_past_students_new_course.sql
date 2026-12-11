-- A lecturer's new course reaches the students they already teach.
--
-- Owner request 2026-12-11, from the database study: 15 of the 34 students
-- of a lecturer's first course activated their second within five days,
-- without being told it existed. When a course first becomes visible
-- (published, active and approved), every student who activated another
-- course by the same lecturer is told, in the app and by push (the
-- dispatcher sends any notification row).
--
-- Not told: students already in the new course, anyone an admin removed
-- from one of the lecturer's courses, and anyone outside the new course's
-- audience (`private.user_in_video_course_audience`, the one rule). Once per
-- course, ever: End of course puts a course back to a draft and approving
-- it again next term must not announce it twice.
--
-- The words follow the store rules: no price, no "buy"; the code comes from
-- the lecturer.

create or replace function private.notify_past_students_on_new_course()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  instructor text;
  external_prefix text;
begin
  if new.owner_id is null
     or new.is_published is not true
     or new.is_active is not true
     or new.review_status is distinct from 'approved' then
    return new;
  end if;
  if tg_op = 'UPDATE'
     and old.is_published is true
     and old.is_active is true
     and old.review_status is not distinct from 'approved' then
    return new;
  end if;

  external_prefix := 'course-from-lecturer::' || new.id::text || '::';
  if exists (
    select 1 from public.notifications n
    where n.external_id like external_prefix || '%'
  ) then
    return new;
  end if;

  select private.doctor_titled_name(coalesce(
           nullif(btrim(coalesce(p.full_name, '')), ''),
           nullif(btrim(coalesce(new.instructor_name, '')), '')
         ))
    into instructor
  from public.profiles p
  where p.id = new.owner_id;

  with lecturer_courses as (
    select c.id
    from public.platform_courses c
    where c.owner_id = new.owner_id
      and c.id <> new.id
  ),
  past_students as (
    select r.user_id
    from public.platform_course_coupon_redemptions r
    join lecturer_courses lc on lc.id = r.course_id
    union
    select o.student_id
    from public.course_orders o
    join lecturer_courses lc on lc.id = o.course_id
    where o.status = 'approved'
      and o.access_removed_at is null
  ),
  recipients as (
    select ps.user_id
    from past_students ps
    join public.profiles p on p.id = ps.user_id
    where p.role = 'student'
      and not exists (
        select 1 from public.course_student_removals sr
        join lecturer_courses lc on lc.id = sr.course_id
        where sr.user_id = ps.user_id
      )
      and not exists (
        select 1 from public.platform_course_enrollments e
        where e.user_id = ps.user_id and e.course_id = new.id
      )
      and not exists (
        select 1 from public.platform_course_coupon_redemptions r
        where r.user_id = ps.user_id and r.course_id = new.id
      )
  )
  insert into public.notifications (
    external_id,
    recipient_user_id,
    title,
    message,
    target_route,
    target_video_course_id,
    created_by,
    created_by_name
  )
  select
    external_prefix || gen_random_uuid()::text,
    r.user_id,
    case
      when instructor is not null then 'New course from ' || instructor
      else 'A new course from your lecturer'
    end,
    '"' || coalesce(nullif(btrim(new.course_name), ''), 'A new course')
      || '" is ready on MedBank. Unlock it with your lecturer''s code.',
    'video-courses',
    new.id,
    new.owner_id,
    coalesce(instructor, 'MedBank')
  from recipients r
  where private.user_in_video_course_audience(r.user_id, new.id);

  return new;
end;
$$;

revoke all on function private.notify_past_students_on_new_course()
  from public, anon, authenticated;

drop trigger if exists platform_courses_notify_past_students
  on public.platform_courses;
create trigger platform_courses_notify_past_students
  after insert or update of is_published, is_active, review_status
  on public.platform_courses
  for each row
  execute function private.notify_past_students_on_new_course();
