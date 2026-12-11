-- Creator Studio → Coupons names the student who used each code, and the
-- name opens that student's page (owner request 2026-12-12).
--
-- Nothing new is shown: creator_list_students already lists each enrolled
-- student of the lecturer's courses with the coupon they used. So a used
-- code names its student only while that student is still enrolled in the
-- course; a removed student, or one whose account is gone, stays unnamed.
create or replace function public.creator_list_course_coupons()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', c.id,
      'course_id', c.course_id,
      'course_name', pc.course_name,
      'code', s.code,
      'coupon_type', c.coupon_type,
      'chapters', coalesce((
        select jsonb_agg(m.title order by m.position, m.title)
        from public.platform_course_coupon_modules cm
        join public.platform_course_modules m on m.id = cm.module_id
        where cm.coupon_id = c.id), '[]'::jsonb),
      'is_enabled', c.is_enabled,
      'expires_at', c.expires_at,
      'redeemed_at', c.redeemed_at,
      'redeemed_by', case when en.user_id is not null then c.redeemed_by end,
      'redeemed_by_name', case when en.user_id is not null then p.full_name end,
      'shared_at', s.shared_at
    ) order by s.shared_at desc, s.code), '[]'::jsonb)
  from public.course_coupon_shares s
  join public.platform_course_coupons c on c.id = s.coupon_id
  join public.platform_courses pc on pc.id = s.course_id
  left join public.profiles p on p.id = c.redeemed_by
  left join lateral (
    select e.user_id
    from public.platform_course_enrollments e
    where e.user_id = c.redeemed_by and e.course_id = s.course_id
    limit 1
  ) en on true
  where pc.owner_id = (select auth.uid());
$$;
revoke all on function public.creator_list_course_coupons() from public, anon;
grant execute on function public.creator_list_course_coupons() to authenticated;
