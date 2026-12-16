# War sandboxes, war strategy and living-world simulations: lessons for an AI faction-war mod

Research date 2026-12-03. Scope: design techniques that make war games and living worlds feel alive, readable
and fair, as guidance for Total Warfare (two AI factions, infantry, ACF-3 tanks, forts, any map, players watch
and join, world director with events and implied lore).

Source quality note: primary sources were read directly where marked "read". Several useful pages could not be
fetched (GameSpot CoH designer diary: HTTP 403; EA/Frostbite HDR audio article: HTTP 404; PC Gamer CoH making-of:
body truncated). A Gemini grounded search returned summaries whose links were opaque redirects; those claims are
used only where a real URL backs them, otherwise they are listed as unverified in Gaps.

## 1. Left 4 Dead AI Director (the closest model for a "world director")

### Takeaway
Valve's Director is a small, crude algorithm that changes pacing, not difficulty: it estimates per-player
"intensity", pushes threats until intensity peaks, then forces a relax period. It also only populates an "active
area set" near the players, creating and deleting enemies as that set moves. Both ideas map directly onto a war
director and a near-player detail budget.

### Cited Findings (all from Booth, "The AI Systems of Left 4 Dead", Valve 2009, slides read via text extraction)
- Director goals: "Generate dramatic game pacing" and "Promote replayability" via "Structured Unpredictability";
  tools listed: navigation mesh, flow distance, potential visibility, Active Area Set — [Booth, Valve](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slides 55-56)
- Active Area Set = nav areas around the survivor team; the Director creates/destroys population as it moves,
  allowing "hundreds of enemies using a small set of reused entities" — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slide 59)
- Wanderers are stored as a count N per area; created when the area enters the set, deleted (and N increased)
  when it leaves; N is zeroed when the area becomes visible to a survivor or the Director is in Relax — i.e. never
  spawn in view — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slide 66)
- Designers place many possible weapon caches/item groups; the Director picks which exist. Designer placement
  kept for "visual storytelling/intention" and sane placement — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slide 75)
- Intensity rises with damage taken (proportional), incapacitation, ledge pulls, and nearby infected deaths
  (inversely proportional to distance); decays toward zero, but not while enemies are engaging — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slide 80)
- Cycle: Build Up (full threat until intensity peaks) -> Sustain Peak (3-5 s more) -> Peak Fade (minimal threat
  until intensity decays and a natural break occurs) -> Relax (minimal threat 30-45 s or until players advance far
  enough) -> Build Up — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slide 81)
- Boss encounters are NOT modulated by pacing (pacing "affected too much if they are missing") — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slide 82)
- "Algorithm adjusts pacing, not difficulty"; "Survivor Intensity estimation is crude, yet the resulting pacing
  works" — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slide 92)
- All L4D actors use Reactive Path Following: steer toward a look-ahead point on the path plus local obstacle
  avoidance; repathing is cheap and handles props, other bots, corners; downside is drifting off-path and
  needing a repath. Algorithmic climbing handles complex geometry and movable physics props — [Booth](https://cdn.fastly.steamstatic.com/apps/valve/2009/ai_systems_of_l4d_mike_booth.pdf) (slides 14, 28-29)

### Inferences
- TW's director can measure "war intensity" per region where players are (recent deaths nearby, damage to
  players, explosions) and use the four-state cycle to decide when to launch offensives or events, keeping
  set-piece events (boss equivalents: an air strike, a super-heavy tank) outside the cycle.
- Reactive path following plus local avoidance is the right model for infantry on arbitrary Source maps with
  physics props; it fits GMod's nav mesh.
- "Never spawn in view" (zero the count when an area becomes visible) is a cheap fairness and immersion rule.

### Gaps
- The intensity threshold values are not in the slides; a 2026 third-party page quoting 0.75/0.25 thresholds
  could not be traced to Valve and is unverified.

## 2. S.T.A.L.K.E.R. A-Life (offline/online simulation of unseen areas)

### Takeaway
A-Life treats offline simulation as a level of detail of online behaviour: far NPCs move on a coarse global
graph and resolve fights with a formula plus randomness; near NPCs run full AI. Smart terrains (places that
hand out jobs) produced bases and campfires; generated news told the player what happened off-screen.

### Cited Findings (Iassenev interview, AIGameDev 2008, republished by Game Developer, read)
- Two behaviour modes; "offline behavior can be considered the LoD" of online — [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- Characters on other levels always offline; on the player's level, online within a radius (about 150 m,
  adjustable per level); A-Life switches modes as they move — [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- Offline movement uses the global navigation graph and skips smooth paths, animation, sound and inventory
  management — [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- Offline combat: opponents take turns, outcome from a formula plus a random factor; outcomes include fleeing,
  deaths and avoided fights. Trading ran in both modes — [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- Smart terrains: a character takes a terrain's task, travels there, stays under its control a while; this
  produced faction bases and stalkers at campfires; migration came from changing goals — [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- Offline activity surfaced as generated news, created only when a character witnessed an event or its
  consequences — [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- Chaos limited by the online radius and designer parameters; regrets: team behaviour was imitation, no
  vehicles/dynamic obstacles; debug views per component plus a per-character debug screen and time scaling —
  [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- STALKER 2's A-Life 2.0 shipped not working as intended (NPCs appearing to spawn near the player); devs said
  fixes were coming — [PC Gamer](https://pcgamer.com/games/fps/stalker-2-devs-reassure-players-yes-a-life-2-0-is-in-the-game-no-its-not-working-right-and-yes-fixes-are-on-the-way)

### Inferences
- TW can run far-away squads as abstract tokens on a coarse zone graph, resolving clashes by a strength formula
  plus noise, and promote them to full entities only near players (or near the camera of a spectating player).
- "News only if witnessed" is a strong rule for the director's radio/feed: report events that some unit saw,
  which keeps the feed grounded and implies lore without lying.
- The STALKER 2 failure shows the visible cost of a too-small online radius: players notice pop-in spawns, so
  the promote/demote boundary must sit beyond sight lines or behind cover.

### Gaps
- No performance numbers in the interview.

## 3. Company of Heroes (cover, squads, retreat, territory)

### Takeaway
Primary Relic design texts could not be fetched; available sources (previews, reviews, modding docs) agree that
cover-seeking squad AI that does not idle in the open was central to CoH feeling alive.

### Cited Findings
- 2005 preview: Relic described troops that actively seek survival with situational awareness of goals and
  surroundings — [Hexus](https://hexus.net/qaboq) (as summarised by search; page not read)
- Cover bonuses from firing from cover carried over from Dawn of War — [GameSpot preview](https://www.gamespot.com/pc/strategy/companyofheroes/preview_6124417.html) (search summary)
- Review credits the AI with keeping units out of the open; cover system "only pulled off by" the AI — [bit-tech](https://www.bit-tech.net/reviews/gaming/pc/Company_of_Heroes_Review/1/) (search summary)
- Essence Engine squad AI exposes cover-search parameters, including searching by nearby cover objects rather
  than formation positions — [coh2.org guide](https://coh2.org/topic/63245/squad-ai-a-how-to)
- CoH3 patch fixed squads failing to take cover in combat, showing cover-taking is a continuing tuning target — [Steam changelog](https://steamcommunity.com/sharedfiles/filedetails/changelog/2942790265?p=7) (search summary)
- Designer diary #6 (combined forces and battle strategy) exists — [GameSpot](https://www.gamespot.com/articles/company-of-heroes-designer-diary-6-combined-forces-and-battle-strategy/1100-6156515/) (HTTP 403, not read)

### Inferences
- Squad-as-unit with automatic cover search around objects (not fixed formation slots) suits arbitrary maps.

### Gaps
- Unverified (from general knowledge, no fetched source): CoH shows cover quality with green/yellow/red markers
  at the cursor; squads have a global retreat command to the HQ with damage reduction; suppression has
  suppressed/pinned states; territory sectors must link to HQ by supply lines to give resources. Confirm via the
  CoH designer diaries or a Relic GDC talk before citing. No Relic GDC talk on cover AI was found.

## 4. Men of War / Gates of Hell (component damage, direct control)

### Takeaway
Only secondary sources found: direct control lets a player aim at individual vehicle components, and reviewers
credit the detailed damage model plus direct control for emergent, dynamic fights.

### Cited Findings
- "Direct Control" allows advanced actions such as targeting individual vehicle components — [Wikipedia](https://www.Wikipedia.org/wiki/Men_of_War_(video_game)) (search summary)
- Reviewer: the ultra-detailed damage system is a major source of the combat's appeal, paired with direct control — [GameWatcher review](https://www.gamewatcher.com/men-of-war-assault-squad-2/review) (search summary)
- Gates of Hell manual has a Direct Control section (p.25) — [CtA-GoH manual](https://cdn.akamai.steamstatic.com/steam/apps/400750/manuals/CtA_-_GoH_Game_manual_1.0.pdf) (contents only seen)

### Inferences
- ACF-3 already models components (engines, ammo, crew); the Men of War lesson is to let a joining player take
  over any AI unit (tank gunner) seamlessly, then hand it back.

### Gaps
- No primary Best Way/Barbedwire developer source on damage design found.

## 5. Arma and community modes (Antistasi, ALiVE, Warlords)

### Takeaway
No primary source was fetched in this pass. A Gemini answer (explicitly ungrounded: "the model chose not to
search") described ALiVE profile virtualisation, OPCOM doctrines, Antistasi's resource/aggression/war-level
director and Warlords' linked sectors. Treat all of it as unverified until checked against ALiVE/Antistasi docs.

### Cited Findings
- None with a primary URL in this pass.

### Inferences (unverified, from the ungrounded summary and general knowledge)
- ALiVE: thousands of units as lightweight "profiles" moved by OPCOM and spawned only near players; persistence
  across restarts. Same pattern as A-Life and the L4D active area set.
- Antistasi: commander spends resources on QRFs/counter-attacks; aggression rises with player actions; a war
  level gates heavier equipment. A ready template for an escalating, readable director.
- Warlords: a faction may attack only sectors linked to sectors it holds; this forces a coherent frontline.
- Common Arma AI weaknesses: vehicle pathing and convoys, building CQB, vision through foliage, aimbot accuracy
  with poor self-preservation, and AI degrading when server FPS drops. Fixes used: virtualisation, spawn radius
  limits, stuck-vehicle scripts.

### Gaps
- Need primary pages: ALiVE wiki (OPCOM/Virtual AI), Antistasi Community Edition docs (aggression, war level),
  Bohemia Warlords documentation.

## 6. Foxhole (frontlines, layered fortification)

### Takeaway
Foxhole fortifications are modular segments that snap together into bunkers sharing one health pool, built in
three tiers (hand-dug, hammer upgrade, concrete that must cure), with specialised pieces (rifle/AT garrisons,
engine rooms powering cannons via pipes).

### Cited Findings
- Update 32: shovel digs trenches/bunkers; pieces include Rifle Garrison (T1-3), AT Gun Garrison (T2-3), Engine
  Room and Storm Cannon (T3); mods include bridge, barbed wire, pipes, doorways, firing ports; segments snap into
  bunkers of different shapes — [Foxhole Update 32 notes](https://www.foxholegame.com/post/update-32-release-notes) (read)
- "Connected segments share one big health pool"; bunkers trade size for structural integrity — [Update 32](https://www.foxholegame.com/post/update-32-release-notes)
- T1 free but hand-dug, any number of players can dig one site in parallel; T2 via hammer upgrade; T3 concrete
  needs time to settle — [Update 32](https://www.foxholegame.com/post/update-32-release-notes)
- Concrete takes 24 hours to dry, trench more vulnerable meanwhile — [Foxhole wiki](https://foxhole.wiki.gg/wiki/Trench_(Tier_1)) (search summary)
- Wiki sources disagree on T3 trench cost (10 vs 20 concrete) — [wiki.gg](https://foxhole.wiki.gg/wiki/Trench_(Tier_1)); [fandom](https://foxhole.fandom.com/wiki/File:TrenchT3Ramp.png)
- Update 61 removed the Concrete Structures base-upgrade requirement — [Update 61](https://www.foxholegame.com/post/update-61-dev-branch-released) (search summary)
- Entrenched update added sandbags, barbed wire and beams that scale, bend and snap — [devtrackers](https://devtrackers.gg/foxhole/p/caf42144-entrenched-is-live) (search summary)

### Inferences
- TW forts can grow in visible tiers (sandbags -> wood -> concrete) with a vulnerable curing window, and joined
  pieces sharing health makes a fort read as one object and rewards building compactly.
- Pushing forward: build cheap T1 at the new front first, upgrade only where the line holds.

### Gaps
- No primary Siege Camp text on how the front itself advances; Update 32 notes do not describe that.

## 7. Battlefield (sound, destruction, readability)

### Takeaway
DICE's HDR audio (GDC 2009 onward) keeps a loudness window so the loudest, most relevant sounds play and quiet
ones are culled; later games add threat-based mixing. Sources on "Battlefield moments" and destruction design
were not found.

### Cited Findings
- HDR audio in Frostbite presented at GDC 2009 as how Bad Company got its sound — [EA Frostbite](https://ea.com/frostbite/news/how-hdr-audio-makes-battlefield-bad-company-go-boom) (404 when fetched; search summary only)
- "War Tapes" is a compressed, distorted master setting, like a handy-cam recording (Bence Pajor) — [Game Informer](https://gameinformer.com/b/features/archive/2011/02/28/war-tapes-the-sounds-of-battlefield-3); [IBTimes Ask DICE](https://ibtimes.com/battlefield-4-battlelog-developer-answers-fan-questions-about-bf-4-ask-dice-series-third-installment) (search summary)
- BF1 GDC 2017 audio talk — [GDC Vault](https://gdcvault.com/play/1024111/Redefining-the-Sound-of-the)
- BF6 audio: frequency-based HDR mixing, threat-based mixing, 3D headphone audio (Mari Saastamoinen Minto) — [ESA](https://www.theesa.com/behind-the-scenes/an-orchestra-of-the-battlefield-inside-the-audio-design-of-battlefield-6-with-mari-saastamoinen-minto/) (search summary)

### Inferences
- A battle with dozens of guns needs a sound budget: play the nearest/loudest/most threatening few, cull the
  rest; distant battle becomes ambient rumble. Threat-based mixing (sounds aimed at the listener louder) aids
  readability for a joined player.

### Gaps
- Numerical HDR window details not read. No primary source for "Battlefield moments" or destruction design.

## 8. Total War and Mount & Blade (morale, formations, armies)

### Takeaway
Bannerlord: per-soldier morale seeded from campaign morale, lowered by nearby casualties and nearby panic (chain
reaction routs), raised by nearby kills, drifting down for the side clearly losing. AI split into individual,
formation and tactical layers.

### Cited Findings
- Each soldier starts with morale from the party's campaign morale; each nearby friendly killed/wounded (up to
  ten) applies a penalty; panicking soldiers penalise neighbours, so a few routers can break a formation; shield
  wall reduces penalty; morale drops over time, faster for the side clearly losing; nearby kills raise morale;
  commander skills modify casualty penalties — [GameBanshee summary of TaleWorlds dev blog](https://www.gamebanshee.com/3wppf) (read)
- Campaign morale below a threshold causes desertion — [GameBanshee](https://www.gamebanshee.com/3wppf)
- Later update: ranged kills give allies morale; agents can recover up to half initial morale — [AltChar](https://www.altchar.com/game-news/bannerlord-introduces-massive-new-updates-to-battle-and-combat-aliRw1Z72A3Q) (search summary)
- Order of Battle phase shows formation cards with count, type, ammo, morale — [GameBanshee](https://gamebanshee.com/khprh) (search summary)

### Inferences
- Morale as a local contagion (casualties and panic within a radius) gives emergent routs that look like armies;
  seeding morale from the strategic state links campaign map to battle.
- Three AI layers (individual / formation / tactical) matches TW's Actor/Order split.

### Gaps
- Unverified: Total War GOAP adoption, CA "Behind the Battle" ML blog (2026), Arsenault GDC 2017 siege talk —
  reported by Gemini without usable links. The TaleWorlds blog post on the three AI layers (reportedly 25/10/18)
  was not read.

## 9. RimWorld storyteller, Dwarf Fortress legends, Nemesis

### Takeaway
RimWorld frames the game as a story generator whose storyteller watches colony state and fires events on a
rising/falling curve; Nemesis makes procedural enemies memorable through hierarchy, memory of past encounters
and visible scars.

### Cited Findings
- Sylvester resolves game-vs-story conflicts in favour of the story generator — [Game Developer](https://gamedeveloper.com/design/how-i-rimworld-i-fleshes-out-the-i-dwarf-fortress-i-formula) (search summary)
- Storyteller has "story watchers" monitoring wealth, dangers; tries to match a rising/falling pacing curve
  without brutally punishing struggling players — [PC Gamer via PressReader](https://www.pressreader.com/usa/pc-gamer-us/20170523/283794263693348) (search summary)
- Inputs: colony wealth, building wealth, colonist and animal count, recent death/severe wound, time since last
  major event; Cassandra pushes, gives breathing room, pushes again; threat scale sizes raids via raid points — [RimWorld wiki](https://rimworldwiki.com/wiki/AI_Storytellers) (community wiki)
- Nemesis GDC 2018 talk "Helping Players Hate (or Love) Their Nemesis" (Monolith) — [GDC Vault](https://www.gdcvault.com/play/1025150/contactUs); summary [Game Developer](https://gamedeveloper.com/design/video-how-the-nemesis-system-in-i-shadow-of-war-i-was-designed)
- Nemesis inspired by sports games and pen-and-paper RPGs (de Plater, DICE 2015) — [PC Gamer](https://www.pcgamer.com/shadow-of-mordors-nemesis-system-inspired-by-multiplayer-sports)
- Nemesis system was patented by Warner Bros — [GamesRadar](https://www.gamesradar.com/au/middle-earth-shadow-of-mordors-nemesis-system-was-patented-by-warner-bros)

### Inferences
- Director inputs for TW: territory share, force strength, recent player deaths, time since last event.
- Named officers/tank commanders who survive, get promoted, carry scars or nicknames and reference past meetings
  would give implied lore cheaply. Note the patent: copy the idea of memory and promotion, not the exact system.
- Dwarf Fortress-style legends: log every notable event (fort fell, tank ace killed X) to a history the world
  feed and map markers can reference.

### Gaps
- Unverified (Gemini, no usable link): Nemesis details (orc hierarchy ticks forward on player death; traits and
  fears; cheating death returns with scars). Dwarf Fortress primary (Tarn Adams interviews) not read.

## 10. Presenting the state of the war

### Takeaway
Little primary material was found specifically on minimaps and barks for war games. The strongest sourced
technique is STALKER's witnessed-news feed; Battlefield's threat-based audio mixing is related.

### Cited Findings
- Generated news when a character witnessed an event or its consequences — [Game Developer](https://www.gamedeveloper.com/pc/interview-inside-the-ai-of-i-s-t-a-l-k-e-r-i-)
- Threat-based mixing in BF6 — [ESA](https://www.theesa.com/behind-the-scenes/an-orchestra-of-the-battlefield-inside-the-audio-design-of-battlefield-6-with-mari-saastamoinen-minto/)

### Gaps
- No primary source found on CoH/Battlefield minimaps, voice barks or radio chatter design.

## 11. Garry's Mod modes that lasted

### Takeaway
TTT lasted by automating its rules, offering a short-round mode, adding an anti-griefing karma system and then
staying stable; DarkRP lasted through long maintenance and heavy modifiability.

### Cited Findings
- TTT creator wanted a game that "actually took care of all these rules automatically"; added Haste mode for
  shorter rounds; Karma system to discourage griefing; servers relied on it "not changing wildly" — [TTT history](https://troubleinterroristtown.com/about/history/) (read)
- TTT won a 2010 gamemode contest and was bundled with GMod — [GMod blog](https://gmod.facepunch.com/blog/gmod-stories--trouble-in-terro) (search summary)
- DarkRP developed by FPtje for years, one of the biggest modes, widely modified into other RP types — [Facepunch wiki](https://wiki.facepunch.com/gmod/gamemodes/DarkRP~history) (search summary)

### Inferences
- For TW: zero-setup start on any map, sane defaults, built-in griefing limits, and stable config/hooks for
  server owners matter as much as AI quality.

### Gaps
- No sources found on VJ Base or other NPC-battle addons' design.
