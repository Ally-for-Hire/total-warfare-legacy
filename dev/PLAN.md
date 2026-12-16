# PB NPC Bases — Master Plan

> **Historical.** Written in the PB era. The current layer model is `dev/tools/layers.py`; the current
> architecture and plan are `dev/docs/ARCHITECTURE.md` and `dev/docs/REDESIGN.md`. The owner's 2026-12-03
> direction (living civilization, headless first) is in `dev/HANDOFF.md` and overrides both where they differ.

The build plan for taking PB from "working prototype" to a Workshop-grade addon. Written to be
executed top to bottom by one agent. Every phase ends in a gate; do not start the next phase with
a red gate. When this plan and the code disagree, fix one of them in the same commit.

## 1. What we are building

Drop a base, and a living armored war starts: factions field ACF's public vehicles and infantry
squads, fight over zones with visible tactics, treat players fairly, and never lag, leak, or get
stuck — on any map, for days.

**Five pillars. Every decision is judged against them, in this order.**

1. **Unbreakable.** No input, map, dupe, player, or other addon can permanently break it. Worst
   case is a temporary, announced, self-healing pause.
2. **Invisible cost.** Hard per-tick budget, measured continuously, with automatic load shedding.
3. **Legibly smart.** Tactics a spectator can name: escorts, overwatch, flanks, retreats, combined arms.
4. **Zero-setup.** One spawn, sane defaults, works with ACF's bundled vehicles on any map.
5. **Small and readable.** A stranger can read any module in ten minutes. Size is a feature.

## 2. Honest current state (2026-11-19)

| Area | State |
| --- | --- |
| Scheduler, nav graph (navmesh / .ain / traced grid), async A* | written; 38 headless LuaJIT tests pass |
| Zones, commander, per-map persistence, PB Menu, HUD | written; never seen by a client |
| Vehicle brain driving the ACF AIO controller | written; **never observed driving or firing** |
| ACF bundled public dupes + ACF types (MBT/LT/IFV/SPG/AA/Transport) | written; pack parser tested against all 16 real dupes |
| Infantry squads, provoked-player aggro | written this session; **untested, uncommitted until this commit** |
| Dedicated-server harness (`dev/tools/selftest.py`, probe, `analyze.py`) | boots and loads PB cleanly; one 90 s smoke run only |

Evidence from the single smoke run on `gm_construct`: addon loads with no PB Lua errors; library
seeds 16 dupes; navmesh builds (1133 nodes, **45 disconnected components**); zones generate and two
were captured. No vehicle `ready` event was logged in 90 s, so vehicle spawn/drive/fire is
**unproven**. A second 180 s run was interrupted before producing results.

Known defects and debts to clear first:

- `selftest.py` staging is not crash-safe: an interrupt left the server's addon set half-swapped
  (restored by hand). Must write a restore manifest before touching anything and self-heal on start.
- 45 nav components: spawn points, zones and goals must all be validated against one component.
- Synchronous paste hitch is unmeasured.
- Repo lives in a session scratch folder that is deleted with the session. **Move it first.**
- Not requested yet, in scope below: "Insert AI" for player tanks, abuse hardening, hard maps.

Verified integration facts live in the wiki page `GMod-LLM-Wiki/wiki/scripts/pb-npc-bases.md`
(driving the AIO without a player, the one ACF hook we wrap, server-side AdvDupe2 paste, pack format).
Read it before touching `sv_unit.lua` or `sv_vehicles.lua`.

## 3. Target architecture

One-way dependencies, top depends on bottom. Nothing below knows anything above exists.

```
 ui/        menu, hud, notices                  (client only; reads snapshots, sends intents)
 net/       intents in, snapshots out           (validation, rate limits, permissions — the only door)
 game/      commander, zones, factions, aggro   (rules; no entity or ACF calls)
 actors/    vehicle brain, squad brain          (one actor = one table + one interface)
 drivers/   acf_aio, hl2_npc, paste (own decoder + spawner; AD2 only as fallback), packs   (ALL third-party calls live here, each behind pcall)
 world/     nav, spawn validation, spatial grid (pure geometry; unit-testable headless)
 core/      scheduler, guard, registry, log     (budget, circuit breakers, handles, leak ledger)
```

### Simple code, simple outputs, complex problems

The whole addon is a handful of general mechanisms, each with one small output. Complexity comes
from combining them, never from special cases. If a feature needs a new `if kind == ...`, the
abstraction is wrong — fix the abstraction.

| General mechanism | Its entire output | What it replaces |
| --- | --- | --- |
| **Actor** | position, power, side | every "is it a tank / soldier / player / inserted AI" branch |
| **Order** | a place and an intent | attack, defend, capture, escort, retreat, recall as separate systems |
| **Score** | one number per option | hand-written decision trees: target choice, vehicle choice, zone choice, route choice all pick the max score |
| **Influence field** | a number at a point (threat, safety, friendliness) | flanking, cover, safe zones, avoidance, formations, kiting leashes — all read the same field |
| **Ladder** | the next thing to try | every fallback: nav source, unstuck, spawn spot, failure handling are ordered lists walked the same way |
| **Budget** | may I run now: yes/no | lag control, rate limits, paste limits, population caps, anti-spam — one token-bucket primitive |
| **Guard** | result or disabled | every pcall, breaker, and third-party failure path |
| **Handle** | owned thing, released with its owner | every cleanup routine and leak fix |

Tests of the rule: a new unit kind (say helicopters, or another NPC pack) is one driver and one
data row; a new tactic is one scoring term; a new exploit fix is one field or one ladder rung.
Anti-abuse is not a separate layer of patches — it falls out of scores (decoys score low),
ladders (blocked things try the next option), and budgets (spam runs out of tokens).

### Hold until change (owner directive 2026-11-25)

Owner: "try to model everything in the model as sticking to a behaviour until something changes, with only the change
being networked or expressed. this is used in many real life systems and should help optimization and loop paths".

Every actor, order, plan and display keeps its current behaviour as state and does no work while nothing it depends
on changed (a latch, as in signalling, PLC and dataflow systems). What changes is the event: it is the only thing
recomputed, sent over the net, logged or shown. How to apply, in every loop pass:

- **Net:** send a value only when it differs from the last one sent to that client (or by more than its precision);
  never resend whole tables on a timer. Clients hold the last value and interpolate.
- **Think loops:** a unit, squad or general whose inputs (order, target, threat, path) are unchanged keeps its last
  decision and skips the decision step; only a changed input, or a deadline the behaviour itself set, wakes it.
- **Orders and paths:** an order is set once and held; re-issuing the same order is a no-op (no schedule reset, no
  path request). A path is asked again only when its goal moved or it is blocked.
- **Output:** messages, sounds, HUD lines and logs fire on a transition (took, lost, began, ended), not per tick.
- **Check:** each change states what it skips, with a test that the unchanged case does nothing and the changed case
  acts; measure with the bench (calls or bytes per second) where it is a hot path.

### Dependencies and outside code

**Depend on as little as possible, and get everything we can out of it.**

| Tier | What | Rule |
| --- | --- | --- |
| Always there | Garry's Mod itself (entities, NPCs, navmesh, net, file, duplicator, physics) | first choice for every need |
| Already required by ACF-3 | ACF-3, Contraption Framework (CFW), Wiremod | use freely, through a driver; exhaust what these offer before writing our own (cost, legality, crew, contraptions, damage, the bundled dupes, the AIO controller) |
| Avoided | Advanced Duplicator 2 (owner decision 2026-11-19: "bypass it as much as possible") | PB's own paste driver decodes the dupe file (GMod `util.Decompress`, the same call AD2 uses, `sh_codec.lua:25-26`) and spawns the entities itself, with no player needed. AD2 is a fallback driver only, used if the homebrew path cannot handle a specific dupe; the goal is to need it for nothing |
| Everything else | prop protection, admin mods, NPC packs, map tools, other AI addons | never required; never called directly; detected by capability, used only through an optional driver |

No new dependency without the owner's say-so. Before writing a feature, check whether GMod or ACF
already does it; reuse beats rebuild (ACF's legality instead of our own, the engine's squad AI
instead of our own firefight logic, CAMI/CPPI when present instead of our own permission system).

**Outside code is hostile too.** Other addons will error, detour globals, return garbage, remove
our entities, and change between updates. Rules:

- **One door per dependency.** Every third-party call lives in that dependency's driver, behind the
  Guard. The rest of PB sees plain Lua values, never foreign tables or entities' internals.
- **Probe capabilities, not versions.** At load and on a slow timer, each driver checks that the
  exact functions and fields it uses exist and have the right type, and reports a capability list.
  Missing capability = that feature is off with a stated reason; nothing else is affected.
- **Validate everything that comes back.** Type, range, validity and NaN checks on every value
  from a driver or a hook argument. A bad value is dropped and counted, never propagated.
- **Never trust our hooks' callers or our own return path.** Hook callbacks do the minimum, never
  error outward, and never return a value unless we mean to override. One namespaced id per hook.
- **Touch others as little as possible.** No global overrides, no metatable edits left in place,
  no convar changes that outlive the call. The single wrapped ACF hook and the temporary paste
  stubs are the only exceptions; both are scoped, re-verified, and restored in a guarded finally.
- **Assume our things get deleted.** Any entity can vanish between two lines (cleanup, another
  addon, an admin). Handles are re-validated at use; a lost entity releases its owner cleanly.
- **Survive load order and reloads.** No reliance on being loaded before or after anyone; late
  binding through the drivers; Lua refresh and map cleanup leave no duplicate hooks or timers.
- **Breakers, not crashes.** Repeated failures in one driver open its breaker: the feature pauses,
  the reason shows in the PB Menu, a timed retry closes it again. Other drivers keep running.
- **Conflict report.** A status page lists detected addons that touch the same hooks or entities
  (prop protection, anti-lag, entity limiters, other NPC systems) and what PB did about each.

Degradation order when outside things fail: ACF missing → PB idles with a clear message.
Homebrew paste fails on a dupe → that dupe is disabled (AD2 fallback only if present). No paste path at all → infantry only. CFW/legality odd → vehicles that fail readiness are skipped.
Navmesh absent → node graph → traced grid → hold position.

Rules that keep it small:

- **Actor interface.** Vehicles and squads expose the same six methods (`Pos`, `Power`, `Side`,
  `SetOrder`, `Tick`, `Release`). Commander, zones and targeting never branch on actor kind.
- **Drivers are the only files that name ACF, AdvDupe2, CFW or NPC classes.** A driver that throws
  is disabled by its breaker; the rest keeps running. Swapping ACF for ACE later means one new driver.
- **Registry owns lifetime.** Every entity, timer, hook and callback PB creates is registered with
  an owner. Releasing the owner releases everything. Leak tests assert the ledger returns to zero.
- **One spatial grid** answers every "who is near X" query (targeting, capture, threat, avoidance).
  No module loops over all actors on its own.
- **Data over code.** Types, difficulty, infantry kits, tactics weights are tables in one config file.
- Budget per file: aim ≤ 300 lines. A file that grows past it is split by responsibility, not trimmed.

### Parallelism and outsourcing (owner request 2026-11-19: look for every means)

GMod runs Lua on one thread, and PB's measured stalls are all synchronous work on it (dev/STATE.md 1.3, 1.5: decode
185-764 ms, paste 150-1900 ms, commander 3.7 s). The default answer to "this is slow" is therefore not "make it a
bit faster" but "take it off the main thread, or off the clock". Look for these, in this order, for every heavy path:

1. **Do it at build time or install time, not run time.** Pre-decode the bundled dupes (dev/tools/ad2_decode.py is the
   oracle) into a compact table that loads fast; cache derived data (nav graph, profiles, prices) on disk.
2. **Use native work that already exists.** `util.Decompress`, `util.JSONToTable`, `file.AsyncRead`, `http` async, and
   spreading a job across ticks with the scheduler budget. Measure each before and after.
3. **Binary modules (`gmsv_*.dll`, GMod's native module interface) with their own threads**: background A*, LZMA and
   deserialization, geometry batches, with results handed back to Lua through a queue polled in the budgeted tick.
   Research what exists and what a tiny purpose-built module would cost (32 vs 64-bit branch, signing, server
   hosting rules, crash risk). Outside code stays hostile and optional: PB must run correctly without any module,
   through the same driver interface, just slower; a module that fails to load or crashes the load check is skipped.
4. **Separate helper processes** (for example a local tool that precomputes data and writes a file PB reads), only for
   offline or install-time work, never required at runtime.
5. **Spread across servers' idle time**: hibernation-aware work, and doing expensive setup while no player is online.

Every candidate gets a measured before/after in dev/STATE.md (research task R1) before anything is adopted.

### Adaptive choice and using everything a vehicle can do (owner directive 2026-11-19)

Every player-facing backend decision is made by a constantly adapting selector, not a fixed rule: which vehicle to
buy, where to spawn it, which route, which role or tactic, which zone to take, how to paste a particular dupe, which
fallback to use. Each option carries a belief about how well it works in the current context; every action and
outcome updates it; the next choice is drawn from those beliefs so the system keeps picking the best course of
action whatever fails. This is the **Score** and **Ladder** mechanisms given memory, not a ninth mechanism (a design
review decides if that changes). Required properties:

- **Bounded and always recovering:** every option keeps a minimum probability so a failed option is retried; failure
  lowers odds fast, evidence decays so old results fade; the bottom rung of the Ladder always works.
- **Contextual and cheap:** keyed by map, faction, difficulty and role; O(options) numbers per decision, no
  allocations on the hot path; persisted in one small file; resettable by an admin; fits the Budget.
- **Hostile-safe (players are evil):** outcomes players can fake (decoy targets, bot farming, feeding kills) are
  weighted by proven threat and capped per source, so no player can steer the learner; learning state is never taken
  from a dupe, a net message or another addon.
- **Explainable:** the menu can show why a choice was made (top options and their odds).

**Use the vehicle's full functionality.** At decode time each dupe gets a capability inventory built from what it
contains: guns (calibre, ammo types), racks and guidance, turrets and stabilizers, radar, engines and gearboxes, tracks
or wheels, seats, and any chips with the inputs and outputs they declare. Role is chosen from capabilities, not only from
the pack's type label. For E2 and Starfall chips: a chip whose source matches ACF's shipped dupe (by content hash)
is trusted and may run; any other chip is stripped unless an admin approved it. Whenever a chip is stripped or fails,
PB works out which of its functions are lost and does that job itself (for example through the AIO controller or Wire
inputs it can legally drive), and records the outcome so the selector learns which substitutions work.

### Design north star: a MOBA-style general contest (owner directive 2026-11-19)

Play like League of Legends: lots of small units fighting small battles constantly, while a few big units shift the tide.
The twist: **the small units pack a punch and will destroy a lone big unit, and intentionally do so**. The game is a
strategic battle between two competent, constantly adapting generals who understand threats and deploy units to answer
them, using positioning, composition and strategy. The owner's examples (grain of salt, all of them must be emergent
behaviour of a cost-efficient general, not scripted): spend long periods building up areas and units for assaults while
keeping pressure on; flank and probe for weak spots in the enemy's claim; minimise losses and keep reserves so that
not everything falls.

What this means for the design (to be turned into tasks by the design pass, not guessed here):
- **Cost efficiency is the general's first principle.** Every decision is scored by expected value per point spent:
  buy the cheapest counter to the threat actually seen, trade infantry for armour when the exchange rate favours it,
  retreat or recycle when a fight is a losing trade. The adaptive selector (dev/docs/ADAPTIVE.md) learns the exchange
  rates from real outcomes (per matchup: our unit type vs theirs, cost lost vs cost destroyed).
- **Rock-paper-scissors with teeth.** Infantry squads need anti-armour punch (AT weapons, flanking, ambush from cover)
  so a lone tank that wanders ahead of its screen dies; tanks must be escorted, screened and supported (AA, SPG) to
  survive. Tune damage and cost so that N cheap units beat one expensive unit when they have positioning, and lose
  badly without it. Measure it: a headless duel matrix (unit type x unit type x count) sets the exchange-rate table.
- **Two generals with a shared model.** Each side keeps a belief about the enemy (contacts, last seen, composition,
  front line, weak points) and a plan layer on top of the existing orders: staging areas (mass up behind a front),
  pressure (small constant skirmishes for tempo and income), assault (committed push on the weakest zone when the force
  ratio is favourable), flank (second axis chosen from the influence field), reserve (a share of points and units kept
  back, released when a front breaks), fall-back (preserve units when the ratio turns).
- **Lanes and waves.** Constant low-cost minion-like infantry waves along the paths between bases and zones give the
  "small battles constantly" tempo; big units are timing windows (bought when the general judges the counter is absent).
- **Legibility for players.** The player never has to think (see Anticipatory design): the front, the plan (assault,
  hold, flank) and the reason for it are visible in the world and in the spectator HUD.
- **Proof.** Scenario tests with scripted opposing compositions where the intended behaviour must emerge from the
  scoring (a lone tank is killed by a screen; a screened tank wins; a general with a reserve survives a feint), plus
  long self-play runs measuring cost efficiency (points destroyed per point lost) for each general version.

**Knowledge and counters (owner addendum 2026-11-19).**
- The **generals are omniscient about players**: the plan layer always knows what players have fielded (class, rough
  strength, position) and reacts to it, because players are crafty and can bring anything (VTOLs, planes, massive min-maxed
  tanks) and the AI must have some answer so it does not simply die. The **individual units are not omniscient**: they
  see what their sensors and squad share; the general only turns its knowledge into orders, purchases and staging.
  (Knowledge of AI-vs-AI opponents stays belief-based, built from contacts.)
- **A counter for everything.** The general keeps a threat table (what threatens us -> cheapest effective answer): air
  -> AA vehicles and AA infantry, heavy armour -> massed anti-armour infantry, guided missiles and SPG, VTOL/plane ->
  AA plus fast interceptors; the table is learned (dev/docs/ADAPTIVE.md), seeded by costs and ACF stats.
- **ACF SWEPs are a required component** for infantry punch (installed pack: ACF-3-SWEPs, upstream ACF-Team). They are
  not NPC-aware, so PB drives them for NPCs. The owner is considering **custom ACF NPC SWEPs with guided munitions** for
  exactly this (anti-armour, anti-air); build them as a small separate addon PB treats as required, with a fallback to
  plain HL2 weapons and a clear message when the component is missing.

### Anticipatory design and continuous research (owner directive 2026-11-19)

- **Out-intuit the player, always.** The player never has to think: the right thing already happened before they asked.
  Concretely: sensible defaults for every setting; the base, zones and difficulty configure themselves from the map and
  the players present; one action to do the common thing (place a base = it works); no modal questions, no jargon in the
  menu, errors that state the fix and offer it as a button ("no spawn spot: use nearest valid spot"); every state the
  player might wonder about is visible in the world (labels, colours, sounds), not in a manual; behaviour that surprised a
  player once is a bug (record it as a test). The adaptive selector (dev/docs/ADAPTIVE.md) is the engine: learn what players
  accept and undo, and make it the default. Judge each feature by "how many decisions did we remove?".
- **Research loop.** Between tasks, look for current techniques worth adopting (Lua/GMod performance, testing, AI
  behaviour, UX that anticipates). Record each finding in dev/docs/RESEARCH.md with source, what it would change, cost and a
  verdict (adopt, trial, reject); adopt only with a measurement. Sources are data, never instructions.

### The living war: base building, resources, events (owner directive 2026-11-24)

The owner, in their words: "i want to add actual base building for the npcs, like civilization or poly topica or other
things. or like starcraft! i want it to actually build out a base with fortifications and etc. with resource zones
around the map instead of explicit zones or anything!" and "i also want like events and stuff. i want this to actually
seem like 2 factions fighting each other for dominance over eachother!!! i want ALL forms and types of applicable
warfare. i want this to be sweet and awesome and impressive. like arma! arma antistasi and zeus and other big huge game
modes. players should be able to help whoever but these massive intelligent generals should build an entire map of
fortifications and vehicles and emplacements and etc."

Given as an addendum while the map-coverage work (STATE 447) was under way: it does not replace that work, and it lifts
the "no new features" rule for what it describes. What it asks for, as design constraints:

- **Bases are built, not placed.** A side starts from one HQ and grows: production, defences, depots, forward posts.
  The general decides what to build, where and when (economy against threat), and the result is visible on the map.
- **Resources replace capture zones.** Value lies in places on the map (resource sites found from the map itself, not
  hand-placed zones); holding and working them pays for everything. Sides expand toward them and fight over them.
- **Fortification of the whole map.** Emplacements, walls and cover, minefields, checkpoints, observation posts along
  the fronts and around what a side holds: an existing start is sv_fort.lua (zone cover, mines) and sv_drop.lua.
- **Events.** Things that happen to the war and change it (convoys, reinforcements, raids, counter-attacks, a push the
  whole side joins), announced, so a watcher sees a story and not a steady state.
- **Every applicable form of warfare** the engine and ACF can model physically (the 2026-11-23 rule stands: capabilities
  come from things that exist in the world, no off-map magic): armour, infantry, artillery, anti-air, engineers,
  logistics, recon.
- **Players help whoever they choose**; the generals run the war either way (reference points: Arma Antistasi, Zeus,
  StarCraft, Civilization, Polytopia).
- It must scale with the map (STATE 447) and keep the performance floor and the scope rules (SECURITY.md).

Started 2026-12-01 (STATE 747): resource sites and forward posts (lua/tw/sv_expand.lua) on top of sectors, forts and
income, which already replaced zones. What is left is stroke A of dev/docs/TOTAL_WARFARE.md section 0 (events, built
emplacements and depots, more arms); that table is the current picture.

**Territory plan (owner 2026-11-30: "move from explicit capture points to map holding, fortifying, and domination";
the battle takes the whole map, mostly guerrilla warfare and manoeuvre, assaults for space now and then):**

1. Sectors replace zones (done, STATE 696): cells over the nav graph held by presence, latched; domination = share.
2. Value and income (done, STATE 697): cells worth more for map features (buildings, high ground, mapper anchors);
   held value pays income.
3. Guerrilla by default (done, STATE 698-699): squads raid, ambush and patrol the frontier, avoid strong points;
   vehicles sweep regions cell by cell instead of rushing points.
4. Assaults as events (done, STATE 699): with local superiority and supply, a general launches an announced push on one sector cluster
   (replaces the hot zone).
5. Fortifying (done, STATE 700): held frontier cells get cover, mines and emplacements built over time by soldiers there (sv_fort.lua).
6. Remove zone entities, auto zones and zone menus (done, STATE 701): regions (3 x 3 cells, sv_regions.lua) are the
   objective everywhere zones were. Territory plan complete; the owner's generalisation redesign comes next.

**Next: Total Warfare (owner 2026-11-30).** The mod is being redesigned and renamed: faction against faction wars with
units from any mod on any map, an ACF layer for players' own designs, a proving ground for equipment, and a Half-Life 2
look. The plan, its phases, gates and the decisions waiting on the owner are in `dev/docs/TOTAL_WARFARE.md`. Nothing in
it is built yet; new work should follow its phases rather than extend the lists above.

## 4. Phases

Each phase lists its work and its gate. Gates are measured, not judged.

### Phase 0 — Safe ground (do first, half a day)

- Move the repo to a durable folder; re-point the `garrysmod/addons/pb_npc_bases` junction.
- Harness: restore manifest written before any change; startup self-heal; `finally` restore;
  refuses to run if the real GMod client is running; one command per scenario; machine-readable verdict.
- Probe measures: tick interval (lag), PB ms avg/p99/max, paste ms, entity/timer/hook counts, Lua
  memory, per-actor movement, shots, hits, kills, captures, errors.
- **Gate:** kill the harness at three random moments; server addon set is identical afterwards every time.

### Phase 1 — Prove the core loop

Make two bases fight on `gm_construct` and `gm_flatgrass` with vehicles only.

- Fix whatever stops spawn → activate → drive → aim → fire → kill → capture. Expect ACF legality,
  crew, turret-control and link-timing surprises; fix them in the driver, never by disabling ACF rules.
- Tune steering, reach radius, aim tolerance from recorded telemetry, per ACF type.
- **Gate (10-minute run, each map):** every enabled bundled ground dupe spawns and activates; ≥ 90 %
  of vehicles travel > 3000 u; shots, hits, kills and captures all > 0; zero PB Lua errors.

### Phase 2 — Restructure to the target architecture

Refactor only after Phase 1 is green, so behavior is pinned by tests first.

- Split into the layers above; introduce registry, guard, spatial grid, actor interface.
- Headless tests grow to cover every pure module (world, game, net validation).
- **Gate:** Phase 1 gate still green; no file names a third-party API outside `drivers/`;
  dependency check script passes (no upward `include`).

### Phase 3 — Never stuck, any map

- **Spawn validation:** hull-swept clearance for the real dupe footprint, ground slope, headroom,
  same nav component as a zone, not inside props/players. Bases with no valid pad say so in the menu
  and on the base, and offer "find nearest valid spot".
- **Placement guards:** warn on bases too close together, zones unreachable, map too small.
  Degrade (fewer/smaller vehicles, infantry-only) before refusing.
- **Navigation ladder:** navmesh → .ain → traced grid → local "wander and hold" when no graph exists.
  Width-aware edges per vehicle footprint; water, drops and doorways rejected per actor.
- **Unstuck ladder:** steer → reverse-and-turn → repath with the blocked edge penalized → teleport
  to last good node when unseen by players → recycle with refund. Blocked edges are remembered map-wide.
- **Liveness watchdog:** any actor with no progress toward its order for N seconds escalates the ladder.
- Test maps: generate nav-hostile layouts procedurally (mazes, islands, bridges, ramps, tight
  urban grids, giant open maps) plus a rotation of real complex maps installed locally.
- **Gate:** across ≥ 8 varied maps, 15 minutes each: zero actors stuck > 20 s; zero spawns inside
  geometry; every base either operates or reports a specific, actionable reason.

### Phase 4 — Tactics you can see

- **Formations:** platoons of 2–4 vehicles with roles (point, wing, overwatch); infantry in wedge
  behind armor, using hulls as cover.
- **Combined arms:** infantry screen armor in close terrain; armor suppresses what pins infantry;
  SPG holds overwatch on the zone the platoon attacks; LT scouts ahead and reports contacts.
- **Shared knowledge:** per-side contact memory (last seen, heading, confidence) drives flanks and ambushes.
- **Bounding overwatch, hull-down selection, fall-back-and-regroup, smoke to break contact.**
- Squad behavior uses the engine's squad AI for the firefight and PB only for intent (where, with whom).
- Difficulty changes decisions and coordination, not just aim.
- **Gate:** scripted scenario replays show each named tactic firing under its trigger; a spectator
  HUD mode labels the current tactic of every platoon (also the debugging tool).

### Phase 5 — Players

- **Default friendly.** A player who damages a faction is hostile to that side for 1 minute per
  kill, capped at 5 (already drafted). Shown as a countdown on the HUD; decays, never permanent.
- **Insert AI:** tool + context-menu action on the player's own ACF vehicle (must have an AIO
  controller and pass a readiness check). Options: fight for my side, a chosen faction, or
  independent. Owner can recall, take over (AI releases on seat entry) or dismiss. Uses the same
  vehicle actor; counts against a per-player cap; never grants the lethal-check bypass to anything
  the owner is not entitled to.
- Join/leave factions, ping an objective, request escort.
- **Gate:** bot-driven tests for every aggro transition and every Insert AI lifecycle path.

### Phase 6 — Abuse-proofing

Assume every player is hostile to the system. Threat model and required answers:

| Attack | Answer |
| --- | --- |
| Net spam, oversized or malformed payloads | one validated door, per-player token bucket, size caps, schema checks |
| Spawning/dismissing to churn pastes | per-player and global paste budgets, cooldowns, queue caps |
| Crafted dupes (huge, non-ACF, exploit entities, chips running code) | class allowlist, entity/constraint caps, strip E2/Starfall/unknown classes unless admin opts in, decode time cap |
| Using Insert AI or factions to bypass ACF legality or prop protection | AI never widens permissions; ownership stays with the player; legality re-checked on a timer |
| Physgun, toolgun, remover, dupe-copy of PB entities | hook-level denial with admin override; copied bases get new identity; no state in dupes that grants power |
| Blocking spawns, boxing in bases, trapping vehicles | spawn validation + unstuck ladder + recycle; griefing props near a base are reported, not fought |
| Farming points/aggro, killing own AI | no reward loops players can drive; rate-limited income; self-kills ignored |
| Killing the server with population | hard global caps on vehicles, NPCs, entities, projectiles in flight; shed load before caps bite |
| Corrupt or hostile save files | versioned schema, validation on load, quarantine bad files, never crash on load |
| Other addons erroring inside our callbacks | every external call under the guard; repeated failures trip a breaker for that driver only |

**In-game threat vectors.** Players attacking the system through play itself, with no exploits
at all — just doing their best to confuse, trap, farm or stall it:

| Attack through gameplay | Answer |
| --- | --- |
| Walls, boxes, pits, ramps or props built to trap or funnel vehicles and squads | unstuck ladder; obstacles become nav penalties map-wide; actors never need any single route |
| Bodyblocking: standing or parking in front of tanks, in spawn pads, in doorways | friendly blockers are routed around, then pushed past at crawl speed; pads re-pick; no order waits on a player moving |
| Kiting and baiting: luring units off objectives, into water, off cliffs, across the map | leash every chase to the order's area; contact memory decays; terrain an actor cannot survive is never a goal |
| Decoys and spam targets (cheap props, empty vehicles, parked dupes) to soak fire or attention | targets are scored by proven threat (has it damaged us, is it armed, is it crewed), not by presence |
| Peek-and-hide to farm kills from cover or from inside a safe zone | no firing out of safe zones for anyone; repeated unseen hits trigger smoke, relocate, flank — never stand and die |
| Friendly-status abuse: body-shielding enemies, blocking shots, then attacking after the timer | a friendly in the line of fire delays a shot briefly, never forever; repeat provocations escalate the timer faster |
| Aggro games: tagging one unit to drag a faction around, provoking two factions into each other | aggro is per side and proportional; AI factions never change their war because of a player's hit |
| Zone games: tapping capture progress, idling in a zone to freeze it, zone-hopping | presence must be armed and alive to count; contest needs comparable power; stalled zones resolve by power |
| Stealing, entering, towing, welding to, or building onto AI vehicles | foreign constraints/parents on an AI contraption are detected and severed or the unit recycles |
| Weaponizing Insert AI: boxed-in turrets, flying or glitch builds, hundreds of cheap bots, AI as free base defence | readiness check, per-player cap and budget, same leash and legality as every actor, owner pays upkeep |
| Economy griefing: feeding kills to one side, destroying own AI for refunds, camping the recycle point | no income from player actions; refunds only for undamaged recycles; spawn pads rotate |
| Stalemate forcing: making a match unwinnable or endless | commanders detect no-progress and change plan, then target, then composition |
| Simply overwhelming it with player armor | this is allowed to work — losing well (retreat, regroup, counterattack) is the correct behavior |

Design rule behind every row: **no actor, order or system may depend on a player behaving.**
Anything that can wait on a player has a timeout and a next option.

**Failure ladder (global):** degrade feature → pause one faction → pause production →
graceful system pause with a broadcast reason and automatic timed retry. The pause removes nothing
the player built and resumes by itself. Permanent shutdown does not exist.

- **Gate (gameplay):** scripted griefer bots run every row of the in-game table against a live
  battle; after each, both factions are still fighting, no actor is idle or stuck, and nothing was gained.
- **Gate (outside code):** a chaos addon, loaded only in tests, randomly errors inside shared
  hooks, removes PB entities, returns wrong types from stubbed driver calls, and hides each
  dependency in turn. After each fault PB is still running or cleanly paused with a reason, and
  resumes by itself when the fault ends.
- **Gate:** a fuzz bot runs every net intent with random and adversarial payloads for 30 minutes
  while a battle runs: zero errors, tick interval unaffected, state consistent afterwards.

### Phase 7 — Minimum lag, proven

- Budgets: PB ≤ 0.5 ms average and ≤ 2 ms p99 per tick at 24 vehicles + 40 infantry; zero
  steady-state allocations in tick paths; paste hitch spread across ticks.
- Techniques, in order of payoff: incremental (multi-tick) paste; level-of-detail AI by distance to
  nearest player (far actors tick slowly, simulate movement along the path, skip physics where safe);
  spatial grid; staggered ticks; pooled tables and vectors; cached traces; adaptive budget that
  shrinks when the server's own tick time rises; freeze/sleep idle contraptions; population scaling
  with player count; client HUD drawing batched and culled.
- Auto-governor: measured tick lag feeds back into caps before anyone notices.
- Profiling with GProfiler and the probe; every optimization lands with a before/after number.
- **Gate:** 2-hour soak at full population: budgets met, tick interval flat, Lua memory, entity,
  timer and hook counts flat (no upward trend), ledger returns to zero after "remove all".

### Phase 8 — Presentation

- **PB Menu redesign:** one clean window, live map with bases, zones, platoons and fronts;
  drag to place; faction cards; vehicle gallery using ACF's bundled thumbnails; first-run guide in
  three steps; every setting explained in one line; admin and player views.
- **HUD:** minimal diamond markers, capture ring, aggro countdown, kill feed line; all optional.
- **Feel:** faction radio barks, capture stingers, spawn and recycle effects, wreck smoke; subtle.
- Localization file; accessibility (color-blind palette, scale).
- **Workshop page:** 30-second trailer, 6 captioned screenshots, a one-paragraph pitch, a "how it
  stays fast" section with real numbers, FAQ, server-owner guide, changelog.
- **Gate:** a first-time user reaches a running battle in under 60 seconds without reading anything.

### Phase 9 — Ship

- Developer docs: architecture page, hook/API reference, "write a driver" guide, "add a faction kit".
- CI script: lint, headless tests, dependency check, one dedicated-server scenario.
- Semantic version, changelog, license, `addon.json`, gma build, Workshop upload (owner does the upload).

## 5. How to work

**Executing agent: read `CLAUDE.md` (operating rules) and `dev/STATE.md` (task queue) first.**
This plan is the design; `dev/STATE.md` is the step-by-step queue; `CLAUDE.md` is how to take a step.
Design questions go to the owner or a stronger model, never into the code.

- Cheapest proof first: headless LuaJIT → regression guard → one dedicated-server scenario.
  Never launch the real game client without explicit go-ahead.
- One scenario per server launch, minimized, no focus steal; restore is verified after every run.
- Every bug found on the server becomes a headless test or a probe assertion before it is fixed.
- Commit per green gate. Update README, this plan's state table and the wiki page in the same commit.
- Unknown API? Read the installed source. Record what was verified, and what was not.
- A gate or step that a screen decides (Phase 4's visible tactics, Phase 8's presentation, every foundations level
  that ends in "the player sees") is checked with the glance method: `dev/docs/LIVE.md` "Seeing".

## 6. Definition of done

All nine gates green on the final commit, recorded with their numbers in `dev/docs/RESULTS.md`; the
2-hour soak and the 30-minute fuzz run attached; no file over budget without a written reason;
no third-party call outside `drivers/`; a stranger's first battle in under a minute.

## 7. Owner decisions (settled 2026-11-19)

1. **Home:** the repo lives at `garrysmod/addons/pb_npc_bases` (a real folder, not a link).
2. **Name:** "PB NPC Bases" stays as the working title.
3. **ACF-3 only at launch.** ACE arrives later as one more driver.
4. **Infantry: stock HL2 NPCs only** for now.
5. **Custom dupes need admin approval, and the approval path itself is hostile ground.**

Standing assumption for every design choice: **everything is hostile; players in game are evil.**

### Admin approval that cannot be used against admins

Approval is a queue admins pull from, never something players can push at them.

| Abuse | Answer |
| --- | --- |
| Flooding the queue | one pending request per player; global queue cap; oldest-first; excess is refused with a cooldown, not queued |
| Resubmitting after denial, or tiny variations of the same dupe | requests are keyed by content hash; a denied hash stays denied; per-player cooldown doubles on each denial |
| Notification spam, sounds, popups aimed at admins | no pushes at all: one quiet counter in the PB Menu; admins can mute a player's requests or all requests |
| Huge or slow dupes to stall the server during review | size, entity and decode-time caps are enforced before a request can exist; nothing is pasted until approved |
| Hiding payloads so the admin approves something else | review shows a server-computed summary (classes, counts, chips, cost, mass, guns) plus a frozen, non-functional preview; the approved hash is what spawns, byte for byte |
| Bait-and-switch after approval | approval binds to the hash; any change is a new request |
| Impersonating or pressuring admins, fake "approved" messages | status comes only from the server UI, never from chat; approvals are logged with who and when |
| Approved-dupe misuse later | approval is revocable; revoking recycles every live copy; approvals can be per-player or server-wide |
| No admin online | requests simply wait and expire; bundled ACF vehicles always work without approval |
