-- Every automatic notification says its one fact and stops (owner request
-- 2026-12-04): what happened in the title, the detail in a few words under it.
-- Only the wording changes; who is told, and when, is exactly as before.
-- `create or replace` keeps each function's grants and triggers.

-- Last defined in 20261203110000_course_interest.sql
create or replace function private.notify_students_on_new_lesson()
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
        instructor || ' added "' || new.title || '".'
      else
        '"' || new.title || '" was added.'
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
    'New lesson: ' || coalesce(nullif(btrim(course.course_name), ''), 'your course'),
    added
    || case
         when r.owns then ''
         when new.is_free_preview is true then ' Free to watch.'
         else ' Needs a code to watch.'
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

-- Last defined in 20260808140158_notify_course_owner_on_review.sql
create or replace function private.notify_course_owner_on_review()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  reviewer_name text;
  course_label text;
  note text;
begin
  if new.owner_id is null
     or new.review_status is not distinct from old.review_status
     or new.review_status not in ('approved', 'rejected') then
    return new;
  end if;

  select nullif(btrim(coalesce(p.full_name, '')), '')
    into reviewer_name
  from public.profiles p
  where p.id = new.reviewed_by;

  course_label := coalesce(nullif(btrim(new.course_name), ''), 'Your course');
  note := nullif(btrim(coalesce(new.review_note, '')), '');

  insert into public.notifications (
    external_id,
    recipient_user_id,
    title,
    message,
    created_by,
    created_by_name
  )
  values (
    'course-review::' || new.id::text || '::' || gen_random_uuid()::text,
    new.owner_id,
    case
      when new.review_status = 'approved' then 'Course approved'
      else 'Course needs changes'
    end,
    case
      when new.review_status = 'approved' then
        course_label || ' is ready to publish.'
      else
        course_label || ' was not approved.'
    end
    || coalesce(' Note: ' || note, ''),
    new.reviewed_by,
    coalesce(reviewer_name, 'MedBank')
  );

  return new;
end;
$$;

-- Last defined in 20261204150000_course_end_of_term.sql
create or replace function private.notify_owner_on_course_term_report()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.owner_id is null then
    return new;
  end if;
  insert into public.notifications (
    external_id, recipient_user_id, title, message, created_by, created_by_name
  ) values (
    'course-term-report::' || new.id::text,
    new.owner_id,
    'Course ended: ' || new.course_name,
    new.coupons_used
      || case when new.coupons_used = 1 then ' coupon used. ' else ' coupons used. ' end
      || case when new.amount_due > 0
           then 'To pay: ' || replace(to_char(new.amount_due, 'FM999G999G990D00'), '.00', '') || ' ' || new.currency || '.'
           else 'Nothing to pay.'
         end,
    new.ended_by,
    'MedBank'
  );
  return new;
end;
$$;

-- Last defined in 20261204200000_course_term_payment_proofs.sql
create or replace function private.notify_owner_on_course_term_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  report public.course_term_reports;
begin
  select * into report from public.course_term_reports where id = new.report_id;
  if report.owner_id is null then
    return new;
  end if;
  insert into public.notifications (
    external_id, recipient_user_id, title, message, created_by, created_by_name
  ) values (
    'course-term-payment::' || report.id::text || '::' || new.id::text,
    report.owner_id,
    'Payment received: ' || report.course_name,
    replace(to_char(new.amount, 'FM999G999G990D00'), '.00', '') || ' ' || report.currency || ' received. '
      || case
           when report.amount_due - report.discount_amount > report.amount_received
             then replace(to_char(report.amount_due-report.discount_amount-report.amount_received, 'FM999G999G990D00'), '.00', '') || ' ' || report.currency || ' left.'
           else 'Fully paid.'
         end,
    new.recorded_by,
    'MedBank'
  );
  return new;
end;
$$;

-- Last defined in 20261204200000_course_term_payment_proofs.sql
create or replace function private.notify_owner_on_payment_proof_rejected()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  report public.course_term_reports;
begin
  if new.status <> 'rejected' or old.status = 'rejected' or new.owner_id is null then
    return new;
  end if;
  select * into report from public.course_term_reports where id = new.report_id;
  insert into public.notifications (
    external_id, recipient_user_id, title, message, created_by, created_by_name
  ) values (
    'course-term-proof-rejected::' || new.id::text,
    new.owner_id,
    'Payment not confirmed: ' || report.course_name,
    coalesce(rtrim(nullif(btrim(new.review_note), ''), '. ') || '. ', '')
      || 'Please send it again.',
    new.reviewed_by,
    'MedBank'
  );
  return new;
end;
$$;

-- Last defined in 20261204200000_course_term_payment_proofs.sql
create or replace function private.notify_admins_on_payment_proof()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  report public.course_term_reports;
  lecturer text;
begin
  if new.status <> 'pending' then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.submitted_at = old.submitted_at then
    return new;
  end if;
  begin
    select * into report from public.course_term_reports where id = new.report_id;
    select full_name into lecturer from public.profiles where id = new.owner_id;
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    )
    select
      'course-term-proof::' || new.id::text || '::'
        || gen_random_uuid()::text || '::' || admin_id::text,
      admin_id,
      'Payment to confirm: ' || report.course_name,
      coalesce(lecturer, 'The lecturer') || ' sent '
        || replace(to_char(new.amount, 'FM999G999G990D00'), '.00', '') || ' ' || report.currency || '.',
      new.owner_id,
      'MedBank'
    from private.course_payment_admin_ids() as admin_id;
  exception when others then
    raise warning 'payment proof alert failed: %', sqlerrm;
  end;
  return new;
end;
$$;

-- Last defined in 20261023120000_question_reports.sql
create or replace function private.notify_question_reporters()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  stem text;
begin
  if old.status <> 'open' or new.status = 'open' then
    return new;
  end if;

  select left(regexp_replace(q.stem, '\s+', ' ', 'g'), 80)
         || case when char_length(q.stem) > 80 then '…' else '' end
    into stem
  from public.questions q
  where q.id = new.question_id;

  insert into public.notifications (
    external_id, recipient_user_id, title, message, created_by_name
  )
  values (
    'question-report-closed::' || new.id::text,
    new.reporter_id,
    case new.status
      when 'resolved' then 'Question fixed'
      else 'Question is correct'
    end,
    'You reported: "' || coalesce(stem, '') || '"'
    || coalesce(' Note: ' || nullif(btrim(new.resolution_note), ''), ''),
    'MedBank'
  )
  on conflict do nothing;

  return new;
end;
$$;

-- Last defined in 20261117130000_hide_reported_questions.sql
create or replace function public.report_question(
  p_question_id uuid,
  p_reason text,
  p_note text default null,
  p_suggested_choice_label text default null,
  p_source text default 'app'
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  actor uuid := (select auth.uid());
  q public.questions%rowtype;
  existing_id uuid;
  report_id uuid;
  today_count integer;
  reporters_before integer;
  reporters_after integer;
  answerers integer;
  level_before text;
  level_after text;
  first_open timestamptz;
  clean_note text := nullif(btrim(coalesce(p_note, '')), '');
  clean_label text := nullif(upper(btrim(coalesce(p_suggested_choice_label, ''))), '');
begin
  if actor is null then
    raise exception 'Sign in to report a question.' using errcode = '42501';
  end if;
  if not private.can_current_user_access_mcq() then
    raise exception 'Your account cannot open the MCQ Bank.' using errcode = '42501';
  end if;

  select id into existing_id
  from public.question_reports
  where question_id = p_question_id and reporter_id = actor and status = 'open';

  -- A question hidden by reports is a draft; its reporters can still edit
  -- their own report, nobody else can see it to report it.
  select * into q from public.questions where id = p_question_id;
  if not found
     or not (q.status = 'published'
             or (existing_id is not null and q.status = 'draft'))
     or not (private.is_admin_user()
             or private.can_current_user_access_question(q.course_id, q.topic_id)) then
    raise exception 'Question not found.' using errcode = 'P0002';
  end if;

  if clean_label is not null and not exists (
    select 1 from public.question_choices c
    where c.question_id = p_question_id and upper(c.choice_label) = clean_label
  ) then
    clean_label := null;
  end if;

  if existing_id is null then
    select count(*) into today_count
    from public.question_reports
    where reporter_id = actor and created_at > now() - interval '24 hours';
    if today_count >= 30 then
      raise exception 'You have sent a lot of reports today. Try again tomorrow.'
        using errcode = 'P0001', hint = 'rate_limited';
    end if;
  end if;

  select count(*) into reporters_before
  from public.question_reports
  where question_id = p_question_id and status = 'open';

  if existing_id is null then
    insert into public.question_reports (
      question_id, reporter_id, reason, note, suggested_choice_label, source
    )
    values (
      p_question_id, actor, p_reason, clean_note, clean_label,
      case when p_source = 'website' then 'website' else 'app' end
    )
    returning id into report_id;
  else
    update public.question_reports
    set reason = p_reason,
        note = clean_note,
        suggested_choice_label = clean_label,
        updated_at = now()
    where id = existing_id
    returning id into report_id;
  end if;

  -- Hide the question from every student until an admin revises it.
  if q.status = 'published' then
    insert into private.question_report_holds (question_id)
    values (p_question_id)
    on conflict (question_id) do nothing;
    update public.questions set status = 'draft' where id = p_question_id;
  end if;

  reporters_after := reporters_before + case when existing_id is null then 1 else 0 end;
  answerers := private.question_answerer_count(p_question_id);
  level_before := private.question_report_level(reporters_before, answerers);
  level_after := private.question_report_level(reporters_after, answerers);

  if level_after = 'urgent' and level_before <> 'urgent' then
    select min(created_at) into first_open
    from public.question_reports
    where question_id = p_question_id and status = 'open';

    -- The alert is best-effort: a failure here never loses the report.
    begin
      insert into public.notifications (
        external_id, recipient_user_id, title, message, created_by_name
      )
      select
        'question-report-urgent::' || p_question_id::text || '::'
          || extract(epoch from first_open)::bigint::text || '::' || admin_id::text,
        admin_id,
        'Question needs review',
        reporters_after || ' students reported: "'
          || left(regexp_replace(q.stem, '\s+', ' ', 'g'), 90)
          || case when char_length(q.stem) > 90 then '…' else '' end
          || '"',
        'MedBank'
      from private.question_report_admin_ids() as admin_id
      where not exists (
        select 1 from public.notifications n
        where n.external_id = 'question-report-urgent::' || p_question_id::text || '::'
          || extract(epoch from first_open)::bigint::text || '::' || admin_id::text
      );
    exception when others then
      raise warning 'question report alert failed: %', sqlerrm;
    end;
  end if;

  return jsonb_build_object(
    'id', report_id,
    'status', case when existing_id is null then 'created' else 'updated' end
  );
end;
$$;

-- Last defined in 20261116090000_mcq_programs.sql
create or replace function private.dispatch_mcq_weekly_winner_notifications(
  p_week_start timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  is_enabled boolean := true;
  current_wk_start timestamptz := private.leaderboard_week_start();
  target_wk_start timestamptz;
  target_wk_end timestamptz;
  start_cairo date;
  end_cairo date;
  week_key text;
  inserted_count integer := 0;
begin
  select coalesce((payload ->> 'enabled')::boolean, true)
  into is_enabled
  from public.app_state
  where storage_key = 'g:weekly_winner_notifications';

  if coalesce(is_enabled, true) is false then
    return 0;
  end if;

  if p_week_start is null then
    target_wk_start := (current_wk_start at time zone 'Africa/Cairo' - interval '7 days')
      at time zone 'Africa/Cairo';
  else
    target_wk_start := private.leaderboard_week_start_for(p_week_start);
  end if;

  if target_wk_start is null or target_wk_start >= current_wk_start then
    return 0;
  end if;

  target_wk_end := (target_wk_start at time zone 'Africa/Cairo' + interval '7 days')
    at time zone 'Africa/Cairo';
  start_cairo := (target_wk_start at time zone 'Africa/Cairo')::date;
  end_cairo := (target_wk_end at time zone 'Africa/Cairo')::date - 1;
  week_key := to_char(start_cairo, 'YYYY-MM-DD');
  with cohort as (
    select
      p.id,
      p.university_id,
      lower(trim(coalesce(p.college, ''))) as college,
      p.academic_year
    from public.profiles p
    where p.role::text = 'student'
      and p.approved
      and p.mcq_access_enabled
      and p.university_id is not null
      and nullif(trim(coalesce(p.college, '')), '') is not null
      and p.academic_year is not null
      and private.is_mcq_eligible(p.role, p.university_id, p.college)
  ),
  scored as (
    select
      a.user_id,
      c.university_id,
      c.college,
      c.academic_year,
      count(*)::integer as points
    from public.mcq_correct_answers a
    join cohort c on c.id = a.user_id
    where a.first_correct_at >= target_wk_start
      and a.first_correct_at < target_wk_end
    group by a.user_id, c.university_id, c.college, c.academic_year
  ),
  ranked as (
    select
      s.user_id,
      s.academic_year,
      s.points,
      rank() over (
        partition by s.university_id, s.college, s.academic_year
        order by s.points desc
      )::integer as rnk
    from scored s
    where s.points > 0
  ),
  winners as (
    select
      r.user_id,
      r.academic_year,
      r.points,
      r.rnk,
      'mcq-weekly-winner::' || week_key || '::' || r.user_id::text as external_id
    from ranked r
    where r.rnk between 1 and 3
  )
  insert into public.notifications (
    external_id,
    recipient_user_id,
    title,
    message,
    target_route,
    created_by_name
  )
  select
    w.external_id,
    w.user_id,
    'You finished #' || w.rnk || ' last week',
    w.points || case when w.points = 1 then ' point' else ' points' end
      || ' in Year ' || w.academic_year || '. Contact MedBank for your prize.',
    'dashboard',
    'MedBank'
  from winners w
  where not exists (
    select 1
    from public.notifications n
    where n.external_id = w.external_id
  );

  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;
