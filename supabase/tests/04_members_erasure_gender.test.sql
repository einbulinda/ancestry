-- Gender, detached records and reattaching, erasing records, removing and restoring members.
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
  where from_person_id = tests.id(a) and to_person_id = tests.id(b) and status = 'confirmed' $$;
grant execute on all functions in schema tests to authenticated;

insert into auth.users (id, phone, aud, role) values
  ('00000000-0000-0000-0000-0000000000a1', '254799000001', 'authenticated', 'authenticated'),  -- owner
  ('00000000-0000-0000-0000-0000000000c2', '254799000002', 'authenticated', 'authenticated'),  -- cousin
  ('00000000-0000-0000-0000-0000000000b3', '254799000003', 'authenticated', 'authenticated'),  -- guest
  ('00000000-0000-0000-0000-0000000000f6', '254799000006', 'authenticated', 'authenticated');  -- partner
insert into consents (user_id, kind, wording_version)
select '00000000-0000-0000-0000-0000000000a1', k, 'v1'
from unnest(array['sensitive_family_data', 'cross_border_transfer']::consent_kind[]) k;

-- Owner builds the tree -----------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('space', create_family_space('Wafula family', 'Amani', 'Wafula'));
select tests.keep('owner', (select person_id from my_spaces()));

select throws_ok($$ select * from propose_person(tests.id('space'), tests.id('owner'), 'partner', 'married',
  'Neema', 'Achieng', false, null, null, null, null, false, 'female') $$, '42501', null,
  'Gender cannot be given for a living relative who has not joined');
select tests.keep('neema', (select person_id from propose_person(
  tests.id('space'), tests.id('owner'), 'partner', 'married', 'Neema', 'Achieng')));
select tests.keep('peter', (select person_id from propose_person(
  tests.id('space'), tests.id('owner'), 'parent', 'biological', 'Peter', 'Wafula', true, '1950-01-01',
  null, null, null, false, 'male')));
select is((select gender::text from tree_people(tests.id('space')) where id = tests.id('peter')), 'male',
  'A dead relative can be given a gender');
select tests.keep('jane', (select person_id from propose_person(
  tests.id('space'), tests.id('peter'), 'child', 'biological', 'Jane', 'Wafula')));
select tests.keep('baraka', (select person_id from propose_person(
  tests.id('space'), tests.id('jane'), 'child', 'biological', 'Baraka', 'Otieno')));
select tests.keep('ruth', (select person_id from propose_person(
  tests.id('space'), tests.id('peter'), 'partner', 'married', 'Ruth', 'Wafula', true)));
select tests.keep('wekesa', (select person_id from propose_person(
  tests.id('space'), tests.id('ruth'), 'child', 'biological', 'Wekesa', 'Wafula', true)));

select is((select status::text from propose_person_update(tests.id('space'), tests.id('owner'), '{"gender":"female"}')),
  'approved', 'A member sets their own gender at once');
select throws_ok($$ select * from propose_person_update(tests.id('space'), tests.id('owner'), '{"gender":"other"}') $$,
  '22023', null, 'Gender is female, male or empty');
reset role;

-- Members join (invite flow is covered in 02)
update persons set user_id = '00000000-0000-0000-0000-0000000000c2' where id = tests.id('baraka');
update persons set user_id = '00000000-0000-0000-0000-0000000000f6' where id = tests.id('neema');
insert into memberships (space_id, user_id, role, person_id) values
  (tests.id('space'), '00000000-0000-0000-0000-0000000000c2', 'member', tests.id('baraka')),
  (tests.id('space'), '00000000-0000-0000-0000-0000000000f6', 'member', tests.id('neema')),
  (tests.id('space'), '00000000-0000-0000-0000-0000000000b3', 'guest', null);

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select is((select gender::text from tree_people(tests.id('space')) where id = tests.id('owner')), 'female',
  'Family members see a living member''s gender');
select throws_ok($$ select * from propose_person_update(tests.id('space'), tests.id('owner'), '{"gender":"male"}') $$,
  '42501', null, 'Nobody else sets a living member''s gender');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b3","role":"authenticated"}', true);
set local role authenticated;
select is((select gender::text from tree_people(tests.id('space')) where id = tests.id('owner')), null,
  'Guests do not see a living member''s gender');
select is((select gender::text from tree_people(tests.id('space')) where id = tests.id('peter')), 'male',
  'Guests see a dead relative''s gender');
select tests.keep('gprop', (select proposal_id from propose_person(
  tests.id('space'), tests.id('peter'), 'parent', 'biological', 'Mzee', 'Wafula', true)));
select is((select count(*) from detached_people(tests.id('space'))), 0::bigint, 'Guests see no detached list');
reset role;

-- Detach and reattach ------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select is((select status::text from propose_relationship_correction(tests.id('space'), tests.link('peter', 'ruth'),
  'remove', 'Wrong family')), 'approved', 'Owner removes Ruth''s only link');
select is((select count(*) from tree_people(tests.id('space')) where id in (tests.id('ruth'), tests.id('wekesa'))),
  0::bigint, 'Ruth and her son drop out of the tree');
select is((select count(*) from detached_people(tests.id('space'))), 2::bigint, 'Both are listed as detached');
select throws_ok($$ select * from propose_reattach(tests.id('space'), tests.id('jane'), tests.id('peter'), 'child', 'biological') $$,
  '42704', null, 'Only detached records can be reattached');
select is((select status::text from propose_reattach(tests.id('space'), tests.id('ruth'), tests.id('peter'),
  'partner', 'customary')), 'approved', 'Owner reattaches Ruth as Peter''s customary wife');
select is((select count(*) from detached_people(tests.id('space'))), 0::bigint,
  'Reattaching Ruth brings her son back too');
reset role;

-- Erasing records ----------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select * from propose_erase_person(tests.id('space'), tests.id('owner'), 'x') $$,
  '42501', null, 'Members'' records cannot be erased by others');
select throws_ok($$ select * from propose_erase_person(tests.id('space'), tests.id('wekesa'), ' ') $$,
  '22023', null, 'Erasing needs a reason');
select tests.keep('erase1', (select proposal_id from propose_erase_person(tests.id('space'), tests.id('wekesa'),
  'He never existed: a mix-up with another family')));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('erase1')), 'pending',
  'Erasing a dead relative waits for approval');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select is(decide_proposal(tests.id('erase1'), 'approve')::text, 'approved', 'The witness approves the erasure');
select is((select count(*) from tree_people(tests.id('space')) where id = tests.id('wekesa')), 0::bigint,
  'The erased record is gone from the tree');
select ok(exists (select 1 from audit_entries(tests.id('space')) where action = 'person.erased'),
  'The erasure is in the audit log');

-- Erasing Jane, in the middle of the tree, detaches her son Baraka.
select tests.keep('erase2', (select proposal_id from propose_erase_person(tests.id('space'), tests.id('jane'),
  'Entered twice')));
reset role;
select is((select count(*) from persons where id = tests.id('wekesa')), 0::bigint, 'The erased record is deleted');
select is((select payload::text from proposals where applied_person_id is null and kind = 'add_person'
           and payload::text like '%Wekesa%'), null, 'Old proposals no longer hold the erased name');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select is(decide_proposal(tests.id('erase2'), 'approve')::text, 'approved',
  'Erasing Jane needs her son''s approval too, as he is linked to her');
reset role;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select is((select count(*) from detached_people(tests.id('space')) where id = tests.id('baraka')), 1::bigint,
  'Baraka is listed as detached, ready to reattach');

-- Removing members ---------------------------------------------------------------------------
select throws_ok($$ select remove_member(tests.id('space'), '00000000-0000-0000-0000-0000000000b3', '') $$,
  '22023', null, 'Removing someone needs a reason');
select lives_ok($$ select remove_member(tests.id('space'), '00000000-0000-0000-0000-0000000000b3', 'Not a relative after all') $$,
  'The owner removes the guest');
select is((select count(*) from removed_members(tests.id('space'))), 1::bigint, 'The owner sees who was removed');
reset role;
select is((select status::text from proposals where id = tests.id('gprop')), 'withdrawn',
  'A removed member''s pending proposals are withdrawn');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b3","role":"authenticated"}', true);
set local role authenticated;
select is((select count(*) from tree_people(tests.id('space'))), 0::bigint, 'A removed member sees nothing');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select remove_member(tests.id('space'), '00000000-0000-0000-0000-0000000000a1', 'x') $$,
  '42501', null, 'Members cannot remove anyone');
select throws_ok($$ select restore_member(tests.id('space'), '00000000-0000-0000-0000-0000000000b3') $$,
  '42501', null, 'Only the owner restores access');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select lives_ok($$ select restore_member(tests.id('space'), '00000000-0000-0000-0000-0000000000b3') $$,
  'The owner restores the guest');
select throws_ok($$ select leave_space(tests.id('space')) $$, '42501', null, 'The owner cannot just leave');
select throws_ok($$ select erase_my_record() $$, '42501', null, 'An owner hands the tree over before erasing');
reset role;

-- Leaving and erasing yourself ----------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select lives_ok($$ select leave_space(tests.id('space')) $$, 'A member leaves');
select is((select count(*) from my_spaces()), 0::bigint, 'After leaving they have no tree');
reset role;

-- Neema has proposed something and been sent an invite, so the account has history attached.
insert into invites (space_id, role, person_id, token_hash, phone_hash, invited_by, status)
values (tests.id('space'), 'member', tests.id('neema'), 'test-token-hash',
        private.keyed_hash('254799000006'), '00000000-0000-0000-0000-0000000000a1', 'accepted');
insert into proposals (space_id, proposed_by, kind, payload, status)
values (tests.id('space'), '00000000-0000-0000-0000-0000000000f6', 'add_relationship', '{}', 'rejected');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000f6","role":"authenticated"}', true);
set local role authenticated;
select lives_ok($$ select erase_my_record() $$, 'A member erases their own record');
reset role;
select is((select count(*) from auth.users where id = '00000000-0000-0000-0000-0000000000f6'), 0::bigint,
  'Their sign-in account is deleted');
select is((select count(*) from invites where phone_hash = private.keyed_hash('254799000006')), 0::bigint,
  'Invites sent to their phone number are deleted');
select is((select count(*) from consents where user_id = '00000000-0000-0000-0000-0000000000f6'), 0::bigint,
  'Their consent records go with the account');
select is((select count(*) from proposals where proposed_by is null and status = 'rejected'), 1::bigint,
  'Their past proposals stay, without an author');
insert into auth.users (id, phone, aud, role)
values ('00000000-0000-0000-0000-0000000000f7', '254799000006', 'authenticated', 'authenticated');
select pass('The same phone number can sign up again as a new account');
select is((select given_names || coalesce(family_name, '') || coalesce(gender::text, '') from persons
           where id = tests.id('neema')), 'Unnamed relative', 'Their details are wiped');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select is((select count(*) from tree_links(tests.id('space'))
           where tests.id('neema') in (from_person_id, to_person_id)), 1::bigint,
  'The node stays so other people''s links do not break');
select isnt((select given_names from tree_people(tests.id('space')) where id = tests.id('neema')), 'Neema',
  'Nobody sees their name any more');
reset role;

select * from finish();
rollback;
