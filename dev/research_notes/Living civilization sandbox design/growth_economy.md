# Growth, economy, population and conquest loop of an autonomous civilization

Researched 2026-12-03. Each claim is tagged with how it was checked:
- **[verified]**: I read the primary page or document.
- **[search-summary]**: seen only in search-result snippets or summaries of the named source, not read in full.
- **[unverified]**: from an ungrounded model answer (the search tool said it ran no search) or from general knowledge. Recheck before relying on it.

Several mechanics wikis refused automated fetches: supcom.fandom.com returned 402, Liquipedia returned 403, and the Paradox forum returned an error page or 500. The Gemini search tool dropped its connection on 3 of 6 queries. This is why the RTS-economy numbers are thin (see Gaps).

## 1. RTS economy and expansion loops reduced to essentials

### Takeaway
Every RTS economy is the same cycle: resource node → worker → building → unit → territory (new nodes) → resource. Games differ in three knobs: how income is counted (stock vs flow), what limits it (worker saturation per node, node scarcity, rising expansion cost), and what stops when there isn't enough (stall). A small faction sim needs only one income model, one saturation limit per node, and a cost for expansion that rises with size.

### Cited Findings
- Supreme Commander treats energy as a flow. Running out ("power stall") can have devastating consequences. When energy runs short, shields and intel structures switch off and production slows. [search-summary] — [SupCom Wiki: Energy](https://supcom.fandom.com/wiki/Energy)
- Forged Alliance: it is "very easy to stall your economy by accident". Most buildings have a per-second energy cost and can be toggled off to stop the drain. [search-summary] — [FAF Beginner's Guide](https://wiki.faforever.com/Play/Learning/Beginners-Guide-to-Forged-Alliance)
- Mass fabricators turn energy into mass at a high energy cost, so one resource can be traded for the other. [search-summary] — [SupCom Wiki: Mass fabricator](https://supcom.fandom.com/wiki/Mass_fabricator)
- Mass extractors also need power, so upgrading all of them at once can cause a power stall that then cuts mass income. This is a chained stall. [search-summary; Reddit, community source] — [r/supremecommander thread](https://redlib.hbubli.cc/r/supremecommander/comments/1dvcsv2/how_does_stacking_engineers_work)
- Age of Empires II AI scripts split the villager workforce with percentage "strategic numbers" (food, wood, gold and stone gatherer percentages, for example 15% gold and 5% stone). Builder count is a separate percentage plus a cap. [search-summary; community guides] — [AoE forum: simple AI scripts](https://forums.ageofempires.com/t/creating-simple-ai-scripts-for-your-custom-campaigns/210881); [airef: 17 SN settings](https://airef.github.io/resources/articles/sn-defaults-to-change.html)
- Foxhole: nothing spawns on its own. Every item is gathered ("scrooped"), refined, manufactured and hauled to forward depots by players. Fronts collapse when "Soldier Supplies" (needed to respawn) run out, not when players do. [unverified: ungrounded model answer]
- Banished devlog (patch 1.0.2 notes): citizens eat from their home inventory. When working far away, they break off tasks to fetch food from the nearest market or storage barn. Travel distance affects starvation and freezing. [search-summary] — [Shining Rock Software blog](https://www.shiningrocksoftware.com/)

### Inferences
- The minimum loop for TW: **site (node) → worker slots (saturating: each extra worker adds less) → stockpile → spend on buildings or units → units hold territory → territory contains sites**. Counting per-second flow (SupCom-style) suits a continuous GMod tick better than discrete batches. Stalling (output scales down when a stock is empty) is cheap to implement and shows the player something readable.
- The AoE II "gatherer percentages" model is the smallest workable allocator: one vector of shares that personality and current needs shift. It maps directly onto a Budget mechanism.
- Distance to storage is an implicit tax on expansion (Banished). A faction that expands far from its depots should get slower, and a forward depot is a meaningful building.

### Gaps
- StarCraft 2 worker saturation (commonly cited: 2 per mineral patch is optimal, the 3rd worker adds less) could not be verified because Liquipedia returned 403. It is not cited.
- Northgard (each new tile costs more food or krowns) and They Are Billions expansion pressure: found no fetchable primary source.
- C&C harvester and refinery mechanics: not researched (budget).

## 2. How RTS / 4X AI decides to expand, build and attack

### Takeaway
Shipped strategy AIs pick targets with three cheap tools: (1) **influence maps**, where each unit spreads its strength over nearby tiles and each side's map is kept separately; (2) **region-level target scoring**, where you attack the most valuable cluster of targets rather than single targets; (3) **utility scoring weighted by personality**, where each option's score is the sum of its values multiplied by the leader's weights. These are small, legible and produce emergent multi-front behaviour.

### Cited Findings
- Kevin Dill, "Spatial Reasoning for Strategic Decision Making", Game AI Pro 2 ch. 31. The architecture was built for the RTS *Kohan II: Kings of War*. [verified, read from PDF] — [Game AI Pro 2 ch. 31 PDF](http://www.gameaipro.com/GameAIPro2/GameAIPro2_Chapter31_Spatial_Reasoning_for_Strategic_Decision_Making.pdf)
  - **Attack regions, not single targets.** Value of a region = the sum of its targets' values plus 25% of the targets in adjacent regions. The value is zero if an adjacent region has a higher total. This stops the AI sending several overlapping, oversized attacks at targets close together. Multiple attacks end up spread out, which forces a "battle on two fronts". [verified]
  - The basis of every attack decision is "the economic and/or military value of the target", weighed against own strength and enemy strength in the area. [verified]
  - **Influence maps:** a unit's strength decays by a fixed amount per tile and is summed over all units. Keep each side's influence separate rather than subtracting (friendly − enemy). Subtraction makes a hotly contested tile and an empty tile both read as 0. [verified]
  - Counting 25% of allies' influence when judging one's own attack power "was the only thing" Kohan II did to make allied AIs cooperate, and it produced coordinated attacks. [verified]
  - Regions also support scoring where to explore and finding chokepoints and cul-de-sacs, for defence and multi-pronged attacks. [verified]
- The Game AI Pro free chapter index includes: Graham, "An Introduction to Utility Theory" (GAP1 ch. 9); Dill, "Dual-Utility Reasoning" (GAP2 ch. 3); Mark, "Modular Tactical Influence Maps" (GAP2 ch. 30); Lewis, "Choosing Effective Utility-Based Considerations" (GAP3 ch. 13); Stanescu, Barriga and Buro, "Combat Outcome Prediction for RTS Games" (GAP3 ch. 25). [verified: index page] — [gameaipro.com](http://www.gameaipro.com/)
- Stellaris AI (Dev Diary #24): every mineral and energy credit is earmarked to a budget post (navies, new colonies, ...). The split is set by the AI's personality and its current needs, and money can move between posts in times of dire need. [search-summary of the official diary] — [Stellaris Dev Diary #24](https://forum.paradoxplaza.com/forum/threads/stellaris-dev-diary-24-ai.912400/)
- Civ IV and Beyond Earth score items by multiplying each flavor value by the leader's personality weight for that flavor, then summing. [search-summary; modding forum] — [Steam BE thread](https://steamcommunity.com/sharedfiles/filedetails/comments/375664674)

### Inferences
- For TW: one influence grid per faction, kept separately, fed by unit strength. It gives frontlines, contested zones and empty land to settle, all at once. "Empty and near my border" is the expansion target. "Contested and valuable" is the attack target.
- Kohan's rule (score regions, suppress a region if a neighbour scores higher) is a near-free way to avoid both dogpiling and scattering. It fits an existing Score mechanism.
- The 25% ally-influence trick is a one-line way to get alliance behaviour.

### Gaps
- Age of Empires II's official scripting docs, Supreme Commander 2's AI talk, and Civ AI GDC talks were not reached. AoE II attack strategic numbers were not documented in what I found.

## 3. Population and society models kept minimal (colony sims)

### Takeaway
Tynan Sylvester's rule: simulate only what reaches the player's mental model, because players supply the meaning themselves (apophenia). Keep detailed rules only for systems that drive stories (food or starvation in a colony sim). Cheap "hair complexity" (cosmetic detail that feeds no system) can be added freely for flavour.

### Cited Findings
- Sylvester, "The Simulation Dream" (2013). [verified, read in full] — [tynansylvester.com](https://tynansylvester.com/2013/06/the-simulation-dream/)
  - "Anything in the Game Model that doesn't copy into the Player Model is worthless."
  - Apophenia: people read intent and emotion into simple events (Michotte's moving balls; a Sims 3 player building a revenge story out of one social mechanic).
  - Ultima Online built a rabbit/wolf/deer/dragon food chain expecting village raids. Players killed everything too fast for the system to run, and it was removed. An early BioShock ecology was also cut.
  - Choose the minimum representation that supports the stories you want. A colony sim needs detailed food because starvation drives its stories.
  - "Hair complexity": details that don't feed back into core systems (Dwarf Fortress dwarf appearance) add flavour cheaply.
  - Tangled systems hide the interesting events from the player. Aim for a "narratively condensed, intensified" version of reality, not a faithful copy.
- Songs of Syx aims to simulate huge populations while still modelling individuals, with AI automating mundane tasks so the player rules at the macro level. Its developer says large-scale builders break immersion because "your population are just numbers". [search-summary] — [songsofsyx.com](https://songsofsyx.com/)
- Banished: citizens need food, housing and warmth. Food is fetched from home, market or barn, and distance matters (see §1). [search-summary] — [Shining Rock blog](https://www.shiningrocksoftware.com/)

### Inferences
- For TW, a population can be a number per town (pop, food stock, housing cap, morale). Only the soldiers and workers near the player need to be real entities (Songs of Syx in reverse: abstract far away, concrete up close).
- Keep simulated only what produces visible events: hunger (a town shrinks or riots), housing (growth stops), morale (desertion or surrender). Everything else is hair complexity: names, flags, building styles.
- Avoid ecologies the player can destroy before they ever run (the UO lesson). Systems should be robust when the player interferes.

### Gaps
- RimWorld's own needs and mood mechanics, Dwarf Fortress internals and the 2017 GDC talk were not read in full.

## 4. Conquest, territory and what happens to a captured town

### Takeaway
Games make conquest a choice with a lasting cost: occupy (keep it intact, with unrest), loot (cash now, unrest), sack or raze (deny it to others), and track occupation separately from ownership. Faction-level war weariness (exhaustion) caps how long wars run, without forcing a total surrender.

### Cited Findings (all [unverified]: one ungrounded model answer; recheck on the official wikis)
- Stellaris: war exhaustion runs from 0 to 100% and rises over time and with losses and occupation. At 100% the opponent can force a status-quo peace after a 24-month countdown. Taking a starbase gives partial occupation, and full occupation needs ground armies on every planet. In a status-quo peace, only claimed and fully occupied systems change hands. [unverified]
- HOI4: supply flows from the capital by rail and sea to supply hubs, then by truck or horse. Overextending past a hub causes attrition. Occupied non-core states produce **resistance** (sabotage) and slowly build **compliance**, which unlocks more of the local factories, resources and manpower. Occupation laws trade harshness against output. [unverified]
- Total War: Warhammer: after capture the choices are Occupy (main building downgraded by 1 tier, minor public-order hit), Loot & Occupy (gold, heavy damage, severe unrest), Sack (gold, the settlement stays with the enemy), or Raze (ruins, which makes a buffer zone). [unverified]
- WorldBox: borders grow tile by tile as villages grow. In same-race wars, captured villages flip intact. In different-race wars, villages are wiped out and must be recolonized. Unhappy villages in large empires rebel and split off. [unverified]

### Inferences
- A captured TW town needs only three states: **contested → occupied (low output, resistance) → integrated (full output)**. Output should rise with time held (HOI4 compliance). This is cheap and readable, and it makes deep conquests economically slow.
- Give the captor one choice per town: hold, loot or raze. This is the loot-now vs keep-later trade-off the AI can score.
- One faction-wide war weariness number (rising with losses and time, falling in peace) makes wars end naturally. Rebellion when a faction is overextended (WorldBox) is a free source of new factions.

### Gaps
- No primary pages fetched for this section (budget and fetch failures). Recheck against stellaris.paradoxwikis.com, hoi4.paradoxwikis.com and totalwarwarhammer.fandom.com.

## 5. Real-world logistics/economy linkage and unit cost analysis

### Takeaway
Supply capacity, not combat power, sets how fast and far an offensive can go. Attrition maths (Lanchester) rewards concentration and keeping units alive, so repairing and recovering damaged vehicles is worth far more than its cost, but only to the side that holds the battlefield afterwards.

### Cited Findings (all [unverified]: ungrounded model answer plus general knowledge; no primary source fetched)
- Van Creveld, *Supplying War* (1977): logistics bounds what is operationally possible. Offensives such as Barbarossa (1941) and Rommel in North Africa stalled when they outran their supply lines. [unverified]
- Lanchester laws: linear law (melee, unaimed fire), where strength scales with N; square law (aimed fire), where strength scales with N². Concentration and survivability compound. [unverified; standard operations-research result]
- Tooth-to-tail: modern forces carry a large support "tail" per combat soldier. Cutting the tail wins early fights but stalls long campaigns. [unverified; no RAND figure verified]
- WWII German recovery and workshop units: tanks knocked out during advances were often recovered and repaired. In retreats, breakdowns became permanent losses because the ground was lost. [unverified]

### Inferences
- For TW: units should have a cost, an upkeep and a repair path. A damaged vehicle that gets back to a depot (or a field workshop in held ground) is cheaper than a new one. Losing ground turns damage into total loss. This creates a natural snowball and a reason to defend.
- Combat outcome prediction (Lanchester-style N² strength, compared via the influence maps) gives the AI a cheap "can I win here" test. Game AI Pro 3 ch. 25 covers this for RTS.

### Gaps
- No primary or RAND source verified. Before quoting this section, fetch van Creveld summaries and a Lanchester reference (e.g. a Wikipedia article, then its primary citations).

## 6. War vs development: how AI factions choose what to spend on (owner's priority question)

### Takeaway
Shipped AIs avoid both suicidal aggression and passivity with the same three tools:
1. **Budget posts.** Income is split into posts (military, expansion, economy, research) by a personality vector and current needs, with emergency reallocation.
2. **War gates.** War is considered only when power ratio, proximity and a personality roll allow it, with separate thresholds for limited and total war and for dogpiling a victim.
3. **A minimum economic floor, then scaling.** The AI secures base income first, then puts surplus into military and science, so it never starves itself to build an army.

### Cited Findings
- **Stellaris DD #24.** Every mineral and energy credit is earmarked for a budget post (navies, new colonies). The split is set by personality and current need, and money moves between posts "in times of dire need". [search-summary of official diary] — [Stellaris Dev Diary #24](https://forum.paradoxplaza.com/forum/threads/stellaris-dev-diary-24-ai.912400/)
- **Stellaris DD #172 ("Reworking the AI").** An AI "interior minister" owns the economy and orders both civil and military construction. The developers noted that the economy side learned to "see the bigger picture", while the military still budgeted objective by objective, and they named that as a weakness. [search-summary] — [Stellaris Dev Diary #172](https://forum.paradoxplaza.com/forum/threads/stellaris-dev-diary-172-reworking-the-ai.1348837/)
- **Stellaris DD #239 (3.3 AI).**
  - The base economic plan is "very small": minimum targets for essential resources (e.g. +20 monthly income).
  - Scaling sub-plans re-add themselves each time they are met, with no upper cap (replacing a 500 alloy/month cap in 3.2), and are mostly alloys (military) and science.
  - As the economy matures, focus shifts to military and science.
  - Conditional sub-plans for materialist, militarist (and total war) and spiritualist empires add science, alloy or unity targets, so economies differ by personality.
  [search-summary] — [Stellaris Dev Diary #239](https://admin-forum.paradoxplaza.com/forum/developer-diary/stellaris-dev-diary-239-ai.1508186)
- **Civ IV leader XML war gates.** [verified] — [Civ4LeaderHeadInfos, CivFanatics Modiki](https://modiki.civfanatics.com/index.php/Civ4LeaderHeadInfos)

  | Field | Meaning | Example values |
  | --- | --- | --- |
  | `iMaxWarRand` | Odds of starting a total war; lower means more likely | ~50 very likely, ~400 unlikely |
  | `iMaxWarNearbyPowerRatio` | Minimum power ratio a nearby target may have, in percent | 80 = target must be weaker; 130 = may be stronger |
  | `iMaxWarDistantPowerRatio` | Same, for distant targets | 30 = target must be far weaker; 100 = about equal |
  | `iMaxWarMinAdjacentLandPercent` | Adjacency needed for total war | 0 allows non-adjacent targets |
  | `iLimitedWarRand` / `iLimitedWarPowerRatio` | Odds of, and power gate for, a limited war | ~40 very likely, ~200 unlikely |
  | `iDogpileWarRand` | Odds of joining an existing war against a common victim | ~20 very likely, ~100 less likely |
  | `iMakePeaceRand` | Odds of ending a war it started | ~10 very likely, ~120 unlikely |
  | `iBaseAttitude` | Base attitude toward other leaders | -1 to 2 |
  | `iBuildUnitProb` | How much to build units | 15 = few, 40 = many |
  | `iRazeCityProb` | How likely to raze captured cities | 0 to 75 |
  | Flavors (e.g. `FLAVOR_MILITARY`) | Weights biasing technology and building choice | 10 in the page's example |

- **Civ IV personalities.** Built-in AI strategies are historic leader personalities: war-seeking (Genghis Khan), culture-oriented, expansion-directed. [search-summary; academic paper using Civ IV] — [Learning in Civ (Amato)](https://www.ccs.neu.edu/home/camato/publications/LearningInCiv-final.pdf). Unspecified flavors default to 5, randomized between 3 and 7. [search-summary; community] — [CivFanatics XML editing thread](https://forums.civfanatics.com/threads/xml-editing-civ4leaderheadinfos.274966/post-6821002)
- **Kohan II.** Attack decisions are based on the target's economic and/or military value against own and enemy strength. Region suppression avoids committing far too many units, "depriving us of the opportunity to use those units in other ways". This is opportunity cost made explicit. [verified] — [Game AI Pro 2 ch. 31](http://www.gameaipro.com/GameAIPro2/GameAIPro2_Chapter31_Spatial_Reasoning_for_Strategic_Decision_Making.pdf)
- **Utility AI references for the scoring itself.** Graham (GAP1 ch. 9), Dill "Dual-Utility Reasoning" (GAP2 ch. 3), Lewis (GAP3 ch. 13). [verified, titles only] — [gameaipro.com](http://www.gameaipro.com/). Dual utility picks options by weighted random among the top-ranked category, which adds variety without stupidity. [unverified: chapter not read]

### Inferences: a compact recipe for "want to murder each other, but not stupidly"
1. **Personality vector per faction** (aggression, expansion, industry, caution), randomized within a band like Civ IV's 3–7. It sets budget shares and war-gate thresholds. This is the whole "flavour" system.
2. **Budget posts with an economic floor** (Stellaris 3.3): secure minimum income and growth first; surplus flows to military, expansion and research by personality share. Emergencies (an invaded town) reallocate. This prevents suicidal all-army builds.
3. **War gate** (Civ IV): declare only if (a) a per-period roll weighted by aggression passes, (b) the target's power ratio is under the personality threshold, with a tighter threshold for distant targets, and (c) the target is adjacent (shares a border on the influence map). Separate cheaper "limited war" (raid or take one town) and "dogpile" options keep factions active without total commitment. This prevents passivity.
4. **Target choice by expected value minus cost** (Kohan): region value (economic + military, plus 25% of neighbours) vs the force needed (influence-map enemy strength). Then compare with the best development option in the same currency. If building a town scores higher than taking one, build.
5. **Exit valve.** War weariness rises with losses and time and feeds a make-peace roll (Civ IV `iMakePeaceRand`; Stellaris exhaustion [unverified]). Wars end before they bankrupt both sides.
6. All of this maps onto existing TW mechanisms (my reading of the PLAN names, not verified against PLAN.md): Budget (posts), Score (utility), Influence field (grid), Guard (war gates) and Ladder (limited → total war). No new subsystem appears to be needed.

### Gaps
- No primary Total War campaign AI or HOI4 AI source reached. The Civ V/VI GDC AI talks and Soren Johnson's own design writing on Civ IV AI were not found.
- Stellaris diary text was seen only through search snippets (the forum fetch failed). Quote it only after reading the official page.
