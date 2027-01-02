# Module 1 — Identity and access (development)

This migration creates a private ledger schema, approved profiles, admin roles and a reserved invitation table. It exposes only two authenticated self-profile RPCs. It does not yet implement signup redemption, event roles, frontend login or production deployment.

## Apply in order

1. Open the development Supabase project. In Authentication settings disable public user signup (Allow new users to sign up) and anonymous sign-ins. Keep email/password provider enabled. Trusted dashboard-created users are used for this module; no email delivery is needed yet. Do not add the ledger schema to exposed API schemas.
2. Open SQL Editor > New query. Copy all of `supabase/migrations/20270102010000_identity_access.sql` from this branch (Raw view). Run once as the default privileged SQL Editor role. If there is an error, stop; the transaction should roll back. Do not drop any existing tables to fix errors.
3. Authentication > Users > Add user > Create new user: create two distinct development-only email/password accounts using addresses you control. Enable auto-confirm if offered. Use unique passwords, store securely. Copy each user UUID locally. Do not publish them.
4. Open a new SQL query, paste `supabase/scripts/bootstrap_dev_accounts.sql`, replace both UUID placeholders with the respective Auth user IDs, leaving the surrounding quotes. Run once. Expect Ledger Host (admin, application_admin and cube_manager roles) and Test Player (player, no roles).
5. New query: paste and run `supabase/tests/identity_access_smoke.sql`. Expect final PASS row; notices identify checks. All test mutations roll back. Tests assume exactly one active admin and one active player in a fresh development project. If a test fails, stop and report error; no production use.
6. Report outcomes without passwords, tokens, email addresses or Auth UUIDs. Once verified, review and merge the PR. SQL Editor execution does not register a migration in Supabase CLI migration history. Before later adopting CLI-based deployment, reconcile this migration's recorded status against the actual schema; do not rerun it blindly.

## Scope and limitations
- Draft migration has been reviewed statically, not executed against PostgreSQL or Supabase yet.
- SQL smoke tests simulate database roles and JWT claims, not end-to-end authentication. Actual browser/API tests will follow with the frontend.
- No automatic profile creation on signup: explicit approval is required. Membership invites are reserved for later implementation. No raw invite secrets in source.
- Supabase administrative users can still access the database; normal application accounts cannot directly read the private tables.
- Do not add real players or production data yet. The public repository must contain no credentials or private records.
