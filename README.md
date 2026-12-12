# AncestryTree

A family tree for one family at a time: an owner builds their lineage and invites relatives, and
guests such as family historians, to add people and links. Every claim about someone else is
approved by the best witness before it goes live. Built for Kenya: phone sign-in, a light mobile
PWA, and the Data Protection Act 2019 rules for sensitive family data.

## Where the rules live

Permissions are enforced in Postgres, not in the web app.

| Path | What it holds |
| --- | --- |
| `supabase/migrations/…_core_schema.sql` | Tables. Row-level security on, no client access to tables at all. |
| `supabase/migrations/…_permissions.sql` | Private helpers: membership, best witness, the space graph. |
| `supabase/migrations/…_api.sql` | The only functions clients can call, with the masking rules for what each viewer sees. |
| `supabase/tests/*.test.sql` | One pgTAP test per permission rule. |

Change a rule only together with its test.

## Run it locally

Needs Node 22 and Docker.

```sh
npm install
npm run db:start   # local Supabase: database, auth, API
npm run db:test    # permission tests
npm run dev        # web app on http://localhost:3000
```

Local phone sign-in uses fixed codes (see `test_otp` in `supabase/config.jsonc`): numbers
`+254700000001` to `+254700000003`, code `123456`. No SMS is sent.

## Before real family data goes in

- A Kenyan data protection lawyer reviews consent wording and cross-border transfer.
- Hosting is chosen (Supabase abroad with transfer consent, or Kenya hosting).
- Africa's Talking sender account for the SMS hook.
