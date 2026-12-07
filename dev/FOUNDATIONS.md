# Foundations: the bare minimum, done right

Owner, 2026-12-06 23:02: "I'm worried you'll start doing steps and get into depth loops. The bare minimum
implementation of all of this hypothetically isn't very much work. All you need is the bare minimum information to
implement the foundations correctly."

**Working rule.** Build every foundation below at its smallest correct size before deepening any of them. Check only
the one fact a foundation cannot be built without. A foundation is done when real code can stand on it and a test
says so; depth (more kinds, polish, tuning) waits until all of them exist.

**The root (owner, 23:04 and 23:06).** "You need to first know the player's entire vision" was one example: "the other
pillars need that too. We need to bring them entirely down into actual reality." Every pillar first knows its whole
truth, read from the real game, and decides only from it. Nothing guesses.

| Pillar | Its whole truth | Where reality gives it | Today |
| --- | --- | --- | --- |
| Players | What each player sees and hears now, could soon, and has witnessed | his eye position and view, the engine's visibility test or traces, sounds played near him | partial: `PB.SoldierWatched` (distance and a view cone only) |
| Minds | The same for every soldier, squad and general: what it sees, hears and knows, never more | the same mechanism as Players, one Observer per mind | partial: target scans, intel (`sv_intel.lua`) |
| Map | What every place is and what it is good for, and its surfaces' materials | traces and the walking graph (`sv_reading.lua`) | written, not in the game |
| Install | Every content pack, addon, gamemode and limit present: models mounted, ACF or not, SProps or not, tick and entity budget | `file.Exists` and `file.Find` on GAME, addon tables, `ents.GetEdictCount`, the tick | partial: dev tools (`tw_live_games`, `tw_live_content`), problem checks (`sv_netcheck.lua`, `sv_problems.lua`) |
| Bodies | Every fighter's and machine's state: where, what kind, health by part, weapons | the rows and body sheets (ACF's entities when present) | partial: soldiers and ACF vehicles, no common sheet |
| Forces | Each force's origin, purpose, school and souls | the premise, written once per world | missing |
| History | Everything that happened, who did it, where | the chronicle, saved per server | partial: campaign and director events (`sv_campaign.lua`, `sv_director.lua`) |
| Cost | What the machine is spending: tick ms, garbage per second, entities, client FPS | `SysTime`, `collectgarbage("count")`, `ents.GetEdictCount`, the live report | partial: report.json, the governor |

One mechanism covers the first two rows: an Observer (Now, Soon, Known over the Reading's cells) for every perceiver.
A player is the Observer whose Known the world must never contradict (VISION "Quality").

| # | Foundation | Smallest correct form | The one fact to check first |
| --- | --- | --- | --- |
| 0 | Observers | The block above: per player Now, Soon and Known over the Reading's cells; three queries | how to test cell visibility cheaply: GMod's own visibility set test from a player, else a cell-to-cell visibility table traced once per map from the Reading |
| 1 | Rows | Fighters as numeric arrays (X, Y, Z, Kind, Side, HP, Goal, Tier, Soul); add, remove, iterate; no Vectors | none (pure Lua) |
| 2 | Tiers | `Tier(row)` from Observers: Body if any player's Now or Soon holds its cell, else Abstract; bind a row to a tw_soldier, unbind back to the row | cost to create and remove one tw_soldier (decides the margin and the cap) |
| 3 | Body sheet | One record per fighter or machine: armour per face, vitals, weapons; `Hit(sheet, dmg, where)`; TW rules by default, ACF fills it when present | none (pure Lua); ACF side later |
| 4 | Kinds | `sh_arch.lua` rows carry everything a kind needs (exists); add the missing Half-Life 2 kinds as rows only | none |
| 5 | Story records | Soul `{ Id, Name, Nature, Strength, Deeds }`, Event `{ T, Kind, Who, Whom, Where }`, Premise `{ Seed, Forces }`; saved per server | where TW persists today (sv_persist.lua) |
| 6 | Say | `Say(speaker, kind, ctx)`: text now, a stock sound when one fits | none |
| 7 | Builder | `Build(shell, parts, palette, seed)` -> list of props; client draws it | that a map material shows on an SProps model (one block, one map) |
| 8 | Reading | exists (`sv_reading.lua`); wire it into the loader with the reused trace tables | none |

Four facts in all (rows 0, 2, 5, 7). Everything else is pure Lua that the headless tests can prove.

Not foundations (they wait): flow fields, the Drawn tier, fitting abstract fights, flight, the bare-GMod chassis
physics, the past simulation, every polish item. Each sits on a foundation above and can be added without changing it.

## Paths, bottom to top, in the prototype battle (rp_city17_build210)

Owner, 23:08: "for all of these deepen into direct paths in our specific example from bottom to top level." Each pillar
on the same five levels: the engine gives -> TW knows -> the rule -> the world does -> the player sees. "(check)" marks
an engine call not yet verified in this game.

**Players.** Eye position and aim (`Player:GetShootPos`, `Player:GetAimVector`); `util.TraceLine` to the Reading's
cell centres; sounds by position (`EntityEmitSound` hook, check) -> per player Now, Soon, Known over the cells ->
a row is a body if its cell is in Now or Soon; nothing may contradict Known -> the Combine squads in the concourse
are bodies, the antlions past the canal stay rows -> standing in the cobbled street outside the station he sees
real soldiers at the doors, never sees one appear, and the APC he saw burning at minute 2 is still there at minute 20.

**Minds.** The same traces from each soldier's eyes (`Entity:EyePos`) and the same sounds -> per squad Known: last
seen and last heard enemy positions -> a squad fights only what it knows and searches where it last knew it ->
rebels who heard shots in the hall move to where the shots were -> when he breaks sight and moves, they search
where he was, not where he is.

**Map.** `util.TraceLine` down and out from each spot (`HitTexture`, `HitSky`), the walking graph -> 534 spots
(interior, street, choke, roof, edge, wall, open), built or grown, the surface materials around each site -> the
native force settles interior, watches from roofs, fights for chokes -> the Resistance holds the station's rooms
(the concourse reads interior since tonight's fix) and the barricade-wall top -> he sees rebels in the station's
rooms and on the wall, and the fight bunch up at the narrow fenced passage.

**Install.** `file.Exists` on GAME (SProps: yes, 21 rectangle folders), mounted games (`engine.GetGames`: Half-Life 2,
both episodes, CS:Source), `ACF` present or not, `ents.GetEdictCount`, the tick -> one profile -> every force uses
the best form it allows: every kind whose model is mounted, SProps for the Builder, ACF bodies only with ACF ->
hunters walk with the strider because Episode Two is mounted -> on his PC hunters guard a strider; on a bare install
the same battle runs without them and nothing is missing or broken.

**Bodies.** Rows of numbers; a `tw_soldier` when the row is a body; `FireBullets` and damage hooks; ACF's own parts
when ACF is there -> each fighter's and machine's body sheet (armour per face, vitals) -> one `Hit(sheet, dmg, where)`
for everyone, the same result for a row as for a body -> a shot through the rebel technical's engine kills its
engine vital and it stops -> he shoots at the vents (which the Builder only puts over the engine) and the truck dies.

**Forces.** A seed, `game.GetMap`, the Reading's tally -> the premise: Combine sent to hold the station; Resistance
native to these blocks; antlions emerged from the canals -> each force acts on its purpose: the Combine holds a
line and does not chase across the city, the Resistance never leaves -> the Combine fortifies the station square,
the Resistance raids its supply -> he hears once on the radio that Overwatch is to hold the station, and watches
occupiers act like occupiers.

**History.** Writes to the server's data folder (where TW saves today: `sv_persist.lua`, check), death and damage hooks ->
events (time, kind, who, whom, where) and souls with their records -> marks are stamped from events (a wreck where an
APC died); souls return next map with their nature and strength -> the short past run leaves a wreck in the square and
graves by the canal before the first frame -> he finds the wreck before the fight starts, and the commander who
killed him yesterday comes back, named on the radio.

**Cost.** `SysTime` per tick, `collectgarbage("count")`, `ents.GetEdictCount`, client frame time, the live report ->
the budget: 15.15 ms a tick at 66 (tonight's average 15.0), the 44 ms collector step, userdata made per second by
caller -> the body cap and the update slice come from measured cost; hot paths make no userdata -> the horde of rows
grows until the budget holds; bodies stay at the cap -> hundreds fight across the city while he keeps 66 ticks and
60 FPS.

## Getters and how far to trust them

Owner, 23:09: "deepen even more to the exact layers and getters of these information. How do we get any of this
information? How reliable is the information that we are using?" Grades: **exact** (the engine's own fact),
**good** (right, with a known error), **weak** (needs a cross-check), **open** (not yet checked in this game).
Sources: the Facepunch wiki pages named, TW's code, tonight's live measurements.

**Players** (server)
- `Player:GetShootPos()`, `Player:GetAimVector()`: eye position and aim. Good: what the server believes, one ping
  behind the player; a zoomed scope or a camera through `GetViewEntity` changes what he really sees.
- `Entity:TestPVS(point)` (server): is a point in his Potential Visibility Set. Good as a cheap first filter: the set
  is coarse and generous, so "not in PVS" means not seen; "in PVS" means maybe. It ignores `AddOriginToPVS`.
- `util.TraceLine{ mask = MASK_VISIBLE }`: "anything that blocks line of sight for players". Exact for that one ray;
  a cell judged by one ray to its centre can be called hidden while its edge shows. Tonight a query took 10 to 50
  microseconds.
- Hearing: `GM:EntityEmitSound(data)` gives `data.Pos` and `data.SoundLevel`; it is not called for scripted
  sequences. Gunfire: `GM:EntityFireBullets` / `GM:PostEntityFireBullets`, for whatever uses `FireBullets`
  (not ACF's own shells, which need ACF's hooks). Good for what passes through them; open for anything else.
- Known (what he witnessed): TW's own record. Exact by construction.

**Minds** (server)
- `Entity:EyePos()` for the eye (open: what a NextBot returns), the same traces with `MASK_BLOCKLOS` ("anything that
  blocks line of sight for AI"), the same sound and bullet hooks. Same grades as Players.
- Known: TW's own. Exact, and by rule never more than these getters gave.

**Map** (server)
- `util.TraceLine` result: `HitPos`, `HitNormal`, `HitSky`, `StartSolid`, `Entity`: exact per ray.
- `HitTexture`: the surface material on brushes (tonight: `PLASTER/PLASTERCEILING008A`, `TOOLS/TOOLSNODRAW`); on a
  displacement it reads `**displacement**` and on a prop `**studio**`. So the map's palette for the Builder is exact
  for brush walls and floors and missing for terrain and props.
- `util.PointContents` with `CONTENTS_WATER`: exact.
- The classification on top (`sv_reading.lua`): weak until seen. Tried on 9 maps, looked at on 3; 6 faults found and
  fixed tonight (trees as walls, space under terrain, sealed cavities, a roofed hall as street, two more).

**Install** (both realms)
- `IsMounted(game)` (uses `engine.GetGames`): exact for mounted games.
- `file.Exists(path, "GAME")`: exact for one model or file (SProps: true on the owner's PC).
- `engine.GetAddons()`: the subscribed Workshop addons with a mounted flag; folder addons are not in it.
- `ACF` present: the global table, as TW checks today. Good.
- `ents.GetEdictCount()` (networked entities, limit 8192), `engine.TickInterval()`: exact.
- Weak spot: the server's profile is not a client's. A client without SProps sees errors where the server sees plates,
  so the usable profile is what the server and every connected client share. Each client reports its own on join
  (to build).

**Bodies** (server)
- Rows: exact by construction (TW's numbers).
- `GM:EntityTakeDamage(target, dmginfo)`: `GetDamage`, `GetDamageType`, `GetDamagePosition`, `GetAttacker`,
  `GetInflictor`; also `NEXTBOT:OnInjured`. Good: attacker and inflictor can be the world or invalid; where a blast
  "hit" is its centre, not a part (open: how each damage type fills the position).
- Bullets: the `Callback` in the bullet table gets the trace result (`HitPos`, `HitGroup`) and the damage info before
  damage is applied. Exact for where a bullet hit, which is what the body sheet's faces need.
- With ACF: ACF's own damage hooks (`ACF_OnDamageEntity`, already used by TW). Good, version-dependent.

**Forces** (server)
- `game.GetMap()`: exact. The seed: TW's own number. The Reading's tally: as good as the Reading.
- The premise is invented, so it is true by definition; its only risk is a wrong input (a misread map).

**History** (server)
- `file.Write` / `file.Read` on `DATA` with `util.TableToJSON` / `util.JSONToTable`: how TW saves today
  (`sv_persist.lua` per map, `sv_campaign.lua`), with size caps and a cleaner that keeps only well-formed records.
  Good: survives restarts; anything not yet written is lost if the server crashes; files are untrusted input.
- Deaths: `GM:OnNPCKilled` (TW's soldiers still call it), `GM:PlayerDeath`, ACF's hooks. Good.

**Cost** (both realms)
- `SysTime()`: exact, high resolution. `collectgarbage("count")`: exact for the Lua heap only, not the engine's
  memory. `ents.GetEdictCount()`: exact. Client `RealFrameTime()`: exact.
- Weak spot: on a listen server the server tick and the host's frames share one machine, so they move together;
  another addon's cost shows up in the same numbers (the live report names callers where it can).

What is least reliable, in order: the Reading's classification (until each kind is seen on several maps), hearing
beyond `EmitSound` and `FireBullets`, a client's content versus the server's, and where non-bullet damage landed.

## The cheapest way to get each truth (owner, 23:13)

"Research the absolute cheapest possible methods to get the bare minimum information we need." One principle runs
through all of it: **ask the engine for what it already precomputed, turn it into plain numbers once per map, and
at run time only look numbers up.** Engine objects (Vectors, CNavArea handles, tables) are made at load, never per
tick (they are userdata: the collector's stall grows with them).

| Truth | Cheapest source | Cost at run time | Paid once | Fallback |
| --- | --- | --- | --- | --- |
| What a player or mind can see | **Navmesh visibility**, computed when the navmesh was generated: `CNavArea:GetVisibleAreas()`, `IsPotentiallyVisible`, `IsCompletelyVisible` (server). At load, each Reading cell and each row gets its nav area's id (`navmesh.GetNavArea`, `CNavArea:GetID`), and every area's visible list becomes a set of ids | one table lookup per cell; a view cone is a dot product on numbers | one walk of the navmesh at load, cached to the data folder | no navmesh: trace Reading cell pairs once, a few per tick, cache to the data folder; until done, the PVS alone |
| Coarse "could it be seen at all" | **PVS**, compiled into every map: `Entity:TestPVS(point)` (server), a bit test | one engine call per test | nothing | none needed: every map has one |
| Exact sight, only when acting | one `util.TraceLine` before a shot is fired or taken (needed anyway to shoot) | 2 us with reused tables (measured), only on fire | nothing | none |
| What is heard | TW writes a noise record itself whenever its own fighters shoot or something explodes (it is their author); players' shots through `GM:EntityFireBullets` filtered to players | one append per shot | nothing | no global sound hook (it fires for every sound in the game) |
| What a place is | the Reading, once per map, cached to the data folder (as Ways already caches floors); the map's materials come from the same traces' `HitTexture` | zero (loaded) | the Reading run (gm_genesis: 405 ms for 3202 spots) | none |
| What is installed | `IsMounted`, `file.Exists` on GAME, `engine.GetAddons`, `ACF` present, once at load; each client sends its own once on join | zero | a few calls at load and per join | none |
| Where everyone is | the rows (TW's own numbers); a body's position read once per think, round-robin, only for Body-tier rows | arithmetic | nothing | none |
| What was hit, where | damage hooks (`GM:EntityTakeDamage`), and the `Callback` TW puts on its own bullets (gives `HitPos`, `HitGroup`) | only when damage happens | nothing | ACF's hooks with ACF |
| The premise | computed once from seed, map name and the Reading's tally | zero | once per world | none |
| History | events appended in memory; one JSON write when something changed, at most every 30 s, and at shutdown | one append per event | nothing | none |
| What it costs | `SysTime` around TW's own scheduler slice; `collectgarbage("count")` and `ents.GetEdictCount()` once a second | a few calls a second | nothing | none |

To check in the game before building on it (one each, minutes):
- Does the navmesh of gm_genesis and of rp_city17_build210 actually carry visibility (`GetVisibleAreas` non-empty, and
  sensible for two areas seen on screen)? Navmeshes generated without that step would return nothing.
- The cost of one `TestPVS` and one `GetVisibleAreas` call (time 1000 of each with `SysTime`).

## Level 1 built: what the engine gives, every pillar (2026-12-06 23:30)

Owner, 23:24: "build every system in order a level at a time and see how they come together." Level 1 (the engine
gives) is `lua/tw/sv_truth.lua`: one getter per pillar returning plain numbers, and three rings (noise, damage, deaths)
plus a cost sample each second, filled by hooks that only observe. `tw_live_truth` (dev) reads all eight at once into
data/tw_live/truth.json. Headless: dev/tests/truth_test.lua (4 passed).

First read, cmdr_nova, one player, no battle running:

| Pillar | Level 1 read | Read cost |
| --- | --- | --- |
| Players | eye, aim, nav area 1855 | 0.01 ms |
| Minds | no soldiers in the world | 0.06 ms |
| Map | 13 711 nav areas; 50 of 51 sampled carry a visible list, 535 areas each on average; player stands on a displacement | 2.8 ms |
| Install | hl2, cstrike, tf mounted; SProps (13 folders); ACF; 144 addons; 3203 of 8192 edicts; 15 ms tick | 5.3 ms (once) |
| Bodies | no soldiers, no damage yet | 0.06 ms |
| Forces | map and a seed made once and kept (data/tw_truth/seed.txt) | 1.1 ms (first time) |
| History | 40 map files kept; no deaths yet | 0.3 ms |
| Cost | first sample one second after load | - |

The checks, answered:
- Navmesh visibility exists on cmdr_nova and is rich: sight can be a lookup. `GetVisibleAreas` costs 18 us and builds a
  table of ~560 areas each call, so it is read once per area at load into id sets, never at run time.
- `TestPVS`: 0.33 us. A trace with reused tables: 2 us (the earlier 10-50 us was with fresh tables).
- Open: Episode One and Two are not listed as their own games; the 2024 Half-Life 2 update folded them into hl2, so
  whether hunters and other episode models exist is checked by `file.Exists` on a model, not by the game list.
- Open: rp_city17_build210's navmesh is not checked yet. Minds, Bodies and the rings need a fight to read.

With a fight (`tw_arena combine 6 rebels 6`, then zombies against rebels; owner away, run through the file channel):
- Minds and Bodies read: up to 70 soldiers, 0.1 ms. `EyePos()` on a tw_soldier is 36 u over its feet (the middle of
  its box), so the eye is TW's own: feet + 60, the height its shots start from (fixed in sv_truth.lua).
- Noise: 138 shots, all TW soldiers. Damage: 71, but 8 of 53 had no position (0, 0, 0): where a hit landed is weak
  for some damage, as expected.
- Deaths: none recorded. TW soldiers never reach `OnNPCKilled`; they call `TW_NPCKilled` (hooked now). After that fix a
  second 50 s fight added no shots, damage or deaths at all, so either nobody fought or a hook ran before ours and
  returned a value (GMod stops at the first hook that returns one). Open, and it matters for all three rings: an
  observer hook must be one nobody can cut off, or the events must come from TW's own code.
- Cost: the worst gap between two ticks in each second was ~50 ms (median) through the fight, with the heap at
  170-190 MB. The game may have been in the background with nobody at the PC; read again with the owner present.

## Level 2 built: what TW knows, every pillar (2026-12-06 23:55)

`lua/tw/sv_know.lua` (server) and `lua/tw/cl_know.lua` (client), built only on level 1. Soldiers now report their own
shots, bullet hits and deaths (`TW.Truth.Shot/Hit/Died` in tw_soldier.lua), so no other addon's hook can cut them off.
`tw_live_know` writes data/tw_live/know.json. Headless: dev/tests/know_test.lua (6 passed). Read on cmdr_nova, combine
against rebels, owner away:

| Pillar | What TW knows | Measured |
| --- | --- | --- |
| Map | 1483 cells (512 u, 128 u storeys) from 13 711 nav areas; each cell's seen set as 47 words | built in 982 ms of work, 3 ms a tick; a cell sees ~178 others |
| Players | his cell, Now (96 cells), Soon (332), Known (witnessed happenings) | 148 witnessed in 50 s of fighting |
| Minds | per side: Now (335 and 308 cells), and where each enemy side was last seen or heard | each side knew the other's last shot |
| Bodies | rows: 45 fighters as numbers; 40 stand on a cell (5 have no nav area under them) | 0.13 ms a second for all of level 2 |
| Install | server profile, each client's report, and what all share (SProps, Episodes, ACF; now Providers, see level 3) | the client's report arrived |
| Forces | sides with their souls (combine 15, rebels 30), the seed | |
| History | deaths kept in a chronicle, loaded at start, saved per map at most every 30 s (data/tw_know) | 9 deaths kept |
| Cost | tick, worst gap (49 ms), heap growth (~1 MB/s in the fight), edict room, level 2's own cost | |

Found and fixed on the way: rings kept from level 1 lacked the new column, and pushes failed 9403 times for 108 s
(fixed by giving old rings the column); a new side began without a soul count; Soon stayed empty when the cells were
not yet built at a player's first reading; a client told the server before the message name reached it after a reload.
The level-1 mystery is answered: the zombies-against-rebels arena never engaged (twice), not a cut-off hook.

Open for level 3: Known for a player is generous (every shot within 3000 u is "heard"); a ~48 ms worst tick comes once
a second in every fight read (not from levels 1-2, which cost 0.1-0.2 ms; its cause is unread); the cells are rebuilt each map
load (982 ms of work) until cached; 5 of 45 fighters stood where no nav area is.

## Level 3 built: the rules, every pillar (2026-12-07 00:30)

`lua/tw/sv_rules.lua` (`TW.Rules`): eight pure rules over level-2 numbers, and `R.Decide()` once a second, which writes
every decision to `R.Now` and changes nothing in the game (level 4 applies them). `tw_live_rules` (dev, in
`lua/tw/dev/sv_live_truth.lua`) writes them, summed per pillar, to data/tw_live/rules.json. Headless:
dev/tests/rules_test.lua (32 passed); truth_test 4 and know_test 6 still pass.

| Pillar | The rule (smallest correct form) |
| --- | --- |
| Players | `R.Tier(cell, viewers)`: Body if the row's cell is in any player's Now or Soon, or it has no cell (Cell 0), or a player's own sight is unknown; else Abstract. `R.Witness`: a row in his Now is witnessed and stays witnessed while it exists. Hearing (`R.Heard`, now used by sv_know.lua for players and minds): a shot carries 3000 u when its cell is in the listener's Soon (open, round at most one corner), 1000 u otherwise (walls). |
| Minds | `R.Target(known)`: the freshest place the side knew an enemy to be, or none. Never more than it was told. |
| Map | `R.Uses(vis, n)`: a cell seeing at least twice the median number of cells is a watch post, at most half is cover, the rest is open. The Reading's kinds join later. |
| Install | `R.Allowed(kinds, machines)`: a TW.Arch kind is fielded only if every machine has every model it wears; SProps only if every machine has it. Level 2 gained what this needs: the server and each client now report which kind models they have (bounded to 64, kept only if they are real kind models). |
| Bodies | `R.Hit(hp, amount)`: health left (never below 0) and dead or not; a non-number, NaN or negative amount does nothing. |
| Forces | `R.Purpose(seed, map, side)`: hold, raid or emerge from a hash of the three, so the same world always gives the same answer. |
| History | `R.Marks(chronicle)`: deaths in one 128 u square and storey make one mark, with how many died there, first and last. |
| Cost | `R.BodyCap(budget, ceiling)`: the war's cap (`TW.Gov.MaxNPCs()`), cut in proportion when the worst gap passes four ticks (60 ms) or the heap grows faster than 2 MB/s, never into the last 1024 edicts, never under 4. |

Also fixed on the way: level 1 named ACF in the core (the layers check forbids it). The Install profile now lists every
registered provider and whether its mod is installed (`Providers = { soldier, acf, spawnmenu }` here), asked through
`TW.Providers.Available`, and `K.Shared()` carries `Providers` instead of `ACF`. The foundation files are filed in the
core layer and sv_reading.lua in terrain (dev/tools/layers.py).

Read live on cmdr_nova, owner away, everything through data/tw_live/cmd.txt. `R.Decide` costs 0.25 to 0.35 ms each
second. No new TW error in report.json through the whole session.

| Pillar | What the rule decided in the fight |
| --- | --- |
| Players | Combine against rebels in front of him: at first all 32 fighters were bodies; 90 s in, 3 of 71 had walked out of his Now and Soon and were Abstract. Spread 6000 u apart: all 12 rebels on the far side Abstract, all 11 combine on the near side Body; 40 s later 5 rebels had walked into view and were Bodies, 18 still Abstract. He witnessed 62 rows in the first fight. Fighters with no nav area under them, Bodies only for that reason: 2 of 32, 8 of 71, 12 of 38 in the spread fight. |
| Minds | Each side's target was the other side's last shot, 0 s old while they fought and growing in lulls (57 s, 66 s). A side from an earlier fight (zombies 1, no souls left) still holds a target 1720 s old. |
| Map | 1483 cells, median 81 cells seen: 445 watch posts, 444 open, 594 cover. He stood in an open cell. |
| Install | Server and his client both reported: all 10 kinds allowed, SProps allowed. |
| Bodies | The one Hit on live rows, 25 damage: 96 -> 71, 50 -> 25, 18 -> 0 and dead. |
| Forces | Both combine 1 and rebels 2 drew "emerge". |
| History | Deaths 9 -> 22 -> 25 in the chronicle made 7 -> 19 marks. |
| Cost | The cap stayed at the war's ceiling: worst gap 47.8 to 50.5 ms (limit 60), heap growth about 1.1 MB/s (limit 2). The ceiling itself moved from 347 to 260 between the two arenas (`Gov.MaxNPCs`, the war's size; cause not read). |

Open for the owner before level 4 (also in dev/STATE.md "Questions for the owner"):
- Forces: the rule uses only the seed, the map's name and the side's name, so two sides can share a purpose (both
  "emerge" here) and an army can "emerge". Should a purpose also come from what a side is, one per side?
- Minds never forget: a target stays until a fresher one replaces it, however old. Should knowledge fade after an age?
- History: marks come from the chronicle, which keeps only the last 500 deaths, so the oldest marks would go. "Marks
  stay" needs the marks saved themselves (level 4).
- Players: hearing now follows the rule, but its effect was not measured live (each player's Known list was already
  full at 200 records, so a count cannot show it). Unverified.
- Players: up to a third of the fighters stood off the nav areas (spread fight), and are Bodies only because of that.

## Level 4 built: the world does, every pillar (2026-12-07 01:30)

Owner, after level 3: "ok so level 4". The four questions above were not answered, so the safest choice was taken for
each (project rule: record and keep going): the rules as decided, no fading, purposes as drawn, marks not saved apart
from the scars below, rows with no cell stay Bodies.

Each decision is applied where the game already does that job, so nothing is a second system
(`lua/tw/sv_apply.lua` names the places):

| Pillar | The world does | Where |
| --- | --- | --- |
| Players | a soldier animates and shows tracers only while he is a Body (`R.IsBody` on his cell); the old distance and view cone guess is gone | tw_soldier.lua `Watched` |
| Bodies | every hit goes through `R.Hit`: an amount it rejects is set to 0; a good one is left to the engine, which subtracts and calls OnKilled (base_nextbot: OnTakeDamage returning nothing keeps the default) | tw_soldier.lua `ENT:OnTakeDamage` |
| Install | a creature or special body is spawned only if `R.Fielded` (every machine has its models); was the server's own `util.IsValidModel` | sv_infantry.lua `SpawnSoldier` |
| Cost | the soldier cap is the rule's `BodyCap` | sv_infantry.lua `Inf.NPCCap` |
| Minds, Map, Forces | a squad the war gives nothing (no salvage, garrison, event, frontier, zone or hunt) gets `R.Order`: its side's last-known enemy (raid anywhere; hold and emerge within 2000 u of home), else the watch post (hold) or cover (emerge) nearest home, as a `sweep` order tagged `Rule` | sv_infantry.lua `Inf.AssignSpare` -> `TW.Apply.Search` |
| History | each place that gets its first death from now on is scarred once (`TW.Memory.Scar`: a scorch decal, saved and laid again after a cleanup) | `TW.Apply.Tick` |

`tw_live_rules` now adds `Applied` (frozen soldiers, hits, rejected hits, scars, the live soldier cap, every squad's
order type); `tw_live_rules search` also runs the search on every squad once. Headless: rules_test 42, apply_test 4
(new), soldier_vis_test rewritten for the rule (see below).

Read live on cmdr_nova, owner away:

| Pillar | What the world did |
| --- | --- |
| Players | Spread fight: 12 soldiers frozen against 11 the rule called Abstract (soldiers re-test every 0.5 s, the rule each 1 s); close fight: 6 frozen, 6 Abstract. |
| Bodies | 239 hits through the rule, none rejected. |
| Install | 10 kinds allowed for both machines; no creature arena was run. |
| Cost | the live soldier cap followed the rule: 260, then 173 while the heap grew 3.0 MB/s as the arena spawned (2048/3072 of 260), back to 260 once it settled. |
| Minds, Map, Forces | in the war's own fight every squad had a war order (17 capture, 2 raid, 1 retreat), so the rule gave none; on this map the war rarely leaves a squad empty. `tw_live_rules search`: all 22 squads took `sweep/search` to the place their side last heard the enemy fire (0 s old, inside 2000 u for "emerge"); 15 s later the war had taken back 20 of them. The watch and cover branch was not reached live (headless only). |
| History | deaths 25 -> 65 gave 17 new places, each scarred once (19 -> 36). |
| Cost of it | tick average 15.0 ms, worst 55.5 ms, as before. |

Found on the way: on the reload, the first History tick read a decision made by the old rules file, whose marks had
no keys (`sv_apply.lua:46: table index is nil`, once). It left the "already there" set empty, so the 19 marks of the
earlier fight this session were scarred too (real places of death on cmdr_nova, older than "from now on"). Fixed (a
decision without keys is skipped) with apply_test.lua written first and seen failing.

Open, before level 5 (also in dev/STATE.md):
- Vehicles still use the old sight test (`TW.HumanSees`) for their own detail; soldiers and vehicles no longer share
  one. Vehicles become rows later.
- Abstract soldiers are only frozen (no animation, no tracers); they still exist as entities and fight. Rows without
  entities are the next step for this pillar.
- The suite stops at `soldier_vis_test.lua:70` (its fake soldier has no `GetSequence`, which other unfinished
  animation work added) and, past it, at `world_test.lua:18` (`GetVelocity`): every test after run_tests.lua line
  1685 is skipped in a normal run. With those two files skipped the suite runs to the end: 23392 passed, 2 failed.

## Level 5 built: the player sees, every pillar (2026-12-07 03:25)

Asked the same way as levels 3 and 4. Built as one dev reading, no change to shipped code: `lua/tw/dev/cl_live_sees.lua`
(his machine: for 3 s, every 0.25 s, which soldiers are on his screen: networked, drawn, inside the frame and with no
wall between his eye and their middle; his frame times; whether his machine can draw every soldier model it was sent;
then a screenshot from where he stands, or a picture rendered from another point without moving him) and
`lua/tw/dev/sv_live_sees.lua` (`tw_live_sees look <tag> | shoot | scar` -> data/tw_live/sees.json; the server samples
which soldiers it keeps frozen at the same moments and joins the two). Both load with `tw_live_reload
tw/dev/sv_live_sees.lua` (the server file sends the client file). Read live on cmdr_nova (prison yard), owner away, the
game window unfocused; `tw_arena combine 6 rebels 6`, then `combine 24 rebels 24`. Report.json errors stayed at 5
(the baseline) and the tick at 15.0 ms average throughout.

| Pillar | What he sees (measured on his machine) | Verdict |
| --- | --- | --- |
| Players | 8 readings, 7-31 soldiers on his screen at a time: 0 frozen while on his screen in 1267 (sample, soldier) pairs. Screenshot: combine, rebels and a hunter fighting in front of him. | verified for an arena in front of him; a soldier walking in from far off (B) was not staged |
| Minds | after `tw_live_rules search` 16 squads took `sweep/search` to the last place their side heard the enemy fire; 8 s and 17 s later a rebel squad of 3, all on his screen, stood 570-590 u from it. The war re-ordered most of the others within seconds (as at level 4). | verified for sides; "they search where *he* was" cannot show: the player is no side's enemy here (Hostile empty) |
| Map | the watch-post / cover branch was never taken: every side always had a fresh target in these fights | unverified (headless only, as at level 4) |
| Install | every soldier model his machine was sent is drawable (combine, super soldier, 10 rebel faces, hunter, vortigaunt); 0 bad in every reading; the rule allowed all 10 kinds | verified |
| Bodies | a bullet fired as him (his eye, his name): 138 -> 113 for 25, as `R.Hit` says; a limb hit of 6.25: 60 -> 54 (rule 53.75: the engine keeps whole points); a lethal bullet: `OnKilled` ran at once (0 s) and the soldier was never drawn on his screen again, though the server entity stays 2.0 s (at -10 health) | verified |
| Forces | both sides still draw "emerge"; the squads on his screen carry the war's own orders (capture, raid, retreat) almost always, the rule's only when forced | verified as decided; "acts like an occupier" needs one purpose per side (owner question) |
| History | 48 scars kept. The one under his feet, filmed from 120 u above: **no scorch on screen** before; none after his decals were wiped; a clear scorch after `TW.Memory.Restore` (what a cleanup runs) | kept and laid again after a cleanup: verified; "still there" on his screen: **fails**, the decal was gone before any cleanup |
| Cost | the cap stayed 260 / 260 through a 48-soldier arena (heap growth 1.4-1.7 MB/s, under the 2 MB/s limit; worst gap 48 ms, under 60); his client ran 20 FPS, average 50 ms, worst 58-66 ms, but every frame was unfocused (the background frame limit) | cap verified; client frame rate unverified until he plays in the window; "while the cap moves" not reached |

The open questions of the level-5 handoff, settled:
- A. How to see his screen: a client dev file reached his machine by `include` after the server's `AddCSLuaFile`, and
  `render.Capture` from where he stands is the Players evidence; a view from elsewhere is `render.RenderView` into a
  picture, so `Live.Film`'s noclip, god mode and move are not needed at all.
- B. A pop-in while watched: not seen (0 of 1267). The arena stands in his Soon, so the 0.5 s + 1 s lag never shows
  there; a fighter crossing from Abstract into view was not staged. Open, smaller than feared.
- C. Abstract soldiers still exist and fight: nothing frozen was ever on his screen, so he cannot tell. Holds.
- D. Vehicles on `TW.HumanSees`: no vehicle was in these fights; not seen. Still a follow-up.
- E. Minds and Map live: Minds shown for sides; Map's branch not reached (above).
- F. Forces: unanswered; both "emerge".
- G. Client cost: the old probes exist (`tw_live_cl_fps` in cl_live.lua); the new reading times frames itself and
  says whether the window had focus. It did not.
- H. History saving: the scar survives `tw_arena_clear` and is laid again after a cleanup; it does not survive on his
  screen (above). Hypothesis, unverified: the engine's decal limits (overlapping blood and bullet decals from the
  fights on the same spot) drop the oldest decal.

Found on the way, not fixed (follow-ups in dev/STATE.md): a scar is lost on screen without a cleanup; a killed soldier
stays a server entity for 2.0 s after `OnKilled` (invisible to him; cause unread, `SafeRemoveEntityDelayed(self, 0.2)`
should take 0.2 s); `TW.Apply.Scarred` counts a scar even when `TW.Memory.Scar` lays nothing (here both read 36 and 43,
so it did not differ); the level 1-3 and level 5 dev readings (`sv_live_truth.lua`, `sv_live_sees.lua`) load only through `tw_live_reload`,
and a reload emptied sees.json (fixed: readings are kept across a reload; the figures above from before that were read
from the tool's output).

## Level 6: open (2026-12-07)

Not yet defined by the owner ("handoff for level 6"). Working answer, to be settled first by the next session
(`dev/HANDOFF_LEVEL6_OPUS.md` Q1): "seen right": every pillar's level-5 fact made true on his screen and judged by
looking (the glance method, `dev/docs/LIVE.md` "Seeing"), before any pillar deepens.
