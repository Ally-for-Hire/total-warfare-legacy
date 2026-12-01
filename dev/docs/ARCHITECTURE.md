# Architecture

How PB's parts fit together. Every file is listed with its own one-line description in
[REFERENCE.md](REFERENCE.md#modules) (generated; `dev/tools/check.py` keeps it current). The problem written down as maths,
with lower bounds per feature, is [MODEL.md](MODEL.md).

## Timers and hooks

PB runs on plain GMod timers and hooks, each in the file it belongs to:

1. **Timers**: periodic work is `timer.Create("PB_<Name>", seconds, 0, fn)`: commander, territory, HUD messages,
   infantry think, grief scan and others. Each starts by checking `pb_enabled`.
2. **Vehicles**: three timers over every vehicle (`Units.SlowAll`, `Units.FastAll`, `Units.DriveAll`, at the bottom
   of `sv_unit.lua`).
3. **Hooks**: the paste step is a `Tick` hook; everything that reacts uses GMod's own events (damage, spawns,
   removals).
4. **Jobs**: long work (navigation builds, path solves, warm-ups) is a coroutine resumed once a tick by its own
   `Tick` hook, which removes itself when the work ends (`PB.Job`, `sv_tick.lua`). `PB.Yield()` inside it pauses after
   2 ms in a tick.

An error in a timer or hook is reported by GMod and the next run goes on; a vehicle whose step errors five times
is removed. `sv_tick.lua` also measures the server's tick time for the menu and `pb_status`.

## A vehicle (`sv_unit.lua`)

One `Unit` drives one pasted ACF contraption through its All-In-One controller, in three lanes, each a timer over
every vehicle:

| Lane | Rate | What it does |
|---|---|---|
| Slow | 2 Hz | death and health checks, Sense (target choice), orders, stall classification, hull-down search |
| Fast | 10 Hz | turret aim (ComputeAim), fire checks (UpdateFire), guns, guidance, gear shifts |
| Drive | 15 Hz | pose, steering decision (Drive), AIO drivetrain |

Righting a flipped vehicle and the unseen rescue live in `sv_unit_rescue.lua` (Unit methods, loaded right after
`sv_unit.lua`). Ground height, water and nearest-human queries every vehicle file shares are in `sv_ground.lua`; render trim
(`pb_render_trim`) in `sv_unit_render.lua`; sight, target choice (Sense), fire checks,
ballistics, watching and overwatch in `sv_unit_sense.lua`; steering along the path (Unit:Drive, speed caps, input
holds) in `sv_unit_drive.lua`; orders, route choice and path requests (SetOrder, BeginReach, Repath) in
`sv_unit_route.lua`; hull-down and break contact in `sv_unit_tactics.lua`; out-of-the-fight checks, crew G-force
guard and the damage hooks in `sv_unit_health.lua`; stall causes (Classify), the drive self-test and the unstick ladder in
`sv_unit_stall.lua`; creation, activation and the per-dupe drive record (Units.Create, Unit:Activate, Units.Hull) in
`sv_unit_spawn.lua`. `sv_unit.lua` keeps the unit table, actions, the Slow/Fast/Drive steps, lifecycle and the lane timers. `Unit:Slow` is a list of
named sub-steps (SlowHealth, SlowRefresh, Sense, SlowRetreat, SelfTest, SlowStuck, SlowReach, SlowWatchdog, SlowProbe,
Classify, SlowCalm); each that can end the vehicle's turn returns true. Constants those files share with `sv_unit.lua` are in `Units.K`. Righting and rescue freeze and release the free parts through one helper
(`sv_carry.lua`: Begin, End, Free), which hands back only parts that were moving. AIO calls run behind a per-call breaker (`Unit:AIO`). "Who is near" questions go through one
spatial grid (`sv_grid.lua`). "What happened where" lives in one field of decaying weights on 256 u map cells, one
channel per kind of event (`sv_field.lua`, `PB.Field`: `Deposit` writes, `At`/`Read` read by position, so both route
planners and any other ground choice share it). The "trap" kind (a vehicle that drove somewhere and wedged for good)
is saved per map with the learners (`Adapt.Persist("Field")`), so routes and war placement avoid a known trap from
the first minute of the next session.

## Strategy

- **General** (`sv_general.lua`, dev/docs/GENERAL.md): one faction's plan in pure Lua (no engine calls; the toy war in
  `dev/tests/general_sim.lua` runs it): main effort, reserve, local defence, pressure, hunts, staging and assault waves,
  fallback, fire support, scouting, formations. Ground it paid for is read from the field (`PB.Field`).
- **Intel** (`sv_intel.lua`): each general's picture of the enemy in cost units, with contact memory.
- **Commander** (`sv_commander.lua`): per base; income, turns the general's plan into unit orders, buys vehicles.
- **Sectors** (`sv_sectors.lua`): the map as territory: cells over the nav graph, taken by presence with no enemy,
  held while nobody contests them, worth more for map objectives, buildings and high ground; each side's share of the
  worth is its income (`PB.BaseIncome`), drives the war's lead (`sv_war.lua`), the HUD and the war map. Its frontier
  (`PickRaid`, `PickPatrol`, `FrontierSpots`) gives spare squads guerrilla orders (`Inf.Guerrilla`) and the general's
  reserve its post (`W.Frontier`).
- **Regions** (`sv_regions.lua`): blocks of 3 x 3 cells, the objectives the generals plan over (`W.Zones` in
  `Intel.World`, each aimed at the cell that side takes next, `Region:AimFor`). Plain objects with the objective methods
  (`IsValid`, `GetPos`, `GetRadius`, `GetName`, `GetOwnerBase`, `GetContested`); hooks `PB_RegionTaken`, `PB_RegionLost`.
- **Assaults** (`sv_assault.lua`): the general's launched main body (`genResult.Assault`) as an announced event
  (`PB_AssaultLaunched`, `PB_AssaultEnded`); the region is worth `VALUE` to every general meanwhile, and gets a supply
  cache (`sv_drop.lua`).
- **Quota** (`sv_quota.lua`): the vehicle cap rules (own cap, the war-size global cap, an even share of it); the commander's
  purchases and the general's "at cap" both use `PB.Quota.AtCap`.
- **Adapt / Brain** (`sv_adapt.lua`, `sv_brain.lua`): choices learned from outcomes (routes, assault ratio,
  counters), saved per map.

## Infantry

Squads (`sv_infantry*.lua`) of HL2 NPCs or PB's own NextBot soldiers (`entities/pb_soldier.lua`,
`pb_infantry_engine 1`): escort wedges behind armour (screening ahead in close terrain), cover and shoot-and-scoot
against vehicles, anti-armour missiles PB guides (`sv_infantry_at.lua` fires, `sv_infantry_missile.lua` flies, `entities/pb_missile.lua`). Soldiers are warmed
up at map start so the first squad of a war costs nothing.

## Vehicles from dupe to battlefield

`sv_vehicles.lua` keeps the library (ACF's bundled public dupes, `sv_packs.lua`), decodes dupes once
(`sv_dupecodec.lua`) and warms their parts at map start. `sv_paste.lua` builds a vehicle over several ticks inside a
per-tick slice (constraints in `sv_paste_constraints.lua`), with one final tick that links everything; chips are
stripped (`sv_chips.lua`). The commander then hands the parts to a new `Unit`.

## The player side

`sv_war.lua` (one-click war, pending start, end, auto difficulty), `sv_war_place.lua` (where the war's bases
go), `sv_problems.lua` (the problem list with fix buttons), `sv_net.lua` + `sv_netcheck.lua` (one validated
menu protocol, rate-limited), `cl_menu.lua` (PB Command, drawn with `cl_style.lua`'s skin and widgets), `cl_hud.lua` (markers, scoreboard, kill feed, aggro
countdown, tactic labels), `sv_ambience.lua` / `cl_ambience.lua` (the distant war heard and seen),
`sv_factions.lua` (hostility, aggro, joining a side, sandbox tools kept off PB's entities), `sv_insert.lua` and
`sv_escort.lua` (players' own vehicles under PB's AI; escorts), `sv_grief.lua` (props boxing a base in),
`sv_persist.lua` (bases saved per map), `cl_territory.lua` (the cells and regions as the client
sees them: HUD, war map and menu read them).

## Safety and limits

Hostile input is assumed (PLAN Phase 6): net payloads validated, sandbox hands off PB entities, saves validated and
quarantined, outside-addon errors contained per call. War size (`sv_governor.lua`) sets the vehicle, soldier and squad
caps from the settings, the map's size and an event battle.

## Checking work

| Tool | What it proves |
|---|---|
| `python dev/tools/check.py` | the gate: every file compiles, a headless war under injected faults has no escaped error, menu protocol smoke + fuzz, addon.json, ship layout. `--internal`: plus the detailed headless suite (5 runs: a test leaking state into a seeded one fails only some), bench smoke, regression guard, generated files and naming |
| `luajit dev/tools/bench/pb_bench.lua` | PB's real code on a counting mock engine: calls, userdata, traces, time (`--calib` for real costs, `--allocprof` for per-method time and garbage) |
| `luajit dev/tools/bench/soak.lua`, `chaos.lua` | heap creep over simulated minutes; behaviour under engine faults |
| `PB_GEN_AB=<flags> luajit dev/tests/run_tests.lua` | general features A/B over many seeds from fresh learned state |
| `python dev/tools/live.py` | the owner's own game: live reports, probes (`pb_live_report`, `pb_debug_perf`, `pb_debug_alloc`), dev/docs/LIVE.md |

Adding to PB (hooks, tasks, behaviours, settings, text): [EXTENDING.md](EXTENDING.md).

Numbers and their history: [BENCH.md](BENCH.md), [PERF.md](PERF.md); the task queue: `dev/STATE.md`; the plan: `dev/PLAN.md`.
