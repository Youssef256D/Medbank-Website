-- Interns from every college (owner request 2026-11-19).
--
-- Imtiyaz is not medicine only: dentistry, pharmacy and the other colleges
-- have interns too, with a single internship year. Medicine keeps two.
-- ER Shift stays medicine only: private.can_play_er_shift already requires
-- college = 'medicine', so a dentistry intern is saved as an intern and
-- never sees it.
--
-- 1. private.normalize_training_stage: another college keeps intern_1
--    (intern_2 becomes intern_1); residents stay medicine only.
-- 2. public.get_er_daily_results: the graduate circle is medicine only,
--    and residents (who have no university) rank with their hospital.

create or replace function private.normalize_training_stage()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  last_year smallint;
  last_semester smallint;
begin
  -- A student cannot give themselves a stage, or change it or their
  -- hospital, once approved. They pick them at sign-up (or while completing
  -- an unapproved profile); after that only an admin changes them.
  if tg_op = 'UPDATE' and (select auth.uid()) = new.id
     and old.approved
     and not coalesce((select private.is_admin_user()), false) then
    new.training_stage := old.training_stage;
    new.hospital_id := old.hospital_id;
    new.hospital_other := old.hospital_other;
  end if;

  new.hospital_other := nullif(btrim(coalesce(new.hospital_other, '')), '');

  -- A resident is a medicine graduate even when the form sent no college.
  if new.training_stage in ('junior_resident', 'senior_resident')
     and new.college is null then
    new.college := 'medicine';
  end if;

  if new.training_stage is null
     or new.training_stage not in ('junior_resident', 'senior_resident') then
    new.hospital_id := null;
    new.hospital_other := null;
  elsif new.hospital_id is not null then
    -- A listed hospital wins over a typed name.
    new.hospital_other := null;
  end if;

  if new.training_stage is null then
    return new;
  end if;
  if new.college is distinct from 'medicine' then
    -- Interns come from every college, but only medicine has a second
    -- Imtiyaz year. Residents are medicine only.
    if new.college is null
       or new.training_stage in ('junior_resident', 'senior_resident') then
      new.training_stage := null;
      new.hospital_id := null;
      new.hospital_other := null;
      return new;
    end if;
    new.training_stage := 'intern_1';
  end if;

  select uc.years_count, uc.semesters_per_year
    into last_year, last_semester
  from public.university_colleges uc
  where uc.university_id = new.university_id
    and uc.college_key = new.college;
  if found then
    new.academic_year := last_year;
    new.academic_semester := last_semester;
  end if;
  return new;
end;
$$;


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
    -- Medicine interns and residents at the same university.
    select g.id
      from public.profiles me
      join public.profiles g
        on g.university_id = me.university_id
       and g.training_stage is not null
       and g.college = 'medicine'
       and g.role = 'student'
       and g.approved
     where me.id = v_uid
       and me.training_stage is not null
       and me.college = 'medicine'
       and me.university_id is not null
    union
    -- Residents have no university: they rank with their hospital.
    select g.id
      from public.profiles me
      join public.profiles g
        on g.hospital_id = me.hospital_id
       and g.training_stage in ('junior_resident', 'senior_resident')
       and g.role = 'student'
       and g.approved
     where me.id = v_uid
       and me.hospital_id is not null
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
