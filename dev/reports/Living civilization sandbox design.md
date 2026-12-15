# Make every faction earn its war

Total Warfare becomes a living ant farm when **war stops being the mod and becomes one purchase a society makes**. Each
faction should run one loop: land yields a flow of supply, supply buys orders (build, house, hire, research, haul,
repair, attack), and finished works raise the faction's capacity to do all of it again. Every order then competes in
one auction, priced in the same currency, with a protected economic floor, so a faction attacks only when a priced
conquest beats its best building or research bid. The games that make people say "this feels alive" agree on what to
show rather than what to simulate. MineColonies players credit couriers and guards running around and builders placing
every block. WorldBox reviewers praise borders that "stretch, retract, and suddenly disappear". Tynan Sylvester's rule
is that anything a player never perceives is worthless. Shipped strategy AIs (Stellaris, Civilization IV, Kohan II)
supply a compact, sourced recipe for "want to murder each other, but not stupidly": budget posts, power-ratio war gates,
region-value targeting and a war-weariness exit. Published village generators (Emilien et al. 2012; Parish and Müller
2001) supply placement that works on arbitrary terrain: a scored seed, then the road that serves it. The economy is
also the performance plan, because population can stay a number and only what sits near the player has to exist. All
of it fits Total Warfare's eight mechanisms. Its biggest gap today is that it has never built a building of its own.

## One loop, one purse: the whole society in seven nouns

Every RTS and colony economy reduces to the same cycle: resource site, workers, stockpile, spending, units that hold
territory, and territory that contains more sites. Games differ in three knobs: whether income is a stock or a flow,
what caps it, and what happens when it runs short. Supreme Commander counts income as a per-second flow, and running
dry ("stalling") switches off shields and slows production instead of halting everything
([SupCom Wiki](https://supcom.fandom.com/wiki/Energy); [FAF guide](https://wiki.faforever.com/Play/Learning/Beginners-Guide-to-Forged-Alliance)).
Both were seen only in search summaries, but the pattern is uncontroversial. Total Warfare already has the right
income shape. `TW.BaseIncome` pays per second from held territory, so the loop needs no new currency. What it lacks is
the other half. Today the commander, the expansion system, the forts and the emplacements each spend from that income
with no shared decision, and nothing the faction builds raises its future capacity.

MineColonies shows the smallest growth engine that reads well on screen. **Beds set the population cap and the
population fills it on its own.** A child arrives after 5 minutes plus a random 0-10 minutes, a timer scaled by
current over maximum citizens, so births slow as the colony fills. A birth needs a free bed and at least two citizens
([ReproductionManager source](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/managers/ReproductionManager.java)).
The default start is 4 citizens and the configured ceiling is 250
([ServerConfiguration](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/api/configuration/ServerConfiguration.java)).
Happiness is a soft multiplier, not a gate. It is built from security (two guards per three citizens), housing level,
food, guard towers and recent deaths, and it raises the starting skill of new colonists
([Happiness wiki](https://minecolonies.com/wiki/needs/happiness/)). One building gates the rest: **a builder "can only
build or upgrade any other hut up to the level of their own hut"**
([Builder's Hut wiki](https://minecolonies.com/wiki/buildings/builder/)). Research tiers are gated the same way by
University level. Some picks are exclusive "or" groups, and research unlocks buildings, population caps and new guard
types ([Research wiki](https://minecolonies.com/wiki/systems/research/)).

Translated, a Total Warfare faction needs seven nouns and no more. A **Settlement** is an HQ with a claim radius. A
**Work** is anything built: a house, a depot, a workshop, a wall line, a gun pit. Each Work has a tier and a
construction stage. **People** are a count per settlement, capped by beds in houses. A **Job** is a slot on a Work
that turns people into output, with diminishing returns per extra worker. **Supply** is the single stock, fed by
territory and by workplaces. A **Tier** is the ladder every Work, the research track and the war posture climb. A
**Bid** is any order priced against the purse. Sylvester's advice is to choose the "minimum representation" that
supports the stories you want. Food matters in a colony sim because starvation drives its stories
([Sylvester, The Simulation Dream](https://tynansylvester.com/2013/06/the-simulation-dream/)). Total Warfare's stories
are growth and war, so one stock (supply) and one population count are enough. Food, wood and ammunition as separate
resources would add ledger work no watcher can see. The stall rule gives shortage a visible form: when supply runs dry,
build and repair rates scale down, and builders visibly idle.

Research should be the existing adaptive doctrine on a ladder. Exclusive picks (armour or guns, walls or mobility)
give each faction a lasting identity, and the HQ tier gates the research tier, as the University does. MineColonies
also adds 3 to a colony's threat score for every completed research
([RaidManager source](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)).
That ties progress to danger and gives a built-in difficulty curve.

| Concept | Mechanism it lives in | What it replaces or absorbs |
| --- | --- | --- |
| Faction, Settlement, Work, crew | Actor | Forward posts, forts and emplacements as separate kinds of thing |
| Build, upgrade, house, research, haul, repair, recover, attack | Order (each with a supply cost) | Per-system spending paths |
| Value of each order per unit of supply | Score | Separate "is it worth it" checks in commander, expansion, forts |
| Per-faction strength, value, threat and siting maps (kept separate, not subtracted) | Influence field | Ad hoc proximity tests; placement heuristics |
| Work tiers, construction stages, research tiers, war posture | Ladder | Fort tiers, ruins, doctrine stages |
| Purse posts with an economic floor; entity and level-of-detail caps | Budget | `TW.BaseIncome` spent by four owners |
| War gates, grace period, placement validation, input bounds | Guard | Scattered checks |
| Promoted entities, merged meshes, wall lines | Handle | One prop per piece |

The Works registry already tracks every built thing through to a "wrecked" event, and ruins already persist per map.
That is most of the Work actor. The missing parts are a tier, a stage, and the rule that a Work raises capacity (beds,
job slots, claim radius, build tier). No ninth mechanism is needed.

## War is one bid in the auction, priced in supply

Shipped strategy AIs avoid both the suicidal army and the passive turtle with three tools, and Total Warfare needs all
three. The first is **budget posts with a floor**. In Stellaris every mineral and energy credit is earmarked to a post
(navy, colonies and so on). Personality and current need set the split, and money moves between posts "in times of
dire need" ([Stellaris Dev Diary #24](https://forum.paradoxplaza.com/forum/threads/stellaris-dev-diary-24-ai.912400/)).
The 3.3 rework made the base economic plan deliberately "very small", a set of minimum income targets. Scaling
sub-plans, mostly military and science, then re-add themselves each time they are met, with no upper cap
([Dev Diary #239](https://admin-forum.paradoxplaza.com/forum/developer-diary/stellaris-dev-diary-239-ai.1508186)).
Both diaries were read only through search summaries, so treat the numbers as indicative. The structure is the point:
**secure a small income floor first, then let surplus flow by personality**, and a faction can never starve itself to
build tanks. Stellaris's own developers named the remaining weakness: the economy learned to "see the bigger picture"
while the military still budgeted objective by objective
([Dev Diary #172](https://forum.paradoxplaza.com/forum/threads/stellaris-dev-diary-172-reworking-the-ai.1348837/)).
Total Warfare should put both sides in the same auction from the start.

The second tool is **war gates**. Civilization IV's leader files encode the decision as a few numbers, and the
CivFanatics modding wiki documents them ([Civ4LeaderHeadInfos](https://modiki.civfanatics.com/index.php/Civ4LeaderHeadInfos)):

| Civ IV field | What it gates | Total Warfare reading |
| --- | --- | --- |
| `iMaxWarRand` (~50 likely, ~400 unlikely) | Odds of starting a total war | Aggression roll per strategic period |
| `iMaxWarNearbyPowerRatio` (80 = target must be weaker; 130 = may be stronger) | Power a nearby target may have | Priced-power ratio from the influence fields |
| `iMaxWarDistantPowerRatio` (30-100) | Same, for distant targets | Tighter gate beyond supply range |
| `iLimitedWarRand` / `iLimitedWarPowerRatio` | Cheaper limited war | A raid or a single-settlement grab, the lower Ladder rung |
| `iDogpileWarRand` | Joining a war on a common victim | Opportunism when a rival is already bleeding |
| `iMakePeaceRand` | Ending a war it started | Exit roll driven by war weariness |

Personality flavours default to 5 and are randomised between 3 and 7
([CivFanatics thread](https://forums.civfanatics.com/threads/xml-editing-civ4leaderheadinfos.274966/post-6821002)).
A four-number personality (aggression, expansion, industry, caution) drawn in such a band is the whole flavour system.
It sets the post shares and the gate thresholds.

The third tool is **target value against opportunity cost**. Kevin Dill's Kohan II architecture bases every attack on
"the economic and/or military value of the target" weighed against own and enemy strength. It scores regions, not
single targets: a region's value is the sum of its targets plus 25% of the targets in adjacent regions, and it is
zeroed if a neighbour scores higher. That stops the AI from sending overlapping, oversized attacks, which would deprive
it "of the opportunity to use those units in other ways". It also keeps each side's influence map separate, because
subtracting friendly from enemy makes a hotly contested tile and an empty one both read as zero. Counting 25% of an
ally's influence was "the only thing" Kohan II did to make allied AIs attack together
([Dill, Game AI Pro 2 ch. 31](http://www.gameaipro.com/GameAIPro2/GameAIPro2_Chapter31_Spatial_Reasoning_for_Strategic_Decision_Making.pdf)).

MineColonies supplies the value function. Its raid strength sums +5 per adult citizen plus skills, **+5 + level²/5 per
building**, and +3 per completed research, scaled by fullness. Colonies below 75 points are never raided. Raids come
in a band of nights, never sooner than 10 and forced after about 16. Difficulty adapts to outcomes: it eases after
losses above 15% (with a longer delay), hardens after losses under 5%, and counts civilian deaths double. A "mercy"
stop ends a raid at 50% losses
([RaidManager source](https://github.com/ldtteam/minecolonies/blob/version/main/src/main/java/com/minecolonies/core/colony/events/raid/RaidManager.java)).
Reused as a rival's worth, that formula makes a growing neighbour both a juicier prize and a larger threat. The grace
threshold protects a new corner settlement, and the cadence band builds tension instead of constant fighting.

Put together, the decision is one comparison, run on a slow strategic tick. Every candidate order (a house, a workshop
tier, a research pick, a forward depot, a raid, a conquest) produces value per unit of supply. A conquest's value is
the target region's worth times the chance of winning, plus whatever is taken, minus expected priced losses and minus
the supply-distance tax of holding it. The highest bids win until the period's purse runs out, but only after the floor
post is funded. Defence is not war: a rival's rising influence along the border raises the defence post's share
without opening a war. Wars end through weariness, which rises with losses and time, falls in peace, and feeds the
make-peace roll. **Aggression makes war bids appear; price decides whether they win.** That is the owner's "murder
each other, but not stupidly" in one rule.

The power test must use priced combat power, not head counts. Dupuy's 598-battle database found that attackers with
3:1 odds won 74% of the time, but attackers below 3:1 still won 58-63%, and surprise multiplied effective strength by
about 1.5-2.5 ([Dupuy Institute](https://dupuyinstitute.org/2016/07/11/trevor-dupuy-and-the-3-1-rule/)). A hard 3:1
gate would make factions too timid. A probability curve over priced power, nudged by surprise (attacking a rival
already at war elsewhere), matches the evidence.

Conquest needs a lasting cost, or one win snowballs into the end of the map. The pattern from Stellaris, Hearts of Iron
IV and Total War is a staged hold (contested, then occupied at low output, then integrated) plus a choice per captured
town to hold, loot or raze. This came from an ungrounded model answer and needs checking against the official wikis
before any number is used. The shape is cheap and readable, though: a captured settlement's output climbs with time
held, so deep conquests are economically slow and the conqueror keeps a reason to build.

## Settlements grow by scored seeds, then roads, then stages

The closest published match to "a village that grows on arbitrary terrain" is Emilien, Bernhardt, Peytavie, Cani and
Galin (2012). Growth is a sequence of (settlement type, building type) steps. Each step samples random positions,
rejects impossible ones, and accepts a seed with probability proportional to an **interest score: zero if any criterion
is impossible, otherwise the weighted sum of criteria in [-1, 1]**. The criteria are sociability (attraction at a
preferred non-zero distance from other buildings, repulsion when too close), accessibility (a bell on distance to the
nearest road), slope (a bell per building type, with hard limits), water distance, fortification (inside the walls),
and geographic domination (height above the surroundings, used for defensive sites). Static criteria are precomputed
maps, and dynamic ones update as buildings and roads appear. **Every new building is immediately followed by its road**:
a shortest path whose cost adds slope, curvature, water and a high cost for crossing a building, while existing roads
cost far less, so new roads reuse the network. Plots claim frontage along the road and extend perpendicular to it. The
authors rejected Voronoi plots as too isotropic, and the generated plots matched a real village's neighbour count
(2.87 against 2.81) ([Emilien et al. 2012](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)).

Parish and Müller's CityEngine adds cheap corrections for roads that hit illegal ground. A segment is pruned, rotated
within a limit (which produces roads that follow coastlines), or flagged as a bridge. New segments snap to nearby
crossings, so the graph looks planned. On hills, main roads follow the least elevation and short connectors climb the
slope ([Parish and Müller 2001](https://cgl.ethz.ch/Downloads/Publications/Papers/2001/p_Par01.pdf)). Townscaper's
solver "is actually allowed to fail silently", and Bad North validated navigability after generation, restarting from
saved state on failure, because "you can't rely on a navigation mesh for an island that isn't technically built yet"
([Stålberg interview](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)).

This maps onto Total Warfare without a new subsystem. **The interest score is a Score over Influence-field layers.**
Static layers are computed once per map and cached alongside the ruins: slope and clearance from hull traces against
map brushes and props, water, height dominance, and existing map buildings (today recognised only by their doors).
Dynamic layers are the faction's own works and roads, its border, and rival influence. A faction spawned in a corner
seeds its HQ at the best-scoring point there. Houses attract to the HQ at a preferred distance. A depot attracts to the
road toward the frontier. A gun pit attracts to dominant ground facing the strongest rival field. The Guard's job is to
refuse a seed whose footprint fails a trace, to keep a vehicle-width lane open (validated before commit, as Bad North
did), and to leave a gap rather than retry forever. Arbitrary maps then cost nothing special. The scores adapt, and a
cramped map simply yields denser, smaller settlements.

Military doctrine adds base zoning terms to the same sum: command post central, supply near the entry road, ammunition
isolated at the edge, towers on the perimeter spaced to see their neighbours, and a winding entry. These came only
from search summaries of ATP 3-37.10 and related manuals, with no distances obtained, so they are attractor and
repulsor shapes, not numbers. Expansion uses WorldBox's rule. When a settlement runs out of space or local sites,
settlers found a new one just past the border, and new cities aim slightly beyond the kingdom edge to claim more space
([Pro Game Guides](https://progameguides.com/guides/how-to-grow-civilizations-in-worldbox-god-simulator/);
[superworldbox changelog](https://superworldbox.com/changelog); both seen only as search summaries). In Total Warfare
terms, the expansion target is "empty and adjacent on my influence field". The existing forward posts become the first
stage of a new settlement instead of a dead end.

Building kits should follow Bethesda's rules. Footprints are multiples of one another (512 with 256 works; 384 leaves
gaps), snap is at half a footprint, the door frame is standard, the narrowest gap is at least two character widths so
AI can pass, slopes run 30-45°, and floor thickness is fixed. Seven such kits built over 400 Skyrim cells, and players
notice repeated detail before repeated architecture
([Burgess, GDC 2013](https://gamedeveloper.com/design/skyrim-s-modular-approach-to-level-design)). GMod cannot
reshape map terrain, so slopes need either pillar foundations or stepped terraces chosen by a slope threshold per
building type. That is an inference, not a sourced finding.

Staged construction is where the watcher's attention goes, and the evidence is consistent. MineColonies builders place
one order at a time, in a chosen readable pattern (row by row, a Hilbert curve, an inward spiral), resume a cancelled
build where they left off, and list missing materials
([Builder's Hut wiki](https://minecolonies.com/wiki/buildings/builder/)). Players say "I absolutely love watching the
NPC's in Minecolonies build everything by hand", and also complain that early builders are "mind numbingly slow"
(Reddit, via search summary). So the stage ladder for every Work should be: ghost plan, staked plot, foundation,
frame or scaffold, walls, roof, then a decoration pass that may lag. Each stage is a visible jump. The pace is set by
the builder's tier and the supply actually delivered. Upgrades should be a new, larger schematic, so tier 2 reads as a
different building rather than a stat change. For fortifications, Foxhole's tiers (dirt, then wood or steel, then
concrete that must cure) already exist in the earlier research
([Foxhole Update 32](https://www.foxholegame.com/post/update-32-release-notes)). Damage should run the same ladder
backwards. A shelled house drops a stage, and the last stage is the persistent ruin Total Warfare already saves. **Ruin
is stage zero, and rebuilding is climbing again**, which turns the existing persistence into visible history.

## Life is what the player sees moving: carriers up close, borders from afar

The community evidence on why MineColonies feels alive points to two things. **"The colony 'feeling alive' mostly comes
through couriers and guards running around, and the colony growing in size as your builders build more."** Players
also value being "able to walk down your streets and enter your shops" over an isometric view (r/Minecolonies, via
search summary; individual threads not opened). The request system behind the couriers is a chain. A worker checks its
own hut, then a courier fetches from the warehouse, then a crafter is asked to make the item and posts its own
requests, and only then does the request fall to the player, shown as a red gear over the worker's head
([Requests wiki](https://minecolonies.com/wiki/systems/request/)). Most complaints come from that last step: "Nearly all
my time is spend dealing with one demand or another". In Total Warfare no player is the fallback, so **every request
must end inside the faction**: own stock, then a carrier from the depot, then a workplace, then a bid to build the
missing Work. A stalled chain is a bug, not a mechanic.

The Settlers series makes the same point more purely: one carrier per road segment hands goods from flag to flag, so
throughput and jams are visible ([Wikipedia](https://en.wikipedia.org/wiki/The_Settlers_(1993_video_game)), via search
summary). Amit Patel adds that the player never controls people directly, and still wished he could "see general
trends" ([simblob](https://simblob.blogspot.com/2006/07/old-classic-settlers-ii.html)). Total Warfare's supply carried
by runners on foot is the right instinct at the wrong scale. Inside a settlement, a few walking carriers sell the
economy. Between settlements and toward the front, the earlier research favours visible trucks and depots that can be
ambushed, as in Squad. The stock arithmetic stays in the ledger either way. The carriers are the proof, not the
mechanism.

Up close, people need names and marks, but only a few. RimWorld holds a colony near 12 named colonists against
Dwarf Fortress's roughly 200, so the player can know each one. It shows three traits, two backstory phrases and lasting
injuries, and Sylvester notes that "two lines of code choosing a random thought" create a reason and a connection
([RPS 2016](https://hn.jakechampion.name/reader/https://www.rockpapershotgun.com/2016/08/12/how-rimworld-generates-great-stories)).
For Total Warfare that means a handful of named people per settlement (the builder, the depot master, a sergeant, a
veteran tank commander) with one trait and a visible mark (a scar, a promotion, a repainted hull), while everyone else
stays anonymous. Persistent named history belongs to places: the bridge where a counter-attack held, the village
founded after a war, the ruin of the first HQ. That is Dwarf Fortress's Legends idea, whose carry-forward claims came
only from search summaries of Tarn Adams interviews. Barks must come from the real plan, as the earlier F.E.A.R.
research showed. A builder who shouts "out of supply" while idle teaches the stall rule better than any HUD.

From afar, the spectacle is change at the edges. The praised element of WorldBox, a game with no goal, is watching
kingdom borders "stretch, retract, and suddenly disappear"
([Wikipedia, WorldBox reception](https://en.wikipedia.org/wiki/WorldBox)). The founding order there (fire, town hall, a
few houses, then gathering, then upgrades) is a fixed script that tells a viewer at a glance what stage a settlement
has reached (search summary only). Sylvester's warning applies to the whole design: "Anything in the Game Model that
doesn't copy into the Player Model is worthless", and dense interconnection turns into an unreadable "hairball"
([The Simulation Dream](https://tynansylvester.com/2013/06/the-simulation-dream/)). So every growth step must change
something visible at a distance. A drawn border moves, a building jumps a tier, a new settlement marker appears, a
column of smoke rises from a captured town. A smooth hidden number does not count. A trend readout (territory,
population and works over time, plus a short history feed) answers Patel's wish without turning the mod into a
spreadsheet. Pacing comes from the earlier research's crude director (build-up, peak, fade, relax), fed by the same
ledger. In a civilisation that pacing lives in the raid band and the war-weariness cycle, so peace has visible building
booms and war has visible pauses in construction.

## Detail follows the player's eye; the rest is a ledger

The cheapest civilisation is mostly numbers. Songs of Syx's developer warns that in large builders "your population
are just numbers" ([songsofsyx.com](https://songsofsyx.com/), search summary). For Total Warfare that warning is the
plan: be abstract far away and concrete up close. The earlier research already found the pattern in shipped games.
S.T.A.L.K.E.R.'s A-Life treats offline simulation as "the LoD" of online behaviour beyond about 150 m, and Left 4 Dead
populates only areas near players and never spawns anything in view. Assassin's Creed Unity's crowd talk describes
recycling a pool between low- and high-detail NPCs so thousands can persist
([GDC Vault](https://www.gdcvault.com/play/1022141/Massive-Crowd-on-Assassin-s)). A Japanese write-up puts the
full-behaviour tier at about 12 m, a figure seen only in a search summary. MineColonies shows the cost of ignoring this.
Players name late-game server lag from entity count ("5 people ... times 200 colonists each is 1,000 active
entities"; Reddit, via search summary). So a settlement's people live as a count, plus a small Budget of promoted
entities placed where the player is looking: two carriers on the main street, a builder on the active site, a guard on
the wall. When the player leaves, the abstract routine keeps running, so the place has changed when they return.

Buildings follow the same rule. Bad North merged each generated island into one mesh to cut draw calls
([Stålberg interview](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)),
which is the one primary-sourced performance fact in the notes. Reports on Rust (per-chunk merged meshes rebuilt in the
background), Space Engineers (huge merged grids spike when damaged because everything rebuilds) and Factorio (idle
entities sleep and wake on events) come from search summaries only, but they bracket the answer consistently. **Merge
per Work or per wall line, never per base.** Total Warfare's proven-feasible merged-mesh wall is the unit: one entity
per line, multi-convex physics, per-convex ACF damage, a client mesh. Houses and depots become the same kind of entity
with a few convexes. Distant settlements can drop the decoration pass entirely and show only massing and the border.
Foxhole's reported structural-integrity rule (each added piece multiplies effective health by a factor below 1) is a
natural brake against one giant merged fortress. It nudges the AI toward several linked complexes, which is also better
for rebuild cost (search summary only). GMod's own limits on IMesh vertex counts and on merged collision were not
researched, and they must be checked on the GMod wiki before the format is frozen.

Placement has a cost too. Emilien's offline generator took minutes on a 4096×4096 grid, mostly in plot generation
([Emilien et al. 2012](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)). In a live server that means a
coarse grid, static layers computed once per map and cached, and dynamic layers updated only around the newest seed.
It also means a strategic tick measured in seconds, not frames: a handful of candidate samples per bid, scored and
traced off the hot path. The construction stages themselves are the throttle. A Work that takes a minute to climb its
stages spreads its traces and spawns across that minute, so growth is watchable and cheap for the same reason.

## The sortie learner becomes the society's engineering office

The earlier research's military findings slot into this loop as prices, not as a separate system. The Kursk data
showed **"knocked out" is not "lost"**. The Totenkopf division returned about 57% of damaged tanks to duty, and a Soviet
dataset repaired 84% of KVs against 44% of M3 Stuarts. Germany built the Bergepanther because it was losing repairable
tanks in withdrawals ([Dupuy Institute](https://dupuyinstitute.org/2018/07/30/the-tank-repair-and-replacement-efforts-of-ii-guards-tank-corps-compared-to-totenkopf-ss-division/);
[Tank Archives](https://www.tankarchives.com/2014/11/reliability-and-repairs.html);
[HistoryofWar](https://www.historyofwar.org/articles/weapons_bergepanther.html)). Wald's survivorship correction means
a learner must score every sortie (returned intact, repaired, recycled or destroyed), never deaths alone
([Wikipedia, Survivorship bias](https://en.wikipedia.org/wiki/Survivorship_bias)).

In a living civilisation each of these becomes a Work, an Order or a price. A **workshop is a Work** with a tier and a
queue capacity. Repair is an Order with a supply cost and a time out of action. Recovery is an Order to tow a disabled
hull home, possible only where the faction holds the ground, which makes recovery a reason to defend a sector. The
existing ACF rule (repair at 90% remaining mass, otherwise recycle) is the Kursk line between damaged and written off,
and the recovery step makes it depend on territory. The sortie learner's output is the **expected priced loss** of each
kind of operation, net of what comes back. That number is the cost side of every war bid in the auction above, so the
learner directly sets how expensive war looks. A faction whose tanks keep coming home cheaply sees war as affordable. A
faction losing whole hulls on retreats sees conquest priced high, bids for walls, workshops or research instead, and
picks the armour branch of its doctrine. Exchange ratios also drive war weariness, so a bad war ends sooner.

The learner also gives the research ladder its reasons. Research picks are Bids like any other, and the learner tells
the Score which pick pays. More armour if returning hulls show penetrations in one zone, a better gun if hits keep
failing to kill. That is the Normandy lesson: a secondary account of British operational research reports that only
38% of the relevant Allied hits penetrated, and that the warning was suppressed ([DTIC AD0779850](https://apps.dtic.mil/sti/trecms/pdf/AD0779850.pdf)). A watcher sees the result in the
world, as a workshop that gets busy, a new tank tier rolling out of a bigger factory, and wrecks that look like what
killed them. Supply distance closes the loop. A depot is a Work, the cost of holding ground rises with distance from
one, and an offensive culminates when building the next depot loses the auction to building at home.

## Conclusion

The research reframes the owner's request. A living civilisation and a smarter war are the same feature, because a
faction only fights "not stupidly" when war has to outbid something else it wants. Total Warfare already pays income,
tracks works to their ruin, persists ruins, and has merged-mesh walls and a doctrine. What it lacks is the thing that
makes the rest worth watching: works that raise capacity, a single auction that prices war against growth, and growth
that happens in visible stages at the places the player walks through. The condensation follows from that. Four
spenders become one purse, every built thing becomes one Work on one stage ladder, ruins and fort tiers become the ends
of that ladder, and the military learner becomes the price list.

The open risks are evidential and specific. The WorldBox growth rules, the Millénaire autonomy and diplomacy that
MineColonies lacks, the Stellaris diaries, the conquest-state models and the base-zoning doctrine were seen only
through search summaries. The Kenshi, Mount and Blade and Stronghold models of lived-in, raidable towns were not
researched at all. GMod's mesh and collision limits are unchecked. None of these block the design's shape, which rests
on primary sources: MineColonies' source code, Civilization IV's leader schema, Kohan II's targeting, Emilien's
generator and Sylvester's essay. They should all be verified before any constant is written into code. The cheapest
proof is one corner faction on one map, with an HQ, beds, a single workplace, carriers and a builder climbing stages,
and no war at all. If watching that alone is not yet absorbing, adding rivals will not fix it.
