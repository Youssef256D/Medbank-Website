-- APPLIED to production 2026-12-06.
--
-- A chapter whose lessons are all free previews is not sold on its own: every
-- student who can see the course already watches it. Owner request 2026-12-06.
--
-- * `get_course_price_list` leaves such chapters out, for the lecturer's
--   price setup and the student's payment page alike, and says how many it
--   left out (`free_chapter_count`) so the setup can explain why.
-- * `save_course_prices` takes no price for one (it removes any it had).
-- * A lesson becoming free, or a paid lesson leaving, removes the chapter's
--   price at once, so `submit_course_order` (which sells only priced
--   chapters) can never take money for it.
--
-- A chapter with no published lesson yet is not "free": it is still being
-- built, and its lecturer may price it ahead.

create or replace function private.course_module_is_free(p_module_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
      select 1 from public.platform_course_lessons l
      where l.module_id = p_module_id and l.is_published is true
    )
    and not exists (
      select 1 from public.platform_course_lessons l
      where l.module_id = p_module_id
        and l.is_published is true
        and l.is_free_preview is not true
    );
$$;
revoke all on function private.course_module_is_free(uuid) from public, anon;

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
    'free_chapter_count', (
      select count(*) from public.platform_course_modules m
      where m.course_id = p_course_id
        and (manager or m.is_published is true)
        and private.course_module_is_free(m.id)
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
        and not private.course_module_is_free(m.id)
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function public.get_course_price_list(uuid) from public, anon;
grant execute on function public.get_course_price_list(uuid) to authenticated;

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
    -- Free to watch already: never on sale.
    if coalesce(v_price, 0) = 0 or private.course_module_is_free(v_module) then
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

-- A chapter that has just become free loses its price.
create or replace function private.unprice_free_course_module()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  touched uuid;
begin
  for touched in
    select distinct x from unnest(array[
      case when tg_op <> 'DELETE' then new.module_id end,
      case when tg_op <> 'INSERT' then old.module_id end
    ]) x where x is not null
  loop
    if private.course_module_is_free(touched) then
      delete from public.course_module_prices where module_id = touched;
    end if;
  end loop;
  return null;
end;
$$;

drop trigger if exists unprice_free_course_module on public.platform_course_lessons;
create trigger unprice_free_course_module
  after insert or delete or update of is_free_preview, is_published, module_id
  on public.platform_course_lessons
  for each row execute function private.unprice_free_course_module();

-- Chapters already free today.
delete from public.course_module_prices mp
where private.course_module_is_free(mp.module_id);
