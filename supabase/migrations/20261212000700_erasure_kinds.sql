-- New enum values for member removal and record erasure, in their own migration because a new
-- enum value cannot be used in the transaction that adds it.
alter type public.proposal_kind add value if not exists 'erase_person';
-- 'removed': an admin took away this person's access. 'left': they left on their own.
alter type public.membership_status add value if not exists 'removed';
