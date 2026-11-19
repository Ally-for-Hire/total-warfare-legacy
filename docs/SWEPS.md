# ACF SWEPs for PB infantry (required component)

Owner decisions (2026-11-19): infantry punch comes from ACF SWEPs; the pack is a required component; custom NPC-usable
ACF SWEPs with guided munitions (anti-armour, anti-air) may be built for this. Generals know the players' assets; units do not.

## Facts so far

- Installed: Workshop 2923573966 (61 MB, older) and upstream ACF-Team/ACF-3-SWEPs 3f90fc5 (2026-10-25), staged at
  `gmodds/addons_stage/acf3_sweps` and loaded by every test clone. Weapons: bazooka, SMAW, panzerschreck, FIM-92, grenade
  launcher, AMR, rifles, SMGs, MGs.
- The pack has no NPC hooks (`NPCShoot_Primary`, `GetNPCBulletSpread`, `NPCUsable` all absent).
- DakTank's SWEPs show a working NPC pattern: an activity-translation file, capability additions when `Owner:IsNPC()`,
  proficiency set, and a firing path that does not need a player view (`docs/RESEARCH.md`, sweep 3).
- ACE's changelog says NPCs can use SWEPs (Dec 2024, WIP); the mechanism is not in the local ACE copy.

## Experiment (probe job `--swep-bench`)

For each candidate weapon: spawn a Combine soldier, `NPC:Give(weapon)`, record whether he holds it, then call
`PrimaryAttack()` from PB under `pcall`, and record errors, new entities, clip and the NPC-hook flags.
Run: `python tools/swarm.py --maps gm_flatgrass --duration 60 --swep-bench --tag sw1`; results are `swep_bench ...` notes
in `tools/runs/<tag>-gm_flatgrass/result.json`.

## Decision table (fill from the experiment)

| Outcome | Next step |
| --- | --- |
| NPC holds and `PrimaryAttack` fires ACF bullets without errors | PB infantry brain triggers the attack when an armoured target is visible (cooldown from the SWEP), fallback to HL2 weapon otherwise |
| NPC holds but `PrimaryAttack` errors on player-only calls | wrap per weapon (fake owner methods) or build the custom NPC SWEPs |
| NPC cannot hold the SWEP | PB spawns the weapon as a prop-like entity driven by the soldier (or custom NPC SWEPs) |

## Results (2026-11-19, runs sw1, sw2, sw3 on gm_flatgrass, pack 3f90fc5)

Correction to the first note above: the newest pack **does** define `NPCShoot_Primary` and `GetNPCBulletSpread` on every
weapon tested (the earlier grep missed them).

| Weapon | NPC holds it | `PrimaryAttack` as the NPC's owner |
| --- | --- | --- |
| bazooka, SMAW, panzerschreck (rocket launchers) | yes | spawns the rocket, then **errors** in `base_gmodentity.lua` `SetPlayer` because the owner lacks `Nick()` and `SteamID()`; with an identity shim (`Nick`, `SteamID`, `SteamID64`, `UniqueID` returning constants on the NPC) it fires cleanly |
| FIM-92, M4A1, AMR, grenade launcher | yes | fires cleanly without the shim |

So the required component works for NPCs with a four-line identity shim set on each soldier before the weapon is given
(`Inf.ShimOwner`). Still to measure (duel test, STATE R6a): does the engine's NPC AI actually pull the trigger on armoured
targets with these weapons, how much damage do they do to ACF armour, and how should PB steer it (AT role per squad).

## PB guided missile (both modes, 2026-11-19, ws/combat)

Every fourth soldier is anti-armour (`PB_AT`). With the pack it carries `weapon_acf_bazooka` (the engine AI fires it at
NPC enemies); with `--no-sweps` it carries the HL2 `weapon_rpg` as a prop. In **both** modes PB also launches its own guided
missile (`lua/pb/sv_infantry_at.lua`), because the engine AI never picks a vehicle as an enemy:

- Body: an `rpg_missile` made non-solid. PB's 10 Hz sweep is the contact fuse, plus a 260 u proximity fuse. (In run f1
  the engine's own touch explosion and lost targets left 4 of 7 missiles undetonated. Runs combat-mbt: 13/13 detonated.)
- Warhead: the HEAT round of a real ACF ATGM, from `ACF.Missiles.CreateSpec` (9M133, else AGM-114, else BGM-71E),
  fired with `ACF.Ballistics.CreateBullet` and `DetonatorAngle = 91`, like `entities/acf_missile/init.lua`. Console:
  `[PB] infantry missile warhead: ACF HEAT 152 mm`. Fallback: `ACF.Damage.createExplosion` (`pb_at_filler` kg).
- Guidance: constant-velocity intercept lead (`sv_infantry_aim.lua`), top attack (climbs, then dives inside 700 u) or
  direct. Profile per context (armour/light/air) and launch range (near/mid/far x `pb_at_range`) are `PB.Adapt` choices,
  reported as kill = 1, damage = 0.4, miss = 0, with kills of expensive units weighted up.
- Targets: PB vehicles and players' contraptions (a seated vehicle or aircraft, or an owned ACF build of 3 t or more,
  from CFW, rescanned every 2 s). Hostility comes from `PB.BasesHostile` / `PB.PlayerHostileTo`. Score = value x
  loneliness x nearness, and squads focus a target until it has the missiles it needs (MBT/SPG 2, others 1).
- Squads hunt: `Inf.Hunt` gives a spare squad a standoff order (half the launch range) against the best lone hostile
  vehicle within 3000 u, ahead of escort duty.
- Cost: one 1 Hz job for AT soldiers, one 10 Hz job for all live missiles (at most 16).
- Probe counters: `at_launched`, `at_end_<fuse|impact_target|impact_world|impact_other|lost|life|vanished>`,
  `at_hits_/at_dmg_<missile|swep|smallarms>`, `at_kills_<missile|swep>`. Results: docs/MATCHUPS.md.
