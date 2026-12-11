-- Changing your own phone number and email from Profile (owner request
-- 2026-12-09).
--
-- PHONE. The number is printed in the video watermark and names a leaker,
-- so:
--   1. A new number is proven with a one-time code. The `request-phone-change`
--      Edge Function asks `service_start_phone_change` for a code (stored only
--      as a hash, 10 minutes, 5 tries) and texts it; the student enters it and
--      `verify_my_phone_change` moves the profile to the new number.
--   2. Nobody but an admin changes an existing number any other way. A
--      student's direct UPDATE of profiles.phone (allowed by RLS until now) is
--      refused with PHONE_CHANGE_NEEDS_VERIFICATION once the profile has a
--      number. Setting a first number (sign-up, complete profile, an account
--      whose number was reset) is unchanged.
--   3. Every number an account has ever had is kept in
--      `profile_phone_history`, with when it started and ended, so a
--      watermark on an old leaked video still leads to the account.
--      `admin_find_phone_history` looks a number up, current or past.
--
-- EMAIL. Email is the sign-in, so the app asks Supabase Auth to change it
-- (`auth.updateUser(email:)`): Auth mails a confirmation link and the
-- address only changes once it is opened. profiles.email used to be copied
-- once, at sign-up; it now follows auth.users.email.
--
-- Nothing here touches coupons (activation codes) or how the watermark
-- reads the number: it still reads profiles.phone.

begin;

-- ─── 1. History of every number ─────────────────────────────────────────────

create table if not exists public.profile_phone_history (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  phone text not null,
  -- The number as phone_sign_in_key spells it, so 010..., +2010... and
  -- 002010... are found by one search.
  phone_key text,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  -- signup | profile | verified | admin | reset | backfill
  source text not null default 'profile',
  changed_by uuid references public.profiles(id) on delete set null,
  constraint profile_phone_history_span check (ended_at is null or ended_at >= started_at)
);

create index if not exists profile_phone_history_profile_idx
  on public.profile_phone_history (profile_id, started_at desc);
create index if not exists profile_phone_history_key_idx
  on public.profile_phone_history (phone_key);
-- At most one open row (the current number) per account.
create unique index if not exists profile_phone_history_one_current
  on public.profile_phone_history (profile_id) where ended_at is null;

alter table public.profile_phone_history enable row level security;
revoke all on public.profile_phone_history from anon;
grant select on public.profile_phone_history to authenticated;

-- An account reads its own numbers; admins read all. Only triggers write.
drop policy if exists profile_phone_history_read on public.profile_phone_history;
create policy profile_phone_history_read on public.profile_phone_history
  for select to authenticated using (
    profile_id = (select auth.uid()) or (select private.is_admin_user())
  );

comment on table public.profile_phone_history is
  'Every phone number each account has had, with when. Written only by a trigger on profiles.phone. Used to trace a watermark on a leaked video back to an account after the number changed.';

-- Backfill: the numbers taken away by the one-account-per-number cleanup,
-- then everyone's current number.
insert into public.profile_phone_history (profile_id, phone, phone_key, started_at, ended_at, source, changed_by)
select r.profile_id, r.phone, private.phone_sign_in_key(r.phone),
       least(coalesce(p.created_at, r.reset_at), r.reset_at), r.reset_at, 'reset', null
from private.phone_resets r
join public.profiles p on p.id = r.profile_id
where not exists (
  select 1 from public.profile_phone_history h
  where h.profile_id = r.profile_id and h.phone = r.phone and h.source = 'reset'
);

insert into public.profile_phone_history (profile_id, phone, phone_key, started_at, source)
select p.id, p.phone, private.phone_sign_in_key(p.phone),
       coalesce(p.created_at, now()), 'backfill'
from public.profiles p
where nullif(btrim(p.phone), '') is not null
  and not exists (
    select 1 from public.profile_phone_history h
    where h.profile_id = p.id and h.ended_at is null
  );

create or replace function private.record_profile_phone_history()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  how text;
begin
  if tg_op = 'UPDATE'
     and new.phone is not distinct from old.phone then
    return new;
  end if;

  how := nullif(current_setting('medbank.phone_change_source', true), '');
  if how is null then
    how := case
      when tg_op = 'INSERT' then 'signup'
      when actor is not null and actor <> new.id and (select private.is_admin_user()) then 'admin'
      when actor is null and new.phone is null then 'reset'
      else 'profile'
    end;
  end if;

  update public.profile_phone_history
  set ended_at = now()
  where profile_id = new.id and ended_at is null;

  if nullif(btrim(new.phone), '') is not null then
    insert into public.profile_phone_history (profile_id, phone, phone_key, source, changed_by)
    values (new.id, new.phone, private.phone_sign_in_key(new.phone), how, actor);
  end if;
  return new;
end;
$$;
revoke all on function private.record_profile_phone_history() from public;

drop trigger if exists trg_profiles_phone_history on public.profiles;
create trigger trg_profiles_phone_history
  after insert or update of phone on public.profiles
  for each row execute function private.record_profile_phone_history();

-- ─── 2. A number is changed only with a code (or by an admin) ──────────────

-- Requests from the app run as `authenticated`; verify_my_phone_change is
-- SECURITY DEFINER and runs as its owner. This trigger function is
-- deliberately NOT security definer, so current_user is whoever made the
-- change: it refuses exactly a direct client UPDATE. Admins (the user page)
-- may still correct a number.
create or replace function private.guard_profile_phone_change()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if current_user = 'authenticated'
     and private.phone_sign_in_key(old.phone) is not null
     and private.phone_sign_in_key(new.phone) is distinct from private.phone_sign_in_key(old.phone)
     and not (select private.is_admin_user()) then
    raise exception 'PHONE_CHANGE_NEEDS_VERIFICATION' using errcode = '42501',
      hint = 'Change your number from Profile; a code is sent to the new number.';
  end if;
  return new;
end;
$$;
revoke all on function private.guard_profile_phone_change() from public;

-- "aa" so it runs before the other phone triggers.
drop trigger if exists trg_profiles_aa_guard_phone_change on public.profiles;
create trigger trg_profiles_aa_guard_phone_change
  before update of phone on public.profiles
  for each row execute function private.guard_profile_phone_change();

-- ─── 3. One-time codes ──────────────────────────────────────────────────────

create table if not exists private.phone_change_codes (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  phone text not null,
  code_hash text not null,
  attempts smallint not null default 0,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create table if not exists private.phone_change_sends (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  phone_key text not null,
  sent_at timestamptz not null default now()
);
create index if not exists phone_change_sends_profile_idx
  on private.phone_change_sends (profile_id, sent_at desc);
create index if not exists phone_change_sends_key_idx
  on private.phone_change_sends (phone_key, sent_at desc);

create or replace function private.phone_change_code_hash(p_profile uuid, p_code text)
returns text
language sql
immutable
set search_path = ''
as $$
  select encode(extensions.digest(p_profile::text || ':' || p_code, 'sha256'), 'hex');
$$;
revoke all on function private.phone_change_code_hash(uuid, text) from public;

-- Service role only (the Edge Function, which then texts the code). Returns
-- the code and the number to text, or raises:
--   INVALID_PHONE, SAME_PHONE, PHONE_TAKEN, TOO_MANY_CODES, NOT_FOUND.
create or replace function public.service_start_phone_change(
  p_user_id uuid,
  p_phone text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  key text := private.phone_sign_in_key(p_phone);
  current_phone text;
  code text;
  clean text := regexp_replace(btrim(coalesce(p_phone, '')), '[^0-9+]', '', 'g');
begin
  if key is null or clean !~ '^\+?[0-9]{8,15}$' then
    raise exception 'INVALID_PHONE' using errcode = '22023';
  end if;

  select phone into current_phone from public.profiles where id = p_user_id;
  if not found then
    raise exception 'NOT_FOUND' using errcode = 'P0002';
  end if;
  if private.phone_sign_in_key(current_phone) = key then
    raise exception 'SAME_PHONE' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.profiles p
    where p.id <> p_user_id and private.phone_sign_in_key(p.phone) = key
  ) then
    raise exception 'PHONE_TAKEN' using errcode = '23505';
  end if;

  -- 3 texts an hour and 6 a day per account; 5 a day per number.
  if (select count(*) from private.phone_change_sends
      where profile_id = p_user_id and sent_at > now() - interval '1 hour') >= 3
     or (select count(*) from private.phone_change_sends
      where profile_id = p_user_id and sent_at > now() - interval '1 day') >= 6
     or (select count(*) from private.phone_change_sends
      where phone_key = key and sent_at > now() - interval '1 day') >= 5 then
    raise exception 'TOO_MANY_CODES' using errcode = '54000';
  end if;

  code := lpad(
    ((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint) % 1000000)::text,
    6, '0'
  );

  insert into private.phone_change_codes (profile_id, phone, code_hash, attempts, expires_at, created_at)
  values (p_user_id, clean, private.phone_change_code_hash(p_user_id, code), 0,
          now() + interval '10 minutes', now())
  on conflict (profile_id) do update
  set phone = excluded.phone,
      code_hash = excluded.code_hash,
      attempts = 0,
      expires_at = excluded.expires_at,
      created_at = excluded.created_at;

  insert into private.phone_change_sends (profile_id, phone_key) values (p_user_id, key);

  return jsonb_build_object('code', code, 'phone', clean, 'expires_in', 600);
end;
$$;
revoke all on function public.service_start_phone_change(uuid, text) from public, anon, authenticated;
grant execute on function public.service_start_phone_change(uuid, text) to service_role;

-- The Edge Function calls this when the text could not be sent, so a
-- failed send leaves no live code behind.
create or replace function public.service_cancel_phone_change(p_user_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from private.phone_change_codes where profile_id = p_user_id;
$$;
revoke all on function public.service_cancel_phone_change(uuid) from public, anon, authenticated;
grant execute on function public.service_cancel_phone_change(uuid) to service_role;

-- The signed-in account enters the code it was texted. Answers
-- {"ok": true, "phone": ...} or raises CODE_EXPIRED, INVALID_CODE (hint:
-- tries left), TOO_MANY_ATTEMPTS, PHONE_TAKEN.
create or replace function public.verify_my_phone_change(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  pending private.phone_change_codes;
  left_tries integer;
begin
  if me is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into pending from private.phone_change_codes where profile_id = me for update;
  if not found or pending.expires_at <= now() then
    delete from private.phone_change_codes where profile_id = me;
    raise exception 'CODE_EXPIRED' using errcode = '22023';
  end if;
  if pending.attempts >= 5 then
    delete from private.phone_change_codes where profile_id = me;
    raise exception 'TOO_MANY_ATTEMPTS' using errcode = '54000';
  end if;

  if private.phone_change_code_hash(me, regexp_replace(coalesce(p_code, ''), '[^0-9]', '', 'g'))
     <> pending.code_hash then
    update private.phone_change_codes set attempts = attempts + 1 where profile_id = me;
    left_tries := 5 - (pending.attempts + 1);
    -- The wrong try must be counted even though we raise: raising rolls the
    -- update back, so answer instead of raising.
    return jsonb_build_object('ok', false, 'code', 'INVALID_CODE', 'attempts_left', left_tries);
  end if;

  delete from private.phone_change_codes where profile_id = me;

  perform set_config('medbank.phone_change_source', 'verified', true);
  update public.profiles set phone = pending.phone where id = me;
  perform set_config('medbank.phone_change_source', '', true);

  return jsonb_build_object('ok', true, 'phone', pending.phone);
end;
$$;
revoke all on function public.verify_my_phone_change(text) from public, anon;
grant execute on function public.verify_my_phone_change(text) to authenticated;

-- ─── 4. Looking a number up (admin) ─────────────────────────────────────────

-- Every account that has had this number, current or past, and when: what
-- an admin needs to trace a watermark on a leaked video.
create or replace function public.admin_find_phone_history(p_phone text)
returns table (
  profile_id uuid,
  full_name text,
  email text,
  public_user_id bigint,
  phone text,
  started_at timestamptz,
  ended_at timestamptz,
  source text,
  is_current boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  key text := private.phone_sign_in_key(p_phone);
begin
  if (select auth.uid()) is null or not (select private.is_admin_user()) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  if key is null then
    raise exception 'INVALID_PHONE' using errcode = '22023';
  end if;
  return query
    select h.profile_id, p.full_name, p.email, p.public_user_id, h.phone,
           h.started_at, h.ended_at, h.source, h.ended_at is null
    from public.profile_phone_history h
    join public.profiles p on p.id = h.profile_id
    where h.phone_key = key
    order by h.started_at desc;
end;
$$;
revoke all on function public.admin_find_phone_history(text) from public, anon;
grant execute on function public.admin_find_phone_history(text) to authenticated;

-- ─── 5. profiles.email follows the sign-in email ───────────────────────────

create or replace function private.sync_profile_email_from_auth()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if nullif(btrim(new.email), '') is not null
     and lower(btrim(new.email)) is distinct from lower(btrim(coalesce(old.email, ''))) then
    update public.profiles
    set email = lower(btrim(new.email))
    where id = new.id
      and email is distinct from lower(btrim(new.email));
  end if;
  return new;
end;
$$;
revoke all on function private.sync_profile_email_from_auth() from public;

drop trigger if exists trg_auth_users_sync_profile_email on auth.users;
create trigger trg_auth_users_sync_profile_email
  after update of email on auth.users
  for each row execute function private.sync_profile_email_from_auth();

commit;
