-- Siblings.
--
-- Sibling links are never stored: two people are siblings when they share a parent, so the tree
-- cannot contradict itself. Full siblings share all their parents; half siblings share one.
-- Adding a sibling adds a child to the anchor person's parents:
--   * full sibling: a child of every parent the anchor has on record;
--   * half sibling: a child of the one parent chosen.
-- If the anchor has no parent on record yet, an "Unknown parent" record is created as the parent
-- of both, to be renamed or corrected when the real parent is known.
-- The same approval rules apply: the best witnesses of the anchor and of each parent approve.

create function private.parent_ids(p_person uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select from_person_id from public.relationships
  where to_person_id = p_person and kind = 'parent_of' and status = 'confirmed'
$$;

create function public.propose_sibling(
  p_space uuid,
  p_anchor uuid,
  p_given_names text,
  p_family_name text default null,
  p_half_via_parent uuid default null,     -- null: full sibling; else the one shared parent
  p_is_deceased boolean default false,
  p_birth_date date default null,
  p_death_date date default null,
  p_gender public.person_gender default null
)
returns table (proposal_id uuid, status public.proposal_status, person_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_parents uuid[];
  v_living boolean;
begin
  perform private.require_user();
  if coalesce(trim(p_given_names), '') = '' then
    raise exception 'A given name is required' using errcode = '22023';
  end if;
  if not private.in_space(p_space, p_anchor) then
    raise exception 'That person is not in this family tree' using errcode = '42501';
  end if;
  if p_death_date is not null and not p_is_deceased then
    raise exception 'A death date needs the person marked as deceased' using errcode = '22023';
  end if;
  v_living := not p_is_deceased
              and (p_birth_date is null or p_birth_date > current_date - interval '100 years');
  if v_living and (p_birth_date is not null or p_gender is not null) then
    raise exception 'Living relatives who have not joined can only be added with a name and one link'
      using errcode = '42501';
  end if;

  v_parents := array(select private.parent_ids(p_anchor));
  if p_half_via_parent is not null then
    if not p_half_via_parent = any (v_parents) then
      raise exception 'A half sibling shares one of this person''s parents' using errcode = '22023';
    end if;
    v_parents := array[p_half_via_parent];
  end if;

  return query select * from private.submit_proposal(
    p_space, 'add_sibling',
    jsonb_build_object(
      'anchor_person_id', p_anchor,
      'parent_ids', to_jsonb(v_parents),
      'half', p_half_via_parent is not null,
      'person', jsonb_strip_nulls(jsonb_build_object(
        'given_names', trim(p_given_names),
        'family_name', nullif(trim(p_family_name), ''),
        'is_deceased', p_is_deceased,
        'birth_date', p_birth_date,
        'death_date', p_death_date,
        'gender', p_gender))),
    -- With no parent on record, the anchor witnesses the new "Unknown parent" link.
    case when cardinality(v_parents) = 0 then array[p_anchor] else v_parents end);
end;
$$;

-- apply_proposal handles add_sibling itself; everything else goes on as before.
alter function private.apply_proposal(uuid) rename to apply_proposal_v2;

create function private.apply_proposal(p_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prop public.proposals;
  v_p jsonb;
  v_person uuid;
  v_parent uuid;
  v_parents uuid[];
  v_anchor uuid;
begin
  select * into v_prop from public.proposals where id = p_id;
  if v_prop.kind <> 'add_sibling' then
    return private.apply_proposal_v2(p_id);
  end if;

  v_p := v_prop.payload;
  v_anchor := (v_p ->> 'anchor_person_id')::uuid;
  v_parents := array(select jsonb_array_elements_text(v_p -> 'parent_ids')::uuid);
  -- Parents must still be the anchor's parents when the last approval arrives.
  if exists (select 1 from unnest(v_parents) x where x not in (select private.parent_ids(v_anchor))) then
    raise exception 'The parents on record changed since this was proposed. Propose it again.'
      using errcode = '40001';
  end if;

  if cardinality(v_parents) = 0 then
    insert into public.persons (given_names, created_by)
    values ('Unknown parent', v_prop.proposed_by)
    returning id into v_parent;
    insert into public.relationships (from_person_id, to_person_id, kind, subtype, status, claimed_by, confirmed_by)
    values (v_parent, v_anchor, 'parent_of', 'unknown', 'confirmed', v_prop.proposed_by, private.uid());
    v_parents := array[v_parent];
  end if;

  insert into public.persons (given_names, family_name, is_deceased, birth_date, birth_date_precision,
                              death_date, death_date_precision, gender, created_by)
  values (v_p #>> '{person,given_names}', v_p #>> '{person,family_name}',
          coalesce((v_p #>> '{person,is_deceased}')::boolean, false),
          (v_p #>> '{person,birth_date}')::date,
          case when v_p -> 'person' ? 'birth_date' then 'day'::public.date_precision end,
          (v_p #>> '{person,death_date}')::date,
          case when v_p -> 'person' ? 'death_date' then 'day'::public.date_precision end,
          (v_p #>> '{person,gender}')::public.person_gender,
          v_prop.proposed_by)
  returning id into v_person;

  -- The new sibling's link to each parent takes the same type as the anchor's link to that parent.
  insert into public.relationships (from_person_id, to_person_id, kind, subtype, status, claimed_by, confirmed_by)
  select x, v_person, 'parent_of',
         coalesce((select r.subtype from public.relationships r
                   where r.from_person_id = x and r.to_person_id = v_anchor
                     and r.kind = 'parent_of' and r.status = 'confirmed'), 'unknown'),
         'confirmed', v_prop.proposed_by, private.uid()
  from unnest(v_parents) x;

  update public.proposals set status = 'approved', decided_at = now(), applied_person_id = v_person
  where id = p_id;
  perform private.audit(v_prop.space_id, 'proposal.applied',
    jsonb_build_object('proposal_id', p_id, 'kind', 'add_sibling', 'person_id', v_person));
  return v_person;
end;
$$;

revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function public.propose_sibling(uuid, uuid, text, text, uuid, boolean, date, date, public.person_gender)
  to authenticated;
