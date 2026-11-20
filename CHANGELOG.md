# Changelog

## Unreleased (after 0.1.0)

### Weighs less
- Parked vehicles go dormant: frozen, engines and turrets off, one look around a second; they wake on orders, targets,
  hits or being moved (`pb_unit_sleep`).
- Calm turrets are switched off after resting (ACF slewed every active turret every tick); turrets aim at 2 Hz when
  there is nothing to fight; the gun handler only runs while firing; health is kept by events.
- One spatial grid for every "who is near" question (vehicle and soldier sensing, the friendly-fire check, zone
  capture): linear in army size, measured by `tools/bench`.
- Soldiers think only when they have something to do, and are not animated when no player is near.
- Load governor: PB fields fewer vehicles and soldiers while the server is lagging and more when it recovers
  (`pb_governor`).
- Stuck vehicles nobody can see are carried on along their route instead of being deleted and pasted again.
- The first infantry squad of a war no longer freezes the server for over a second: PB soldiers are warmed up at map
  start too (live: the first squad's spawn tick went from 1229 ms to under 30 ms).
- Target choice traces only the candidates that could still win (about half the line-of-sight traces in a firefight).
- Vehicles parked in a hold and already facing the enemy steer 5 instead of 15 times a second until they need to turn.
- Vehicles far from every player, with nothing to fight, also run their turret and gun bookkeeping 2.5 instead of 10
  times a second (a new target switches them back at once).
- Vehicles far from every player steer less often while they are on course (5 instead of 15 times a second); any
  real turn, contact or obstacle brings back the fine steering at once.
- Ghost travel (off by default, `pb_ghost_travel 1`): unseen vehicles ride their route frozen.
- Measured, not guessed: `docs/MODEL.md` (the problem written down, lower bounds per feature), `docs/BENCH.md`,
  `docs/PERF.md`, and live probes (`pb_live_report alloc / gc / gcspy / hitches / calib / war`).

### Looks and sounds better
- The distant war: far gunfire, vehicle deaths and firefights flash on the horizon and are heard after the real sound
  delay, from the right direction (`pb_ambience`).
- Capture stingers: your side taking or losing a zone plays a short radio cue (`pb_stingers`).
- Your side's radio: contact, unit down and displacing calls, only to your side's players (`pb_radio`).
- Aggro countdown: factions hostile to you, and for how long, on the HUD.
- PB missiles have a model; PB vehicles with a visual mesh are drawn once, small parts culled at distance.

### Fights smarter
- Ping an objective: the zone you aim at is worth 2.5x to your side's general for 2 minutes (`pb_ping`, PB menu).
- Request an escort: the nearest friendly infantry squad comes and follows you (PB menu, `pb_request_escort`; again to dismiss).
- Insert AI: give your own ACF vehicle (with an AIO controller) to your side's AI; get in or recall to take it back (PB menu, `pb_ai_insert`, `pb_ai_recall`). PB never deletes it.
- A vehicle hit three times by something it cannot see pops smoke and relocates sideways out of that gun's lane.
- Bounding overwatch: near the enemy, vehicles advancing on one objective take turns, half moving while half covers.
- Formations: an attack goes in as a wedge with its heaviest vehicle at the point.
- Scouting: while an attack gathers, a light tank watches the objective from 2500 u out, so the general knows what is
  there before it commits.
- Armour backs up its infantry: vehicles prefer whatever their own soldiers are fighting right now.
- Infantry screen armour in close terrain: in streets and woods, a squad escorting an advancing tank walks ahead of
  it to find the rocket team first, and drops back behind the hull once shooting starts.
- Fire support: artillery (SPGs) in an attack wave stays back on the friendly side of the objective and shells it
  while the tanks go in, instead of driving into the zone with them.
- HUD text can be translated: `resource/localization/en/pb_npc_bases.properties` holds the English phrases (HUD lines,
  tactic words); copy it to another language folder and translate the right-hand side.
- HUD size (menu slider, `pb_hud_scale` 0.75 - 2): PB's HUD text and zone markers scale together.
- Colour-blind safe HUD colours (menu: "Colour-blind safe faction colours", `pb_hud_colorblind 1`): factions are drawn
  from the Okabe-Ito palette, which stays apart under red-green and blue-yellow colour blindness.
- Tactics labels (menu: "Label each vehicle's tactic", `pb_hud_tactics 1`): every vehicle marker says what it is
  doing: engaging, overwatch, bounding, hull-down, breaking contact, staging, assault, evading, stuck...
- Hull-down: a vehicle holding ground with a known threat moves to a nearby spot where its gun clears a crest and its
  hull does not (Regular and up; a few traces a half-second while it searches, none once found).
- Vehicles watch where their side last saw the enemy: turrets face known contacts before they appear.
- Zones are contested only by comparable power: one soldier no longer freezes a zone four tanks hold.
- Hunting squads are leashed to where the hunt began: a vehicle backing away cannot drag them across the map.

### Fixed
- PB tanks took no damage from anyone (ACF treated their owner-less parts as world on impact).
- War bases were placed under the map on some maps, and not where the player aimed.
- Vehicles drove into water, spawned into it, and rebought types that never moved.
- Tanks pasted on ACF dev lost their links; PB reads both ACF link formats.
- Prop protection (Nadmod) deleting owner-less parts; the paste fallback freezing the server.
- Steering oversteer and input spam; vehicles that cannot reverse; endless retry loops (bounded attempts with learned
  tools per vehicle type, saved per map).
- Corpses piling up; soldiers' weapons and animations.
- Save files are validated on load: a damaged file is set aside, never crashes or hangs the server.

### Server owners
- Non-admins cannot toolgun, use properties, gravity-gun or unfreeze PB vehicles, soldiers, bases or zones.
- Stalemates: a general that fails to take an objective tries a different one instead of feeding waves into it.
- Players in noclip, spectating or in god mode no longer hold or contest capture zones.
- Body-shielding: a friendly player standing in a vehicle's line of fire makes it hold fire for 4 s, then move
  sideways for a new angle (it never shoots through you, and it no longer waits forever).
- Waiting out the hostility timer and attacking again no longer starts from scratch: each repeat within 10 minutes
  adds a minute (still capped by `pb_aggro_max`); 10 friendly minutes clear the record.
- If errors keep escaping PB's tick, PB pauses itself for a minute (longer if it keeps happening), says why, and
  resumes by itself. Nothing is removed; it never shuts down for good.
- A PB background task that keeps erroring is switched off for 30 s (doubling up to 10 minutes) and retried by
  itself, with one console line per trip instead of a stack every run, and a note in the PB Menu while it is off.
- Props boxing a base in: the PB Menu's problem list names the base, how many player props sit in its spawn area and
  whose they are, with an admin button that removes exactly those props. PB never shoots or deletes them on its own.
- Renamed: the debug overlay convar is now `pb_debug_draw` (`pb_debug` is the debug status command; the two names
  clashed). Every convar, command and hook is listed in `docs/REFERENCE.md`, generated from the source.
- `docs/ARCHITECTURE.md` for developers; `docs/REFERENCE.md` also lists every file with its purpose.
- `python tools/check.py --gma`: compile, tests, regression guard, addon.json and a Workshop package build in one go.
