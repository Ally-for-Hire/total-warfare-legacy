# Total Warfare redesign blueprint

A read-only architecture map and a phased redesign plan. Each step is small, reversible and gated by the
repo's checks. Paths are relative to the addon root.

## Verification status (read first)

The plan was written from file reads only; no command was run while writing it. Claims were then spot-checked
against the code:

| Claim | Status |
| --- | --- |
| Job budget is per job, not per tick (`sv_tick.lua`) | **Confirmed, fixed.** One `TW_Jobs` Tick hook now runs jobs in turn under one shared `JOB_MS`; test `dev/tests/job_budget_test.lua`. |
| Ways files are not in the loader | **Stale.** `sv_ways*.lua` are loaded after `sv_nav.lua`. |
| `addons/ACF-3` has no files | **Wrong.** It is a junction to `addons/_disabled/ACF-3`: the same code. `CLAUDE.md`'s path is right; open question 1 below is moot. |
| `ACF_PreExplodeAmmo` falsy result cancels the blast | Confirmed (`acf_ammo/modules/damage.lua:105-107`). |
| Several separate `ACF_OnDamageEntity` listeners | Confirmed (11 references in `lua/`). |
| `ARCHITECTURE.md` written in `PB.*` terms; `sv_scheduler.lua` cited but absent | Confirmed. |
| Director now exists | `sv_director.lua` (crows, smoulder, radio) predates this plan's Director contract; phase 5 should grow it into the deck shape below rather than start over. |

Everything else is unverified until its phase starts; open the cited source before relying on a line number.

## 1. Architecture as it is

### Shape
- About 42,400 Lua lines in about 159 files. One hand-ordered loader, `lua/autorun/tw_total_warfare.lua`: Shared,
  then about 115 Server files, then the Client files. Load order is load-bearing and is recorded in loader comments.
- One global `TW` table with per-file sub-tables (`TW.Memory`, `TW.Field`, `TW.Regions`, `TW.Expand`, `TW.Fort`,
  `TW.Emplace`, `TW.Events`, `TW.Ways`, `TW.Nav`, `TW.VNav`, `TW.Providers`, ...). Files are refresh-safe through the
  `TW.X = TW.X or {}` pattern. Realms are split by filename prefix, and the client reads snapshots only.

### Data flow
- **Clock:** about 75 named `timer.Create` timers, each re-checking `tw_enabled`, plus coroutine jobs (`TW.Job`/`TW.Yield`).
- **Server event bus:** 27 `TW_*` hooks, and this part is healthy. Main hooks and where they fire:
  - The `TW_NavReady` → `TW_SectorsBuilt` → `TW_SectorsStepped` chain.
  - `TW_RegionTaken/Lost`.
  - `TW_AssaultLaunched/Ended`.
  - `TW_PostFell`.
  - `TW_UnitReady/Died/Recycled`. `TW_UnitDied` has 17 listeners and is the de facto spine.
  - `TW_NPCKilled`.
  - `TW_SquadSpawned/Wiped/Comp`.
  - `TW_BaseChanged/Removed`.
  - `TW_DayEnded`.
  - `TW_LegionFielded`.
  - `TW_AT*`.
- **Net:** 12 names in `TW.Net` (`sh_config.lua`). Menu traffic is compressed JSON, validated by `TW.NetCheck`.
- **Side-channel state:**
  - Global2: assault, action, wrecks, drop, round.
  - NW2: `TW_Fort`, `TW_Mine`, `TW_Hulk`, `TW_Force`, titles, contracts, alarms and others.
- **Persistence:** everything lives under `data/tw_bases/`:

  | File | Holds |
  | --- | --- |
  | `maps/<map>.json` | bases only |
  | `maps/<map>_memory.json` | Battlefield Memory |
  | `adapt/<map>.json` | learned adaptation data |
  | `ways/<map>.txt` | the Ways graph cache |
  | vnav cache, campaign, ledger, arsenal, vehicles, factions, brain, debug | the rest of the world state |
- **Providers:** `TW.Providers.Register/Sum/First/Any/Collect/Merge` keeps the engine mod-agnostic, and
  `dev/tools/layers.py` enforces that.

### Tangles, ranked by cost
1. **Per-job budget** (fixed; see above).
2. **Five navigation structures:**
   - `TW.Nav`: navmesh, then `.ain`, then a traced grid.
   - `TW.VNav`: the vehicle column lattice.
   - `TW.Ways`: the soldier column lattice.
   - `TW.Graph` and `sv_route.lua`.
   - The NextBot path.

   VNav and Ways both build "columns of floors found by downward traces". Sectors sit on `TW.Nav`, so territory still
   inherits navmesh quality where a navmesh exists.
3. **Three owners of a dead vehicle**, coupled by one convar's timing:
   - `sv_unit.lua` removes the parts after `tw_wreck_time`.
   - `sv_drop.lua` holds them for salvage.
   - `sv_acf_memory.lua` schedules nested timers to read the rest pose and lay a hulk.
4. **Three "things a side builds" systems with no shared concept:** Expand (posts), Fort (cover, mines) and Emplace
   (nests), plus Supply.
   - All set the same `TW_Fort` NW2 flag.
   - Strike calls two separate `Wreck` functions.
   - None of it persists across a map change, which is the opposite of history.
5. **About ten ways to tell the player something:**
   - Chat: `TW.Notify` and its variants.
   - Radio: banter, barks, the region stinger, distant war.
   - Kill feed, memory toast, and the Global2 strings.

   Some text is hard-coded English outside `TW.L`. Announced happenings (offensive, last stand, rally, salvage,
   doctrine change) never reach the chronicle.
6. **Stale vocabulary:**
   - "zone" means region, in 438 occurrences.
   - "World" means four different things.
   - Timer `TW_WarDirector` is really auto-difficulty.
   - `sv_events.lua` holds three strategic states, not random events.
7. **Docs vs code:** `ARCHITECTURE.md` and `PLAN.md` still describe the PB era. Many files exceed the stated line target.
8. **Layer misfiles in `layers.py`** (the first two fixed by 0.3):
   - `sv_field`, `sv_ground` and `sv_vnav` are listed as `acf`, though they are terrain.
   - Unlisted files silently default to `engine`.
   - `sv_infantry_targets.lua` hooks an ACF event directly.
9. **God files:**
   - `cl_menu.lua` 1.4k lines; `sv_nav.lua` 1.25k; `sv_kit.lua`, `sv_unit.lua` about 1k each.
   - `sv_netcheck.lua` is a junk drawer: validation, placement, diagnosis, auto-difficulty and feed merging.
10. **Leftovers:**
    - `TW_ATOutcome/Ended/Damage/Kill` and `TW_SquadComp` are fired with no shipped listener.
    - `lua/tw/licenses.lua` is not loaded.

## 2. Target architecture

**Decision: layers by manifest now, folders last.** Do not move files yet: tests load files by path, and the tools
assume `lua/tw/`. Make one manifest of `{ layer, realm, file }` rows the source of truth; the loader iterates it and
`layers.py` parses it. The folder move becomes one scripted commit at the very end.

**Seven layers, one-way dependencies:**

| Layer | Contents |
| --- | --- |
| `ui` | client only |
| `story` | Memory, Director, Voice, ambience, banter, campaign chronicle |
| `war` | generals, intel, economy, assaults, works, strike, net |
| `soldier` (provider) | NextBot body, squads, infantry |
| `acf` (provider) | units, paste, every ACF/CFW call |
| `terrain` | nav, vnav, ways, graph, field, grid, ground, sectors, regions |
| `core` | config, tick and jobs, persist, migrate, brain |

The rules:
- `core` and `terrain` name no mod and no faction.
- Providers reach upward only through `TW.Providers` and `TW_*` hooks.
- `story` may read `war`. `war` reads `story` only through `TW.Field` and `TW.Director.Directive`.

### Public contracts

**`TW.Job` (core)**
- Shape: `TW.Job(name, fn)`, `TW.JobRunning(name)`, `TW.Yield()`.
- All jobs together use at most `TW.JOB_MS` a tick. This invariant is now implemented.

**`TW.Field` (terrain)**
- Shape: `Deposit`, `At`, `Pass`, `Walk`, `Key`, `LossOf`.
- New channel kind `old`: half-life 1,800 s, seeded from Memory at load.

**`TW.Regions` (terrain)**
- Shape: `R.At`, `R.OfCell`, plus the region methods.

**`TW.Ways` (terrain)**
- Shape: `Request`, `Follow`, `Nearest`, `Build`.
- Never throws into `BehaveUpdate`.
- `false` from `Follow` hands control back to the old steering.
- All disk input is bounded by `W.Decode`.

**`TW.Works` (war, new)**
- Shape:
  - `Works.Add(kind, ent, site, owner)`, where kind is `post`, `cover`, `mine` or `nest`.
  - `Works.Near(pos, radius, kind)`.
  - `Works.Wreck(pos, radius)`.
  - `Works.Clear()`.
- Fires `TW_WorkBuilt(work)` and `TW_WorkLost(work, why)`.
- Owns the `TW_Fort` flag. Has no timers.

**`TW.Memory` (story, extended)**
- Shape: `Record`, `Hulk`, `Scar`, `Enabled`, `Safe`, `SideName`, `Day`.
- New: `M.Mark(kind, pos, facts, life)`, a generic persistent trace whose two existing kinds are hulk and scar.
- Stays event-driven and capped. Every hook is wrapped in `M.Safe`.

**`TW.Tell` (story, new)**
- The one voice: records through `M.Record`, then speaks through `TW.Voice[kind]` (channel, `TW.L` key, colour).
- Holds each line until something changes.
- An unknown kind is recorded silently.

**`TW.Director` (story)**
- A deck of `{ Scope, Max, Rest, Want(ctx), Begin, Step, End }` entries.
- One `D.Think` timer.
- At most `D.MAX_LIVE` incidents live at once.
- `Want` is pure.
- Every incident ends by calling `TW.Tell`.
- `D.Directive` aliases the current `Ev.Directive`.

**Event bus additions (no others):**
- `TW_WorkBuilt` and `TW_WorkLost`.
- `TW_WreckCleared(unit, model, pos, ang)`.
- `TW_IncidentBegan` and `TW_IncidentEnded`.
- `TW_Told`.

**Net and save files:**
- Keep all net names. New marks ride inside the `tw_memory` snapshot; extend its round-trip test first.
- `maps/<map>_memory.json` gains optional `Marks`/`Ruins` arrays. `M.Clean` must accept their absence and drop
  malformed rows.

### ACF-3 API allow-list (verified in the ACF-3 source)

These are safe to build on:
- `ACF_PreExplodeAmmo(crate)` and `ACF_PreBurnAmmo(crate)`. A falsy result cancels the blast or burn, so TW
  listeners must return nothing.
- `crate:GetNWFloat("Cookoff")` and `crate.Burning`.
- `Contraption.ACF_LastDamageInflictor` and `Contraption.ACF_LastCost`. Both survive contraption splits.
- `ACF_OnDamageEntity`, `ACF_PreDamageEntity`, `ACF_OnPushEntity` and `ACF_PreFireWeapon`.
- `ACF_OnLaunchMissile`, `ACF_PreExplodeMissile` and `ACF_PreExplodeBaseplate`.

Do not use:
- `ACF_OnKillLogged`: it fires for player victims only.
- `ACF_PreBulletFlight`: it runs per bullet, a hot path.

Verify before first use:
- `ClientsideModel`, `ParticleEmitter`, `util.Effect` names, `sound.Play` and `DynamicLight`.
- `env_fire` keyvalues and the fog functions.
- The gravestone and rubble model paths.
- `func_useladder`.

## 3. The living-world spine

Four nouns:
1. **Trace**: something that happened at a place (a chronicle entry).
2. **Mark**: what a trace leaves, physical and capped. Kinds:
   - hulk;
   - scar;
   - ruin (a wrecked work);
   - smoulder;
   - marker (a grave or flag where a place earned its name).
3. **Place**: a region with heat and an earned name.
4. **Incident**: one bounded happening chosen by the Director, carried out by existing actors with existing orders,
   ending in a trace.

The flow runs from sources (hooks, ACF) through `TW.Tell` into Memory (chronicle, heat, names, marks, file) and out to
the readers:
- **Field:** persisted heat is re-deposited at load into the `old` channel, so planners avoid the corner where tanks
  burned last week from minute one. This is the cheapest real intelligence gain in the plan: history changes behaviour.
- **Director:** picks incidents by heat, quiet time, holder and player distance.
- **Banter:** its `{zone}` token uses the earned place name.
- **Client:** chronicle, toast, brackets, war map.
- **Campaign:** the day line.

Merges:
- `sv_events.lua` stays separate from the Director (owner decision): its three strategic states speak through `TW.Tell`.
- The assault supply drop becomes a deck entry.
- The two strike `Wreck` functions and the `TW_Fort` flag sites become `TW.Works`.
- Local `Say` wrappers become `TW.Tell`.
- The `ACF_OnDamageEntity` listeners become one dispatcher.

ACF connections:
- **Cook-off as theatre:** `ACF_PreBurnAmmo` starts a smoulder mark sized from `Cookoff`, and a short danger deposit
  makes nearby soldiers back away.
- **Derelicts:** a vehicle stopped by crew death is told as `derelict`, so it can be re-manned through salvage.
- **Debrief:** `ACF_LastCost` names the day's costliest loss.
- **Missile launches** feed the distant-war ambience.

Ways in the spine: breaching a window or a door on a path tells a `breach` trace, so stormed buildings show it.

First deck: smoulder, scavengers, convoy (an ambush when cut), marker. Then crows (now live), deserters, weather.

Budget:
- One `D.Think` every 5 s, `D.MAX_LIVE = 3`, no per-tick server work.
- Client effects only for the 8 nearest marks within 2,500 u, with pooled objects.

## 4. Migration plan

Every step: one file per save, the loader first for new files, then the check ladder.

| Code | Check |
| --- | --- |
| S | syntax |
| T | `dev/tests/run_tests.lua` |
| C | `check.py --internal` |
| G | regression guard |
| L | `layers.py` |
| W | headless swarm on gm_construct / gm_flatgrass |

**Phase 0: truth** (docs and tools only)
- 0.1 Fix `ARCHITECTURE.md` and `PLAN.md` (PB-era), and the loader comment on `sv_drop.lua`'s order.
- 0.2 Add `dev/docs/GLOSSARY.md` (cell, region, site, post, work, trace, mark, place, incident, terrain).
- 0.3 (done) In `layers.py`: add `terrain` and `story`, move `sv_field`/`sv_ground`/`sv_vnav` out of `acf`, and list
  every file explicitly. The baseline may only fall. `engine` keeps its name until the folder move.

**Phase 1: land what is in flight**
- 1.1 Shared job budget. **Done.**
- 1.2 Register Ways. **Done.** Still owed: swarm runs with `tw_ways 1` and with `tw_ways 0`, gated on stuck counts,
  errors and tick p99.
- 1.3 Ways bench: path requests per second and node count, recorded in `BENCH.md`. **Done** (`dev/tools/bench/ways_astar.lua`).
- 1.4 Hulks join route avoidance and sight blocking, the way cover does. **Done** (M.HulkBlocks).
- 1.5 **Done.** `LargestPart` skips `models/error.mdl` and non-prop classes. Generated plates are `starfall_prop` with the
  error model. Write the test first.
- 1.6 `TW_SquadWiped` records a `stand` trace. **Done** (garrison or ambush squads killed to the last man).

**Phase 2: one voice.** Add `sv_voice.lua` with `TW.Tell` and `TW.Voice`. Then migrate one file per step: events,
expand, assault, war comeback, drop, doctrine. Strings move to `TW.L`. **Done** (STATE rows 831, 832); a line marked
`Each` is a discrete happening that is never held; `voice_test` checks every literal `Tell("kind")` has a line.

**Phase 3: Works.**
- Add `sv_works.lua`, a registry with its own test.
- Fort, Emplace and Expand register their props and drop their own flag writes. Keep their internals as they are.
- Strike calls `Works.Wreck` once.
- Memory keeps `ruin` marks. Old save files must load unchanged; test this against a saved fixture.

**Done** (STATE row 833). Notes from building it:
- There is no `Works.Clear`. Removals already reach the registry through `EntityRemoved`, so nothing would call it.
- Ruins live in their own file, `sv_memory_ruins.lua`, so `sv_memory.lua` does not grow. They are an optional
  `Ruins` list in the save. The old-save fixture is `dev/tests/saves/memory_v1_bigcity.lua`, a real v1 file.
- Only a "wrecked" work leaves a ruin. Posts and mines have no wreck handler, so blasts never take them.

**Phase 4: one wreck lifecycle.**
- `unit.Wreck` is built once.
- `sv_drop.lua` reads it.
- `TW_WreckCleared` replaces Memory's nested timers. Capture the pose inside the hook, before the parts are removed.

**Phase 5: Director.**
- Grow `sv_director.lua` into the deck shape.
- `sv_events.lua` stays its own file (owner decision); `D.Directive` reads `Ev.Directive`.
- Memory seeds Field at load. Compare with the general-sim A/B.
- Add smoulder, scavengers and convoy as one incident per step.
- Client looks need the owner's screenshot.

**Phase 6: condensation** (optional, last)
- Rename zone to region, one file per step.
- Split `sv_netcheck.lua` and `cl_menu.lua`.
- One ACF damage dispatcher.
- Ways as the procedural `TW.Nav` source where there is no navmesh, then always.
- The folder move from the manifest.

## 5. Open questions for the owner

1. *(Moot; see the verification table.)*
2. Ways default: ship `tw_ways 1` after one swarm run, or wait for a live look? Keep the navmesh path as a permanent
   fallback?
3. Should hulks and ruins block vehicles physically, or use a debris collision group? Should a wrecked fort persist
   as rubble into the next war?
4. May the Director touch balance (a convoy that changes supply), or must incidents stay cosmetic?
5. Are client-only effects (crows, smoke, weather) acceptable at real coordinates with stock assets?
6. Is the folder layout a priority, or is a flat tree acceptable until phase 6?
