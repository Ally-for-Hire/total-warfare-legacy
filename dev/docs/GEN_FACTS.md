# Generator constants: where each number comes from

Rule (owner, 2026-12-11): no arbitrary decisions. The generator starts from facts (the threat, the map, the budget,
ACF's formulas) and derives the vehicle. Every constant on that path has a source below, or it is removed.

Sources: **ACF** (a value or formula read from ACF-3, through `lua/tw/sv_acf_driver.lua`), **map** (measured from the
level), **bank** (the requisition economy: 25-50 points a minute, cap 500), **threat** (the input the commander measured),
**geometry** (a clearance the shape needs: to be derived from the parts it clears), **estimate** (a physical figure from
outside ACF, kept only until an ACF source replaces it), **open** (no source yet: derive or remove).

State on 2026-12-11. Audited so far: the armour layer, the ACF driver, the running gear selector. Not yet audited:
`build.lua` (the hull's own dimensions), `kit.lua`, `modern.lua`, and the in-game generator (`sv_chassis.lua`,
`sv_designer.lua`).

## Armour layer (`dev/tools/plate/armour.lua`)

| Constant | Was | Now |
| --- | --- | --- |
| Effective thickness of a plate | Lanz-Odermatt, exponent 0.225 | **ACF**: line-of-sight thickness times the material's multiplier (`damage_sv.lua` getBulletDamage). Removed |
| Gap benefit against shaped charges, 1.2 per metre | invented | Removed. ACF has no spaced-armour bonus; standoff enters through the round's own penetration (`heat.lua` GetPenetration) and goes in the driver later |
| Sweeps, leans, gaps | angle steps 10 degrees, gaps 5-20 cm | Removed. Under ACF's rule a slope does not change a plate's volume. Slope returns when ricochet odds come from ACF's formula |
| Cover thickness 2 cm, minimum plate 2 cm | invented | Removed with the gaps; a plate is as thick as its need |
| Layup shares 25/50/75/100 % | invented steps | **Derived**: points and mass are linear in the face thickness between breakpoints, so the cheapest layup sits at one: no face, kinetic need alone, chemical need alone, or both |
| Fragility cut-off (half of RHA's health) | invented | Removed. Health is in ACF's materials (`HealthMul`) and returns as a scored term when the threat gives the number of hits to survive |
| Near-best 12 % and the seed pick | invented | Removed. The lowest score wins; a tie goes to the first material in ACF's order |
| kW per point 25.5 | typed | **ACF** `EngineKwPerPoint`, read through the driver |
| Running-gear share 0.15 and weight spiral 0.35 | invented | Removed. A tonne is priced as the engine power that keeps power to weight. Gear and fuel are not priced yet (**open**) |
| Steel density 7.85 | typed | **ACF** RHA density 7.84, through the driver |
| Materials and their multipliers, costs, densities | typed list | **ACF**, all of them, through the driver |
| Reactive armour as a layer | n/a | A tile, not a layer (ACF: `IsExplosive`) |
| `reachMax` 0.15, 0.43, 0.3 m; offsets 0.03, 0.02, 0.05, 0.12 m; driver's sight 7 m; depression margin 0.02 m | typed in `Fit` | **geometry / open**: derive from the neighbouring parts (turret ring, side kit, periscopes, the gun's depression) |

## ACF driver (`lua/tw/sv_acf_driver.lua`)

No tuning numbers. The contents list (Default, Flesh, Diesel, Petrol, LiIon, Component) names ACF entries that stand for
something carried inside, not plate: a fact about ACF, checked by `acf_driver_test`.

## Running gear (`lua/tw/sv_running_gear.lua`)

| Constant | Source |
| --- | --- |
| Link pitch 0.17 m | **estimate** (real tanks 0.15-0.19 m); the track tool's own link model is the ACF-side fact to read instead (**open**) |
| Track mass 520 kg per m2 of belt | **estimate** (Leopard 2); **open** |
| Wheel fill 0.3, steel density 7850 | **estimate**; steel density should be ACF's (**open**) |
| Wheel load 43 kN on a 0.7 m wheel with a 0.635 m track | **estimate** (Leopard 2); ACF's own limit on what a wheel's constraint holds is the fact to find (**open**) |
| Steering ratio 1.2-1.8 | **estimate** (Merritt); the drive's real turning model is in ACF's gearbox and the track tool (**open**) |
| Reference pressure 250 kPa, running gear 0.15 of mass | **estimate**; only scale the two scores against each other: **open** |
| Widths, wheel counts, radii lists | discrete steps of continuous choices: **open**, to become the bounds the track tool and the hull give |
| Upkeep access factors | **estimate**; **open** |
| 2 % tie band and seed | invented: remove |
| Doctrine weights | **faction** input, not a constant of physics |

## The economy

| Constant | Source |
| --- | --- |
| Requisition income 25-50 points a minute, cap 500 | **bank** (owner) |
| Vehicle cost | **ACF** contraption cost (`CostSystem`): points per m3 by material, the engine at 5 + kW / 25.5, guns by calibre |

## What is not derived yet

The hull's own dimensions in `build.lua` (wheel diameter 0.7 m, track 0.635 m, skirt 0.04 m, the crew's space, the roof
and belly thickness) and the kit and modern items. Each needs a source (ACF part dimensions from the toolkit, the crew
poses, the threat) or goes. The in-game generator (`sv_chassis.lua`: track width 18, idler height, road-wheel maximum,
insets; `sv_designer.lua`: per-school weights) is the largest remaining set.
