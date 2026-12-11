-- Downloading the question bank cost about 0.65 s of database time per 1,000
-- questions, and 0.54 s of that was one access check asked once per topic
-- (851 times). `private.can_current_user_access_question` depends on the
-- course, and on the topic only through "is it active and in this course", so
-- it is now asked once per course and the topic part is an ordinary filter.
-- Same rows, same order; only the work changes.
--
-- If a rule about a single *topic* is ever added to that function, this must
-- go back to asking per topic. `supabase/tests/question_catalog/run.sh`
-- checks who gets which questions.
--
-- Grants are kept by `create or replace`.

CREATE OR REPLACE FUNCTION private.accessible_catalog_rows(only_ids uuid[] DEFAULT NULL::uuid[], after_id uuid DEFAULT NULL::uuid, row_limit integer DEFAULT NULL::integer)
 RETURNS TABLE(id uuid, external_id text, course_id uuid, topic_id uuid, author_id uuid, stem text, explanation text, objective text, difficulty smallint, status app_question_status, created_at timestamp with time zone, sort_order integer, question_image_url text, explanation_image_url text, course_name text, topic_name text, choices jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with access_context as materialized (
    select
      private.is_admin_user() as is_admin,
      private.can_current_user_access_mcq() as can_access_mcq,
      (not private.is_admin_user() and private.answer_keys_hidden()) as hide_keys
  ),
  -- The access rule asked once per course, through one of its active topics.
  accessible_courses as materialized (
    select course.id
    from public.courses as course
    cross join access_context
    cross join lateral (
      select topic.id
      from public.course_topics as topic
      where topic.course_id = course.id
        and topic.is_active is true
      limit 1
    ) as probe
    where not access_context.is_admin
      and access_context.can_access_mcq
      and course.is_active is true
      and private.can_current_user_access_question(course.id, probe.id)
  ),
  accessible_topics as materialized (
    select topic.id as topic_id, topic.course_id, topic.topic_name,
           course.course_name
    from public.course_topics as topic
    join public.courses as course on course.id = topic.course_id
    cross join access_context
    where access_context.is_admin
      or (
        topic.is_active is true
        and topic.course_id in (select id from accessible_courses)
      )
  ),
  picked as (
    select question.*, t.topic_name, t.course_name
    from public.questions as question
    join accessible_topics as t
      on t.topic_id = question.topic_id
     and t.course_id = question.course_id
    cross join access_context
    where (access_context.is_admin
           or question.status = 'published'::public.app_question_status)
      and (only_ids is null or question.id = any (only_ids))
      and (after_id is null or question.id > after_id)
    order by question.id
    limit row_limit
  )
  select
    question.id, question.external_id, question.course_id, question.topic_id,
    question.author_id, question.stem,
    case when access_context.hide_keys then '' else question.explanation end,
    question.objective, question.difficulty, question.status,
    question.created_at, question.sort_order, question.question_image_url,
    case when access_context.hide_keys then null else question.explanation_image_url end,
    question.course_name, question.topic_name,
    coalesce(choice_rows.choices, '[]'::jsonb) as choices
  from picked as question
  cross join access_context
  left join lateral (
    select jsonb_agg(
      jsonb_build_object(
        'question_id', choice.question_id,
        'choice_label', choice.choice_label,
        'choice_text', choice.choice_text,
        'is_correct', case when access_context.hide_keys then null else choice.is_correct end
      )
      order by choice.choice_label
    ) as choices
    from public.question_choices as choice
    where choice.question_id = question.id
  ) as choice_rows on true
  order by question.id;
$function$;
