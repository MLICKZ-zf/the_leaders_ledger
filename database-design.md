# Phase 2 — database design and module contracts

Status: proposed physical design blueprint, not executable SQL. Types and names are initial engineering choices; migration implementation may refine them with documented reasons. No database has been created or tested yet.

## Conventions
PostgreSQL UUID primary keys (`gen_random_uuid()`), timestamptz in UTC, explicit foreign keys, immutable published versions and locked revisions, integer quantities and smallint color masks 0–31. W=1, U=2, B=4, R=8, G=16. A card's printed mana cost text remains separate from its color identity. Use exact numeric mana value (not floating point), because metadata may contain unusual values. Use explicit allowed values for lifecycle states. Foreign keys to historical facts generally restrict deletion; do not cascade account deletion into completed event history. Auth links can be anonymized/severed through a controlled process if required.

All base tables proposed below reside in a non-exposed `ledger` schema by default. Expose narrowly scoped functions/projections via an API schema (or public schema with explicit grants); do not expose the entire ledger schema. Enable RLS on base tables as defense in depth, even where API grants are absent. No default client table grants. Privileged functions must use explicit authorization, fixed search path, schema-qualified references, and limited EXECUTE grants; review function ownership. Realtime sends safe state changes/revisions, not secret content. Identity is determined from the authenticated token, never a caller-supplied actor ID. Supabase Auth remains the source of authentication credentials.

## 1. Identity and access — first migration module

| Table | Proposed physical columns and constraints |
|---|---|
| profiles | id uuid PK; auth_user_id uuid UNIQUE nullable FK auth.users(id) ON DELETE SET NULL; display_name text NOT NULL nonblank; account_kind text CHECK player/admin; membership_status text CHECK active/suspended; created_at timestamptz NOT NULL; updated_at timestamptz NOT NULL |
| app_roles | profile_id uuid FK profiles; role text CHECK application_admin/cube_manager; granted_at timestamptz; granted_by uuid nullable FK profiles; composite PK(profile_id,role) |
| membership_invites | id uuid PK; token_digest text UNIQUE NOT NULL (never raw tokens); created_by uuid FK profiles; intended_email text nullable (private); expires_at timestamptz NOT NULL; redeemed_at timestamptz nullable; redeemed_by uuid nullable FK profiles; revoked_at timestamptz nullable |

Only trusted onboarding creates or activates an approved profile. Users can update their own allowed profile attributes, not membership status, roles or account kind. A staff account cannot occupy a participant seat. Auth signup/approval is separate from event capacity and invite redemption. Initial administrator is bootstrapped with a controlled trusted operation; no client may self-assign privileges. Membership invites are a proposed internal design; delivery and redemption flow need implementation review. Distinct accounts are approved; whether optional secondary officials use distinct staff identities will be enforced consistently with event participation requirements.

## 2. Catalog and cube versions

| Table | Core physical fields |
|---|---|
| cards | id uuid PK; source text; oracle_id uuid nullable UNIQUE; custom_key text nullable UNIQUE; canonical_name text; source/identifier consistency CHECK |
| card_revisions | id uuid PK; card_id uuid FK; revision_no integer; name text; mana_cost text; mana_value numeric; colors_mask smallint; identity_mask smallint; type_line text; oracle_text text; layout text; faces jsonb; leader_eligible boolean; supplied_basic boolean; UNIQUE(card_id,revision_no) |
| card_printings | id uuid PK; card_id uuid FK; scryfall_printing_id uuid nullable UNIQUE; set_code text; collector_number text; image_uri text; UNIQUE(id,card_id) |
| custom_card_rules | card_revision_id uuid PK/FK; kind text; added_color_mask smallint; added_mana_value smallint; deck_slot_cost smallint; draft_face_up boolean; starting_zone text; original_text text; interpretation text; CHECK category-specific values |
| ruleset_versions | id uuid PK; version_label text UNIQUE; deck_size smallint; sideboard_max smallint; max_mana_value numeric; validation_revision text; status text; published_at timestamptz |
| cube_versions | id uuid PK; ruleset_id uuid FK; version_label text UNIQUE; status text; published_at timestamptz; notes text; manifest_digest text |
| cube_version_cards | id uuid PK; cube_version_id uuid FK; card_id uuid FK; card_revision_id uuid FK; printing_id uuid nullable FK; section text CHECK leader/regular; UNIQUE(cube_version_id,card_id); UNIQUE(cube_version_id,id) |
| basic_land_options | id uuid PK; cube_version_id uuid FK; card_id uuid FK; card_revision_id uuid FK; UNIQUE(cube_version_id,card_id) |
| card_imports | id uuid PK; source_uri text; imported_at timestamptz; digest text; imported_by uuid FK; status text; private review details jsonb |
| cube_change_log | id uuid PK; cube_version_id uuid FK; card_id uuid FK; change_kind text; rationale text |

Cross-table checks must ensure revision/printing belongs to the referenced card (composite FKs with suitable unique targets), legal section, approved leader eligibility, and no overlap between supplied basics and draftable inventory unless explicitly supported. Published version and dependent revisions/membership cannot be edited by normal application routines. A new version is a new snapshot, not an overwrite. Ruleset stores a validator implementation revision, so old rules remain reproducible. Custom mana modifications append actual pip to cost, add 1 MV, union identity, and allow an already-present color. Use Scryfall for official identity, not parsed mana cost alone. No static count constraint; event checks use actual published counts.

## 3. Events and draft operation

| Table | Core physical fields |
|---|---|
| events | id uuid PK; cube_version_id uuid FK; name text; created_by uuid FK profiles; status text; created_at timestamptz; completed_at timestamptz nullable; UNIQUE(id,cube_version_id) |
| event_settings | event_id uuid PK/FK; max_players smallint CHECK 2–12 (lower bound proposed); leader_pack_size smallint; regular_pack_count smallint; regular_pack_size smallint; frozen_at timestamptz; format configuration jsonb; default_timer_seconds integer |
| event_staff | event_id uuid FK; profile_id uuid FK; staff_role text; composite PK(event_id,profile_id) |
| event_players | id uuid PK; event_id uuid FK; profile_id uuid FK; seat_no smallint nullable; participation_status text; joined_at timestamptz; UNIQUE(event_id,profile_id); UNIQUE(event_id,seat_no); UNIQUE(event_id,id) |
| event_invites | id uuid PK; event_id uuid FK; token_digest text UNIQUE; expiry/revocation timestamps; use limits optional |
| display_sessions | id uuid PK; event_id uuid FK; token_digest text UNIQUE; expires_at timestamptz; revoked_at timestamptz nullable |
| event_state | event_id uuid PK/FK; stage text; revision bigint; active_pack_id uuid nullable; updated_at timestamptz |
| draft_stages | id uuid PK; event_id uuid FK; section text; pack_count smallint; pack_size smallint; status text; UNIQUE(event_id,section); CHECK leader section has one pack |
| draft_pack_cycles | id uuid PK; draft_stage_id uuid FK; pack_no smallint; direction text CHECK left/right; status text; UNIQUE(draft_stage_id,pack_no) |
| event_timers | id uuid PK; event_id uuid FK; pack_cycle_id or tournament_round_id FK (exactly one); status text; allotted_seconds integer; started_at timestamptz; deadline_at timestamptz; paused_remaining_seconds integer; revision bigint |
| event_reveals | event_id uuid FK; reveal_kind text CHECK leaders/decks/pools; released_at timestamptz; released_by uuid nullable FK; composite PK(event_id,reveal_kind) |
| event_activity | id uuid PK; event_id uuid FK; actor_profile_id uuid nullable FK; action text; safe_details jsonb; created_at timestamptz |

Capacity, seat assignment, and transitions run in serialized transactions locking the event/state row. Host actions require scoped staff membership, not simply global login. Enforce separation of event staff and participant identity at registration/assignment. Freeze settings at start; controlled additional-pack amendments must revalidate actual inventory and preserve configuration history. Timer ticks computed from server deadline; do not update every second. Reconnect retrieves authoritative state. Invites and spectator sessions are different scopes. Do not expose raw credentials or private audit payloads. Minimum participant count remains an engineering assumption to confirm if it affects real use.

## 4. Private pools and registered decks

| Table | Core physical fields |
|---|---|
| event_card_inventory | event_id uuid; cube_version_id uuid; version_card_id uuid; PK(event_id,version_card_id); composite FKs ensure the event and card belong to same version |
| pool_submissions | event_id uuid; participant_id uuid; status text; revision bigint; submitted_at timestamptz; PK(event_id,participant_id); composite participant FK |
| pool_draft_entries | event_id uuid; participant_id uuid; version_card_id uuid; PK(event_id,participant_id,version_card_id); private provisional choices; event inventory/participant composite FKs |
| pool_claims | event_id uuid; version_card_id uuid; participant_id uuid; claimed_at timestamptz; PK(event_id,version_card_id); UNIQUE(event_id,participant_id,version_card_id); composite FKs |
| decks | id uuid PK; event_id uuid; participant_id uuid; status text; current_revision_id uuid nullable; UNIQUE(event_id,participant_id); composite participant FK |
| deck_revisions | id uuid PK; deck_id uuid FK; revision_no integer; event_id uuid; participant_id uuid; effective_cost text; effective_mv numeric; effective_identity smallint; ruleset_id uuid FK; validator_revision text; locked_at timestamptz nullable; UNIQUE(deck_id,revision_no) |
| deck_drafted_assignments | deck_revision_id uuid; event_id uuid; participant_id uuid; version_card_id uuid; assignment text CHECK leader/main/sideboard/color_modifier/enhancement; PK(deck_revision_id,version_card_id); composite ownership FK to pool_claims; at most one leader via partial unique index |
| deck_basic_quantities | deck_revision_id uuid FK; basic_option_id uuid FK; zone text CHECK main/sideboard; quantity smallint CHECK >0; PK(deck_revision_id,basic_option_id,zone) |
| deck_validations | id uuid PK; deck_revision_id uuid FK; validator_revision text; passed boolean; private errors jsonb; checked_at timestamptz |
| deck_archetypes | deck_revision_id uuid FK; archetype_revision_id uuid FK; rank smallint CHECK 1 or 2; PK(deck_revision_id,rank); UNIQUE(deck_revision_id,archetype_revision_id) |
| published_leaders | event_id uuid; participant_id uuid; locked_revision_id uuid FK; approved leader/effective-cost/identity/modifier projection; PK(event_id,participant_id) |

Single assignment table prevents one drafted card from occupying two zones. Composite FKs also bind all child rows to same revision owner/event; supplied basic options must belong to event's cube version. Provisional pools private; submitting checks full counts by section, actual leader present, and claims transactionally. Never expose ownership lookup or other owner's identity to browser; duplicate conflicts should return minimal feedback, with no card-by-card probing endpoint. Some inference remains possible because physical claims must be reconciled. No invented ownership changes. Server validation checks exact slot sum, effective identity, legal MV, sideboard <=5, custom assignments, pool ownership and rank 1 archetype. Color modifiers 0 slots; enhancements 1. Lock and reveal must use the same event-level serialization boundary to prevent race between last lock, unlock, or withdrawal. After lock, revisions/assignments are immutable; approved unlock creates a new revision. Reveals are separate monotonic timestamps, not derived solely from mutable current phase. Later authorized corrections keep prior public history and record what changed. Status-only projections must not reveal validation details. Full pools remain private until completion; deck/pool read routines enforce appropriate release milestone and membership.

## 5. Tournament and historical facts

| Table | Core physical fields |
|---|---|
| tournament_stages | id uuid PK; event_id uuid FK; stage_no smallint; format text; best_of smallint; round_count smallint; scoring settings jsonb; UNIQUE(event_id,stage_no) |
| tournament_rounds | id uuid PK; stage_id uuid FK; round_no smallint; status text; UNIQUE(stage_id,round_no) |
| matches | id uuid PK; event_id uuid FK; round_id uuid FK; table_no smallint; bracket_node text nullable; status text; bye boolean; UNIQUE(round_id,table_no) |
| match_participants | match_id uuid FK; event_id uuid; participant_id uuid; position smallint; PK(match_id,position); UNIQUE(match_id,participant_id); composite participant/event constraints |
| match_result_submissions | id uuid PK; match_id uuid FK; submitter_id uuid FK; proposed result jsonb; status text; submitted_at timestamptz; supersedes_id uuid nullable |
| match_result_confirmations | id uuid PK; submission_id uuid FK; confirmer_id uuid FK; decision text; created_at timestamptz |
| match_results | id uuid PK; match_id uuid FK; revision_no integer; outcome text; winner_participant_id uuid nullable; finalized_by uuid FK; finalized_at timestamptz; supersedes_id uuid nullable; UNIQUE(match_id,revision_no) |
| match_games | result_id uuid FK; game_no smallint; outcome text; winner_participant_id uuid nullable; PK(result_id,game_no) |
| standing_snapshots | round_id uuid FK; participant_id uuid FK; points integer; tiebreak_data jsonb; rank integer; PK(round_id,participant_id) |
| playoff_seeds | stage_id uuid FK; participant_id uuid FK; seed smallint; PK(stage_id,seed); UNIQUE(stage_id,participant_id) |
| event_placements | event_id uuid FK; participant_id uuid FK; preliminary_rank integer nullable; final_rank integer; PK(event_id,participant_id) |
| archetypes | id uuid PK; stable_key text UNIQUE |
| archetype_revisions | id uuid PK; archetype_id uuid FK; revision_no integer; label text; description text; UNIQUE(archetype_id,revision_no) |
| ruleset_archetypes | ruleset_id uuid FK; archetype_revision_id uuid FK; composite PK |
| cube_card_archetypes | version_card_id uuid FK; archetype_revision_id uuid FK; role_rank smallint nullable; composite PK |
| event_feedback | id uuid PK; event_id uuid FK; participant_id uuid FK; feedback text; created_at timestamptz |

Each participant can appear at most once per competitive round; enforce via suitable unique constraint/transaction. Match winner must belong to match, distinct from bye and draw, and score/game records must agree with best-of settings. Results immutable; a controlled current-result pointer/revision policy prevents double counting. Round advances only after required final results. Preserve standings as calculated with a versioned algorithm. For default untimed BO3, no elimination draw; two game wins required. Match result correction after downstream rounds needs explicit dependency review. Exact tournament formulas/withdrawal policy deferred until tournament module. Store the starting deck revision that was valid for each match so exceptional corrections cannot rewrite analytical history. Analytics views use completed events only and eligible denominators. Do not treat registered cards as actually played or count byes as game wins.

## 6. Migration and verification order
1. Identity/account roles and bootstrap, restricted grants, RLS/access tests. Default deny unauthenticated and unapproved users.
2. Card catalog, versioned rules and immutable cube membership, import fixture and historical preservation tests.
3. Events, membership and safe display state, invitation flow, serialized stage transitions, draft timers, capacity tests (8 and 12 players).
4. Private draft pools, claims, versioned deck assignments, slot/identity checks, lock/reveal functions. Tests for same-color modifiers, multi-modifier overflow, enhancements, concurrent claims, unlock/reveal race, unauthorized reads from player/host/display/analytics.
5. Tournament match/game results, confirmation and audit, pairings, standings and placement tests. Add formats incrementally.
6. Completed-event analytical queries, denominator tests and performance indexes. Test direct API calls, not just UI.

For every migration: SQL source in Git; apply to disposable local/test database; run pgTAP and integration tests; review privileges and indexes; commit; deploy to production only when verified. Index foreign keys used in joins, ownership and membership predicates, event/date filters, and card search (choose based on observed query plans). No live secrets or real player data in test fixtures or public repo.

## References
- https://supabase.com/docs/guides/local-development/database-migrations
- https://supabase.com/docs/guides/database/postgres/row-level-security
- https://supabase.com/docs/guides/database/postgres/testing-row-level-security
- https://supabase.com/docs/guides/auth/users
