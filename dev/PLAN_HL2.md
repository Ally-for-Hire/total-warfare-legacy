# Total Warfare beside Half-Life 2: the plan

Owner, 2026-12-05: "it is 0% similar to anything from Half-Life 2. I want this entire mod to be 100% similar to
Half-Life 2 if you put them side by side." This file is the plan for that. It was written by the overseer after
looking at the running game on the owner's screen (gm_genesis, four sides at war), not from the code alone.

Owner, later the same night, on the target: "I really want more like the Half-Life: Alyx feeling. That's what I mean
by Half-Life 2 but more." So the reference is Half-Life 2's world as Half-Life: Alyx shows it (section 2b), and the
four decisions in section 6 are answered.

## 0. The vision

`dev/VISION.md` is the page everything is built from: places, souls and the chronicle; what "alive" means and the
one-minute test; context and the unseen past; the native guest; things other people built (ACF first); the laws and
the parts. Read it before this plan. Order of work under it: Reading, Story, then sections A to G below.

## 1. The test

One rule decides every step here: **put a Total Warfare frame next to the Half-Life 2 frame it stands for; a player
should not be able to say which game added which part.** Eight frames, each with its Half-Life 2 reference:

| # | Frame | Half-Life 2 reference |
| --- | --- | --- |
| 1 | A Combine base from 1500 u and from the gate | the coast bridge and thumper outposts, the Nexus, Nova Prospekt's yards |
| 2 | A rebel base | Black Mesa East's yard, New Little Odessa, White Forest |
| 3 | A zombie nest | Ravenholm streets |
| 4 | A squad in a firefight, 10 s of it | any Overwatch squad fight on the coast or in City 17 |
| 5 | A vehicle arriving and fighting | the APC ambushes, a dropship landing, a gunship pass |
| 6 | The HUD in play | Half-Life 2's own HUD |
| 7 | The menu and the war map | the Source menus, a Combine terminal |
| 8 | Eyes shut, 30 s near a base and 30 s in a fight | the same places, by ear |

The overseer takes the frames (section 5) and marks each one "passes" or "fails, because ...". A step is done when
its frame passes, not when its code is written.

## 2. What the game looks like today (seen 2026-12-05)

| Thing | Total Warfare now | Half-Life 2 | Size of the gap |
| --- | --- | --- | --- |
| Buildings | Flat boxes 512 u wide, one tiled metal texture, three pipes on the roof. HQ, house and depot look the same. | No box buildings at all: prefabricated Combine props, and human things reused by rebels. | Total. The largest gap on screen. |
| Soldiers | Correct models. They stand in the open in groups; a side is 58 riflemen and 2 anti-tank men. | Squads of 4 to 6 with a leader, a shotgunner, grenades; they talk on the radio, use cover, die fast. | Models pass, behaviour and numbers fail. |
| Vehicles | Generated ACF tanks called "battle tank Mk II", dark hull, turret and gun. | APC, hunter-chopper, gunship, dropship, strider; rebels drive scrap. | Large, and it touches what the mod is (decision D1). |
| HUD | A Tahoma table, top left, one coloured line per side. | Yellow (255 220 0) on rounded black panels at about 30 % opacity; almost nothing on screen. | Medium; cheap to close. |
| Menu | Black and gold "instrument panel" (TWLux skin). Well made, not Half-Life 2. | Grey Source panels; in the world, teal Combine terminals. | Medium (decision D3). |
| Voice and sound | Generals' banter and war news are text only (`sv_voice.lua` and `sv_banter.lua` play no sound). Factions already carry a `Voice` field ("overwatch", "dispatch", "radio"). | Overwatch dispatch, soldier radio chatter, citizens shouting, thumpers, alarms. | Large; cheap to close, every sound is stock. |
| Words | OPFOR, BLUFOR, Azure Legion, Verdant Vanguard, "Mechanized Infantry", "Combined Arms", "battle tank Mk II". | Overwatch, Civil Protection, Resistance, sector, outpost, Nexus, cache. | Small work, large effect. |
| Screen | A dark vignette and a sharpened grade over everything. No TW file draws a screen effect, so it comes from another addon or the owner's settings. | None. | Not ours; noted so nobody hunts for it in TW. |

Defects seen while looking (handed to the live patcher, listed in `dev/STATE.md`): the TW menu cannot be closed by its
X or by Escape; a Combine tank sat in the road tunnel with "nopath"; world.json flagged 7 floating soldiers.

### 2b. What "more" means: the Alyx feeling

Half-Life: Alyx's own models and sounds are not in Garry's Mod, so the feeling has to come from what Alyx does with
the same world, using Half-Life 2 and episode content. Five traits, each one a thing a step below can build:

1. **Density at three scales.** Every place has a silhouette (the big props), a middle layer (crates, barrels,
   generators, lamps) and clutter (cables, cans, boards, papers). Half-Life 2 stops at two; Alyx always has three.
2. **The Combine grafted onto human things.** Cables and pipes run from every Combine piece into the ground and
   into the human prop beside it; barricade walls enclose and cut across what was there.
3. **Light and air.** Warm practical lamps against cold Combine light, haze, dust in the beams, glows on every
   powered thing. At night a base is a pool of light. The world carries the mood, not a screen filter.
4. **Soldiers who say what they are doing.** Alyx's Combine call out flanks, suppression and reloads, and each man
   has a role you can read from across the street: Ordinal (leader), Grunt, Charger (shotgun, rushes), Suppressor
   (heavy gun, pins).
5. **The interface lives in the world.** Information hangs in the air as a Combine hologram or sits on a terminal:
   thin clean type, teal for Combine data, orange for the player's.

### The experiment that sets the direction

`lua/tw/dev/sv_live_mock.lua` (`tw_live_mock combine|rebel <x> <y> <z>`, `tw_live_mock_clear`) stands a mock-up of
stock props on the ground. Two were stood beside the Combine side's real buildings:

- **Combine, 21 props:** `combineinnerwall001c` (the black Citadel slab, 804 u tall), `combinetower001`,
  `combine_bunker01`, two `combinebuttress`, `pipes01_cluster02a`, `combine_barricade_tall03b/04b` and `_med02a`,
  `combine_fence01a/b` as a gate, `combinethumper002`, `combine_generator01`, `combine_monitorbay`,
  `masterinterface`, `combine_mortar01a`, `combine_booth_short01a`.
- **Rebel, 29 props:** `train_boxcar`, two stacked `cargo_container01`, `coolingtank01`, a `truss03a` lookout,
  `exterior_fence002d`, `chimneypipe02a`, `windmill_blade004a`, `generator01`, drums, crates, pallets, a mattress,
  the citizen radio, sheet-metal panels.

Result: in one frame with the current boxes, both mock-ups read as Half-Life 2 at once and the boxes read as a test
map. The layouts were rough (several barricades stood edge-on, pieces overlapped), so the lesson is narrow and firm:
**the right parts at native size carry the look; the work is laying them out well.** Every model above exists on the
owner's machine and its size is in `data/tw_live/model_bounds.json` (1,216 models measured; do not measure again on a
live server, that scan froze the game).

## 3. Rules for every step

1. **Stock content only, at native size.** A Half-Life 2 prop is never scaled, stretched or retextured. If Half-Life 2
   has no prop for a thing, the thing is built from several props or not shown. (If the owner later wants real Alyx
   assets through a content pack, this is the rule to relax, and only for an optional pack.)
   *Relaxed by the owner, 2026-12-06 22:46,* for structure: "it should be used for everything! but texturing it to
   look like map extensions are ideal. The more it fits in the better." Where SProps is mounted, walls, floors and
   frames of everything TW builds (buildings and vehicles) are SProps blocks, and they may wear the map's own
   materials so a building reads as part of the map. Where SProps is not mounted, this rule stands as written. The
   rule against work-in-progress texturing still holds (`dev/docs/BUILDS_ARCHIVE.md`, owner decisions).
2. **Three schools, and every side belongs to one.** *Combine*: placed on top of the world, black-blue metal,
   vertical, symmetric, cold light. *Resistance*: human things reused and patched, low, crooked, warm light.
   *Infestation* (zombies, antlions): no buildings; debris, canisters, hills, bodies. A custom faction names its
   school; it does not get a fourth look.
3. **The world says it first, the HUD second.** Half-Life 2 tells the player things with a voice, a siren, a prop or
   a light. Each fact the HUD shows today gets a world tell before its HUD line is kept.
4. **Few and strong.** An encounter is 4 to 6 men or one machine. Frames are judged at Half-Life 2's densities.
5. **One vocabulary** (section 4, step B3).
6. The repo rules stay as they are: physics stays the simple boxes it is, one small verified step at a time,
   headless tests first, nothing spawned in bulk on a live server.

## 4. The work, in order

Order is by how much of the gap one step closes per line of code. Each step names its frame from section 1.

### A. Buildings (frames 1, 2, 3)

- **A1. Modules as data.** `sv_kits.lua` gets `K.MODULES[school][kind]`: a list of `{ model, x, y, yaw, lift, stage }`
  around the building's origin, plus a small static table of the bounds of the models it uses (copied from
  model_bounds.json, so nothing is measured at run time). `K.SKIN`, `K.Slots`, `Fit` and the stretched-prop path
  from the first attempt are removed. Test (headless): every piece lies inside the footprint plus a margin, no two
  solid-looking pieces share a centre, each stage adds pieces and removes none.
- **A2. Drawn by the client.** `tw_structure` already tells clients kind, stage, style and seed; the client stands
  the module's props as clientside models and removes them with the entity. No new server entities and no new
  net traffic. Use `file.Exists(path, "GAME")` to check a model, not `util.IsValidModel` (it answered false for
  about 1,175 of 1,215 real models on the client). The collision boxes and the door stay as they are.
- **A3. The Combine set.** HQ: slab, tower, bunker, buttresses, gate. Barracks: booths and `soldier_bed` pods.
  Depot: `combine_train02a` car or crates under a `combinecrane002`. Workshop: generator, interfaces, monitor bay.
  Every piece faces out from the base's centre; layouts are mirror-symmetric.
- **A4. The Resistance set.** HQ: boxcar, stacked containers, antenna or windmill. House: one container with a
  mattress, a stove and a lamp. Depot: pallets, crates, drums under sheet metal. Workshop: generator, truss frame,
  a car hulk. Nothing is square to anything else: each piece takes a few degrees of yaw from the seed.
- **A5. The Infestation set.** `antlionhill`, `headcrabcannister01a/b` half buried, debris piles, broken walls.
- **A6. Walls and territory.** `sv_fort.lua` cover becomes barricade props for Combine and debris, fences and
  car hulks for rebels. A held region is marked in the world: a thumper for Combine, a lambda cache for rebels.
- **A7. The third scale and the graft** (2b traits 1 and 2). Each module list ends with a clutter group picked by
  the seed, and each Combine piece gets one or two cables (the stock cable materials, drawn as beams by the client)
  to the ground or to the nearest human prop. Cables and clutter are client-only and stop being drawn far away.
- Stages grow the way the owner asked: plan (marker props only), foundation (floor pieces and the largest prop),
  walls (the silhouette), done (dressing, lights). Frame check at each stage.

### B. The frame around the game (frames 6, 7)

- **B1. HUD in Half-Life 2's scheme.** `cl_hud.lua` fonts and colours follow the game's own `ClientScheme.res`
  (read it from the mounted content; expected: Verdana text, 255 220 0 at two alphas, 0 0 0 76 rounded panels,
  red 180 0 0 for damage). The scoreboard becomes one short line per side and fades when nothing changes.
- **B2. Menu (decided: Source-grey with the Alyx finish).** Keep the layout. Panels become Source-grey and
  translucent over a blurred game, type becomes thin and clean, the accent is orange, Combine data is teal.
- **B4. Holograms in the world** (2b trait 5). A capture point and a base show their state as a teal holographic
  panel standing at the place (client-drawn, facing the viewer, readable from 1500 u). This is also dboi's "bigger
  capture point box": the box moves into the world, and the HUD copy shrinks.
- **B3. Words.** One table maps every shown name: sides (Overwatch, Civil Protection, Resistance; no OPFOR/BLUFOR
  in the default war), units ("APC", "Overwatch squad", "technical"), places ("Outpost", "Nexus", "cache",
  "sector C3"), doctrines. Nothing else changes.

### C. Voice and sound (frame 8)

- **C1. Every line gets a voice.** `TW.Voice.Lines[kind]` gains an optional stock sound per faction `Voice`:
  Overwatch dispatch and city voice for Combine and Civil Protection news, soldier radio chatter with the on/off
  click for squads, citizen shouts for rebels. Paths are checked with `file.Exists(..., "GAME")` when the table
  loads; a missing one is dropped and logged, never guessed.
- **C2. Places sound like themselves.** A Combine base hums and its thumper beats; a rebel base has a generator and
  a radio; a nest has flies and moans. One looping sound per base, client side, by distance.
- **C3. Moments.** Assault start, base lost, reinforcement: an alarm, a dispatch line, optionally a music sting.

### D. Squads that fight like Half-Life 2 (frame 4; this is also dboi's list)

- **D1. Squad shape.** 5 men. Combine: Ordinal (leader; the squad loses heart when he falls), two Grunts, a
  Charger, a Suppressor. Rebels: leader, two fighters, a medic, an RPG. Each role has its own model or skin, weapon
  and one behaviour the others lack.
- **D2. Awareness.** Idle, alert, combat. A man fires only at what he has seen; a lost target leaves a
  last-known position that the squad searches and then forgets. (The live patcher is doing the smallest version.)
- **D3. Attack slots.** At most two men of a squad fire at one target at once; the others move, flank or throw a
  grenade. This is the Half-Life 2 squad feel and it is one Budget, not a new subsystem.
- **D4. Giving ground.** Infantry avoid armour they cannot hurt and fall back when outnumbered.
- **D5. Numbers (decided).** Default 24 men a side in squads of 5, each man tougher and smarter; the old numbers
  stay as a setting.
- **D6. They say it** (2b trait 4). Every squad decision in D2 to D4 (contact, lost him, flanking, suppressing,
  grenade, falling back, man down) plays a stock voice line from the man who does it, through step C1's table.

### E. Vehicles (frame 5)

- **E1. Dress, not replace (decided: the ACF armour stays).** The generator's paint and shape schools get a Combine school
  (wedge hull, teal-grey, blue lights, no camouflage) and a Resistance school (rust, mismatched plate, scrap
  skirts). Names follow B3.
- **E2. Set pieces, one at a time.** The carrier already flies units in: it becomes a dropship in look and sound.
  Then a headcrab-canister strike for the horde, then a gunship pass as the Combine's bought fire support.
- **E3. Half-Life machines as units with ACF components (decided: "allow the other NPCs and have them act as having
  ACF components").** APC, hunter, strider, gunship, hunter-chopper and dropship for the Combine; jalopy and buggy
  technicals for rebels; an antlion guard for the hive. Each is a provider entry with a **component sheet**: armour
  in millimetres per face, and hit zones that map to components (power, ammunition, weapon, pilot or brain). An ACF
  round that hits one is resolved against the sheet the way it is against a built tank, so a penetration can kill
  the weapon, cook the ammunition or stop the machine, and the machine's own weapons deal damage through the same
  ACF path. One sheet format for every machine; no per-machine code. Unverified, read first: how ACF-3 hands damage
  to an entity it did not build, in the installed ACF-3 source (the overseer needs that folder granted), and what
  `sv_acf_damage.lua`, `sv_foreign.lua` and `sv_providers.lua` already do toward this.

### G. Light and air (2b trait 3; frames 1, 2, 3)

- **G1. Every powered thing glows.** Module pieces can carry a light: a sprite and, near the viewer, a dynamic
  light. Cold blue-white for Combine, warm yellow for rebels, sick green for infestation. Client side, capped per
  frame by distance.
- **G2. Air.** Dust in lamp beams and haze over a base, as particles near the viewer only. A full-screen grade stays
  off unless the owner turns it on; it would be a setting, never a default.

### F. Standing eyes (all frames)

- **F1. `tw_live_cl_shot`.** A dev client command that renders a view from a given position and writes a JPEG to
  `data/tw_live/shots/`. With it any overseer can take the eight frames without holding the owner's mouse.
  Unverified: whether `file.Write` accepts `.jpg` here, and whether a new client file loads on the host
  mid-session (an earlier agent found it did not). Verify both before building on them.
- **F2. The frame log.** `dev/docs/FRAMES.md`: for each frame, the date, pass or fail, and one line why.

## 5. How the overseer looks

Until F1 exists: computer use on the owner's game (he asked for this). Open the console, move the host camera with
`lua_run Entity(1):SetPos(...)` and `SetEyeAngles`, close the console, take the screenshot. Keep console lines
under 200 characters (longer ones are clamped). `r_drawviewmodel 0` gives a clean frame; put it back to 1 after.

## 6. Decisions (answered by the owner, 2026-12-05)

- **D1. Vehicles:** keep the generated ACF armour, dressed by school (E1), and also field Half-Life machines that
  behave as if built from ACF components (E3).
- **D2. Numbers:** yes. 24 a side in squads of 5 by default, the old numbers as a setting (D5).
- **D3. Menu:** Source-grey, with the Half-Life: Alyx feeling (B2, B4). The same holds for the whole mod (2b).
- **D4. Sides outside Half-Life 2:** purely optional; out of the default war, and each names a school.

Order of work with these answers: A1 to A7 (buildings), G1 (lights, with the modules), C1 and D6 (voices), B1 to B4,
D1 to D5, E1 to E3, G2, F.
