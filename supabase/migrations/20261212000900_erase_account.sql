-- Erasing your own record now also deletes your sign-in account.
--
-- Records that name the person as an author (proposals, approvals, invites they sent) keep the
-- record but lose the author, so the account can be deleted without breaking the family's history.


-- The audit log stays append-only, except that a deleted account's id is cleared from its
-- entries (the foreign key does this with "on delete set null").
create or replace function public.audit_log_is_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.actor_id is null and old.actor_id is not null
     and (new.id, new.space_id, new.action, new.target, new.at)
         is not distinct from (old.id, old.space_id, old.action, old.target, old.at) then
    return new;
  end if;
  raise exception 'audit_log is append-only';
end;
$$;

alter table public.proposals alter column proposed_by drop not null;
alter table public.proposals drop constraint proposals_proposed_by_fkey,
  add constraint proposals_proposed_by_fkey foreign key (proposed_by) references auth.users (id) on delete set null;

alter table public.approvals alter column approver_id drop not null;
alter table public.approvals drop constraint approvals_approver_id_fkey,
  add constraint approvals_approver_id_fkey foreign key (approver_id) references auth.users (id) on delete set null;
-- Deleted approvers leave null ids, which must not collide with each other.
drop index public.approvals_one_per_group;
create unique index approvals_one_per_group on public.approvals (proposal_id, approver_id, for_person_id);

alter table public.invites alter column invited_by drop not null;
alter table public.invites drop constraint invites_invited_by_fkey,
  add constraint invites_invited_by_fkey foreign key (invited_by) references auth.users (id) on delete set null;
alter table public.invites drop constraint invites_accepted_by_fkey,
  add constraint invites_accepted_by_fkey foreign key (accepted_by) references auth.users (id) on delete set null;

create or replace function public.erase_my_record()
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
  -- Invites sent to this phone number, accepted or not, are matched by its hash: delete them.
  delete from public.invites
  where phone_hash = (select private.keyed_hash(private.normalize_phone(u.phone))
                      from auth.users u where u.id = v_user and u.phone is not null);

  -- Finally the sign-in account itself, with its sessions and stored phone number. Consent
  -- records go with it. Proposals, approvals and invites this person made stay, with no author.
  delete from auth.users where id = v_user;
end;
$$;

revoke all on all functions in schema private from public, anon, authenticated;
