# Things, first module: ACF

**Owner, 2026-12-06 22:51: ACF is an optional module** (`dev/VISION.md`, "No dependencies"). Everything below applies
when ACF is installed; without it the same war runs on TW's own body sheets and plain GMod physics
(`dev/PLAN_PROTOTYPE.md` section 1c).

Owner, 2026-12-06: "I want to add a ton of amazingly well implemented additions and modules, starting with my
personal niche ACF. I want as many mods to work and be beautifully used exactly as the authors intended."
`dev/VISION.md` ("Things other people built") is the idea; this page is the first module under it.

## What ACF gives us

Read from ACF-3 upstream, branch dev, commit 924fb77 (2026-12-06). The owner's installed copy may be older, so every
function and hook below is checked for existence at run time before it is relied on (the Guard already does this).

| ACF offers | Where | Total Warfare today |
| --- | --- | --- |
| Crew as entities: Loader, Gunner, Driver, Commander, Pilot. Each has an efficiency from its seat model, the space around it, G-force, health and focus. There is no skill input. | `entities/acf_crew`, `acf/entities/crew_types` | Counts crew and ammo as a vehicle's vitals (`sv_unit_health.lua`, `sv_unit_sense.lua`). No identity. |
| One damage door: `ACF.Damage.dealDamage`, which sorts a target into Prop, Vehicle or Squishy (`ACF.Check`) and runs `ACF_PreDamageEntity`, `ACF_OnDamageEntity`, `ACF_PostDamageEntity`. | `acf/damage/damage_sv.lua` | Uses Pre (safe zones) and On (attribution, hulks, heavy hits on soldiers). |
| Its own kill record: `ACF.RecordKill` fires `ACF_OnKillLogged` with attacker, victim, both costs and the weapon class. It records only when the victim is a player (his death, or the loss of a contraption he owns), so a fight between two AI vehicles never reaches it. | `acf/combat/kill_log_sv.lua`, `kill_feed_vehicle_sv.lua`, `kill_player_sv.lua` | Not used. TW keeps its own death lines, with the last inflictor read from the contraption. |
| A supply entity that, within `ACF.SupplyDistance` (300 u), refills ammunition crates and fuel tanks and revives crew. | `entities/acf_supply` | Not used. TW rearms by its own counters (`sv_resupply.lua`). |
| An all-in-one controller, baseplates typed GroundVehicle or Aircraft, autoloaders, ground loaders, racks, missiles, radar, IRST, turrets, water jets. | `entities/acf_*` | Uses the controller, guns and racks. The rest is unaudited. |
| A firing rule: a weapon fires only with a player seated in its contraption and a living crew (`ACF_PreFireWeapon`). | `acf/combat/require_player_in_contraption_sv.lua`, `block_crewless_lethals.lua` | Replaces the seated-player check through the patch registry (`sv_acf_damage.lua`, `sv_patches.lua`). |

## Steps

Each is small, reads the named ACF file first, and is judged by the one-minute test: would a watcher see it?

1. **One event format for every death** (who, with what, where, at what cost). AI against AI is fed by the
   attribution, cook-off and hulk memory TW already has; a player's death or the loss of his own build is fed by
   `ACF_OnKillLogged`, which is the only case ACF records. Place names and reputations come from these events.
2. **Souls as crews.** A vehicle's Commander is a soul (the ace); the other crew are bodies. A soul's skill shows in
   TW's own decisions (how fast it reacts, how well it leads a target, which target it picks, whether it fights
   hull-down), never by writing ACF's efficiency numbers. When the Commander dies the soul's life ends and the
   chronicle says so. First read what crew `sv_kit.lua` builds into a vehicle today.
3. **Supply that travels.** A supply vehicle carries an `acf_supply` and drives to units that need it; ACF does the
   refilling and the crew revival itself. TW's abstract rearm stays only as the fallback for a contraption with no
   route.
4. **Wrecks are things.** A hulk can be towed home and its worth returned, or left to mark the place.
5. **Half-Life machines with component sheets** (`dev/PLAN_HL2.md` step E3), resolved in ACF's Pre and On damage
   hooks. First read how `ACF.Check` sorts an NPC (`acf/core/validation_sv.lua`).
6. **The whole toolbox.** Audit which ACF entity classes TW's designer never uses (radar, IRST, missiles, autoloaders,
   water jets, aircraft baseplates) and give each a unit kind that uses it the way its author documents.
7. **Players' own builds.** A build handed to the AI (`tw_ai_insert`) gets a soul, and what a player does in his own
   build enters the chronicle under his name.

## The one place we cannot use the front door

ACF means a human to be in the seat before a gun fires. An AI war has nobody to seat, so TW replaces that one check.
This is the only ACF function TW replaces; it stays in the patch registry, named, restorable and off with
`tw_compat_patches 0`. The clean fix is upstream: a documented hook that lets a server mark a contraption as crewed
by AI. Until ACF has one, the patch is the honest exception to "use every thing as its maker meant".
