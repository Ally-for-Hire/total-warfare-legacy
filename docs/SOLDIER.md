# PB soldiers (`lua/entities/pb_soldier.lua`)

`pb_infantry_engine 1` replaces HL2 engine NPCs (`npc_combine_s`, `npc_citizen`, `npc_metropolice`) with PB's own
NextBot soldier. Default stays 0 until the A/B below shows it is cheaper and fights as well.

Why: an HL2 NPC pays for engine schedules, sensing, squad slots and a relationship entry towards every other NPC, and
leaves a server-side physics ragdoll. A PB soldier runs a small PB brain:

- **Targets:** a 2 Hz scan of hostile PB soldiers, hostile PB vehicles and hostile players within 3200 u, nearest first;
  only the nearest 3 get a line-of-sight trace.
- **Movement:** the engine navmesh path follower (`Path("Follow")`), recomputed only when the squad brain changes the goal.
- **Fire:** hitscan bursts (`FireBullets`) per weapon table (SMG, AR2, shotgun, pistol), spread scaled by difficulty;
  a line trace before every burst refuses to fire through an ally or a friendly player.
- **Anti-armour:** always PB's guided missile (a NextBot cannot hold a SWEP); the AT system only needs `PB_AT`.
- **Death:** `OnNPCKilled` still runs (feed, aggro, team-kill counting); the corpse is client-side only and capped there.
- **Compatibility shim:** `SetLastPosition`, `SetSchedule`, `IsCurrentSchedule`, `GetEnemy`, `AddEntityRelationship`,
  `Disposition`, `Give`, `SelectWeapon`, `SetCurrentWeaponProficiency`, `GetActiveWeapon`: the squad brain, cover and
  AT code are unchanged.

A/B: `python tools/swarm.py --maps gm_construct --war-start --seed 55 --infantry-engine 0|1` (runs abn / abb).
