-- Siblings are derived from shared parents. Adding a sibling adds a child to the anchor's parents.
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
create function tests.parents(p text) returns uuid[] language sql stable security definer as $$
  select array_agg(from_person_id order by from_person_id) from public.relationships
  where to_person_id = tests.id(p) and kind = 'parent_of' and status = 'confirmed' $$;
grant execute on all functions in schema tests to authenticated;

insert into auth.users (id, phone, aud, role) values
  ('00000000-0000-0000-0000-0000000000a1', '254799000001', 'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-0000000000c2', '254799000002', 'authenticated', 'authenticated');
insert into consents (user_id, kind, wording_version)
select '00000000-0000-0000-0000-0000000000a1', k, 'v2'
from unnest(array['sensitive_family_data', 'cross_border_transfer']::consent_kind[]) k;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('space', create_family_space('Wafula family', 'Amani', 'Wafula'));
select tests.keep('owner', (select person_id from my_spaces()));
select tests.keep('peter', (select person_id from propose_person(
  tests.id('space'), tests.id('owner'), 'parent', 'biological', 'Peter', 'Wafula', true)));
select tests.keep('mary', (select person_id from propose_person(
  tests.id('space'), tests.id('owner'), 'parent', 'adoptive', 'Mary', 'Wafula', true)));
select tests.keep('neema', (select person_id from propose_person(
  tests.id('space'), tests.id('owner'), 'partner', 'married', 'Neema', 'Achieng')));

select tests.keep('jane', (select person_id from propose_sibling(tests.id('space'), tests.id('owner'), 'Jane', 'Wafula')));
select isnt(tests.id('jane'), null, 'The owner adds a full sibling at once');
select is(tests.parents('jane'), tests.parents('owner'), 'A full sibling gets all the anchor''s parents');
reset role;
select is((select subtype::text from relationships where from_person_id = tests.id('mary') and to_person_id = tests.id('jane')),
  'adoptive', 'Each parent link takes the type of the anchor''s link to that parent');
set local role authenticated;

select tests.keep('tom', (select person_id from propose_sibling(tests.id('space'), tests.id('owner'), 'Tom', 'Wafula',
  tests.id('peter'))));
select is(tests.parents('tom'), array[tests.id('peter')], 'A half sibling gets only the chosen parent');
select throws_ok($$ select * from propose_sibling(tests.id('space'), tests.id('owner'), 'X', null, tests.id('neema')) $$,
  '22023', null, 'A half sibling must share one of the anchor''s parents');
select throws_ok($$ select * from propose_sibling(tests.id('space'), tests.id('owner'), 'X', null, null, false, '1992-01-01') $$,
  '42501', null, 'A living sibling who has not joined is added with a name only');
select lives_ok($$ select * from propose_sibling(tests.id('space'), tests.id('owner'), 'Old', 'Wafula', null, true,
  '1940-01-01', '2000-01-01', 'male') $$, 'A sibling who has died can have dates and gender');

-- No parent on record: an "Unknown parent" joins the anchor and the new sibling.
select tests.keep('neema_sis', (select person_id from propose_sibling(tests.id('space'), tests.id('neema'), 'Akinyi', 'Achieng')));
select is((select given_names from tree_people(tests.id('space')) where id = (tests.parents('neema'))[1]),
  'Unknown parent', 'With no parent on record, an Unknown parent is created');
select is(tests.parents('neema_sis'), tests.parents('neema'), 'The anchor and the new sibling share it');
reset role;

-- A member adds a sibling to themselves: the parent's witness approves.
insert into consents (user_id, kind, wording_version)
select '00000000-0000-0000-0000-0000000000c2', k, 'v2'
from unnest(array['sensitive_family_data', 'cross_border_transfer']::consent_kind[]) k;
update persons set user_id = '00000000-0000-0000-0000-0000000000c2' where id = tests.id('jane');
insert into memberships (space_id, user_id, role, person_id)
values (tests.id('space'), '00000000-0000-0000-0000-0000000000c2', 'member', tests.id('jane'));

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
set local role authenticated;
select tests.keep('sib_prop', (select proposal_id from propose_sibling(tests.id('space'), tests.id('jane'), 'Baraka', 'Wafula')));
select is((select status::text from my_proposals(tests.id('space')) where proposal_id = tests.id('sib_prop')), 'pending',
  'A sibling claim waits for the parents'' witnesses');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
select is(decide_proposal(tests.id('sib_prop'), 'approve')::text, 'approved',
  'One approval from the witness of both parents is enough');
select is((select count(*) from tree_people(tests.id('space')) where given_names = 'Baraka'), 1::bigint,
  'The approved sibling is in the tree');
reset role;

select * from finish();
rollback;
