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
