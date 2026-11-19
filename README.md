# PB NPC Bases (ACF)

Persistent NPC faction bases for Garry's Mod + **ACF-3**. Each base spawns your ACF vehicles
(AdvDupe2 dupes driven by ACF's **All-In-One controller**), sends them out over the map's
navigation to **capture zones**, and fights every other hostile base and unaligned players.

## Requirements

- ACF-3 with the `acf_controller` (AIO) entity (built against the 2026 `dev` branch layout).
- Advanced Duplicator 2 (used to decode and paste vehicle dupes server-side).
- Wiremod (ACF dependency).

## Quick start

1. Install: put this folder in `garrysmod/addons/pb_npc_bases`.
2. Copy your vehicle dupes (`.txt` from `data/advdupe2/...`) into `garrysmod/data/pb_vehicles/`,
   or pick them straight from `data/advdupe2/` in the menu.
3. In game: `pb_menu` (or chat `!pb`, C-menu icon "PB Menu", Spawnmenu > Utilities > PB NPC Bases).
4. **Vehicles** tab -> *Add vehicle file...* -> pick a dupe -> *Test spawn + profile* (aim at open ground).
5. **Bases** tab -> *Spawn new base where I'm aiming*. Place a second base somewhere else.
   Different alliance numbers (or 0) = enemies; the same nonzero number = allies.
6. Zones are generated automatically between the bases. Watch them fight.

## Vehicle requirements (your dupes)

- An `acf_controller` linked to the baseplate (`acf_baseplate`), main gearbox, guns/racks and
  turrets - exactly as you would set it up for a player. PB does not need a seat.
- Legal crew. ACF's crew rules still apply: dead crew stop the vehicle; crewless lethals can't fire.
- Build "north" like ACF expects (baseplate forward = vehicle forward).
- Optional: a turret computer or FCS enabled on the controller - PB detects it and lets ACF do drop
  compensation (it lases automatically); otherwise PB computes lead, drop and own-motion itself.

## How it works

| Piece | What it does |
| --- | --- |
| `pb_base` | Faction HQ. Config in NetworkVars + dupe modifier; indestructible; safe radius. |
| `pb_zone` | Capture point (manual zones persist; auto zones regenerate). |
| Commander | Income (base + per zone), zone priorities, force assignment, picks the vehicle whose role/power best fits the job (light for far uncontested caps, heavy/TD vs armor, saves up for a better fit). |
| Unit brain | Drives the AIO through its own `ActionStates` (same as player keybinds): pathing, PWM brake-steer, stuck recovery, obstacle probes, hull angling, stop-to-shoot, ballistic lead/drop, settle-in aim error, weak-spot targeting (ammo/crew/engine), smoke on hits, retreat & recycle when hurt or dry. |
| Navigation | Navmesh if present, else the map's AI node graph (`maps/graphs/*.ain`), else a traced grid. Async A* with flank/avoid penalties. |
| Scheduler | Everything runs inside a per-tick budget (`pb_budget_ms`, default 2 ms), round-robin across units; long jobs are coroutines. One paste at a time, globally rate-limited. |

### Difficulty (per base)

| Tier | Aim | Reaction | Extras |
| --- | --- | --- | --- |
| 1 Recruit | wide, slow settle | 1.6 s | no retreat |
| 2 Regular | medium | 1.0 s | flanking paths |
| 3 Veteran | tight | 0.6 s | + hull angling, stop-to-shoot, weak-spot aim |
| 4 Ace | very tight, fast settle | 0.3 s | + income bonus |

## Persistence

Bases marked *Persistent* and all manual zones are saved to `data/pb_bases/maps/<map>.json`
and restored after map changes/restarts and after admin map cleanups - no perma-prop addon needed.
Base config also lives in NetworkVars and a duplicator modifier, so sandbox *Make Persistent* and
AdvDupe2 copies keep their settings; duplicate identities are detected and deduplicated.
The vehicle library is `data/pb_bases/vehicles.json`.

## Important behavior notes

- **Firing without a seated player:** ACF blocks lethal weapons unless a player is in the
  contraption. PB wraps only that one hook, only for entities it pasted (`pb_bypass_player_check`).
- **Safe zones:** inside its own base radius a PB vehicle cannot be damaged and does not fire
  (spawn protection; no spawn camping). Enemies path around hostile safe zones.
- Pastes are attributed to the base's placer (or an online admin) for ACF/AD2 permission checks,
  but never land in their undo list, cleanup list or entity limits. With nobody online, bases pause.
- Players cannot enter PB vehicle seats.

## Console

| Command / ConVar | |
| --- | --- |
| `pb_menu` | open the PB Menu |
| `pb_status` | perf + nav summary |
| `pb_nav_rebuild`, `pb_clear_units` | admin maintenance |
| `pb_enabled`, `pb_max_units`, `pb_spawn_interval`, `pb_budget_ms`, `pb_engage_range`, `pb_zone_count`, `pb_zone_radius`, `pb_capture_time`, `pb_spawn_exclusion`, `pb_players_hostile`, `pb_safe_zone`, `pb_wreck_time`, `pb_min_players`, `pb_menu_admin_only`, `pb_debug` | server settings (also in the menu) |
| `pb_hud`, `pb_hud_units` | client HUD toggles |

Hooks for other addons: `PB_NavReady`, `PB_ZoneCaptured(zone, base)`, `PB_ZoneLost(zone, oldBase)`,
`PB_UnitReady(unit)`, `PB_UnitDied(unit, killerUnit)`, `PB_UnitRecycled(unit)`, `PB_BaseChanged(base)`.

## Development

- `luajit tests/run_tests.lua` - headless tests for pathfinding (wall gap, shortest path, flank
  penalties), zone capture/contest/neutralize/ally rules, and exclusion-respecting zone generation.
- Status: statically checked (LuaJIT parse, global audit, GMod regression guard) and logic-tested;
  **not yet run in a live GMod session**. See "Known gaps" below.

### Known gaps / next steps

- Live in-game validation with real AIO dupes (steering gains, reach radius, and aim tolerances are
  first-pass values).
- `.ain` parsing follows the Source SDK 2013 v37 layout from memory of the format; verified only by
  bounds checks. Navmesh and grid sources do not depend on it.
- Pasting is synchronous (one vehicle per `pb_spawn_interval`); very large dupes still cause a short
  hitch at spawn time.
- Ammo type selection (AP vs HE) is left to whatever the crates feed.
