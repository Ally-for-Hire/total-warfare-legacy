# Server hang on gm_bigcity_improved (heartbeat stops, no PB error)

## Root cause
`PB.Nav.Nearest` and `PB.Nav.MarkBad` (and the debug overlay's `NavFrame`) walk the spatial hash with
`for X = CX - R, CX + R`, where `CX = math.floor(Pos.x / CELL)` comes from the caller's position. For an
`inf`, `-inf` or huge (>~2^53 * 512) coordinate the loop never ends (`inf + 1 == inf`), so srcds spins in
Lua forever: no error, no timers, the probe heartbeat stops and the harness kills it after 45 s.
NaN happens to terminate (comparisons are false).

Where such positions come from: flung or exploded contraptions. mob-2 networked `primitive_shape` with
`inf` coordinates just before its hang; eng1 logged `Crazy origin on entity acf_missile`; the general
workstream found `Unit:Nudge` hurling baseplates thousands of units (its impulse was sized by the whole
contraption's mass). A unit's `Pos`, a contact's position or an order goal built from them then reaches
`Nav.Nearest` (path solve, spawn search, unstick rung 4) or `Nav.MarkBad` (unstick rung 2+, from the
unit's own `Pos`). Both field hangs (m2, mob-2) end on `[PB-stall] ... rung 2/3` lines; ws/general
hunts, which order units at enemy contact positions, made it frequent.

## Evidence
| Run | Build | Result |
| --- | --- | --- |
| headless (`luajit`) | loop shape alone | inf, -inf, 1e30 spin; NaN, 5000 terminate |
| `hangB-nowd-gm_construct` | unfixed `sv_nav.lua`, `--inject nav_inf` | `heartbeat stopped for 45 s (server hang)`, last line `inject: nav request to an inf goal`, no PB error: the field symptom |
| `hangB-wd-gm_construct` | same + `--watchdog` | `hang_lua.txt`: `lua busy 5.0 s since last Tick; jobs=nav_solve`, stack `sv_nav.lua:16 CellKey <- :313 Nearest <- :542 Solve <- pcall <- :566 Drain` |
| `hangC-fixed-gm_construct` | fixed, `--inject nav_inf` | full run, `inject: nav_inf answered nogoal`, no PB errors |
| `hang-1`, `hang-2` (x2) | unfixed main + `--watchdog`, bigcity 600 s | all three clean: the field hang needs a flung unit, so it is rare on main |
| `hangD1` | fixed, bigcity 600 s | full run; one PB error `sv_infantry_brain.lua:30` NULL (escort baseplate gone), fixed in b693415 |
| `hangD2` | fixed + infantry fix, bigcity 600 s | all gates pass |
| `hangD3` | same, bigcity 600 s | **hung at T~100**, no PB error, no watchdog (see Open) |
| `hangE` x2 | same + `--watchdog`, bigcity 600 s, parallel | both full runs, no PB errors |
| `hangF` x2 | same, JIT on, bigcity 600 s, parallel | both full runs, no PB errors (instance 1 all gates pass) |

No `.mdmp` anywhere under `swarm/i*` or the game install: not a crash dialog.

## Fix (ws/mobility)
- `Nav.InWorld(P)`: true only for |x|, |y| < 1e6 (false for NaN/inf). `Nearest`, `MarkBad` and the overlay
  return at once otherwise. Test: `dev/tests/run_tests.lua` calls both with inf/-inf/1e30/NaN under a count
  hook; it fails with "endless loop" on the old code.
- Defence in depth, same commit: `Unit:Activate` does not unfreeze a new vehicle while 3+ parts of another
  unit sit inside its bounding box (the spawn spot is checked once when the multi-tick paste starts; a
  reversing unit can move in meanwhile). It retries every second and after 20 s despawns it with a full
  refund (`[PB-stall] DESPAWN ... why=spawn_blocked`). Not proven to cause a hang; it prevents the
  interpenetration that can fling units in the first place.

## Hang-hunt tools (probe)
- `--watchdog`: recorder on, JIT off (so a count hook sees loops), writes `data/pb_selftest/beat.txt`
  every second (ents, awake physics, PB jobs, slow ticks, close unit pairs, last 40 recorder events) and,
  if Lua runs 5 s without a Tick, `hang_lua.txt` with `debug.traceback()`, then throws to break the loop.
  No `hang_lua.txt` after a freeze means the main thread was stuck outside Lua (engine/physics).
- `--inject nav_inf`: a path request to an inf goal at t=30; must answer `nogoal`, never hang.
- After a hang the harness archives only `console.log`; read `swarm/i<n>/garrysmod/data/pb_selftest/`
  before the next run on that slot wipes it.

## Done gate status
Fixed build, gm_bigcity_improved 600 s seed 11: D2, F1, F2 clean with no PB errors (F1/F2 consecutive after D3),
D3 hung. The gate "two consecutive clean runs" is met by hangF but a residual hang exists, so the hunt is not
closed.

## Open: the hangD3 freeze
Fixed code, JIT on, T~100 s. Just before it: `T-85M` died 9.5 s after spawning at z=-8569 (about 2500 u above
the street at -11116), every part "removed while alive", i.e. flung at spawn; then a new vehicle (Bandidi) became
ready at Blue's spawn exit (8583,7566), where AA-35 was stuck `blocked_world`. Every bigcity run has units wedged
at that spot. Unknown whether the freeze is Lua or engine. Tally: watchdog runs (JIT off) 0 hangs in 5;
JIT-on runs 3 in 7 before and after the fix (m2, mob-2, D3). Next step: run JIT on with a monitor that takes
3 minidumps 3 s apart when progress.txt goes stale (`dev/tools/hang_dump.ps1` from 32-bit PowerShell, then
`python dev/tools/hang_where.py *.dmp`): `lua_shared.dll` on the main thread = Lua spin (then look for another
position-bounded loop, possibly in ACF or another addon); `vphysics.dll` = solver stall (then the spawn exit
at 8583,7566 and fling-at-activation are the suspects). Tool validated on a live server (main thread seen in
vphysics.dll at that instant).

## Not fixed here
Where the inf positions are born (fling physics) is not removed; the general branch's `Nudge` cap reduces
it. Other code that loops over position-derived bounds must check `PB.Nav.InWorld` first.

## Second hang: ACF map-entity penetration loop (run m4, 2026-11-19)

The rarer bigcity freeze (hangD3, m4 at T=177.7 s) is inside ACF-3, not PB. The probe watchdog traceback
(`data/pb_selftest/hang_lua.txt`) is `world_pen_sh.lua:185` in `Ballistics.PenetrateMapEntity`, called from
`OnImpact` -> `DoBulletsFlight`. Its `repeat ... until Back.Entity == Trace.Entity` loop only changes state when the
back trace hits a non-world entity; when the back trace hits the world instead of the struck map entity, every
iteration repeats the same trace forever. gm_bigcity_improved has many map entities (func_brush and similar), so ACF
shells hitting them can trigger it; any ACF fight on such a map can, with or without PB.

PB guard: `lua/pb/sv_acf_guards.lua` replaces that one function with an identical copy whose loop gives up after
32 traces (no penetration), installed only when ACF's function is the known one (`world_pen_sh.lua`, line 171);
otherwise it logs "skipped". Test: `dev/tests/acf_guard_test.lua`. **Upstream report for the owner to file** (ACF-Team/ACF-3,
tested at commit 2cb0265d): the loop needs an exit when `Back.HitWorld` and `Back.Entity ~= Trace.Entity`.

## ACF seat regeneration on PB vehicles (`G.InstallSeat`)

ACF-3 `ACF.GenerateLuaSeat` begins with `Player:CheckLimit("vehicles")`. A baseplate regenerates its seat with its CPPI
owner when the seat is removed or did not copy in a paste; PB's parts belong to the world entity, which has no
`CheckLimit`, so each regeneration threw (`util_sh.lua:1292`, 19 times in one war on gm_goldencity_day). The guard
returns no seat for an owner that is not a player (every ACF caller handles a nil seat; counted in
`report.json` `Counters.SeatSkipped`); a player's call is ACF's own. Every guard is an entry of the patch registry (`lua/pb/sv_patches.lua`): installed
once, re-verified every 15 s (an ACF Lua refresh), restored on ShutDown; `report.json` `Counters.Patches` shows each.


## Third freeze: first-load model stall at war start (headless, 2026-12-15) - not a hang
Symptom: a headless war (`swarm.py --war-start`, 4 sides on `gm_construct`; 6 of 12 baseline runs over 2 and 4 sides) stops
its heartbeat within seconds of war start and the harness kills it ("heartbeat stopped for 45 s"). No Lua error, `beat.txt`
stops (a count hook cannot see it: the main thread is inside the engine).

**Cause (measured):** `Inf.PreloadSides` (`lua/tw/sv_infantry_warmup.lua`), run 0.5 s after a base appears, called
`util.IsValidModel(model) and not Loaded(model)` for every model of every army in play, in one tick. `IsValidModel` itself
loads the model (1-5 s each when cold: the engine probes every search path for the model's `.ani`, `.phy` and `.vmt` files),
so the models were loaded inside the `IsValidModel` call, `Loaded` was then true, and the precache and any yield were skipped. A war
that places four new armies after boot stalled the main thread 20-40 s in one tick (`GapMs` 37660 and 41017 in
`data/tw_live/spikes.json`; `preload.json` Seconds 20.1). On a listen or dedicated server that is a freeze for every player.
A dump shows it as the main thread in `CreateFileA` (`dedicated.dll`/`KERNELBASE`) on a different file each dump: the file
system probing for model files, not a deadlock. With `TW_HANG_S=900` the same run recovers and finishes.

**Evidence chain:** 2 minidumps 3 s apart (`male_postures.phy`, then `group03\eyeball_l.vmt`; scanned from the thread stack
with a full-memory dump); heartbeat age 38 s then back to 4 s with srcds CPU-bound; a 10 Hz stack sampler on the main
thread (25 s of `addons\<every addon>\models\humans\...` probes); a clone-only wrapper logging calls over 300 ms with their
traceback (`util.IsValidModel` 1-4.5 s each, caller `sv_infantry_warmup.lua:165`).

**Fix (since 0.18.0 every load is such a job, `TW.Precache`; the names below are the ones of that time):** a base added after map load preloads as the job `side_preload` (one model per tick, `TW.JobNote` names it); the
load order is `Loaded` first, then `IsValidModel`, then `PrecacheModel`, then yield (as `Inf.Warmup` already did);
`V.PrecacheModels` takes an optional step; `Inf.SpawnSquad` waits while `side_preload` runs, like `inf_warmup`. Map-load
preload stays synchronous (the load screen hides it). Test: `dev/tests/specialist_warm_test.lua` (fails on the old
order). After: four runs clean (`gm_construct` seeds 11 and 12, `gm_marsh` 4 sides, `gm_genesis` 2 sides), worst war-start gap 4.9 s
(the bot's own player model, `kleiner.mdl`, 4.7 s, is the engine's).

**Left:** one cold model still costs up to ~4.5 s in one tick (the vortigaunt) because a model load cannot be split.
`TW_HANG_S` (seconds, default 45) overrides the harness's stale-heartbeat kill (`dev/tools/selftest.py`).
Sampling recipe: dump with `MiniDumpWithFullMemory` (type 2), read the main thread's stack and follow pointers to path strings.

## Not the war-start stall: two other "hangs" seen from the swarm (2026-12-15, from the TW coordinator; unverified by me)
**Machine-wide boot hang.** From about 15:20 every new srcds stopped right after "Mounted 0 of 0 workshop addons!"
(before "Network: IP ..."), all threads parked in ntdll waits (two minidumps 10 s apart, ~5.9 s CPU total). A wedged
srcds (clone i14, a judge war) was alive the whole time; stopping it released three waiting servers within seconds. All
clones bind 127.0.0.2, so one stuck server blocks network start-up of every new one. `swarm.py` reports this only as
"boot hang". Before blaming the addon for a boot hang, look for an older srcds still alive and stop it (by pid, your own).

**Long-war crawl.** The same i14 run (a 1200 s bare war on `ttt_alstoybarn_night`, timescale 3) crawled: `progress.txt`
"war 1070 s" to "war 1074 s" over 5 real minutes, ~43% of one core, console silent. Cause unknown; files under
`dev/judge/runs/wa2_long` and clone `gmodds/swarm/i14`. Different from the model stall above (that one recovers by itself).
