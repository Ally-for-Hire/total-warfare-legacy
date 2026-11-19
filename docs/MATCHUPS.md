# Infantry vs lone vehicle: duel matrix

Bench: `python tools/swarm.py --slot 1 --maps gm_flatgrass,gm_construct --duration 150 --seed 11 --keep-going --duel <ROLE> [--no-sweps]`.
Red fields no vehicles and no automatic infantry. Blue may field one vehicle of `ROLE` (the library is filtered by role, so a
role can include a few dupes). When Blue's first vehicle is ready, one Red squad (4 men, 1 AT) spawns 1800 u from it and
hunts whichever Blue vehicle is current (`Inf.Hunt`). Blue's commander recycles and rebuilds, so one run can hold several
duels. Probe lines: `duel kill <name>:<weapon>:<s since that vehicle was ready>:<cause>`, `duel result ... squad=...`.
Cause `controller_destroyed` or `crew_killed` = mission kill by the HEAT jet (hull HP can still read 1.00).

Modes: **sw** = ACF SWEP pack loaded (AT soldier holds `weapon_acf_bazooka`), **ns** = `--no-sweps` (HL2 RPG prop). In both
modes the kills come from the PB guided missile: `at_dmg_swep` = 0 in every run, because the engine AI never
targets vehicles with the bazooka.

## Round 1 (runs cmx-*, commit f6a311e, at_cooldown 8 s, jet aimed along the lead line)

| Mode | Role | Map | Missiles (fuse/impact) | Kills (s after vehicle ready) | Squad |
| --- | --- | --- | --- | --- | --- |
| sw | LT | flatgrass | 2 (2/0) | 0 | wiped at 14 s |
| sw | LT | construct | 4 (4/0) | 1 (47.5) | 3/4 alive |
| sw | IFV | flatgrass | 3 (3/0) | 0 | wiped at 17 s |
| sw | IFV | construct | 3 (2/1 world) | 1 (49.5) | wiped at 88 s |
| sw | MBT | flatgrass | 9 (7/2) | 4 (9.7, 11.0, 15.7, 12.7) | wiped at 72 s |
| sw | MBT | construct | 10 (9/1) | 4 (12.2, 16.3, 14.9, 14.5) | wiped at 79 s |
| sw | AA | flatgrass | 2 (2/0) | 0 | wiped at 15 s |
| sw | AA | construct | 9 (8/1 world) | 0 | 3/4 alive |
| ns | LT | flatgrass | 3 (2/1) | 3 (10.9, 7.7, 3.4*) | wiped at 22 s |
| ns | LT | construct | 3 (3/0) | 1 (55.5) | 2/4 alive |
| ns | IFV | flatgrass | 3 (3/0) | 0 | wiped at 20 s |
| ns | IFV | construct | 4 (4/0) | 1 (46.5) | 1/4 alive |
| ns | MBT | flatgrass | 9 (7/2) | 3 (11.3, 14.1, 8.7) | wiped at 76 s |
| ns | MBT | construct | 4 (4/0) | 1 (10.5) | wiped at 77 s |
| ns | AA | flatgrass | 16 (14/2) | 2 (14.1, 28.1) | wiped at 138 s |
| ns | AA | construct | 3 (2/1 world) | 1 (49.5) | wiped at 42 s |

\* credited to "other" (not infantry). Every run ended by duration with no PB error. The vehicle-vs-vehicle gates
(`all_spawned`, `hit`, `killed`) fail by design in a duel: Red has no vehicles.

Reading: one squad reliably kills lone MBTs, which are slow, big, and stop to shoot (4 kills per sw run, every kill
within 17 s of the tank appearing). Fast light vehicles on open ground (flatgrass) kill the squad in 14-22 s, before
its 2-3 missiles finish the job. Where cover exists (construct), the squad survives longer and gets the kill.

## Round 2 (runs cmy-*, commit 74d431f: at_cooldown 5 s, fuse aims the jet at the hull centre), light configs only

| Mode | Role | Map | Missiles (fuse/impact) | Kills (s after vehicle ready) | Squad |
| --- | --- | --- | --- | --- | --- |
| sw | LT | flatgrass | 3 (3/0) | 0 | wiped at 13 s |
| sw | LT | construct | 15 (15/0) | 3 (55.5, 30.1, 16.5) | wiped at 143 s |
| ns | LT | flatgrass | 2 (1/1) | 1 (12.8) | wiped at 14 s |
| ns | LT | construct | 7 (7/0) | 0 (945 damage) | 1/4 alive |
| ns | IFV | flatgrass | 2 (2/0) | 0 | wiped at 9 s |
| ns | IFV | construct | 9 (7/1, 1 world) | 3 (48.0, 48.8 SPG, 10.5 AA) | wiped at 125 s |
| sw | AA | flatgrass | 26 (19/6, 1 lost) | 3 (43.5, 29.8, 24.8) | 1/4 alive |
| sw | AA | construct | 3 (3/0) | 0 | wiped at 43 s |

The same 8 runs: kills 5 -> 10, missile damage up 2-4x on construct. One seed, two maps per cell, so this is a direction,
not a statistic.

## Verdict and open items

- Lone MBT: **met**. A 4-man squad with one AT kills it in both modes, typically within 10-17 s of it appearing, and
  usually takes 3-4 MBTs before dying.
- Lone LT / IFV / AA: lethal when the squad lives long enough (construct). On open ground, fast autocannon vehicles
  wipe the squad in 9-22 s, often before the second missile. Next lever: survival, not warhead. Candidates are cover
  scoring for AT soldiers (docs/R7_FINDINGS.md (b)), launching from a longer standoff against light targets, and
  hunting from out of the vehicle's sight line.
- The ACF bazooka SWEP adds nothing against vehicles (0 damage in every sw run). The PB missile carries both modes.
- Player vehicles and aircraft: selection is covered by headless tests only (`targets:` cases in tests/run_tests.lua).
  No run had a player, so this is unverified in game.
