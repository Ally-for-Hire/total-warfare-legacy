# PB soldiers (`lua/entities/pb_soldier.lua`)

`pb_infantry_engine 1` replaces HL2 engine NPCs (`npc_combine_s`, `npc_citizen`, `npc_metropolice`) with PB's own
NextBot soldier. Default stays 0 until the A/B below shows it is cheaper and fights as well.

Why: an HL2 NPC pays for engine schedules, sensing, squad slots and a relationship entry towards every other NPC, and
leaves a server-side physics ragdoll. A PB soldier runs a small PB brain:

- **Targets:** a 2 Hz scan of hostile PB soldiers, hostile PB vehicles and hostile players within its weapon's range (shotgun 900, pistol 1600, SMG 2600, AR2 4500, launcher 8000 u), nearest first;
  only the nearest 3 get a line-of-sight trace.
- **Movement:** the engine navmesh path follower (`Path("Follow")`), recomputed only when the squad brain changes the goal.
  Movement runs inside `BehaveUpdate` itself (no behaviour coroutine). The engine's `path:Update` costs about 20 us, so
  it runs every 0.2 s per soldier (staggered); between, the soldier steers at the point 150 u further along its path.
  Without a navmesh the soldier steers straight at its goal.
- **Closing in:** an engaged rifleman fighting infantry moves to 55% of its weapon's sight range before it settles;
  bullets between PB soldiers are scaled by `pb_infantry_damage` (default 2).
- **Fire:** hitscan bursts (`FireBullets`) per weapon table (SMG, AR2, shotgun, pistol), spread scaled by difficulty;
  a line trace before every burst refuses to fire through an ally or a friendly player.
- **Anti-armour:** always PB's guided missile (a NextBot cannot hold a SWEP); the AT system only needs `PB_AT`.
- **Death:** `OnNPCKilled` still runs (feed, aggro, team-kill counting); the corpse is client-side only and capped there.
- **Compatibility shim:** `SetLastPosition`, `SetSchedule`, `IsCurrentSchedule`, `GetEnemy`, `AddEntityRelationship`,
  `Disposition`, `Give`, `SelectWeapon`, `SetCurrentWeaponProficiency`, `GetActiveWeapon`: the squad brain, cover and
  AT code are unchanged.

A/B: `python dev/tools/swarm.py --maps gm_construct --war-start --seed 55 --infantry-engine 0|1` (runs abn / abb).

| run abn/abb (6 min, construct, seed 55, 12 soldiers) | HL2 NPCs | PB soldiers |
|---|---|---|
| server tick avg / samples > 100 ms / worst | 15.8 ms / 36 / 456 ms | 15.9 ms / 34 / 526 ms |
| shots at infantry, AT launches, missile damage | 167, 6, 363 | 928, 25, 5142 |
| vehicle kills | 0 | 2 |

At 12 soldiers the cost is the same (infantry is not where this server's spikes come from); PB soldiers fight far
better. The vehicle obstacle probe treated soldiers as walls (fixed: the probe ignores CONTENTS_MONSTER). Default stays
0 until a live session confirms the look and feel.

**Cost (2026-11-19).** A soldier thinks at its next scan (0.4-0.6 s) or its next shot, not every 0.05 s, so an idle
one costs about 2 thinks a second; `SetEnemy` pulls the next think to now. `BodyUpdate` plays movement from the
behaviour's own moving flag (no velocity Vector per bot per tick), and only while some human could see the soldier:
within 5000 u, or within 25000 u and inside a 60-degree half-angle cone around their aim (`PB.SoldierWatched`, checked
each scan; no trace). Engaged soldiers aim the weapon through the model's `aim_yaw`/`aim_pitch` pose parameters and run
or walk with the aiming activities, so the gun points where the bullets go. Bursts feed the distant war (dev/docs/AMBIENCE.md).
