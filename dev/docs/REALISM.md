# Realism audit

Owner's bar: if a real army would not build it in a war zone, it should not appear in game. The realism audit is a rare,
deep pass that builds generated output exactly as the game does and judges it against real military engineering, then
ranks the failures by how often and how badly they happen across seeds. It is offline and read-only (LuaJIT, no engine),
so it costs the game nothing; run it on demand or after a generator change.

```
luajit dev/tools/realism_audit.lua [seeds=20] [from=1001] [tiers=0,1,2,3] [json=<path>] [show=<seed>]
```

- `dev/tools/realism_audit.lua`: builds version 2 tanks the way `Foundry.DupeV2` does (`Foundry.Brief`,
  `Designer.Choose`, `Pack.Design`), audits each, prints a ranked Markdown table; `json=` writes every finding,
  `show=<seed>` prints one design's findings.
- `dev/tools/realism/bands.lua`: the real-world bands (each with its source) and the generator lever a failure points to.
- `dev/tools/realism/vehicle.lua`: the lenses. A finding is `{ id, lens, value, band, severity, detail }`; severity 0 is
  inside the band, otherwise the share it is off by (0.15 major, 0.5 critical). Rank = share of designs failing x mean
  severity of the failures.

## Lenses (vehicles)

| Lens | Checks |
| --- | --- |
| mobility | hp per tonne (in-game power: catalogue kW x ACF `TorqueMult` 2.5), ground pressure, track contact over track centres, ground clearance, fuel per tonne |
| size | width over the tracks, height to the turret roof |
| mass | turret share of the mass, centre of gravity (armour faces, parts, gun at its trunnion) against track width (rollover) and against the track centre (balance) |
| protection | side, roof and belly plate against baseline bands; line-of-sight sweeps of both shells: turret within 30 deg and hull within 15 deg of the front against the design's own KE requirement, the sides against 14.5 mm KPV at 500 m and RPG-7 PG-7V, the rear against KPV at 1000 m |
| survivability | rounds inside the turret ring beside the crew, bustle racks without a blast door, hull rounds stowed high |
| fighting | gun depression |

Not modelled yet: kit skirts and ERA (sweeps see only the hull and turret shells), occlusion between hull and turret,
running gear mass (the generator's total leaves none over the shells and parts), ACF penetration curves (threats are fixed
millimetres from the bands file).

## First results (100 tanks: tiers 0-3, seeds 1001-1025, 17.6 s)

| Rank | Check | Fails | Measured | Real |
| --- | --- | --- | --- | --- |
| 1 | balance: centre of gravity forward of the track centre | 100% | 0.12-0.17 of the span (about 20 in nose-heavy) | within 0.08 (rule, unverified) |
| 2 | rounds inside the turret ring beside the crew, no blast door | 100% | 0.8-1.5 t reaching 13-15 in into the ring | bustle behind blast doors (Leopard 2, M1) or a floor carousel (T-72) |
| 3 | turret frontal arc under its own rating | 100% | 66-75% of the turret seen within 30 deg is under the requirement | the frontal 60 deg arc meets the rating |
| 4 | hull frontal arc (flat sides show) | 100% | 67-68% under the rating within 15 deg | heavy front skirt plates cover it |
| 5 | turret share of mass | 100% | 0.48-0.56 | 0.28-0.39 |
| 6 | belly plate | 75% | 12 mm (tiers 0-1), 15 mm (tier 2) | 20-30 mm |
| 7 | gun depression | 74% | 3.5 deg (tiers 0-1), 3.75-6 (tier 2) | 6-10 deg |
| 9 | ground pressure | 48% | 1.06 (tier 2), 1.71 (tier 3): the tracks stay 18 in as mass grows | 0.83-0.97 kg/cm2 |
| 10 | fuel per tonne | 56% | 6.9-11.6 L/t at tiers 0-1 | 14-32 L/t (fuel is sized for 15 minutes on purpose) |

In band for every design: ground clearance (0.51 m), height (2.38-2.51 m), roof plates, side plates, steering ratio.
Tiers 0 and 1 come out identical, and within a tier each measure barely moves across 25 seeds: the generator makes nearly
the same tank per tier.

## The map lens (streets)

`tw_live_report streets` (in game, dev tools on; `lua/tw/dev/probe_streets.lua`) walks the vehicle nav graph: at the middle
of up to 900 links it traces left and right at 36 and 84 in above the floor (hull and turret) for the clear width, and at
up to 300 corner nodes (links turning 35 deg or more) it measures the same clear width across each of the two legs and
records the turn angle (`Turns = { { a, b, turn } }`). Solid means everything but people and vehicles passing through
(parented props, `acf_` entities). It writes `data/tw_live/streets.json` over several ticks. Then
`luajit dev/tools/realism_audit.lua 25 streets=<that file>` adds two checks per design: the share of streets narrower than
its width plus 12 in a side, and the share of corners its footprint physically cannot get round. A tracked vehicle can creep
and pivot, so it can follow any path its rectangle fits along: a corner is closed only when a rigid W x L rectangle cannot
pass, that is when for some tilt t, a / sin t + b / sin(turn - t) - W (cot t + cot(turn - t)) < L (each cot term only
when its angle is acute; at 90 deg this is the classic L <= 2 (a sqrt 2 - W)). The first rule, a pivot on the spot in the
clear circle at the node, closed 26% of rp_salla's corners to a 6.9 m hull; it asked for more than physics does, and a
circle traced at a node near a wall measured the footpath, not the road. More than 5% closed is a finding.
`dev/tests/realism_test.lua` checks the rule against hand arithmetic.

## Fixes made

- Armour arcs (`sv_form.lua` Form.Need, `sv_pack.lua` Pack.Needs): each horizontal requirement holds in line of sight
  across an arc, as real tanks rate theirs: the front across 30 deg each side on the turret and 15 on the hull, the hull's
  side and rear across 30 each side of the beam and of astern. A face turned within an arc owes the whole requirement,
  past it the cosine of how far past. 100 designs: turret and hull frontal arcs, side KPV and rear KPV all 0% (were
  100%, 100%, 50%, 50%); no guidance measure moved.
- Balance measure (`sv_pack.lua` BalanceShare): armour is weighed where its slabs are (`Pack.ArmourCentroid`), not at the
  middle of the volume it wraps; the packer's band is now 0.42-0.58 of the road wheel span (was 0.3-0.7). Seed 1001 tier 2
  reads 0.648 (was 0.446), and every design in the packer's report now carries the balance warning: the packer agrees with
  the audit. The designs themselves are unchanged until the layout moves mass back (next).

## Why tanks are nose-heavy (simulated, not built)

The generated tanks lack about a quarter of a real tank's mass: the powerpack's transmission, radiators and cooling (real
3.9-6.1 t; ACF engine plus gearbox about 0.5 t) and the running gear (real 15-21% of combat weight; the build has four
100 kg wheels). Adding real powerpack mass per in-game kW alone moves balance only 0.14 -> 0.11 (0/100 in band); adding
running gear at 18% as well gives 0.095 (7/100 in band) and turret share 0.51 -> 0.40. The rest is the hull's front shape
(440 mm nose and two 220 mm cheek faces, about 7 t ahead of the track). The extra ~10 t raises ground pressure, so track
width has to grow with it.

## Stress test of the new generator (dev/tools/tank)

`luajit dev/tools/realism/tank_stress.lua [streets=<streets.json>] [quick]` (about 90 s, offline). It builds the
generator's briefs plus harder variants (17 vehicles) and judges mass and height against real figures (from memory,
unverified), layout, armour over each arc, width, ground pressure, steering ratio, centre of gravity and rollover,
contents inside the armour and apart, turret swing, gun depression (front and sides), floating parts and map fit. It
loads `tank.lua` up to its briefs marker and never edits the generator.

Run of 2026-12-08 21:05 (tank.lua md5 87f6fd46): 13 kinds of gap. Turret 0.66-0.77 of hull height or more (real
0.55-0.65); hulls 0.15-0.25 m wider than asked (armour added outside the width); Abrams and Leopard 46-49 t (real
55-67), T-72 49 t (real 40-47), IFV and wheeled carrier far too light; T-72 and Merkava front armour relies on a
glancing discount ACF does not give long rods; turret sunk into the hull roof on IFV, carrier and Merkava (0.3-0.4 m);
truck tyres attached to nothing; engine counted as front armour over a face it covers a third of.

## Next

1. Layout moves mass back until tanks balance (`sv_pack.lua`; the vehicles thread owns looks and kit, this thread the packer
   and designer).
2. Run the street probe on a real map, then fix in rank order: blast-door part and floor carousel, turret plates sized
   for the 30 deg worst case, track width from mass, heavier belly, depression. Skirts, ERA and a visible blast-door panel
   are the vehicles thread's (sv_kit).
3. The same finding format for buildings, forts, base layouts and tactics.
