-- Every student belongs to an organization (owner decision 2026-12-07).
--
-- The app now sends a student with no organization to a required-code
-- screen. Before that ships, students who already named a university join
-- that university's organization, so they are never asked:
--
--   October 6 University      -> October 6 University (code VQ33U4D3)
--   AASTMT                    -> AASTMT (code AASTMT)
--   British University (BUE)  -> BUE (code BUE256)
--
-- Skipped: a student who already belongs to any organization (they chose
-- one), and one an admin removed from that organization.
--
-- Data only. Rollback: delete from public.organization_members where
-- source = 'migration' and created_at = <this run's timestamp>.

insert into public.organization_members (organization_id, user_id, source)
select m.organization_id, p.id, 'migration'
from public.profiles p
join (
  values
    ('18a89927-1852-4220-81d4-15f85497dc60'::uuid, '18a89927-1852-4220-81d4-15f85497dc60'::uuid),
    ('39779587-911f-4180-9844-ca618f98a405'::uuid, 'f688670e-4435-4013-81c3-aea85851e1cd'::uuid),
    ('57f60363-68cb-4072-a84d-0a198e59f2c5'::uuid, '4942c2e0-2718-4cc2-bd1d-25498a87d79d'::uuid)
) as m (university_id, organization_id)
  on m.university_id = p.university_id
where p.role::text = 'student'
  and not exists (
    select 1 from public.organization_members om where om.user_id = p.id
  )
  and not exists (
    select 1 from private.organization_removals r
    where r.user_id = p.id and r.organization_id = m.organization_id
  )
on conflict (organization_id, user_id) do nothing;
