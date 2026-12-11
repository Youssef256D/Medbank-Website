-- A student who unlocked a course and never opened a lesson gets one kind
-- reminder.
--
-- Owner request 2026-12-11, from the database study: the median student of
-- the first lecturer's course started 69 hours after unlocking it, and the
-- late starters are the ones who never finish (and never renew). Once a
-- day-time hour, the students who got a course 24 to 72 hours ago, still
-- have it, and have no lesson progress on it are told once, in the app and
-- by push (the dispatcher sends any notification row).
--
-- The window, not "everyone who never started", is deliberate: a first run
-- must not message every student of every past term at once. Once per
-- student and course, ever (`external_id` is unique). Progress is any row:
-- app builds before 2026-12-11 write one only on completion, so the words
-- never claim the student has not started.

create or replace function private.remind_first_lesson()
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  sent integer;
begin
  with unlocked as (
    select e.user_id, e.course_id, e.assigned_at as at
    from public.platform_course_enrollments e
    union all
    select m.user_id, m.course_id, m.granted_at
    from public.platform_course_module_entitlements m
  ),
  first_unlock as (
    select u.user_id, u.course_id, min(u.at) as at
    from unlocked u
    group by u.user_id, u.course_id
  ),
  due as (
    select f.user_id, c.id as course_id, c.course_name, c.owner_id
    from first_unlock f
    join public.platform_courses c on c.id = f.course_id
    join public.profiles p on p.id = f.user_id
    where f.at <= now() - interval '24 hours'
      and f.at > now() - interval '72 hours'
      and c.is_published and c.is_active
      and c.review_status = 'approved'
      and p.role = 'student'
      and not exists (
        select 1 from public.platform_lesson_progress lp
        where lp.user_id = f.user_id and lp.course_id = f.course_id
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
    'first-lesson::' || d.course_id::text || '::' || d.user_id::text,
    d.user_id,
    '"' || coalesce(nullif(btrim(d.course_name), ''), 'Your course')
      || '" is ready',
    'Your lecturer''s course is unlocked on your phone. '
      || 'The lessons are waiting whenever you are.',
    'video-courses',
    d.course_id,
    d.owner_id,
    'MedBank'
  from due d
  on conflict (external_id) do nothing;

  get diagnostics sent = row_count;
  return sent;
end;
$$;

revoke all on function private.remind_first_lesson()
  from public, anon, authenticated;

-- Day-time in Cairo only (UTC+2): 10:23 to 21:23.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid)
    from cron.job where jobname = 'first-lesson-reminder';
    perform cron.schedule(
      'first-lesson-reminder',
      '23 8-19 * * *',
      'select private.remind_first_lesson()'
    );
  end if;
end;
$$;
