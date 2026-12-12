-- New proposal kind for adding a sibling, in its own migration because a new enum value cannot
-- be used in the transaction that adds it.
alter type public.proposal_kind add value if not exists 'add_sibling';
