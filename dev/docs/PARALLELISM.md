# Parallelism and outsourcing (task R1, first pass, 2026-11-19)

Owner request: find every means of parallelizing and especially moving work off the main thread or out of run time,
including GMod binaries. Method here: read installed GMod source, our own measurements (dev/STATE.md 1.3, 1.5, 1.8, 1.9),
and two web searches. **Nothing external was installed or run.** Rows marked *unverified* are claims from search
results or reading, not tests.

## 1. Ground rules found

- Lua runs on one thread. Background work must hand results back to the main thread: the Rust framework `gmodx`
  comments that the Lua state may only be touched from the main thread, and its async runtime is Tokio with worker
  threads (convar `GMODX_WORKER_THREADS`, default 2). *Unverified beyond the source listing.*
- Binary modules are named `gmsv_<name>_win64.dll` / `_win32.dll` (server realm) per the Facepunch "Creating Binary
  Modules" page. A dedicated server must have the module file installed and loaded with `require`; we cannot rely on
  a player's or Workshop subscription for it. *Unverified: Workshop distribution rules for binaries.*
- PB's rule for outside code stands: optional, behind a driver, correct without it, skipped if it fails to load.

## 2. Candidates, ranked by payoff vs risk

| # | Idea | Targets (measured cost) | Needs outside code? | Verdict |
| --- | --- | --- | --- | --- |
| 1 | **Pre-decode at build/install time.** Ship the bundled dupes already decoded into a compact PB format (dev/tools/ad2_decode.py is the oracle). | decode 185-764 ms per dupe, ~5.5 s total, paid at every map start now | none | **Do first.** Removes the cost entirely; loads with `util.JSONToTable`/`file.Read`. Measure load time vs AD2 decode (not yet measured). |
| 2 | **Own decoder on a string, no temp file.** AD2's `deserialize` writes and reads `data/ad2temp.txt` through globals (`sh_codec.lua:336`). | **measured (P3): `util.Decompress` is 1-7 ms, AD2 decode 158-773 ms, so ~99 % is the Lua deserializer** | none | **Now the top item** (task P4). Beats shipping pre-decoded data (7.2 MB, 11-112 ms load) because it also handles custom dupes. |
| 3 | **Cache derived data on disk** (nav graph, per-dupe profile and price, capability inventory). | nav build, profiling | none | Do with the adaptive-choice persistence (R2). |
| 4 | **Warm-up jobs at map start.** Done for infantry and vehicles. | first-use stalls 0.4-1.8 s (fixed) | none | Done (1.8, 1.9). Same pattern for any new first-use cost. |
| 5 | **Spread work across ticks inside the Budget.** | paste 122-232 ms (P1), zone generation | none | P1. |
| 6 | **`file.AsyncRead` for file loads.** Documented as asynchronous with a callback; broken in the Menu state only. | reading dupe/pack/persist files | none (engine) | Cheap to adopt for loading, but our cost is decode, not reads: low payoff. *Unverified that it never blocks.* |
| 7 | **Lua Lanes (`gmod_lanes`)**: native module giving separate Lua states on threads. | A*, geometry batches on a copied graph; deserialization if done in pure Lua | yes (binary + Lua loader) | Candidate for pathfinding only: a lane has no GMod API, so it can run pure-Lua search on plain tables and return a path. Needs copies of data in and out. *Unverified: stability on current GMod, server install.* |
| 8 | **Small purpose-built module** (C++ or Rust via `gmodx`) doing LZMA + deserialize + A* on worker threads with a polled result queue. | everything heavy and pure | yes, we would own it | Highest ceiling, highest risk (crash = server down, 32/64-bit builds, signing/distribution). Only if 1-7 are not enough; must degrade to the pure-Lua path. |
| 9 | **`gmsv_async_stdout`**: moves `-condebug` log writes to a thread. | our test servers write a large console.log (`-condebug`) | yes (small, existing) | Test-harness only, low value: our servers are short-lived. Note for production servers with noisy logs. |
| 10 | **Separate helper process** for offline work (precompute files PB reads). | build-time only | tool, not runtime | Fine for dev/tools/ (we already use Python); never required at runtime. |

## 3. Recommended order

1. Pre-decoded dupes (row 1) together with measuring row 2: add `util.Decompress`-only and AD2-decode timings to the
   paste bench. Expected result: decode cost at map start goes from ~5.5 s to near zero.
2. Persisted derived data (row 3), with R2.
3. P1 incremental paste (row 5) for the remaining 122-232 ms.
4. Only then evaluate a threaded pathfinder (row 7) with a measurement of real A* cost under load (currently
   `nav_paths` shows 0-46 ms in the worst ticks, so it is not yet a bottleneck: **do not build it before the numbers say so**).

## 4. Risks for any binary module

Server crash on load or at runtime (the main server already has many crash dumps); platform and 32/64-bit builds;
hostile-code rule (a module runs with full process rights); update breakage; players' client does not need it
but the server operator must install it. All of these argue for the optional-driver rule in dev/PLAN.md.

## 5. Open measurements

- `util.Decompress` time vs `AdvDupe2.Decode` time on the 16 dupes.
- Load time of a pre-decoded PB format vs decode.
- Real A* cost on a large map with many units (probe `nav_paths`).
- Whether `file.AsyncRead` ever blocks for small files.

## 6. Measured hitches and heap (task perf, 2026-11-19)

Runs `perf-1`, `perf-600`, `perf-2` (`python dev/tools/analyze.py <tag>-<map>`; the scheduler now keeps the first 12
slow ticks and how much GC freed inside each one).

**Start-up, gm_bigcity_improved (same shape on construct):** before play, `veh_warmup` used to decode and precache a
dupe in one tick (899 ms). It now yields between model precaches: 13 ticks of 31-306 ms, the worst being one
`util.PrecacheModel` (not divisible). First play tick: 261-295 ms, of which `commander.infantry` -> `inf.spawn` is
264-280 ms (first NPC spawn; infantry area, not this task). *Fixed (round 3):* the cost was the first `weapon_acf_bazooka` (272-308 ms cold,
probe `inf_warm`), which the warm-up never created. `sv_infantry_warmup.lua` now builds each warm-up NPC like
`SpawnSoldier` (squad, spawn flags, `Activate`, every weapon a kind fields including `Inf.ATWeapon()`); perf3-a..e have
no slow `inf.spawn` tick at play start. Tick at t=1 s: 261-295 ms; afterwards no tick over 100 ms
except pastes (perf-2 bigcity: ticks over 100 ms only at t=1 and t=5).

**Steady state, gm_bigcity_improved (600 s):** PB mean 0.55 ms/tick, server tick mean 15.26 ms (15.15 = on time).
Ticks over 100 ms: 34 in 600 s, all 100-260 ms, at pastes, unit steps or GC steps. The heap swings 52 -> 177 MB per GC
cycle: the server makes ~120 MB of garbage per cycle, and LuaJIT GC steps of 20-25 MB inside a single tick cost
~100 ms. That garbage is the next server-wide target (PB's per-tick closures are already gone, commit 7ed6bdc).

**P5 heap floor (per-fifth minimum, MB):** flatgrass 50.9, 72.9, 70.6, 73.1, 79.3; bigcity_improved 51.1, 75.6,
84.0, 84.0, 83.2 (g3 before this branch, flatgrass: 59.2, 69.0, 71.0, 75.2, 86.1). Bigcity is flat after warm-up;
flatgrass still rises ~6 MB over 8 min (gate: 5 MB per 10 min, so borderline, **not proven flat**). The census
finds no PB owner: every PB list is trimmed (units, squads, missiles, slow ticks capped, adaptive stats evicted, path
cache reset every 120 s), PB subsystem entry counts track live units, and the only growing global is `ACF`
(+2.5k entries on flatgrass, far under 1 MB). Unattributed remainder: entity Lua tables, strings and userdata (the
census counts tables only). Next step: a census of `ents.GetAll()` table sizes by class, and a run with PB idle
(no bases) for the same 600 s to split PB-caused from map/addon growth.

**Idle GC (round 3, `sv_scheduler.lua` `GcIdle`).** LuaJIT collects incrementally, but the work is paid by whoever
allocates while a cycle runs, so a paste (ACF builds a fresh mesh per part) pays the sweep. Each tick PB spends the
budget it did not use, capped at `Sched.GcMs` = 1 ms, on `collectgarbage("step", 0)` (one small basic step each).
It helps only once the heap has grown past the lowest heap seen since its last cycle times the collector's own pause
(read with `setpause` and restored at once; GC parameters are never left changed). First version started cycles at
1.5x (perf3-b): 18-21 cycles in 150 s, each with an atomic phase LuaJIT cannot split, and seconds with a tick over
100 ms went to 7 and 7. With the native pause (perf3-c) PB finishes about one cycle per 150 s and the collector the
rest; A/B against GcMs = 0 is in dev/docs/PASTE.md 3e (worst paste 40 vs 104 ms on construct). Cost: 1.5 s of steps per
150 s (~0.15 ms/tick in 150 s runs, 5.4 s per 600 s = ~0.14 ms/tick). Residue: 50-54 single steps per 600 s take
70-97 ms and free nothing (`gc_long_last`: mark or atomic phase, which LuaJIT cannot split). They happen with or
without PB; PB only decides that they land in a light PB tick instead of on top of other work. 600 s flatgrass before
(perf-600) / after (perf3-600): seconds with a tick over 100 ms 27 / 21, over 50 ms 66 / 74, mean tick 15.31 / 15.30.
The atomic phase's cost grows with the number of live userdata and written-to tables; less server garbage is the only
lever left (the largest PB-visible source is ACF's per-part volumetric mesh, dev/docs/PASTE.md 3e).

**P5, round 3 (perf3-600, 600 s flatgrass + construct, census now includes entity Lua tables by class `E.`/`N.` and
the registry `R.`):** heap floor per fifth flatgrass 47.0, 70.6, 71.1, 73.3, 76.7; construct 50.7, 70.8, 75.5, 77.7,
79.1 MB: still ~+6-8 MB over fifths 2-5, **not proven flat, owner not named**. Ruled out: live entities are flat
(~800-1100, 6 units all run), entity-table growth from t=20 s follows the live count per class (more vehicles than
at t=20, not leaked wrecks), PB lists are bounded (`U.LastAttacker` "growth" is the census counting the referenced
unit's whole table, not a leak), `G.ACF` +250-500 entries. Remaining candidates are invisible to a table census:
strings, userdata, upvalues. Next step unchanged: a 600 s run with PB idle (no bases) to split PB from map/addons.

## Sources (web, not installed)

- gmod_lanes: https://github.com/danielga/gmod_lanes
- gmodx (Rust, Tokio tasks): https://docs.rs/crate/gmodx/0.14.0/source/src/tokio_tasks.rs
- gmsv_async_stdout: https://rustrepo.com/repo/WilliamVenner-gmsv_async_stdout-rust-filesystem
- Creating Binary Modules (Facepunch wiki): https://wiki.facepunch.com/gmod/Creating_Binary_Modules
- file.AsyncRead (Facepunch wiki): https://wiki.facepunch.com/gmod/file.AsyncRead
- util.Decompress (Facepunch wiki): https://wiki.facepunch.com/gmod/util.Decompress
