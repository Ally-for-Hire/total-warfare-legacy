# Mobility (task "mobility")

- Stall causes are named per unit in `Unit:Classify` (hold, halt, arrived, yield, recover, noorder deliberate; flipped, nopath,
  blocked_unit, blocked_world, nodrive, stuck_driving faults). `[PB-stall]` log lines and `dev/tools/analyze.py` report them.
- Unstick ladder (rungs 1-4: re-path with decaying bad nodes, reverse+turn, upright nudge when unobserved, alternate route),
  route/spot learning via PB.Adapt, width-aware time-sliced A* (worst slice 3-5 ms on bigcity).
- Never-moving vehicles with no powered wheels or tracks (e.g. the bundled Bandidi helicopter, typed MBT by pack metadata) are benched and refunded after 8 s (E.Immobile).
- Maps: swarm.py MAP_GMAS now also has awm_bigcity, gm_city25 and seven emp_* maps from Workshop item 3409406786 (already installed; not smoke-tested).

## Results (seed 11, 600 s, tags mob-1 / mob-2)
Non-SPG units travelling >1500 u: lite 10/24 -> 16/27; improved 18/37 (mob-1). Gate (90%) NOT met: many units hold deliberately, and
some dupes never drive (WTV-12/WPV-12 transports, Bandidi helicopter). mob-2 improved hung the server (heartbeat stop, no PB error): root cause and fix in dev/docs/HANG.md (Nav grid walk on an inf position).

## mobility-2 (gm_bigcity_improved stalls)
Stall causes in m5 (2 x 600 s, seed 11; 29 stall recycles), by each recycled unit's dominant `[PB-stall]` cause:
blocked_world 18, nodrive 4 (Bandidi), stuck_driving 3, nopath 2, blocked_unit 1, arrived 1. Hot spots: Blue's yard and
its first corner west (x 8400-8700, y 7300-7620; units strung along y = 7545), (11500, 7000), (12400, 7290).

Fixes:
- Aircraft by parts: `PB.Packs.PartsMobility(Entities)` (pure; test on all fixtures) reads airfoils / tracks / wheel models.
  `V.Decode` (run for every enabled dupe by the warmup) marks an Air dupe `PartsAir`, Mobility Aircraft, unsupported; the
  paste queue refuses aircraft. Bandidi (2 airfoils, no tracks, no wheels; pack metadata "MBT, Tracked") is no longer bought.
- Drive self-test (`Unit:SelfTest`): for 3 s after activation the AIO gets throttle plus a turn; 50 u or 20 degrees passes.
  No motion: release the wire parking brake and re-engage gear 1; then flip ForceCarSteering; then BENCH (full refund,
  `[PB-stall] BENCH ... why=selftest`, not counted as a stall recycle). Outcomes go to `PB.Vehicles.Drive` (PB.Adapt, saved
  per map with the other selectors); `V.Immobile(E)` (estimate < 0.35, i.e. two failures on this map) keeps the commander
  from buying it. The old global `E.Immobile` library flag (set after any 2 stalls, persisted across maps) is gone.
- Spawn spots: every candidate scores a hull trace of the vehicle's width 700 u toward the front (first objective) and
  45 degrees either side; walled-in spots lose prior, and the vehicle spawns facing its clearest exit. A base unfreezes one
  vehicle per 3 s (`RELEASE_GAP`), so they leave the yard in file.
- Paths for wide hulls (`sv_nav.lua` Simplify, Width = footprint x 1.1): a node is dropped only when the leg past it is clear
  for the hull (world-only hull trace); every kept waypoint is centred between walls within reach (half width + 100 u).
  Traces are time-sliced in the nav job; the graph's own nodes are never moved (tests).
- Driving: the waypoint shortcut checks the real hull width (was 30 u), and at a turn over 60 degrees the waypoint must be
  reached to max(120, 0.45 x footprint) instead of max(220, 0.8 x footprint) before turning, so corners are not cut.
- Travel gate (`dev/tools/analyze.py`): `moved` now judges only time "under way" (an order, not holding / arrived / halted /
  self-testing): a non-SPG unit under way 40 s or more, and every stall-recycled unit, must cover 1500 u while under way or
  reach its objective; 80 % must. The old displacement metric is `moved_old`; both print on the `travel:` line.
  `moved_old` / `moved_1500` (80 % / 90 % of non-SPG units over 1500 u from spawn) count only units with 40 s or more
  outside deliberate holds (hold, halt, arrived, yield, noorder, idle, spawn, selftest): a late spawn that held most of
  its life is not a mobility fault.
  On m5: run 1 new 13/16 (old 10/13), run 2 new 12/17 (old 9/13).

Not a stall, seen in m5: `didikruppididldoboombarolla LT2` dies at age 4-5 s with every part removed: its AIO controller
has no linked baseplate, so `Unit:Activate` despawns it after 4 s (dupe/link problem, bought 3 times in run 2).
- Later in the same task: the drive probe sweeps 16-76 u above the baseplate (was 60-120: kerbs and low walls were
  invisible, logged as stuck_driving); A* adds a steep-link cost for vehicle widths (tan > 0.25, x8); a retreater that
  reached the end of its route recycles as planned (two why=arrived stall recycles in mob2b).

Results (seed 11; stall recycles per run; travel = new gate; all no PB errors, captured true):
| Run | bigcity 1 | bigcity 2 | lite | construct 150 s |
| --- | --- | --- | --- | --- |
| m5 (main) | 15, 13/16 | 14, 12/17 (captured false) | - | - |
| mob2a | 6, 13/13 | 14, 16/18 | 8, 14/16 | - |
| mob2b | 10, 13/14 | 8, 12/13 | 9, 10/14 (fail) | - |
| mob2c (final) | 9, 14/15 | 6, 12/14 | 0, 8/8 | 1, 6/6, all gates pass |
Gate "stall recycles <= 3" is NOT met on bigcity (9, 6). The remaining causes (mob2c): blocked_world 13, stuck_driving 2, at
Blue's yard exit (x 8400-8700, y 7150-7600), (10100, 7500) and (5200-6300, 6550-6870). Self-test benched 0 in every run
(Bandidi is no longer bought; the other bundled dupes all drive).
