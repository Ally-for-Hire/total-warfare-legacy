# Release checklist: what the owner has caught by hand

Every line is something the owner flagged on 2026-12-08, as a pass condition. The goal (owner): this process catches it
before the owner does. A release needs every line passing.

Run the measurable part with `python dev/tools/release_gate.py` (reads the live reports, sends nothing to the game).

**Caught by**: `gate` = the script above; `test` = a headless test, which checks the logic and not what is on screen;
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
| S8 | No unseen or ghost soldier; nobody shoots into the ground | gate (unseen only) | pass for unseen |
| S9 | Nobody ends up under the map | gate | FAIL: 8 pulled back |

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

## Vehicle design: would an engineer build it?

| id | Passes when | Caught by | Round 2 |
| --- | --- | --- | --- |
| L1 | Antennae stand upright at the rear, no "unicorn horns" | eyes | looks fixed in sheets |
| L2 | Remote turrets look like remote weapon stations | eyes | looks fixed in sheets |
| L3 | No hull or box hangs far past the running gear | eyes | fixed 16:11, by lengthening the tracks |
| L4 | The turret sits on its ring, with no gap or post under it | eyes | FAIL: hovers on a neck |
| L5 | Turret size matches the gun and crew; top view is clean | eyes | FAIL: tiny turrets on large hulls |
| L6 | Nothing clips: gun through hull at any angle, parts inside parts (ACF disables them) | eyes | ? |
| L7 | Hulls are low, not blocky, and each design differs at a glance | counter (`variety.py`, older tank path) | FAIL: carriers and turrets near identical |
| L8 | Tracks have a drive sprocket, idler and road wheels, and line up with the hull | test `dress_test` (fenders only) | FAIL: every wheel identical in sheets |
| L9 | Troop carriers have a way in and out, and sheets show the rear | eyes | ? sheets have no rear view |
| L10 | Autoloader, ammo and crew are mounted where they can work; ammo stays inside armour | counter (`Concept.Score`) | ? (`realism_audit` covers only the older tank path) |
| L11 | One flat colour with wear, no camo; no visible baseplate | eyes | pass in sheets |
| L12 | Wrecks are the same vehicle, solid, not a generic prop or an outline | eyes | FAIL at 15:10: see-through hulls |
| L13 | Aircraft are real, connected, and their lights sit on them | test `concept_test` (connected, drawings only) | ? |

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

## Automatic checks to build next, in order of what they would have caught

1. Vehicle geometry over every generator kind and many seeds: turret seated on its ring (L4), turret size band (L5),
   no part overlap (L6), nothing past the running gear (L3), antenna placement (L1), sprocket and idler (L8). All are
   plain math on `Concept.Design` output and run headless.
2. A soldier census in the live report: held weapon (S4), ragdoll at rest (S2), idle squad facing one way (S5).
3. A contact sheet taken on a schedule (wrecks, soldiers, nearest vehicle) so "eyes" lines get looked at every round.
4. Client frame time and entity growth in the report, gated (W8, W9).
