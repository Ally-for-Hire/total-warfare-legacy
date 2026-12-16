# The prototype: the whole idea at once, built in parallel

Owner, 2026-12-06 18:48: "I need to get to the prototyping phase and feel the entire new idea at once." This page
reorders the vision queue (`dev/STATE.md` "## Now", V2-V9) for that goal. It keeps every rule in `CLAUDE.md` and
`dev/VISION.md`; it changes only the order and who does what at the same time.

## 1. What the prototype is

One map, one battle started with "Start a battle", every Part of `dev/VISION.md` present at its thinnest visible
version. The one-minute test passes from any spot near the fighting, and the eight frames of `dev/PLAN_HL2.md` are
taken once. Depth comes after, lane by lane, behind a prototype that already plays.

| Part | Thinnest version that a player can feel |
| --- | --- |
| Reading | Each side's settlement stands in or against a real building of the map (V2). |
| Story | At the start each force has an origin and a purpose, spoken once on the radio (V3). Two or three marks of a past that was really run at coarse grain: a ruin, a wreck, a grave (V4, short run). |
| Souls | Squad leaders and vehicle commanders have names and natures; the radio names them; a named death is written to the chronicle and the soul returns on the next map (V5 + ACF step 1). |
| Place + Look | HQ and depot of each school (Combine, Resistance, Infestation) built from stock props, with lights (A1-A5, G1). |
| Voice | Every news line and every squad decision is heard: dispatch, radio chatter, citizen shouts, base hum (C1, C2, D6). |
| Mind | Squads of 5 with roles; seen-before-shot; last-known position; at most two men firing at one target (D1-D3). |
| Body + Things | Three vehicles that look built by a player with GMod's tools (section 1b): a technical, an armoured truck, a tank in plates; TW's own body sheet and GMod physics underneath on a bare install (section 1c), ACF's engines, guns and armour when the ACF module is there; the commander a soul. |
| Frame | HUD in Half-Life 2's scheme, one capture point shown as a teal hologram, the menu closes (B1, B4, open defect). |

Map: rp_city17_build210 (real buildings, Half-Life 2 dress, already read and looked at). Second map gm_genesis
(few buildings: the built-structure path). Note: the Workshop maps are mounted, not subscribed, so they need
`tw_live_ugc 150899249` after each game restart unless the owner subscribes.

## 1b. Vehicles are the goal (owner, 2026-12-06 18:52)

"I really want vehicles and stuff ... it's really important to me that we have fully functional and 100% gmod/hl2 like
the old builds people made back in the day. That's the goal honestly." Asked to clarify, he answered:

- **Look:** "they should look different than they physically are ... but they should look like a person made them with
  building tools. And that means it can be anything. A truck. A car. An aircraft. A technical. Anything. Done within
  gmod." The current drawn shell (a smooth generated hull over a hidden baseplate) is replaced by this look.
- **ACF:** engines, guns and armour, the old ACF way. The physics under the look stays ACF (baseplate, engine, gearbox,
  wheels, crew, ammunition), so `dev/docs/VEHICLE_GEN_2.md` phase 1 (competence, inside-out) is unchanged.
- This widens VEHICLE_GEN_2 decision D5 ("only base acf stuff") to base GMod, Half-Life 2 and ACF content, and D4 ("all")
  now names trucks, cars, technicals and aircraft explicitly.

**One mechanism, the Builder**, learned from the owner's AdvDupe2 archive (`dev/docs/BUILDS_ARCHIVE.md`: 150 dupes
from 2017 to 2026, 16,118 props). People built in three layers, in this order, and the Builder does the same:

```
1. Function   the ACF vehicle as VEHICLE_GEN_2 phase 1 places it (baseplate, engine, gearbox, fuel, ammunition,
              crew, guns, wheels). Physical. Unchanged.
2. Shell      cover the vehicle's outline with the plates builders used (SProps rectangles, thin plates, cuboids,
              triangles where SProps is mounted; PHX plates and Half-Life 2 props where not, nothing from SProps),
              45-degree steps where a face allows, free angles on slopes. Plain finish by default; a group of plates
              gets one of the archive's materials (building_template010a, plasterwall040c, metalladder003 ...) only
              if the whole group takes it cleanly and reads finished (owner, 22:44: no work-in-progress texturing).
3. Details    Half-Life 2 props as the archive uses them: vents on the engine deck, ammunition boxes, bins and cans low
              by the wheels, lights, vision blocks and bins on the turret top, grips by hatches, exhausts low at the
              engine end, cables from the gun.
Tables for 2 and 3 are mined from the archive with dev/tools/ad2read.py, not written by hand.
Gates: every part shown is there and works there (dev/VISION.md "Quality": an engine deck over the engine, tyres on
the wheels, no greeble that reads as a gun or a hatch that is not one); every prop inside the shell plus a margin; most of each face covered; prop count within the tier's budget
(the archive's builds carry about 50 to 250 props); same seed, same look; drawn by the client only.
```

The client draws the props parented to the real entities, so tyres turn with the real wheels and a turret's plates
turn with the turret. Physics, armour and damage are untouched; the look only has to represent what is underneath
(VEHICLE_GEN_2 D1).

Prototype vehicles: a Resistance technical (a wheeled ACF chassis under a plate frame, car seats, tyres, sheet metal,
a gun on the back), a Combine armoured truck, and today's tank re-dressed in plates. Aircraft come after the
prototype (VEHICLE_GEN_2 phase 5; TW refuses aircraft today).

Unverified, first steps of the Builder lane: SProps and PHX sizes are not in `data/tw_live/model_bounds.json` (it holds
1,216 Half-Life 2 props); measure the palette's models once on a swarm server, never on the live game. SProps is a
Workshop pack (mounted on the owner's PC, `tw_live_content`): used when mounted, never assumed (owner, 22:44). Check how
`sv_look.lua` and `sv_dress.lua` draw today before replacing them.

## 1c. No dependencies (owner, 2026-12-06 22:51)

"Make acf optional. Let's go all in on this vision that requires no dependencies but has optional modules." This
supersedes the 18:52 answer that ACF does engines, guns and armour: it does, **when the ACF module is installed**. The
prototype must play on a bare Garry's Mod first; ACF, SProps and the rest make it deeper when present.

What that needs and does not exist yet (today every TW vehicle is driven through ACF's All-In-One controller,
`dev/docs/DEPENDENCIES.md`):

```
Body   one body sheet for everything (armour per face; vitals: crew, engine, fuel, ammunition, weapons), resolved by
       TW's own rules on a bare install (GMod bullets, util.BlastDamage, armour as a number per face); the ACF module
       fills the same sheet from ACF's real entities and lets ACF do the damage. PLAN_HL2 E3's component sheets
       for Half-Life 2 machines are this sheet.
Drive  a bare-GMod chassis: physics props, wheels on constraints driven by torque, steered by TW's own driver;
       Half-Life 2's own drivables (jeep, airboat, jalopy) used through their seats. The ACF module swaps in ACF's
       engine, gearbox and controller.
Look   unchanged: the Builder (SProps when mounted, PHX and Half-Life 2 props when not).
```

Unverified, first steps: how wheels on GMod constraints behave under an AI driver at war speeds and on slopes (one
chassis on gm_construct before building on it); which TW files still assume ACF (start from DEPENDENCIES.md, which is
out of date: it predates the rename to TW).

## 1d. MAYHEM: every Half-Life 2 NPC, in the base version (owner, 2026-12-06 22:54)

"I want to incorporate all half life npcs into the base version. Every available one. I want MAYHEM. And I want to
focus on optimizing that!"

**How:** the way TW already makes creatures cheap. `lua/tw/sh_arch.lua` puts each Half-Life 2 creature on TW's own
lightweight body (`entities/tw_soldier.lua`): a data row (model, hull, speeds, attack, senses, animations, sounds), no
engine schedules, squad slots or relationship table. Eleven exist (Combine, metrocops and rebels as soldiers; zombie,
fast zombie, poison zombie, zombine, headcrab, hunter, vortigaunt, antlion, antlion worker, antlion guard). The rest
become rows too, each shown only where its model is mounted (native guest):

| Kind | Still to add | New body behaviour it needs |
| --- | --- | --- |
| Ground | fast and poison headcrabs, zombie torsos, Combine elite, shotgunner, prison guard, stalker (Episode One) | none beyond today's rows (variants) |
| Static | barnacle, floor turret, ceiling turret, Combine sniper, rollermine | rooted (barnacle, turrets, sniper), rolling (rollermine) |
| Air | manhack, city scanner, claw scanner, gunship, helicopter, dropship | flight: hover and path in 3D |
| Giants | strider | a tall walker; its body is the E3 component sheet (section 1c) |

Engine NPCs that a map or another mod places stay foreign fighters (`sv_foreign.lua`), used as their makers meant.

**Identity from Half-Life 2, behaviour far beyond it** (owner, 22:56: "I want them MUCH better than half life 2 ...
It's 2026"; VISION "Quality"). Each row keeps what a player predicts: what it is, what it can do, what hurts it, how
it gives itself away (an antlion burrows and fears thumpers, a zombie is slow and its headcrab survives it, a
strider's cannon charges before it fires). Everything else is raised: it hears and remembers, uses cover and the
map's shape (the Reading), works with its kind (antlions surround, zombies pile through a gap, manhacks swarm,
hunters cover a strider), retreats and comes back, and moves like a living thing. A row is done when it passes two
checks on gm_construct: side by side with the engine NPC it keeps that identity (the same counters work), and in the
same fight it does visibly better (the bench counts what it achieves: kills, survival, ground taken).

**Optimizing MAYHEM:** the design is `dev/docs/MAYHEM_PERF.md` (owner, 22:58: research the most optimized
abstraction): every fighter is a row of numbers; an entity is only a view of a row, made where a human could notice
(tiers Body, Drawn, Abstract), with shared flow fields, a neighbour grid and allocation-free hot paths. The first
measurements it needs:

```
1. Ceiling   a swarm bench (dev/tools/swarm.py) ramps a mixed horde 100 -> 1000 bodies on gm_construct and
             rp_city17_build210: server ms per tick, per-body cost by kind, client FPS, garbage per second.
2. Levers    cut the biggest measured cost first. Known candidates from tonight and the ledger:
             - garbage per body (the 44 ms collector step lands in whatever runs; allocation sets how often)
             - target scans by grid instead of by list (sv_grid.lua) so cost grows with neighbours, not with all
             - think and animation only when watched (exists: PB.SoldierWatched), staggered
             - corpses client-side and capped (exists)
             - fights nobody watches resolved without bodies (exists: sv_farfight.lua, sv_legion.lua)
3. Target    the owner's PC as host: 66 server ticks a second and 60 FPS with the largest horde that holds both;
             report the number, then raise it.
```

Unverified: flight on a NextBot (a NextBot locomotion is ground-based; the air rows may need their own small body);
the 300-soldiers figure in `dev/docs/TOTAL_WARFARE.md` is from a headless bench, not a watched game.

## 2. Why it can be parallel

The Parts meet only at five small contracts. Fix them first and every lane can work against stubs:

| Contract | Shape (Lua tables, frozen in wave 0) | Made by | Read by |
| --- | --- | --- | --- |
| Reading | `R.Spot` result and `R.Tally` (exist) | L1 | L1, L2 |
| Premise | `{ Seed, Forces = { [side] = { Origin, Purpose = { Verb, Place }, School } } }` | L2 | L1, L3, L5 |
| Soul and event | Soul `{ Id, Name, Nature, Strength, Deeds }`; event `{ T, Kind, Who, Whom, With, Where, Cost }` | L3 | L2, L5, L7 |
| Say | `TW.Voice.Say(speaker, kind, ctx)`: picks a stock sound by the faction's `Voice` and a text line | L5 | L2, L3, L6 |
| School | `"combine" \| "resistance" \| "infestation"` per faction (from today's Look) | L0 | L4, L5, L7 |

## 3. The lanes

Each lane owns its files and nothing else. Files several lanes need (`lua/autorun/tw_total_warfare.lua`,
`lua/tw/sh_config.lua`, `dev/STATE.md`) are edited only by the integrator (L0); a lane writes its results and requests
to `dev/lanes/<lane>.md`. Each lane follows the loop in `CLAUDE.md` (one step, its check, its output pasted).

| Lane | Prototype slice | Owns | Builds on |
| --- | --- | --- | --- |
| L0 Integrator (overseer) | Wave 0 contracts and stubs; C0 rename; merging; live reloads; frames; the PERF collector item | loader, sh_config, STATE, `dev/lanes/` | |
| L1 Place | V2: the reading in the loader (budgeted, reused trace tables); colony sites scored by reading; native side settles in a building; fix "buildings placed over soldiers" | sv_reading, sv_placer, sv_colony*, sv_ways* | sv_reading (done) |
| L2 Story | V3 premise from seed + reading tally; V4 short coarse past; marks stamped through the existing memory and ruins API; premise line said once | new sv_story*.lua | sv_memory, sv_memory_ruins, sv_campaign (read, call) |
| L3 Souls | V5 persisted souls for leaders and commanders; one event format for every death (ACF step 1); chronicle lines name souls; commander = soul (ACF step 2) | new sv_souls*.lua, sv_acf_memory, cl_chronicle | sv_general, sv_campaign, sh_memory |
| L4 Look | A1-A5 modules as data, drawn by the client, their walls and frames made by the Builder from SProps in the map's own materials where SProps is mounted (owner, 22:46; PLAN_HL2 rule 1 relaxed); G1 lights; E1 vehicle dress by school | sh_kits (after C0), entities/tw_structure, sv_dress*, sv_style | model_bounds.json (never measure live) |
| L5 Voice + frame | C1 sound per line, C2 base sounds, `TW.Voice.Say`; B1 HUD scheme; B4 one hologram; menu close defect | sv_voice, sv_banter, cl_hud, cl_menu*, cl_style, new cl_holo | |
| L6 Squads | D1 shape and roles, D2 awareness and last-known position (design in STATE), D3 attack slots; each decision calls `Say` | sv_infantry_brain, sv_infantry*, entities/tw_soldier | |
| L7 Machines (after the prototype) | E3 component sheet format + the APC; read first how `ACF.Check` sorts an NPC | sv_acf_damage, sv_foreign, sv_providers | installed ACF-3 source (grant needed) |
| Veh1 Builder | The Builder above: mine the archive (all of it, not the sample) into palette and placement tables; measure the palette on a swarm server; `Build`; tests | new sh_builder.lua, dev/tests/builder_test.lua, dev/tools/ad2read.py | BUILDS_ARCHIVE.md, VEHICLE_GEN_2 5.6 shell |
| Veh2 Built look | The client draws the Builder's props on vehicles, parented to the real entities, by distance; replaces the shell draw path | new cl_built.lua; sv_look, sv_dress (draw path only) | Veh1 |
| Veh3 Kinds | Truck, car and technical class sheets through phase 1 competence (ACF engine, gearbox, wheels, guns, crew); coordinate with the vehicle generator v2 session, which owns sv_pack, sv_toolkit, sv_designer, sv_form | class sheets | VEHICLE_GEN_2 phases 1 and 3 |
| Veh5 Bare body + drive | Section 1c: the one body sheet, TW's own damage rules, a bare-GMod chassis and driver, Half-Life 2 drivables through their seats; the ACF files become the module that fills the sheet | new sh_body.lua, sv_drive_gmod.lua; sv_acf_* behind the module | DEPENDENCIES.md, PLAN_HL2 E3 |
| L8 Bestiary | Section 1d: every Half-Life 2 NPC as an archetype row; rooted, rolling and flying bodies; side-by-side checks against the engine NPCs | sh_arch.lua, entities/tw_soldier.lua (body behaviours) | sv_foreign.lua |
| P Mayhem perf | Section 1d and `dev/docs/MAYHEM_PERF.md`: the swarm ramp bench, the allocation pass, rows and tiers, flow fields, tier fitting; owns the PERF collector item | dev/tools/swarm.py bench, sv_grid.lua, the levers it proves | STATE open items |
| Veh4 Use | Drive and fight the new kinds: wheeled steering on light chassis, a gunner on the technical's gun | sv_unit_drive, sv_unit_tactics | Veh3 |

Conflict watch: L6 and L5 meet at `Say` only; L3 and L7 meet at the event format only; L1 and L4 meet at the
building's footprint (L4 draws inside what L1 places, never moves it).

## 4. Waves

- **Wave 0, integrator alone (short):** freeze the five contracts as stub files that load and do nothing harmful
  (`Say` prints text, a premise stub returns a fixed premise, a soul stub names "Unknown"); C0 rename; run the whole
  suite and the guard on the PC (owed from V1); open `dev/lanes/L1..L7.md`.
- **Wave 1, seven lanes at once:** each lane delivers its prototype slice with headless tests and a swarm run on
  rp_city17_build210 and gm_genesis. Nothing reaches the live game in this wave.
- **Wave 2, integration:** L0 merges lane by lane in dependency order (L5 Say, L3 souls, L2 story, L1 place, L4
  look, L6 squads, L7 machines), reloads live after each, reads report.json, puts a lane back if it errors or slows
  the tick. Then the eight frames and the one-minute test on both maps.
- **Wave 3, the owner plays the prototype.** His notes become each lane's next steps (the rest of V6-V9 and
  `dev/PLAN_ACF.md` 3-7).

The critical path is wave 0 plus the slowest lane. Vehicles are the goal and the longest chain (Veh5 -> Veh3 -> Veh4, Veh1 -> Veh2),
so Veh5 (no vehicle runs without ACF today) and Veh1 start first in wave 1, then L6 (squad behaviour) and L4 (buildings). L7 (Half-Life machines) waits until
after the prototype. Integration order in wave 2 puts the vehicle lanes right after L5 Say.

## 5. Where the lanes run

The lanes need a shell, LuaJIT, the test suite and the swarm, which are on the owner's PC. Best: one Claude Code
session per lane (fourteen lanes: L1-L8, P and Veh1-Veh5; with fewer sessions, the vehicle lanes go first) on the PC, each in its own git worktree (`git worktree add ../tw_L4 -b lane/L4`), so no lane's save
ever reaches the running game; the integrator merges the branches. Fallback (no PC shell): the overseer stages the
repo into its cloud workspace and runs lanes there with LuaJIT (lupa), headless tests only, no swarm; slower to
prove, and every live check waits for wave 2.
