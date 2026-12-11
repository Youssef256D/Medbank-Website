-- Send coupons generated before Creator Studio → Coupons existed (owner
-- request 2026-12-07).
--
-- A coupon is stored only as a hash, so the database cannot give an old code
-- back. An admin who kept the codes (a copied list, an exported sheet) pastes
-- them on the course's coupons page; each one is hashed and matched against
-- that course's coupons, and the matches go to `course_coupon_shares` exactly
-- as a fresh batch does (20261207180000), so the lecturer is notified once and
-- sees them, used or not. A code of another course, or one that matches
-- nothing, is only counted.
--
-- SQL scenarios: supabase/tests/course_orders/run.sh (creator_coupons.sql).

create or replace function public.admin_share_coupon_codes(
  p_course_id uuid,
  p_codes jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  owner uuid;
  total integer;
  matched integer;
  shared integer := 0;
begin
  if actor is null or not (select private.is_admin_user()) then
    raise exception 'UNAUTHORIZED' using errcode = '42501';
  end if;
  select c.owner_id into owner from public.platform_courses c where c.id = p_course_id;
  if not found then
    raise exception 'COURSE_UNAVAILABLE' using errcode = '22023';
  end if;
  if owner is null then
    raise exception 'NO_LECTURER' using errcode = '22023';
  end if;
  if p_codes is null or jsonb_typeof(p_codes) <> 'array'
     or jsonb_array_length(p_codes) = 0 or jsonb_array_length(p_codes) > 2000 then
    raise exception 'INVALID_QUANTITY' using errcode = '22023';
  end if;

  with pasted as (
    select distinct on (h) btrim(v) as code, h as code_hash
    from (
      select e #>> '{}' as v,
             extensions.digest(
               private.normalize_platform_coupon_code(e #>> '{}'), 'sha256') as h
      from jsonb_array_elements(p_codes) e
      where jsonb_typeof(e) = 'string'
        and private.normalize_platform_coupon_code(e #>> '{}') <> ''
    ) raw
    -- The dashed spelling, as the generator wrote it, if it was pasted.
    order by h, (v like '%-%') desc, v
  ),
  matches as (
    select c.id, c.course_id, upper(p.code) as code
    from pasted p
    join public.platform_course_coupons c
      on c.code_hash = p.code_hash and c.course_id = p_course_id
  ),
  added as (
    insert into public.course_coupon_shares (coupon_id, course_id, code, shared_by)
    select m.id, m.course_id, m.code, actor from matches m
    on conflict (coupon_id) do nothing
    returning 1
  )
  select (select count(*) from pasted), (select count(*) from matches),
         (select count(*) from added)
  into total, matched, shared;

  return jsonb_build_object(
    'ok', true,
    'shared', shared,
    'already_sent', matched - shared,
    'not_found', total - matched
  );
end;
$$;
revoke all on function public.admin_share_coupon_codes(uuid, jsonb) from public, anon;
grant execute on function public.admin_share_coupon_codes(uuid, jsonb) to authenticated;
