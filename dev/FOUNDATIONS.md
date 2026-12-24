# Foundations: the bare minimum, done right

Files named here that are not in the tree were removed in 0.8.0: `git show 41610dc:<path>`.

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

## Level 6: the path's end holds on his screen (decided 2026-12-07 13:40)

The owner named no level 6 ("handoff for level 6"). Chosen, for him to overrule (STATE "Questions for the owner"):
**level 6 makes the last clause of each pillar's path ("Paths, bottom to top" above) true on his screen at its
smallest correct size, and shows it with glance views.** It is H1 of the handoff ("seen right") made exact: not "fix
what level 5 found", but one new fact per pillar, the one the owner himself wrote at 23:08 as where the path ends.

Why this one:
- The owner's 23:04/23:06 words ("entirely down into actual reality ... nothing guesses") and 23:08 ("each pillar runs
  one path ... ending in the player sees") make the path's end the target; level 5 only measured how far each pillar
  was from it, and three are short (History fails, Map never fired, Players B never staged).
- The working rule at the top of this file: smallest correct size of all before depth. H2 (depth) would stand on a
  History that fails on screen. H3 (the player acts) has no owner words yet, and needs Minds to know him first, which
  is inside this level's Minds target anyway.
- It has a test the owner can apply without us: each pillar's sentence below is something he can stand and look for.

The smallest form of each target, as it can be true in an arena on cmdr_nova today:

| Pillar | The path's end (owner, 23:08) | Smallest form for level 6 | Owner-present? |
| --- | --- | --- | --- |
| Players | "never sees one appear" | a fighter crossing from Abstract into his view is never frozen on screen (FOUNDATIONS level 5 B) | no |
| Minds | "they search where he was, not where he is" | a side he is hostile to knows him as it knows an enemy side (last seen, last heard), and searches there | his hostility needs him to fight: yes for the live half |
| Map | "rebels in the station's rooms and on the wall" | the watch-post / cover order fires for a side with no target, and the place it walks to is, on a view, a place that watches or hides | no |
| Install | "nothing is missing or broken" | held at level 5 (every model drawable, all kinds allowed); nothing new | no |
| Bodies | "he shoots ... and it dies" | a killed soldier leaves the server when its body leaves his screen (0.2 s), and a test shot leaves no trace on him | no |
| Forces | "watches occupiers act like occupiers" | as drawn (both "emerge") until he answers the purpose question; nothing new | his answer |
| History | "the APC he saw burning at minute 2 is still there at minute 20" | a kept scar is on his screen after a fight over it, and on a fresh join | no |
| Cost | "while he keeps 66 ticks and 60 FPS" | his client's frame rate read with the window focused | yes |

## Level 6 built (2026-12-07 14:30)

Read live on cmdr_nova (prison yard), his player dead since level 5 and the game window unfocused (20 FPS, background
limit). Everything went through `data/tw_live/cmd.txt` and the glance mailbox; every picture below was read and
written as a glance node. Report.json errors stayed at the 5 of the baseline and the tick at 15.0 ms average through the
whole session. Headless: truth 4, know 6, rules 42, apply 4, evidence 19 (unchanged), soldier_death 3 of 4 (see Bodies).
Dev tools changed (no shipped code changed in the end): `sv_live_sees.lua` (shoot dealt by the world; `shoot -1`
targets any soldier; `shoot -1 engine` holds back TW's removal for one kill; it reports removal time, who removed it,
timer lateness, corpses near the kill, and films the kill), `cl_live_sees.lua` (the client's decal limits in every
look), `sv_evidence.lua` (`state` lists the 8 kept scars nearest him and every soldier's order goal).

| Pillar | The path's end | What the views and readings showed | Verdict |
| --- | --- | --- | --- |
| Players | never sees one appear | 0 frozen on screen in 24 samples during a 6000 u spread arena, but also 0 soldiers on screen: his dead view stays on his own body | not reached: needs him alive and looking (F6-4) |
| Minds | they search where he was | not attempted: he is no side's enemy unless he fights, and level 5's shots in his name were the trap | owner-present (F6-6) |
| Map | rebels in rooms and on the wall | **the watch/cover branch fired live for the first time**: `tw_live_rules search` gave all 8 squads `sweep/cover` (each side's last-known enemy ~4300 u from home, beyond the 2000 u an "emerge" side may go); the war took back all but one within ~3 s. That squad's cover cell, filmed from above (`m2`: a terrace corner, concrete wall west, metal stair north, tiled roof edge south) and at eye height facing the enemy (`m3`: an open lane, a railing, a brick wall and a tank to the right, 7 soldiers in the open 600-800 u away) | branch verified; **the cell is not cover from the enemy**: it sees few cells because two walls shut it in, while the side the enemy comes from is open. The rule counts sight in all directions; cover must be counted from the threat (F6-1) |
| Install | nothing missing or broken | every model drawable, all kinds allowed (level 5); nothing new read | held |
| Bodies | it dies when he shoots it | `tw_live_sees shoot` now deals its hits from the world: no aggro, no career credit (`TW.DamageCredit` gives no player for the world). The 25 hit and the lethal one follow `R.Hit` (360 -> 335; 60 -> 35; dead). **Q3 settled**: on his build a NextBot has no `BecomeRagdollOnClient`, so `OnKilled` takes the `BecomeRagdoll` branch, which never asked for TW's 0.2 s removal; the engine removes the bot itself at 1.995 s (`EntityRemoved` with no Lua caller on the stack). Timers are on time (0.19 s for 0.2 s, though GProfiler wraps `timer.Simple`). Adding the 0.2 s removal to that branch (test `soldier_death_test.lua` first, red then green) removed the bot at 0.21 s live, but **the killed soldier's body was then not seen**: two kills with the fix showed no body where it died (`shootbody` slope and channel views); one kill with TW's removal held back showed a Combine body falling against a rock 1 s after death. No server ragdoll exists in either case (0 within 300 u at 0.1, 1 and 2.5 s), so the corpse is the client's, and it seems to need the bot alive. The fix was taken back out of his game at once | cause verified; fix withdrawn (the 2 s are the price of the falling body until a second view says otherwise, F6-2) |
| Forces | occupiers act like occupiers | both sides still "emerge" | waits for his answer |
| History | still there at minute 20 | **Q2 settled, and the hypothesis was wrong.** With no fight there since level 5's restore, the scar under his body showed as a clear scorch (`l6s1`, 120 u above) and about ten more across the yard (`l6s2`, 440 u above). His limits: `r_decals` 2048, `r_decal_overlap_count` 3, `mp_decals` 4194304. After a 60-soldier fight ~600 u away (`tw_arena combine 6 rebels 6` plus the war), the same two cameras: that scorch gone, with no blood or bullet mark on the spot (`l6s4`), and every older scorch in the yard gone, only those laid during the fight left (`l6s3`). So it is the **engine's global decal budget** (2048, oldest dropped first), not marks piling on the spot. Also: the kept list is a ring of 48 (`MAX_SCARS`), and the fight's new scars pushed the 6 nearest old ones out of it, so they would not come back after a cleanup either | cause verified; a decal cannot hold a mark through a busy war: the form of a lasting mark is his question (F6-3) |
| Cost | while he keeps 60 FPS | 20 FPS, every frame unfocused (60 of 60) | owner-present (F5-8) |

What level 6 leaves true on his screen today: the Map's post branch exists live and sends squads; Bodies' test tool
no longer touches him. What it found false, with the cause seen: scars cannot last as decals; "cover" by count is not
cover from the enemy; the dead bot's extra 2 s carry its falling body. The rest needs him at the PC (Players B, Minds,
Cost) or his answer (Forces, the form of a mark).

### Level 6 finished (2026-12-07 15:12-16:00), after the owner's answers

He answered "yes yes and yes": TW draws a lasting mark itself, more than 48 places are kept, each side gets its own
purpose; "fix everything up to the current level". Live on cmdr_nova again (his player still dead, so his own screen
could not be used: everything below is glance views from cameras, read as nodes). Headless: truth 4, know 9, rules 68,
apply 4, evidence 19, memory_scars 6, soldier_death 4; memory_test + memory_marks_test 137 and live_reload_test 7 in a
small harness built from run_tests.lua's preamble (the same 137 on the files before the change). report.json: the same
5 old errors (last at T 21597), tick 15.0 ms throughout.

| Pillar | What changed | Seen |
| --- | --- | --- |
| Forces | `R.Purpose` takes a side's nature from its faction (`R.NATURE`, the owner's premise: Combine and Civil Protection hold, Resistance raids, antlions and zombies emerge); the seed decides only for a faction with no known nature | rules.json: `combine 1` hold, `rebels 2` raid (were both emerge) |
| Map | `R.Post`: cover is the nearest cell the threat's cell cannot see (a cover cell first), a watch post the nearest that sees it (a watch cell first); `A.Search` passes the last-known enemy's cell | the Combine's watch post (`w1`, `w2`): on top of the prison's outer wall, the whole yard and the guard tower open below it toward where the rebels were. The owner's own "on the wall" |
| History | scars are no longer engine decals: kept places (up to 512, was 48) travel in the memory snapshot (wire version 3) and each client draws them (`cl_memory.lua`): one of the engine's two scorch images (`decals/scorch1`, `scorch2`) on a patch lying on the ground, lit like the spot, within 3000 u | `h11`/`h15`/`h16`: the scar under his body, which the engine had dropped (`l6s4`), is back as a soft streaked scorch beside him; `h13`/`h17`: scorches lying flat on grass and gravel, none floating. Two wrong turns seen and fixed on the way: the Scorch material is a patch of the shared decal sheet, which drawn whole showed every decal (`h9`); a faint straight line below the scar is a seam in the map's ground, there before any drawing (`h5` crop) |
| Minds | a side he is hostile to (`TW.PlayerHostileTo`) records him under his own name where its fighters see his cell, and where it hears his shot; the record stays when he breaks sight, so `R.Target`/`A.Search` send it to where he was. Before, any player's shot was "player" to every side, hostile or not | headless only (know_test 3 new): he is dead, and hostility needs him alive and fighting |
| Bodies | decided: on the server-ragdoll branch the engine keeps the bot 2 s for its falling body; a 0.2 s removal took the body away. For those 2 s the bot stays in its squad's list (only relations and the soldier cap read it) | `shootbody` views (level 6 built); `soldier_death_test` states the decision |
| Players, Cost | nothing new: need him alive at the PC | |
| Install | held | |

Dev tools: `tw_live_reload` made clients run the copy of a file they had at startup, silently (`include`); a client
now compiles the file as it reads it now (`LiveCmd.ClientCode`, tested). The loader loads `sv_live_truth.lua`,
`sv_live_sees.lua`, `sv_evidence.lua` and `cl_live_sees.lua` with the other dev tools (dev mode only; seen at the next
map load). `tw_live_rules` lists each rule-sent squad's goal (`Posts`); `tw_live_sees look` reports the client's scar
list and which scorch textures it has.

### Level 6 checks closed (2026-12-07 17:30)

Run on a copy of his checkout in the cloud session (LuaJIT 2.1, Python 3; no shell on his PC). The whole suite, with
the two files that crash it skipped as at level 4 (soldier_vis_test, world_test: `GetSequence`), first gave 23194
passed, 7 failed; after the fix below, with the Linux stand-ins, 23199 passed and 2 failed, the two old ones (ride,
drop). One failure came from level 6 and is fixed: `hulk_break_test` still counted an engine
decal for a broken hulk's scar, which level 6 replaced with a kept place each client draws; the test now says a break
leaves one kept scar and no engine decal. `sv_know_players.lua` (F6-8) was in no layer: added to `dev/tools/layers.py`
CORE. REFERENCE.md regenerated (one new row: `sv_know_players.lua`). check.py --internal shows only the known failures
of the level-6 handoff. Three suite checks list files with Windows `dir` and one reads a CRLF file in text mode, so
they fail on Linux only (voice, tips x2, slow steps); with a `dir` stand-in and LF endings they pass. Not run: the
regression guard (it lives outside this folder) and the commit (no git on his PC from here): STATE H6-2, H6-4.

## Level 7: the player acts (decided 2026-12-07 17:30)

The owner named no level 7. Chosen, for him to overrule (STATE "Questions for the owner"): **H3, the player acts:
what he does reaches level 1 again, so his presence, shots and kills become truth, knowledge and history that each
pillar's rule reads, at the smallest correct size, shown with glance views.**

Why this one:
- VISION "Alive means five things", 4 and 5: "What happens leaves marks, and the marks change what happens next"; "a
  player can step in, and it notices". Levels 1-6 run every path down to "the player sees"; nothing yet runs back up
  from what he does. Level 6 found H3 had "no owner words yet": these two lines are his page's words.
- Its precondition is met: Minds knows him by name where it saw or heard him (level 6, F6-6, know_test).
- H2 (depth: rows without entities, vehicles onto the rule) is real but makes nothing new true on his screen; the
  working rule at the top of this file keeps depth for after every path is whole, and a path that only runs one way
  is not whole yet.
- It closes level 6's open live checks on the way: Players B and Minds both need him alive and acting (F6-7).

| Pillar | Smallest form for level 7 | Owner-present? |
| --- | --- | --- |
| Players | his own shots and kills are truth at level 1 (where, when, at whom), read the same way a soldier's are | no for the record, yes to see it |
| Minds | a side he hurt searches where he was (F6-6 code, live half in F6-7) | yes |
| Map | nothing new | no |
| Install | held | no |
| Bodies | his hits go through `R.Hit` like everyone's (held since level 5; one rule for everyone) | no |
| Forces | nothing new: a side answers him by its nature (level 6) | no |
| History | a soldier he kills is a chronicle entry naming him, at the place, and its scar is kept; on screen: the place of his kill keeps its mark after he leaves and comes back | build headless, see live |
| Cost | his client's frame rate, focused (F5-8) | yes |

Most of level 7's seeing needs him at the PC and alive. The headless half (Players' record of his acts, History's
named entry) can be built and tested first; STATE F7-n.
