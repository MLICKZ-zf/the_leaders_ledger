# Requirements and decision register — v1.0

Status: product decisions approved in project conversation; detailed technical contracts remain subject to implementation verification.

## Cube and drafting
- Current authoritative membership sources: https://archidekt.com/decks/24967657/tiny_leaders_cube_leaders and https://archidekt.com/decks/25430177/tiny_leaders_cube_cards. Import and reconcile exact membership before publishing the initial cube version. The Module 2B live audit verified 900 regular cards. The explicitly confirmed leader pool is 90 official leader cards, five Add-a-Color cards and five enhancements, 100 total. Supplied basic lands are separate.
- Default eight players, maximum twelve, one pod; one leader pack of eight per player, followed by five regular packs of fifteen. Leader pack count fixed at one; size and regular pack quantities/sizes configurable. Validate capacity against published membership, not constants. All draftable card ownership is singleton; supplied basics exempt.
- Physical drafting only: no individual picks recorded. Players expected to draft responsibly; complete leader pools must contain at least one actual eligible leader. No software reassignment of physically drafted cards.
- Whole-pack timer, default ten minutes each, manually started by host; default leader left, regular L/R/L/R/L; host may override. Six allotted ten-minute windows exclude pauses, extensions and transitions. Manual progression first; optional automatic completion/expiration behaviors may be added without automatically starting next pack under default rules.

## Registration
- Exactly one selected leader from the leader draft; exactly 50 registered deck slots including leader. Maximum five sideboard cards. Strict commander color identity, maximum applicable mana value three, singleton except approved supplied basics. No partner, background, companion or other additional exceptions. Other legal drafted legendary creatures may be in main deck/sideboard.
- All registered drafted cards must belong to the player's submitted pool. Store complete pool including unused cards. Basic land quantities stored separately.
- Color modifiers: Pure-White Spirit (W), Icy-Blue Mind (U), Pitch-Black Heart (B), Crimson-Red Blood (R), Verdant-Green Skin (G). Face down in draft. Each adds a colored pip and increases effective MV by one, including when color already present. Identity is original identity union added colors. Multiple allowed, maximum effective MV three. Zero registered slots; applied resources begin in command zone.
- Enhancements: Seeing Double, Leader's Aura, Leader's Medallion, Leader's Cloak, Leader's Mutation. Face up in draft, one registered slot each if used, begin in command zone. Four permanents may be cast free at start of game; Seeing Double only during first leader cast. All have ward — pay 3 life. Aura benefit limited to monocolored leader. Preserve original text from supplied photo and approved clarifications; do not infer further gameplay rules from abbreviated descriptions.
- Selected leader and all applied custom cards fixed throughout competition. No custom cards in sideboard. Cost reducers do not lower MV for registration eligibility. Exact representation: 1 leader + drafted ordinary main cards + supplied main basics + applied enhancements = 50.
- Host may authorize logged unlock before simultaneous reveal. Exceptional post-reveal correction only, retaining immutable earlier revisions and audit history.

## Approved Module 2B exceptions
- Eligible official leaders may include legendary Vehicles or Spacecraft with printed power and toughness, provided they belong to the leader pool and meet the normal MV limit.
- Bushi Tenderfoot // Kenzo the Hardhearted is an explicit eligible leader.
- The Reaper, King No More is an explicit selected-leader MV exception (official MV 6); no Add-a-Color cards may be applied. Its exception does not extend to main deck or sideboard.
- Cogwork Librarian (official MV 4) may be drafted and registered in a main deck or sideboard.
- Only Plains, Island, Swamp, Mountain and Forest are separately supplied. No unlimited Wastes or snow basics.
- Preserve official metadata and store approved exceptions by card identity and ruleset. Enforce them in the future registration validator.

## Access and reveals
- Invite-only persistent email/password accounts; private member data on public static frontend. Administrative account and personal player account are separate identities; host device is not a participant. Optional co-hosts; secondary official can adjudicate a host's personal match. Read-only tabletop display session, distinct from event joining or host privileges.
- Prior to leader reveal: own pool and deck only; host sees statuses, not private contents. Physical face-up enhancement drafting is an intentional exception to secrecy, not a reason for the app to reveal registration choices.
- Reveal leaders simultaneously once all required players lock valid decks: leader, applied modifiers, effective identity/cost. Reveal complete registered decks, sideboards and archetypes after preliminary competition and before playoffs. Reveal full pools after event completion. Elimination-only: decklists hidden until competition ends. Historical analytics excludes unfinished events and unpublished private information.
- No client-side-only security. Database access grants and RLS, controlled privileged routines, safe realtime messages, audit trails. Database owner can technically access data; normal host application cannot bypass secrecy.

## Tournament
- Default Swiss followed by Top 4 playoffs, three Swiss rounds for eight players, four for twelve. Configurable formats: Swiss, round robin, single elimination, optional playoffs. Swiss BO1; playoffs BO3 (first to two game wins), untimed by default. Win/draw/loss points 3/1/0. Opponent match win percentage primary tiebreaker; remaining exact formulas and final tie procedure to be finalized before tournament module.
- Timed Swiss: five additional turns after time expires, then draw if no winner. Match result submitted by one participant, confirmed by opponent or adjudicated by staff. Withdrawal and byes supported. Sideboarding only between games in playoff BO3; starting deck restored before next match. No leader/modifier swaps.
- Top 4 seeds 1 vs 4, 2 vs 3; final and third-place match run concurrently. Preserve Swiss ranking and final placements independently. Timed elimination tiebreak procedure is not approved; do not enable timed elimination until defined.

## Data and analytics
- Each event references immutable published cube and ruleset versions; subsequent substitutions do not alter prior event records. Store official Scryfall Oracle IDs and printing IDs plus internal IDs; custom cards use internal IDs. Import Archidekt membership, enrich from Scryfall, review and publish.
- Store primary and optional secondary player-selected archetypes, with versioned labels and separate many-to-many card synergy tags. Initial taxonomy based on existing cube pillars, support systems, bridges; exact player-facing choices finalized with deckbuilder.
- Preserve match/game results, seats, original registered decks, effective leader data and all drafted cards. Distinguish leader selected, main, sideboard, unused. Analytics separates byes/draws from played wins, reports denominators/sample sizes, and does not claim card usage or pick priority from registration. Completed events only.

## Technical decisions and deferred details
- React/TypeScript/Vite on GitHub Pages; Supabase Auth, PostgreSQL, Realtime, controlled database routines. Git migrations and automated tests. No real private data or privileged keys in source repository.
- Database design: private draft/deck tables, least-privilege API, event-scoped staff/participant roles, safe published projections and transactional reveals. Exact policies require security tests.
- Deferred implementation choices: exact invitation/onboarding and SMTP mechanism; collision handling that minimizes draft-information leakage; exceptional correction process; exact tiebreakers, bye policy, timed extra-turn operational details and optional timed elimination; archetype choices; spectator session delivery. These must be resolved in their modules, not silently assumed.
