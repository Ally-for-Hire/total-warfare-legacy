# Cost bench

`luajit dev/tools/bench/pb_bench.lua [--sizes 2,4,8,16,32] [--soldiers 6,12,24,48] [--seconds 20] [--only park,fight] [--root <other checkout>] [--calib calib.txt] [--allocprof] [--json out.json]`

Runs PB's real server code (sh_config, scheduler, adapt, brains, grid, sv_unit, ambience) on a counting mock engine
(`dev/tools/bench/mock.lua`) in a world of two armies (`dev/tools/bench/world.lua`: contraptions of 9 free and 100 parented
parts, an AIO stand-in, kinematic plates instead of VPhysics). No game, no server: safe while the owner plays.
`--root` runs another checkout (e.g. a `git worktree` of an older commit) for A/B.

Columns (per tick at 66 Hz): **Lua us** PB's own Lua time with mock overhead removed (the mock overhead estimate is
approximate: read trends); **calls** engine calls PB makes; **userdata** Vectors/Angles/trace results PB causes
(what LuaJIT's atomic GC phase walks); **traces**; **AIO** controller calls; **tblKB/s** Lua table garbage;
**ACFcall / ACFud** modelled ACF per-tick work PB's state controls (turret slew 5 Angles per active turret, engine
think per active engine); **heldKB/u** PB memory per unit (noisy); **fight** vehicles with a target, of alive. The growth exponent
between the smallest and largest size is the empirical complexity (1 linear, 2 quadratic).

Scenarios: `park` (hold, out of sight), `travel` (20000 u drive, nobody near), `travel_ghost`
(ghost travel on), `fight` (3000 u apart, firing); soldiers (real `pb_soldier.lua`, Think when due and BodyUpdate every
tick; locomotion is engine work and not run): `soldiers_idle`, `soldiers_near` (a player among them: animation runs),
`soldiers_fight`. Timing uses QueryPerformanceCounter (os.clock ticks once a millisecond on Windows).

**`--allocprof`** wraps each unit method (Fast, Slow, DriveStep, Drive, Sense, ComputeAim, UpdateFire, ...) and prints
the KB/s and bytes per call each allocates, inclusive of what it calls. It found ComputeAim building ~15 Vector
temporaries a call (2331 -> 241 B/call once done in numbers; fight at N=16: userdata 121 -> 84 a tick, table garbage
594 -> 271 KB/s). The largest left is Sense: line-of-sight traces and aim points for candidates.

**Bench smoke** (in `dev/tools/check.py`): every `pb_bench.lua` scenario at army size 2 must run without a Lua error, so
the mock engine keeps up with PB (soldier scenarios errored on new entity methods for a day, 2026-11-20..21). A new
entity method PB calls goes into `mock.lua` (`Def`).

**Chaos gate** (`luajit dev/tools/bench/chaos.lua [--seconds 60] [--n 8] [--seed 7]`, in `dev/tools/check.py`): the same world
while AIO calls throw at random, vehicle parts vanish mid-fight and positions come back NaN. Gate: no error escapes
PB's tick (counted by the tick's own guard, `Sched.TickEscapes`), PB never pauses itself, the scheduler keeps ticking,
no half-dead units. It found every vehicle dying after 5 outside errors in its
life; AIO calls now sit behind a per-call breaker (Unit:AIO backs off 2-30 s) and the kill rule counts errors per
30 s window (90 s, 116 faults: 6 of 8 vehicles fight on; before: 0).

**Heap soak** (`luajit dev/tools/bench/soak.lua [--minutes 30] [--n 8]`, STATE P5): PB fights for simulated minutes while
vehicles die and are replaced every 20 s and orders change; the heap is sampled after a full collect every minute and
PB's long-lived tables are listed. 30 minutes, 97 vehicles: 8 KB/min retained growth (gate 50), every PB table small
and bounded (the scheduler's 512-slot timing ring is the largest). Not in check.py (it takes about a minute).

**Calibration.** `pb_live_report calib` in the owner's game writes `data/pb_live/calib.txt` (µs and KB per call for the
engine calls PB makes, and the repeatable AIO calls, measured on a live PB vehicle). `--calib <that file>` adds a
`real~us` column: PB's Lua plus every counted call times its measured cost.

## Results (N = 16, per tick)

| Scenario | Calls before → after | Userdata (PB + ACF) before → after | Changes (dev/docs/MODEL.md) |
|---|---|---|---|
| park_awake | 41.1 → 26.4 | 37 + 80 → 26 + 0 | G1 turret rest, G2 health by events, G4 pose |
| travel | 41.5 → 25.6 | 49 + 80 → 37 + 0 | G1, G2, G4 |
| travel_ghost | 31.6 → 15.4 | 22 → 8 | G5 ghost offsets |
| fight | 69.4 → 49.2 | 134 + 80 → 121 + 80 | G6 muzzle once per tick, G3 grid |
| park (dormant) | 1.2 → 0.5 | 0.2 → 0.3 | dormancy (earlier) |

All terms grow linearly in N up to 32; fight traces grow with the number of engaged pairs (exponent 1.2).

Soldiers (S = 48, per tick): idle 2.2 µs, 2 thinks a second per bot, no animation when nobody is near; firefight calls
112.6 -> 44.1 and userdata 83.4 -> 48.2 after scans range-test by grid positions (growth exponent 1.38 -> 0.99).

**PLAN Phase 7 budget** (PB <= 0.5 ms average per tick at 24 vehicles + 40 infantry), measured 2026-11-19 with
`--sizes 24 --soldiers 48 --only fight,travel,soldiers_fight --seconds 15`: PB's own Lua per tick is travel 126-206 us
(two runs; the drive lane runs every vehicle's steering), fight 56 us, soldiers_fight (48) 15 us, so PB's Lua is inside
the budget. Not proven yet: the engine calls it makes (travel 33, fight 68, soldiers 44 per tick) cost real time that
only `--calib` with the owner's calibration file can add. Travel's table garbage (612-875 KB/s) is the mock engine:
`--allocprof` gives DriveStep 1104 B/call, of which 4 engine Vectors (pose, velocity, forward, the drivetrain's) are
660 B at 165 B per mock Vector; Drive's remaining ~440 B/call has no table or Vector constructor on PB's travel path
and is most likely the mock's own methods (not proven).

**Drive level of detail** (sv_unit.lua Units.DriveDt): far from every player (8000 u), out of contact and on course
(heading error under 12 degrees), the drive lane steps at 5 Hz instead of 15. travel at N=24: PB Lua 126-206 -> 91-101
us, calls 33.3 -> 24.5, userdata 34.8 -> 24.6, AIO 4.80 -> 1.72 per tick; distance covered in 40 s unchanged (7569 vs
7545 u with the far rate forced to 15 Hz). First try keyed it on "no turn command" and never engaged: steering makes
small corrections every step even on a straight route. The fast lane of the same far, calm vehicles then steps at
2.5 Hz (Units.FastDt; Sense runs in the slow step and clears DriveFar when a target appears): travel calls 24.5 ->
18.9, userdata 24.6 -> 19.4 per tick; fight unchanged (67.4 calls).

**Bench world fix (2026-11-20): guns ride turrets.** world.lua parented every gun to the baseplate, so PB treated every
bench vehicle as a casemate (fixed gun) and turned the whole hull onto its target every drive step; real MBTs aim the
turret. With the gun on the turret, fight at N=24 is 67.4 calls / 119.3 userdata per tick (the new baseline; older fight
rows were casemates). An idle hold (braked and lined up within 12 degrees, or no waypoint) then steps the drive lane at
5 Hz too: 67.4 -> 56.5 calls, 119.3 -> 108.4 userdata, AIO 11.66 -> 8.57 per tick. Lua time and --allocprof were too
noisy to compare on this machine that day (two identical baseline runs: Fast 1250 vs 2251 B/call), so only the counted
columns are claimed.

**CORRECTION (2026-11-20) to the Phase 7 budget paragraph above:** its fight figure (56 us) was measured on the casemate
world. With guns on turrets and this machine busy (CPU 53% loaded by other programs; Core Ultra 9 275HX, 24 cores of two
kinds), the same counted fight work (N=24) timed 116-670 us per tick across runs and cores (pinned to one core per run:
220-542 us depending on the core). A time profile (`--allocprof` now also prints us/tick per method, plus scheduler
tasks, the unit pump and Grid.Build) puts nearly all of it in the unit pump, with Fast about half; LuaJIT's sampler
(`luajit -jp=Fi1`) shows the mock engine's own Lua (AIO stand-ins, entity method dispatch) inside that window, which the
Lua column only subtracts as a flat per-call estimate. So the absolute fight cost in the game is not known from the
bench: the in-game probe (`pb_live_report calib` / `pb_status`) is what settles it. `--repeat N` reports the fastest of
N runs per size (the least interference).

**Bounded target choice (Unit:Sense):** candidates are checked in descending pre-visibility score and the search stops
once no later one could win; the zone radius and position are read once per Sense instead of per candidate. Same target
as scoring all of them (dev/tests/sense_test.lua, 300 randomized trials). Fight at N=24: calls 56.5 -> 49.2, userdata
108.4 -> 82.9, traces 7.79 -> 4.16 per tick.

**Fire alignment in numbers (Aligned):** the main gun's line starts at the muzzle already cached this tick, and the dot
product is done in numbers: fight N=24 calls 49.2 -> 45.8, userdata 82.9 -> 72.6 per tick, shots unchanged (90 in 15 s).
Park and travel armies are `FAR_GAP` (90000 u) apart: a vehicle with a real gun engages at any range it can see and
the mock world is boundless with no cover, so at the old 30000 u both armies held each other as targets and `park`
measured a standoff (0/16 asleep, 31 calls a tick) until 2026-11-22; the bench smoke now fails when a park unit has a
target (until 2026-11-30: when park did not put every unit to sleep). Re-measured then, N = 16 per tick: park 0.5 calls, 3.2 us, 16/16 dormant; park_awake 13.5 calls,
33 us; travel_ghost 17.7 calls, 3.1 us, 16/16 ghosts.
The mock's LocalToWorld ignored an entity's own offset (a muzzle 60 u under its gun); fixed, so shots match.

**Calibrated (2026-11-20, `--calib dev/tools/bench/calib/owner_2026-11-20.txt`, measured in the owner's game):** a line
trace costs 6.1 us, a hull trace 7.9, ProcessTurrets 8.7, ProcessDrivetrain 7.5, GetPos 0.09. Predicted real PB cost
per tick: fight N=24 ~237 us, travel ~94 us, park_awake ~31 us, soldiers_fight S=48 ~40 us (the Lua part still carries
some mock overhead, so these lean high). Inside the PLAN Phase 7 budget of 0.5 ms for 24 vehicles + 40 infantry.

**Live (owner's client, gm_construct, 2026-11-20):** server hooks cost 136 ms per second over a 5 s probe; the largest
were other addons (ACF Clock Update 32 ms/s, arw_afflictions + arw_afflictions2 34, LaserGun_DisableRadios 17,
ACF_Baseplate_Collision_Simulation 12); PB_Scheduler 6.5 ms/s (0.1 ms per tick) with 5 vehicles. The server tick
averaged 15.06 ms (the whole 66 Hz interval), with 83 ticks over 50 ms per minute, and the load governor held PB at 25%
because of that load. With the governor off for the test (pb_max_units 24; per-base caps stopped it at 12 vehicles),
minute reports: while vehicles were being pasted, PB averaged 0.23-0.98 ms per tick with single ticks of 33-80 ms and
111-222 server ticks over 50 ms per minute; once all were up (fighting and holding), PB averaged 0.041-0.055 ms per
tick (about 4 us per vehicle), worst tick 0.8-0.9 ms, and 29-46 server ticks over 50 ms per minute (other addons). The
steady cost is far below even the calibrated bench; PB's real lag is the paste (vehicle build) ticks. Settings restored
afterwards (pb_governor 1, pb_max_units 4).

Paste spikes, live after the soldier warm-up fix (pb_debug_perf now prints the incremental paste's worst ticks, the
last final tick's split and every part over 20 ms): 6 pastes, worst tick 62 ms, worst final tick 13 ms. The slow parts
are single ACF parts, which cannot be split across ticks: acf_turret 62 ms (ACF's own setup; the class and model were
warmed at map start), acf_ammo 31 ms, and acf_crew 32 ms and 24 ms during which 76 MB and 20 MB of garbage were freed:
a garbage-collector step for the whole server Lua heap (358 MB) paid by whoever allocated at that moment.

Who makes the garbage (live): PB's scheduler was the largest hook producer while pasting (1586 of 3121 KB/s);
pb_debug_alloc puts 92% of it in paste_step, and the per-stage count (271 parts) splits a part's garbage into ACF's
factory 152 KB, entity modifiers 17, PB's copy of the dupe data 14 (kept: factories and ACF's compat hook mutate it),
the capture hook 2.2 and placement 0.9. The capture hook is now installed once instead of added and removed around
every part: 2.2 -> 0.0 KB per part live. Steady play, no paste running (2 vehicles, 30 s, pb_debug_alloc with the
vehicle methods wrapped): PB 26 KB/s in all (commander 8.3, infantry think 5.1, war problems 3.7, unit pump 2.1, Sense
1.7); an earlier 72 KB/s window still had vehicles activating. For scale, ACF Clock Update alone made 312 KB/s and the
two arw_afflictions hooks 524 KB/s.

**2-hour live soak (PLAN Phase 7 gate; dev/tools/soak_live.py, gm_construct, pb_max_units 24 and governor off for the
test, then restored; per-base caps held it at 12 vehicles + 12 soldiers; 119 one-minute samples):**
PB average per tick mean 0.169 ms (worst minute 1.52, during the ramp); entities 1677, hooks 1224 and PB tasks 18 flat
after the ramp; heap floor per quarter 219 -> 185 -> 181 -> 182 MB (no creep; peaks swing with GC timing); server tick
15.07 ms average with 4.4 ticks a minute over 100 ms (other addons). PB's worst ticks, 112-125 ms (unit pump, hud_units),
did no named work and had the same length in different steps and vehicles (slow, fast, aim and drive steps of LT-85 and
WFV-25 all 116-125 ms): LuaJIT's unsplittable atomic GC phase for the ~280 MB server heap, landing in whatever
allocated. Not met: the gate's "budgets met" for p99 under 2 ms (those GC ticks), and the war stalled: after about an
hour every vehicle held (hold / hull-down, half dormant) and neither general attacked again. The remaining paste spikes are single ACF parts (gearbox 58 ms, a 48 u disc prop
50 ms, crew parts carrying 9-44 MB GC steps); the last final tick was 10 ms.

Not modelled: VPhysics, NextBot locomotion, ACF bullets in flight, pastes, the client. Engine call costs are counts
here; `--calib` with a calibration file from the owner's game converts them (not run in the game yet).

## Ways A* (`dev/tools/bench/ways_astar.lua`)

Plain LuaJIT over a cached graph (`data/tw_bases/ways/<map>.txt`), the real `sv_ways.lua` and `sv_ways_path.lua`:
`luajit dev/tools/bench/ways_astar.lua <graph.txt> [pairs=400] [seed=1] [weights=1,1.25]`. Random floor pairs, each
searched at every weight; it prints routes found, time per search and route length against weight 1.

gm_bigcity_improved_lite (30000 floors, the cap, at 112 u), 200 pairs, seed 1:

| `W.HEURISTIC_W` | Found | ms a search | Length vs 1.0 (mean / worst) |
| --- | --- | --- | --- |
| 1.00 | 124 | 3.5 | 1.000 / 1.000 |
| 1.25 (default) | 123 | 2.8 | 1.005 / 1.051 |
| 1.50 | 121 | 2.4 | 1.013 / 1.080 |

With no expansion cap, weight 1 still finds 124: every miss is a pair no route joins (72 of the 77 lie on different
pieces of the graph, `W.Pieces`), which `W.Request` now refuses or re-aims before searching.

The table was taken when a finished floor could be searched again; `W.Find` no longer does that and plans over regions first
(numbers: `git show 41610dc:dev/docs/WAYS.md`).

## A map's floors offline (`dev/tools/bench/ways_build.lua`)

Runs the mod's own flood over a map's real brushes and terrain, with no game:

`python dev/tools/bench/solid.py <map.bsp> <map.solid>`
`luajit dev/tools/bench/ways_build.lua <map.solid> <ways.txt> [garrysmod/data/tw_bases/ways/<map>.txt]`

`solid.lua` answers `util.TraceLine`, `TraceHull` and `PointContents` from that file (static props are missing). Given the
graph the game saved, it says how many of its floors came out again: 98.7 to 100% on the eight maps tried.
A build takes 3 to 40 s. `war.lua --ways <ways.txt>` fights on the result.

## Whole war offline (`dev/tools/bench/war_runs.py`)

Fights wars with TW's real server files on a stand-in engine (`war_engine.lua` over `mock.lua`) and scores how well they
spread. Use it before any live test of where soldiers go.

1. Prepare the map once, from its .bsp and .nav or the installed Workshop packages (.gma) that hold them:
   `python dev/tools/bench/war_map.py <map.bsp> <package.gma> <map folder>`
   The war also reads the saved war and ways TW wrote for that map in game (`garrysmod/data/tw_bases`).
2. Keep the version to compare with: `git worktree add <old folder> <commit>`
3. Fight and score:
   `python dev/tools/bench/war_runs.py --mapdir <map folder> --out <runs folder> --html <page.html> old=<old folder> new=.`

Seven wars of 40 game minutes for each of three builds, all at once: about 16 minutes on 24 threads. One war alone:
`luajit dev/tools/bench/war.lua --mapdir <map folder> --out war.json --minutes 20 --seed 1`. `--probe <file.lua>` runs a
file inside the war, to count or change something. `spread.py` scores finished runs again.

Scores, as a share of the ground in each minute: **near** someone within 3000 u; **close** someone moving within 1500 u;
**lonely** spots that are mostly without anyone near. Brackets are 95% intervals over the runs. The mean of seven runs
is known to within 2-4 points: believe a difference only when its interval leaves out 0. Tune on some seeds and
judge on others (`--first 101`).

Checked against live recordings on gm_marsh: soldiers' mean distance from home 1590-1700 u offline, 1650-2290 u live;
**near** 54-57% offline and 64% live for 0.7.2, 72% offline and 52-68% live for builds on the way to 0.7.3. Compare builds
with it; do not read its numbers as what a live server shows.

Left out: vehicles, players, and props in sight lines. Its navmesh has 12% more areas than the game reports. Decisions wait
less for their turn than on a busy server.

## Whole war on a server (`dev/tools/warprof.py`)

`swarm.py` with a profiler added to each clone (`warprof.lua`); every swarm option works, and each run folder gets
`prof.json` beside `result.json`.

```
python dev/tools/warprof.py --slot 9 --maps gm_construct,gm_grandurbanjungle --war-start --war-sides 4 \
    --duration 250 --warm 90 --window 150 --ways-cache
```

- `prof.json`: tick avg/p50/p95/p99/max, war activity (shots, deaths, moved distance, zones), a per-second series
  (alive, moving, engaged, far, heap) and `spikes`, each tick over 40 ms with the bucket that owned most of it.
- `--prof-mode full` also times timers, hooks, SENT methods, traces, net messages and the route finders. It adds its
  own cost: compare sources, not totals.
- `--ways-cache` copies the game's cached route graphs into the clone. A clone starts with an empty data folder, so on
  a big map without it the graph builds for the whole run and soldiers use the engine's `path:Compute` (up to about
  100 ms a search on gm_grandurbanjungle). That is a player's first visit to a map, not the usual one.
- `--late name=value` sets a convar after the Performance preset has re-applied (3 s after load), `--repo DIR` tests
  a copy of the addon, for before/after pairs.
- With no human every soldier is far (no animation). `--watch-all` animates them all, the server cost of an army seen
  up close. `TW.TickTime.AvgMs` and report.json's tick average are the gap between server ticks, not TW's own cost.
- Full mode also writes `searches` (each engine path search; a failed one says whether it could have arrived: one-way
  links, jump and drop heights, blocked goal area, whether Ways had floor at either end) and `waits` (seconds each Ways
  route took to come back; a backlog shows here before it shows as a quiet war). `--prof-mode find` times 100 Ways
  searches on the map's graph.
- Jungle boots slower than the harness's 200 s default: set `TW_BOOT_S=600`. One seed swings 2x in shots between
  runs, so judge war activity over several. One run per seed showed a 40% drop in engaged soldiers that repeats erased.
  Full mode's `aims` records how far each engine search was aimed from its goal (across, up).
