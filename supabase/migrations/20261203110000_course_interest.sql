-- "I'm interested": a student who has no code yet can follow a course.
--
-- Owner request 2026-12-03. A student who has not redeemed a code taps
-- "Interested" on a course they can see; nothing is sold or reserved. Two
-- things follow from it:
--   1. The lecturer (course owner) and admins see how many students are
--      interested (get_course_interest_count). Names are never returned.
--   2. The student hears the course's news: a newly published lesson sends
--      them a notice too, worded for someone who has not unlocked it yet.
--
-- A row is the student's own: RLS lets them read, add and remove only their
-- own rows, and only for a course in their audience
-- (private.user_in_video_course_audience). Enrolling does not remove the row;
-- the notice trigger simply prefers the owner's wording for an enrolled
-- student, so nobody is told twice.

create table if not exists public.platform_course_interests (
  course_id uuid not null references public.platform_courses(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (course_id, user_id)
);

create index if not exists platform_course_interests_user_idx
  on public.platform_course_interests (user_id);

alter table public.platform_course_interests enable row level security;

revoke all on public.platform_course_interests from anon;
grant select, insert, delete on public.platform_course_interests to authenticated;

drop policy if exists platform_course_interests_select_own on public.platform_course_interests;
create policy platform_course_interests_select_own
  on public.platform_course_interests for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists platform_course_interests_insert_own on public.platform_course_interests;
create policy platform_course_interests_insert_own
  on public.platform_course_interests for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and private.user_in_video_course_audience((select auth.uid()), course_id)
  );

drop policy if exists platform_course_interests_delete_own on public.platform_course_interests;
create policy platform_course_interests_delete_own
  on public.platform_course_interests for delete to authenticated
  using (user_id = (select auth.uid()));

-- How many students follow a course. The owner and admins only; anyone else
-- gets null, never an error, so a screen can ask without knowing the role.
create or replace function public.get_course_interest_count(p_course_id uuid)
 returns integer
 language plpgsql
 stable
 security definer
 set search_path to ''
as $function$
begin
  if auth.uid() is null then
    return null;
  end if;
  if not (
    private.is_admin_user()
    or exists (
      select 1 from public.platform_courses c
      where c.id = p_course_id and c.owner_id = auth.uid()
    )
  ) then
    return null;
  end if;
  return (
    select count(*)::integer
    from public.platform_course_interests i
    where i.course_id = p_course_id
  );
end;
$function$;

revoke all on function public.get_course_interest_count(uuid) from public, anon;
grant execute on function public.get_course_interest_count(uuid) to authenticated;

-- The same function as 20261201120000, plus interested students who do not
-- own the lesson's chapter, told how to unlock it.
CREATE OR REPLACE FUNCTION private.notify_students_on_new_lesson()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  course public.platform_courses%rowtype;
  module_title text;
  module_published boolean;
  instructor text;
  external_prefix text;
  added text;
begin
  if new.is_published is not true then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.is_published is true then
    return new;
  end if;

  select * into course
  from public.platform_courses c
  where c.id = new.course_id;

  if not found
     or course.is_active is not true
     or course.is_published is not true
     or course.review_status is distinct from 'approved' then
    return new;
  end if;

  select m.title, m.is_published
    into module_title, module_published
  from public.platform_course_modules m
  where m.id = new.module_id;

  if module_published is not true then
    return new;
  end if;

  external_prefix :=
    'lesson-added::' || new.course_id::text || '::' || new.id::text || '::';

  if exists (
    select 1 from public.notifications n
    where n.external_id like external_prefix || '%'
  ) then
    return new;
  end if;

  select private.doctor_titled_name(coalesce(
           nullif(btrim(coalesce(p.full_name, '')), ''),
           nullif(btrim(coalesce(course.instructor_name, '')), '')
         ))
    into instructor
  from public.profiles p
  where p.id = course.owner_id;

  added :=
    case
      when instructor is not null then
        instructor || ' added "' || new.title || '"'
      else
        'A new lesson, "' || new.title || '", was added'
    end
    || case
         when nullif(btrim(coalesce(module_title, '')), '') is not null
           then ' to ' || module_title
         else ''
       end;

  with owners as (
    select e.user_id
    from public.platform_course_enrollments e
    where e.course_id = new.course_id
      and e.access_scope = 'full'
    union
    select me.user_id
    from public.platform_course_module_entitlements me
    where me.course_id = new.course_id
      and me.module_id = new.module_id
  ),
  recipients as (
    select o.user_id, true as owns from owners o
    union all
    select i.user_id, false as owns
    from public.platform_course_interests i
    where i.course_id = new.course_id
      and not exists (select 1 from owners o where o.user_id = i.user_id)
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
      when r.owns then
        'New lesson in ' || coalesce(nullif(btrim(course.course_name), ''), 'your course')
      else
        'News from ' || coalesce(nullif(btrim(course.course_name), ''), 'a course you follow')
    end,
    added
    || case
         when r.owns then '. Tap to watch it.'
         when new.is_free_preview is true then '. It is free to watch — tap to open it.'
         else '. Unlock the course with your lecturer''s code to watch it.'
       end,
    'video-courses',
    new.course_id,
    course.owner_id,
    instructor
  from recipients r
  where private.user_in_video_course_audience(r.user_id, new.course_id);

  return new;
end;
$function$;
