# Plate-built vehicles (owner, 2026-12-10)

Ally rejected every rules-then-shape generator (vehgen, vehsolve, tank/, sv_vehgen*): "geometry that would absolutely
never be put to production ... stuff layered on top ... not actually built with internal space or crew hatches or
storage, it's just mimicking that". This folder builds the vehicle the way a factory does:

1. **Contents at full size** (`build.lua`): crew stations (turret crew sized so that what is below the hull roof stands
   in the basket; the ring diameter comes from them), breech and recoil, racks, engine, transmission, radiators, fuel.
2. **Flat welded plates** round them: a tub between the tracks, a box over them, one glacis set by what is ahead of the
   driver's eye; a turret of flat plates, open under the ring. Each plate has its real thickness; steel mass is summed.
3. **Openings cut where something needs one**: hatches over crew, periscopes at the driver's eye, sights, grilles over
   the radiators, filler caps over fuel, blow-off panels over the bustle rack, the mantlet in the front plate.
4. **Stowage only in free space**: on the track guards outside the turret's swing and clear of every opening.

`luajit dev/tools/plate/run.lua out.json` builds, checks (every fitting names a content or an outside job; contents
inside the steel; turning contents inside the turret or basket, hull contents out of its sweep; no overlaps; every
crew station has a way out) and writes the outside and a cutaway; draw with
`python dev/tools/vehsolve/draw.py out.json out.png board`. The checks were proven by planting three faults
(2026-12-10): all three reported.

5. **What keeps it running** (`kit.lua`, owner: "storage boxes and spare parts ... boxes cut into the tracks and solid
   still parts"): inside, torsion bars under a 0.12 m false floor, air cleaners, batteries, filtration, power unit,
   radios, fire control, extinguishers; outside, what each needs (intakes, hatches, antennas, crosswind mast), crew bins
   with lids, hinges and latches, an open bustle basket with jerrycans, bins recessed into the sponsons, recovery and
   track-repair gear, spare links, lights, lifting eyes, wheel arms, final drives, fenders, mud flaps. Items go into free
   room on real surfaces (turret sides and back, hull back, deck); what does not fit is listed. Runner checks added:
   nothing wider than the vehicle, nothing on the nose in the driver's sight line.

6. **A current-generation vehicle** (`modern.lua`, `req.modern`; owner: "everything a fully modern should need baked
   into the design"): active protection (four radar panels, two launchers, a computer inside), laser warning receivers,
   a panoramic thermal viewer, a remote gun station in place of the commander's ring gun, the loader's shielded gun,
   cameras, satellite position, datalink and jammer antennas (battle management system and jammer inside),
   identification panels, a muzzle reference sensor, reactive tiles on a thicker skirt (`req.skirt`), plough lugs and a
   spall liner. Each sponson is filled from the front in order of need (power and air first, electronics after); what
   is left becomes a bin, what does not fit is listed. The width stays fixed, so the thicker skirt narrows the hull: the
   modern tank racks 41 rounds instead of 45 and loses its sponson bins to the electronics, a real trade.

7. **Armour layered on the shell** (`armour.lua`; owner: "the smallest possible simple shape to cover the components and
   then layer a more complicated shape of armor on top"): the turret front is a structural shell; a module on each cheek
   makes up the frontal need in RHA against rods (`front`) and shaped charges (`heat`). Owner, 2026-12-10: the shell
   carries only the minimum (`side`); add-on armour, cheaper than one big RHA block (which stays an option), goes on top
   with little thought for size, and its weight grows until a new vehicle is needed. Candidates: solid blocks, or spaced
   plates swept back in plan and leaned back (rods by the Lanz-Odermatt obliquity rule, m about 0.225; shaped charges
   helped by the gap behind the plate: both unverified), each in every layup: a strike face of one of ACF-3's armour
   materials (density, points per m3, kinetic and chemical multipliers and health, from the ACF driver,
   `lua/tw/sv_acf_driver.lua`: live ACF when present, else the generated snapshot, which a test checks against ACF-3's
   own `armor_types.lua`; ERA is a tile, not a layer, and is left out) carrying 25-100% of the need over an RHA backing, or
   plain RHA; layups under half of RHA's health per thickness are dropped as too fragile (unverified). Score: ACF points
   plus `TonnePts` a tonne (the engine power that keeps the power to weight at 25.5 kW a point, 0.15 t of running gear,
   and the weight spiral at 0.35 of the vehicle; unverified). `run.lua out.json <seed>` picks among those within 12% of
   the best; `TW_ARMOUR_LIST=1` prints them all. The mantlet takes the cheapest layup, held back where it would block the
   driver's view; what it gives up, and the lower glacis (shell only), are printed as weak spots.
   `run.lua out.json <seed> <scale>` scales every threat; `run.lua out.json <seed> ladder` raises the heavy tank's threat
   in tenths and prints the add-on tonnes and points at each step, and NEW HULL NEEDED where a face no longer fits or
   the weight passes what the road wheels carry (`TW.RunningGear.WheelLoad`, dev/tools/plate/sv_running_gear.lua).
   Kit items are built of their real pieces (`Shape` in kit.lua: links with shoe, pads, guide horn, connectors; tools in
   brackets; cables doubled with eyes and clips; the protection launcher with arm, housing, turntable and head).
   Known: the turret's lowest edge (2 cm over the roof) sweeps over the closed driver's hatch (5 cm, hinge 8 cm) as it
   turns; pre-existing, needs a low sliding hatch or a ring guard.
   Every face uses one module (`M.Layer`, described in the face's own frame: across, up, out, and the threat's travel):
   cheeks against the front, turret sides against rockets from the flanks (`heatSide`; flat-faced so the side kit hangs
   on them, with 0.43 m left for that kit inside the width), an add-on over the glacis (kept under the driver's sight and
   the gun's line at full depression), and roof plates against attack from above (`topAttack`), laid last and cut
   round every hatch, sight and vent. The glacis add-on lies on the glacis (no lean: a lean stood its lower edge off the
   front). A plate is at least 2 cm. Where a need cannot be met the run says "needs a new hull" with the reason.
   Ladder 2026-12-10, heavy tank: add-ons 0.2 t at 10% threat, 2.3 t at 20%, 5.3 t at 30%, 9.1 t at 40% (38 t of
   armour and hull); at 50% only a 20 t uranium side fits, past the road wheels' 52.6 t, and from 60% the sides and
   glacis need a new hull. The full requirements (600 mm rods, 1000 mm shaped charges) need a new hull on every face.
   Next: build that new hull, with the armour's room reserved in its layout.

State 2026-12-10: one tank (120 mm, composite front): hull steel 22.4 t, turret 16.8 t, 6.2 m long, 2.63 m tall,
45 rounds, 1200 L, all checks pass; with the kit 2.75 m tall (the false floor; real Western tanks are about 2.45-2.5 m,
open), 42 contents and 182 fittings of 60 kinds. Not loaded by the game. Next: other kinds (carrier, truck), and the country
situation choosing the contents.
