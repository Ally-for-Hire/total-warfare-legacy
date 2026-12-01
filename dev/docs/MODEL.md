# PB as a formal problem

What PB has to compute, the least any correct implementation must do for each feature, what PB does, and where the gap
is. Measurements: `dev/tools/bench/pb_bench.lua` (offline, counting mock engine, dev/docs/BENCH.md) and the owner's live
reports (dev/docs/PERF.md). Every "now" figure below is measured, not estimated, unless marked.

## 1. The structure

PB is a discrete-time controller running inside the server tick (period Δ = 1/66 s).

**World state** X_t (owned by the engine): vehicles V (|V| = N, each a contraption of q parts, f of them free
physical bodies, the rest parented), soldiers S (|S| = s), human players H (|H| = h), zones Z, bases B, map geometry.
Every entity has a position p, velocity, health, side σ(e).

**PB state** Σ_t (owned by PB): per base economy and plan; per unit order, route, memory, brain records; per squad
order; nav lattice L (cells C, edges E); learned tables.

**Observations** O_t ⊆ X_t: PB reads the world only through engine queries (positions, traces, physics objects).
Each query type k has a cost c_k and may create u_k userdata.

**Outputs** Y_t: per unit the AIO inputs a_t ∈ {W,A,S,D,Brake}×{Fire1..3,Smoke} and an aim point; per unit or squad an
order; per base a purchase (a paste: q entity creations); per player a few network messages; entity state changes
(freeze, NoDraw, engine/turret on-off).

**Policies.** π_gen: intel → orders (per base, period 1 s); π_unit: (obs, memory) → actions (per unit); π_inf: per
squad and soldier; π_prod: economy → purchases; π_pres: state → client messages. The war's behaviour (what PB does)
is defined by these policies; this page is only about what computing them costs.

**Cost.** Per tick, what PB causes:

    C_t = Σ_k n_k c_k  +  λ_PB  +  Φ·b_t  +  α_T·T_t + α_E·E_t  +  P_t
          queries        PB Lua   physics   ACF per-tick work     paste slice

with b_t free bodies VPhysics simulates, T_t active ACF turrets (slew every tick), E_t active ACF engines (CalcRPM
every tick), P_t paste work (bounded by the 5 ms slice). Spikes: LuaJIT's atomic GC phase walks every userdata
(standalone bench: worst frame grows with userdata churn, ~25x tables), so the hitch is driven by

    U = userdata created per GC cycle = Σ_k n_k u_k + 5·T_t (each slewing turret makes 5 Angles a tick) + ...

**Objective.** Produce the same outputs (behaviour) while minimising E[C_t], the userdata rate u_t (hitches), and
max_t C_t (no tick over budget). Two outputs are equivalent if every player-visible effect is the same; work whose
result no player can observe and that changes no later decision can be skipped or replaced by a model.

## 2. Lower bounds and the minimal algorithm per feature

Notation: M = N + s + h points, K = pairs (i, j) with i an actor, j hostile within range R; f_x the rate of x.

| # | Feature | Least work (lower bound) | Why the bound holds | Minimal algorithm | PB now | Gap |
|---|---|---|---|---|---|---|
| F1 | Target acquisition | Ω(M + K) per sense round, plus ≥ 1 trace per chosen candidate | every actor's position must be read once (an unread one could be the target); every in-range hostile pair could be the best, so must be scored | uniform grid with cell size R, rebuilt O(M) per round; query the 3×3 cells: O(M + K); traces only for the top k | O(N·M) per round (all-pairs scan) | asymptotic only: at N=4, s=12 the scan is ~200 distance tests per 0.5 s (μs); fix for correctness at scale (F1, F9, F10, F11 share one grid) |
| F2 | Wake a parked unit | O(1) per event (order, hit, move) + target entry detection | an event must at least be delivered | event hooks (O(1)); enemy entry found by the same grid sense at rate 1/L for reaction latency L | hooks + 1 Hz Sense per sleeper | optimal for L = 1 s once Sense uses the grid |
| F3 | Routing | Ω(\|route\|) per query; queries only on order change or failure | the route must be output | A* on the cached lattice (O(E log C) worst, heuristic-bounded in practice), cached across vehicles of a class | A* on cached lattice; ~4.3k iterations a search | optimal within a constant; path caching per (cell, goal, class) is a constant-factor option |
| F4 | Driving a visible vehicle | Ω(N_drive·f_c), f_c the control rate the hull needs to stay stable | every control period an input must be emitted; f_c ≥ 2/τ for response time τ (Nyquist on the yaw response) | O(1) controller per step at f_c = 15 Hz | O(1) per step at 15 Hz | optimal (constant: pose read 3 userdata a step) |
| F5 | Driving an unseen vehicle | the observable effect is only its position over time | no player sees wheels or physics | move it along its route (kinematics), no physics, no drive lane: O(f) free parts per step at 5 Hz | ghost travel (off by default) | optimal once enabled; bench: ACF calls 32 → 0, userdata 49 → 22 per tick at N=16 |
| F6 | A parked vehicle | 0 per tick + wake detection (F2) | nothing observable changes | freeze, engines and turrets off, no lanes | dormancy (removed 2026-11-30) | optimal (bench N=16: 12.7 → 3.0 μs, 41 → 1.2 calls, 37 → 0.2 userdata per tick) |
| F7 | Aim and fire | Ω(N_eng·f_a) + 1 trace per fire decision | an engaged gun must be laid and the line checked before firing | per engaged unit O(1) at f_a = 10 Hz; calm units 0 | calm 2 Hz, engaged 10 Hz | turret *slew* is not PB's call but PB's state decides it: a calm turret stays active and ACF slews it every tick (5 Angles a tick) — **G1** |
| F8 | Health | O(1) per part removed or hit | health only changes when a part is destroyed or detached | maintain surviving mass: subtract a part's mass when it is removed (EntityRemoved) | re-sums every part's mass (2 calls a part) every 4 s and after hits | **G2**: O(q) per 4 s → O(1) per event |
| F9 | Zone capture | Ω(Z + K_z) per second | each zone's occupants must be counted | grid query per zone | O(Z·N) | shares the grid (G3) |
| F10 | Soldier sensing | Ω(s + K_s) per round | as F1 | grid | O(s·M) per round | shares the grid (G3) |
| F11 | Friendly-fire veto | O(k) allies near the aim point | only allies near the point can be hit | grid query at the point | O(N + s) per fire decision | shares the grid (G3) |
| F12 | Production (paste) | Ω(q) entity creations per vehicle bought | every part must exist | bounded slices (≤ 5 ms a tick); fewer purchases (fewer recycles) | 5 ms slices; final ACF link tick up to ~100 ms; 64 recycles/h on gm_guadalcanal | recycles are the lever (each is a full paste) |
| F13 | Presentation | O(markers + events) per player per second, bytes bounded | each shown item must be sent | bit-packed 1 Hz markers, 2 Hz feed, ≤ 6 ambience events per 0.5 s | as stated | optimal |

Space: entity lists O(N·q) (the entities exist; PB only references them), grid O(M), lattice O(C + E), brain records
bounded (MAX_OUTCOMES per type). PB's own per-unit state measured at 20-180 KB per unit in the bench (noisy).

## 3. Where the cost really is (ranked)

From the bench at N = 16 (per tick) and the live profile:

| Term | Magnitude | Controlled by PB? |
|---|---|---|
| ACF turret slew while calm (travelling, holding awake) | 16 calls + **80 userdata** per tick (5 per turret) | yes: turret on/off (G1) |
| ACF engine think while awake | 16 per tick | yes when parked/ghost (done); needed while driving |
| PB's own userdata while travelling | 49 per tick | partly: pose reads (G4), mass sums (G2) |
| Fight userdata | 134 per tick (12 per shot are ACF bullets) | mostly not (the fight is the content) |
| Mass re-sums | 7.2 GetPhysicsObject + 6.7 GetMass per tick | yes (G2) |
| All-pairs proximity | μs at N ≤ 16 | asymptotic (G3) |

So the order of work is G1, G2, G4, then G3.

## 4. The improvements

- **G1 Turret rest.** A turret needs slewing only while its desired angle differs from its current one. A calm
  vehicle's desired angle is "rest": lay the turret forward once, then switch it off; switch it on the moment there is
  a target or a threat. Work while calm: 0 instead of 5 userdata a tick per turret.
- **G2 Health by events.** Record each part's mass at activation; on `EntityRemoved` of a PB part subtract it. Health
  is then exact at O(1) per removal and 0 per tick; a slow fallback re-sum (30 s) covers anything that changes mass
  without removing a part.
- **G3 One spatial grid.** `PB.Grid`: every PB vehicle, soldier and human binned into cells of size R (engage range),
  rebuilt every sense round (O(M), reused arrays, no garbage); range queries visit 3×3 cells. Used by unit sensing,
  soldier scans, the friendly-fire veto and zone capture.
- **G4 One pose per tick.** Drive and Fast read the plate's position and velocity separately on the same tick; read
  once per tick and share (2 userdata less per Fast).

Each is checked by the bench (before/after columns in dev/docs/BENCH.md) and by unit tests for unchanged behaviour.

## 5. Status (2026-11-19)

Done and tested (tests 507, bench dev/docs/BENCH.md): G1 turret rest, G2 health by events, G3 grid (unit sensing,
friendly-fire veto, soldier scans), G4 pose once per tick, plus G5 ghost parts as offsets (no reads per step) and G6
muzzle once per tick. Measured at N = 16: travelling userdata (PB + ACF) 129 -> 37 a tick, engine calls 41.5 -> 25.6;
every term linear in N up to 32.

Open:
- **Calibration**: probe built (`pb_live_report calib`, bench `--calib`); not yet run in the owner's game.
- **Squad brains** (sv_infantry_*) are not in the bench; soldiers are (F10 now linear: scans range-test by grid
  positions, engine calls only for line-of-sight candidates).
- Zone capture (F9) now gathers from the grid.
- F12 recycles: a stuck vehicle nobody can see is rescued (carried to the next clear route waypoint, at most twice)
  instead of recycled and re-pasted.
- **Fight table garbage** grows faster than linear at N = 32 (ACF's own tables per gun call dominate in the model).
- **Live check**: none of this has run in the real game yet.
