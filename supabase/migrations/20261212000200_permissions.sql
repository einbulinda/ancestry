-- AncestryTree milestone 1: permission helpers.
--
-- These live in the private schema, which the Data API does not expose. Every rule here has a
-- test in supabase/tests. Change a rule only together with its test.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- Server-side secret for hashing phone numbers and invite tokens. A bare SHA-256 of a Kenyan phone
-- number can be reversed by trying all ~10^9 numbers, so a keyed hash is used instead.
create table private.settings (
  key    text primary key,
  value  text not null
);
insert into private.settings (key, value)
values ('hash_key', encode(extensions.gen_random_bytes(32), 'hex'));

create function private.keyed_hash(input text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(
    extensions.hmac(input, (select value from private.settings where key = 'hash_key'), 'sha256'),
    'hex');
$$;

-- Kenyan mobile numbers only, in E.164 form: +254 followed by 9 digits.
create function private.normalize_phone(phone text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  digits text := regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g');
begin
  if digits ~ '^0[17][0-9]{8}$' then
    digits := '254' || substr(digits, 2);
  end if;
  if digits !~ '^254[17][0-9]{8}$' then
    raise exception 'Phone number must be a Kenyan mobile number' using errcode = '22023';
  end if;
  return digits;  -- Supabase Auth stores phones without the leading +
end;
$$;

-- Who is asking --------------------------------------------------------------------------------

create function private.uid()
returns uuid
language sql
stable
set search_path = ''
as $$ select auth.uid() $$;

create function private.person_of(p_user uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$ select id from public.persons where user_id = p_user $$;

create function private.role_in(p_space uuid, p_user uuid)
returns public.member_role
language sql
stable
security definer
set search_path = ''
as $$
  select role from public.memberships
  where space_id = p_space and user_id = p_user and status = 'active'
$$;

create function private.is_space_admin(p_space uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.role_in(p_space, p_user) = 'owner'
      or (private.role_in(p_space, p_user) = 'member' and exists (
            select 1 from public.space_admins
            where space_id = p_space and user_id = p_user and scope = 'admin'))
$$;

-- Only the owner, or a member the owner granted guest_approval, approves guest additions.
create function private.can_approve_guest(p_space uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.role_in(p_space, p_user) = 'owner'
      or (private.role_in(p_space, p_user) = 'member' and exists (
            select 1 from public.space_admins
            where space_id = p_space and user_id = p_user and scope = 'guest_approval'))
$$;

create function private.has_consent(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select count(distinct kind) = 2 from public.consents
  where user_id = p_user and withdrawn_at is null
    and kind in ('sensitive_family_data', 'cross_border_transfer')
$$;

-- The graph ------------------------------------------------------------------------------------

-- v1 has one space, so a space holds every person connected to its anchor by confirmed edges.
-- Phase 2 narrows this to the founding couple's descendants plus their partners.
create function private.space_person_ids(p_space uuid)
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
      on r.status = 'confirmed'
     and (r.from_person_id = reach.id or r.to_person_id = reach.id)
  )
  select id from reach
$$;

create function private.in_space(p_space uuid, p_person uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select exists (select 1 from private.space_person_ids(p_space) s where s = p_person) $$;

-- Every confirmed descendant of a person, not including the person.
create function private.descendant_ids(p_person uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  with recursive d(id) as (
    select to_person_id from public.relationships
    where from_person_id = p_person and kind = 'parent_of' and status = 'confirmed'
    union
    select r.to_person_id from d
    join public.relationships r
      on r.from_person_id = d.id and r.kind = 'parent_of' and r.status = 'confirmed'
  )
  select id from d
$$;

-- Best witness ---------------------------------------------------------------------------------
-- The users who may confirm a claim about a person, in order of preference:
--   1. the person, if they are an active member;
--   2. else their guardian, if they are a minor with a guardian who is an active member;
--   3. else the person's stewards who are active members;
--   4. else the space admins (the owner, plus anyone granted admin scope).
create function private.witness_user_ids(p_space uuid, p_person uuid)
returns setof uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person public.persons;
  v_guardian_user uuid;
begin
  select * into v_person from public.persons where id = p_person;

  if v_person.user_id is not null
     and private.role_in(p_space, v_person.user_id) in ('owner', 'member') then
    return next v_person.user_id;
    return;
  end if;

  if v_person.guardian_person_id is not null then
    select user_id into v_guardian_user from public.persons where id = v_person.guardian_person_id;
    if v_guardian_user is not null
       and private.role_in(p_space, v_guardian_user) in ('owner', 'member') then
      return next v_guardian_user;
      return;
    end if;
  end if;

  return query
    select s.steward_user_id from public.stewardships s
    where s.person_id = p_person
      and private.role_in(p_space, s.steward_user_id) in ('owner', 'member');
  if found then
    return;
  end if;

  return query
    select m.user_id from public.memberships m
    where m.space_id = p_space and m.status = 'active'
      and private.is_space_admin(p_space, m.user_id);
end;
$$;

-- Audit ----------------------------------------------------------------------------------------

create function private.audit(p_space uuid, p_action text, p_target jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.audit_log (space_id, actor_id, action, target)
  values (p_space, private.uid(), p_action, coalesce(p_target, '{}'::jsonb))
$$;

create function private.require_user()
returns uuid
language plpgsql
stable
set search_path = ''
as $$
begin
  if private.uid() is null then
    raise exception 'Sign in required' using errcode = '28000';
  end if;
  return private.uid();
end;
$$;

revoke all on all functions in schema private from public, anon, authenticated;
