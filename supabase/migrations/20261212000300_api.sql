-- AncestryTree milestone 1: the client API.
--
-- Signed-in users call these functions through Supabase (supabase.rpc). They are the only way
-- to read or change family data. Each one checks who is asking before doing anything.

-- Consent --------------------------------------------------------------------------------------

create function public.give_consent(p_kind public.consent_kind, p_wording_version text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
begin
  if coalesce(trim(p_wording_version), '') = '' then
    raise exception 'Consent wording version is required' using errcode = '22023';
  end if;
  insert into public.consents (user_id, kind, wording_version)
  values (v_user, p_kind, p_wording_version);
  perform private.audit(null, 'consent.given', jsonb_build_object('kind', p_kind, 'version', p_wording_version));
end;
$$;

create function public.my_consents()
returns table (kind public.consent_kind, wording_version text, given_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select kind, wording_version, given_at from public.consents
  where user_id = private.uid() and withdrawn_at is null
$$;

-- Spaces ---------------------------------------------------------------------------------------

create function public.create_family_space(
  p_name text,
  p_given_names text,
  p_family_name text default null,
  p_birth_date date default null,
  p_birth_date_precision public.date_precision default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_person uuid := private.person_of(v_user);
  v_space uuid;
begin
  if not private.has_consent(v_user) then
    raise exception 'Consent to family data processing and transfer is required first' using errcode = '42501';
  end if;
  -- v1: one family space per owner.
  if exists (select 1 from public.memberships where user_id = v_user and role = 'owner') then
    raise exception 'You already own a family tree' using errcode = '23505';
  end if;

  if v_person is null then
    insert into public.persons (user_id, given_names, family_name, birth_date, birth_date_precision, created_by)
    values (v_user, p_given_names, p_family_name, p_birth_date,
            case when p_birth_date is null then null else coalesce(p_birth_date_precision, 'day') end,
            v_user)
    returning id into v_person;
  end if;

  insert into public.family_spaces (name, anchor_person_id, owner_user_id)
  values (p_name, v_person, v_user)
  returning id into v_space;

  insert into public.memberships (space_id, user_id, role, person_id)
  values (v_space, v_user, 'owner', v_person);

  perform private.audit(v_space, 'space.created', jsonb_build_object('person_id', v_person));
  return v_space;
end;
$$;

create function public.my_spaces()
returns table (space_id uuid, name text, role public.member_role, person_id uuid,
               can_approve_guests boolean, is_admin boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.name, m.role, m.person_id,
         private.can_approve_guest(s.id, m.user_id),
         private.is_space_admin(s.id, m.user_id)
  from public.memberships m
  join public.family_spaces s on s.id = m.space_id
  where m.user_id = private.uid() and m.status = 'active'
$$;

-- Reading the tree -----------------------------------------------------------------------------
-- What a viewer sees of each person:
--   * Not an active member or guest of the space: nothing.
--   * Dead persons: name and dates.
--   * Living persons: name only. Dates only to the person themselves or their guardian.
--     (Birth and other life events get per-event audiences in milestone 2.)
--   * Living relatives who have not joined (placeholders): name visible to members only.
--     Guests see "Living relative".
--   * A living relative who declined an invite: "Living relative" for everyone else.

create function public.tree_people(p_space uuid)
returns table (
  id uuid, given_names text, family_name text,
  is_living boolean, is_member boolean, is_me boolean, is_guardian boolean,
  birth_date date, birth_date_precision public.date_precision,
  death_date date, death_date_precision public.date_precision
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
    case when not pp.living then pp.death_date_precision end
  from people pp;
end;
$$;

create function public.tree_links(p_space uuid)
returns table (
  id uuid, from_person_id uuid, to_person_id uuid,
  kind public.relationship_kind, subtype public.relationship_subtype,
  start_date date, end_date date
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.uid();
  v_me uuid := private.person_of(v_user);
begin
  if private.role_in(p_space, v_user) is null then
    return;
  end if;

  return query
  with members as (select private.space_person_ids(p_space) as pid)
  select r.id, r.from_person_id, r.to_person_id, r.kind,
         case
           when not r.subtype_private then r.subtype
           when v_me is not null and v_me in (r.from_person_id, r.to_person_id) then r.subtype
           else null
         end,
         r.start_date, r.end_date
  from public.relationships r
  where r.status = 'confirmed'
    and r.from_person_id in (select pid from members)
    and r.to_person_id in (select pid from members);
end;
$$;

-- Proposals ------------------------------------------------------------------------------------

-- Validates and writes a proposal's change. Called only once its witnesses have approved.
create function private.apply_proposal(p_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prop public.proposals;
  v_payload jsonb;
  v_person uuid;
  v_from uuid;
  v_to uuid;
  v_kind public.relationship_kind;
  v_subtype public.relationship_subtype;
  v_child uuid;
  v_parent uuid;
  v_bio_parents int;
begin
  select * into v_prop from public.proposals where id = p_id for update;
  v_payload := v_prop.payload;

  if v_prop.kind = 'add_person' then
    insert into public.persons (
      given_names, family_name, birth_date, birth_date_precision,
      is_deceased, death_date, death_date_precision, guardian_person_id, created_by)
    values (
      v_payload #>> '{person,given_names}',
      v_payload #>> '{person,family_name}',
      (v_payload #>> '{person,birth_date}')::date,
      (v_payload #>> '{person,birth_date_precision}')::public.date_precision,
      coalesce((v_payload #>> '{person,is_deceased}')::boolean, false),
      (v_payload #>> '{person,death_date}')::date,
      (v_payload #>> '{person,death_date_precision}')::public.date_precision,
      (v_payload #>> '{person,guardian_person_id}')::uuid,
      v_prop.proposed_by)
    returning id into v_person;

    -- The link direction: "new person is <relation> of existing person".
    case v_payload #>> '{link,relation}'
      when 'parent' then v_from := v_person; v_to := (v_payload #>> '{link,person_id}')::uuid; v_kind := 'parent_of';
      when 'child'  then v_from := (v_payload #>> '{link,person_id}')::uuid; v_to := v_person; v_kind := 'parent_of';
      when 'partner' then v_from := (v_payload #>> '{link,person_id}')::uuid; v_to := v_person; v_kind := 'partner_of';
    end case;
    v_subtype := (v_payload #>> '{link,subtype}')::public.relationship_subtype;

  elsif v_prop.kind = 'add_relationship' then
    v_from := (v_payload ->> 'from_person_id')::uuid;
    v_to := (v_payload ->> 'to_person_id')::uuid;
    v_kind := (v_payload ->> 'kind')::public.relationship_kind;
    v_subtype := (v_payload ->> 'subtype')::public.relationship_subtype;

  elsif v_prop.kind = 'update_person' then
    v_person := (v_payload ->> 'person_id')::uuid;
    update public.persons p set
      given_names = coalesce(v_payload #>> '{changes,given_names}', p.given_names),
      family_name = case when v_payload -> 'changes' ? 'family_name'
                         then v_payload #>> '{changes,family_name}' else p.family_name end,
      birth_date = case when v_payload -> 'changes' ? 'birth_date'
                        then (v_payload #>> '{changes,birth_date}')::date else p.birth_date end,
      birth_date_precision = case when v_payload -> 'changes' ? 'birth_date_precision'
                        then (v_payload #>> '{changes,birth_date_precision}')::public.date_precision
                        else p.birth_date_precision end,
      is_deceased = coalesce((v_payload #>> '{changes,is_deceased}')::boolean, p.is_deceased),
      death_date = case when v_payload -> 'changes' ? 'death_date'
                        then (v_payload #>> '{changes,death_date}')::date else p.death_date end,
      death_date_precision = case when v_payload -> 'changes' ? 'death_date_precision'
                        then (v_payload #>> '{changes,death_date_precision}')::public.date_precision
                        else p.death_date_precision end,
      updated_at = now()
    where p.id = v_person;
  end if;

  if v_kind is not null then
    if v_kind = 'parent_of' then
      v_parent := v_from; v_child := v_to;
      -- Nobody can be their own ancestor.
      if v_parent = v_child or v_parent in (select private.descendant_ids(v_child)) then
        raise exception 'That link would make someone their own ancestor' using errcode = '23514';
      end if;
      if v_subtype = 'biological' then
        select count(*) into v_bio_parents from public.relationships
        where to_person_id = v_child and kind = 'parent_of' and subtype = 'biological'
          and status in ('claimed', 'confirmed', 'disputed');
        if v_bio_parents >= 2 then
          raise exception 'This person already has two biological parents' using errcode = '23514';
        end if;
      end if;
    end if;

    insert into public.relationships (
      from_person_id, to_person_id, kind, subtype, subtype_private,
      start_date, end_date, status, claimed_by, confirmed_by)
    values (
      v_from, v_to, v_kind, v_subtype,
      coalesce((v_payload #>> '{link,subtype_private}')::boolean,
               (v_payload ->> 'subtype_private')::boolean, false),
      coalesce((v_payload #>> '{link,start_date}')::date, (v_payload ->> 'start_date')::date),
      coalesce((v_payload #>> '{link,end_date}')::date, (v_payload ->> 'end_date')::date),
      'confirmed', v_prop.proposed_by, private.uid());
  end if;

  update public.proposals
  set status = 'approved', decided_at = now(), applied_person_id = v_person
  where id = p_id;

  perform private.audit(v_prop.space_id, 'proposal.applied',
    jsonb_build_object('proposal_id', p_id, 'kind', v_prop.kind, 'person_id', v_person));
  return v_person;
end;
$$;

-- Stores a proposal and applies it at once if the proposer is already the best witness for
-- every person it touches (what you add about yourself, your minor children, or as the admin
-- of records nobody else witnesses). Guest proposals always wait for the owner or a delegate.
create function private.submit_proposal(
  p_space uuid, p_kind public.proposal_kind, p_payload jsonb, p_witness_persons uuid[]
)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_role public.member_role := private.role_in(p_space, v_user);
  v_open uuid[] := '{}';
  v_p uuid;
  v_id uuid;
  v_person uuid;
begin
  if v_role is null then
    raise exception 'You are not a member of this family tree' using errcode = '42501';
  end if;

  if v_role <> 'guest' then
    foreach v_p in array p_witness_persons loop
      if not (v_user in (select private.witness_user_ids(p_space, v_p))) then
        v_open := v_open || v_p;
      end if;
    end loop;
  end if;

  insert into public.proposals (space_id, proposed_by, kind, payload, witness_person_ids, from_guest)
  values (p_space, v_user, p_kind, p_payload,
          case when v_role = 'guest' then '{}'::uuid[] else v_open end,
          v_role = 'guest')
  returning id into v_id;

  perform private.audit(p_space, 'proposal.created', jsonb_build_object('proposal_id', v_id, 'kind', p_kind));

  if v_role <> 'guest' and cardinality(v_open) = 0 then
    v_person := private.apply_proposal(v_id);
    return query select v_id, 'approved'::public.proposal_status, v_person;
  else
    return query select v_id, 'pending'::public.proposal_status, null::uuid;
  end if;
end;
$$;

-- Add a new person linked to someone already in the tree.
--   p_relation: the new person is the 'parent', 'child' or 'partner' of p_link_person.
-- Living relatives who have not joined may be added with a name, one link and nothing else,
-- except your own child under 18, whose record you manage as guardian.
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
  p_subtype_private boolean default false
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
        'guardian_person_id', v_guardian)),
      'link', jsonb_build_object(
        'person_id', p_link_person, 'relation', p_relation,
        'subtype', p_subtype, 'subtype_private', p_subtype_private)),
    array[p_link_person]);
end;
$$;

-- Link two people who are both already in the tree. Both sides' best witnesses must agree.
create function public.propose_relationship(
  p_space uuid,
  p_from_person uuid,
  p_to_person uuid,
  p_kind public.relationship_kind,
  p_subtype public.relationship_subtype,
  p_subtype_private boolean default false,
  p_start_date date default null,
  p_end_date date default null
)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_user();
  if not private.in_space(p_space, p_from_person) or not private.in_space(p_space, p_to_person) then
    raise exception 'Both people must be in this family tree' using errcode = '42501';
  end if;
  if exists (select 1 from public.relationships r
             where r.from_person_id = p_from_person and r.to_person_id = p_to_person and r.kind = p_kind
               and r.status in ('claimed', 'confirmed', 'disputed')) then
    raise exception 'That relationship already exists' using errcode = '23505';
  end if;

  return query select * from private.submit_proposal(
    p_space, 'add_relationship',
    jsonb_strip_nulls(jsonb_build_object(
      'from_person_id', p_from_person, 'to_person_id', p_to_person,
      'kind', p_kind, 'subtype', p_subtype, 'subtype_private', p_subtype_private,
      'start_date', p_start_date, 'end_date', p_end_date)),
    array[p_from_person, p_to_person]);
end;
$$;

-- Change a person's names or dates.
--   * Your own record: changes apply at once.
--   * A dead person's record: stewards approve, else the admins.
--   * A living person who has joined controls their own record; nobody else can change it.
--   * A living placeholder: name changes only, approved by its witness.
create function public.propose_person_update(p_space uuid, p_person uuid, p_changes jsonb)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_target public.persons;
  v_allowed text[] := array['given_names', 'family_name', 'birth_date', 'birth_date_precision',
                            'is_deceased', 'death_date', 'death_date_precision'];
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

  return query select * from private.submit_proposal(
    p_space, 'update_person',
    jsonb_build_object('person_id', p_person, 'changes', p_changes),
    array[p_person]);
end;
$$;

-- Proposals waiting for the caller's decision.
create function public.pending_approvals(p_space uuid)
returns table (proposal_id uuid, kind public.proposal_kind, payload jsonb, proposed_by uuid,
               from_guest boolean, created_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.kind, p.payload, p.proposed_by, p.from_guest, p.created_at
  from public.proposals p
  where p.space_id = p_space
    and p.status = 'pending'
    and p.proposed_by <> private.uid()
    and (
      (p.from_guest and private.can_approve_guest(p_space, private.uid()))
      or (not p.from_guest and exists (
            select 1 from unnest(p.witness_person_ids) w(pid)
            where private.uid() in (select private.witness_user_ids(p_space, w.pid))
              and not exists (select 1 from public.approvals a
                              where a.proposal_id = p.id and a.for_person_id = w.pid
                                and a.decision = 'approve'))))
  order by p.created_at
$$;

create function public.my_proposals(p_space uuid)
returns table (proposal_id uuid, kind public.proposal_kind, payload jsonb,
               status public.proposal_status, created_at timestamptz, decided_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select id, kind, payload, status, created_at, decided_at from public.proposals
  where space_id = p_space and proposed_by = private.uid()
  order by created_at desc
$$;

-- Approve or reject a proposal. One rejection by an eligible witness ends it.
-- It goes live when every witness group has an approval.
create function public.decide_proposal(p_proposal uuid, p_decision text, p_reason text default null)
returns public.proposal_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_prop public.proposals;
  v_for uuid;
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
    select w.pid into v_for
    from unnest(v_prop.witness_person_ids) w(pid)
    where v_user in (select private.witness_user_ids(v_prop.space_id, w.pid))
      and not exists (select 1 from public.approvals a
                      where a.proposal_id = p_proposal and a.for_person_id = w.pid
                        and a.decision = 'approve')
    limit 1;
    if v_for is null then
      raise exception 'You are not the witness for this proposal' using errcode = '42501';
    end if;
  end if;

  insert into public.approvals (proposal_id, approver_id, for_person_id, decision, reason)
  values (p_proposal, v_user, v_for, p_decision, p_reason);
  perform private.audit(v_prop.space_id, 'proposal.' || p_decision || 'd',
    jsonb_build_object('proposal_id', p_proposal, 'for_person_id', v_for));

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

create function public.withdraw_proposal(p_proposal uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_space uuid;
begin
  update public.proposals set status = 'withdrawn', decided_at = now()
  where id = p_proposal and proposed_by = v_user and status = 'pending'
  returning space_id into v_space;
  if v_space is null then
    raise exception 'No pending proposal of yours with that id' using errcode = '42704';
  end if;
  perform private.audit(v_space, 'proposal.withdrawn', jsonb_build_object('proposal_id', p_proposal));
end;
$$;

-- Invites --------------------------------------------------------------------------------------

-- Returns the invite token once. The server sends it by SMS and then forgets the phone number:
-- only keyed hashes of the token and the phone are stored.
--   * Members may invite a living relative who has not joined to claim their placeholder.
--   * Only admins invite guests.
create function public.create_invite(p_space uuid, p_phone text, p_person uuid default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_role public.member_role := private.role_in(p_space, v_user);
  v_target public.persons;
  v_token text := encode(extensions.gen_random_bytes(24), 'hex');
begin
  if v_role is null or v_role = 'guest' then
    raise exception 'Only members can invite' using errcode = '42501';
  end if;

  if p_person is null then
    if not private.is_space_admin(p_space, v_user) then
      raise exception 'Only the owner or an admin can invite guests' using errcode = '42501';
    end if;
  else
    select * into v_target from public.persons where id = p_person;
    if v_target.id is null or not private.in_space(p_space, p_person) then
      raise exception 'That person is not in this family tree' using errcode = '42501';
    end if;
    if v_target.user_id is not null then
      raise exception 'That person has already joined' using errcode = '23505';
    end if;
    if not public.person_is_living(v_target) then
      raise exception 'Only living relatives can be invited' using errcode = '22023';
    end if;
    if v_target.birth_date is not null and v_target.birth_date > current_date - interval '18 years' then
      raise exception 'Children under 18 cannot have accounts' using errcode = '42501';
    end if;
    update public.invites set status = 'revoked'
    where person_id = p_person and status = 'pending';
  end if;

  insert into public.invites (space_id, role, person_id, token_hash, phone_hash, invited_by)
  values (p_space, case when p_person is null then 'guest' else 'member' end::public.member_role,
          p_person, private.keyed_hash(v_token),
          private.keyed_hash(private.normalize_phone(p_phone)), v_user);

  perform private.audit(p_space, 'invite.created',
    jsonb_build_object('person_id', p_person, 'role', case when p_person is null then 'guest' else 'member' end));
  return v_token;
end;
$$;

-- What the invite link shows before sign-in finishes: which tree, and as what.
create function public.invite_preview(p_token text)
returns table (space_name text, role public.member_role, person_given_names text, expired boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select s.name, i.role, p.given_names, (i.status <> 'pending' or i.expires_at < now())
  from public.invites i
  join public.family_spaces s on s.id = i.space_id
  left join public.persons p on p.id = i.person_id
  where i.token_hash = private.keyed_hash(p_token)
$$;

create function private.invite_for_caller(p_token text)
returns public.invites
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_invite public.invites;
  v_phone text;
begin
  select * into v_invite from public.invites where token_hash = private.keyed_hash(p_token) for update;
  if v_invite.id is null or v_invite.status <> 'pending' then
    raise exception 'This invite is not valid' using errcode = '42704';
  end if;
  if v_invite.expires_at < now() then
    update public.invites set status = 'expired' where id = v_invite.id;
    raise exception 'This invite has expired' using errcode = '42704';
  end if;
  select phone into v_phone from auth.users where id = v_user;
  if v_phone is null or private.keyed_hash(private.normalize_phone(v_phone)) <> v_invite.phone_hash then
    raise exception 'This invite was sent to a different phone number' using errcode = '42501';
  end if;
  return v_invite;
end;
$$;

create function public.accept_invite(p_token text)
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

-- A relative who declines is shown as "Living relative" with no name from then on.
create function public.decline_invite(p_token text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invite public.invites := private.invite_for_caller(p_token);
begin
  update public.invites set status = 'revoked' where id = v_invite.id;
  if v_invite.person_id is not null then
    update public.persons set name_hidden = true, updated_at = now() where id = v_invite.person_id;
  end if;
  perform private.audit(v_invite.space_id, 'invite.declined', jsonb_build_object('invite_id', v_invite.id));
end;
$$;

-- Rights ---------------------------------------------------------------------------------------

-- Only the owner grants or revokes the right to approve guest additions, and only to members.
create function public.set_guest_approver(p_space uuid, p_user uuid, p_allowed boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
begin
  if private.role_in(p_space, v_user) is distinct from 'owner' then
    raise exception 'Only the owner can grant guest approval rights' using errcode = '42501';
  end if;
  if p_allowed then
    if private.role_in(p_space, p_user) is distinct from 'member' then
      raise exception 'Guest approval rights go to confirmed family members only' using errcode = '22023';
    end if;
    insert into public.space_admins (space_id, user_id, scope, granted_by)
    values (p_space, p_user, 'guest_approval', v_user)
    on conflict do nothing;
  else
    delete from public.space_admins where space_id = p_space and user_id = p_user and scope = 'guest_approval';
  end if;
  perform private.audit(p_space, case when p_allowed then 'guest_approver.granted' else 'guest_approver.revoked' end,
    jsonb_build_object('user_id', p_user));
end;
$$;

-- Admins make a member a steward of a dead ancestor or a relative without an account.
-- The steward must descend from that person.
create function public.grant_stewardship(p_space uuid, p_person uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := private.require_user();
  v_target public.persons;
  v_steward_person uuid := private.person_of(p_user);
begin
  if not private.is_space_admin(p_space, v_user) then
    raise exception 'Only the owner or an admin can name stewards' using errcode = '42501';
  end if;
  select * into v_target from public.persons where id = p_person;
  if v_target.id is null or not private.in_space(p_space, p_person) then
    raise exception 'That person is not in this family tree' using errcode = '42501';
  end if;
  if v_target.user_id is not null then
    raise exception 'Members manage their own record' using errcode = '22023';
  end if;
  if private.role_in(p_space, p_user) not in ('owner', 'member')
     or v_steward_person is null
     or v_steward_person not in (select private.descendant_ids(p_person)) then
    raise exception 'A steward must be a family member descended from this person' using errcode = '22023';
  end if;
  insert into public.stewardships (person_id, steward_user_id, granted_by)
  values (p_person, p_user, v_user)
  on conflict do nothing;
  perform private.audit(p_space, 'steward.granted', jsonb_build_object('person_id', p_person, 'user_id', p_user));
end;
$$;

-- Admins read the audit log of their space.
create function public.audit_entries(p_space uuid, p_limit int default 100)
returns table (at timestamptz, actor_id uuid, action text, target jsonb)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.is_space_admin(p_space, private.uid()) then
    raise exception 'Only the owner or an admin can read the audit log' using errcode = '42501';
  end if;
  return query
    select a.at, a.actor_id, a.action, a.target from public.audit_log a
    where a.space_id = p_space order by a.id desc limit least(greatest(p_limit, 1), 500);
end;
$$;

-- Grants ---------------------------------------------------------------------------------------

grant usage on schema public to authenticated;
grant execute on function
  public.give_consent(public.consent_kind, text),
  public.my_consents(),
  public.create_family_space(text, text, text, date, public.date_precision),
  public.my_spaces(),
  public.tree_people(uuid),
  public.tree_links(uuid),
  public.propose_person(uuid, uuid, text, public.relationship_subtype, text, text, boolean, date,
                       public.date_precision, date, public.date_precision, boolean),
  public.propose_relationship(uuid, uuid, uuid, public.relationship_kind, public.relationship_subtype,
                              boolean, date, date),
  public.propose_person_update(uuid, uuid, jsonb),
  public.pending_approvals(uuid),
  public.my_proposals(uuid),
  public.decide_proposal(uuid, text, text),
  public.withdraw_proposal(uuid),
  public.create_invite(uuid, text, uuid),
  public.accept_invite(text),
  public.decline_invite(text),
  public.set_guest_approver(uuid, uuid, boolean),
  public.grant_stewardship(uuid, uuid, uuid),
  public.audit_entries(uuid, int)
to authenticated;

-- The invite page is opened before sign-in, so its preview is the one call anon may make.
grant execute on function public.invite_preview(text) to anon, authenticated;
