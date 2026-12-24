# Total Warfare: the redesign plan

Since 0.13.0 there is no vehicle generator, no evolving arsenal and no livery: factions field public vehicles as they are,
under their flag. Rows below that describe those parts (D, F, G, D6, `ARSENAL.md`, `VEHICLE_GEN.md`) are history.

Files named here that are not in the tree were removed in 0.8.0: `git show 41610dc:<path>`.

Documents named here that are not in `dev/docs/` are in git: `git show 41610dc:dev/docs/<name>`.

Owner direction (2026-11-30), in their words: "completely shift our focus and redesign the entire mod. its going to be
called 'Total Warfare' and its going to be HUGE AWESOME NPCS WARS with compatibility for any mod on any map (or really
like 99%. we can take alot of shortcuts) and its going to be factions v factions. its going to have an amazing acf
compat layer aswell with factions being able to be given units, designed from the player's own, etc. it will be a huge
war simulator to prove who has the best equipment. i want it to be purely HL2 but more. it should be HL2 look with
lamborgini. like how gta 6 is MORE gta."

Status (2026-12-01): phases 0-4 and 6 built (section 7); section 0 is the codified whole and the place to start.
The sections after it are the original plan of 2026-11-30, kept for its reasoning.

## 0. The redesign, codified (2026-12-01)

The owner's ask, as it stands (the /loop direction): start a war or drop one faction base on any map and watch the
factions take it on their own, gunning down everything in the way; factions that are themselves; design your own from
everything installed; real ACF damage both ways; give them packs, single dupes or your own vehicles; an evolving,
intelligent war between two strategic sides, StarCraft 2 crossed with From the Depths, like the unofficial HL2 RTS.
Almost everything is backend; a player sees a war, a few menu pages and a handful of commands.

**One sentence:** generals of data-defined factions fight over map-derived territory with units from any provider,
expand by building posts on resource sites, fortify what they hold, evolve what they field from measured results, and
stay cheap by simulating whatever nobody is watching.

### The feel: like players, a living organism (owner addendum 2026-12-01, the main thing)

> "i really want this to feel like players. i want it to take full advantage and really understand the map geometry and
> what it's doing. i want them to make smart intuitive decisions and actually act like a person would. that's the main
> thing im trying to fight frankly. this should all feel like a living organism spreading across the land not like a
> janky hard-coded easy to stumble machine"

This overrides convenience everywhere. What it means for every system:
- **Read the map, not a pattern.** Placement and movement come from the geometry: walls follow the ground's edges,
  gaps and approaches (where an enemy can actually come from), posts sit where they see and are covered, routes fit the
  vehicle. No fixed rings, arcs or offsets around a point.
- **Decide like a person.** Each choice has a reason a player would give ("that ridge sees the road", "that gap is
  their only way in", "we are losing here, pull back to the wall"). A behaviour that can be described only as
  "every N seconds do X at radius R" is a bug.
- **Grow, don't spawn.** Territory spreads from what a side holds, out along routes, contiguous like a front line;
  works are built outward from what is already built and joined to it (H26).
- **Never stumble.** A unit stuck, blocked, walking into a wall or repeating a failed move notices and changes what it
  does, as a player would; a stuck state is a bug in the ledger, not noise.

### The pillars: what the owner asked for, what delivers it, where it stands

| # | Pillar (owner's words) | Systems (lua/tw/) | State |
| --- | --- | --- | --- |
| 1 | "start a war and see the factions expand across the map on their own" | sv_war, sv_war_place, sv_sectors (territory from the map), sv_general, sv_commander, sv_assault, **sv_expand** (resource sites, forward posts, garrisons), **sv_events** (counter-attacks, offensives, last stands) | built; expansion and events verified live (STATE 747-748) |
| 2 | "place down a faction base and watch them take control of the map, gunning down all in their way" | tw_base, sv_foreign (map and zombie-survival NPCs are enemies), sv_fort (cover, minefields), sv_drop | built |
| 3 | "see them be themselves" | sh_factions (look, voice), **sh_doctrine** (five doctrines, each read by the general, posts, forts, raiding and events), infantry kinds and Troops (sv_infantry), creature bodies (sh_arch), sv_infection, sv_banter, sv_ambience | built (STATE 749) |
| 4 | "design my own factions using all the behaviors" from "anything you have installed" | sv_providers (soldier, spawnmenu, acf), sv_faction_files, faction builder page and tw_faction_* | built; adapters wait for installed NPC packs |
| 5 | "take and deal realistic amounts of ACF damage" | sv_acf_damage, sv_infantry_at, sv_infantry_missile, sv_infantry_swep | built |
| 6 | "give them dupe packs or individual dupes ... or your own vehicles"; "recreate old ACF clan vehicles" | sv_vehicles library, Garage "Give to faction", tw_faction_vehicles, Troops.Models, livery (sv_unit_render) | built; generated chassis (ARSENAL A11) open |
| 7 | "an evolving intelligent war ... starcraft 2 and from the depths ... ever expanding arsenal and fortifications" | income from territory and posts (sv_intel), sv_arsenal (designs evolve from what killed them), sv_ledger (prices from results), sv_fort, sv_expand, **sv_emplace** (manned MG nests and mortar pits at posts), **sv_supply** (post supply carried home, cuttable), reserve and fallback in sv_general | economy, arsenal, forts, expansion, events, emplacements, supply runs built (STATE 747-751) |
| 8 | "huge wars" on a small machine | sv_farfight (markers off-screen), sv_legion, sv_governor, budgets, hold-until-change | built; 300 soldiers at 66 tick/s |
| 9 | "like the half life 2 unofficial RTS", HL2 look, "ported, not modded" | STYLE_HL2.md, cl_style, cl_warmap, cl_hud | rules written; the finish pass (phase 5) needs the owner's eyes in the client |
| 10 | watching it | tw_watch (spectator), war map, debrief, tw_trial (proving ground) | built |

### The rules that never bend

- **Physical only:** every capability is something in the world (a post is a crate on the ground, cover is dug in by a
  crew, reinforcements walk or ride from a place). No off-map magic.
- **Our engine:** every unit runs on TW's own NextBot engine; engine NPCs only as third-party spawn-menu entries.
- **About six live ACF vehicles** anywhere; wars scale with infantry. Vehicles start far apart and drive to the fight.
- **Hold until change:** behaviour latches until an input changes; only changes are computed, networked and shown.
- **Evidence, not timers:** decisions weigh measured results with decaying confidence; no arbitrary gates.
- **Backend first:** a new feature reaches the player as the war behaving differently, not as a new panel.
- **Layers:** engine and core files name no mod (`dev/tools/layers.py`); mods live behind providers.

### The open strokes, biggest first

| | Stroke | What it adds | First step |
| --- | --- | --- | --- |
| A | **The living war, rest** | vehicle convoys for big loads, escorts for supply runs a side has lost before, every applicable arm (recon, medics). Done: resource sites, forward posts and garrisons (747), war events (748), manned MG nests and mortar pits per doctrine (750), supply runs on foot (751), raiders ambushing seen supply routes (752), engine-less library dupes pasted at posts as static gun emplacements (753), posts as forward depots that spend their stock (754), a faction's own emplacements from roster rows with role static (755), SAM sites against players' aircraft and engineer crews that build and rebuild emplacements (756) | escorts: a side that lost supply runs on a route sends a fire team with the next one |
| B | **Faction depth** | Done (749): five doctrine profiles (standard, guerrilla, swarm, fortress, blitz) read by every system; (796) each doctrine buys its own army (Mix: blitz fast vehicles, fortress guns and air defence, swarm and guerrillas infantry) and a side's doctrine adapts over the war from a decaying mood of map share and exchange (losing digs in, collapsing scatters to raid, winning presses, even returns home), announced, the general following | see it live: `tw_live_report doctrine`, then a long war where one side visibly changes doctrine |
| C | **HL2, more (phase 5)** | war map, HUD, announcers, arrivals to STYLE_HL2.md | needs screenshots from the owner's client |
| D | **Generated vehicles (A11)** (scope, owner 2026-12-19: ACF support only, not a flagship feature; VEHICLE_GEN.md "Scope") | spec -> legal dupe, the chassis standard. Done (758): the generator ships (moved out of lua/tw/dev) and the foundry (sv_foundry.lua) builds each styled faction's vehicles from recipes in the library; Combine and Resistance fielded and drove their own | see stroke G |
| E | **Third-party packs** | adapters for VJ, DrGBase, LVS | needs those packs installed |
| F | **Faction vehicles (owner addendum 2026-12-01)** (ACF support only since 2026-12-19, see D) | Every faction fields vehicles in its own style from the procedural generator (A11, stroke D): a style per faction (Combine, Resistance, ...) feeds the generator's spec. With ACF installed two more clans appear, **OPFOR** and **BLUFOR**: mostly mechanized, each armed from opposite bundled dupe packs so their styles differ, their tactics read from the vehicles they hold (doctrine from arsenal). A clan's packs are bound by pack name, so a dupe added to a pack later joins that clan's arsenal | Done (757): OPFOR and BLUFOR (sv_acf_clans.lua) armed from opposite packs bound by name, doctrine `arsenal` read from their vehicles, Counter-Strike player models as troops. Next: the generator (stroke D) building vehicles in each faction's style |
| G | **A full generated arsenal (owner addendum 2026-12-01, second)** (ACF support only since 2026-12-19, see D) | "vehicles look wildly different and be extremely competent ... immediately know who is fielding what ... genuinely impressed by the style and quality of the combine and rebel vehicles"; "logistics vehicles and etc. aswell ... a fully procedurally generated arsenal with everything they may need"; HL2 flyers (helicopter, gunship, dropship) "with acf internals and actual armor ... treated like really fancy wired-in acf aircraft (but use our engine for movement so its still like the npc)". Done (758): one style per faction (schools, bias, tier, livery); (759) each faction's armour wears its own surface: Combine Citadel metal, Civil Protection riveted plate, Resistance rust; (760) faction forms give each side its own outline (Style.FORMS: Combine alien, Civil Protection bunker, Resistance scrap; silhouette distance 0.28-0.45 between sides against about 0.1 within one), every gun has its own mantlet block, thin unless armoured, with thick cheeks either side (owner addendum: "the mantlet will generally be a weak spot unless designed otherwise"), and tanks from tier 2 are gun-first (owner addendum: "at tier 2 the gun should be explicitly designed around ... abramsx, t-14 armata"): unmanned autoloaded turret round the gun, crew capsule in the hull front with the heaviest armour; (761) logistics: a `supply` class (an armoured carrier with a raised cargo box on its rear deck and a weapon station) in every styled faction's works, of a new type Logistics that bases never buy to fight | 1) the rest of the faction look: Combine glowing optics, rebel mismatched plates and stowage (seen in game once the client can join), 2) logistics: supply carriers drive post-to-HQ supply runs (more cargo than a rifleman, a moving depot on the way), then recovery and engineer classes, 3) HL2 flyers as TW air units: the NPC look on an ACF body (armour, engine, fuel, guns) flown by our engine |
| H | **Owner bug reports 2026-12-01 (in-game)**; each is tracked to an in-game confirmation in dev/docs/BUG_LEDGER.md (the source of truth for its status) | Fixed (762): AA guns hung in the air (now side pods); Combine and Rebels carried colour names and tints (now plain Combine, Rebels, a force label read from the vehicle set: Mechanized Infantry, Armoured, Airborne ...; soldiers in their own uniforms untinted); rebels fielded Combine vehicles (a base with no roster of its own fell back to every vehicle; it now reads its faction's); (763) items 9, 10, 12, 13 below, and reverse gearing for 14. Open | 1) fortifications messy and ugly, 2) vehicles take routes too narrow for them and drive badly round tight corners (worst for large vehicles), 3) visible control points and markers everywhere (the redesign hides them), 4) nobody visibly holds a weapon, 5) the capture points all sit near the Combine side, 6) soldiers stuck on verticality, walking into short walls, 7) props spawned underground, 8) turrets (emplacements) have no base: floating guns with a soldier behind, 9) turret crew can stick out of the turret top, 10) crew almost never have line of sight past the gun out in front, 11) vehicle pathing runs into walls (infantry too, a little better; with item 2), 12) gearboxes too small for the engine's torque, gear ratios need tuning, 13) mantlets can sit in front of the turret disconnected (Combine especially), 14) vehicles do not back up when they cannot depress enough to hit a target, 15) prop2mesh meshes visible floating around, 16) infantry mounting vehicles looks ridiculous, 17) exploded starfall props become error models; the debris should be the plates themselves. Done (763): 9 crew fit their roof, 10 the breech inside the turret, 12 gearbox margin and low reverse, 13 mantlets reach the turret face; 14 still needs the decision to reverse when the gun cannot depress. 18) generated vehicles must pass every check a player-built ACF vehicle does (autoloader sight and its other checks, crew, links): "extremely competent (first), and beautiful and amazing in-style (second)"; plan: a live audit that pastes each generated design and reads ACF's own hints and requirements per entity, then fix to zero, 19) vehicles and soldiers stuck on the scattered fortification props (with item 1), 20) soldiers' animations not seen from a vehicle at middle range, 21) the war is too easy against a player in a vehicle ("im just driving around killing verybody"), 22) baseplates far too heavy: aluminium, at most about 1060 kg, wheels 100 kg, 23) crew can be turned with the physgun and stay facing wrong, 24) vehicle aim is poor and does not kill even when it can aim, 25) when a war ends its fortifications are left everywhere, a mess, 26) buildings and fortifications should always join each other as real walls (the HL2 RTS's bases), not pieces scattered about. Done (765): 24 in large part: aim measured accurate (`tw_live_report gunnery`: every logged shot hit, a few units off the led point); the real fault was guns that could not reload (autoloader and its crate disabled as overlapping, breech blocked by the turret), now fixed by ACF's real round sizes, a ready cassette fed from a magazine and room behind every breech; moving-target lead not yet measured. Done (764): 22; 18 in part (`tw_live_report audit`): the hull gunners' aim (remote screens), autoloader alignment and paths; left for 18: driveshaft bends 71-83 (side boxes passed but crawled, STATE 764), and the turret motors, gyro and crates placed by fixed offsets overlap crew and guns, so they need a packing that knows the parts' sizes |


## 1. What it is, in one paragraph

Two or more **factions** fight a war over the whole map with whatever the server has installed: stock Half-Life 2
NPCs, NPC packs, vehicle mods, ACF contraptions, the players' own designs. The war engine only asks three things of
any unit (where is it, is it alive, whose is it), so almost anything can be fielded. Every fight is recorded, so the
war answers a question players care about: **whose equipment is best for its cost**. It looks and sounds like Half-Life
2 turned up: Combine Overwatch voices calling sectors, dropships and pods delivering waves, a tactical map that could be
on a Citadel wall, all with content every GMod install already has.

## 2. Where we start (measured on `41220be`)

- 105 Lua files, about 31,600 lines; 2,280 tests; a one-command gate; a headless 60 s war runner.
- **The war core is already unit-agnostic.** Territory (`sv_sectors`), regions (`sv_regions`), assaults, forts, the
  general, the commander, navigation and the menu protocol barely mention ACF. A region is a plain object with eight
  methods, which is why slices 3-6 went in without touching its users. That pattern is the model for everything below.
- **ACF is concentrated.** About a dozen files hold nearly all of it: `sv_vehicles`, `sv_paste`, `sv_acf_guards`,
  `sv_acf_compat`, `sv_dupecodec`, `sv_insert`, `sv_unit_spawn`/`_health`/`_stall`, the AT missile and SWEP files.
- **What is welded today:** "a vehicle" means an ACF dupe driven through the AIO controller, "a soldier" means
  `pb_soldier` or one HL2 class, and "a side" means a `pb_base` entity with a colour. Factions, rosters and unit kinds
  are code, not data.
- Design work already written by the owner and kept: `FACTIONS.md` (faction / unit type / vehicle class, research,
  "every doctrine parameter has a tell you can see"), `ARSENAL.md` (each side designs and evolves vehicles),
  `VEHICLE_GEN.md`, `TANK_DESIGNER.md`. Total Warfare is the frame those fit in, not a replacement for them.

## 3. The architecture: three layers and two contracts

```
 FACTIONS (data)      who fights: roster, look, voice, doctrine, economy          files anyone can write
 ------------------------------------------------------------------------------------------------------
 WAR ENGINE (kept)    map -> territory -> regions -> generals -> orders -> score   knows no mod by name
 ------------------------------------------------------------------------------------------------------
 PROVIDERS (plug-in)  what a unit physically is: hl2 npc | npc packs | acf | vehicle mods | players' builds
```

**Contract 1, the Unit.** The engine may only ask a unit for: `Pos`, `Alive`, `Side`, `Cost`, `Weight` (how much
presence it counts for) and `Kind` (foot, ground vehicle, air, static). Everything else is an optional **capability**
the provider declares, and the engine degrades gracefully without it:

| Capability | With it | Without it (the shortcut) |
| --- | --- | --- |
| `MoveTo(pos)` | units walk or drive to their orders | the wave is **delivered** near its objective and fights from there |
| `Attack(target)` / `Hold` | focus fire, discipline | the unit's own AI picks targets; hostility is set by side |
| `SetHostile(side)` | clean faction-vs-faction | fall back to engine relationship classes or a damage filter |
| `Health` | health bars, retreat, repair | alive or dead only |
| `Mount` / `Carry` | transports, mounted squads | walks |
| `Design` | can be mutated, evolved, enlisted | fielded as-is |

This table is the whole "99% with shortcuts" strategy. A mod we have never seen still fields at the bottom rung:
it spawns, it is hostile to the other faction, it holds ground by standing on it, it is priced by results.

**Contract 2, the Provider.** A provider is one file that answers: `Available()` (is the mod installed), `Catalog()`
(the things it can field, with a name, an icon and capabilities), `Spawn(entry, pos, side)` returning a Unit, and
`Remove(unit)`. Planned providers, in order of value:

1. `soldier`: **our own infantry engine** (`tw_soldier`, formerly `pb_soldier`): cheap, fully controlled, client-side
   corpses, our nav, our brains. No dependencies. **This is the default game and the only infantry in the shipped
   factions (owner addendum, 2026-11-30: "use our infantry engines, not hl2 npcs").** Stock HL2 NPC classes are not
   used for infantry; they stay reachable only as ordinary `spawnmenu` entries like any other mod's NPCs.
2. `spawnmenu`: anything in the spawn menu's NPC list (stock HL2 classes included, as third-party-style entries). One provider should cover most NPC packs, because packs add
   themselves to that list so players can spawn them **(verify: VJ Base, ZBase, DrGBase all register there, and what
   each needs for hostility: engine NPCs take `AddEntityRelationship`, NextBots do not)**.
3. `acf`: today's whole vehicle stack (paste, AIO driver, guards, autotest, missiles) moved behind the contract
   unchanged. The best-supported provider: every capability, plus `Design`.
4. (reserved: the soldier provider is entry 1.)
5. Vehicle mods with their own AI: LVS vehicles can drive and fight by themselves on a team **(verify the AI and team
   API)**; simfphys and Glide later if wanted.
6. `dupe`: any AdvDupe2 contraption as a static emplacement (turrets, bunkers, a player's base). First part built
   (STATE 753): an engine-less library dupe of mobility 'Other' is pasted at a forward post as a static unit.

Small **adapters** raise a popular mod up the capability table (a move order for VJ NPCs, a team for LVS). An adapter
is optional polish; the mod works without it.

**Factions are data.** One table per faction, loadable from a file, editable in the menu, shareable:

```lua
{ Id = "combine", Name = "Combine Overwatch", Look = "combine", Voice = "overwatch",
  Roster = { { Provider = "soldier", Entry = "rifleman", Role = "line" },
             { Provider = "soldier", Entry = "heavy",    Role = "heavy" },
             { Provider = "acf", Entry = "player:my_mbt", Role = "armor" } },
  Doctrine = "standard", UnitType = "combined" }
```

`Role` is how the general understands an entry (line, assault, heavy, armor, support, scout, air, static). Shipped
factions are HL2 in look and voice but fielded by our soldier engine (models, gear and sounds from stock HL2): Combine Overwatch, Resistance, and later hives and hordes as soldier kinds. A faction builder in the menu
lets a player tick entries from any provider, so "Combine with my tanks against the Clone Army pack" is two minutes of
clicking. `FACTIONS.md`'s unit types, tells and research attach here as fields of the faction.

## 4. Huge wars on a fixed budget

The owner's standing limits: about six live ACF vehicles is the realistic ceiling, and wars scale with infantry. NPC
count is bounded too. "Huge" therefore cannot mean "every unit is an entity all the time". Two tools:

1. **A budget, per provider, enforced by the engine** (extends today's governor and quota): live entities are a
   resource shared between factions, spent where players can see them.
2. **Two levels of simulation.** Near a player or spectator a squad is real entities fighting real fights. Far from
   everyone a squad is a marker moving along the navigation graph at its real speed, and when two markers meet the
   fight is resolved from the **measured** strengths in the equipment ledger (section 5), over a realistic time, with
   losses applied to both. Squads turn real as a player approaches and back when everyone leaves. STALKER and
   Planetside do this; it is what makes a 400-unit war possible at a 60-entity budget.

Rules that keep this honest: positions and travel times are always real, so there is no off-map magic; anything a
player can see is real; ACF vehicles and all proving-ground fights are always real; a far fight can never have an
outcome that its real version could not.

**Owner decision needed (D1):** the far-fight level is new and bends the "physical only" rule's spirit. Without it the
war is capped at the entity budget (roughly today's size). Recommendation: build it, in phase 3, after the rest works.

**Delivery of waves** (the `MoveTo` shortcut): units that cannot path on a map arrive by a visible carrier that
physically flies or drives in: dropship, headcrab canister, APC, a Resistance truck. That is both the compatibility
shortcut and an HL2 set piece. **Owner decision needed (D2):** this softens "far starts, drive to combat" for units
that cannot drive there. Recommendation: allow it only for units without `MoveTo` on this map; everything that can
travel still travels.

## 5. The proving ground: whose equipment is best

The reason to watch. Built from parts that exist (`PB.Adapt`, the brain records, `pb_enlist`, the design tally).

- **The ledger.** Every roster entry keeps a record per map and overall: fielded, lost, damage and kills weighted by
  the victim's cost, ground taken while alive. The headline number is **cost exchange**: value destroyed per value
  lost. Shown in the debrief and on a Garage page, never as live HUD clutter.
- **Prices come from results.** A new entry from an unknown mod starts at a rough price (health and observed damage),
  then the ledger moves it: something that wins more than it costs gets dearer until it does not. No hand balancing,
  and no mod needs a config file. This is also the anti-cheese rule: an overpowered unit prices itself out.
- **Trials.** A fixed, fair match for an honest comparison: same supply, mirrored start, sides swapped and replayed,
  optional single-entry duels ("my MBT against yours, ten rounds"). Always fully real. Result: a ranked table with
  how sure it is (evidence and decaying confidence, never a timer gate).
- **The ACF layer** (the "amazing" part):
  - *Enlist*: point at your contraption, it joins the library (exists).
  - *Assign*: give any library vehicle to any faction from the menu (the roster, by pack, exists in part).
  - *Designed from the player's own*: a faction takes your design as the parent and fields bounded variations of it
    (armour, ammo, gun class) that it evolves between rounds from what has been killing them. This is `ARSENAL.md`,
    with the player's vehicle as the seed.
  - *Credit*: your name on the turret, kills and losses credited to you, and the report says what killed it and from
    which side, which is the feedback a builder wants.
  - Everything ACF-specific (autotest, guards, missiles, costs from ACF's own data) stays inside the provider.

## 6. The look: Half-Life 2, more

One rule decides every choice: **if it could not appear in a Half-Life 2 screenshot, it does not ship.** Only content
GMod already includes, so there is nothing to download and it looks native on every server.

| Part | Today | Total Warfare |
| --- | --- | --- |
| War map | dark panel, tinted cells | an Overwatch tactical display: Combine interface glyphs, scan lines, sector codes spoken as they flip |
| HUD | plain markers | the HEV suit's language: amber numerals, the suit's fonts and chirps, squad status like HL2's squad icon |
| Announcer | chat lines, radio clicks | per-faction voice from stock lines: Overwatch dispatch for the Combine, radio chatter for the Resistance |
| Arrivals | units appear at the base | dropships, canisters, APCs, gunship escorts; Resistance trucks and tunnels |
| Bases and forts | concrete barriers | Combine walls, thumpers, force fields, watchtowers against scrap barricades and lambda graffiti |
| Factions | a colour | a full kit: palette, glyph, voice, arrival, fort set, music stingers |
| Menu | "PB Command" | one console in the same language; the faction builder reads like Breen's terminal |

"Lamborghini" means finish, not extra features: one type scale, one palette per faction, motion on everything that
changes (and nothing moving that has not changed, per the hold-until-change rule), sound on every state change, no
placeholder art, no default Derma showing anywhere. A written style guide (`dev/docs/STYLE_HL2.md`: palette, fonts,
sound list, do and do not, with screenshots) comes before any of it is drawn, and each phase's new UI is built to it,
so the final polish pass is small.

### 6.1 Addendum: what GTA VI teaches, and "ported, not modded"

Owner, 2026-11-30: "clearly half-life, but refined, improved ... i specifically do not want anything gmod there, it
should feel ported." Research on how GTA VI keeps being unmistakably GTA while looking new (secondary sources; the
last two lines are our inference, not sourced):

1. **Keep the signature, modernise around it.** Name the few things that make it Half-Life 2 (the HEV amber and its
   typeface, Combine cold blue and glyphs, the lambda, grit and concrete, dispatch voices) and never touch them; raise
   everything else (motion, sound, density, finish).
2. **The HUD recedes.** Show only what changed; the world carries information (hold-until-change already says this).
3. **Diegetic first.** Status lives in the suit, on the Overwatch display, on a radio, on a wall, not in floating
   rectangles.
4. **Stylise over photoreal.** One locked palette and type scale per faction beats realism.
5. **Fidelity through systems, not assets.** Reactive audio (distance, occlusion, state-driven stingers), crowds that
   behave, consistent responses, so it feels alive with stock content.
6. **Branded specific density.** Fake in-world brands and signage (Civil Protection posters, ration tickets, lambda
   graffiti), so the place has a place.
7. **One tonal identity** in music and voice, fixed per faction.
8. *(inference)* **"Ported, not modded" means one signature set on every surface:** the main menu, errors, loading,
   spawn lists, the settings panel. No Derma look, no stock spawnmenu look, no "[TW]" console tone, no GMod
   vocabulary in text a player reads (say squad, sector, dispatch; not entity, addon, convar).
9. *(inference)* Accessibility options (text size, colour-blind palettes, reduced motion, subtitles for dispatch) are
   part of the finish, not an extra.

### 6.2 Addendum: lessons from the owner's Smarter Suspension tool (2026-12)

The owner's finished tool states the same taste in concrete form; Total Warfare adopts it as the starting style guide
(`STYLE_HL2.md` in phase 1 copies and extends it):

- **Intent:** Half-Life 2, refined, nothing GMod, "like an addition shipped with the game"; GTA VI as the model (keep the
  signature, refine the execution, consistent across every system). **Show, don't tell:** a physical thing in the world
  beats a number; numbers appear only for the thing under the crosshair. **Restraint:** the idle view is almost empty.
  **Nothing drawn is decoration:** every mark sits at a real coordinate. Minimal setup, minimal ports and options.
- **One palette, fixed meaning:** HEV amber (255, 208, 64) is information; white is focus (aimed at); red is warning or
  a real stop; blue and orange are reserved for physical roles. Faction colours sit on top as identity, never replace
  these meanings.
- **One shape language:** rounded black boxes with a thin amber outline for every panel, HUD and menu alike; angular
  brackets and ticks only for marking things in the world; no stock Derma widget anywhere. Menus use solid colours, not
  translucent boxes (translucent spawn menus turn them grey).
- **Stock assets only, verified to exist:** materials `sprites/physbeam`, `effects/bluelaser1`, `models/wireframe`,
  `sprites/laserbeam`, `cable/redlaser`; sounds `common/wpn_moveselect`, `common/wpn_select`, `common/wpn_hudoff`,
  `items/suitchargeok1`, `player/suit_denydevice`; fonts: the client scheme's `HudNumbers`/`HudNumbersGlow` for digits
  (guard with `pcall(surface.SetFont, name)`), otherwise Trebuchet MS; create every font used (an unknown font throws
  every frame).
- **Motion has a job:** ease-out arrivals, brackets snapping in from a larger box (0.22 s), one soft pulse on the current
  step, a weapon-select tick when aim lands on a new target; no idle decoration.
- **Rejected, so not repeated:** invented geometry, blurry sprites and soft rings, the stock halo glow (use corner
  brackets), long fading arms, clutter on aim (reveal only the aimed thing), toggles that also switch off active
  feedback, screen-aligned bounding rectangles (use the oriented box), translucent menu boxes.
- **Recipes worth reusing:** oriented-box corner brackets clipped against the near plane; `render.DrawBeam` with width
  scaled by distance; aim-to-inspect by screen-space segment test; replace the stock crosshair via `HUDShouldDraw` with a
  convar to restore it; omit `TOOL.Information` and draw hints ourselves; a reused ring of Color objects; one HUD size
  convar scaling every element and font; clear aim state whenever the plan changes.
- **Testing:** a headless client smoke test with strict fonts (unknown font asserts) in the harness, native srcds for the
  rest, at most one launch per batch. Looks are unverified until the owner sends a screenshot from the real client.

Consequence for the plan: `STYLE_HL2.md` (phase 1) carries these as hard rules, and phase 5 adds an audit step: every
screen a player can open is checked against "could this be a screenshot of a standalone Half-Life 2 game?"

## 7. Phases

**Status (2026-12-01; section 0 is the current picture).** 0 done (layout split deferred). 1 done: faction data and files, soldier provider, no-ACF war on three maps, style guide. 2 core done: capabilities, spawnmenu provider, legion, carriers (STATE 739); faction builder done: console (STATE 744: add, remove, set, show) and the Factions menu page (STATE 745), adapters and third-party pack runs open (installed NPC packs are playermodel packs on npc_citizen; no VJ, DrGBase or LVS NPC packs are installed). 3 core done: far-fight markers and the real-entity budget; 300 soldiers held 66 tick/s on gm_flatgrass (STATE 717); markers walk the navigation graph (STATE 740); the spectator view done (STATE 746: tw_watch). 4 core done: ledger, results-driven prices, trials scoring; the debrief done (STATE 731); builder credit done (STATE 732; designed-from is the arsenal, enlisted vehicles are chassis); the arena executor done for infantry kinds (STATE 733) and vehicles, either against either (STATE 735); assign-from-menu done (STATE 734). 5 not started (needs the real client). 6: README and the extension guide written; clean-install check done (STATE 741); Workshop page text written (STATE 743), screenshots, trailer and publishing the owner's.


Each phase ends in something playable and a gate that could fail. Live runs stay at one minute, fail-fast.

| # | Phase | Delivers | Gate |
| --- | --- | --- | --- |
| 0 | **Foundation** | Rename to Total Warfare (`TW`, `tw_`, folder, addon.json) by script; split into engine / providers / factions folders; Unit and Provider contracts; ACF and `pb_soldier` moved behind them. No behaviour change. | Full gate passes; a 60 s war matches `41220be`'s; the engine folder contains no "ACF" |
| 1 | **Factions and the soldier provider** | Faction files; the `soldier` provider as default; Combine against Resistance fielded by our infantry with HL2 models, gear and voices; faction replaces "base colour" everywhere; style guide written | A war runs with ACF **not installed**, on three maps of different kinds, no errors |
| 2 | **Any mod** | `spawnmenu` provider, capability detection, carriers for units that cannot path, faction builder menu, a compatibility report ("this pack: spawns yes, moves no, hostile yes"), first adapters | Three popular third-party packs each field and fight at the bottom rung or better, untouched |
| 3 | **Scale** | Per-provider budgets; far-fight simulation; spectator view | A 300+ unit war holds the server tick budget; a far fight's result falls inside what real fights of the same forces produce |
| 4 | **Proving ground** | Ledger, result-driven prices, trials, ACF assign / designed-from / credit, debrief | Two known-unequal designs rank correctly in a trial; a deliberately overpowered entry prices itself up |
| 5 | **HL2, more** | Map, HUD, announcers, arrivals, bases and menu to the style guide; faction kits | Owner's eye in the real client: screenshots per part against the guide |
| 6 | **Release** | Workshop page, README, extension guide (write a provider, write a faction), removal of leftovers | Clean install on a bare server starts a war in one click |

Phases 0-2 are the redesign proper. Research, living bases and the arsenal evolution from `FACTIONS.md` / `ARSENAL.md`
slot in after phase 4, when factions and the ledger exist to carry them.

## 8. What we deliberately do not do (the shortcuts)

- No per-mod pathfinding. A unit either takes a destination or is delivered.
- No hand balance and no per-mod config. Prices come from results.
- No guarantee beyond the bottom rung for unknown mods; adapters are added by popularity.
- No new art, models or sounds. Stock content only.
- Aircraft and naval units wait until ground wars are solid.
- No rewrite of what works: modules move behind contracts with their tests; the 2,280 tests are the safety net.

## 9. Risks, and the spike that settles each

| Risk | Spike (before the phase that needs it) |
| --- | --- |
| NPC packs differ in how hostility is set (engine NPC, VJ, NextBot) | P1: one stock NPC, one VJ, one NextBot pack; record what makes each fight a chosen side |
| Foreign units ignore move orders | P2: measure per pack; the carrier path makes this non-blocking |
| Many engine NPCs cost too much | P1: tick cost of 20/40/80 stock NPCs fighting, against `pb_soldier` |
| Far-fight results feel fake | P3: replay far fights as real ones in the headless runner and compare |
| Result-driven prices oscillate | P4: sim with fixed true strengths; prices must settle |
| The rename breaks saves, binds and learned data | P0: migration reads `pb_` data and cvars once, then writes `tw_` |
| Scope: this is several mods' worth | Phase gates; nothing from a later phase starts before the earlier gate passes |

## 10. Decisions for the owner

| # | Decision | Recommendation |
| --- | --- | --- |
| D1 | Far fights resolved from measured strengths (section 4) | Yes, in phase 3; visible fights always real |
| D2 | Carriers deliver units that cannot path on a map | Yes, only for those units |
| D3 | Same repository renamed, or a fresh one | Same repository, renamed in phase 0: history and tests come along |
| D4 | Default game without ACF installed | Yes: our infantry engine with HL2 look is the default, ACF is the best provider, not a requirement. **Amended 2026-11-30: infantry is `tw_soldier`, never HL2 NPCs.** |
| D5 | Where the repository lives (it has no remote today) | A private GitHub repository before phase 0, so the redesign is backed up |
| D6 | Faction vehicles and ACF clans (owner addendum 2026-12-01) | Generated vehicles in each faction's style; with ACF, clans OPFOR and BLUFOR armed from opposite dupe packs bound by pack name (new dupes in a pack join its clan), mostly mechanized, tactics from their vehicles. Stroke F |
