# Ways: the soldiers' own map of the world

Soldiers do not need a navmesh. Ways is built from the map's geometry and lets a soldier go everywhere a person could:
every storey of a building, roofs, balconies, over walls, across gaps between roofs, up ladders, through doors and glass.
The navmesh (and straight steering) remains only as the fallback for whatever Ways cannot route.

## Files

| File | Holds |
| --- | --- |
| `lua/tw/sv_ways.lua` | the graph: floor scan, move classification, flood build, the engine World |
| `lua/tw/sv_ways_path.lua` | build job, disk cache, nearest node, A*, request queue, `tw_ways_*` commands |
| `lua/tw/sv_ways_far.lua` | regions: which parts of the map a route crosses, picked before floors are searched |
| `lua/tw/sv_ways_follow.lua` | a soldier walking a path: steering, jumps, climbs, doors and glass |
| `lua/entities/tw_soldier.lua` | `BehaveUpdate` asks `TW.Ways.Follow` first |
| `dev/tests/ways_test.lua` | headless checks on a world made of boxes |

## How it is built

1. **Seeds:** player spawns, bases, a spread of the squads' nav nodes (`TW.Nav`), and the players.
   The build waits for the squads' nav (`TW_NavReady`, or up to `W.NAV_WAITS` retries 15 s apart): from spawns
   alone the flood stays in their room (gm_genesis: 135 floors), and that graph would be cached.
2. **Floors:** a lattice (spacing 48-112 u from the map's size, `W.SpacingFor`). Each column is traced downward again and
   again, restarting just under each surface found, so a building yields its roof, its storeys and the ground under it.
   A floor is kept when a crouched soldier fits on it (`W.HEAD`), tested from a step up: tested at his feet, any slope over
   about 9 degrees was refused.
3. **Moves** between floors of neighbouring columns (`W.Classify`):

   | Move | When | Back |
   | --- | --- | --- |
   | walk | rise within a step or a stair grade, body sweeps clear, no hole between | walk |
   | mantle | up to `W.MANTLE_MAX` (84 u), clear up the wall and over | drop |
   | ladder | up to `W.LADDER_MAX` (480 u), a `CONTENTS_LADDER` surface between | ladder |
   | drop | down to `W.DROP_MAX` (260 u), clear over the edge and down | (mantle when low) |
   | gap | from an edge over columns with no floor near its height, to a floor up to `W.GAP_MAX` (170 u) away | gap |

4. **Flood:** breadth-first from the seeds, so only floors a soldier can reach are kept. The whole map is taken
   in: `W.NODES_MAX` (200000) is a guard, and the largest map measured holds 137,000 floors (about 70 MB).
5. The build runs as the `ways_build` job (2 ms a tick) and is written to `data/tw_bases/ways/<map>.txt`, stamped with
   the map file's size; a changed map or a malformed file is rebuilt (`W.Decode` bounds every number). A copy of the
   version before (`W.VERSION_USED`) still routes while the map is flooded again behind it (`W.Old`).

## How it is used

`TW.Ways.Request(from, to, callback)` queues an A* (`ways_path` job). Moves cost their length plus a fixed price and a
height price (`W.COST`, `W.RISE_COST`): a soldier walks when walking is close, and climbs or jumps when it saves real
distance. Results are shared for `W.CACHE_S` s, so a squad going to one place costs one search. Each end is tied to
the floor `W.Nearest` finds within 2 columns (up to 40 u above, 160 u below); failing that, within `W.LOOSE_REACH`
columns, up to `W.LOOSE_ABOVE` over and `W.LOOSE_BELOW` under (a goal on a prop or a roof the graph does not hold).
The distance-to-goal estimate is weighted by `W.HEURISTIC_W` (1.25): on the cached gm_bigcity_improved graph (30000
floors) a search takes 2.8 ms instead of 3.5 for routes 0.5 % longer on average, 5 % at worst
(`dev/tools/bench/ways_astar.lua <graph> [pairs] [seed] [weights]` measures it on any cached map). Adoption labels
each floor with its piece of the graph (`W.Pieces`, links counted either way): a goal whose floor is on another piece
than the soldier's (a roof or a sealed room no link reaches) is tied instead to the nearest floor of his own piece within
`W.APART_REACH` columns, so he goes as near as he can (Nearer); with none there the request fails at once (Apart) instead
of searching his whole piece. On bigcity 72 of the 77 failed random pairs were on different pieces.

Before adoption `W.Bridge` joins pieces a man can walk between: at most `Graph.BRIDGE` (350 u) apart and `Graph.BRIDGE_Z`
(64 u) in height, with a clear line at chest height. `Inf.Bridged` asks the same rule (`Graph.Bridges`) of the squads' nav
graph, so ground a planner calls walkable has a way to it. A side more than a step higher is a mantle up and a drop down.
Crossings are made when the graph is loaded or built, never when a structure cuts floors off, and are not in the disk copy.

Searches read node positions from number arrays (`W.Flat`), not from the `Vector`s: in the game a search over jungle's
73k floors took 60 ms from Vectors and 14 ms from numbers, with the same routes found.

A search (`W.Find`) has two steps. The map is cut into **regions** when a graph is adopted: floors in one square of
`W.SECTOR` columns that all reach each other without leaving it, one-way drops counted. A route is planned over the regions
(`W.Corridor`), then floors are searched only inside the ones it crosses. No plan means no route, known without searching a
floor. When a structure closes the planned way, every floor is searched, up to `W.EXPAND_MAX`. A floor is searched once:
with a weighted estimate a finished floor can still be offered a cheaper way in, and going back for it used up `EXPAND_MAX`.

Measured offline on graphs of whole maps (`ways_build.lua`), 300 to 460 random pairs over 10,000 u apart on one piece. Before:
flat ground only, every floor searched. After: hillsides too, regions first.

| Map | Floors | Long routes found | ms a search | Worst ms |
| --- | --- | --- | --- | --- |
| gm_marsh | 15,733 to 22,711 | 55% to 99.7% | 6.4 to 0.7 | 13 to 2 |
| gm_genesis | 45,869 to 136,761 | 91% to 100% | 2.8 to 1.1 | 17 to 6 |
| gm_realisticlandscape | 52,863 to 73,378 | 77% to 100% | 3.8 to 0.8 | 18 to 4 |
| gm_forwardairfield_v1 | 56,537 to 67,760 | 85% to 100% | 3.0 to 0.9 | 16 to 4 |
| gm_grandurbanjungle | 67,326 to 133,490 | 56% to 99.8% | 6.6 to 1.3 | 17 to 6 |
| gm_shorespace | 92,675 to 112,422 | 73% to 100% | 5.5 to 0.8 | 24 to 4 |

On one graph, routes planned over regions are 1 to 2% longer than before.

`TW.Ways.Follow(soldier, now, goal, fresh)` returns `"done"`, true (Ways is steering) or false (the caller steers). Walks
and drops are steered with a short look-ahead (`W.LOOK_AHEAD` steps, only those a body sweep reaches clear over brushes,
`W.Sees`, rechecked every `W.AIM_EVERY` s: a route bending round a wall is not cut into it). Reaching the step he steers at
passes every step before it. A route that arrives is
joined after the step nearest the soldier (`W.Join`; another storey counts as far), not at its start; a gap is the NextBot's own `loco:JumpAcrossGap`; a mantle or ladder is a
timed climb (up at the wall, then over), with `ACT_CLIMB_UP` / `ACT_JUMP` when the model has it. A door ahead is opened,
`func_breakable` broken, `func_breakable_surf` shattered. A stuck soldier is told apart: brushes between him and where he
steered (StuckWall) or a clear way (StuckBody: other soldiers, props or vehicles). Held by a body, he steps aside
(`W.Sidestep`: `W.SIDESTEP_U` to one side and a little ahead, alternating sides, for `W.SIDESTEP_S` s, at most
`W.SIDESTEP_MAX` times before reaching his next step) without counting a fail. A short sweep at his feet names what
holds him (`W.StuckBy`): a prop of real size (`prop_physics*`, at least `W.ROUND_MIN` across) is walked round by its
own shape (`W.RoundPoints`, the fort piece's `TW.SoldierRoundPiece`: back out, then the nearer end toward the goal,
`W.ROUND_S` s a point) instead. Three stuck or missed moves in a row
hand the goal back to the old steering for `W.REST_S` s. A goal that moves keeps the route while it stays within `W.RETARGET` lattice steps of
the route's end, or within `W.RETARGET_FRAC` of the soldier's distance to that end when that is more (`W.Serves`); the
last stretch is routed afresh when he reaches the end. A climb or jump under way always finishes first, and while a new
route is found he keeps walking the old one.

`TW.Ways.Stats` (tw_status, the swarm probe's `ways`): Routed, Arrived, Abandoned (the goal moved on first), Kept (a
goal move the route absorbed), Returns (an abandon whose new goal is back where the one before was), Jumps / Shares
(abandons bucketed by how far the goal jumped: < 500, 1000, 2000 u, more; and by that jump over his distance to the
route's end: < 0.5, 1, 2, more), Stuck (split StuckWall / StuckBody; StuckBy counts the body stucks by what the
feet sweep hit: a class, `low` for world under the sight sweep, `none`), Sidesteps, Rounds,
Rests, Climbs, Ladders, Gaps, Doors, Glass, and NoRoute split by cause: NoFrom / NoTo (no floor near the soldier / the
goal), Apart (the goal is on a piece of the graph he cannot reach, none of his floors near it), NoPath (A* failed),
Busy (queue full); Nearer counts goals moved to the nearest floor he can reach, with the first `W.MISS_SAMPLES` misses kept in `Misses`.

## Commands

- `tw_ways` (convar, default 1): soldiers use Ways.
- `tw_ways_rebuild`: rebuild and recache.
- `tw_ways_show [radius]`: draws the moves around you for 20 s (singleplayer or listen host, `developer 1`): amber walk,
  orange drop, white mantle, blue gap, green ladder.

## Known limits

- Live on gm_construct (headless swarm): the build, routing, drops and ladders are used; no climb has been seen there,
  because walking round is always cheaper on that map (offline A* over the cached graph: 0 of 400 routes use a
  mantle). Climbs and gaps still need a look on a map with ledges and roofs.
- A soldier Ways routes (`W.Routes`) is sent where his squad is going, not the squad's short legs
  (sv_infantry_brain.lua); about three routes in four still end Abandoned on gm_construct, mostly goals moving under
  500 u near arrival. Ground beyond a narrow doorway may be missed at large lattice spacings (gm_construct: 112 u).
- gm_bigcity_improved (seen on a graph cut at 30000 floors; the whole one has 34,500): 8 pieces; besides the
  streets (24564) there are long strips about 300 u below street level (z -11410, likely canals or underpasses) and a
  sunken north-east quarter (3018 floors). Whether stairs or ramps should join them needs a look in game.
- Body jams (live gm_bigcity_improved_lite, ~500 StuckBy samples): nothing found 30 %, `prop_physics` 29 % (now walked
  round), `low` 26 % (a lip between 2 and 22 u: not stepped, not seen; open), other soldiers 14 %. Most stuck soldiers
  are held by other bodies, not walls (gm_construct, 90 s: StuckBody 176-291 of
  205-299); sidestepping lowered Rests (66 -> 47) but not Stuck counts in one run. Run-to-run noise is large.
- `func_useladder` (HL2 ladders defined by two points) is not read; ladders are found by their `CONTENTS_LADDER` surface.
- Physics props are ignored by the graph (they move); a soldier blocked by one recovers through the stuck path.
- The squads' own waypoints still come from `TW.Nav`; soldiers route between them with Ways.
