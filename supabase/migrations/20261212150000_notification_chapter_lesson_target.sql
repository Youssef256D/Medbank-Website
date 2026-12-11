-- A notification that opens a course can now open one of its chapters or
-- lessons instead (owner request 2026-12-12).
--
-- Two nullable columns beside target_video_course_id. A lesson wins over a
-- chapter; the app sets one or neither. Older builds and the website ignore
-- them and open the course, as before.
--
-- The push message is unchanged (it still carries only the course): the app
-- reads the row by notification_id when a push opens a course, so the push
-- sender and claim_pending_push_targets stay as they are.
--
-- Both are ON DELETE SET NULL, and the check ties them to the route, never
-- to target_video_course_id: deleting a course nulls that column and
-- cascades to its chapters and lessons in an order Postgres chooses, and a
-- check against the course column could refuse the delete halfway.
alter table public.notifications
  add column if not exists target_video_module_id uuid
    references public.platform_course_modules(id) on delete set null,
  add column if not exists target_video_lesson_id uuid
    references public.platform_course_lessons(id) on delete set null;

alter table public.notifications
  drop constraint if exists notifications_target_video_part_check;
alter table public.notifications
  add constraint notifications_target_video_part_check check (
    (target_video_module_id is null and target_video_lesson_id is null)
    or target_route = 'video-courses'
  );

create index if not exists notifications_target_video_module_id_idx
  on public.notifications (target_video_module_id)
  where target_video_module_id is not null;
create index if not exists notifications_target_video_lesson_id_idx
  on public.notifications (target_video_lesson_id)
  where target_video_lesson_id is not null;
