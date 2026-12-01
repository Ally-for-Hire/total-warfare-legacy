# Tank designer

Status: working prototype, 2026-11-27. Code in `dev/tools/vehicle_model/` (`designer.js`, `modgen.js`, `modern.js`, `toolkit.json`).
Replaces the "sample a shape from real tanks" idea in `VEHICLE_MODEL.md` with a designer that uses the ACF parts as its toolkit and decides like a design team, then checks the result against real tanks and ACF builds.

## Idea

The toolkit is fixed: the ACF engines, gearboxes, guns, crew, autoloader and armour materials. Real designers and good ACF builders make a short chain of choices with those parts. The designer makes the same choices in the same order, writes each one down with its reason and the options it beat, then builds the tank around the parts.

Every choice has a centre (the reasoned value) and a spread. Seed picks one draw; the variation control scales the spread (0 = always the centre).

## Inputs

| Input | Default |
|---|---|
| School | one of six, below |
| Tier | 0, 1, 2: gates materials and calibre range |
| Front must stop | tier default, × school |
| Budget | tier default × school × (1 + 0.25 × packing) |
| Variation | 1 |
| Packing | 0 = as tight as ACF allows, 1 = real-world space for cooling, access, stowage. Default 0.5 |

Tier defaults are starting values to tune in game:

| Tier | Materials | Calibre | Front | Sides | Roof | Budget |
|---|---|---|---|---|---|---|
| 0 | RHA | 90–105 | 220 | 35 | 20 | 200 |
| 1 | + HHRHA, NERA, Textolite, Aramid, Light ERA | 105–125 | 400 | 55 | 25 | 330 |
| 2 | + Silicon carbide, DU, Heavy ERA | 115–140 | 550 | 80 | 35 | 450 |

## Schools

| School | Like | Loading | Ammunition | Engine | Turret | hp/t target |
|---|---|---|---|---|---|---|
| Protected crew | Leopard 2, Abrams, Challenger | loader, 4 crew | bustle | rear, lengthwise | manned | 22 |
| Low and compact | T-72, T-90, Type 99 | autoloader, 3 crew | ready crate + low hull | rear, across | manned | 20 |
| Engine as armour | Merkava | loader, 4 crew | hull rear | front | manned | 18 |
| Fast, bustle autoloader | Leclerc, K2, Type 10 | autoloader | bustle | rear, across | manned | 28 |
| Crew capsule, unmanned turret | T-14 | autoloader | bustle | rear, across | unmanned | 24 |
| ACF competitive | strong ACF builds | autoloader | bustle | rear, across, several engines allowed | unmanned | 35 |

Each school also sets: front and side multipliers, plate angles per tier, turret shell per tier, add-on armour per tier, the order it cuts things when over budget, and how it weighs mass, cost and thickness when choosing armour.

## Decision chain

1. **Requirement.** Kinetic, HEAT (kinetic × 1.2), side and roof values; budget.
2. **Gun.** Calibre to defeat a same-tier front with margin, inside the tier range. Mass, length and breech size from the ACF Cannon class (mass scales with calibre³). Penetration uses 4.6 mm per mm of calibre: an estimate to check.
3. **Loading.** Autoloader (3 crew, cost = calibre × 0.16) or loader (4 crew). ACF rule applied: the autoloader sits on the breech axis (within 10°) with its crate right behind it (within 6 units). So a T-72 style carousel becomes a ready crate behind the breech plus a low hull crate.
4. **Ammunition.** Count from the school, placed bustle, split or rear. Never in the hull front beside the driver.
5. **Crew.** 80 kg each, a full box of space each (ACF efficiency depends on free space). Reclined driver in low schools.
6. **Turret.** Ring from calibre and crew; shell from school and tier. Bustle length = what sits on the breech axis: breech, autoloader, rounds lying fore and aft in a crate grid, minus the turret length.
7. **Powerpack.** Loops with mass (5 passes). Cheapest ACF engine reaching the hp/t target, with penalties for volume, height and overshoot. Engines too tall for the hull are skipped. Across the hull if it fits between the tracks. In-game power = listed × torque multiplier (2.5). CVT into double differential, scaled until rated for the torque.
8. **Fuel.** About 15 minutes at 40% throttle (estimate of ACF burn rate).
9. **Hull.** Wrapped around the parts nose to rear: front plate run, driver or crew capsule, fighting compartment, engine bay. Inner width from the widest thing between the tracks. Track width for about 0.9 kg/cm². Widened or lengthened to keep track length / track spacing between 1.25 and 1.8. Held to 3.9 m for rail.
10. **Armour.** Per square metre of frontal projection, the horizontal path is what counts (ACF protection = path × material multiplier). For each core material allowed (RHA, HHRHA, DU, SiC): steel face, core for kinetic, NERA for any HEAT shortfall, Aramid liner in crew spaces. Picked by the school's mass/cost/thickness weights. Sides: the front of each side gets half the frontal value, because a shot 30° off the nose meets the side at 60° from its normal. That is where heavy front skirt panels come from.
11. **Budget.** If over, cut in the school's order, at most twice each, mobility no lower than 82% of target. Still over: reported, not gutted.
12. **Real-world fit.** With packing above 0, plate angles, nose, cheek angle, turret proportions and return rollers are pulled toward the real tanks of the same family, and space is added for cooling and access.
13. **Repairs.** Parts are placed into the convex shell and checked. If a crate, engine or breech does not fit, or the weight sits off the middle of the tracks, the shell changes (longer bustle, raised deck, longer turret, ring moved) and parts are placed again, up to 7 times. Logged.

## Turret and add-on armour styles

Each school has a style table (`STY` in `designer.js`): a centre and spread for turret plan and section (cheek angle, rear width, rear chamfer, side slope, front top set-back, roof drop), and option lists per tier for cheek treatment (flush, block, module, wedge, arrowhead, ERA), side modules, side ERA, skirt ERA, mantlet, bustle (box, taper, stepped, basket, rack), hull add-on (none, ERA, layered modules), smoke launchers, sights and RWS. The first option is the centre; variation spreads the draw.

Add-on armour is built from the face it covers: the face polygon is clipped (for example to either side of the mantlet), shrunk by an inset, and extruded along its normal. ERA is that polygon cut into a grid. Wedges are the cheek face pushed forward, deeper toward the gun. Fittings sit inside the roof outline at the roof height under them. Nothing is placed by coordinates alone, so nothing floats or sinks.

Rule from this round: **add-on parts are generated from the surface they attach to (clip, inset, extrude along the normal), never placed by coordinates.**

Convex pieces are now built face by face (prisms, cylinders, extrusions) instead of from point clouds, which took a design from about 500 ms to about 3 ms.

## Turret shapes (lofted)

Turrets (other than tier 0 cast domes) are lofted through cross-sections from the rear of the core to the front: half-width at the base, half-width at the roof, roof height, with a chamfer on the top edges. Each pair of neighbouring sections makes one convex piece, so the turret as a whole can taper, step and point.

Six plan shapes (`TPL`): slab (Leopard 2, Challenger), wide-low (Abrams), angular (T-90, K2, Type 99), arrow (Merkava), boxy (Leclerc), faceted (T-14). Each also scales turret width, height and length. Each school picks two shapes by its weights (`TMIX`), mixes them, then nudges every section. Bustles are lofted the same way from four shapes (`BTPL`: box, taper, stepped, wedge-bottom). The gun sits at the last section at least 1 m wide, so pointed noses run ahead of the mantlet.

Cheek blocks and modules are one solid per side built over all the cheek faces, not a plate per small face. Only vertical-ish faces in the front 45% of the turret count as cheeks. Smoke launchers go on one side face per side.

Hull variety: optional break in the upper front plate (a two-angle glacis), rear plate shape, stowage boxes on the fenders kept clear of the turret.

The repair loop also raises the turret when the gun cannot depress 5.5° over the front plate.

## Checks

Cost against budget; power to weight; ground pressure; track length to spacing; width for rail; gun depression over the front; every part fits; fuel not above ammunition; ammunition behind the front crew; autoloader on the breech axis; loader standing room 1.45 m; centre of mass within 30–70% of the road wheel span; entity count (limit 150) and crew (limit 8); turret ring on a flat roof over the fighting compartment; bustle clears the deck.

## Ratings

- **Real tanks.** 37 post-war MBTs entered by hand as modules (hull, running gear, front plates, deck, driver station, ring, turret shell, bustle, gun, skirts). Per-module typicality plus how the modules fit together (fitted lines and family pairs), each against real tanks scored while left out. Barrel length is left out because the ACF barrel is shorter than real ones. Second number: the same with the hull scaled to 7.5 m.
- **ACF builds.** Length, width, height and where crew, engine, ammunition and gun sit along the hull, against 58 ACF builds (yours and public dupes).

## Findings so far

72 designs per packing level (6 schools × 3 tiers × 4 seeds):

| Packing | Median hull length | Real-tank typicality | ACF-build typicality | Failed checks |
|---|---|---|---|---|
| 0 (ACF-tight) | 5.9 m | 0.00 | 0.76 | 5 |
| 0.5 | 6.8 m | 0.05 | 0.59 | 1 |
| 1 (real-world) | 7.7 m | 0.16 | 0.20 | 3 |

ACF parts pack about 25% shorter than real tanks need, so a design cannot be typical of both at once. The packing control chooses where it sits. At packing 1 the largest remaining differences from real tanks are narrower tracks (lighter tanks), shorter turrets and bustles, and smaller rings for the hull width.

Armour is most of the cost (about 60–75%). Silicon carbide wins at tier 2 for every school that weighs mass, which makes tier 2 tanks lighter than tier 1. That matches the ACF material table (2.2× RHA at 41% of the density); it is also the exploit discussed for tiny ultra-armoured boxes.

## Not done

- No AdvDupe2 export. Output is a parameter set, a convex shell and a placed-parts list.
- Penetration, threat and budget defaults, fuel burn, round length and mass are estimates to tune in game.
- Armour layers are computed but not drawn as separate slabs per material.
- Turret crew, breech and autoloader do not yet check elevation sweep.
- Hull front plates vary less than turrets; nose and hull add-on shapes are the next place to add variety.

## Tasks

- D1. Tune PEN_PER_CAL and the tier tables against in-game numbers.
- D2. Export to AdvDupe2 using the PB chassis standard in `ARSENAL.md` (baseplate, wheels, tanktracks, prop2mesh shell, primitive armour per layer).
- D3. Draw armour layers per material and check frontal weak spots (mantlet, ring gap, lower plate).
- D4. Elevation sweep check for breech, autoloader and turret crew.
- D5. Link schools to faction doctrines in `FACTIONS.md`; research tiers to the tier table.
- D6. Port `designer.js` and `modgen.js` to Lua for PB.
- D7. Feed real dupes through the ACF-build rating for the design ledger.
