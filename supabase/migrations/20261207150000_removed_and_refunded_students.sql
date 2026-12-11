-- Removed and refunded students (owner request 2026-12-07).
--
-- An admin takes a student out of a course in one of two ways:
--   * Remove: the student loses the course and is NOT billed, whether they
--     joined by coupon or by the lecturer's payment link. The lecturer sees a
--     removed payment with the rejected ones.
--   * Refund (link payments only): the student loses the course, the
--     lecturer is told to send the money back and sees it under Refunds, and
--     the student IS still billed, marked as refunded on the report.
-- "End of course" is neither: everyone it takes out is billed as before.
--
-- 20261207120000 kept a removed payment billed; this replaces that rule.

-- What became of an approved payment's access. Null: the student still has it.
alter table public.course_orders
  add column if not exists access_removal text;
alter table public.course_orders
  drop constraint if exists course_orders_access_removal_check;
alter table public.course_orders
  add constraint course_orders_access_removal_check
  check (access_removal in ('removed', 'refunded'));
update public.course_orders
set access_removal = 'removed'
where access_removed_at is not null and access_removal is null;

-- Every admin removal, so a used coupon of a removed student leaves the bill.
-- A coupon redeemed after the removal (the student came back) is billed again.
create table if not exists public.course_student_removals (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.platform_courses(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('removed', 'refunded')),
  removed_at timestamptz not null default now(),
  removed_by uuid references public.profiles(id) on delete set null
);
create index if not exists course_student_removals_course_user_idx
  on public.course_student_removals (course_id, user_id, removed_at);
alter table public.course_student_removals enable row level security;
drop policy if exists course_student_removals_admin_read on public.course_student_removals;
create policy course_student_removals_admin_read on public.course_student_removals
  for select to authenticated using ((select private.admin_has_area('video_courses')));

-- One function, two outcomes. The old two-argument version goes: the app
-- calls it by name with named arguments, which the new default still takes.
drop function if exists public.admin_remove_course_student(uuid, uuid);

create or replace function public.admin_remove_course_student(
  p_course_id uuid,
  p_user_id uuid,
  p_refund boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  kind_ text := case when coalesce(p_refund, false) then 'refunded' else 'removed' end;
  had_course integer;
  had_chapters integer;
  payments integer;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  if kind_ = 'refunded' and not exists (
    select 1 from public.course_orders
    where course_id = p_course_id and student_id = p_user_id
      and status = 'approved' and access_removal is null
  ) then
    raise exception 'NOTHING_TO_REFUND' using errcode = 'P0002';
  end if;

  delete from public.platform_course_module_entitlements
  where course_id = p_course_id and user_id = p_user_id;
  get diagnostics had_chapters = row_count;

  delete from public.platform_course_enrollments
  where course_id = p_course_id and user_id = p_user_id;
  get diagnostics had_course = row_count;

  if had_course = 0 and had_chapters = 0 then
    raise exception 'NOT_ENROLLED' using errcode = 'P0002';
  end if;

  delete from public.course_device_bindings
  where course_id = p_course_id and user_id = p_user_id;

  insert into public.course_student_removals (course_id, user_id, kind, removed_by)
  values (p_course_id, p_user_id, kind_, actor);

  update public.course_orders
  set access_removal = kind_, access_removed_at = now(), access_removed_by = actor
  where course_id = p_course_id and student_id = p_user_id
    and status = 'approved' and access_removal is null;
  get diagnostics payments = row_count;

  return jsonb_build_object(
    'ok', true,
    'kind', kind_,
    'chapters_removed', had_chapters,
    'payments_marked', payments
  );
end;
$$;
revoke all on function public.admin_remove_course_student(uuid, uuid, boolean) from public, anon;
grant execute on function public.admin_remove_course_student(uuid, uuid, boolean) to authenticated;

-- The lecturer is told to send a refunded payment back. From a trigger, so
-- the notifications guard lets it through whichever area the admin has.
-- `course-order::` opens Creator Studio → Payments.
create or replace function private.notify_owner_on_refund()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.access_removal is distinct from 'refunded'
     or old.access_removal is not distinct from new.access_removal
     or new.owner_id is null then
    return new;
  end if;
  begin
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    ) values (
      'course-order::' || new.id::text || '::refund',
      new.owner_id,
      'Refund: ' || new.course_name,
      'MedBank removed ' || coalesce(
        (select full_name from public.profiles where id = new.student_id), 'a student')
        || ' from the course. Send back '
        || to_char(new.amount, 'FM999G999G990D00') || ' ' || new.currency || '.',
      new.access_removed_by,
      'MedBank'
    )
    on conflict (external_id) do nothing;
  exception when others then
    raise warning 'refund alert failed: %', sqlerrm;
  end;
  return new;
end;
$$;
drop trigger if exists course_orders_notify_refund on public.course_orders;
create trigger course_orders_notify_refund
  after update of access_removal on public.course_orders
  for each row execute function private.notify_owner_on_refund();

-- The term's numbers (last defined in 20261206120000_course_orders.sql).
-- Removed students leave the bill: their link payments, and coupons they
-- redeemed before the removal. Refunded payments stay on it, counted apart.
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
  ), billed_coupons as (
    select c.* from term_coupons c
    where c.redeemed_at is not null
      and not exists (
        select 1 from public.course_student_removals r
        where r.course_id = p_course_id and r.user_id = c.redeemed_by
          and r.kind = 'removed' and r.removed_at >= c.redeemed_at
      )
  ), term_orders as (
    select o.* from public.course_orders o
    where o.course_id = p_course_id and o.term_report_id is null
      and o.status = 'approved'
      and o.access_removal is distinct from 'removed'
  ), enrolled as (
    select e.* from public.platform_course_enrollments e
    where e.course_id = p_course_id
  ), learners as (
    select user_id, access_scope = 'full' as full_access from enrolled
    union all
    select redeemed_by, coupon_type = 'full_course' from billed_coupons
    where redeemed_by is not null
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
      select count(distinct redeemed_by) from billed_coupons where redeemed_by is not null
    ),
    'students_by_payment', (select count(distinct student_id) from term_orders),
    'students_removed_by_admin', (
      select count(distinct r.user_id) from public.course_student_removals r
      where r.course_id = p_course_id and r.kind = 'removed'
        and r.removed_at >= coalesce(
          (select max(t.ended_at) from public.course_term_reports t
           where t.course_id = p_course_id), '-infinity'::timestamptz)
    ),
    'coupons_generated', (select count(*) from term_coupons),
    'coupons_used', (select count(*) from billed_coupons),
    'coupons_used_full', (
      select count(*) from billed_coupons where coupon_type = 'full_course'
    ),
    'coupons_used_module', (
      select count(*) from billed_coupons where coupon_type = 'module_access'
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
    'orders_refunded', (
      select count(*) from term_orders where access_removal = 'refunded'
    ),
    'orders_approved_full', (
      select count(*) from term_orders where jsonb_array_length(chapters) = 0
    ),
    'orders_approved_chapters', (
      select count(*) from term_orders where jsonb_array_length(chapters) > 0
    ),
    'orders_amount', (
      select coalesce(sum(amount), 0) from term_orders
      where access_removal is distinct from 'refunded'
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

-- The lecturer's list says what became of each payment (last defined in
-- 20261206220000_creator_payments_hide_ended_terms.sql).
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
        'access_removal', o.access_removal,
        'access_removed_at', o.access_removed_at,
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
        -- A lecturer no longer sees payments from a term they ended (the
        -- "End of course" button stamps each with that term's report). An
        -- admin still sees every payment, ended or not.
        and (admin or (c.owner_id = actor and o.term_report_id is null))
      order by o.submitted_at desc
      limit 1000
    ) listed
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.creator_list_course_orders(uuid) from public, anon;
grant execute on function public.creator_list_course_orders(uuid) to authenticated;

-- The admin overview too (last defined in 20261207120000_admin_remove_course_student.sql).
create or replace function public.admin_payment_links_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  window_ interval := private.course_order_review_window();
begin
  if (select auth.uid()) is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'generated_at', now(),
    'orders', coalesce((
      select jsonb_agg(item order by (item ->> 'submitted_at') desc)
      from (
        select jsonb_build_object(
          'id', o.id,
          'course_id', o.course_id,
          'course_name', coalesce(c.course_name, o.course_name),
          'owner_id', coalesce(c.owner_id, o.owner_id),
          'student_id', o.student_id,
          'chapters', o.chapters,
          'credit', o.credit,
          'amount', o.amount,
          'currency', o.currency,
          'method', o.method,
          'sender_name', o.sender_name,
          'sender_phone', o.sender_phone,
          'reference', o.reference,
          'reference_key', lower(regexp_replace(o.reference, '[^0-9A-Za-z]', '', 'g')),
          'proof_path', o.proof_path,
          'proof_hash', o.proof_sha256,
          'status', case
            when o.status = 'pending' and o.submitted_at <= now() - window_
              then 'expired' else o.status end,
          'submitted_at', o.submitted_at,
          'reviewed_at', o.reviewed_at,
          'reviewed_by', o.reviewed_by,
          'reviewer_name', r.full_name,
          'review_note', o.review_note,
          'access_removed_at', o.access_removed_at,
          'access_removal', o.access_removal,
          'student_name', p.full_name,
          'student_email', p.email,
          'student_phone', p.phone,
          'student_medbank_id', p.public_user_id
        ) as item
        from public.course_orders o
        left join public.platform_courses c on c.id = o.course_id
        left join public.profiles p on p.id = o.student_id
        left join public.profiles r on r.id = o.reviewed_by
        order by o.submitted_at desc
        limit 5000
      ) listed
    ), '[]'::jsonb),
    'courses', coalesce((
      select jsonb_agg(jsonb_build_object(
        'course_id', c.id,
        'course_name', c.course_name,
        'owner_id', c.owner_id,
        'sales_mode', private.course_sales_mode(c.id),
        'full_price', prices.full_price,
        'currency', coalesce(prices.currency, 'EGP'),
        'priced_chapters', (
          select count(*) from public.course_module_prices mp where mp.course_id = c.id
        )
      ) order by c.course_name)
      from public.platform_courses c
      left join public.course_prices prices on prices.course_id = c.id
      where exists (
          select 1 from public.course_sales_settings s
          where s.course_id = c.id and s.sales_mode <> 'coupons'
        )
        or exists (select 1 from public.course_orders o where o.course_id = c.id)
    ), '[]'::jsonb),
    'creators', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id,
        'name', p.full_name,
        'email', p.email,
        'medbank_id', p.public_user_id,
        'has_payout_name', coalesce(char_length(btrim(d.account_name)) > 0, false),
        'has_instapay', coalesce(
          d.instapay_username is not null or d.instapay_link is not null
            or d.instapay_qr is not null, false),
        'has_wallet', coalesce(d.wallet_number is not null, false)
      ) order by p.full_name)
      from public.profiles p
      left join public.lecturer_payout_details d on d.user_id = p.id
      where p.id in (
        select c.owner_id from public.platform_courses c
        where c.owner_id is not null and (
          exists (
            select 1 from public.course_sales_settings s
            where s.course_id = c.id and s.sales_mode <> 'coupons'
          )
          or exists (select 1 from public.course_orders o where o.course_id = c.id)
        )
        union
        select o.owner_id from public.course_orders o where o.owner_id is not null
      )
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function public.admin_payment_links_overview() from public, anon;
grant execute on function public.admin_payment_links_overview() to authenticated;
