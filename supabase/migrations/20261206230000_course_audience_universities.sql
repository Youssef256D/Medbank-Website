-- A video course can be opened to universities, not only to organizations
-- (owner request 2026-12-06: the admin's "who can see this course" menus
-- did not list every university or every organization).
--
-- Until now a "university" audience was an organization row standing for a
-- university, copied once from the university list (20261009210000) along
-- with the students of that day. Universities added since had no such row,
-- and students who signed up since are not its members. A university
-- audience now matches the university on the student's own profile, so it
-- covers every university and every student, today and later.
--
-- private.user_in_video_course_audience stays the one place that decides; the
-- Edge Functions that sign video URLs call it through the public wrapper, so
-- they follow without a change.

create table if not exists public.platform_course_universities (
  course_id uuid not null references public.platform_courses (id) on delete cascade,
  university_id uuid not null references public.universities (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (course_id, university_id)
);
comment on table public.platform_course_universities is
  'The universities an organization-only video course is also shown to: every student whose profile names one. Ignored while the course is public.';
create index if not exists platform_course_universities_university_idx
  on public.platform_course_universities (university_id);

alter table public.platform_course_universities enable row level security;

drop policy if exists platform_course_universities_select on public.platform_course_universities;
create policy platform_course_universities_select on public.platform_course_universities
  for select to authenticated
  using (
    (select private.is_admin_user())
    or private.owns_platform_course(course_id)
  );

drop policy if exists platform_course_universities_admin_write on public.platform_course_universities;
create policy platform_course_universities_admin_write on public.platform_course_universities
  for all to authenticated
  using ((select private.admin_has_area('video_courses')))
  with check ((select private.admin_has_area('video_courses')));

revoke all on public.platform_course_universities from anon;
grant select, insert, delete on public.platform_course_universities to authenticated;

create or replace function private.user_in_video_course_audience(p_user_id uuid, p_course_id uuid)
returns boolean
language sql
stable security definer
set search_path to ''
as $function$
  select exists (
    select 1
    from public.platform_courses c
    where c.id = p_course_id
      and (
        c.visibility = 'public'
        or (
          p_user_id is not null
          and (
            exists (
              select 1
              from public.platform_course_organizations co
              join public.organization_members om
                on om.organization_id = co.organization_id
              where co.course_id = c.id
                and om.user_id = p_user_id
            )
            or exists (
              select 1
              from public.platform_course_universities cu
              join public.profiles p
                on p.university_id = cu.university_id
              where cu.course_id = c.id
                and p.id = p_user_id
            )
          )
        )
      )
  );
$function$;

-- An organization-only course still cannot go live with nobody to show it
-- to; a university now counts as somebody.
create or replace function private.guard_platform_course_audience()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if new.visibility = 'organization'
     and new.is_published is true
     and not exists (
       select 1 from public.platform_course_organizations co where co.course_id = new.id
     )
     and not exists (
       select 1 from public.platform_course_universities cu where cu.course_id = new.id
     ) then
    raise exception 'Choose at least one organization before publishing an organization-only course.'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;
