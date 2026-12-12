-- Tree building, best-witness approval, stewards, and what each viewer sees.
begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;
select no_plan();

-- Fixtures ------------------------------------------------------------------------------------
create schema tests;
grant usage on schema tests to authenticated;
create table tests.ids (name text primary key, id uuid);
grant all on tests.ids to authenticated;
create function tests.id(p text) returns uuid language sql stable as $$ select id from tests.ids where name = p $$;
create function tests.keep(p text, v uuid) returns uuid language sql as $$
  insert into tests.ids values (p, v) on conflict (name) do update set id = excluded.id returning id $$;
grant execute on all functions in schema tests to authenticated;

insert into auth.users (id, phone, aud, role) values
  ('00000000-0000-0000-0000-0000000000a1', '254700000001', 'authenticated', 'authenticated'),  -- owner
  ('00000000-0000-0000-0000-0000000000c2', '254700000002', 'authenticated', 'authenticated'),  -- cousin
  ('00000000-0000-0000-0000-0000000000d4', '254700000004', 'authenticated', 'authenticated');  -- stranger

-- Owner -------------------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;

select throws_ok($$ select create_family_space('Wafula family', 'Amani', 'Wafula') $$,
  '42501', null, 'No tree without consent to sensitive data processing');

select give_consent('sensitive_family_data', 'v1-2026-12');
select give_consent('cross_border_transfer', 'v1-2026-12');

select tests.keep('space', create_family_space('Wafula family', 'Amani', 'Wafula', '1990-04-02', 'day'));
select tests.keep('owner_p', (select person_id from my_spaces()));

select is((select role::text from my_spaces()), 'owner', 'Creator is the owner');

select tests.keep('father', (select person_id from propose_person(
  tests.id('space'), tests.id('owner_p'), 'parent', 'biological', 'Peter', 'Wafula',
  true, '1950-01-01', 'year', '2010-06-01', 'day')));
select isnt(tests.id('father'), null, 'Owner adds their own dead father: live at once');

select tests.keep('grandfather', (select person_id from propose_person(
  tests.id('space'), tests.id('father'), 'parent', 'biological', 'Joseph', 'Wafula', true, '1920-01-01', 'approximate')));
select isnt(tests.id('grandfather'), null, 'Owner adds a dead grandfather: owner is the fallback witness, live at once');

select throws_ok($$ select * from propose_person(tests.id('space'), tests.id('grandfather'), 'child', 'biological',
  'Jane', 'Wafula', false, '1960-02-02') $$,
  '42501', null, 'A living relative who has not joined cannot be added with a birth date');

select tests.keep('aunt', (select person_id from propose_person(
  tests.id('space'), tests.id('grandfather'), 'child', 'biological', 'Jane', 'Wafula')));
select isnt(tests.id('aunt'), null, 'Living placeholder with name and one link is allowed');

select tests.keep('cousin_p', (select person_id from propose_person(
  tests.id('space'), tests.id('aunt'), 'child', 'biological', 'Baraka', 'Otieno')));

select tests.keep('child', (select person_id from propose_person(
  tests.id('space'), tests.id('owner_p'), 'child', 'biological', 'Zawadi', 'Wafula', false, '2018-09-09')));
select isnt(tests.id('child'), null, 'Owner adds their own minor child with a birth date');

select throws_ok($$ select * from propose_relationship(tests.id('space'), tests.id('owner_p'), tests.id('grandfather'),
  'parent_of', 'biological') $$,
  '23514', null, 'Nobody can become their own ancestor');

select tests.keep('mother', (select person_id from propose_person(
  tests.id('space'), tests.id('owner_p'), 'parent', 'biological', 'Mary', 'Wafula', true)));
select throws_ok($$ select * from propose_person(tests.id('space'), tests.id('owner_p'), 'parent', 'biological',
  'Someone', 'Else', true) $$,
  '23514', null, 'No third biological parent');

select tests.keep('stepfather', (select person_id from propose_person(
  tests.id('space'), tests.id('owner_p'), 'parent', 'step', 'Samuel', 'Kip', true, null, null, null, null, true)));

select throws_ok($$ select * from persons $$, '42501', null, 'Clients cannot read the persons table directly');
select throws_ok($$ insert into relationships (from_person_id, to_person_id, kind, subtype, status)
  values (tests.id('owner_p'), tests.id('aunt'), 'parent_of', 'biological', 'confirmed') $$,
  '42501', null, 'Clients cannot write relationships directly');

select is((select birth_date from tree_people(tests.id('space')) where id = tests.id('owner_p')), '1990-04-02'::date,
  'Owner sees their own birth date');
select is((select birth_date from tree_people(tests.id('space')) where id = tests.id('child')), '2018-09-09'::date,
  'Guardian sees their minor child''s birth date');

reset role;
select is((select guardian_person_id from persons where id = tests.id('child')), tests.id('owner_p'),
  'The owner is recorded as guardian of their minor child');

-- The cousin joins (invite flow is tested in 02) ----------------------------------------------
insert into consents (user_id, kind, wording_version) values
  ('00000000-0000-0000-0000-0000000000c2', 'sensitive_family_data', 'v1'),
  ('00000000-0000-0000-0000-0000000000c2', 'cross_border_transfer', 'v1');
update persons set user_id = '00000000-0000-0000-0000-0000000000c2' where id = tests.id('cousin_p');
insert into memberships (space_id, user_id, role, person_id)
values (tests.id('space'), '00000000-0000-0000-0000-0000000000c2', 'member', tests.id('cousin_p'));

-- Stranger sees nothing -----------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d4","role":"authenticated"}', true);
set local role authenticated;
select is((select count(*) from tree_people(tests.id('space'))), 0::bigint, 'A non-member sees no people');
select is((select count(*) from tree_links(tests.id('space'))), 0::bigint, 'A non-member sees no links');
select throws_ok($$ select * from propose_person(tests.id('space'), tests.id('father'), 'child', 'biological', 'X') $$,
  '42501', null, 'A non-member cannot propose');
reset role;

-- Cousin's view and proposals -----------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;

select is((select count(*) from tree_people(tests.id('space'))), 8::bigint, 'A member sees everyone in the tree');
select is((select birth_date from tree_people(tests.id('space')) where id = tests.id('owner_p')), null::date,
  'A member does not see another living member''s birth date');
select is((select birth_date from tree_people(tests.id('space')) where id = tests.id('child')), null::date,
  'A member does not see someone else''s child''s birth date');
select is((select birth_date from tree_people(tests.id('space')) where id = tests.id('father')), '1950-01-01'::date,
  'A member sees a dead relative''s dates');
select is((select given_names from tree_people(tests.id('space')) where id = tests.id('aunt')), 'Jane',
  'A member sees a living placeholder''s name');
select is((select subtype::text from tree_links(tests.id('space')) where from_person_id = tests.id('stepfather')), null,
  'A private parentage type is hidden from relatives who are not part of it');

-- A claim about the owner needs the owner's approval.
select tests.keep('prop1', (select proposal_id from propose_person(
  tests.id('space'), tests.id('owner_p'), 'partner', 'married', 'Neema', 'Achieng')));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('prop1')), 'pending',
  'A claim about another member waits for that member');
select throws_ok($$ select decide_proposal(tests.id('prop1'), 'approve') $$,
  '42501', null, 'Nobody approves their own proposal');

select throws_ok($$ select * from propose_person_update(tests.id('space'), tests.id('owner_p'), '{"given_names":"Changed"}') $$,
  '42501', null, 'Living members control their own record');

-- Cousin edits their own record: live at once.
select is((select status::text from propose_person_update(tests.id('space'), tests.id('cousin_p'),
  '{"family_name":"Otieno-Wafula"}')), 'approved', 'Your own record changes at once');

-- Cousin proposes a fact about a dead ancestor: goes to the admins while there is no steward.
select tests.keep('prop2', (select proposal_id from propose_person_update(tests.id('space'), tests.id('grandfather'),
  '{"death_date":"1990-03-03","is_deceased":true}')));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('prop2')), 'pending',
  'A change to a dead ancestor with no steward waits for the owner');
select throws_ok($$ select audit_entries(tests.id('space')) $$, '42501', null, 'Members cannot read the audit log');
reset role;

-- Stranger cannot decide ----------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d4","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select decide_proposal(tests.id('prop1'), 'approve') $$,
  '42501', null, 'A non-member cannot approve');
reset role;

-- Owner decides --------------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select is((select count(*) from pending_approvals(tests.id('space'))), 2::bigint,
  'Owner sees both proposals waiting for them');
select is(decide_proposal(tests.id('prop1'), 'approve')::text, 'approved', 'Owner approves the claim about themselves');
select is(decide_proposal(tests.id('prop2'), 'approve')::text, 'approved', 'Owner approves the change to a dead ancestor');
select is((select death_date from tree_people(tests.id('space')) where id = tests.id('grandfather')), '1990-03-03'::date,
  'The approved change is live');

-- Stewards
select throws_ok($$ select grant_stewardship(tests.id('space'), tests.id('father'), '00000000-0000-0000-0000-0000000000c2') $$,
  '22023', null, 'A steward must descend from the person');
select lives_ok($$ select grant_stewardship(tests.id('space'), tests.id('grandfather'), '00000000-0000-0000-0000-0000000000c2') $$,
  'Owner names the cousin steward of their common grandfather');

-- With a steward in place, even the owner's change to that ancestor waits for the steward.
select tests.keep('prop3', (select proposal_id from propose_person_update(tests.id('space'), tests.id('grandfather'),
  '{"given_names":"Joseph Barasa"}')));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('prop3')), 'pending',
  'The steward is the best witness for that ancestor, not the owner');
select ok((select count(*) > 0 from audit_entries(tests.id('space'))), 'The owner reads the audit log');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select is(decide_proposal(tests.id('prop3'), 'reject', 'Wrong name')::text, 'rejected', 'The steward can reject it');
select is((select status::text from propose_person_update(tests.id('space'), tests.id('grandfather'),
  '{"birth_date":"1921-05-05","birth_date_precision":"day"}')), 'approved',
  'A steward''s own change to their ancestor is live at once');
reset role;

select throws_ok($$ update audit_log set action = 'x' $$, 'P0001', null, 'The audit log cannot be edited');

select * from finish();
rollback;
