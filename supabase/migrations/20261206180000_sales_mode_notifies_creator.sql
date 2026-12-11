-- When an admin opens a course to payment links, its lecturer is told, and
-- the notification opens Creator Studio → Payments → settings (owner request
-- 2026-12-06). Only on the switch from coupons only to a mode that sells by
-- link; saving the same mode again, or going back to coupons, says nothing.
--
--   course-sales::<course id>::<epoch seconds>
--
-- The app reads that prefix (notification_audience.dart) to open the setup.
-- From a trigger (depth 2), so the notifications guard lets it through
-- whichever admin area the switching admin has.

create or replace function private.notify_owner_on_sales_mode()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid;
  course text;
begin
  if new.sales_mode not in ('payment_link', 'both') then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.sales_mode <> 'coupons' then
    return new;
  end if;
  select c.owner_id, c.course_name into owner, course
  from public.platform_courses c where c.id = new.course_id;
  if owner is null then
    return new;
  end if;
  begin
    insert into public.notifications (
      external_id, recipient_user_id, title, message, created_by, created_by_name
    ) values (
      'course-sales::' || new.course_id::text || '::'
        || floor(extract(epoch from clock_timestamp()))::bigint::text,
      owner,
      'Payment link is on: ' || coalesce(course, 'your course'),
      'Students can now pay you for this course through your link. '
        || 'Tap to add where they pay you and your prices.',
      new.updated_by,
      'MedBank'
    )
    on conflict (external_id) do nothing;
  exception when others then
    raise warning 'sales mode alert failed: %', sqlerrm;
  end;
  return new;
end;
$$;

drop trigger if exists course_sales_settings_notify_owner on public.course_sales_settings;
create trigger course_sales_settings_notify_owner
  after insert or update of sales_mode on public.course_sales_settings
  for each row execute function private.notify_owner_on_sales_mode();
