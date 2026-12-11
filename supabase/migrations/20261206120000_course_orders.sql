-- Course payments through a lecturer's payment link (owner request 2026-12-05).
--
-- A lecturer shares a link to a web page (the app's web build, /pay/<course>)
-- where a student picks the whole course or some chapters, pays the lecturer
-- directly with InstaPay or a mobile wallet, and uploads the transfer's
-- screenshot. That is an *order*: it waits for the lecturer (or an admin), who
-- approves it — the student gets the course exactly as a coupon would give it,
-- bound to their device — or rejects it with a reason. MedBank never holds the
-- money, and the student app never sells: nothing in it points to the page
-- (App Store 3.1.1, Google Play payments policy).
--
-- * An admin decides per course whether it is sold by coupons (today), the
--   link, or both (`course_sales_settings`). A lecturer cannot change it.
-- * The lecturer sets the prices (`course_prices`, `course_module_prices`)
--   and where the money goes (`lecturer_payout_details`).
-- * Students create orders only through `submit_course_order`, which checks
--   the sales mode, the audience, that they do not own it already, one
--   waiting order per course and a daily limit, and works the price out on
--   the server. The device the student last used is kept on the order;
--   approving binds the course to it, like a coupon binds to the device that
--   redeemed it.
-- * Nobody reviews it in 72 hours: it expires, and the student is told.
-- * The lecturer sees only name, email and MedBank ID of a student, plus what
--   the student typed on the order (the sender's name and number).
-- * End of course counts every approved order like a used coupon: one unit of
--   MedBank's fee each.

-- ─── Sales mode ─────────────────────────────────────────────────────────────

create table if not exists public.course_sales_settings (
  course_id uuid primary key references public.platform_courses(id) on delete cascade,
  sales_mode text not null default 'coupons'
    check (sales_mode in ('coupons', 'payment_link', 'both')),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);

alter table public.course_sales_settings enable row level security;
revoke all on public.course_sales_settings from anon;
grant select on public.course_sales_settings to authenticated;

-- The lecturer reads their courses'; admins all. Written by the function below.
drop policy if exists course_sales_settings_read on public.course_sales_settings;
create policy course_sales_settings_read on public.course_sales_settings
  for select to authenticated using (
    (select private.is_admin_user())
    or exists (
      select 1 from public.platform_courses c
      where c.id = course_id and c.owner_id = (select auth.uid())
    )
  );

create or replace function private.course_sales_mode(p_course_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select s.sales_mode from public.course_sales_settings s where s.course_id = p_course_id),
    'coupons'
  );
$$;
revoke all on function private.course_sales_mode(uuid) from public;

-- The lecturer of the course, or an admin.
create or replace function public.get_course_sales_mode(p_course_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  if not (
    (select private.is_admin_user())
    or exists (
      select 1 from public.platform_courses c
      where c.id = p_course_id and c.owner_id = (select auth.uid())
    )
  ) then
    return 'coupons';
  end if;
  return private.course_sales_mode(p_course_id);
end;
$$;
revoke all on function public.get_course_sales_mode(uuid) from public, anon;
grant execute on function public.get_course_sales_mode(uuid) to authenticated;

create or replace function public.admin_set_course_sales_mode(p_course_id uuid, p_mode text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('coupons', 'payment_link', 'both') then
    raise exception 'INVALID_SALES_MODE' using errcode = '22023';
  end if;
  if not exists (select 1 from public.platform_courses where id = p_course_id) then
    raise exception 'COURSE_NOT_FOUND' using errcode = 'P0002';
  end if;
  insert into public.course_sales_settings (course_id, sales_mode, updated_by)
  values (p_course_id, p_mode, (select auth.uid()))
  on conflict (course_id) do update
  set sales_mode = excluded.sales_mode, updated_at = now(), updated_by = excluded.updated_by;
  return jsonb_build_object('ok', true, 'sales_mode', p_mode);
end;
$$;
revoke all on function public.admin_set_course_sales_mode(uuid, text) from public, anon;
grant execute on function public.admin_set_course_sales_mode(uuid, text) to authenticated;

-- ─── Prices ─────────────────────────────────────────────────────────────────

-- full_price null: the whole course is not sold as one (chapters only).
create table if not exists public.course_prices (
  course_id uuid primary key references public.platform_courses(id) on delete cascade,
  full_price numeric(12, 2) check (full_price is null or full_price > 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  updated_at timestamptz not null default now()
);

-- A chapter sold on its own. No row: not sold alone.
create table if not exists public.course_module_prices (
  module_id uuid primary key references public.platform_course_modules(id) on delete cascade,
  course_id uuid not null references public.platform_courses(id) on delete cascade,
  price numeric(12, 2) not null check (price > 0),
  updated_at timestamptz not null default now()
);
create index if not exists course_module_prices_course_idx
  on public.course_module_prices (course_id);

alter table public.course_prices enable row level security;
alter table public.course_module_prices enable row level security;
revoke all on public.course_prices, public.course_module_prices from anon;
grant select on public.course_prices, public.course_module_prices to authenticated;

drop policy if exists course_prices_read on public.course_prices;
create policy course_prices_read on public.course_prices
  for select to authenticated using (
    (select private.is_admin_user())
    or exists (
      select 1 from public.platform_courses c
      where c.id = course_id and c.owner_id = (select auth.uid())
    )
  );
drop policy if exists course_module_prices_read on public.course_module_prices;
create policy course_module_prices_read on public.course_module_prices
  for select to authenticated using (
    (select private.is_admin_user())
    or exists (
      select 1 from public.platform_courses c
      where c.id = course_id and c.owner_id = (select auth.uid())
    )
  );

-- The price list a caller may see:
-- * the lecturer and admins: every chapter, with 0 for one not sold alone;
-- * a student: only when the course is sold by link, published and theirs to
--   see, and only the chapters on sale. Null otherwise.
create or replace function public.get_course_price_list(p_course_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  course public.platform_courses;
  manager boolean;
  prices public.course_prices;
begin
  if actor is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  select * into course from public.platform_courses where id = p_course_id;
  if not found then
    return null;
  end if;
  manager := course.owner_id = actor or (select private.is_admin_user());
  if not manager and (
    private.course_sales_mode(p_course_id) = 'coupons'
    or course.is_active is not true
    or course.is_published is not true
    or not private.user_in_video_course_audience(actor, p_course_id)
  ) then
    return null;
  end if;

  select * into prices from public.course_prices where course_id = p_course_id;

  return jsonb_build_object(
    'course_id', p_course_id,
    'full_price', prices.full_price,
    'currency', coalesce(prices.currency, 'EGP'),
    -- Every published chapter, on sale alone or not, for the page's summary.
    'chapter_count', (
      select count(*) from public.platform_course_modules m
      where m.course_id = p_course_id and m.is_published is true
    ),
    'chapters', coalesce((
      select jsonb_agg(jsonb_build_object(
        'module_id', m.id,
        'title', m.title,
        'price', coalesce(mp.price, 0)
      ) order by m.position, m.id)
      from public.platform_course_modules m
      left join public.course_module_prices mp on mp.module_id = m.id
      where m.course_id = p_course_id
        and (manager or (m.is_published is true and mp.price is not null))
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function public.get_course_price_list(uuid) from public, anon;
grant execute on function public.get_course_price_list(uuid) to authenticated;

-- p_chapters: [{"module_id": "...", "price": 120}]; a price of 0 or null takes
-- the chapter off sale. Chapters left out keep their price.
create or replace function public.save_course_prices(
  p_course_id uuid,
  p_full_price numeric,
  p_chapters jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  entry jsonb;
  v_module uuid;
  v_price numeric;
begin
  if actor is null or not (
    exists (select 1 from public.platform_courses c where c.id = p_course_id and c.owner_id = actor)
    or (select private.admin_has_area('video_courses'))
  ) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  if p_full_price is not null and p_full_price < 0 then
    raise exception 'INVALID_PRICE' using errcode = '22023';
  end if;

  insert into public.course_prices (course_id, full_price)
  values (p_course_id, nullif(round(p_full_price, 2), 0))
  on conflict (course_id) do update
  set full_price = excluded.full_price, updated_at = now();

  for entry in select * from jsonb_array_elements(coalesce(p_chapters, '[]'::jsonb)) loop
    v_module := (entry ->> 'module_id')::uuid;
    v_price := round(nullif(entry ->> 'price', '')::numeric, 2);
    if not exists (
      select 1 from public.platform_course_modules m
      where m.id = v_module and m.course_id = p_course_id
    ) then
      raise exception 'MODULE_NOT_IN_COURSE' using errcode = '22023';
    end if;
    if v_price is not null and v_price < 0 then
      raise exception 'INVALID_PRICE' using errcode = '22023';
    end if;
    if coalesce(v_price, 0) = 0 then
      delete from public.course_module_prices where module_id = v_module;
    else
      insert into public.course_module_prices (module_id, course_id, price)
      values (v_module, p_course_id, v_price)
      on conflict (module_id) do update set price = excluded.price, updated_at = now();
    end if;
  end loop;

  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.save_course_prices(uuid, numeric, jsonb) from public, anon;
grant execute on function public.save_course_prices(uuid, numeric, jsonb) to authenticated;

-- ─── Where the lecturer receives the money ──────────────────────────────────

create table if not exists public.lecturer_payout_details (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  account_name text not null check (char_length(btrim(account_name)) between 2 and 120),
  instapay_username text
    check (instapay_username is null or instapay_username ~ '^[A-Za-z0-9._@-]{2,80}$'),
  instapay_link text
    check (instapay_link is null or (instapay_link ~* '^https?://[^\s]+$' and char_length(instapay_link) <= 500)),
  instapay_qr text
    check (instapay_qr is null or (instapay_qr ~* '^https?://[^\s]+$' and char_length(instapay_qr) <= 1000)),
  wallet_number text check (wallet_number is null or wallet_number ~ '^\+?[0-9]{8,15}$'),
  updated_at timestamptz not null default now()
);

alter table public.lecturer_payout_details enable row level security;
revoke all on public.lecturer_payout_details from anon;
grant select, insert, update on public.lecturer_payout_details to authenticated;

drop policy if exists lecturer_payout_details_read on public.lecturer_payout_details;
create policy lecturer_payout_details_read on public.lecturer_payout_details
  for select to authenticated using (
    user_id = (select auth.uid()) or (select private.is_admin_user())
  );
drop policy if exists lecturer_payout_details_insert on public.lecturer_payout_details;
create policy lecturer_payout_details_insert on public.lecturer_payout_details
  for insert to authenticated with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid()) and p.role in ('creator', 'admin')
    )
  );
drop policy if exists lecturer_payout_details_update on public.lecturer_payout_details;
create policy lecturer_payout_details_update on public.lecturer_payout_details
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- What a student sees on the pay step: the payout details of the course's
-- lecturer, only when the student may buy it.
create or replace function public.get_course_payout_details(p_course_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  course public.platform_courses;
  details public.lecturer_payout_details;
begin
  if actor is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  select * into course from public.platform_courses where id = p_course_id;
  if not found
     or private.course_sales_mode(p_course_id) = 'coupons'
     or course.is_active is not true
     or course.is_published is not true
     or not private.user_in_video_course_audience(actor, p_course_id) then
    return null;
  end if;
  select * into details from public.lecturer_payout_details where user_id = course.owner_id;
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'account_name', details.account_name,
    'instapay_username', details.instapay_username,
    'instapay_link', details.instapay_link,
    'instapay_qr', details.instapay_qr,
    'wallet_number', details.wallet_number
  );
end;
$$;
revoke all on function public.get_course_payout_details(uuid) from public, anon;
grant execute on function public.get_course_payout_details(uuid) to authenticated;

-- ─── Orders ─────────────────────────────────────────────────────────────────

create table if not exists public.course_orders (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.platform_courses(id) on delete cascade,
  student_id uuid not null references public.profiles(id) on delete cascade,
  -- The lecturer the money went to.
  owner_id uuid references public.profiles(id) on delete set null,
  course_name text not null,
  -- Empty: the whole course. Otherwise the chapters bought, with the title
  -- and price each had then: [{module_id, title, price}].
  chapters jsonb not null default '[]'::jsonb,
  -- Taken off the full course for chapters the student already owned.
  credit numeric(12, 2) not null default 0 check (credit >= 0),
  amount numeric(12, 2) not null check (amount >= 0),
  currency text not null default 'EGP',
  method text not null check (method in ('instapay', 'wallet')),
  sender_name text not null check (char_length(btrim(sender_name)) between 2 and 120),
  sender_phone text check (sender_phone is null or char_length(sender_phone) <= 80),
  reference text check (reference is null or char_length(reference) <= 80),
  proof_path text not null,
  proof_sha256 text check (proof_sha256 is null or proof_sha256 ~ '^[0-9a-f]{64}$'),
  device_id text,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected', 'expired')),
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id) on delete set null,
  review_note text check (review_note is null or char_length(review_note) <= 500),
  term_report_id uuid references public.course_term_reports(id) on delete set null
);
create unique index if not exists course_orders_one_pending
  on public.course_orders (student_id, course_id) where status = 'pending';
create index if not exists course_orders_student_idx
  on public.course_orders (student_id, submitted_at desc);
create index if not exists course_orders_course_idx
  on public.course_orders (course_id, submitted_at desc);
create index if not exists course_orders_owner_idx
  on public.course_orders (owner_id, submitted_at desc);
create index if not exists course_orders_pending_idx
  on public.course_orders (submitted_at) where status = 'pending';
create index if not exists course_orders_proof_hash_idx
  on public.course_orders (proof_sha256) where proof_sha256 is not null;
create index if not exists course_orders_reference_idx
  on public.course_orders (lower(regexp_replace(reference, '[^0-9A-Za-z]', '', 'g')))
  where reference is not null;

alter table public.course_orders enable row level security;
revoke all on public.course_orders from anon;
grant select on public.course_orders to authenticated;

-- A student reads their own orders; admins all. Lecturers read through
-- creator_list_course_orders, which leaves out what they may not see.
drop policy if exists course_orders_read on public.course_orders;
create policy course_orders_read on public.course_orders
  for select to authenticated using (
    student_id = (select auth.uid()) or (select private.is_admin_user())
  );

-- Orders nobody reviewed lapse after this long.
create or replace function private.course_order_review_window()
returns interval
language sql
immutable
set search_path = ''
as $$ select interval '72 hours' $$;

create or replace function public.submit_course_order(
  p_course_id uuid,
  p_module_ids uuid[],
  p_method text,
  p_sender_name text,
  p_sender_phone text,
  p_reference text,
  p_proof_path text,
  p_proof_sha256 text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  course public.platform_courses;
  prices public.course_prices;
  payout public.lecturer_payout_details;
  wanted uuid[] := coalesce(p_module_ids, '{}'::uuid[]);
  chapters jsonb := '[]'::jsonb;
  priced integer;
  v_amount numeric;
  v_credit numeric := 0;
  v_order uuid;
begin
  if actor is null or not exists (
    select 1 from public.profiles p
    where p.id = actor
      and p.role = 'student'
      and p.approved is true
      and p.courses_access_enabled is true
  ) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into course from public.platform_courses where id = p_course_id;
  -- A course outside the student's organizations answers like an unavailable
  -- one, so the link does not reveal that it exists.
  if not found
     or course.is_active is not true
     or course.is_published is not true
     or not private.user_in_video_course_audience(actor, p_course_id) then
    raise exception 'COURSE_UNAVAILABLE' using errcode = 'P0002';
  end if;
  if private.course_sales_mode(p_course_id) = 'coupons' then
    raise exception 'NOT_SOLD_BY_LINK' using errcode = '22023';
  end if;

  select * into payout from public.lecturer_payout_details where user_id = course.owner_id;
  if not found or p_method is null or p_method not in ('instapay', 'wallet')
     or (p_method = 'instapay' and coalesce(payout.instapay_username, payout.instapay_link, payout.instapay_qr) is null)
     or (p_method = 'wallet' and payout.wallet_number is null) then
    raise exception 'METHOD_UNAVAILABLE' using errcode = '22023';
  end if;

  if char_length(btrim(coalesce(p_sender_name, ''))) < 2 then
    raise exception 'SENDER_NAME_REQUIRED' using errcode = '22023';
  end if;

  if p_proof_path is null
     or split_part(p_proof_path, '/', 1) <> actor::text
     or split_part(p_proof_path, '/', 2) <> 'orders'
     or not exists (
       select 1 from storage.objects o
       where o.bucket_id = 'payment-proofs' and o.name = p_proof_path
     ) then
    raise exception 'IMAGE_MISSING' using errcode = '22023';
  end if;
  if exists (select 1 from public.course_orders where proof_path = p_proof_path) then
    raise exception 'IMAGE_MISSING' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.course_orders o
    where o.student_id = actor and o.course_id = p_course_id and o.status = 'pending'
      and o.submitted_at > now() - private.course_order_review_window()
  ) then
    raise exception 'ORDER_PENDING' using errcode = '22023';
  end if;
  -- One that ran out while nobody looked no longer blocks a new one.
  update public.course_orders
  set status = 'expired', reviewed_at = now()
  where student_id = actor and course_id = p_course_id and status = 'pending';

  if (
    select count(*) from public.course_orders o
    where o.student_id = actor and o.submitted_at > now() - interval '24 hours'
  ) >= 5 then
    raise exception 'TOO_MANY_ORDERS' using errcode = '22023';
  end if;

  select * into prices from public.course_prices where course_id = p_course_id;

  if cardinality(wanted) = 0 then
    -- The whole course.
    if prices.full_price is null then
      raise exception 'NOT_FOR_SALE' using errcode = '22023';
    end if;
    if exists (
      select 1 from public.platform_course_enrollments e
      where e.user_id = actor and e.course_id = p_course_id and e.access_scope = 'full'
    ) then
      raise exception 'ALREADY_HAS_ACCESS' using errcode = '22023';
    end if;
    -- Chapters the student owns count at today's price, never below zero.
    select least(coalesce(sum(mp.price), 0), prices.full_price) into v_credit
    from public.platform_course_module_entitlements me
    join public.course_module_prices mp on mp.module_id = me.module_id
    where me.user_id = actor and me.course_id = p_course_id;
    v_amount := prices.full_price - v_credit;
  else
    select count(*), coalesce(sum(mp.price), 0),
      coalesce(jsonb_agg(jsonb_build_object(
        'module_id', m.id, 'title', m.title, 'price', mp.price
      ) order by m.position, m.id), '[]'::jsonb)
    into priced, v_amount, chapters
    from public.platform_course_modules m
    join public.course_module_prices mp on mp.module_id = m.id
    where m.id = any(wanted) and m.course_id = p_course_id and m.is_published is true;
    if priced <> (select count(distinct x) from unnest(wanted) x) then
      raise exception 'NOT_FOR_SALE' using errcode = '22023';
    end if;
    if exists (
      select 1 from public.platform_course_enrollments e
      where e.user_id = actor and e.course_id = p_course_id and e.access_scope = 'full'
    ) or exists (
      select 1 from public.platform_course_module_entitlements me
      where me.user_id = actor and me.module_id = any(wanted)
    ) then
      raise exception 'ALREADY_HAS_ACCESS' using errcode = '22023';
    end if;
  end if;

  if v_amount <= 0 then
    raise exception 'NOTHING_TO_PAY' using errcode = '22023';
  end if;

  insert into public.course_orders (
    course_id, student_id, owner_id, course_name, chapters, credit, amount,
    currency, method, sender_name, sender_phone, reference, proof_path,
    proof_sha256, device_id
  ) values (
    p_course_id, actor, course.owner_id, course.course_name, chapters,
    round(v_credit, 2), round(v_amount, 2), coalesce(prices.currency, 'EGP'),
    p_method, btrim(p_sender_name), nullif(btrim(p_sender_phone), ''),
    nullif(btrim(p_reference), ''), p_proof_path, lower(nullif(btrim(p_proof_sha256), '')),
    private.likely_request_device(actor)
  )
  returning id into v_order;

  return jsonb_build_object('ok', true, 'order_id', v_order, 'amount', round(v_amount, 2));
end;
$$;
revoke all on function public.submit_course_order(uuid, uuid[], text, text, text, text, text, text) from public, anon;
grant execute on function public.submit_course_order(uuid, uuid[], text, text, text, text, text, text) to authenticated;

-- The lecturer's orders (or, for an admin, every order; p_course_id narrows
-- either), newest first, with the student's name, email and MedBank ID and
-- the warnings to look at twice.
create or replace function public.creator_list_course_orders(p_course_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  admin boolean := (select private.admin_has_area('video_courses'));
begin
  if actor is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(item order by (item ->> 'submitted_at') desc)
    from (
      select jsonb_build_object(
        'id', o.id,
        'course_id', o.course_id,
        'course_name', coalesce(c.course_name, o.course_name),
        'chapters', o.chapters,
        'credit', o.credit,
        'amount', o.amount,
        'currency', o.currency,
        'method', o.method,
        'sender_name', o.sender_name,
        'sender_phone', o.sender_phone,
        'reference', o.reference,
        'proof_path', o.proof_path,
        'status', case
          when o.status = 'pending' and o.submitted_at <= now() - private.course_order_review_window()
            then 'expired' else o.status end,
        'submitted_at', o.submitted_at,
        'reviewed_at', o.reviewed_at,
        'review_note', o.review_note,
        'term_report_id', o.term_report_id,
        'student_name', p.full_name,
        'student_email', p.email,
        'student_medbank_id', p.public_user_id,
        'same_screenshot', o.proof_sha256 is not null and exists (
          select 1 from public.course_orders x
          where x.id <> o.id and x.proof_sha256 = o.proof_sha256
        ),
        'same_reference', o.reference is not null and exists (
          select 1 from public.course_orders x
          where x.id <> o.id and x.reference is not null
            and lower(regexp_replace(x.reference, '[^0-9A-Za-z]', '', 'g'))
              = lower(regexp_replace(o.reference, '[^0-9A-Za-z]', '', 'g'))
        )
      ) as item
      from public.course_orders o
      left join public.platform_courses c on c.id = o.course_id
      left join public.profiles p on p.id = o.student_id
      where (p_course_id is null or o.course_id = p_course_id)
        and (admin or c.owner_id = actor)
      order by o.submitted_at desc
      limit 1000
    ) listed
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.creator_list_course_orders(uuid) from public, anon;
grant execute on function public.creator_list_course_orders(uuid) to authenticated;

-- The lecturer of the course, or an admin, approves (the student gets the
-- course, like a coupon) or rejects with a reason the student is shown.
create or replace function public.review_course_order(
  p_order_id uuid,
  p_approve boolean,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  o public.course_orders;
  course public.platform_courses;
  module_ids uuid[];
  v_device text;
begin
  if actor is null then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  select * into o from public.course_orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND' using errcode = 'P0002';
  end if;
  select * into course from public.platform_courses where id = o.course_id;
  if not (
    course.owner_id = actor
    or (select private.admin_has_area('video_courses'))
  ) then
    -- Someone else's order looks like no order at all.
    raise exception 'ORDER_NOT_FOUND' using errcode = 'P0002';
  end if;
  if o.status <> 'pending' then
    raise exception 'ALREADY_REVIEWED' using errcode = '22023';
  end if;
  if o.submitted_at <= now() - private.course_order_review_window() then
    raise exception 'ORDER_EXPIRED' using errcode = '22023';
  end if;

  if not coalesce(p_approve, false) then
    if char_length(btrim(coalesce(p_reason, ''))) < 2 then
      raise exception 'REASON_REQUIRED' using errcode = '22023';
    end if;
    update public.course_orders
    set status = 'rejected', reviewed_at = now(), reviewed_by = actor,
        review_note = left(btrim(p_reason), 500)
    where id = p_order_id;
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;

  if jsonb_array_length(o.chapters) = 0 then
    insert into public.platform_course_enrollments (
      user_id, course_id, assigned_by, access_scope, access_source
    ) values (o.student_id, o.course_id, actor, 'full', 'payment')
    on conflict (user_id, course_id) do update
    set access_scope = 'full', access_source = 'payment';
  else
    select coalesce(array_agg((c ->> 'module_id')::uuid), '{}'::uuid[])
    into module_ids
    from jsonb_array_elements(o.chapters) c;

    insert into public.platform_course_enrollments (
      user_id, course_id, assigned_by, access_scope, access_source
    ) values (o.student_id, o.course_id, actor, 'partial', 'payment')
    on conflict (user_id, course_id) do nothing;

    insert into public.platform_course_module_entitlements (
      user_id, course_id, module_id, grant_source, granted_by
    )
    select o.student_id, o.course_id, m.id, 'payment', actor
    from public.platform_course_modules m
    where m.id = any(module_ids) and m.course_id = o.course_id
    on conflict (user_id, module_id) do nothing;
  end if;

  -- The device: the one on the order if the student still has it, otherwise
  -- their only device. A course already on a device stays there (a chapter
  -- must not open the course on a second phone); with none, the next device
  -- that opens the app takes it (bind_unbound_courses).
  if not exists (
    select 1 from public.course_device_bindings b
    where b.user_id = o.student_id and b.course_id = o.course_id
  ) then
    select d.device_id into v_device
    from public.user_devices d
    where d.user_id = o.student_id and d.device_id = o.device_id;
    if v_device is null and (
      select count(*) from public.user_devices d where d.user_id = o.student_id
    ) = 1 then
      select d.device_id into v_device from public.user_devices d where d.user_id = o.student_id;
    end if;
    if v_device is not null then
      insert into public.course_device_bindings (user_id, course_id, device_id, source, bound_by)
      values (o.student_id, o.course_id, v_device, 'payment', actor)
      on conflict do nothing;
    end if;
  end if;

  update public.course_orders
  set status = 'approved', reviewed_at = now(), reviewed_by = actor, review_note = null
  where id = p_order_id;

  return jsonb_build_object('ok', true, 'status', 'approved');
end;
$$;
revoke all on function public.review_course_order(uuid, boolean, text) from public, anon;
grant execute on function public.review_course_order(uuid, boolean, text) to authenticated;

-- A course access the order binds itself; the "only device" trigger must not
-- bind it first under the admin's name.
do $$
declare
  c text;
begin
  -- Whatever the source check is called, it is replaced.
  for c in
    select con.conname from pg_constraint con
    where con.conrelid = 'public.course_device_bindings'::regclass
      and con.contype = 'c'
      and pg_get_constraintdef(con.oid) like '%source%'
  loop
    execute format('alter table public.course_device_bindings drop constraint %I', c);
  end loop;
end;
$$;
alter table public.course_device_bindings
  add constraint course_device_bindings_source_check
    check (source in ('coupon', 'admin', 'first_device', 'backfill', 'moved', 'payment'));

create or replace function private.bind_new_access_to_only_device()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_device text;
begin
  -- Coupons and payments bind themselves.
  -- (Nested: PL/pgSQL may read a field the other table lacks before `and`
  -- decides.)
  if tg_table_name = 'platform_course_enrollments' then
    if new.access_source in ('coupon', 'payment') then
      return null;
    end if;
  elsif new.grant_source in ('coupon', 'payment') then
    return null;
  end if;
  if exists (
    select 1 from public.course_device_bindings b
    where b.user_id = new.user_id and b.course_id = new.course_id
  ) then
    return null;
  end if;
  if (select count(*) from public.user_devices d where d.user_id = new.user_id) = 1 then
    select d.device_id into v_device from public.user_devices d where d.user_id = new.user_id;
    insert into public.course_device_bindings
      (user_id, course_id, device_id, source, bound_by)
    values (new.user_id, new.course_id, v_device, 'admin', (select auth.uid()))
    on conflict do nothing;
  end if;
  return null;
end;
$$;

-- ─── Expiry ─────────────────────────────────────────────────────────────────

create or replace function private.expire_course_orders()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  update public.course_orders
  set status = 'expired', reviewed_at = now()
  where status = 'pending'
    and submitted_at <= now() - private.course_order_review_window();
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke all on function private.expire_course_orders() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid)
    from cron.job where jobname = 'expire-course-orders';
    perform cron.schedule(
      'expire-course-orders',
      '7 * * * *',
      'select private.expire_course_orders()'
    );
  end if;
end;
$$;

-- ─── Screenshots ────────────────────────────────────────────────────────────
-- In the same private bucket as the lecturers' own, under
-- `<student id>/orders/<file>`. The student writes and reads their folder
-- (payment_proofs_read already lets them read it); the course's lecturer reads
-- the screenshots sent for their courses; admins read everything.

drop policy if exists course_order_proofs_insert on storage.objects;
create policy course_order_proofs_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'payment-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and (storage.foldername(name))[2] = 'orders'
  );

-- Security definer: the lecturer cannot select orders themselves.
create or replace function private.lecturer_can_read_order_proof(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.course_orders o
    join public.platform_courses c on c.id = o.course_id
    where o.proof_path = p_path and c.owner_id = (select auth.uid())
  );
$$;
revoke all on function private.lecturer_can_read_order_proof(text) from public, anon;
grant execute on function private.lecturer_can_read_order_proof(text) to authenticated;

drop policy if exists course_order_proofs_lecturer_read on storage.objects;
create policy course_order_proofs_lecturer_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'payment-proofs'
    and (storage.foldername(name))[2] = 'orders'
    and private.lecturer_can_read_order_proof(name)
  );

-- ─── Notifications ──────────────────────────────────────────────────────────
-- From triggers (depth 2), so they are written whoever acted.

create or replace function private.notify_owner_on_course_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  student text;
begin
  if new.owner_id is null then
    return new;
  end if;
  begin
    select full_name into student from public.profiles where id = new.student_id;
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    ) values (
      'course-order::' || new.id::text,
      new.owner_id,
      'New payment: ' || new.course_name,
      coalesce(student, 'A student') || ' sent '
        || to_char(new.amount, 'FM999G999G990D00') || ' ' || new.currency
        || '. Approve it within 72 hours.',
      new.student_id,
      'MedBank'
    );
  exception when others then
    raise warning 'course order alert failed: %', sqlerrm;
  end;
  return new;
end;
$$;

drop trigger if exists course_orders_notify_owner on public.course_orders;
create trigger course_orders_notify_owner
  after insert on public.course_orders
  for each row execute function private.notify_owner_on_course_order();

create or replace function private.notify_student_on_course_order_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = old.status or new.status = 'pending' then
    return new;
  end if;
  begin
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    ) values (
      'course-order-' || new.status || '::' || new.id::text,
      new.student_id,
      case new.status
        when 'approved' then 'Course unlocked: ' || new.course_name
        when 'rejected' then 'Payment not approved: ' || new.course_name
        else 'Payment not reviewed: ' || new.course_name
      end,
      case new.status
        when 'approved' then 'Your payment was approved. Open the course in the app.'
        when 'rejected' then coalesce(new.review_note, 'Your lecturer could not confirm the transfer.')
          || ' You can send it again from the payment link.'
        when 'expired' then case
          when new.review_note = 'COURSE_ENDED' then 'The course ended before your payment was reviewed. Contact your lecturer.'
          else 'Nobody reviewed it in 72 hours. Contact your lecturer, or send it again.'
        end
        else ''
      end,
      new.reviewed_by,
      'MedBank'
    );
  exception when others then
    raise warning 'course order status alert failed: %', sqlerrm;
  end;
  return new;
end;
$$;

drop trigger if exists course_orders_notify_student on public.course_orders;
create trigger course_orders_notify_student
  after update of status on public.course_orders
  for each row execute function private.notify_student_on_course_order_status();

-- ─── End of course counts approved orders like used coupons ────────────────

alter table public.course_term_reports
  add column if not exists orders_approved integer not null default 0
    check (orders_approved >= 0);

-- Last defined in 20261204200000_course_term_payment_proofs.sql; adds the
-- term's approved orders (and their students).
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
  ), term_orders as (
    select o.* from public.course_orders o
    where o.course_id = p_course_id and o.term_report_id is null
      and o.status = 'approved'
  ), enrolled as (
    select e.* from public.platform_course_enrollments e
    where e.course_id = p_course_id
  ), learners as (
    select user_id, access_scope = 'full' as full_access from enrolled
    union all
    select redeemed_by, coupon_type = 'full_course' from term_coupons
    where redeemed_at is not null and redeemed_by is not null
    union all
    select student_id, jsonb_array_length(chapters) = 0 from term_orders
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
    'students_by_payment', (select count(distinct student_id) from term_orders),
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
    'orders_approved', (select count(*) from term_orders),
    'orders_approved_full', (
      select count(*) from term_orders where jsonb_array_length(chapters) = 0
    ),
    'orders_approved_chapters', (
      select count(*) from term_orders where jsonb_array_length(chapters) > 0
    ),
    'orders_amount', (select coalesce(sum(amount), 0) from term_orders),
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

-- Last defined in 20261204150000_course_end_of_term.sql.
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
  used integer;
  paid integer;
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
  used := (stats ->> 'coupons_used')::integer;
  paid := (stats ->> 'orders_approved')::integer;
  select * into settings from public.course_billing_settings where id;

  return jsonb_build_object(
    'course_id', p_course_id,
    'stats', stats,
    'coupons_used', used,
    'orders_approved', paid,
    'coupon_price', price,
    'has_own_price', exists (
      select 1 from public.course_billing_overrides where course_id = p_course_id
    ),
    'currency', coalesce(settings.currency, 'EGP'),
    'amount_due', round((used + paid) * price, 2),
    'instapay_link', settings.instapay_link,
    'is_published', (select is_published from public.platform_courses where id = p_course_id),
    'orders_pending', (
      select count(*) from public.course_orders o
      where o.course_id = p_course_id and o.status = 'pending'
    )
  );
end;
$$;

-- Last defined in 20261205090000_end_course_back_to_draft.sql. Adds: approved
-- orders are billed like used coupons and stamped with the report; orders
-- still waiting expire (the student is told the course ended).
create or replace function public.admin_end_course_term(p_course_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'back_to_draft', back_to_draft
  );

  insert into public.course_term_reports (
    course_id, owner_id, term_number, course_name, term_started_at,
    ended_by, stats, coupons_used, orders_approved, coupon_price, currency,
    amount_due, instapay_link
  ) values (
    p_course_id, course.owner_id, next_term, course.course_name,
    coalesce(previous_end, (stats ->> 'first_coupon_at')::timestamptz, course.created_at),
    actor, stats, used, paid, price, coalesce(settings.currency, 'EGP'),
    round((used + paid) * price, 2), settings.instapay_link
  )
  returning id into report_id;

  -- The live numbers start again from zero.
  update public.platform_course_coupons
  set term_report_id = report_id
  where course_id = p_course_id and term_report_id is null;
  update public.course_orders
  set term_report_id = report_id
  where course_id = p_course_id and term_report_id is null;

  return jsonb_build_object('ok', true, 'report_id', report_id);
end;
$function$;
