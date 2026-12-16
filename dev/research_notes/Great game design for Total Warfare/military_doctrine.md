# Military doctrine and operational research to model in an AI war simulation

Research limits: ~20 tool calls. The Gemini search tool dropped 3 of 5 queries and returned redirect-only sources, so its content is NOT cited below except where flagged "unverified". Most primary documents (FMs, 2 ORS reports, Wald memo) were found as titles/links only, not read.

## 1. WW2 armoured vehicle recovery and repair

### Takeaway
No single WWII-wide "percent of knocked-out tanks returned to service" was found. Unit-level data show that a large share (roughly 45-85%) of damaged tanks were repairable, and that "knocked out" is not "lost": repair capacity, not just combat, determined real loss accounting. Counting methods differ by army and make cross-national comparison unreliable.

### Cited Findings
- Kursk, Totenkopf SS Div, 4-18 Jul 1943: 165 tanks nominal; 18 destroyed, 119 damaged, 68 returned to duty; write-off share about 13% of (destroyed+damaged); repair share about 57% of damaged. Returns were bursty: 21 on one day (11 Jul), 17 on another (16 Jul). The 57% may understate (repairs continuing after 18 Jul) — [Dupuy Institute](https://dupuyinstitute.org/2018/07/30/the-tank-repair-and-replacement-efforts-of-ii-guards-tank-corps-compared-to-totenkopf-ss-division/)
- Kursk, Soviet II Guards Tank Corps, 5-18 Jul 1943: 82 destroyed, 141 damaged; raw returns 63-67 (about 45% of damaged) but adjusted estimate about 35 returns (about 25%) because about 19 "returns" on 7 Jul were reserve tanks, not repairs; write-off share about 37%. Most Soviet repaired tanks arrived on days 15-16 (a lag of about 8-10 days). Adjusted figures are the author's estimates — [Dupuy Institute](https://dupuyinstitute.org/2018/07/30/the-tank-repair-and-replacement-efforts-of-ii-guards-tank-corps-compared-to-totenkopf-ss-division/)
- Same source: many tanks recorded as "destroyed" were later repaired, so unit loss counts overstate permanent losses; the author calls the German-vs-Soviet pattern "pretty typical" at Kursk but gives no data for other units — [Dupuy Institute](https://dupuyinstitute.org/2018/07/30/the-tank-repair-and-replacement-efforts-of-ii-guards-tank-corps-compared-to-totenkopf-ss-division/)
- Soviet 10th Army, 22 Feb-14 Mar 1943 (archive CAMD RF 38-11355-1466): repaired at repair base / major repair / irreparable: KV 83.6% / 4.2% / 12.2% (n=98); T-34 68.9 / 10.8 / 20.3 (n=148); Matilda 56.3 / 28.2 / 15.5 (n=39); Valentine 62.5 / 18.2 / 19.3 (n=83); M3 Stuart 43.7 / 16.6 / 39.7 (n=48); T-60 about 60 / 12 / 28 (n=208, source percentages appear swapped). Losses are counted Soviet-style, so one tank may be counted more than once. 12-41% of losses were on the march (technical), not in battle — [Tank Archives](https://www.tankarchives.com/2014/11/reliability-and-repairs.html)
- Same dataset: heavier and better-built types were more repairable; light tanks were the most often written off — [Tank Archives](https://www.tankarchives.com/2014/11/reliability-and-repairs.html)
- US 1st Army, Jun 1944-May 1945, sample of 797 medium and 101 light tanks: about 40% of tanks burned; average crew casualties per tank loss about 1 (1.28 if burned, 0.78 if not); infantry anti-tank rockets (Panzerfaust etc.) caused 13% of tank losses and 21% of crew losses. Source is Dupuy, "Attrition" (1990) pp. 80-81 — [Dupuy Institute](https://dupuyinstitute.org/2016/08/26/u-s-tank-losses-and-crew-casualties-in-world-war-ii/)
- Bergepanther was developed because many repairable German tanks were lost in withdrawals for lack of a heavy towing vehicle; 2-4 were assigned to the workshop and recovery company of each tank detachment (battalion). Production figures conflict between sources (347 by Demag/MNH 1943-44 in one; 61 Seibert conversions plus about 113 in another) — [HistoryofWar](https://www.historyofwar.org/articles/weapons_bergepanther.html); [Wikipedia](https://en.wikipedia.org/wiki/Bergepanther)
- US Sherman article credits large investment in recovery and repair units with fast return of disabled tanks; gives no percentage — [Wikipedia M4 Sherman](https://wikipedia.com/wiki/M4A3E2)
- Weak source (personal site, no citation): about 40% of US tanks knocked out by AT fire recovered, about 80% of mine losses repaired. Treat as unverified — [oocities armor page](https://www.oocities.org/capitolhill/congress/1418/armor4.htm)
- Forum-level remark: US/British loss figures often included later-repaired tanks, German unit figures rarely did, so cross-army comparison is unreliable (unverified, forum) — [Axis History Forum](https://forum.axishistory.com/viewtopic.php?p=2381801)

### Inferences
- Model three states, not one: destroyed (burned/ammo cook-off, unrecoverable), disabled-but-recoverable (track, engine, crew bailed), and repaired. Burn-outs (about 40% of US tank losses) are the ones that cannot return; immobilised, unburnt hulls are the recovery pool.
- A reasonable first-cut rule: roughly 55-70% of non-burnt disabled medium/heavy tanks recoverable if a recovery vehicle reaches them and the side holds the ground; light vehicles get a lower rate (Stuart 44% vs KV 84% in one dataset). The repairable share depends on holding the battlefield: a retreating side loses its disabled tanks (the Bergepanther rationale).
- Repair is queue-limited with lag of days, and returns arrive in batches (Totenkopf 21 and 17 in a day); model workshop capacity as a throughput limit with a delay, plus a spare-vehicle pool that gives instant replacement (the Soviet reserve of 20 T-34 and 10 T-70).
- Reported "losses" should be tracked separately from permanent losses; a faction learner reading its own loss log must know which it is looking at.

### Gaps
- No verified repair-time distribution by damage type (track/suspension vs engine vs turret/gun). Not found in sources reached. Unverified general knowledge: track repair hours, engine swap about a day or more in the field; not citable here.
- No US Ordnance total recovery percentage (Zaloga "Armored Thunderbolt"/"Armored Attack 1944" were not accessed). ORO-T-117 "Survey of Allied Tank Casualties in WWII" exists (WorldCat) but was not read.
- No German workshop-company (Werkstatt-Kompanie) repair-rate statistics or Jentz numbers found.
- Soviet figures beyond Kursk and one 1943 dataset not found.

## 2. Operational research and survivorship bias

### Takeaway
Wald estimated vulnerability of the aircraft that did NOT return by modelling damage on survivors as a biased sample; the lesson for a learner is that returning vehicles show non-lethal hits, so lethal-hit locations must be inferred from absence plus a model. British 2 ORS analysed Allied tank casualties in Normandy and its findings fed gun, tactics and warning outputs. Few specific tank-hit numbers could be verified.

### Cited Findings
- Wald worked in the Statistical Research Group (SRG) at Columbia on the distribution of damage on returning aircraft, to advise on minimising bomber losses; he derived a means to estimate the damage distribution for all aircraft that flew from data on those that returned, accounting for survivorship bias — [Wikipedia Abraham Wald](https://en.wikipedia.org/wiki/Abraham_Wald); [Wikipedia Survivorship bias](https://en.wikipedia.org/wiki/Survivorship_bias)
- Core logic: damage on returning planes shows where a plane can be hit and still return; planes hit elsewhere presumably do not survive and are missing from the sample. (The widely repeated figure of damaged areas is hypothetical) — [Wikipedia Survivorship bias](https://en.wikipedia.org/wiki/Survivorship_bias)
- Primary sources: Wald (1943; reprinted CNA 1980, Research Contribution 432), "A Method of Estimating Plane Vulnerability Based on Damage of Survivors"; also Mangel and Samaniego (1984), JASA; Wallis (1980) on SRG. The memo was part of eight SRG memoranda — [CNA](https://www.cna.org/analyses/1980/a-method-of-estimating-plane-vulnerability); [DTIC ADA091073](https://apps.dtic.mil/sti/pdfs/ADA091073.pdf)
- British 2 Operational Research Section (21 Army Group) final account contains a chapter "Tank Casualties"; a secondary source reports that only 38% of hits from Sherman 75 mm or 6-pounder guns penetrated German armour, that Panther/Tiger often survived 1-2 penetrations, and that operational researchers warned the Sherman 75 was unlikely to destroy German tanks, a forecast suppressed — [DTIC AD0779850](https://apps.dtic.mil/sti/trecms/pdf/AD0779850.pdf); [Canadian Military History](https://scholars.wlu.ca/cmh/vol7/iss1/8) (the 38% is attributed secondarily; I did not read the originals)
- 2 ORS "Report No. 12", analysis of 75 mm Sherman casualties 6 Jun-10 Jul 1944: forum reproduction says 45 casualties, 37 "brewed up", 65 AP hits of which 62 penetrated. Unofficial; verify before use — [WW2Forums](https://www.ww2f.com/posts/804638)
- US Army: gunfire the leading cause of tank loss; Panzerfaust-type weapons 13% of tank losses and 21% of crew losses — [Dupuy Institute](https://dupuyinstitute.org/2016/08/26/u-s-tank-losses-and-crew-casualties-in-world-war-ii/)

### Inferences
- Learner design: for each vehicle type keep (a) hits taken per zone on vehicles that survived/returned and (b) fate of all vehicles that were engaged, including destroyed ones whose wrecks are recorded. Estimate P(kill | hit zone) as destroyed hits / all hits, not from survivors alone. If wrecks cannot be observed, treat zones with few hits on survivors as suspicious (candidate lethal zones), as Wald did, rather than as safe.
- The sim should track cause-of-loss (gun, AT rocket, mine, ammo fire) so the learner can see that infantry AT weapons and mines are a distinct kill share.
- Recording "knocked out" vs "returned" separately lets recovery-aware analysis avoid mistaking repaired vehicles for kills (cf. Kursk repair data).

### Gaps
- Specific Wald numbers (e.g. damage rates per section, the proposal to armour engines/cockpit) not obtained; his actual memo was not read. The famous "engine had the fewest hits" account is from secondary articles; not cited here.
- Hit location distributions for tanks (frontal vs side vs turret) from 2 ORS or ORO-T-117 not found.
- No source found tracing OR directly to specific tank design changes (e.g. Firefly adoption) — claim not made.

## 3. Cost analysis, Lanchester, force ratios

### Takeaway
Lanchester square law (aimed fire) says combat power scales with the square of numbers times firepower; linear law applies to one-on-one or area fire. Both are crude: they ignore deployment, terrain and suppression. The 3:1 rule is disputed: Dupuy's data show attackers often win at lower ratios; ratio must be defined in combat power, not headcount.

### Cited Findings
- Lanchester square law: dA/dt = -βB, dB/dt = -αA; with unequal numbers and firepower, victory requires firepower advantage equal to the square of the numerical inferiority (N-fold numerical deficit needs N-squared quality). Linear law: one-on-one combat or unaimed area fire; survivors equal the difference in numbers. Developed independently by Osipov (1915) and Lanchester (1916). Limitations: not valid when troops are not all engaged, for area weapons, etc.; some use an exponent of about 1.5 as a mix — [Wikipedia Lanchester's laws](https://en.wikipedia.org/wiki/Lanchester%27s_laws)
- Fitted to Kursk and the Ardennes in later studies (per the same article); no quality assessment of those fits was available — [Wikipedia Lanchester's laws](https://en.wikipedia.org/wiki/Lanchester%27s_laws)
- Dupuy HERO database 1600-1973: attackers with 3:1 or greater manpower advantage succeeded 74% of the time; attackers won 58-63% when attacking from 1.5:1 disadvantage to just under 3:1 advantage; attackers had 3:1 in only 106 of 598 cases (17.7%); average modern battle attacker about 2:1; surprise multiplies attacker effective strength about 1.5-2.5; a defender could expect success if inferiority no worse than 1:2. Dupuy called the rule ambiguous (men? weapons? firepower?) and useless for analysis — [Dupuy Institute](https://dupuyinstitute.org/2016/07/11/trevor-dupuy-and-the-3-1-rule/)
- 1988-89 International Security debate: Mearsheimer defends 3:1 as reliable for breakthrough battles, adjusted to combat-power ratio; Epstein disputes using historical data; Dupuy says Mearsheimer is mostly wrong — [Mearsheimer, Int. Security 13(4)](https://muse.jhu.edu/journals/international_security/v013/13.4.mearsheimer.pdf); [Dupuy letter 14(1)](https://muse.jhu.edu/journals/international_security/v014/14.1.dupuy.pdf); [Dupuy Institute summary](https://dupuyinstitute.org/tag/3-1-rule/)
- RAND (Paul Davis): at theatre level in Lanchester-style models the break-even ratio is typically about 1.5:1 rather than 3:1 (secondary summary; not read) — [Dupuy Institute tag page](https://dupuyinstitute.org/tag/3-1-rule/)
- Dupuy's QJM concept in outline: combat power is multiplied by factors (terrain, weather, posture, surprise, quality) rather than raw counts. Details of the QJM were not retrieved.

### Inferences
- Use a hybrid exponent between 1 and 2 (around 1.5) for engagement outcomes; do not apply a pure square law across a whole map because only engaged units fight.
- Treat attacker-to-defender ratio as combat power: units times quality times posture modifier. A defender in prepared positions gets a multiplier; use about 2:1 attacker power as the typical needed ratio rather than a hard 3:1 gate, with surprise cutting the needed ratio (divide by about 1.5-2.5).
- AI faction cost accounting: score engagements by (value destroyed minus value lost) including unrecoverable vs recoverable losses, so a tank that is recovered counts as a fraction of its cost (repair cost plus lost time).

### Gaps
- No sourced cost-exchange ratio tables (cost-per-kill by weapon) retrieved. Unverified general knowledge: Sherman ~$40-50k vs Panther much higher; not cited.
- No evidence collected on how militaries formally weigh weapon cost vs effect (cost-effectiveness analysis, ORO studies) beyond the above; attrition-vs-manoeuvre literature (e.g. Boyd, Leonhard) not fetched.
- The original Mearsheimer/Epstein article text was not read.

## 4. Small-unit tactics, suppression, mission command, OODA

### Takeaway
Official US doctrine frames small-unit action as fire and manoeuvre with suppression as the main temporary effect of fire; command should be decentralised by intent (mission command). The exact doctrine text was not retrieved; items below from the Gemini summary are unverified.

### Cited Findings
- Mission command descends from Prussian/German Auftragstaktik (from about 1807; Moltke: "A favourable situation will never be exploited if commanders wait for orders"); ADP 6-0 lists seven principles: cohesive teams through mutual trust, shared understanding, clear commander's intent, disciplined initiative, mission orders, competence, risk acceptance — [Wikipedia Mission command](https://en.wikipedia.org/wiki/Mission_command)
- OODA loop: Boyd, early 1970s (observe, orient, decide, act); the side that cycles faster gets inside the opponent's decision cycle. Criticised as vague by historian Michael Hankins — [Wikipedia OODA loop](https://en.wikipedia.org/wiki/OODA_loop)
- Unverified (Gemini summary without grounding; definitions match standard US doctrine but not checked against ATP 3-21.8 text): suppression is a temporary degradation of a force's performance below what is needed to accomplish its mission, lasting only while fire continues; react-to-contact drill: return fire and take cover, locate enemy, gain fire superiority, assess (attack or break contact); break contact: base of fire, smoke, bound rearward alternately; bounding overwatch with successive vs alternate bounds — [Gemini search summary, not citable]
- Dupuy Institute: surprise multiplies effective force strength 1.5-2.5 (see section 3).

### Inferences
- Suppression should be modelled as a timed accuracy/mobility penalty on the target while volume of fire is applied, not as a kill; suppressing fire is what lets a manoeuvre element move. An AI squad with one element firing and one moving covers drills (react to contact, break contact, assault).
- Mission command maps to: each squad AI gets an intent (objective, area, constraints) from the commander and chooses its own method; orders are objective-based, not step-based.
- OODA maps to the AI decision tick: tempo advantage = shorter cycle (faster re-plan after contact), not just faster units.

### Gaps
- Primary doctrine (ATP 3-21.8, FM 3-21.8) text not retrieved; no numbers on suppression effect size (e.g. rounds per second or miss distance thresholds). Nothing verified on infantry-tank cooperation drills.
- Boyd's source facts (F-86/MiG-15 kill ratio) not confirmed (the Wikipedia page did not mention it).

## 5. Engineers and fortification

### Takeaway
Defence in depth uses layered, mutually supporting positions to trade space for time and break attacker momentum; obstacles only work when covered by fire (doctrine claim, unverified here). SOSRA is the breaching drill. Primary FMs were not read.

### Cited Findings
- Defence in depth (elastic defence): delay rather than prevent advance; layered positions at and behind the front so a breakthrough still meets resistance and risks flanking; yielding space strains attacker supply and spreads force; poorly trained troops can hold static front lines while better troops form a mobile reserve; counter-attack once attacker loses momentum; requires mobility and morale recovery; unacceptable where vital resources lie near the front — [Wikipedia Defence in depth](https://en.wikipedia.org/wiki/Defence_in_depth)
- Unverified (Gemini ungrounded): SOSRA = Suppress, Obscure, Secure, Reduce, Assault; support force suppresses and obscures, breach force reduces, assault force assaults; the framework is in ATP 3-90.4 (formerly FM 3-34.2). Obstacle effects: disrupt, fix, turn, block; obstacles must be sited in engagement areas and covered by fire; reverse slope defence masks from direct fire and observation, with observation posts on the forward slope and fire placed on the crest — [Gemini summary, not citable]

### Inferences
- Engineer AI tasks: build fighting positions and obstacle belts only in zones covered by an overwatching weapon; defence sited with 2-3 layers and mutually supporting fields of fire; reverse-slope sites keep tanks out of the enemy's long-range direct fire until the crest is crossed.
- Attacker AI: before assaulting an obstacle belt, assign roles support (suppress and smoke), breach (clear lane), assault; abort if overwatching fire is not suppressed.

### Gaps
- No Kursk-style depth numbers (kilometres per belt, mines per kilometre) found. No numbers on digging time per fighting position, trench length per squad, or cover protection values (FM 5-103 not retrieved).
- ATP 3-90.4, FM 5-103, FM 3-34 not read; all SOSRA/obstacle statements are unverified.

## 6. Logistics and culmination

### Takeaway
Culmination happens when supply, losses and fatigue erode an attacker's power below the level needed to advance; the 1944 Red Ball Express shows mechanised pursuit outrunning a truck-based supply line.

### Cited Findings
- Clausewitz formulated the culminating point in On War (Book VII, Ch. 5); causes of stall: supply shortfalls, the opposing force, and need for rest; the defender's task is to force culmination first — [Wikipedia Culminating point](https://en.wikipedia.org/wiki/Culminating_point)
- Red Ball Express: began 25 Aug 1944, ran 83 days to 16 Nov 1944; peak fleet 5,958 trucks; about 12,500 tons per day at peak; about 750 tons/day per division during offensives (about 21,000 tons for divisions needing resupply); two one-way routes Cherbourg to Chartres; trucks required 35 mph average; trucks that could not be repaired in about 15 minutes were often discarded; ended when Antwerp opened and rail was repaired; main problems were maintenance, driver supply and fatigue — [Wikipedia Red Ball Express](https://en.wikipedia.org/wiki/Red_Ball_Express)
- Unverified (Gemini, FM 101-10 and wartime records cited without links): armoured division needs about 73,000 gal gasoline per 100 road miles, about 2.5x in combat/cross-country; ammunition about 100 tons/day in pursuit vs 430-950+ tons/day in sustained fight; Third Army ran out of fuel around 31 Aug 1944 and halted about five days; the Red Ball fleet burned about 300,000 gal/day — [Gemini summary, not citable]

### Inferences
- Model supply as a flow limited by distance: delivered tonnage falls as depth from the base grows (truck round trips burn fuel carrying fuel). An attacking faction's effective advance rate should decrease with distance from its depot or forward base until fuel/ammo stock hits zero (culmination).
- Ammunition draw should scale with intensity (pursuit vs set-piece) by roughly a factor 4-9 per the unverified FM figures; fuel draw by about 2.5x off-road.
- Forward operating bases reset the distance clock; a faction AI should pause and build a forward depot before pushing past a distance threshold.

### Gaps
- Verified FM 101-10 consumption tables not retrieved; German and Soviet logistics numbers not found; no data on horse/rail share.
- Verified Patton fuel numbers not retrieved (the Red Ball page does not mention them).
