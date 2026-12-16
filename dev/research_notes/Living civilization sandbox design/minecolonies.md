# MineColonies (and close relatives) as the model for an AI-run living colony in GMod

Source quality key: **[wiki]** official minecolonies.com wiki page, fetched 2026-12-03. **[src]** MineColonies source code, branch `version/main` of ldtteam/minecolonies, read directly 2026-12-03. **[community]** Reddit quotes collected by a search summary, not opened one by one (community opinion; the quotes themselves are unverified). **[unverified]** search summary or background knowledge with no primary page read.

Main source files read:
- RaidManager: https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java
- ServerConfiguration: https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/api/configuration/ServerConfiguration.java
- ReproductionManager: https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/managers/ReproductionManager.java
- TavernBuildingModule: https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/buildings/modules/TavernBuildingModule.java

## Core loop: Town Hall, citizens, arrival and growth, housing, happiness, jobs

### Takeaway
The Town Hall founds the colony and claims land. Citizens arrive in three ways: a starting group, children born while there are free beds, and visitors at the Tavern who can be recruited for an item. Beds set the population cap, and research raises the ceiling on it. Happiness is a colony-wide score built from security, housing level, food, guard cover and recent events. It feeds the quality of new colonists rather than acting as a hard gate.

### Cited Findings
- The Town Hall is "the central part of your colony". It founds the colony, sets the protected area and hosts the colony GUI, and a colony can have only one. — [wiki: Town Hall](https://minecolonies.com/wiki/buildings/townhall/)
- The protected claim is "4 chunks radius by default", from bedrock to sky. Breaking and re-placing the Town Hall does not remove it. — [wiki: Town Hall](https://minecolonies.com/wiki/buildings/townhall/)
- Guard Towers near the border expand the border when they level up. — [wiki: Guard Tower](https://minecolonies.com/wiki/buildings/guardtower/)
- The Town Hall GUI has "Auto Worker Hiring" and "Auto Citizen Housing" (automatic job and bed assignment), a toggle for whether new citizens spawn, and an event log that records new citizens arriving and buildings being built or repaired. — [wiki: Town Hall](https://minecolonies.com/wiki/buildings/townhall/)
- The citizen cap depends on available sleeping places and is "affected by research". — [wiki: Town Hall](https://minecolonies.com/wiki/buildings/townhall/)
- The research caps are Outpost 50, Hamlet 100, Village 150 and City 500 maximum citizens. — [wiki: Research](https://minecolonies.com/wiki/systems/research/)
- Config defaults: `initialcitizenamount` = 4 (range 1-10) and `maxcitizenpercolony` = 250. — [src: ServerConfiguration L125, L129](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/api/configuration/ServerConfiguration.java)
- Children: a timer of 5 minutes plus a random 0-10 minutes is scaled by current/max citizens, so births slow as the colony fills. A child spawns only if the move-in setting is on, current count < max (a free bed) and the colony has at least 2 citizens. — [src: ReproductionManager L39-L93](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/managers/ReproductionManager.java)
- Tavern: it "Houses 4 citizens ... Spawns/allows citizen recruitment, Spawns trader/quest npcs". Each visitor has a recruit cost item drawn from a table by tavern level, and starting skills set by that cost tier (`recruitLevel`). The visitor arrives with a one-line recruitment story. — [src: TavernBuildingModule L52, L194-L209](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/buildings/modules/TavernBuildingModule.java)
- Happiness factors:
  - Security: happier "if at least two Guards exist for every three citizens", with partial credit below that.
  - Housing: home level above 2.5 counts; levels 4-5 add more.
  - Saturation: food level.
  - Guard Towers: a feeling of protection.
  - Raids: surviving one with no deaths gives a colony-wide boost.
  - Death: mourning, and less happiness "for the next three days".
  - Injury: slightly less happy for the next day.
  - Nightly penalties that grow while unresolved: sickness, homelessness, unemployment, idle at work, and not reaching a bed.
  — [wiki: Happiness](https://minecolonies.com/wiki/needs/happiness/)
- Effect of happiness: "Higher colony happiness increases the initial level and skills of new colonists". A citizen's happiness raises the maximum Intelligence they can reach at a Library. The wiki gives no numeric weights. — [wiki: Happiness](https://minecolonies.com/wiki/needs/happiness/)
- During raids colonists stop work and run home. When one dies, families mourn and skip work that day; guards are not mourned. — [wiki: Raids](https://minecolonies.com/wiki/systems/raid/)

### Inferences
- Growth is limited by beds: build housing and the population fills it on its own. For an AI faction this gives a clean loop: build a house, wait for people, then hire them into jobs.
- Happiness is a soft multiplier on recruit quality, not a switch. That suits an AI faction: low morale makes weaker new soldiers and workers without a cliff.
- Arrival is visible and has a story (a visitor at the tavern, a child growing up), so population growth is something you can watch.

### Gaps
- No numeric happiness weights on the wiki; they would have to be read from `HappinessHandler` source, which was not read.
- I did not confirm whether unhappy citizens leave the colony.
- The wiki page does not say what each Town Hall level unlocks, apart from allied teleport at level 3+.

## Building: blueprints and style packs, the Builder's Hut, block-by-block construction, levels 1-5, decorations, the build tool

### Takeaway
Every building is a schematic in a style pack, with one schematic per level (1-5). The player places a hut block with the build tool, and a Builder from a Builder's Hut builds it in place in a chosen order (row by row by default), requesting each missing material. A builder can only build or upgrade up to its own hut's level, which makes the Builder's Hut the gate on all progress.

### Cited Findings
- A builder works on one build order at a time. It "will not start another build assignment until they have finished the current one". Assignment is automatic by default, and a manual mode lets you pick the order. A cancelled or reassigned build "will continue where they left off". — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- The builder "can only build or upgrade any other hut up to the level of their own hut". — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- Material flow: a Required Resources tab shows missing items in red, and Couriers deliver them. Pickup priority runs 0-10. — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- Build modes, unlocked by the Builder Modes research:
  - Default: row by row.
  - Hilbert: a Hilbert curve.
  - Inward Circle: a square spiral from the outside in.
  - Inward Circle Height 1-4.
  - Random, which "slows down builds".
  Holes are filled with a Fill Block (dirt by default). Blocks the builder removes are kept and handed in at the end. — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- Build Options can issue build, upgrade or repair orders. — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- The Builder's Hut can build "worker huts, buildings, decorations, or your own schematics". — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- Worker skills affect build speed: Adaptability speeds block placing and Athletics speeds block breaking. — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- Raid strength counts each built building as 5 + level²/5 points, so a level 5 building is worth 10 and a level 1 building 5. — [src: RaidManager.getColonyRaidLevel L823-L854](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)
- Community: builders "build like a typewriter", and the early-game builder speed is "mind numbingly slow". — [community, Reddit r/Minecolonies, via search summary]
- Community: "I absolutely love watching the NPC's in Minecolonies build everything by hand". — [community, Reddit, via search summary]
- [unverified] Background knowledge, not read on the wiki:
  - Each level is a separate, larger or fancier schematic of the same building.
  - Upgrading adds worker slots, storage, recipes or range, and changes the look.
  - Style packs (themes) are chosen per building through the Structurize build tool, which shows a ghost preview before placement.
  - Construction is done in passes: clear, then solid structure, then decorative and attached blocks, then entities.

### Inferences
- What players watch is the in-place build: a ghost plan, then a worker placing pieces in a readable order. A GMod rebuild should stream a schematic prop by prop (or per section) from an AI builder NPC at a visible pace, and never paste it all at once.
- One schematic per level turns upgrades into visible growth (wood shack, then stone hall) as well as a stat change. Style packs map cleanly onto per-faction cultures.
- Gating every build on the builder's own level makes progress a chain the AI can plan: upgrade the builder first, then everything else.

### Gaps
- I did not read the pass order and the visuals of levels 1-5 from Structurize source or wiki; they are marked unverified above.
- I found no style-pack list on the pages read.

## Logistics: the request system, couriers and the warehouse

### Takeaway
Workers check their own hut first. If the item is not there they post a request. A Courier fetches it from the Warehouse. If it is not in stock, a crafter is asked to make it, and that crafter posts its own requests, so one request can chain back to raw materials. Anything no citizen can make falls to the player and shows as a red gear over the worker's head. This chain is what makes the colony look busy: couriers running between buildings all the time.

### Cited Findings
- Resolution order: worker inventory, hut and racks → Warehouse via Courier → "check who is able to make that item and attempt to ask them to make it" (crafters request their inputs in turn, e.g. oak stairs → planks → logs) → the mayor. A citizen waiting on the mayor has "a red gear over their head". — [wiki: Requests](https://minecolonies.com/wiki/systems/request/)
- Pickup priority runs 1-10 and Couriers visit higher-priority buildings first. Deliveries from the Warehouse are always high priority. — [wiki: Requests](https://minecolonies.com/wiki/systems/request/)
- The Clipboard lists all open requests. A "Show Important Requests Only" filter hides standing requests (e.g. Smelters asking for ores) so the real bottlenecks show. — [wiki: Requests](https://minecolonies.com/wiki/systems/request/)
- The Warehouse stores all colony resources and Couriers wait there for requests. The Postbox lets the player make requests, and the Stash sends items back to the Warehouse. — [wiki: Requests](https://minecolonies.com/wiki/systems/request/)
- Community: "The colony 'feeling alive' mostly comes through couriers and guards running around, and the colony growing in size as your builders build more." — [community, Reddit r/Minecolonies, via search summary]
- Community complaints:
  - "crafting simulator in the early game".
  - "Nearly all my time is spend dealing with one demand or another".
  - Couriers waste time on low-priority pickups.
  - A food shuffling loop between restaurant and racks.
  — [community, Reddit r/Minecolonies, via search summary]

### Inferences
- With AI factions the player is not the last resort, so the request chain must always end at a gatherer job or at "build the missing hut". If it falls through to nobody, the colony stalls, and that stall is the top complaint about MineColonies itself.
- Carrying is the visible proof that the economy runs. Physical carriers (NPCs or carts moving between props) are worth their cost in a GMod rebuild even when the stock math could be done abstractly; the stock math can stay in a central ledger.

### Gaps
- I did not read courier capacity, routing or the warehouse size limits.

## Production chains: which huts exist and how they depend on each other

### Takeaway
Huts form a tree: gatherers (lumberjack, miner, farmer, fisher) feed processors (sawmill, stonemason, smelter, blacksmith, cook, etc.), and the request system links them on demand. Many advanced huts are locked behind research.

### Cited Findings
- Buildings unlocked by research include:
  - Mystical Site, School, Library, Graveyard and Hospital.
  - Barracks, Combat Academy, Archery and Stable.
  - Composter's Hut and Plantation.
  - Blacksmith's Hut, Smeltery, Stonemason's Hut and Nether Mine.
  - Alchemist Laboratory and Glassblower's Hut.
  — [wiki: Research](https://minecolonies.com/wiki/systems/research/)
- Crafters request their own inputs, so a request walks back down the chain to raw materials. — [wiki: Requests](https://minecolonies.com/wiki/systems/request/)
- The Builder's Hut needs no research. — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- Community: "Your lumberjack has to physically chop down the tree" (contrasted with Create's automatic saws). — [community, r/feedthebeast, via search summary]
- [unverified] Background knowledge: the starting chain is Town Hall → Builder → Residence, Lumberjack, Miner, Farmer, Fisher, Warehouse and Courier → Cook / Restaurant (food) → Sawmill, Stonemason, Smelter, Blacksmith → Guard Tower / Barracks.

### Inferences
- An AI build order can come straight from the dependency graph: pick the hut that unblocks the most open requests. Each Total Warfare (TW) faction then has a readable growth story without any player input.

### Gaps
- I did not fetch a full hut list with inputs and outputs (the wiki "buildings" index was not read).

## Research tree (University)

### Takeaway
Research has four trees (Civilian, Combat, Technology, Unlockables). Column N needs University level N, up to 5. Each research costs specific items and takes real time. Research unlocks buildings, population caps, guard gear and guard types, so it paces progression.

### Cited Findings
- Trees: Civilian, Combat, Technology and Unlockables, laid out in columns.
- Column N needs University level N for columns 1-4; columns 5 and up need level 5.
- Each tree allows only one column-6 research at a time.
- Some research is in "or" groups where only one choice can be learned.
— [wiki: Research](https://minecolonies.com/wiki/systems/research/)
- Starting a research consumes items (e.g. a Diamond for Ambition), with no refund on cancel or undo. The time left is shown as an estimate. — [wiki: Research](https://minecolonies.com/wiki/systems/research/)
- Unlocks:
  - Population caps 50/100/150/500.
  - Guard armor durability +10% per step, Diamond Skin +50%.
  - New guard types: Huscarl (axe) and Marksman (crossbow).
  - Happiness ("Theater: Citizen Happiness +30%"), XP growth and child growth.
  - Block place and break speed, yields and storage.
  — [wiki: Research](https://minecolonies.com/wiki/systems/research/)
- Each completed research adds 3 to the colony's raid level. — [src: RaidManager L850](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)

### Inferences
- Exclusive "or" choices give an AI faction a doctrine: a lasting identity picked once. This fits TW's existing adaptive doctrine.
- Research that raises the threat level ties advancement to danger, which works as a built-in difficulty curve.

### Gaps
- Research durations and how many can run at once were not stated on the page portion read.

## Military: guard towers, barracks, guard types, patrols, raids and how they scale, colony vs colony

### Takeaway
Each Guard Tower houses 1 guard (Knight, Archer or Druid, plus the Huscarl and Marksman from research). The guard patrols hut to hut within a range that grows with tower level (80-200 blocks). Raids come at nightfall, after a cooldown of 10 nights minimum and about 14 on average. Raid size comes from a "colony raid level" summed over adult citizens, their skills, building levels and completed research, times an adaptive difficulty that goes up after clean wins and down after heavy losses. There is no AI colony-vs-colony war: inter-colony fighting is player PvP only, behind a config that is off by default.

### Cited Findings
- Guard Tower: employs and houses one guard. Types are Archer (Agility and Adaptability), Druid (potions) and Knight (attack speed and health). Patrol distance by level is 80/110/140/170/200 blocks. Tasks are Patrol (automatic hut-to-hut and back, or manual waypoints), Guard (hold a point) and Follow (bodyguard, Loose or Tight grouping). — [wiki: Guard Tower](https://minecolonies.com/wiki/buildings/guardtower/)
- Knights are trained at the Combat Academy and Archers at Archery. — [wiki: Guard Tower](https://minecolonies.com/wiki/buildings/guardtower/)
- A Barracks at level 3+ can hire spies who make raiders glow. — [wiki: Raids](https://minecolonies.com/wiki/systems/raid/)
- Raider culture by the colony's biome: Taiga → Norsemen, Desert → Egyptians (Mummy, with Pharaohs), large water → Pirates (ship with spawners), Jungle → Amazons, otherwise Barbarians. — [wiki: Raids](https://minecolonies.com/wiki/systems/raid/)
- The source adds a chance to ignore the biome (`IGNORE_BIOME_CHANCE = 2`), Norse and Drowned Pirate ships, and a ship-fit check. — [src: RaidManager L125, L364-L420](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)
- Raid behaviour:
  - Raids start only at the start of a night, with a chat message giving the direction and a progress bar.
  - Raiders spawn away from buildings, break doors, path to hut blocks, dig or ladder or bridge when blocked, and reflect overly hard hits.
  - The raid ends when all raiders and all spawners are gone.
  — [wiki: Raids](https://minecolonies.com/wiki/systems/raid/)
- The wiki says the difficulty growth "is not publicly known". The source defines it as follows. — [src: RaidManager](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)
  - Raid level (L823-L854):
    - Each adult citizen gives +5, plus (sum of skill levels)/100.
    - Each built building gives +5 + level²/5.
    - Each completed research gives +3.
    - The total is multiplied by min(1, current/max citizens).
  - Minimum raid level is `MIN_REQUIRED_RAIDLEVEL = 75` (L115, L275), so tiny colonies are never raided.
  - Raider count (L702-L718) = 1 + min(maxRaiders, raidLevel/60 × difficultyModifier × (1 + 0.05 × nearby players) × random 0.85-1.15).
  - Difficulty modifier (L932-L935) = (raidDifficulty/10 + 0.2) × (config raidDifficulty / default).
  - raidDifficulty starts at 7, clamped 1-14 (L97-L130).
  - Adaptive step (L742-L757): after each raid, if lost citizens / max citizens > 15%, difficulty drops by (lostPct/0.15) and the next raid is pushed back by 40% of the average interval. If < 5% were lost, difficulty +1.
  - Lost civilians count double (guard death +1, civilian +2; L941-L960).
  - If losses exceed 50% of max citizens, the raid is ended early with a "mercy" message and the next raid is delayed by twice the average interval (L963, L1058-L1061).
  - Cooldown (L863-L875): no raid before `minimumNumberOfNightsBetweenRaids` (+ extra delay). A raid is forced after average + 2 nights. In between, each night has a 1/(average − minimum) chance.
- Config defaults: averagenumberofnightsbetweenraids 14, minimumnumberofnightsbetweenraids 10, maxRaiders 80, enablecolonyraids true, pvp_mode false. — [src: ServerConfiguration L172-L182](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/api/configuration/ServerConfiguration.java)
- Raid level has a developer note: `// TODO: after competition(civilian vs military)`. — [src: RaidManager L825](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)
- Colony vs colony: feuds have no effect unless PvP features are enabled in config. A "Fight Guards" permission is for hostile players. Mercenaries can be hired but "will steal from citizens". — [wiki: Town Hall](https://minecolonies.com/wiki/buildings/townhall/)
- [unverified] A search summary says many cheap guards inflate raid size. The source counts guards as adult citizens (+5 each plus skills), so this is consistent, but it was not stated by an official source.

### Inferences
- MineColonies has the threat half of "war when it is worth it" but no AI diplomacy. The raid formula is a ready template for TW: threat comes from accumulated value (people, building levels, tech), opens a band of nights before forcing an attack, and adjusts difficulty by casualty share, easing after a bloodbath and rising after a clean win. For faction vs faction, one faction's "worth raiding" score can be the same value sum, weighed against the attacker's strength.
- The minimum threshold (75) is a grace period for new settlements. A new AI faction on a GMod map should get the same protection.
- Patrol range growing with the tower level gives AI defence a simple, visible readout: higher towers mean wider patrols and a larger claim.

### Gaps
- I did not read Barracks, Combat Academy or guard gear request details.
- I did not read raider camps or the "passing through" raid variant (the `passingThroughRaidTime` field exists in source).

## Why players love it (community opinion)

### Takeaway
People love seeing work done in the world: builders placing every block, lumberjacks felling real trees, couriers and guards running about. They love seeing it from the ground in first person, in a town they can walk through. Most hate comes from the same physical chain when it stalls and dumps micromanagement on the player.

### Cited Findings (all community opinion, Reddit, collected via a search summary; individual threads not opened)
- "It's fun starting your colony and seeing its journey from a small tiny village to a big bustling city." — u/Nebula106, r/Minecolonies
- "able to walk down your streets and enter your shops ... is so much more appealing than being in an isometric POV" — r/Minecolonies
- The feeling of life comes "through couriers and guards running around". — u/koesteroester, r/Minecolonies
- Complaints:
  - Early "crafting simulator".
  - Slow builders.
  - Builders stuck in walls and needing recalls.
  - Courier priority waste.
  - Late-game TPS from entity count ("5 people ... times 200 colonists each is 1,000 active entities").
  — r/Minecolonies
- Search URLs were Google grounding redirects only, so permalinks were not captured: [search via gemini web_search, 2026-12-03]

### Inferences
- For TW, where AI runs the faction:
  - Keep the visible part: building, carrying and patrolling.
  - Remove the player-errand part: requests resolve inside the faction.
  - Budget the entity count, since the community names that as the late-game failure, and TW already has a Budget mechanism.

### Gaps
- No CurseForge download figures or developer posts were collected.

## Close relatives

### Takeaway
Millénaire is the nearest match to "AI villages that grow and fight on their own". Its villages pick their own building projects from stockpiled resources and build them, and villages have diplomatic states up to war with raids. The others add one lesson each about visible labour or autonomy.

### Cited Findings
- Millénaire, from 9Minecraft wiki mirrors (secondary; pages contradict each other on culture details; versions 1.7.10/1.12.2):
  - Villages store resources in central chests and, once they have enough, a builder starts a new project or upgrades a building automatically.
  - Villages have diplomatic states (trade, neutral, conflict, war); at war, soldiers raid to kill the rival leader and loot.
  - Bandit towers raid nearby villages.
  - Player reputation rises through trade, quests and donations.
  — [9Minecraft Millénaire wiki mirror](https://www.9minecraft.net/millenaire-mod/wiki/)
- [unverified, ungrounded model summary] Millénaire:
  - Six cultures (Norman, Indian, Mayan, Japanese, Byzantine, Inuit), each with its own architecture, goods and building tree.
  - Project signs in the town hall show the next build.
  - Children grow into new workers when there is food and housing.
  - Villages only advance within a loaded radius around players.
  - Lone buildings (bandit camps, monasteries).
- [unverified, background knowledge] Guard Villagers: guards that patrol vanilla villages and fight raids. Minecraft Comes Alive: villagers with personalities, families and marriage. The appeal is social, not logistical.
- [unverified, background knowledge] The Settlers series: every good is carried by visible carriers along roads between producer buildings, and the economy *is* the animation. This is the purest form of the "busy colony" appeal.
- [unverified, background knowledge] Stronghold: peasants walk from the campfire to jobs and haul goods to the stockpile and granary. A Popularity score (food, tax, religion, ale, fear) drives arrivals and departures. This is a direct analogue of MineColonies happiness gating population.
- [unverified, background knowledge] Timberborn: beaver districts with haulers, construction sites that fill as builders deliver goods, and well-being from needs. It shows the same "watch it build" appeal in a modern colony sim.
- [unverified, background knowledge] RimWorld as contrast: a storyteller AI times its threats on colony wealth, which resembles MineColonies' raid level. Its appeal is emergent individual drama, not watching an economy grow.

### Inferences
- Millénaire's autonomous "pick a project from stock, then build it" loop plus its diplomacy states is exactly what MineColonies lacks for AI-vs-AI. Combine Millénaire's autonomy and diplomacy with MineColonies' logistics and raid math.

### Gaps
- I did not read the official Millénaire wiki or source. The Guard Villagers, MCA, Settlers, Stronghold, Timberborn and RimWorld descriptions are from background knowledge and need a primary source before they are used as fact.

## Design rules for an AI-run GMod rebuild (synthesis)

### Takeaway
Rebuild the parts of MineColonies people watch: in-place construction, carriers, patrols and visible growth by level. Let the AI replace the parts players resent (the errand chain). Borrow the raid formula for threat and use Millénaire's autonomy and diplomacy for faction vs faction war.

### Cited Findings
- Builder level gates every other building, and builds resume where they left off — [wiki: Builder's Hut](https://minecolonies.com/wiki/buildings/builder/)
- Requests chain through crafters to raw materials — [wiki: Requests](https://minecolonies.com/wiki/systems/request/)
- Population is limited by beds, and birth rate slows as the colony fills — [src: ReproductionManager](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/managers/ReproductionManager.java)
- Raid threat formula and adaptive difficulty — [src: RaidManager](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)

### Inferences (proposed rules)
1. **Build in place, in a readable order.** Each building is a schematic per level per faction style. An AI builder places it piece by piece (row, spiral or section) after showing a ghost of the plan. Never paste it instantly.
2. **Levels are visible.** Level N+1 is a different, bigger schematic. Its function rises with it: more workers, a larger patrol radius, a larger claim.
3. **One gate building.** The builder's level caps every other level. This gives the AI a single obvious upgrade priority.
4. **Beds set the population.** Population grows toward the beds through births and recruits, more slowly near the cap. Morale (security ratio, housing level, food, recent deaths) sets recruit quality, not a hard stop.
5. **Requests always end inside the faction.** The order is own stock → warehouse via a visible carrier → a crafter that requests its own inputs → a gatherer job → "queue the missing hut". There is no player fallback, and a stalled chain is a bug.
6. **Show the logistics.** Carriers and patrols are the life of the colony. Keep them physical and limit their number (entity count is the known late-game failure).
7. **Research is doctrine.** Tiered by University level, exclusive "or" picks give each AI faction a lasting identity. Research also raises the threat level.
8. **Threat follows value.** Use a worth score: adults ×5 + skills + Σ(5 + level²/5) per building + 3 per tech, times fullness. Add a grace threshold, a band of nights before an attack is forced, and difficulty adjusted by casualty share (lower after more than 15% losses plus a longer delay, higher after under 5%; civilians count double; a mercy stop at 50%).
9. **War when it is worth it.** For faction vs faction, compare the target's worth score to the attacker's strength, and use Millénaire-style relation states (trade → neutral → conflict → war) so wars build up instead of happening at random.
10. **Walkable from the ground.** The player can walk the streets, enter buildings and watch, without managing anything.

### Gaps
- Rules 1, 2 and 9 rest partly on unverified material (level visuals, Millénaire diplomacy). Confirm them with a Structurize source read and the official Millénaire wiki before freezing the design.
