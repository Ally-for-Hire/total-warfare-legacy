# Slowdowns outside PB: ACF-3, its AIO controller, CFW, and AdvDupe2

Consolidated from the whole project history (2026-11-18 to 2026-11-20): `dev/STATE.md` rows and task log, the commit
history, `dev/docs/PERF.md`, `dev/docs/PASTE.md`, `dev/docs/BENCH.md`, `dev/docs/HANG.md`, and live probes in the owner's game
(`pb_live_report prof/alloc/gc/hitches`, `pb_debug_perf`). Each item names its source. Measured on gm_construct,
gm_flatgrass, gm_bigcity_improved and gm_desertdriving_2017 (listen server, Core Ultra 9 275HX), ACF-3 at 2cb0265d
(master), 1c18e15b and 539723b3 (dev), CFW a2a909d then 93f524d.

For scale, PB's own cost in the same game: **0.02-0.05 ms per server tick steady** (about 4 us per vehicle), 0.2-1 ms
per tick while vehicles are being built, about 20 MB of the Lua heap. "ms/s" = milliseconds of server time per second
of play (15 ms/s = 1 ms per tick at 66 tick).

## At a glance (worst first)

| # | Problem | Owner | When | Size | Felt as | Status |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Lua garbage from ACF's per-tick hooks drives the long GC pauses | ACF-3 | always | ~2.4 MB/s of ~5.2 MB/s server total | 120-940 ms hitch every ~35 s to a few minutes | open, ACF side |
| 2 | Volumetric armour mesh rebuilt per part, never cached (`ComputeVolumetricMesh`) | ACF-3 | every spawn | 20-50 ms and ~0.9 MB per crew part; 70-83 ms per ammo crate / engine | a hitch per vehicle spawn | open, ACF side |
| 3 | Map-entity penetration loop never exits | ACF-3 | shells hitting map entities | infinite | server freeze | filed: ACF-Team/ACF-3#738; PB guards it |
| 4 | AdvDupe2 decode: byte-by-byte through `data/ad2temp.txt` | AdvDupe2 | loading a dupe | 155-773 ms per dupe | a freeze per dupe loaded | PB bypasses it (own reader, 3.5-31 ms) |
| 5 | AdvDupe2 paste finishes a whole vehicle in one tick | AdvDupe2 | every paste | 147-1537 ms; all 15 supported dupes over 100 ms | a freeze per spawn | PB bypasses it (incremental paster) |
| 6 | Client: ACF public dupes draw physical props under their visual mesh | ACF public dupes | vehicles on screen | 6.9 FPS with the war on screen (60 wanted) | low FPS for players | PB applies ACF's visibility fix to its own vehicles |
| 7 | ACF's final link tick when a vehicle is completed | ACF-3 | every spawn | 85-100 ms | a hitch per spawn | open, ACF side |
| 8 | Heavy part factories | ACF-3 | spawn | turret motor 128-131 ms, engine 70-134, ammo 31-97, turret 62, gearbox 53.6-58, rack 42 | hitches during spawns | PB pre-warms classes; per-part cost remains |
| 9 | `ACF Clock Update` Think hook | ACF-3 | always | 5.5 ms/s (1-2 vehicles) to 32 ms/s (busy war); 312-1069 KB/s garbage | load + GC | open |
| 10 | Per-crew `GForceCalculation<n>` Tick hook + 5 timers per crew member | ACF-3 | crewed vehicles alive | 0.23-0.50 ms/s per crew member | grows with every tank | open, ACF side |
| 11 | `ACF_Baseplate_Collision_Simulation` | ACF-3 | always | 12 ms/s busy; 300 KB/s garbage | load + GC | open |
| 12 | `SetNotSolid` detour runs a legality check that disables half-pasted parts for 30 s | ACF-3 | pastes spread over ticks | breaks the vehicle (no fire, no drive) | forces one-tick pastes on everyone | PB works around it |
| 13 | AIO controller calls allocate (ProcessGuns 2 tables per call, ProcessTurrets Vectors) | ACF-3 (AIO) | vehicles active | most of PB's 247 KB/s of paste-time garbage | GC | open, ACF side |
| 14 | Heap floor creeps outside PB | ACF-3 + others | long sessions | 49 -> 117-133 MB in 20 min | GC pauses grow over time | open, owner unnamed |
| 15 | CFW replaces SetParent / GetParent / GetChildren / FollowBone for every entity | CFW | always (new 2026-11-19) | not measured | small per call, every addon | open |
| 16 | A turret rotator sent positions of ~1e19 after a paste | CFW + ACF-3 | once | 44 DataTable warnings | console spam | unproven cause |
| 17 | ACF-3 passes a nil mass on to `SetMass` for its own parts before it knows their mass; CFW's detour throws | ACF-3 (+ CFW) | pastes with a `mass` modifier | one Lua error per part | console errors; no mass set | PB skips that case |

## ACF-3

### Steady server load (every tick while vehicles exist)

- **`Think / ACF Clock Update`**: 5.5 ms/s with 1-2 vehicles (2026-11-20 profile), 32 ms/s in a busy war (BENCH.md,
  5 vehicles plus players). The largest single garbage source on the server: 312 KB/s (2 vehicles) to 1069 KB/s with
  its `ACF_OnTick` listeners (PERF.md, STATE 42 and 96).
- **Turret slew**: 826 KB/s of garbage. Every `WorldToLocalAngles` / `LocalToWorldAngles` returns a new Angle, several
  per turret per tick (PERF.md). Fix: reuse Angle objects. PB rests calm turrets and turns them off (commits 3863a1f,
  558768a), which avoids it for parked PB vehicles only.
- **`ACF_Baseplate_Collision_Simulation`**: 12 ms/s in a busy war, 300 KB/s of garbage (BENCH.md, PERF.md).
- **Crew G-forces**: each crew member adds its own Tick hook `GForceCalculation<entindex>`
  (`acf_crew/init.lua:635`) calling `EnforceGForces` 66 times a second, 0.23-0.50 ms/s each (2026-11-20 profile), plus
  5 repeating timers (0.1-5 s). A 4-crew tank costs about 1-2 ms/s for this alone; 12 tanks about 15-25 ms/s, more than
  all of PB. Removed correctly with the part (not a leak). Fix: one shared Tick hook over `ACF.ActiveCrews` at a lower
  rate.
- **Radar** 143 KB/s and **entity tracking** 98 KB/s of garbage (PERF.md).

### Garbage collection (the worst hitches players feel)

- Server garbage ~5.2 MB/s in a busy war, mostly ACF (clock, turret slew, collision) and arw_afflictions; PB about 5%
  (STATE 42). The GC finishing a cycle cost 840-940 ms every ~35 s on a 136-320 MB heap (STATE 42); a natural cycle end
  ~860 ms vs 418 ms for a forced full collect at 271 MB (PERF.md); on 2026-11-20 the worst ticks were 120-140 ms atomic
  phases at a 280-390 MB heap.
- In a 20-minute soak, 169 of 1200 seconds had a tick over 100 ms; 204 idle-GC steps of 147-165 ms freed almost nothing
  (atomic phase over a 100-290 MB heap) (STATE soak1).
- **Heap floor creep**: 49 -> 117 MB (bigcity) and 49 -> 133 MB (flatgrass) in 20 minutes, peak 293 MB; earlier 66 -> 78
  and 61 -> 88 MB in 10 minutes. PB's tables are bounded (offline soak: 8 KB/min over 97 vehicles turned over); the
  growth is outside PB: ACF bullets/effects, prop2mesh and proper_clipping caches, the engine (STATE P5, soak1).
  Not yet attributed to one owner.

### Spawning a vehicle (any spawner: PB, AdvDupe2, the stock duplicator)

- **Volumetric mesh per part (root cause of most spawn spikes)**: ACF detours `Entity:PhysicsInitConvex` /
  `PhysicsInitMultiConvex` and runs `ComputeVolumetricMesh(self)` in a `timer.Simple(0)` for every new part
  (`acf/core/networking/model_data/volumetrics_sh.lua:405-420`, and `:269` from `ACF.Activate`), rebuilding a triangle
  mesh with fresh Vectors per entity, with no per-model cache (STATE note, commit bb97fe9, PASTE.md 3e). Measured:
  `acf_crew` 20-50 ms and ~0.9 MB every time; `acf_ammo` / `acf_engine` 70-83 ms each on the next tick even when warm;
  crew parts that landed on a GC step 24-159 ms (76 MB freed in one). Fix: cache the mesh by model and scale.
- **Final link tick**: ~85-100 ms per vehicle for ACF's link restore when the vehicle completes (STATE P1).
- **Heavy factories** (worst per part seen): `acf_turret_motor` 128-131 ms, `acf_engine` 70-134, `acf_ammo` 31-97,
  `acf_turret` 62, `acf_gearbox` 53.6-58, `acf_rack` 42 (PASTE.md, BENCH.md, 2026-11-20 `pb_debug_perf`). PB's map-start
  warm-up of every class and model cut first-use costs (warm-up 899 -> 306 ms; worst paste tick construct 104 -> 41 ms,
  bigcity 163 -> 78-86 ms); the rest is per-part ACF work no spawner can split across ticks.
- **Factory garbage**: about 152 KB per part created, ~81% of all paste garbage (STATE 95).
- **Timing before PB's paster** (AdvDupe2-order paste in one tick): entity loop ~160 ms, total 179-232 ms per vehicle;
  "the cost is ACF's per-entity creation, not AD2's finishing" (STATE P1).

### Behaviour that costs performance or forces workarounds

- **`SetNotSolid` detour**: AdvDupe2 keeps parts non-solid until the paste ends; ACF detours `ENT:SetNotSolid` to queue
  `timer.Simple(0, ACF.CheckLegal)` (`acf/contraption/contraption_sv.lua:466-474`). Spread over ticks, the check sees
  "Not Solid" (`restrictions_sh.lua:50`) and disables the part for 30 s (`ACF.IllegalDisableTime`): guns unload, engines
  and gearboxes stop. That is why AdvDupe2 must paste in one tick (the freeze in #5) and why PB's paster keeps parts
  solid (PASTE.md 3b-3c, commits 18deed9, 5dd21ea).
- **Map-entity penetration endless loop**: `Ballistics.PenetrateMapEntity` (`world_pen_sh.lua:185`): the
  `repeat ... until Back.Entity == Trace.Entity` loop never exits when the back trace hits the world. Froze
  gm_bigcity_improved (run m4). Filed upstream as **ACF-Team/ACF-3#738**; PB installs a guarded copy (32 tries)
  (HANG.md, commit 67bc3d7).
- **`CPPISetOwner(nil)`**: ACF factories pass a nil player; Nadmod prop protection throws inside ACF's xpcall and the
  part is deleted; the AdvDupe2 fallback fails the same way and the server spikes on each spawn. Was "No vehicles, paste
  produced no controller" (STATE 1). PB guards it.
- **Owner-less parts are world impacts**: `Ballistics.GetImpactType` treats a part without a CPPI owner as map geometry,
  so shells passed through PB vehicles with no damage (commit f5fc9ea). PB marks its parts as props.
- **Errors inside AIO calls** from another addon killed every PB vehicle before PB added a per-call breaker (STATE 67);
  `acf_gun` threw in run g1 (gun fault guard, task log).
- **Master vs dev dupe format**: controller links live in `ACF_LiveData` on dev and on the entity on master; dupes saved
  on one lose links on the other (STATE 35-37, commit 3e0d4af).

## ACF AIO controller (`acf_controller`, part of ACF-3)

- `ProcessGuns` builds two tables per call and `ProcessTurrets` builds Vectors: most of PB's 247 KB/s while vehicles
  are active is these calls (PERF.md). Calibrated call costs: ProcessTurrets 8.7 us, ProcessDrivetrain 7.5 us
  (BENCH.md). Fix: reuse buffers.

## Client side (players' FPS)

- **Double drawing**: the ACF public dupes render their physical props under a visual mesh, so a vehicle is drawn twice
  (STATE 36). With the war on screen the client ran 6.9 FPS (60 wanted, prop2mesh on): PB vehicles about 2/3 of the
  frame, the map and other addons holding the rest to ~24 FPS (STATE 41). PB applies ACF's own physical/parented
  visibility fix, NoDraw on hidden props and culls small parts past 4000 u for its vehicles (commit 143f09a); a focused
  FPS re-measure is still open.

## CFW (Contraption Framework, Workshop 3154971187)

- **Global parenting detours (2026-11-19 update)**: CFW now replaces `SetParent`, `FollowBone`, `SetMoveParent`,
  `GetParent` and `GetChildren` on the Entity metatable for the whole server and watches `AcceptInput` and
  `OnEntityCreated`. Not measured yet; it runs for every addon that parents anything (STATE 124).
- **Turret rotator glitch (cause unproven)**: one `acf_turret_rotator` sent `m_vStart` values up to ~1e19 (44 engine
  DataTable warnings) right after a paste, then stopped (2026-11-20). Rotators are what CFW's new transform proxies
  handle (`CFW.addTransformProxy("acf_turret", "Rotator", "acf_turret_rotator", "Turret")`).
- **Nil mass from ACF (2026-11-20, GLuaTest run)**: ACF-3's `PhysObj:SetMass` detour (`contraption_sv.lua:399`, dev
  539723b3) ignores the mass asked for on an ACF part (not user-weighable) and passes `ent.ACF.Mass` on, which is nil
  until ACF has worked the mass out. CFW's own `SetMass` detour (`cfw/extensions/mass_sv.lua:9`) then fails on
  `newMass - oldMass`. Any paste that applies a `mass` modifier early (AdvDupe2 applies it twice) hits it. Fix on the
  ACF side: call `Contraption.SetMass` only when `Ent.ACF.Mass` is set; CFW could also ignore a nil mass.
- Fixed upstream in that update: family counts going negative and family / mass hooks firing twice when a parented
  entity is removed; links leaking through `EntityRemoved`.

## AdvDupe2 (Wiremod team, not ACF-Team; PB no longer uses it)

- **Decode**: 155-773 ms per dupe; ~99% of it is the Lua deserializer reading `data/ad2temp.txt` one byte at a time
  through globals; LZMA is 1.0-6.7 ms (task log P3, commit f03ba86). PB's reader: 3.5-31 ms, 25-40x faster (commit
  0d644f2).
- **Paste**: 147-1537 ms per vehicle in one tick; all 15 supported dupes over 100 ms (task log). The final tick
  (`AdvDupe_FinishPasting`) was 34-212 ms, mostly proper_clipping's listener re-running `ClipPhysics` for every clipped
  part (PASTE.md); one paste took 490 ms on a loaded server. PB's incremental paster: worst tick 11-19 ms in the bench,
  final tick 9-14 ms, 0 AD2 fallbacks in 103 pastes (STATE perf).
- **Needs a player**: AdvDupe2's paste picks a player as owner; with nobody online nothing spawns (DEPENDENCIES.md).
- **Shared paste state**: PB pasting between ticks of a player's queued AdvDupe2 paste broke the player's paste until PB
  restored `AdvDupe2.SpawningEntity` (commit 31b8acd).

## For scale: the other large costs on this server (not ACF-Team)

`arw_afflictions` + `arw_afflictions2` 34 ms/s and ~977 KB/s garbage; `LaserGun_DisableRadios` 17 ms/s; ToyBox
player-move hook 3 ms/s; LaserGun/momo/ToyBox ~410 KB/s garbage; proper_clipping's per-part physics re-clip on pastes.

## Upstream fixes that would help most (for ACF-Team)

1. Cache `ComputeVolumetricMesh` results by model and scale (spawn hitches #2, #8; garbage).
2. Reuse Angle/Vector objects in turret slew, the clock update and the AIO `ProcessGuns` / `ProcessTurrets` (#1, #9, #13).
3. One shared crew G-force hook at a lower rate instead of one Tick hook per crew member (#10).
4. Exit for the map-entity penetration loop (#3, filed as ACF-Team/ACF-3#738).
5. A legality check that ignores parts still being pasted, so pastes can be spread over ticks by anyone (#12).
6. CFW: measure the cost of the global `GetParent` / `SetParent` detours; check the rotator glitch (#15, #16).
7. ACF-3 `PhysObj:SetMass`: do not pass a nil `ent.ACF.Mass` on (#17); CFW's mass detour could also skip a nil.
