-- End of course (end of semester) for video courses, owner request 2026-12-04.
--
-- One admin action closes a course's term:
--   1. the course is unpublished (whoever published it),
--   2. every student loses access: enrollments, module entitlements and the
--      device bindings of the course are removed,
--   3. every unused coupon of the term is switched off,
-- and a report is written for the course's lecturer: the term's numbers and
-- what they owe MedBank, which is the coupons students USED this term times
-- the price per coupon (owner decision: used coupons only). The price is the
-- course's own price if an admin set one, otherwise the default price.
--
-- The report keeps the term's numbers; the live numbers start again from zero
-- because every coupon of the closed term is stamped with the report
-- (`platform_course_coupons.term_report_id`) and the stats only count coupons
-- with no report. The lecturer can then publish and sell again.
--
-- The InstaPay link and the price are copied into the report when it is
-- written, so changing them later changes new reports only.
--
-- An admin records what was paid (all of it, or a part) as payments; a report
-- is unpaid, partly paid or paid from their sum. The lecturer is notified when
-- the course is ended and when a payment is recorded. Those notifications are
-- written by triggers, so the admin's messaging permission is not needed.

-- ─── Settings: default price per coupon, currency, InstaPay link ───────────

create table if not exists public.course_billing_settings (
  id boolean primary key default true check (id),
  default_coupon_price numeric(12, 2) not null default 0
    check (default_coupon_price >= 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  instapay_link text check (
    instapay_link is null or instapay_link ~* '^https?://[^\s]+$'
  ),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);
insert into public.course_billing_settings (id) values (true)
on conflict (id) do nothing;

alter table public.course_billing_settings enable row level security;
revoke all on public.course_billing_settings from anon;
grant select, update on public.course_billing_settings to authenticated;

drop policy if exists course_billing_settings_admin_read on public.course_billing_settings;
create policy course_billing_settings_admin_read on public.course_billing_settings
  for select to authenticated using ((select private.is_admin_user()));
drop policy if exists course_billing_settings_admin_write on public.course_billing_settings;
create policy course_billing_settings_admin_write on public.course_billing_settings
  for update to authenticated
  using ((select private.admin_has_area('video_courses')))
  with check ((select private.admin_has_area('video_courses')));

-- A course's own price per coupon, when it differs from the default. Kept off
-- platform_courses so a lecturer, who may edit their course, cannot set it.
create table if not exists public.course_billing_overrides (
  course_id uuid primary key references public.platform_courses(id) on delete cascade,
  coupon_price numeric(12, 2) not null check (coupon_price >= 0),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);

alter table public.course_billing_overrides enable row level security;
revoke all on public.course_billing_overrides from anon;
grant select, insert, update, delete on public.course_billing_overrides to authenticated;

drop policy if exists course_billing_overrides_admin_read on public.course_billing_overrides;
create policy course_billing_overrides_admin_read on public.course_billing_overrides
  for select to authenticated using ((select private.is_admin_user()));
drop policy if exists course_billing_overrides_admin_write on public.course_billing_overrides;
create policy course_billing_overrides_admin_write on public.course_billing_overrides
  for all to authenticated
  using ((select private.admin_has_area('video_courses')))
  with check ((select private.admin_has_area('video_courses')));

-- ─── Reports ────────────────────────────────────────────────────────────────

create table if not exists public.course_term_reports (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.platform_courses(id) on delete cascade,
  -- The lecturer the report is for: the course's owner when it was ended.
  owner_id uuid references public.profiles(id) on delete set null,
  term_number integer not null,
  course_name text not null,
  term_started_at timestamptz,
  ended_at timestamptz not null default now(),
  ended_by uuid references public.profiles(id) on delete set null,
  stats jsonb not null default '{}'::jsonb,
  coupons_used integer not null check (coupons_used >= 0),
  coupon_price numeric(12, 2) not null check (coupon_price >= 0),
  currency text not null,
  amount_due numeric(12, 2) not null check (amount_due >= 0),
  amount_received numeric(12, 2) not null default 0 check (amount_received >= 0),
  instapay_link text,
  payment_status text generated always as (
    case
      when amount_received >= amount_due then 'paid'
      when amount_received > 0 then 'partial'
      else 'unpaid'
    end
  ) stored,
  updated_at timestamptz not null default now(),
  constraint course_term_reports_term_key unique (course_id, term_number)
);
create index if not exists course_term_reports_owner_idx
  on public.course_term_reports (owner_id, ended_at desc);
create index if not exists course_term_reports_status_idx
  on public.course_term_reports (payment_status, ended_at desc);

alter table public.course_term_reports enable row level security;
revoke all on public.course_term_reports from anon;
grant select on public.course_term_reports to authenticated;

-- The lecturer reads their own reports; admins read all. Nobody writes them
-- directly: the functions below do.
drop policy if exists course_term_reports_read on public.course_term_reports;
create policy course_term_reports_read on public.course_term_reports
  for select to authenticated using (
    owner_id = (select auth.uid()) or (select private.is_admin_user())
  );

create table if not exists public.course_term_payments (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.course_term_reports(id) on delete cascade,
  amount numeric(12, 2) not null check (amount > 0),
  note text check (note is null or char_length(note) <= 500),
  recorded_by uuid references public.profiles(id) on delete set null,
  recorded_at timestamptz not null default now()
);
create index if not exists course_term_payments_report_idx
  on public.course_term_payments (report_id, recorded_at);

alter table public.course_term_payments enable row level security;
revoke all on public.course_term_payments from anon;
grant select on public.course_term_payments to authenticated;

drop policy if exists course_term_payments_read on public.course_term_payments;
create policy course_term_payments_read on public.course_term_payments
  for select to authenticated using (
    (select private.is_admin_user())
    or exists (
      select 1 from public.course_term_reports r
      where r.id = report_id and r.owner_id = (select auth.uid())
    )
  );

-- The coupons of a closed term point at its report; the live term is the
-- coupons that point at nothing.
alter table public.platform_course_coupons
  add column if not exists term_report_id uuid
    references public.course_term_reports(id) on delete set null;
create index if not exists platform_course_coupons_term_idx
  on public.platform_course_coupons (course_id) where term_report_id is null;

-- ─── The term's numbers ─────────────────────────────────────────────────────

create or replace function private.course_term_stats(p_course_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with term_coupons as (
    select c.* from public.platform_course_coupons c
    where c.course_id = p_course_id and c.term_report_id is null
  ), enrolled as (
    select e.* from public.platform_course_enrollments e
    where e.course_id = p_course_id
  )
  select jsonb_build_object(
    'students', (select count(distinct user_id) from enrolled),
    'students_full', (select count(distinct user_id) from enrolled where access_scope = 'full'),
    'students_partial', (select count(distinct user_id) from enrolled where access_scope <> 'full'),
    'students_by_coupon', (select count(distinct user_id) from enrolled where access_source = 'coupon'),
    'coupons_generated', (select count(*) from term_coupons),
    'coupons_used', (select count(*) from term_coupons where redeemed_at is not null),
    'coupons_used_full', (
      select count(*) from term_coupons
      where redeemed_at is not null and coupon_type = 'full_course'
    ),
    'coupons_used_module', (
      select count(*) from term_coupons
      where redeemed_at is not null and coupon_type = 'module_access'
    ),
    'coupons_unused', (
      select count(*) from term_coupons
      where redeemed_at is null and is_enabled is true
        and (expires_at is null or expires_at > now())
    ),
    'coupons_expired_or_off', (
      select count(*) from term_coupons
      where redeemed_at is null
        and (is_enabled is false or (expires_at is not null and expires_at <= now()))
    ),
    'first_coupon_at', (select min(created_at) from term_coupons),
    'last_redeemed_at', (select max(redeemed_at) from term_coupons),
    'watched_seconds', (
      select coalesce(sum(lp.watched_seconds), 0)
      from public.platform_lesson_progress lp
      join enrolled en on en.user_id = lp.user_id
      where lp.course_id = p_course_id
    ),
    'lessons_completed', (
      select count(*)
      from public.platform_lesson_progress lp
      join enrolled en on en.user_id = lp.user_id
      where lp.course_id = p_course_id
        and (lp.status = 'completed' or lp.progress_percent >= 100)
    ),
    'published_lessons', (
      select count(*) from public.platform_course_lessons l
      where l.course_id = p_course_id and l.is_published is true
    )
  );
$$;
revoke all on function private.course_term_stats(uuid) from public;

create or replace function private.course_coupon_price(p_course_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select o.coupon_price from public.course_billing_overrides o where o.course_id = p_course_id),
    (select s.default_coupon_price from public.course_billing_settings s where s.id),
    0
  );
$$;
revoke all on function private.course_coupon_price(uuid) from public;

-- What ending the course now would do, for the admin's confirmation.
create or replace function public.admin_preview_course_term(p_course_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  stats jsonb;
  price numeric;
  settings public.course_billing_settings;
begin
  if (select auth.uid()) is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  if not exists (select 1 from public.platform_courses where id = p_course_id) then
    raise exception 'COURSE_NOT_FOUND' using errcode = 'P0002';
  end if;

  stats := private.course_term_stats(p_course_id);
  price := private.course_coupon_price(p_course_id);
  select * into settings from public.course_billing_settings where id;

  return jsonb_build_object(
    'course_id', p_course_id,
    'stats', stats,
    'coupons_used', (stats ->> 'coupons_used')::integer,
    'coupon_price', price,
    'has_own_price', exists (
      select 1 from public.course_billing_overrides where course_id = p_course_id
    ),
    'currency', coalesce(settings.currency, 'EGP'),
    'amount_due', round((stats ->> 'coupons_used')::numeric * price, 2),
    'instapay_link', settings.instapay_link,
    'is_published', (select is_published from public.platform_courses where id = p_course_id)
  );
end;
$$;
revoke all on function public.admin_preview_course_term(uuid) from public, anon;
grant execute on function public.admin_preview_course_term(uuid) to authenticated;

-- ─── End of course ──────────────────────────────────────────────────────────

create or replace function public.admin_end_course_term(p_course_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  course public.platform_courses;
  settings public.course_billing_settings;
  stats jsonb;
  price numeric;
  used integer;
  report_id uuid;
  next_term integer;
  previous_end timestamptz;
  students_removed integer;
  coupons_stopped integer;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  -- One end at a time per course.
  select * into course from public.platform_courses where id = p_course_id for update;
  if not found then
    raise exception 'COURSE_NOT_FOUND' using errcode = 'P0002';
  end if;

  select * into settings from public.course_billing_settings where id;
  stats := private.course_term_stats(p_course_id);
  price := private.course_coupon_price(p_course_id);
  used := (stats ->> 'coupons_used')::integer;

  select coalesce(max(term_number), 0) + 1, max(ended_at)
    into next_term, previous_end
  from public.course_term_reports where course_id = p_course_id;

  -- 1. Unpublish.
  update public.platform_courses
  set is_published = false
  where id = p_course_id and is_published is true;

  -- 2. Nobody keeps access to the course.
  delete from public.platform_course_module_entitlements where course_id = p_course_id;
  delete from public.platform_course_enrollments where course_id = p_course_id;
  get diagnostics students_removed = row_count;
  delete from public.course_device_bindings where course_id = p_course_id;

  -- 3. Unused coupons stop working.
  update public.platform_course_coupons
  set is_enabled = false, disabled_by = actor, disabled_at = now()
  where course_id = p_course_id
    and term_report_id is null
    and redeemed_at is null
    and is_enabled is true;
  get diagnostics coupons_stopped = row_count;

  stats := stats || jsonb_build_object(
    'students_removed', students_removed,
    'coupons_stopped', coupons_stopped,
    'was_published', course.is_published
  );

  insert into public.course_term_reports (
    course_id, owner_id, term_number, course_name, term_started_at,
    ended_by, stats, coupons_used, coupon_price, currency, amount_due,
    instapay_link
  ) values (
    p_course_id, course.owner_id, next_term, course.course_name,
    coalesce(previous_end, (stats ->> 'first_coupon_at')::timestamptz, course.created_at),
    actor, stats, used, price, coalesce(settings.currency, 'EGP'),
    round(used * price, 2), settings.instapay_link
  )
  returning id into report_id;

  -- The live numbers start again from zero.
  update public.platform_course_coupons
  set term_report_id = report_id
  where course_id = p_course_id and term_report_id is null;

  return jsonb_build_object('ok', true, 'report_id', report_id);
end;
$$;
revoke all on function public.admin_end_course_term(uuid) from public, anon;
grant execute on function public.admin_end_course_term(uuid) to authenticated;

-- ─── Payments ───────────────────────────────────────────────────────────────

-- p_amount null = everything still owed.
create or replace function public.admin_record_course_term_payment(
  p_report_id uuid,
  p_amount numeric default null,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  report public.course_term_reports;
  remaining numeric;
  amount numeric;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into report from public.course_term_reports where id = p_report_id for update;
  if not found then
    raise exception 'REPORT_NOT_FOUND' using errcode = 'P0002';
  end if;

  remaining := greatest(report.amount_due - report.amount_received, 0);
  amount := round(coalesce(p_amount, remaining), 2);
  if amount <= 0 then
    raise exception 'NOTHING_OWED' using errcode = '22023';
  end if;
  if amount > remaining then
    raise exception 'MORE_THAN_OWED' using errcode = '22023';
  end if;

  insert into public.course_term_payments (report_id, amount, note, recorded_by)
  values (p_report_id, amount, nullif(btrim(p_note), ''), actor);

  update public.course_term_reports
  set amount_received = amount_received + amount, updated_at = now()
  where id = p_report_id;

  return jsonb_build_object('ok', true, 'amount', amount);
end;
$$;
revoke all on function public.admin_record_course_term_payment(uuid, numeric, text) from public, anon;
grant execute on function public.admin_record_course_term_payment(uuid, numeric, text) to authenticated;

-- Undo a payment recorded by mistake.
create or replace function public.admin_delete_course_term_payment(p_payment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  payment public.course_term_payments;
begin
  if (select auth.uid()) is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  delete from public.course_term_payments where id = p_payment_id returning * into payment;
  if not found then
    raise exception 'PAYMENT_NOT_FOUND' using errcode = 'P0002';
  end if;

  update public.course_term_reports
  set amount_received = greatest(amount_received - payment.amount, 0), updated_at = now()
  where id = payment.report_id;

  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.admin_delete_course_term_payment(uuid) from public, anon;
grant execute on function public.admin_delete_course_term_payment(uuid) to authenticated;

-- ─── Notifications to the lecturer ──────────────────────────────────────────
-- Written from triggers (depth 2), so the notifications admin-permission guard
-- lets them through: the lecturer is told whatever the admin's areas are.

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
    'End of course: ' || new.course_name,
    'The course was unpublished, students no longer have access and unused coupons were stopped. '
      || new.coupons_used || ' coupons were used this term'
      || case when new.amount_due > 0
           then ', so the amount due is ' || to_char(new.amount_due, 'FM999G999G990D00') || ' ' || new.currency
                || '. Open the report to pay with InstaPay.'
           else '. Nothing is due.'
         end,
    new.ended_by,
    'MedBank'
  );
  return new;
end;
$$;

drop trigger if exists course_term_reports_notify_owner on public.course_term_reports;
create trigger course_term_reports_notify_owner
  after insert on public.course_term_reports
  for each row execute function private.notify_owner_on_course_term_report();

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
    'We received ' || to_char(new.amount, 'FM999G999G990D00') || ' ' || report.currency
      || '. Received so far: ' || to_char(report.amount_received, 'FM999G999G990D00')
      || ' of ' || to_char(report.amount_due, 'FM999G999G990D00') || ' ' || report.currency || '.',
    new.recorded_by,
    'MedBank'
  );
  return new;
end;
$$;

-- AFTER the report's total has been updated by the same function call, so the
-- message states the new total: the function updates the report after the
-- insert, hence a deferred constraint trigger.
drop trigger if exists course_term_payments_notify_owner on public.course_term_payments;
create constraint trigger course_term_payments_notify_owner
  after insert on public.course_term_payments
  deferrable initially deferred
  for each row execute function private.notify_owner_on_course_term_payment();

-- ─── Live stats count the current term only ─────────────────────────────────

create or replace function public.creator_get_course_stats(p_course_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  result jsonb;
begin
  if not (private.is_admin_user() or private.owns_platform_course(p_course_id)) then
    raise exception 'Not allowed.' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'course_id', p_course_id,
    'students', (
      select count(distinct e.user_id)
      from public.platform_course_enrollments e
      where e.course_id = p_course_id
    ),
    'students_full', (
      select count(distinct e.user_id)
      from public.platform_course_enrollments e
      where e.course_id = p_course_id and e.access_scope = 'full'
    ),
    'students_partial', (
      select count(distinct e.user_id)
      from public.platform_course_enrollments e
      where e.course_id = p_course_id and e.access_scope <> 'full'
    ),
    'pending_requests', (
      select count(*)
      from public.platform_course_enrollment_requests r
      where r.course_id = p_course_id and r.status = 'pending'
    ),
    'modules', (
      select count(*) from public.platform_course_modules m where m.course_id = p_course_id
    ),
    'lessons', (
      select count(*) from public.platform_course_lessons l where l.course_id = p_course_id
    ),
    'published_lessons', (
      select count(*)
      from public.platform_course_lessons l
      where l.course_id = p_course_id and l.is_published is true
    ),
    'materials', (
      select count(*) from public.platform_course_resources r where r.course_id = p_course_id
    ),
    'coupons', (
      select jsonb_build_object(
        'total', count(*),
        'full_course', count(*) filter (where c.coupon_type = 'full_course'),
        'module_access', count(*) filter (where c.coupon_type = 'module_access'),
        'redeemed', count(*) filter (where c.redeemed_at is not null),
        'unused', count(*) filter (
          where c.redeemed_at is null
            and c.is_enabled is true
            and (c.expires_at is null or c.expires_at > now())
        ),
        'expired', count(*) filter (
          where c.redeemed_at is null
            and c.expires_at is not null
            and c.expires_at <= now()
        ),
        'disabled', count(*) filter (where c.redeemed_at is null and c.is_enabled is false),
        'redemption_rate', case
          when count(*) = 0 then 0
          else round((count(*) filter (where c.redeemed_at is not null))::numeric * 100 / count(*), 1)
        end
      )
      from public.platform_course_coupons c
      where c.course_id = p_course_id and c.term_report_id is null
    )
  )
  into result;

  return result;
end;
$function$;
