-- ER Shift: all-time leaderboard across all ER Shift doctors, Dr. display
-- names, and 2x XP for Challenge cases.
--
-- 1. private.er_doctor_display_name: formats a player's name as "Dr. First L."
--    (or "Dr. First" for a single name), stripping any repeated leading doctor
--    title (Dr./Dr/Doctor/د./د) without touching names like Drew or دعاء.
-- 2. public.submit_er_attempt: Challenge cases (`challenge_on is not null`)
--    played in normal Shift mode (`not p_learning`) award 2x XP. Learning mode
--    remains half normal XP with no 2x bonus.
-- 3. Backfill existing non-learning Challenge attempts to 2x XP.
-- 4. public.get_er_leaderboard: all-time leaderboard across every ER Shift
--    player (excluding admins, whose runs are previews), ranked by total XP
--    descending, then completed Challenge cases descending, then completed
--    cases descending. `get_er_daily_results` is kept intact for older builds.

create or replace function private.er_doctor_display_name(p_full_name text)
returns text
language sql
immutable
set search_path to ''
as $$
  select case
    when formatted is null then null
    else 'Dr. ' || formatted
  end
  from (
    select private.leaderboard_display_name(
      regexp_replace(
        btrim(coalesce(p_full_name, '')),
        '^(?:\s*(?:(?:dr\.|doctor\.?|د\.)\s*|(?:dr|د)(?:\s+|$)))+',
        '',
        'i'
      )
    ) as formatted
  ) as clean;
$$;

revoke all on function private.er_doctor_display_name(text) from public, anon, authenticated;

create or replace function public.submit_er_attempt(
  p_case_id text,
  p_actions jsonb,
  p_started_at timestamptz,
  p_learning boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_body jsonb;
  v_is_challenge boolean;
  v_learning boolean := coalesce(p_learning, false);
  v_grade jsonb;
  v_first boolean;
  v_daily boolean;
  v_day date := private.er_today();
  v_xp int;
  v_gained int;
begin
  if not private.can_play_er_shift(v_uid) then
    raise exception 'ER Shift is not available for this account' using errcode = '42501';
  end if;
  if jsonb_typeof(p_actions) is distinct from 'array'
     or jsonb_array_length(p_actions) > 600 then
    raise exception 'Invalid action log' using errcode = '22023';
  end if;
  -- A Challenge that has not opened yet is as unknown as a draft.
  select body, (challenge_on is not null)
    into v_body, v_is_challenge
    from public.er_cases
   where id = p_case_id and is_published
     and (challenge_on is null or challenge_on <= v_day);
  if v_body is null then
    raise exception 'Unknown case' using errcode = 'P0002';
  end if;

  v_grade := private.er_grade(v_body, p_actions, v_learning);
  v_xp := (v_grade->>'xp')::int;
  if v_is_challenge and not v_learning then
    v_xp := v_xp * 2;
    v_grade := jsonb_set(v_grade, '{xp}', to_jsonb(v_xp));
  end if;

  v_first := not exists (
    select 1 from public.er_attempts where user_id = v_uid and case_id = p_case_id
  );
  v_daily := not v_learning
    and p_case_id = private.er_daily_case()
    and not exists (
      select 1 from public.er_attempts
       where user_id = v_uid and is_daily and day = v_day
    );
  v_gained := case when v_first then v_xp else 0 end;

  insert into public.er_attempts (
    user_id, case_id, started_at, day, actions, learning,
    stars, score, xp, xp_gained, outcome, minutes, first_try, is_daily
  ) values (
    v_uid, p_case_id, least(coalesce(p_started_at, now()), now()), v_day, p_actions,
    v_learning,
    (v_grade->>'stars')::int, (v_grade->>'score')::int, v_xp,
    v_gained, v_grade->>'kind', (v_grade->>'minutes')::int, v_first, v_daily
  );

  return v_grade || jsonb_build_object(
    'xp_gained', v_gained,
    'first_try', v_first,
    'is_daily', v_daily
  );
end;
$$;

revoke all on function public.submit_er_attempt(text, jsonb, timestamptz, boolean) from public, anon;
grant execute on function public.submit_er_attempt(text, jsonb, timestamptz, boolean) to authenticated;

-- Backfill existing non-learning Challenge attempts to 2x XP.
update public.er_attempts a
   set xp = a.xp * 2,
       xp_gained = a.xp_gained * 2
  from public.er_cases c
 where c.id = a.case_id
   and c.challenge_on is not null
   and not a.learning;

create or replace function public.get_er_leaderboard(p_limit integer default 50)
returns table (
  rank integer,
  display_name text,
  xp integer,
  challenges_completed integer,
  cases_completed integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path to ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
begin
  if not private.can_play_er_shift(v_uid) then
    return;
  end if;

  return query
  with active_users as (
    select
      a.user_id,
      coalesce(sum(a.xp_gained), 0)::int as xp,
      count(distinct a.case_id) filter (
        where c.challenge_on is not null and not a.learning
      )::int as challenges_completed,
      count(distinct a.case_id)::int as cases_completed
    from public.er_attempts a
    join public.er_cases c on c.id = a.case_id
    group by a.user_id
    having coalesce(sum(a.xp_gained), 0) > 0
  ),
  eligible as (
    select
      au.user_id,
      p.full_name,
      au.xp,
      au.challenges_completed,
      au.cases_completed
    from active_users au
    join public.profiles p on p.id = au.user_id
    where p.role = 'student'
      and private.can_play_er_shift(p.id)
  ),
  ranked as (
    select
      (rank() over (
        order by e.xp desc, e.challenges_completed desc, e.cases_completed desc
      ))::int as place,
      e.user_id,
      e.full_name,
      e.xp,
      e.challenges_completed,
      e.cases_completed
    from eligible e
  ),
  picked as (
    select r.place, r.user_id, r.full_name, r.xp, r.challenges_completed, r.cases_completed
    from ranked r
    where r.place <= v_limit or r.user_id = v_uid
  )
  select
    pk.place,
    case
      when pk.user_id = v_uid then private.er_doctor_display_name(pk.full_name)
      when exists (select 1 from public.leaderboard_hidden h where h.user_id = pk.user_id) then null
      else private.er_doctor_display_name(pk.full_name)
    end,
    pk.xp,
    pk.challenges_completed,
    pk.cases_completed,
    pk.user_id = v_uid
  from picked pk
  order by pk.place asc, pk.xp desc, pk.challenges_completed desc, pk.full_name asc;
end;
$$;

revoke all on function public.get_er_leaderboard(integer) from public, anon;
grant execute on function public.get_er_leaderboard(integer) to authenticated;
