-- At "End of course" an admin can count the lecturer's paid invoices
-- (owner request 2026-12-10): MedBank's fee on activated students, already
-- paid during the course, is taken off what the course report asks for.
--
-- The admin chooses whether any count and which. What they come to is taken
-- off the report's amount_due when the report is made, and kept in
-- invoice_credit to show the lecturer; the amount before is in
-- stats.amount_before_invoices. Taking it off amount_due keeps every
-- existing rule (payment status, discounts, proofs, notices) unchanged. An
-- invoice counts in one report at most (creator_invoices.credited_report_id).

alter table public.course_term_reports
  add column if not exists invoice_credit numeric not null default 0
    check (invoice_credit >= 0);

alter table public.creator_invoices
  add column if not exists credited_report_id uuid
    references public.course_term_reports(id) on delete set null;
create index if not exists creator_invoices_credited_report_idx
  on public.creator_invoices (credited_report_id)
  where credited_report_id is not null;

-- A second parameter, defaulted, so the call older builds make still works.
drop function if exists public.admin_end_course_term(uuid);
create function public.admin_end_course_term(
  p_course_id uuid,
  p_invoice_ids uuid[] default null
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  actor uuid := (select auth.uid());
  course public.platform_courses;
  settings public.course_billing_settings;
  stats jsonb;
  price numeric;
  used integer;
  paid integer;
  report_id uuid;
  next_term integer;
  previous_end timestamptz;
  students_removed integer;
  coupons_stopped integer;
  orders_closed integer;
  back_to_draft boolean;
  gross numeric;
  credit numeric := 0;
  wanted integer := 0;
  found_count integer := 0;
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
  paid := (stats ->> 'orders_approved')::integer;

  -- Paid invoices the admin chose to count are taken off this report. Each
  -- must be this lecturer's, paid, and not already counted in another one.
  wanted := coalesce(cardinality(p_invoice_ids), 0);
  if wanted > 0 then
    perform 1 from public.creator_invoices
    where id = any(p_invoice_ids) for update;
    select count(*), coalesce(sum(amount), 0) into found_count, credit
    from public.creator_invoices
    where id = any(p_invoice_ids)
      and creator_id = course.owner_id
      and status = 'paid'
      and credited_report_id is null;
    if found_count <> (select count(distinct x) from unnest(p_invoice_ids) x) then
      raise exception 'INVOICE_NOT_CREDITABLE' using errcode = '22023';
    end if;
  end if;
  gross := round((used + paid) * price, 2);
  -- Never below zero: the rest of an invoice is not carried over.
  credit := least(round(credit, 2), gross);
  -- Nothing billed: nothing to take off, and the invoices stay free to
  -- count in a later report.
  if credit = 0 then
    wanted := 0;
  end if;

  select coalesce(max(term_number), 0) + 1, max(ended_at)
    into next_term, previous_end
  from public.course_term_reports where course_id = p_course_id;

  -- 1. Back to a draft, which also unpublishes it. The lecturer submits it and
  -- an admin approves it again before it can be sold. Only a creator can
  -- submit, so a course with no creator behind it keeps its approval.
  back_to_draft := exists (
    select 1 from public.profiles p
    where p.id = course.owner_id and p.role = 'creator'
  );
  if back_to_draft then
    update public.platform_courses
    set is_published = false,
        review_status = 'draft',
        submitted_at = null,
        reviewed_by = null,
        reviewed_at = null,
        review_note = null
    where id = p_course_id;
  else
    update public.platform_courses
    set is_published = false
    where id = p_course_id and is_published is true;
  end if;

  -- 2. Nobody keeps access to the course.
  delete from public.platform_course_module_entitlements where course_id = p_course_id;
  delete from public.platform_course_enrollments where course_id = p_course_id;
  get diagnostics students_removed = row_count;
  delete from public.course_device_bindings where course_id = p_course_id;

  -- 3. Unused coupons stop working, and payments still waiting are closed.
  update public.platform_course_coupons
  set is_enabled = false, disabled_by = actor, disabled_at = now()
  where course_id = p_course_id
    and term_report_id is null
    and redeemed_at is null
    and is_enabled is true;
  get diagnostics coupons_stopped = row_count;

  update public.course_orders
  set status = 'expired', reviewed_at = now(), reviewed_by = actor,
      review_note = 'COURSE_ENDED'
  where course_id = p_course_id and status = 'pending';
  get diagnostics orders_closed = row_count;

  stats := stats || jsonb_build_object(
    'students_removed', students_removed,
    'coupons_stopped', coupons_stopped,
    'orders_closed', orders_closed,
    'was_published', course.is_published,
    'back_to_draft', back_to_draft,
    'amount_before_invoices', gross,
    'invoices_counted', wanted
  );

  insert into public.course_term_reports (
    course_id, owner_id, term_number, course_name, term_started_at,
    ended_by, stats, coupons_used, orders_approved, coupon_price, currency,
    amount_due, invoice_credit, instapay_link
  ) values (
    p_course_id, course.owner_id, next_term, course.course_name,
    coalesce(previous_end, (stats ->> 'first_coupon_at')::timestamptz, course.created_at),
    actor, stats, used, paid, price, coalesce(settings.currency, 'EGP'),
    gross - credit, credit, settings.instapay_link
  )
  returning id into report_id;

  -- The live numbers start again from zero.
  update public.platform_course_coupons
  set term_report_id = report_id
  where course_id = p_course_id and term_report_id is null;
  update public.course_orders
  set term_report_id = report_id
  where course_id = p_course_id and term_report_id is null;
  if wanted > 0 then
    update public.creator_invoices
    set credited_report_id = report_id, updated_at = now()
    where id = any(p_invoice_ids);
  end if;

  return jsonb_build_object('ok', true, 'report_id', report_id);
end;
$$
;
revoke all on function public.admin_end_course_term(uuid, uuid[]) from public, anon;
grant execute on function public.admin_end_course_term(uuid, uuid[]) to authenticated;

-- Once counted in a report, an invoice stays paid and stays put: marking it
-- unpaid or deleting it would leave the report's amount wrong.
create or replace function private.creator_invoice_keep_counted()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.credited_report_id is not null
     and exists (select 1 from public.course_term_reports where id = old.credited_report_id)
     and (tg_op = 'DELETE' or new.status <> 'paid') then
    raise exception 'INVOICE_COUNTED' using errcode = '23514',
      hint = 'This invoice was taken off a course report.';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
revoke all on function private.creator_invoice_keep_counted() from public;

drop trigger if exists creator_invoices_keep_counted on public.creator_invoices;
create trigger creator_invoices_keep_counted
  before update of status or delete on public.creator_invoices
  for each row execute function private.creator_invoice_keep_counted();
