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
| `supabase/tests/*.test.sql` | pgTAP tests, one or more per permission rule. Test users use `+2547990000xx` numbers. |

Change a rule only together with its test.

## Run it locally

Needs Node 22 and Docker.

```sh
npm install
npm run db:start   # local Supabase: database, auth, API
npm run db:test    # permission tests
npm run dev        # web app on http://localhost:3000
```

Copy `.env.example` to `.env.local` and fill the publishable key from `npx supabase status`.

Local phone sign-in sends no SMS. Numbers `0700000001` to `0700000003` always take the code
`123456` (see `test_otp` in `supabase/config.jsonc`). For any other number, read the code from
the database: `select * from private.dev_sms_outbox order by at desc;`

Invites: without Africa's Talking settings, the invite link is shown on screen in development
instead of being sent by SMS.

## Production SMS

Sign-in codes go through the Supabase Send SMS hook to `supabase/functions/send-sms`, which calls
Africa's Talking. Point the hook at that function in the Supabase dashboard and set its secrets
(`SEND_SMS_HOOK_SECRET`, `AT_USERNAME`, `AT_API_KEY`, optional `AT_SENDER_ID`). Invite SMS are
sent by the web app with the same `AT_*` variables.

## Before real family data goes in

- A Kenyan data protection lawyer reviews consent wording and cross-border transfer.
- Hosting is chosen (Supabase abroad with transfer consent, or Kenya hosting).
- Africa's Talking sender account for the SMS hook.
