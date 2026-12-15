# How people built: a study of the owner's AdvDupe2 archive

Owner, 2026-12-06 19:02: "I'm worried these will look bad... please look in my advdupe2 history archives. Back in the
day no one was good enough to even get close to matching real shapes. So we got first fully functional, then mid
decorations, then just like... look how people use this to combine gmod functionality with real-life art."

This page is what the archive shows. It is the source for the vehicle Builder (`dev/PLAN_PROTOTYPE.md` section 1b).

## The sample

`garrysmod/data/advdupe2` holds at least 3,000 dupes (two folder listings each stopped at their 2,000-entry cap), sorted by era:
`05 Historical Filesystems` (Captain Cancer 2017, Merco 2017-2018, Ditters 2017-2019, clan dupes, exports and imports
and the original filesystem 2019-2020, ACF2 2020-2022, ACF3 2020-2024, Distant Sun, Calypso ACE 2025), `Legacy Dupes`
(other builders' public vehicles), `00 ACF`, `01 Daktank` and others. A seeded sample of 150 (about 10 per archive,
20 legacy, 12 current ACF, 6 Daktank) was read with `dev/tools/ad2read.py` (revisions 4 and 5): 16,118 props.
Unverified beyond the sample; rerun the tool over everything before trusting a small number.

## What the archive shows

**1. Three layers, in the order the owner described.** Successive saves of the same build keep the functional core
fixed and add looks on top:

| Build | Versions | ACF / wire / seat | Physical props | Shell plates | Half-Life 2 details |
| --- | --- | --- | --- | --- | --- |
| thatsandbox mbt | 22, 28, 34 | 15 / 12 / 1 throughout | 16, 24, 24 | 4, 4, 4 | 0 |
| T100 (2017) | 1, 2, 4 | 15 / 18 / 1, then 19 / 30 / 1 | 14, 16, 14 | 39, 39, 122 | 16, 16, 44 |
| 2019styletank | 32, 40 | 15 / 13 / 1 | 16, 16 | 49, 51 | 4, 18 |
| firstmbtback | v29, v36 | 17-20 / 10-12 / 1 | 15, 15 | 141, 142 | 5, 11 |

Function first (engine, gearbox, guns, ammunition, crew, a seat, the wire that drives them, a baseplate and wheels),
then a shell of plates, then real objects as details.

**2. The skeleton is small; the look is parented.** In builds up to 2021 (108 dupes, 165 entities each) 76 % of
entities are props and 89 % of those are parented to the skeleton: a few physical props (baseplate, wheels on Axis or
AdvBallsocket constraints) carry a shell that does not collide (NoCollide is the most common constraint).

**3. The shell is SProps geometry painted with Half-Life 2 materials.** Shell props are 72 % SProps (Workshop pack;
mounted on the owner's PC, checked with `tw_live_content`), 16 % Half-Life 2 props, 8 % PHX. The commonest pieces:
thin and normal rectangles (32 %), wheels, cuboids, superthin plates, right triangles, PHX plates, tubes, cylinders,
lights. Of the props with a material set, the commonest materials are SProps' grey and Half-Life 2 surfaces laid on the plates:
`sprops_metal1` 28 %, `props_debris/building_template010a` 9 %, `plasterwall040c` 7 %, `metalladder003` 7 %, the
courtyard bars, Combine bridge metal, PHX concrete. About 57 % of props sit on 45-degree steps; the rest are free
(slopes, curves).

**4. Half-Life 2 props are used for their shape, as the real thing they resemble.** Where each sits, by its nearest
functional part and its height on the vehicle:

| Prop | Stands for | Where |
| --- | --- | --- |
| `panel_leverhandle001a` | hatch grips, handles | beside guns, wheels, ammunition; all heights |
| `vent_medium_grill002`, `vent_large_grill001` | engine deck louvres, intakes | mid and top, by the engine, gearbox, crew |
| `boxsrounds`, `boxmrounds`, `partsbin01`, `metalgascan`, `propane_tank001a` | stowage, jerrycans, fuel | low and mid, by the wheels (fenders, sides) |
| `light_decklight01_off`, `light_spotlight01_lamp` | headlights, searchlights | top, by the gun |
| `prison_cellwindow002a`, `monitor01b`, `furniturefridge001a`, `furnitureshelf002a` | vision blocks, sights, turret bins | top, by the gun and ammunition |
| `utilityconnecter003`, `mattpipe`, `pipecluster08d_extender64` | cables, fittings, exhausts | top by the gun; low by the engine |

**5. Modern builds hide the physics and draw the look.** In builds from 2022 on (41 dupes) 31 % of props are invisible
(3 % before), and visuals move to prop2mesh and E2 holograms: the owner's 2026 technical (`toyota dshk`) is 13 % props,
with `sent_prop2mesh` and holograms for the look. This is the "drawn shell over a hidden baseplate" the owner does not
want for TW's vehicles. The old builds are the reference.

## What this means for the Builder

The Builder copies how these people built, in their order, from their parts:

```
1. Function   the ACF vehicle as VEHICLE_GEN_2 phase 1 places it: baseplate, engine, gearbox, fuel, ammunition,
              crew, guns, wheels. Physical. (Unchanged.)
2. Shell      cover the vehicle's outline with the plates builders used: SProps rectangles, thin plates, cuboids and
              triangles where SProps is mounted, PHX plates where it is not; painted with the archive's materials;
              45-degree steps where a face allows, free angles on slopes.
3. Details    Half-Life 2 props as the archive's table says: vents on the engine deck, stowage and cans low on the
              sides by the wheels, lights, vision blocks and bins on the turret top, grips beside hatches, exhausts
              low at the engine end, cables from the gun.
```

The tables in steps 2 and 3 are data mined from the archive (`dev/tools/ad2read.py`), not written by hand, so the
Builder's taste is the community's taste, and more dupes make it better. Layers 2 and 3 are drawn by the client over
the physical vehicle (owner: the look may differ from the physics); in the old builds the shell was also the armour,
which TW does not copy.

Owner decisions, 2026-12-06:

- 22:44, "use sprops for architecture yes! it's definitely a part of the game" and "don't use sprops if there isn't
  sprops". SProps is the structure material of what TW builds when the server has it mounted; when it does not, the
  Builder uses PHX plates and Half-Life 2 props and nothing from SProps. SProps is content only (models, no code), so it
  is optional content, not a dependency (CLAUDE.md "Outside code is hostile and optional" is unchanged).
- 22:44, "people don't really start texturing until they can texture better than just looking like a work in
  progress". The plain finish (SProps' own metal, PHX's own surface) is the normal look and is honest. A Builder
  textures a group of plates only when the whole group can take one material cleanly and read finished; otherwise it
  leaves the plain finish. No half-textured builds.
- 22:46, "it should be used for everything! but texturing it to look like map extensions are ideal. The more it fits
  in the better." SProps (when mounted) is the structure of everything TW builds, buildings as well as vehicles. The
  ideal finish is the map's own: a building's blocks wear the materials of the map around it, so it reads as part of
  the map. Mechanism, general for any map: the reading's traces already return each surface's material
  (`HitTexture`); a site's palette is the materials of the map surfaces around it, by share; the Builder textures a
  group with the site's main wall, floor or trim material when the whole group can take it cleanly (the no-WIP rule
  above), else leaves the plain finish.
  Unverified, first test of the Builder lane: map surfaces use the LightmappedGeneric shader and models use
  VertexLitGeneric, so a map material set straight onto an SProps model may draw black or wrong. The likely way is a
  client-side VertexLitGeneric copy of the map material (`CreateMaterial` with its `$basetexture`); try it on one
  block on one map before building on it.
