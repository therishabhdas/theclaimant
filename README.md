# The Claimant

The Claimant is a political role-playing game set in Westeros. Its public pages
introduce the realm at a deliberate moment of uncertainty:
immediately after King Robert I Baratheon's death, before Eddard Stark publicly
challenges the succession and before a war of succession has begun.

The site presents the opening political situation, the nine regions of
Westeros, and the principles that shape the game's world: authority and
influence are distinct, political actions can be attempted without permission,
and character-specific knowledge is not shared automatically.

> The authenticated account includes character assignment, shared-turn order
> submission, private player outcomes, and a public realm overview. It is a
> text-order interface, not a full map or tactical-control client.

## Pages

- **Home (`/`)** — Introduces the unsettled succession, key political
  pressures, and the nine regions of Westeros.
- **About (`/about`)** — Explains the opening state, centers of power, world
  principles, shared turns, authority and influence, military resolution, and
  the distinction between public and private knowledge.
- **Characters (`/characters`)** — Shows the public opening roster and
  reference ratings; live campaign changes and character-specific knowledge
  are not exposed in this directory.
- **Locations (`/locations`)** — Shows the playable-location catalogue and
  opening affiliations, not live territorial control or garrison strength.
- **Account (`/account`)** — Lets an authenticated player draw one character,
  compose and submit one primary order per shared turn, view that character's
  private resolved outcome, and inspect character-scoped authority,
  delegations, journeys, commanded or public formations, relevant musters,
  recorded supplies, and public depots. It does not expose unrelated private
  military records or private supply inventories.
- **System check (`/inspect`)** — An intentionally unlinked, public read-only
  diagnostic page. It checks the registered application tables and their
  expected columns, reports estimated row counts except for private tables,
  and verifies that the configured Groq model is available without running
  an inference request. Never add record contents or credential values to its
  output.

The public pages share navigation and a footer and adapt to mobile and desktop
screens. The account route requires authentication.

## Getting started

### Requirements

- Node.js compatible with the installed Next.js version
- npm

Install the project dependencies:

```bash
npm install
```

### Connect Groq

The Groq SDK is installed and the server-only client is available in
[`lib/ai/groq.ts`](./lib/ai/groq.ts). To configure it locally:

1. Create an API key in the [Groq Console](https://console.groq.com/keys).
2. Copy `.env.example` to `.env.local` and replace
   `your_groq_api_key` with your Groq API key. Keep `.env.local`
   private; it is ignored by Git.
3. Restart the development server after adding the key.

`createGroqClient()` creates an SDK client using that key, and `GROQ_MODEL` is
set to `openai/gpt-oss-120b`. Creating the client does not send a request to
Groq; an authenticated gameplay turn sends a server-side inference request.
The API key must only be used in server-side code, never in a Client Component
or a `NEXT_PUBLIC_` variable.

### World state and event log

The starting reference is the opening canon; the database holds the current
world state and the event log records what changes. In the Supabase SQL Editor,
run [`supabase/event-log.sql`](./supabase/event-log.sql) if the `game_events`
table has not already been created, then run
[`supabase/world-state-schema.sql`](./supabase/world-state-schema.sql). The
second script is an additive, rerunnable migration. It expects the existing
`playable_characters`, `playable_locations`, and `user_character_assignments`
tables used by the site.

Then run [`supabase/opening-state-seed.sql`](./supabase/opening-state-seed.sql)
to populate the opening snapshot from the starting reference. It seeds the nine
regions, the Great Houses and named major houses, opening regional summaries,
known historical wars, explicitly established betrothals and hostage status,
the summer 298 AC clock (without inventing an exact day), opening treasury
balances, regional military potential estimates, the opening event, and the
royal-parentage secret with only the specified characters marked as knowing or
suspecting it. Military estimates are regional potential, not troops already
mustered; regional totals are not duplicated into individual house army counts.
The Crown's zero liquid treasury is accompanied by a qualitative debt note;
world-level financial records separately represent the reported debt lower
bound, approximate Lannister creditor amount, and creditors whose allocations
are unknown. The house balances are explicitly marked as game-balance estimates;
they are not canon treasury figures. Force figures are approximate planning
estimates, not verified canonical muster rolls. Fleet inventories, the
Kingsguard, the low-confidence Dragonstone garrison, and muster timing rules are
recorded separately; overlapping fleet estimates and the Iron Fleet subset are
labelled so they are not added twice. Muster timing and liquid balances are
gameplay assumptions rather than lore facts.
Existing character/location catalog rows are linked when present. The scripts
do not create playable character or location catalog rows, player assignments,
player resource totals, annual revenue values, house-by-house troop
allocations, or private character ambitions.

The migration relates existing roster characters and locations to houses and
regions, and adds connected records for house lands, lieges, claims, character
traits, ambitions, loyalties and secrets, wars and participants, diplomacy,
and event participants and state changes. It also creates
`regional_military_estimates` to distinguish estimated levy potential from
standing forces such as the City Watch; `military_muster_rules` records
gameplay timing assumptions; and `world_financial_records` stores Crown-level
debt and treasury information without folding it into a house treasury.
Regional force rows carry confidence labels and distinguish source estimates
from explicit gameplay assumptions. The
existing character assignment
remains the player's current-character link; it gains linked current location,
resources, and personality fields. Existing character claim and location
control data is linked where it can be matched. Unspecified facts such as
exact calendar day, per-house levy allocations, the exact opening royal fleet
distribution, most exact garrison counts, and unrecorded character knowledge
remain unknown instead of being invented.

### Travel network and journeys

After running `event-log.sql`, `world-state-schema.sql`, and
`opening-state-seed.sql` in that order, run each travel script below
individually in the Supabase SQL Editor, in numerical order. Do not paste the
scripts together; each is sized for the SQL Editor and can be rerun safely if
an individual step needs retrying.

1. [`travel-system-00-schema.sql`](./supabase/travel-system-00-schema.sql)
2. [`travel-system-01-seed.sql`](./supabase/travel-system-01-seed.sql)
3. [`travel-system-02-seed.sql`](./supabase/travel-system-02-seed.sql)
4. [`travel-system-03-seed.sql`](./supabase/travel-system-03-seed.sql)
5. [`travel-system-04-seed.sql`](./supabase/travel-system-04-seed.sql)
6. [`travel-system-05-seed.sql`](./supabase/travel-system-05-seed.sql)
7. [`travel-system-06-seed.sql`](./supabase/travel-system-06-seed.sql)
8. [`travel-system-07-seed.sql`](./supabase/travel-system-07-seed.sql)

After the travel scripts, run
[`supabase/gameplay-engine.sql`](./supabase/gameplay-engine.sql). It adds
the deterministic action-commit procedure, travel arrival and muster
progression, and private gameplay-turn and muster-order records. Then run
[`supabase/global-turn-cycle.sql`](./supabase/global-turn-cycle.sql). It adds
the shared planning and resolution phases, one order per assigned player for
each global turn, AI order storage for unassigned characters, and the atomic
weekly resolution procedure. Each resolved order persists its original action,
adjudication, execution status, character-scoped result, and only the state
changes relevant to that character. These private outcomes are available to
the assigned player on the shared-turn panel; the world event remains a
separate public/character-knowledge projection. The AI adjudicates the full
simultaneous world context, but accepted orders are still attempts: actual
effects and the canonical turn summary are derived from committed state
changes. Run both after the world-state, opening-state, and travel migrations.

After [`supabase/global-turn-cycle.sql`](./supabase/global-turn-cycle.sql) and
the opening-state seed, apply
[`supabase/correspondence-system.sql`](./supabase/correspondence-system.sql).
It adds private, persistent character-to-character letters, participant-scoped
row policies, authenticated draft/dispatch/read procedures, and a delivery
transition tied to the existing `world_state.turn_number` update. Authenticated
players may act only as their database-assigned character; message content and
participants are immutable, and recipients cannot read content before delivery.

Dispatch is recorded immediately for the next shared turn. When that turn is
committed, the letter enters transit; it is delivered at the next committed
turn if the recipient remains marked playable and is not recorded as dead or
deceased. Otherwise delivery fails with a persisted reason. This is a simple
turn-based rule, not a modeled raven or messenger route, speed, or travel-time
system. A recipient's read timestamp is recorded only when they open a
delivered conversation. No NPC correspondence is generated automatically.
The transaction-wrapped regression script is
[`supabase/tests/correspondence-system.test.sql`](./supabase/tests/correspondence-system.test.sql);
it rolls back its fixtures and requires one active assigned account plus one
unassigned living playable character. A second assigned account is optional;
without one, the test uses an unassigned character as the correspondent. It
advances the world turn through the
production trigger and checks delivery, failure, participant authorization,
immutable message/thread data, deletion guards, and invalid state transitions.

After both gameplay scripts, run
[`supabase/political-authority.sql`](./supabase/political-authority.sql).
It creates extensible political entities, offices, recognition and dispute
states, delegations, authority history, action outcomes, and a derived
influence view. Its opening records are sourced from the existing character,
house, region, location, and canonical starting-reference state; it does not
add playable characters or locations. The Crown remains vacant and disputed
after Robert's death, Joffrey is recorded only as the court-recognized heir,
and uncertain appointments remain unknown rather than being inferred.

Political actions are submitted and resolved alongside other global-turn
orders. The engine checks action shape, ownership, and valid targets without
requiring office or liege permission. The world resolver considers combined
circumstances and returns a structured outcome plan for every political
attempt. The database validates and commits supported effects, then persists
the actual previous and resulting states in the actor's private outcome.
Claims and appointments remain contested records until separately recognized;
an attempted seizure does not transfer territorial control without a battle,
siege, or surrender resolution. Imprisonment records an attempt, not custody.
Authority and delegations are included in character-scoped AI prompts only
when public or directly held by that character; the master resolver receives
the authoritative state. The influence view derives practical leverage from
existing house resources, muster orders, relationships, and territory rather
than creating duplicate balances.

For an existing database, apply the current versions of
[`supabase/gameplay-engine.sql`](./supabase/gameplay-engine.sql) and
[`supabase/global-turn-cycle.sql`](./supabase/global-turn-cycle.sql) before the
political-authority migration so non-political commits and political attempts
are routed through their respective atomic resolution paths.

After those scripts, apply
[`supabase/military-simulation.sql`](./supabase/military-simulation.sql).
It creates persistent formations, army movements, battle and siege records,
formation history, and military action outcomes. Only completed muster orders
become formations; regional estimates remain potential, and unknown composition,
morale, location, and supply data stay unknown. Military actions are simultaneous
attempts. The resolver validates proposed changes against current formations,
known large-army routes, co-location, available supplies, and actual siege
records. A march does not move an army until its route duration elapses, battle
losses cannot exceed current strength, and military territorial control changes
only after a validated surrender. This version does not simulate unsupported
weather, terrain, equipment, or canonical garrison strength; it leaves those
circumstances unknown rather than fabricating them.

The military migration adds formations and movement, commander and allegiance
changes, splitting and merging, combat, siege investment and lifting, surrender,
disbandment, transfers of known supplies, and database-backed supply depots.
Known carried provisions are consumed weekly. Shortages cause recorded attrition
and morale loss and can delay movement; procurement debits a recorded,
non-estimated house treasury, and resupply transfers stock from an existing
co-located source. Supply-line disruption, automatic depot replenishment, and
convoy logistics are not implemented.

Combat is database-committed from recorded strength, morale, readiness, supply,
commander presence, and recorded territorial control. Its seeded deterministic
factors are gameplay assumptions, not canonical military facts; it is not yet a
full contextual adjudicator and does not model tactical decisions, terrain,
weather, equipment, intelligence, casualties beyond the current formula,
retreat, captures, surrender in field combat, or controlled uncertainty.
Sieges persist investment, duration, lifting, surrender, and assault-progress
records. Breaches advance only through the assault formula and are not
automatically captured. Defender supply reserves remain unknown unless separately
recorded; the system does not invent canonical defender supplies or starvation
outcomes. It does not simulate negotiated surrender, captives, or commander loss.

Interception requires the interceptor and moving formation to have the same
recorded current location and for the moving army to have a valid in-progress
route toward the requested destination. Current location data cannot support
an exact route-point position, so the engine records the shared known location
and never teleports armies to an unconfirmed destination. Reinforcements join
only when co-located and are counted only at or after their persisted
`joined_turn`; duplicate participant rows are ignored. A pending engagement is
resolved by the database on a later turn. Relief forces create an actual relief
battle; the siege is lifted only when the relief force wins. Canonical terrain,
weather, equipment and garrison fortifications remain unknown unless separately
recorded.

Battles do not automatically change territorial control; only a validated
siege-surrender or other authoritative territorial outcome transfers it.
Formation recruitment from
completed musters, splitting, merging, known-supply transfers, and disbandment
are persisted, but the system does not yet model a full recruitment economy or canonically
verified combat equipment. Unknown composition remains unknown and is never
converted into a fabricated known value.

Existing character-scoped prompts show public formations plus formations
commanded by, or mustered by, the acting character; the master turn resolver
receives the authoritative state.
The diagnostics inspector includes the formation, movement, battle, siege,
history, and outcome tables. Run the focused engine suite with
`npm run test:game`; SQL migrations should be applied in a disposable Supabase
project before deployment. The rollback-only
[`supabase/tests/military-simulation.test.sql`](./supabase/tests/military-simulation.test.sql)
regression exercises completed muster conversion, non-teleporting movement,
simultaneous formation conflicts, supply consumption and shortage attrition,
treasury-funded procurement, database-derived combat and casualty bounds,
siege investment without control transfer, interception/reinforcement participant
persistence, assault and siege progression, and control history after surrender.

The scripts create the workbook-backed route graph, linked route alternatives
and legs, waypoint and source records, travel assumptions, and campaign
journey tables, and archive the workbook rows. They expect the 30 workbook
location names to match the existing `playable_locations` catalogue.

Distances are approximate map-calibrated ranges, not official canon
measurements. Pairwise route choices minimize edge midpoint distance; they do
not automatically optimize travel time, risk, cost, capacity, permission, or
current availability. Route availability starts as unknown. In particular,
the Kingsroad option from King's Landing to Winterfell does not require the
Twins; preserve alternative routes rather than treating one itinerary as
mandatory.

Copy `.env.example` to `.env.local` if needed and set
`SUPABASE_SERVICE_ROLE_KEY` from your Supabase project's API settings. This key
grants privileged database access: keep it secret and use it only in
server-side code. [`lib/game/events.ts`](./lib/game/events.ts) provides
`appendGameEvent()`, `getGameEvents()`, `loadWorldContext()`, and
`loadGroqGamePrompt(userId, playerRequest)`. Player prompts contain public
context, the assigned character's own knowledge and history, and relevant
travel routes and journey status. AI-controlled characters receive the same
character-scoped context for their own decisions. Call these helpers only from
trusted server-side code. New events automatically create foreign-keyed
participant, location, knowledge, and structured state-change records;
state-change targets must identify a character, house, location, war, or
diplomacy record.

`loadWorldContext()` combines the starting reference, chronological history,
and connected current database records. It returns canonical and secret
information for trusted server-side use only; do not expose it directly to
players. Passing a user ID includes that player's assignment, resources,
location, and personality, but does not filter the wider canonical context.
The account page displays the signed-in character's profile, recorded traits,
ambitions, loyalties, claims, and only that character's known or suspected
secrets. Public character and location directories show opening-state catalogue
data rather than unfiltered live campaign fields. The realm overview uses public
events and diplomacy records marked `is_public`; keep private political
information out of those public summaries.
If the world-state migration was already run, rerun its latest version to add
the public visibility fields used by the account overview.

The account order composer provides political, diplomacy, military, movement,
and waiting/personal-decision prompts. These only help phrase the existing
free-text order; all submissions continue through the existing AI adjudication
and database validation and resolution pipeline. The workspace shows the
assigned character, current location, public situation and diplomacy, regional
force estimates, and that character's private latest outcome. Its campaign
intelligence projection shows the character's own political positions and
delegations involving them; journeys where the character is a recorded
participant; formations explicitly commanded by the character or marked
public; muster orders requested by the character or linked to formations they
command; and supplies on those visible formations or in explicitly public
depots near recorded activity. Movement details are shown only for formations
under the character's command. House membership alone does not grant visibility
into another house's private records. Regional force estimates remain
potential, not active formations. This player-facing projection requires no
additional database migration.

### Shared gameplay turns

The authenticated, same-origin `POST /api/game/turn` endpoint accepts:

```json
{
  "requestId": "a-unique-uuid",
  "playerRequest": "The player's in-character request"
}
```

Each global turn has a 48-hour planning window. Every assigned player may
submit exactly one primary order; an explicit wait counts as that order. Orders
are stored without advancing the clock. When all players submit, or after the
deadline, the resolver generates orders for unassigned characters and gives
all player and AI orders together to the master adjudicator. Missing players
become wait/pass orders. The engine independently validates simultaneous
conflicts and commits accepted orders, travel/muster progress, and one
seven-day clock advance atomically. It then opens the next planning window.
The participant list is snapshotted when a planning window opens; newly
assigned characters join the following window.

The authenticated `GET /api/game/turn` endpoint is read-only. It reports the
current phase, deadline, and only the signed-in player's order status and
previous resolved status; it never runs inference or changes the world. The
`POST` response likewise contains no other player's result.

Global resolution runs through a separate, continuously running Node worker.
It polls `POST /api/internal/game-turn/resolve`, which requires the shared
`GAME_WORKER_SECRET`. The database stores each worker lease, its expiry, NPC
orders, and the master-resolution checkpoint, so another worker can reclaim
an expired lease and resume after a process restart. The RPCs fence every
write and commit with the current lease token; stale workers cannot overwrite
newer progress. This worker is independent of player traffic and does not rely
on Vercel Cron or an in-memory queue.

To run it:

1. Generate a random secret of at least 32 characters, for example with
   `node -e "console.log(require('node:crypto').randomBytes(32).toString('base64url'))"`.
2. Set `GAME_WORKER_SECRET` to the same secret in the Next.js server environment
   and in the worker process environment. Never expose it as a `NEXT_PUBLIC_`
   variable or commit it.
3. Set `GAME_TURN_WORKER_ENDPOINT` in the worker environment to the reachable
   app URL ending in `/api/internal/game-turn/resolve`. Use HTTPS except for a
   local development endpoint. `GAME_TURN_WORKER_POLL_INTERVAL_MS` defaults to
   30000 and may be increased if less frequent deadline checks are acceptable.
4. Keep the worker process running under the host's process manager or
   container orchestration with automatic restart enabled. Start it with
   `npm run worker:game-turns`. Configure its logs and health monitoring using
   the host's normal process-management tools.

If the worker is stopped, world turns remain persisted and will be resolved
after it restarts; deadline resolution is not guaranteed while no worker is
running. The app server needs its normal Supabase and Groq environment
variables. The worker needs only its endpoint, secret, and optional polling
interval.

The engine supports character travel on routes with available travel
estimates, regional levy muster orders, private diplomacy proposals and
responses, war declarations and joining an active war, and waiting. Travel and
muster progress advance once per global turn, not once per player request.
Exact calendar dates remain unknown.

Regional muster capacity is a gameplay use of the seeded regional potential
estimates; it does not allocate or infer an opening army size for an individual
house. Wars do not yet resolve battles, casualties, supply, or troop movement.
Unknown route availability remains unknown, and a route action uses its
recorded party travel estimate rather than inventing a route or speed. Known
closed, restricted, blockaded, destroyed, and permission-gated legs are rejected.

The endpoint requires one assigned character, the Groq and Supabase server
environment variables above, and all listed SQL migrations including
`gameplay-engine.sql` and `global-turn-cycle.sql`. Each order needs a unique
UUID; retries with the same ID return the original status. Concurrent
submissions are serialized against one planning snapshot and stale world
revisions are rejected. Events and diplomacy proposals remain private by
default.

Run the focused deterministic engine tests with `npm run test:game`.
After applying the gameplay migrations, the rollback-only lease fencing
regression in [`supabase/tests/global-turn-leases.test.sql`](./supabase/tests/global-turn-leases.test.sql)
can be run in the Supabase SQL editor. It checks active-lease exclusion,
expired-lease reclamation, token rotation, idempotent NPC-order retries,
renewal, and stale-worker write, release, and commit rejection; it rolls back
all setup changes.
The rollback-only
[`supabase/tests/political-authority.test.sql`](./supabase/tests/political-authority.test.sql)
regression checks an accepted claim, contested authority, persisted
political outcomes, and the 40-character/30-location catalogue invariant.
The rollback-only
[`supabase/tests/political-context-resolution.test.sql`](./supabase/tests/political-context-resolution.test.sql)
regression checks competing claims, resisted removal, conditional delegation
revocation, contested seizure, and a partial challenge with persisted state
changes.
The rollback-only
[`supabase/tests/player-specific-outcomes.test.sql`](./supabase/tests/player-specific-outcomes.test.sql)
regression checks a player's persisted political claim and scoped outcome,
ensures every player and NPC receives an outcome, and verifies private details
remain inaccessible to authenticated database clients.

Start the local development server:

```bash
npm run dev
```

Open [http://localhost:3000](http://localhost:3000) in a browser. Changes to
files in `app/` are reflected during development.

## Available scripts

| Command | Description |
| --- | --- |
| `npm run dev` | Start the Next.js development server. |
| `npm run build` | Create a production build. |
| `npm run start` | Serve the production build locally. Run `npm run build` first. |
| `npm run lint` | Run ESLint across the project. |
| `npm run test:game` | Run deterministic engine tests (requires Node.js TypeScript stripping support). |

## Project structure

```text
app/
  about/
    page.tsx             About page
  components/
    site-chrome.tsx      Shared site header and footer
  globals.css            Global styles and responsive layouts
  layout.tsx             Root layout and site-wide metadata
  page.tsx               Home page
lib/
  ai/                    Groq client and prompt formatting
  game/                  Gameplay engine, turn service, and campaign helpers
  supabase/              Supabase browser, server, and middleware clients
supabase/                SQL schemas, seeds, and the travel-system migration
public/                   Static assets
theclaimant_starting_reference.txt
                          World-state reference for the opening setting
```

The primary content for each route lives in its `page.tsx` file. Shared
navigation and footer components are in `app/components/site-chrome.tsx`, and
the visual system is defined in `app/globals.css`. Runtime code is grouped in
`lib/` by responsibility; database SQL stays in the root `supabase/` folder
instead of being mixed into runtime source code.

## Technology

- [Next.js](https://nextjs.org/) App Router
- [React](https://react.dev/)
- [TypeScript](https://www.typescriptlang.org/)
- [Tailwind CSS](https://tailwindcss.com/) v4 tooling, alongside the site's
  custom CSS

## Content and continuity

The site's setting follows the supplied starting-state reference. The opening
is a freeze-frame after Robert's death: the court treats Joffrey as heir,
Eddard Stark is Hand, Stannis is at Dragonstone, and the legitimacy dispute
has not yet been publicly resolved.

Later events are not presented as established history. Private intentions,
alliances, and character knowledge should remain uncertain unless the
reference establishes otherwise or events in the game reveal them. The
reference file is the source for setting details and continuity.

## Deployment

Build the site with `npm run build`, then run it with `npm run start`. The
project can also be deployed to a Next.js-compatible hosting provider. See the
[Next.js deployment documentation](https://nextjs.org/docs/app/building-your-application/deploying)
for available deployment options.
