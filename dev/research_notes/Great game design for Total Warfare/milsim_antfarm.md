# Believable, watchable self-running armies: milsim and autonomous-simulation techniques

Method note: tool budget was about 15 calls. Several primary pages were unreachable (Squad fandom wiki returned 402, Killzone/Guerrilla and AI and Games pages 404, Orkin PDF fetched as binary). Claims marked (secondary) come from a Gemini-grounded search summary that named its underlying sources (fandom wikis, Reddit, Steam guides) without usable URLs; verify numbers against the cited wiki before coding to them.

## Squad (Offworld): FOBs, logistics, rally points, how logistics shapes the battle

### Takeaway
Squad turns logistics into a physical, interdictable resource chain: supplies are carried by trucks from an infinite main base to a FOB, spent as construction and ammo points, and the spawn network (rally, HAB) depends on them. The battle is shaped by who keeps spawns and ammo alive near the objective.

### Cited Findings
- FOBs start with 0 supplies; logistics trucks ferry resources from main base (infinite) to the FOB radius and unload them. (secondary) — [Squad wiki FOB page](https://squad.fandom.com/wiki/FOB)
- FOB radio: 150 m build radius, 400 m exclusion between friendly radios, emits audible static (~80 m), can be dug down or blown up; enters a bleed-out state (75 s) and costs 20 tickets if destroyed. (secondary) — [Squad wiki FOB page](https://squad.fandom.com/wiki/FOB)
- A radio alone does not spawn anyone: the squad leader spends Construction Points on a HAB inside the radio radius; the whole team can then spawn there; enemy infantry "proxying" it disables it. (secondary) — [Squad wiki FOB page](https://squad.fandom.com/wiki/FOB)
- Capacities: conventional logistics truck 3,000 supply points, technical 1,400, helicopters 1,000-1,500; load is split between Construction and Ammo points. Ammo Points rearm at FOB ammo crates; an empty FOB leaves AT and medic kits crippled. (secondary) — [Squad wiki FOB page](https://squad.fandom.com/wiki/FOB)
- Rally point: squad-only spawn, 60 s wave timer, needs a squadmate nearby and no enemy within 50 m, burns if an enemy comes within 30 m, 120 s cooldown, rearmed for 50 Ammo Points. (secondary) — [Squad wiki](https://squad.fandom.com/wiki/FOB)
- Logistics interdiction is a recognised tactic: small squads ambush logistics trucks, denying new FOBs and ammo; spam of undefended backup FOBs loses tickets when engineers hunt them. (secondary, community-sourced) — [Squad wiki](https://squad.fandom.com/wiki/FOB)

### Inferences
- The legible lesson for an AI war: every spawn/reinforcement point is a visible object (radio, HAB) that costs hauling effort and can be killed by a small raid, so supply routes and rear bases become natural battle objectives a watcher can see.
- Squad's leader/commander roles are not covered here with a primary source; treat role structure as a design inspiration only.

### Gaps
- No primary source reached for Squad repair station costs, vehicle claim rules, or player quotes about what makes Squad "feel like a real military" (wiki returned 402; no community postmortem fetched).

## Arma 3 AI, ALiVE, Antistasi, Warlords

### Takeaway
Vanilla Arma AI is criticised for instant lethal aim, ignoring suppression and seeing through foliage; strategic frameworks (ALiVE OPCOM, Antistasi commander) make armies feel real by virtualising far-away units, giving a finite reinforcement pool, and dispatching physical resupply and QRFs.

### Cited Findings
- Common complaints: aimbot-like instant acquisition, no suppression response, vision through grass/foliage, weak CQB and pathing; mitigated by lowering aimingAccuracy/aimingSpeed and by mods like LAMBS Danger and VCOM. (secondary, community-sourced) — [Gemini-grounded summary, sources undisclosed; consistent with Arma community forums]
- ALiVE: units far from players exist as lightweight "virtual profiles" that still move, fight and capture; they spawn into 3D only when players approach. OPCOM takes a doctrine (Invasion, Occupation, Asymmetric) and orders virtual squads. (secondary) — [ALiVE project documentation, not opened directly]
- ALiVE logistics: a finite reinforcement pool; losses trigger resupply dispatched from a rear base by truck, helicopter or insertion, so players can ambush convoys to starve the AI. (secondary)
- Antistasi: custom commander tracks "Aggression"/"War Level", dispatches QRFs scaling from pickups to attack helicopters, APCs and artillery, launches counter-attacks; garrisons are cached and spawned on proximity. AI-overhaul mods can break its waypoint scripts. (secondary)

### Inferences
- Perfect aim with no suppression reads as fake; the fix cited by players is degrading individual accuracy while keeping tactical skill, and adding suppression/panic. For TW, aim error and suppression-driven accuracy loss should be visible in tracer spread.
- Virtualising far units is a performance abstraction that also drives believability only if the abstracted units still produce consequences (convoys, losses) visible later.

### Gaps
- No primary Bohemia/ALiVE/Antistasi source or Warlords details fetched; claims above are unverified against official docs.

## Foxhole and Hell Let Loose: logistics as gameplay, layered defences

### Takeaway
Foxhole makes the whole war a player-run supply chain with legible stages and a recurring upkeep cost (decay), which forces constant movement of materiel and gives the front a tangible fuel gauge.

### Cited Findings
- Chain: harvest salvage/components/sulfur at fields (depleted fields refill about 1-2 h for salvage, 4-6 h for components/sulfur), refine at refineries, produce crates at factories or MPFs, deliver by truck, flatbed, or freighter. Truck 1500, resource hauler 2000, flatbed container 5000, freighter 25,000. — [Foxhole wiki: Logistics](https://foxhole.wiki.gg/wiki/Logistics)
- The front "always needs" basic materials, soldier supplies, rifles/SMGs and ammo; the page says a front cannot be sustained if one is missing. — [Foxhole wiki: Logistics](https://foxhole.wiki.gg/wiki/Logistics)
- Legibility aids: map hovers show field reserves, stockpile contents and factory queues; deliveries to public stockpiles pop up for regional allies. — [Foxhole wiki: Logistics](https://foxhole.wiki.gg/wiki/Logistics)
- Oversupply risk: if the enemy destroys and rebuilds a base they receive 25% of its contents. — [Foxhole wiki: Logistics](https://foxhole.wiki.gg/wiki/Logistics)
- Upkeep and structures (secondary, from Gemini summary of foxhole.wiki.gg): structures decay after about 24 h unless covered by maintenance supplies; about 2 Msupps/hour per structure (1 with Large Garrison), with a density modifier up to 3x or more; bunker bases are built from Tier 1 pieces plus a Construction Vehicle and 300 Bmats, with automated garrisons, structural integrity that falls as the network grows, and breachable pieces. Not verified by direct fetch.
- Vehicle repair (secondary): field hammer repair with Bmats restores health but not tank armor; garage "Full Repair" restores 100% health and armor for 100 Bmats. Not verified by direct fetch.

### Inferences
- A visible upkeep drain (decay) is a cheap way to make a defensive line need continuing logistics, so a static line can be starved without a single shot.
- Layered defence (bunker network with garrisons, integrity penalty for size) bounds how much "free" turtling an AI can do.

### Gaps
- Hell Let Loose (garrison/supply/node system) not researched; no primary source fetched.

## Autonomous / watchable simulation: SimAnt, Dwarf Fortress, RimWorld, Kenshi, Factorio, UEBS, The Sims

### Takeaway
The strongest primary evidence found is Tynan Sylvester on RimWorld: keep the sim simple enough that the player can observe and comprehend it, give agents few distinct readable traits, and let overlapping incidents generate stories.

### Cited Findings
- RimWorld's storyteller is an algorithm that picks events from a categorized database using a few statistics about the game state, and eases off when the colony shrinks so decline stretches into an arc. — [Game Developer, Sylvester on RimWorld and Dwarf Fortress](https://gamedeveloper.com/design/how-i-rimworld-i-fleshes-out-the-i-dwarf-fortress-i-formula)
- Principle: a simulation "not overly complex," one a player can "observe and comprehend"; RimWorld shows enough physical form to "constrain the imagination a little bit," unlike Dwarf Fortress. — [Game Developer](https://gamedeveloper.com/design/how-i-rimworld-i-fleshes-out-the-i-dwarf-fortress-i-formula)
- Characters: small cast, distinct appearance, strengths/weaknesses, family bonds, traits that matter only when relevant to tasks. — [Game Developer](https://gamedeveloper.com/design/how-i-rimworld-i-fleshes-out-the-i-dwarf-fortress-i-formula)
- Incidents overlap on purpose (a trader arrives during a siege); raiders steal or kidnap rather than wipe everyone out, keeping the colony alive for stories. — [Game Developer](https://gamedeveloper.com/design/how-i-rimworld-i-fleshes-out-the-i-dwarf-fortress-i-formula)
- Sylvester has said the storyteller is modeled on Left 4 Dead's AI Director for pacing, and that player-written Dwarf Fortress stories inspired RimWorld. (secondary, search snippet) — [search results via Game Developer / PC Gamer](https://www.pcgamer.com/games/strategy/the-challenges-of-developing-the-colony-sim-from-dungeon-keeper-to-dwarf-fortress-and-beyond/)

### Inferences
- For an ant-farm war: expose each unit's current job as a readable state (icon/color/overhead tag) and keep the number of distinct states small; log notable events (first kill, bridge captured, convoy lost) as a feed so stories can be retold.
- An event-director layer (pace skirmishes, avoid total annihilation too early) is a legitimate technique for watchability, not just for player-facing games.

### Gaps
- Nothing fetched on SimAnt, Kenshi, Factorio legibility, Ultimate Epic Battle Simulator, The Sims, or academic research on spectating AI-vs-AI (StarCraft AI streams, bot leagues). These need a follow-up pass.

## Believable AI soldiers: F.E.A.R., Killzone, Halo, The Division

### Takeaway
F.E.A.R.'s lesson is that planning (GOAP) is cheap and the perceived intelligence comes largely from telegraphing intent through combat dialogue; a lightweight squad layer assigns goals and each soldier plans for itself.

### Cited Findings
- F.E.A.R.'s character FSM has three states: Goto, Animate, UseSmartObject; decision-making is delegated to an A*-based planner over actions as well as paths. — [Orkin, GDC 2006 slides](https://pages.cs.wisc.edu/~dyer/cs540/handouts/gdc2006_orkin_jeff_fear.pdf) (confirmed via search snippet; PDF body not parsed), also [GDC Vault](https://gdcvault.com/play/1013394/Three-States-and-a-Plan)
- Orkin's Game AI Pro chapter "Combat Dialogue in FEAR" is subtitled "The Illusion of Communication"; secondary write-ups say the squad's behaviour exists regardless, and the dialogue makes the player perceive coordination. — [Game AI Pro chapter](https://www.oreilly.com/library/view/game-ai-pro/9781482254792/K23980_C002.xhtml)
- A Monolith-sourced article notes the most apparent manifestation of squad intelligence is communication: enemies shout warnings about the player's actions and location. — [GameSpot designer diary](https://www.gamespot.com/articles/fear-designer-diary-2-a-study-of-smart-ai-part-ii/1100-6134022/)
- Goals, actions, preconditions, effects and costs, with A* picking the cheapest action chain (e.g. move to cover, reload, attack); squad layer issues directives (suppress, flank, advance) that individual planners fulfil. (secondary, Gemini summary) — [GDC Vault](https://gdcvault.com/play/1013394/Three-States-and-a-Plan)

### Inferences
- Barks tied to real state changes (reloading, flanking, man down, lost contact) are the cheapest way to make a watcher read the sim as intentional; they must be generated from the actual plan, not random, or watchers notice the mismatch.
- Per-unit planners plus a thin squad directive layer is a proven way to avoid a hive mind.

### Gaps
- Halo 2 (Isla) and Killzone (Guerrilla) pages were unreachable (Game Developer returned an index page; Guerrilla 404). The Division not researched. Suppression-reaction specifics not sourced.

## Vehicle cost, repair, recovery; do AI factions learn?

### Takeaway
Foxhole gives a clear model (cheap field repair for health, costly garage repair for armor); I found no sourced evidence on learning AI factions in commercial games.

### Cited Findings
- Foxhole field repair restores health only; garage Full Repair restores health and armor for 100 Bmats. (secondary) — [Foxhole wiki](https://foxhole.wiki.gg/wiki/Logistics) (logistics page; repair detail not on this page and not directly verified)
- Foxhole upkeep decay forces continuous maintenance supply. (secondary) — same.
- Squad repair stations are built from Construction Points inside a FOB. (secondary) — [Squad wiki FOB page](https://squad.fandom.com/wiki/FOB)

### Inferences
- A two-tier repair model (quick field fix at low cost, depot restores full capability at higher cost) gives watchers visible recovery trips for damaged vehicles.

### Gaps
- Nothing on Arma repair trucks, From the Depths, Total War adaptive AI, Supreme Commander AI, or AlphaStar-style learning in commercial games.
