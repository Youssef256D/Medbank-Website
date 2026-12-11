-- Creator invoices (owner request 2026-12-09).
--
-- An admin issues a lecturer a payment order for MedBank's fee on the
-- students they activated: the fee is agreed per lecturer, per activated
-- student. Each order is saved as an invoice on the lecturer's account. One
-- deal may be split into installments: one invoice per installment, grouped
-- by `deal_id`.
--
-- This sits beside the end-of-term reports (`course_term_reports`, a bill per
-- used coupon written when a course is ended); neither touches the other, and
-- nothing here reads or changes coupons.
--
-- Who can do what (RLS):
--   * a lecturer reads their own agreement and their own invoices, nothing else;
--   * an admin reads everything;
--   * only an admin with the video-courses area creates, updates or deletes.

begin;

-- ─── The agreed fee, per lecturer ───────────────────────────────────────────

create table if not exists public.creator_fee_agreements (
  creator_id uuid primary key references public.profiles(id) on delete cascade,
  fee_per_student numeric(12, 2) not null check (fee_per_student >= 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  note text check (note is null or char_length(note) <= 500),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);

alter table public.creator_fee_agreements enable row level security;
revoke all on public.creator_fee_agreements from anon;
grant select, insert, update, delete on public.creator_fee_agreements to authenticated;

drop policy if exists creator_fee_agreements_read on public.creator_fee_agreements;
create policy creator_fee_agreements_read on public.creator_fee_agreements
  for select to authenticated using (
    creator_id = (select auth.uid()) or (select private.is_admin_user())
  );

drop policy if exists creator_fee_agreements_admin_insert on public.creator_fee_agreements;
create policy creator_fee_agreements_admin_insert on public.creator_fee_agreements
  for insert to authenticated
  with check ((select private.admin_has_area('video_courses')));

drop policy if exists creator_fee_agreements_admin_update on public.creator_fee_agreements;
create policy creator_fee_agreements_admin_update on public.creator_fee_agreements
  for update to authenticated
  using ((select private.admin_has_area('video_courses')))
  with check ((select private.admin_has_area('video_courses')));

drop policy if exists creator_fee_agreements_admin_delete on public.creator_fee_agreements;
create policy creator_fee_agreements_admin_delete on public.creator_fee_agreements
  for delete to authenticated
  using ((select private.admin_has_area('video_courses')));

-- ─── Invoices ───────────────────────────────────────────────────────────────

create sequence if not exists public.creator_invoice_number_seq start 1001;

create table if not exists public.creator_invoices (
  id uuid primary key default gen_random_uuid(),
  -- Human number for the lecturer and the admin: INV-1001, INV-1002, ...
  invoice_number bigint not null unique
    default nextval('public.creator_invoice_number_seq'),
  creator_id uuid not null references public.profiles(id) on delete cascade,
  -- Installments of one deal share a deal id.
  deal_id uuid not null default gen_random_uuid(),
  installment_number smallint not null default 1 check (installment_number >= 1),
  installment_count smallint not null default 1
    check (installment_count between 1 and 24),
  student_count integer not null check (student_count >= 0),
  fee_per_student numeric(12, 2) not null check (fee_per_student >= 0),
  -- The deal's total, the same on every installment of it.
  deal_total numeric(12, 2) not null check (deal_total >= 0),
  -- This invoice's share of the total.
  amount numeric(12, 2) not null check (amount >= 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  period_start date not null,
  period_end date not null,
  due_date date,
  status text not null default 'unpaid' check (status in ('unpaid', 'paid')),
  paid_at timestamptz,
  paid_by uuid references public.profiles(id) on delete set null,
  note text check (note is null or char_length(note) <= 500),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint creator_invoices_period check (period_end >= period_start),
  constraint creator_invoices_installment check (installment_number <= installment_count),
  constraint creator_invoices_installment_key unique (deal_id, installment_number),
  constraint creator_invoices_paid_stamp check (
    (status = 'paid') = (paid_at is not null)
  )
);

create index if not exists creator_invoices_creator_idx
  on public.creator_invoices (creator_id, created_at desc);
create index if not exists creator_invoices_status_idx
  on public.creator_invoices (status, due_date);

alter table public.creator_invoices enable row level security;
revoke all on public.creator_invoices from anon;
grant select, insert, update, delete on public.creator_invoices to authenticated;
grant usage on sequence public.creator_invoice_number_seq to authenticated;

drop policy if exists creator_invoices_read on public.creator_invoices;
create policy creator_invoices_read on public.creator_invoices
  for select to authenticated using (
    creator_id = (select auth.uid()) or (select private.is_admin_user())
  );

drop policy if exists creator_invoices_admin_insert on public.creator_invoices;
create policy creator_invoices_admin_insert on public.creator_invoices
  for insert to authenticated
  with check ((select private.admin_has_area('video_courses')));

drop policy if exists creator_invoices_admin_update on public.creator_invoices;
create policy creator_invoices_admin_update on public.creator_invoices
  for update to authenticated
  using ((select private.admin_has_area('video_courses')))
  with check ((select private.admin_has_area('video_courses')));

drop policy if exists creator_invoices_admin_delete on public.creator_invoices;
create policy creator_invoices_admin_delete on public.creator_invoices
  for delete to authenticated
  using ((select private.admin_has_area('video_courses')));

-- Invoices are for lecturers only, and the paid stamp follows the status
-- whoever writes it.
create or replace function private.creator_invoice_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.profiles p
    where p.id = new.creator_id and p.role = 'creator'::public.app_user_role
  ) then
    raise exception 'NOT_A_CREATOR' using errcode = '22023';
  end if;

  if new.status = 'paid' and (tg_op = 'INSERT' or old.status <> 'paid') then
    new.paid_at := coalesce(new.paid_at, now());
    new.paid_by := coalesce(new.paid_by, (select auth.uid()));
  elsif new.status = 'unpaid' then
    new.paid_at := null;
    new.paid_by := null;
  end if;

  if tg_op = 'UPDATE' then
    -- An invoice never moves to another lecturer or deal.
    new.creator_id := old.creator_id;
    new.deal_id := old.deal_id;
    new.invoice_number := old.invoice_number;
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end;
$$;
revoke all on function private.creator_invoice_before_write() from public;

drop trigger if exists creator_invoices_before_write on public.creator_invoices;
create trigger creator_invoices_before_write
  before insert or update on public.creator_invoices
  for each row execute function private.creator_invoice_before_write();

-- ─── Activated students in a period (a suggestion for the admin) ───────────

-- Distinct (course, student) activations in the lecturer's courses between
-- two dates, counted from enrollments and from redeemed coupons: enrollments
-- are deleted when a course is ended, the coupon keeps who redeemed it.
create or replace function public.admin_count_creator_activations(
  p_creator_id uuid,
  p_from date,
  p_to date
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
    select c.id from public.platform_courses c where c.owner_id = p_creator_id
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
revoke all on function public.admin_count_creator_activations(uuid, date, date) from public, anon;
grant execute on function public.admin_count_creator_activations(uuid, date, date) to authenticated;

-- ─── Issuing a deal: one invoice per installment, atomically ───────────────

-- Splits fee x students into p_installments invoices. Cents left over by the
-- split go on the last one, so the invoices always add up to the total.
-- Due dates are p_first_due, then one month apart (null = no due date).
create or replace function public.admin_issue_creator_invoice(
  p_creator_id uuid,
  p_student_count integer,
  p_fee_per_student numeric,
  p_period_start date,
  p_period_end date,
  p_installments integer default 1,
  p_first_due date default null,
  p_currency text default null,
  p_note text default null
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
      creator_id, deal_id, installment_number, installment_count,
      student_count, fee_per_student, deal_total, amount, currency,
      period_start, period_end, due_date, note, created_by
    ) values (
      p_creator_id, deal, i, p_installments,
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
revoke all on function public.admin_issue_creator_invoice(uuid, integer, numeric, date, date, integer, date, text, text) from public, anon;
grant execute on function public.admin_issue_creator_invoice(uuid, integer, numeric, date, date, integer, date, text, text) to authenticated;

-- ─── Telling the lecturer ───────────────────────────────────────────────────
-- From triggers (depth 2), like the end-of-term reports, so the notifications
-- permission guard lets them through.

create or replace function private.notify_creator_on_invoice()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  amount_text text := to_char(new.amount, 'FM999G999G990D00') || ' ' || new.currency;
begin
  if tg_op = 'INSERT' then
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    ) values (
      'creator-invoice::' || new.id::text,
      new.creator_id,
      'New invoice INV-' || new.invoice_number,
      'MedBank fee for ' || new.student_count || ' activated students ('
        || to_char(new.period_start, 'DD Mon YYYY') || ' – '
        || to_char(new.period_end, 'DD Mon YYYY') || '): ' || amount_text
        || case when new.installment_count > 1
             then ', installment ' || new.installment_number || ' of ' || new.installment_count
             else '' end
        || case when new.due_date is not null
             then ', due ' || to_char(new.due_date, 'DD Mon YYYY') else '' end
        || '. You can see it in Creator Studio → Reports.',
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

drop trigger if exists creator_invoices_notify_creator on public.creator_invoices;
create trigger creator_invoices_notify_creator
  after insert or update of status on public.creator_invoices
  for each row execute function private.notify_creator_on_invoice();

commit;
