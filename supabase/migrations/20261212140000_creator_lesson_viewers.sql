-- How many people watched each lesson of a course, for its lecturer
-- (owner request 2026-12-12). A free preview also says how many of them
-- watched without having the course.
--
-- Nothing new is recorded: the player already writes a
-- platform_lesson_progress row for anyone who plays a lesson, free previews
-- included (`private.can_access_platform_lesson` lets a preview through).
-- A viewer is a student account with watch time on the lesson or a
-- finished lesson; staff accounts (the lecturer checking their own course,
-- admins) are not counted. Counts only, never who.
create or replace function public.creator_lesson_viewers(p_course_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with course as (
    select c.id
    from public.platform_courses c
    where c.id = p_course_id
      and (c.owner_id = (select auth.uid()) or private.is_admin_user())
  ),
  watched as (
    select p.lesson_id, p.user_id, l.is_free_preview,
      (
        exists (
          select 1 from public.platform_course_enrollments e
          where e.user_id = p.user_id and e.course_id = l.course_id)
        or exists (
          select 1 from public.platform_course_module_entitlements me
          where me.user_id = p.user_id and me.course_id = l.course_id
            and me.module_id = l.module_id)
      ) as has_course
    from public.platform_lesson_progress p
    join course on course.id = p.course_id
    join public.platform_course_lessons l
      on l.id = p.lesson_id and l.course_id = p.course_id
    join public.profiles pr on pr.id = p.user_id
    where (p.watched_seconds > 0 or p.status = 'completed')
      and pr.role::text = 'student'
  )
  select coalesce(jsonb_object_agg(lesson_id, jsonb_build_object(
      'viewers', viewers,
      'preview_viewers', preview_viewers
    )), '{}'::jsonb)
  from (
    select lesson_id,
      count(distinct user_id) as viewers,
      count(distinct user_id) filter (
        where is_free_preview and not has_course) as preview_viewers
    from watched
    group by lesson_id
  ) counts;
$$;
revoke all on function public.creator_lesson_viewers(uuid) from public, anon;
grant execute on function public.creator_lesson_viewers(uuid) to authenticated;
