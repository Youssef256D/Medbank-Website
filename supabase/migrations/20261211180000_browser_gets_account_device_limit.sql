-- A browser gets the account's device limit, not one place.
--
-- Owner request 2026-12-11. A browser sends no `x-medbank-device` header
-- (the Edge Functions' CORS allows no custom header), so the gate treated it
-- as an older app build and capped it at one device whatever the account's
-- limit: an account with a limit of 3 and two devices was refused on the
-- web with "Devices used: 2 of 1". Older app builds (platform ios/android)
-- keep the cap.
--
-- Paid lessons are unaffected: `private.course_device_allows` plays a
-- request without the header only when the account has exactly one device.
--
-- Built from the live definition (pg_get_functiondef on 2026-12-11); only
-- the cap's condition changes. CREATE OR REPLACE keeps its grants.

CREATE OR REPLACE FUNCTION private.user_device_gate(p_device_id text, p_device_name text, p_platform text, p_claim boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role public.app_user_role;
  v_device_id text := btrim(coalesce(p_device_id, ''));
  v_name text := left(btrim(coalesce(p_device_name, '')), 120);
  v_platform text := left(btrim(coalesce(p_platform, '')), 32);
  v_mine public.user_devices%rowtype;
  v_other public.user_devices%rowtype;
  v_limit integer;
  v_used integer;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if char_length(v_device_id) not between 8 and 128 then
    raise exception 'invalid_device_id' using errcode = '22023';
  end if;

  select p.role into v_role from public.profiles p where p.id = v_uid;
  if v_role in ('admin', 'creator') then
    return jsonb_build_object('status', 'allowed', 'devices_used', 0, 'device_limit', null);
  end if;

  -- Admin-granted exemption: same answer as for admins and creators. Nothing
  -- is claimed, and rows registered before the exemption are left alone.
  if exists (select 1 from public.user_device_exemptions e where e.user_id = v_uid) then
    return jsonb_build_object('status', 'allowed', 'devices_used', 0, 'device_limit', null);
  end if;

  v_limit := private.effective_device_limit(v_uid);
  -- A build that sends no device header cannot tell its courses apart from
  -- another device's, so it stays at one device whatever the limit. A
  -- browser is the exception (owner decision 2026-12-11): it never sends the
  -- header, since the Edge Functions' CORS allows none, and it gets the
  -- account's own limit. Lessons stay safe: course_device_allows plays a
  -- headerless request only for an account with exactly one device.
  if private.request_device_id() is null and v_platform <> 'web' then
    v_limit := least(coalesce(v_limit, 1), 1);
  end if;

  select * into v_mine
  from public.user_devices d
  where d.user_id = v_uid and d.device_id = v_device_id;

  if not found then
    if not p_claim then
      -- Checking never registers: this device was released since the app
      -- last claimed it.
      select count(*) into v_used from public.user_devices d where d.user_id = v_uid;
      return jsonb_build_object('status', 'revoked', 'devices_used', v_used, 'device_limit', v_limit);
    end if;

    -- One claim at a time per account, so two phones cannot both take the
    -- last free place.
    perform pg_advisory_xact_lock(hashtextextended('user_devices:' || v_uid::text, 0));
    select count(*) into v_used from public.user_devices d where d.user_id = v_uid;

    if v_limit is not null and v_used >= v_limit then
      select * into v_other
      from public.user_devices d
      where d.user_id = v_uid
      order by d.last_seen_at desc
      limit 1;
      return jsonb_build_object(
        'status', 'another_device_active',
        'active_device_name', nullif(v_other.device_name, ''),
        'active_device_platform', nullif(v_other.platform, ''),
        'registered_at', v_other.registered_at,
        'devices_used', v_used,
        'device_limit', v_limit
      );
    end if;

    insert into public.user_devices (user_id, device_id, device_name, platform)
    values (v_uid, v_device_id, v_name, v_platform)
    on conflict (user_id, device_id) do nothing;
    perform private.bind_unbound_courses(v_uid, v_device_id);
    return jsonb_build_object('status', 'allowed', 'devices_used', v_used + 1, 'device_limit', v_limit);
  end if;

  -- A registered device stays allowed even when the limit was lowered under
  -- it: a stricter rule only blocks new devices.
  if v_mine.last_seen_at < now() - interval '5 minutes'
     or (v_name <> '' and v_mine.device_name is distinct from v_name) then
    update public.user_devices
       set last_seen_at = now(),
           device_name = case when v_name <> '' then v_name else device_name end,
           platform = case when v_platform <> '' then v_platform else platform end
     where user_id = v_uid and device_id = v_device_id;
  end if;
  if p_claim then
    perform private.bind_unbound_courses(v_uid, v_device_id);
  end if;
  select count(*) into v_used from public.user_devices d where d.user_id = v_uid;
  return jsonb_build_object('status', 'allowed', 'devices_used', v_used, 'device_limit', v_limit);
end;
$function$;
