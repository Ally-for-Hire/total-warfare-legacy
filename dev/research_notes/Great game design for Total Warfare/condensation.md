# Condensation in game design: fewer, deeper systems, cutting, and systemic/emergent design

Scope: principles for turning an overgrown war mod (about 150 Lua files; five "who is winning" judges, four route
planners, seven placement methods, overlapping director and events systems) into a few concepts. Research date
2026-12-03. Sources are primary where marked; secondary coverage of talks is labelled as such. Inferences are mine,
not the sources'.

## 1. Depth from few rules: what the principles are and where they come from

### Takeaway
The canonical sources agree: depth lives in the *decisions and situations* a small rule set produces, not in the count
of rules. Meier measures a game by its interesting decisions, Pardo by "easy to learn, almost impossible to master",
Griesemer by one short combat loop whose *context* always changes. All three also say to cut things that do not feed that core.

### Cited Findings
- Sid Meier (GDC 2012, "Interesting Decisions", revisiting his 1989 GDC line "a game is a series of interesting decisions"): an interesting decision involves a **trade-off**, is **situational** ("Good decisions are situational"), can be **expressive** of play style, is **persistent** (shapes later play), and weighs risk against reward and short against long term. Uninteresting means always picking the same option, or picking at random. — [Game Developer, GDC 2012 coverage](https://gamedeveloper.com/design/gdc-2012-sid-meier-on-how-to-see-games-as-sets-of-interesting-decisions); talk video: [GDC Vault 1015756](https://gdcvault.com/play/1015756/Interesting)
- Meier: players need enough information to choose, so err toward too much. Acknowledge every decision ("The worst thing you can do is just move on"). Pacing matters: too-dense decisions overwhelm and too-sparse ones bore. — [Game Developer](https://gamedeveloper.com/design/gdc-2012-sid-meier-on-how-to-see-games-as-sets-of-interesting-decisions)
- Meier on cutting: "Be ruthless in terms of cutting things out"; he estimates a third or more of what the team tries gets removed for not being fun or interesting enough. — [Game Developer](https://gamedeveloper.com/design/gdc-2012-sid-meier-on-how-to-see-games-as-sets-of-interesting-decisions)
- A secondary summary says the talk cut a Civilization secondary tech tree on the lesson that "something that's interesting you do once doesn't mean it's something interesting to do ten times". The Game Developer article does not contain this, so treat it as unverified until checked against the video. — search-result summary of [GDC Vault 1015756](https://gdcvault.com/play/1015756/Interesting) (unverified)
- Rob Pardo (Blizzard, GDC 2010): "gameplay first", i.e. "design around the core fun gameplay concepts"; the goal is "Easy to learn and almost impossible to master"; Blizzard designs "the games depth first" because depth is the hardest part; "Play, don't tell": text and voice "enhance the story, but not tell it". — [Game Developer, GDC 2010 coverage](https://www.gamedeveloper.com/game-platforms/gdc-blizzard-s-core-game-design-concepts)
- Pardo's 2006 Austin Game Conference keynote listed mantras including "concentrated coolness" and "easy to learn, hard to master" (per a search-result summary; not fetched). — [Engadget 2006](https://www.engadget.com/2006-09-07-rob-pardos-keynote-at-the-austin-game-conference.html)
- Jaime Griesemer (Bungie): in Halo 1 there was "maybe 30 seconds of fun" that happened again and again, and if you can get 30 seconds of fun you can stretch it into a whole game. — [Halopedia transcript of *Making of Halo 2*](https://www.halopedia.org/Behind_the_Scenes:_Making_of_Halo_2)
- Griesemer says the phrase is misread as "repeat one stretch". He meant the same half-minute "in different environments, with different weapons, different vehicles, against different enemies"; "a 3-second loop inside of a 30-second loop inside of a 3-minute loop that is always different"; "No 30 second stretch of Halo is ever repeated; the missions are constantly changing the context on you." The "sandbox" was weapons, vehicles, characters, AI, controls, camera, balance and difficulty. — [Engadget/Joystiq interview, 2011](https://www.engadget.com/2011-07-14-half-minute-halo-an-interview-with-jaime-griesemer.html)
- Nintendo, Breath of the Wild (GDC 2017, Fujibayashi/Dohta/Takizawa): the mechanics were tested first in a 2D NES-style prototype before the 3D world was built (play-first validation of the core). — [TechRadar](https://techradar.com/news/zelda-breath-of-the-wilds-creators-prototyped-with-the-original-nes-classic); [GamesBeat](https://gamesbeat.com/the-legend-of-zelda-breath-of-the-wild-makes-chemistry-just-as-important-as-physics/)

### Inferences
- For Total Warfare the "30 seconds of fun" is the firefight between squads and vehicles. Every strategic system (who is winning, where to go, what to build) earns its place only if it changes the *context* of that loop, as Halo's missions do. If it does not change what the player sees in the fight, it is a cut candidate.
- Meier's test gives a cutting filter for player-facing choices: if a choice has no trade-off, or the player cannot see its consequence, it adds complexity without depth.
- "Depth first" (Pardo) argues for getting one strong core loop working before re-adding breadth.

### Gaps
- No primary source fetched for Go/chess as "depth from few rules". It is commonly cited, but I have no designer quote here.
- Nintendo "if it's not fun, cut it" / Miyamoto "upending the tea table": the Iwata Asks search did not surface the passage, so it is unverified.
- Pardo's "concentrated coolness" wording comes from a summary only.

## 2. Systemic and emergent design: how a few interacting rules create stories

### Takeaway
The working recipe is: (a) a few *global, consistent* rules that every object obeys, (b) units/objects differentiated by
*what they do*, not by bigger numbers, and (c) systems the player can *perceive*, because the story forms in the player's
head. Emergence that the player cannot read is wasted work.

### Cited Findings
- BotW "multiplicative gameplay" (Fujibayashi, GDC 2017 "Change and Constant"): objects react to the player and *also to each other*, so a few consistent mechanics multiply the number of solutions without scripting each one. — [GamesBeat](https://gamesbeat.com/the-legend-of-zelda-breath-of-the-wild-makes-chemistry-just-as-important-as-physics/); [Thumbsticks](https://www.thumbsticks.com/gdc-17-breath-of-the-wild-science-lies)
- BotW chemistry engine (Dohta): a separate engine for *state* changes, beside the physics engine for movement. The world is split into **materials** and **elements**. Commonly reported three rules: elements change materials' states; elements change each other's states; materials cannot change other materials' states. Dohta's reason: puzzles that follow real-world logic can be solved "instinctively". Wording differs between outlets, so check the [GDC Vault recording](https://gdcvault.com/) before quoting exactly. — [GamesBeat](https://gamesbeat.com/the-legend-of-zelda-breath-of-the-wild-makes-chemistry-just-as-important-as-physics/); [Thumbsticks](https://www.thumbsticks.com/gdc-17-breath-of-the-wild-science-lies); [Tom's Guide](https://www.tomsguide.com/us/zelda-breath-wild-design,news-24586.html)
- Harvey Smith, "Systemic Level Design" (GDC 2002, Ion Storm): prefer globally consistent systems (object hierarchies, rules that hold everywhere) over "special case" design (one-off scripted triggers). Consistency lets players learn a rule once and invent solutions. Smith also names the costs: less control over pacing, harder balancing, unforeseen edge cases. — summary of the talk; slides hosted on Smith's site witchboy.net (per search result; not fetched directly)
- Harvey Smith, "Orthogonal Unit Differentiation" (GDC 2003): units (enemies, classes, weapons, abilities) should differ in **kind** (what they do) along independent axes, not in **degree** (HP or damage). Example: two enemies that both charge and shoot, one with more HP, add little; a charger plus a healer who stays back cost about the same to make and widen the player's options a lot. — summary of the talk (same caveat: witchboy.net not fetched directly)
- Tynan Sylvester, "The Simulation Dream" (2013): "The whole value of a game is in the mental model of itself it projects into the player's mind." Complex simulations fail when players cannot perceive them. Ultima Online's ecology was cut after players killed its creatures too fast; Garriott said "literally no-one ever noticed" it. BioShock's planned ecology was also dropped. — [tynansylvester.com](https://tynansylvester.com/2013/06/the-simulation-dream/)
- Sylvester: simulate the "minimum representation that supports the kinds of stories you want to generate". Keep "hair complexity" (flavour that does not feed back into core systems) apart from core systems. In his crop example he rejected designs that added new variables and **reused an existing health variable** instead. Simulations should be condensed, intensified versions of their subject, because real life is not story-rich. — [tynansylvester.com](https://tynansylvester.com/2013/06/the-simulation-dream/)
- Sylvester on apophenia: players read minds and intentions into simple events (Michotte's moving-ball demos; a Sims 3 jealousy story), so the simulation acts as a "co-author" and need not model emotion. Cue this with archetypes, human values at stake and primal emotions. — [tynansylvester.com](https://tynansylvester.com/2013/06/the-simulation-dream/)
- Tarn Adams, "Characterization and Emergent Narrative in Dwarf Fortress": description, mechanics and player agency together produce emergent narrative; he favours systems players can see and interact with. — [Adams essay PDF](https://wileywiggins.com//documents/dorf/Adams%20-%20Characterization%20and%20Emergent%20Narrative%20in%20Dwarf%20F.pdf) (per search summary; not fetched)
- Far Cry 2 (Clint Hocking) as a cautionary case: Hocking said he had built "highly intentional systems… full of emergent gameplay opportunities" on Splinter Cell, "tried to do that again on Far Cry 2, and we realised it was falling apart". Malaria, fire, weather and jamming weapons are what irritated players most. The story used "a simple drama-management engine" to steer toward major climactic events. — [GamesRadar](https://www.gamesradar.com/far-cry-2-worked-because-it-was-broken); [Game Developer, Patrick Redding on FC2](https://gamedeveloper.com/design/redefining-game-narrative-ubisoft-s-patrick-redding-on-i-far-cry-2-i-)

### Inferences
- BotW's split maps onto Total Warfare's problem: one small "state" rule set (what changes what) used by every actor, instead of each subsystem carrying private rules. The project's own eight mechanisms (Actor, Order, Score, Influence field, Ladder, Budget, Guard, Handle) are meant to be that rule set. The five "who is winning" judges are a textbook case of Smith's "special case" design: one Score/Influence reading should answer the question for every consumer.
- Orthogonal differentiation is the guard against condensing too far: fewer *systems* is fine as long as the *units* those systems drive still differ in kind (e.g., a squad that holds versus one that flanks, artillery that suppresses versus a tank that breaks armour).
- Sylvester's "reuse an existing variable" is the direct analogue of "use an existing mechanism before adding a subsystem", which the repo's CLAUDE.md already states as "No special cases".
- Ultima Online, BioShock and Far Cry 2 show that systems the player cannot read cost effort and add nothing. In a GMod war mod, a director or events layer the player cannot tell apart from the battle sim is a candidate to fold in or cut.

### Gaps
- witchboy.net originals (Smith's slides) and the GDC Vault BotW recording were not fetched; the claims above come from consistent secondary summaries.
- RimWorld-specific primary statements on the storyteller design (Cassandra/Phoebe/Randy) were not fetched; only secondary summaries were seen.

## 3. Cutting and scope: how teams decide what to remove, and evidence it helped

### Takeaway
Strong teams cut whatever does not feed the core interaction. They test small pieces that are fun immediately instead
of building big layers and hoping they pay off later, and they expect to throw away a large share of the work (Meier: a
third or more; Subset: reportedly about 60%).

### Cited Findings
- Into the Breach: earlier versions had city-building, a tech tree, and unit damage that persisted between missions; Justin Ma recalled cutting about 60% of what was planned. — [PC Gamer headline/summary](https://www.pcgamer.com/au/into-the-breach-originally-had-city-building-and-tech-trees-creators-reveal/); [GoNintendo summary "scrapped 60…"](https://gonintendo.com/stories/331483-into-the-breach-s-devs-nearly-gave-up-on-the-game-scrapped-60-o) (article bodies not fetched; secondary)
- Matthew Davis (Subset) on why the strategy layer failed: an XCOM/Total War-style layer needed "a little bit more for everything to come together at once later in time"; "We can't sit and try to build up something complex and hope that the pieces line up as we thought they would." They preferred small pieces that were fun right away. — [Game Developer interview, 2018](https://gamedeveloper.com/business/how-subset-games-made-the-jump-from-i-ftl-i-to-i-into-the-breach-i-)
- Davis gave the full account in the GDC 2019 talk "Into the Breach Design Postmortem" (constraints, UI-driven design, cut strategy layer). — [GDC YouTube](https://www.youtube.com/watch?v=s_I07-82-v8) (not watched; topic list from secondary summary)
- Sid Meier: "Be ruthless in terms of cutting things out"; a third or more of what Firaxis tries is cut. — [Game Developer](https://gamedeveloper.com/design/gdc-2012-sid-meier-on-how-to-see-games-as-sets-of-interesting-decisions)
- Valve's Half-Life "Cabal" process (Ken Birdwell, 1999): semi-structured cross-discipline groups owned areas of the game and judged content by play-testing. For Half-Life 2 it became three nearly independent design teams. — [Valve Developer wiki: Cabal](https://developer.valvesoftware.com/wiki/Cabal); [original Gamasutra URL](http://www.gamasutra.com/view/feature/3408/the_cabal_valves_design_process_.php); [GDC 2006 HL2 design-process slides](https://cdn.fastly.steamstatic.com/apps/valve/2006/GDC2006_HL2DesignProcess.pdf) (full text not fetched)
- Sylvester: Ultima Online's ecology and BioShock's ecology were both cut because players could not perceive them. — [tynansylvester.com](https://tynansylvester.com/2013/06/the-simulation-dream/)

### Inferences
- Davis's line about building complex layers and hoping the pieces line up describes overlapping director, events and strategy layers. The Subset cure is to make each surviving layer prove itself in the core loop *now*.
- Practical cut test, combining the sources: does it create a situational trade-off (Meier)? Can the player perceive it (Sylvester)? Does it change the 30-second fight's context (Griesemer)? Is it a special case of an existing rule (Smith)? Failing two or more makes it a cut or merge candidate.

### Gaps
- No primary source fetched for Valve's specific cut decisions or a measured "cutting improved the game" metric. The evidence is designer testimony, not controlled data.
- Nintendo's "if it's not fun, cut it" is not verified (see section 1 gaps).

## 4. Architecture: avoiding special cases, and the cost of feature creep

### Takeaway
The engineering answer to "five judges, four planners, seven placers" is the same one Dungeon Siege reached in 2002:
small self-contained components assembled by data, one mechanism per concern, and no class or function per special case.

### Cited Findings
- Scott Bilas, "A Data-Driven Game Object System" (GDC 2002, Gas Powered Games, Dungeon Siege): over 7,300 unique object types and over 100,000 placed objects (slide figure; some summaries wrongly say 73,000). Each component is "a self-contained piece of game logic"; objects are assembled from components by a data spec. Deep class hierarchies broke because designers keep changing requirements: there are hundreds of ways to decompose the problem into classes, "and they are all wrong". Hot reload without restarting the game. — [Slides on SlideShare](https://www.slideshare.net/slideshow/a-data-driven-game-object-system/257611714); [PDF copy](https://www.sebaslab.com/wp-content/uploads/2022/07/data-driven-game-object-system1.pdf)
- Harvey Smith's systemic vs special-case contrast (section 2) is the design-side twin: global rules over bespoke triggers, which also frees level designers from upkeep. — summary of GDC 2002 talk
- BotW's chemistry engine is one shared rule set applied to every object; no lightning-rod case had to be scripted. — [GamesBeat](https://gamesbeat.com/the-legend-of-zelda-breath-of-the-wild-makes-chemistry-just-as-important-as-physics/)

### Inferences
- For Total Warfare: one Score/Influence read model (the judge), one route service (the planner) with cost parameters as data, and one placement driver with placement *kinds* as data rows rather than seven code paths. This matches Bilas's "components plus data" and the repo's own "no `if kind == …`" rule.
- Variety then lives in data tables (unit kinds, placement profiles, doctrine weights), which can be added without new code paths.

### Gaps
- No quantitative source fetched on the cost of feature creep (e.g., defect rate versus subsystem count). Claims about maintenance cost are inference, not cited data.

## 5. The risk side: when condensation goes too far, and how to keep variety

### Takeaway
Condensation fails when it removes *differences in kind* or makes the game's context static. Good games keep variety with
few systems by varying context (Halo), differentiating units orthogonally (Smith), multiplying interactions (BotW), and
putting variety in data rather than code (Dungeon Siege).

### Cited Findings
- Griesemer: the loop works only because "the missions are constantly changing the context on you"; repeating one stretch is the misreading. — [Engadget/Joystiq](https://www.engadget.com/2011-07-14-half-minute-halo-an-interview-with-jaime-griesemer.html)
- Smith (OUD): units that differ only in degree (HP, damage) add little depth for their cost; differences in kind widen the possibility space. — summary of GDC 2003 talk
- BotW: few rules × many objects = many solutions (multiplicative, not additive). — [GamesBeat](https://gamesbeat.com/the-legend-of-zelda-breath-of-the-wild-makes-chemistry-just-as-important-as-physics/)
- Smith also warns that systemic designs give less pacing control and harder balancing. — summary of GDC 2002 talk
- Far Cry 2 later read as frustrating where systems (malaria, jamming, fire) punished without readable cause. — [GamesRadar](https://www.gamesradar.com/far-cry-2-worked-because-it-was-broken)
- Meier: decision density must be paced; too sparse is as bad as too dense. — [Game Developer](https://gamedeveloper.com/design/gdc-2012-sid-meier-on-how-to-see-games-as-sets-of-interesting-decisions)
- Sylvester's "hair complexity" keeps flavour variety cheap without adding core rules. — [tynansylvester.com](https://tynansylvester.com/2013/06/the-simulation-dream/)

### Inferences
- When merging the five judges or four planners, keep their *distinct outputs* where players feel them. For example, if one planner produced flanking routes and another direct assaults, keep both as cost profiles (data) inside one planner. Do not collapse them into one behaviour.
- Smith's pacing warning means the director and events role (pacing, drama) should not simply vanish when folded in. FC2's "simple drama-management engine" suggests one small pacing layer on top of the systemic core is legitimate; several overlapping pacing layers are not.
- Add cosmetic or flavour variety as "hair" (barks, names, decals), so the core stays small.

### Gaps
- No primary source found that measures a game losing players because it was over-simplified. The risk case rests on designer principles and the FC2 testimony.
