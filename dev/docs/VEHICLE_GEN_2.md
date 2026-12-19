# Vehicle generator, version 2

Scope: ACF support only, not a flagship feature. See `VEHICLE_GEN.md`, "Scope".

The design and implementation plan for rebuilding the procedural vehicle generator. It replaces the approach in
`VEHICLE_GEN.md` phase by phase; that file stays the description of what runs today until phase 6.

Status: approved by the owner on 2026-12-02 with the decisions in section 2. Phase 0 (measuring) is under way.
Written against `0b5a1a7`.

How sure each statement is:

- **verified**: read in the code or docs.
- **measured**: output of a script that was run.
- **reported**: a figure from a code audit that was not recounted.
- **proposal**: a number or idea that does not come from the owner's files. Treat it as a starting guess.

---

## 1. The short version

Today the generator draws a hull in a school's style, then grows it in steps until the parts fit, and what it draws
is the armour itself. Version 2 turns that inside out, in the owner's words: "move the components to where they could
realistically be, take the minimum spacing to cover all of that, work from there".

```
Brief ──> Parts ──> Placement ──> Armour ──> Visual ──> Running gear ──> Scorecard
what it   chosen,   where each    smallest   what you   tracks or        gates and
is for    real      would really  simplest   see; free  wheels, fitted   scores
          sizes     sit, packed   wrap       to differ
```

Three nested shells: **parts inside armour inside visual.**

1. **Parts and placement first.** Real ACF part sizes, realistic positions, minimum spacing.
2. **Armour is the smallest, simplest wrap** of the placed parts: a block cut by planes until every plane touches
   something that needs the room. Few slabs. Thickness is what the protection target asks, face by face.
3. **The visual is free.** It is built around the armour by the plane recipe in the faction's style, then dressed
   (chamfers, panels, fittings, paint groups, camouflage). It only has to generally represent what is underneath.
4. **Classes are data sheets**, so every type runs through the same stages.
5. **Tier sets how much waste is allowed.** Tier 3 allows none.

"Best" is defined by a scorecard (section 6): function gates, waste measures, fair trials against today's vehicles,
look scores, and the owner's eye.

---

## 2. Owner decisions (2026-12-02)

| # | Question | Owner's answer | What it changes |
|---|---|---|---|
| D1 | May the drawn mesh differ from the armour? | "yes, this can differe quite alot actually. the armor should be as simplified as possible, where as the visual model can look like whatever aslong as it generally represents the underbelly" | Armour gets a plane budget and a slab count to minimise. The visual is its own shell. The only hard link: no armour outside the drawn shell |
| D2 | Hull and turret from the plane recipe; ring loft retired after an A/B? | "yes" | The recipe builds the visual shell; the same plane cutting builds the armour wrap |
| D3 | Looks before competence? | "competence first, ie move the components to where they could realistically be, take the minimum spacing to cover all of that, work from there! it should be EXTREMELY competent and have 0 waste by tier 3" | Competence is phase 1. The pipeline is inside-out. Waste is defined and gated (section 5.5) |
| D4 | Ground classes only? | "all" | Every type is in scope, aircraft and boats included, ordered after the ground classes (see open question Q1) |
| D5 | Stock materials only? | "yeah only base acf stuff" | Materials and models come only from what a base ACF server has (see open question Q2) |
| D6 | Where the code lands | agreed: this checkout, new files plus small edits | No branch. Every save under `lua/` hot-reloads, so the loader rule in `CLAUDE.md` applies |
| D7 | Doctrines (2026-12-03) | owner: "make it part of the seed and have it be doctrine dependent. but honestly i dont want doctrines at all, i want a system so good it stumbles into the real life doctrines on its own" | Hand-written schools become temporary scaffolding. The seed draws a faction's circumstances (threats, limits, what it values); the design, including survivability layouts such as hard-to-read internals, comes from optimising against them. Planned as a phase after phase 1 (owner: finish phase 1 first). Method (owner, same day): "i don't want a brute force search ... id rather just have it randomize within constraints that will produce competent outputs every time": constructive generation, rules derived from first principles (exposure computed analytically from threat geometry, not shot simulation), random choice only among options those rules allow; needs ACF-3's damage code read first. Owner, same day: keep the packer's small search for phase 1; "it should do everything and anything and learn what it should be accounting for and what designs best match with cost and etc constraints. crew have value but a mobility kill is pure death since you can't drag vehicles on acf and we don't have support for disabled vehicles": the option space is open (no list of known doctrines), the weights are learned, and an engine, gearbox, track or driver loss counts as losing the vehicle |

---

**Owner, 2026-12-06 18:52 (supersedes the look in section 5.6 and widens D4, D5):** vehicles should "look like a person
made them with building tools ... it can be anything. A truck. A car. An aircraft. A technical. Anything. Done within
gmod", and "look different than they physically are". ACF stays for engines, guns and armour. So phase 1 (competence)
is unchanged; the visual is no longer a smooth generated shell but props laid the way a builder lays them (PHX plates on
the grid, real seats, tyres, drums, sheet metal), made by the Builder in `dev/PLAN_PROTOTYPE.md` section 1b and drawn
by the client. Content: base GMod, Half-Life 2 and ACF.

## 3. What is wrong today

| # | Finding | Evidence |
|---|---|---|
| 1 | The hull is drawn first and grown until parts fit | `Layout.Fit` grows genes in steps of 2 for up to 80 steps, then walks them back (verified, `sv_layout.lua`) |
| 2 | The layout knows only some of the parts | `Layout.Parts` places breech, recoil, ram, crew seats, one powerpack block (64 x 38 x 62), troops, and a carousel or rack. Fuel, gearbox, turret motors, gyro and crates are added later by `sv_chassis.lua` at fixed offsets (`MOTOR_OFFSET = 6`, `RING_MOTOR_DROP = 4`) (verified). Stroke H notes they overlap crew and guns |
| 3 | Armour is one table for every vehicle | `Slabs.ARMOUR_MM` = front 100, side 45, rear 30, roof 25, belly 20 mm for every class and tier (verified) |
| 4 | The drawn mesh is the armour plate set | A tier-2 tank shell averages 81 faces / 154 triangles over 20 seeds (measured). One armour slab per face (verified, `sv_slabs.lua`) |
| 5 | Almost everything else drawn is boxes and 10-sided cylinders | On a tier-2 tank the fittings are 2,642 of 2,796 triangles, 94% (measured). `SIDES = 10`; every fitting is built from `Box`, `Cylinder` or `Prism` in `sv_kit.lua` (verified) |
| 6 | No edge treatment, no shading help | The OBJ writer emits positions and faces only; `vsmooth = 0`; main paint is tiled `phoenix_storms/concrete0`; kit paint is untextured (verified, `sv_look.lua`) |
| 7 | Camouflage is decided per plate | A hash of each plate's centre: 25% second colour, 25% third (`CAMO_SHARE`, verified) |
| 8 | Running gear is the same on every vehicle | `TRACK_WIDTH = 18`, `ROAD_WHEEL_MAX = 16.5`, `SPROCKET_RADIUS = 10` (verified, `sv_chassis.lua`) |
| 9 | Proportions are single numbers | Ring at 0.42 or 0.57 of the length, gun 0.38 past the nose, turret 0.78 of hull width, though the comment above them gives ranges (verified, `sv_style.lua:215-228`) |
| 10 | The owner's plane recipe is not wired in | `Plates.Outlined`, `Plates.Profile`, `Plates.IsConvex` are called only from `dev/tests/run_tests.lua` (verified by search) |
| 11 | Skirts skip the placement check; a failed fitting is left off | `Skirts` builds at literal offsets outside `Fit`; a failed fitting goes on `kit.dropped`. A tier-2 tank loses 1.7 on average (measured) |
| 12 | Nothing measures waste or looks | The variety check covers hull, turret and gun outline only. `dev/tools/render_tanks.lua` loaded the generator modules from `lua/tw/dev/`, where they no longer are (verified; repaired in phase 0) |

---

## 4. Limits the design lives inside

| Limit | Source |
|---|---|
| prop2mesh reads only `v` and `f` from an OBJ: no custom normals, UVs or vertex colours. Flat normal per triangle, optional angle smoothing (`vsmooth`), box-projected texture. Its draw entity casts no shadow | verified in prop2mesh source |
| One material and one colour per controller; one `sent_prop2mesh` carries many controllers. Extra paint groups cost no entities | verified, `sv_look.lua` |
| ACF legality: 16 paste tests. At most 11 physical entities, 150 in all, nothing visible except prop2mesh (sphere wheels exempt), no convex on default armour | `ARSENAL.md` |
| `starfall_prop`: 10 convexes per prop, 300 vertices per convex | reported from Starfall source |
| Hard dependencies: GMod, ACF-3 and what ACF-3 requires. Content: base game and ACF only | `CLAUDE.md`, decision D5 |
| About six live ACF vehicles; under 80 entities per vehicle | `TOTAL_WARFARE.md`, `run_tests.lua:2808` |
| No part positioned by a literal coordinate; add-on parts generated from the surface they attach to | `FACTIONS.md`, `TANK_DESIGNER.md` |
| A look is unverified until seen in the real client; the client is launched only when the owner asks | `STYLE_HL2.md`, `CLAUDE.md` |
| This checkout is the live addon: a save under `lua/` runs at once. New files go in the loader first | `CLAUDE.md` |
| One task at a time from `dev/STATE.md`, diffs under about 150 lines, checks 1 to 3 after every edit | `CLAUDE.md` |

---

## 5. The design

The caller's side does not change: `Foundry.Dupe(recipe)` with the same recipe fields.

### 5.1 Brief and class sheets

A class is a data table, not code (no `if class ==` ladders). A sheet says:

- the zones along the vehicle and what each holds (driver, fighting compartment, powerpack, payload);
- the bodies it is made of: hull, turret or casemate, cab, cargo bed, pods, airframe;
- drive: tracked; wheeled 4x4, 6x6, 8x8; rotor; hull in water;
- role parts: troop bay and doors, cargo bed, crane, dozer blade, radar, launcher;
- weapon mounts and arcs;
- the numbers its gates use: speed band, protection target, ammunition load.

| Class | Today | Order |
|---|---|---|
| Tank | generated | lead class, phases 1 and 2 |
| IFV, APC, SPG, AA, supply | generated from `Style.CLASSES` (`sv_style.lua:168-184`) | phase 3, first |
| Light tank, tank destroyer, armoured car, mortar carrier, rocket artillery | none | phase 3 |
| Transport truck, logistics, technical | named in `FACTIONS.md`; no wheeled chassis exists | phase 3, after the wheeled chassis |
| Recovery, engineer | named in `TOTAL_WARFARE.md` | phase 3 |
| Aircraft, boats | section 8 of `TOTAL_WARFARE.md`: wait until ground wars are solid | phase 5 |

### 5.2 Parts

- Port the 13-step decision chain from `TANK_DESIGNER.md` to Lua (task D6 there; the working prototype is
  `dev/tools/vehicle_model/designer.js`): requirement, gun, loading, ammunition, crew, turret, powerpack, fuel, hull,
  armour, budget, real-world fit, repairs.
- Every part carries its real size, never guessed: gun and breech, crates, crew, engine, gearbox, fuel, turret
  ring, motors, gyro. A catalogue already exists: `dev/tools/vehicle_model/toolkit.json` (99 engines, 15 gearboxes,
  12 guns, crew, armour and fuel, built by `acf_toolkit.py` from ACF-3's part tables and model sizes). Phase 1 turns
  it into a Lua data file, checks it against the installed ACF-3, and measures whatever sizes it lacks with a probe.
- Every part carries its clearances: crew headroom, recoil and ramming path, gun depression sweep, the ring's
  swept circle, service gaps.
- The chain loops where real design loops: mass sets the tracks, the tracks set the width between them, the width
  limits placement. Its last two steps (real-world fit, repairs) close that loop.

### 5.3 Placement

- Each part goes where it would realistically be. The rules are per class sheet and come from the owner's data:
  the layouts of 37 post-war MBTs and 58 ACF builds in `TANK_DESIGNER.md`, and `layouts.json` in
  `dev/tools/vehicle_model/`.
- Parts are packed with minimum spacing: only the clearances above.
- The packer tries the arrangements the rules allow (which side, which order, upright or flat) and gives each one
  number: the mass of the armour that would wrap it. This is the project's **Score** mechanism.
- A design may use any arrangement within its tier's slack of the best one; the seed and the school choose among
  those. At tier 3 the slack is zero.

### 5.4 Armour

- Start from the block around the placed parts. Add cuts one at a time: each cut is the plane, from a fixed set of
  directions, that removes the most empty volume and stops when it touches a clearance.
- Stop when the next cut would remove less than the tier's slack, or at the plane budget. This one stop rule sets
  the trade between "as simplified as possible" and "zero waste".
- Each face becomes one slab, as today (`Slabs.Build`, mitred corners, 10 to a prop). Fewer faces means fewer slabs
  and fewer props.
- Thickness comes from the brief, face by face: the line-of-sight thickness the protection target asks, turned
  into plate thickness by the face's slope. No face is thicker than its requirement.

Evidence that the cutting works (measured): the repo's own `Plates.Convex` cuts and re-cuts bodies sealed, at
about 1 ms per body.

### 5.5 Zero waste

Waste is anything the vehicle carries that does no work. Three kinds, each measured:

| Kind | Meaning | Measure |
|---|---|---|
| Volume | Armoured space that no part or required clearance uses | Every armour plane touches a clearance (tight). Fill: parts and clearances over interior volume |
| Mass | Armour thicker than its face needs, or wrapped around waste volume | Thickness equals the requirement face by face. Armour area over the tight wrap's area |
| Parts | A part with no function, or capacity nothing uses | Every ACF part linked and used. Engine power, fuel and ammunition inside the sheet's band |

Tier sets the allowance. **Tier 3 allows none**: every plane tight, the best arrangement, exact thickness.
Lower tiers allow a slack that shrinks tier by tier. The slack numbers are proposed from the phase 0 baseline,
not guessed here.

A consequence to know about: at tier 3, two vehicles from the same brief converge on the same armour, as modern
tanks do. Their differences come from the brief (gun, crew, loading, engine position, doctrine) and from the
visual, which decision D1 leaves free.

### 5.6 Visual

The drawn shell is built around the armour, never the other way round.

- **Shell.** The owner's plane recipe (three sections; cut in side view, 1 to 3 points at the front and 0 to 2 at
  the back; then in plan; then in cross-section) in the faction's school style. It may stand off from the armour
  and add shapes that hold nothing: stowage, spaced plates, sensor housings, deck furniture. A cut never goes
  inside the armour.
- **Chamfers** on every hard edge: one plane per edge, normal halfway between the two faces. Measured on a recipe
  hull at 1.5 units: 25 edges, still sealed, 99.9% of the volume, 124 triangles.
- **Panels**: large faces inset and pushed out or pulled in (the "clip, inset, extrude along the normal" rule).
- **Fittings**: the catalogue in `sv_kit.lua` stays (more than 30 types). Its three primitives are upgraded
  (chamfered box, smooth round with more sides, rimmed hatch). Skirts and fenders go through the placement check.
  A fitting that fails is moved or swapped, and what is still left off is a scorecard number.
- **Round parts** use `vsmooth`. The gun gets a tapered barrel, sleeve steps, a muzzle brake or bore evacuator.
- **Paint by group, not by plate**: base, shade, edge, dark metal, faction accent, camouflage. One controller each
  on the same entity.
- **Camouflage as a pattern** in vehicle space; faces are split along the pattern's edges so a stripe continues
  across plates.
- **Content**: base game and ACF only.
- **Tier sets the detail too.** The owner's 2026-11-24 note (quoted in `VEHICLE_GEN.md`): "at the start its
  basically just blocks of armor over components, but by the end it has a ton of details and a much more complicated
  shape". Tier 0 is close to the bare wrap; each tier adds cuts, panels and fittings.

Hard link to the armour: no armour outside the drawn shell. Reported, not gated: the share of the drawn outline
that has armour behind it, in front, side and top views.

First cut (`sv_dress.lua`, `Foundry.DupeV2(recipe, { dress = true })`): each armour shell drawn 1.5 units out, one
chamfer plane per hard edge (over 15 degrees) passing 0.1 units outside the armour's edge, paint groups edge, low,
roof and camouflage per face, and an octagonal barrel with a muzzle block. On levels 0 to 2 the drawn shells are
sealed, every hard edge is chamfered (18 to 29 per body), the armour sits 0.1 units inside, the drawn volume is 1.11
to 1.13 times the armour's, and a body has 92 to 150 triangles. A dressed tier 2 tank builds in 222 ms. Still to do:
the shell recipe's cuts, pulled-in panels and vsmooth (raised panels and camouflage as a pattern: below).

Fittings: `Dress.KitShape` gives `sv_kit.lua` the shape fields it reads, taken from the drawn shells (the hull's own
half-width, the track's outer edge for the skirts, the road wheels' top for the guard, the ACF gun's origin as the
pivot), so the catalogue is placed and checked against what is drawn; `Dress.Fenders` covers each track. Over 90
builds (levels 0 to 2, ten seeds, tiers 1 to 3) 29.5 fittings were placed and 8.7 dropped a build, with the headlights
and pioneer tools dropped in every build. The cause was the adapter, not the shell: v1's `W` includes a deck over the
tracks, but a v2 hull sits between its tracks, with a nose that narrows in plan and a turret almost as wide as the hull,
so the kit's fixed offsets from `W` landed off the nose or inside the turret's sweep, and the fenders were not among the
surfaces it cast against. Fix (all optional fields, so v1 is unchanged): `Dress.KitSurfaces` hands the kit the fenders
too; `shape.fenderX` puts the headlights, pioneer tools, rear bins and infantry phone on the fenders, as on real tanks;
`shape.driverAt` stands the driver's periscopes just ahead of the packed driver's seat, and the tow cable gets two
fallback spots when they take its own. Now 35.2 placed and 3.0 dropped a build, and nothing is dropped in every build
(most often: left exhaust louvres 40 of 90, engine deck grilles 30, turret side bins 28).

Panels and camouflage (`lua/tw/sv_dress_skin.lua`, after the kit in `Foundry.DupeV2`): `Dress.Panels` raises a plate
0.5 units out of each large face that is not a chamfer, 3 units in from its edges (faces of at least 4000, 2000 and 1000
square inches at tiers 1, 2 and 3). `Dress.Camouflage` cuts every face of the shells and panels along 4 (tier 2) or 6
(tier 3) seeded planes leaning across the vehicle's length, the same cut point on both faces of an edge, so the bodies
stay sealed; a camouflage face's piece takes its band's colour (base, camo2, base, camo3 in turn), so a stripe runs on
across plates and neighbouring bands differ. Tier 1 keeps one colour and no cut. Over 30 designs: 5.7, 8.7 and 15.2
panels and 339, 675 and 967 triangles (shells and panels) a build at tiers 1, 2 and 3, against about 240 for the bare
shells. Only raised panels so far: a pulled-in panel needs a cut into the convex shell. Unverified in game (not yet
pasted or seen).

### 5.7 Running gear

- Tracks fitted per vehicle: wheel count and radius from the track length and the school, sprocket at the
  powerpack's end, track width from a ground-pressure target, suspension type by school. All are existing
  `sent_tanktracks_auto` settings.
- Wheeled chassis: 4x4, 6x6, 8x8. Open: how many wheels can be physical inside the 11-physical-entity limit.
- The chassis standard in `ARSENAL.md` does not change.

### 5.8 How it sits in the project

- **Score**: the packer's one number per arrangement; the scorecard.
- **Ladder**: a design that fails a gate at run time falls back to the next seed, then to today's generator. The
  new path never blocks a spawn.
- **Budget**: generation runs under the shared job budget, in steps, so it cannot hitch a tick.
- **Guard**: ACF part sizes are read through the ACF driver and type-checked.
- Old and new sit behind one `tw_` switch until the owner flips the default.

---

## 6. Scorecard

**Function gates** (pass or fail, per seed):

| Gate | Check |
|---|---|
| F1 Legal | ACF paste tests 16 of 16, no ACF hints |
| F2 Fits | Every part inside the armour with its clearance, no two parts overlapping. 1000 of 1000 seeds per class |
| F3 Tight | Every armour plane touches a clearance, within the tier's slack; none at tier 3 |
| F4 Fights | Gun fires; depression reached; ammunition load and reload at the sheet's target |
| F5 Drives | Speed and turn inside the class band, measured in game |
| F6 Protected | Each face meets its line-of-sight target and does not exceed it |
| F7 Budget | Under 80 entities, at most 11 physical, at most 10 convexes per prop; triangle and spawn-time budget |
| F8 Represented | No armour outside the drawn shell; nothing floating or intersecting |

**Competence trials.** `TW.Trials` already runs fair matches (mirrored start, sides swapped) and ranks by a Wilson
lower bound on the win rate. Version 2 must beat today's generated vehicle of the same class, tier and faction, and
is also ranked against ACF's public dupes. Old-against-old runs first to measure the noise; only a difference
larger than that counts.

**Waste scores** (against the phase 0 baseline): fill, armoured volume over tight wrap, armour area over tight wrap,
armour mass, slab and prop count, entity count.

**Look scores** (against the baseline, from phase 2):

| Score | Measure |
|---|---|
| L1 Believable | Typicality per class against the 147-mesh corpus (today: tank 0.36 to 0.65, SPG 0.44, APC 0.5) |
| L2 Varied | Silhouette overlap between designs, within and between factions (`dev/tools/variety.py`, extended to running gear and fittings) |
| L3 Recognisable | A simple classifier names faction and class from the silhouette |
| L4 Surface | Share of area in large bare faces; share of hard edges chamfered |
| L5 Owner's eye | Blind old-versus-new pairs on a contact sheet, then in-game screenshots |

---

## 7. Phases

Every phase is split into `dev/STATE.md` tasks before work starts. Sizes are estimates.

### Phase 0. Measure (small; changes nothing that spawns)

- `dev/tools/render_tanks.lua` repaired so contact sheets work again.
- `dev/tools/vehicle_scorecard.lua`: mesh, armour and space measures for today's generator, per class and tier.
- The baseline goes in section 8 of this file.

**Gate:** the baseline exists.

### Phase 1. Competence, tank first (large)

Tasks, in order. Each is one `dev/STATE.md` task with its own check; none is entered there as an open task until
the owner says go. New files: `sv_designer.lua` (parts, placement), `sv_form.lua` (plane cutting for both shells);
neither name exists in `lua/tw/` today.

1. Parts catalogue as Lua data, generated from `dev/tools/vehicle_model/toolkit.json`; a headless test that every
   entry names a part the installed ACF-3 defines.
2. A size probe on a swarm clone for the parts the catalogue has no size for; an in-engine test (GLuaTest) that
   catalogue sizes match the live entities.
3. Part choice: the decision chain's steps from requirement to fuel. Brief in, parts list out. Tested against
   `designer.js` on fixed briefs.
4. Clearances per kind of part.
5. Placement rules for the tank sheet and the packer with its score. Test: 1000 seeds, every part placed, none
   overlapping.
6. The armour wrap: cuts added one at a time, plane budget, stop rule. Test: every part corner inside, every plane
   tight, sealed, convex, face count inside the budget.
7. Thickness from the brief; slabs through `Slabs.Build`. Test: each face meets its target and does not exceed it;
   at most 10 convexes per prop.
8. The chassis built from the parts list, replacing the fixed offsets. Test: under 80 entities, at most 11
   physical, no overlap with motors, gyro and crates included.
9. The `tw_` switch and the fallback ladder in `sv_foundry.lua`; the loader entry. The new path draws its plain
   armour wrap until phase 2.
10. The scorecard run on the new path; the tier slack numbers proposed from it.
11. Live: paste tests, drive and fire on a swarm clone, then trials (old against old first, for the noise).

**Gate:** F1 to F7; waste scores better than the baseline at every tier and zero at tier 3; fewer slabs and props
than today; trials won beyond the noise.

**Progress** (the ledger rows carry the check output):

| Task | State | Where |
|---|---|---|
| 1 Catalogue | done (row 838) | `lua/tw/sv_toolkit.lua`, generated; `dev/tests/toolkit_test.lua` compares it with the installed ACF-3 |
| 2 Size probe in engine | measured 2026-12-03: positions match. Crates were smaller live because the dupe gave no `NeckingScale` (ACF then builds an un-necked case); `sv_chassis.lua` now sets it to 1, the widest case the packer plans. Gearbox, gun and ring motor plans stay larger than live: the catalogue's `size_in` is the `.mdl` hull box, ACF sizes a part by its physics box (`acf/core/networking/model_data/model_data_sv.lua`); the live check asserts nothing reaches outside its planned box. Tightening needs physics boxes in the catalogue (owner decision) | most sizes come from ACF's source and the model files; `lua/tests/tw/vehicle_v2.lua` prints planned and live sizes |
| 3 Part choice | done (row 839) | `lua/tw/sv_designer.lua`; exact parity with `designer.js` |
| 4-5 Clearances, placement, packer | done 2026-12-03 (row 842): 1000 of 1000 briefs legal, suite green, independent audit clean | `lua/tw/sv_pack.lua`, `dev/tests/pack_test.lua` |
| 6-7 Wrap, thickness, slabs | done (row 840) | `lua/tw/sv_form.lua`; two lines in `sv_slabs.lua` |
| 8 Dupe from a packed design | done 2026-12-03: 100 of 100 tank recipes build, every part at its design origin, slabs at `face.need`; today's dupes pinned unchanged (48) | `Chassis.FromPack`, `Chassis.SpecOf` in `lua/tw/sv_chassis.lua`; `Foundry.DupeV2` in `lua/tw/sv_foundry.lua`; `dev/tests/foundry_v2_test.lua`, `dev/tests/chassis_pin_test.lua` |
| 9 Setting and fallback | done 2026-12-03: `tw_vehicle_gen` 1 or 2 (default 1); at 2 tanks are prebuilt in a job and every other case builds today's | `lua/tw/sh_config.lua`, `lua/tw/cl_menu_spec.lua`, the loader list; `Foundry.Prebuild`, `Foundry.Dupe` |
| 10 Scorecard on the new path | done 2026-12-03: `gen=` 1, 2 or both, paired table per tier; measured only, no slack values chosen | `dev/tools/vehicle_scorecard.lua` |
| 11 Live check | done 2026-12-03, findings open: six version 2 tanks pasted standing on their wheels (ground + HeadEnt.Z + 6, as the game fields them) with every part at its planned place, nothing outside its planned box, none disabled, every link made (the unmanned tank's screen to its gunner included), no hints but ACF's `ammo_no_weapon` on the unlinked stage 2 crates; reload 5.2-11.0 s manual and 5.6-12.2 s autoloaded (today's 3.5-6.8 s). Mass: live was 11-13 % over `design.mass.total` until the plan took ACF's own weights (`sv_pack.lua`): armour as the volume of the slabs `Slabs.ForBody` cuts from each shell (`Pack.SlabKg`; ACF weighs a convex by volume, `volumetrics_sh.lua`), each round as ACF's AP cartridge (`Pack.CartKg`; the designer's cube law was about half) and each crate at its capacity (ACF fills a crate whatever `RoundCounts` asks, `FitRoundCounts`), the autoloader at pi y^2 x 250 of its scale, and the ring and trunnion drives (`Pack.DriveMass`; the trunnion rides in the ring's load, which now sizes from the box's slabs, `Pack.BoxSlabKg`). Now every live total is within 0.12 % of the plan; drives and autoloaders exact, armour within 0.1 %, a gun-fed crate one round under (the round in the breech), turret motors within 5 kg. The scorecard over seeds 1001-1040 is unchanged in waste (1.15/1.15/1.20/1.28 by tier) and slabs; planned mass 19.6/19.6/33.6/60.2 t. Today's tanks show one ACF overlap each at tiers 1 and 3 (crew or gyro against a turret motor or gun). Trials, one tier 2 recipe, 12 matches a pairing over three runs: today against its twin 7-3-2 (the noise), version 2 against today 9-0-3 (score 0.875, Wilson lower bound about 0.60): favourable, not yet beyond the noise | `lua/tests/tw/vehicle_v2.lua`, `lua/tests/tw/vehicle_v2_trials.lua` |

The files differ from the note above: the catalogue has its own generated file (`sv_toolkit.lua`), and placement has
its own (`sv_pack.lua`) instead of sharing `sv_designer.lua`.

What phase 1 has found so far:

- Wrapping today's parts tightly saves only about 10 % of armour cost over their bounding box. Today's waste is the
  hull's size, so placement is where the gain is.
- A wrap's outer shell packs into 2 to 3 props a tank (today 8.8).
- ACF tests overlap on real collision shapes, so packing by model bounding boxes is safe, and armour never counts.
- The hull roof and turret floor plates block the crew-to-breech sight line: turret crew can hang into the hull
  only until their scan point reaches the turret floor.
- ACF's manual reload counts loader, commander and gunner, capped at twice the base rate.
- A turret balanced over its ring turns fastest, so the ring belongs under the turret's centre of mass.
- A transverse ("Trans") engine's output is at its origin, pointing sideways: it lies across the hull.
- Today's generator sits engine origins on the floor; the big V12's model reaches 11.6 below its origin.
- Today's chassis named two crew models by ids ACF no longer knows (row 841, fixed; live check owed).

### Phase 2. Visual, tank first (large)

- Client spikes first, because nothing here is proven in the real client. They need the owner's go-ahead to launch
  the game: a chamfered, paint-grouped shell next to today's; `vsmooth` on round parts; stock models inside
  prop2mesh; frame rate with six vehicles at rising triangle counts; a ground contact shadow; which stock materials
  read as painted steel.
- `lua/tw/sv_dress.lua`: shell, chamfers, panels, camouflage split, paint groups.
- `sv_kit.lua`: the three primitives, skirts through the check, the gun. `sv_look.lua`: `vsmooth` per part, paint
  groups. `sv_chassis.lua`: running gear fitted per vehicle.

**Gate:** F8; L1, L2, L4 better than the baseline; triangles inside the budget the spikes set; the owner's blind
pick and an in-game screenshot.

### Phase 3. Every ground class (large; one class at a time)

- `lua/tw/sv_classes.lua`: the six existing classes become sheets first.
- The wheeled chassis.
- Then the new classes in the order of the table in 5.1.

**Gate:** per class, the full scorecard and a contact sheet.

### Phase 4. Faction identity (medium)

- Each faction is a rule set over the same stages (briefs it prefers, shell cuts, panel style, kit set, paint
  groups, lights), not scale factors.
- Aimed at the stroke G goal ("immediately know who is fielding what") and the open note that rebel hulls all look
  the same.

**Gate:** L3, and the owner's judgement against `STYLE_HL2.md`.

### Phase 5. Aircraft and boats (size unknown)

- Research first: the generator can build an airframe or a hull through the same stages, but how TW flies or
  sails one is its own system and has not been looked at.

**Gate:** set after the research.

### Phase 6. Ship (small to medium)

- The switch default flips, and the old path is removed, only when the owner says so.
- Spawn-time and mesh-size pass. `VEHICLE_GEN.md` rewritten. `REFERENCE.md` regenerated.

---

### Later phase: the generator learns from the war (owner, 2026-12-03)

Owner: "i actually want you to make it train on vehicles that make it back to base or got repaired like in ww2! i want
everything to be cost analysis and actual like. Squad (the video game) tactics and Arma and stuff and real life
military. i want to basically see a real life military ant farm here."

Comes after phase 1 and needs these, in order (none started; each gets its own plan and the owner's go-ahead):

1. **Damage records.** Every hit on a TW vehicle: which part, from which direction, by which weapon, and whether it
   penetrated. Needs ACF-3's damage code read first (what it reports per part is unverified).
2. **Disabled vehicles.** Today a mobility kill (engine, gearbox, track, driver) is a loss: ACF vehicles cannot be
   towed and TW has no disabled state. Needed: detect it from ACF's own fields, crew behaviour (fight on as a static
   gun, bail), recovery (towing or a recovery vehicle), repair at a base or by supply vehicles (`tw_resupply` exists).
3. **Learning, WW2 operational research style.** Two sources, read the right way round:
   - Vehicles that come back (to base, or repaired in the field): their hits show what is *survivable*. The absence of
     returned hits in a zone, where losses show hits, marks the zone that kills (Wald's survivorship lesson, 1943).
   - Losses: which part failed first and what it cost.
   Both feed per-faction weights on the generator's choices; weights start neutral and are earned only by outcomes
   (rule U001). Every number is cost: what a design cost to build, repair and replace against what it killed.
4. **The generator draws with those weights**, still inside the constraints that guarantee competence (rule U027).

Owner, same day, narrowing this: "only do what's relevant here and create a rather general system that can be wired
into whatever". So the generator does not build damage records, disabled vehicles, recovery or repair. It offers one
general hook that any system can feed later:

- `Experience.Record(faction, designKey, event)` where `event = { kind, cost, part?, direction?, weapon? }` and `kind`
  is an open string (`"fielded"`, `"lost"`, `"returned"`, `"repaired"`, `"kill"`, `"hit"`, and whatever a later system
  adds). The design key names the choices the design was drawn from (the packer's `design.key` and the designer's
  choices), so an outcome can be credited to each choice.
- `Experience.Weights(faction)` returns per-choice weights the generator draws with; neutral until earned (rule U001).
  How events turn into weights (cost per kill, survivability read Wald's way) lives here, behind that one call.
- The existing equipment ledger (`lua/tw/sv_acf_ledger.lua`: fielded, losses, kills) is the first feeder.

### Later phase: an open design space (owner, 2026-12-03)

Owner: "i want to see some absolutely ridiculous wacky internal and armor designs lol. all it has to do is WORK and im
sure theres a ton of technically working nonsense. if you can recreate how original builders came to 'turret tanks' or
an mbt70 style rotating driver capsule (which works btw) that would be so awesome"

- The arrangement space is a grammar, not a list of known layouts: any part on any mount the rules allow (hull, a
  turret, the gun, a sub-turret or capsule on its own ACF turret drive), any number of turrets, crew anywhere they can
  do their job by ACF's rules. Known designs (multi-turret tanks, MBT-70's counter-rotating driver capsule in the
  turret, casemate tank destroyers) should be reachable from the grammar without being written in.
- "Turret tanks" should emerge from requirements: a gun that must cover all round without turning the hull, weighed
  against the cost of a ring and the armour round it.
- "Works" is the only bar: ACF-legal and passing the generator's checks. With neutral weights the early designs are
  the wackiest (exploration); the war's outcomes then pull each faction toward what pays. "0 waste" (D3) still holds
  inside whatever layout is drawn: a strange layout, packed tight.
- "Works" means what the server's ACF allows at design time: the grammar reads ACF's legality settings. Read in
  ACF-3: a running engine must be parented directly to a baseplate (`acf/core/legality/restrictions_sh.lua`
  `engine_parent`) unless the server setting `AllowArbitraryParents` is on (default off, `acf/core/globals.lua`).
  With it on, an engine may ride a turret, driving a hull gearbox through a shaft on the ring's axis (angle 0 at every
  traverse). Owner: "just have it wait. i don't want it to be something we aim for but it being possible would be
  nice. i really want to allow us to see some genuinely wild shit that some new person who's never played before
  cooked up": not a target, only possible where the server allows it. The goal is the newcomer's kind of design:
  naive, unexpected, and working.
- Unverified until read in ACF-3 or tried in game: a Driver crew member on a turret drive (the capsule) driving the
  hull; nested turret drives; several turrets under one controller.

## 8. Phase 0 baseline (2026-12-02)

`luajit dev/tools/vehicle_scorecard.lua 40`: 960 designs (six classes, four tiers, seeds 1 to 40) in 11.7 s. None
failed to fit, no body was unsealed, no wrap violation. After the two tool changes: `luajit dev/tests/run_tests.lua`
3214 passed, 0 failed; regression guard PASS (394 files). Contact sheets of today's vehicles:
`luajit dev/tools/render_tanks.lua <json> <class> 2 1-12`, then `python dev/tools/render_tanks.py <json> <png>`.

Tier 2, mean of 40 seeds, range in brackets (measured):

| Class | Fill | Armoured volume over tight wrap | Armour area over tight wrap | Plate mass, t | Slabs | Props | Fittings left off |
|---|---|---|---|---|---|---|---|
| tank | 0.20 (0.15-0.23) | 2.7 (2.3-4.4) | 2.6 (2.2-3.8) | 26.8 (22.4-31.0) | 80 | 8.8 | 1.4 (0-6) |
| ifv | 0.30 (0.27-0.34) | 1.9 (1.9-2.1) | 1.9 (1.8-2.0) | 22.7 (21.1-25.1) | 62 | 6.8 | 2.5 (0-11) |
| apc | 0.27 (0.23-0.30) | 2.6 (2.4-3.1) | 2.0 (1.9-2.2) | 21.0 (19.4-22.7) | 41 | 4.8 | 10.2 (2-25) |
| spg | 0.22 (0.19-0.25) | 2.9 (2.7-3.2) | 2.6 (2.4-3.1) | 25.3 (23.0-29.0) | 63 | 6.7 | 2.5 (2-5) |
| aa | 0.25 (0.20-0.28) | 2.7 (2.3-3.6) | 2.8 (2.4-3.8) | 21.8 (18.6-26.3) | 70 | 8.0 | 0.9 (0-4) |
| supply | 0.12 (0.11-0.13) | 7.4 (6.8-8.3) | 5.5 (5.2-5.9) | 28.4 (26.8-30.4) | 47 | 5.0 | 7.1 (2-8) |

- **Fill**: the layout's parts, each grown by its 2-unit clearance, over the interior volume.
- **Tight wrap**: a plane-cut convex wrap (one hull body, one turret body) of the same parts where they sit now.

How to read it:

- Today's tank armours 2.7 times the volume and 2.6 times the area that a tight wrap of its own parts needs. Plate
  mass follows area at a given thickness, so most of its 26.8 t of plate is spent on space nothing uses.
- The ratios overstate the saving. Today's parts list leaves out fuel, gearbox, motors, gyro and crates, and the
  supply carrier's cargo is not a part at all (which is why supply reads 7.4). A real hull must also reach its tracks
  and carry the turret ring. The true figure comes with phase 1's full parts list.
- They understate it in one way: the wrap keeps the parts where today's layout put them. Better placement shrinks
  it further.
- Tier changes almost nothing today: a tank's fill is 0.17 at tier 0 and 0.20 at tier 3. Tiers 2 and 3 are
  identical in shell, armour and space for every class except the tank.
- An APC loses 10 fittings on average at tiers 2 and 3, up to 26 on one design.
- Tier 0 is two bodies and 40 shell triangles for most classes.

Setting the tier slack: today's level (about 2 to 3) is the ceiling for tier 0, and tight (every plane touching,
ratio 1.0) is tier 3. The steps between are set in phase 1 once the full parts list exists, because the ratio
depends on that list.

---

## 9. Risks

| Risk | What happens then |
|---|---|
| Tight armour and simple armour pull against each other | The stop rule in 5.4 is one number per tier; the baseline and the first sheets show where to set it |
| Zero waste makes tier-3 vehicles of one brief alike | Expected (5.5). Variety comes from briefs and the free visual; L2 measures it |
| ACF part sizes are wrong or change with an ACF update | Read from the installed source through the driver; a test compares the catalogue with the live entities |
| Trials are noisy | Old-against-old first; Wilson lower bound; more rounds before any claim |
| Chamfers and paint groups do not read well in the real client | The spikes at the start of phase 2 answer it before the stage is built |
| A half-saved file under `lua/` throws in a running game | Loader first, one file per save, `check.py --internal` between saves |
| Other uncommitted work in the checkout | Version 2 touches only generator files; nothing is committed without the owner's word |

---

## 10. Open questions for the owner

- **Q1.** "D4 all" is read as every vehicle type, aircraft and boats included, after the ground classes. Walkers
  are left out unless asked for.
- **Q2.** "only base acf stuff" is read as: content from the base game and ACF only. If it means ACF's own files
  only, the stock Half-Life 2 props (jerry can, oil drum, crate) drop out of the kit.
- **Q3.** The three kinds of waste in 5.5 are a reading of "0 waste". Say if one is missing.

Raised by phase 1 (none blocks work; each has a default in use, listed in `dev/STATE.md`, "Questions for the owner"):

- **Q4.** Game tier 0-3 to designer level 0-2. Default 0, 0, 1, 2.
- **Q5.** Faction schools to designer school. Default by the prototype's "like" lists: slab, desert, heavy ->
  protected; dome, cast -> compact; unmanned -> unmanned; front, arrow -> frontengine.
- **Q6.** Armour material. Default RHA only, as today. The designer's level-2 front (605 mm line of sight) is 24
  inches of RHA. Silicon carbide would be 11 inches at 19 % of the mass, with 2.5 % of RHA's health;
  `TANK_DESIGNER.md` calls that the tiny-armoured-box exploit. The other choices: one best material per face, or
  the prototype's layered arrays.
- **Q7.** HEAT. With RHA at the kinetic thickness, the designer's chemical target (kinetic x 1.2) is not met.
- **Q8.** Reload doctrine. ACF counts gunner and commander as loaders (sum capped at 2x); an autoloader tops out
  near 1x. Link every turret crewman to the gun?
- **Q9.** Crew poses where they cost armour (standing loader, full-size gunner in a hull capsule). Default the best
  pose; trials to decide.
- **Q10.** Several engines on one gearbox (the ACF school at levels 0 and 1) is left out of phase 1.

---

## 11. Sources

- Code: `lua/tw/sv_foundry.lua`, `sv_style.lua`, `sv_layout.lua`, `sv_plates.lua`, `sv_slabs.lua`, `sv_look.lua`,
  `sv_kit.lua`, `sv_chassis.lua`, `sv_trials.lua`, `lua/tw/dev/sv_arena.lua`.
- Docs: `VEHICLE_GEN.md`, `TANK_DESIGNER.md`, `VEHICLE_MODEL.md`, `ARSENAL.md`, `FACTIONS.md`, `STYLE_HL2.md`,
  `TOTAL_WARFARE.md`, `dev/PLAN.md` section 3, `ledger/STATE_ARCHIVE_2026-12-01.md` rows 499-500 and 683-690.
- prop2mesh source: `lua/prop2mesh/cl_meshlab.lua`, `lua/entities/sent_prop2mesh/cl_init.lua`.
- Outside reading that shaped the approach: parts with rules and a seed that picks among them (No Man's Sky ship
  generation, gamedeveloper.com); a block grown by constrained extrusions and then bevelled
  (github.com/a1studmuffin/SpaceshipGenerator); bevels catch light (blog.radiator.debacle.us, 2017); searching for
  many good, different designs (MAP-Elites, arxiv.org/abs/1504.04909).
