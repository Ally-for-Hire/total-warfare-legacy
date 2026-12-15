# Intuitive design, onboarding and game feel in the best games (for Total Warfare)

Scope: principles for making a game understandable without instructions and satisfying moment to moment, applied to a
GMod war sandbox where an owner presses one button, AI factions fight, and players watch and join in. Researched
2026-12-03. Primary sources are marked [primary]. Where a link could not be confirmed (a search tool returned only redirect
links), the citation says "URL unverified".

## 1. Teaching without tutorials (Mario 1-1, Half-Life 2, Portal, Breath of the Wild)

### Takeaway
The best games teach with a safe, isolated first encounter that the player cannot avoid, then let them repeat it and
build on it under rising pressure. Text is the last resort. Valve's commentary adds a second rule: "the game is always
teaching", so feedback that misleads (a flinch that suggests damage) must be removed.

### Cited Findings
**Super Mario Bros. World 1-1 (Miyamoto and Tezuka, Eurogamer video interview, Sept 2015) [primary]**
- The team kept simulating what a brand-new player would do, so the player would "gradually and naturally understand
  what they're doing" and then play freely. — [Eurogamer, "Miyamoto on World 1-1"](https://www.eurogamer.net/miyamoto-on-world-1-1-how-nintendo-made-marios-most-iconic-level) (URL unverified; content via search summary)
- The first enemy was originally a Koopa. It was judged too complex (stomp, then kick the shell), so the Goomba was invented
  late as a simple one-stomp first enemy. — same source
- Mario starts at the left facing open space, so the player runs right. The first Goomba kills on contact, a lesson learned
  once. — same source
- `?` blocks sit above the first Goomba, so jumping to avoid it or curiosity leads to a coin: "If they see a coin, it will
  make them happy". — same source
- The mushroom slides right, bounces off a pipe and returns under a low brick ceiling, so trying to jump over it usually
  lands Mario on it. A forced, safe first touch teaches that the mushroom is good. — same source

**Half-Life 2 (Valve developer commentary, in-game, 2006) [primary]**
- "The game is always teaching, even when it's not by design." Teaching players to stack objects to escape caused
  problems later (Eric Smith). — [HL2 developer commentary transcript, Combine OverWiki](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- Misteaching fix: a zap made zombies flinch, so a tester believed the gravity gun's punt was an effective weapon. They
  "removed that flinch animation" (Kerry Davis). — same source
- Gates: designers sometimes trap players behind a gate until they show they learned a skill, and try to disguise the
  gate as natural (Adrian Finol). — same source
- Training setups were scripted to work "for all players", not only those who made the right move (Kerry Davis). — same source
- Ravenholm teaches the gravity gun as a weapon by removing alternatives: levels were stripped of ammo so players had to
  rely on physics objects (Steve Bond). Saw blades showed the team the chapter was about "bring physics to the zombies"
  (Tom Leonard). — same source
- Reinforce expectations with feedback: thrown paint cans splatter zombies, confirming thrown objects have an effect
  (Steve Bond). — same source
- Hopper mines: a metal panel over a hole pushes players to switch to the gravity gun, and several mines give repeated
  practice (Dario Casali). — same source
- Simple-then-hard: the teeter-totter puzzle is a simpler version of the later washing-machine puzzle (Eric Smith). — same source
- The gravity gun was moved earlier in the game after playtests showed its strength (Ted Backman). — same source
- Stress blocks learning: players missed the Combine-wall dissolve effect in combat, because "people have a very limited
  ability to learn new things when under stress" (Ido Magal). — same source
- A lever that testers flipped without knowing what it did was changed to break off (Dario Casali). — same source
- Players kept shooting rather than using bugbait, because Half-Life encourages "shoot first, ask questions later", so
  dedicated training was needed (David Sawyer). — same source
- Discovery through cues works when the cues are strong: most testers found the Thumpers' effect on their own, since
  "There are plenty of visual and audio cues" (Adrian Finol). — same source

**Portal (Valve, GDC 2008 postmortem and later talks) [primary/secondary]**
- New concepts should be taught by themselves with few distractions, then reinforced and made a bit harder each time
  (Kim Swift, later GDC talk, via coverage). — [Game Developer, "10 years of design lessons from Portal's Kim Swift"](https://gamedeveloper.com/design/10-years-of-design-lessons-from-em-portal-em-s-kim-swift)
- Clutter distracted players, so the art was simplified to clean, focused chambers; when one concept came too fast they
  inserted two extra chambers to make energy-ball training gradual; playtested about weekly. — [Game Developer, "Best of GDC: The Secrets of Portal's Huge Success"](https://www.gamedeveloper.com/pc/best-of-gdc-the-secrets-of-i-portal-i-s-huge-success); slides: [GDC2008 Portal postmortem (Valve PDF)](https://cdn.fastly.steamstatic.com/apps/valve/2008/GDC2008_PortalPostMortem.pdf) (slides not read in full)

**Breath of the Wild (Fujibayashi, Dohta, Takizawa, GDC 2017 "Change and Constant") [primary, via summary]**
- The Great Plateau was the first 3D area built and a testbed for everything the game wanted to include. Cliffs contain the
  player without invisible walls until they earn the paraglider. — [GDC Vault, "Breaking Conventions with The Legend of Zelda: Breath of the Wild"](https://www.gdcvault.com/) (exact talk URL unverified; content via search summary)
- The "chemistry engine" (fire, wind, water, electricity, temperature) uses consistent, real-world-intuitive rules, so
  players need no text to predict outcomes ("multiplicative gameplay"). — same source
- The four Plateau shrines are focused, any-order mini-tutorials for the core runes. The tower teaches the
  climb-survey-mark-go loop. — same source (secondary analysis)

### Inferences
- Named principles across these: **safe first encounter** (Goomba, mushroom); **isolate one concept, then reinforce and
  escalate** (Portal; HL2 teeter-totter to washing machine); **remove alternatives so the intended verb is the obvious one**
  (Ravenholm ammo strip, hopper-mine panel); **gates disguised as world** (HL2 gates, BotW cliffs); **the game is always
  teaching, so audit misleading feedback** (HL2 flinch); **do not teach under stress**; **consistent systemic rules
  instead of scripted special cases** (BotW chemistry).
- For Total Warfare, an owner's "first encounter" is the one button. It should produce a readable first skirmish near the
  player at low intensity, not a full-map war. Players who join should meet one threat type at a time before
  combined arms. Any effect that suggests damage (flinch, sparks, smoke) where none was dealt misteaches. Keep the first
  minutes out of heavy combat, since stressed players don't learn.

### Gaps
- I did not find the commentary node for Dog's game of catch (the gravity-gun introduction in Black Mesa East). The
  transcript page was read only to about 200k of 250k characters.
- I did not read the BotW GDC talk directly. The Great Plateau details are from a search summary.
- Swift's exact quote and the Portal postmortem slides were not read in full.

## 2. Valve's playtesting process and the Cabal

### Takeaway
Valve treats designs as hypotheses and playtests as experiments: silent observers, no hints, outside testers, short
1-2 week loops, and playtest results setting next week's priorities. They "felt done as soon as playtesting was no longer
painful to watch."

### Cited Findings
**The Cabal, Half-Life (Ken Birdwell, Gamasutra 1999) [primary]**
- The Cabal was a mixed group (engineers, a level designer, a writer, an animator), all of whom shipped parts of the game.
  It met four days a week, six hours a day. One person wrote the design down and another sketched. Membership rotated about
  monthly. — [Birdwell, "The Cabal: Valve's Design Process for Creating Half-Life", Game Developer](https://www.gamedeveloper.com/design/the-cabal-valve-s-design-process-for-creating-i-half-life-i-)
- Playtests began in the third month. Each session had one outside volunteer (drawn from registration cards) for two
  hours. Observers were the responsible Cabal member and level designer. They could only start the game and reset after a
  crash, took notes silently, and gave no hints. — same source
- The first 20-30 sessions were critical. There were 200+ sessions, about half with repeat players. Each session produced
  about 100 action items. Players often got stuck on puzzles designers thought obvious. — same source
- Later they logged position, health, weapons, time and key events, and graphed them across sessions to find boring,
  too-easy or too-hard spots. — same source

**Half-Life 2 design process (Speyrer and Jacobson, GDC 2006 slides) [primary]**
- Engineering loop: define goals, have an idea, test it, then evaluate the experiment, the idea and the goals. Repeat. "Playtests are
  your experiments". — [Valve, "Valve's Design Process for Creating Half-Life 2" (PDF)](https://cdn.fastly.steamstatic.com/apps/valve/2006/GDC2006_HL2DesignProcess.pdf)
- Simulate the player "in their living room": don't give hints, don't answer questions, don't give extrinsic rewards, use
  external testers, and have the people responsible for the design in the room. — same source
- "Often you learn more from what playtesters don't experience". Ask non-leading questions. Don't rely much on questions. — same source
- Playtesting as production: build 15 minutes of rough gameplay, playtest, use it to prioritise next week's work, repeat.
  "We felt done as soon as playtesting was no longer painful to watch." Use 1-2 week increments. — same source
- "Don't let theoretical problems prevent playtesting", and "Don't worry about how it looks" (art is less risky than
  gameplay). — same source
- Look for trends. Don't overcorrect or oscillate. Finish successful elements before moving on. Promote design economy by
  reusing existing elements in new ways. — same source
- At Alpha: no major new elements, "Be ruthless and cut your worst problems", and add density with existing elements.
  Pacing, difficulty curve and variety can only be measured once the whole game exists. — same source

**Valve's approach to playtesting (Mike Ambinder, GDC 2009 slides) [primary]**
- Playtesting goal is fun: "Not bug testing", "Not game balancing", "DEFINITELY not focus testing". Valve says "We don't know
  what's best (players do)"; "Get data early, get data often". Playtesting continues after ship (stats, forums). — [Ambinder, "Valve's Approach to Playtesting" (PDF)](https://cdn.fastly.steamstatic.com/apps/valve/2009/GDC2009_ValvesApproachToPlaytesting.pdf)
- Direct observation: what people do matters more than what they say. Observers bias results. "Nothing beats direct gameplay observation".
  — same source
- Methods and trade-offs: think-aloud, Q&A (people don't know why they do what they do), stat collection (e.g. TF2 Dustbowl
  death heatmap; averages hide extremes), design experiments (A/B), forced-choice surveys (L4D enemy-difficulty ratings),
  and physiology (heart rate, skin conductance, eye tracking). — same source; biofeedback follow-up: [Ambinder 2011 (PDF)](https://cdn.cloudflare.steamstatic.com/apps/valve/2011/ValveBiofeedback-Ambinder.pdf) (not read)

### Inferences
- For TW: run silent first-time sessions (owner who has never seen it presses the button; a joiner who has never seen it
  spawns in), note every hesitation, and fix the trends. Telemetry already exists in `dev/tools/runs/*` (swarm/analyze),
  so add "where did players die / wait / wander" heatmaps as the cheap version of Valve's stat graphs.
- "Done when playtesting is no longer painful to watch" is a usable release gate for the one-button flow.

### Gaps
- Birdwell's article was read through a summarising fetch, so the details are paraphrased and not checked line by line.

## 3. Affordances, signifiers, visual language and the first ten minutes

### Takeaway
Make what can be done visible through consistent, plausible cues (signifiers). Clarity and immersion trade against each
other, and developers settle that trade with playtest evidence. Guide attention with motion, light and sound. The first
~15 minutes decide whether people stay.

### Cited Findings
- An affordance defines possible actions; a signifier is the perceptual cue pointing to them. Yellow paint is a signifier
  by convention. — [Wikipedia, "Yellow paint debate"](https://en.wikipedia.org/wiki/Yellow_paint_debate) (secondary; Norman's terms)
- Uncharted designer: avoid strong non-climbable horizontal lines near the play space, since even minor horizontal rock
  lines near ledges confuse players. — quoted in [Aftermath, yellow paint](https://aftermath.site/yellow-paint-video-game-ledge-climbing/) (secondary report of developer quote)
- Remedy's Control Resonant director avoided heavy yellow paint so players "participate in the experience"; heavy
  signposting risks players feeling the game chose their path. — [Game Developer](https://www.gamedeveloper.com/design/control-resonant-director-lays-out-case-for-avoiding-excessive-yellow-paint-)
- Plausibility argument: red barrels read as dangerous because they exist in the real world, whereas painted ledges
  don't. — [GamesRadar](https://www.gamesradar.com/ignore-the-yellow-paint-detractors-visual-cues-are-great-for-games) (opinion)
- HL2 explosive barrels have a readable escalation: the second pistol shot sets the barrel on fire (delayed blast) and
  the third detonates it (Brian Jacobson). — [HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2) [primary]
- HL2 used motion to direct attention. Testers missed the Citadel, so birds flying toward it were added. Fast zombies leap
  past the moon "to draw the player's eye". Lighting, layout and a crate guide players forward in the Canals. Visible
  grenades through a window hint the solution. — same source [primary]
- HL2's no-HUD rooftop chase signalled damage with a red glow around the screen. — same source [primary]
- Factorio FFF #261: "the first 15 minutes" are critical, since a poor start may make players quit. Out-of-reach errors
  became brief flying text because console messages were missed. Placing inserters and miners highlights what they
  connect to. — [Factorio Friday Facts #261](https://factorio.com/blog/post/fff-261) [primary]

### Inferences
- TW needs one consistent faction visual language: team colour on every unit, vehicle and HUD marker, the same in the menu,
  the world and the killfeed. Danger should look dangerous (incoming artillery marker, burning wrecks), and nothing
  harmless should look harmful.
- Use motion and sound to point spectators at the action: tracer streams, smoke columns over the front and a distant
  boom before the camera arrives. This is the Citadel-birds trick applied to a battle.
- Error feedback should appear where the player is looking (Factorio's flying text), not in the console.

### Gaps
- I did not fetch Don Norman's *The Design of Everyday Things* or Schell's *The Art of Game Design* directly; the
  affordance/signifier definitions above are secondary.
- I found no primary quantitative "first ten minutes" retention study. Factorio's 15-minute claim is a developer statement.

## 4. Game feel and juice: making gunfire and destruction feel strong

### Takeaway
Game feel is "real-time control of virtual objects in a simulated space, with interactions emphasized by polish"
(Swink). Weight comes from many small layered responses to each event: flash, sound with bass, knockback, debris that
stays, screenshake scaled to the event, and brief hitstop. The rules don't change.

### Cited Findings
- Swink's definition, quoted above, from *Game Feel* (2008/2009; sources disagree on the year). — [Wikipedia, "Game feel"](https://en.wikipedia.org/wiki/Game_feel); [arXiv 2011.09201](https://arxiv.org/pdf/2011.09201); chapter 1 PDF: [GameFeel_Chap1](https://puccjogos.github.io/balanceamento-2017-1s/materiais/GameFeel_Chap1.pdf) (not read)
- Jan Willem Nijman, "The Art of Screenshake" (INDIGO 2013): about 30 layered tweaks to a flat shooter. They include animations and sounds
  for every action, lower enemy HP, more enemies, higher fire rate, bigger and faster bullets, spread, muzzle flash,
  impact effects, enemy hit flash, knockback, player recoil kickback, hitstop / sleep frames, bass-heavy sound, camera
  lerp and lookahead, camera kick, screenshake, shell casings, persistent corpses and debris, and explosion flash frames.
  — [YouTube, "Vlambeer - The Art of Screenshake"](https://www.youtube.com/watch?v=AJdEqssNZ-U) (URL from memory, unverified; list via search summary)
- Martin Jonasson & Petri Purho, "Juice it or lose it" (2012): juice is cascading action and response for minimal
  input. On a Breakout clone with no rule changes they add tweening/easing, squash-and-stretch, block bump/fall/spin/
  shatter, micro slow-mo, trails, collision particles, screenshake, sounds per bounce, music, and paddle eyes/mouth. — [YouTube, "Juice it or lose it"](https://www.youtube.com/watch?v=Fy0aCDmgnxg) (URL from memory, unverified; list via search summary)
- HL2 confirms feedback must be truthful. Paint-can splatter reinforced "thrown objects matter", while a misleading flinch
  was removed. — [HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2) [primary]

### Inferences
- Destruction and gunfire checklist for TW (ACF): muzzle flash and smoke, tracer, an impact effect sized by calibre,
  a penetration vs. ricochet effect and sound that differ (truthful feedback), a hull hit flash or shudder, a camera shake
  falling off with distance and scaling with energy, a big kill (ammo cook-off, turret toss), wrecks and scorch marks that
  persist for a while within a budget, distant artillery heard before it is seen, and bass on the big guns.
- A visual must never claim damage the simulation didn't deal. Ricochets must look and sound different from penetrations.
- Effects are a performance cost. Budget them with the existing Budget mechanism (cap per tick and by distance), so juice
  never drops server or client frames. Persistent debris needs a cap and a fade.

### Gaps
- I did not watch either talk directly; the technique lists come from a search summary consistent with widely circulated
  notes. Talk URLs are unverified.
- I found no primary developer source specifically on war-game destruction audio (for example DICE/Battlefield sound
  design). That remains a gap.

## 5. Defaults, settings and approachable sandboxes/tools

### Takeaway
Ship with sane defaults so the first run needs zero configuration. Let exploration teach, but make sure no one is stuck
for long on a basic concept (Factorio's trade-off). Sandboxes stay approachable by giving tools and not mandating goals,
while offering optional suggestions.

### Cited Findings
- Factorio FFF #241: the old tutorial constrained actions so tightly that players learned to solve the tutorial, not the
  concepts (an educator's critique). — [Factorio FFF #241](https://factorio.com/blog/post/fff-241) (via search snippet)
- FFF #261: the old tutorial showed about 22 pausing message dialogs before free play. A no-dialog, explore-first version
  had its own cost: "nothing is for free". Players who miss a basic concept get stuck for a long time. Some mechanics are
  better explained by a friend in 5 minutes than learned in 2 hours of trial and error. — [Factorio FFF #261](https://factorio.com/blog/post/fff-261) [primary]
- FFF #342: after building the new player experience, kovarex found it did not match his vision and returned to a
  revised "new old tutorial". — [Factorio FFF #342](https://direct.factorio.com/blog/post/fff-342) (via search snippet)
- Garry Newman (Kotaku, 2010): Garry's Mod began as "messing around" with Source features, not a planned sandbox. On
  Rust (PC Gamer, 2014): "We give them the tools, they make the world." — Kotaku 2010 / PC Gamer 2014 (URLs unverified;
  quotes via search summary, treat as unverified)
- Notch (Gamasutra, 2011) wanted achievements to be "things that you can try, rather than these are things you have to
  do". — Game Developer interview, Feb 2011 (URL unverified; via search summary)
- Blizzard (Rob Pardo, GDC 2010): "easy to learn, difficult to master", which Blizzard turns into "almost impossible to master". —
  [Game Developer, "GDC: Blizzard's Core Game Design Concepts"](https://www.gamedeveloper.com/game-platforms/gdc-blizzard-s-core-game-design-concepts); [GameSpot](https://gamespot.com/articles/blizzards-pardo-serves-up-game-design-secret-sauce/1100-6253464/)

### Inferences
- The TW owner menu should have one clear primary action (Start war) with defaults that produce a good war on any map
  without touching a setting. Advanced settings go behind a second level, and every setting shows its default and a
  plain-language effect. The defaults are the design. Most owners will never change them.
- Prefer exploration plus light, in-world hints (a short toast the first time a player joins, pointing to "press X to join
  a faction") over modal dialogs. Following Factorio, add a just-in-time hint only where silent testing shows people stuck.
- Offer optional "things you can try" (join a squad, call artillery, drive a tank), not mandatory steps, as with Minecraft.

### Gaps
- I found no primary source on Garry's Mod's own spawn-menu/toolgun UX decisions or Minecraft's options defaults; the
  Newman/Notch quotes are unverified.
- I did not research owner-facing admin UX (e.g., server-config tools) in specific products.

## 6. What "polish" concretely means

### Takeaway
Polish is a continuous practice, not a final phase (Blizzard). It is mostly cutting and fixing what playtests show to
be confusing, plus layering feedback. Valve's Alpha rule is to add nothing big, cut the worst problems, and add density
from existing elements.

### Cited Findings
- Blizzard approaches polish "from the very beginning", not when the game is basically done (Pardo, GDC 2010). — [Engadget, "Rob Pardo speaks about Blizzard game design"](https://www.engadget.com/2010-03-12-rob-pardo-speaks-about-blizzard-game-design.html); [Game Developer GDC 2010 coverage](https://www.gamedeveloper.com/game-platforms/gdc-blizzard-s-core-game-design-concepts)
- "Concentrated coolness" is a Blizzard mantra (Pardo, Austin Game Conference 2006, Raph Koster's notes), not from GDC. — [Raph Koster, "AGC: Rob Pardo's keynote"](https://www.raphkoster.com/?p=678)
- Valve Alpha: no major new elements, cut the worst problems ruthlessly, add density using existing elements, and
  measure pacing, difficulty curve and variety only once the whole game is playable. Allow a final iteration over the entire
  game. — [Valve HL2 design process (PDF)](https://cdn.fastly.steamstatic.com/apps/valve/2006/GDC2006_HL2DesignProcess.pdf) [primary]
- Examples of what HL2 polish passes fixed: misleading flinch removed, confusing lever made to break, birds added to show
  the Citadel, a grenade hint added, and the gravity gun moved earlier. — [HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2) [primary]
- Swink: game feel includes "interactions emphasized by polish". The juice talks show polish as layered feedback with no rule
  changes. — see section 4 sources

### Inferences
- For TW, a polish pass means taking a silent-playtest recording and fixing every moment of confusion, misleading
  feedback, dead time or "where is the fight?" first. Then add feedback layers within budget. Then cut features that
  testers never notice.

### Gaps
- I found no primary source for Miyamoto's "upending the tea table" (chabudai gaeshi) or for Naughty Dog's polish practice.
  Those searches failed or returned nothing usable, so these are not claimed here.
