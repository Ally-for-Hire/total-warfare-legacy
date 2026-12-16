# Art direction and visual style: Half-Life 2, Valve's methods, and what makes a style feel finished

Research notes, 2026-12-03. Scope: transferable principles for a Half-Life 2 styled AI war mod in Garry's Mod
(factions, soldiers, tanks, forts, wrecks). Primary sources first. Where a claim reached me only through a search
summary (not a page I read), it is marked *(via search summary)*.

## 1. How Valve art-directed Half-Life 2 (Antonov, City 17, Combine vs human world)

### Takeaway
HL2's look comes from one idea applied everywhere: a real, layered, decaying Eastern European city (warm, old, human)
with a cold, dark, oversized alien occupier grafted onto it. The contrast between the two material languages tells the
story, and Valve tuned light, landmarks and clutter so the art also steers and informs the player.

### Cited Findings
- Antonov pitched an Eastern European setting because, in his words, it was "a treasure of a world that nobody had explored"; Marc Laidlaw credited this with escaping the "wearisome influences of Star Wars and Blade Runner and Alien" — [Wikipedia: Viktor Antonov (artist)](https://en.wikipedia.org/wiki/Viktor_Antonov_(artist)) *(via search summary; secondary source quoting him)*
- City 17 is deliberately geographically ambiguous, carrying traces of real cities including Antonov's hometown, Sofia — [Wikipedia: Viktor Antonov (artist)](https://en.wikipedia.org/wiki/Viktor_Antonov_(artist)) *(via search summary)*
- Antonov (VICE/Waypoint, 2017): growing up in Sofia he explored roofs and abandoned sites, which gave him a fascination with "the infrastructure of the city, and also how things are constructed, what's inside" — [VICE/Waypoint: Here's why City 17 and Dunwall feel like real cities](https://waypoint.vice.com/en_us/article/heres-why-city-17-and-dunwall-feel-like-real-cities) *(via search summary; the page itself would not resolve when fetched)*
- Antonov (Reddit AMA, 2016): the Combine design "was inspired by brutalist, totalitarian architecture, such as the Nazi and the communist ones" — *(via search summary only; I could not retrieve the AMA thread URL, so treat as unverified wording)*
- Antonov wanted "to make that architecture do your storytelling"; the Citadel concept art is compared to a real monument in Sofia — [Combine OverWiki: Viktor Antonov](https://combineoverwiki.net/wiki/Viktor_Antonov) *(via search summary)*
- The Citadel is the one purely Combine structure; Combine settings recur with teal spotlights, yellow pipes, force fields, and a cold interior that contrasts with the orange sunset outside — [Valve Developer Wiki: Citadel](https://developer.valvesoftware.com/wiki/Citadel)
- HL2 commentary, Eric Kirchmer (cn_134): the Citadel was meant to dominate the first view of City 17 but playtesters missed it, so "we added birds flying towards the structure" to guide the eye — [Combine OverWiki: HL2 developer commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Mike Dussault (cn_172): simple Citadel geometry is sold by Combine metal material plus dramatic lighting; lightmap resolution was raised on key surfaces and cut on distant/shadowed ones — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Gary McTaggart (cn_137): HL2 replaced plain textures with materials and shaders so artists controlled how surfaces look and behave — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Chris Green / Randy Lundeen (cn_032, cn_061): the drained coast, exposed seabed and rusted ships show the Combine extracting Earth's resources; this was some of the earliest art direction on the Coast — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Kerry Davis (cn_078): scanners exist to reinforce "an oppressive surveillance state" — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Eric Kirchmer (cn_239): a sprawling city was suggested within performance limits by tight tenements, garages, subways and culverts, plus vista spots that spend the whole budget on one view — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Danika Rogers (cn_243): looktargets, tracer makers and audio create a city at war through glimpses of distant skirmishes — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Dave Riller (cn_110): the final helicopter arena had to be "striking but not overly noisy" — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Eric Smith / Kirchmer (cn_209, cn_210): Nova Prospekt got an early "art zoo" map to lock its look; that polished, reusable geometry was then repurposed for gameplay — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Bill Van Buren (cn_150): citizens were varied in race, age and gender so players could see themselves in the Resistance — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 commentary, Mike Dussault (cn_023): Metrocops are still human, so the team made retaliation read as justice, not rage — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- Half-Life: Alyx commentary, Tristan Reidford (Citadel Vista): "Combine architecture tends to be abstract in scale and form", so familiar human cues (scaffolds, floor divisions, rows of small lights) were added to make its size readable, plus scale references between viewer and structure — [Combine OverWiki: Alyx developer commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)
- Alyx commentary, Dario Casali (Pacing 3): a mural with a Combine cable run straight through it is "a nostalgic nod to Half-Life 2" and shows Combine indifference to local history — [same](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)

### Inferences
- The faction contrast is a *material* contrast, not just a colour swap: human side = warm, old, patched, organic wear (brick, plaster, rust, wood); Combine = cold, dark, monolithic, clean-edged metal with teal/white light. For Total Warfare, each faction should have a written material language (base colours, materials, shape rules, light colour) that every unit, fort and wreck follows.
- Occupier tech "grafted onto" the older world (cables through murals, walls crushing buildings) is the cheapest powerful storytelling device: placing one faction's props on another's structures says "who owns this now".
- Valve used art to steer: a landmark (Citadel) visible from everywhere, motion (birds) to point at it, lighting and a single crate to pick a route. A war mod's front lines, objectives and forts can be read the same way.
- Budget detail where the eye goes (key surfaces, vistas) and cut it elsewhere; "striking but not noisy" is the bar for combat spaces.

### Gaps
- I could not retrieve exact quotes from *Raising the Bar* (2004); no online text of it was found. Claims attributed to it elsewhere are not used here.
- Antonov's GDC Lyon 2007 / GDC Europe 2009 talks ("Meaningful Visual Design", "Creating Visual Identity") were mentioned by a search summary but I found no transcript.
- The HL2 commentary transcript's last ~50k characters (late game, Strider/Citadel interior) were not read.

## 2. Valve's readability methods (TF2 paper, L4D, CS)

### Takeaway
Valve treats art as a gameplay tool with an explicit read order: team first, then class/type, then weapon. Each is
assigned a visual channel (colour, silhouette, value contrast at chest height), validated in pure silhouette, and the
world is kept low-noise so units pop against it.

### Cited Findings
- TF2 GDC 2008 deck, "Why the unique visual style?": Gameplay, Readability, Branding. Read hierarchy: "Team – Friend or Foe?" via colour; "Class – Run or Attack?" via distinctive silhouettes, body proportions, weapons, shoes, hats and clothing folds; "Selected weapon" via "Highest contrast at chest level, where weapon is held" and a "Gradient from dark feet to light chest" — [Mitchell, Stylization with a Purpose, GDC 2008](https://cdn.fastly.steamstatic.com/apps/valve/2008/GDC2008_StylizationWithAPurpose_TF2.pdf)
- TF2 paper: players "must be able to visually identify other players very quickly at a variety of distances and viewpoints"; the nine classes are identifiable "only in silhouette with no internal shading", and this silhouette test validated designs during concept — [Mitchell, Francke, Eng, Illustrative Rendering in TF2, NPAR 2007](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)
- TF2 paper, adopted illustrator conventions (Leyendecker, Cornwell, Rockwell): shadows go cool, not black; saturation increases at the terminator; "High frequency detail is omitted where possible"; clothing folds echo silhouette shapes; silhouettes are emphasized with rim highlights rather than dark outlines — [same](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)
- TF2 character pipeline: silhouette first, then interior shapes (solved with shadow shapes, "Keep it iconic", worked out in three-quarter pose), model sheet, 3D model matched to silhouette — [GDC 2008 deck](https://cdn.fastly.steamstatic.com/apps/valve/2008/GDC2008_StylizationWithAPurpose_TF2.pdf)
- TF2 paper, world: red base = warm colours, natural materials, angular geometry; blue base = cool colours, industrial materials, orthogonal forms — [NPAR 2007 paper](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)
- TF2 paper: they avoided "overly complex or geometrically off-kilter" modelling because it adds visual noise; kept repetitive structures (trusses, poles, railroad ties) to a minimum because "conveying the impression of repetition" matters more than every detail — [same](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)
- TF2 paper, texture painting: colours "border on realism, but with increased saturation and value contrast"; team colours are analogous, "muted colors dominating and small areas of saturation"; secondary/tertiary complementary colours go on small props (fire extinguishers, phones) — [same](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)
- Moby Francke (TF2 art director), Gamefest 2008: "Readability was a very important thing"; playtests showed medics were hard to tell apart; teams get a palette, not just red/blue clothing; detail concentrated on the chest; rim lighting separates characters from the background — [Game Developer, "How Valve makes art to enhance gameplay", 2008-07-29](https://gamedeveloper.com/art/in-depth-how-valve-makes-art-to-enhance-gameplay)
- Randy Lundeen (Left 4 Dead), same talk: colour correction with a saturation threshold greys most of the palette so health packs, blood and exits stand out; grain only in dark areas (uniform grain tired testers); vignette only in top corners; a black-and-white high-contrast state signals near-death; local contrast rises before a horde as a warning; warm light marks safety and players move toward light; fog lightened so silhouettes stay visible; survivors redesigned with TF2 lessons because testers confused them with zombies — [Game Developer, 2008](https://gamedeveloper.com/art/in-depth-how-valve-makes-art-to-enhance-gameplay)
- HL2 commentary, Brian Jacobson (cn_096): grenades got a "bright red light and a particle trail" so players could track them — [Combine OverWiki: HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- Alyx commentary, Charlie Brown: armoured headcrabs placed at eye level with a bright pulsing weak spot so players see how to hurt them; Christen Coomer: the first Reviver read as cute, so animations were reworked to be menacing — [Combine OverWiki: Alyx commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)

### Inferences
- For a war mod with AI factions: define a read order (side, then unit role: rifleman/AT/officer/tank/fort, then threat state) and give each its own channel. Faction = palette and material; role = silhouette (helmet shape, backpack, launcher tube, tank turret/hull proportions); threat = value contrast or light (muzzle, glow, tracer).
- Run a silhouette test: render each unit and vehicle as a flat black shape at combat distance; if two roles cannot be told apart, change shape, not colour.
- Keep backgrounds and forts lower in saturation and contrast than units; reserve saturated accents for things the player must act on (objectives, pickups, danger).
- Projectiles and danger need a glow/trail (HL2 grenades); weak points need light (Alyx headcrabs).

### Gaps
- No primary Valve source on Counter-Strike readability (CT/T models, CS:GO/CS2 agent and map visibility guidelines) was retrieved in this pass.
- The L4D points come from a journalist's write-up of the talk, not Valve's slides.

## 3. Environmental storytelling (places and objects instead of text)

### Takeaway
The best practice (Smith and Worch) is to stage spaces so the player infers "what happened here", leave gaps for the
player to close, use the same visual vocabulary that the game's systems produce, and never stage something the
mechanics cannot do. Valve does this with aftermath (drained seas, cables through murals) and distant glimpses of war.

### Cited Findings
- Harvey Smith and Matthias Worch, GDC 2010, "What Happened Here? Environmental Storytelling": definition "staging player-space with environmental properties that can be interpreted as a meaningful whole, furthering the narrative" — [GDC Vault (talk listing)](https://www.gdcvault.com/play/1012647/What-Happened-Here-Environmental) and [worch.com](https://www.worch.com) *(content via search summary; I did not read the slides directly)*
- Same talk *(via search summary)*: an environment does four jobs (physicality, affordances, player identity, narrative context); the player *pulls* information rather than having it pushed; use closure (McCloud) and accept ambiguity; telegraph gameplay (a blood trail warns of a monster); content must be missable to make finding it meaningful; avoid staging things the mechanics cannot do; the strongest form joins designer-authored scenes with *systemic* traces (bullet holes, debris, an empty syringe left by the player's own use, so staged piles of syringes read instantly).
- HL2: the drained coast and rusted ships show resource extraction; distant skirmishes (tracers, audio) show a city at war; the city "identifies the player as an anomaly" through PA announcements — [HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- Alyx, Jake Rodkin: a stake-out room shows Alyx's resistance work, and "The camcorder, snark and whiteboards are all toys that respond to detailed interaction"; Claire Hummel: Vortigaunt wall paintings are hurried, fragmentary records of past events — [Alyx commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)

### Inferences
- A war simulation produces environmental storytelling for free if the traces persist: wrecks that stay, scorch decals, craters, abandoned positions, dead soldiers in the colours of their faction, captured forts showing the new owner's props over the old owner's structure. This is the Smith/Worch "systemic" mode and fits an AI-driven mod better than authored scenes.
- Traces must match what the systems do (a wreck should look like what actually killed it), or the staging breaks trust.
- Distant battles seen and heard (tracers, flashes, smoke columns) sell scale cheaply, as HL2 did.

### Gaps
- No primary developer sources were retrieved for Fallout, Dark Souls or The Last of Us environmental storytelling in this pass; I did not include unsourced claims about them.
- Smith/Worch slide text was not read directly; the points above rely on one search summary and should be checked against the deck on worch.com.

## 4. Cohesion and the "modded" look

### Takeaway
Cohesion in Valve's sources comes from a small set of written rules applied to every asset (palette, materials, shape
language, detail level), a locked "art zoo" target built early, and restraint (low noise, muted base with few
saturated accents). The sources show this positively; they do not list "modded" failure modes directly.

### Cited Findings
- TF2 defined its look from a short list of observed conventions and applied them to "art assets (characters, environments and texture maps) and real-time shading" alike — [NPAR 2007 paper](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)
- TF2 environments: concept painting, then rough shell, 2D paintover, art pass, final; "impressionistic painterly look"; team distinction "through material hue/value/saturation" — [GDC 2008 deck](https://cdn.fastly.steamstatic.com/apps/valve/2008/GDC2008_StylizationWithAPurpose_TF2.pdf)
- Muted colours dominate with small saturated areas; complementary colours only on small props — [NPAR 2007 paper](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)
- HL2's Nova Prospekt and Citadel interior were built first as art prototypes ("art zoo") to perfect the look, and levels were built from that — [HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- HL2 moved to a materials-and-shaders system so surfaces behave consistently — [HL2 commentary, cn_137](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)
- Alyx layered Xen onto existing spaces with "texture blending and kit bashing" rather than new bespoke props — [Alyx commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)
- Alyx: abstract-scale structures need familiar human scale cues to read correctly — [Alyx commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx)

### Inferences (not directly sourced; derived from the above)
- Likely "modded" tells, each the inverse of a Valve rule: mixed material languages on one faction (shiny HD prop next to grimy HL2 prop); saturation everywhere (no muted base); high-frequency detail and noise in backgrounds; parts that float or clip (no grounding/scale cue); mismatched scale between props and soldiers; UI that adds colours and fonts outside the palette; repeated assets in obvious rows.
- For Total Warfare: one file (a "single source of truth") holding each faction's palette, materials and light colour, read by every spawner and HUD element; an "art zoo" test map showing every unit, vehicle, fort and wreck side by side under the same light before content ships.
- Tanks built from props or ACF parts should be grounded (no floating parts), share one material family per faction, and pass the silhouette test.

### Gaps
- I found no primary developer source that catalogues amateur/modded failure modes; the list above is inference.

## 5. Diegetic presentation vs HUD

### Takeaway
Put information in the world when it can be read quickly and reinforces fiction (glow on a weak spot, light marking
safety, the city's PA), but keep a HUD for critical, fast-changing values: the one empirical study found players did
better with HUD health, and with diegetic/spatial ammo.

### Cited Findings
- Fagerholt and Lorentzon (Chalmers/DICE, 2009, "Beyond the HUD") classify UI by two axes, fiction and spatiality: diegetic (in fiction, in space), non-diegetic, spatial, and meta — [Chalmers thesis PDF](https://publications.lib.chalmers.se/records/fulltext/111921.pdf); [DICE slides](https://www2.slideshare.net/DICEStudio/beyond-the-hud-user-interfaces-for-increased-player-immersion-in-fps-games) *(definitions via search summary; sources differ on how "meta" is classified)*
- Peacocke et al. (2018): ammo performance was best with diegetic/spatial displays, but health was read significantly better on a HUD — [York University, Peacocke et al. 2018](https://www.yorku.ca/mack/ec2018.html) *(via search summary)*
- Dead Space (Dino Ignacio, UI lead): UI should be inside the world and tangible; he noted scanlines would not exist on futuristic monitors — [Kill Screen](https://www.killscreen.com/how-dead-space-3-pulled-dieter-rams-and-instagram/); GDC 2013 talk "Crafting Destruction: The Evolution of the Dead Space User Interface" — [GDC Vault](https://gdcvault.com/play/1018819/Crafting-Destruction-The-Evolution-of) *(via search summary)*
- An analysis notes the industry largely reverted to screen-overlaid HUDs after Dead Space — [Giant Bomb, gamer_152 blog](https://www.giantbomb.com/profile/gamer_152/blog/markers-ii-where-are-all-the-dead-space-uis/249557/) *(via search summary)*
- Valve's in-world signals: L4D's black-and-white near-death state and pre-horde contrast rise ([Game Developer](https://gamedeveloper.com/art/in-depth-how-valve-makes-art-to-enhance-gameplay)); HL2 grenade glow and trail, Overwatch PA marking the player as an anomaly ([HL2 commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life_2)); Alyx's gravity gloves made a physical, in-fiction gesture rather than a "gamey" feature ([Alyx commentary](https://combineoverwiki.net/wiki/Developer_commentary/Half-Life:_Alyx))

### Inferences
- For a faction war mod: show battle state in the world first (smoke, flags or faction props on captured forts, radio/PA chatter, burning wrecks, tracer colour per faction), and keep a small, palette-consistent HUD for health, ammo-critical and strategic info the world cannot show (front-line map, faction strength).
- Screen-space state effects (desaturation near death, contrast rise before an assault) are a middle path Valve used.

### Gaps
- No primary source retrieved on Metro 2033's watch/clipboard UI or the HL2 HEV HUD design rationale.
- Fagerholt/Lorentzon definitions were not read in the thesis itself.
