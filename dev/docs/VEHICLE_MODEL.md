# Vehicle model: predict a believable vehicle, and rate any vehicle

Status: working prototype, 2026-11-27. Files in `dev/tools/vehicle_model/`.
Follows `VEHICLE_GEN.md`. That document shapes a vehicle from a hand-written style genome. This one replaces the hand-written part with statistics measured from real vehicles.

## What it does

1. `model.sample(category, tier, seed)` returns the measurements of a new vehicle: a blend of three or four real vehicles from one category, plus a small variation along the directions real vehicles vary in.
2. `TankGen.build(features, tier, layoutRow)` turns measurements into convex pieces: hull, turret, gun, wheels, tracks, one armour slab per outer face, and internal parts.
3. `TankGen.measure(vehicle)` takes convex pieces and returns the same measurements. `model.rate(features, category)` scores them. Together they rate any vehicle, generated or hand-built.

Frame: x forward (0 at hull rear), y left, z up, metres.

## Data

| Set | Count | Source |
|---|---|---|
| Real vehicles | 105 in 8 categories | Spring: 1944 low-poly models and unit tables (real armour thickness and slope, mass). CC BY-NC 3.0, credit required. Only derived numbers are stored here, no meshes. |
| ACF layouts | 58 lineages (70 dupes decoded, 4 identical copies and 8 older versions removed) | 36 pre-volumetric lineages from `00 ACF/ACF3`, 5 volumetric testbeds, 17 ACF public dupes |

Categories: armoured_car 12, carrier_halftrack 12, heavy_tank 7, light_tank 20, medium_tank 20, spg_casemate 22, spg_turreted 8, tankette 4.

Each real vehicle is about 80 numbers, all divided by hull length: hull outline at 10 stations (belly, roof, widest half-width, roof half-width), turret outline at 5 stations, turret position, gun root, tip and height, wheel count, radius and span, track height and inner width, plate thickness and slope per facing, mass.

Limits of the data:
- Second World War only. No open, licensed low-poly set of post-war vehicles was found on GitHub. Marketplace models and ripped game assets were not used. Modern shapes (composite turret cheeks, wedge arrays, unmanned turrets) are outside what the model can judge.
- Model scale is about 8.5 units per metre with about 8% spread between vehicles, so absolute size is less reliable than proportions.
- Half-tracks are measured as tracked hulls. The builder does not make the front steering axle.

## Model

Features are standardised, reduced to 10 principal components, and each category gets a Gaussian in that space, shrunk toward the all-vehicle one because categories are small. The score is the negative log-likelihood including the part of the vehicle the 10 components cannot explain.

Reported numbers:
- **Typicality**: share of real vehicles that score worse, where each real vehicle was scored while left out of the fit.
- **Kin**: real vehicles within distance 1.03 (the 90th percentile of real nearest-neighbour distance).
- **Novelty**: distance to the nearest real vehicle. Under 0.35 (25th percentile of real nearest-neighbour distance) counts as a copy. Sherman variants sit at 0.08 from each other.

The sampler makes 60 candidates, drops copies, sorts by kin then score, and picks from the top quarter.

**Tiers** come from the data. Within a category, vehicles are ordered by gun length, front plate, turret length, front slope and mass. Tier 0 blends from the earliest 45%, tier 1 the middle, tier 2 the latest 45%. The builder also keeps fewer outline stations at low tier (tolerance 3.4%, 1.4%, 0.5% of hull length), and adds mantlet at tier 1, cupola, muzzle brake and side skirts at tier 2.

## Checks (`node test.js`)

| Check | Result |
|---|---|
| Rebuild each real vehicle from its numbers, measure it again | median distance 0.38, real nearest-neighbour median 0.70 |
| Non-convex or degenerate pieces over 105 rebuilt + 288 generated vehicles | 0 |
| Generated vehicles, measured from their built pieces, median typicality per category and tier | 0.93 to 1.00 |
| Median kin | 11 (tankette) to 61 (light tank) of 105 |
| Median novelty | 0.42 to 0.68 |
| Real Panther | typicality 0.83, kin 29 |
| Deliberately broken Panther (huge turret, zig-zag roof, 2.6 hull-length gun) | typicality 0.00, kin 0 |
| Held-out vehicle assigned to its own category | 66%. Misses are neighbours: light/medium/tankette, heavy/medium, assault gun/heavy. |

The round trip loses information. Largest errors: turret base height, nose and tail ends, roof half-width. A hand-built vehicle that scores low on those alone should not be trusted as "unrealistic".

Tankettes fail to fit two to nine internal parts per twelve vehicles. The hull is too small for the seated crew box. Failures are returned in `vehicle.fails`, nothing is forced in.

## ACF layout findings

Positions along the hull, 0 rear, 1 nose. Median and 20th to 80th percentile.

| | Pre-volumetric (36) | Volumetric and public (22) |
|---|---|---|
| Crew count | 4 (1 to 7) | 4 (3 to 5) |
| Engines | 4 (2 to 13) | 1 (1 to 2) |
| Driver | 0.82 | 0.83 |
| Crew average | 0.60 | 0.60 |
| Engine | 0.26. Rear 20, middle 6, front 10 | 0.38. Rear 11, middle 8, front 3 |
| Ammunition | 0.36 along, 0.52 of height | 0.36 along, 0.47 of height |
| Fuel | 0.45 | 0.45 |
| Autoloader | 4 of 36 | 6 of 22 |
| Main gun | 140 mm (75 to 160) | 110 mm (32 to 142) |

The builder takes one volumetric-era row per vehicle and places driver, turret crew, engine, transmission, ammunition and fuel at those positions. Each part is fitted to the space found there (floor, roof, inner width between the tracks) and dropped if under 55% of its size fits.

Forward direction comes from the baseplate. Dupes without a baseplate use the main gun direction, which is wrong if the turret was saved turned.

## Armour

Each outer hull and turret face gets one convex slab. Plate thickness and slope come from the model. Slab thickness is set so the horizontal line-of-sight path equals thickness / cos(slope) of the predicted plate, since ACF protection is path length. Faces hidden inside another piece get no slab. Slabs overlap at edges.

Values are real millimetres of steel from 1939 to 1945. They need a scale per research tier before use against ACF guns.

## Not done

- No AdvDupe2 or prop2mesh export. Output is vertex lists.
- Material is not assigned. All armour is treated as steel.
- Cost and ACF legality are not checked on generated vehicles.
- Liveries and fittings from `FACTIONS.md` are not attached. The placement rule there still applies: fittings must be ray-mounted on these pieces.

## Tasks

- M1. Port `tankgen.js` sample/build to Lua, reading `model.json`.
- M2. Emit primitives or prop2mesh from the convex list, with the PB chassis standard from `ARSENAL.md`.
- M3. Map tier and doctrine to an armour scale and material per facing.
- M4. Add post-war vehicles. Any model with named hull, turret, gun, wheel and track pieces can go through `features.py`. Refit with `model.py`.
- M5. Feed the faction style genome as a bias on the blend weights, so doctrine picks which real vehicles a faction's designs descend from.
- M6. Run `measure` and `rate` on player dupes for the design ledger.

## Files

| File | Purpose |
|---|---|
| `tankgen.js` | Model, sampler, builder, measurer, convex check. No dependencies. |
| `model.json` | Fitted model and the 105 real vehicles as standardised features |
| `layouts.json` | 58 ACF layout rows |
| `real_features.json` | Raw features per real vehicle |
| `index.html` | Viewer (needs three.js 0.128) |
| `s3o.py`, `units.py`, `features.py`, `model.py` | Dataset extraction and fit |
| `acf_layout.py`, `acf_dedupe.py` | ACF layout extraction and version collapse |
| `test.js` | Checks above |
