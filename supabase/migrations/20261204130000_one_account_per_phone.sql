-- One account per phone number, and a clear answer at sign-up when an email
-- or number already has one. (Same migration in MedBank and Medad.)
--
-- Emails were already one per account (auth.users). Phone numbers were not:
-- several accounts shared a number. This:
--
-- 1. Cleans up. On every shared number one account keeps it: a staff
--    account first, then the one that signed in most recently. The others
--    lose it and are marked `phone_reset_at`; the app sends them to
--    "complete your profile" on their next sign-in to enter their own
--    number. Every number taken away is kept in private.phone_resets, so it
--    can be put back by hand.
-- 2. Makes the number unique, compared as phone_sign_in_key spells it
--    (01xxxxxxxxx, +20 1x... and 0020 1x... are one number). A second
--    account with the number is refused with PHONE_TAKEN.
-- 3. Adds public.sign_up_contact_taken(email, phone) for the sign-up form,
--    so it can say "this already has an account" before the account is
--    made, instead of after.
--
-- An approved student must have a phone number. Accounts marked
-- phone_reset_at are let off until they enter a new one, which clears the
-- mark.

begin;

-- ── 1. The reset mark, and the record of what was taken away ─────────────

alter table public.profiles
  add column if not exists phone_reset_at timestamptz;

comment on column public.profiles.phone_reset_at is
  'Set when this account''s phone number was taken away because another account had the same number. The app asks for a new number; entering one clears this.';

create table if not exists private.phone_resets (
  profile_id uuid primary key references public.profiles (id) on delete cascade,
  phone text not null,
  kept_by uuid references public.profiles (id) on delete set null,
  reset_at timestamptz not null default now()
);

comment on table private.phone_resets is
  'Phone numbers taken away by the one-account-per-number cleanup: whose, the number, and which account kept it.';

-- The approved-student checks require a phone number. Let an account
-- marked phone_reset_at through until it enters a new one. Rebuilt from
-- the live definitions, whatever each project named them.
do $$
declare
  c record;
begin
  for c in
    select conname, pg_get_constraintdef(oid) as def
    from pg_constraint
    where conrelid = 'public.profiles'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%phone%'
      and pg_get_constraintdef(oid) ilike '%approved%'
      and pg_get_constraintdef(oid) not ilike '%phone_reset_at%'
  loop
    execute format('alter table public.profiles drop constraint %I', c.conname);
    execute format(
      'alter table public.profiles add constraint %I check ((phone_reset_at is not null) or %s)',
      c.conname,
      regexp_replace(c.def, '^CHECK\s*', '')
    );
  end loop;
end;
$$;

-- ── 2. Clean up the numbers several accounts share ───────────────────────

create temporary table phone_reset_now on commit drop as
with numbered as (
  select
    p.id,
    p.phone,
    first_value(p.id) over w as keeper,
    row_number() over w as rank
  from public.profiles p
  left join auth.users u on u.id = p.id
  where private.phone_sign_in_key(p.phone) is not null
  window w as (
    partition by private.phone_sign_in_key(p.phone)
    order by
      (p.role::text <> 'student') desc,
      u.last_sign_in_at desc nulls last,
      u.created_at,
      p.id
  )
)
select id, phone, keeper from numbered where rank > 1;

insert into private.phone_resets (profile_id, phone, kept_by)
select id, phone, keeper from phone_reset_now
on conflict (profile_id) do nothing;

update public.profiles p
set phone = null,
    phone_reset_at = now()
from phone_reset_now r
where p.id = r.id;

-- ── 3. One account per number from now on ────────────────────────────────

-- Entering a new number lifts the reset mark.
create or replace function private.clear_phone_reset()
returns trigger
language plpgsql
set search_path to ''
as $function$
begin
  if new.phone_reset_at is not null
     and private.phone_sign_in_key(new.phone) is not null then
    new.phone_reset_at := null;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_profiles_clear_phone_reset on public.profiles;
create trigger trg_profiles_clear_phone_reset
  before insert or update of phone on public.profiles
  for each row execute function private.clear_phone_reset();

-- A clear refusal the app can recognise, ahead of the unique index's
-- generic one.
create or replace function private.refuse_taken_phone()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  key text := private.phone_sign_in_key(new.phone);
begin
  if key is null then
    return new;
  end if;
  if tg_op = 'UPDATE'
     and key is not distinct from private.phone_sign_in_key(old.phone) then
    return new;
  end if;
  if exists (
    select 1 from public.profiles p
    where p.id <> new.id
      and private.phone_sign_in_key(p.phone) = key
  ) then
    raise exception using errcode = '23505', message = 'PHONE_TAKEN',
      hint = 'This phone number already has an account.';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_profiles_refuse_taken_phone on public.profiles;
create trigger trg_profiles_refuse_taken_phone
  before insert or update of phone on public.profiles
  for each row execute function private.refuse_taken_phone();

-- The guarantee, even for two sign-ups in the same instant.
drop index if exists public.profiles_phone_sign_in_key_idx;
create unique index if not exists profiles_phone_unique
  on public.profiles (private.phone_sign_in_key(phone))
  where private.phone_sign_in_key(phone) is not null;

-- ── 4. Asked by the sign-up form ─────────────────────────────────────────

-- Whether an email or a phone number already has an account. A signed-in
-- caller's own account does not count, so a student re-entering their own
-- number on the profile form is not told it is taken.
create or replace function public.sign_up_contact_taken(
  p_email text default null,
  p_phone text default null
)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  select jsonb_build_object(
    'email', coalesce(btrim(p_email), '') <> '' and exists (
      select 1 from auth.users u
      where lower(u.email) = lower(btrim(p_email))
        and u.deleted_at is null
        and u.id is distinct from (select auth.uid())
    ),
    'phone', private.phone_sign_in_key(p_phone) is not null and exists (
      select 1 from public.profiles p
      where private.phone_sign_in_key(p.phone) = private.phone_sign_in_key(p_phone)
        and p.id is distinct from (select auth.uid())
    )
  );
$function$;

revoke all on function public.sign_up_contact_taken(text, text) from public;
grant execute on function public.sign_up_contact_taken(text, text) to anon, authenticated;

commit;
