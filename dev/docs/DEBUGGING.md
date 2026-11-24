# Debugging PB NPC Bases

Everything here is server console or superadmin only, validated and rate-limited, and reads fine in a headless
dedicated-server console. When it is off it costs nothing: the observer hooks test one boolean and no task runs.

## Turn it on

| How | Effect |
| --- | --- |
| `pb_debug_record 1` | Flight recorder, invariant checks, black-box dumps. Archived. |
| `pb_debug_draw 1` | Only the `debugoverlay` path/aim lines (listen server, `developer 1`); the recorder stays off. |
| `data/pb_bases/debug/autostart.txt` exists | Sets `pb_debug_record 1` at boot (dedicated servers, test runs). |
| `pb_debug_overlay <layers>` | Superadmin overlay in your own client (needs no recorder). |

When on, PB.Sched runs three extra jobs: `debug_poll` (0.5 s, round-robin and budgeted), `debug_invariants` (5 s)
and `debug_autosave` (30 s, a yielding job). `pb_debug_perf` shows their cost.

## Symptom -> command

| Symptom | Run | What to read |
| --- | --- | --- |
| A vehicle sits still | `pb_debug_why <id\|look>` | One sentence: no order, waiting for a route, holding at goal, stuck/unstuck, throttle but no movement (wedged, dead engine). |
| A vehicle will not shoot | `pb_debug_why <id\|look>` | Spawn protection (just spawned at home), guns paused after an ACF gun error, no gun, no ammo, no target, no line of sight, turret still traversing. |
| Everything about one vehicle | `pb_debug_unit <id\|look>` | Order, path, target, stuck count, faults, last hit, its last 10 events. |
| Which ids exist | `pb_debug_units` | One line per unit, with the "why not moving" sentence. |
| A base does not build | `pb_debug_base [name]` | Active/paused, money, pending, max, last spawn error and backoff, recent purchases. |
| It keeps buying the same thing | `pb_debug_adapt [role:MBT]` | Adaptive estimates per option (wins/losses), recent purchases. |
| Routes are odd or units get stuck at one spot | `pb_debug_nav`, `pb_debug_overlay nav,paths` | Nav source, components, queue, the node under your crosshair; magenta overlay edges are bad (one-way, cross-component, very long or steep). |
| Vehicles end up in water | `pb_debug_water [x y z]` | Every non-amphibious vehicle in water now: its order, route, nearest nav node and next waypoints marked wet or dry; with a point, whether PB sees water there. |
| Memory keeps growing over a long session | `pb_debug_mem` | PB's retained memory by subtable (about 20 MB of a 300 MB server heap on gm_construct, most of it decoded dupes) and keys that are removed entities, per table: a leak shows as a growing dead-key count. |
| Did a mobility fix help? | `pb_debug_course <base> <zone> <1-8> <dupe>` | A repeatable drive test: that many of one dupe from the paused base to the zone, each scored (arrival time, stalls, water escapes, recycled, killed, timeout); summary in the console and `data/pb_live/course.json`. Compare runs of the same course, not live wars (their vehicle mix and learned memory differ). `pb_debug_course_stop` ends one early. |
| Spawns fail ("no clear spawn spot") | `pb_debug_overlay spawn` | Red spheres are ring candidates that fail the ground/nav check, labelled with the reason. |
| Server hitches | `pb_debug_perf` | Scheduler avg/p50/p99/peak, task list, the last slow ticks split into task/units/job, paste times, recorder cost. |
| "What happened?" | `pb_debug_events [filter]` | Last events. Filter: `kind=death,stall unit=7 base=red since=60 last=50 words`. |
| A unit died for no clear reason | `pb_debug_events kind=death` | Cause (killer class or unit, removal, watchdog, Lua errors). Its own dump is in `data/pb_bases/debug/*_death_u<id>_*.json`. |
| Keep evidence | `pb_debug_dump [unit id]` | Writes a dump now and prints the path. |
| A console line `[PB-debug] INVARIANT ...` | `pb_debug_events kind=invariant` | Each finding names the suspected cause (see Invariants). |

Kinds: spawn, purchase, order, path, target, stall, recycle, death, plan, capture, lost, squad, missile, error (PB Lua
error), fault (another addon's error, recorded once per message), invariant, action, note.

## Actions (logged as `action` events)

| Command | Does |
| --- | --- |
| `pb_debug_kill <id\|look>` | Kills the unit (cause `pb_debug_kill`). |
| `pb_debug_recycle <id\|look>` | Recycles it for the usual refund. |
| `pb_debug_teleport <id\|look> [x y z]` | Moves the contraption to your crosshair (or x y z from the console) and repaths. |
| `pb_debug_order <id\|look> <capture\|defend\|attack\|retreat\|hold> [zone\|here]` | Gives one order; the commander may reassign at its next plan. |
| `pb_debug_pause <base> [0\|1]` | Toggles the base's production/planning (`BaseActive`). |
| `pb_debug_spawn <base> <library id or name words>` | Queues a free paste of that dupe for the base. |
| `pb_debug_timescale <0.1-4>` | Dev only (`pb_dev 1`, lua/pb/dev/sv_debug_dev.lua; not shipped): `game.SetTimeScale`; set 1 to restore. |

`look` = the PB vehicle under your crosshair, else the nearest one within 800 u of where you aim.

## Overlays

`pb_debug_overlay units,paths,nav,zones,spawn,missiles,plan` (or `all`, or `off`). The server sends one compact frame
twice a second to each subscribed superadmin (max 4), for things within 7000 u (nav: 1600 u). Layers: unit labels
(id, type, order, zone, health, STUCK) and red aim lines; cyan remaining paths; nav nodes/edges (magenta = bad);
zones coloured by owner with capture progress; spawn candidates (green ok / red with reason); AT missile tracks;
base HQ labels and the plan (goal points with unit counts).

## Dumps

`data/pb_bases/debug/<map>_<yyyymmdd_hhmmss>_<reason>[_u<id>]_<n>.json`, plus `<map>_live.json` every 30 s. Reasons:
`error` (a PB Lua error; at most one per 20 s, 20 per map), `death` (that unit's last 40 events and its track; 60 per
map), `manual`/`unit` (`pb_debug_dump`), `shutdown`. The folder is pruned to the newest 300 files when recording starts.

```
{ "meta":   { map, reason, time, curtime, t0, version, events_total, ring, unit },
  "events": [ { t, k, u, b, m, d } ],           t = CurTime, k = kind, u = unit id, b = base, m = text, d = data
  "tracks": { "<id>": { base, role, name, dead, pts: [x, y, t, ...] } },   one point per 2 s, decimated past 120
  "zones":  [ { name, pos, r, owner } ], "bases": [ { name, pos, col, points, stats, last_error } ],
  "perf":   { avg_ms, p50, p99, peak_ms, tasks, jobs, slow, paste, recorder_ms, invariant_ms, lua_kb },
  "adapt":  { "<context>": { "<option>": [wins, losses] } } }
```

## Invariants (every 5 s while recording)

| Finding | Suspected cause printed |
| --- | --- |
| unit alive with no valid entities | contraption removed without `Unit:Die` |
| order but no path for 20 s | nav request stuck in the queue, or Repath never ran / empty graph |
| negative money | double charge or a refund that subtracts |
| PB NPCs in no live squad | squad dropped without removing members |
| same task/job heaviest in 3+ slow ticks in 60 s | unbounded work per call; should yield |
| a PB table grew on each of 6 checks (and > 64) | entries added, never removed |

Each finding prints once per 60 s per key: `[PB-debug] INVARIANT <what> -- suspected cause: <why>`.

## Offline tools

| Command | Output |
| --- | --- |
| `python dev/tools/debugrun.py --slot N --maps gm_construct --duration 150 --seed 11 --keep-going --tag T` | A swarm run with the recorder on from boot; dumps copied to `dev/tools/runs/<run>/debug/`. |
| `python dev/tools/debugrun.py --ab ...one map...` | Two clones of that map at once, recorder on (`-1`) and off (`-2`). |
| `python dev/tools/timeline.py <run> [--kind death,stall] [--unit 7]` | Merged timeline in the console and `dev/tools/runs/<run>/timeline.html` (tracks, deaths, stalls, captures, zones, bases, filterable events). Works on plain swarm runs too (probe samples). |
| `python dev/tools/diffruns.py <runA> <runB>` | Key metrics side by side (PB ms, worst tick, counters, errors, events by kind). |

## Owner checklist (client side; not verifiable headless)

The server packer and the shared codec are tested headless (`dev/tests/run_tests.lua`); the drawing code in
`lua/pb/cl_debug.lua` has only been syntax-checked. On a listen server as superadmin:

1. `pb_debug_overlay all` -> "overlay on" in console; labels above PB vehicles, cyan paths, zone spheres.
2. Look at the ground near a base -> blue nav edges, magenta bad ones; `pb_debug_overlay spawn` -> green/red spheres with reasons.
3. `pb_debug_why look` on a vehicle -> two sentences that match what you see.
4. `pb_debug_overlay off` -> everything disappears; no Lua errors in console.
5. A non-superadmin running `pb_debug_overlay all` gets "superadmin only".

## Hooks that would make the recorder more precise (not added; other workers own these files)

- `sv_unit_route.lua` `Unit:SetOrder`: `hook.Run("PB_UnitOrder", self, Order)` (now detected by polling, up to 0.5 s late).
- `sv_unit_route.lua` `Unit:Repath` callback: `hook.Run("PB_UnitPath", self, Path)` (also polled).
- `sv_vehicles.lua` `FindSpawnSpot`: `hook.Run("PB_SpawnProbe", Pos, Ok, Reason)` for real hull/nav rejects in the spawn overlay.
- `sv_commander.lua` `Produce`: `hook.Run("PB_Purchase", Base, Entry, BuyCtx, Cands)` (purchases are logged at `PB_UnitReady`, so failed pastes are only seen through `LastError`).
- `sv_scheduler.lua`: a `PB_SchedError` hook in the task/job error paths (now caught through `OnLuaError`).
- Done: the draw convar is now `pb_debug_draw`, and `pb_debug` is the status command (alias of `pb_debug_status`).

## Verified (2026-11-19, run dbg-ab, gm_construct 150 s, seed 11, recorder on vs off side by side)

- No PB errors in either clone. Recorder clone: 252 events, `gm_construct_live.json` written, 4 invariant findings
  (warm-up jobs `veh_warmup`/`inf_warmup` and `vehicle_paste` heaviest in repeated slow ticks: known paste hitches).
- Overhead: PB mean 0.554 ms/tick on vs 0.555 off; worst server tick 582 vs 604 ms (paste-dominated, noise);
  recorder 0.029 ms per poll, invariants 0.22 ms per 5 s check.
- Not exercised live: death and error dumps (no PB unit was killed, no PB error), commands from a client, overlays.
