-- InstaPay: a username the lecturer can copy, and the QR code's text, next to
-- the link (owner request 2026-12-04). Like the link, both are copied into a
-- report when it is written, so changing them later reaches new reports only.
--
-- The QR an InstaPay account shares holds a signed address
-- (ipn.eg/C/Q/<user>/instapay?ISIGN=…), not the short link, so it is stored
-- as its own text. With no QR text the app draws a QR of the link instead.

alter table public.course_billing_settings
  add column if not exists instapay_username text
    check (instapay_username is null or instapay_username ~ '^[A-Za-z0-9._@-]{2,80}$'),
  add column if not exists instapay_qr text
    check (instapay_qr is null or (instapay_qr ~* '^https?://[^\s]+$' and char_length(instapay_qr) <= 1000));

alter table public.course_term_reports
  add column if not exists instapay_username text,
  add column if not exists instapay_qr text;

-- admin_end_course_term copies the link; this copies the rest, so that
-- function does not need rewriting.
create or replace function private.copy_instapay_into_term_report()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  settings public.course_billing_settings;
begin
  select * into settings from public.course_billing_settings where id;
  new.instapay_username := coalesce(new.instapay_username, settings.instapay_username);
  new.instapay_qr := coalesce(new.instapay_qr, settings.instapay_qr);
  return new;
end;
$$;

drop trigger if exists course_term_reports_copy_instapay on public.course_term_reports;
create trigger course_term_reports_copy_instapay
  before insert on public.course_term_reports
  for each row execute function private.copy_instapay_into_term_report();

-- MedBank's InstaPay account (the owner's).
update public.course_billing_settings
set
  instapay_link = 'https://ipn.eg/S/youssef25nn/instapay/5VpuiZ',
  instapay_username = 'youssef25nn',
  instapay_qr = 'https://ipn.eg/C/Q/youssef25nn/instapay?ISIGN=23052603MEQCIFFU6CP663cYdKNJPF35v7zBbSGBCccD+kxuvX2J3h6PAiADjlJ8zb1JI/YPj73EItKHwXcb51a1mmV3jnoi9AYOuQ==',
  updated_at = now()
where id;

-- Reports already written with no payment details get today's.
update public.course_term_reports r
set
  instapay_link = coalesce(r.instapay_link, s.instapay_link),
  instapay_username = coalesce(r.instapay_username, s.instapay_username),
  instapay_qr = coalesce(r.instapay_qr, s.instapay_qr)
from public.course_billing_settings s
where s.id and r.payment_status <> 'paid'
  and (r.instapay_link is null or r.instapay_username is null or r.instapay_qr is null);
