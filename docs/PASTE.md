# Paste spike: spawning ACF vehicles without AdvDupe2

Task 0.8 (read-only research, 2026-11-19). Owner decision: bypass AdvDupe2 (AD2); build a specific tool.
Everything below was read in installed source (paths given) or measured offline with `tools/ad2_decode.py`.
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

**Verified:** `tools/ad2_decode.py` (a 130-line reader of exactly this spec) decodes all 16 bundled dupes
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

## 4. Findings that change the plan (c)

1. **AD2's paste already works with `Player = nil`** (the `if Player ... else ...` branches at `sv_clipboard.lua:1208-1273`,
   and the engine `Paste` uses `Player or NULL`). PB's current workaround (pick a player, swap `AddCleanup`/`AddCount`
   on the Player metatable, fake `PlayerCheckLimit`) is unnecessary even if AD2 stayed. ACF's `DoSpawn` skips limits when
   the player is invalid (`registration.lua:239`). Failure paths call `Player:ChatPrint` (nil crash) on blacklisted classes.
2. **AD2 in its default (non-strict) mode runs `table.Add(entity:GetTable(), data)`** (`sv_clipboard.lua:864`): every key
   of the dupe table, including the stale `_contraption`, is written onto the new entity. A crafted dupe can set arbitrary
   fields. PB's paster must restore only a whitelist: `Class Model PhysicsObjects ACF_UserData ACF_Version DT EntityMods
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
