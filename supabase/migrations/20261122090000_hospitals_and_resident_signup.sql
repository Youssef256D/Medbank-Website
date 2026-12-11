-- Residents sign up with a hospital (owner request 2026-11-19).
--
-- Sign-up now starts with "who are you?": a student, an intern (Imtiyaz)
-- or a resident. Students and interns still pick a college and a
-- university. A resident picks junior or senior and then the hospital they
-- work in, and nothing else: no university, no year, no semester.
--
-- 1. public.hospitals: the list residents pick from. Read by anyone (the
--    sign-up form has no account yet), written by admins only. Searched on
--    the server, never downloaded whole: public.search_hospitals.
-- 2. profiles.hospital_id / profiles.hospital_other: the hospital a
--    resident picked, or the name they typed when theirs was not listed.
--    Only a resident keeps either. An admin turns a typed name into a row
--    with public.admin_link_unlisted_hospital.
-- 3. private.normalize_training_stage: a resident is always medicine; any
--    other stage drops the hospital; an approved student cannot change it.
-- 4. private.copy_training_stage_from_auth: copies the hospital from the
--    sign-up metadata with the stage.
-- 5. private.profiles_auto_approval: a resident with a phone and a
--    hospital is complete, though they have no year or semester.

-- 1. Hospitals ---------------------------------------------------------------

create table if not exists public.hospitals (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 2 and 160),
  name_ar text check (name_ar is null or char_length(btrim(name_ar)) <= 160),
  governorate text check (governorate is null or char_length(governorate) <= 60),
  governorate_ar text check (governorate_ar is null or char_length(governorate_ar) <= 60),
  kind text not null default 'government'
    check (kind in ('university', 'government', 'military', 'private', 'other')),
  is_active boolean not null default true,
  sort_order integer not null default 100,
  -- One searchable string, Arabic letter forms folded (أ إ آ → ا, ة → ه,
  -- ى → ي), so "مستشفي" finds "مستشفى".
  search_text text generated always as (
    translate(
      lower(
        coalesce(name, '') || ' ' || coalesce(name_ar, '') || ' ' ||
        coalesce(governorate, '') || ' ' || coalesce(governorate_ar, '')
      ),
      'أإآةى',
      'اااهي'
    )
  ) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists hospitals_name_unique
  on public.hospitals (lower(btrim(name)));

comment on table public.hospitals is
  'Hospitals a resident picks at sign-up. Public read (active rows), admin write. Search with public.search_hospitals.';

drop trigger if exists trg_hospitals_updated_at on public.hospitals;
create trigger trg_hospitals_updated_at
  before update on public.hospitals
  for each row execute function public.set_updated_at();

alter table public.hospitals enable row level security;

drop policy if exists hospitals_select_public on public.hospitals;
create policy hospitals_select_public on public.hospitals
  for select to anon using (is_active);

drop policy if exists hospitals_select_authenticated on public.hospitals;
create policy hospitals_select_authenticated on public.hospitals
  for select to authenticated
  using (is_active or (select private.is_admin_user()));

drop policy if exists hospitals_admin_insert on public.hospitals;
create policy hospitals_admin_insert on public.hospitals
  for insert to authenticated
  with check ((select private.is_admin_user()));

drop policy if exists hospitals_admin_update on public.hospitals;
create policy hospitals_admin_update on public.hospitals
  for update to authenticated
  using ((select private.is_admin_user()))
  with check ((select private.is_admin_user()));

drop policy if exists hospitals_admin_delete on public.hospitals;
create policy hospitals_admin_delete on public.hospitals
  for delete to authenticated
  using ((select private.is_admin_user()));

-- The same area guard as universities: an admin limited to other areas
-- cannot write here.
drop policy if exists hospitals_area_guard_insert on public.hospitals;
create policy hospitals_area_guard_insert on public.hospitals
  as restrictive for insert to authenticated
  with check ((select private.admin_write_allowed('people'::text)));

drop policy if exists hospitals_area_guard_update on public.hospitals;
create policy hospitals_area_guard_update on public.hospitals
  as restrictive for update to authenticated
  using ((select private.admin_write_allowed('people'::text)))
  with check ((select private.admin_write_allowed('people'::text)));

drop policy if exists hospitals_area_guard_delete on public.hospitals;
create policy hospitals_area_guard_delete on public.hospitals
  as restrictive for delete to authenticated
  using ((select private.admin_write_allowed('people'::text)));

grant select on public.hospitals to anon, authenticated;
grant insert, update, delete on public.hospitals to authenticated;

-- Search: every word must appear somewhere (name, Arabic name or
-- governorate), names starting with the first word come first. An empty
-- query returns the first page in list order. At most 50 rows.
create or replace function public.search_hospitals(
  p_query text default '',
  p_limit integer default 20
)
returns setof public.hospitals
language sql
stable
security invoker
set search_path to ''
as $$
  with q as (
    select
      translate(lower(btrim(coalesce(p_query, ''))), 'أإآةى', 'اااهي') as text
  ),
  words as (
    select w
    from q, regexp_split_to_table(q.text, '\s+') as w
    where w <> ''
  )
  select h.*
  from public.hospitals h, q
  where h.is_active
    and not exists (
      select 1 from words
      where position(words.w in h.search_text) = 0
    )
  order by
    case
      when q.text = '' then 0
      when translate(lower(h.name), 'أإآةى', 'اااهي') like q.text || '%'
        or translate(coalesce(h.name_ar, ''), 'أإآةى', 'اااهي') like q.text || '%'
        then 0
      else 1
    end,
    h.sort_order,
    h.name
  limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;

grant execute on function public.search_hospitals(text, integer) to anon, authenticated;

-- 2. Profiles ----------------------------------------------------------------

alter table public.profiles
  add column if not exists hospital_id uuid
    references public.hospitals(id) on delete set null,
  add column if not exists hospital_other text
    check (hospital_other is null or char_length(btrim(hospital_other)) between 2 and 160);

create index if not exists profiles_hospital_id_idx
  on public.profiles (hospital_id) where hospital_id is not null;

comment on column public.profiles.hospital_id is
  'Residents only: the hospital picked at sign-up. Cleared for any other stage.';
comment on column public.profiles.hospital_other is
  'Residents only: a hospital name typed because it was not on the list. An admin links it to a row.';

-- 3. Stage rules -------------------------------------------------------------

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
    new.training_stage := null;
    new.hospital_id := null;
    new.hospital_other := null;
    return new;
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

drop trigger if exists trg_profiles_ab_training_stage on public.profiles;
create trigger trg_profiles_ab_training_stage
  before insert or update of training_stage, college, university_id,
    academic_year, academic_semester, hospital_id, hospital_other
  on public.profiles
  for each row execute function private.normalize_training_stage();

-- 4. Sign-up metadata --------------------------------------------------------

create or replace function private.copy_training_stage_from_auth()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  metadata jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  stage text := lower(btrim(coalesce(metadata->>'training_stage', '')));
  hospital_text text := lower(btrim(coalesce(metadata->>'hospital_id', '')));
  hospital_value uuid := null;
  other_text text := nullif(left(btrim(coalesce(metadata->>'hospital_other', '')), 160), '');
begin
  if stage not in ('intern_1', 'intern_2', 'junior_resident', 'senior_resident') then
    return new;
  end if;

  if hospital_text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select h.id into hospital_value
    from public.hospitals h
    where h.id = hospital_text::uuid and h.is_active;
  end if;
  if other_text is not null and char_length(other_text) < 2 then
    other_text := null;
  end if;

  update public.profiles p
     set training_stage = stage,
         college = case
           when stage in ('junior_resident', 'senior_resident')
             then coalesce(p.college, 'medicine')
           else p.college
         end,
         hospital_id = hospital_value,
         hospital_other = case when hospital_value is null then other_text end
   where p.id = new.id
     and p.training_stage is null;
  return new;
end;
$$;

-- 5. Approval ----------------------------------------------------------------

create or replace function private.resident_profile_is_complete(
  p_role text,
  p_phone text,
  p_stage text,
  p_hospital_id uuid,
  p_hospital_other text
)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'private'
as $$
  select coalesce(p_role, '') = 'student'
    and p_stage in ('junior_resident', 'senior_resident')
    and private.student_phone_is_valid(p_phone)
    and (p_hospital_id is not null
         or char_length(btrim(coalesce(p_hospital_other, ''))) >= 2);
$$;

create or replace function private.profiles_auto_approval()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'private'
as $$
begin
  if tg_op = 'UPDATE' and old.approved is true and new.approved is false then
    new.auto_approval_blocked_at := now();
  elsif new.approved is true then
    new.auto_approval_blocked_at := null;
  end if;

  begin
    if new.approved is not true
       and new.auto_approval_blocked_at is null
       and private.is_app_feature_enabled('student_auto_approval')
       and (
         private.student_profile_is_complete(
           new.role::text, new.phone, new.academic_year, new.academic_semester, new.id,
           new.university_id, new.college)
         or private.resident_profile_is_complete(
           new.role::text, new.phone, new.training_stage,
           new.hospital_id, new.hospital_other)
       )
    then
      new.approved := true;
    end if;
  exception when others then
    null;
  end;

  return new;
end;
$$;

-- 6. Admin: typed names -----------------------------------------------------

-- Typed hospital names, grouped (case and spaces ignored), most residents
-- first.
create or replace function public.admin_list_unlisted_hospitals()
returns table (name text, residents bigint)
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not coalesce((select private.is_admin_user()), false) then
    raise exception using errcode = '42501', message = 'NOT_ADMIN';
  end if;
  return query
    select min(btrim(p.hospital_other)) as name, count(*) as residents
    from public.profiles p
    where p.hospital_other is not null
    group by lower(regexp_replace(btrim(p.hospital_other), '\s+', ' ', 'g'))
    order by count(*) desc, 1;
end;
$$;

-- Points every resident who typed [p_name] at [p_hospital_id] and clears
-- the typed name. Returns how many profiles moved.
create or replace function public.admin_link_unlisted_hospital(
  p_name text,
  p_hospital_id uuid
)
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  moved integer;
begin
  if not coalesce((select private.is_admin_user()), false)
     or not coalesce((select private.admin_write_allowed('people'::text)), false) then
    raise exception using errcode = '42501', message = 'NOT_ADMIN';
  end if;
  if not exists (select 1 from public.hospitals h where h.id = p_hospital_id) then
    raise exception using errcode = '23503', message = 'HOSPITAL_NOT_FOUND';
  end if;
  update public.profiles p
     set hospital_id = p_hospital_id,
         hospital_other = null
   where p.hospital_other is not null
     and lower(regexp_replace(btrim(p.hospital_other), '\s+', ' ', 'g'))
       = lower(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'));
  get diagnostics moved = row_count;
  return moved;
end;
$$;

revoke all on function public.admin_list_unlisted_hospitals() from public, anon;
revoke all on function public.admin_link_unlisted_hospital(text, uuid) from public, anon;
grant execute on function public.admin_list_unlisted_hospitals() to authenticated;
grant execute on function public.admin_link_unlisted_hospital(text, uuid) to authenticated;

-- 7. First list --------------------------------------------------------------
-- The main university and teaching hospitals. Admins add the rest, most of
-- them from the names residents type.

insert into public.hospitals (name, name_ar, governorate, governorate_ar, kind, sort_order) values
  -- Cairo
  ('Kasr Al Ainy Hospital (Cairo University)', 'مستشفى قصر العيني (جامعة القاهرة)', 'Cairo', 'القاهرة', 'university', 10),
  ('New Kasr Al Ainy Teaching Hospital (French Hospital)', 'مستشفى القصر العيني الفرنساوي', 'Cairo', 'القاهرة', 'university', 10),
  ('Abu El Reesh Children''s Hospital', 'مستشفى أبو الريش للأطفال', 'Cairo', 'القاهرة', 'university', 10),
  ('National Cancer Institute', 'المعهد القومي للأورام', 'Cairo', 'القاهرة', 'university', 20),
  ('Ain Shams University Hospital (El Demerdash)', 'مستشفى الدمرداش (جامعة عين شمس)', 'Cairo', 'القاهرة', 'university', 10),
  ('Ain Shams University Specialized Hospital', 'مستشفى عين شمس التخصصي', 'Cairo', 'القاهرة', 'university', 10),
  ('Ain Shams University Maternity Hospital', 'مستشفى عين شمس للولادة', 'Cairo', 'القاهرة', 'university', 20),
  ('Al-Hussein University Hospital (Al-Azhar)', 'مستشفى الحسين الجامعي (الأزهر)', 'Cairo', 'القاهرة', 'university', 10),
  ('Sayed Galal University Hospital (Al-Azhar)', 'مستشفى سيد جلال الجامعي (الأزهر)', 'Cairo', 'القاهرة', 'university', 10),
  ('Bab El Shaereya University Hospital (Al-Azhar)', 'مستشفى باب الشعرية الجامعي (الأزهر)', 'Cairo', 'القاهرة', 'university', 20),
  ('Al-Zahraa University Hospital (Al-Azhar)', 'مستشفى الزهراء الجامعي (الأزهر)', 'Cairo', 'القاهرة', 'university', 20),
  ('Ahmed Maher Teaching Hospital', 'مستشفى أحمد ماهر التعليمي', 'Cairo', 'القاهرة', 'government', 30),
  ('El Sahel Teaching Hospital', 'مستشفى الساحل التعليمي', 'Cairo', 'القاهرة', 'government', 30),
  ('El Matareya Teaching Hospital', 'مستشفى المطرية التعليمي', 'Cairo', 'القاهرة', 'government', 30),
  ('El Galaa Teaching Hospital', 'مستشفى الجلاء التعليمي', 'Cairo', 'القاهرة', 'government', 30),
  ('Nasser Institute Hospital', 'مستشفى معهد ناصر', 'Cairo', 'القاهرة', 'government', 30),
  ('Heliopolis Hospital', 'مستشفى مصر الجديدة', 'Cairo', 'القاهرة', 'government', 40),
  ('El Mounira General Hospital', 'مستشفى المنيرة العام', 'Cairo', 'القاهرة', 'government', 40),
  ('Dar El Shifa Hospital', 'مستشفى دار الشفاء', 'Cairo', 'القاهرة', 'government', 40),
  ('Maadi Armed Forces Hospital', 'مستشفى القوات المسلحة بالمعادي', 'Cairo', 'القاهرة', 'military', 50),
  ('Kobri El Kobba Military Hospitals', 'مجمع مستشفيات كوبري القبة العسكري', 'Cairo', 'القاهرة', 'military', 50),
  ('El Galaa Military Hospital', 'مستشفى الجلاء العسكري', 'Cairo', 'القاهرة', 'military', 50),
  ('Air Force Specialized Hospital', 'مستشفى القوات الجوية التخصصي', 'Cairo', 'القاهرة', 'military', 50),
  ('Children''s Cancer Hospital Egypt 57357', 'مستشفى سرطان الأطفال 57357', 'Cairo', 'القاهرة', 'other', 50),
  ('As-Salam International Hospital', 'مستشفى السلام الدولي', 'Cairo', 'القاهرة', 'private', 60),
  ('Cleopatra Hospital', 'مستشفى كليوباترا', 'Cairo', 'القاهرة', 'private', 60),
  ('Saudi German Hospital Cairo', 'المستشفى السعودي الألماني بالقاهرة', 'Cairo', 'القاهرة', 'private', 60),
  -- Giza
  ('6th of October University Hospital', 'مستشفى جامعة 6 أكتوبر', 'Giza', 'الجيزة', 'university', 10),
  ('Misr University for Science and Technology Hospital', 'مستشفى جامعة مصر للعلوم والتكنولوجيا', 'Giza', 'الجيزة', 'university', 20),
  ('National Heart Institute', 'المعهد القومي للقلب', 'Giza', 'الجيزة', 'government', 30),
  ('Om El Masryeen General Hospital', 'مستشفى أم المصريين العام', 'Giza', 'الجيزة', 'government', 40),
  ('Boulak El Dakrour General Hospital', 'مستشفى بولاق الدكرور العام', 'Giza', 'الجيزة', 'government', 40),
  ('Imbaba General Hospital', 'مستشفى إمبابة العام', 'Giza', 'الجيزة', 'government', 40),
  ('El Haram Hospital', 'مستشفى الهرم', 'Giza', 'الجيزة', 'government', 40),
  ('Police Hospital Agouza', 'مستشفى الشرطة بالعجوزة', 'Giza', 'الجيزة', 'military', 50),
  ('Dar Al Fouad Hospital', 'مستشفى دار الفؤاد', 'Giza', 'الجيزة', 'private', 60),
  -- Alexandria
  ('Alexandria Main University Hospital (El Miri)', 'المستشفى الرئيسي الجامعي بالإسكندرية (الميري)', 'Alexandria', 'الإسكندرية', 'university', 10),
  ('El Shatby University Hospital', 'مستشفى الشاطبي الجامعي', 'Alexandria', 'الإسكندرية', 'university', 10),
  ('Smouha University Children''s Hospital', 'مستشفى سموحة الجامعي للأطفال', 'Alexandria', 'الإسكندرية', 'university', 20),
  ('El Hadra University Hospital', 'مستشفى الحضرة الجامعي', 'Alexandria', 'الإسكندرية', 'university', 20),
  ('El Mowasat University Hospital', 'مستشفى المواساة الجامعي', 'Alexandria', 'الإسكندرية', 'university', 20),
  ('Medical Research Institute Hospital', 'مستشفى معهد البحوث الطبية', 'Alexandria', 'الإسكندرية', 'university', 30),
  ('Gamal Abdel Nasser Hospital (Health Insurance)', 'مستشفى جمال عبد الناصر (التأمين الصحي)', 'Alexandria', 'الإسكندرية', 'government', 40),
  ('Ras El Tin General Hospital', 'مستشفى رأس التين العام', 'Alexandria', 'الإسكندرية', 'government', 40),
  ('Mostafa Kamel Military Hospital', 'مستشفى مصطفى كامل العسكري', 'Alexandria', 'الإسكندرية', 'military', 50),
  -- Dakahlia
  ('Mansoura University Hospital', 'مستشفى المنصورة الجامعي', 'Dakahlia', 'الدقهلية', 'university', 10),
  ('Mansoura University Children''s Hospital', 'مستشفى الأطفال الجامعي بالمنصورة', 'Dakahlia', 'الدقهلية', 'university', 20),
  ('Mansoura Emergency University Hospital', 'مستشفى الطوارئ الجامعي بالمنصورة', 'Dakahlia', 'الدقهلية', 'university', 20),
  ('Mansoura Urology and Nephrology Center', 'مركز الكلى والمسالك البولية بالمنصورة', 'Dakahlia', 'الدقهلية', 'university', 30),
  ('Mansoura Gastroenterology Surgical Center', 'مركز جراحة الجهاز الهضمي بالمنصورة', 'Dakahlia', 'الدقهلية', 'university', 30),
  ('Mansoura Oncology Center', 'مركز الأورام بالمنصورة', 'Dakahlia', 'الدقهلية', 'university', 30),
  ('Mansoura International Hospital', 'مستشفى المنصورة الدولي', 'Dakahlia', 'الدقهلية', 'government', 40),
  -- Gharbia
  ('Tanta University Hospital', 'مستشفى طنطا الجامعي', 'Gharbia', 'الغربية', 'university', 10),
  ('Tanta Emergency University Hospital', 'مستشفى الطوارئ الجامعي بطنطا', 'Gharbia', 'الغربية', 'university', 20),
  ('El Menshawy General Hospital', 'مستشفى المنشاوي العام', 'Gharbia', 'الغربية', 'government', 40),
  -- Sharqia
  ('Zagazig University Hospitals', 'مستشفيات جامعة الزقازيق', 'Sharqia', 'الشرقية', 'university', 10),
  ('Al-Ahrar Teaching Hospital', 'مستشفى الأحرار التعليمي', 'Sharqia', 'الشرقية', 'government', 30),
  -- Qalyubia
  ('Benha University Hospital', 'مستشفى بنها الجامعي', 'Qalyubia', 'القليوبية', 'university', 10),
  ('Benha Teaching Hospital', 'مستشفى بنها التعليمي', 'Qalyubia', 'القليوبية', 'government', 30),
  -- Menoufia
  ('Menoufia University Hospital', 'مستشفى جامعة المنوفية', 'Menoufia', 'المنوفية', 'university', 10),
  ('Shebin El Kom Teaching Hospital', 'مستشفى شبين الكوم التعليمي', 'Menoufia', 'المنوفية', 'government', 30),
  -- Kafr El Sheikh
  ('Kafr El Sheikh University Hospital', 'مستشفى جامعة كفر الشيخ', 'Kafr El Sheikh', 'كفر الشيخ', 'university', 10),
  ('Kafr El Sheikh General Hospital', 'مستشفى كفر الشيخ العام', 'Kafr El Sheikh', 'كفر الشيخ', 'government', 40),
  -- Damietta
  ('Al-Azhar University Hospital Damietta', 'مستشفى الأزهر الجامعي بدمياط', 'Damietta', 'دمياط', 'university', 10),
  ('Damietta General Hospital', 'مستشفى دمياط العام', 'Damietta', 'دمياط', 'government', 40),
  -- Beheira
  ('Damanhour Teaching Hospital', 'مستشفى دمنهور التعليمي', 'Beheira', 'البحيرة', 'government', 30),
  -- Canal and Sinai
  ('Suez Canal University Hospital', 'مستشفى جامعة قناة السويس', 'Ismailia', 'الإسماعيلية', 'university', 10),
  ('Ismailia General Hospital', 'مستشفى الإسماعيلية العام', 'Ismailia', 'الإسماعيلية', 'government', 40),
  ('Suez General Hospital', 'مستشفى السويس العام', 'Suez', 'السويس', 'government', 40),
  ('El Arish General Hospital', 'مستشفى العريش العام', 'North Sinai', 'شمال سيناء', 'government', 40),
  ('Sharm El Sheikh International Hospital', 'مستشفى شرم الشيخ الدولي', 'South Sinai', 'جنوب سيناء', 'government', 40),
  -- Upper Egypt
  ('Fayoum University Hospital', 'مستشفى جامعة الفيوم', 'Fayoum', 'الفيوم', 'university', 10),
  ('Fayoum General Hospital', 'مستشفى الفيوم العام', 'Fayoum', 'الفيوم', 'government', 40),
  ('Beni Suef University Hospital', 'مستشفى جامعة بني سويف', 'Beni Suef', 'بني سويف', 'university', 10),
  ('Beni Suef General Hospital', 'مستشفى بني سويف العام', 'Beni Suef', 'بني سويف', 'government', 40),
  ('Minia University Hospital', 'مستشفى جامعة المنيا', 'Minya', 'المنيا', 'university', 10),
  ('Minia General Hospital', 'مستشفى المنيا العام', 'Minya', 'المنيا', 'government', 40),
  ('Assiut University Hospital', 'مستشفى أسيوط الجامعي', 'Assiut', 'أسيوط', 'university', 10),
  ('Assiut University Children''s Hospital', 'مستشفى الأطفال الجامعي بأسيوط', 'Assiut', 'أسيوط', 'university', 20),
  ('South Egypt Cancer Institute', 'معهد جنوب مصر للأورام', 'Assiut', 'أسيوط', 'university', 30),
  ('Al-Azhar University Hospital Assiut', 'مستشفى الأزهر الجامعي بأسيوط', 'Assiut', 'أسيوط', 'university', 20),
  ('Assiut General Hospital', 'مستشفى أسيوط العام', 'Assiut', 'أسيوط', 'government', 40),
  ('Sohag University Hospital', 'مستشفى سوهاج الجامعي', 'Sohag', 'سوهاج', 'university', 10),
  ('Sohag General Hospital', 'مستشفى سوهاج العام', 'Sohag', 'سوهاج', 'government', 40),
  ('Qena University Hospital', 'مستشفى قنا الجامعي', 'Qena', 'قنا', 'university', 10),
  ('Qena General Hospital', 'مستشفى قنا العام', 'Qena', 'قنا', 'government', 40),
  ('Luxor International Hospital', 'مستشفى الأقصر الدولي', 'Luxor', 'الأقصر', 'government', 40),
  ('Luxor General Hospital', 'مستشفى الأقصر العام', 'Luxor', 'الأقصر', 'government', 40),
  ('Aswan University Hospital', 'مستشفى جامعة أسوان', 'Aswan', 'أسوان', 'university', 10),
  ('Aswan Heart Centre (Magdi Yacoub)', 'مركز مجدي يعقوب للقلب بأسوان', 'Aswan', 'أسوان', 'other', 30),
  -- Coast and desert
  ('Hurghada General Hospital', 'مستشفى الغردقة العام', 'Red Sea', 'البحر الأحمر', 'government', 40),
  ('Marsa Matrouh General Hospital', 'مستشفى مرسى مطروح العام', 'Matrouh', 'مطروح', 'government', 40),
  ('Kharga General Hospital', 'مستشفى الخارجة العام', 'New Valley', 'الوادي الجديد', 'government', 40)
on conflict do nothing;
