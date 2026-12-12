-- AncestryTree milestone 1: core schema.
--
-- Design rules (see the v1 product spec):
--   * A person is a node in the tree; a user is an account. Most persons never have an account.
--   * Only parent_of and partner_of edges are stored. Everything else is derived.
--   * Persons and relationships belong to one shared graph and carry no space_id.
--     Spaces, memberships, proposals and audit rows carry space_id so phase 2 can add spaces.
--   * Clients never touch these tables directly. Reads go through masking views and writes go
--     through security definer functions (see the next migrations). RLS is enabled on every table
--     with no client policies, so a forgotten grant still exposes nothing.

create extension if not exists pgcrypto with schema extensions;

create type public.date_precision as enum ('day', 'month', 'year', 'approximate');
create type public.relationship_kind as enum ('parent_of', 'partner_of');
create type public.relationship_subtype as enum (
  'biological', 'adoptive', 'step', 'foster', 'unknown',   -- parent_of
  'married', 'civil', 'customary', 'partner'                -- partner_of
);
create type public.edge_status as enum ('claimed', 'confirmed', 'disputed', 'rejected');
create type public.member_role as enum ('owner', 'member', 'guest');
create type public.membership_status as enum ('active', 'suspended', 'left');
create type public.admin_scope as enum ('admin', 'guest_approval');
create type public.proposal_kind as enum ('add_person', 'add_relationship', 'update_person');
create type public.proposal_status as enum ('pending', 'approved', 'rejected', 'withdrawn');
create type public.invite_status as enum ('pending', 'accepted', 'revoked', 'expired');
create type public.consent_kind as enum ('sensitive_family_data', 'cross_border_transfer');

-- Persons -------------------------------------------------------------------------------------

create table public.persons (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid unique references auth.users (id) on delete set null,
  given_names           text not null check (length(trim(given_names)) between 1 and 200),
  family_name           text check (length(family_name) <= 200),
  birth_date            date,
  birth_date_precision  public.date_precision,
  is_deceased           boolean not null default false,
  death_date            date,
  death_date_precision  public.date_precision,
  -- A living relative who declined an invite shows as "Living relative" with no name.
  name_hidden           boolean not null default false,
  -- A minor's record is controlled by a confirmed parent until 18.
  guardian_person_id    uuid references public.persons (id) on delete set null,
  created_by            uuid references auth.users (id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  check (death_date is null or is_deceased),
  check (birth_date is null or death_date is null or death_date >= birth_date),
  check (guardian_person_id is null or guardian_person_id <> id)
);

comment on table public.persons is
  'Tree nodes. Living non-members are name-only placeholders: no dates, events or details.';

-- Living = not marked deceased, no death date, and born less than 100 years ago (or birth unknown).
-- Unknown birth dates count as living: the safe default for privacy.
create function public.person_is_living(p public.persons)
returns boolean
language sql
stable
set search_path = ''
as $$
  select not p.is_deceased
     and p.death_date is null
     and (p.birth_date is null or p.birth_date > (current_date - interval '100 years'));
$$;

-- Relationships -------------------------------------------------------------------------------

create table public.relationships (
  id                  uuid primary key default gen_random_uuid(),
  from_person_id      uuid not null references public.persons (id) on delete cascade,
  to_person_id        uuid not null references public.persons (id) on delete cascade,
  kind                public.relationship_kind not null,
  subtype             public.relationship_subtype not null,
  -- Parentage type can be the most sensitive fact in a family, so it can be hidden.
  subtype_private     boolean not null default false,
  start_date          date,
  end_date            date,
  status              public.edge_status not null default 'claimed',
  claimed_by          uuid references auth.users (id) on delete set null,
  confirmed_by        uuid references auth.users (id) on delete set null,
  created_at          timestamptz not null default now(),
  check (from_person_id <> to_person_id),
  check (
    (kind = 'parent_of'  and subtype in ('biological', 'adoptive', 'step', 'foster', 'unknown')) or
    (kind = 'partner_of' and subtype in ('married', 'civil', 'customary', 'partner'))
  ),
  check (end_date is null or start_date is null or end_date >= start_date)
);

create index relationships_from_idx on public.relationships (from_person_id) where status = 'confirmed';
create index relationships_to_idx   on public.relationships (to_person_id)   where status = 'confirmed';
-- One live edge of a kind between the same two persons.
create unique index relationships_unique_live
  on public.relationships (from_person_id, to_person_id, kind)
  where status in ('claimed', 'confirmed', 'disputed');

-- Family spaces -------------------------------------------------------------------------------

create table public.family_spaces (
  id                 uuid primary key default gen_random_uuid(),
  name               text not null check (length(trim(name)) between 1 and 200),
  anchor_person_id   uuid not null references public.persons (id),
  anchor_partner_id  uuid references public.persons (id),
  owner_user_id      uuid not null references auth.users (id),
  created_at         timestamptz not null default now()
);

create table public.memberships (
  space_id      uuid not null references public.family_spaces (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade,
  role          public.member_role not null,
  -- The person record this member claimed. Guests are not relatives and have none.
  person_id     uuid references public.persons (id) on delete restrict,
  status        public.membership_status not null default 'active',
  invited_by    uuid references auth.users (id) on delete set null,
  confirmed_at  timestamptz not null default now(),
  primary key (space_id, user_id),
  check ((role = 'guest' and person_id is null) or (role <> 'guest' and person_id is not null))
);

create unique index memberships_one_owner on public.memberships (space_id) where role = 'owner';

create table public.space_admins (
  space_id    uuid not null references public.family_spaces (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  scope       public.admin_scope not null,
  granted_by  uuid references auth.users (id) on delete set null,
  granted_at  timestamptz not null default now(),
  primary key (space_id, user_id, scope)
);

comment on column public.space_admins.scope is
  'guest_approval: may approve what guests add. Granted and revoked by the owner only.';

create table public.stewardships (
  person_id        uuid not null references public.persons (id) on delete cascade,
  steward_user_id  uuid not null references auth.users (id) on delete cascade,
  granted_by       uuid references auth.users (id) on delete set null,
  granted_at       timestamptz not null default now(),
  primary key (person_id, steward_user_id)
);

-- Consent (Kenya Data Protection Act 2019, sections 2, 30 and 49) -----------------------------

create table public.consents (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references auth.users (id) on delete cascade,
  kind             public.consent_kind not null,
  wording_version  text not null,
  given_at         timestamptz not null default now(),
  withdrawn_at     timestamptz
);

create index consents_user_idx on public.consents (user_id, kind) where withdrawn_at is null;

-- Invites -------------------------------------------------------------------------------------

create table public.invites (
  id               uuid primary key default gen_random_uuid(),
  space_id         uuid not null references public.family_spaces (id) on delete cascade,
  role             public.member_role not null check (role in ('member', 'guest')),
  -- The placeholder the invitee will claim. Guests claim nothing.
  person_id        uuid references public.persons (id) on delete cascade,
  -- Only hashes are stored. The phone number is used to send the SMS and then discarded.
  token_hash       text not null unique,
  phone_hash       text not null,
  invited_by       uuid not null references auth.users (id),
  status           public.invite_status not null default 'pending',
  expires_at       timestamptz not null default now() + interval '14 days',
  accepted_by      uuid references auth.users (id),
  accepted_at      timestamptz,
  created_at       timestamptz not null default now(),
  check ((role = 'guest') = (person_id is null))
);

-- Proposals -----------------------------------------------------------------------------------

create table public.proposals (
  id                  uuid primary key default gen_random_uuid(),
  space_id            uuid not null references public.family_spaces (id) on delete cascade,
  proposed_by         uuid not null references auth.users (id),
  kind                public.proposal_kind not null,
  payload             jsonb not null,
  -- Existing persons whose best witness must approve. Empty for guest proposals,
  -- which go to the owner and guest-approval holders instead.
  witness_person_ids  uuid[] not null default '{}',
  from_guest          boolean not null default false,
  status              public.proposal_status not null default 'pending',
  applied_person_id   uuid references public.persons (id) on delete set null,
  created_at          timestamptz not null default now(),
  decided_at          timestamptz
);

create index proposals_pending_idx on public.proposals (space_id) where status = 'pending';

create table public.approvals (
  proposal_id   uuid not null references public.proposals (id) on delete cascade,
  approver_id   uuid not null references auth.users (id),
  -- Which witness group this approval satisfies (null for guest proposals).
  for_person_id uuid references public.persons (id) on delete set null,
  decision      text not null check (decision in ('approve', 'reject')),
  reason        text check (length(reason) <= 2000),
  decided_at    timestamptz not null default now(),
  primary key (proposal_id, approver_id)
);

-- Audit log (append-only) ---------------------------------------------------------------------

create table public.audit_log (
  id         bigint generated always as identity primary key,
  space_id   uuid references public.family_spaces (id) on delete set null,
  actor_id   uuid references auth.users (id) on delete set null,
  action     text not null,
  target     jsonb not null default '{}',
  at         timestamptz not null default now()
);

create function public.audit_log_is_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'audit_log is append-only';
end;
$$;

create trigger audit_log_no_update before update or delete on public.audit_log
  for each row execute function public.audit_log_is_append_only();

-- Lock everything down ------------------------------------------------------------------------

alter table public.persons        enable row level security;
alter table public.relationships  enable row level security;
alter table public.family_spaces  enable row level security;
alter table public.memberships    enable row level security;
alter table public.space_admins   enable row level security;
alter table public.stewardships   enable row level security;
alter table public.consents       enable row level security;
alter table public.invites        enable row level security;
alter table public.proposals      enable row level security;
alter table public.approvals      enable row level security;
alter table public.audit_log      enable row level security;

revoke all on all tables    in schema public from anon, authenticated;
revoke all on all functions in schema public from anon, authenticated, public;
alter default privileges in schema public revoke all on tables    from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated, public;
