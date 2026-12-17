# The seed colony (unit 2): how it fits the code that exists

Decision record for unit 2 of the civilization plan (`dev/HANDOFF_CIVILIZATION_OPUS.md` section 2). Each answer
cites the source it rests on. The build tasks are `dev/STATE.md` "Now", rows 2b-2p. Numbers marked *tunable* are
starting values, not measurements.

## Summary

- A **Settlement** is a plain Lua actor owned by a `tw_base`. The base stays the faction (name, colour, alliance,
  persistence, hostility). The base's points stay the one purse. Every colony spend goes through one function,
  `Colony.Spend`, so unit 3's auction can take it over at one point.
- A colony runs when **`tw_colony 1`** is set. With no war, any active base founds a settlement where it stands. The
  solo gate uses a new probe mode, `--colony`: one base with `MaxUnits 0`, so the commander buys no vehicles.
- **Candidates** are a square lattice at the kit grid (256 u) around the centre, capped at 256. Each is turned so its
  door faces the centre and lifted to the nearest Ways floor. A candidate whose floor is not in the centre's Ways piece
  is dropped. The placer gains a **Centre** criterion (a bell on distance to the settlement centre, per kit), because
  it keeps the highest score and never prefers nearer candidates on its own. The base entity counts as a structure.
- **Roads** are Ways routes from a point just outside the door to the nearest road point. A road that has no answer
  within a deadline counts as unconnected. The placer gains one hard refusal: a footprint may not cross a road
  segment.
- **People** are a count. Visible workers are a small crew of real `tw_soldier`s per settlement (default 3), pinned to
  their jobs with the soldier's existing `Seat`. The crew squad runs a standing errand (`squad.Errand`), which already
  keeps a squad out of escort, hunt and garrison orders. The ledger decides; the crew shows it.
- **Sociability** is the Centre bell and nothing more. The owner judges the look at the gate.
- Placement runs in a background job that yields between candidates (up to ~8k traces for an HQ).

## 1. Settlement vs the base entity and its purse

Evidence:
- A side is a `tw_base` entity. Its purse is the networked float `Points`, and its identity is in NetworkVars
  (`lua/entities/tw_base/shared.lua:14-32`). A fresh base starts with 300 points (`init.lua:97`).
- Income is paid in one place, the commander tick: `base:SetPoints(min(MAX_POINTS, points + TW.BaseIncome(base) * dt))`
  while `GetBaseActive()` (`lua/tw/sv_commander.lua:355-357`; `MAX_POINTS` 2500, `:9`). About fifteen systems spend
  from or pay into the same purse directly (`grep SetPoints lua/tw`: fort, expand, emplace, infantry, strike, legion,
  supply, drop, contract, director, campaign).
- The bases are created by the war (`War.Place`, `sv_war_place.lua`), by hand (the entity is spawnable,
  `shared.lua:6-7`), and by the swarm probe (`dev/tools/tw_selftest_probe.lua:782-794`). Nothing places a base in a map
  corner. `War.Place` looks for open ground on the nav graph (`sv_war_place.lua:1-2`).
- Forward posts (`sv_expand.lua:5-9`) are built on resource-site cells of the territory (`TW.Sectors`). They pay through
  supply runners (`sv_supply.lua`) and are garrisoned by any of the side's squads (`E.GarrisonFor`, `sv_expand.lua:164`).

Decision:
- A Settlement is a table `{ Id, Side, X, Y, Z, Radius, People, Beds, Works, Build, Stock, Roads, Trips, Next... }`
  in `lua/tw/sv_colony.lua`. `Side` is the owning `tw_base`. This is the Actor mechanism. A tw_base is not extended
  with settlement NetworkVars: the base keeps its one job (the faction). The client layer (2026-12-03,
  `dev/docs/CLIENT.md`) draws buildings from network vars on `tw_structure` and settlements from their own snapshot.
- The **purse stays the base's points**. A settlement spends only through `Colony.Spend(settlement, amount)`. It takes
  `amount` only when `points >= amount + Colony.RESERVE` (else 0) and returns what it took. This is the reserve rule the
  other spenders already keep: infantry and legion buy only at twice the price (`sv_infantry.lua:575-577`,
  `sv_legion.lua:58`), and posts keep `PostReserve` (`sh_doctrine.lua:21`). `RESERVE` is *tunable*, 80 like the
  standard doctrine's post reserve. Unit 3 replaces the body of `Spend` with a bid; no caller changes. Every other
  spender stays as it is until unit 3.
- The **first settlement is founded at the base's position**, wherever the base came from. Founding "in a map corner"
  is a war-start placement question (`War.Place`). It belongs to unit 3, where the war start becomes a bid. Recorded
  under "Open" below.
- **Forward posts are not merged in unit 2.** A post exists only on territory cells, and its spending is the
  expansion spender that unit 3 replaces. The design report's "posts become the first stage of a new settlement"
  (`dev/reports/Living civilization sandbox design.md`, settlements section) is done in unit 3, when the expansion
  spender becomes a bid to found a settlement. Unit 2's expansion (2m) founds settlements by its own rule: the new centre on ground no
  settlement claims; its buildings keep clear of every settlement whose radius meets its own (`Colony.Obstacles`).
- The layer is **engine**, not core. `dev/tools/layers.py:8-9` gives core to config and timers, and engine to the war
  economy, where `sv_fort`, `sv_expand` and `sv_kits` already are (`layers.py:42`).

## 2. Running a colony with no war

Evidence:
- There is no peace mode. But nothing needs a war: `TW.ActiveBases()` is the registry of every valid `tw_base`
  (`sv_factions.lua:10-16`), and `War.End` keeps hand-placed bases (`sv_war.lua:118-119`).
- Nav builds by itself 4 s after map load (`sv_nav.lua:986`). Ways builds at 8 s, waits for nav for up to 4 retries of
  15 s, and caches the graph on disk per map (`sv_ways_path.lua:282-321`).
- The commander tick pays income **and** buys in the same branch: `Strategize`, `Infantry.Plan`, `Legion.Plan`,
  `Produce` (`sv_commander.lua:355-374`). An active base with no enemy still buys vehicles and squads.
- The probe has start modes already: two hand bases by default, `--war-start`, `--arena`, `--duel`, the benches
  (`tw_selftest_probe.lua:622-795`). `MaxUnits = 0` for a base is a tested path: the duel's Red side
  (`tw_selftest_probe.lua:791`). Probe arguments pass through `dev/tools/selftest.py:177` (`job` keys) and `swarm.py`
  reuses them (`S.add_job_args`, `swarm.py:223`).

Decision:
- A convar **`tw_colony`** (0/1, default 1: every side builds its camp) is the Guard. At 0 no settlement is founded
  and the war runs without buildings. At 1, every active base without a settlement founds one once `TW.Ways.Ready` is true. The colony tick
  also respects `TW.CV.Enabled`, like every other TW timer (`sv_supply.lua:199`).
- A colony with war on is allowed. Its spending then competes with the commander's, which is exactly the problem unit
  3 solves. Nothing in unit 2 changes the commander.
- The solo gate is a probe mode **`--colony`**. It places one base at spot A and sets `MaxUnits 0` (no vehicles:
  `Q.CapNow` returns 0), `tw_colony 1`, `tw_squads_per_base 0` (RifleCap 0: no war squads; the crew is the colony's),
  `tw_legion_cap 0` (other mods' units ignore MaxUnits, `sv_legion.lua:58-69`) and `tw_director 0` (it runs whenever
  a base is active). Forward posts must also be off: a lone base still owns its home cells (`S.Claim`,
  `sv_sectors.lua:173-183`), and `E.Choose` builds a post on any owned site with no enemy at 20 points, plus the reserve once the side holds one
  (`sv_expand.lua:59-72`). The probe gives the base a 0-post profile (find how `sh_doctrine.lua` picks a base's
  profile; if no clean way exists, stop and ask). Forts and emplacements need a squad, and there is none.
- The result JSON gains `colony = TW.Colony.Stats()` and a per-sample entity count by class, which `analyze.py` reads.
- **Ways is required.** With `tw_ways 0`, `W.Build` returns at once (`sv_ways_path.lua:283`) and `W.Ready` never turns
  true. The colony then founds nothing, and `Colony.Stats()` says why ("no ways"; `Stats().Why`, not logged).

## 3. Placement candidates

Evidence:
- `TW.Placer.Best(template, cands, ctx)` takes candidates `{ x, y, z, yaw }`, looks at most at 256, and needs
  `ctx.Probe(x, y, z) -> groundZ, wet, wall` plus optional `Structures`, `Roads`, `Want`, `Z`
  (`sv_placer.lua:10, 100-142`). It keeps the **highest** score; candidate order only breaks exact ties (`:135-150`).
- The HQ kit wants `Height = 0.5, Road = 0` (`sv_kits.lua:15`): left alone it takes the most dominant ground anywhere
  in the radius. The probe traces brushes only (`sv_war_place.lua:49`), and the `tw_base` entity is not a structure,
  so an HQ could be set down on the base itself.
- `YardProbe` (`sv_war_place.lua:51-62`, its trace and vectors built at file scope on `:49-50`) has the same contract
  as the placer's probe. Its only user is `NC.YardOk` (`:312`; `sv_netcheck.lua:462`). It is file-local, so no other
  file can call it today.
- Cost: up to 256 candidates x (25 grid + 8 ring) probes is about 8.4k traces for one HQ placement.
- Ways floors are 48-112 u apart (`W.SpacingFor`; `dev/docs/WAYS.md:22`), far finer than a 256 u kit cell.
  `W.Nearest(pos, reach, loose, piece)` skips blocked floors (`sv_ways_path.lua:65-88`). `W.Piece[node]` labels each
  floor's connected piece (`:53`).
- Kits are whole multiples of `K.GRID` = 256, and the door is in the +x wall (`sv_kits.lua:1-19, 57-64`).

Decision:
- `Colony.Candidates(settlement, kind, floorAt)` (pure, in `sv_colony_site.lua`, with the reach ladder, `Colony.Home`,
  `Colony.Expand` and `Colony.Obstacles`) returns the lattice points with step `K.GRID` on the settlement's home floor
  (the floor under the centre, else the nearest floor out to the widest reach) inside the claim radius, nearest the
  centre first (so the 256 cap cuts the far ones), at most
  `P.MAX_CANDIDATES`. Yaw is the multiple of 90° that turns the door (+x) most toward the centre; the HQ, at the
  centre, takes the base's yaw rounded to 90°. The half-cell offset is applied **after** the turn, per world axis: a
  kit's world extent on an axis is W or D cells depending on the yaw, and an even count on that axis moves it half a
  cell (the 1x2 depot is the case that shows it).
- **Centre criterion** in `P.Score`: `Want.Centre` weight and `Want.CentreAt` / `CentreSpread`, a bell on the distance
  from `ctx.Centre` (Influence field; the same shape as the road bell). HQ: CentreAt 0, high weight. Houses: a ring
  just outside the HQ. This replaces the "nearest first packs it" assumption, which the placer does not honour.
- The base entity goes into `ctx.Structures` as a one-piece structure from its bounding box
  (`TW.Structure.New`), so the overlap refusal keeps the HQ off it.
- `floorAt(x, y, z)` is injected. In engine it returns the nearest Ways floor's z and piece. A candidate with no floor,
  or a floor in a piece other than the centre's, is dropped. Ground the soldiers cannot reach is never built on. The
  placer still traces the real ground through its probe.
- The ring and sector-cell options are rejected. A ring gives no common alignment. Sector cells exist only once
  territory is laid and are 10 to 20 times too coarse.
- `YardProbe` moves to `TW.Placer.EngineProbe` in `sv_placer.lua`, and `sv_war_place.lua` calls it. One probe for
  every placement; this is the "seven placement methods" condensation. `sv_placer.lua` must stay headless-loadable,
  so the trace table, the `bit.bor` mask and the three Vectors are built on the first call, not at file scope.
  sv_placer is already in the terrain layer (`layers.py:48`) but **not in the loader**.
- Placement runs in a `TW.Job` that calls `TW.Yield()` between candidates, never in the tick itself (CLAUDE.md:
  performance first, heavy work off the main thread).

## 4. Roads

Evidence:
- Ways is ready before any founding (see 2), and once per map it is a disk load.
- `W.Find(a, b)` returns nil when either end floor is blocked (`sv_ways_path.lua:99`), and A* never steps on a blocked
  floor (`:120`). A standing structure blocks its footprint plus 16 u (`ROUTE_MARGIN`, `lua/entities/tw_structure.lua:72`).
  A structure with nothing standing does not block (`:41`).
- `K.Door(st)` is the middle of the front wall's gap, on the footprint's edge (`sv_kits.lua:58-64`). The floor under it
  is inside the structure's own block once the foundation stands.
- `W.Request(from, to, cb)` takes world positions, snaps them with `W.Nearest`, retargets across pieces, and answers
  through the background `ways_path` job (`sv_ways_path.lua:157-182`).
- The placer's road term is only a bell on distance (`sv_placer.lua:85-98`). Nothing refuses a footprint laid on top of
  a road.

Decision:
- A road starts at `Colony.DoorFront(st)`: the door pushed out along the facing by `ROUTE_MARGIN + W.Spacing` (16 + one
  floor spacing). That point is outside the building's own block. The road ends at the nearest existing road point,
  or at the HQ's door front for the first road.
- The road is computed when the building's foundation stands, so its own block is already in the graph. Engine:
  `W.Request`. Headless test: `W.Find` on a flat flooded grid with blocks.
- The road's steps are thinned by tolerance (changed in the unit 2 review, 2026-12-03): a step is dropped only while the
  shortened road stays within `ROAD_TOL` (16 u, the route margin) of every step it skips. Points kept 128 u apart cut
  building corners in the test. The points are appended to `settlement.Roads`, capped at
  `P.MAX_ROADS` (512) for the whole settlement, so the placer always reads every point. Consecutive points of one
  road form a segment (a road is stored with its segment breaks).
- The placer gains one impossible criterion: **"road"**, any road **segment** that crosses the footprint grown by half
  the Lane (a segment against the turned rectangle, not points alone: 128 u apart, points miss a corner). A later
  building cannot cut an earlier road. That is the report's "high cost for crossing a building", turned around for
  the building side.
- A queued request can vanish: `W.Drain` runs only requests of the current `W.Gen` and has no else branch
  (`sv_ways_path.lua:187-199`), so a Ways rebuild or `W.Adopt` drops callbacks. Each road therefore has a deadline in
  the ledger (`ROAD_WAIT`, *tunable* 30 s). Past it, or on a nil answer, the building counts as unconnected and the
  request is asked again on the next tick, at most `ROAD_TRIES` times (*tunable*, 3). The gate counts unconnected
  buildings, so a failure is visible.

## 5. People: count or entities

Evidence:
- The report: "a settlement's people live as a count, plus a small Budget of promoted entities", and "the carriers are
  the proof, not the mechanism" (`dev/reports/Living civilization sandbox design.md`, sections on life and detail).
- `Inf.SpawnSquad(base, atPos, role, count, work)` spawns a squad of the base's kind at a point. It is bounded by
  `Inf.NPCCap()` (`sv_infantry.lua`). A `work` squad (the crew) takes only the room `Inf.SpareRoom()` leaves, after one
  squad's room for every side short of its standing army; an army squad that finds no room releases the oldest crews
  (`Inf.MakeRoom`) and fields on its next try. The global cap defaults to 24 and is scaled by `Gov.MaxNPCs`
  (`sh_config.lua:57`, `sv_governor.lua:35-39`).
- `ENT:Seat(pos)` pins a `tw_soldier`'s goal. An order given through the schedule is replaced by the seat
  (`tw_soldier.lua:137, 152-155`), and a seated soldier does not flee (`:161`). Not covered: a creature's `Melee` sets
  its goal directly (`:500-501`), and `StopGoal` (`:647`). The supply runner and emplacement gunners use it. The
  default infantry engine is `tw_soldier` (`sh_config.lua:56`); with `tw_infantry_engine 0` a member is an HL2 NPC
  with no `Seat` (`sv_infantry.lua:289-290`). `Inf.SpawnSquad` returns nil while the `inf_warmup` job runs (`:376`).
- Other systems take any squad of the base: `Inf.AssignEscorts` (escort, hunt, guerrilla, garrison through
  `E.GarrisonFor`; `sv_infantry.lua:730-764`), `Em.PickGunner` (no seat check, then `Seat` over ours;
  `sv_emplace.lua:80-83, 374`), surrender of a `Ripe` squad that changes its `Base` (`sv_infantry_ride.lua:173,
  195-208`), merging a `Weak` squad (`:216-239`), and the director's deserters (`sv_director.lua:537-546`). One
  exemption already exists: a squad with `s.Errand` later than now keeps its own order (`sv_infantry.lua:742`, the
  director's convoy).
- The supply runner carries a crate as a parented `prop_dynamic` (`sv_supply.lua:114-132`). The fort's work crew
  rule: a site builds only while a friendly squad stands in it (`F.Crew`, `sv_fort.lua:206-210, 482-483`).
- `Inf.Produce` counts every non-prisoner squad of the base toward its rifle cap (`sv_infantry.lua:566-567`).

Decision:
- **The ledger is in `sv_colony.lua`, pure Lua.** People, beds, births, the builder's work and the carriers' trips are
  numbers and timers. A trip takes route length / `CARRY_SPEED` (*tunable*, soldier run speed). They run identically
  with no entities at all: that is unit 7's off-screen routine, built now.
- **The crew shows it.** Each settlement keeps at most `CREW_MAX` real soldiers (*tunable*, 3: one builder and up to two
  carriers, never more than its people), one squad from `Inf.SpawnSquad(side, doorFront, "rifle", n, true)`, marked
  `squad.Work = settlement`. Each member is seated: the builder at the active site's door front, a carrier at the
  depot and then at the site, in step with his trip in the ledger. A carrier wears the supply runner's crate.
  `sv_supply.lua`'s crate code becomes `Sup.Crate(soldier)` / `Sup.Uncrate(soldier)` so both share it.
- **The crew is on a standing errand** (Order mechanism, no new flag for other modules): `squad.Errand = math.huge`.
  `AssignEscorts` already honours it. `Ripe`, `Weak` and `Desert.Target` learn the same rule ("a squad on an errand
  is taken"). `Em.PickGunner` skips a seated member, as `Sup.PickRunner` already does (`sv_supply.lua:35`).
- `Inf.Produce` skips `squad.Work` the way it skips prisoners. A crew fills no war slot. `squad.Work` is read only
  by Produce and the colony.
- A crew is shown only when the base's kind has seated bodies: `member.Seat` exists (the `tw_soldier` engine) and the
  kind is neither a swarm nor creatures (`Arch`). Otherwise the ledger runs alone. A nil `SpawnSquad` (warm-up, cap)
  is retried on a later tick.
- Entity bound per settlement: structures ≤ `STRUCTURES_MAX` (*tunable*, 12), soldiers ≤ `CREW_MAX`, one crate per
  carrier. Settlements per side ≤ `SETTLEMENTS_MAX` (*tunable*, 3). Soldiers stay under the global `Inf.NPCCap`. A crew
  the cap refuses is simply not shown; the ledger goes on.
- A crew member's death in unit 2 only shrinks the shown crew (respawned at the next tick if allowed). Losing a load to
  a killer, as supply runs do, comes with the war (unit 3).

## 6. Placer sociability

Evidence: the placer scores slope, road bell and height dominance, with hard refusals for ground, water, steepness,
overlap within `Lane`, and (new) road (`sv_placer.lua:100-131`). The report's sociability is an attraction at a
preferred distance to other buildings (settlements section).

Decision: the only sociability in unit 2 is the Centre bell (section 3). The placer keeps the highest score, so
candidate order alone does not pack anything. `Lane` keeps the gap, doors face inward, and houses gather along the
roads that radiate from the HQ (house `RoadAt` 256, `sv_kits.lua:16`). If the gate watch reads as scattered, the full
term is one more criterion in `Placer.Score`, a bell on distance to the nearest structure. It is a taste question for
the owner at the gate, not a blocker.

## 6b. When the base goes

Evidence: `TW_BaseRemoved` fires from the base's `OnRemove` (`lua/entities/tw_base/init.lua:199`). Infantry removes
the base's squads (`sv_infantry.lua:777`), and forts remove everything the base dug (`F.BaseRemoved`,
`sv_fort.lua:616-618`). `War.End` removes war-made bases (`sv_war.lua:118-119`).

Decision (Handle): a `TW_BaseRemoved` hook in `sv_colony_run.lua` drops the base's settlements and removes their
structure entities, as forts do. Their Works entries go with the entities. They are not turned into ruins: a base that
is removed was taken off the map, not destroyed in play.

## 7. The founding ladder and births (2b-2d data)

- Order (Ladder): HQ, house, depot, workshop, then houses while `People >= Beds` and structures < `STRUCTURES_MAX`.
  One build at a time per settlement.
- Start: 4 people (MineColonies default); the HQ gives 4 beds (`sv_kits.lua:15`).
- Births (MineColonies `ReproductionManager`): needs a free bed and at least 2 people. The next birth comes in
  `300 + rand(0, 600) s`, scaled by `People / Beds`, so births slow as beds fill (*tunable*; a test scale shortens it).
- Builder: works the site's delivered stock into `TW.Structure.Work` at `BUILD_RATE` (*tunable*) points a second.
  With no stock the builder's state is `"idle"` with `Why = "no supply"` (the stall rule: a state, not a number).
- Carriers: need a finished depot. A trip takes `LOAD` (*tunable*) from the purse via `Colony.Spend`, then adds it
  to the site's stock after the trip time. With no depot there are no trips, and nothing is delivered. Before the
  depot stands, **every** build (HQ, the first house, the depot itself) is paid straight from the purse (the
  bootstrap: nothing can be carried before the depot exists; paying only the HQ would leave the first house stalled
  forever, since it comes before the depot in the Ladder). Changed 2026-12-03 in STATE 2c.
- Roads (2g, as built, then fixed in the review): the first building (no road yet; the HQ, built or still being built)
  is the root and connects at once, its door front the first road point. `Colony.RoadAsks(s, now, spacing)` lists the
  requests due; `Colony.RoadAnswer(s, st, token, steps, now)` takes an answer, ignoring one for an older request. A
  nil answer (no route, or Ways busy or not ready) waits `ROAD_WAIT` before the next try. `Colony.RoadReset(s)` gives
  waiting buildings their tries back on a new Ways graph (the run tick calls it when `W.Gen` changes). A road that
  cannot be stored (all `MAX_ROADS` points used) leaves the building unconnected ("roads full"), never falsely done.
- Losing a building (Handle): `Colony.Lose(s, st)` drops a ruined or removed building, its beds and its road link, so
  the Ladder asks for it again. The run tick calls it when a structure is ruined or its entity is gone. A ruined build
  is dropped by `Colony.Work` itself and never paid.
- Placement wants (review): the hq kit carries `Centre = 2, CentreAt = 0, CentreSpread = 512`, the house kit
  `Centre = 1, CentreAt = 512, CentreSpread = 384` (*tunable*). An even kit's half cell goes toward the centre, so its
  door faces the centre from where it really stands.
- Run tick (2k, as built, `sv_colony_run.lua`): a `TICK` (2 s) timer, only with `tw_enabled` and `tw_colony`; with no
  ready Ways graph or `tw_ways 0` it does nothing and `Stats().Why` is `"no ways"`. Each active base without a settlement
  founds its first one at its position and yaw (`Colony.Found`, once a side). A settlement with no build starts the job
  `colony_place_<id>`: `Placer.Best` over `Colony.Candidates` (floors from `W.Nearest` with loose bounds, piece from
  `W.Piece`), with the base's bounding box and the settlement's works as structures to keep clear, its roads, its
  centre and the kit's Want, yielding (`TW.Yield`) after each candidate. No site: `Why = "no site for <kind>"` and
  another try after `NO_SITE_WAIT` (30 s). The site becomes a `tw_structure` (`SetStructure` before `Spawn`) and the
  build. Each tick: works and build whose entity is gone are lost (`Colony.Lose`), `Colony.Work(s, TICK)`, then
  `ent:Rebuild()` when the build's stage changed, `Colony.Births`. Roads and carriers in the tick: 2k2.
- The probe's base (2j, settled): no profile kept 0 posts, so the owner chose a new `settler` doctrine
  (`sh_doctrine.lua`: Posts 0, no forts or nests, never launches an offensive). `D.Of(side)` reads
  `D.Live[side].Name` first; the `--colony` probe sets it. `D.Think` adapts nothing with fewer than 2 bases. With rivals
  (unit 3) `D.Adapt` returns a stance doctrine or the faction's home profile, never `settler` (`sh_doctrine.lua:175-187`),
  so a settler loses its doctrine at the first pass: it is to be exempted like `swarm` then. The probe's memo carries `Killed`/`Lost` (0), which
  `D.Think` subtracts from.
- The crew (2l, as built): `SpawnSquad(base, home, "rifle", 1, true)` for the leader, then `Inf.AddMember(squad,
  kind.Weapons[1], spot)` one a tick up to `min(CREW_MAX, People)`: an explicit weapon keeps creature specialists
  (a combine hunter, a rebel vortigaunt) out of the crew. Home is the build's door front, else the first finished building's (the HQ while it stands), else the centre.
  Each new member's spot is a soldier's hull traced to the ground on a ring round home: spawned at the raw door
  front (on the slab's height, two at one point) members stood stuck for good. Seats change only when the target
  does (`ENT:Seat` restarts the run). Settled (GLuaTest `TW: Colony: The crew ...`): within 30 s every member stands
  within 128 u of his seat, the builder and the carriers sharing a door front included, so a seated builder blocks
  nobody's way; three `Inf.Plan` passes leave the crew its base, no escort, no garrison and the colony's seats.
- Expansion (2m, as built): when `Place` finds no site, or the best scores under `FOUND_FLOOR` (0.35, *tunable*),
  `Colony.Expand` founds one child settlement: the nearest lattice point 1 to 1.5 radii out (16 cells at most) in no
  settlement's radius, not in a sector another side holds, and on the home floor piece (`W.Nearest`, `W.Piece`). One
  child a settlement, `SETTLEMENTS_MAX` a side. Nearest, not best: a cramped settlement grows next door.

## Open (unverified, with what would settle it)

- Founding in a map corner: belongs to unit 3's war start. Settle by moving `War.Place`'s anchor there and running the
  2-side swarm.
- Settlements and their structures are not saved across a map change. Ruins persist through Works. Settle in the
  persistence unit (after unit 3) by saving `Colony.Export()` next to `sv_persist.lua`.
- Whether the colony is absorbing to watch, and whether the layout needs sociability: owner, at the 2n gate.
- Review of this record: a fresh read-only reviewer checked it against the source on 2026-12-03 (11 findings). All
  are folded in above; its correct citations were left as they were.
