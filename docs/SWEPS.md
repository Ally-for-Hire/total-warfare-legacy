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
