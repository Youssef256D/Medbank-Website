-- ER Shift: daily Challenges, apart from the shift's own cases
-- (owner decision 2026-11-20).
--
-- 1. er_cases.challenge_on: a case with a date is a Challenge. It opens on
--    that Cairo day and stays open after it; it never appears on the
--    shift's map. One Challenge per day.
-- 2. Players cannot read a Challenge before its day (RLS), nor submit one.
-- 3. The daily case — the one today's leaderboard ranks — is today's
--    Challenge, and nothing else. A day with no Challenge has no daily
--    case. er_daily_cases (the old rotation over every case) is no longer
--    read.
-- 4. get_my_er_profile also says when the next Challenge opens.
--
-- Learning mode already never counts as the daily case (submit_er_attempt
-- checks p_learning), so a Challenge played with it is practice only.

alter table public.er_cases add column if not exists challenge_on date;

comment on column public.er_cases.challenge_on is
  'Set: the case is a daily Challenge that opens on this Cairo day and stays open. Null: a shift case.';

create unique index if not exists er_cases_challenge_on_key
  on public.er_cases (challenge_on) where challenge_on is not null;

drop policy if exists er_cases_read on public.er_cases;
create policy er_cases_read on public.er_cases
  for select to authenticated
  using (
    (
      is_published
      and private.can_play_er_shift((select auth.uid()))
      and (challenge_on is null or challenge_on <= private.er_today())
    )
    or private.is_admin_user()
  );

create or replace function private.er_daily_case()
returns text
language sql
stable
security definer
set search_path to ''
as $$
  select id from public.er_cases
   where is_published and challenge_on = private.er_today()
   limit 1;
$$;
revoke all on function private.er_daily_case() from public, anon, authenticated;

create or replace function public.get_my_er_profile()
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_daily text;
begin
  if not private.can_play_er_shift(v_uid) then
    return jsonb_build_object('can_play', false);
  end if;
  v_daily := private.er_daily_case();
  return jsonb_build_object(
    'can_play', true,
    'xp', coalesce((select sum(xp_gained) from public.er_attempts where user_id = v_uid), 0),
    'days', coalesce((
      select jsonb_agg(d order by d)
        from (select distinct day::text as d from public.er_attempts where user_id = v_uid) x
    ), '[]'::jsonb),
    'frozen', '[]'::jsonb,
    'stars', coalesce((
      select jsonb_object_agg(case_id, best)
        from (select case_id, max(stars) as best from public.er_attempts
               where user_id = v_uid group by case_id) x
    ), '{}'::jsonb),
    'today', private.er_today()::text,
    'daily_case_id', v_daily,
    'daily_done', exists (
      select 1 from public.er_attempts
       where user_id = v_uid and is_daily and day = private.er_today()
    ),
    'next_challenge_on', (
      select min(challenge_on)::text from public.er_cases
       where is_published and challenge_on > private.er_today()
    )
  );
end;
$$;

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
  v_grade jsonb;
  v_first boolean;
  v_daily boolean;
  v_day date := private.er_today();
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
  select body into v_body from public.er_cases
   where id = p_case_id and is_published
     and (challenge_on is null or challenge_on <= v_day);
  if v_body is null then
    raise exception 'Unknown case' using errcode = 'P0002';
  end if;

  v_grade := private.er_grade(v_body, p_actions, coalesce(p_learning, false));
  v_first := not exists (
    select 1 from public.er_attempts where user_id = v_uid and case_id = p_case_id
  );
  v_daily := not coalesce(p_learning, false)
    and p_case_id = private.er_daily_case()
    and not exists (
      select 1 from public.er_attempts
       where user_id = v_uid and is_daily and day = v_day
    );
  v_gained := case when v_first then (v_grade->>'xp')::int else 0 end;

  insert into public.er_attempts (
    user_id, case_id, started_at, day, actions, learning,
    stars, score, xp, xp_gained, outcome, minutes, first_try, is_daily
  ) values (
    v_uid, p_case_id, least(coalesce(p_started_at, now()), now()), v_day, p_actions,
    coalesce(p_learning, false),
    (v_grade->>'stars')::int, (v_grade->>'score')::int, (v_grade->>'xp')::int,
    v_gained, v_grade->>'kind', (v_grade->>'minutes')::int, v_first, v_daily
  );

  return v_grade || jsonb_build_object(
    'xp_gained', v_gained,
    'first_try', v_first,
    'is_daily', v_daily
  );
end;
$$;
