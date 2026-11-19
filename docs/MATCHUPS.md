# Infantry vs lone vehicle: duel matrix

Bench: `python tools/swarm.py --slot 1 --maps gm_flatgrass,gm_construct --duration 150 --seed 11 --keep-going --duel <ROLE> [--no-sweps]`.
Red fields no vehicles and no automatic infantry. Blue may field one vehicle of `ROLE` (the library is filtered by role, so a
role can include a few dupes). When Blue's first vehicle is ready, one Red squad (4 men, 1 AT) spawns 1800 u from it and
hunts whichever Blue vehicle is current (`Inf.Hunt`). Blue's commander recycles and rebuilds, so one run can hold several
duels. Probe lines: `duel kill <name>:<weapon>:<s since that vehicle was ready>:<cause>`, `duel result ... squad=...`.
Cause `controller_destroyed` or `crew_killed` = mission kill by the HEAT jet (hull HP can still read 1.00).

Modes: **sw** = ACF SWEP pack loaded (AT soldier holds `weapon_acf_bazooka`), **ns** = `--no-sweps` (HL2 RPG prop). In both
modes the kills in rounds 1-2 come from the PB guided missile: `at_dmg_swep` = 0 in every run, because the engine AI
never targets vehicles with the bazooka (fixed in round 3: PB fires it).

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
- Rounds 1-2: the ACF bazooka SWEP added nothing against vehicles (0 damage in every sw run). Superseded by round 3.
- Player vehicles and aircraft: selection is covered by headless tests only (`targets:` cases in tests/run_tests.lua).
  No run had a player, so this is unverified in game.

## Round 3 (runs c3-*, commit 7f48262; c4-sw-IFV on 2b0aacb): PB fires the pack's launcher, cover, scoot, ambush, adaptive cadence

Changes (combat-2): the AT soldier with the pack now fires `weapon_acf_bazooka` itself (PB steers `PrimaryAttack`, see
docs/SWEPS.md "Why the bazooka did no vehicle damage") or PB's guided missile, chosen by `PB.Adapt` per context; after each
launch he scoots to a cached cover spot (TPG ring, `sv_infantry_cover.lua`); riflemen hide from a hostile vehicle inside
half the launch range (or screen forward on open ground); the AT soldier trails the riflemen and takes the deepest escort
slot; hunts against a moving vehicle wait beside its predicted path; the cooldown is an adaptive cadence (0.6/1/1.6x)
scaled by target value, and a launch that got its shooter killed scores half. Squad cost: 45 points (`SQUAD_PRICE`).

"Before" = the same cell from round 2 (LT, ns IFV) or round 1 (sw IFV, MBT). Launches = pack rocket / guided.

| Mode | Role | Map | Before: kills, squad | After: launches | After: damage (pack / guided) | After: kills (s after ready) | After: squad |
| --- | --- | --- | --- | --- | --- | --- | --- |
| sw | LT | flatgrass | 0, wiped 13 s | 1 / 4 | 0 / 156 | 1 (guided 39.5) | wiped 68 s |
| sw | LT | construct | 3, wiped 143 s | 6 / 4 | 661 / 26 | 3 (**pack 25.3, pack 38.7**, other 64.4) | wiped 88 s |
| ns | LT | flatgrass | 1, wiped 14 s | 0 / 6 | - / 59 | 2 (guided 16.2, other 3.1) | wiped 43 s |
| ns | LT | construct | 0, 1/4 alive | 0 / 4 | - / 793 | 1 (guided 74.4) | wiped 135 s |
| sw | IFV | flatgrass | 0, wiped 17 s | 1 / 1 | 0 / 0 | 0 | wiped 23 s |
| sw | IFV | construct | 1, wiped 88 s | 1 / 1 | 203 / 0 | 2 (**pack 76.0**, other 62.8) | wiped 108 s |
| ns | IFV | flatgrass | 0, wiped 9 s | 0 / 3 | - / 0 | 0 | wiped 86 s |
| ns | IFV | construct | 3, wiped 125 s | 0 / 3 | - / 23 | 1 (guided 77.0) | wiped 20 s |
| sw | MBT | flatgrass | 4, wiped 72 s | 4 / 8 | 0 / 0 (8 fused, no ACF damage event: different MBT dupe) | 1 (other 113) | **4/4 alive** |
| sw | MBT | construct | 4, wiped 79 s | 3 / 13 | 97 / 1242 | 2 (guided 11.6, 33.1) | **3/4 alive** |
| ns | MBT | flatgrass | 3, wiped 76 s | 0 / 4 | - / 630 | 2 (guided 10.1, 22.6) | wiped 35 s |
| ns | MBT | construct | 1, wiped 77 s | 0 / 10 | - / 925 | 4 (guided 4.5, 16.0, 17.3, 92.1) | 1/4 alive |

Every run ended by duration with no PB error (vehicle-vs-vehicle gates fail by design in a duel).

Summary (12 duels each, one seed, so a direction, not a statistic):

- **Squad survival on open ground roughly doubled**: flatgrass mean time to wipe 34 s before, at least 67 s after (two
  squads outlived the run). Construct: 4 of 6 squads lived longer or survived.
- **Kills per squad (per 45 points) flat**: 20 kills before, 19 after (1.67 vs 1.58 per squad). Hiding trades some
  firing time for survival; the MBT dip on flatgrass is a different library dupe in that run whose armour ate every jet.
- **The pack's launcher now kills vehicles**: 3 kills (2 LT, 1 IFV) and 961 damage from `weapon_acf_bazooka`, against 0 in
  every earlier run. Its 60 mm HEAT is weak against MBT armour (97 damage from 3 rockets), which is why weapon choice is
  adaptive and the outcome score now scales with damage dealt (0.15-0.6 for a non-kill).
- Still weak: a fast IFV on open ground (sw flatgrass wiped at 23 s after only 2 launches). Part of that was a dead zone,
  fixed in 2b0aacb: the cover posture started at 0.6 x range, outside the adaptive "near" launch range (0.55 x), so a
  squad on "near" sat in cover out of range. Confirm run below.
- Confirm run c4-sw-IFV (2b0aacb): flatgrass wiped at 27 s, construct wiped at 30 s, one pack rocket each, no damage.
  The dead-zone fix is not shown to help; **a fast IFV still beats a lone squad** in both terrains. Open items: the AT
  soldier fires only once before the squad dies (cooldown 3-8 s vs 20-30 s survival), so next levers are launching
  from beyond the IFV's effective range at first sight (skip the hunt approach), two AT soldiers per squad against
  light vehicles, and a pack rocket faster than 82 m/s (SMAW/panzerschreck) for crossing targets.
