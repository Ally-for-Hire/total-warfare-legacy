# Vehicle lanes (`lua/pb/sv_vnav.lua`)

The NPC navmesh is sized for people: wide hulls were routed into gaps they could not pass, wedged, and got shot.
Vehicles route on PB's own lattice instead; infantry and zone placement keep using `PB.Nav`.

- **Build** (once per map, time-sliced job `vnav_build`, cached in `data/pb/vnav/<map>.dat`, rebuilt when the .bsp size
  or the cache layout changes, or `pb_vnav_rebuild`): columns of 160 u (coarser on huge maps, at most 90k columns) over
  the area the NPC graph covers. A column holds up to 6 **floors** (a road, the bridge deck over it, each level of a
  ramp or car park), at most 150k in all. Floors are flood-filled from the graph's nodes: each floor found offers its
  height to the 8 neighbouring columns, whose ground is traced from just above that height, so every connected drivable
  surface at every level is found. Per floor: ground height and clearance class 1..4 = the largest hull of half-size
  72/120/168/216 u that fits. Per neighbour pair (8 directions): an edge, stored with the neighbour floor it reaches, to
  the neighbouring column's floor nearest in height whose hull sweeps cleanly, with ground under the midpoint and slope
  under ~30 degrees. World-only traces (`MASK_SOLID_BRUSHONLY`: brushes and static props), so props and units never
  shape lanes.
- **Floors at run time:** a position maps to its column's floor at or just under it (a vehicle on the road is never
  placed on the deck overhead); routes change floor only along edges (a ramp), never by dropping off a deck.
- **Routing:** a vehicle of half-width h (from the dupe, `HalfW`) needs class `NeedClass(h)`. A* over the lattice:
  edge length x (1 + 0.35 untested + 1.5 per failure + 0.25 if the edge is only just wide enough + slope + exposure to
  the unit's avoid list). Legs are smoothed on the lattice itself (a straight leg is allowed only over edges of the
  needed class with no failures): no traces at search time.
- **Experience** (keyed by floor; kept only for the build it was learned on): each column boundary a vehicle drives across proves that edge (+1, up to 10); each wedge counts against
  the edge it faced (-1, down to -6); at -3 an edge is dropped until it proves itself again. Saved per map
  (`<map>_trust.txt`) every 60 s.
- **Fallback:** start or goal off the lattice, or no lane for that hull: `PB.Nav` answers instead (`VNav.Stats.Fallbacks`).
- **Debug:** `pb_vnav_draw` draws lanes around you for 15 s (grey/blue/yellow/white = class 1..4, green = proven,
  red = failed). `pb_vnav 0` turns lanes off.
- **Driving in height** (`sv_unit.lua`): a waypoint is reached only with the baseplate between 120 u under and 240 u
  over it (not from the deck above a road waypoint), and a waypoint shortcut needs ground under the straight line every
  400 u, no more than 200 u below it, and a line no steeper than a ramp (`Units.GroundAlong`): a clear line across a
  canyon or off a bridge is not a drive.
