-- Phone invites, claiming a placeholder, guests, and who approves what guests add.
begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;
select no_plan();

create schema tests;
grant usage on schema tests to authenticated, anon;
create table tests.ids (name text primary key, id uuid, token text);
grant all on tests.ids to authenticated, anon;
create function tests.id(p text) returns uuid language sql stable as $$ select id from tests.ids where name = p $$;
create function tests.token(p text) returns text language sql stable as $$ select token from tests.ids where name = p $$;
create function tests.keep(p text, v uuid) returns uuid language sql as $$
  insert into tests.ids (name, id) values (p, v) on conflict (name) do update set id = excluded.id returning id $$;
create function tests.keep_token(p text, v text) returns text language sql as $$
  insert into tests.ids (name, token) values (p, v) on conflict (name) do update set token = excluded.token returning token $$;
grant execute on all functions in schema tests to authenticated, anon;

insert into auth.users (id, phone, aud, role) values
  ('00000000-0000-0000-0000-0000000000a1', '254700000001', 'authenticated', 'authenticated'),  -- owner
  ('00000000-0000-0000-0000-0000000000c2', '254700000002', 'authenticated', 'authenticated'),  -- cousin
  ('00000000-0000-0000-0000-0000000000b3', '254700000003', 'authenticated', 'authenticated'),  -- guest historian
  ('00000000-0000-0000-0000-0000000000d4', '254700000004', 'authenticated', 'authenticated'),  -- uncle who declines
  ('00000000-0000-0000-0000-0000000000e5', '254700000005', 'authenticated', 'authenticated');  -- someone else

insert into consents (user_id, kind, wording_version)
select u, k, 'v1' from unnest(array['00000000-0000-0000-0000-0000000000a1',
                                    '00000000-0000-0000-0000-0000000000b3',
                                    '00000000-0000-0000-0000-0000000000e5']::uuid[]) u,
                       unnest(array['sensitive_family_data', 'cross_border_transfer']::consent_kind[]) k;

-- Owner builds a small tree and invites -------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('space', create_family_space('Wafula family', 'Amani', 'Wafula'));
select tests.keep('owner_p', (select person_id from my_spaces()));
select tests.keep('father', (select person_id from propose_person(
  tests.id('space'), tests.id('owner_p'), 'parent', 'biological', 'Peter', 'Wafula', true, '1950-01-01')));
select tests.keep('cousin_p', (select person_id from propose_person(
  tests.id('space'), tests.id('father'), 'child', 'biological', 'Jane', 'Wafula')));
select tests.keep('uncle_p', (select person_id from propose_person(
  tests.id('space'), tests.id('father'), 'child', 'biological', 'Bob', 'Wafula')));

select throws_ok($$ select create_invite(tests.id('space'), '+1 415 555 0100', tests.id('cousin_p')) $$,
  '22023', null, 'Only Kenyan mobile numbers can be invited');
select throws_ok($$ select create_invite(tests.id('space'), '0700000002', tests.id('father')) $$,
  '22023', null, 'Dead relatives cannot be invited');
select tests.keep_token('cousin_invite', create_invite(tests.id('space'), '0700 000 002', tests.id('cousin_p')));
select tests.keep_token('uncle_invite', create_invite(tests.id('space'), '+254700000004', tests.id('uncle_p')));
select tests.keep_token('guest_invite', create_invite(tests.id('space'), '+254700000003'));
reset role;

select is((select phone_hash from invites where person_id = tests.id('cousin_p')),
  private.keyed_hash('254700000002'), 'Invites store a keyed hash of the phone number, not the number');
select is((select count(*) from information_schema.columns
           where table_schema = 'public' and table_name = 'invites' and column_name = 'phone'), 0::bigint,
  'Invites have no phone column');

-- The invite link works before sign-in ---------------------------------------------------------
set local role anon;
select is((select person_given_names from invite_preview(tests.token('cousin_invite'))), 'Jane',
  'The invite page shows who the invite is for');
select throws_ok($$ select accept_invite(tests.token('cousin_invite')) $$, '42501', null,
  'Signed-out visitors cannot accept');
reset role;

-- Wrong phone ---------------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e5","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select accept_invite(tests.token('cousin_invite')) $$, '42501',
  'This invite was sent to a different phone number', 'An invite only works for the phone it was sent to');
select is((select count(*) from space_members(tests.id('space'))), 0::bigint, 'Non-members cannot list members');
reset role;

-- Cousin accepts ------------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select accept_invite(tests.token('cousin_invite')) $$, '42501', null,
  'Joining needs consent first');
select give_consent('sensitive_family_data', 'v1');
select give_consent('cross_border_transfer', 'v1');
select is(accept_invite(tests.token('cousin_invite')), tests.id('space'), 'The cousin joins with consent');
select is((select person_id from my_spaces()), tests.id('cousin_p'), 'The cousin now owns their placeholder record');
select throws_ok($$ select accept_invite(tests.token('cousin_invite')) $$, '42704', null, 'An invite works once');
select throws_ok($$ select create_invite(tests.id('space'), '+254700000005') $$, '42501', null,
  'Members cannot invite guests');
reset role;

-- Uncle declines ------------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d4","role":"authenticated"}', true);
set local role authenticated;
select lives_ok($$ select decline_invite(tests.token('uncle_invite')) $$, 'The uncle declines');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select is((select given_names from tree_people(tests.id('space')) where id = tests.id('uncle_p')), 'Living relative',
  'A relative who declined shows with no name');
reset role;

-- Guest joins ---------------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b3","role":"authenticated"}', true);
set local role authenticated;
select is(accept_invite(tests.token('guest_invite')), tests.id('space'), 'The historian joins as a guest');
select is((select role::text from my_spaces()), 'guest', 'Their role is guest');
select is((select birth_date from tree_people(tests.id('space')) where id = tests.id('father')), '1950-01-01'::date,
  'A guest sees dead relatives'' records');
select is((select given_names from tree_people(tests.id('space')) where id = tests.id('cousin_p')), 'Jane',
  'A guest sees living members'' names');
reset role;

-- A second living placeholder the guest must not see by name.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('aunt_p', (select person_id from propose_person(
  tests.id('space'), tests.id('father'), 'child', 'biological', 'Ruth', 'Wafula')));
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b3","role":"authenticated"}', true);
set local role authenticated;
select is((select given_names from tree_people(tests.id('space')) where id = tests.id('aunt_p')), 'Living relative',
  'A guest does not see the name of a living relative who has not joined');
select tests.keep('gprop1', (select proposal_id from propose_person(
  tests.id('space'), tests.id('father'), 'parent', 'biological', 'Wekesa', 'Wafula', true, '1915-01-01', 'approximate')));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('gprop1')), 'pending',
  'Everything a guest adds waits for approval');
select throws_ok($$ select set_guest_approver(tests.id('space'), '00000000-0000-0000-0000-0000000000b3', true) $$,
  '42501', null, 'A guest cannot grant approval rights');
reset role;

-- Cousin cannot approve guest additions until the owner grants it ------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select is((select count(*) from pending_approvals(tests.id('space'))), 0::bigint,
  'A member without the right does not see guest proposals');
select throws_ok($$ select decide_proposal(tests.id('gprop1'), 'approve') $$, '42501', null,
  'A member without the right cannot approve guest additions');
select throws_ok($$ select set_guest_approver(tests.id('space'), '00000000-0000-0000-0000-0000000000c2', true) $$,
  '42501', null, 'Members cannot grant themselves the right');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select set_guest_approver(tests.id('space'), '00000000-0000-0000-0000-0000000000b3', true) $$,
  '22023', null, 'The right cannot go to a guest');
select lives_ok($$ select set_guest_approver(tests.id('space'), '00000000-0000-0000-0000-0000000000c2', true) $$,
  'The owner grants the cousin the right to approve guest additions');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select is((select can_approve_guests from my_spaces()), true, 'The cousin now holds the right');
select is((select count(*) from space_members(tests.id('space'))), 3::bigint, 'Members can list the space''s members');
select is((select display_name from space_members(tests.id('space')) where role = 'guest'), 'Guest',
  'Guests are listed without a person record');
select is(decide_proposal(tests.id('gprop1'), 'approve')::text, 'approved', 'The cousin approves the guest''s ancestor');
select is((select count(*) from tree_people(tests.id('space')) where given_names = 'Wekesa'), 1::bigint,
  'The approved ancestor is in the tree');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select lives_ok($$ select set_guest_approver(tests.id('space'), '00000000-0000-0000-0000-0000000000c2', false) $$,
  'The owner takes the right back');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b3","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('gprop2', (select proposal_id from propose_person(
  tests.id('space'), tests.id('father'), 'partner', 'customary', 'Nafula', 'Wafula', true)));
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select decide_proposal(tests.id('gprop2'), 'approve') $$, '42501', null,
  'After the right is revoked the cousin cannot approve');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select is(decide_proposal(tests.id('gprop2'), 'approve')::text, 'approved', 'The owner approves guest additions');
reset role;

-- Expiry --------------------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep_token('late_invite', create_invite(tests.id('space'), '+254700000005', tests.id('aunt_p')));
reset role;
update invites set expires_at = now() - interval '1 day' where status = 'pending';
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e5","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select accept_invite(tests.token('late_invite')) $$, '42704', 'This invite has expired',
  'Expired invites do not work');
reset role;

select * from finish();
rollback;
