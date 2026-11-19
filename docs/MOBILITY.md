# Mobility (task "mobility")

- Stall causes are named per unit in `Unit:Classify` (hold, halt, arrived, yield, recover, noorder deliberate; flipped, nopath,
  blocked_unit, blocked_world, nodrive, stuck_driving faults). `[PB-stall]` log lines and `tools/analyze.py` report them.
- Unstick ladder (rungs 1-4: re-path with decaying bad nodes, reverse+turn, upright nudge when unobserved, alternate route),
  route/spot learning via PB.Adapt, width-aware time-sliced A* (worst slice 3-5 ms on bigcity).
- Never-moving vehicles with no powered wheels or tracks (e.g. the bundled Bandidi helicopter, typed MBT by pack metadata) are benched and refunded after 8 s (E.Immobile).
- Maps: swarm.py MAP_GMAS now also has awm_bigcity, gm_city25 and seven emp_* maps from Workshop item 3409406786 (already installed; not smoke-tested).

## Results (seed 11, 600 s, tags mob-1 / mob-2)
Non-SPG units travelling >1500 u: lite 10/24 -> 16/27; improved 18/37 (mob-1). Gate (90%) NOT met: many units hold deliberately, and
some dupes never drive (WTV-12/WPV-12 transports, Bandidi helicopter). mob-2 improved hung the server (heartbeat stop, no PB error): root cause and fix in docs/HANG.md (Nav grid walk on an inf position).
