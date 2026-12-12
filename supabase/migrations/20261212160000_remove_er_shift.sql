-- Remove ER Shift completely (owner request 2026-12-12).
--
-- The app no longer has ER Shift (no screens, routes, admin pages or
-- strings), so everything the database kept for it goes too: the cases, the
-- daily case schedule, every run students played, the per-account
-- allow/block rules, the "ER Shift for everyone" switch, the organization
-- switch, and every function behind them.
--
-- This deletes data for good. Restore the nightly backup
-- (scripts/backup/nightly_db_backup.sh) to get any of it back.
--
-- Kept on purpose: profiles.training_stage (intern / resident), hospitals
-- and the sign-up roles. They began with ER Shift but now describe who the
-- student is, and sign-up, the admin user page and the MCQ Bank rule
-- ("graduates do not get the MCQ Bank") still read them. The MCQ
-- leaderboard and public.leaderboard_hidden are untouched.
--
-- Older app builds still call get_my_er_profile and friends. With the
-- functions gone those calls fail, and once their cached answer runs out
-- (within a day) they hide the ER Shift card, as for any account that
-- cannot play. Until then a run they finish simply fails to save.

-- 1. Tables. Their RLS policies, indexes and the updated_at trigger go with
--    them; cascade also drops anything else that still points at them.
drop table if exists public.er_attempts cascade;
drop table if exists public.er_daily_cases cascade;
drop table if exists public.er_cases cascade;
drop table if exists public.user_er_shift_access cascade;

-- 2. Functions, every overload, whatever signature later migrations gave
--    them. get_my_leaderboard_hidden existed only for the ER Shift board's
--    "hide my name" switch; the MCQ leaderboard returns that choice itself.
do $$
declare
  fn regprocedure;
begin
  for fn in
    select p.oid::regprocedure
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where (n.nspname = 'private' and p.proname in (
              'can_play_er_shift',
              'er_daily_case',
              'er_decoy_tests',
              'er_doctor_display_name',
              'er_grade',
              'er_is_ready',
              'er_step_open',
              'er_today'
            ))
        or (n.nspname = 'public' and p.proname in (
              'get_er_daily_results',
              'get_er_leaderboard',
              'get_my_er_profile',
              'get_my_leaderboard_hidden',
              'submit_er_attempt'
            ))
  loop
    execute format('drop function %s', fn);
  end loop;
end;
$$;

-- 3. The organization switch and the site-wide switch.
alter table public.organizations drop column if exists er_shift_enabled;

delete from public.app_feature_flags where feature_key = 'er_shift_everyone';
