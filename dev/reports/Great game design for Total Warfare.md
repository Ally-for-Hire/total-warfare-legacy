# Condense the war into a readable ant farm

The best games are great for a reason that has little to do with being bug-free: **every system they run can be read by
the player**. The art says who is who, the world teaches without text, every action gets an honest response, and a few
rules interact to produce many situations. Valve's own documents show the method. Valve set a strict visual read order
(team, then role, then weapon) and tested it in pure silhouette. The studio treated playtests as experiments and called
the game "done" when playtests were "no longer painful to watch". It also removed feedback that taught the wrong lesson.
The design literature agrees that depth comes from interesting decisions and changing context, not from more
subsystems, and that simulation players cannot perceive is wasted effort (Ultima Online's ecology went unnoticed).
War sandboxes add the techniques that make self-running armies watchable: a pacing director, detail that drops with
distance from the player, news drawn from what units witnessed, barks generated from the real plan, morale that spreads
between neighbours, and logistics as visible objects. Real military history says what to simulate. The key distinction
is between "knocked out" and "lost": in one Kursk dataset 57% of damaged tanks returned to duty. Learners must also
correct for survivorship bias, as Wald did, and combat power should be priced, not counted. For Total Warfare
the implication is concrete. Five "who is winning" judges, four route planners, seven placement methods, about nine
death-only learners and six cost-exchange calculations should collapse into one ledger, one planner, one placer and one
sortie-based learner, and the war's story should move out of the console and into the world.

## Valve makes art a gameplay instrument with a fixed read order

Half-Life 2's look is one idea applied everywhere. A warm, layered, decaying Eastern European city carries a cold,
oversized alien occupier grafted onto it, and **the contrast of two material languages tells the story**. Viktor Antonov
chose the setting because it was, in his words, a world "nobody had explored", and wanted "to make that architecture do
your storytelling" ([Wikipedia](https://en.wikipedia.org/wiki/Viktor_Antonov_(artist));
[Combine OverWiki](https://combineoverwiki.net/wiki/Viktor_Antonov)). The developer commentary shows the art steering
play: testers missed the Citadel, so Valve **added birds flying toward it**. Lightmap resolution was raised on key
surfaces and cut on distant ones. Vista spots spent the whole performance budget on one view, and distant tracers and
audio sold a city at war ([HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)).
Half-Life: Alyx added the rule that abstract-scale structures need human scale cues (scaffolds, floor lines, rows of
small lights) before their size reads
([Alyx commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)).

Team Fortress 2 turned this into an explicit method. The GDC 2008 deck gives a **read hierarchy: team ("friend or foe?")
by colour, class ("run or attack?") by silhouette, and selected weapon by the "highest contrast at chest level"**
([Mitchell, GDC 2008](https://cdn.fastly.steamstatic.com/apps/valve/2008/GDC2008_StylizationWithAPurpose_TF2.pdf)). All
nine classes had to be identifiable "only in silhouette with no internal shading", and that test validated each concept.
High-frequency detail was left out. Colours "border on realism" with muted tones dominating and saturation kept to small
areas, and repetitive structures were kept to a minimum because they add visual noise
([Mitchell, Francke and Eng, NPAR 2007](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)).
Left 4 Dead applied the same thinking to the world. Colour correction greys most of the palette so health packs, blood
and exits stand out. Warm light marks safety, local contrast rises before a horde, and fog was lightened so silhouettes
stay visible. Testers confused the survivors with zombies until the TF2 lessons were applied
([Game Developer, 2008](https://gamedeveloper.com/art/in-depth-how-valve-makes-art-to-enhance-gameplay)). Danger gets
light: HL2 grenades got "a bright red light and a particle trail", and Alyx's armoured headcrabs got a pulsing weak spot
at eye level ([HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2);
[Alyx commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)).

Environmental storytelling closes the loop. Smith and Worch define it as staging player space so it "can be interpreted
as a meaningful whole" ([GDC Vault](https://www.gdcvault.com/play/1012647/What-Happened-Here-Environmental)). By the
notes' summary, its strongest form joins authored scenes with **systemic traces**, and it must never stage something
the mechanics cannot do. HL2's drained seabed and rusted ships show extraction without a word of text
([HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)). A war simulation produces these
traces for free if they persist and if they are truthful: a wreck should look like whatever actually killed it.

Cohesion, the opposite of the "modded" look, came from a short list of written conventions applied to every asset, and
from locking the look early in an "art zoo" map before levels were built from it
([NPAR 2007](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf);
[HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)). The research found no primary
source that lists modded failure modes. The likely tells are inferred as the inverse of Valve's rules: mixed material
languages within one faction, saturation everywhere, noisy backgrounds, floating or clipping parts, and UI colours from
outside the palette. On HUD versus diegetic display, one study found players read **health better on a HUD and ammo
better in-world**, which argues for a mixed approach rather than doctrine
([Peacocke et al., 2018](https://www.yorku.ca/mack/ec2018.html)).

## The game is always teaching, so every signal must be true

Valve's commentary states the governing rule outright: "The game is always teaching, even when it's not by design." The
clearest example is a zap that made zombies flinch. It led a tester to believe the gravity gun's punt was an effective
weapon, so Valve **removed the flinch animation**. Other cases follow the same logic. Ravenholm strips ammo so the
gravity gun becomes the obvious verb. A teeter-totter puzzle rehearses the later washing-machine puzzle, and a confusing
lever was changed to break off. One lesson matters most for a war game: players missed a new effect during combat because
"people have a very limited ability to learn new things when under stress"
([HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)). Portal taught each concept alone,
simplified cluttered art, and inserted two extra chambers when one idea arrived too fast
([Game Developer](https://www.gamedeveloper.com/pc/best-of-gdc-the-secrets-of-i-portal-i-s-huge-success)). Mario 1-1's
Goomba was invented late because the Koopa was too complex for a first enemy
([Eurogamer](https://www.eurogamer.net/miyamoto-on-world-1-1-how-nintendo-made-marios-most-iconic-level), URL
unverified in the notes).

The process behind this is reproducible. Birdwell's account of the Half-Life Cabal describes **200+ silent playtests,
each yielding about 100 action items**. Observers gave no hints, and the team later logged position, health and events
to graph boring or overly hard spots
([Birdwell, Game Developer](https://www.gamedeveloper.com/design/the-cabal-valve-s-design-process-for-creating-i-half-life-i-)).
The HL2 process slides say "Playtests are your experiments". The loop was to build 15 minutes of rough play, test it,
and set next week's priorities from the result, and Valve "felt done as soon as playtesting was no longer painful to
watch". At Alpha the rules were no major new elements, "be ruthless and cut your worst problems", and add density with
existing elements ([Valve, GDC 2006](https://cdn.fastly.steamstatic.com/apps/valve/2006/GDC2006_HL2DesignProcess.pdf)).
Ambinder's later deck adds that playtesting is "not bug testing" and that "nothing beats direct gameplay observation"
([Ambinder, GDC 2009](https://cdn.fastly.steamstatic.com/apps/valve/2009/GDC2009_ValvesApproachToPlaytesting.pdf)).

Game feel completes the picture. The juice talks (Vlambeer's "Art of Screenshake", "Juice it or lose it") show that
weight comes from **many layered responses without rule changes**: flash, bass, knockback, hitstop, screenshake,
persistent debris. The notes list these talks with URLs written from memory and unverified, so treat the technique
list as consensus practice rather than a cited finding. Truthfulness is the constraint here too. HL2 kept the
paint-can splatter that confirmed thrown objects mattered and removed the misleading flinch. In ACF terms, **a ricochet
must look and sound different from a penetration**, and no effect may claim damage the simulation did not deal.

Defaults are design. Factorio's developers call the first 15 minutes critical. They replaced console error messages
that players missed with flying text where the player is looking, and they found that a fully silent, explore-first
tutorial strands players who miss one basic concept ([Factorio FFF #261](https://factorio.com/blog/post/fff-261)).
Trouble in Terrorist Town, Garry's Mod's most durable mode, lasted because it "took care of all these rules
automatically", added a karma system against griefing, and stayed stable for server owners
([TTT history](https://troubleinterroristtown.com/about/history/)).

## Depth lives in decisions and context, not in subsystem count

Sid Meier measures a game by its interesting decisions: they involve a trade-off, depend on the situation, persist, and
are acknowledged ("The worst thing you can do is just move on"). He also estimates that **a third or more** of what his
team tries gets cut ([Game Developer, GDC 2012](https://gamedeveloper.com/design/gdc-2012-sid-meier-on-how-to-see-games-as-sets-of-interesting-decisions)).
Jaime Griesemer's "30 seconds of fun" is widely misread. He meant the same half-minute loop in ever-changing contexts:
"No 30 second stretch of Halo is ever repeated; the missions are constantly changing the context on you"
([Engadget](https://www.engadget.com/2011-07-14-half-minute-halo-an-interview-with-jaime-griesemer.html)). Rob Pardo's
Blizzard designs "depth first" and aims for "easy to learn and almost impossible to master"
([Game Developer, GDC 2010](https://www.gamedeveloper.com/game-platforms/gdc-blizzard-s-core-game-design-concepts)).
Subset cut about 60% of Into the Breach's plan, including a strategy layer. Matthew Davis's explanation applies directly
to a mod with overlapping strategic layers: "We can't sit and try to build up something complex and hope that the pieces
line up as we thought they would"
([Game Developer, 2018](https://gamedeveloper.com/business/how-subset-games-made-the-jump-from-i-ftl-i-to-i-into-the-breach-i-)).

Systemic design explains how few rules make many stories. Breath of the Wild's chemistry engine applies a small set of
state rules to every material and element, so outcomes are **multiplicative** and players predict them "instinctively"
([GamesBeat](https://gamesbeat.com/the-legend-of-zelda-breath-of-the-wild-makes-chemistry-just-as-important-as-physics/)).
Tynan Sylvester's "The Simulation Dream" is the most important single source for Total Warfare. "The whole value of a
game is in the mental model of itself it projects into the player's mind." Simulations fail when players cannot perceive
them, as Ultima Online's ecology did ("literally no-one ever noticed"). He calls for the "minimum representation that
supports the kinds of stories you want", keeps flavour ("hair complexity") out of core systems, and in one example
**reused an existing health variable instead of adding a new one**. Players also supply intention through apophenia,
so the simulation need not model it ([Sylvester](https://tynansylvester.com/2013/06/the-simulation-dream/)). Far Cry 2 is
the cautionary case. Clint Hocking said its emergent systems were "falling apart", and malaria, fire and jamming weapons
irritated players because they punished without a readable cause ([GamesRadar](https://www.gamesradar.com/far-cry-2-worked-because-it-was-broken)).

The engineering side reached the same answer in 2002. Dungeon Siege's object system assembled **over 7,300 object types
from self-contained components by data**. Its author argued that there are hundreds of ways to decompose a game into
class hierarchies "and they are all wrong"
([Bilas, GDC 2002](https://www.sebaslab.com/wp-content/uploads/2022/07/data-driven-game-object-system1.pdf)). The
counterweight is Harvey Smith's orthogonal unit differentiation (from secondary summaries only): units should differ in
*kind*, not in HP. Condensing systems is safe; condensing away differences in kind is not. When merging planners or
judges, keep the distinct behaviours (flank versus direct assault) as data profiles inside one mechanism.

A combined cut test follows from these sources. Does the feature create a situational trade-off (Meier)? Can a player
perceive it (Sylvester)? Does it change the context of the core fight (Griesemer)? Is it a special case of an existing
rule (Smith, Bilas)? A feature that fails two of these questions is a candidate to merge or cut.

## Watchable armies need a director, levels of detail, witnesses and voices

Left 4 Dead's Director is the closest model for a war director. It is deliberately crude. It estimates per-player
intensity from damage, incapacitation and nearby deaths, then cycles through **Build Up, Sustain Peak (3-5 s), Peak
Fade, and Relax (30-45 s)**. "Algorithm adjusts pacing, not difficulty", and boss encounters sit outside the cycle. The
same talk introduces the Active Area Set, which populates only the navigation areas near players, and a rule to **zero
the wanderer count when an area becomes visible**, so nothing spawns in view
([Booth, Valve 2009](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf)).
S.T.A.L.K.E.R.'s A-Life treats offline simulation as "the LoD" of online behaviour. Characters beyond about 150 m move
on a coarse graph and resolve fights by formula plus randomness, smart terrains hand out jobs that produced bases and
campfires, and **news is generated only when a character witnessed an event or its consequences**
([Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)). STALKER 2 shows the
cost of getting the promote/demote boundary wrong: players saw NPCs appear near them
([PC Gamer](https://pcgamer.com/games/fps/stalker-2-devs-reassure-players-yes-a-life-2-0-is-in-the-game-no-its-not-working-right-and-yes-fixes-are-on-the-way)).

Perceived intelligence is largely communication. F.E.A.R. runs three states and a planner, and Orkin's chapter on its
combat dialogue is subtitled "The Illusion of Communication"
([Orkin, GDC 2006](https://pages.cs.wisc.edu/~dyer/cs540/handouts/gdc2006_orkin_jeff_fear.pdf);
[Game AI Pro](https://www.oreilly.com/library/view/game-ai-pro/9781482254792/K23980_C002.xhtml)). Monolith's diary calls
shouted warnings "the most apparent manifestation" of squad intelligence
([GameSpot](https://www.gamespot.com/articles/fear-designer-diary-2-a-study-of-smart-ai-part-ii/1100-6134022/)). Barks
must come from the actual plan, or watchers notice the mismatch. RimWorld adds a storyteller that picks events from a
few colony statistics, overlaps incidents on purpose, and **eases off as the colony shrinks so decline becomes an arc**.
It also keeps a small cast with distinct, readable traits
([Game Developer](https://gamedeveloper.com/design/how-i-rimworld-i-fleshes-out-the-i-dwarf-fortress-i-formula)).
Bannerlord shows morale as contagion: each nearby friendly casualty (up to ten) lowers a soldier's morale, panicking
neighbours spread panic so a few routers break a formation, and nearby kills restore it
([GameBanshee, TaleWorlds blog summary](https://www.gamebanshee.com/3wppf)).

Milsims make logistics physical and therefore watchable. In Squad, FOBs start with zero supplies and need trucks
(about 3,000 points for a conventional logistics truck) to haul construction and ammunition points from main base. A
radio alone spawns nobody until a HAB is built, and small squads ambush supply trucks as a recognised tactic
([Squad wiki](https://squad.fandom.com/wiki/FOB), community-sourced). Foxhole makes the front a supply chain with
visible stages. **Connected fortification segments share one health pool**, bunkers trade size for structural
integrity, and forts grow in tiers from hand-dug through hammer upgrade to concrete that must cure
([Foxhole Update 32](https://www.foxholegame.com/post/update-32-release-notes);
[Foxhole wiki](https://foxhole.wiki.gg/wiki/Logistics)). Arma's community frameworks are reported, without primary
documents in this research, to virtualise distant units, use finite reinforcement pools, and dispatch resupply convoys
that players can ambush. The reported failures are aimbot accuracy and no reaction to suppression. These are unverified
claims, but they agree with the STALKER and L4D sources.

## Real war says model recovery, bias, price, intent and supply distance

**"Knocked out" is not "lost."** From 4 to 18 July 1943, the Totenkopf SS Division at Kursk had 18 tanks destroyed and
119 damaged, of which 68 returned to duty. That is about 57% of damaged tanks repaired and only about 13% written off.
Returns came in bursts (21 tanks one day, 17 another). The Soviet II Guards Tank Corps wrote off about 37%, and the
author estimates a true repair return near 25% after removing reserve tanks counted as repairs
([Dupuy Institute](https://dupuyinstitute.org/2018/07/30/the-tank-repair-and-replacement-efforts-of-ii-guards-tank-corps-compared-to-totenkopf-ss-division/)).
A Soviet 10th Army dataset shows heavier vehicles were more repairable: **84% of KVs were repaired at the repair base,
against 44% of M3 Stuarts**. It also shows that 12-41% of losses happened on the march rather than in battle
([Tank Archives](https://www.tankarchives.com/2014/11/reliability-and-repairs.html)). In the US 1st Army, about 40% of
lost tanks burned, and infantry anti-tank rockets caused 13% of tank losses but 21% of crew losses
([Dupuy Institute](https://dupuyinstitute.org/2016/08/26/u-s-tank-losses-and-crew-casualties-in-world-war-ii/)). The
Bergepanther existed because Germany was losing repairable tanks in withdrawals for lack of heavy recovery vehicles
([HistoryofWar](https://www.historyofwar.org/articles/weapons_bergepanther.html)). Repair therefore depends on holding
the ground, is limited by queue capacity, and arrives with a lag of days. Cross-army loss figures are not comparable,
because armies counted repairable tanks differently.

**Survivorship bias is the learner's central trap.** Abraham Wald's Statistical Research Group derived the damage
distribution of all aircraft from the planes that returned. Hits on survivors show where a plane can be hit and still
come home, so zones with few hits on survivors are the suspected lethal zones
([Wikipedia, Survivorship bias](https://en.wikipedia.org/wiki/Survivorship_bias);
[CNA, Wald 1943](https://www.cna.org/analyses/1980/a-method-of-estimating-plane-vulnerability)). British 2 Operational
Research Section analysed Allied tank casualties in Normandy. A secondary account reports that only 38% of Sherman 75 mm
and 6-pounder hits penetrated German armour, and that the researchers' warning about the gun was suppressed
([DTIC AD0779850](https://apps.dtic.mil/sti/trecms/pdf/AD0779850.pdf);
[Canadian Military History](https://scholars.wlu.ca/cmh/vol7/iss1/8)). A learner that scores only deaths sees half of
the evidence. A learner that scores only returns makes Wald's error.

**Price combat power, do not count heads.** Lanchester's square law makes aimed-fire power scale with numbers squared.
The linear law fits one-on-one and area fire, practitioners use exponents around 1.5, and neither law holds when not all
troops are engaged ([Wikipedia](https://en.wikipedia.org/wiki/Lanchester%27s_laws)). Dupuy's database of 598 battles
found that **attackers with 3:1 won 74% of the time, but attackers below 3:1 still won 58-63%**. Only 17.7% of attacks
had 3:1, the average was about 2:1, and surprise multiplied effective strength by about 1.5-2.5. Dupuy called the 3:1
rule ambiguous because it does not say whether to count men, weapons or firepower
([Dupuy Institute](https://dupuyinstitute.org/2016/07/11/trevor-dupuy-and-the-3-1-rule/)). The research found no
sourced cost-per-kill tables, so absolute costs remain a design choice. The structure is clear, though: score value
destroyed against value lost, and count a recovered vehicle as a fraction of its cost.

**Command by intent, defend in depth, and let supply distance cause culmination.** Mission command descends from
Auftragstaktik ("A favourable situation will never be exploited if commanders wait for orders"). ADP 6-0 lists clear
commander's intent, disciplined initiative and mission orders among its seven principles
([Wikipedia](https://en.wikipedia.org/wiki/Mission_command)). Boyd's OODA loop frames advantage as a faster decision
cycle ([Wikipedia](https://en.wikipedia.org/wiki/OODA_loop)). Defence in depth trades space for time with layered,
mutually supporting positions and a mobile reserve that counter-attacks once the attacker loses momentum
([Wikipedia](https://en.wikipedia.org/wiki/Defence_in_depth)). Clausewitz's culminating point is where supply, losses
and fatigue erode an attack ([Wikipedia](https://en.wikipedia.org/wiki/Culminating_point)). The Red Ball Express needed
**a peak of 5,958 trucks moving about 12,500 tons a day** to sustain the 1944 pursuit. It ran 83 days, and its limits
were maintenance and driver fatigue ([Wikipedia](https://en.wikipedia.org/wiki/Red_Ball_Express)). Suppression drills,
obstacle siting and the breaching sequence (SOSRA) came to this research only through an ungrounded summary. They need
checking against ATP 3-21.8 and ATP 3-90.4 before anything is coded to their numbers.

## What this means for Total Warfare's code

The code survey describes a mod that is not over-simulated so much as **over-plural**. Each question it asks is answered
in several places, and most of the answers are invisible. The sources above point to one owner per question and to a
visible trace for every answer. The project's eight mechanisms (Actor, Order, Score, Influence field, Ladder, Budget,
Guard, Handle) are already the right "chemistry engine". The work is to fold the duplicates into them, not to add a
ninth mechanism.

| Today (survey) | Condensed concept | Source logic |
| --- | --- | --- |
| 5 "who is winning" judges | One war ledger: territory plus priced combat power per side, read by director, commander and HUD | Smith/Bilas: one global rule; Dupuy: combat power, not counts |
| 4 route planners | One planner with cost profiles as data (direct, flank, covered, convoy) | Keep differences in kind as data, not code paths |
| 7 placement methods | One placer; fort, emplacement, depot and FOB are data rows | Bilas components plus data |
| ~6 cost-exchange calculations | One ledger entry per engagement: value destroyed minus value lost, recoverable losses at fractional cost | Kursk repair data; Lanchester/Dupuy |
| ~9 learners, death-only | One sortie learner: every vehicle trip ends as returned-intact, returned-repaired, recycled or destroyed, with hit zones and cause | Wald; Kursk; US cause-of-loss shares |
| Supply carried on foot | Visible convoys and FOB objects that can be raided; advance rate falls with distance from the depot | Squad, Foxhole, Red Ball, culmination |
| News to console only | Witnessed news, barks from the real plan, persistent wrecks and captured-fort props | STALKER, F.E.A.R., Smith/Worch |
| Forts: separate props in short arcs | Merged-mesh wall lines with shared health, tiered growth, sited for overlapping fire | Foxhole Update 32; defence in depth |

The learner change matters most for the "ant farm learns" goal. A vehicle that retreats, is repaired and returns is
today never scored, so every learner sees only the dead, which is the reverse of Wald's sample and just as biased.
**The unit of learning should be the sortie, not the death.** Record hits by zone and by weapon class on every vehicle
that comes back, and also on every wreck the owning side can still reach. Estimate the chance of a kill per zone and
weapon from both samples. Treat zones that are rarely hit on returning vehicles as suspected lethal zones until wrecks
prove otherwise. Charge each sortie its real cost: full price for destroyed or recycled vehicles, and repair cost plus
time out of action for repaired ones. The existing rule (ACF repair at 90% remaining mass, otherwise recycle) is
already the Kursk distinction between damaged and written off. It needs a recovery step, so that a side holding the
ground can tow disabled hulls home and a retreating side loses them, as the Bergepanther history shows. The learner then
drives doctrine directly: buy more of what comes back cheaply, armour or avoid what kills, and pull back when the priced
exchange turns bad.

Supply on foot is the clearest case of simulation nobody perceives. Moving it into trucks and FOB objects makes
logistics a battle objective that a spectator can follow. It also gives the commander a real culmination brake: build a
forward depot before pushing past a distance threshold, rather than applying a hidden timer. The director should be
L4D's crude four-state pacing loop, fed by the single war ledger, with set-piece events outside the cycle. Units far
from any player should run as tokens on a coarse zone graph and be promoted to full entities beyond sight lines. That
is A-Life's level of detail and the Budget mechanism's natural job. Forts gain the most from the merged-mesh wall
option. One entity per wall line, with per-convex ACF damage, matches Foxhole's shared-health segments and reads as one
object. Tiers (sandbags, timber, concrete) give a visible upgrade path, and walls sited in layers with overlapping fire
follow defence-in-depth doctrine.

The art and feel work is cheap by comparison and follows TF2's order. Write one faction material sheet (palette, light
colour, shape rules) read by every spawner and HUD element. Build an art-zoo map with every unit, vehicle, fort and wreck
under one light. Run the silhouette test at combat distance. Make every ACF event truthful and layered, within the
Budget. The one-button start should open with a low-intensity skirmish near the owner, not a full-map war, because
players under stress do not learn. Release should follow Valve's gate: silent first-time sessions, repeated until
watching them is no longer painful.

## Conclusion

The research changes the framing of the problem. Total Warfare's gap to a "finished" feel is not mainly missing features
or missing polish. The simulation already makes interesting decisions, but makes most of them several times over and
shows almost none of them. Condensation and legibility are therefore the same project. Every duplicate judge, planner or
learner removed is one fewer place where the war's truth can diverge. Every answer that stays then needs a visible trace
(a convoy, a wreck, a bark, a news line, a wall that changes tier), or by Sylvester's test it does not exist for the
player.

The most novel opportunity is the learner. Commercial games offered no sourced example of AI factions that learn, but
wartime operational research offers a ready method. Scoring sorties instead of deaths, correcting for survivorship as Wald
did, and pricing recoverable losses as Kursk-era armies experienced them would make Total Warfare's armies adapt for
reasons a watcher can see: a design that keeps losing tanks off the field, a gun that keeps failing to kill. The main
open risks are evidential, not conceptual. Suppression, obstacle and breaching numbers, repair-time distributions and
cost-per-kill tables were not verified against primary manuals or archives. They should be sourced before they become
constants, and until then they are tunable data, not doctrine.
