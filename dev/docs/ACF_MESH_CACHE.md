# Proposal: cache ACF's volumetric mesh geometry per model (not applied)

For the owner's ACF-3 fork (`lua/acf/core/networking/model_data/volumetrics_sh.lua`). PB never edits other addons;
this is the patch PB's measurements point at, for the owner to take, change or drop. STATE 200.

## What it costs today

Measured with PB's paste profiler and line sampler (`selftest.py --paste-sample`, gm_construct, 2026-11-21):

| Part | Part ms | `ComputeVolumetricMesh` | of which `SanitizeMesh` (engine mesh copy) |
|---|---|---|---|
| acf_crew `chairs_playerstart/sitpose.mdl` | 29-32 | 25.8-30.6 | 10.1-22.2 |
| acf_crew `acf/core/c_standing_s.mdl` | 26 | 23.6 | 7.7 |
| acf_crew `acf/core/c_seated_l.mdl` | 21 | 18.2 | 7.4 |

The rest of the time is the per-triangle loop (lines 324-336: `B:Cross(C)`, `(B - A):Cross(C - A)`, `(A + B + C) / 3`,
a new `{ A, B, C }` per triangle). Every crew of the same model repeats the identical work, and each part runs it up
to three times: synchronously in `ACF.Activate`, then again next tick from the `PhysicsInitConvex/MultiConvex` detour
timer and the `OnEntityCreated` timer.

(The 55-124 ms gearbox and ammo spikes are not this code: the sampler put 72 of 76 ms on the `{ A, B, C }` line, an
allocation that triggered a Lua GC step; LuaJIT's atomic phase cannot be split, dev/docs/PERF.md.)

It is also the biggest garbage source in a paste: `selftest --alloc` (gm_construct, 1253 parts) put 100.6 KB per
part in the factory calls against 11.6 KB for PB's own dupe copy, and one crew seat alone left 607 KB (a new `Vector`
per cross product, sum and division, a table per triangle). Fewer allocations bring the next GC atomic phase later.

## Patch shape

1. **Geometry cache keyed by mesh identity.** Model path plus scale (`ModelData.GetEntityScale(entity)`) for normal
   props; skip the cache (compute as today) for entities whose physics mesh is generated (primitives, procedural
   meshes, clipped props, `PhysicsInitConvex` with a Lua mesh). Cache per convex the material-independent fields only:
   `Tris`, `Mins`, `Maxs`, `Thinnest`, `Centroid`, `Volume`, `MinWidth`.
2. **Per-entity tables stay per entity.** Build each `MeshData.Convexes[i]` as a fresh table that references the cached
   `Tris` / `Mins` / `Maxs` / `Centroid` and owns `Mass`, `Health`, `MaxHealth`, `Entity`. Every current reader of
   `Convex.Tris` only reads it (overlap_check_sv, RayIntersectMesh, damage_cl, debug_sh, acfarmormesh): sharing is safe
   as long as nothing writes into a cached vertex; worth an assertion in debug builds.
3. **One pass per physics object.** Remember `entity.ACF_Volumetric_PhysObj = PhysObj` and return early from the two
   timer re-runs when the physics object is unchanged (the synchronous `ACF.Activate` call already built it).
4. Keep the old-ratio damage carry-over and `ACF.SetConvexMaterials` exactly as they are.

Expected: the first crew of a model pays today's cost once; every later one pays the per-convex table build and
`SetConvexMaterials` (~0.1 ms measured, "Materials"), and no part builds its mesh three times.

## How to check it

`python dev/tools/selftest.py --map gm_construct --duration 200 --paste-sample` before and after: `part_spikes` in
`dev/tools/runs/run/result.json` should lose the acf_crew rows (they are over the 20 ms spike mark today).
