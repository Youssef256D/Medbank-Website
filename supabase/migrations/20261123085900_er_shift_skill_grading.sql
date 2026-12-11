-- ER Shift: doctor-skill steps (20261123090000_er_shift_doctor_skills).
--
-- A step may carry `skill` (communication, consent, teamwork, safety,
-- ethics, priorities, documentation; missing = clinical). Skill steps are
-- graded like any other step for the score and the stars, but the outcome
-- (what happens to the patient) follows the clinical steps only: a careless
-- word is not a death. Mirror of ErRun.grade in
-- lib/features/er_shift/domain/er_engine.dart. Only the grade changes; the
-- function signature and grants stay as they were.

-- Replays [p_actions] over [p_body] and grades the run, exactly as
-- ErRun.replay(...).grade() does on the phone.
create or replace function private.er_grade(
  p_body jsonb,
  p_actions jsonb,
  p_learning boolean
)
returns jsonb
language plpgsql
immutable
set search_path to ''
as $$
declare
  -- ErCost
  c_ask constant int := 1;
  c_exam constant int := 1;
  c_order constant int := 1;
  c_step constant int := 2;
  c_read_ecg constant int := 1;
  c_dispo constant int := 1;
  c_wait constant int := 5;
  c_night_lab constant int := 15;

  v_night boolean := coalesce(p_body->>'shift', 'day') = 'night';
  v_tests jsonb := private.er_decoy_tests() || coalesce(p_body->'tests', '{}'::jsonb);
  v_steps jsonb := coalesce(p_body->'steps', '[]'::jsonb);
  v_det jsonb := coalesce(p_body->'deterioration', '[]'::jsonb);
  v_task jsonb := p_body->'ecgTask';
  v_rescue text[];

  v_clock int := 0;
  v_asked text[] := '{}';
  v_examined text[] := '{}';
  v_orders jsonb := '{}';
  v_done jsonb := '{}';
  v_doses jsonb := '{}';
  v_ecg_leads text[];
  v_ecg_meaning text;
  v_dx text;
  v_dispo text;
  v_events int := 0;
  v_triggered int[] := '{}';
  v_arrest boolean := false;

  a jsonb;
  t text;
  id text;
  val text;
  st jsonb;
  test jsonb;
  ok boolean;
  i int;
  d jsonb;
  at_min int;

  -- grading
  v_open_phase int;
  v_missed_critical int := 0;
  v_missed_must int := 0;
  v_traps int := 0;
  v_clin_traps int := 0;
  v_clin_missed_must int := 0;
  v_extra int := 0;
  v_dose_err int := 0;
  v_dx_ok boolean;
  v_dispo_ok boolean;
  v_ecg_ok boolean;
  v_times_ok boolean := true;
  v_times_met int := 0;
  v_rescued boolean;
  v_kind text;
  s1 boolean; s2 boolean; s3 boolean;
  v_plus int := 0;
  v_minus int := 0;
  v_score int;
  v_xp int;
begin
  select coalesce(array_agg(x->>'rescueStep'), '{}')
    into v_rescue
    from jsonb_array_elements(v_det) x
   where x->>'rescueStep' is not null;

  for a in select * from jsonb_array_elements(coalesce(p_actions, '[]'::jsonb)) loop
    t := a->>'t';
    id := coalesce(a->>'id', '');
    val := a->>'v';
    ok := false;

    if t = 'ask' then
      if exists (select 1 from jsonb_array_elements(p_body->'history') q where q->>'id' = id)
         and not id = any (v_asked) then
        v_asked := v_asked || id;
        v_clock := v_clock + c_ask;
        ok := true;
      end if;

    elsif t = 'exam' then
      if exists (select 1 from jsonb_array_elements(p_body->'exam') e where e->>'id' = id)
         and not id = any (v_examined) then
        v_examined := v_examined || id;
        v_clock := v_clock + c_exam;
        ok := true;
      end if;

    elsif t = 'order' then
      test := v_tests->id;
      if test is not null
         and not (v_night and coalesce((test->>'availableAtNight')::boolean, true) = false)
         and not v_orders ? id then
        v_orders := v_orders || jsonb_build_object(id, v_clock);
        v_clock := v_clock + c_order;
        ok := true;
      end if;

    elsif t = 'step' then
      select x into st from jsonb_array_elements(v_steps) x where x->>'id' = id limit 1;
      if st is not null and private.er_step_open(
           st, v_steps, v_rescue, v_done, v_orders, v_tests, v_clock, v_night, p_learning, v_arrest
         ) then
        v_clock := v_clock + c_step;
        v_done := v_done || jsonb_build_object(id, v_clock);
        if val is not null then
          v_doses := v_doses || jsonb_build_object(id, val);
        end if;
        ok := true;
      end if;
      st := null;

    elsif t = 'readEcg' then
      if v_task is not null and v_ecg_leads is null
         and private.er_is_ready(v_task->>'testId', v_orders, v_tests, v_clock, v_night, p_learning) then
        select coalesce(array_agg(btrim(l)), '{}')
          into v_ecg_leads
          from unnest(string_to_array(split_part(coalesce(val, ''), '|', 1), ',')) l
         where btrim(l) <> '';
        v_ecg_meaning := case when position('|' in coalesce(val, '')) > 0
                              then split_part(val, '|', 2) end;
        v_clock := v_clock + c_read_ecg;
        ok := true;
      end if;

    elsif t = 'diagnose' then
      if val is not null and exists (
        select 1 from jsonb_array_elements_text(p_body->'diagnosisOptions') o where o = val
      ) then
        v_dx := val;
        ok := true;
      end if;

    elsif t = 'dispose' then
      if val is not null and exists (
        select 1 from jsonb_array_elements_text(p_body->'dispositionOptions') o where o = val
      ) then
        v_dispo := val;
        v_clock := v_clock + c_dispo;
        ok := true;
      end if;

    elsif t = 'wait' then
      v_clock := v_clock + c_wait;
      ok := true;
    end if;

    -- ErRun._deteriorate, after every action that counted.
    if ok and not p_learning then
      i := 0;
      for d in select * from jsonb_array_elements(v_det) loop
        if not i = any (v_triggered) then
          at_min := (v_done->>(d->>'unlessStep'))::int;
          if not (at_min is not null and at_min <= (d->>'byMinute')::int)
             and v_clock > (d->>'byMinute')::int then
            v_triggered := v_triggered || i;
            v_events := v_events + 1;
            if coalesce((d->>'arrest')::boolean, false) then
              v_arrest := true;
            end if;
          end if;
        end if;
        i := i + 1;
      end loop;
    end if;
  end loop;

  -- ── grade ──
  select
    count(*) filter (where x->>'kind' = 'critical' and not v_done ? (x->>'id')),
    count(*) filter (where x->>'kind' = 'must' and not v_done ? (x->>'id')),
    coalesce(sum(case when v_done ? (x->>'id')
                      then case when x->>'kind' = 'critical' then 30 else 15 end
                      else 0 end), 0)
    into v_missed_critical, v_missed_must, v_plus
    from jsonb_array_elements(v_steps) x
   where x->>'kind' in ('critical', 'must')
     and not (x->>'id') = any (v_rescue);

  select count(*),
         count(*) filter (where coalesce(x->>'skill', 'clinical') = 'clinical')
    into v_traps, v_clin_traps
    from jsonb_array_elements(v_steps) x
   where x->>'kind' = 'trap' and v_done ? (x->>'id');

  -- Doctor-skill steps (`skill` other than clinical) count for the score and
  -- the stars, never for what happens to the patient (v_kind).
  select count(*) into v_clin_missed_must
    from jsonb_array_elements(v_steps) x
   where x->>'kind' = 'must'
     and coalesce(x->>'skill', 'clinical') = 'clinical'
     and not v_done ? (x->>'id')
     and not (x->>'id') = any (v_rescue);

  select count(*) into v_extra
    from jsonb_object_keys(v_orders) k
   where coalesce((v_tests->k->>'necessary')::boolean, true) = false;

  select count(*) into v_dose_err
    from jsonb_array_elements(v_steps) x
   where x ? 'dose' and v_doses ? (x->>'id')
     and v_doses->>(x->>'id') is distinct from x->'dose'->>'correct';

  v_dx_ok := v_dx is not null and v_dx = p_body->>'diagnosis';
  v_dispo_ok := coalesce(p_body->>'disposition', '') = '' or v_dispo = p_body->>'disposition';

  if v_task is null then
    v_ecg_ok := true;
  elsif v_ecg_leads is null then
    v_ecg_ok := false;
  else
    v_ecg_ok :=
      not exists (
        select 1 from jsonb_array_elements_text(v_task->'leads') l
         where not l = any (v_ecg_leads)
      )
      and (
        select count(*) from unnest(v_ecg_leads) l
         where not exists (
           select 1 from jsonb_array_elements_text(v_task->'leads') k where k = l
         )
      ) <= 1
      and v_ecg_meaning is not distinct from v_task->>'meaning';
  end if;

  for d in select * from jsonb_array_elements(coalesce(p_body->'timeTargets', '[]'::jsonb)) loop
    at_min := case split_part(d->>'action', ':', 1)
                when 'test' then (v_orders->>substr(d->>'action', 6))::int
                when 'step' then (v_done->>substr(d->>'action', 6))::int
              end;
    if at_min is not null and at_min <= (d->>'maxMinutes')::int then
      v_times_met := v_times_met + 1;
    else
      v_times_ok := false;
    end if;
  end loop;

  v_rescued := not v_arrest or exists (
    select 1 from jsonb_array_elements(v_det) x
     where coalesce((x->>'arrest')::boolean, false)
       and x->>'rescueStep' is not null
       and v_done ? (x->>'rescueStep')
  );

  v_kind := case
    when v_arrest and not v_rescued then 'death'
    when v_clin_traps >= 2 then 'death'
    when v_clin_traps > 0 then 'trap'
    when v_missed_critical > 0 then case when v_events > 0 then 'delay' else 'missed' end
    when not v_dx_ok then 'missed'
    when v_arrest or v_events > 0 or v_clin_missed_must > 0 or v_dose_err > 0 or not v_dispo_ok then 'delay'
    else 'best'
  end;

  s1 := v_traps = 0 and v_missed_critical = 0 and v_missed_must = 0 and v_dose_err = 0 and v_dispo_ok;
  s2 := v_dx_ok and v_ecg_ok;
  s3 := v_times_ok and v_events = 0 and v_extra = 0;

  -- ErPoints
  v_plus := v_plus
    + 10 * (select count(*) from jsonb_array_elements(p_body->'history') q
             where coalesce((q->>'key')::boolean, false) and (q->>'id') = any (v_asked))
    + 10 * (select count(*) from jsonb_array_elements(p_body->'exam') e
             where coalesce((e->>'key')::boolean, false) and (e->>'id') = any (v_examined))
    + case when v_task is not null and v_ecg_ok then 30 else 0 end
    + case when v_dx_ok then 50 else 0 end
    + 15 * v_times_met
    + case when s1 and s2 and s3 then 25 else 0 end;
  v_minus := case when v_dx_ok then 0 else -40 end
    - 50 * v_traps
    - 10 * v_extra
    - 15 * v_dose_err
    - 60 * v_missed_critical
    - 20 * v_missed_must
    - case when v_events > 0 then 30 else 0 end;

  v_score := greatest(v_plus + v_minus, 0);
  v_xp := case when p_learning then v_plus / 2 else v_plus end;

  return jsonb_build_object(
    'kind', v_kind,
    'stars', (s1::int + s2::int + s3::int),
    'score', v_score,
    'xp', v_xp,
    'minutes', v_clock
  );
end;
$$;

revoke all on function private.er_grade(jsonb, jsonb, boolean) from public, anon, authenticated;
