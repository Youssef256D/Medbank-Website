-- Course protection settings the lecturer controls (owner request 2026-12-01).
--
-- 1. watermark_moving: the student's name on the video drifts (default) or
--    stays in one place. It is never hidden.
-- 2. spoken_watermark_enabled was admin-only; the course's creator may now
--    change it too, so the guard from 20261024150000 is dropped. The update
--    policies on platform_courses still limit a creator to their own courses.
-- 3. The dashboard RPC names its columns, so it must return the new one.

alter table public.platform_courses
  add column if not exists watermark_moving boolean not null default true;

comment on column public.platform_courses.watermark_moving is
  'Whether the student''s name on the video moves (true) or stays in one place (false). Set by the creator or an admin.';

comment on column public.platform_courses.spoken_watermark_enabled is
  'Whether lessons in this course speak the student''s MedBank ID every few minutes. Set by the creator or an admin.';

drop trigger if exists trg_platform_courses_spoken_watermark_switch
  on public.platform_courses;
drop function if exists private.guard_spoken_watermark_switch();

-- Unchanged from production except for watermark_moving.
create or replace function public.get_my_video_courses_dashboard()
 returns jsonb
 language sql
 stable
 set search_path to ''
as $function$
  select jsonb_build_object(
    'courses', coalesce((
      select jsonb_agg(to_jsonb(c) order by c.course_name)
      from (
        select id, course_code, course_name, description, cover_image_url,
               intro_video_url, instructor_name, instructor_bio, level,
               estimated_duration, enrollment_mode, price,
               spoken_watermark_enabled, watermark_moving
        from public.platform_courses
        where is_active = true
      ) c
    ), '[]'::jsonb),
    'enrollments', coalesce((
      select jsonb_agg(to_jsonb(e))
      from (
        select user_id, course_id, assigned_at
        from public.platform_course_enrollments
        where user_id = (select auth.uid())
      ) e
    ), '[]'::jsonb),
    'devices', coalesce((
      select jsonb_agg(to_jsonb(d))
      from public.get_my_course_devices() d
    ), '[]'::jsonb),
    'access', coalesce((
      select jsonb_agg(to_jsonb(a))
      from public.get_my_platform_course_access() a
    ), '[]'::jsonb),
    'progress', coalesce((
      select jsonb_agg(to_jsonb(p))
      from (
        select id, user_id, course_id, lesson_id, status, progress_percent,
               watched_seconds, completed_at
        from public.platform_lesson_progress
        where user_id = (select auth.uid())
      ) p
    ), '[]'::jsonb),
    'requests', coalesce((
      select jsonb_agg(to_jsonb(r) order by r.created_at desc)
      from (
        select id, user_id, course_id, status, created_at
        from public.platform_course_enrollment_requests
        where user_id = (select auth.uid())
      ) r
    ), '[]'::jsonb),
    'announcements', coalesce((
      select jsonb_agg(to_jsonb(ann) order by ann.created_at desc)
      from (
        select id, course_id, title, body, created_at
        from public.platform_course_announcements
      ) ann
    ), '[]'::jsonb)
  );
$function$;
