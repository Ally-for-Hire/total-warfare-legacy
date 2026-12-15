# The general vehicle generator

One path builds every vehicle kind from what it must do. Pure Lua, offline testable. Frame: x across, y up, z forward,
inches; kilograms; millimetres of armour. It sits beside the older tank generator (sv_designer, sv_pack, sv_chassis),
which is still what spawns working vehicles.

## Pipeline

| Stage | File (`lua/tw/`) | What it does |
| --- | --- | --- |
| Mission | `sv_mission.lua` | 17 kinds as requirements (role, gun, protection, power, size limits); ranges settled per seed |
| Parts | `sv_concept_parts.lua` | real ACF part sizes and masses |
| Arrange | `sv_arrange.lua` | places the parts by their spacing rules |
| Shape | `sv_concept_form.lua`, `sv_views.lua` | draws side, top and front views round the parts and lofts the body (`sv_loft.lua`: surfaces, old plane solver) |
| Support | `sv_support.lua`, `sv_support_air.lua` | tracks, wheels, wings, rotor or waterline round the centre of mass, seated on the body |
| Solve | `sv_concept.lua` | repeats until the mass settles; physics checks. `TW.Concept.Design(mission, seed, over, opts)` |
| Fittings | `sv_detail*.lua` | what a crew would bolt on; no mass, no armour |
| Blueprint | `sv_score.lua` | scores each stated problem 0 to 1; `TW.Concept.Optimise(name, seed, tries)` keeps the best of many |

## Reasons: why a design looks as it does

A mission carries how much each reason counts (a number, or a range each unit draws from). The search tries layouts and
keeps the one that serves them; `TW.Concept.Why` says so in words. None of these names a kind of vehicle.

| Reason | Real principle it stands for | What it pushes |
| --- | --- | --- |
| allround | fire in any direction | turret rather than a hull gun |
| ambush | be low behind cover | no turret, low roof |
| see | the commander's own eyes find the enemy | crewed turret rather than cameras |
| shield | crew survives a penetration | engine ahead of the crew, nobody up high |
| mud | low ground pressure | tracks |
| march | long road moves | wheels |
| mines | blast under the floor | V floor |

Fixed rules, not choices: ammunition is stowed toward the back (behind a front engine), a hull gun's mount stands
well above the floor, a troop carrier's engine leans forward, and tall wheeled bodies get a wider wheel track.
The weights are hand-set, not taken from a source.

## Tools

- `luajit dev/tools/concept.lua json=out.json missions=mbt,fighter seeds=1-3` then `python dev/tools/concept.py out.json sheet.png`
- `luajit dev/tools/blueprint.lua mbt out.json tries=80 shield=8` (any reason can be forced the same way) then `python dev/tools/blueprint.py out.json drawing.png`
- In a dev game: `tw_showroom <mission> [seed]` and `tw_showroom clear` (`lua/tw/dev/sv_showroom.lua`): a frozen,
  non-solid prop2mesh model, gone after three minutes. Load it with `tw_live_reload tw/dev/sv_showroom.lua`.
- Tests: `dev/tests/concept_test.lua`, `dev/tests/concept_vehicle_test.lua` (run by `run_tests.lua`).
- In a dev game: `tw_concept_vehicle <mission> [seed] | check | drive | fire | publish | field | war | clear`
  (`lua/tw/dev/sv_concept_probe.lua`).

## Working vehicles

`sv_concept_vehicle.lua` turns a solved concept into the war builder's chassis spec and dupe (`Concept.Chassis`,
`Concept.Dupe`): its own gun calibre, one powerpack block, ready rack and hull magazine, four crew, the shells as ACF
armour at their drawn thickness. `mbt`, `light_tank` and `tank_destroyer` build, all with a manned turret on tracks.
A faction's tank Mk II is a designed `mbt` and Mk III a `light_tank` (`Foundry.Entries`); they build only inside a job
and fall back to the styled version 1 when refused.

## Not done

- Small turrets on a tall hull can look perched on a stalk.
- Only the three tank kinds spawn as working vehicles. Autocannon, unmanned, casemate and wheeled layouts have no
  chassis spec yet. Aircraft also need flight, which TW does not have.
- Designed vehicles carry no faction markings yet, and the ACF gun barrel is unpainted.
- Scores come from geometry and mass, not from ACF ballistics or driving.
- Optimise samples at random; it does not yet improve its best design step by step.
- No menu page designs or fields one on request.
