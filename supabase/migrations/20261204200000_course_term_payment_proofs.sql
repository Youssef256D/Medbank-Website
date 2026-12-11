-- Paying a report: the lecturer sends a screenshot of the transfer, an admin
-- confirms it (owner request 2026-12-04).
--
-- The lecturer pays with InstaPay outside the app, then attaches a screenshot
-- of the transfer to the report. That is a *proof*, not a payment: it waits
-- for an admin, who looks at the screenshot on Payments and either confirms it
-- — which records the payment exactly as "Record payment" does, so the report
-- becomes paid and the lecturer is notified — or sends it back with a reason.
--
-- One proof per report waits at a time; sending again replaces the waiting
-- one. Screenshots live in the private `payment-proofs` bucket under
-- `<lecturer id>/<report id>/<file>`; the lecturer reads and writes only their
-- own folder, admins read everything, nobody deletes (they are records).
--
-- Discounts: when marking a report paid (or confirming a screenshot) an admin
-- can take a discount off what the lecturer owes, as a fixed amount or a
-- percent of the amount due. The report keeps the gross amount_due and the
-- discount; what is owed is amount_due - discount_amount, and payment_status
-- follows that.
--
-- Also: a term's student count now includes everyone who redeemed one of its
-- coupons, not only the enrollments still present when the course is ended.
-- A course whose students had been removed by hand before it was ended
-- reported 0 students (Cardio & Chest, 2026-12-04).

-- ─── Storage ───────────────────────────────────────────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'payment-proofs', 'payment-proofs', false, 10485760,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif']
)
on conflict (id) do nothing;

drop policy if exists payment_proofs_insert on storage.objects;
create policy payment_proofs_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'payment-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and exists (
      select 1 from public.course_term_reports r
      where r.id::text = (storage.foldername(name))[2]
        and r.owner_id = (select auth.uid())
    )
  );

drop policy if exists payment_proofs_read on storage.objects;
create policy payment_proofs_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'payment-proofs'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or (select private.admin_has_area('video_courses'))
    )
  );


-- ─── Discounts ──────────────────────────────────────────────────────────────

alter table public.course_term_reports
  add column if not exists discount_amount numeric(12, 2) not null default 0
    check (discount_amount >= 0),
  add column if not exists discount_kind text
    check (discount_kind is null or discount_kind in ('amount', 'percent')),
  add column if not exists discount_value numeric(12, 2)
    check (discount_value is null or discount_value >= 0),
  add column if not exists discount_note text
    check (discount_note is null or char_length(discount_note) <= 500);

alter table public.course_term_reports
  drop constraint if exists course_term_reports_discount_within_due;
alter table public.course_term_reports
  add constraint course_term_reports_discount_within_due
    check (discount_amount <= amount_due);

alter table public.course_term_reports
  alter column payment_status set expression as (
    case
      when amount_received >= amount_due - discount_amount then 'paid'
      when amount_received > 0 then 'partial'
      else 'unpaid'
    end
  );

-- Sets (or with p_kind null / 'none', removes) a report's discount. Refused
-- when it would leave less owed than has already been received.
create or replace function private.apply_course_term_discount(
  p_report_id uuid,
  p_kind text,
  p_value numeric,
  p_note text
)
returns numeric
language plpgsql
security definer
set search_path = ''
as $$
declare
  report public.course_term_reports;
  kind text := nullif(nullif(btrim(lower(p_kind)), ''), 'none');
  discount numeric := 0;
begin
  select * into report from public.course_term_reports where id = p_report_id for update;
  if not found then
    raise exception 'REPORT_NOT_FOUND' using errcode = 'P0002';
  end if;

  if kind is not null then
    if kind not in ('amount', 'percent') or p_value is null or p_value < 0 then
      raise exception 'INVALID_DISCOUNT' using errcode = '22023';
    end if;
    if kind = 'percent' then
      if p_value > 100 then
        raise exception 'INVALID_DISCOUNT' using errcode = '22023';
      end if;
      discount := round(report.amount_due * p_value / 100, 2);
    else
      discount := round(p_value, 2);
    end if;
  end if;

  if discount > report.amount_due or report.amount_due - discount < report.amount_received then
    raise exception 'DISCOUNT_TOO_BIG' using errcode = '22023';
  end if;

  update public.course_term_reports
  set discount_amount = discount,
      discount_kind = case when discount > 0 then kind end,
      discount_value = case when discount > 0 then round(p_value, 2) end,
      discount_note = case when discount > 0 then nullif(btrim(p_note), '') end,
      updated_at = now()
  where id = p_report_id;
  return discount;
end;
$$;
revoke all on function private.apply_course_term_discount(uuid, text, numeric, text) from public;

create or replace function public.admin_set_course_term_discount(
  p_report_id uuid,
  p_kind text,
  p_value numeric default null,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'ok', true,
    'discount', private.apply_course_term_discount(p_report_id, p_kind, p_value, p_note)
  );
end;
$$;
revoke all on function public.admin_set_course_term_discount(uuid, text, numeric, text) from public, anon;
grant execute on function public.admin_set_course_term_discount(uuid, text, numeric, text) to authenticated;

-- Recording a payment can set the discount first, in the same transaction.
-- p_amount null = everything still owed after the discount.
drop function if exists public.admin_record_course_term_payment(uuid, numeric, text);
create or replace function public.admin_record_course_term_payment(
  p_report_id uuid,
  p_amount numeric default null,
  p_note text default null,
  p_discount_kind text default null,
  p_discount_value numeric default null,
  p_discount_note text default null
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
  v_amount numeric;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into report from public.course_term_reports where id = p_report_id for update;
  if not found then
    raise exception 'REPORT_NOT_FOUND' using errcode = 'P0002';
  end if;

  if p_discount_kind is not null then
    perform private.apply_course_term_discount(
      p_report_id, p_discount_kind, p_discount_value, p_discount_note
    );
    select * into report from public.course_term_reports where id = p_report_id;
  end if;

  remaining := greatest(report.amount_due - report.discount_amount - report.amount_received, 0);
  if p_amount is null and remaining = 0 and p_discount_kind is not null then
    -- The discount covered everything that was left.
    return jsonb_build_object('ok', true, 'amount', 0);
  end if;
  v_amount := round(coalesce(p_amount, remaining), 2);
  if v_amount <= 0 then
    raise exception 'NOTHING_OWED' using errcode = '22023';
  end if;
  if v_amount > remaining then
    raise exception 'MORE_THAN_OWED' using errcode = '22023';
  end if;

  insert into public.course_term_payments (report_id, amount, note, recorded_by)
  values (p_report_id, v_amount, nullif(btrim(p_note), ''), actor);

  update public.course_term_reports
  set amount_received = amount_received + v_amount, updated_at = now()
  where id = p_report_id;

  return jsonb_build_object('ok', true, 'amount', v_amount);
end;
$$;
revoke all on function public.admin_record_course_term_payment(uuid, numeric, text, text, numeric, text) from public, anon;
grant execute on function public.admin_record_course_term_payment(uuid, numeric, text, text, numeric, text) to authenticated;

-- The lecturer's payment notice states what is owed after the discount.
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
      || ' of ' || to_char(report.amount_due - report.discount_amount, 'FM999G999G990D00')
      || ' ' || report.currency
      || case when report.discount_amount > 0
           then ' (after a ' || to_char(report.discount_amount, 'FM999G999G990D00') || ' discount)'
           else ''
         end
      || '.',
    new.recorded_by,
    'MedBank'
  );
  return new;
end;
$$;

-- ─── Proofs ────────────────────────────────────────────────────────────────

create table if not exists public.course_term_payment_proofs (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.course_term_reports(id) on delete cascade,
  owner_id uuid references public.profiles(id) on delete set null,
  amount numeric(12, 2) not null check (amount > 0),
  image_path text not null check (
    image_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,120}$'
  ),
  note text check (note is null or char_length(note) <= 500),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  submitted_at timestamptz not null default now(),
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  review_note text check (review_note is null or char_length(review_note) <= 500),
  payment_id uuid references public.course_term_payments(id) on delete set null
);
create unique index if not exists course_term_payment_proofs_one_pending
  on public.course_term_payment_proofs (report_id) where status = 'pending';
create index if not exists course_term_payment_proofs_report_idx
  on public.course_term_payment_proofs (report_id, submitted_at desc);
create index if not exists course_term_payment_proofs_pending_idx
  on public.course_term_payment_proofs (submitted_at) where status = 'pending';

alter table public.course_term_payment_proofs enable row level security;
revoke all on public.course_term_payment_proofs from anon;
grant select on public.course_term_payment_proofs to authenticated;

drop policy if exists course_term_payment_proofs_read on public.course_term_payment_proofs;
create policy course_term_payment_proofs_read on public.course_term_payment_proofs
  for select to authenticated using (
    owner_id = (select auth.uid()) or (select private.is_admin_user())
  );

-- The lecturer sends (or replaces) the screenshot for a report.
-- p_amount null = everything still owed.
create or replace function public.submit_course_term_payment_proof(
  p_report_id uuid,
  p_image_path text,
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
  v_amount numeric;
  proof_id uuid;
begin
  if actor is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into report from public.course_term_reports where id = p_report_id for update;
  if not found or report.owner_id is distinct from actor then
    raise exception 'REPORT_NOT_FOUND' using errcode = 'P0002';
  end if;

  remaining := greatest(report.amount_due - report.discount_amount - report.amount_received, 0);
  if remaining <= 0 then
    raise exception 'ALREADY_PAID' using errcode = '22023';
  end if;
  v_amount := round(coalesce(p_amount, remaining), 2);
  if v_amount <= 0 then
    raise exception 'INVALID_AMOUNT' using errcode = '22023';
  end if;
  if v_amount > remaining then
    raise exception 'MORE_THAN_OWED' using errcode = '22023';
  end if;

  if p_image_path is null
     or split_part(p_image_path, '/', 1) <> actor::text
     or split_part(p_image_path, '/', 2) <> p_report_id::text
     or not exists (
       select 1 from storage.objects o
       where o.bucket_id = 'payment-proofs' and o.name = p_image_path
     ) then
    raise exception 'IMAGE_MISSING' using errcode = '22023';
  end if;

  update public.course_term_payment_proofs
  set image_path = p_image_path,
      amount = v_amount,
      note = nullif(btrim(p_note), ''),
      submitted_at = now()
  where report_id = p_report_id and status = 'pending'
  returning id into proof_id;

  if proof_id is null then
    insert into public.course_term_payment_proofs (report_id, owner_id, amount, image_path, note)
    values (p_report_id, actor, v_amount, p_image_path, nullif(btrim(p_note), ''))
    returning id into proof_id;
  end if;

  return jsonb_build_object('ok', true, 'proof_id', proof_id, 'amount', v_amount);
end;
$$;
revoke all on function public.submit_course_term_payment_proof(uuid, text, numeric, text) from public, anon;
grant execute on function public.submit_course_term_payment_proof(uuid, text, numeric, text) to authenticated;

-- An admin confirms a screenshot (records the payment) or sends it back.
-- p_amount null on confirm = the amount the lecturer sent, capped at what is
-- still owed.
create or replace function public.admin_review_course_term_payment_proof(
  p_proof_id uuid,
  p_approve boolean,
  p_amount numeric default null,
  p_note text default null,
  p_discount_kind text default null,
  p_discount_value numeric default null,
  p_discount_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  proof public.course_term_payment_proofs;
  report public.course_term_reports;
  remaining numeric;
  v_amount numeric;
  new_payment uuid;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into proof from public.course_term_payment_proofs where id = p_proof_id for update;
  if not found then
    raise exception 'PROOF_NOT_FOUND' using errcode = 'P0002';
  end if;
  if proof.status <> 'pending' then
    raise exception 'ALREADY_REVIEWED' using errcode = '22023';
  end if;

  if not coalesce(p_approve, false) then
    update public.course_term_payment_proofs
    set status = 'rejected', reviewed_by = actor, reviewed_at = now(),
        review_note = nullif(btrim(p_note), '')
    where id = p_proof_id;
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;

  if p_discount_kind is not null then
    perform private.apply_course_term_discount(
      proof.report_id, p_discount_kind, p_discount_value, p_discount_note
    );
  end if;
  select * into report from public.course_term_reports where id = proof.report_id for update;
  remaining := greatest(report.amount_due - report.discount_amount - report.amount_received, 0);
  v_amount := round(least(coalesce(p_amount, proof.amount), remaining), 2);
  if v_amount <= 0 then
    if p_discount_kind is null then
      raise exception 'NOTHING_OWED' using errcode = '22023';
    end if;
    -- The discount alone settled it.
    update public.course_term_payment_proofs
    set status = 'approved', reviewed_by = actor, reviewed_at = now(),
        review_note = nullif(btrim(p_note), '')
    where id = p_proof_id;
    return jsonb_build_object('ok', true, 'status', 'approved', 'amount', 0);
  end if;

  insert into public.course_term_payments (report_id, amount, note, recorded_by)
  values (
    report.id, v_amount,
    coalesce(nullif(btrim(p_note), ''), 'InstaPay transfer, screenshot checked'),
    actor
  )
  returning id into new_payment;

  update public.course_term_reports
  set amount_received = amount_received + v_amount, updated_at = now()
  where id = report.id;

  update public.course_term_payment_proofs
  set status = 'approved', reviewed_by = actor, reviewed_at = now(),
      review_note = nullif(btrim(p_note), ''), payment_id = new_payment
  where id = p_proof_id;

  return jsonb_build_object('ok', true, 'status', 'approved', 'amount', v_amount);
end;
$$;
revoke all on function public.admin_review_course_term_payment_proof(uuid, boolean, numeric, text, text, numeric, text) from public, anon;
grant execute on function public.admin_review_course_term_payment_proof(uuid, boolean, numeric, text, text, numeric, text) to authenticated;

-- ─── Notifications ─────────────────────────────────────────────────────────

-- Admins who can act on video-course payments.
create or replace function private.course_payment_admin_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.id
  from public.profiles p
  join public.admin_permissions ap on ap.user_id = p.id
  where p.role = 'admin'
    and p.approved is true
    and (ap.is_super or 'video_courses' = any (ap.areas));
$$;
revoke all on function private.course_payment_admin_ids() from public;

-- A screenshot arrived (or was replaced): tell the admins. Best-effort.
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
      coalesce(lecturer, 'The lecturer') || ' sent a screenshot of a '
        || to_char(new.amount, 'FM999G999G990D00') || ' ' || report.currency
        || ' InstaPay transfer. Open Payments to confirm it.',
      new.owner_id,
      'MedBank'
    from private.course_payment_admin_ids() as admin_id;
  exception when others then
    raise warning 'payment proof alert failed: %', sqlerrm;
  end;
  return new;
end;
$$;

drop trigger if exists course_term_payment_proofs_notify_admins on public.course_term_payment_proofs;
create trigger course_term_payment_proofs_notify_admins
  after insert or update of submitted_at on public.course_term_payment_proofs
  for each row execute function private.notify_admins_on_payment_proof();

-- A screenshot was sent back: tell the lecturer why. (A confirmed one is
-- told by the payment's own notification.)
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
    'We could not confirm the transfer in your screenshot'
      || coalesce(': ' || new.review_note, '')
      || '. Open the report to send it again.',
    new.reviewed_by,
    'MedBank'
  );
  return new;
end;
$$;

drop trigger if exists course_term_payment_proofs_notify_owner on public.course_term_payment_proofs;
create trigger course_term_payment_proofs_notify_owner
  after update of status on public.course_term_payment_proofs
  for each row execute function private.notify_owner_on_payment_proof_rejected();

-- ─── A term's students include everyone who used one of its coupons ───────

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
  ), learners as (
    -- Students with access now, and those who redeemed a coupon of the term
    -- even if their access was removed by hand before the end.
    select user_id, access_scope = 'full' as full_access from enrolled
    union all
    select redeemed_by, coupon_type = 'full_course' from term_coupons
    where redeemed_at is not null and redeemed_by is not null
  ), students as (
    select user_id, bool_or(full_access) as full_access
    from learners group by user_id
  )
  select jsonb_build_object(
    'students', (select count(*) from students),
    'students_full', (select count(*) from students where full_access),
    'students_partial', (select count(*) from students where not full_access),
    'students_by_coupon', (
      select count(distinct redeemed_by) from term_coupons
      where redeemed_at is not null and redeemed_by is not null
    ),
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
      join students s on s.user_id = lp.user_id
      where lp.course_id = p_course_id
    ),
    'lessons_completed', (
      select count(*)
      from public.platform_lesson_progress lp
      join students s on s.user_id = lp.user_id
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
