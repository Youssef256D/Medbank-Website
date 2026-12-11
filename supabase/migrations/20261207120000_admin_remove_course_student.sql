-- Admins remove a student from a course, whatever got them in: a coupon, an
-- admin, or a payment through the lecturer's link (owner request
-- 2026-12-07). Only an admin: a lecturer can approve a payment but never
-- take a student out.
--
-- Deleting the enrollment row alone (what the app did before) left the
-- chapters a student had bought one by one, so a chapter buyer kept
-- watching. This takes the course, its chapters and its device binding in
-- one step, and marks the student's approved payments for the course as
-- removed, so the admin and the lecturer can see why access ended. The
-- payment itself stays approved: the money was paid and the term bill still
-- counts it.

alter table public.course_orders
  add column if not exists access_removed_at timestamptz,
  add column if not exists access_removed_by uuid
    references public.profiles(id) on delete set null;

create or replace function public.admin_remove_course_student(
  p_course_id uuid,
  p_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  had_course integer;
  had_chapters integer;
  payments integer;
begin
  if actor is null or not (select private.admin_has_area('video_courses')) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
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

  update public.course_orders
  set access_removed_at = now(), access_removed_by = actor
  where course_id = p_course_id and student_id = p_user_id
    and status = 'approved' and access_removed_at is null;
  get diagnostics payments = row_count;

  return jsonb_build_object(
    'ok', true,
    'chapters_removed', had_chapters,
    'payments_marked', payments
  );
end;
$$;

revoke all on function public.admin_remove_course_student(uuid, uuid) from public, anon;
grant execute on function public.admin_remove_course_student(uuid, uuid) to authenticated;

-- The overview now says when an approved payment's access was removed
-- (last defined in 20261206210000_admin_payment_links_overview.sql).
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
