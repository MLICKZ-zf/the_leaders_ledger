# Module 2B — initial cube import (development)

This is a preparation-only workflow. It reads public Archidekt and Scryfall data and generates review artifacts and SQL. It never connects to Supabase, needs no secrets, and cannot publish a cube. The API endpoint shape is not officially stable; unexpected counts, quantities, IDs or metadata stop preparation. No card is silently discarded. The current initial snapshot is expected to have 90 official leaders + 10 custom leader cards + 900 regular cards. A different source count requires review, not an automatic change to this baseline.

## Review checkpoint
1. In GitHub Actions open "Prepare cube import" on branch phase-2/cube-import (push run). If it succeeds, download the initial-cube-import artifact from the run summary. If it fails, review review.txt if available or report the failing step; do not import partial output.
2. Review review.txt and inventory.csv; retain manifest.json and manifest.sha256. The hash is SHA-256 of the exact UTF-8 manifest bytes. Review the transcriptions in the custom records and the separate original/interpretation fields. Mana value zero and blank mana cost are storage placeholders for custom resources, not a printed cost or an exemption to the modified leader MV rule.
3. The five ordinary basics have been approved. Wastes and snow basics are excluded. No actual event can use this draft yet.
4. Send the review summary to the developer for approval and any adjustments. Do not run SQL before this review. The generated SQL is intended for the empty development catalog only; it uses an explicit transaction and rejects a nonempty catalog. It creates draft ruleset and cube 1.0.0 plus pending import records; it does not publish them.
5. Once review is approved, apply the entire generated SQL in a new Supabase SQL Editor query. Run the read-only verification script and report the output. Do not rerun the import blindly, even if the last SELECT fails. Do not update or delete append-only records manually. Publication is a separate decision and transaction.

## Verified development checkpoint
The approved ruleset-specific exception table and publication guard were applied to the development database. The rollback-only exception smoke test passed. GitHub Actions run 53238920988 completed with 1,005 records, four approved exceptions and zero outstanding eligibility conflicts. The manifest SHA-256 is bea6141b1c8e3a7101e723cf5cec2bd62589271dc8c621d73558d950c35e6a02. Generated SQL is still awaiting application; it leaves the cube and ruleset in draft state. Future deck validation must enforce the approved scope of each exception.

## Fallback without Actions
Python 3.11+ standard library only. From the repo directory run:
`python scripts/prepare_cube_import.py --self-test`
`python scripts/prepare_cube_import.py`
Outputs are in import-output/. Do not use --include-wastes for ruleset 1.0.0. Do not commit generated private data or credentials.

## Data decisions and limits
- Exact Scryfall printing identifiers, Oracle IDs, full color identity, CMC, mana cost and faces are retained. Front-face land classification and legendary creature checks are conservative; exceptions must be explicitly reviewed. Scryfall Commander ban status is not substituted for Tiny Leaders house rules.
- Custom names use separate custom IDs, including Seeing Double, which is distinct from the official Magic card of that name. Source photo is transcribed with normalized capitalization, punctuation and mana notation; previously approved timing interpretations are separate. No custom image asset uploaded to the public repository.
- Source categories are retained in the manifest and CSV, not prematurely mapped to archetypes. Card roles and archetype tagging come later.
- Import tool is reusable for generating initial manifests/reports. Future delta imports against populated catalogs and version publication require new routines; this SQL is not an update tool.
- Real source fetch/DB execution must be verified. No production changes. No credentials requested.
- Scryfall collection requests are batched at 75 identifiers, paced, and stop on HTTP errors. See https://scryfall.com/docs/api/cards/collection and https://scryfall.com/docs/faqs/i-m-having-trouble-accessing-the-scryfall-api-or-i-m-blocked-17.
