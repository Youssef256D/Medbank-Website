-- Paying an invoice works like paying an end-of-course report (owner request
-- 2026-12-10): the lecturer pays with InstaPay, sends a screenshot of the
-- transfer, and an admin confirms it — which marks the invoice paid and tells
-- the lecturer — or sends it back with a reason.
--
-- One screenshot per invoice waits at a time; sending again replaces it.
-- Screenshots live in the same private `payment-proofs` bucket as the
-- reports', under `<lecturer id>/<invoice id>/<file>`. The bucket's read
-- policy already lets the lecturer read their own folder and admins read all.
--
-- The InstaPay details are copied onto the invoice when it is issued, as they
-- are onto a report, because a lecturer cannot read the billing settings.

-- ─── InstaPay details on the invoice ───────────────────────────────────────

alter table public.creator_invoices
  add column if not exists instapay_link text,
  add column if not exists instapay_username text,
  add column if not exists instapay_qr text;

create or replace function private.creator_invoice_fill_instapay()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  settings public.course_billing_settings;
begin
  select * into settings from public.course_billing_settings s where s.id;
  new.instapay_link := coalesce(new.instapay_link, settings.instapay_link);
  new.instapay_username := coalesce(new.instapay_username, settings.instapay_username);
  new.instapay_qr := coalesce(new.instapay_qr, settings.instapay_qr);
  return new;
end;
$$;
revoke all on function private.creator_invoice_fill_instapay() from public;

drop trigger if exists creator_invoices_fill_instapay on public.creator_invoices;
create trigger creator_invoices_fill_instapay
  before insert on public.creator_invoices
  for each row execute function private.creator_invoice_fill_instapay();

-- Invoices issued before this migration.
update public.creator_invoices i
set instapay_link = coalesce(i.instapay_link, s.instapay_link),
    instapay_username = coalesce(i.instapay_username, s.instapay_username),
    instapay_qr = coalesce(i.instapay_qr, s.instapay_qr)
from public.course_billing_settings s
where s.id and i.status = 'unpaid';

-- ─── Screenshots ────────────────────────────────────────────────────────────

drop policy if exists creator_invoice_proofs_insert on storage.objects;
create policy creator_invoice_proofs_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'payment-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and exists (
      select 1 from public.creator_invoices i
      where i.id::text = (storage.foldername(name))[2]
        and i.creator_id = (select auth.uid())
    )
  );

create table if not exists public.creator_invoice_payment_proofs (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.creator_invoices(id) on delete cascade,
  creator_id uuid references public.profiles(id) on delete set null,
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
  review_note text check (review_note is null or char_length(review_note) <= 500)
);
create unique index if not exists creator_invoice_payment_proofs_one_pending
  on public.creator_invoice_payment_proofs (invoice_id) where status = 'pending';
create index if not exists creator_invoice_payment_proofs_invoice_idx
  on public.creator_invoice_payment_proofs (invoice_id, submitted_at desc);
create index if not exists creator_invoice_payment_proofs_pending_idx
  on public.creator_invoice_payment_proofs (submitted_at) where status = 'pending';

alter table public.creator_invoice_payment_proofs enable row level security;
revoke all on public.creator_invoice_payment_proofs from anon;
grant select on public.creator_invoice_payment_proofs to authenticated;

drop policy if exists creator_invoice_payment_proofs_read on public.creator_invoice_payment_proofs;
create policy creator_invoice_payment_proofs_read on public.creator_invoice_payment_proofs
  for select to authenticated using (
    creator_id = (select auth.uid()) or (select private.is_admin_user())
  );

-- The lecturer sends (or replaces) the screenshot for an invoice.
create or replace function public.submit_creator_invoice_payment_proof(
  p_invoice_id uuid,
  p_image_path text,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  invoice public.creator_invoices;
  proof_id uuid;
begin
  if actor is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into invoice from public.creator_invoices where id = p_invoice_id for update;
  if not found or invoice.creator_id is distinct from actor then
    raise exception 'INVOICE_NOT_FOUND' using errcode = 'P0002';
  end if;
  if invoice.status = 'paid' or invoice.amount <= 0 then
    raise exception 'ALREADY_PAID' using errcode = '22023';
  end if;

  if p_image_path is null
     or split_part(p_image_path, '/', 1) <> actor::text
     or split_part(p_image_path, '/', 2) <> p_invoice_id::text
     or not exists (
       select 1 from storage.objects o
       where o.bucket_id = 'payment-proofs' and o.name = p_image_path
     ) then
    raise exception 'IMAGE_MISSING' using errcode = '22023';
  end if;

  update public.creator_invoice_payment_proofs
  set image_path = p_image_path,
      amount = invoice.amount,
      note = nullif(btrim(p_note), ''),
      submitted_at = now()
  where invoice_id = p_invoice_id and status = 'pending'
  returning id into proof_id;

  if proof_id is null then
    insert into public.creator_invoice_payment_proofs (invoice_id, creator_id, amount, image_path, note)
    values (p_invoice_id, actor, invoice.amount, p_image_path, nullif(btrim(p_note), ''))
    returning id into proof_id;
  end if;

  return jsonb_build_object('ok', true, 'proof_id', proof_id, 'amount', invoice.amount);
end;
$$;
revoke all on function public.submit_creator_invoice_payment_proof(uuid, text, text) from public, anon;
grant execute on function public.submit_creator_invoice_payment_proof(uuid, text, text) to authenticated;

-- An admin confirms a screenshot (the invoice becomes paid) or sends it back.
create or replace function public.admin_review_creator_invoice_payment_proof(
  p_proof_id uuid,
  p_approve boolean,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  proof public.creator_invoice_payment_proofs;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into proof from public.creator_invoice_payment_proofs where id = p_proof_id for update;
  if not found then
    raise exception 'PROOF_NOT_FOUND' using errcode = 'P0002';
  end if;
  if proof.status <> 'pending' then
    raise exception 'ALREADY_REVIEWED' using errcode = '22023';
  end if;

  update public.creator_invoice_payment_proofs
  set status = case when coalesce(p_approve, false) then 'approved' else 'rejected' end,
      reviewed_by = actor,
      reviewed_at = now(),
      review_note = nullif(btrim(p_note), '')
  where id = p_proof_id;

  if coalesce(p_approve, false) then
    update public.creator_invoices
    set status = 'paid', paid_by = actor
    where id = proof.invoice_id and status <> 'paid';
  end if;

  return jsonb_build_object(
    'ok', true,
    'status', case when coalesce(p_approve, false) then 'approved' else 'rejected' end
  );
end;
$$;
revoke all on function public.admin_review_creator_invoice_payment_proof(uuid, boolean, text) from public, anon;
grant execute on function public.admin_review_creator_invoice_payment_proof(uuid, boolean, text) to authenticated;

-- An admin who marks an invoice paid by hand also settles a waiting
-- screenshot, so it does not sit in the queue.
create or replace function private.creator_invoice_settle_proofs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'paid' and old.status <> 'paid' then
    update public.creator_invoice_payment_proofs
    set status = 'approved',
        reviewed_by = coalesce(reviewed_by, new.paid_by),
        reviewed_at = coalesce(reviewed_at, now())
    where invoice_id = new.id and status = 'pending';
  end if;
  return new;
end;
$$;
revoke all on function private.creator_invoice_settle_proofs() from public;

drop trigger if exists creator_invoices_settle_proofs on public.creator_invoices;
create trigger creator_invoices_settle_proofs
  after update of status on public.creator_invoices
  for each row execute function private.creator_invoice_settle_proofs();

-- ─── Notifications ──────────────────────────────────────────────────────────
-- From triggers (depth 2), like the reports', so they are written whoever acted.

create or replace function private.notify_admins_on_invoice_proof()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  invoice public.creator_invoices;
  lecturer text;
begin
  if new.status <> 'pending' then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.submitted_at = old.submitted_at then
    return new;
  end if;
  begin
    select * into invoice from public.creator_invoices where id = new.invoice_id;
    select full_name into lecturer from public.profiles where id = new.creator_id;
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    )
    select
      'creator-invoice-proof::' || new.id::text || '::'
        || gen_random_uuid()::text || '::' || admin_id::text,
      admin_id,
      'Payment to confirm: INV-' || invoice.invoice_number,
      coalesce(lecturer, 'The lecturer') || ' sent '
        || replace(to_char(new.amount, 'FM999G999G990D00'), '.00', '') || ' ' || invoice.currency || '.',
      new.creator_id,
      'MedBank'
    from private.course_payment_admin_ids() as admin_id;
  exception when others then
    raise warning 'invoice proof alert failed: %', sqlerrm;
  end;
  return new;
end;
$$;
revoke all on function private.notify_admins_on_invoice_proof() from public;

drop trigger if exists creator_invoice_proofs_notify_admins on public.creator_invoice_payment_proofs;
create trigger creator_invoice_proofs_notify_admins
  after insert or update of submitted_at on public.creator_invoice_payment_proofs
  for each row execute function private.notify_admins_on_invoice_proof();

create or replace function private.notify_creator_on_invoice_proof_rejected()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  invoice public.creator_invoices;
begin
  if new.status <> 'rejected' or old.status = 'rejected' or new.creator_id is null then
    return new;
  end if;
  select * into invoice from public.creator_invoices where id = new.invoice_id;
  insert into public.notifications (
    external_id, recipient_user_id, title, message, created_by, created_by_name
  ) values (
    'creator-invoice-proof-rejected::' || new.id::text,
    new.creator_id,
    'Payment not confirmed: INV-' || invoice.invoice_number,
    coalesce(rtrim(nullif(btrim(new.review_note), ''), '. ') || '. ', '')
      || 'Please send it again.',
    new.reviewed_by,
    'MedBank'
  );
  return new;
end;
$$;
revoke all on function private.notify_creator_on_invoice_proof_rejected() from public;

drop trigger if exists creator_invoice_proofs_notify_rejected on public.creator_invoice_payment_proofs;
create trigger creator_invoice_proofs_notify_rejected
  after update of status on public.creator_invoice_payment_proofs
  for each row execute function private.notify_creator_on_invoice_proof_rejected();

-- Last defined in 20261209120000_creator_invoices.sql; the page is now
-- called Invoices.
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
