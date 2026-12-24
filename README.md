# Total Warfare

*Formerly PB NPC Bases: the names `pb_*` became `tw_*`.*

Faction-versus-faction wars on any map, fought by our own infantry engine (Half-Life 2 looks) and, when installed,
**ACF-3** vehicles. Factions are data files; every roster entry keeps a ledger of results and its price follows them, so the war
shows whose equipment is best. Extending: `dev/docs/EXTENDING.md`.

Persistent NPC faction bases for Garry's Mod + **ACF-3**. Each base fields the **public vehicles that
ship with ACF-3** (`ACF-3/data_static/acf_public_dupes`, the same set as ACF's Community Dupe Browser),
drives them through ACF's **All-In-One controller**, sends them over the map's navigation to
**take the map's territory** region by region, and fights every other hostile base (players only once they attack it).

Paths under `dev/` (docs, tests, tools) are in the source repository only; the packaged mod ships without them.

## Requirements

- None. Our soldiers fight with no other addon. ACF-3 with the `acf_controller` (AIO) entity (built against the 2026 `dev`
  branch layout) adds the vehicles and is the best-supported provider.
- Optional: ACF-3-SWEPs (ACF-Team) gives infantry ACF anti-armour launchers. Without it the HL2 RPG fires TW's guided
  ACF missiles instead.
- Wiremod (ACF dependency); Primitive, prop2mesh and Tank Track Tool (the bundled vehicles are built of their parts:
  `primitive_*`, `sent_prop2mesh`, `sent_tanktracks_auto`). A part the server cannot make is skipped and the Alerts list
  names it.
- Advanced Duplicator 2 is optional: TW decodes and pastes dupes itself. Only `tw_enlist` ("Enlist my design") uses
  AdvDupe2, to copy your vehicle. Vehicle chips are stripped (suspension chips excepted; the AIO drives the rest).

## Quick start

1. Install: put this folder in `garrysmod/addons/total_warfare`.
2. In game hold Q and open **Tools > Construction > Total Warfare** (also: a TW base's Use key, or console `tw_menu`).
3. Pick a side under **Throw in** and click the ground: its base and army come in there. Do it again with another side and
   the war is on. **As a splinter group** splits men off the nearest side instead. Right click joins the side of the base
   you aim at, reload removes that base.

   | Side | How it usually comes |
   | --- | --- |
   | Zombies | in headcrab canisters, anywhere between the bases |
   | Antlions | out of the ground, round their base and later under the front; the holes stay open |
   | Combine, OPFOR, BLUFOR | marching in from out of sight, in a column |
   | Civil Protection | from out of sight on the enemy's flank |
   | Rebels | out of the woodwork, in pairs, all over the map |

   That is only the usual. Every side is drawn from three parts, and each is left to chance or picked under **Throw in**:
   how it comes; where more of its men come from (it just brings more, the dead around it, being spread thin and wide,
   the ground it holds); and what it is like (steals vehicles, splits when losing, never falls back, hoards and then
   strikes at once). A side has a number of men (`tw_side_men`, 40 before its parts add or take some; the menu shows how
   many are left). Weak parts bring more of them, a side of poor fighters brings more than one of good ones, and whoever
   comes second brings what the enemy already here takes. Nothing else evens the sides.

   Whoever stands by a hole in the ground with no enemy near can come up through it, on any side. Blow it up to shut it.

   **How long** a side lasts is yours too. Quick: until its men run out; what brings more of them runs dry as well. Long:
   three times the men, more of them on the way, and a base that takes four times the beating. Endless: men keep coming,
   and when its base falls somebody else moves in, until you remove the bases. A base with nobody left, no crew and no player on its side goes up a minute later.
4. Or pick a war preset. TW places the sides, names, colours and vehicles, lays the territory and switches on what the
   preset needs (the living world, the Rival, drama):

   | Preset | The war |
   | --- | --- |
   | Invasion | The Rebels hold the map; the Combine land at its edge or a corner with more money and income. |
   | Rebellion | The Rebels against The Splinter, whose camp is hidden until someone comes near it and whose squads steal vehicles left standing unguarded. |
   | Occupation | The Combine hold the map and escalate in three steps (income and supply) as they lose ground; a weak resistance with little income. |
   | Uprising | The Combine and Civil Protection, allied, against the people. |
   | Pitched Battle | Two equal armies. |
   | Outbreak | Zombies, Rebels and Combine, each for itself. |
   | Antlion Hive | Antlions against the Rebels. |

   Nobody shoots you until you attack them. Attacking makes that army (and its allies) hostile: a minute per kill,
   more each time you attack again soon after it ends, up to 5 minutes. During a war the page shows **Watch Battle**,
   each side with **Go there** and **Join**, and **Fight for the side that needs help**. Anything that stops the war
   shows up there as one sentence with a fix button.

   **You win by destroying the enemy's bases.** A base is the console under the tall flag. Shoot it, shell it or stick a
   satchel charge on it (`tw_satchel`); its army does the same to yours, and enemies left alone in a base's yard take it
   apart. The flag sinks down its pole as the base is broken; near the end it smokes, then burns. When it is destroyed
   that side withdraws and leaves the map, and the last side standing wins. `tw_base_health` sets how much damage a base
   takes (3000; 0 = none can be destroyed). Bases you placed by hand can be destroyed too; they stand again when the map
   next loads. After a win the page offers the next war (after an Invasion the Rebels won: the Rebellion).

   Sitting still in a vehicle of your side's, a nearby squad sometimes climbs on, rides with you for a few minutes and points out enemies (a hand signal
   and a call: which way, how far).
5. **AI skill** has three dials, 1 to 4: Aim (how wide every side misses), Detection speed (how long a crew takes from
   seeing a target to firing) and Rival speed (how long the Rival studies your vehicle). **Settings** has the
   performance level (1 to 3) and **Show debug settings**, which adds every setting and the Systems read-outs as pages.
6. Something looks wrong? Type `tw_debug` in the server console (status in one screen), or see `dev/docs/DEBUGGING.md`
   (symptom -> command; `tw_debug_unit look` explains in one sentence why the vehicle you look at is not moving or shooting).

## What stays out of your way

By default Total Warfare does nothing until you start a war, and then only the war runs: two sides field vehicles and
squads and fight over the map's ground. It does not start wars by itself, hunt you (soldiers leave you alone until you
attack a side), draw on your screen, bind keys, take over the death camera or scoreboard, hang text in
the world or write in your chat. Its models load with the map, behind the loading screen, so nothing stalls once you are
playing. Everything below is off and one setting away (with Show debug settings on, also in the menu); a war preset switches on what its war needs:

| Extra | Turn on |
| --- | --- |
| Soldiers shoot unaligned players on sight / hunt them | `tw_player_role 1` / `2` |
| The Rival: the enemy studies your war vehicle and sends a hunter for it | `tw_rival 1` |
| The living world: chronicle, hulks, director, banter, settlements, supply drops | the Living world dial (`tw_living_world 50`) |
| Wounded and dying soldiers, routs, staged scenes | `tw_drama 1` |
| Your side's radio, heard | `tw_radio 1` |
| Battle cam while dead; middle mouse spots enemies | `tw_battlecam_dead 1`; `tw_spot_key 109` |
| Background jobs printed to the console | `tw_task_popups 1` |

## Vehicles and types

Vehicles are an ACF-3 extra. With ACF-3 installed, factions field the public vehicles it ships, exactly as their builders
made them, and any packs you give them. Which ones is each faction's roster (`lua/tw/sh_factions.lua`,
`lua/tw/sv_acf_clans.lua`). Every vehicle flies its side's flag.

Ordinary hits count on them too. A war soldier's bullet, a creature's claw or your own HL2 gun strikes a war vehicle as a
small ACF round: armour stops it, an open truck does not. Creatures leave alone what they cannot get through. Vehicles
outside the war are hurt this way only by war soldiers.

The library is built from each ACF pack's own index (`pack.json`, or `pack.txt` in older ACF). TW uses
ACF's own type names, and each type fights differently:

| ACF type | Behavior |
| --- | --- |
| MBT | front line; stop-to-shoot; angles its hull 25 deg to threats; sent to take contested ground |
| LT (Light Tank) | fast capturer; shoots on the move; wide flanking routes |
| IFV | capturer/support; shoots on the move; slight hull angle |
| SPG | stops and fires from standoff (> 2500 u); sent to hold its side's ground against armor |
| AA | escort/support role against ground targets |
| Transport | cheapest fast capturer of empty ground; widest flanks |

Aircraft (ACF type "Fighter", mobility "Aircraft") are listed but disabled: the TW brain drives
ground vehicles only. Prices come from ACF cost (pack metadata until a live profile replaces it).
Any entry's type can be overridden in the menu. ACF's metadata is used as published: for example
the Norinco pack currently lists AA-35 and SPG-170 as `IFV` with the same cost/weight as IFV-10030.

Extra dupes from `data/` (e.g. `data/tw_vehicles/`) can still be added; they need:

- An `acf_controller` linked to the baseplate (`acf_baseplate`), main gearbox, guns/racks and
  turrets - exactly as you would set it up for a player. TW does not need a seat.
- Legal crew. ACF's crew rules still apply: dead crew stop the vehicle; crewless lethals can't fire.
- Build "north" like ACF expects (baseplate forward = vehicle forward).
- Optional: a turret computer or FCS enabled on the controller - TW detects it and lets ACF do drop
  compensation (it lases automatically); otherwise TW computes lead, drop and own-motion itself.

## The Rival

Drive an ACF war vehicle into the fight and the other side studies it: the armour its units can see, your guns, speed and
crew. It then sends what beats your weakest face, the cheapest of its own vehicles whose gun does or a missile team, out of
your sight, and hunts you with it. Beat the hunter and the next one is worse. It knows a vehicle's gun once one of that kind
has been fielded on the server. On with `tw_rival 1`, and in the presets that need it.

## How it works

| Piece | What it does |
| --- | --- |
| `tw_base` | Faction HQ. Config in NetworkVars + dupe modifier; indestructible; safe radius. |
| Territory | The map is laid in cells over its navigation; a side takes a cell by standing in it with no enemy there. Cells group into named 3 x 3 regions ("C2") the generals fight over; now and then a general launches an announced assault on one. |
| Commander | Income (base + its share of the map), region priorities, force assignment, picks the vehicle whose ACF type and power best fit the job (LT/Transport for empty ground, MBT to take contested ground, SPG to hold against armor, IFV otherwise; saves up for a better fit). |
| Unit brain | Drives the AIO through its own `ActionStates` (same as player keybinds): pathing, PWM brake-steer, stuck recovery, obstacle probes, hull angling, stop-to-shoot, ballistic lead/drop, settle-in aim error, weak-spot targeting (ammo/crew/engine), smoke on hits, retreat & recycle when hurt or dry. |
| Navigation | Navmesh if present, else the map's AI node graph (`maps/graphs/*.ain`), else a traced grid. Async A* with flank/avoid penalties. |
| Timing | Plain GMod timers and hooks: vehicles step on three timers (drive 15 Hz, aim and fire 10 Hz, sense and orders 2 Hz), every other system on its own timer; long work (navigation builds) is a coroutine on its own `Tick` hook. One paste at a time, globally rate-limited. |

### Skill

Every side fights at the skill the three AI skill dials set (`tw_skill_aim`, `tw_skill_detect`, `tw_skill_rival`, each
1-4, default 4 = full). There is no automatic difficulty and no comeback income: a side that is behind has to out-think
the one ahead.

## Persistence

Bases marked *Persistent* are saved to `data/tw_bases/maps/<map>.json`
and restored after map changes/restarts and after admin map cleanups - no perma-prop addon needed.
Base config also lives in NetworkVars and a duplicator modifier, so sandbox *Make Persistent* and
AdvDupe2 copies keep their settings; duplicate identities are detected and deduplicated.
The vehicle library (per-entry enable, type/price overrides, live profiles) is `data/tw_bases/vehicles.json`;
bundled entries refresh from ACF's packs on every map load.

## What TW changes outside itself

TW edits no other addon's files and sends nothing off the server (no HTTP, no code run from strings, no Lua pushed to
clients). At run time it replaces five functions it does not own, each only as far as its own owner-less AI vehicles
need, each restored when the server shuts down. `tw_compat_patches 0` removes all five within 15 seconds and
keeps them off (TW vehicles may then fail to spawn under prop protection, take no damage, or hold their fire).

| What | Why | Scope |
| --- | --- | --- |
| `ACF.Ballistics.PenetrateMapEntity` | An endless loop in ACF-3 froze the server when a shell's back trace hit the world. | Same code with a 32-try limit; installed only when ACF's function is the exact known version. |
| `Entity:CPPISetOwner` | Prop protection threw on ACF parts spawned with no owner, deleting the part. | Calls with a valid player pass straight through; an owner-less call that throws is retried with the world as owner. |
| `ACF.Ballistics.GetImpactType` | ACF treats owner-less props as map geometry, so TW vehicles took no damage. | Changes the answer only for TW's own vehicle parts. |
| `ACF.GenerateLuaSeat` | ACF asks the owner for a seat limit; an owner that is not a player threw an error. | Returns no seat when the owner is not a player; a real player's call is ACF's own. |
| ACF's `ACF_CheckPlayerContraptionLethals` hook | ACF blocks lethal weapons with no player seated. | Only for entities TW pasted, only with `tw_bypass_player_check 1`. |

TW writes only under `data/tw_bases/` (saves, vehicle library, the debug recorder's files), `data/tw/`
(navigation cache, learned choices) and `data/tw_vehicles/enlisted/` (designs players enlist).

## Important behavior notes

- **Firing without a seated player:** ACF blocks lethal weapons unless a player is in the
  contraption. TW wraps only that one hook, only for entities it pasted (`tw_bypass_player_check`).
- **Supply depots:** park within 600 units of a base you are not at war with (the crates by its HQ), or at the heart of a region that
  base holds and nobody is contesting, to be repaired, rearmed and refuelled for free (TW vehicles out of ammo use the nearest one too); not while under fire (`tw_resupply`, `tw_resupply_radius`).
- **Spawn protection:** a TW vehicle or soldier that just spawned inside its own base radius cannot be damaged and
  does not fire for `tw_safe_zone_time` seconds (default 20) or until it first leaves; after that it can be hurt
  anywhere, including at home. Enemies path around hostile safe zones. No spawn camping: TW vehicles and soldiers only
  shoot at an enemy still inside its own base while that enemy is fighting, and generals never send a hunt into an
  enemy base.
- TW's vehicles belong to no player (world-owned): they never land in anyone's undo list, cleanup list or entity
  limits, and TW keeps no record of who placed a base. Bases build vehicles only while `tw_min_players` players
  (default 1) are connected.
- Players cannot enter TW vehicle seats.

## Console

| Command / ConVar | |
| --- | --- |
| `tw_menu [area]` | open the Total Warfare tool (areas: war; with `tw_menu_debug 1` also settings, systems) |
| `tw_status` | perf + nav summary |
| `tw_nav_rebuild`, `tw_clear_units` | admin maintenance |
| `tw_enabled`, `tw_max_units`, `tw_spawn_interval`, `tw_engage_range`, `tw_spawn_exclusion`, `tw_safe_zone`, `tw_safe_zone_time`, `tw_wreck_time`, `tw_min_players`, `tw_menu_admin_only`, `tw_debug_draw`, `tw_render_trim` | server settings (also in the menu). GMod's own Ignore Players (`ai_ignoreplayers`) and notarget are honoured too |
| `tw_hud`, `tw_hud_intel` | client: the war's console lines, the generals' banter in the console. TW draws no HUD and no text in the world |
| `tw_squads_per_base`, `tw_squad_size`, `tw_max_npcs` | infantry load (defaults 3, 4, 24) |
| everything else | every convar, command and hook, generated from the source: [`dev/docs/REFERENCE.md`](dev/docs/REFERENCE.md) |

Who may do what: `tw_menu_admin_only 0` lets every player edit bases, vehicles and the war's rules. Removing or
despawning things, ending a war, rebuilding navigation and changing performance, debug or maintenance settings (and
`tw_menu_admin_only` itself) always need an admin or the listen host (CAMI privilege "TW Destructive"); debug and live tools need a superadmin or the host ("TW Debug").

Hooks for other addons: `TW_NavReady`, `TW_RegionTaken(region, base)`, `TW_RegionLost(region, oldBase)`,
`TW_AssaultLaunched(base, region)`, `TW_AssaultEnded(base, region, taken)`,
`TW_UnitReady(unit)`, `TW_UnitDied(unit, killerUnit)`, `TW_UnitRecycled(unit)`, `TW_BaseChanged(base)`.

## Development

- `python dev/tools/check.py` is the gate a change must pass, about 15 seconds: Lua compile, headless tests, message fuzz, a
  headless war with injected faults, static checks and the ship layout (`--gma` also builds the Workshop package).

### Known gaps

- Single server ticks of 0.3-0.7 s when a model loads for the first time.
- Steering gains, reach radius and aim tolerances are first-pass values.
- `.ain` parsing follows the Source SDK 2013 v37 layout from memory of the format; verified only by
  bounds checks. Navmesh and grid sources do not depend on it.
- Ammo type selection (AP vs HE) is left to whatever the crates feed.

## Notes for this build

- **ACF-3:** use the `dev` branch (or newer). Dupes saved on `dev` keep their links in `ACF_UserData`; `master` drops
  them on paste. TW reads controller links in both formats (`lua/tw/sv_acf_compat.lua`).
- **Translations:** in-game text comes from `resource/localization/<language>/tw_total_warfare.properties` (English included);
  copy the English file to your language's folder and translate it (world text, tactic words and the TW Menu; the file is
  generated by `dev/tools/l10n.py`).
- **For developers:** `dev/docs/ARCHITECTURE.md` (how the parts fit together), `dev/docs/EXTENDING.md` (hooks, tasks,
  behaviours, settings, text, infantry kinds) and `dev/docs/REFERENCE.md` (every convar, command, hook and file, generated
  from the source).
- **Live testing in your own game:** `dev/tools/live.py` and `tw_live_report` (dev/docs/LIVE.md): reports, lag and render
  profiles, paste watch with ACF autotest, ownership dumps.
- **Brains:** every vehicle and squad decision is a bounded attempt with a tool set, recorded per vehicle type and
  saved per map. **Vehicle lanes:** TW's own vehicle routing. **Soldiers:**
  TW's NextBot soldiers by default; `tw_infantry_engine 0` uses HL2 engine NPCs.
- **Escort:** with a side joined, "Call or dismiss an infantry escort" in TW Command > Tuning (or `tw_request_escort`) brings
  your side's best squad nearby (veteran squads first) to follow you.
- **Insert AI:** aim at your own ACF vehicle (AIO controller linked) and press "Give the vehicle I'm aiming at to my
  side's AI" in TW Command > Tuning (or `tw_ai_insert`); get in or `tw_ai_recall` to take it back. TW never deletes it.
- **Mines:** "Bury a mine where I aim" (or `tw_mine`): an anti-tank mine for your side, 10 supply, 4 each.
- **Satchel charges:** "Plant a charge on the enemy vehicle I touch" (or `tw_satchel`): on foot against a hostile vehicle
  or base, 8 supply, one per 30 s; it goes off 5 s later. A charge on your own vehicle: get out and press Use on it to tear it off.
- **Enlist your design:** same aim, "Enlist my design" (or `tw_enlist`): a copy joins the vehicle library and every base
  builds it for the war (needs AdvDupe2 on the server; 3 designs per player, the newest replaces the oldest).
- **Weighing little:** stuck vehicles nobody can see are carried on to the next clear spot of their
  route (`tw_unseen_rescue`) instead of re-pasted, calm
  turrets and idle soldiers think rarely. **Distant war:** far battles are heard (sound-delayed,
  directional) and glimpsed; `tw_ambience 0` turns it off.

## Licence

TW NPC Bases is released under the MIT License (`LICENSE`). Third-party credits (ACF-3, MIT; AdvDupe2, Apache 2.0) are
in `NOTICE.md`; the full licence texts ship with the code in `lua/tw/licenses.lua`.
