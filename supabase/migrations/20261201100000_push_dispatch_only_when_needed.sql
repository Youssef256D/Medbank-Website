-- The push dispatcher ran every minute and called the
-- dispatch-notification-pushes Edge Function each time, even with nothing to
-- send: ~1,440 function invocations a day for a handful of real pushes. The
-- cron job now asks the database first and only calls the function when a
-- delivery is actually waiting. Pushes still go out within a minute.
--
-- Ported from Medad (20261127150000). Its second half, trimming the realtime
-- publication, is not: the website subscribes to those tables.

create or replace function private.dispatch_pending_pushes()
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  dispatch_secret text;
begin
  select secret into dispatch_secret
  from private.push_dispatch_config
  where id and enabled;

  if dispatch_secret is null then
    return;
  end if;

  if not exists (select 1 from public.pending_push_targets(1)) then
    return;
  end if;

  perform net.http_post(
    url := 'https://fzjzjzdamehxbgikiskt.supabase.co/functions/v1/dispatch-notification-pushes',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || dispatch_secret
    ),
    body := jsonb_build_object('limit', 500),
    timeout_milliseconds := 30000
  );
end;
$$;

revoke all on function private.dispatch_pending_pushes() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron')
     and exists (
       select 1 from cron.job where jobname = 'dispatch-notification-pushes'
     ) then
    perform cron.alter_job(
      job_id := (
        select jobid from cron.job
        where jobname = 'dispatch-notification-pushes'
      ),
      command := 'select private.dispatch_pending_pushes()'
    );
  end if;
end;
$$;
