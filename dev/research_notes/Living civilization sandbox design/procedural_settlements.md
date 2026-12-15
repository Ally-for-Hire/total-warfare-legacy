# Procedural settlements, buildings and fortified bases on arbitrary terrain

Scope: techniques for AI factions in a GMod mod that grow a town and a military base from nothing on any map, from
modular pieces merged into few meshes, so that the result looks designed and grows visibly step by step.

Source quality legend. "Read" = text of the primary source was read in this session (paper PDF text extracted, or the
article page fetched). "Search summary, unverified" = only seen in a search engine's synthesized answer (Gemini
grounding redirects or WebSearch summaries); treat as leads, not facts.

Primary sources actually read:
- Parish & Müller, "Procedural Modeling of Cities", SIGGRAPH 2001 (PDF text) — https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf
- Emilien, Bernhardt, Peytavie, Cani, Galin, "Procedural Generation of Villages on Arbitrary Terrains", The Visual
  Computer 28 (2012) 809–818 (PDF text) — https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf
- Game Developer interview, "How Townscaper works: a story four games in the making" (Oskar Stålberg) — https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making
- Game Developer repost of Joel Burgess, "Skyrim's Modular Approach to Level Design" (GDC 2013) — https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design

## Organic town growth (roads, plots, centre, step-by-step growth)

### Takeaway
The two best-documented methods agree: grow the road skeleton and the building seeds together, one step at a time,
each step scored against goal maps (density / interest) and then corrected by local constraints; parcels hang off a
road frontage and extend perpendicular to it. Emilien et al. 2012 is the closest published match to "a village that
grows on an arbitrary terrain" and was reportedly adapted by Ubisoft for Ghost Recon Wildlands.

### Cited Findings
Parish & Müller 2001 (CityEngine), read:
- Pipeline is roads first: from maps (land/water, elevation, population density, optional pattern control maps) it
  generates highways and streets, then divides blocks into lots, then generates buildings on lots. — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)
- Each proposed road segment passes two functions: `globalGoals` proposes parameters (direction, length) from the
  dominant goals; `localConstraints` then adjusts them to the environment or marks the module FAILED and deletes it.
  — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)
- Highway direction rule: each highway end shoots rays radially within a preset radius, samples population density
  along each ray weighted by inverse distance, sums, and continues in the direction with the largest sum (highways
  connect population centres). Streets instead follow the dominant pattern and stop when they reach an area with no
  population. — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)
- Pattern rules, blendable by greyscale control maps (proposed parameters summed and weighted): Basic (no
  superimposed pattern, "natural growth", typical of old town cores), New York (raster blocks of given angle and max
  size), Paris (radial around a centre), San Francisco (main roads follow least elevation; short connector streets
  climb the steepest slope between levels). Monocentric cities tend radial, polycentric/dense cores tend raster. — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)
- "Self-sensitive" snapping turns the tree into a network: if a new segment intersects another, prune it and make a
  crossing; if it ends near an existing crossing, extend to it; if it is close to intersecting, extend to form an
  intersection. After forming a crossing a road stops growing. Dead ends are the exception in real traffic networks.
  — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)
- Lots: blocks are recursively split along their longest approximately-parallel edges until under a user area
  threshold; concave lots are forbidden; lots that are too small or have no direct street access are discarded;
  building height is capped by a zoning image map. — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)

Emilien et al. 2012, read:
- Growth is a user "growth scenario": a sequence of (village type, building type) seeding steps, e.g. defensive
  village first, then farming settlement; types include fisherman, mountain hamlet, fortified. Each new building seed
  is immediately followed by building the road that connects it. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Seeding algorithm (adapted from diffusion-limited aggregation): pick a random position, check constructibility (no
  farm in a lake), compute interest I(B), then accept with probability depending on I(B); on failure pick again. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Interest is I = 0 if any criterion is −1 (impossible), else max(0, Σ wᵢ·fᵢ), each fᵢ ∈ [−1, 1], weights per
  (village type, building type) in a "building encyclopedia". Criteria: sociability (attraction-repulsion on
  distance to other buildings: too close is bad, near is good, preferred distances differ for terraced houses vs
  farms); worship (same function, only toward religious buildings at the centre); accessibility (asymmetric bell on
  distance to the nearest road, prohibited outside [λmin, λmax]); slope (bell on preferred slope per type, prohibited
  outside a range); water (decreasing with distance to water); fortification (1 inside walls, decreasing with
  distance outside); geographical domination (sum over nearby samples of height difference / (1 + d²), for churches
  and defence). Static criteria are precomputed maps; sociability and accessibility update as buildings and roads
  appear. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Roads: shortest path from each new building to the set of exits to the outside world, cost = weighted sum of slope,
  curvature, water and a high constant for crossing a building; existing road segments cost w_ex ≪ 1 so new roads
  reuse the network instead of branching everywhere. Then a cycle step: look in a cone of angle θ ahead of the road
  for the nearest road node and connect, unless too close to the existing access road. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Parcels from real-village observation: most parcels have one side on a road and two sides perpendicular to it.
  Method: (1) road conquest: project seed onto nearest road, claim frontage both ways until collision or max length;
  (2) corner conquest: the first parcel to reach a junction annexes the corner; seeds that lose road access are
  removed; (3) anisotropic grid conquest: from the frontage cells, spread with a budget c_max where the step cost
  depends on direction relative to the road normal and on slope; (4) simplify to avoid sharp angles. Voronoi parcels
  were rejected as too isotropic and not road-aligned. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Validation against a real village: mean neighbours per parcel 2.873 generated vs 2.812 real; contour edges 4.29 vs
  4.068. Costs: ~150 parameters per village type; parcel generation dominates time (4096×4096 grid; 7–13 min);
  skeleton 4–7 min (offline C++). — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- A LIRIS page reportedly says these village and road methods were adapted by Ubisoft for Ghost Recon Wildlands —
  search summary, unverified ([WebSearch result, LIRIS page](https://perso.liris.cnrs.fr/egalin/2014-2010.html)).

Manor Lords (all search summary, unverified):
- Burgage plots use a 4-point plotting system that curves along roads and other buildings, giving naturalistic
  housing; roads are drawn from two or more points with adjustable curvature; buildings snap to roads; placement is
  gridless with free rotation. — [Siliconera preview](https://www.siliconera.com/preview-manor-lords-is-a-small-scale-city-builder/), [Hooded Horse wiki](https://wiki.hoodedhorse.com/Manor_Lords/Special:MyLanguage/Building) (both via WebSearch summary only)
- Plot levels gate extensions (e.g. baker/cobbler moved to level-3 burgage plots in a later update). — [PCGamesN](https://www.pcgamesn.com/manor-lords/experimental-trade-rework) (summary only)

Watabou Medieval Fantasy City Generator (search summary, unverified):
- Began as "city-shaped Voronoi diagrams" (Reddit monthly challenge); Voronoi via a Delaunator port; districts were
  clusters of same-type wards; 0.8.0 introduced a new building/lot algorithm, apparently straight-skeleton based;
  stated goal is a nice-looking map, not an accurate city model. — [Watabou devlog 0.7.3](https://watabou.itch.io/medieval-fantasy-city-generator/devlog/112574/073-bug-fixes-geojson-export), [0.8.0](https://watabou.itch.io/medieval-fantasy-city-generator/devlog/179534/080-new-buildings-improved-ui), [itch page](https://watabou.itch.io/medieval-fantasy-city-generator)

Townscaper growth behaviour, read:
- Placing/removing a block makes the connected structure re-solve its constraints; decoration can lag because "one
  change ripples through the entire connected area". — [Game Developer / Stålberg](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)

### Inferences
- For a faction that grows step by step, Emilien's loop maps directly onto a watchable build queue: each tick choose
  the next building type from a growth scenario (doctrine), sample candidate positions, score them with an interest
  sum, place the seed, then immediately lay the access road with road reuse. Each accepted step is one visible event.
- The interest sum is a natural fit for an influence-field / score mechanism: precomputed static maps (slope, height
  dominance, water, map-building clearance) plus dynamic maps updated on each placement (sociability, accessibility,
  fortification).
- Parish's prune / rotate / flag-as-bridge corrections and snap-to-crossing rules are cheap to run per segment and are
  what make a road graph look planned rather than scattered.
- "Centre first" emerges from a worship/sociability attractor: seed a central keystone building (HQ, depot, church)
  and let houses attract to it with a preferred non-zero distance.
- Lot frontage + perpendicular depth is the rule that makes plots look owned; Voronoi-only layouts read as random.

### Gaps
- Manor Lords devlogs from Slavic Magic were not found or read; all Manor Lords claims are secondary.
- Watabou's exact ward/street algorithm is not documented in anything read; only devlog fragments.
- Martin Evans' procedural city blog and space-syntax literature (axial integration, how villages grow along
  through-routes) were not reached in this session.

## Modular building kits, shape grammars and staged construction

### Takeaway
Variety from few pieces comes from a strict footprint grid, standard dimensions (doors, floor thickness), glue/transition
pieces and variant swaps, with identity carried by props and clutter. Townscaper/Bad North show the automatic version:
a few hundred corner/edge modules chosen by adjacency constraints (WFC) over a deformable grid, with a priority order
and allowed silent failure.

### Cited Findings
Bethesda kits (Burgess, GDC 2013), read:
- Footprint is the piece's full bounds; pieces touch the footprint edge only where they snap to another piece; never
  build to or past the edge. Sub-kit footprints must be multiples of each other (512 room with 256 hallway works; 384
  creates gaps). Grid snap is half the footprint or larger. — [Game Developer / Burgess](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)
- Standards: one game-wide door frame size; narrowest traversable space ≥ two character widths so AI can pass; AI
  navigable incline 60° but kits should use 30–45° slopes; fixed floor thickness to avoid z-fighting when stacking;
  character ≈ 128 units tall. — [Game Developer / Burgess](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)
- Hallway kits tile on one axis, room kits on two; avoid all-axis tiling; vertical stacking gets its own sub-kit.
  Pivots at ground centre (exceptions: pipes at the edge, platforms at the base); decide pivots early. — [Game Developer / Burgess](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)
- Scale: 7 kits built 400+ Skyrim dungeon cells; Cave kit used 200+ times (7 sub-kits, ~50 pieces in one hallway
  sub-kit); Ratway kit used twice (3 sub-kits). Scope a kit by how often it is used. — [Game Developer / Burgess](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)
- Variety: kit-bash across kits; variant suffixes for same footprint/role; "glue" kits (platforms, ledges) between
  kits; players notice repeated detail before repeated architecture; hero pieces last. Patch-up pieces (half-length
  hallway) mask footprint bugs. — [Game Developer / Burgess](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)

Stålberg (Townscaper, Bad North), read:
- Irregular grid: hexagonal grid split into quads, split again, points moved; modules are skewed to fit, and "you can
  skew the pieces like quite a lot before it starts to become a problem". Grid deformation came from Night Call (grids
  fitted to city blocks). — [Game Developer / Stålberg](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)
- Modules are corner segments placed via a marching-cubes scheme, not whole building chunks; reskinning Townscaper
  would take ~500 tiles; Bad North used 300+ tiles from Maya with edge adjacency scanned automatically. — [Game Developer / Stålberg](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)
- WFC picks valid modules per cell from neighbours; decoration is a separate later pass; modules have priorities
  (gardens high priority but only against walls in enclosed areas, so players can reproduce them); in Townscaper WFC
  "is actually allowed to fail silently". — [Game Developer / Stålberg](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)
- Bad North modules can span multiple cells; adjacency derived from vertices at module edges. — [TU Delft paper via WebSearch summary, unverified](https://graphics.tudelft.nl/Publications-new/2024/PB24/FDG24.Rolf.demo.Final.pdf); talk: [EPC2018 "Wave Function Collapse in Bad North"](https://www.youtube.com/watch?v=0bcZb-SsnrA) (not watched)
- Townscaper details (dual grid of clickable 3–6-sided tiles over an all-quad mesh grid, 2⁸ corner states, stilts or
  arches spawned under unsupported blocks, windows cut by stencil) — search summary, unverified except the stencil
  windows, which the Game Developer article confirms. — [Game Developer / Stålberg](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)

Shape grammars, read via Emilien:
- Building geometry is generated by grammars (L-systems, split grammars, shape grammars, citing Müller et al.,
  "Procedural modeling of buildings", SIGGRAPH 2006, pp. 614–623). Emilien's "open shape grammar" places facade
  elements (doors, windows) by trying positions on a priority map with a displacement cost, then falls back through a
  priority queue of alternative shapes; if none fits, the element is not built. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)

Foxhole fortifications (search summary, unverified):
- Directly attached bunker pieces merge into one complex with one shared health pool; trenches keep separate health
  and link complexes into a network sharing garrison/power/tech without sharing health. Effective max health = (sum
  of base healths) × (product of per-piece structural-integrity multipliers < 1), so each added piece gives
  diminishing health while adding full repair cost; garrison/utility pieces carry harsher multipliers. Tiers T1 dirt
  → T2 wood/steel → T3 concrete (concrete must cure; wet concrete takes bonus damage); rough caps ~2.5×, ~7.5×, ~43×
  single-piece health. Below a "breachable" health threshold pieces can be breached for infantry assault. — [Foxhole wiki, fandom](https://foxhole.fandom.com/) and [foxholegame.com](https://www.foxholegame.com/) via Gemini summary only

### Inferences
- A GMod kit should fix one footprint unit (e.g. a wall/floor module size) with half-unit snap, a standard doorway and
  floor thickness, and a minimum clear width for vehicles and NPC pathing; everything else is variants of that.
- Staged visible construction can be the same footprint swapping modules: marked plot → foundation → frame or
  scaffold → walls → roof → decoration pass (Townscaper's separate decoration pass shows decoration can lag behind).
- Foxhole's SI rule (product of multipliers) is a ready-made budget against "one giant merged fortress": merging gives
  cheaper rendering and shared health but diminishing returns, which nudges the AI toward several linked complexes.
- WFC-style "allowed to fail silently" plus priority ordering is a good fit for a server budget: if no module fits,
  leave the gap rather than retrying forever.

### Gaps
- Fallout 4 settlement snapping, Rust and 7 Days to Die building-block rules were not researched.
- Müller et al. 2006 CGA shape paper was not read directly; only cited through Emilien.
- No source read on staged construction visuals (scaffold phases) in games; the stage list above is inference.

## Placement on arbitrary terrain (slopes, clearance, existing structures, siting)

### Takeaway
Treat placement as constraint correction, not rejection: score slope as a bell with hard limits per building type,
correct roads by pruning/rotating, flag water crossings for bridges, adapt facade elements to the ground, and validate
navigability after generation with a restart on failure.

### Cited Findings
- Local constraint corrections for a road segment that ends in an illegal area (water, park): prune its length up to a
  factor; rotate it within a max angle until legal (this produces roads that follow coastlines); highways may cross
  illegal area up to a length and are flagged to become a bridge or tunnel. — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)
- San Francisco rule for hilly ground: main roads along least elevation, short connectors up the slope. — [Parish & Müller](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)
- Per-type slope preference with hard prohibition outside a range (flat fields for corn farms, hills for vineyards);
  road cost includes slope and curvature, plus a high cost for crossing a building; parcels grow with slope-dependent
  cost. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Houses on steep slopes: the open shape grammar moves or reshapes doors and windows so none collide with the ground.
  — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Siting criteria with geographic meaning: geographical domination (height above surroundings) drives mountain and
  fortified villages; a fortified cliff-top village used domination + fortification; a fisherman village used
  distance to sea. — [Emilien et al.](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Bad North: generation included a navigability heuristic so enemies could reach houses, plus a validation step that
  restarted generation from saved state on failure; "you can't rely on a navigation mesh for an island that isn't
  technically built yet". — [Game Developer / Stålberg](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)
- Kit slopes 30–45° preferred; minimum two character widths of clearance. — [Game Developer / Burgess](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)

### Inferences
- In GMod, the "illegal area" mask is: water, nodraw/skybox, existing map brushes and props (trace hulls), steep
  displacement; the corrections (shrink, rotate, bridge-flag) apply both to roads and to building footprints.
- Flatten vs stilts vs terrace: GMod cannot deform map terrain, so the choice is between stilted/pillar foundations
  (Townscaper-style supports under unsupported cells) and stepped terraces built from foundation modules; use slope
  thresholds per building type to pick (inference; no source read compares them).
- Validate a reserved vehicle lane (road graph with clearance width) before committing buildings, as Bad North
  validated navigability before play.

### Gaps
- No primary source read on footprint-testing techniques for props on displacements, or on foundations vs terraces.
- No source read on respecting pre-existing map buildings beyond "crossing a building costs a high constant".

## Military base and fortification layout (FOB/COP, field fortification, game rules)

### Takeaway
Doctrine (as summarized, not yet read in the original) zones a base by hazard and standoff: C2 central, billeting
dispersed, logistics near the entry and main supply route, ammo and fuel isolated at the periphery behind berms, a
helipad clear of obstacles, a layered perimeter with a patrol road inside the wall, interlocking towers, and a
serpentine entry control point. Field fortification is built in stages: concealment and natural cover, hasty digging,
then improvement as time allows.

### Cited Findings
ATP 3-37.10 / MCRP 3-40D.13 Base Camps and related (all Gemini summary, unverified):
- Design principles: scalability (modular, expand/contract), sustainability, standardization, survivability. — [Gemini summary of ATP 3-37.10, army.mil / marines.mil sources](https://armypubs.army.mil/)
- Construction standards by duration: organic (unit tents, hasty defences, days–weeks), initial (up to ~6 months),
  temporary (B-huts/CHUs, gravel roads, hardened defences, 6–24 months), semi-permanent (2+ years). — same, unverified
- Zoning: C2/TOC central for standoff; billeting dispersed against indirect fire; motor pool, supply and fuel near the
  main supply route and the entry control point to keep heavy traffic out of the cantonment; ammunition holding area
  and fuel farm on the periphery with quantity-distance arcs and berms; helipad aligned to prevailing wind, clear of
  vertical obstructions, rotor wash kept away from medical and C2. — same, unverified
- Layered perimeter: outer cleared/observed area with wire and anti-vehicle ditch; barrier system (walls, berms,
  fences); inner security area with a perimeter patrol road for the quick reaction force and standoff before interior
  buildings. — same, unverified
- Entry control point: serpentine approach to slow vehicles; separate pedestrian and vehicle lanes; inspection at
  standoff from the camp; a rejection/turnaround lane; overwatch positions; active barrier at the final gate. — same, unverified (also cites UFC 4-022-01, ATP 3-39.30)
- HESCO walls commonly 2–3 tiers, also used as revetments around living areas, fuel, generators and aircraft; T-walls
  in semi-permanent camps. Guard towers each see the adjacent towers left and right for interlocking fields of fire
  without dead space. — same, unverified (cites ATP 3-37.34 Survivability Operations)

Field fortification (WebSearch summary quoting FM 5-103, unverified against the manual):
- FM 5-103 Survivability (1985) is superseded by ATP 3-37.34 (2018). Survivability starts with concealment and natural
  cover, then simple digging of fighting and protective positions, improved as time and the situation allow; hasty
  positions are often built without engineers; dummy obstacles and phony minefields aid deception. — [FM 5-103 on archive.org](https://archive.org/download/MManuals/Fm5-103Survivability.pdf), [globalsecurity FM 5-103 ch. 5](https://www.globalsecurity.org/military/library/policy/army/fm/5-103/CH5.HTM)

Foxhole: see Modular kits section (shared health complexes, trench networks, tiers; unverified). Practical advice
seen in the same summary: keep the spawn core (bunker base) small and separate, linked to garrison complexes by
trenches, because the core carries the harshest SI multiplier.

### Inferences
- A base "doctrine template" can be expressed as zone rings and attractor/repulsor terms in the same interest sum used
  for towns: HQ attracts to centre and repels from the perimeter; depot and motor pool attract to the entry road;
  ammo point repels from everything with a minimum distance; towers placed on the perimeter at spacing that keeps
  line of sight to both neighbours; helipad requires a clear radius.
- Growth stages give a watchable order that matches doctrine: stake perimeter and HQ (organic) → hasty berms and
  positions → wall segments and towers → ECP serpentine → hardened upgrades (temporary/semi-permanent), like Foxhole
  tiers T1 → T3.

### Gaps
- ATP 3-37.10, ATP 3-37.34 and UFC 4-022-01 were not opened; every figure above is from a search summary. Distances
  (standoff, tower spacing, Q-D arcs) were not obtained.
- WW2 layered defence lines and Squad base-building rules were not researched.

## Performance-minded construction (merged meshes, instancing, LOD)

### Takeaway
The only performance fact read from a primary source is that Bad North merged each generated island into one mesh to
cut draw calls. The rest (Rust batching, Space Engineers merge blocks, Factorio sleeping entities) is search summary
and consistent with common practice: chunk, merge static pieces per chunk, instance repeated props, cull, and sleep
idle logic.

### Cited Findings
- Bad North merged each generated island into one mesh to reduce draw calls; Townscaper cuts windows with a stencil
  buffer rather than placing them in tiles; ambient birds use simple anchored behaviour for low cost. — [Game Developer / Stålberg](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)
- Kit pieces are heavily instanced so one export changes every use; co-planar stacked geometry hurts optimization. — [Game Developer / Burgess](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)
- Rust: nearby building blocks sharing a material/atlas are merged into combined meshes, rebuilt on background
  threads when a piece changes; pieces with incompatible materials silently fall back to individual draws (Facepunch
  tests for unbatched parts); hidden faces between connected foundations are removed. — Gemini summary of [Facepunch devblogs](https://rust.facepunch.com/), unverified
- Space Engineers: a merge block fuses two grids into one grid and one physics body (no joint constraints), but huge
  single grids spike on damage because shape, split checks and render chunks rebuild; static grids are cheapest. —
  Gemini summary, unverified
- Factorio: renders by 32×32 chunks in view; simulation, not rendering, is the bottleneck; idle entities sleep and
  wake on events; contiguous belts merge into one transport line. — Gemini summary of [Factorio Friday Facts](https://factorio.com/blog/), unverified

### Inferences
- For GMod: build each finished structure (or each settlement chunk) as one client-side merged mesh (IMesh) per
  material instead of many props, keep a few physics/collision entities per structure, and rebuild a chunk's mesh off
  the hot path when a piece is added or destroyed. Bad North's one-mesh-per-island and Rust's per-chunk batching
  bracket the range; Space Engineers shows why not to merge an entire base into one object (rebuild spikes).
- Distant settlements can drop to a simplified merged LOD or impostor, with decoration (the later pass) skipped.
- Shared-health complexes (Foxhole) align with merged meshes: one entity owns a merged mesh and a health pool.

### Gaps
- No primary source read for Rust, Space Engineers or Factorio; numbers and mechanisms above are unverified.
- No source read on GMod-specific mesh merging limits (IMesh vertex caps, collision for merged meshes); check the
  GMod wiki before design.
