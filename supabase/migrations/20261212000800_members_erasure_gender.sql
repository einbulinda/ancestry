-- Members leaving or being removed, erasing records, reattaching detached records, and gender.
--
-- Removing a member takes away their access; their person record stays in the tree.
-- Erasing is different:
--   * Anyone can erase their own record at any time (Kenya Data Protection Act, right to erasure).
--     Their details are wiped and the node stays as "Unnamed relative", so other people's links
--     do not break.
--   * A placeholder or a relative who has died is erased only by proposal, approved by the best
--     witnesses of that person and of everyone directly linked to them. The record and its links
--     are deleted; the audit log keeps only ids.
-- A record left with no link into the tree (after a removal or an erasure) is listed as detached,
-- so a member can propose to reattach it.

-- Gender ---------------------------------------------------------------------------------------
-- Optional. Sensitive data under the Act, like the family details around it, and covered by the
-- sign-up consent. Living members set their own; it is never stored for living placeholders.
create type public.person_gender as enum ('female', 'male');
alter table public.persons add column gender public.person_gender;

-- Detached records -----------------------------------------------------------------------------
create table public.detached_records (
  space_id     uuid not null references public.family_spaces (id) on delete cascade,
  person_id    uuid not null references public.persons (id) on delete cascade,
  proposal_id  uuid references public.proposals (id) on delete set null,
  detached_at  timestamptz not null default now(),
  primary key (space_id, person_id)
);
alter table public.detached_records enable row level security;
revoke all on public.detached_records from anon, authenticated;

-- apply_proposal gains: gender, record erasure, and tracking of records that fall out of the tree.
alter function private.apply_proposal(uuid) rename to apply_proposal_core;

create function private.erase_person_record(p_space uuid, p_person uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Past proposals can hold the person's name in their payload: wipe those payloads.
  update public.proposals set payload = jsonb_build_object('erased', true)
  where applied_person_id = p_person or payload ->> 'person_id' = p_person::text;
  delete from public.persons where id = p_person;  -- links, stewards and invites go with it
  perform private.audit(p_space, 'person.erased', jsonb_build_object('person_id', p_person));
end;
$$;

create function private.apply_proposal(p_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prop public.proposals;
  v_before uuid[];
  v_person uuid;
begin
  select * into v_prop from public.proposals where id = p_id;
  v_before := array(select private.space_person_ids(v_prop.space_id));

  if v_prop.kind = 'erase_person' then
    perform private.erase_person_record(v_prop.space_id, (v_prop.payload ->> 'person_id')::uuid);
    update public.proposals set status = 'approved', decided_at = now() where id = p_id;
  else
    v_person := private.apply_proposal_core(p_id);
    if v_prop.kind = 'add_person' and v_prop.payload -> 'person' ? 'gender' then
      update public.persons set gender = (v_prop.payload #>> '{person,gender}')::public.person_gender
      where id = v_person;
    elsif v_prop.kind = 'update_person' and v_prop.payload -> 'changes' ? 'gender' then
      update public.persons set gender = (v_prop.payload #>> '{changes,gender}')::public.person_gender
      where id = (v_prop.payload ->> 'person_id')::uuid;
    end if;
  end if;

  -- Records that just lost their last link into the tree.
  insert into public.detached_records (space_id, person_id, proposal_id)
  select v_prop.space_id, b, p_id
  from unnest(v_before) b
  where b not in (select private.space_person_ids(v_prop.space_id))
    and exists (select 1 from public.persons where id = b)
  on conflict do nothing;
  -- Records that are back in the tree.
  delete from public.detached_records d
  where d.space_id = v_prop.space_id
    and d.person_id in (select private.space_person_ids(v_prop.space_id));

  return v_person;
end;
$$;

-- Adding a person can now carry a gender.
drop function public.propose_person(uuid, uuid, text, public.relationship_subtype, text, text, boolean, date,
  public.date_precision, date, public.date_precision, boolean);
create function public.propose_person(
  p_space uuid,
  p_link_person uuid,
  p_relation text,
  p_subtype public.relationship_subtype,
  p_given_names text,
  p_family_name text default null,
  p_is_deceased boolean default false,
  p_birth_date date default null,
  p_birth_date_precision public.date_precision default null,
  p_death_date date default null,
  p_death_date_precision public.date_precision default null,
  p_subtype_private boolean default false,
  p_gender public.person_gender default null
)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_me uuid := private.person_of(v_user);
  v_living boolean;
  v_own_minor boolean;
  v_guardian uuid;
begin
  if p_relation not in ('parent', 'child', 'partner') then
    raise exception 'Relation must be parent, child or partner' using errcode = '22023';
  end if;
  if (p_relation = 'partner') <> (p_subtype in ('married', 'civil', 'customary', 'partner')) then
    raise exception 'That relationship type does not fit the relation' using errcode = '22023';
  end if;
  if coalesce(trim(p_given_names), '') = '' then
    raise exception 'A given name is required' using errcode = '22023';
  end if;
  if not private.in_space(p_space, p_link_person) then
    raise exception 'That person is not in this family tree' using errcode = '42501';
  end if;
  if p_death_date is not null and not p_is_deceased then
    raise exception 'A death date needs the person marked as deceased' using errcode = '22023';
  end if;

  v_living := not p_is_deceased
              and (p_birth_date is null or p_birth_date > current_date - interval '100 years');
  v_own_minor := p_relation = 'child' and v_me is not null and p_link_person = v_me
                 and p_birth_date is not null and p_birth_date > current_date - interval '18 years';

  if v_living and not v_own_minor and p_birth_date is not null then
    raise exception 'Living relatives who have not joined can only be added with a name and one link'
      using errcode = '42501';
  end if;
  if v_own_minor then
    v_guardian := v_me;
  end if;
  -- Gender is sensitive: set by the person themselves once they join. Contributors may give it
  -- only for relatives who have died, and for their own children under 18.
  if p_gender is not null and v_living and not v_own_minor then
    raise exception 'Gender can only be given for relatives who have died, or your own children under 18'
      using errcode = '42501';
  end if;

  return query select * from private.submit_proposal(
    p_space, 'add_person',
    jsonb_build_object(
      'person', jsonb_strip_nulls(jsonb_build_object(
        'given_names', trim(p_given_names),
        'family_name', nullif(trim(p_family_name), ''),
        'is_deceased', p_is_deceased,
        'birth_date', p_birth_date,
        'birth_date_precision', case when p_birth_date is not null
                                     then coalesce(p_birth_date_precision, 'day') end,
        'death_date', p_death_date,
        'death_date_precision', case when p_death_date is not null
                                     then coalesce(p_death_date_precision, 'day') end,
        'guardian_person_id', v_guardian,
        'gender', p_gender)),
      'link', jsonb_build_object(
        'person_id', p_link_person, 'relation', p_relation,
        'subtype', p_subtype, 'subtype_private', p_subtype_private)),
    array[p_link_person]);
end;
$$;


create or replace function public.propose_person_update(p_space uuid, p_person uuid, p_changes jsonb)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_target public.persons;
  v_allowed text[] := array['given_names', 'family_name', 'birth_date', 'birth_date_precision',
                            'is_deceased', 'death_date', 'death_date_precision', 'gender'];
  v_key text;
  v_is_self boolean;
  v_is_guardian boolean;
begin
  select * into v_target from public.persons where id = p_person;
  if v_target.id is null or not private.in_space(p_space, p_person) then
    raise exception 'That person is not in this family tree' using errcode = '42501';
  end if;
  if jsonb_typeof(p_changes) <> 'object' or p_changes = '{}'::jsonb then
    raise exception 'No changes given' using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(p_changes) loop
    if not v_key = any (v_allowed) then
      raise exception 'Field % cannot be changed', v_key using errcode = '22023';
    end if;
  end loop;

  v_is_self := v_target.user_id = v_user;
  v_is_guardian := v_target.guardian_person_id is not null
                   and v_target.guardian_person_id = private.person_of(v_user);

  if public.person_is_living(v_target) and not v_is_self and not v_is_guardian then
    if v_target.user_id is not null then
      raise exception 'Living members control their own record' using errcode = '42501';
    end if;
    if exists (select 1 from jsonb_object_keys(p_changes) k
               where k not in ('given_names', 'family_name')) then
      raise exception 'Only the name of a living relative who has not joined can be changed'
        using errcode = '42501';
    end if;
  end if;

  if p_changes ? 'gender' and coalesce(p_changes ->> 'gender', 'female') not in ('female', 'male') then
    raise exception 'Gender must be female, male or empty' using errcode = '22023';
  end if;

  return query select * from private.submit_proposal(
    p_space, 'update_person',
    jsonb_build_object('person_id', p_person, 'changes', p_changes),
    array[p_person]);
end;
$$;


drop function public.tree_people(uuid);
create function public.tree_people(p_space uuid)
returns table (
  id uuid, given_names text, family_name text,
  is_living boolean, is_member boolean, is_me boolean, is_guardian boolean,
  birth_date date, birth_date_precision public.date_precision,
  death_date date, death_date_precision public.date_precision,
  gender public.person_gender
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.uid();
  v_role public.member_role := private.role_in(p_space, v_user);
  v_me uuid := private.person_of(v_user);
begin
  if v_role is null then
    return;
  end if;

  return query
  with people as (
    select p.*,
           public.person_is_living(p) as living,
           (p.user_id is not null) as claimed,
           (p.user_id = v_user) as me,
           (v_me is not null and p.guardian_person_id = v_me) as guardian
    from public.persons p
    where p.id in (select private.space_person_ids(p_space))
  )
  select
    pp.id,
    case
      when pp.me then pp.given_names
      when pp.name_hidden then 'Living relative'
      when pp.living and not pp.claimed and v_role = 'guest' then 'Living relative'
      else pp.given_names
    end,
    case
      when pp.me then pp.family_name
      when pp.name_hidden then null
      when pp.living and not pp.claimed and v_role = 'guest' then null
      else pp.family_name
    end,
    pp.living,
    pp.claimed,
    coalesce(pp.me, false),
    pp.guardian,
    case when not pp.living or pp.me or pp.guardian then pp.birth_date end,
    case when not pp.living or pp.me or pp.guardian then pp.birth_date_precision end,
    case when not pp.living then pp.death_date end,
    case when not pp.living then pp.death_date_precision end,
    -- Gender of living people: to themselves, their guardian, and family members (not guests).
    case when not pp.living or pp.me or pp.guardian or (pp.claimed and v_role <> 'guest')
         then pp.gender end
  from people pp;
end;
$$;


create or replace function public.accept_invite(p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_invite public.invites := private.invite_for_caller(p_token);
  v_existing uuid := private.person_of(v_user);
begin
  if not private.has_consent(v_user) then
    raise exception 'Consent to family data processing and transfer is required first' using errcode = '42501';
  end if;
  if private.role_in(v_invite.space_id, v_user) is not null then
    raise exception 'You are already in this family tree' using errcode = '23505';
  end if;
  if exists (select 1 from public.memberships
             where space_id = v_invite.space_id and user_id = v_user and status = 'removed') then
    raise exception 'Your access to this tree was removed. Ask the owner to restore it.' using errcode = '42501';
  end if;
  -- Someone who left earlier comes back through a fresh invite.
  delete from public.memberships
  where space_id = v_invite.space_id and user_id = v_user and status = 'left';

  if v_invite.role = 'member' then
    if v_existing is not null then
      raise exception 'Your account already has a person record' using errcode = '23505';
    end if;
    update public.persons set user_id = v_user, name_hidden = false, updated_at = now()
    where id = v_invite.person_id and user_id is null;
    if not found then
      raise exception 'That person has already been claimed' using errcode = '23505';
    end if;
  end if;

  insert into public.memberships (space_id, user_id, role, person_id, invited_by)
  values (v_invite.space_id, v_user, v_invite.role, v_invite.person_id, v_invite.invited_by);

  update public.invites set status = 'accepted', accepted_by = v_user, accepted_at = now()
  where id = v_invite.id;

  perform private.audit(v_invite.space_id, 'invite.accepted',
    jsonb_build_object('invite_id', v_invite.id, 'person_id', v_invite.person_id, 'role', v_invite.role));
  return v_invite.space_id;
end;
$$;



-- An approver who is the best witness for several people on one proposal (for example the owner,
-- for two dead relatives) now satisfies all of them with one decision. Approvals are stored one
-- row per person witnessed.
alter table public.approvals drop constraint approvals_pkey;
alter table public.approvals add column id bigint generated always as identity primary key;
create unique index approvals_one_per_group
  on public.approvals (proposal_id, approver_id, for_person_id) nulls not distinct;

create or replace function public.decide_proposal(p_proposal uuid, p_decision text, p_reason text default null)
returns public.proposal_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_prop public.proposals;
  v_for uuid;
  v_groups uuid[];
  v_remaining int;
begin
  if p_decision not in ('approve', 'reject') then
    raise exception 'Decision must be approve or reject' using errcode = '22023';
  end if;
  select * into v_prop from public.proposals where id = p_proposal for update;
  if v_prop.id is null or v_prop.status <> 'pending' then
    raise exception 'No pending proposal with that id' using errcode = '42704';
  end if;
  if v_prop.proposed_by = v_user then
    raise exception 'You cannot approve your own proposal' using errcode = '42501';
  end if;

  if v_prop.from_guest then
    if not private.can_approve_guest(v_prop.space_id, v_user) then
      raise exception 'Only the owner, or members they trust, approve guest additions' using errcode = '42501';
    end if;
  else
    -- One decision covers every person on the proposal the caller is the witness for.
    select array_agg(w.pid) into v_groups
    from unnest(v_prop.witness_person_ids) w(pid)
    where v_user in (select private.witness_user_ids(v_prop.space_id, w.pid))
      and not exists (select 1 from public.approvals a
                      where a.proposal_id = p_proposal and a.for_person_id = w.pid
                        and a.decision = 'approve');
    if v_groups is null then
      raise exception 'You are not the witness for this proposal' using errcode = '42501';
    end if;
  end if;

  if v_prop.from_guest then
    insert into public.approvals (proposal_id, approver_id, for_person_id, decision, reason)
    values (p_proposal, v_user, null, p_decision, p_reason);
  else
    foreach v_for in array v_groups loop
      insert into public.approvals (proposal_id, approver_id, for_person_id, decision, reason)
      values (p_proposal, v_user, v_for, p_decision, p_reason);
    end loop;
  end if;
  perform private.audit(v_prop.space_id, 'proposal.' || p_decision || 'd',
    jsonb_build_object('proposal_id', p_proposal, 'for_person_ids', to_jsonb(v_groups)));

  if p_decision = 'reject' then
    update public.proposals set status = 'rejected', decided_at = now() where id = p_proposal;
    return 'rejected';
  end if;

  if v_prop.from_guest then
    v_remaining := 0;
  else
    select count(*) into v_remaining
    from unnest(v_prop.witness_person_ids) w(pid)
    where not exists (select 1 from public.approvals a
                      where a.proposal_id = p_proposal and a.for_person_id = w.pid
                        and a.decision = 'approve');
  end if;

  if v_remaining = 0 then
    perform private.apply_proposal(p_proposal);
    return 'approved';
  end if;
  return 'pending';
end;
$$;


-- Access ---------------------------------------------------------------------------------------

create function private.end_access(p_space uuid, p_user uuid, p_status public.membership_status)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.memberships set status = p_status where space_id = p_space and user_id = p_user;
  delete from public.space_admins where space_id = p_space and user_id = p_user;
  -- Their open proposals close; any link they paused is restored by the proposals trigger.
  update public.proposals set status = 'withdrawn', decided_at = now()
  where space_id = p_space and proposed_by = p_user and status = 'pending';
end;
$$;

-- The owner removes anyone; an admin removes members and guests who are not admins.
create function public.remove_member(p_space uuid, p_user uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_target public.member_role := private.role_in(p_space, p_user);
begin
  if coalesce(trim(p_reason), '') = '' then
    raise exception 'Give a reason for removing them' using errcode = '22023';
  end if;
  if not private.is_space_admin(p_space, v_user) then
    raise exception 'Only the owner or an admin can remove members' using errcode = '42501';
  end if;
  if v_target is null then
    raise exception 'That person is not an active member' using errcode = '42704';
  end if;
  if v_target = 'owner' or p_user = v_user then
    raise exception 'The owner cannot be removed, and you cannot remove yourself' using errcode = '42501';
  end if;
  if private.role_in(p_space, v_user) <> 'owner' and private.is_space_admin(p_space, p_user) then
    raise exception 'Only the owner can remove an admin' using errcode = '42501';
  end if;
  perform private.end_access(p_space, p_user, 'removed');
  perform private.audit(p_space, 'member.removed', jsonb_build_object('user_id', p_user, 'reason', trim(p_reason)));
end;
$$;

create function public.restore_member(p_space uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
begin
  if private.role_in(p_space, v_user) is distinct from 'owner' then
    raise exception 'Only the owner can restore access' using errcode = '42501';
  end if;
  update public.memberships set status = 'active'
  where space_id = p_space and user_id = p_user and status = 'removed';
  if not found then
    raise exception 'No removed member with that id' using errcode = '42704';
  end if;
  perform private.audit(p_space, 'member.restored', jsonb_build_object('user_id', p_user));
end;
$$;

create function public.removed_members(p_space uuid)
returns table (user_id uuid, display_name text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.is_space_admin(p_space, private.uid()) then
    return;
  end if;
  return query
    select m.user_id, coalesce(nullif(trim(concat_ws(' ', p.given_names, p.family_name)), ''), 'Guest')
    from public.memberships m left join public.persons p on p.id = m.person_id
    where m.space_id = p_space and m.status = 'removed';
end;
$$;

create function public.leave_space(p_space uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
begin
  if private.role_in(p_space, v_user) is null then
    raise exception 'You are not a member of this family tree' using errcode = '42501';
  end if;
  if private.role_in(p_space, v_user) = 'owner' then
    raise exception 'Hand the tree over to another member before you leave' using errcode = '42501';
  end if;
  perform private.end_access(p_space, v_user, 'left');
  perform private.audit(p_space, 'member.left', '{}'::jsonb);
end;
$$;

-- The owner hands the tree to a confirmed family member and becomes a member.
create function public.transfer_ownership(p_space uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
begin
  if private.role_in(p_space, v_user) is distinct from 'owner' then
    raise exception 'Only the owner can hand over the tree' using errcode = '42501';
  end if;
  if private.role_in(p_space, p_user) is distinct from 'member' then
    raise exception 'The new owner must be a confirmed family member' using errcode = '22023';
  end if;
  update public.memberships set role = 'member' where space_id = p_space and user_id = v_user;
  update public.memberships set role = 'owner' where space_id = p_space and user_id = p_user;
  delete from public.space_admins where space_id = p_space and user_id = p_user and scope = 'guest_approval';
  update public.family_spaces set owner_user_id = p_user where id = p_space;
  perform private.audit(p_space, 'owner.transferred', jsonb_build_object('from', v_user, 'to', p_user));
end;
$$;

-- Erasure --------------------------------------------------------------------------------------

-- Erase your own record everywhere. Owners hand their trees over first.
create function public.erase_my_record()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_person uuid := private.person_of(v_user);
  v_space uuid;
begin
  if exists (select 1 from public.memberships where user_id = v_user and role = 'owner' and status = 'active') then
    raise exception 'You own a family tree. Hand it over to another member first.' using errcode = '42501';
  end if;

  for v_space in select space_id from public.memberships where user_id = v_user loop
    perform private.end_access(v_space, v_user, 'left');
    perform private.audit(v_space, 'person.self_erased', jsonb_build_object('person_id', v_person));
  end loop;
  delete from public.memberships where user_id = v_user;
  delete from public.stewardships where steward_user_id = v_user;

  if v_person is not null then
    update public.proposals set payload = jsonb_build_object('erased', true)
    where applied_person_id = v_person or payload ->> 'person_id' = v_person::text;
    update public.persons set
      user_id = null, given_names = 'Unnamed relative', family_name = null,
      birth_date = null, birth_date_precision = null, death_date = null, death_date_precision = null,
      gender = null, name_hidden = true, updated_at = now()
    where id = v_person;
  end if;
  -- Consent records are kept: they show the lawful basis for what was processed before.
end;
$$;

-- Propose erasing a placeholder or a relative who has died.
create function public.propose_erase_person(p_space uuid, p_person uuid, p_reason text)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_target public.persons;
  v_witnesses uuid[];
begin
  perform private.require_user();
  if coalesce(trim(p_reason), '') = '' then
    raise exception 'Say why this record should be erased' using errcode = '22023';
  end if;
  select * into v_target from public.persons where id = p_person;
  if v_target.id is null
     or not (private.in_space(p_space, p_person)
             or exists (select 1 from public.detached_records d where d.space_id = p_space and d.person_id = p_person)) then
    raise exception 'That person is not in this family tree' using errcode = '42501';
  end if;
  if v_target.user_id is not null then
    raise exception 'Members erase their own record' using errcode = '42501';
  end if;
  if exists (select 1 from public.family_spaces where id = p_space and p_person in (anchor_person_id, anchor_partner_id)) then
    raise exception 'The person the tree starts from cannot be erased' using errcode = '42501';
  end if;
  if exists (select 1 from public.proposals pr where pr.kind = 'erase_person' and pr.status = 'pending'
             and pr.payload ->> 'person_id' = p_person::text) then
    raise exception 'Erasing this record is already waiting for approval' using errcode = '23505';
  end if;

  select array_agg(distinct w) into v_witnesses from (
    select p_person as w
    union select r.to_person_id from public.relationships r
          where r.from_person_id = p_person and r.status in ('confirmed', 'disputed')
    union select r.from_person_id from public.relationships r
          where r.to_person_id = p_person and r.status in ('confirmed', 'disputed')
  ) x;

  return query select * from private.submit_proposal(
    p_space, 'erase_person',
    jsonb_build_object('person_id', p_person, 'reason', trim(p_reason)),
    v_witnesses);
end;
$$;

-- Detached records and reattaching --------------------------------------------------------------

create function public.detached_people(p_space uuid)
returns table (id uuid, given_names text, family_name text, is_living boolean, detached_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.role_in(p_space, private.uid()) not in ('owner', 'member') then
    return;
  end if;
  return query
    select p.id,
           case when p.name_hidden then 'Living relative' else p.given_names end,
           case when p.name_hidden then null else p.family_name end,
           public.person_is_living(p), d.detached_at
    from public.detached_records d
    join public.persons p on p.id = d.person_id
    where d.space_id = p_space
      and d.person_id not in (select private.space_person_ids(p_space))
    order by d.detached_at desc;
end;
$$;

-- Reattach a detached record: "p_person is the <relation> of p_link_person". Approved like any
-- new link, by the best witnesses of both people.
create function public.propose_reattach(
  p_space uuid, p_person uuid, p_link_person uuid, p_relation text, p_subtype public.relationship_subtype
)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_from uuid;
  v_to uuid;
  v_kind public.relationship_kind;
begin
  perform private.require_user();
  if private.role_in(p_space, private.uid()) not in ('owner', 'member') then
    raise exception 'Only family members can reattach records' using errcode = '42501';
  end if;
  if not exists (select 1 from public.detached_records d where d.space_id = p_space and d.person_id = p_person)
     or private.in_space(p_space, p_person) then
    raise exception 'That record is not detached from this tree' using errcode = '42704';
  end if;
  if not private.in_space(p_space, p_link_person) then
    raise exception 'Reattach to someone who is in the tree' using errcode = '42501';
  end if;
  case p_relation
    when 'parent' then v_from := p_person; v_to := p_link_person; v_kind := 'parent_of';
    when 'child' then v_from := p_link_person; v_to := p_person; v_kind := 'parent_of';
    when 'partner' then v_from := p_link_person; v_to := p_person; v_kind := 'partner_of';
    else raise exception 'Relation must be parent, child or partner' using errcode = '22023';
  end case;
  if (v_kind = 'partner_of') <> (p_subtype in ('married', 'civil', 'customary', 'partner')) then
    raise exception 'That relationship type does not fit the relation' using errcode = '22023';
  end if;

  return query select * from private.submit_proposal(
    p_space, 'add_relationship',
    jsonb_build_object('from_person_id', v_from, 'to_person_id', v_to, 'kind', v_kind,
                       'subtype', p_subtype, 'reattach', true),
    array[p_person, p_link_person]);
end;
$$;

-- Grants ---------------------------------------------------------------------------------------
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function
  public.propose_person(uuid, uuid, text, public.relationship_subtype, text, text, boolean, date,
                       public.date_precision, date, public.date_precision, boolean, public.person_gender),
  public.tree_people(uuid),
  public.remove_member(uuid, uuid, text),
  public.restore_member(uuid, uuid),
  public.removed_members(uuid),
  public.leave_space(uuid),
  public.transfer_ownership(uuid, uuid),
  public.erase_my_record(),
  public.propose_erase_person(uuid, uuid, text),
  public.detached_people(uuid),
  public.propose_reattach(uuid, uuid, uuid, text, public.relationship_subtype)
to authenticated;
