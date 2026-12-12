-- A correction of a relationship entered by mistake. Kept in its own migration because a new enum
-- value cannot be used in the same transaction that adds it.
alter type public.proposal_kind add value if not exists 'correct_relationship';
