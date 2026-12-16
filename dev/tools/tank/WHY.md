# Why a tank is the shape it is

Owner, 2026-12-08: research every decision in making a tank, find exactly why each exists and how it changed, then
code the fewest rules that go from nothing to a tank, and that make trucks (or anything else) by accident when the
requirements change. One generator, one input/output layer: `tank.lua`.

Source: written from general engineering and history knowledge in one sitting, under a usage limit. **Unverified**
against primary sources; each line is a claim to check, not a citation.

## The seven quantities everything is made from

Every decision below is one of these trading against another. The generator has only these.

1. **Contents**: people, weapon travel, ammunition, engine, fuel, cargo, at their real sizes.
2. **Threat**: how much steel-equivalent a shot from each direction needs, from what arc.
3. **Mass**: everything weighs; power, running gear and armour all grow with it, and it feeds back.
4. **Ground**: the soil (or road) carries a limited pressure; that picks wheels or tracks and their size.
5. **Width and height limits**: rail gauge and roads cap width; being seen caps height.
6. **Money and people**: what the country can build and how many soldiers it can spare.
7. **Fabrication**: each extra plate, cast or bolted block costs work; this decides how many facets a shell has.

## Decision by decision

| Decision | Why it exists (the constraint) | How it changed |
| --- | --- | --- |
| Closed armoured box | Machine guns made crossing open ground fatal (1914-16). A box only where a threat exists. | No threat, no box: a truck cab is a weather box, its bed is open. |
| Tracks | A 28 t Mark I on wheels sank; tracks spread weight over metres of ground. Ground pressure decides. | Wheels came back for light vehicles on roads (BTR, Stryker) when pressure fits. |
| Long track (rhomboid) | Crossing a 3 m trench needs length > trench. | Trench warfare ended; length now comes from contents and pressure. |
| Rotating turret | Renault FT (1917): one gun covering 360 degrees without turning the vehicle. Needed when the arc is wide. | Narrow arc and cheapness: casemate (StuG, S-tank). No armour on it: a ring mount. |
| Engine at the back, driver front, turret middle | FT layout: driver must see ahead; turret at the centre of balance; engine and drive together. | Merkava: engine in front as extra protection for crews (people first). IFVs: engine front so troops leave by a rear door. |
| Drive sprocket at the engine end | Shortest transmission. | Front drive (WWII German) moved back when transmissions joined the engine in one pack (Leopard 1, M1). |
| Sloped plate | A shot sees plate thickness / cos(angle): slope buys protection per tonne. Very oblique hits also skid off. T-34 made it famous. | Long rods (1970s+) do not skid as much; slopes on modern tanks are shallower and armour arrays are thick blocks. |
| Thicker in front | Most shots come from the front arc; armour is weight, so it goes where threats are. | Arc widened in towns (all-round ERA, slat cages). |
| Low height | A smaller target and easier to hide. Height comes from seated crew and the gun's depression over the hull. | Reclined drivers (Chieftain, T-64) and crew in the hull (T-14) cut height. |
| Gun height | The breech must swing down when the gun depresses over the front hull: trunnion height = distance to nose x tan(depression) + clearance. | Soviet tanks accepted little depression for a lower turret; western tanks 9-10 degrees and taller. |
| Turret ring size | The crew and breech swept through their arc must fit inside it. | Grew with gun size (75 mm to 120 mm); autoloaders let it shrink again (T-64, T-72). |
| Loader or autoloader | A human loader needs standing room and a big turret; a machine needs money and fails. | Countries short of men and long on factories chose autoloaders (USSR); others kept loaders (US, UK, Germany). |
| Ammunition place | Ammunition is what kills crews when hit. Separate it (bustle with blow-off panels) when crews are precious. | M1 bustle with blow-off panels; Soviet carousel under crew is compact but dangerous. |
| Cast vs welded vs composite | Casting makes curved, many-faceted shells cheaply in mass production; welding makes flat plates; composite comes in flat blocks. | Cast turrets (T-55, T-72, M60) gave way to welded boxes holding composite (M1, Leopard 2). |
| Add-on armour (ERA, blocks) | When the base shell cannot be thick enough, or the threat changed after the design, bolt on more. | Soviet Kontakt-1/5 on old tanks; ZTZ-99A and T-90 wrap small base turrets in blocks and tiles. |
| Skirts | Shaped charges and dust: a thin plate in front of the running gear and side. | Grew into heavy side armour blocks for towns. |
| Fuel over the tracks | The space over the tracks is outside the crew box but inside the outline; fuel there is also extra armour. | Some put fuel in front (Merkava) as protection. |
| Engine size | Power = weight x speed x rolling resistance; engine pack volume scales with power. | Gas turbines: smaller and more powerful, thirstier (M1). |
| Fuel amount | Power x range x consumption. | Longer range made sponson tanks and external drums. |
| Wheels or track sizes | Wheel diameter from speed and obstacles; track width from ground pressure, capped by the width limit. | Wider tracks as tanks grew heavier. |
| Truck | Same rules, zero threat, a road under it, cargo to carry: no armour, separate boxes, wheels, open bed. | It is the same generator. |

## The rules the generator keeps (and nothing else)

1. Place contents at real size. Choices: engine front/back/beside the driver, driver reclined or not, loader or
   autoloader, ammunition in a bustle or the hull.
2. Anything that must turn to cover a wide arc goes on a ring (the turret).
3. Grow each enclosure: the cheapest convex shell holding its contents, each face as thick as the threat it faces
   needs, a new facet only when it saves more weight than it costs to make.
4. Enclose together or apart: one shell (less surface, armoured) or one per group (less volume, unarmoured).
5. Weight sets power, power sets engine and fuel, weight and soil set wheels or tracks; repeat until it settles.
6. Score with the country's own values (weight, height, crews' lives, money, people) and keep the best.
