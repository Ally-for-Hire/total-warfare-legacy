# Living civilization sandbox design: civilization, colony and god-sim lessons for a self-running GMod faction

Research notes, 2026-12-03. Search method: the `web_search` (Gemini) MCP tool failed on every call (RemoteDisconnected), so built-in WebSearch plus WebFetch were used. Items that come only from search-result summaries (not a fetched page) are marked **(summary only, unverified)**. Budget was about 18 tool calls, so several named games got no primary source; those are listed under Gaps rather than filled from memory.

## WorldBox: how civilizations spawn, expand, found villages, build, fight and split; why it is watchable with zero input

### Takeaway
WorldBox runs on a few readable rules: a village gets a hearth and a town hall first, then a few houses. Settlers split off to found new villages when land, wood or space runs out, and they settle just past the kingdom border. Surplus resources upgrade the town hall and houses. Kingdoms war, ally and rebel. Reviewers single out watching borders "stretch, retract, and suddenly disappear" as the appeal.

### Cited Findings
- Developed by Maxim Karpenko. Work began in 2011, a Flash prototype came out that year, and a Newgrounds release followed in 2012. Later releases: Android (Dec 2018), iOS (Feb 2019), Windows (Oct 2019) and Steam (Dec 2021). — [Wikipedia: WorldBox](https://en.wikipedia.org/wiki/WorldBox)
- Several races (humans, orcs, elves, dwarves, humanoid animals) build civilizations that grow, declare war, form alliances and rebel. The player can also force rebellion, alliance or war. Version 0.21 added alliances and clans formed by kings and leaders. — [Wikipedia: WorldBox](https://en.wikipedia.org/wiki/WorldBox)
- PC Gamer (Joseph Knoop) noted that the game has no ultimate goal and praised watching kingdom borders "stretch, retract, and suddenly disappear". RPS (Graham Smith) called his roughly four hours with it "a happy four hours". — [Wikipedia: WorldBox, reception](https://en.wikipedia.org/wiki/WorldBox)
- Founding order: once a village is founded, creatures immediately build a fireplace and a town hall, then about 3 to 5 houses before they start gathering resources. **(summary only, unverified; third-party guide)** — [Pro Game Guides](https://progameguides.com/guides/how-to-grow-civilizations-in-worldbox-god-simulator/)
- Splitting: if there is not enough fertile soil, wood or space in the kingdom they spawn in, settlers start their own village. **(summary only, unverified)** — [Pro Game Guides](https://progameguides.com/guides/how-to-grow-civilizations-in-worldbox-god-simulator/)
- Upgrades: when a village has no room left for a mine, villagers spend stored stone, iron, gold and wood to upgrade the town hall and some houses. **(summary only, unverified)** — [Pro Game Guides](https://progameguides.com/guides/how-to-grow-civilizations-in-worldbox-god-simulator/)
- Changelog: each race has its own city zone radius, and settlers aim slightly beyond the kingdom border instead of lining up with it, so new cities claim more space. **(summary only, unverified; changelog not fetched)** — [superworldbox.com changelog](https://superworldbox.com/changelog)
- Rebellion: a village leader with the "loyal" trait prevents that village from rebelling (player suggestion board). Players also report that bigger villages make rebellions less effective. **(summary only, unverified; community boards, not official)** — [ideabox: Better rebellions](https://ideabox.featureupvote.com/suggestions/255079/comment/384855); [bugbox: rebellion less effective](https://bugbox.featureupvote.com/suggestions/255410/rebellion-less-effective-due-to-huge-villages)

### Inferences
- The founding order (hearth, then hall, then 3 to 5 houses, then gathering, then upgrades) is a fixed visual script that tells a viewer at a glance what stage a settlement is in. A GMod faction could use the same order: a campfire prop, then a command tent, then a few shelters, then work sites.
- "Overflow causes a split" (out of space or resources, so found a new village just past the border) gives territorial growth from one simple rule. Placing new villages just outside the border is what makes the map coverage visibly grow.
- Borders are the main thing people watch from a distance. A drawn territory edge that changes over time is probably the highest-value element for the far view.
- Rebellion is driven by leader traits and village size, so a civilization can fracture from inside as well as fall to conquest, which keeps a zero-input run from stalling into one winner.

### Gaps
- I found no Karpenko devlog or interview with the growth formulas (population caps, territory radius per building, war declaration conditions). The fandom wiki did not come up in search. The superworldbox changelog was not fetched.
- The exact WorldBox city-zone radii and rebellion rules are unverified.

## Dwarf Fortress and RimWorld: agents with jobs, needs and visible activity, accumulated history, and why players retell the stories

### Takeaway
Tynan Sylvester's position: the game is a story generator and a "co-author". Players supply meaning through apophenia, so systems only matter if the player can see them. Use a small cast of named characters, legible thoughts and moods, lasting physical marks such as scars, relationship labels, and a storyteller that paces threats. Tarn Adams adds that characters must be able to act outside their assigned roles, and that world history must carry forward and be readable (Legends).

### Cited Findings
- Sylvester describes apophenia as players extracting "more story meaning from a game event" than the mechanics represent. — [Rock Paper Shotgun, 2016 (reader mirror)](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- Every colonist is named and the colony is held to about 12, against roughly 200 dwarves in Dwarf Fortress, so the player can know each person. — [RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- Relationship labels such as sibling and spouse create meaning on their own. Opinions form from events, traits and some randomness. — [RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- Mood is a sum of memory-based offsets, and a threshold triggers a mental break. The break's cause is chosen semi-randomly, weighted by intensity. Sylvester says "two lines of code choosing a random thought" create a reason and a connection. — [RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- Persistent injuries (lost toes, facial scars) become story hooks, while temporary thoughts fade. — [RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- Information is limited but visible: three traits, two backstory phrases, ten skills. Hidden details have no story value. — [RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- Storytellers pace events. Cassandra Classic escalates threats with colony wealth and combat power and builds in rest periods. Randy Random is random, yet overlapping events still read as narrative. — [RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- Sylvester notes a trade-off with graphics: more detailed visuals narrow the room for the player's imagination, which is why he admires Dwarf Fortress's ASCII. — [RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)
- "The Simulation Dream": players only experience the model they build in their own head, so a system that does not register there is wasted. Ultima Online and BioShock cut ecology systems that players never noticed. — [Game Developer: The Simulation Dream](https://www.gamedeveloper.com/design/the-simulation-dream)
- Sylvester: "The game is a co-author, not an author." Good simulation stories put human values at stake (life and death, alone and together, wealth and poverty) and use archetypes. — [Game Developer: The Simulation Dream](https://www.gamedeveloper.com/design/the-simulation-dream)
- Interconnected systems that grow too dense become an unreadable "hairball". The remedy is "story-richness", the share of interactions that are interesting. Model only the minimum the target stories need. "Hair complexity" (flavor that feeds back into nothing) is cheap and safe. — [Game Developer: The Simulation Dream](https://www.gamedeveloper.com/design/the-simulation-dream)
- GDC 2017 talk "RimWorld: Contrarian, Ridiculous, and Impossible Game Design Methods" frames RimWorld as a story generator rather than a game. — [GDC Vault](https://gdcvault.com/play/1024686/-RimWorld-Contrarian-Ridiculous-and)
- Tarn Adams: world-generation events now carry into play (stolen artifacts, heroes reclaiming them), and heroes move between sites while unseen. He calls stories that cannot continue "bad". **(summary only, unverified)** — [PC Gamer](https://www.pcgamer.com/dwarf-fortress-creator-tarn-adams-talks-about-simulating-the-most-complex-magic-system-ever)
- Adams: much emergent narrative comes from characters acting outside their assigned roles, which makes them actors in their own stories. **(summary only, unverified)** — [PC Gamer 2025](https://www.pcgamer.com/games/sim/dwarf-fortress-dwarves-are-more-human-than-human-creator-says-theyre-allowed-to-embody-bigger-emotions-theyre-allowed-to-make-bigger-mistakes-theyre-allowed-to-do-anything)

### Inferences
- For a first-person walk through the settlement, give a few soldiers or workers persistent names, one or two visible traits, and lasting marks (scars, a missing helmet, a promotion insignia). Leave everyone else anonymous. That matches RimWorld's named cast of about 12.
- Keep a short, readable history: battles won, villages founded, leaders killed, all tied to places on the map. This is the Legends-mode idea and gives the player something to retell.
- Pace with a storyteller loop (build-up, threat, rest) instead of constant fighting. Escalate with the faction's wealth, as Cassandra does.
- Cut any system the player cannot see while walking around or watching from far away. Prefer "hair complexity" flavor (idle props, chatter) over deep hidden economies.

### Gaps
- I did not fetch a primary Tarn Adams interview. The Adams claims come from search summaries.
- I found no source on how a Dwarf Fortress fortress's physical layout accumulates over time.

## Settlers, Banished, Songs of Syx, Against the Storm, Manor Lords, Anno, Kingdoms and Castles, Foundation: visible production chains, growth stages and expanding borders

### Takeaway
The Settlers series makes logistics visible. One carrier per road segment hands goods flag to flag, and both throughput and jams show up on screen. Reviewers say a working mini-city is "very satisfying just to watch". Manor Lords shows growth stages through house plots that upgrade in three levels, gated by nearby services. Settlement tier counts how many plots reached each level.

### Cited Findings
- Settlers: every road segment has one carrier. Flags are transfer points: a carrier sets goods down at a flag and the next carrier picks them up. More flags means more carriers and higher capacity. Goods pile up at flags and can bring the network to a halt. **(summary only, unverified)** — [Wikipedia: The Settlers (1993)](https://en.wikipedia.org/wiki/The_Settlers_(1993_video_game)); [settlers2.net road guide](https://settlers2.net/guides/roads/)
- A Settlers FAQ says it is "very satisfying just to watch it in action" once a first mini-city runs. Reviewers note that the player sets priorities and the game carries them out without micromanagement. **(summary only, unverified)** — [serfcity.faq (textfiles archive)](https://discmaster.textfiles.com/view/21544/11-Util.zip/gg2-aug.zip/GGUIDE2.ZIP/info/serfcity.faq)
- Amit Patel on Settlers II: the player never controls people directly and shapes the outcome through buildings and transport priorities. Long chains are introduced gradually, roads become visible bottlenecks, and watchtowers need soldiers to expand territory. He wishes he could "see general trends", since the economy is hard to read in aggregate. — [simblob: Old classic Settlers II](https://simblob.blogspot.com/2006/07/old-classic-settlers-ii.html)
- Manor Lords burgage plots have three levels. Each needs a resident family to upgrade. Level 2 needs services such as a well and a church plus market goods. Level 3 needs a level 2 church and a tavern with ale. The top settlement tier (Large Town) needs 30 plots, 20 at level 2 or higher and 15 at level 3. Requirements come from early-access guides, and the guides disagree. **(summary only, unverified)** — [PC Gamer guide](https://www.pcgamer.com/games/city-builder/manor-lords-how-to-upgrade-burgage-plots); [Twinfinite](https://twinfinite.net/guides/manor-lords-settlement-level-upgrade-requirements/)

### Inferences
- Carrying goods is the cheapest way to make an economy visible. Even a few NPCs walking a crate or ammo box from a supply point to a gun emplacement or construction site tells a walking player that the society works.
- Upgrades gated by services (house level 2 only when a well or church is near) mean each upgrade shows on screen as a building changing, and the reason is readable. A tent, then a hut, then a stone building is the far-view equivalent of the WorldBox town hall upgrade.
- Patel's complaint, that he could not see trends, suggests a far-view overlay or summary (population, territory, stockpile over time) is still needed alongside the ambient carriers.

### Gaps
- No primary or devlog sources were retrieved for Banished, Songs of Syx, Against the Storm, Anno, Kingdoms and Castles or Foundation. The one search that covered them returned only Manor Lords guides. These games need a follow-up pass.
- I found no Blue Byte developer interview on why carriers were made visible.

## Kenshi, Mount & Blade and Stronghold: towns and fortresses that feel lived in, factions that build and get raided

### Takeaway
No sources were gathered for this question within the call budget.

### Cited Findings
- None retrieved.

### Inferences
- None drawn without sources. The topic needs a dedicated pass.

### Gaps
- Not researched: Kenshi's raids and town destruction, Mount & Blade's village raiding and prosperity, and Stronghold's peasant work loops and castle life. All are uncovered.

## "Feels alive" up close: ambient life techniques with few agents

### Takeaway
Big studios get "many people living their lives" from AI level of detail: full behavior only near the player, cheap recycled crowds farther out, and coarse off-screen simulation so routines continue while unseen. Assassin's Creed Unity and Kingdom Come: Deliverance I and II both gave GDC talks on this.

### Cited Findings
- AC Unity GDC 2015, "Massive Crowd on Assassin's Creed Unity: AI Recycling" (Francois Cournoyer): an AI level-of-detail technique swaps low- and high-detail NPCs from a pool without the player noticing, which made thousands of persistent, interactive NPCs possible. — [GDC Vault 1022141](https://www.gdcvault.com/play/1022141/Massive-Crowd-on-Assassin-s)
- A Japanese write-up of the same talk describes three tiers managed in bulk, with detail falling off by distance. The top tier, with full behavior, runs within about 12 m of the player. **(summary only, unverified)** — [Game Watch Impress](https://game.watch.impress.co.jp/docs/news/20150307_691715.html)
- AC Unity "crowd events" postmortem (Christine Blondeau, GDC 2015): a system for directing crowds of hundreds of NPCs into events. — [GDC Vault 1022211](https://www.gdcvault.com/play/1022211/Postmortem-Developing-Systemic-Crowd-Events)
- Marketing figures (30,000-crowd capacity, a 12,000-NPC mission crowd) are not confirmed in-game counts. **(summary only, unverified)** — [GameSpot](https://www.gamespot.com/articles/assassins-creed-unity-can-support-crowds-of-30-000/1100-6421542/)
- Kingdom Come: Deliverance I and II talk, "Supporting Thousands of NPCs" (Petr Smrcek): covers how AI LOD and optimizations evolved. Thousands of NPCs keep daily routines and react to the player even when the player is far away. The Vault lists it as GDC 2026, and the year is unconfirmed. The gamedev.net page returned HTTP 403. **(summary only, unverified)** — [GDC Vault 1035718](https://gdcvault.com/play/1035718/Supporting-Thousands-of-NPCs-in); [gamedev.net](https://gamedev.net/news/supporting-thousands-of-npcs-in-kingdom-come-deliverance-kingdom-come-deliverance-ii-r5526/)
- KCD behavior trees include a "Long Distance Move" part. Supporting horse-owning NPCs needed complex pathfinding for just two characters, which illustrates the cost of every routine feature. **(summary only, unverified)** — [GamesRadar](https://gamesradar.com/games/rpg/kingdom-come-deliverance-had-to-add-complex-pathfinding-for-just-2-npcs-that-owned-horses-if-you-want-to-do-this-feature-you-have-to-support-it)
- Other relevant GDC sessions found but not opened: "Free Range AI" (Far Cry 3 / Saints Row 4 open-world ambient AI), and talks on Final Fantasy XV town ambient AI and Watch Dogs 2's reactive crowd. — [GDC Vault: Free Range AI](https://gdcvault.com/play/1020110/Free-Range-AI-Creating-Compelling); [Game Developer: FFXV NPCs](https://gamedeveloper.com/programming/the-ai-systems-that-govern-i-final-fantasy-xv-i-s-believable-npcs); [Game Developer: Watch Dogs 2 crowd](https://gamedeveloper.com/design/video-how-i-watch-dogs-2-i-created-a-reactive-crowd-of-npcs)

### Inferences
- For GMod's tight entity and NPC budgets, copy the level-of-detail idea directly. Run full behavior (animations, chatter, carrying) only for the few NPCs within about 10 to 20 m of the player. Simulate the rest as abstract counts on the faction's data, and spawn or recycle actual entities as the player approaches, as AC Unity recycles its pool.
- Off-screen routines should keep running in abstract form (KCD) so that the camp has changed when the player comes back. Changed state is what makes a place feel lived in.
- Each routine feature (mounts, vehicles) costs navigation work. Pick a few cheap, visible routines: carrying, building, standing guard, sitting at the fire.

### Gaps
- No primary sources were retrieved on Red Dead Redemption 2 ambient life, Skyrim's Radiant AI schedules and packages, or the sensory layer (night lights, chimney smoke, scaffolding, ambient sound). Those claims would be unsourced, so I left them out.
- The KCD talk content (LOD tiers, off-screen handling) is behind GDC Vault and was not read.

## Watchability of autonomous growth from a distance: incremental progress, readable states, the "ant farm" appeal, timelapses

### Takeaway
The strongest sourced evidence is indirect. Kingdom borders changing over time (WorldBox), an economy that runs itself after the player sets priorities (Settlers), and legible cause and effect (Sylvester's "player model" and "hairball" warning) are what make autonomous growth watchable. No sources were gathered on SimAnt, ant-colony sims, Factorio or Creeper World.

### Cited Findings
- Watching borders "stretch, retract, and suddenly disappear" is the praised spectacle in a game with no goal. — [Wikipedia: WorldBox reception](https://en.wikipedia.org/wiki/WorldBox)
- Once a first mini-city works, it is satisfying just to watch, without micromanagement. **(summary only, unverified)** — [serfcity.faq](https://discmaster.textfiles.com/view/21544/11-Util.zip/gg2-aug.zip/GGUIDE2.ZIP/info/serfcity.faq)
- A system that does not register in the player's mental model is wasted. Overly interconnected systems become an unreadable "hairball". — [Game Developer: The Simulation Dream](https://www.gamedeveloper.com/design/the-simulation-dream)
- Even a hands-off player wants to "see general trends" in the economy. — [simblob](https://simblob.blogspot.com/2006/07/old-classic-settlers-ii.html)

### Inferences
- For the far view, every growth step should change something visible: border area, building tier, a new village marker. Hidden stat gains should have a visible counterpart, or they are wasted for a watcher.
- Discrete stage jumps (tent, then hut, then stone; new village founded) make a timelapse look like progress. A smooth hidden number does not.
- Add a simple history or trend readout (territory over time, villages founded, wars) as Patel wished for.

### Gaps
- Not researched: SimAnt, ant colony simulators, Factorio's spreading base, Creeper World, and timelapse appeal. No sources were gathered for these.
