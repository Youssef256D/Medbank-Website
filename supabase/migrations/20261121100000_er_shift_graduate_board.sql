-- ER Shift: interns and residents rank together on today's case.
--
-- get_er_daily_results listed only people who share an ER Shift
-- organization with the caller. Medicine graduates (profiles.training_stage,
-- 20261120090000_er_shift_graduates) play through their stage, not an
-- organization, so each of them saw only themselves. Now a graduate also
-- sees every approved graduate at their own university — the same circle
-- the MCQ leaderboard uses (one university). Organization friends are
-- unchanged, and someone who is both sees both. Names, hiding and order
-- are as before.
create or replace function public.get_er_daily_results()
returns table (
  rank integer,
  display_name text,
  stars integer,
  score integer,
  minutes integer,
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
begin
  if not private.can_play_er_shift(v_uid) then
    return;
  end if;
  return query
  with friends as (
    select v_uid as user_id
    union
    select other.user_id
      from public.organization_members mine
      join public.organizations o on o.id = mine.organization_id and o.er_shift_enabled
      join public.organization_members other on other.organization_id = mine.organization_id
     where mine.user_id = v_uid
    union
    select g.id
      from public.profiles me
      join public.profiles g
        on g.university_id = me.university_id
       and g.training_stage is not null
       and g.role = 'student'
       and g.approved
     where me.id = v_uid
       and me.training_stage is not null
       and me.university_id is not null
  ),
  firsts as (
    select distinct on (a.user_id) a.user_id, a.stars, a.score, a.minutes
      from public.er_attempts a
      join friends f on f.user_id = a.user_id
     where a.is_daily and a.day = private.er_today()
     order by a.user_id, a.finished_at
  )
  select
    (rank() over (order by f.stars desc, f.score desc, f.minutes asc))::int,
    case
      when f.user_id = v_uid then private.leaderboard_display_name(p.full_name)
      when exists (select 1 from public.leaderboard_hidden h where h.user_id = f.user_id) then null
      else private.leaderboard_display_name(p.full_name)
    end,
    f.stars::int,
    f.score,
    f.minutes,
    f.user_id = v_uid
  from firsts f
  join public.profiles p on p.id = f.user_id
  order by 1, 4 desc;
end;
$$;

revoke all on function public.get_er_daily_results() from public, anon;
grant execute on function public.get_er_daily_results() to authenticated;
