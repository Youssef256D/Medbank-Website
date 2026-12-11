-- An invoice is for one course (owner request 2026-12-10): when an admin
-- issues one they pick the lecturer, then one of that lecturer's courses.
-- The activated students are counted in that course alone, and the fee per
-- student starts from the course's own price (course_billing_overrides) or
-- the admin-wide default (course_billing_settings), both read by the app.
--
-- Invoices issued before this have no course and keep none.

begin;

alter table public.creator_invoices
  add column if not exists course_id uuid
    references public.platform_courses(id) on delete set null;
create index if not exists creator_invoices_course_idx
  on public.creator_invoices (course_id)
  where course_id is not null;

-- ─── Counting: one course, or every course of the lecturer ─────────────────

drop function if exists public.admin_count_creator_activations(uuid, date, date);
create or replace function public.admin_count_creator_activations(
  p_creator_id uuid,
  p_from date,
  p_to date,
  p_course_id uuid default null
)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result integer;
begin
  if (select auth.uid()) is null or not (select private.is_admin_user()) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'INVALID_PERIOD' using errcode = '22023';
  end if;

  with courses as (
    select c.id from public.platform_courses c
    where c.owner_id = p_creator_id
      and (p_course_id is null or c.id = p_course_id)
  ), activations as (
    select e.course_id, e.user_id
    from public.platform_course_enrollments e
    join courses c on c.id = e.course_id
    where e.assigned_at >= p_from::timestamptz
      and e.assigned_at < (p_to + 1)::timestamptz
    union
    select k.course_id, k.redeemed_by
    from public.platform_course_coupons k
    join courses c on c.id = k.course_id
    where k.redeemed_by is not null
      and k.redeemed_at >= p_from::timestamptz
      and k.redeemed_at < (p_to + 1)::timestamptz
  )
  select count(*) into result from activations;
  return coalesce(result, 0);
end;
$$;
revoke all on function public.admin_count_creator_activations(uuid, date, date, uuid) from public, anon;
grant execute on function public.admin_count_creator_activations(uuid, date, date, uuid) to authenticated;

-- ─── Issuing: the course goes on every installment ─────────────────────────

drop function if exists public.admin_issue_creator_invoice(uuid, integer, numeric, date, date, integer, date, text, text);
create or replace function public.admin_issue_creator_invoice(
  p_creator_id uuid,
  p_student_count integer,
  p_fee_per_student numeric,
  p_period_start date,
  p_period_end date,
  p_installments integer default 1,
  p_first_due date default null,
  p_currency text default null,
  p_note text default null,
  p_course_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  deal uuid := gen_random_uuid();
  total numeric;
  share numeric;
  money text;
  i integer;
  ids uuid[] := '{}';
  new_id uuid;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  if p_student_count is null or p_student_count < 0
     or p_fee_per_student is null or p_fee_per_student < 0 then
    raise exception 'INVALID_AMOUNT' using errcode = '22023';
  end if;
  if p_period_start is null or p_period_end is null or p_period_end < p_period_start then
    raise exception 'INVALID_PERIOD' using errcode = '22023';
  end if;
  if p_installments is null or p_installments < 1 or p_installments > 24 then
    raise exception 'INVALID_INSTALLMENTS' using errcode = '22023';
  end if;
  if p_course_id is not null and not exists (
    select 1 from public.platform_courses c
    where c.id = p_course_id and c.owner_id = p_creator_id
  ) then
    raise exception 'COURSE_NOT_THE_LECTURERS' using errcode = '22023';
  end if;

  money := coalesce(
    nullif(upper(btrim(p_currency)), ''),
    (select a.currency from public.creator_fee_agreements a where a.creator_id = p_creator_id),
    (select s.currency from public.course_billing_settings s where s.id),
    'EGP'
  );
  total := round(p_student_count * p_fee_per_student, 2);
  share := trunc(total / p_installments, 2);

  for i in 1..p_installments loop
    insert into public.creator_invoices (
      creator_id, course_id, deal_id, installment_number, installment_count,
      student_count, fee_per_student, deal_total, amount, currency,
      period_start, period_end, due_date, note, created_by
    ) values (
      p_creator_id, p_course_id, deal, i, p_installments,
      p_student_count, round(p_fee_per_student, 2), total,
      case when i = p_installments then total - share * (p_installments - 1) else share end,
      money, p_period_start, p_period_end,
      case when p_first_due is null then null
           else (p_first_due + make_interval(months => i - 1))::date end,
      nullif(btrim(p_note), ''), actor
    )
    returning id into new_id;
    ids := ids || new_id;
  end loop;

  return jsonb_build_object('deal_id', deal, 'invoice_ids', to_jsonb(ids), 'total', total);
end;
$$;
revoke all on function public.admin_issue_creator_invoice(uuid, integer, numeric, date, date, integer, date, text, text, uuid) from public, anon;
grant execute on function public.admin_issue_creator_invoice(uuid, integer, numeric, date, date, integer, date, text, text, uuid) to authenticated;

-- ─── The lecturer's notice names the course ────────────────────────────────
-- Last defined in 20261210130000_creator_invoice_payment_proofs.sql.

create or replace function private.notify_creator_on_invoice()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  amount_text text := to_char(new.amount, 'FM999G999G990D00') || ' ' || new.currency;
  course_name text;
begin
  if tg_op = 'INSERT' then
    select c.course_name into course_name
    from public.platform_courses c where c.id = new.course_id;
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    ) values (
      'creator-invoice::' || new.id::text,
      new.creator_id,
      'New invoice INV-' || new.invoice_number,
      'MedBank fee for ' || new.student_count || ' activated students'
        || case when course_name is not null then ' in ' || course_name else '' end
        || ' ('
        || to_char(new.period_start, 'DD Mon YYYY') || ' – '
        || to_char(new.period_end, 'DD Mon YYYY') || '): ' || amount_text
        || case when new.installment_count > 1
             then ', installment ' || new.installment_number || ' of ' || new.installment_count
             else '' end
        || case when new.due_date is not null
             then ', due ' || to_char(new.due_date, 'DD Mon YYYY') else '' end
        || '. You can see it in Creator Studio → Invoices.',
      new.created_by,
      'MedBank'
    );
  elsif new.status = 'paid' and old.status <> 'paid' then
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    ) values (
      'creator-invoice-paid::' || new.id::text || '::' || extract(epoch from new.paid_at)::bigint,
      new.creator_id,
      'Invoice INV-' || new.invoice_number || ' paid',
      'We received ' || amount_text || '. Thank you.',
      new.paid_by,
      'MedBank'
    );
  end if;
  return new;
end;
$$;
revoke all on function private.notify_creator_on_invoice() from public;

commit;
