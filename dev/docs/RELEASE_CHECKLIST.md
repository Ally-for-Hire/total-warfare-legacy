# Release checklist: what the owner has caught by hand

Every line is something the owner flagged on 2026-12-08, as a pass condition. The goal (owner): this process catches it
before the owner does. A release needs every line passing.

Run the measurable part with `luajit dev/tools/vehicle_geometry.lua` (below) `python dev/tools/release_gate.py` and `python dev/tools/war_watch.py` (7 minutes with `420`, 5 by default). The last two read the live reports and send nothing to the game.

**Caught by**: `gate` = the script above; `test` = a headless test, which checks the logic and not what is on screen;
`watch` = `war_watch.py`, which judges a stretch of play (measured 2026-12-08 17:43-17:50 on gm_genesis);
`counter` = a number is recorded but nothing fails on it; `eyes` = nothing automatic.
**Round 2** is the state on 2026-12-08 around 16:15 local, from the live reports, screenshots taken 15:09-15:13 and
vehicle sheets drawn 16:07-16:12. `?` = not checked. A fix seen in a sheet is not proven in game.

## Soldiers

| id | Passes when | Caught by | Round 2 |
| --- | --- | --- | --- |
| S1 | No T-pose, sliding or frozen animation | gate | no T-pose, 1 bad animation |
| S2 | No floating soldier, limb, rider or unsettled ragdoll | gate (standing soldiers only; ragdolls: eyes) | FAIL: 4 floating |
| S3 | Nobody falls from the sky, teleports aboard or is dragged into place | eyes | ? |
| S4 | Every soldier holds a weapon, also resting and in the battle cam | eyes | ? |
| S5 | A quiet squad does not stand in a row staring one way | test `idle_test` | ? |
| S6 | Nobody stays stuck on a small wall or fence | counter (`WallReplans`) | ? |
| S7 | Squads near the front are in cover or moving, not milling in the open | eyes | ? |
| S8 | No ghost soldier; nobody shoots into the ground | eyes | ? owner saw it |
| S9 | Nobody ends up under the map | gate | FAIL: 8 pulled back |
| S10 | Infantry do not run alone into certain death | watch (proxy: lone runners who vanish) | proxy passes, 1 of 49; owner saw it |
| S11 | No attack animation loops (Hunter) | watch (main animation only; layered gestures: eyes) | none seen; owner saw it |
| S12 | Corpses settle: no sliding or jiggling in the ground | eyes (corpses exist only on the client) | ? owner saw it |

## Vehicles in the war

| id | Passes when | Caught by | Round 2 |
| --- | --- | --- | --- |
| V1 | No vehicle parked, stuck or on its roof for no visible reason | gate; counter (`Righted`) | FAIL: 2 stuck; 29 flips undone by the mod |
| V2 | Vehicles never drive through each other | test `avoid_test` | ? |
| V3 | Vehicles cross bridges, water and between map levels | test `vnav_*` | ? |
| V4 | A vehicle does not charge what it cannot hurt | test `engage_test` | ? |
| V5 | The round fits what the gun must defeat | test `rounds_test` (war guns) | ? |
| V6 | Enough ammo, conserved; none runs dry | gate (empty only) | FAIL: 1 empty, a howitzer had 6 rounds |
| V7 | The main gun hits what it aims at | eyes | ? |
| V8 | Every visible MG, launcher and remote turret fires; no dummies | eyes | ? |
| V9 | Artillery supports from behind, it is not sent to capture ground | eyes | FAIL: howitzer ordered `capture` |
| V10 | The war keeps moving: units are attacking or capturing | watch | genesis, 2.5 h war: FAIL 11%. gm_marsh, new war after the 17:45 fixes: 39% (not proof for long wars) |
| V11 | No vehicle sits idle after a manoeuvre | watch | genesis: FAIL, 4 vehicles. gm_marsh new war: none over 60 s |

## Vehicle design: would an engineer build it?

| id | Passes when | Caught by | Round 2 |
| --- | --- | --- | --- |
| L1 | Antennae stand upright at the rear, no "unicorn horns" | geometry | pass: live and staged |
| L2 | Remote turrets look like remote weapon stations | eyes | looks fixed in sheets |
| L3 | No hull or box hangs far past the running gear | geometry | FAIL live: 29 of 60; staged copy passes |
| L4 | The turret sits on its ring, with no gap or post under it | geometry (daylight only; a turret perched on a mound passes) | FAIL live: 15 of 42; staged: 2 of 42 |
| L5 | Turret size matches the gun and crew; top view is clean | geometry (width of crewed turrets only) | width passes; by eye some still look small |
| L6 | Nothing clips: gun through hull at any angle, parts inside parts (ACF disables them) | geometry (level gun forward, internal part boxes; other angles: eyes) | FAIL live: 1 of 52 guns; staged passes |
| L7 | Hulls are low, not blocky, and each design differs at a glance | counter (`variety.py`, older tank path) | FAIL: carriers and turrets near identical |
| L8 | Tracks have a drive sprocket, idler and road wheels, and line up with the hull | eyes | in game: sprockets and idlers are drawn; the mockup sheets leave them out |
| L9 | Troop carriers have a way in and out, and sheets show the rear | eyes | ? sheets have no rear view |
| L10 | Autoloader, ammo and crew are mounted where they can work; ammo stays inside armour | counter (`Concept.Score`) | ? (`realism_audit` covers only the older tank path) |
| L11 | One flat colour with wear, no camo; no visible baseplate | eyes | pass in sheets |
| L12 | Wrecks are the same vehicle, solid, not a generic prop or an outline | eyes | ? (the see-through hulls on 2026-12-08 were the owner's own doing) |
| L13 | No fake aircraft; real ones are connected and their lights sit on them | gate (scripted flights); test `concept_test` | no code sends a scripted flight |

## World, view and performance

| id | Passes when | Caught by | Round 2 |
| --- | --- | --- | --- |
| W1 | No tracer or effect through ground, walls or into the camera | eyes | ? |
| W2 | Nothing pops in or vanishes in view | eyes | ? |
| W3 | Buildings, forts and props sit on the ground, without overlap or z-fighting | gate (buildings only) | no buildings exist (`tw_colony 0`) |
| W4 | Only structures a real war zone would have; nothing ugly or unexplained | eyes | ? |
| W5 | Effects and holograms stay faint, hidden by walls, right in fog | eyes | ? |
| W6 | Battle cam: drone footage, no HUD or weapon, never inside things, only WASD/Space/Esc leave | test `battlecam_test` | ? |
| W7 | Sounds come from the thing making them | eyes | ? |
| W8 | No lag from objects piling up over a long war | counter (`Ents`) | ? |
| W9 | Smooth: no tick over 100 ms; client above 40 fps in the slowest 1% | gate (server only) | FAIL: 1 tick over 100 ms |
| W10 | No console or chat prints unless turned on | test `quiet_test` | ? |
| W11 | No errors; the war moves and can be won | gate (errors only) | no errors; 10 of 16 zones neutral at 75 min |

## Vehicle shapes

`luajit dev/tools/vehicle_geometry.lua [seeds=1-6] [show]` (`geometry` above) measures every land kind the generator
makes: L1, L3, L4, L5 and L6. Run it from the addon root, or from a staging copy to judge code before it goes live. The
limits are judgement calls written beside each check. "Live" is the code in this folder, "staged" the vehicle work's
unreleased copy, both measured 2026-12-08 around 16:25.

## Automatic checks to build next, in order of what they would have caught

1. A soldier census in the live report: held weapon (S4), idle squad facing one way (S5), who died, to what and how
   exposed (S10), and a client count of ragdolls still moving (S2, S12).
2. A contact sheet taken on a schedule (wrecks, soldiers, nearest vehicle) so "eyes" lines get looked at every round.
3. Client frame time and entity growth in the report, gated (W8, W9).
