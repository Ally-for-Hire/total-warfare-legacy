# Architecture

How TW's parts fit together. Every file is listed with its own one-line description in
[REFERENCE.md](REFERENCE.md#modules) (generated; `dev/tools/check.py` keeps it current). The problem written down as maths,
with lower bounds per feature, is [MODEL.md](MODEL.md).

The foundations the redesign is rebuilt on, one level at a time for all eight pillars (the engine gives -> TW knows ->
the rule -> the world does -> the player sees), are in [FOUNDATIONS.md](../FOUNDATIONS.md): `sv_truth.lua` (level 1),
`sv_know.lua` and `cl_know.lua` (level 2), `sv_rules.lua` (level 3, decides only), `sv_apply.lua` (level 4: names where each decision is applied).

## Timers and hooks

TW runs on plain GMod timers and hooks, each in the file it belongs to:

1. **Timers**: periodic work is `TW.Every("TW_<Name>", seconds, fn)` (`sh_common.lua`), which runs only while `tw_enabled` is on and TW is awake: commander, territory, HUD messages,
   infantry think, grief scan and others. Work that must go on while TW is off uses a plain timer.
2. **Vehicles**: three timers over every vehicle (`Units.SlowAll`, `Units.FastAll`, `Units.DriveAll`, at the bottom
   of `sv_unit.lua`).
3. **Hooks**: the paste step is a `Tick` hook; everything that reacts uses GMod's own events (damage, spawns,
   removals).
4. **Jobs**: long work (navigation builds, path solves, warm-ups) is a coroutine (`TW.Job`, `sv_tick.lua`). One
   `TW_Jobs` Tick hook resumes the running jobs in turn until together they have used `TW.JOB_MS` (2 ms) of the tick;
   `TW.Yield()` inside a job pauses it once that shared budget is spent. Finished jobs are dropped.

## Asleep until wanted

A map starts with TW asleep (`TW.Asleep`, set by the loader): no job runs, no model is loaded, `TW.Every` clocks do nothing.
`TW.Wake()` (`sh_common.lua`) ends that until the next map. It is called when a base appears, a saved one included, and when
a war is started; holding the tool or opening its menu loads nothing. Both warn that the first base will (`TOOL:Think`, the
`asleep` row in `sv_netcheck.lua`). Models are loaded for the standing bases only (`Inf.Prepare`). It runs what was registered with `TW.OnWake(name, fn)`:

| Work | Job | Who waits for it |
| --- | --- | --- |
| Walking graph | `nav_build` | squads (at most `Inf.NAV_HOLD` s), a war started from the menu |
| Models and first spawns of the soldiers in play | `inf_warmup` | squads |
| Models and first spawns of the vehicles in play | `veh_warmup` | nobody; an early purchase loads its own |
| Building pieces, crates, rigs; sounds | `prop_warmup`, `sound_warmup` | nobody |
| Climbing routes, vehicle lanes, sight cells, sectors, map size | `ways_build`, `vnav_build`, `know_cells`, `sectors_build`, `map_measure` | nobody; each is used once whole |

Rules: what most wars never build goes in `TW.WarmLater`, and its builder asks `TW.Warmed(owner)` first; a new feature's other models go in `TW.WarmProps` (or `TW.WarmBodies` when the first physics spawn is slow too), never in a
precache at include time; long work goes in a job and calls `TW.Yield()` in its loops; what a job builds is published only
when whole. `TW.Precache(model)` reads the model's files in the background, then loads it, one model a tick: the load itself
cannot be split. `dev/tests/boot_test.lua` fails when anything works before a war is wanted.

An error in a timer or hook is reported by GMod and the next run goes on; a vehicle whose step errors five times
is removed. `sv_tick.lua` also measures the server's tick time for the menu and `tw_status`.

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
(`tw_render_trim`) in `sv_unit_render.lua`; sight, target choice (Sense), fire checks,
ballistics, watching and overwatch in `sv_unit_sense.lua`; steering along the path (Unit:Drive, speed caps, input
holds) in `sv_unit_drive.lua`; orders, route choice and path requests (SetOrder, BeginReach, Repath) in
`sv_unit_route.lua`; hull-down and break contact in `sv_unit_tactics.lua`; matchup judging (penetration against armour) in `sv_matchup.lua`; moving for a shot, flanking and withdrawing in `sv_unit_engage.lua`; HE or solid shot by target in `sv_unit_rounds.lua`; out-of-the-fight checks, crew G-force
guard and the damage hooks in `sv_unit_health.lua`; stall causes (Classify), the drive self-test and the unstick ladder in
`sv_unit_stall.lua`; creation, activation and the per-dupe drive record (Units.Create, Unit:Activate, Units.Hull) in
`sv_unit_spawn.lua`. `sv_unit.lua` keeps the unit table, actions, the Slow/Fast/Drive steps, lifecycle and the lane timers. `Unit:Slow` is a list of
named sub-steps (SlowHealth, SlowRefresh, Sense, SlowRetreat, SelfTest, SlowStuck, SlowReach, SlowWatchdog, SlowProbe,
Classify, SlowCalm); each that can end the vehicle's turn returns true. Constants those files share with `sv_unit.lua` are in `Units.K`. Righting and rescue freeze and release the free parts through one helper
(`sv_carry.lua`: Begin, End, Free), which hands back only parts that were moving. AIO calls run behind a per-call breaker (`Unit:AIO`). "Who is near" questions go through one
spatial grid (`sv_grid.lua`). "What happened where" lives in one field of decaying weights on 256 u map cells, one
channel per kind of event (`sv_field.lua`, `TW.Field`: `Deposit` writes, `At`/`Read` read by position, so both route
planners and any other ground choice share it). The "trap" kind (a vehicle that drove somewhere and wedged for good)
is saved per map with the learners (`Adapt.Persist("Field")`), so routes and war placement avoid a known trap from
the first minute of the next session.

## Cause and effect (`sv_cascade.lua`, `sv_signal.lua`)

`TW.Cascade`: `Raise(kind, ev, delay)` queues a step, `On(kind, name, fn, cooldown)` listens, `Again(delay)` keeps a
lasting state going, `Why(id)` gives the chain that led to a step. Nothing runs inside the raiser; steps nearest a player
go first; each tick spends at most 5% of its length (by `SysTime`, so any tick rate); a chain stops at 6 steps; a
listener that throws is reported and stops nothing. With nothing queued there is no hook. A `TW_` or engine event starts
a chain by calling `Raise` from its ordinary hook.

`TW.Signal`: `Send(kind, pos, strength, by, from, now)` puts fading weight on `TW.Field` cells and raises one `signal`
step per patch; `At(kind, pos, base, now)` reads what a side feels there. A kind is one row (`Signal.Kind`): reach, fade,
who feels it, the event or sources that make it, and what it is worth. `Value(term, pos, base, now, man)` sums every kind
in points, and is read in three places: each act the squad mind weighs (`Worth`, and `Pull` for a source worth fetching;
`sv_mind.lua` Acts), and each cell a squad with nothing to do may pick (`Call`; `sv_sectors.lua` PickPatrol, PickQuiet). So
a new row changes what men choose with no other code. The rows: `fallen` (`sv_infantry_nerve.lua`), and `guns`, `cry`,
`rumble`, `launch`, `mine`, `blaze`, `flames`, `grenade`, `kit`, `launcher` (`sv_senses.lua`).
`Toll` is the cost of a road: both vehicle searches pay `Field.Tolls`, one list of what the ground costs (stuck, trap, own
losses, old ground, and every row with a `Toll` their side feels). The third reader of `Call` is where a general keeps his
reserve (`sv_general_think.lua` PhaseReserve). A kind with a reaction of its own adds a listener. First chain, `fire` (`sv_infantry_heat.lua`): `signal` -> `heat` -> `heat.state` (pin,
shout) and `heat.under` (cover, return fire, flank). Put new reactions here as listeners, not as new timers.

## Heaven and earth (`sv_place.lua`, `sv_abstract.lua`)

Two systems that never command each other. Earth is every body: it acts on its own and needs no commander. Heaven is
each side's generals: they read a coarse picture and write **place value by time** with `Place.Write(side, cell,
value, from, to)`, and nothing else; they never move, aim or fire a body. Rows that overlap on one cell add, a side
holds at most `Place.MAX_ROWS` rows, a value is clamped to `Place.MAX_VALUE`, and bad input is refused at the door.

They meet in `Place.Sum(hurtW, harmW, selfRegard, place, knowing)` = `hurtW - selfRegard * harmW + place + knowing`,
the one scale. A body reads `Place.Value(side, cell, t)` as its `place` term; the larger value moves it, so holding,
breaking and leaving come out of the sum and never from a mode or a threshold. The squad mind reads it for a squad with an
order only on the cell that order names: a side's rows say what is wanted of the group sent there, not of everyone.

`Abstract.Resolve(rows, ctx)` resolves rows nobody can see (`R.Tier` says Abstract) as outcomes from the same numbers:
each step a row weighs staying against each exit on `Place.Sum`, then damage is applied with `R.Hit` semantics. It is
pure (no engine, no input edits, randomness only from `ctx.Seed`), so heaven could forecast its options with it.
Nothing calls it yet: a general who rehearsed his attacks with it did no better in the headless war (dev/STATE.md row 884).
`out.Steps` and `out.Cut` say whether a run was cut at `Abstract.MAX_STEPS`; a row with bad Hp or Cell comes back
`Refused` (never alive: no event, not in `Lost`).

Heaven writes through `TW.General.Wish` (`sv_general.lua`): each writer (a general, a war plan) hands over all its rows
each think with `Wish.Set(side, writer, rows, now)`, which rewrites the side from every writer's live rows and prunes, so
writers never erase each other; write a side's place value only through it, since `Wish.Set` clears the side.
`G:WishPlace` (`sv_general_think.lua`) wants each group's target zone, the staging rally, the reserve post and home
for what fell back; `W.Think` (`sv_warplan.lua`) wants the plan's target and a split's second target from
`W.Arrival(plan)` until the plan ends. Values are `TW.General.Stake` (a zone's holding worth; the general's utility adds the enemy kill worth on top) or a
group's cost. The old orders still run beside them: bodies do not read place value yet (Minds lane).

## Strategy

- **General** (`sv_general.lua`, dev/docs/GENERAL.md): one faction's plan in pure Lua (no engine calls; the toy war in
  `dev/tests/general_sim.lua` runs it): main effort, reserve, local defence, pressure, hunts, staging and assault waves,
  fallback, fire support, scouting, formations. Ground it paid for is read from the field (`TW.Field`).
- **Intel** (`sv_intel.lua`): each general's picture of the enemy in cost units, with contact memory.
- **Commander** (`sv_commander.lua`): per base; income, turns the general's plan into unit orders, buys vehicles.
- **Sectors** (`sv_sectors.lua`): the map as territory: cells over the nav graph, taken by presence with no enemy,
  held while nobody contests them, worth more for map objectives, buildings and high ground; each side's share of the
  worth is its income (`TW.BaseIncome`), drives the war's lead (`sv_war.lua`), the HUD and the war map. Its frontier
  (`PickRaid`, `PickPatrol`, `FrontierSpots`) gives spare squads guerrilla orders (`Inf.Guerrilla`) and the general's
  reserve its post (`W.Frontier`). It also keeps when each alliance last saw every cell (`Look`, `LookedAt`);
  `PickQuiet` sends rounds (`Inf.Round`) and scattered hordes (`H.Prowl`) to the ground unseen for longest.
- **Regions** (`sv_regions.lua`): blocks of 3 x 3 cells, the objectives the generals plan over (`W.Zones` in
  `Intel.World`, each aimed at the cell that side takes next, `Region:AimFor`). Plain objects with the objective methods
  (`IsValid`, `GetPos`, `GetRadius`, `GetName`, `GetOwnerBase`, `GetContested`); hooks `TW_RegionTaken`, `TW_RegionLost`.
- **Assaults** (`sv_assault.lua`): the general's launched main body (`genResult.Assault`) as an announced event
  (`TW_AssaultLaunched`, `TW_AssaultEnded`); the region is worth `VALUE` to every general meanwhile, and gets a supply
  cache (`sv_drop.lua`).
- **Quota** (`sv_quota.lua`): the vehicle cap rules (own cap, the war-size global cap, an even share of it); the commander's
  purchases and the general's "at cap" both use `TW.Quota.AtCap`.
- **Adapt / Brain** (`sv_adapt.lua`, `sv_brain.lua`): choices learned from outcomes (routes, assault ratio,
  counters), saved per map.

## Infantry

Squads (`sv_infantry*.lua`) of HL2 NPCs or TW's own NextBot soldiers (`entities/tw_soldier.lua`,
`tw_infantry_engine 1`): escort wedges behind armour (screening ahead in close terrain), cover and shoot-and-scoot
against vehicles, anti-armour missiles TW guides (`sv_infantry_at.lua` fires, `sv_infantry_missile.lua` flies, `entities/tw_missile.lua`). Soldiers are warmed
up ahead of the war so its first squad costs nothing: `sv_infantry_warmup.lua` precaches every body the kinds'
data names (specialists and creature bodies included) and spawns each kind-weapon pair and specialist body once.

## Vehicles from dupe to battlefield

`sv_vehicles.lua` keeps the library (ACF's bundled public dupes, `sv_packs.lua`), decodes dupes once
(`sv_dupecodec.lua`) and warms their parts ahead of the war. `sv_paste.lua` builds a vehicle over several ticks inside a
per-tick slice (constraints in `sv_paste_constraints.lua`), with one final tick that links everything; chips are
stripped (`sv_chips.lua`). The commander then hands the parts to a new `Unit`.

## The player side

`sv_war.lua` (one-click war, pending start, end, auto difficulty), `sv_war_place.lua` (where the war's bases
go), `sv_problems.lua` (the problem list with fix buttons), `sv_net.lua` + `sv_netcheck.lua` (one validated
menu protocol, rate-limited), `cl_menu.lua` (the spawn menu tool panel, stock Derma controls), `cl_hud.lua` (war notes and radio lines to
the console; TW draws no screen HUD), `sv_ambience.lua` / `cl_ambience.lua` (the distant war heard and seen),
`sv_factions.lua` (hostility, aggro, joining a side, sandbox tools kept off TW's entities), `sv_insert.lua` and
`sv_escort.lua` (players' own vehicles under TW's AI; escorts), `sv_grief.lua` (props boxing a base in),
`sv_persist.lua` (bases saved per map), `cl_territory.lua` (the cells and regions as the client
sees them: HUD, war map and menu read them).

## Battlefield memory
Event-driven, no per-tick work. `sh_memory.lua` (pure: place-name templates chosen by a hash of map and region, line text,
save-file validation `Memory.Clean`, the network snapshot) is shared; `sv_memory.lua` listens to `TW_RegionTaken`,
`TW_PostFell`, `TW_AssaultEnded`, `TW_DayEnded`, keeps the capped chronicle, per-region heat (a region past `HEAT_NAME` is
named once), hulks (`tw_memory_hulks`) and scars, and saves `data/tw_bases/maps/<map>_memory.json` (at most every 30 s).
`sv_acf_memory.lua` is the vehicle provider's half: crate cook-offs and `TW_UnitDied` become `Memory.Record/Scar/Hulk` calls.
Clients get one coalesced snapshot (`tw_memory`); `cl_memory.lua` draws the aimed hulk's brackets and the place toast,
`cl_chronicle.lua` is `tw_chronicle`. Tests: `dev/tests/memory_test.lua`.

## Safety and limits

Hostile input is assumed (PLAN Phase 6): net payloads validated, sandbox hands off TW entities, saves validated and
quarantined, outside-addon errors contained per call. War size (`sv_governor.lua`) sets the vehicle, soldier and squad
caps from the settings, the map's size and an event battle.

## Checking work

`python dev/tools/check.py` is the gate. `python dev/tools/evenwar.py` shows how even the sides are, on real maps' ground (`dev/tools/bench/fields.txt`,
made by `fields.py` from the walking graphs the mod saves) and with none, few or all of the vehicles' hits. `python dev/tools/live.py` drives a running game: live reports and probes
([LIVE.md](LIVE.md)). Adding to TW (hooks, tasks, behaviours, settings, text): [EXTENDING.md](EXTENDING.md).

## Living world

- **Ways** (`sv_ways.lua`, `sv_ways_path.lua`, `sv_ways_far.lua`, `sv_ways_follow.lua`): the soldiers' own map
  of every floor, ledge, gap and ladder, built per map and cached; soldiers follow it before any engine path. What a man
  can cross between two pieces of a graph is one rule for soldiers and planners, `Graph.Bridges` (`sv_graph.lua`).
- **Structures and the seed colony** (`sv_structure.lua`, `sv_placer.lua`, `sv_kits.lua`, `tw_structure`; design and
  decisions [COLONY.md](COLONY.md)): staged buildings as one entity each, one site score, and settlements that grow
  under `tw_colony 1`.
- **Battlefield memory** (above) records what happened; the **director** (`sv_director.lua`) chooses happenings
  between battles that leave traces in it. `tw_director_force <id>` (admin) runs one entry now; the swarm probe's
  `--inject director` runs them all in turn.

## Living in the map

`sv_ways_ladders.lua` joins the map's own ladders (read from the map file) to the floor graph, with a rail a body follows.
`sv_garrison.lua` reads that graph once for raised and sheltered places; a squad whose `Inf.HoldGround` is running mans one
near it (it keeps them there for as long as it keeps the order it holds under: `Inf.HoldGround` does not run while the squad is in contact), and a held building is a small fort site in `sv_fort.lua`. `sv_garrison_send.lua` (called from `Inf.AssignSpare`,
before the war events) sends spare squads of three or more to a place nearer their base than any enemy's, one squad in four
at most; without it nobody ever stood close enough to man one. A floor is "inside" only with a ceiling and walls on four of
eight compass points. The floor-map file version (`W.VERSION`) is bumped whenever what the graph must contain changes.

`sv_infantry_occupy.lua` is what a holding squad does with its time (run from `Inf.IdleLife`, 1 Hz). A quiet squad of three
or more that has held its ground for `O.CALM` s picks a job from what it lacks (`O.Needs`: ground around it unseen, men on
poor posts, time since anyone looked toward the nearest enemy base; `O.Pick` draws by those shares, none lacking means rest):
sweep (a nearby roof or room from `TW.Garrison.Places`, else unseen ground), improve (a spot with better cover or height)
or scout (a way toward the enemy). One or two men go, at most half; the errand is a post with `Keep` and a longer life, so
`Inf.HoldGround` walks him there and back. Reaching it marks the ground known, he calls it in the voice his model has, a mate
answers. A shot at the squad ends every errand and the nearest man calls contact once.

`sv_infantry_heat.lua` is feeling under fire: the "fire" kind of the ground signal (`TW.Signal.Send` / `S.At`, stored on `TW.Field`,
delivered through `TW.Cascade` as "signal"), sent by hostile rounds and hits and read from the ground under each squad. States calm, "fire",
"pinned"; each change is shouted and gestured. Under fire: `Inf.Alarm` (cover), worse aim (`man.TW_ShakeMul`), one or two men
with nobody in sight fire back at the source (`man.TW_SupAt`, `ENT:Suppress`), and after 3 s one man moves round to a side.
