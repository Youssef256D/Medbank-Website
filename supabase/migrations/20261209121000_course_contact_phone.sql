-- A contact number per course (owner request 2026-12-09).
--
-- The lecturer sets it in Creator Studio; the student's course page shows a
-- "Contact the lecturer" button that opens WhatsApp or a call. It is for
-- questions only: the app shows no price, link or word about buying next to
-- it (App Store 3.1.1 / Google Play payments policy).
--
-- Stored as digits with an optional leading +, the same shape the support
-- number uses. Creators already update their own courses
-- (`platform_courses_update_creator`, and `guard_platform_course_creator_update`
-- does not touch this column); students read it through the same RLS that
-- shows them the course. Older app builds name their columns, so a new one
-- changes nothing for them.

begin;

alter table public.platform_courses
  add column if not exists contact_phone text;

alter table public.platform_courses
  drop constraint if exists platform_courses_contact_phone_format;
alter table public.platform_courses
  add constraint platform_courses_contact_phone_format
  check (contact_phone is null or contact_phone ~ '^\+?[0-9]{8,15}$');

comment on column public.platform_courses.contact_phone is
  'Number students can message or call with questions about the course (WhatsApp / call). Digits, optional leading +. Never a sales channel in the app.';

-- The student dashboard names its columns; add the new one.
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
               spoken_watermark_enabled, watermark_moving, contact_phone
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

commit;
