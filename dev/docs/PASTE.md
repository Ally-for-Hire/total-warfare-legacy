# Paste spike: spawning ACF vehicles without AdvDupe2

Task 0.8 (read-only research, 2026-11-19). Owner decision: bypass AdvDupe2 (AD2); build a specific tool.
Everything below was read in installed source (paths given) or measured offline with `dev/tools/ad2_decode.py`.
Section 6 lists what is **unverified**. No PB code was changed; this file feeds the Phase 2 paste driver design.

## 1. The file format (a)

Container (AD2 `sh_codec.lua:366-422`, revision 5): `"AD2F"` + revision byte + `"\n"` + info block + `"\2\n"` + payload.
Info block is `key\1value\1` pairs (`check`, `size`, `name`, `date`, ...). Payload = `util.Decompress(payload, 32e6)`
(GMod's built-in LZMA; AD2 calls the same function, `sh_codec.lua:26`), then one tag-byte-encoded value:

| Tag | Meaning |
| --- | --- |
| 0 | empty string |
| 1-245 | string of that many bytes |
| 246 | nil, and the end marker of a table/array |
| 247 | back-reference to a table by creation order (int16, 1-based) |
| 248 | long string (uint32 length) |
| 249 / 250 | Angle / Vector (3 little-endian doubles) |
| 251 | number (double) |
| 252 / 253 | false / true |
| 254 | array: values until 246 |
| 255 | table: key, value pairs until 246 |

Quirks: tables get an id when *started* (254/255) and 247 refers to that order. Table-valued keys are legal Lua.
AD2's own `deserialize` writes the decompressed bytes to `data/ad2temp.txt` and reads them back through globals
(`sh_codec.lua:336-360`): shared file, shared state, not reentrant. A string-based reader has none of that.
Other revisions (1-4) exist; the bundled dupes are all revision 5, so PB only needs 5 and rejects the rest.

**Verified:** `dev/tools/ad2_decode.py` (a 130-line reader of exactly this spec) decodes all 16 bundled dupes
with zero trailing bytes (it fails loudly otherwise). Use it as the oracle for the Lua decoder's tests.

## 2. What is inside the 16 bundled dupes (d)

Entities per dupe 41-117 (median ~75), constraints 4-70, decompressed 150-850 KB. Totals:

| Source | Classes (count) | Needed to run? |
| --- | --- | --- |
| ACF-3 | acf_gun 74, acf_gearbox 63, acf_crew 60, acf_ammo 51, acf_turret 47, acf_fueltank 42, acf_engine 18, acf_turret_motor 18, acf_controller 16, acf_baseplate 16, acf_turret_gyro 9, acf_autoloader 5, acf_turret_computer 5, acf_rack 4, acf_radar 2, acf_waterjet 2, acf_receiver 2, acf_turret_controller 1, acf_computer 1 | yes |
| GMod | prop_physics 191, prop_vehicle_prisoner_pod 37 (seats) | yes |
| Primitive addon | primitive_shape 377, primitive_convex_hull 18, primitive_airfoil 2, primitive_ladder 2 | hull/armor shape: probably yes; see 6 |
| prop2mesh addon | sent_prop2mesh 64 | cosmetic |
| TankTracks addon | sent_tanktracks_auto 11 | mobility (tracks) |
| Wiremod | gmod_wire_hydraulic 6, gmod_wire_value 4, gmod_wire_adv_emarker 4, gmod_wire_pod 2 | partly |
| **Code chips** | gmod_wire_expression2 8, starfall_processor 1 | unknown; **skip by policy** (PLAN threat table) |

So the "ACF vehicles" also need Primitive, prop2mesh and TankTracks installed on the server (all present on the
test server). Constraint types: Rope 300, AdvBallsocket 134, Elastic 80, NoCollide 33, Axis 14, Weld 11,
WireHydraulic 6. All come from the engine's `duplicator.ConstraintType` registry, none from AD2.
Entity-modifier keys seen (all restored by registries or by ACF's own `PostEntityPaste`): colour, material, mass,
WireDupeInfo, ACFCrates, Guns, Turrets, Gearbox, ACFGearboxes, ACFWheels, Seat, LuaSeatID, CamParents, ACF_ArmorMesh,
proper_clipping/improved_clipping/clips, MakeSphericalCollisions, prop2mesh, tanktracktool, Fading Door, and others.

Per-entity keys (decoded `acf_gun`, `acf_controller`, `acf_baseplate`): `Class`, `Model`, `PhysicsObjects[0].Pos/Angle`
(**no top-level Pos/Angle**), `CollisionGroup`, `ACF_UserData`, `ACF_Version`, `DT` (NetworkVars; the controller's
config is here), `EntityMods`, `BuildDupeInfo` (`DupeParentID`, `IsVehicle`, `IsNPC`). Junk copied from the live
entity at copy time: `_contraption` (CFW's runtime table: the source of every table-valued key found), `_links`,
`_mass`, `_IsSpherical`, `OnDieFunctions`, `ImprovedWeight`, `SolidMod`. Top-level dupe keys:
`Entities`, `Constraints`, `HeadEnt{Index,Pos,Z}`, `Description`.

## 3. The spawn protocol (b): what AD2 does, in order

Sources: AD2 `sv_clipboard.lua` Paste `:1165-1295`, CreateEntityFromTable `:951-1160`, engine `duplicator.lua:668-892`.

1. For each entity: set `BuildDupeInfo.PhysicsObjects`; world pos/angle of every bone =
   `LocalToWorld(PO[i].Pos (+ PO[0].Pos), PO[i].Angle, Position, AngleOffset)`; `v.Pos`/`v.Angle` = bone 0's.
2. Fire `hook.Run("AdvDupe2_PreCreateEntity", EntTable, Player)`. **ACF depends on this** to convert old tables
   (`acf/core/entities/compat.lua:52`, `RunPatch`).
3. `duplicator.FindEntityClass(Class)`: registered classes (every ACF class: `registration.lua:270`
   `RegisterEntityClass(Class, DoSpawn, "Pos","Angle","ACF_UserData","ACF_Version")`) get `EC.Func(Player, args...)`
   with args picked from the entity table by `EC.Args`. Unregistered classes use the generic path:
   `ents.Create`, `duplicator.DoGeneric`, `Spawn`, `Activate`, per-bone physics.
4. After creation: freeze all physobjs, `SetSkin`, `RestoreBodyGroups`, `RestoreNetworkVars(DT)`.
5. Per created entity: `Ent.BoneMods/EntityMods/PhysicsObjects = table.Copy(...)`, `SetCollisionGroup`,
   `OnDuplicated(v)`, then `ApplyEntityModifiers` (each through `duplicator.EntityModifiers[type]`, pcall'd; mass and
   buoyancy last) and `ApplyBoneModifiers`; `SetNotSolid(true)` until the end.
6. Constraints: `duplicator.ConstraintType[Type]` factory with its `Args`, entities looked up by dupe index.
7. For each entity: `PostEntityPaste(Player, Ent, CreatedEntities)` (**after** constraints, in AD2; the engine's own
   Paste does it before constraints; ACF is tested against AD2's order), `EnableMotion(false)`, parenting
   (`BuildDupeInfo.DupeParentID`), `SetNotSolid(SolidMod)`.
8. `hook.Call("AdvDupe_FinishPasting", nil, {{EntityList, CreatedEntities, ConstraintList, CreatedConstraints,
   HitPos, Player}}, 1)`. **Wire depends on this** to restore wire links and E2 state
   (`wire/lua/wire/server/wirelib.lua:1569-1578`, `gmod_wire_expression2/core/core.lua:79`).

## 3b. Tried and rejected: yielding between entities (P1, 2026-11-19)

AD2's own queue (`JobManager`) needs a valid player, so it cannot run player-less. `AdvDupe2_PreCreateEntity` fires once
per entity inside the paste loop and AD2 ignores what hooks return, so PB tried running each paste as a scheduler job and
`coroutine.yield()`-ing in a PB hook once a 6 ms slice was used (LuaJIT yields across pcall, so it ran without errors).
**It broke the vehicles**: in run p1a (2 maps, 90 s) all 6 units per map spawned and reported ready, but none fired a shot,
and they crawled at 0-6 km/h, while the identical code with the slice set to infinity (run p1b) passed every gate. A
half-pasted vehicle that lives across ticks (CFW contraption membership, ACF links, wire and E2 initialisation all react
to entities that exist before the rest do) is not equivalent to a paste in one tick. Reverted; the hook now only measures
(`V.PasteStats.PreMs / LoopMs / TailMs`). **Consequence for P1:** a real fix needs a paster that creates the whole vehicle
detached from the world (or hidden from CFW/ACF until complete), or that pre-stages work that does not depend on the other
entities (model precache, table building, class lookup) so that the final one-tick paste is short. Both need design (Opus).

**Root cause (found 2026-11-19, read in source, then confirmed by the incremental paster in 3c):** AD2 makes every pasted
part non-solid until its tail (`sv_clipboard.lua:1218`, `Ent:SetNotSolid(true)`). ACF detours `ENT:SetNotSolid` so
that, for ACF entities, it queues `timer.Simple(0, ACF.CheckLegal)` (ACF `acf/contraption/contraption_sv.lua:466-474`).
In a one-tick paste the tail restores solidity before that timer runs. Spread over ticks, the check runs mid-paste,
sees "Not Solid" (`acf/core/legality/restrictions_sh.lua:50`) and disables the part for `ACF.IllegalDisableTime` = 30 s
(`acf/core/globals.lua:198`, `state_sv.lua` Raise/Apply): guns `Disable()` -> `Unload()`, engines and gearboxes stop.
That is exactly p1a (no shot, 0-6 km/h). The other `timer.Simple(0)` sites in ACF creation (controller `OnLinked`,
baseplate cost, crew net message) only run after links that are restored in the tail, so they are not the cause.

## 3c. PB's incremental paster (P1, 2026-11-19): `lua/pb/sv_paste.lua` + `sv_paste_constraints.lua`

A player-less port of AD2's Paste (`CreateEntityFromTable`, `Paste`, `CreateConstraintFromTable`, `ApplyEntityModifiers`,
`ApplyBoneModifiers`, `MakeProp`, `GenericDuplicatorFunction`), fed by `PB.Codec`'s table (each entity and constraint is
`table.Copy`'d when it is built; the cached dupe is never modified). Order:

1. Every non-chip entity, in `pairs` order: placement (AD2 step 1), `AdvDupe2_PreCreateEntity`, class factory
   (`duplicator.FindEntityClass(...).Func`, AD2's `MakeProp` for `prop_physics`, generic path otherwise; Primitive and
   prop2mesh get the stand-in owner directly, no registry swap), freeze, skin, body groups, `RestoreNetworkVars`, copies
   of `BoneMods/EntityMods/PhysicsObjects`, collision group, `OnDuplicated`, entity modifiers (mass and buoyancy again
   last), bone modifiers, `SolidMod`. A slice check after each entity (`PB.Yield`: 2 ms of each tick, `PB.JOB_MS`).
2. Every constraint that does not touch a chip, sliced the same way (all parts exist and are frozen).
3. One final tick: chips (`gmod_wire_expression2`, `starfall_processor`), their constraints, then for every part
   `PostEntityPaste`, `EnableMotion(false)`, parenting, `SetNotSolid(SolidMod)`, then `AdvDupe_FinishPasting` once with
   AD2's data shape (Wire, E2/Starfall `dupefinished`, Primitive, proper_clipping listen to it).
4. Unfreezing stays with the unit (`sv_unit_spawn.lua` Activate), as before.

Deliberate differences from AD2: parts are never made non-solid (the root cause above; frozen parts do not push each
other); chips are made last; the generic path skips AD2's non-strict `table.Add(entity:GetTable(), data)` (see 4.2);
`AdvDupe2_CanCreateEntity == false` skips the entity instead of crashing on `Player:ChatPrint`; every factory, modifier,
constraint, `PostEntityPaste` and the hook are pcall'd one by one, and what a throwing factory created is removed.
`DisablePropCreateEffect` is set only inside a slice and cleared after it, so no global stays changed between ticks.

Driver: `PB.Paste.Start(dupe, pos, ang, {Alive, Done})` (one paste at a time, stepped by the `paste_step` scheduler task
every tick; `Alive()` false aborts and removes every part), `PB.Paste.Run` (same build in one call). `sv_vehicles.lua`:
the queue (`vehicle_paste`) uses `V.SpawnAsync`; a failed PB paste (error or no controller) falls back to AD2 at once for
that request, and after 3 failures in a row to AD2 for the rest of the map. `V.Spawn(E, pos, yaw, "ad2")` forces AD2.
Headless test: `dev/tests/paste_test.lua` (never non-solid, several ticks, chip in the final tick, chip constraint after the
chip, PostEntityPaste after every constraint, FinishPasting once, parenting, abort removes all, hostile entries skipped).

Mid-paste exposure that remains: ACF's periodic legality checks start 1-3 s after a part is created
(`state_sv.lua` Schedule); a paste that takes longer than ~1 s wall time could let a contraption-dependent restriction
see half a vehicle. None of the registered restrictions applies to a non-active, frozen part except `not_solid`, and the
measured wall time is in the results below.

## 3d. P1 results (2026-11-19, `--paste-bench` on gm_construct, all 16 bundled dupes)

Runs: `perf-pb1` (paster as first landed), `perf-pb2` (same, with the final-tick split instrumented), `perf-pb3`
(FinishPasting listeners one by one, proper_clipping sliced). AD2 = AdvDupe2's paste in one tick (the old path).

| Dupe | ents | AD2 one tick (pb3) | PB worst tick pb1 | PB worst tick pb3 | PB final tick pb3 | wall pb3 |
| --- | --- | --- | --- | --- | --- | --- |
| BandidiSonikGynaeBoombaLT2 | 46 | 170.6 | 27.0 | 28.8 | 28.8 | 161 |
| didikruppididldoboombarolla LT2 | 94 | 221.5 | 14.3 | 14.3 | 14.3 | 228 |
| To Let Bol | 69 | 197.3 | 46.3 | 12.9 | 5.8 | 259 |
| Ur Inal | 73 | 141.4 | 45.7 | 12.5 | 6.6 | 269 |
| AA15 | 58 | 107.0 | 66.0 | 38.0 | 9.5 | 459 |
| AA-35 | 67 | 152.8 | 41.6 | 10.8 | 5.6 | 204 |
| IFV-10030 | 90 | 230.4 | 119.7 | 12.1 | 8.0 | 473 |
| LT-85 | 64 | 180.1 | 75.7 | 15.5 | 7.0 | 362 |
| SPG-152 | 61 | 74.3 | 15.5 | 55.0 | 8.7 | 198 |
| SPG-170 | 77 | 152.0 | 107.9 | 11.5 | 6.3 | 323 |
| WCV-105 | 117 | 200.4 | 161.4 | 11.1 | 7.3 | 710 |
| WFV-25 | 103 | 182.0 | 152.6 | 15.2 | 8.3 | 529 |
| WPV-12 | 41 | 205.7 | 39.9 | 11.6 | 6.7 | 207 |
| WTV-12 | 43 | 79.9 | 33.6 | 12.2 | 6.1 | 199 |
| T-85M | 79 | 340.8 | 43.0 | 19.3 | 8.0 | 354 |
| Y-266 G | 79 | 489.8 | 55.3 | 80.5 | 60.3 | 1357 |

All times ms. Every PB paste built the same entity count as AD2.

**What the instrumentation showed (pb2):** the final tick was 34-212 ms of `AdvDupe_FinishPasting`, not chips (0-1 ms)
and not `PostEntityPaste` (1-27 ms). Per-listener timing (pb3) put it in proper_clipping's listener, which re-runs
`ProperClipping.ClipPhysics` for every clipped part (physics mesh rebuild). That listener only touches each part by
itself, so PB now calls it once per part, sliced, in the ticks after the final tick and before `Done` (the vehicle is
complete, frozen and not yet a unit). Every other listener (E2 and Starfall `dupefinished`, Primitive, ACF scalable
parent fix, Wire lever) still runs once with the whole vehicle in the final tick, as in AD2. Listeners are called one
at a time from `hook.GetTable()` (object-keyed hooks get the object first, as GMod does); `hook.Call` is the
fallback when the hook library is unknown. One difference from `hook.Call`: a listener returning a value does not stop
the others (none of the installed ones returns one).

**Gate (<30 ms worst tick):** met for 12 of 16 dupes. The rest are single indivisible items PB cannot slice from outside:
- an E2 compile inside its `PostEntityPaste` (`ApplyDupeInfo` -> `Setup`, `wire/.../gmod_wire_expression2/init.lua:819`): 23.8 ms;
- the Starfall compile inside `SF_dupefinished` (`starfall_processor/init.lua:162`): 25.5 ms;
- one part's creation: `acf_crew` 6-80 ms, `acf_gearbox` 53.6 ms, `primitive_shape` 33.7 ms, prisoner pod 8-17 ms. These
  vary run to run for the same dupe (SPG-152's gearbox was not the worst part in pb2), so they look like first-use and
  GC costs, not fixed costs. Y-266 G ran while the server was loaded (its AD2 paste took 490 ms against ~150 elsewhere).

**Remaining plan (exact):**
1. *(Done, section 3e: every class and model, waits for ACF.)* Pre-warm part classes at map start: in `veh_warmup`, after the precache, create and remove one entity of each
   distinct class in the library off-map, one per tick (removes first-use cost from play-time pastes). Measure with this
   bench: gate = no single part over 15 ms.
2. Chip compiles: split the final tick into two ticks. Tick A: chips, chip constraints, every `PostEntityPaste` except
   E2's. Tick B: E2 `PostEntityPaste` (compile) and the whole-vehicle listeners. Needs a check that no chip reads
   another chip during `dupefinished` across that boundary; still caps at the largest single compile (~25 ms).
3. The bench and gameplay probes now record `Split` (`Chips`, `Post`, `Finish`, `PostBy`, `FinishBy`) and the slowest
   part per paste, so both steps can be judged by `analyze.py` alone.

**In play (runs `perf-600` 600 s flatgrass + bigcity_improved, `perf-2` 150 s bigcity_improved + construct):** 0 AD2
fallbacks in 103 PB pastes; vehicles drive, fire and kill (perf-600: 9212 / 3567 shots). The worst play paste's final
tick is 9-14 ms (perf-2). Play-time paste ticks still reach 97-191 ms, each on one part's creation (`prop_physics`
191 ms, `acf_ammo` 97 ms); slow-tick records show some of these ticks freed 20-25 MB of Lua heap inside the tick
(a GC step), so they are GC and physics stalls landing on the part being made, not PB work. Gate in play: **not met**;
the structural cost (one-tick tail) is gone, the remaining spikes need step 1 above plus less garbage server-wide. *Update: section 3e attributes and cuts them.*

## 3e. Play-time spikes attributed and cut (task perf round 3, 2026-11-19)

Runs `perf3-a`..`perf3-e` (150 s, gm_construct + gm_bigcity_improved, seed 11). Every play-time part over 20 ms is now
recorded (`PB.Paste.Spikes`: class, model, factory ms vs modifiers, Lua heap delta inside the part; analyze prints
`slow part`), so a spike says whether it was the part or GC.

**Attribution (perf3-a, before the fixes below):** the spikes were part factories, not GC: every slow part had a
*positive* heap delta. Worst: `acf_turret_motor` 128 ms, `prop_vehicle_prisoner_pod` 87 ms, `acf_ammo` 81-86 ms (the
first paste), `acf_rack` 42 ms: first appearances of a class or model. One class is slow every time: `acf_crew`
20-50 ms and ~0.9 MB allocated per crew. Cause, in ACF itself: `ACF.Activate` -> `ComputeVolumetricMesh`
(`acf/core/networking/model_data/volumetrics_sh.lua:269`) rebuilds a triangle mesh with fresh Vectors for every
armourable part, per entity, not cached per model. It runs inside the factory call, so PB cannot slice it; the fix
belongs in ACF (cache the mesh data per model and scale). It is also a large share of the server's garbage.
GC does land in pastes once a cycle is running: with idle GC off (perf3-d) bigcity had 14 parts in a row at 22-163 ms
with the heap falling (a sweep paid part by part), and an E2 compile inside a final tick freed 25.7 MB (perf3-c).

**Fixes:**
1. Part warm-up (`sv_vehicles.lua` `WarmParts`, `PB.Paste.WarmPart`): after every dupe is decoded and precached, one
   part of each distinct class and model in the library is built through the paste path (factory and modifiers)
   off to the side and removed in the same tick, one per tick (~120 ticks). It waits until ACF's mass/model helpers
   exist (ACF installs them 1 s after `Initialize`, `contraption_sv.lua` "ACF Meta Detour"; built earlier,
   `acf_baseplate`/`acf_controller` threw inside ACF in perf3-c). `V.WarmStats` (probe `veh_warm`) gives the worst
   cold cost per class and why a part was not built.
2. Idle GC in the scheduler (`sv_scheduler.lua` `GcIdle`, dev/docs/PARALLELISM.md 6).
3. The paster no longer makes a closure per part (`Capture` is one module function).

**A/B, idle GC off (perf3-d) vs on (perf3-c), same warm-up:** worst paste tick construct 104 / 40 ms, bigcity
163 / 114 ms; seconds with a server tick over 100 ms 8 / 2 and 3 / 1; slow parts 11 / 0 and 16 / 1. One sample each.

**After, final code (perf3-e):** after start-up (t >= 5 s) no second had a server tick over 100 ms on either map
(perf-2 before: 3 and 1; perf3-a: 6 and 2). Worst paste tick: construct 41 ms (the E2 compile in a final tick),
bigcity 78 ms (one `acf_ammo` at t=1.2, the first paste, probably before the warm-up reached that class; every other
part <= 25 ms). Every class and model warmed without an ACF error (chips skipped by design). Gate (< 50 ms worst
play-spawn tick): met on construct, not on bigcity (that one part). Warm-up then became two passes (one part per
class first, then the other models); perf3-f construct: warm-up done at t=-1.6 s (before play), worst paste tick
50 ms (one prisoner pod at t=0.7, 46 ms), no tick over 100 ms after start-up. perf3-g bigcity: warm-up done at
t=-1.6 s, worst paste tick 86 ms from `acf_ammo` (83 ms) and `acf_engine` (70 ms) at t=86, both already warmed and
with no GC inside: a per-part ACF cost (scaled crates rebuild their volumetric mesh per entity), not first use. The
bigcity gate needs the ACF-side mesh cache. (perf3-f bigcity hung mid-play once, heartbeat lost for 45 s, no PB error
in the log; not reproduced in perf3-g on the same code; unexplained.)

**Left:** the E2 compile in the final tick (8-35 ms, 101 ms when GC lands in it). Splitting it into its own tick
(3d remaining plan, step 2) caps the final tick at the compile; not done. `acf_crew` per-part cost: ACF-side.

## 4. Findings that change the plan (c)

1. **AD2's paste already works with `Player = nil`** (the `if Player ... else ...` branches at `sv_clipboard.lua:1208-1273`,
   and the engine `Paste` uses `Player or NULL`). PB's current workaround (pick a player, swap `AddCleanup`/`AddCount`
   on the Player metatable, fake `PlayerCheckLimit`) is unnecessary even if AD2 stayed. ACF's `DoSpawn` skips limits when
   the player is invalid (`registration.lua:239`). Failure paths call `Player:ChatPrint` (nil crash) on blacklisted classes.
2. **AD2 in its default (non-strict) mode runs `table.Add(entity:GetTable(), data)`** (`sv_clipboard.lua:864`).
   *Correction (2026-11-19):* GMod's `table.Add` appends the source's *values* under new integer keys
   (`lua/includes/extensions/table.lua:124`), it does not copy keys, so it cannot set named fields; it only litters the
   entity table. PB's paster skips it. The whitelist idea below still holds for anything PB copies itself. PB's paster must restore only a whitelist: `Class Model PhysicsObjects ACF_UserData ACF_Version DT EntityMods
   BoneMods BuildDupeInfo CollisionGroup Skin BodyG` plus whatever the registered class's `Args` name.
3. AD2 adds things PB does not need: permission checks (`IsAllowed`, `PlayerSpawnSENT`), undo/cleanup/limit accounting,
   per-player frozen-object tracking, chat/net reports, ghost/preview, file browsing, the timed spawn queue, `ad2temp.txt`.
4. The engine's `duplicator.Paste(Player, entityList, constraintList)` (always present, nil-safe) already does steps 3-7
   except the AD2 ordering of `PostEntityPaste` and parenting. It reads `EntTable.Pos/Angle`, so PB must set those and
   call `duplicator.SetLocalPos/SetLocalAng` (or pre-transform). It is a candidate engine for the new driver; the
   alternative is a PB loop of ~80 lines following section 3.
5. Wire and ACF compat hooks (`AdvDupe_FinishPasting`, `AdvDupe2_PreCreateEntity`) must still be fired by whatever pastes.
6. E2 and Starfall chips run code. They are in "public" bundled dupes. Policy: strip classes `gmod_wire_expression2`,
   `starfall_processor` (and any class not on an allowlist) before spawning; admin-approved dupes may opt in.

## 5. Proposed shape of the replacement (for the Opus design pass; not decided here)

Driver `paste`: `Decode(raw) -> dupe | nil, err` (pure, headless-testable, bounded by size, entity and constraint
caps; revision 5 only); `Plan(dupe, allowlist) -> filtered tables`; `Spawn(plan, pos, ang) -> handle` (steps 1-8,
every foreign call behind the Guard; entity budget enforced; one handle owns every created entity and constraint
for later removal); optional AD2 fallback driver behind the same two functions.
Gate: all 16 bundled dupes spawn, activate, drive and fire at least as well as the AD2 path on a test run, with no
player online, and the entity/constraint counts match the dupe minus stripped classes.

## 6. Unverified (honest list)

- Nothing here has been run in game. The bone-position formula (step 1) was read, not executed; PB's existing
  `V.Spawn` offset convention (`HeadEnt.Z`) is unproven.
- `CPPISetOwner(nil)`/`SetPlayer(nil)` inside ACF's `DoSpawn` with no player (`registration.lua:223`): not read in
  depth; may need a placeholder owner entity.
- Whether the vehicles still work without their E2/Starfall chips, and whether Primitive hull entities are required for
  collision or only for looks. Needs a run with chips stripped and with primitive classes removed.
- `util.Decompress` accepting AD2's payload directly in the Lua realm (AD2 does exactly this, so very likely; the
  Python reader used `lzma.FORMAT_ALONE` successfully).
- The engine `duplicator.Paste` path for `acf_*` ordering problems (section 4.4).
- Entity-modifier registries that a headless server may not have registered for classes it lacks (Primitive etc.).
