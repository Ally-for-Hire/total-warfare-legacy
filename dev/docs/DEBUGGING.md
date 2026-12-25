# Debugging Total Warfare

Everything here is server console or superadmin only, validated and rate-limited, and reads fine in a headless
dedicated-server console. When it is off it costs nothing: the observer hooks test one boolean and no task runs.

## Turn it on

| How | Effect |
| --- | --- |
| `tw_debug_record 1` | Flight recorder, invariant checks, black-box dumps. Archived. |
| `tw_debug_draw 1` | Only the `debugoverlay` path/aim lines (listen server, `developer 1`); the recorder stays off. |
| `data/tw_bases/debug/autostart.txt` exists | Sets `tw_debug_record 1` at boot (dedicated servers, test runs). |
| `tw_debug_overlay <layers>` | Superadmin overlay in your own client (needs no recorder). |

When on, three extra timers run: `TW_DebugPoll` (0.5 s), `TW_DebugInvariants` (5 s) and `TW_DebugAutosave` (30 s, a
dump written as a yielding job). `tw_debug_perf` shows their cost.

## Symptom -> command

| Symptom | Run | What to read |
| --- | --- | --- |
| A vehicle sits still | `tw_debug_why <id\|look>` | One sentence: no order, waiting for a route, holding at goal, stuck/unstuck, throttle but no movement (wedged, dead engine). |
| A vehicle will not shoot | `tw_debug_why <id\|look>` | Spawn protection (just spawned at home), guns paused after an ACF gun error, no gun, no ammo, no target, no line of sight, turret still traversing. |
| Everything about one vehicle | `tw_debug_unit <id\|look>` | Order, path, target, stuck count, faults, last hit, its last 10 events. |
| Which ids exist | `tw_debug_units` | One line per unit, with the "why not moving" sentence. |
| A base does not build | `tw_debug_base [name]` | Active/paused, money, pending, max, last spawn error and backoff, recent purchases. |
| It keeps buying the same thing | `tw_debug_adapt [role:MBT]` | Adaptive estimates per option (wins/losses), recent purchases. |
| Routes are odd or units get stuck at one spot | `tw_debug_nav`, `tw_debug_overlay nav,paths` | Nav source, components, queue, the node under your crosshair; magenta overlay edges are bad (one-way, cross-component, very long or steep). |
| Vehicles end up in water | `tw_debug_water [x y z]` | Every non-amphibious vehicle in water now: its order, route, nearest nav node and next waypoints marked wet or dry; with a point, whether TW sees water there. |
| Memory keeps growing over a long session | `tw_debug_mem` | TW's retained memory by subtable (about 20 MB of a 300 MB server heap on gm_construct, most of it decoded dupes) and keys that are removed entities, per table: a leak shows as a growing dead-key count. |
| Did a mobility fix help? | `tw_debug_course <base> <zone> <1-8> <dupe>` | A repeatable drive test: that many of one dupe from the paused base to the zone, each scored (arrival time, stalls, water escapes, recycled, killed, timeout); summary in the console and `data/tw_live/course.json`. Compare runs of the same course, not live wars (their vehicle mix and learned memory differ). `tw_debug_course_stop` ends one early. |
| Spawns fail ("no clear spawn spot") | `tw_debug_overlay spawn` | Red spheres are ring candidates that fail the ground/nav check, labelled with the reason. |
| Server hitches | `tw_debug_perf` | Server tick avg and peak, running jobs, paste times and their slowest parts, recorder cost. |
| "What happened?" | `tw_debug_events [filter]` | Last events. Filter: `kind=death,stall unit=7 base=red since=60 last=50 words`. |
| A unit died for no clear reason | `tw_debug_events kind=death` | Cause (killer class or unit, removal, watchdog, Lua errors). Its own dump is in `data/tw_bases/debug/*_death_u<id>_*.json`. |
| Keep evidence | `tw_debug_dump [unit id]` | Writes a dump now and prints the path. |
| A console line `[TW-debug] INVARIANT ...` | `tw_debug_events kind=invariant` | Each finding names the suspected cause (see Invariants). |

Kinds: spawn, purchase, order, path, target, stall, recycle, death, plan, capture, lost, squad, missile, error (TW Lua
error), fault (another addon's error, recorded once per message), invariant, action, note.

## Actions (logged as `action` events)

| Command | Does |
| --- | --- |
| `tw_debug_kill <id\|look>` | Kills the unit (cause `tw_debug_kill`). |
| `tw_debug_recycle <id\|look>` | Recycles it for the usual refund. |
| `tw_debug_teleport <id\|look> [x y z]` | Moves the contraption to your crosshair (or x y z from the console) and repaths. |
| `tw_debug_order <id\|look> <capture\|defend\|attack\|retreat\|hold> [zone\|here]` | Gives one order; the commander may reassign at its next plan. |
| `tw_debug_pause <base> [0\|1]` | Toggles the base's production/planning (`BaseActive`). |
| `tw_debug_spawn <base> <library id or name words>` | Queues a free paste of that dupe for the base. |
| `tw_debug_timescale <0.1-4>` | Dev only (`tw_dev 1`, lua/tw/dev/sv_debug_dev.lua; not shipped): `game.SetTimeScale`; set 1 to restore. |

`look` = the TW vehicle under your crosshair, else the nearest one within 800 u of where you aim.

## Overlays

`tw_debug_overlay units,paths,nav,zones,spawn,missiles,plan` (or `all`, or `off`). The server sends one compact frame
twice a second to each subscribed superadmin (max 4), for things within 7000 u (nav: 1600 u). Layers: unit labels
(id, type, order, zone, health, STUCK) and red aim lines; cyan remaining paths; nav nodes/edges (magenta = bad);
zones coloured by owner with capture progress; spawn candidates (green ok / red with reason); AT missile tracks;
base HQ labels and the plan (goal points with unit counts).

## Dumps

`data/tw_bases/debug/<map>_<yyyymmdd_hhmmss>_<reason>[_u<id>]_<n>.json`, plus `<map>_live.json` every 30 s. Reasons:
`error` (a TW Lua error; at most one per 20 s, 20 per map), `death` (that unit's last 40 events and its track; 60 per
map), `manual`/`unit` (`tw_debug_dump`), `shutdown`. The folder is pruned to the newest 300 files when recording starts.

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
| TW NPCs in no live squad | squad dropped without removing members |
| same task/job heaviest in 3+ slow ticks in 60 s | unbounded work per call; should yield |
| a TW table grew on each of 6 checks (and > 64) | entries added, never removed |

Each finding prints once per 60 s per key: `[TW-debug] INVARIANT <what> -- suspected cause: <why>`.

## Owner checklist (client side; not verifiable headless)

The server packer and the shared codec are tested headless (`dev/tests/run_tests.lua`); the drawing code in
`lua/tw/cl_debug.lua` has only been syntax-checked. On a listen server as superadmin:

1. `tw_debug_overlay all` -> "overlay on" in console; labels above TW vehicles, cyan paths, zone spheres.
2. Look at the ground near a base -> blue nav edges, magenta bad ones; `tw_debug_overlay spawn` -> green/red spheres with reasons.
3. `tw_debug_why look` on a vehicle -> two sentences that match what you see.
4. `tw_debug_overlay off` -> everything disappears; no Lua errors in console.
5. A non-superadmin running `tw_debug_overlay all` gets "superadmin only".
