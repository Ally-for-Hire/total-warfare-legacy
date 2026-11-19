# Parallelism and outsourcing (task R1, first pass, 2026-11-19)

Owner request: find every means of parallelizing and especially moving work off the main thread or out of run time,
including GMod binaries. Method here: read installed GMod source, our own measurements (STATE.md 1.3, 1.5, 1.8, 1.9),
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
| 1 | **Pre-decode at build/install time.** Ship the bundled dupes already decoded into a compact PB format (tools/ad2_decode.py is the oracle). | decode 185-764 ms per dupe, ~5.5 s total, paid at every map start now | none | **Do first.** Removes the cost entirely; loads with `util.JSONToTable`/`file.Read`. Measure load time vs AD2 decode (not yet measured). |
| 2 | **Own decoder on a string, no temp file.** AD2's `deserialize` writes and reads `data/ad2temp.txt` through globals (`sh_codec.lua:336`). | **measured (P3): `util.Decompress` is 1-7 ms, AD2 decode 158-773 ms, so ~99 % is the Lua deserializer** | none | **Now the top item** (task P4). Beats shipping pre-decoded data (7.2 MB, 11-112 ms load) because it also handles custom dupes. |
| 3 | **Cache derived data on disk** (nav graph, per-dupe profile and price, capability inventory). | nav build, profiling | none | Do with the adaptive-choice persistence (R2). |
| 4 | **Warm-up jobs at map start.** Done for infantry and vehicles. | first-use stalls 0.4-1.8 s (fixed) | none | Done (1.8, 1.9). Same pattern for any new first-use cost. |
| 5 | **Spread work across ticks inside the Budget.** | paste 122-232 ms (P1), zone generation | none | P1. |
| 6 | **`file.AsyncRead` for file loads.** Documented as asynchronous with a callback; broken in the Menu state only. | reading dupe/pack/persist files | none (engine) | Cheap to adopt for loading, but our cost is decode, not reads: low payoff. *Unverified that it never blocks.* |
| 7 | **Lua Lanes (`gmod_lanes`)**: native module giving separate Lua states on threads. | A*, geometry batches on a copied graph; deserialization if done in pure Lua | yes (binary + Lua loader) | Candidate for pathfinding only: a lane has no GMod API, so it can run pure-Lua search on plain tables and return a path. Needs copies of data in and out. *Unverified: stability on current GMod, server install.* |
| 8 | **Small purpose-built module** (C++ or Rust via `gmodx`) doing LZMA + deserialize + A* on worker threads with a polled result queue. | everything heavy and pure | yes, we would own it | Highest ceiling, highest risk (crash = server down, 32/64-bit builds, signing/distribution). Only if 1-7 are not enough; must degrade to the pure-Lua path. |
| 9 | **`gmsv_async_stdout`**: moves `-condebug` log writes to a thread. | our test servers write a large console.log (`-condebug`) | yes (small, existing) | Test-harness only, low value: our servers are short-lived. Note for production servers with noisy logs. |
| 10 | **Separate helper process** for offline work (precompute files PB reads). | build-time only | tool, not runtime | Fine for tools/ (we already use Python); never required at runtime. |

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
but the server operator must install it. All of these argue for the optional-driver rule in PLAN.md.

## 5. Open measurements

- `util.Decompress` time vs `AdvDupe2.Decode` time on the 16 dupes.
- Load time of a pre-decoded PB format vs decode.
- Real A* cost on a large map with many units (probe `nav_paths`).
- Whether `file.AsyncRead` ever blocks for small files.

## Sources (web, not installed)

- gmod_lanes: https://github.com/danielga/gmod_lanes
- gmodx (Rust, Tokio tasks): https://docs.rs/crate/gmodx/0.14.0/source/src/tokio_tasks.rs
- gmsv_async_stdout: https://rustrepo.com/repo/WilliamVenner-gmsv_async_stdout-rust-filesystem
- Creating Binary Modules (Facepunch wiki): https://wiki.facepunch.com/gmod/Creating_Binary_Modules
- file.AsyncRead (Facepunch wiki): https://wiki.facepunch.com/gmod/file.AsyncRead
- util.Decompress (Facepunch wiki): https://wiki.facepunch.com/gmod/util.Decompress
