# Doctrine arsenals: each side designs and evolves its own vehicles

Owner request (2026-11-24): "i want them to develop their own vehicle profiles so fights actually show two different
doctrines fighting!" Design pass written 2026-11-24 from the code as it is (file:line references below). Status: not
started. Proposed as a big feature (BF16); it absorbs the per-role purchase learner and the enlisted-design tally.

## What exists and why the two sides still look alike

- **Doctrines are strategy only.** `Gen.Doctrines` (sv_general.lua:50) are Cfg overlays (raider, hunter, prober,
  standard), drawn per general so the war's generals differ (`PickDoctrine(nil, DoctrinesInUse(base))`), learned per map
  (`Gen.DoctrineAdapt`). Nothing in a doctrine touches which vehicles exist or how they are built.
- **Purchases are learned globally.** `Cmd.Buy` (sv_commander.lua:12) chooses in context `"role:" .. want`
  (sv_commander.lua:149). Both sides read and write the same context, so the learner pulls both toward one favourite per
  role: the opposite of two doctrines.
- **Every side fields the same dupes.** The library (sv_vehicles.lua) holds ACF's bundled public dupes plus enlisted
  player designs; `V.Decode` caches one decoded table per entry (`V.Cache[e.ID].Dupe`) and every paste reads it.
- **Outcome is lifetime and kills** (sv_commander.lua:302), not the cost exchange the plan calls the general's first
  principle (PLAN.md "Design north star").

See also: dev/docs/FACTIONS.md (factions, unit types, research, liveries, placement rule) and dev/docs/VEHICLE_GEN.md (the
style genome that shapes a generated vehicle; prototype in dev/prototypes).

## The idea in one paragraph

A doctrine gains a **vehicle taste** (what it values in a vehicle) and an **arsenal** (vehicles it has designed). A design
is a **genome**: a small bounded set of numbers applied to a chassis from the library by a pure function that edits the
decoded dupe table before it is cached. The arsenal's designs are bought through the existing adaptive selector, in
contexts keyed by doctrine, scored by cost exchanged. Between rounds the doctrine replaces its worst design with a
mutation of its best, steered by what has been killing its vehicles (side hits, HEAT, rear). Fixed per-doctrine bounds
keep the two sides from converging, so the counter-adaptation shows: one side learns spaced armour against the other's
HEAT, the other answers with darts.

No new mechanism: genomes are data on library entries (registry), choice is Score + Ladder through `PB.Adapt`, the edit is
a pure transform at the paste driver's input (driver layer, decode time, cached), mutation is a Budget-bounded task at
round end.

## Stage 0: the doctrine chooses its vehicles (small, existing dupes only)

1. **Per-doctrine purchase contexts.** `buyCtx = "role:" .. want .. "|d:" .. g.Doctrine` (fallback "standard"). Each side
   now learns its own roster preferences; with different draws the two rosters drift apart on their own.
2. **Vehicle taste in the prior.** Each doctrine gets `Taste = { PW, Caliber, Cost, Mass }` weights over the live
   profile (`V.Profile`: PW kW/t, Caliber, Cost, Mass). Prior = existing affinity score x `Taste` score (normalised,
   clamped 0.15-0.95 as now). Seeds: raider favours PW and low cost; hunter favours caliber and muzzle velocity; prober
   favours low cost and count; standard is neutral.
3. **Outcome = cost exchanged.** Per unit: points destroyed by it over its own price, blended with the current lifetime
   term so a quiet survivor is not zero: `min(1, 0.4 * life/180 + 0.6 * min(1, killedCost / price / 2))`.
   Needs `u.KilledCost` accumulated where the kill is credited (find the existing credit path; do not add a second one).

Players see it at once: the war start line already names the doctrine (`DoctrineText`); add the taste ("raids: fast,
cheap vehicles").

## Stage 1: designs (variants of a chassis)

A genome edits a copy of a decoded chassis dupe. Version 1 genes are the ones that are safe on any dupe and change how
the vehicle fights:

| Gene | Range | Edit | Works on |
| --- | --- | --- | --- |
| `Front`, `Side`, `Rear`, `Top` | 0.6 to 1.6 | scale the thickness of external plates facing that way | `primitive_shape` cubes and hollow cubes only |
| `Mat` | per facing: keep, RHA, DU, NERA, Aramid liner | set `EntityMods.ACF_ArmorMesh.Materials` on plates facing that way | any armoured part with a mesh entry |
| `Ammo` | KE share 0 to 1 | set crate ammo types between the gun's AP/APFSDS and HEAT entries | `acf_ammo` with both available |
| `Liner` | on/off | aramid material on the innermost plate of the crew compartment | primitives |

Rules for the transform (pure Lua, headless-tested, one file under 300 lines, `sv_arsenal.lua`):

- **Facing** of a plate = its outward normal in the baseplate frame (forward = baseplate forward, as `Analyze` already
  reads, sv_vehicles.lua:143). External = no other armour part beyond it along that normal (ray test against the dupe's
  own part boxes, decode time only).
- **Thicken outward only.** Keep the inner face where it is so nothing inside (crew scan boxes, components) is crowded.
  Moving a primitive's centre shifts its clip planes: for each `proper_clipping` entry adjust the distance by the normal
  dotted with the local shift (and the matching `improved_clipping` / `clips` copies). Test it with a clipped plate.
- **Never** touch components, links, `ACF_UserData` beyond ammo type, chips, seats or constraints. A genome that fails
  validation yields the unedited chassis (Ladder bottom rung) and a lowered estimate.
- **Cost** is measured, not predicted: the first spawn profiles it (`V.Profile`), so `V.Price` prices each design by its
  real ACF cost and the cost-exchange outcome stays fair. Offline estimate for the menu: plate volume x `CostMul`.
- Prop-based plates (`prop_physics` with sprops models) cannot change thickness: they take `Mat` only.

Library: a design is a library entry `{ ID = "<chassis>#<doctrine>#<n>", Chassis = <entry id>, Genome = {...},
Doctrine = name, Designed = true }`. `V.Decode` of a designed entry decodes the chassis (cached), deep-copies `Entities`,
applies the genome, caches the result under the design's ID. Pastes, profiles, hull learning and the selector work
unchanged. Bounded: at most `pb_arsenal_size` (default 6) designs per doctrine, persisted in
`data/pb_bases/arsenal.json`, validated on load like every untrusted file (keys, ranges, counts).

## Stage 2: the arsenal evolves

At each round end (BF10 victory rounds) or every N purchases, per doctrine:

1. Rank its designs by the selector's estimate in its contexts.
2. Replace the worst (if it has enough reports) with a **mutation of the best**: each gene moves by a small random step,
   plus a **directed step** from what killed this doctrine's vehicles since the last update:
   - most lethal hits from the sides -> `Side` up, `Front` down (budget-neutral pair);
   - most from HEAT -> NERA or spaced materials on that facing;
   - most from the rear or top -> `Rear` / `Top` up;
   - dying with ammo left and few kills -> `Ammo` toward the other type.
   The damage record comes from ACF's own damage path PB already watches (find it; the hit's direction relative to the
   victim's baseplate and the round type are enough).
3. **Doctrine bounds keep sides apart**: each doctrine fixes the range of some genes (hunter: `Front >= 1.2`; raider:
   total armour share low, never DU; prober: cheapest chassis only). Mutation clamps to them, so convergence cannot
   happen; counter-adaptation still does.
4. Announce it as an event (PLAN.md "The living war"): "Blue's engineers up-armoured their flanks after losing 7 tanks
   to side shots." The war map's faction card lists the current arsenal and why.

Hostile-safe: genomes are produced only by PB from its own outcomes; outcome weights are the existing per-source caps
(sv_adapt.lua), so a player feeding kills cannot steer a doctrine's designs; arsenal files are validated on load.

## Stage 3: generated vehicles, built like a good player's (owner 2026-11-24)

Owner: "there should be 2 relatively large wheels axis's to the base at the front and back, with the tank track tool auto
threads being the actual visual models. the tanks should be prop2meshed with 0 visual prop components. look at the public
dupes to get an idea. these should be optimized, legal, and believable player vehicles."

**What the public dupes do** (all 18 in `ACF-3/data_static/acf_public_dupes` decoded 2026-11-24). The tracked Norinco
set (ifv10030, lt85, aa15, aa35, spg170) is the model: 58-90 entities, **0 visible props**, armour as invisible
`primitive_shape` plates (20-39), 6 invisible wheels (`sprops/geometry/fdisc_48`, `MakeSphericalCollisions` radius about
24, mass 100, alpha 0), 3-5 `sent_prop2mesh` for everything seen, one `sent_tanktracks_auto` (mirrored, 7-8 drawn road
wheels) for the running gear. Wheels hold to the baseplate with one Axis each (ifv10030, to_let_bol) or
AdvBallsocket + Rope + Elastic suspension (the others). Drivetrain: CVT into two 2-speed boxes, one per side.

**"Legal" = ACF's own paste tests pass with none suppressed** (`acf_baseplate/modules/autotest.lua`):

| Test | Limit |
| --- | --- |
| Physical entities | at most 11 (baseplate, wheels, maybe a steer plate) |
| Constraints per physical entity | at most 9; total at most 50 |
| Physical props | alpha 0 or NoDraw (spherical wheels exempt) |
| Parented props and primitives | alpha 0 or NoDraw (models named `antenna_`, `light_` exempt) |
| Parented and constrained | never both |
| Entities | at most 150 |
| Prop2mesh | at least one controller |
| Armour | no convex left on Default |
| Crew, links, baseplate orientation, AIO drivetrain discovery | must pass |

**The PB chassis standard** (what a generated vehicle is):

- **Physical: baseplate + 4 wheels.** One large wheel front and one back on each side (the owner's "front and back";
  say if it should be 2 in total), invisible, spherical collisions, one Axis each to the baseplate, nothing else
  constrained: 5 physical entities, 4 constraints. Stiffer and cheaper than the public dupes' rope suspensions, and the
  AIO finds the drivetrain the same way. Wheel radius sets ground clearance; gearbox final drive is solved from it.
- **Running gear seen: one `sent_tanktracks_auto`**, mirrored, its drawn road wheels and track fitted to the hull length
  (wheel count and radius from the chassis spec). Copy the entity's data table from a public dupe and change only the
  fitted fields; do not hand-write it.
- **Armour: invisible `primitive_shape` plates** parented to the baseplate (turret plates to the turret ring), each with
  its ACF material, mitred with clips. The mitred-plate builder exists outside this repo (hull sections -> plates,
  checked against the decoder).
- **Everything seen: prop2mesh.** One controller for the hull, one for the turret, one for the gun (they move
  separately), each a mesh of the faction livery and fittings (FACTIONS.md). No visible prop anywhere.
- **Components: the flank-survival layout rules** learned on the owner's testbed 5: single points of failure (CVT, double
  differential) low on the centreline; redundant pairs (drivers, engines, loaders) diagonal; two crates; commander
  linked as second gunner. One CVT into one double differential linked to the four wheels.
- **Budget:** aim under 80 entities (public tracked dupes: 58-90).

**Formats, verified 2026-12-01 (STATE 736)** from source (`Dev/gmodds/addons_stage/prop2mesh`, `.../tanktracks`) and
the decoded lt85:

- **Prop2Mesh:** `EntityMods.prop2mesh = { [1] = controllers, [2] = partlists }` (`sent_prop2mesh/init.lua:238-298`).
  A controller is `{ crc, mat, col{r,g,b,a}, scale, uvs, bump, clips }`; `partlists[crc]` is `util.Compress` of the
  JSON part list, keyed by the CRC32 of the compressed bytes (lt85: zlib.crc32 of its blob equals its key). A model part
  is `{ prop, pos "[x y z]", ang "{p y r}" }`, plus `scale`, `clips`, `bodygroup` when set (`sv_entparts.lua:84-135`).
  Model-part-only meshes need no Blender: `dev/tools/ad2_encode.py` `p2m_partlist` writes one.
- **tanktracktool:** `EntityMods.tanktracktool = { data = values, links = {} }` (`netvar.lua:609-668`), uncompressed,
  no version field; partial data falls back to defaults. The auto track's wheels are value arrays, not entities, so
  `links` stays empty. Fitting a hull: `suspensionX` (length), `wheelRadius` (with every `whnOverride` 0), `wheelCount`.
- **AdvDupe2 writer:** `dev/tools/ad2_encode.py` writes v5 files; all 18 public dupes decode, re-encode and decode
  again byte-identical (`--roundtrip`). The reader now keeps tables used as keys and negative zero, so nothing is lost.

Live 2026-12-01 (STATE 737): GMod reads the writer's files. lt85 re-encoded by `ad2_encode.py`, and again with every
Prop2Mesh part list regenerated by `p2m_partlist`, each pasted with PB's paster, drove and killed the original lt85 in
`tw_trial` (load one with `tw_live_report libadd advdupe2/<path> <name>`). Still open: whether the client draws a
regenerated mesh (JSONToTable turning `"[x y z]"` into a Vector; needs the client's eyes), and whether an Axis-only
four-wheel tank steers well under the AIO.

Livery (STATE 738) needs no generator: prop2mesh controllers are recoloured live (`SetControllerCol`) when a bundled
or designed vehicle is ready, in its side's hue at each part's brightness (`tw_vehicle_livery`). Generate offline (a tool
writes dupes from a spec into `data_static`, validated by ACF's paste tests in the GLuaTest clone), so the game only
ever sees vehicles that already passed.

## Tasks (top first; each is one loop step)

| # | Task | Check |
| --- | --- | --- |
| A1 (done, STATE 719) | Per-doctrine purchase context (`"|d:" .. doctrine`) in sv_commander.lua Produce; a general without one is standard | doctrine_test: two generals with different doctrines report to different contexts |
| A2 (done, STATE 719) | `Taste` weights on `Gen.Doctrines` and the prior multiplier; DoctrineText gains the taste line | test: raider's prior ranks a high-PW cheap entry above a heavy one; hunter the reverse |
| A3 (done, STATE 720) | Cost-exchange outcome (`u.KilledCost` at the single kill-credit point) | test: a unit that killed twice its price reports more than one that lived long and killed nothing |
| A4 (done, STATE 721) | `sv_arsenal.lua`: plate facing + external test on a decoded dupe (pure) | fixture dupe: every external plate of a box hull gets the right facing |
| A5 (done, STATE 722 thickness, 729 material) | Thickness and material transform with clip correction | test: a clipped cube thickened outward keeps its inner face and its clipped shape |
| A6 (done, STATE 728) | Ammo-mix gene | test: crate ammo types follow the KE share; a gun with one type is untouched |
| A7 (done, STATE 723) | Designed library entries through `V.Decode` (deep copy, cache per design, fallback to chassis) | test: decode of a design returns the edited table; the chassis cache is untouched |
| A8 (done, STATE 724-725) | Arsenal per doctrine: seed from taste + bounds, persist, validate on load | test: a corrupt arsenal file loads as empty; bounds hold after 1000 mutations |
| A9 (done, STATE 726) | Round-end mutation with directed steps from the damage record | general_sim: a doctrine losing to side hits raises `Side` over a few rounds |
| A10 (done, STATE 727; UX check open) | War map and event line for arsenal changes | UX check in RELEASE.md live checklist |
| A11 (step 1 done, STATE 730: legality check; step 2 done, STATE 736-737: formats and the dupe writer, read live; generator open) | Chassis generator, offline: spec -> dupe meeting the PB chassis standard (stage 3) | decode check: 5 physical, 4 Axis, 0 visible props, 1 tracks, every plate armoured; GLuaTest: ACF paste tests pass with none suppressed |

Live checks (owner's call, RELEASE.md): two sides with different doctrines field visibly different vehicles within a
round; a designed vehicle pastes, drives and fights like its chassis; its live ACF cost matches the menu estimate within
10%.
