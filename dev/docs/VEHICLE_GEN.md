# Vehicle generator: a tank from a style genome

Files named here that are not in the tree were removed in 0.8.0: `git show 41610dc:<path>`.

Documents named here that are not in `dev/docs/` are in git: `git show 41610dc:dev/docs/<name>`.

## Scope: ACF support, not a flagship feature

The procedural vehicle generator exists only to give factions ACF-3 vehicles. What it writes is an ACF dupe (ACF armour,
engine, gearbox, guns and ammunition, driven by ACF's All-In-One controller), so it has no use without ACF-3, and it is
not one of Total Warfare's headline features: those are the war itself, its infantry, the territory and the one-click
start. It is judged by one bar, whether the vehicles it fields are legal ACF vehicles that drive and fight; how
different or detailed they look is secondary. The README and every generator file point here.

Files: sh_bare, sv_builder (and _need, _pack, _shell), sv_chassis, sv_concept (and _form, _parts, _vehicle),
sv_designer, sv_detail (and _air, _kinds), sv_dress (and _form, _skin, _wear), sv_form, sv_foundry, sv_kit, sv_layout,
sv_look, sv_mount, sv_pack, sv_plates, sv_slabs, sv_style, sv_tankgen, sv_toolkit, sv_vehgen (and _geom, _pack).

Version 2 is a developer tool now (`lua/tw/dev/sv_foundry_v2.lua`, `tw_dev 1`). This file describes what runs today.

Owner (2026-11-24): "make it so it can generate a tank from any number of styles and doctrines with interesting results.
i want to be able to produce basically all modern tanks with the right distributions! if not the exact looks, then the
ideas and general shapes", "imagine it like a real life designer. at the start its basically just blocks of armor over
components, but by the end it has a ton of details and a much more complicated shape", "generating the general points of
the shape may help? think leopard 2a4 to leopard 2a6". Verdict on the prototype: "i don't see enough differences but
good nuff put everything in with ideas and directions."

This is the shape-and-dress layer of BF16. ARSENAL.md covers designs, evolution and the chassis standard (what makes a
generated vehicle legal); FACTIONS.md covers factions, unit types, research and liveries. A working prototype of
everything below is `dev/prototypes/tank_style_generator.html` (three.js, open in a browser; shape, running gear,
skirts, fittings with checks, liveries). It draws only: no ACF parts, no armour values. Nothing here has run in the game.

## The method (what worked)

1. **A style is a genome**: about twenty numbers and a few choices. Never a model.
2. **Shape = control points.** The genome becomes cross-sections; hull and turret are lofted through them. Hull section:
   `[z, bottom y, roof y, half-width at the track guard, half-width at the roof]`; turret section: `[z, half-width low,
   half-width high, y low, y high]`. Three to six sections each are enough for a recognisable design school.
3. **Research tier = how developed the same design is**: tier 0 is boxes of armour over the
   components (two sections, no slopes, no bustle); tier 1 a short glacis and the turret taking shape; tier 2 the design
   as intended; tier 3 its upgrade package (wedge add-on and longer gun, or reactive bricks, heavier or caged skirts) and
   crew additions. A tier scales the genome's slopes and tapers; it never swaps to another design.
4. **Mixing.** A new design = two schools blended at a random ratio (numbers interpolated with about 6% jitter, choices
   taken from either parent), with a seed. Every result sits between real design schools, so proportions stay plausible.
   A doctrine should bias the blend and the jitter (see Directions).
5. **Nothing is positioned by a typed coordinate**. Fittings name a
   surface pick computed from the control points (for example "roof, 45% of the roof half-width, 10 behind the ring").
   A ray finds the surface; the part is built in its own frame (origin on the surface, +Y out of it) and aligned to the
   surface normal; then it must pass: surface found and the intended one, whole base supported (5 footprint rays),
   no overlap with any other fitting, clear of the gun, and for hull parts low enough that the turret and barrel swing
   over (limit: turret underside inside the turret's swept radius, barrel underside outside it). A part may list several
   picks and takes the first that passes; sizes may come from the constraint (a bin is as tall as the gun allows, or
   absent). Failures are listed by name and reason, never hidden.
6. **The checks are what made it work.** Hand-placed parts floated and clipped three times in a row; every version with
   the validator found the author's wrong guesses on the first run and named them. Build the validator first.

## The genome (prototype fields)

| Group | Fields |
| --- | --- |
| Hull | `z0`, `z1` (ends), `Hy` (roof height), `glacis` (length), `noseDrop`, `noseLift`, `sideIn` (roof narrower than the track guard), `rearDrop` |
| Turret | `tt` (slab or dome), `zc` (ring position), `tF`, `tR` (front and bustle length), `tW`, `tH`, `taper` (front narrowing in plan), `rake` (roof drop to the front), `tSide` (side slope), `lift` (bustle underside raised) |
| Gun | `gun` (length); mantlet width follows the turret front |
| Running gear | `wheels` (road wheels a side), `sprocketFront`; road wheels on the ground, idler and sprocket raised at the ends (owner 2026-11-24), wheel size fitted to the spacing |
| Skirts | `skirt` (tier 2) and `skirtUp` (tier 3): plain plate, panels, heavy front modules, rubber flaps with an uneven edge, scalloped (shorter to the rear), reactive bricks; `slat` adds a rear cage. Tier 1 is always one thin plate front to back over the wheels (owner: "at minimum ... like russian designs"); tier 0 none |
| Late add-on | `addon`: wedge (arrow blocks on the turret front, gun 17% longer), era (bricks on glacis and turret front), none |
| Crew and kit | `unmanned` (sensor head on the turret, hatches in the hull), `kit` west or east (basket, panel, jerrycans, independent sight; or fuel drums, log, turret bin, searchlight) |

Design schools in the prototype, each one genome: Western slab (Leopard 2), Desert heavy (M1), Arrow turret (Leclerc, K2,
Type 10), Heavy slab (Challenger 2), Eastern dome (T-72, T-90), Unmanned turret (T-14), Front engine (Merkava). They are
schools, not copies: names and looks of real vehicles are references for proportions only.

## Why the results still look too alike (owner's verdict) and what to do

The prototype varies proportions of one body plan. Real families differ in topology. In order of visual payoff:

1. **Hull width and height are fixed** (120 wide, track guard at one height). Free them, with track width and ground
   clearance; light, medium and heavy should not share a footprint.
2. **One solid per hull and turret.** Add separate volumes: turret cheek blocks either side of the mantlet, a turret
   ring collar, sponson boxes, a raised engine deck or a stepped rear, a driver's bulge, a bustle that is a different box
   from the turret (rack, autoloader box, or none). Each is its own small loft placed by the same checks.
3. **Turret families beyond slab and dome:** cast rounded (more sections around, not only along), cleft or oscillating,
   low-profile with an external gun, casemate (no turret: the gun in the hull, limited arc), twin or offset turrets.
4. **Running gear character:** large wheels with no return rollers against small wheels with rollers; wheel count from
   length; front or rear sprocket; wheeled chassis (4, 6, 8) as their own class.
5. **Other classes from the same method:** APC and IFV (tall box hull, small turret or remote gun, rear ramp), SPG (big
   open or boxed gun house at the rear), AA (radar and multi-barrel mount), trucks and technicals (cab and bed).
   Squad-style rosters need these more than they need more tanks.
6. **Surface character:** bolt-on plate seams, weld lines, tie-downs, visible module boundaries, different mantlets
   (block, wedge, internal), muzzle devices, thermal sleeves; per-school fittings distribution, not two kits.
7. **Skirts and track protection** got the most variety so far; add ball-and-chain or bar screens under a bustle, mud
   flaps, front fender shapes, skirts that step up toward the rear, and per-panel damage or absence at higher tiers.
8. **Decide variety by measurement.** Render a contact sheet of N random genomes and compare silhouettes (side, top,
   front masks): a pair too similar means the genome lacks a dimension. Make it a tool, so "enough difference" is a
   number the loop can chase.

## Directions

- **Components first, armour around them.** The real generator starts from the parts (gun and recoil path, crew, ammo,
  engines, CVT and double differential, fuel) placed by the flank-survival layout rules, then fits the control points
  around them with clearance, then the plates. The shape genome becomes limits and preferences on that fit, so a
  design cannot draw a turret its breech does not fit in. Tier 0 "blocks over components" is then literally true.
- **Doctrine drives the genome.** Protection-first: wider, lower turret, longer glacis, heavy skirts early.
  Mobility-first: shorter hull, fewer wheels, light skirts. Firepower-first: longer gun, larger turret and bustle.
  Unit type picks the classes; faction picks the school (or two to blend) and the livery; research tier picks maturity.
- **Evolution works on the genome** (ARSENAL.md stage 2): the armour genes there and the shape genes here are one vector.
  Shape changes must stay inside what the components allow.
- **From drawing to dupe.** Control-point lofts become armour plates with the mitred-plate builder (hull sections ->
  plates, checked for gaps and overlaps; exists outside this repo), visuals become prop2mesh, running gear becomes four
  physical wheels plus one tanktracks entity (ARSENAL.md chassis standard). Generate offline, validate with ACF's paste
  tests, ship as data.
- **Believability checks to add to the validator:** fittings against the running gear and against each other under
  turret rotation; gun depression and elevation clearance over the hull front and rear deck; hatches that can open;
  centre of mass inside the track contact patch; ground pressure and power-to-weight in a sane band for the class.
- **Players read it**: the school and the tier must be recognisable from the silhouette at distance; test
  that with the silhouette tool, not by opinion.

## Faction forms, the mantlet, gun-first (STATE 760)

- **Forms** (Style.FORMS): a faction's body language laid over the class past what real schools build, so sides read by
  outline: alien (Combine), bunker (Civil Protection), scrap (Resistance). Measured with Style.Distance, not by opinion.
- **The gun mantlet** is its own block on every single-gun build from tier 1, set apart from the turret by a seam and
  flanked by cheek blocks. The cheeks carry the front armour; the mantlet and the opening behind it are thin (40 mm)
  unless the genome says mantletArmor = "heavy". A cast dome keeps its cast front round the gun.
- **Gun-first from tier 2** (Style.GunFirst; AbramsX, T-14, KF51): an unmanned autoloaded turret sized round the gun,
  the crew in an armoured capsule in the hull front (the hull's front plates 140 mm), a lower profile. Tier 1 stays
  manned. Research notes: Knowledge-Wiki armored-vehicle-design, tank-form-language.md "Gun-first design".

- **Supply carrier** (class `supply`, type Logistics, STATE 761): the carrier's hull with a raised armoured cargo box on
  the rear deck instead of troops; never bought to fight.

## Tasks (after ARSENAL A11; each is one loop step)

| # | Task | Check |
| --- | --- | --- |
| G1 | **Done in part** (STATE 469): `lua/tw/sv_style.lua` has the genome, the seven schools, Mix and Shape; the loft's triangles are not ported yet (G8). Port the genome, `shapeFor` and the loft to a pure Lua/Python module with the seven schools as data | fixture: each school's sections match the prototype's numbers |
| G2 | **Done** (STATE 470, `lua/tw/sv_mount.lua`, boxes not meshes): port the mount validator (surface, support, overlap, gun and sweep) | test: a part aimed past an edge, onto a slope edge, into another part and under the barrel is rejected with the right reason |
| G3 | **Done** (STATE 471, since removed; baseline 60 mixes mean 0.064): silhouette-distance tool over random genomes | test: identical genomes score 0; the seven schools are pairwise above a threshold |
| G4 | **Done** (STATE 472; mixes 0.064 -> 0.133 apart): free hull width, height and track geometry; add separate volumes (cheeks, collar, deck, bustle box) | G3 mean pairwise distance rises; validator still passes all schools at all tiers |
| G5 | **Done at every tier** (STATE 473, 476, `lua/tw/sv_layout.lua`; 1000 of 1000 mixes fit): components-first fit: control points solved around placed parts | test: no component outside the armour or intersecting another for 1000 random genomes |
| G6 | **Done for doctrine and faction schools** (STATE 474; unit type waits on G7's classes): doctrine and unit type bias the genome and blend | general_sim: two doctrines produce separable genome distributions |
| G7 | **Done for tracked classes** (STATE 475: IFV, APC, SPG, AA; trucks and wheeled chassis still open): more turret families and other classes (APC, IFV, SPG, AA, truck) | each new class passes G2 and scores apart from the tanks in G3 |
| G8 | **Plates, slabs, chassis and look done and pasted in game** (STATE 477, 478, 480, 481, 482, 483, 484, 485, 486, 487, 488, 489, 490, 491, 492, 493, 494, 495, 496, 497, 498, 499, 500, 501, 502, 503, 504, 505, 506, 507, 508, 509, 510, 511, 512, 513, 514, 515, 516, 517, 518, 519, 520, 521, 522, 523, 524, 525, 526, 527, 528, 529, 530, 531, 532, 533, 534, 535, 536, 537, 538, 539, 540, 541, 542, 543, 544, 545, 546, 547, 548, 549, 550, 551, 552, 553, 554, 555, 556, 557, 558, 559, 560, 561, 562, 563, 564, 565, 566, 567, 568, 569, 570, 571, 572, 573, 574, 575, 576, 577, 578, 579, 580, 581, 582, 583, 584, 585, 586, 587, 588, 589, 590, 591, 592, 593, 594, 595, 596, 597, 598, 599, 600, 601, 602, 603, 604, 605, 606, 607, 608, 609, 610, 611, 612, 613, 614, 615, 616, 617, 618, 619, 620, 621, 622, 623, 624, 625, 626, 627, 628, 629, 630, 631, 632, 633, 634, 635, 636, 637, 638, 639, 640, 641, 642, 643, 644, 645, 646, 647, 648, 649, 650, 651, 652, 653, 654, 655, 656, 657, 658, 659, 660, 661, 662, 663, 664, 665, 666, 667, 668, 669, 670, 671, 672, 673, 674, 675, 676, 677, 678, 679, 680, 681, 682, 683, 684, 685, 686, 687, 688, 689, 690): `lua/tw/sv_plates.lua` turns the loft into sealed bodies of flat plates; `lua/tw/sv_slabs.lua` thickens each plate inward with mitred corners and packs them 10 to a custom-convex `starfall_prop` (ACF armours those by volume; median 5 props a vehicle instead of 88 primitive plates). `lua/tw/sv_chassis.lua` adds the baseplate, four Axis wheels and the fitted track (copied from to_let_bol) and builds the dupe table. Checked in game: pastes whole, every convex RHA, ACF paste tests pass but the prop2mesh one, sits on its wheels. `lua/tw/sv_look.lua` draws the hull and turret as one prop2mesh each, one controller per paint (STATE 484), with `lua/tw/sv_kit.lua`'s gun, skirts and mounted fittings from the prototype (STATE 485); turrets kept square to slightly long and the baseplate as the hull floor (STATE 486); an ACF turret ring carries the turret and a trunnion the gun (STATE 487). Faction liveries paint the plates by palette and tier, with per-plate camo (STATE 488). Hull numbers and insignia are drawn by the client at anchors found on the plates (STATE 489). Each turret drive has its own ACF motor, and a dual gyro steadies both from tier 2 (STATE 490). ACF crew sit at the fitted seats, and ACF's 16 paste autotests pass in game with none suppressed (STATE 491). A V12 drives all four wheels through one dual-clutch CVT, fuelled from two tanks (STATE 492; one CVT, not ARSENAL's CVT plus double differential: the AIO steers by side brakes). Left: the plane composition (STATE 499, 500: every body built from simple blocks split in length, cut in side view by 1-3 front and 0-2 back points, then in plan, then details; turret, then hull, then angled sub-bodies), reload times and the SPG's ammunition room (STATE 498), kill rings. Loft -> plates -> dupe through the chassis standard | ARSENAL A11's checks |
