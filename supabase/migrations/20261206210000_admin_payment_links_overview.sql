-- Admin overview of payment-link sales (owner request 2026-12-06).
--
-- One read for the admin's "Payment links" page: every order with the
-- student, the lecturer and who reviewed it, every course that sells by link
-- (or has orders from when it did) with its prices, and each lecturer's
-- payout readiness. The app groups it by lecturer and works out the
-- insights (money, approval rates, review speed, fraud signs, what needs
-- attention) on the device: the numbers are small and the rules change more
-- often than the data.
--
-- Admins can already read `course_orders` (RLS), but not the lecturers'
-- payout details as a "ready or not" flag without reading the details
-- themselves, nor the screenshot hash, so this is one security definer
-- function behind the video courses area, like `admin_set_course_sales_mode`.
-- It returns no payout numbers: only whether each way to be paid is set.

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
