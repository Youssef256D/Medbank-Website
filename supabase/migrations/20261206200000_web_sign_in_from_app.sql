-- Sign in to the payment website with the account already signed in to the
-- MedBank app on the same phone, without typing the password again.
--
-- A lecturer's payment link opens in the phone's browser (it must: the app
-- never shows or links to a payment, App Store 3.1.1). The page offers
-- "Continue with the MedBank app":
--
--   1. The page asks the `web-sign-in` Edge Function to start a request
--      (web_sign_in_start, service role). It gets back the request id, a
--      secret only the browser holds, and a two-digit number to show.
--   2. The page opens medbank://auth/web-sign-in?id=<id> — the id only,
--      never the secret. The app, signed in, shows the account and three
--      numbers; the student picks the one their browser shows
--      (approve_web_sign_in). One pick: a wrong one cancels the request.
--   3. The page asks the function every couple of seconds with id + secret
--      (web_sign_in_redeem, service role). Once approved, the function
--      returns a one-time magic-link token hash, redeemed by the page with
--      verifyOTP — the same way `sign-in-with-phone` signs in.
--
-- The number is what stops a planted request: someone who starts a request
-- and sends the victim the app link holds the number, and the victim does
-- not, so they cannot pick it except by a one-in-three guess — and the app
-- tells them to cancel when there is no number in their own browser.
-- Admin and creator accounts never sign in this way: a creator's session
-- reaches payout details, and those sign in with their password.
--
-- Requests are pending for 2 minutes, an approval must be redeemed within
-- 2 minutes of being given, and each request signs in once.

create table if not exists private.web_sign_in_requests (
  id uuid primary key default gen_random_uuid(),
  -- sha256 of the browser's secret, hex. The secret itself is never stored.
  secret_hash text not null,
  -- Who asked: a hash of the browser's IP address, for the start limit.
  requester_hash text not null,
  code smallint not null check (code between 10 and 99),
  -- The three numbers the app offers, in the order it shows them. Fixed at
  -- creation so asking twice cannot narrow down the right one.
  choices smallint[] not null check (cardinality(choices) = 3),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'denied', 'used')),
  user_id uuid references auth.users on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '2 minutes',
  approved_at timestamptz,
  used_at timestamptz
);
create index if not exists web_sign_in_requests_requester_idx
  on private.web_sign_in_requests (requester_hash, created_at);
create index if not exists web_sign_in_requests_created_idx
  on private.web_sign_in_requests (created_at);

alter table private.web_sign_in_requests enable row level security;

-- Starts a request. Service role only (the Edge Function), which passes a
-- hash of the caller's IP: ten requests in ten minutes from one address and
-- it is refused, so the table cannot be flooded.
create or replace function public.web_sign_in_start(
  p_secret_hash text,
  p_requester_hash text
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  recent integer;
  v_code smallint;
  v_other smallint[];
  v_choices smallint[];
  v_id uuid;
begin
  if coalesce(p_secret_hash, '') !~ '^[0-9a-f]{64}$'
     or coalesce(p_requester_hash, '') = '' then
    raise exception 'INVALID_REQUEST';
  end if;

  delete from private.web_sign_in_requests
  where created_at < now() - interval '1 day';

  select count(*) into recent
  from private.web_sign_in_requests r
  where r.requester_hash = p_requester_hash
    and r.created_at > now() - interval '10 minutes';
  if recent >= 10 then
    return jsonb_build_object('throttled', true);
  end if;

  v_code := 10 + floor(random() * 90)::smallint;
  -- Two other two-digit numbers, different from it and from each other.
  select array_agg(n) into v_other
  from (
    select n from generate_series(10, 99) as g(n)
    where n <> v_code
    order by random()
    limit 2
  ) picked;
  select array_agg(n order by random()) into v_choices
  from unnest(v_other || v_code) as u(n);

  insert into private.web_sign_in_requests
    (secret_hash, requester_hash, code, choices)
  values (p_secret_hash, p_requester_hash, v_code, v_choices)
  returning id into v_id;

  return jsonb_build_object(
    'throttled', false,
    'id', v_id,
    'code', v_code,
    'expires_at', now() + interval '2 minutes'
  );
end;
$function$;

-- What the app shows before the student decides: the three numbers and how
-- long is left. Signed-in accounts only; the answer is never the code.
create or replace function public.get_web_sign_in_request(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  r private.web_sign_in_requests%rowtype;
  v_role text;
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;
  select p.role into v_role from public.profiles p where p.id = auth.uid();
  if v_role in ('admin', 'creator') then
    raise exception 'WEB_SIGN_IN_NOT_FOR_STAFF';
  end if;

  select * into r from private.web_sign_in_requests where id = p_id;
  if not found or r.status <> 'pending' or r.expires_at <= now() then
    raise exception 'WEB_SIGN_IN_EXPIRED';
  end if;

  return jsonb_build_object(
    'choices', to_jsonb(r.choices),
    'expires_at', r.expires_at
  );
end;
$function$;

-- The student's answer. The right number approves the request for the
-- account that is signed in; a wrong one cancels it, so it cannot be
-- guessed by trying again.
create or replace function public.approve_web_sign_in(p_id uuid, p_code integer)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  r private.web_sign_in_requests%rowtype;
  v_role text;
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;
  select p.role into v_role from public.profiles p where p.id = auth.uid();
  if v_role in ('admin', 'creator') then
    raise exception 'WEB_SIGN_IN_NOT_FOR_STAFF';
  end if;

  select * into r from private.web_sign_in_requests where id = p_id for update;
  if not found or r.status <> 'pending' or r.expires_at <= now() then
    raise exception 'WEB_SIGN_IN_EXPIRED';
  end if;

  if p_code is distinct from r.code then
    update private.web_sign_in_requests set status = 'denied' where id = p_id;
    return 'WRONG_NUMBER';
  end if;

  update private.web_sign_in_requests
  set status = 'approved',
      user_id = auth.uid(),
      approved_at = now(),
      expires_at = now() + interval '2 minutes'
  where id = p_id;
  return 'APPROVED';
end;
$function$;

-- "This wasn't me": cancels a pending request.
create or replace function public.deny_web_sign_in(p_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;
  update private.web_sign_in_requests
  set status = 'denied'
  where id = p_id and status = 'pending';
end;
$function$;

-- The browser asking whether it may sign in. Service role only; the Edge
-- Function passes the secret's hash. Answers `pending`, `denied`, `expired`,
-- or `approved` with the account's email (once: the request is then used).
-- The email goes only to the function, which turns it into a token; it is
-- never returned to the browser.
create or replace function public.web_sign_in_redeem(p_id uuid, p_secret_hash text)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  r private.web_sign_in_requests%rowtype;
  v_email text;
  v_confirmed boolean;
  v_banned boolean;
  v_role text;
begin
  select * into r from private.web_sign_in_requests where id = p_id for update;
  -- A wrong secret reads exactly like a missing request.
  if not found or r.secret_hash <> coalesce(p_secret_hash, '') then
    return jsonb_build_object('status', 'expired');
  end if;
  if r.status = 'denied' then
    return jsonb_build_object('status', 'denied');
  end if;
  if r.status = 'used' or r.expires_at <= now() then
    return jsonb_build_object('status', 'expired');
  end if;
  if r.status = 'pending' then
    return jsonb_build_object('status', 'pending');
  end if;

  update private.web_sign_in_requests
  set status = 'used', used_at = now()
  where id = p_id;

  select u.email,
         u.email_confirmed_at is not null,
         coalesce(u.banned_until > now(), false)
    into v_email, v_confirmed, v_banned
  from auth.users u
  where u.id = r.user_id and u.deleted_at is null;
  select p.role into v_role from public.profiles p where p.id = r.user_id;

  if v_email is null or v_email = '' or v_banned or not v_confirmed
     or v_role in ('admin', 'creator') then
    return jsonb_build_object('status', 'denied');
  end if;

  return jsonb_build_object('status', 'approved', 'email', v_email);
end;
$function$;

revoke all on function public.web_sign_in_start(text, text) from public, anon, authenticated;
revoke all on function public.web_sign_in_redeem(uuid, text) from public, anon, authenticated;
grant execute on function public.web_sign_in_start(text, text) to service_role;
grant execute on function public.web_sign_in_redeem(uuid, text) to service_role;

revoke all on function public.get_web_sign_in_request(uuid) from public, anon;
revoke all on function public.approve_web_sign_in(uuid, integer) from public, anon;
revoke all on function public.deny_web_sign_in(uuid) from public, anon;
grant execute on function public.get_web_sign_in_request(uuid) to authenticated;
grant execute on function public.approve_web_sign_in(uuid, integer) to authenticated;
grant execute on function public.deny_web_sign_in(uuid) to authenticated;
