# Module 2A — Versioned card catalog (development)

Prerequisite: Module 1 identity migration applied and its smoke tests passed. This checkpoint creates private catalog tables and publication guards; no actual cube lists or custom card text are imported. All example cards in the tests are synthetic and roll back.

## Instructions
1. Open the development project SQL Editor and create a new query. Copy the full raw file `supabase/migrations/20270102020000_card_catalog.sql` from the reviewed branch. Run once; stop if there is an error. Do not rerun Module 1.
2. In the Table Editor select the ledger schema. Ten additional catalog tables should be present (13 total identity + catalog tables). Keep ledger private, with no exposed API schema changes.
3. Create a fresh SQL query and run the entire `supabase/tests/card_catalog_smoke.sql` file, without editing IDs or selecting a partial block. Expect the final PASS result. The tests roll back fixtures even on a successful run. If the transaction is aborted, issue ROLLBACK before retrying.
4. Report the result. Do not import or publish the real cube, change permissions, or create any further tables manually. The PR remains draft pending successful verification.

## Decisions and limits
- Catalog IDs, revisions, printing records and custom rule records are append-only. Draft versions can be edited; published versions, rulesets, membership, basic land options and change logs are frozen. New revisions/version memberships preserve historical metadata. Catalog canonical names are initial identity labels; display names should come from versioned revisions. Printing metadata is a fixed reference in this checkpoint; a versioned correction mechanism can be added if needed.
- Foreign keys bind membership and printing/revision identifiers to the same underlying card. Publication checks are structural, not a full Magic rules engine. Real import review will verify counts, exact custom text, actual card eligibility, card faces, identity and approved basic-land options. The digest field records a reviewed manifest identifier; computing/verifying it against the import is deferred to Module 2B.
- No browser-facing catalog endpoints yet. RLS and private schema grants deny direct browser access. Publication is privileged SQL only; future publication API must enforce role checks, serialize edits and publication, and run at READ COMMITTED with concurrency tests.
- Database owner retains privileged control; triggers are not protection against an administrator deliberately disabling them.
- SQL was statically reviewed, not executed on PostgreSQL before delivery. User's dev smoke test is the next gate. No production deployment or real card data. The first real snapshot will be prepared and reviewed in Module 2B, not automatically published.
- SQL Editor migration execution is not recorded in Supabase CLI migration history. Reconcile migration records before adopting CLI deployment.
