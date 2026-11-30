# Weighing nothing

The formal model (state, policies, lower bounds per feature, gaps) is dev/docs/MODEL.md; the offline cost bench is
dev/docs/BENCH.md.

Goal (owner, 2026-11-19): PB should cost the server and the client as close to 0 ms as possible: at least 66 server
ticks and 60 FPS with `prop2mesh_render_disable 0`, on an average (weak) server. This page is the cost map: what PB
does so that idle and unseen parts of the war cost nothing, what was measured, and what is outside PB.

See dev/docs/EXTERNAL_COSTS.md for every slowdown measured outside PB (ACF-3, its AIO controller, CFW, AdvDupe2), consolidated.

## Where the time goes (owner's game, gm_guadalcanal, 2026-11-19)

| Measure | Value | Source |
| --- | --- | --- |
| Server tick, average | 15.0 ms (66-tick budget is 15.15) | `report.json` Tick |
| PB's own Lua | 0.24 ms/tick average, 1.36 ms peak | `report.json` PB |
| Hitches | 840-940 ms every ~35 s, plus 250-310 ms right after | `pb_live_report hitches` |
| Heap | sawtooth 136 -> 320 MB, ~5.2 MB/s of garbage | `pb_live_report alloc` |
| Full forced collect | 418 ms at 271 MB (natural cycle end costs more) | `pb_live_report gc` |
| GC step multiplier 400 vs 200 | slow ticks 24 -> 16, worst unchanged (857 vs 883 ms) | `pb_live_report gc` |
| Vector/Angle/Entity `__gc` | none (finalizers are not the cause) | `pb_live_report gc` |

The long hitches are the Lua garbage collector finishing a cycle (the tick where the heap falls 320 -> 160 MB). The
garbage comes mostly from outside PB (KB/s): ACF Clock Update 1069 (with ACF_OnTick listeners), arw_afflictions (two
hooks, a Workshop addon) ~977, ACF Turret Slew 826 (every `WorldToLocalAngles`/`LocalToWorldAngles` returns a new Angle,
several per turret per tick), ACF baseplate collision 300, LaserGun/momo/ToyBox ~410, ACF radar 143, ACF entity
tracking 98. PB_Scheduler was 247 KB/s, most of it the ACF AIO controller calls PB makes (ProcessGuns builds two tables
per call, ProcessTurrets builds Vectors). Standalone LuaJIT bench (2026-11-19): dead userdata cost a full collect ~3x
dead tables and give 25x worse worst frames under churn, so allocation *count* of Vector/Angle matters, not bytes.

PB's own garbage, 2026-11-22 (`selftest --alloc` in a gm_construct war, ws77, 60 s window): 409 KB/s in all, of
which pasting is 252 KB/s (3.8 KB per step, mostly the ACF factory calls, dev/docs/ACF_MESH_CACHE.md) and the rest
~157 KB/s: the unit pump 48 (AIO 21, DriveStep 21, Fast 16, Slow 11; about 0.6 KB per call, mostly the Vectors engine
getters return), infantry_think 8, commander 7. The drive step already computes yaw without an Angle; no single PB
allocator stands out.

Open question: a natural cycle end (~860 ms) costs about twice a forced full collect (418 ms). `pb_live_report gcspy`
wraps `collectgarbage` for 2.5 min and records every caller and whether each slow tick contained one (did not finish:
the owner stopped the session). Run it next time.

## What PB does

**Dormancy** (`pb_unit_sleep 1`, `Unit:Sleep` in sv_unit_dormancy.lua). A vehicle holding (or without an order) with no target,
no threat or hit for 15 s, not moving, upright and dry for 3 s goes dormant: its free physical parts are frozen (no
VPhysics), engines off (no ACF `CalcRPM` think, no idle sound), turrets off (no slew), PB skips its aim, fire and drive
lanes (no AIO calls), and it looks around once a second. A new order, a target, a threat, damage to any part or being
moved wakes it, and waking restores exactly what sleeping froze. In the owner's last report all 4 vehicles were
holding, fully simulated.

**Ghost travel** (`pb_ghost_travel`, default 0: checked live, left off as a gameplay choice, since frozen vehicles move
unseen. 14 swarm and selftest runs on 6 maps found and fixed falls through prop roads, settling in walls or on slopes and
world-check recycles. CPU A/B on gm_construct, 4 a side, 300 s, ghost off / on / off / on: srcds median 67.1 / 62.4 /
67.1 / 56.2 % of a core, with ghosts only 3-5 % of vehicle time, so mostly fight variance; worth about 2.5 % of a core
per vehicle ghosting). A vehicle on a real route (lanes or the nav graph,
never a straight-line guess), calm, with no human within 7000 u travels dormant: its free parts are carried along the
route at 250 u/s in 0.2 s steps at its measured ride height over the ground, turning at 45 deg/s. It turns real when a
human comes within 6000 u, it sees a target, is hit, is given a new order or arrives; it is first put on clear dry
ground (where it is, else the nearest clear route waypoint), 6 u above its suspension. Live report: per-unit
`Ghost`/`GhostDist`, `Sleep.Ghosts`, `Sleep.SettleBlind` (settles with no clear spot found).

**Awake vehicles.** Calm turrets (no target, no standing threat: Units.Threatened) rest forward at 2 Hz instead of 10 Hz; the AIO gun
handler runs only while a trigger is held and once after release; health (part masses: hundreds of C calls) is re-read
after a hit, while settling or every 4 s instead of every 0.5 s; target sensing uses pooled candidates (no tables or
closures per call); chip bindings skip dormant vehicles.

**Load governor** (removed 2026-11-30 with the scheduler; `sv_governor.lua` now only sizes the war). Every 20 s the server's own tick intervals are judged:
overloaded when over 10 % of ticks ran over 50 ms (a felt hitch: tick gaps come batched at ~30 ms on listen servers and on a dedicated Windows srcds alike) or the mean is 10 % over the tick interval. AIMD: overloaded -> war
scale x0.75 (floor 0.25), healthy -> +0.125 (up to 1); while a player's window is unfocused it is judged by the mean tick alone (keeps up = healthy). The scale multiplies
the vehicle and infantry caps, divides the purchase rate and scales PB's own per-tick budget (`pb_budget_ms`, never
below 0.25 ms: PB spreads its work over more ticks while the server lags); nothing on the field is removed. Live
report: `Gov`.

**Rescue instead of recycle.** When the watchdog gives up on a vehicle that has driven before and no human is within
6000 u, it is carried (frozen, moved as one) to the next clear, dry waypoint on its route, facing along it, and driven
on; at most twice, then the normal recycle. Each rescue saves a full paste. Live report: `Sleep.Rescued`.

**Soldiers** (`pb_soldier`). Think at the next scan or shot instead of 20 Hz (idle: about 2 Hz); `SetEnemy` reacts at
once; `BodyUpdate` uses the behaviour's moving flag instead of a velocity Vector per bot per tick and is skipped while no human could see
the soldier (5000 u, or 25000 u inside their view cone); `Scan` has no
per-call closure.

**Instrumentation costs nothing when off.** With `pb_live 0` the live hooks cost one convar read a tick.

**Earlier work** (dev/docs/PARALLELISM.md, dev/STATE.md): paste in 5 ms slices; render trim (physical props hidden under a
prop2mesh) and distance detail culling; corpse caps; minimal HUD by default; 1 Hz bit-packed HUD data.

## Checking it live

`pb_live 1`, then read `report.json`: `Sleep` (sleeps, wakes by reason, ghosts) and per unit `Dormant`, `SleptS`,
`Ghost`. Tick health and `PB.AvgMs` should drop when vehicles are parked. `pb_unit_sleep 0` / `1` is the A/B switch;
`pb_ghost_travel 1` turns ghosts on.

- (Removed 2026-11-30 with the scheduler.) Where the average goes: `PB.Sched.Stats.Spent` kept running ms per scheduler task, `units` (the unit pump) and
  `job:<name>`; swarm and selftest runs write it to result.json as `sched_spent` with `sched_ticks`, so ms per tick of
  each system is spent / ticks. `units_spent` splits the `units` share: `Lap` (each Slow sub-step by name), `Fast`, and
  the drive step's `Pose`, `Steer` and `Train` (ACF's drivetrain AIO or the fake drive). `Fast` splits further into
  `AimPb` (PB's aim maths) / `AimAcf` (ACF's ProcessTurrets) and `FirePb` (PB's fire decision, LOS trace) / `FireAcf`
  (ACF's guns and guidance); the rest of `Fast` is the pose read and the gear-shift call.
- Judge single unit-step spikes on single-map runs. Swarm runs with two or three maps run that many servers at once:
  ws79-ws81 showed one-off 70-100 ms unit steps in cheap phases (pose reads, Sense, Fast, ACF's drivetrain) with no GC
  that tick, while the single-map runs ws75-ws78 never went over 4.7 ms. That is the host scheduling, not PB code.

## Offline baseline (bench, 2026-11-23, after STATE 396)

`luajit dev/tools/bench/pb_bench.lua --sizes 16 --allocprof --seconds 15` and `--only soldiers_fight --soldiers 48`:
PB Lua per 66 Hz tick at 16 vehicles: park 2.6 us (all asleep), park_awake 34.9 us, travel 20.6 us, travel_ghost
3.7 us; 48 soldiers fighting 18-22 us. tblKB/s is mostly the mock's table Vectors (about 90 B per userdata: travel
12.9 UD/tick is ~77 of its 98 KB/s; soldiers_fight 48.6 UD/tick is ~290 of ~300 KB/s), so PB's own Lua garbage is
~20 KB/s for 16 travelling vehicles. The largest inclusive costs are UnitPump -> Slow (route/tactics, 0.5 calls/tick)
and DriveStep (engine pose Vectors). Offline, the remaining work is below the noise; further wins need live numbers
(pb_debug_alloc, frame time with prop2mesh on, see "Checking it live").

### Re-check after the release audit (2026-11-24, STATE 419-446)

Same bench, baseline commit b4ed4c8 (STATE 396) against the audited tree, run back to back from a temporary worktree.
The deterministic columns are identical in all six vehicle scenarios at 16 vehicles (calls, userdata, traces and AIO
calls per tick: park 0.5 / 0.3 / 0 / 0, park_awake 14.4 / 9.5 / 0 / 1.14, travel 13.7 / 13.1 / 0.52 / 1.14,
travel_ghost 17.7 / 6.2 / 1.14 / 0, travel_fake 37.4 / 54.3 / 6.39 / 0, fight 31.9 / 43.3 / 2.77 / 5.71): the audit
added no work to a vehicle's tick. Soldiers: 48 fighting 18.4 us (baseline 18-22).

Method note: "Lua us" was not usable that night. Five interleaved runs of park_awake gave 26-67 us for the old commit
and 46-66 us for the new one, on a machine doing other work; a single run against a number from another day (34.9)
looked like a 23 % regression and was noise. Compare the count columns, or interleave old and new several times.

## Next candidates

- `Entity:SetPreventTransmit` for parts hidden by the render trim (never drawn, still networked): fewer client
  entities; risk: client-side traces and prediction on those parts.
- Off-screen fights resolved without full ballistics when no human is near either side.
- Fewer recycles (each is a new paste, up to 100 ms): 64 per hour on gm_guadalcanal, mostly water and stuck.
- Outside PB (owner's call): ACF turret slew could reuse Angles; arw_afflictions churns ~1 MB/s.
