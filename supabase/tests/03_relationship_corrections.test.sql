-- Correcting a relationship entered by mistake: same approval as a new link, the old link paused
-- while it waits, restored on rejection, and nothing deleted.
begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;
select no_plan();

create schema tests;
grant usage on schema tests to authenticated;
create table tests.ids (name text primary key, id uuid);
grant all on tests.ids to authenticated;
create function tests.id(p text) returns uuid language sql stable as $$ select id from tests.ids where name = p $$;
create function tests.keep(p text, v uuid) returns uuid language sql as $$
  insert into tests.ids values (p, v) on conflict (name) do update set id = excluded.id returning id $$;
create function tests.link(a text, b text) returns uuid language sql stable security definer as $$
  select id from public.relationships
  where from_person_id = tests.id(a) and to_person_id = tests.id(b) and status in ('confirmed', 'disputed') $$;
create function tests.link_status(p_id uuid) returns text language sql stable security definer as $$
  select status::text from public.relationships where id = p_id $$;
grant execute on all functions in schema tests to authenticated;

insert into auth.users (id, phone, aud, role) values
  ('00000000-0000-0000-0000-0000000000a1', '254799000001', 'authenticated', 'authenticated'),  -- owner
  ('00000000-0000-0000-0000-0000000000c2', '254799000002', 'authenticated', 'authenticated'),  -- cousin
  ('00000000-0000-0000-0000-0000000000d4', '254799000004', 'authenticated', 'authenticated');  -- stranger
insert into consents (user_id, kind, wording_version)
select '00000000-0000-0000-0000-0000000000a1', k, 'v1'
from unnest(array['sensitive_family_data', 'cross_border_transfer']::consent_kind[]) k;

-- Owner builds: Amani <- Peter (dead) -> Jane (placeholder) -> Baraka (claimed by the cousin)
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('space', create_family_space('Wafula family', 'Amani', 'Wafula'));
select tests.keep('owner', (select person_id from my_spaces()));
select tests.keep('peter', (select person_id from propose_person(
  tests.id('space'), tests.id('owner'), 'parent', 'biological', 'Peter', 'Wafula', true, '1950-01-01')));
select tests.keep('jane', (select person_id from propose_person(
  tests.id('space'), tests.id('peter'), 'child', 'biological', 'Jane', 'Wafula')));
select tests.keep('baraka', (select person_id from propose_person(
  tests.id('space'), tests.id('jane'), 'child', 'biological', 'Baraka', 'Otieno')));
select tests.keep('ruth', (select person_id from propose_person(
  tests.id('space'), tests.id('peter'), 'partner', 'married', 'Ruth', 'Wafula', true)));
reset role;

update persons set user_id = '00000000-0000-0000-0000-0000000000c2' where id = tests.id('baraka');
insert into memberships (space_id, user_id, role, person_id)
values (tests.id('space'), '00000000-0000-0000-0000-0000000000c2', 'member', tests.id('baraka'));

-- Owner fixes a type on their own parent link: they witness both ends, so it applies at once.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('old_owner_link', tests.link('peter', 'owner'));
select throws_ok($$ select * from propose_relationship_correction(tests.id('space'), tests.link('peter', 'owner'),
  'change', '  ') $$, '22023', null, 'A correction needs a reason');
select throws_ok($$ select * from propose_relationship_correction(tests.id('space'), tests.link('peter', 'owner'),
  'change', 'No change', null, null, null, 'biological') $$, '22023', null, 'A correction must change something');
select is((select status::text from propose_relationship_correction(tests.id('space'), tests.link('peter', 'owner'),
  'change', 'Peter adopted me', null, null, null, 'adoptive')), 'approved',
  'The owner corrects their own link at once');
select is((select subtype::text from tree_links(tests.id('space'))
           where from_person_id = tests.id('peter') and to_person_id = tests.id('owner')), 'adoptive',
  'The corrected link is live');
reset role;
select is(tests.link_status(tests.id('old_owner_link')), 'rejected', 'The mistaken link is kept, marked as replaced');
select isnt((select superseded_by_proposal from relationships where id = tests.id('old_owner_link')), null::uuid,
  'The replaced link records which correction replaced it');

-- The cousin says Jane is Peter's partner's child only, not Peter's: structural, so it pauses.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('jane_link', tests.link('peter', 'jane'));
select tests.keep('fix1', (select proposal_id from propose_relationship_correction(
  tests.id('space'), tests.id('jane_link'), 'change', 'Jane is Ruth''s daughter from her first marriage',
  tests.id('ruth'))));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('fix1')), 'pending',
  'A correction touching others waits for their witnesses');
select is((select status::text from tree_links(tests.id('space')) where id = tests.id('jane_link')), 'disputed',
  'The old link is paused while the correction waits');
select is((select count(*) from tree_people(tests.id('space'))), 5::bigint,
  'A paused link does not hide anyone from the tree');
select throws_ok($$ select * from propose_relationship_correction(tests.id('space'), tests.id('jane_link'),
  'remove', 'Duplicate') $$, '42704', null, 'A paused link cannot get a second correction');
select throws_ok($$ select decide_proposal(tests.id('fix1'), 'approve') $$, '42501', null,
  'The proposer cannot approve their own correction');
reset role;

-- A paused link grants nothing: the cousin cannot be made steward of Peter through it.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select grant_stewardship(tests.id('space'), tests.id('peter'), '00000000-0000-0000-0000-0000000000c2') $$,
  '22023', null, 'A paused link grants no stewardship');
select ok(exists (select 1 from audit_entries(tests.id('space')) where action = 'relationship.paused'),
  'The pause is in the audit log');
select is(decide_proposal(tests.id('fix1'), 'reject', 'Peter is her father')::text, 'rejected',
  'The witness rejects the correction');
select is((select status::text from tree_links(tests.id('space')) where id = tests.id('jane_link')), 'confirmed',
  'A rejected correction restores the link');
select ok(exists (select 1 from audit_entries(tests.id('space')) where action = 'relationship.restored'),
  'The restore is in the audit log');
select lives_ok($$ select grant_stewardship(tests.id('space'), tests.id('peter'), '00000000-0000-0000-0000-0000000000c2') $$,
  'The restored link grants stewardship again');
reset role;

-- The cousin asks to remove a link about the owner: the owner must approve.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('fix2', (select proposal_id from propose_relationship_correction(
  tests.id('space'), tests.link('peter', 'owner'), 'change', 'Amani is Peter''s nephew, not his son',
  null, null, null, null, true)));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('fix2')), 'pending',
  'A correction about another member waits for them');
select is((select status::text from tree_links(tests.id('space'))
           where from_person_id = tests.id('peter') and to_person_id = tests.id('owner')), 'confirmed',
  'A correction that only changes privacy does not pause the link');
select lives_ok($$ select withdraw_proposal(tests.id('fix2')) $$, 'The proposer withdraws it');
reset role;

-- Removing a link between dead relatives: Peter now has a steward, so even the owner needs the
-- steward's approval.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('ruth_link', tests.link('peter', 'ruth'));
select tests.keep('fix3', (select proposal_id from propose_relationship_correction(tests.id('space'),
  tests.id('ruth_link'), 'remove', 'Entered twice')));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('fix3')), 'pending',
  'Removing a link to a stewarded ancestor waits for the steward, even for the owner');
reset role;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select is(decide_proposal(tests.id('fix3'), 'approve')::text, 'approved', 'The steward approves the removal');
select is((select count(*) from tree_links(tests.id('space')) where id = tests.id('ruth_link')), 0::bigint,
  'A removed link no longer shows');
reset role;
select is(tests.link_status(tests.id('ruth_link')), 'rejected', 'A removed link stays on record');

-- Strangers and cycles
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d4","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select * from propose_relationship_correction(tests.id('space'), tests.id('jane_link'),
  'remove', 'x') $$, '42501', null, 'A non-member cannot propose a correction');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select * from propose_relationship_correction(tests.id('space'), tests.link('peter', 'owner'),
  'change', 'wrong way round', tests.id('baraka'), tests.id('peter')) $$, '23514', null,
  'A correction cannot make someone their own ancestor');
reset role;

select * from finish();
rollback;
