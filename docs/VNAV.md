# Vehicle lanes (`lua/pb/sv_vnav.lua`)

The NPC navmesh is sized for people: wide hulls were routed into gaps they could not pass, wedged, and got shot.
Vehicles route on PB's own lattice instead; infantry and zone placement keep using `PB.Nav`.

- **Build** (once per map, time-sliced job `vnav_build`, cached in `data/pb/vnav/<map>.dat`, rebuilt when the .bsp size
  changes or `pb_vnav_rebuild`): cells of 160 u (coarser on huge maps, at most 90k cells) over the area the NPC graph
  covers. Per cell: ground height (trace down from the nearest NPC node's height) and clearance class 1..4 = the
  largest hull of half-size 72/120/168/216 u that fits. Per neighbour pair (8 directions): an edge of the widest class
  whose hull sweeps cleanly between the two cells, with ground under the midpoint and slope under ~30 degrees.
  World-only traces (`MASK_SOLID_BRUSHONLY`: brushes and static props), so props and units never shape lanes.
- **Routing:** a vehicle of half-width h (from the dupe, `HalfW`) needs class `NeedClass(h)`. A* over the lattice:
  edge length x (1 + 0.35 untested + 1.5 per failure + 0.25 if the edge is only just wide enough + slope + exposure to
  the unit's avoid list). Legs are smoothed on the lattice itself (a straight leg is allowed only over edges of the
  needed class with no failures): no traces at search time.
- **Experience:** each cell boundary a vehicle drives across proves that edge (+1, up to 10); each wedge counts against
  the edge it faced (-1, down to -6); at -3 an edge is dropped until it proves itself again. Saved per map
  (`<map>_trust.txt`) every 60 s.
- **Fallback:** start or goal off the lattice, or no lane for that hull: `PB.Nav` answers instead (`VNav.Stats.Fallbacks`).
- **Debug:** `pb_vnav_draw` draws lanes around you for 15 s (grey/blue/yellow/white = class 1..4, green = proven,
  red = failed). `pb_vnav 0` turns lanes off.
