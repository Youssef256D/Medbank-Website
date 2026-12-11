-- Payments from an ended course term leave the lecturer's side
-- (owner request 2026-12-06): Creator Studio → Payments, a course's
-- payments and their counts all read creator_list_course_orders, so it
-- leaves out every order "End of course" stamped with a term report.
-- Admins keep every record: nothing is deleted, the admin payments overview
-- (admin_payment_links_overview) is untouched, and an admin calling this
-- function still gets everything.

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
