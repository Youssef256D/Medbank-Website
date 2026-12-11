-- Lets a player read their own "hide my name" choice
-- (`public.leaderboard_hidden`, set by `set_my_leaderboard_hidden`).
--
-- The MCQ leaderboard already returns it with each row, but the ER Shift
-- board (`get_er_leaderboard`) always shows a player their own name, so the
-- app cannot tell from it whether others see that name. Interns and
-- residents without the MCQ Bank had no way to hide it at all; the ER Shift
-- leaderboard now has its own switch, and this is what it reads.
--
-- One choice covers both boards. Answers only for the caller.

create or replace function public.get_my_leaderboard_hidden()
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (
    select 1 from public.leaderboard_hidden h where h.user_id = auth.uid()
  );
$$;

revoke all on function public.get_my_leaderboard_hidden() from public, anon;
grant execute on function public.get_my_leaderboard_hidden() to authenticated;
