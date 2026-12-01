-- A new-lesson notice names the lecturer as "Dr. <name>".
--
-- The trigger used the account's own name, so students read "Ashrakat added
-- ..." while the course page said "Dr. Ashrakat". A name that already carries
-- a title (Dr / Dr. / Doctor / د.) is not titled twice, and an account shared
-- by two lecturers ("Mohammed & Eman") titles both.

create or replace function private.doctor_titled_name(p_name text)
 returns text
 language sql
 immutable
 set search_path to ''
as $function$
  select string_agg('Dr. ' || clean.name, ' & ' order by clean.ord)
  from (
    select part.ord,
           btrim(regexp_replace(
             btrim(part.raw),
             '^(?:(?:dr\.|doctor\.|د\.)\s*|(?:dr|doctor|د)(?:\s+|$))+',
             '',
             'i'
           )) as name
    from regexp_split_to_table(coalesce(p_name, ''), '\s*&\s*')
      with ordinality as part(raw, ord)
  ) as clean
  where clean.name <> '';
$function$;

revoke all on function private.doctor_titled_name(text) from public;

-- The same function as 20261009210100, with the name titled.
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
    student.user_id,
    'New lesson in ' || coalesce(nullif(btrim(course.course_name), ''), 'your course'),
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
       end
    || '. Tap to watch it.',
    'video-courses',
    new.course_id,
    course.owner_id,
    instructor
  from (
    select e.user_id
    from public.platform_course_enrollments e
    where e.course_id = new.course_id
      and e.access_scope = 'full'
    union
    select me.user_id
    from public.platform_course_module_entitlements me
    where me.course_id = new.course_id
      and me.module_id = new.module_id
  ) as student
  where private.user_in_video_course_audience(student.user_id, new.course_id);

  return new;
end;
$function$;
