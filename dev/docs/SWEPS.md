# ACF SWEPs for PB infantry (required component)

Owner decisions (2026-11-19): infantry punch comes from ACF SWEPs; the pack is a required component; custom NPC-usable
ACF SWEPs with guided munitions (anti-armour, anti-air) may be built for this. Generals know the players' assets; units do not.

## Facts so far

- Installed: Workshop 2923573966 (61 MB, older) and upstream ACF-Team/ACF-3-SWEPs 3f90fc5 (2026-10-25), staged at
  `gmodds/addons_stage/acf3_sweps` and loaded by every test clone. Weapons: bazooka, SMAW, panzerschreck, FIM-92, grenade
  launcher, AMR, rifles, SMGs, MGs.
- The pack has no NPC hooks (`NPCShoot_Primary`, `GetNPCBulletSpread`, `NPCUsable` all absent).
- DakTank's SWEPs show a working NPC pattern: an activity-translation file, capability additions when `Owner:IsNPC()`,
  proficiency set, and a firing path that does not need a player view (`dev/docs/RESEARCH.md`, sweep 3).
- ACE's changelog says NPCs can use SWEPs (Dec 2024, WIP); the mechanism is not in the local ACE copy.

## Experiment (probe job `--swep-bench`)

For each candidate weapon: spawn a Combine soldier, `NPC:Give(weapon)`, record whether he holds it, then call
`PrimaryAttack()` from PB under `pcall`, and record errors, new entities, clip and the NPC-hook flags.
Run: `python dev/tools/swarm.py --maps gm_flatgrass --duration 60 --swep-bench --tag sw1`; results are `swep_bench ...` notes
in `dev/tools/runs/<tag>-gm_flatgrass/result.json`.

## Decision table (fill from the experiment)

| Outcome | Next step |
| --- | --- |
| NPC holds and `PrimaryAttack` fires ACF bullets without errors | PB infantry brain triggers the attack when an armoured target is visible (cooldown from the SWEP), fallback to HL2 weapon otherwise |
| NPC holds but `PrimaryAttack` errors on player-only calls | wrap per weapon (fake owner methods) or build the custom NPC SWEPs |
| NPC cannot hold the SWEP | PB spawns the weapon as a prop-like entity driven by the soldier (or custom NPC SWEPs) |

## Results (2026-11-19, runs sw1, sw2, sw3 on gm_flatgrass, pack 3f90fc5)

Correction to the first note above: the base defines `GetNPCBulletSpread` (and burst/rest settings), but **not**
`NPCShoot_Primary` (combat-2 re-check, see the last section).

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
missile (`lua/pb/sv_infantry_at.lua` fires it, `sv_infantry_missile.lua` guides it), because the engine AI never picks a vehicle as an enemy (since combat-2 the
pack's own launcher is fired by PB too, see the last section):

- Body: an `rpg_missile` made non-solid. PB's 10 Hz sweep is the contact fuse, plus a 260 u proximity fuse. (In run f1
  the engine's own touch explosion and lost targets left 4 of 7 missiles undetonated. Runs combat-mbt: 13/13 detonated.)
- Two kinds (`KINDS` in `sv_infantry_missile.lua`). **Guided anti-tank rocket** against ground targets: the HEAT round,
  among ACF's rocket and missile specs (and HEAT StandoffRatio 0-0.45), whose ACF penetration is nearest 400 mm (live:
  the SPG-9's 73 mm HEAT, 382 mm; the RS82 gave 38 mm, the next step up is the AT-3 at 536 mm), 1900 u/s, command to line of sight: it rides the gunner's sight
  line from his eyes to the target, can loft for a top attack, turns at most 35 deg/s, contact fuse only, and flies
  straight on when the gunner dies or loses sight. **Stinger** against aircraft: ACF's FIM-92 warhead (HE), 4500 u/s,
  infrared homing by proportional navigation (N = 3.5, 35 deg seeker cone, lock lost behind terrain), 90 deg/s, 220 u
  proximity fuse. Both fly 32 s, so their reach is about 57,000 u: AT/AA soldiers launch at anything they can see,
  and past the adaptive launch range (near/mid/far x `pb_at_range`) only the guided missile is used. Warheads are fired
  with `ACF.Ballistics.CreateBullet` and `DetonatorAngle = 91`; console: `[PB] infantry anti-tank warhead: ACF HEAT 73 mm from ACF.Missiles.UnguidedRocket.SPG-9, 382 mm penetration`.
  Fallback: `ACF.Damage.createExplosion` (`pb_at_filler` kg). (Before: a 152 mm 9M133 HEAT warhead steered 40% onto a
  perfect lead point every 0.1 s with a 260 u proximity fuse, which never missed.)
- Profiles: top attack (lofted line, dives inside 700 u) or direct. Profile per context (armour/light/air) and launch range (near/mid/far x `pb_at_range`) are `PB.Adapt` choices,
  reported as kill = 1, damage = 0.15-0.6 (scaled by damage), miss = 0, with kills of expensive units weighted up.
- Targets: PB vehicles and players' contraptions (a seated vehicle or aircraft, or an owned ACF build of 3 t or more,
  from CFW, rescanned every 2 s). Hostility comes from `PB.BasesHostile` / `PB.PlayerHostileTo`. Score = value x
  loneliness x nearness, and squads focus a target until it has the missiles it needs (MBT/SPG 2, others 1).
- Squads hunt: `Inf.Hunt` gives a spare squad a standoff order (half the launch range) against the best lone hostile
  vehicle within 3000 u, ahead of escort duty.
- Cost: one 1 Hz job for AT soldiers, one 10 Hz job for all live missiles (at most 16).
- Probe counters: `at_launched`, `at_end_<fuse|impact_target|impact_world|impact_other|lost|life|vanished>`,
  `at_hits_/at_dmg_<missile|swep|smallarms>`, `at_kills_<missile|swep>`. Results: dev/docs/MATCHUPS.md.

## Why the bazooka did no vehicle damage, and the fix (combat-2, 2026-11-19)

Read from the staged pack (`addons_stage/acf3_sweps`, `weapon_acf_bazooka.lua`, `weapon_acf_base/sh_fire.lua`,
`acf_sweps/acf_adapter.lua`) and ACF-3 (`acf/missiles/missiles_sv.lua`, `acf/damage/permissions/permissions_sv.lua`):

- **Not the owner shim, ammo or permissions.** `PrimaryAttack` works for an NPC owner once `Inf.ShimOwner` is set: it
  fires the pack's real ACF missile (`ACF.Missiles.ShoulderFiredRocket.M6A3`, 60 mm HEAT, dumb, 82 m/s, contact fuze)
  via `Adapter.FireMissile` -> `ACF.Missiles.Create`/`Launch`. ACF's damage permission falls through to
  `Permissions.DefaultCanDamage` for a non-player attacker, the same path PB's working guided missile uses.
- **The cause is aim and trigger.** This pack version has no `NPCShoot_Primary` (the earlier note above was wrong; a fresh
  grep finds none), so the engine uses GMod's default and calls `PrimaryAttack` only while shooting at the NPC's
  `GetEnemy()`. An ACF contraption is a prop, never an NPC enemy, so the AI never fired at vehicles. And for an NPC
  `SWEP:ResolveAim()` returns `Owner:GetAimVector()`, i.e. toward its NPC enemy, so even a forced shot would miss.
- **Fix, without editing the pack** (`lua/pb/sv_infantry_swep.lua`): on first use PB replaces `ResolveAim` on that weapon
  instance with a wrapper that returns PB's angle while PB fires (`W.PB_AimAng`) and the original otherwise. PB then
  refills the 1-round clip, cancels a pending reload, and calls `PrimaryAttack` under `pcall`. The angle is the
  intercept lead at 82 m/s plus the drop `0.5 * sv_gravity * t^2` (ACF missile flight adds gravity each step,
  `acf/missiles/flight_sv.lua:91`); headless test: miss < 40 u against still and crossing targets. The launched
  `acf_missile` is tagged (sphere query at the muzzle) so its damage and kill reach the adaptive report.
- **Weapon choice is adaptive** (`PB.Adapt` context `w:<armor|light|air>`): `swep` (the pack's rocket) or `guided`
  (PB's guided SMAW or Stinger). Priors favour the pack's rocket against light vehicles and the guided missile against
  MBT/SPG; air is guided only (a dumb 82 m/s rocket cannot catch aircraft). Without the pack every launch is guided.

## Three launchers per AT soldier (combat-3, 2026-11-19)

AT soldiers now carry every installed pack launcher (`Inf.AT_LAUNCHERS`: `weapon_acf3r_smaw` 83 mm HEAA 208 m/s,
`weapon_acf_panzerschreck` 88 mm 110 m/s, `weapon_acf_bazooka` 60 mm 82 m/s; all share `weapon_acf_base` and the same
`Adapter.FireMissile` path). The base `PrimaryAttack` checks neither next-fire time nor deploy state, so PB fires the
chosen held launcher directly (`Inf.SwepOf(NPC, Class)`; `SelectWeapon` is only the look). Choice: `PB.Adapt` context
`l:<fast|slow>` by target ground speed. Warm-up spawns each launcher once. Results: dev/docs/MATCHUPS.md round 4.

## Anti-tank teams and tuning

Anti-tank soldiers are their own unit: **anti-tank teams** (`squad.Role = "at"`), bought separately from rifle squads.
Rifle squads carry no launchers (`pb_squad_mixed_at 1` brings back the older mixed squads, as well as the teams: one AT
soldier, then one or two once the enemy's vehicles are known). One number says how many soldiers carry launchers
(`Inf.ATCount`): spawn arms the first that many, and a mixed squad's first vehicle contact composes it once.

- **Buying** (`Inf.Plan`): a base buys an anti-tank team first, while it knows of enemy vehicles (its general's intel,
  else a hostile vehicle among the anti-armour targets) and has twice the price; otherwise a rifle squad. Each has its
  own cap. One squad every 8 s at most.
- **Duty:** a team hunts a lone hostile vehicle out to `pb_at_range` (rifle squads: 3000 u), else escorts like any squad.
- **Ammunition:** each launcher soldier carries `pb_at_ammo` missiles; with none left he takes up his squad's first
  weapon and fights as a rifleman (`Inf.DisarmAT`).

| Setting | Default | Meaning |
|---|---|---|
| `pb_at_squads_per_base` | 1 | anti-tank teams each base keeps alive (0 = none) |
| `pb_at_squad_size` | 2 | soldiers per team |
| `pb_at_launchers` | 1 | soldiers in a team who carry launchers; the rest guard them |
| `pb_at_squad_price` | 90 | points a team costs (a rifle squad costs 45) |
| `pb_at_ammo` | 3 | missiles per launcher soldier (0 = unlimited) |
| `pb_at_cooldown` | 12 | base seconds between launches from one soldier (adaptive cadence 0.6-1.6x) |
| `pb_at_range` | 6500 | launch range against armour (1.5x against light vehicles) |
| `pb_at_pen` | 400 | warhead: the ACF HEAT round whose penetration is nearest this (mm); chosen again when it changes |
| `pb_at_speed` | 1900 | missile speed (u/s); reach is this x 30 s |
| `pb_at_turn` | 35 | guidance turn rate (deg/s) |
| `pb_at_aim_error` | 1 | gunner aim error (deg): each missile is steered up to this far off the line to the target |
| `pb_squad_mixed_at` | 0 | 1 = rifle squads also mix in AT soldiers |

