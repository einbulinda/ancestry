-- Correcting relationships entered by mistake.
--
-- A correction changes or removes one confirmed link. It is a proposal like any other: the best
-- witnesses for every person on the old and the new link must approve, unless the proposer already
-- is that witness. While a correction that changes who is linked to whom waits for approval, the
-- old link is paused: it is marked disputed, so it grants no stewardship or other rights. It still
-- keeps the people it connects in the tree, so a pending correction never hides a whole branch.
-- A correction that only fixes the type, dates or privacy of a link does not pause it.
-- Nothing is deleted: the old link stays in the table, marked as replaced, and every step is
-- written to the audit log.

alter table public.relationships
  add column superseded_at timestamptz,
  add column superseded_by_proposal uuid references public.proposals (id) on delete set null;

alter table public.proposals
  add column target_relationship_id uuid references public.relationships (id) on delete cascade,
  add column paused_link boolean not null default false;

-- One pending correction per link at a time.
create unique index proposals_one_pending_correction
  on public.proposals (target_relationship_id)
  where status = 'pending' and target_relationship_id is not null;

-- Paused links still hold the tree together; only confirmed links grant rights.
create or replace function private.space_person_ids(p_space uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  with recursive reach(id) as (
    select anchor_person_id from public.family_spaces where id = p_space
    union
    select case when r.from_person_id = reach.id then r.to_person_id else r.from_person_id end
    from reach
    join public.relationships r
      on r.status in ('confirmed', 'disputed')
     and (r.from_person_id = reach.id or r.to_person_id = reach.id)
  )
  select id from reach
$$;

-- When a correction is rejected or withdrawn, the paused link is restored.
create function private.restore_paused_link()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status = 'pending' and new.status in ('rejected', 'withdrawn')
     and new.target_relationship_id is not null and new.paused_link then
    update public.relationships set status = 'confirmed'
    where id = new.target_relationship_id and status = 'disputed';
    perform private.audit(new.space_id, 'relationship.restored',
      jsonb_build_object('relationship_id', new.target_relationship_id, 'proposal_id', new.id));
  end if;
  return new;
end;
$$;

create trigger proposals_restore_paused_link after update of status on public.proposals
  for each row execute function private.restore_paused_link();

-- Proposals can now point at the relationship they correct.
drop function private.submit_proposal(uuid, public.proposal_kind, jsonb, uuid[]);
create function private.submit_proposal(
  p_space uuid, p_kind public.proposal_kind, p_payload jsonb, p_witness_persons uuid[],
  p_target_relationship uuid default null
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

  insert into public.proposals (space_id, proposed_by, kind, payload, witness_person_ids, from_guest,
                                target_relationship_id)
  values (p_space, v_user, p_kind, p_payload,
          case when v_role = 'guest' then '{}'::uuid[] else v_open end,
          v_role = 'guest', p_target_relationship)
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


create or replace function private.apply_proposal(p_id uuid)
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

  elsif v_prop.kind = 'correct_relationship' then
    -- The mistaken link is kept for the record, marked as replaced, and stops counting at once.
    update public.relationships
    set status = 'rejected', superseded_at = now(), superseded_by_proposal = p_id
    where id = v_prop.target_relationship_id;
    if v_payload ->> 'action' = 'change' then
      v_from := (v_payload ->> 'from_person_id')::uuid;
      v_to := (v_payload ->> 'to_person_id')::uuid;
      v_kind := (v_payload ->> 'kind')::public.relationship_kind;
      v_subtype := (v_payload ->> 'subtype')::public.relationship_subtype;
    end if;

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


-- Propose a correction to a confirmed link.
--   p_action 'change': the link becomes p_from -> p_to of p_kind/p_subtype (any of these can stay
--     the same; leave a parameter null to keep the current value).
--   p_action 'remove': the link was entered by mistake and should not exist.
-- A reason is required, because it goes into the record that relatives will review.
create function public.propose_relationship_correction(
  p_space uuid,
  p_relationship uuid,
  p_action text,
  p_reason text,
  p_from_person uuid default null,
  p_to_person uuid default null,
  p_kind public.relationship_kind default null,
  p_subtype public.relationship_subtype default null,
  p_subtype_private boolean default null,
  p_start_date date default null,
  p_end_date date default null
)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_user uuid := private.require_user();
  v_old public.relationships;
  v_from uuid;
  v_to uuid;
  v_kind public.relationship_kind;
  v_subtype public.relationship_subtype;
  v_structural boolean;
  v_witnesses uuid[];
  v_result record;
begin
  if p_action not in ('change', 'remove') then
    raise exception 'Action must be change or remove' using errcode = '22023';
  end if;
  if coalesce(trim(p_reason), '') = '' then
    raise exception 'Say why the relationship is wrong' using errcode = '22023';
  end if;
  if private.role_in(p_space, v_user) is null then
    raise exception 'You are not a member of this family tree' using errcode = '42501';
  end if;

  select * into v_old from public.relationships where id = p_relationship;
  if v_old.id is null or v_old.status <> 'confirmed'
     or not private.in_space(p_space, v_old.from_person_id)
     or not private.in_space(p_space, v_old.to_person_id) then
    raise exception 'No confirmed relationship with that id in this tree' using errcode = '42704';
  end if;
  if exists (select 1 from public.proposals pr
             where pr.target_relationship_id = p_relationship and pr.status = 'pending') then
    raise exception 'A correction to this relationship is already waiting for approval' using errcode = '23505';
  end if;

  v_from := coalesce(p_from_person, v_old.from_person_id);
  v_to := coalesce(p_to_person, v_old.to_person_id);
  v_kind := coalesce(p_kind, v_old.kind);
  v_subtype := coalesce(p_subtype, case when p_kind is null or p_kind = v_old.kind then v_old.subtype end);

  if p_action = 'change' then
    if v_subtype is null then
      raise exception 'Choose the relationship type' using errcode = '22023';
    end if;
    if (v_kind = 'partner_of') <> (v_subtype in ('married', 'civil', 'customary', 'partner')) then
      raise exception 'That relationship type does not fit the relation' using errcode = '22023';
    end if;
    if not private.in_space(p_space, v_from) or not private.in_space(p_space, v_to) then
      raise exception 'Both people must be in this family tree' using errcode = '42501';
    end if;
    if v_from = v_to then
      raise exception 'A person cannot be related to themselves' using errcode = '22023';
    end if;
    if v_from = v_old.from_person_id and v_to = v_old.to_person_id and v_kind = v_old.kind
       and v_subtype = v_old.subtype
       and coalesce(p_subtype_private, v_old.subtype_private) = v_old.subtype_private
       and coalesce(p_start_date, v_old.start_date) is not distinct from v_old.start_date
       and coalesce(p_end_date, v_old.end_date) is not distinct from v_old.end_date then
      raise exception 'Nothing would change' using errcode = '22023';
    end if;
    -- Refuse a loop now rather than when the last witness approves. The link being corrected is
    -- left out, because it will no longer exist.
    if v_kind = 'parent_of' and exists (
         with recursive d(id) as (
           select r.to_person_id from public.relationships r
           where r.from_person_id = v_to and r.kind = 'parent_of' and r.status = 'confirmed'
             and r.id <> p_relationship
           union
           select r.to_person_id from d
           join public.relationships r
             on r.from_person_id = d.id and r.kind = 'parent_of' and r.status = 'confirmed'
            and r.id <> p_relationship
         )
         select 1 from d where d.id = v_from) then
      raise exception 'That link would make someone their own ancestor' using errcode = '23514';
    end if;
    if (v_from, v_to, v_kind) is distinct from (v_old.from_person_id, v_old.to_person_id, v_old.kind)
       and exists (select 1 from public.relationships r
                   where r.from_person_id = v_from and r.to_person_id = v_to and r.kind = v_kind
                     and r.status in ('claimed', 'confirmed', 'disputed')) then
      raise exception 'That relationship already exists' using errcode = '23505';
    end if;
  end if;

  v_structural := p_action = 'remove'
    or (v_from, v_to, v_kind) is distinct from (v_old.from_person_id, v_old.to_person_id, v_old.kind);

  select array_agg(distinct w) into v_witnesses
  from unnest(array[v_old.from_person_id, v_old.to_person_id, v_from, v_to]) w;

  select * into v_result from private.submit_proposal(
    p_space, 'correct_relationship',
    jsonb_strip_nulls(jsonb_build_object(
      'relationship_id', p_relationship,
      'action', p_action,
      'reason', trim(p_reason),
      'old', jsonb_build_object('from_person_id', v_old.from_person_id, 'to_person_id', v_old.to_person_id,
                                'kind', v_old.kind, 'subtype', v_old.subtype),
      'from_person_id', case when p_action = 'change' then v_from end,
      'to_person_id', case when p_action = 'change' then v_to end,
      'kind', case when p_action = 'change' then v_kind end,
      'subtype', case when p_action = 'change' then v_subtype end,
      'subtype_private', case when p_action = 'change'
                              then coalesce(p_subtype_private, v_old.subtype_private) end,
      'start_date', case when p_action = 'change' then coalesce(p_start_date, v_old.start_date) end,
      'end_date', case when p_action = 'change' then coalesce(p_end_date, v_old.end_date) end)),
    v_witnesses,
    p_relationship);

  if v_result.status = 'pending' and v_structural then
    update public.relationships set status = 'disputed' where id = p_relationship;
    update public.proposals set paused_link = true where id = v_result.proposal_id;
    perform private.audit(p_space, 'relationship.paused',
      jsonb_build_object('relationship_id', p_relationship, 'proposal_id', v_result.proposal_id));
  end if;

  return query select v_result.proposal_id, v_result.status, v_result.person_id;
end;
$$;

-- tree_links now also returns links paused by a pending correction, with their status, so the
-- tree can show them as "being corrected".
drop function public.tree_links(uuid);
create function public.tree_links(p_space uuid)
returns table (
  id uuid, from_person_id uuid, to_person_id uuid,
  kind public.relationship_kind, subtype public.relationship_subtype,
  start_date date, end_date date, status public.edge_status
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
         r.start_date, r.end_date, r.status
  from public.relationships r
  where r.status in ('confirmed', 'disputed')
    and r.from_person_id in (select pid from members)
    and r.to_person_id in (select pid from members);
end;
$$;

grant execute on function public.tree_links(uuid) to authenticated;
grant execute on function public.propose_relationship_correction(
  uuid, uuid, text, text, uuid, uuid, public.relationship_kind, public.relationship_subtype,
  boolean, date, date) to authenticated;

revoke all on all functions in schema private from public, anon, authenticated;
