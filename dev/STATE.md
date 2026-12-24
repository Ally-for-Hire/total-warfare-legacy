# State

The live ledger, condensed. The full history (every row 1-797, the 2026-11-19 playtest catalogue, phases 0-1,
research notes and the big-features table) is kept verbatim in `dev/docs/ledger/STATE_ARCHIVE_2026-12-01.md`; rows are
cited by number from it. If this file and reality disagree, fix this file first.

## Now

- [ ] BUILDER (2026-12-14) Owner: a new builder that knows physics and the parts catalogue and no shapes. Built beside the old
      generator: lua/tw/sv_builder{,_need,_pack,_shell}.lua (~720 lines). Input: role, threat, budget, terrain. Setting
      `tw_builder` (default 0 = old, 1 = new; in sv_foundry; applies to vehicles created next; live in the addon). Covers tank,
      IFV, APC and the Rival's gun and missile hunters; spg, aa, supply still come from the old generator. Reuses
      Chassis.Dupe and the slab writer (the ACF wire format was not worth rewriting); uses no Spec, Plates, Style or Layout.
      Measured headless, tier 2, old -> new (tonnes | ents | build ms | front/side/rear mm | turret deg/s | km/h; all climb 15 deg):
      tank 57.2/40.2 | 28/27 | 61337/467 | 442-220-33 / 448-116-100 | 24/70 | 31/56 (old tank from one earlier run; two repeats were refused a paste)
      ifv 34.5/10.1 | 35/32 | 481/373 | 182-45-30 / 94-24-15 | 50/85 | 45/56 (gun: 30 mm, 77 pen / 24 mm, 104 pen)
      apc 26.4/7.6 | 34/31 | 476/254 | 105-45-30 / 16-15-15 | 203/91 | 52/48
      hunter gun, asked for 400 mm front: 42.5/40.2 | 35/27 | 1382/345 | 211-45-132 / 448-116-100 | 49/70 | 50/56 (old has
      a turret motor ACF disables for overlap)
      hunter missile: 34.5/11.0 | 38/35 | 584/348 | 182-45-30 / 95-24-15 | 50/85 | 44/53; both fire their missiles
      Vital parts open to rays (the `--contain-bench` check, guns' breech included), all library classes, old -> new:
      tank 0/0 %, ifv 3.5/0.12, apc 1.0/0.05, hunter gun 0/0, hunter missile 6.1/0.12. What is left is gun breech rays.
      The missile launcher is not one of the counted parts and stays outside the armour; its crate is inside. The hull roof is whole (turret crew legs pass through the plate).
      Assumptions: threat = mm of penetration the front must stop; budgets tank 45 t, ifv 28, apc 18 (only armour margin
      above the threat is trimmed to meet them); spare budget buys toward the threat one tier up, gun first then armour (tanks
      105 mm, 405 pen before / 119 mm, 554 pen; the IFV stops there at 10 of 28 t); terrain 15 deg and 40 km/h; missile hunter's gun sized for its class.
      Default left at 0: the new one wins these numbers, but war behaviour, driving under a player and the client look are
      unverified, IFV and APC armour is far thinner than today's. Judge, then `tw_builder 1`.
      Suite (check.py --internal) is NOT green: chassis pin (48 recipes of the old generator), regression guard and naming
      (none in builder files), static scan TW_Bare/TW_Flag (sh_bare.lua), layers now PASSES (the four sv_builder files were added to
      the ACF list in dev/tools/layers.py). REFERENCE.md was regenerated (again whenever code moves). Tests: dev/tests/builder_test.lua (luajit, from the
      addon root), dev/tools/builder_bench.py --slot N.
      Retiring old code, in this order, none deleted yet: (1) unused by the game: sv_vehgen, sv_vehgen_geom, sv_vehgen_pack,
      sv_tankgen, sv_running_gear (dev tools, tests and layers.py still load them); (2) the unused requirements path
      sv_concept{,_form,_parts,_vehicle}, sv_score, sv_mission, sv_arrange, sv_loft, sv_views, sv_support{,_air},
      sv_detail{,_kinds,_air} (first remove Foundry's DESIGNED branch and the autorun load entries); (3) once tw_builder
      defaults to 1: sv_pack, sv_designer, sv_counter, Foundry.DupeV2 and Prebuild (the concept files use Pack and Designer,
      so after 2); (4) dress: sv_dress{,_form,_skin,_wear}, sv_look (Foundry's DressV1/Prebuild; dress_wear uses Kit);
      (5) once spg, aa and supply are built by the new builder: sv_style, sv_layout, sv_plates, sv_kit (sv_chassis uses
      Kit.Depression/Traverse, sh_marks uses Kit and Slabs), Slabs.Build, Chassis.Spec, sv_form. Keep: the Chassis.Dupe and
      slab writers, sv_toolkit, sv_rounds*, sv_fit*, sv_foundry, sv_seats; sv_kits* are structure kits, not vehicle code.
- [ ] BARE (2026-12-13) Owner: "move 100% of vehicle generation from looks to function"; "the rival shouldn't attempt to
      decorate at all! ... no material or color, and a flag flying above". Removed from every generated vehicle (v1, v2,
      concept; all end in Chassis.Dupe): the dress shell and kit (sent_prop2mesh looks), PaintPlates/paints, markings,
      the barrel look, wheel and track paint, and the armour's alpha-0 colour mod. Added: lua/tw/sh_bare.lua. The armour
      (starfall_prop) carries dupe modifier tw_bare and the client draws it in models/debug/debugwhite, the one plain
      material. The baseplate carries tw_flag; Units.Create sets NW2Entity TW_FlagBase, and the client draws a 190 u pole
      and a two-sided 56x34 cloth in the base's colour (no entity, no collision, no ACF). No setting brings looks back.
      Chassis.Dupe(spec, armourSpecs, missiles): the third argument is for the Rival thread's racks.
      Verified, headless bench (selftest --bare-bench, gm_flatgrass; tank/ifv/apc seed 40961, rival = tank Threat 300):
        before: ents 38/38/37/38, looks 3 each, armour shown 0, flag no, build 663/406/450/666 ms
        after:  ents 35/35/34/35, looks 0, armour shown 8/7/5/8, flag yes, build 242/55/31/172 ms
        paste wall 171/281/187/321 -> 260/491/379/352 ms (one sample each, async; worst tick 7.6/12.1/9.6/7.2 ->
        7.3/8.5/9.7/6.1 ms). Rise unexplained, unverified whether it is noise.
        faces (13x9 rays to crew/ammo, median mm) front/side/rear: tank 205/45/30 -> 201/45/30, ifv 182 -> 182,
        apc 304 -> 303, rival 205 -> 201. Cause: sent_prop2mesh is SOLID_VPHYSICS (prop2mesh init.lua:159), so the
        old looks' cubes were counted as ACF armour on some rays. The designed armour is unchanged: all 48 chassis-pin
        recipes are byte-identical before/after with looks, colour, tw_bare and tw_flag taken out of both.
      Tests: run_tests 25025 passed, 3 failed (was 25028/2): the two atlas fails (older), chassis pin (Questions).
      shell_fit_test drops its two drawn-shell checks (turret strike, turret sunk): with no shell, nothing is drawn.
      GLuaTest (--timeout 800; the default 400 s gave no results twice): 30/34. Failing: vehicle_v2 "Today's tank against
      its twin" (Timeout, then expect nil; failing before, see 2026-12-12 31/34) and Structure trace + route (the trace hit
      a starfall_prop: likely the timed-out trial's tanks still on the shared TWTest.Spot(); unverified).
      dev/tools/layers.py: sh_bare in the vehicle layer.
      Fixed on the way: Foundry.DupeV2's log used table.Count (missing headless); it now uses #dupe.Entities.
      Correction (2026-12-14, Rival thread, Ally: "war tanks look like primitives"): setting ent.Material drew the
      armour as wireframe (18 of 18 plates). The Rival thread changed sh_bare.lua to draw it solid (client probe 11 of
      11 solid) and added dev/tests/bare_test.lua. Re-read sh_bare.lua before BARE-2.
      Then (Ally: stock look, no material or colour of their own, track included): sh_bare.lua draws armour in
      hunter/myplastic, not debugwhite; sv_chassis.lua no longer makes ACF parts transparent (only the sphere wheels
      stay undrawn) and whitens the track (Chassis.StockTrack); dev/tests/stock_test.lua. Keep both in BARE-2.
      Not verified (needs Ally's client): debugwhite shading on starfall meshes (normals), the flag drawing and its
      colour, unpainted wheels/track, and the hot reload into the running game.
- [ ] BARE-2 Retire the dress subsystem, now unused by any vehicle: sv_dress*.lua, sv_dress_wear.lua, Look.Parts/
      DupeEntity/PaintPlates/Paints, Kit.Bodies, vehicle Marks, Foundry.DressV1; dev tools render_v2, render_tanks,
      vehicle_scorecard, probe_chassis*, probe_vdress, probe_vehiclebait, sv_showroom; tests foundry_test DressV1,
      track_clip_test, run_tests.lua Look sections. Split it if the diff passes ~150 lines.
- [ ] CONTAIN (2026-12-14, relayed by the coordinator) Ally: "the ammo is ticking out the side, infact all current vehicles
      have various parts completely able to be taken out without meeting any resistence". Rule: every vital part inside
      armour from every direction. **Check:** `swarm.py --contain-bench` (probe Job.contain_bench): every generated
      library vehicle plus both Rival hunters; 7 points a part x 48 directions; a ray that meets the part before any
      starfall_prop counts as exposed. A gun's breech is the rear 30% of its body. **Roots (each read in source):**
      (1) Chassis.Armament / Coax placed the coax belt box and a weapon station's belt box by the gun alone, never
      against the turret's walls, roof or front; (2) Fit.Settle moved a crate up to 9 u to clear another part with no
      look at the armour (pushed boxes through the roof); (3) Coax set the MG's side offset by its box's width, so on a
      narrow front (combine, opfor arrow) the MG's receiver stood out of the turret's side. **Change:** Chassis.Inside /
      Housed (a box inside the turret's sections less ROOF_ARMOUR, behind BREECH_IN; else back along the turret and
      down by up to 8 u); belt boxes take fewer rounds abreast in a narrow turret; Fit.Settle(dupe, keep), and
      Chassis.Dupe keeps a housed box housed; the coax gun's breech (its model hull, sv_fit_table) is housed by moving it
      back (its muzzle stays BARREL_START past the front: ACF BarrelCheck starts the shot at the first entity outside the
      vehicle, acf_gun/init.lua:798, so it still fires out) or in beside the gun. No armour, weight or price changed;
      a belt box in a narrow turret holds fewer rounds abreast (same count of rows). Test: dev/tests/contain_test.lua
      (5 styles x 5 classes x 4 seeds, positions read from the finished dupe; controls: pre-fix 91/100 boxes out, old
      Settle 13/100, step-2 coax 40/40 breeches out; fixed 0/100 and 0/40).
      **Bench, gen 1, 71 vehicles (runs contain-diag, contain-after4):** exposed share of all rays 2.4% -> 0.3%;
      ammo by vehicle before: IFVs 20-27%, combine supply 37%, rival:missile 20%, tanks 9-13%; after: 0% on every
      generated vehicle. Gun (coax) combine tank 18% -> 0, opfor tank 10% -> 0, combine IFV 17% -> 1%.
      Gen-2 "before" (contain-before) was 1.8% with the v2 prebuild unfinished. **Rival:** the reload crate (59% of its
      rays) was moved by the Rival thread into a 6-plate RHA bin on the ring (AddMissiles, MissileBin): 199/336 -> 0/336
      rays by their own --contain-bench run (reported; not rerun here). Still outside by design: the laser computer
      over the roof and the two missiles on the rack. **Left:** main-gun breeches, row CONTAIN-2.
      Gates: `run_tests` 25138 passed, 1 failed (`chassis pin`, row BARE); regression guard clean on the changed files.
      **Unverified:** Ally's client (looks of moved coax guns and boxes, the hot reload), gen-2 bench after.
- [x] CONTAIN-2 (2026-12-15, Ally via coordinator) Main-gun breech inside the turret's armour. **Root:** the gun's
      origin was pinned BREECH_IN behind the turret front at 0.46 of the turret's full height, and nothing read how tall
      the turret is at the breech. On raked fronts (combine IFV/AA, opfor IFV) the roof falls nearly to the floor there
      (combine IFV: 1.9 over the floor at the front), so the 13 in tall body stood out. Lowering the mount or capping the
      pivot could not fit it there and would part the bore from the drawn barrel; raising the roof changes armour and price.
      **Change (sv_chassis.lua):** `BreechHoused` houses the main gun's breech (rear 30% of its model hull, never past its
      origin) with the same `Inside` as crates and coax: straight back along the bore (trunnion, drawn barrel, mantlet and
      plates unchanged), lowered only where no place back holds (HOUSE_DROP). `Inside` also samples every section break
      inside a box (exact for the straight turret between breaks; caught 0.1-0.4 in pokes the 1 in steps missed). Coax:
      its muzzle limit is the turret face at its own place across (`Face`), not the nose tip (a pointed nose left the coax
      no room: 15-18 in out on combine tank seeds). Bench probe: a ray that meets a gun's barrel passes it and is judged
      at the breech (the opfor AA's 4-6% and supply's 1% were the barrel, which may leave the turret).
      **Moved** (300-vehicle test set): 108 main guns back (combine IFV 13-22 in, AA 17-21, blufor IFV 11-12, resistance
      tank 6-11, opfor IFV 4-9, combine tank 4-5, others 1-2), 3 combine AA also 1 in down; tank loaders and cassettes
      follow the gun. Unchanged: round length, rounds, crates' sizes, magazines, hull racks, trunnion, depression and
      elevation (no gun loses range), part overlaps 0 before and after (Fit.Overlaps, 100 dupes).
      **Numbers** (--contain-bench, gen 1, corrected probe; each run fields new random designs, Foundry.Salt):
      before `contain2-before` main gun combine AA 18-20%, combine IFV 1-5%, all 0.1%; after `contain2-final` main gun
      0% on all 71 and both Rival hunters, ammo 0% except combine AA Mk II's belt box 3/336 rays (before run: 6/336 on
      its combine AA), all 0.0%. contain_test: 12 seeds (4 near, 8 spread), 300 vehicles: main breeches 30 of 100 out
      before, 0 of 300 after; boxes 0; coax 0 of 120; new coax-muzzle check (planted fault: 119 caught).
      Gates: run_tests 25154 passed, 1 failed (chassis pin, row BARE); regression guard PASS on the changed files;
      check.py --internal: compile, chaos (0 escaped), net smoke, bench smoke, static scan, layers PASS; its guard and
      naming failures are other threads' files (contain_test's 17 names renamed by rename_locals.py).
      **Not fixed, pre-existing:** at full depression 36 of 100 guns' tilted breech reaches into the roof's 2 in margin
      (58 of 100 clear before, 64 after; BreechDepression assumes a flat roof and a guessed breech length; fixing it
      costs depression or roof height: owner's call). Crew: single rays from overhead (1-3 of 336) on several classes,
      also in after4; the combine AA belt box above. **Unverified:** Ally's client (looks unchanged by design; the hot
      reload: the game was closed, the change loads at next start), gen-2 bench.

- [ ] RIVAL-READ (2026-12-13) Owner playtest: "the intel text is a bit obstructive of vehicle cameras, and the armor
      analysis ... severely understates the strength of the player contraption". Two causes, two fixes.
      Armour: TW.Matchup.RayArmour stopped after 3 parts within 80 u (trim and fenders), and ACF.GetConvexHits returns the
      far wall too, so a hollow hull read both walls and a stacked one read its outer skin. New TW.Matchup.Through walks
      up to 40 parts to the first acf_crew/acf_ammo, counts only volumes in front of it (engine, gearbox, fuel protect),
      KineticMul and ChemicalMul apart. sv_rival FaceArmour = median over 13x9 rays that reach crew/ammo (near half of
      every ray when none do), one face per 0.5 s pass. Missile team only when the face's HEAT figure is under 400 mm.
      Readout: cl_rival in the seat draws one small card for 6 s after the level, weak face or phase changes, and nothing
      while the eye is inside the hull's box (sights). On foot, full plates plus "HEAT n" where it is >15% above kinetic.
      New client convar tw_rival_readout 0/1/2 (never / as described / always full). README + CHANGELOG updated.
      Verified: rival_test 38/0 (Through sums to crew past thin trim, HEAT apart, far wall excluded; HEAT-proof side
      gets no team; seated card/inside-hull/on-foot/convar modes with client stand-ins). check.py --internal: tests
      25002 passed, 2 failed (atlas: sv_atlas.lua:166 print, cl_atlas flat text; not this row); regression guard FAIL is
      other files' comments (guard on this row's 5 files PASS); naming 43 -> 5 were rival_test, renamed; rest older.
      Measured headless (scratch probe, swarm slot 5, gm_flatgrass, pasted with TW.Paste.Run, owner's dupes):
        testbed_mbt_05 "10 improved crew priority": front old 645 -> new 995 mm (HEAT 1170); side 184 -> 91; rear 216 -> 209.
        h1a1 volumetric: 28/20/19 old, 28/20/20 new (thin hull, both agree). testbed_mbt_06 "12 smooth pull": 86/80/114
        old, 72/51/189 new. A face reading costs 8-47 ms (once per face per vehicle).
      Not verified: the card and plates in a real client (size, placement, readability); whether the inside-hull test
      catches every third-person/sight camera; that HEAT figures match real missile results in play.
      Known after: owner then said MBT-05 beats everything. Its front (995 mm) is past every Rival build (tier-3 tank
      gun) and the 400 mm team, so the Rival can only answer at the side; a counter-play prompt was handed to the owner.
- [ ] REASON (2026-12-13) Every squad leader says why he is there (dev/VISION.md, Voice; the one-minute test). A name, what
      he is doing and why hang over him; near a player he greets him by name with a stock HL2 line (differently when hostile,
      and when the player has killed his side's men). Words come only from the squad's real order, the atlas history and the
      side's purpose. It changes no order or decision. New: `lua/tw/sv_reason_words.lua` (pure), `sv_reason.lua`,
      `cl_reason.lua`, `dev/tests/reason_test.lua`; convars `tw_reason` (2 = greet bots too and log, with tw_debug_print 1),
      `tw_reason_tags`. Shared files touched: loader (3 lines), run_tests (1), layers.py (3 names), CHANGELOG, generated
      REFERENCE.md and the English phrases.
      Gates (check.py --internal and a final full suite): 24982 passed, 2 failed (atlas files: a print at sv_atlas.lua:166,
      flat text in cl_atlas.lua); naming (38 uses in seven older tests) and the regression guard (comment warnings in other
      files) are red, none from this row's files; the other gates pass.
      Verified: reason_test 35/0 (words against a generated atlas history; server and client against stand-ins). Headless
      wars started the player's way (`swarm.py --war-start`, tags reason3 and reason4, TW_BOOT_S=600): lines on gm_construct
      and gm_flatgrass with no TW Lua error; a scratch probe put the bot beside leaders and got the friendly, hostile and
      "you killed one of mine" greetings. War gates fired/hit/killed/all_spawned (and captured on flatgrass) are red as in the
      atlas1 run on construct (no vehicles fielded).
      Measured, 300 random walkable spots, a speaking leader in clear sight within 2600 u: gm_construct 40-54% (15-31%
      within 1200 u), gm_flatgrass 4-8%. On a large map this alone does not put someone in front of you.
      Unverified: everything a client draws or plays (look, size, overlap with officer nameplates, voice volume, frame cost);
      a greeting to a human (bots stood in); multiplayer.
      Assumptions (owner away): holographic in-world text is allowed and no chat line is added; creatures and captives stay
      silent; vehicles carry no tag yet; "not long ago" rather than "today" for events this server's wars recorded, since
      they are kept between sessions.
      Next: Ally's live check; then tags for vehicle crews.

- [ ] ATLAS (2026-12-13, finished 2026-12-14; open only for Ally's client) Every map has a past (dev/docs/ATLAS.md: every
      promise, where the live war reads each inheritance, timings, what is not done). Not committed (shared tree);
      pre-session snapshot `git show refs/backup/pre-session-20261213` (13th only).
      **Left, client only:** the sheet (`tw_atlas`), the place marker projected ahead of a walker, how the history reads.
      Fixed 2026-12-14, each with a check:
      (1) `sv_atlas.lua` raw MsgN -> TW.MsgN. (2) The flat HUD banner broke "no 2D text by default": it is now a holo
      marker standing in the world (cl_holo). (3) The banner was also dead: `A.HERE` set only server-side, client errored
      on load; net names moved to sh_atlas, and atlas_e2e now gives the client its own table (failed first, then passed).
      (4) 106 vs 113: the preview typed Civil Protection's school by hand; both take `A.DefaultHouses()`. bsp_survey also
      pads world bounds 1 u and alternates displacement diagonals like the engine. (5) Saved bases (map start +3 s) asked
      for commanders before the survey was done (+6 s and on), so the history's never got seats: `sv_nemesis.lua` Roster
      waits on `A.Pending()` (two lines, the only non-Atlas code touched). (6) `tw_atlas 0` mid-game now clears the past
      and the sheet says it is off. (7) A live event told twice running is kept once. Removed: `A.Feud`, `A.NameAt`.
      Gates: `run_tests` 25102 passed, 1 failed (`chassis pin`, 48 recipes: row BARE, not this work; was 3 failed).
      atlas_e2e 18/18 on construct, flatgrass, grandurbanjungle. l10n and REFERENCE current; no naming or regression-guard
      hit in Atlas files (both gates still red on others' files; layers red on sv_builder*, not this work). GLuaTest not run.
      Headless (slot 8, one run each, atlas probe): build in game construct 6.6 s, flatgrass 26.4 s, grandurbanjungle
      14.6 s; sheet 3.6 to 5.6 KB of a 64 KB limit; off then on rebuilds the same history on all three; engine vs offline
      events identical (113/113, 131/131; jungle from the engine's grid 116/116, from the .bsp 103: static props are not
      in the map file). Flatgrass war: Blue fielded 3 of 3 history officers; squad tags quote the past.
      Assumptions (owner away): a world-standing marker in place of the screen banner; it follows round when left behind;
      a side waits up to ~30 s for its past; the houses stay "whoever is fighting when first written"; `tw_atlas 0` acts
      at once. Seen, not changed: Combine and Civil Protection are two blues and hard to tell apart on the sheet.

- [ ] CLIP (2026-12-13, Ally: "clipping components ... and a TON of wasted space"). Fixed and installed with the game
      closed, not committed. Causes: (1) the ring motor, sized for 24 deg/s on a heavy turret, grew the ring and basket, so
      tier 3 hulls were 143 in inside and 24% full (now 89 in, 43%): `sv_pack.lua` takes 20 or 16 deg/s when 24 would widen
      the ring past 1.3 x the crew's (18 of 24 test turrets keep 24). (2) the drawn turret sat 3-4 in into the deck and
      swung through fittings: `sv_dress_form.lua` raises it on a ring collar, `sv_dress_wear.lua` Dress.Struck drops hull
      fittings the turret would hit (also version 1 classes, so the chassis pin fixture was rewritten on purpose; the
      packer change alone passed 24745/0 against the old fixture). Test `dev/tests/shell_fit_test.lua` fails the old code.
      classes_test now asks 16 deg/s of all and 24 of three in four. Suite 24749/0.
      The overlap test's red (missing file.Read/util stubs) is fixed.
      Open: tier 1-2 hulls are unchanged (38-43% full); v1 APC/supply/AA keep hidden ammo, turret motor or screen outside
      the little weapon station's armour; not watched in a real client. check.py's naming gate still fails on 38 uses in
      other threads' tests (live_world, predict, purse, reload_angle, requisition, reverse, vnav_pack).
- [ ] GEN2 (2026-12-13) New vehicle generator is the default (`tw_vehicle_gen` 2); installed with the game closed, not
      committed (shared tree). Fixed: turret motor sized by ACF's slew formula with 15% reserve, hydraulic fallback;
      Mk II/III prebuilt; a finished build drops the cached old tank and a tw_vehicle_gen change rebuilds; a tank asked
      for before it is built is built first; Rival hunters stay on v1 (v2 takes no Threat).
      Verified: suite 24924/0; gm_flatgrass wars tags gen2turn4 (v2 tank 21 shots, turret 3015 deg at 24.6 deg/s, no ACF
      legality flags on v2), gen2default, gen2first (first v2 tank at about 120 s, all gates pass); gm_construct fields
      no vehicles in this harness (as before). Originals of edited files: session scratch `619808832719/scratchpad/backup/`.
      Open: first 2-3 min of a war still field v1 (15 designs take about 160 s); tier 3 unmanned turrets look tall and
      boxy; v1 vehicles (AA worst) have crew/ammo/turret motors ACF disables as Overlapping; IFV/APC v2 are designed and
      tested headless only, not spawnable; not watched in a real client.

- [ ] RIVAL (2026-12-13) The side fighting a player's war vehicle studies it (armour by face from what its units can see,
      guns, mobility, crew), builds or sends its counter out of view, hunts, and escalates when beaten. Installed with the
      game closed, not committed. Code: `lua/tw/sv_rival_plan.lua` (pure choice), `sv_rival.lua` (engine), `cl_rival.lua`
      (hologram on the player's vehicle), `dev/tests/rival_test.lua`; convar `tw_rival`.
      Verified on a test server with a bot in a library T-85M: front 159 / side 160 / rear 30 mm read; Hunter I (20 mm)
      assembled and drove to 2529 u; killed by the probe -> level 2; Hunter II (75 mm APCR) assembled and drove to 536 u.
      Headless 24875/1 (chassis pin, already failing before this).
      Unverified: the hologram and battle cam shots in a real client; frame cost; the missile-team path in the engine;
      a hunter actually hitting or killing the player; how it shares the vehicle cap with a long war.
      Next: Ally plays it (`tw_rival 1` is the default), then fix what they see.

- [ ] VC1 (2026-12-12) Autoloader variant with a fixed carousel (`sv_pack.lua` Carousel): the gun keeps ACF's smallest cassette
      (stage 1, elevates) and the other ready rounds lie in a Box crate on the basket floor (stage 2, restocks the cassette; an
      autoloader links only crates sharing its parent). Picked for 40 of 100 briefs (64 autoloaded). pack_test 112/1,
      foundry_test 28/0. Still failing: turret height over hull roof, 99 of 100 (auto median 1.30, worst 1.81 -> 1.55; manned
      loader median 0.82, worst 1.16, set by the loader crewman and the gun). Design time for 100 briefs 67 s -> 142 s.
      Unverified in game: restocking, reload and clearances have not been watched on a spawned vehicle.
      Later the same day: the autoloader and cassette became turret parts (they no longer elevate), and gun angles come from the
      brief or the school (`sv_designer.lua` ARCS). Full suite 24802 / 2: turret height 68 of 100 (was 99; auto median 1.30 ->
      0.72, max 1.55 -> 1.01; manual unchanged) and chassis pin (listed under RQ5 already). ACF loads only within its 10
      degree alignment limit, which in these designs is the gun 3.0 to 3.7 degrees off level (computed), so TW now sets the
      controller's ReloadAngle for an autoloaded gun (`sv_unit_spawn.lua` RefreshWeapons): ACF levels it while it reloads and
      lays it back on the target; DepressionCheck waits meanwhile (`dev/tests/reload_angle_test.lua`). Not watched in game.
      GLuaTest vehicle_v2 not run.
      Chassis pin: apc, ifv and supply recipes built differently from run to run (`sv_style.lua` Style.Vehicle drew a random
      jitter per carrier plan key in `pairs` order). Now sorted (`dev/tests/gene_order_test.lua`); the fixture was re-made on
      purpose, since those carriers' look is now fixed to one of the orders.
      Depression: 75 of 100 guns stopped short of the brief's angle (the solver only asked for 3 degrees). `sv_pack.lua` now
      raises the bore until the asked angle clears (pack_test "every gun reaches the depression"): 5 short, all front-engine
      level 2 (140 mm hand loaded, asks 9, gets 5 or more). There the raised breech puts the loader past `sheet.reach` (100, ACF's full
      speed reload distance) and every ready-crate turret blocks a sight line, so they fall back to the 3 degree minimum.
      Owner's call: allow a slower loader there, or accept the shallower gun.

- [ ] RQ8 (2026-12-12, W2 scale) Four built-up posts paid up to 324 a minute on top of the ground's. A side's income
      now never passes twice tw_req_income (E.Scale): posts fill what territory leaves. supply_test failed at 324
      before, passes after. Unverified in play: posts appear too late in the runs made. Suite also shows two new
      pack gun-depression failures (vehicle generator's sv_pack, not touched here).

- [ ] RQ9 (2026-12-12, "count the pieces") Purse book: every change of a base's points summed by the file that made
      it, shown by tw_debug_base. Written and its test passes in a copy; NOT installed while the owner plays.
      Install with the game closed: `python dev/pending/purse_book_install.py`, then delete that script.

- [ ] RQ7 (2026-12-12, no HQ finished in 600 s) The squads-first rule gave builders nothing until a side had three
      squads. Now: a side's first building gets half of income from the start; after it, works wait while the army is
      short; HQ price 80 -> 40; a short army buys squads at 16 (not 32) and posts, forts, mines, nests and AI strikes
      spend nothing (Q.Free). Tests failed before, pass after; suite: only chassis pin, pack turret. gm_marsh 300 s:
      both HQs done at ~250 s (before: never), before the price-16 rule. Third squad's timing and contact unconfirmed.
      The judge's confirm run shows HQs finishing on both maps.
      Current code, 3x, 420 s, both maps: HQs done at 248-278 s, third squad ~210-250 s, 8-9 squads by 428 s.
      A wiped side rebuys an anti-tank team (40) before its first vehicle: one gm_marsh side got its vehicle at 395 s.

- [ ] RQ6 (2026-12-12, judge: quiet war) Saving and the works split starved squads (gm_marsh: 13 soldiers, 0 shots).
      Now: until a side has tw_squads_per_base squads (Inf.Short) saving and works hold nothing from it (the first
      vehicle still comes before squad 2), and a new build takes half of later income, never of the bank. Replaces
      RQ4's split. standing_army_test failed before, passes after. Judge's gm_marsh seed twice: 43 soldiers and 541
      shots (first 274 s), then 2183 shots (first 69 s); baseline 45 / 1412 / 38 s. Building stays slow: half of
      ~12/min, and one side had "no site for hq" (camps). diprip seed 370258019: 51 soldiers, 1303 shots (baseline 36 / 1205).

- [ ] RQ5 (2026-12-12, judge: paid vehicles never appeared, gm_excess_construct_13) The paste queue waited for
      `veh_warmup`; loading models cold it was still running at 954 s. The wait is removed (veh_queue_test failed
      before, passes after). Also fixed: a purchase wrote bank = free money - price, wiping the works' share (my RQ4
      bug; saving_test). Suite: only chassis pin and pack turret fail. Judge's seed replayed: engines at t=125/135,
      but warm cache (warm-up 3 s), so the cold case rests on the test.

- [ ] RQ4 (2026-12-12, judge: saving never ran, building too slow) Saving needed 2+ vehicles while the share was 2;
      now Q.Worth (score x seconds had within SAVE_WITHIN), saved and suite-clean; NOT yet reloaded anywhere. Building:
      squads bought at 32 while the colony spent only above RESERVE 40, so it got nothing. New rule: army and works take
      equal halves (C.Fund / C.Earn, held by Q.Held), all AI spenders ask Q.Free. Tested in a copy (only the generator's
      chassis pin and pack turret fail). Installed once the game closed, byte-identical to the tested copy;
      loads at the next map start (no game or server was up). Unverified in play.

- [ ] RQ3 (2026-12-12, W2 "save by judgement") A commander saving for a better vehicle now holds its price from squads,
      forts and the colony (state.SavingFor, read by Q.Held); before, only the purchase was skipped and squads (16 points
      every 8 s) outspent the 25-50 a minute income. dev/tests/saving_test.lua failed before, passes after; loaded live on
      the gm_marsh server, no errors in 60 s; in play unverified. Other spenders (emplacements, posts, strikes, legion,
      resupply, extract) do not read the hold yet. TW.Designer.Counter stays unwired: it returns a layup and a cost that
      nothing builds a vehicle from.

- [ ] RQ2 (2026-12-12, judge round 1: economy starved the war) Building costs a fifth (HQ 80, house 20, depot 30,
      workshop 40; BUILD_RATE 2, LOAD 5, so build time is as before). C.Spend takes what there is above the reserve.
      A side with no vehicle and a vehicle slot holds its cheapest one's price (Q.FirstReserve / Q.Held): squads, forts
      and the colony spend only above it. General: a side whose whole army has gathered and cannot grow launches
      without the NoProgress wait. requisition_test reads its own math shim. Headless suite: only chassis pin and pack
      turret fail (vehicle generator). Not committed: the files carry other threads' uncommitted edits. Open: the saved
      gm_marsh layout gives both hordes MaxUnits 0 (saved data, unchanged).
      Live on the gm_marsh dedicated server (all reloads "ok"). Then: a base with MaxUnits 0 took a share of the vehicle
      cap, so each gun side got 1 of 6 and banked to 500. Q.Fielding now skips it (share_test failed before, passes
      after; loaded live). Unverified in play: with 0 players every base's ProduceWhy is "too few players"
      (tw_min_players 1), so purchases need a player on the server.
      Blocked: 3 swarm runs (gm_construct, slot 3 twice, slot 1 once; tags eco, eco2, eco3) ended "no heartbeat 200 s
      after launch (boot hang)". The one log read stops after server.cfg, no TW error; other servers were running.
      Cause unknown. Next: rerun `python dev/tools/swarm.py --maps gm_construct --duration 420 --tag eco` on an idle
      machine, or watch purchases with a player on.

- [ ] RQ1 (2026-12-11, owner via project: requisition points matching ACF AAS) Economy rescaled to AAS's numbers, read from
      LiddulBOFH/advanceandsecure (modes/default.lua, libs/requisition.lua) and ACF-3 track_cost_sv.lua: bank cap 500,
      pay 25 to 50 a 60 s cycle (half to full of Max Rate 50), a player flat 20, kit prices 0 to 20 (launcher 12 to 20,
      toolkit 8, torch 4), armour prop 0.1 + mass/500. TW: tw_req_cap 500, tw_req_income 25 a minute (+25 with the whole
      map, Intel.TERRITORY_INCOME), tw_req_drop 60; V.Price = the ACF cost in whole points (5 to cap; 100 unknown);
      squad 16, AT team 40, satchel 8, mine 6, fort piece 2 (reserve 40), nest 15, mortar 22, SAM 30 (shot 5), dupe gun 30
      plus its price, post 20 (income 0.25 a s), rig pieces 3/5/8, HE strike 40, smoke 10, upkeep 0, doctrine starts
      30 to 90 (max 500), Q.SAVE_WITHIN 240 s (a side saves four minutes ahead; with 25 to 50 a minute 40 s never saved).
      Repair and resupply already cost a share of the vehicle's price (0.45 and 0.15), so both stay under a new vehicle.
      Verified: headless suite, only "general: a lone vehicle at the cap" fails (unverified whose: sv_general_think.lua has
      other uncommitted edits; the economy touches no general constant). New dev/tests/requisition_test.lua.
      Not done: the game was not running (srcds only, cmd.txt unconsumed since 16:12), so nothing was reloaded or watched;
      progression (cheap first, saving up) is unverified in play; TW.Designer.Counter (generator thread) is not yet used by
      the commander's save/spend choice; sv_intel threat classes still use the old relative cost scale (own formula).
- [~] G6 (2026-12-12, silent war on gm_marsh, seed 408502098) With one war squad a side the quiet-map march sent each to
  where the other had stood: they swapped places. Both now march to one place between them (`sv_stage_watch.lua` Meet).
  A marching squad was taken back as a vehicle escort: left to march (`sv_infantry.lua` AssignEscorts). Own-clone replay:
  first shot 69 s, 139 shots in 180 s; one run, timing varies run to run. Open: marches still crawl (HoldGround digs a
  stalled march in for 60 s; flank reach points move with the squad).
- [~] G5 (2026-12-12, judge baseline) No squad was bought until the first vehicle was saved for (no soldiers 80 to 140 s,
  first shot 200 s): the first squad is exempt (`sv_infantry.lua` Produce). Idle colony builders stood all war: they walk
  their site (`sv_colony.lua` Pace). `SelectWeightedSequence` can answer nothing: every comparison guarded. Same diprip
  scene, 240 s, own clone: soldiers at 5 s, first shot 94 s, none stood still, no TW errors. One run; the judge scores it.
- [~] G4 (2026-12-12, watch on gm_marsh, dedicated server; G2 and G3 seen live) Under fire: in ~100 s 28 squads in fire,
  11 pinned, 5 men returning fire. Fixed and reloaded live: errand men were never told to walk (`sv_infantry_occupy.lua`
  Go; arrivals 1 of 28 before, 4 of 15 after); water over the ankle refused by posts, march, cover, dismount, garrison
  (`Inf.Wet`/`Inf.Dry`); building-site crates floated at the building's height (`cl_structure_life.lua`,
  `dev/tests/pile_test.lua`, seen fixed); zombies walked on the spot (idle is sequence 0; `tw_soldier.lua` Act).
  Open: a reclining wounded pose the judge saw (no wounded man caught again), voices unheard, sv_expand post props and
  horde paths have no new water check, men still walk through the client-only crate piles, no long footage.
- [~] G3 (2026-12-12, owner via project: react to bullets passing close) `lua/tw/sv_infantry_heat.lua` + `tw_soldier.lua`
  `ENT:Suppress`; `luajit dev/tests/heat_test.lua` 25 passed, 0 failed. Now the "fire" kind of TW.Signal on the cascade
  dispatcher (both owned by the TW.Cascade session).
  Live: not watched yet.
- [~] G2 (2026-12-11, owner: squads that arrive keep acting: snoop, clear buildings, post up, talk) `lua/tw/sv_infantry_occupy.lua`,
  called from `Inf.IdleLife`; design in dev/docs/ARCHITECTURE.md "Living in the map". Headless: `luajit dev/tests/occupy_test.lua`
  18 passed, 0 failed. Live on gm_marsh (2026-12-11, ~7 min): loaded at boot, no TW errors, tick avg 14.6 ms (unchanged), 15 of 22
  squads had a routine, errands sent (sweep, improve); a straggler 3800 u from the squad was sent once, fixed (only men within 500 u).
  Open: nobody was watched arriving (the game closed or was replaced by a gm_genesis launch before it), voice lines unheard, scout never
  drawn (needs an enemy base in range).
- [ ] G1 (2026-12-09, owner via project: use the map like navmeshes cannot; garrison its buildings, small walls)
      sv_ways_ladders.lua joins the map's info_ladder / func_useableladder to the floor map with a rail soldiers climb
      (gm_marsh: the bunker's leaning ladders were never joined, its roof was drop-only). sv_garrison.lua: raised and
      sheltered floors become places; a holding squad mans one (long guns, at most half, 4), held big places are a
      4-piece fort site. "Holding" = Inf.HoldGround ran in the last 3 s (squad.TW_HoldNow). Idle men turn their heads.
      Verified (swarm garrison8-gm_marsh, --inject garrison): 10 of 12 ladders joined, 5 raised + 5 sheltered places, a
      soldier climbed the leaning bunker ladder to the deck (z -128 to 144), a garrison man reached his post, 1 fort
      site, no TW errors; garrison_test 28/0. gm_marsh boots in about 200 s on a swarm clone, at the harness's boot
      limit (rerun, or give that one run longer). Unverified: nothing seen on screen (game closed), no screenshots, wall
      pieces rising not watched, head turns exist only on models with head_yaw (about half). Not committed (shared folder).

      LIVE 2026-12-09 (owner gave the client; gm_marsh, saved war, listen server). Seen on screen: the crane tower, the
      bunker and the watchtower have rails and are reachable (10 of 12 ladders join, incl. all three tower stages; the
      other two have no floor near them). Found live and fixed (each with a test): (1) the cache rebuild flag was set
      before the rebuild ran, so a boot that waited for nav adopted last night's floor map (6 of 12 joined): floor-map
      file version is now 2, old copies are rebuilt once; (2) no squad ever came within 900 u of a place (nearest 2000
      u), so nothing was manned: sv_garrison_send.lua sends spare squads of 3+ men to a place on their side of the map
      (nearer their base than any enemy's), one squad in four at most, ahead of the war events in Inf.AssignSpare;
      (3) a stilt house was counted as "inside" and the men stood under its deck in the water: inside now needs a
      ceiling and walls on 4 of 8 compass points. Seen: a squad reached the shed place, 2 men took posts. Still open:
      wall pieces at garrison fort sites (planned 0 so far), men on the raised places (none arrived yet), the
      (0,7332) place sits on a railway (looks wrong, unjudged), squads stopped by alarms leave their place at once.
      The game closed itself twice (22:14 Dec 8, again later), no dump; unexplained. Not committed (shared folder).

- [ ] BC7 (2026-12-11, owner: bored, the cam flies around and stares at empty frames; on gm_bigcity Low, ~24 men)
      The camera films live fights only. New lua/tw/sv_battlecam_clash.lua: every living man is scanned once a second
      (160 at most); enemies within 1500 u chain into one fight story with a sticky id, filmed on its closest pair;
      with no fight, the nearest enemy pair about to meet is filmed on one man ("closing"). Removed as stories:
      headquarters, officers in the field, troop marches, declared offensives, vehicle drive-bys. A moment other than
      a wreck or a commander's news needs a man within 1200 u. Firing spots count only 5 s after the last shot.
      Client: flight tops out at 5500 u/s (was 3500) so trips take about half as long; a story with nothing alive
      within 1500 u for 2.5 s is dropped for 25 s; the overlay shows "SCAN x.xx MS n LIVE" (globals TW_CamScan,
      TW_CamFights). The renaming of locals in sv_battlecam, cl_battlecam_screen and the test is in the same drop.
      Staged battlecam_test had no failures; guard, naming, REFERENCE and localization checks pass. LOADED 2026-12-11
      in three steps (loader + clash file, the two sv_ files, the three cl_ files): all "ok", no errors in 30 s each.
      The "SCAN" overlay line shows only with tw_debug_print 1 (loaded, "ok").
      Unverified: not watched on screen (the scan only runs while the cam is open); live scan cost; frame cost.

- [x] BC6 (2026-12-09, owner: "no teleport", "i really can't look around", "redesign from ground up") One drone, flown
      and never placed (cl_battlecam_fly.lua): takes off from your eyes, speeds up and brakes, climbs over walls, free
      mouse gimbal that returns to the fight after 12 s idle, wheel for distance. Shot styles, cuts and glides removed
      with their tests; the storyline director (BC5) still picks. Staged battlecam_test had no failures; five files
      reloaded "ok", no errors in 30 s. Unverified: not watched on screen, frame cost not measured.

- [x] BC5 (2026-12-09, owner: a nonstop action drama, middle of the action, drone feel, never nothing on screen)
      The director follows storylines (action close together; sh_battlecam.lua Cam.Next), leaves a dead fight at once,
      never films one person (commander news is a headline), films troops as groups, flies with momentum and climbs as
      it turns; stories with nothing moving by them drop to the bottom (Cam.Settle). Staged battlecam_test had no
      failures; six files reloaded "ok", no errors in 30 s. Unverified: not watched on screen, frame cost not measured.

- [ ] CL1 (2026-12-10, owner: a universal counter loop; every side reads every other side's vehicles and tactics, the
      player is one more participant; real ACF penetration decides; "upgun" when countered) PLAN, not built. Uses the
      mechanisms we have (Score, Ladder, Intel, Matchup), no new one. Steps, each with its own test first:
      CL1a Read: the Intel threat record (sv_intel.lua) also keeps what was seen of the vehicle: front/side/rear armour
      (TW.Matchup.Armour), best penetration (Matchup.Pen), speed, role. Fog respected; unseen faces stay unknown.
      CL1b Score: Commander Produce (sv_commander.lua) and the infantry kinds score every candidate (vehicle entry, AT
      squad, flanker kind) by Matchup.Judge against each known threat, weighted by the threat's cost, less its own
      cost: press and flank count, avoid and shrug cost. Replaces the fixed WantCls ladder where evidence exists.
      CL1c Ladder: a counter that dies to a threat without killing it moves that signature up one rung (bigger gun, then
      other angle, then other arm); evidence decays; the bottom rung is today's behaviour. Learned through TW.Adapt.
      CL1d Brief: when no candidate presses a seen threat, ask the vehicle generator for the smallest design that
      does (needed penetration x1.1, mobility class, role): the generator thread owns the design, we own the ask.
      CL1e Angles: the war plan's flank wings come from the threat's weakest face (rear bearing for a front-armoured
      vehicle), so flankers and AT squads arrive where Matchup says they hurt.
      Test: synthetic threats headless (2000 mm front: roster picks flankers/ATGM; IFV that eats rockets: MBT with just
      enough gun); then the ladder with factions that counter each other. Needs the player's own weak-spot reading as
      the same code path, not a special case.

- [ ] WP3 (2026-12-09) Director balance events and tw_director_power removed (live, no errors); watched ground weighs
      more (TW.Attention in sv_warplan/sv_intel). War plan counts ground now: only "rush" passes free regions, and
      Outcome also scores the lead gained. Why: first ladder, planner side held 11% and 26% against 34% and 40%
      (2 matches). Full suite 24562 passed, 2 vehicle checks failed. Ladder: run from a copy of the tree
      (`ladder.py --game-open` only when the player says so), since each match copies the repo as it is then.
      Ladder 2026-12-10 (gm_construct, 15 matches each way, the planner side vs the plain AI): planner side held 0.28 of
      the map, the plain AI 0.32 (noise about 0.03): NOT shown better; won 6, lost 12, drew 12 over all. 1v1 gun
      factions do not test its purpose (allied hordes); bigcity and flatgrass shares are too small to read.
      Open: decide whether the planner ships on by default; ladder result for the new planner; gm_flatgrass is too large to measure (shares ~0.04, all draws);
      two ladders cannot run at once (swarm ports and clone folders collide); sv_warplan.lua is 324 lines.

- [x] WP2 (2026-12-09, owner: no adaptive difficulty, max brains, tiny resources) Live: one TW.Skill, no comeback or
      auto difficulty, tw_supply_cap 1200, tw_base_income 3, tw_supply_drop 100, war plan plans on side intel only.
      Verified in game: all sides at or under 1200; no errors after explicit tw_live_reload (a first save left the new
      convar missing and the commander erred once: reload config first, never trust autorefresh for sh_config).
      Ladder: dev/tools/ladder.py (self-test ok; NEVER RUN, needs the game closed). Full test suite not run.
      Next: remove sv_director balance entries; TW.Attention weight in sv_warplan/sv_intel.

- [x] WP1 (2026-12-09, owner: hordes dominate by strategy, StarCraft-style) sv_warplan.lua: one plan per alliance,
      timed departures, wings, rush/pincer/split/mass learned by TW.Adapt "WarPlan"; Ev.Directive(side, squad);
      general.PactAim. warplan_test + guard pass; live on gm_marsh: both allied hordes "offensive" at once, no errors.
      Live fix: reachability counted per allied base and squads (one horde base sits on an unjoined nav piece).
      Open: many "offensive" fighters read as still in world.json (20 of 28 in one horde): not yet looked into.
      Unverified: style learning, joint wings and arrival timing watched in game.

- [x] R3 (2026-12-08, review round 2) G:Order (sv_general.lua): SPG capture/attack becomes a "support" hold SupportD
      toward home (self.Rear, set in PhaseOrders); a unit with a retreat order gets no new order. orders_test: 3 fails
      before, 0 after; live reload ok. Unverified in game: not watched with a real howitzer or dry vehicle.

- [~] CA1 (2026-12-08 22:25 UTC) Combined arms, rebel HL2 kit, rippling orders. New: sv_ripple.lua (reaction delays,
      spacing), sv_combined.lua (barrage H-hour, escorts ahead near known infantry, AT ambush of armour, idle tank backs a
      fighting squad), sv_technicals.lua (rebel buggy with gun), SPG indirect fire (sv_strike.lua), AA holds behind the
      wave, rebel women and two more weapons. Verified: suite 24264 passed, 7 failed (same 7 without this change);
      reloaded live, no errors in the first minutes. Not committed (shared tree). UNSEEN in game: all of the behaviour;
      buggy seats and facing; mortar sounds; the war then had no Rebels side. Open: airboat; aircraft that fight.
  - CA1 follow-up 2026-12-08 17:37 (owner: fake aircraft, stagnant war): sv_air's assault hook and patrol timer removed (every Look="combine" side, OPFOR included; sv_carrier's real dropship kept). Ripple now delays a soldier once per order, not at every move step; a tank rests 90 s between support errands. Reloaded live ok, no errors; teamwork_test changed but NOT run (owner playing); stagnation not proven fixed.
  - CA1 no stand-ins 2026-12-08 17:49 (owner: only ACF smoke from real contraptions; every part represented): removed env_smokestack and phantom screens, infantry smoke grenades, crate/chimney/missile-trail/morale/wreck smoke, position-pinned fires (cook-off ignites the wreck plate), far tracers/flashes/columns, the gunless stage barrage. Reloaded live ok, no errors in 35 s. Tests updated, NOT run (owner playing). Unseen: AI launchers making ACF smoke, wreck fire, tw_missile refresh. Stale wording left (not reloaded mid-play): "Hear and see" in cl_menu_spec.lua and sh_config.lua; "smoke column" in sv_drop.lua's header.
  - CA1 PAUSED 2026-12-08 20:56 (owner: stop, only work not needing the owner in game). No code changed since 17:49. Left: run check.py --internal (started 20:53, stopped) and fix failures in teamwork/strike/nade/stage_level/ambience tests; airboat (a technical that rides the water surface, models/airboat.mdl, for wet routes; sv_technicals.lua); "Hear and see" wording (cl_menu_spec.lua, sh_config.lua) and sv_drop.lua header; see in game the buggy, ACF launcher smoke, wreck fire.
  - CA2 (owner 2026-12-10: tanks are a combined-arms team, not just a good crew). Step 1 STAGED, not applied (live folder): scratchpad/s1/sv_combined.lua adds C.Screen (a tank waits for its escort squad, via unit.HaltUntil, max 25 s) and a hook in the 2 s timer; teamwork_test.lua gains 5 checks (18 pass in a mini runner). Apply both on the coordinator's reload slot, run the full suite, tw_live_reload tw/sv_combined.lua. Steps 2-4 also STAGED in the same scratch files (23 checks pass): tight gap when enemy infantry is known ahead (scouts first), C.Bodyguard (an AT team with no armour to ambush walks behind a tank), tank stops to cover an escort squad in a firefight (max 20 s). Open: step 5 shared retreat (unit retreat drops its escort in Inf.AssignEscorts, sv_infantry.lua:849), the whole set unwatched in game. On the slot: run only teamwork_test, no full suite while the owner plays. CA3 (owner: MBTs waste main-gun rounds on soldiers): STAGED in scratchpad/s1: sv_unit_sense.lua (GunMayHit(gun,tgt,dist,coax): with a coax the main gun fires on soldiers only for anti-armour men or crowds >= Units.MAIN_CROWD=4; target gets Crowd) and sv_unit_rounds.lua (no HE swap for one man); anti_infantry_test.lua +1 check. NOT run (needs the test harness); both source files are modified by other threads, so re-diff before applying.

- [x] R2 (2026-12-08, owner: repair and resupply cost supply, less than new; minimize resources) R.Service/R.Cost in
      sv_resupply.lua: price x (0.15 x ammo+fuel share + 0.45 x damage share), post stock or base supply, never below 0;
      REJOIN 0.9 -> 0.6; UPGRADE_RICH 1500 -> 2500. Players' vehicles and the men stay free. service_test 8/0 with
      resupply, depot, banter, upgrade tests green. Unverified in game: no charge observed live. "trade" for squads and
      stuck/water recycles still scrap at a 60% refund.

- [x] R1 (2026-12-08, release review #2, #3, #11) War never ended (only Start-a-war bases counted: C.Counted, C.NewDay,
      Persist.Restore in sv_campaign/sv_persist); rich side stopped buying (infantry want blocked every purchase:
      Quota.HoldForSquads, off at 2500 supply); same banner emblem (N.Emblems). newday_test 7/0, inf trade 9/0, nemesis
      61/0; live: OPFOR 1 -> 4 vehicles, banners differ. Not seen live: a day actually ending (the running war's round is
      held with TW.Campaign.Round.Over until the owner says; a map change clears the hold). Full suite 24280/5 before the
      doctrine_test wording fix; the other four (broad colony dial, HeavyERA, chassis pin, pack turret) are not from these.

- [~] VE1 (2026-12-08) Vehicles sat and watched, drove up to ones they could not hurt, and shot at nothing. Not committed.
  Measured (`tw_live_aim`, 6 vehicles, 150 s): silent mostly while holding or hull-down with an enemy in gun range the
  muzzle could not see. New `sv_matchup.lua` (carried MaxPen against ray-measured armour) and `sv_unit_engage.lua` (move
  for a shot, flank, or smoke and withdraw and call the side). Gunnery: dead targets dropped between looks, no main-gun
  round before the aim settles, area fire only where an enemy was seen in the last 20 s (a player's call always). Route
  search: each paused search has its own tables (the old shared ones caused the 50 s "table overflow" freeze).
  Headless 2026-12-08: 24425 passed, 6 failed (emplace, slabs, foundry, chassis pin, pack: not these files).
- **Stuck vehicles fixed (vehicle thread, 2026-12-12; live folder, not yet watched in Ally's game).** Measured on a
  test server (slot 9, gm_flatgrass, probes in the thread's scratchpad): ACF applies no brake in reverse, so from
  500 u/s a vehicle still rolled forward 6 s after S, and the 1.2 s check marked it NoReverse; one braked track from a
  standstill leaves the engine at idle (nose-in stalls). Now: Unit:ReverseInputs (sv_unit_drive.lua) brakes first,
  backs straight until rolling, then turns; Unit:CheckReverse (sv_unit.lua) only counts once it has stopped rolling.
  Engine: backs from rest, brakes and reverses within 2-3 s from 560 u/s, never marked. Brace (sv_unit_brace.lua) is
  loaded too: turned one rolling tank from 90 deg off to 29 deg off in 3 s; an earlier run had one tank that did not
  turn at 700 u/s (unverified why). Tests: reverse_test, brace_test.
- **Stuck vehicles (vehicle thread, scan 2026-12-11, gm_bigcity_improved, data/tw_live/stalls.json).** 41 unstick events
  in 300 s, almost all two IFVs (ids 17, 19): nose within 8 u of world or a prop, one side braked. Both were marked
  NoReverse (sv_unit.lua ReadPose: two 1.2 s reverse commands without backing), so the ladder reverses only on even rungs.
  The generated gearbox has a reverse gear and ACF's controller selects it on MoveBack (read in source), so the mark is
  suspected false (unverified: needs a reverse command watched on a spawned IFV, headless). The probe samples after the
  ladder starts, so every row says "recover"; "blocked_world" causes are not captured by it yet. Probe now records hit
  class/model (sv_probe_trip.lua). Not yet loaded: sv_unit_brace.lua (no loader line or drive hook).
- **Vehicle work paused (2026-12-08 evening, owner: "wait stop thats too much").** Fixed since VE6, not yet loaded in
  game (it was closed): Crosses guard (sv_unit_route), sv_alarm in layers.py, TW.InWarVehicle moved to sv_acf_damage.lua,
  naming in my files, sv_live's "notarget" label. layers, bench, chaos, static pass; the full `check.py --internal` was
  stopped mid-run (unverified). Left: run it; naming hits in other files (battlecam, wreck, support_air, tests); coax
  still 300 rounds (size it with the generator rewrite); verify HE swap, return fire and scenery avoidance in a fight.
- **VE6 (owner: enemies shot only point-blank, not when shot)**: gm_marsh fog (end 3000) capped sight at 2004 u. New
  sv_alarm.lua: a hit marks the attacker for the whole side 20 s (vehicles, soldiers: any range, a clear line to fire);
  vehicles are made out to the fog's end (TW.Truth.SightBig); a friend-mode player who attacks a non-allied side is no
  friend. Headless (suite to hands_test + alarm_test) 2495/0. Verified live: visible vehicle targets at 4500-10000 u.
  Unverified: a fight with the owner, soldiers' return fire.
- **Chassis pin red (48)**: not updated. Two runs of the same sv_chassis give different hull mesh data (headless), and
  the dupes differ from the fixture with the VE3/VE4 ammo hunks removed too. Generator thread's: make the mesh order
  repeatable first, then re-pin (the ammo hunks change crate rounds, counts, shape: intended).
- **VE5 (owner: "enemy vehicle dont shoot at my vehicle")**: tw_player_friend covered the owner's vehicle. It now covers
  players on foot only; in an ACF war vehicle (engine, gun or turret: TW.InWarVehicle) sides/provocation rules apply.
  Headless (suite up to hands_test) 2485/0. Loaded, no new errors; unverified live (owner was on foot). Open: sv_live's
  report labels friend mode "notarget"; an unmanned parked vehicle is still covered by friend mode.
- **VE4 (owner: ACF vehicles never carry enough ammo)**: IFV bays were filled as an autoloader's ring cassette (about
  40 rounds); an autocannon has no autoloader, so the bay is now a solid box (20 mm 450+, 35 mm 130+), and guns of 20 mm
  up carry 30% HE. Targeted headless 69/0. Verified live on a new 30 mm IFV: 252 rounds (AP 175, HE 76), crate not
  disabled. Resupply refills each kind (ACF SetAmount). Open: the 7.62 coax still holds 300.
- **VE3 (gm_marsh, owner: "vehicles are terrible at killing infantry")**: guns over 30 mm never shot a rifleman and
  tanks carried only solid shot. Now HE-loaded guns see and shoot soldiers (not within 400 u); anti-armour men, soldiers
  within 900 u and groups rank higher; the coax is aimed with its own velocity; solid-shot guns over 30 mm carry 30% HE in
  the same crates and sv_unit_rounds.lua swaps rounds by target. Targeted headless 414/0; loaded live, no errors.
  Verified live: a newly built 35 mm IFV holds APCR x24 + HE x11 (design cache cleared once, else old builds are
  reused). Unverified: the HE swap and its effect in a fight; full suite not run since. Live readout: IFV
  autocannons carry only 36-40 rounds and one was empty (fixed, VE4). Same session: lane search avoid circles bucketed (sv_vnav.AvoidScorer,
  about 19x faster offline, in-game gain unmeasured). An IFV hung 150 s on the map's scenery motor boat
  (prop_dynamic, invisible to the brush-traced lanes): solid map props are now avoid circles (Units.SceneryAvoid,
  loaded, effect not yet re-measured).
- [~] VE2 (2026-12-08) Stagnant war: a vehicle's own move (engage, back-off, sidestep) was never undone, because the
  general sends an order once. Fixed: the move keeps the war's order and returns to it. New engage checks fail without
  it, pass with it (scratch copy; full suite not run since). Live 45 s after reload: 5 of 7 moving, 1 hold, no errors.
  Open: an OPFOR howitzer sits in a closed 114-node lane pocket (gm_genesis, about 3590 11470 -15310) and cannot leave.
- [~] VN1 (2026-12-08, gm_genesis live) Vehicles could not move between levels. Not committed (shared tree).
      Causes and fixes: (a) lane clearance used a level box 28 u over the ground, so ramps closed to wide hulls
      (sv_vnav.lua Rest/Sweeps, lane slope limit 0.55, lattice VERSION 12); (b) elevators unknown: sv_lifts.lua reads
      func_button wiring from the BSP, links the platforms into the lanes, calls, boards, presses and rides with
      ent:Fire("Press") only; (c) long searches hit the iteration cap: sv_vnav_coarse.lua block guide and a closed set;
      (d) requests starved: a newer ask keeps its place, vehicles go ahead of squads in the nav queue; (e) a given-up
      lift is skipped by the search, its links stay; (f) route straightening ran legs through wrecks (avoid circles
      marked solid now break a shortcut); (g) re-planning on a platform drove across the console (Lifts.Leaving).
      Verified live: an IFV rode elevator 2 from the deep caves up (arrived on its middle-level goal), then rode down.
      Suite 24242 passed, 3 failed (HeavyERA density, chassis pin, pack turret height: none from these files).
      Later the same day: one order took an OPFOR IFV from the deep caves to the tunnel mouth at the surface in 188 s
      (lane route, elevator 2, middle level, ramp). BlockedSides now finds a platform's rails by parent (GetChildren is
      empty for map-parented props). Suite 24243 passed, same 3 failures.
      Elevator snag cause (measured): built wheels are COLLISION_GROUP_WORLD (sv_chassis.lua), so they pass through a
      platform and the hull rests on the deck. Lifts.Wheels makes them collide (NoCollide with their plate) near a lift
      only; Lifts.Cap boards at 10 km/h; no waypoint shortcuts at a lift or onto one. Live: two howitzers rode
      elevator 2 with wheels on the deck, one went on to the surface; elevator 1 ridden before the wheel fix.
      Suite 24250 passed, same 3 failures. The last change (never skip the dock) is loaded, not yet watched.
      Walls (measured: most stalls were hulls on their own side's barriers): COVER_AVOID_W 60, VN.Smooth tests the first
      leg from the hull, the drive's waypoint shortcut and the direct route refuse to cross a flat avoid circle.
      Lane cut-off (measured: 166 edges dropped by old wedge marks split gm_genesis, lowest floor unreachable): a failed
      edge now costs DROPPED_K instead of vanishing, and a jam against a wall, unit or water marks no edge. Live: five
      failing routes solve; stalls per 4 min 30 and 42 before, 13 after (small samples). Suite 24255 passed, 3 failed.
      Wall gates 180 -> 380 u (a 158 u howitzer jammed in its own gate); walls already standing keep the old gate.
      Review round 1: Nav.Nearest's whole-map fallback ran 232 ms in one slice (WorstEndsMs); Nav.Ends now pauses it
      (JobSlow empty for 4 min after). The 51 s / 48 s entries in jobs.json are the old probe collision at T 12289. Camp
      buildings are flat avoid circles (Units.BuildingAvoid). Suite 24308 passed, 4 failed (broad colony dial is not nav).
      The only lane climb from gm_genesis's lowest floor to the elevator 2 level is the ~29 deg slope at -2800,4720 (so
      routes to that elevator go round by the north). Suite 24256 passed, 3 failed. Boarding guard still unwatched.
      OPEN: the slope near -2900,4500; some wandering getting on and off elevator 2; the sunken basin near 10500,2600,-15300
      has only a too-steep ramp out, vehicles still end up in it; some vehicles slide on the 25 degree slope near
      -2800,4700; elevator 1 never ridden; class 4 (168 u) still split at the tunnel; stall rate not shown lower yet. Live probes: lua/tw/dev/sv_probe_trip.lua
      (tw_live_trip, tw_live_stalls, tw_live_at, tw_live_where, tw_live_lifts, tw_live_laneq).
      Trap: never call VN.Search outside the vnav_solve job (shared scratch tables; froze the live game twice).

- [x] GN2 (2026-12-08, gm_genesis live) 67 of 81 soldiers ran about on the surface forever: no walking way down to
      the underground graph. sv_stage (staged scenes) places and buys squads on ground in front of the player, there the
      surface. sv_world.lua Inf.Stranded: a man who can walk neither home nor to his order goes home after 5 checks,
      only out of a person's sight (Inf.InView; SoldierWatched is true for nearly everyone with a player about).
      Live: OPFOR on the surface 33 -> 10 in 2 min; the 53 Combine in the player's view stay until unseen.
      Check: world tests pass (suite later stops in another thread's concept_test). OPEN: sv_stage still stages there.

- [~] VG1 (2026-12-08) General vehicle generator, 17 kinds, blueprint scores, search (dev/docs/GENERATOR.md).
      Layout now follows weighted reasons (allround, ambush, see, shield, mud, march, mines; GENERATOR.md).
      Verified: concept_test 126/0; full run 24239 passed, 3 failed (HeavyERA density, chassis pin 48 recipes, pack
      turret height: none from these files); 340 seeds built, one truck over the width limit; five kinds stood in the live game as prop2mesh models
      (`tw_showroom`, dev only).
      Working vehicles (GENERATOR.md): faction tank Mk II/III are designed. Verified: concept_vehicle_test 9/0,
      foundry_test 26/0; live on gm_genesis: 68/68 parts, drives, fires, 5.0 s reload; all 10 faction designs decode;
      a fielded Combine mbt routed and drove ~3900 u, then wedged among wreckage at its base; a second drove 6300 u.
      Offset tracks in camera shots (fixed): tanktracktool moves a track only on the frame after it is drawn, so an
      unwatched vehicle keeps its wheels where last seen (measured up to 19000 u); the evidence camera now draws one
      warm-up frame off screen. Live: designed tank and Combine IFV pictured with tracks under the hull.
      Also fixed: sv_dress chamfers walked a hash table, so apc/aa/supply meshes differed per load; HeavyERA density
      in the toolkit; chassis pin re-made from today's look. Suite: only pack turret height fails (v2 designs, real).
      Open: autocannon/unmanned/casemate/wheeled layouts; aircraft have no flight; Optimise is random sampling; sv_views.lua is 306 lines (split).
- [~] DR1 (2026-12-08 13:30 UTC) Choreographed chaos and horror (owner: "professionally choreographed chaos ... tension,
      drama and the horror ... this war is scary"). New: sv_drama.lua (tw_drama, seen test, one net message),
      sv_stage.lua (director: quiet, form, barrage, clash with one twist, aftermath, placed ahead of the host;
      tw_drama_scene restarts), sv_stage_pieces.lua (barrage that hurts only TW soldiers and keeps 900 u from humans,
      cook-offs), sv_wounded.lua (crawl, medic, bleed out, death throes, bodies), sv_morale.lua (rout, last stand),
      cl_drama.lua (bodies, fire, smoke, debris, distant sounds; capped). One-line hooks: tw_soldier.lua (TW_Down,
      TW_Panic), Inf.SetOrder (StageUntil), merge, board and off-graph rules leave staged squads alone. Seen live on
      gm_genesis' airfield: both sides arrive and fight at close range; client frame average 45.4 ms off, 44.5 ms in a
      clash (the baseline itself is slow). Unverified: sounds by ear, last stand and cook-off on screen, other maps,
      no headless tests of its own yet. Not committed (shared tree).
      Menu: Records page has a "Stage a battle now" card; World rules has the tw_drama toggle (reload confirmed;
      the page itself not looked at, the owner is playing).
      Fixed: scenes stranded men on a level their side cannot walk from (gm_genesis surface vs underground). Walkable
      sites come first; elsewhere at most 24 guests are brought, survivors hold (S.Away) and go home unseen. Test
      dev/tests/stage_level_test.lua 8/8. Live: leftovers from before the fix now hold; their trip home is unverified.
      Review round 1 (2026-12-08): 'hold while seen' kept 50 men up for hours and filled the guest cap, so no battle had
      two sides. Now: hold 40 s, then leave behind smoke; stranded squads are found again; cap 14 per side; first shells
      at about 20 s; scorch marks never stack. Owner: bodies floated, effects cluttered: bodies are measured by bones and
      laid flat on the floor (live: 9 of 9, gap 0, tallest 26 u), wounded models pulled down (live unverified), fewer
      shells, smoke, debris and blood drops. Tests stage_level_test 15, stage_body_test 5; full suite not re-run (it
      stalls the owner's game).
      Owner again: limbs still in the air. Posed stand-ins are gone (Combine "deathpose" stands 63 u tall, so Combine
      are no longer kept wounded). The engine ragdoll is kept and frozen only when every part is still and within 26 u of
      ground; one unrested after 20 s goes.
      Live: 19 frozen, highest part 17 u; screenshot looked at. Project rule "nothing may visibly vanish": bodies and
      debris go (or hide) only out of the drawn view (F.Seen, so the battle cam counts); past twice the cap the farthest
      goes anyway. stage_body_test 16/16. The 8 s corpse rule with tw_drama 0 (tw_soldier, sv_infantry) does not follow it.

- [~] DR4 (2026-12-10) Owner: "the dramatic deaths are cool but at the end the infantry get flung away", "still slowly
      moving corpses or appearing ones from underground". Likely cause: the death ragdoll starts with a huge speed or
      with parts under the ground, which physics pushes out slowly. cl_drama.lua F.Keep (Born) now lifts a body out of
      the ground in one piece and caps its start at 300 u/s and 400 deg/s. stage_body_test 25/25; loaded live 17:13 via
      tw_live_reload, no errors. Unverified on screen (needs a look at wounded men finishing and deaths on slopes).
- [~] DR3 (2026-12-08) The battle cam directs the war, sv_stage_watch.lua (TW.Attention). Owner: "have the battle cam BE
      the director ... the entire map happens in ripples around the battle cam", and "i don't want adaptive difficulty".
      Commanders judge the watched fight on merit (own intel, general's ratios, own supply); waves roll out and each
      region reached is judged the same way. W.Weight(pos) is the war-wide pull (the commanders thread adds the calls in
      sv_warplan and sv_intel). Loaded live 18:40; stage_watch_test 21/21 outside the game. Unverified on screen.
      PAUSED 2026-12-08 20:56 (owner: "wait stop thats too much"). Left for DR1-DR3, ST1, AM1: run check.py --internal
      (a run was stopped part-way) and fix failures in sv_stage*, sv_drama, cl_ambience, sv_expand; confirm the two
      TW.Attention.Weight calls are in sv_warplan and sv_intel; watch it on screen (needs the game).
- [~] DR2 (2026-12-08) Owner: "i see alot of soldiers just, appear, inline with the scene. i want dramatic scenes and
      big set pieces but they need to be build manually then executed perfectly". Supersedes DR1's director: it never
      makes or moves a soldier (no SpawnSquad, teleport, smoke-veiled entry, guests or homeward). Hand-written pieces in
      sv_stage_script.lua (the line, the ambush, the counter-attack): squads already in the war walk to their marks, the
      piece plays on its clock only once they stand there, else it is dropped (90 s). stage_level_test 15/15; suite
      24322 pass, 3 vehicle fails; layers FAIL is sv_concept_vehicle (not ours). Hot reload confirmed, then the owner's
      game closed (no crash dump or event seen): marching to marks, casting rate and how it looks are UNVERIFIED live.
      A level with no soldiers in reach (gm_genesis surface) now gets no scene. Not committed.

- [x] ST1 (2026-12-08, gm_genesis live) Owner: "the war has become completely stagnant". Forward posts by OPFOR's HQ
      pinned 18 of 36 soldiers on garrison, none attacking: sv_expand mans only the posts nearest an enemy, at most a
      third of the rifle squads. The stage director also parked squads again 8 s after each failed form-up: now 45 s
      form-up, 2500 u march, 90-150 s between scenes. (sv_ripple half of it fixed by the combined-arms work.) Checks:
      post limit failed on the old code, 18/18 with stage_level_test; full suite not run (owner playing). Live after:
      OPFOR garrison 8, sweeping and capturing again, no errors; whether fronts keep moving over time is unverified.

- [x] AM1 (2026-12-08) Owner: "i can see tracers through the ground". cl_ambience draws far effects at a near proxy,
      in front of the terrain; those now need a clear world line to their real place (traced twice a second). The new
      ambience_test block failed 2 of 4, now 4/4; hot reload ok, no live errors; not watched on screen. cl_air.lua's
      aircraft lights use the same proxy without the test (that craft is being replaced).

- [x] GN1 (2026-12-08, gm_genesis live) Owner: many bugs, vehicle main guns missing. Not committed.
      (a) The navmesh covers the sealed 3D skybox room: about half the soldiers fought up there. Nav.InSkyRoom uses
      sky_camera:TestPVS when no spawn sees the camera (26735 -> 19065 nodes); sv_world brings strays down.
      (b) Gunnery: crew wobble never settled under 0.56 deg and the fire gate was 0.6 deg (fights at 10-14k u). Now
      AimSpread SETTLED 0.12, MAIN_GATE 0.2, gate uses the turret computer's laid point (sv_unit_sense.lua).
      Hits: before 21 of 46 (10-14k u); after 105 of 120, but all under 4000 u, so long range is UNVERIFIED.
      (c) Guns fired into a lift door (func_door is not HitWorld, and 8 % slack let 500 u short pass): map brushes now
      block and a shot stopped over 200 u short is held. (d) A soldier wedged in a barricade was "set back" onto the
      same spot every 2 s: he now goes to the nearest node. (e) tw/dev/sv_evidence cameras add their own PVS.
      Check: run_tests 24207 passed, 4 failed (none in these files); each fix reloaded live without errors.

- [x] BC4 (2026-12-08) The camera sized a vehicle with a counted loop over GetChildren, whose table need not start at 1,
      so it could see only the baseplate and sit too close. Now pairs (150 cap). New check failed first, then passed;
      reload "ok" in the running game. Unverified: not watched on screen.

- [x] BC3 (2026-12-08) Owner playtest of BC2: missed the action or mislabelled it, wanted to pan and zoom, farther back,
      HUD popped up. Fights now come from real shots, hits and deaths (sv_battlecam_action.lua, vehicle guns in
      sv_battlecam_acf.lua), recorded only while watched, pooled within 900 u, named for who fires and who is hit.
      Mouse orbits the subject, wheel zooms, never past 3000 u of the story (so the server's "seen" circle still holds
      and no client position is sent). 700 u out at least. HUD hidden from the first moment, with a 2 s failsafe.
      battlecam_test has no failures. Unverified: nothing of BC3's second half has run in game (it was not running);
      why the HUD showed before is inferred.

- [~] C1 (2026-12-08 07:40 UTC) Tanks drove through each other (owner). Cause: armour is parented (no VPhysics), wheels
      are world-only, so only the thin floor plates met; ACF's own repulsion (acf_baseplate/modules/repulsion.lua) skips
      baseplates with no player crew. Fix: `lua/tw/sv_contact.lua` (TW.Contact), each vehicle's hull as an oriented box
      (plate + parented hull armour, turret left out), inelastic rigid-body impulse split by contraption mass, for pairs
      with a TW vehicle (ACF keeps crewed pairs). No new colliding entity, so ACF armour and shells are unchanged.
      Headless dev/tests/contact_test.lua 12/0. GLuaTest lua/tests/tw/contact.lua (flatgrass): hull 234 u, one tank
      driven into a parked one: middles 197 u without the push, 231 with it. Hot reloaded live; 80 s probe 0.04 ms a
      tick, no vehicles near each other in that window, so a live bump is unseen. 2026-12-09 (paused at the owner's request): fixed Measure iterating GetChildren with ipairs (armour could be
      missed; contact_test red then 13/0). The pairs fix is on disk, not reloaded with tw_live_reload; the engine ram
      test and check.py --internal were stopped before finishing, so both are unrun since the fix. A live bump is still
      unseen. Not committed (shared tree).
      Full gluatest_ds run timed out at 400 s inside vehicle_v2 trials before reaching other specs (not this change).

- [~] S1 (2026-12-08 07:40 UTC) Infantry seats (owner: boarding by teleport is distracting). `sv_seats.lua` (prisoner
      pods on the hull first, else deck seats; troop pods for a dupe: Seats.AddTroops), `sv_infantry_board.lua` (walk to
      the door, climb, ride, climb down; the carrier brakes meanwhile via unit.BoardUntil). The player escort rides while
      the player sits in the vehicle. Owner 07:28 "riders move between top and bottom": a parented NextBot steps up 18 u;
      step height and gravity are 0 while riding and each rider is held every tick. Verified: ride + settle 33 checks, 0
      FAIL (run alone); live, 5 deck riders, 0 u off their seats over 401 ticks (19 u before), no errors. Owner
      approved (07:37) the Foundry.Dupe v1 call to Seats.AddTroops; live, an IFV dupe now carries 5 pods and an APC 8,
      and a pod from each spawns through the duplicator; cached carriers were dropped so the next fielded one is rebuilt.
      12:30-13:10 UTC, owner "soldiers jump on and off": fixed live on gm_genesis. Seats.Pods used ipairs over
      GetChildren (found 0 seats, all rode the roof); ground and door traces now skip the vehicle; no vaulting at or onto
      vehicles; crouch scramble instead of a jump pose; stance restored on landing; 4 s calm before boarding (CALM_S);
      nothing taller than 80 boards (Hunter); deck seats only behind the gun when there are any (battle tanks: 2).
      Verified: ride/settle/bail/merge 87 checks 0 FAIL; live 6 of 6 walkers got on, carriers report 5/5/7 seats and
      riders use them (hidden inside). Full run_tests: 24191 passed, 9 failed, in other work (infantry posts/doctrine/
      motion/escort dig, HeavyERA density, turret height, chassis pin 48 of 48; the pin's apc/ifv will also differ by
      the troop pods, which is intended). Open: a turning turret can sweep through a deck rider. Not committed.
      21:50 UTC, owner "supply boxes float above infantry sitting on vehicles": a carrier's crate (Sup.Crate) is not
      drawn from the climb until he stands again. ride/settle/bail/merge 91 checks 0 FAIL; reloaded live. Unverified on
      screen: no carrier was riding at the check.
      12-09 02:55 UTC, paused by the owner. Done: with men on a deck the turret stays forward (unit.DeckUntil, read by
      Unit:WatchPoint in sv_unit_sense.lua); ride/settle/bail/merge 94 checks 0 FAIL; loads at the next game start,
      unverified live. Left: the full run was cut off at 590 s (seen by then: foundry outline, chassis pin, turret
      height, all vehicle work); the naming gate lists 374 uses and my files in it are not yet checked; static scan
      and ship layout not run; sv_infantry_board.lua is 346 lines (guide: ~300).

- [x] BC1 (2026-12-08) Battle cam rebuilt as an automatic TV director (owner: "i dont want to fly around ... imagine it
      like a tv show"). sh_battlecam.lua (rules), sv_battlecam.lua (stories once a second, only while watched),
      cl_battlecam.lua + _screen.lua (camera, any key leaves, HUD, viewmodel, holo base panels and officer tags hidden
      while the picture is live). Reeds stop no trace, so a story carries the brush height and the camera looks down over
      it. World menu: one "Watch the show" button (tw_watch stays as a console command). Starts 2.5 s after death.
      dev/tests/battlecam_test.lua has no failures; the full suite did not reach its summary inside 112 s. Live reload ok.
      Unverified: the show on the owner's screen, per-frame cost in game, a live fight, officer fall or aircraft shot.
      An early version threw in TW_Sectors when ground was taken (region has no EntIndex); fixed and tested.

- [x] BC2 (2026-12-08) Owner playtest of BC1: soldiers had no guns, only movement keys should leave, Windows key and
      Ctrl+Alt+Del threw you out, the camera sat inside units and zoomed in; wanted more drone footage.
      Guns: the NW2 "TWWep" set at spawn never reached clients for soldiers born outside their view (probe: server had a
      rifle, client ""); tw_soldier now keeps it in a DT var. Live: 20 of 20 new soldiers agree; older ones until they die.
      Leaving: W A S D, Space, Escape only; the pause menu that focus loss asks for is held back (cause inferred, not
      reproduced). Drone: 420 u out and 260 u up at least, climbs over obstacles (cl_battlecam_fly.lua), clear of every
      vehicle, glides between near shots, sway, scan lines, readout, projected-style text; offensives are stories.
      battlecam_test and the new soldier_vis check pass; 4 other failures predate this. Unverified: the new look and
      the tab-away behaviour on the owner's screen.

- [x] M1 (2026-12-08 06:48 UTC) Fleet mix (owner: six identical rebel MBTs on gm_marsh). TW.Quota.Fleet (sv_quota.lua) narrows
      every purchase and trade-up (sv_commander Mixed): no type over half a side; tanks 0.34 / howitzers 0.25 of it times
      the doctrine's taste, 40% less on soft ground; within a type the design fielded least. Q.Soft = share of the walking
      graph in or beside water (gm_marsh 0.8 -> 1); soft ground also scores light vehicles up (Q.GroundMult). A roster of
      one type still buys it (so if every light design is struck, tanks can still pile up). dev/tests/fleet_test.lua failed
      first, then 7/0; quota test clean (full suite skipping water, world, horde tests; it stops at loader_test, other
      threads' work). Live reload ok; probe: Rebels soft 1, offered carriers only with 4 IFV, 1 carrier, 1 tank fielded.
      Open (vehicles thread): the Rebel works has no light, recon or amphibious class, and marks look alike.
      06:58 UTC: saving up counts income less upkeep (Q.SaveFor): on gross income a drained side could wait forever.
      fleet_test red 7/3, then 10/0.
      07:25 UTC, perf lead (0 vehicles, perfcost2 gm_construct): not the fleet, SaveFor or upkeep rules (supply rose
      578 -> 1493, nothing queued; Fleet never returns an empty offer; SaveFor needs 2 vehicles; gm_construct has fielded
      0 in many runs since 12-02). Why gm_construct buys nothing is unknown: the probe's base rows now carry `why`
      (ProduceWhy) but two gm_construct reruns hung at boot while other threads were saving files. fleetbuy-gm_flatgrass:
      both sides bought at once, the paste stayed queued 90 s because veh_warmup never finished (veh_warm_done nil).
      Paused 12-09 02:56 UTC (owner). Left, none needing the owner in game: check.py --internal (a run passed 600 s and
      was stopped, no result); why gm_construct buys nothing; light/recon/amphibious design (see tw_showroom row).

- [~] N1 (2026-12-08 06:55 UTC) Commanders (owner: nemesis system). `sh_nemesis.lua` (pure: ranks, scars, grudges,
      temperaments, lore), `sv_nemesis.lua` (roster in data/tw_bases/nemesis.json, officers head squads, events),
      `sv_nemesis_tactics.lua` (warlord temperament over D.Of and the general's Cfg; fallen warlord = side hesitates),
      `sv_nemesis_net.lua` (snapshot, `tw_nemesis_forget`, `tw_nemesis_dump` -> tw_live/nemesis.json), `cl_nemesis.lua`
      (base banners, officer radio with pennant, nameplate), `cl_nemesis_menu.lua` (menu area Commanders).
      Owner 06:48: the dark gear clipped bodies. Capes removed; the radio and pennant are fitted to each model's torso
      hitboxes (`N.Fit`; none on hunched bodies or the brood). Four stand-in models filmed with no clipping; unverified on
      moving soldiers. The three client files failed to include on first load; all confirmed loaded in the live client.
      Fixed 07:00: the doctrine wrap and a timing probe over D.Of called each other (8 stack overflows live). No wrap now:
      `D.Of` ends in a `D.Overlay` slot that sv_nemesis_tactics sets. nemesis_test 54/0, no overflow after reload.
      07:35 offensives: a warlord marches on one enemy (grudge first, else nearest): `N.Objective` feeds the raid sweep
      (sv_infantry.lua Inf.Guerrilla) and `general.WarAim` weighs zones (sv_general.lua G:Utility). Live: 4 sides
      declared, raiders marching on 2 of them. Officer tags use TW.Holo.Text (unseen on a live officer). nemesis_test
      59/0; run_tests does not finish in 105 s and stops in other areas' tests.
      Convar `tw_nemesis` (not in sh_config: its on/off is on the Commanders page). Verified: nemesis_test 53/0; live
      gm_marsh hot reload ok, officers fielded, temper orders set; banner and officer gear (on a stand-in model) filmed.
      Unverified: a real officer in the player's view (all were outside it), the menu page on screen (not popped while the
      owner plays), a fall/succession seen live, long-run balance of the temper numbers.
- [ ] P14 (2026-12-09, gm_marsh, 126 soldiers; owner: "just do stuff while im ingame") 20 s vprof, focused: frame avg 42.3 ms (profiler on), server 29.1 ms of it over 3 ticks, CViewRender 5.3, particles 0.6, decals 0.1. So NOT ground effects or particles. Worst single stall 111 ms in a Lua hook. 30 s sampler (4 slow ticks only): sv_world.lua TW_WorldGuard (all soldiers in one tick), sv_vnav path search (AvoidPenalty), sv_commander TW_Commander (all sides in one tick), sv_nav Nearest whole-map loop. Next: spread the guard and the commander over ticks, same rate each. P13 loaded 00:06Z, reload ok, no errors.
- [ ] P15 (2026-12-09 00:13Z) Loaded: TW_WorldGuard takes 1/20 of soldiers each 0.1 s (world_test 21/21), TW_Commander one side per 0.1 s (commander_turn_test 3/3). Reload ok, no errors. NO measurable gain: report window over 50 ms 22/667 before, 19/666 after (max 112 then 139); 30 s sampler 4 then 5 slow ticks, but both loops left the top. Now first in slow ticks: sv_vnav search (AvoidPenalty, 74 of 223 ms Lua sampled) = nav's file. sv_world sampled total 54 -> 110 ms per 30 s: watch (slicing overhead or battle noise, unverified).
- [ ] P16 (2026-12-09 02:55Z, perf/persistence thread PAUSED by the owner: "wait stop thats too much") Left: re-profile after nav's AvoidPenalty change (needs the owner in game, heavy tests finished); persistence stage 3 wrecks (sv_acf_wreck is looks') and stage 4 visible damage (dev/docs/PERSISTENCE.md); check.py --internal was started and printed no result, so UNVERIFIED.
- [ ] P12 (2026-12-08, gm_marsh lag, existing data only) data/tw_live/report.json: tick gaps avg 15 ms (keeps up) but 39 over 50 ms and 3 over 100 ms in a 9 s window, game focused; 126 soldiers (74 zombie), 1 vehicle. Candidates, none proven on marsh: soldier count; engine particle systems (~4 ms/frame in the gm_genesis vprof); other jobs on the PC (a luajit process ran during the check, 4.7 GB RAM free). Needs one ~20 s vprof on marsh with the owner's OK.
- [ ] P13 (2026-12-08, persistence stage 2) Bodies darken, then fade over 30 s instead of vanishing (cl_drama.lua, chaos's file). Staged in the performance thread's scratch (cl_drama2.lua, body2.lua): stage_body_test 21/0. Unverified in engine: alpha on a client ragdoll. Not loaded.
- [ ] P11 (2026-12-08, owner: corpses and wrecks stay and degrade into nothing, visible lasting damage, no lag) Design: dev/docs/PERSISTENCE.md. Stage 1 (cl_scars.lua fade + per-texture rebuild) staged in the performance thread's scratch, memory_scars_test 531/0 (old code fails the 3 new checks; one more death rebuilt all 15 meshes). Loaded live on gm_marsh with the owner's OK; reload ok, no errors; not yet seen on screen. Measured before the load: 169 places = 212 quads, 17 meshes, full rebuild 1.1-1.7 ms, 640 KB garbage, list changed once in 20 s. So TW's ground marks are NOT the owner's lag (GPU overdraw not measured). cl_particle_stats_start is blocked to Lua; the ~4 ms/frame of engine particle systems seen in an earlier vprof (gm_genesis) is still unattributed.
- [ ] P10 (2026-12-08, owner: corpses slide, clip into the ground and jiggle) Fixed in cl_drama.lua: a part sunk into terrain was counted as raised and pushed deeper; a creeping body never counted as still. stage_body_test.lua 18/18 (old code fails the 2 new checks); live reload ok, no errors. Unverified by eye: waiting on the owner.
- [ ] P9 (2026-12-08) Cost of piled objects, client draw CPU in view (one 8 s phase each, live, baseline 15-16.6 ms): 150 static ClientsideModel crates +0.2 ms; 150 hidden +1.2 (noise); 20 client physics gibs ~0; 32 combine ragdolls +3.6; 32 posed combine ClientsideModels +8.8 (~0.27 ms each, the cl_drama body kind). Server-side wrecks, ruins and emplacement parts are already frozen props. Update 23:05Z: cl_drama no longer poses stand-ins (frozen ragdolls, MAX_BODIES 20). Re-measured with all 20 checked on screen, hung at 450 u, one pass: median 10.0/9.5 ms empty, 13.0 posed, 11.3 frozen ragdolls, 9.65 same without shadows. So corpses are ~0.08 ms each and nearly all shadow; dropping it would be visible, so no change. (Entity:ToScreen checks only work inside a 3D render hook.) Note: Entity:Remove fails inside render hooks (clean up from a timer).
- [ ] P8 (2026-12-08) Heavier live battle (7 vehicles, ~1080 client ents): p50 25 ms, p99 111, max 240. Server is 65% of frame time at ~9 ms a tick, 2.7 ticks a frame, so slow frames pile ticks up. No single hot spot: Lua sample puts soldiers ~17%, vehicle sensing 7%, grid/vnav ~3% each; ACF, CFW, wire and engine entity access take much of the rest. No file/JSON call over 17 ms in 120 s (the long opens in vprof were the probe's own console print under -condebug). Next lever is battle size: hold reinforcements while the host's frames are slow (tw_frame_ms) - owner's choice, asked 2026-12-08.
  Owner (2026-12-08): never trade battle size or behaviour for frames; trade game speed or in-between frames. Measured game.SetTimeScale(0.75) live, 2x60 s alternating: server ticks 66 -> 50/s, but client median 13.5 -> 18.3 ms and 16 -> 48.7 ms (p99 142 -> 78, 81 -> 78): rejected, cause unknown. Offered: -tickrate 33 launch option (owner's to set; TW at 33 tick is untested).
- [~] P7 (2026-12-08) Live frames while playing (fresh game, gm_genesis, focused): p99 231 ms, max 561 before. vprof: soldier Path:Compute 3.1 s of 38 s, peak 208 ms (unreachable goals search the whole navmesh, again and again). TW.SoldierSearch (tw_soldier.lua) now remembers failed searches 20 s and gives searches 4 ms per 0.1 s: Path:Compute peak 42 ms, half the time; p99 55 ms, max 147 (other threads had also stopped live commands, so not all of it is this). Tests: 24337 passed, 4 failed (vehicle checks). Open: p99 target 25 ms; server timers 4.5 s of 38 s; single file opens of 335-387 ms (one in a HUD paint, one in a server timer; caller unknown).
- [~] P6 (2026-12-08) Spawn stalls and 1% lows. Crew pastes cost 20-40 ms inside ACF.ComputeVolumetricMesh (rebuilt per entity; not ours to cache) on <2% of parts. The 242/279 ms pastes spent only 16/5 ms in the factory phases, so the rest is not the paste (GC suspected: one 282 ms server stall right before a collection; unconfirmed). Server Lua heap 290-560 MB (TW holds a part: Know.Map ~27 MB, V.Cache 148k userdata), client up to 970 MB. PC at 14:25: 3 of 32 GB free, gmod_win64 9.7 GB private with 4.6 GB resident after 11 h up, claude+node ~14 GB. No TW mesh leak found. Next: measure after a game restart with the game focused; unfocused runs (15 fps) are worthless.
- [~] P5 (2026-12-08) Slow airfield view (gm_genesis). Idle PC: 18-23 ms a frame, not 45 (test suites loaded the machine). cl_nemesis Cloth() made ~230 KB of Vectors a draw; now scalar math (same 22400 vertices, 0 difference). After: avg 13.6 ms, p99 49.5, client garbage 74 KB a frame. Open: a ~250 ms draw stall about once in 30 s (cause unknown) and server stalls of 60-340 ms (one timer peak 201 ms, NextBot Path:Compute ~45 ms, vehicle model loads).
- [~] P4 (2026-12-08) Owner: speed shortcuts are visible. Fixed: battle cam view counts as seen (TW.CamSees: soldier animation, nudges, teleports, vehicle lifts, far-fight markers), a navmesh with no visibility data hides nobody (TW.Rules.Blind), vehicle unstick checks sight to 12000 u (was 2500), far legion units never vanish in view, no settings slider turns render_trim on (set 0 live: 87 hidden parts back). Checks: run_tests 24036 passed, 9 failed, all 9 failing before the change. Live gm_genesis: 0 of ~40 unanimated soldiers in clear view. Still pop with distance (owners): cl_marks 3000, nemesis officer gear 5000, structure lights 2500 and glow 5000, base labels 3000.
- [~] P3 (2026-12-08 07:15 UTC) Frame rate and stall. Job budget now follows the listen host's frame time (tw_frame_ms, 2 ms at 60 fps down to 0.4 ms). Live after it: frames 15-25 ms, 62 soldiers, 2 vehicles; clean vprof window before it: 36 fps, server 47%. Timers are small (all addons ~55 ms/s), HUD text 73 calls a frame: neither is a target. Next if needed: soldier thinks and why route jobs always have work. Not re-measured with 6+ vehicles. War stall 06:50 UTC: a temporary probe that wrapped TW functions looped with a wrap-over-wrap, GMod removed 6 erroring timers and restored bases never registered.
- [~] P2 (2026-12-08 07:00 UTC) Long ticks on gm_marsh. Fixed: a save of the loader re-ran all of TW in the live game (it now includes and sends only new files, 13 ms; dev/tests/loader_test.lua). Measured, not fixed: 15 s vprof, 6 vehicles and 62 soldiers: server 11.0 s of 14.9 s (74%), so frames run many catch-up ticks (8 fps, 34 of 158 frames over 200 ms). Per second: Lua timers ~180 ms, jobs ~140 ms (budget saturated), entity thinks ~140 ms, engine ~130 ms, physics ~105 ms; timers not yet attributed per timer. Machine also had 51 GB committed on 32 GB. Next: attribute timers, cut jobs when frames are long.
- [~] P1 (2026-12-08 06:25 UTC) Performance (owner: smooth framerate, share the machine). Method: `vprof_on` /
      `vprof_generate_report_hierarchy` from Lua works on the listen server (it accumulates across runs), plus short
      passive probes hot reloaded and then deleted. Found: tw_structure.lua `Have` called file.Exists on every building
      redraw (290 calls, 6.2 s of a 60 s window, 21 ms each) -> memoized, 12 ms a minute after. At ~190 soldiers, 100 s
      windows before -> after: avg frame 48 -> 27 ms, frames over 60 ms 14% -> 6%, worst 1287 -> 380 ms (before had vprof
      on, so the gain is partly overstated). Soldier count: tick ~15 ms at 200, 17-24 ms at 400 (cap fixed by the
      settings thread). TW.Paced (sv_tick.lua) repays a long job or paste step with idle ticks; vehicle builds at least
      Gov.SPAWN_GAP_MIN 12 s apart. Tests: job_budget_test + war_size_test 0 fails (run alone; run_tests stops at
      world_test, not this). Tabbed out: ~10 fps, mostly the engine throttling an unfocused listen server. Open: foundry
      v1 builds freeze 45-270 ms (vehicles thread), cl_memory TW_MemoryScars top client hook (13.5 ms/s), particle draw
      ~5 ms a frame. Not committed (shared tree).
- [~] X1 (2026-12-08 05:50 UTC) Supply rework (owner): resource zones made physical. `lua/tw/sv_extract.lua`: each
      sv_expand site gets a kind from its ground (building -> scrap yard, hill -> quarry, else by cell number), and a post's
      garrison builds a 3-stage rig of verified HL2 props (dev/tools/vpk_ls.py), one piece every 6 s, only on a secure
      hold (X.Secure over sv_fort_why W.Context: no enemy around, sightings <= 0.6, loss <= 0.8, not frontier, quiet 60 s)
      with a crew within 600 u; hordes build nothing. Stage multiplies the post rate (sv_supply via X.Rate; store grows
      with it); pieces have HP (EntityTakeDamage), wrecked ones burn and go; under half standing, the stage stops paying.
      Reasons per zone go to clients (net TW_Zones every 4 s, cl_extract.lua signs). Start supply per doctrine/faction
      (sh_doctrine D.StartOf, faction StartSupply). Territory income 15 -> 6. Headless: dev/tests/extract_test.lua passes;
      run_tests' only FAIL is soldier motion (not this). Live: three bugs (format arg count, nil Spot in send leaving
      net open, float %d) fixed and hot-reloaded; log clean after line 743907. Probe: `tw_live_reload
      tw/dev/sv_probe_zones.lua` -> data/tw_live/zones.json (also opens the posts to PVS 40 s for the evidence cam).
      06:00-06:35: Rebels scrap yard reached stage 3 live (6.8/s, rig4 shot); pieces refuse overlap (FindInBox) and are
      seated on four corner traces via TW.Structure.Seat (tilt <= 12), post caches too (sv_expand E.Build -> X.SeatAt);
      peat kind on wet ground (water over 3 of 9 points), no piece where water > 20 u; X.Spread caps each kind at
      ceil(n/3) so gm_marsh (most sites "Building") got 4 scrap, 4 fuel, 3 peat, 1 quarry. Not committed (coordinator
      holds one cross-thread commit). Left: tune pieces per kind by eye; economy pace (sides sit at 100-250 supply).
  gm_marsh fixes (verified live 2026-12-08: Rebels peat cutting stage 1, 5 pieces; fuel pump 2): Blocked skips map volumes >4000 u (marsh's map-wide trigger_multiple + func_vehicleclip refused every spot); rigs use S.FacesEnemy (hostile neighbour) not S.Frontier (any unowned neighbour); peat may stand in water <48; refused spots retried every 120 s; first post needs no reserve, POST_COST 60. Points jump ~100 -> 2.5k traced to sv_war BeginBattle setting BATTLE_CHEST on every side (steady gain measured +1-2/s, all supply runs); BeginBattle now sets TW.Doctrine.StartOf(base) (coordinator ok, 2026-12-08).
- [~] F1 (2026-12-08 04:45) Forts with reasons: lua/tw/sv_fort_why.lua (TW.FortWhy) scores frontier cells by enemy
      sightings (Intel threats), the side's loss field, a neck test (Sectors.Ring), the HQ-to-HQ line, nearby forward
      posts, already dug; Sectors.FortCells(base, n, judge) returns reasons; walls turn toward sightings (W.Facing);
      each piece carries NW2 TW_FortWhy/TW_FortSite/TW_FortBy; cl_fort.lua draws "<SIDE> FORT / reason" over a fort the
      player aims at; voice line fort_begun to the side. Verified: fort_why_test 16 passed 0 failed (standalone; the full
      run_tests crashes earlier at world_test, sv_world.lua:89 GetVelocity mock, not this change). Not committed (shared
      tree with other threads' uncommitted edits).
      2026-12-08 06:00: hold order: F.Holds()/F.HoldOf (post HOLD_BACK inside each walled site's gate; HQ walls excluded),
      W.PickHold (hot first, then nearest), Inf.HoldFort in Inf.Guerrilla (AT teams any finished fort, rifles hot ones).
      Bypass: Sectors.PickRaid divides by 1 + GUARD_K x TW.Fort.Guarded(i, base). Verified: fort_why_test 20/0; guerrilla
      "raiders go round a cell an enemy fort holds" failed before, passes after (suite run with world_test and horde_test
      skipped: both crash in other threads' files). Live rp_salla (glance fh1/fh2): 2 Rebels on order "hold" at a Scrap
      Yard post, 4 concrete barriers north-west with gaps (wall half built? unverified). cl_fort label: FindInSphere every
      2 s; not seen (cam renders carry no HUD). Left: cover spots that prefer the fort's lee side (sv_infantry_cover.lua).
      CORRECTION 06:05: the fh1 "fort" was camp kit dressing (sv_kits Dress) and the 2 "hold" soldiers were likely the
      general's own hold orders (sv_general_think.lua); `tw_live_report forts` (new, lua/tw/dev/probe_forts.lua) showed 0
      pieces anywhere: every digging side sat at 92-102 supply < COST + RESERVE 165, and pieces rose only when a crew
      member happened to stand within 200 u of a slot. Fixes (fort_test green, each failed first): F.Want hot sites keep no
      reserve; F.Saving: no reserve at the vehicle cap; dig jobs F.Digs/F.DigList (a site wanting a piece with no crew or
      nobody at the slot calls the nearest squad within DIG_REACH 2000, Inf.HoldFort "dig"); pieces seated with
      TW.Structure.Seat on four corners, lowered so no corner floats, BURY 4 deeper (Ally: no floating base). gm_marsh
      06:33: Rebels picked "the enemy comes this way" and "covers our forward post", 5 soldiers, no orders yet, 0 pieces.
      07:20: the probe (now with squads and dig jobs) showed why: all 3 Rebel squads escorted tanks parked at the HQ, so
      5 dig jobs went untaken. Fix (escort_leash_test "escort dig", failed first): Inf.Parked (still, at its order's
      place within PARKED_R 600) frees its escort to take a dig job (Inf.Dig, shared with HoldFort); a dig order holds
      while its job stands; a job with a builder is Manned (renewed, not offered to others) instead of deleted, so the
      digger no longer walks back to its tank between pieces. Later probe: supply ~81 under the new economy, so the cold
      picks wait on the 150 reserve (by design: forts do not starve units); hot sites still build. Full run_tests is
      crashing in many other threads' tests right now (sv_seats gone, autorun TW.Print, ...); fort/escort/guerrilla green.
      20:20 release review (gm_genesis): a Combine HQ wall piece had risen onto a Combine tank parked there 30 min before
      (probe Clips: piece age 2422 s, baseplate 4264 s; the old slot test was a 70 u sphere at the slot centre). Fix
      (fort_test, 4 checks): F.Occupied tests the piece's turned footprint (length along the wall, depth across, +8 u,
      90 u high) against every solid thing's box. Rubble piles (concrete_debris128pile) found inside two pieces came
      after them: the debris spawner's, not ours. More forts: squads holding a place (garrison, hold; not Stage) take
      dig jobs within Inf.DIG_NEAR 1200 (Inf.DigReach; escort_leash_test "hold dig").
      Ruins (sv_memory_ruins.lua, no other owner): no pile laid or restored within RUIN_CLEAR 140 of a standing fort
      piece (memory_marks_test, 3 checks). run_tests 24304 passed, 8 failed (none fort/dig/escort/ruin). Live 20:30
      gm_genesis: 66 pieces, 26 sites (14 walls done), no vehicle clips.
      22:15 Emplacements rebuilt (owner: "need WAY more work"). Genesis audit, worst first: AA was a lone missile model
      on a box; the mortar a canister on a crate; the MG a gun on a crate with no cover. New lua/tw/sv_emplace_parts.lua
      (TW.EmplaceParts, pure): per faction Look, cover of real war-zone models (Combine barricades; rebels timber
      barricades, tyre stacks, drums; others concrete barriers), a stand/pedestal/base plate, the real weapon where an
      optional pack ships it (20 mm MG, 120 mm mortar, Stinger rack, else HL2 guns), and kit (ammo cans, crates, radio).
      Three stages: 1 sandbags/cover, 2 mount and weapon, 3 kit; the post's seed mirrors it and picks among models.
      sv_emplace.lua raises one stage a build pass through TW.Fort.Rise (dust, as fort pieces). Tests:
      emplace_parts_test (layouts), emplace_test (every gun kind stands on a part; the nest a work). Offline suite
      24426 passed, 5 failed (slabs x2, foundry, chassis pin, pack: not emplacement). NOT live yet: loader saved (parts
      file loaded), sv_fort + sv_emplace reload waits for the coordinator. Next: ACF AT/AA "dupe" picks against ACF
      targets once the generator's static entries land.
      22:35 live (reload ok, probe_forts now lists Emplacements): 2 OPFOR MG nests, stage 3, ACF 20 mm gun; one had
      lost its wooden stand and kit to gunfire, the gun left in the air. Fix: every part carries TW_Nest, Em.Shield
      blocks their damage (a blast wrecks the whole nest through Works), one removed takes the nest down (emplace_test).
      Suite 24442 passed, 5 failed (same, not emplacement). Reloaded; parts raised before it stay breakable.
- [x] R1 (2026-12-07 20:35) Realism audit, vehicles (dev/docs/REALISM.md): `luajit dev/tools/realism_audit.lua 25` builds v2
      tanks as Foundry.DupeV2 does and ranks real-world failures. Verified: 100 designs, 0 refused, 0 errors, 14-18 s; top
      failures in every design: nose-heavy balance (0.12-0.17 of span), rounds inside the turret ring with no blast door,
      turret plates meet the KE rating only head-on (66-75% under it within 30 deg), turret 48-56% of mass (real 28-39%).
      Next: map street lens in game, then fixes in rank order in the generator. Note: `rename_locals.py` has no dry run
      (only `--check`); running it renamed 12 locals in the untracked lua/tw/dev/sv_live_world.lua (syntax ok after).
- [x] R2 (2026-12-07 20:55) Packer balance measured where the armour is: Pack.ArmourCentroid (slab-weighted), BalanceShare
      uses it; sheet.balance 0.42-0.58 (real MBTs within 5%, 8% at most). Test first: pack_test "Pack.ArmourCentroid" failed
      (98 passed, 1 failed), after: 101 passed, 0 failed. Seed 1001 tier 2 balance 0.446 -> 0.648; all 12 report designs warn.
- [~] R3 (2026-12-07 20:55) Street probe `tw_live_report streets` (lua/tw/dev/probe_streets.lua, registered in sv_live.lua)
      and audit `streets=` lens; synthetic file matches hand arithmetic. Not run live yet: game closed.
- [ ] R4 (2026-12-07 21:05) Nose-heavy tanks: cause not found yet. Disproved: missing powerpack mass. Real kg per in-game kW
      (Leopard 2 6120 kg / 1100 kW, M1 3855 kg / 1120 kW) less ACF engine + gearbox adds 0.8 t (tiers 0-1) to 2.7 t (tier 3);
      simulated on 100 designs balance 0.14 -> 0.11, 0/100 within 0.08: not built. Seed 1001: hull armour 14 t centred 41 in
      ahead of the track middle (440 mm nose plus two 220 mm cheek faces of 2179 in2 each), turret ring at the middle, engine
      bay only 37 of 195 in. Found: running gear is missing too (real 15-21% of combat weight; M1A2 ~9.2 t, tracks
      4.6-5.3 t a pair; designs have four 100 kg wheels). Simulated powerpack + running gear at 18%: balance 0.14 -> 0.095
      (7/100 within 0.08), turret share 0.51 -> 0.40 (real 0.28-0.39); about +10 t a tank, so ground pressure rises and
      track width must follow. Owner's call (asked 2026-12-07 21:15); not built. Remaining ~1.5% nose bias: hull shape.
      Owner 2026-12-08 03:38: yes (real mass, wider tracks, nose trim); 03:39: "use all tools provided to players and take no
      shortcuts unless proven to be inconsequential". Heavy wheels (mass EntityMod) rejected under that rule: 12 public
      ACF dupes in dev/tests/fixtures carry 24-100 kg spherical wheels, so players do not ballast wheels, and its effect on
      driving is unproven. ACF-3 armour comes from the mesh and material (validation_sv.lua ACF.Activate ->
      ComputeVolumetricMesh), not mass. Proposed instead: the missing mass as real ACF armour, as players add mass (track
      steel along the lower sides, transmission and cooling housings in the engine bay). Waiting on the owner.
- [x] R5 (2026-12-08 04:40) Real mass as real ACF armour (sv_pack): design.trackArmour, one closed RHA box a side round the
      track run, walls solved so running gear (box + 4 x 100 kg wheels) is 18% of the tank; design.bayArmour, one box
      "powerpack" round engine + gearbox, pack at 4.5 kg/kW of the power the tank needs (housing rated on need, not on the
      fitted engine: sized on the fitted one, a looser search took a bigger runner-up engine and settled 2-6 t heavier).
      Pack.Design now spends slack once the mass has settled (strict passes, then one slack search at the settled mass).
      Foundry.DupeV2 builds both (vehicles thread, sv_foundry.lua:181-188). pack_test (run alone with run_tests.lua's
      stubs): `PACK 113 0`. Audit after track steel: rollover fails 75% -> 0%, turretShare median 0.50 -> 0.42, balance
      0.14 -> 0.12, hpPerTonne 6% -> 18% fail (tier 0-1 protected at 16.9-17.9: the designer's own target is
      18 x POWER_BY_LEVEL[0] 0.85 = 15.3 hp/t, hidden before by the missing mass). Housing simulated at 3.44-5.56 kg/kW:
      mean offset 0.100-0.078, so balance still needs nose trim. ACF fact: parented armour is in totalMass and scales
      engine torque (acf_engine/init.lua:530 MassRatio) but GMod simulates only the baseplate and wheels, so the centre
      of mass felt in driving is theirs.
- [x] R6 (2026-12-08 04:40) Clearance defect (vehicles thread, live): measured with `tw_live_report groundgap`
      (lua/tw/dev/probe_groundgap.lua): wheel centres 24.4-27.0 in over the ground under them (radius 24, spherical mod
      on), plate bottom 25.8 in on flat ground; the two others pitched 9-10 deg on slopes. Designs: belly 18.5-18.8 in,
      approach 30-48 deg, departure ~29 deg. Ride height is right; the grounded look is hidden wheels, the undrawn track
      and the slope. Fixed: Chassis.SpecOf's plate poked past the hull's chamfered bottom on 40 of 40 designs; FloorRect
      now fits the largest centred rectangle inside the bottom face (0 of 40). pack_test checks inside + as large as fits.
      Full suite (scratch copy guarding each test file): 23638 passed, 6 failed, none in pack, dress or foundry v2.
- [x] R7 (2026-12-08 06:00) Armour short of its own frontal rating (audit breaks: turretFrontArc, hullFrontArc 80/80): Form.Need
      takes need.arc (turret 30 deg, hull 15 deg each side, sv_pack Pack.Needs): a face turned within the arc takes the full
      front protection, past it front x cos(past). The packer's side wall is SideMm(need) (Form.Need of a side normal), not
      need.side, so the steering ratio holds. Audit 80 designs: front-arc breaks 0/80, rollover 0. form_test 380/0, pack
      114/1 (dress kit check 2 of 3 with the arc on: vehicles thread told). Live reload sv_pack, sv_form, sv_chassis Ok.
- [x] R8 (2026-12-08 06:00) Freeze while designing: Pack.Design yields through opts.yield (Best, TurretShapes,
      WrapArrangement, Form.Wrap's cut loop, BuildDesign, SteelBox); longest gap between yields 108 ms -> 15 ms.
- [~] R9 (2026-12-08 06:30) Corners: the audit's pivot-circle rule closed 26% of rp_salla's corners to a 6.9 m hull, asking for
      more than physics does. Now the rigid rectangle round a corner (dev/tools/realism/vehicle.lua RoundsCorner); the
      probe records each corner's two leg widths and turn (Turns). realism_test 7/7. Live, gm_marsh (the game restarted on
      it at 00:24 local): 946 widths, 298 corners in 0.5 s; audit 100 designs: cornersClosed 0, streetsClosed 0. rp_salla
      not re-measured (needs a map change). `tw_live_reload` refuses probe files (no sv_ prefix): run `tw_live_report
      streets`, which include()s the probe fresh. Breaks left: sideKPV 50% (major), rearKPV 50% (minor).
- [x] R10 (2026-12-08 06:55) Side and rear armour vs the 14.5 mm KPV (audit breaks sideKPV, rearKPV 50%): the hull's rear
      corner plates (30 deg off astern) took rear x cos30 = 18 mm, so a round from 30 deg behind the beam met 21-28 mm.
      Form.Need now holds each horizontal requirement across an arc (need.arc front, need.sideArc, need.rearArc; none set
      = as before); Pack.Needs gives the hull 30 deg side and rear arcs (the turret's side is 0.45 of the front already).
      form_test 384/0, pack 114/1 (the known dress kit check). Audit 100 designs: every break 0/100, guidance rows
      unchanged. Live reload sv_form, sv_pack Ok.
- [x] R11 (2026-12-08) Turrets low/wide: DROPPED, not applied. The owner ordered a ground-up generator (dev/tools/tank),
      so `dev/patches/turret_bustle_staged.patch` stays only as reference. The live pack_test turret-height check still
      fails until the new generator replaces sv_pack.
- [x] R15 (2026-12-08 21:05) Stress test for the new generator: dev/tools/realism/tank_stress.lua, gaps in
      dev/docs/REALISM.md. Run: "17 vehicles built, 13 kinds of gap, 74 s"; regression guard PASS (4 files).
- [~] R12 (2026-12-08) Rounds, secondaries, gun clipping, part overlap (owner reports). Headless 24345/1 (the R11 turret check).
      Rounds from the target (sv_rounds*, dev/tools/rounds.lua); 7.62 coax on tank/ifv/spg (sv_chassis), drawn roof guns and
      missile boxes removed (sv_kit); depression checked all round against the hull, ring traverse limited where it cannot dip
      (Kit.Depression/Traverse); sv_fit.lua + sv_fit_table.lua (dev/tools/hulls.py, .phy convexes) move parts ACF would switch
      off (Chassis.Dupe). Known: some tier-1 tank crates 251-299 mm vs 300. Open: ATGMs, smoke launchers are still drawings.
      GLuaTest: TW.Foundry.Dupe yields, so a test must run it to its end (vehicle_v2.lua RunToEnd).
- [ ] R14 (2026-12-08, owner) general vehicle generator rebuild, replacing TW.Concept: any vehicle type from
      requirements + a designer's doctrine; generic functional blocks; drawn SIDE VIEW FIRST then widened; tested for
      clipping, floating parts, balance, support, power, gun depression and against real vehicles. Show the owner only
      what passes. Not in game yet. sv_style carrier nose fix loaded live 16:52 (slab checks green; foundry outline,
      chassis pin, pack turret height still red without it too).
      Code (not loaded by the game yet): dev/tools/vehgen/ (need, side, draw, fit, solid, form, test; run veh.lua then
      drawing.py). Three briefs pass its checks; sizing rules were tuned with Leopard 2 / T-72 in view; the road
      carrier is short of a Boxer (6.1 m, 3 axles). Next: owner's verdict, variety, tests, insides, wiring in.
      Owner: bad decisions are fine but must be realistic ones (a real engineer could argue for them), never unthinkable.
      So: physical checks stay hard; design trade-offs may be poor, picked from real options, with their cost reported.
  - 2026-12-08: protection means (sv_veh_armour.lua decides cast/wedge/reactive/turbine from money, weight, arc;
    sv_veh_skin.lua draws turret plan, wedges, bricks). `luajit dev/tools/vehgen/veh.lua out.json`: 12 briefs
    (briefs.lua), 0 FAIL lines. Open: hulls look alike from the front; turret flanks/roof plain; ZTZ-99A resemblance weak.
  - 2026-12-08: layer above requirements (sv_veh_maker.lua: country traits + job -> requirements with reasons;
    grid.lua). `veh.lua out.json grid`: 20 designs, 0 FAIL; the 12 briefs.lua designs also 0 FAIL. Open: scouts and
    howitzers barely differ between countries; every hull has the same nose; not loaded by the game.
  - 2026-12-08, owner: "i want a complete re-write ground up" (vehgen drew one turret scaled). New core in
    dev/tools/vehsolve/ (README there): contents at real size -> arrangement -> armour solved round them -> choice by
    priorities. Turret only so far (`luajit dev/tools/vehsolve/solve.lua out.json`, ~1 s, 4 problems). Owner on the bare skins: "no human designer would ship these"; compose.lua now builds core + bustle + gun mount + fittings (0 floating); not yet judged. 2026-12-08 owner rules now coded: every angle has a price, length >= width from above ("oh yeah awesome"), mantlet a rectangle >= 1.5 gun widths (mantlet.lua). Hull next. Next, after the
    owner sees it: hull and running gear on the same core, then equipment on solved faces. dev/tools/vehgen is
    superseded; its last edits (floating check, bolt-ons on faces, axles) were never run. Delete it when vehsolve covers it.
- [ ] R13 (2026-12-08, owner: "fake combine vehicles flying around ... want them REAL") sv_air.lua/cl_air.lua are client-side
      models only. Replace with generated aircraft: ACF Aircraft baseplate, ACF gun, Wire thrusters/hoverballs, a flight
      driver, capped count, shootable. Gunship first, then dropship.
- [~] V1 (2026-12-07 19:15) Visible prototype 1, colonies lived in: `lua/tw/cl_structure_life.lua` (window glow, lamp,
      smoke or beam beacon from K.STYLES Life), tw_structure always transmitted. Live: reload ok; seen with glance
      (colony_over shots): rebel smoke columns and orange window glows; Combine blue beams, but the view was tinted blue
      (lamps cut to 0.6/380, tint after that unverified: the owner's spawn menu covered the next shots). Next: prototype 2
      (fights visible from afar) or 3 (HUD), owner to pick. 
- [x] V2 (2026-12-07 19:16) Buildings no longer overlap trees, props or forts: TW.Placer.Score asks ctx.Clear (box swept
      against MASK_SOLID minus people, P.EngineClear); colony_road_test 158 passed 0 failed (run alone: run_tests.lua
      stops earlier at soldier_vis_test, tw_soldier.lua:633 GetSequence nil in the mock, not this change). Live: colony
      reset (new `tw_live_report colony reset`), settlements refused 20-37 sites "blocked", Combine colony seen in clearings.
- [~] V3 (2026-12-07 19:19) Construction with a cause: ghost hologram removed from tw_structure; unfinished buildings get
      a scaffold of posts and rails and a material pile (cl_structure_life.lua). Scaffolds ran ~10 s live; the game then
      closed: the owner closed it (19:21), not a crash. Left: a screenshot of a scaffold.
- [x] V3b (2026-12-07 19:31) Scaffold seen with glance (s9: depot at frame stage, posts, rails, slab, soldiers beside).
- [~] V6 (2026-12-08 04:40 UTC) Generated colony buildings, camp -> outpost -> base (owner via coordinator: generated
      "like the vehicle generator", start as field camps, grow permanent; anything physically possible). New
      `lua/tw/sv_kits_gen.lua` (Shared, after sv_kits_field): modules (lean, shed, tarp, burn, dump, junk, saw, scrap,
      jersey, box, park, bins; Combine cline, cmed, cgen, cbooth, cpost; chain) placed by a solver per K.FIELD_RECIPES
      [style][tier][kind]: 16-unit anchor grid x 4 turns (back modules unturned), scored by place + hashed noise, no
      overlap (6 u gap), door lane (x > hx/4, |y| < 60) clear, budget 30 parts + decor. Tier rides in the seed's top bits
      (K.SeedFor / K.TierOf, 16384 a tier); base tier = the hand layout (K.FieldHand) plus modules. K.Field / K.FieldDecor
      ask K.Generate first. K.Roll alternates for evenly spaced seeds, so the generator uses its own MINSTD hash.
      Colony: C.Tier (high-water mark, +1 per TIER_EVERY=4 finished), C.Upgrade (oldest work below the tier, only when no
      build is on and nothing new is asked); sv_colony_run Rebuild tears it down and raises the same kind on its site.
      Verified: kits_test 179 passed 0 failed, colony_test 69 passed 0 failed (run alone: run_tests.lua stops at the
      unrelated soldier motion test). Live: reloaded (tw_live_reload sh:...), colony reset 22:27 local. Left: glance views.
      Perf: Generate 2-4 ms per hq on a cache miss (outlines per turn, numeric sort); depots use "can" (container on
      sleepers) so the container is always placed (Placed[1] checked). Camp slabs draw as ground (K.CAMP_GROUND, tier 0).
      Verified live after the map load: rebel and Combine settlements raise generated camps (server pieces = Gen + 1), the
      rebel hq rebuilt at outpost tier. A new shared file reaches the client only on a map load: put new data in files
      that already load (the reason the new sides live in sv_kits_field.lua).
      V6b (2026-12-08 06:10 UTC) Every faction builds (owner: "camps ... made for ALL races"; zombies were building plain
      box houses): K.FIELD_SIDES (sv_kits_field.lua, merged by sv_kits_gen) adds module-only styles blufor (FOB: tarps,
      containers, jersey walls, floodlights, trucks), opfor (militia: shacks, sawhorses, rubble berms), zombies (rubble
      heaps, wrecked cars, junk) and antlions (antlion hill, granite), tiers 0-2 each. Faction `Build` (sh_factions, <=16
      chars) picks the style, else Look; BLUFOR Build blufor, OPFOR opfor; a look with no style builds K.DEFAULT_STYLE
      (rebels) via K.BuildStyle. K.Slots draws a field build without a wall skin. C.Upgrade(s, style) also rebuilds a
      building not in its side's style, so the unstyled zombie boxes come down and return as nests. Verified: kits_test
      182 passed 0 failed, colony_test 70 passed 0 failed, full suite only the old soldier-motion FAIL; live reload ok in
      both realms. Unverified: BLUFOR/OPFOR pick up Build only on a map load (sv_acf_clans registers once); the wrecked-car
      "b" models and generatortrailer01 look (no render taken: no extra camera renders while the owner plays).
      V6c (2026-12-08 06:30 UTC) No slabs: props sit on the ground (owner via coordinator). A field build's slab is a
      Ghost piece (kept in the stages, neither solid, hit nor drawn: sv_structure Hulls, PieceAtPoint, tw_structure).
      Generated parts and decor carry Group (module index; a hand layout is group 0). TW.Structure.SeatPieces seats each
      group once, level, onto the lowest ground under its outline (S.Seat with no tilt), in both realms from the same
      brush-only probe (tw_structure GroundProbe: server ENT:Rebuild, client FromSnapshot), so physics and props agree
      and roofs stay on posts. Loose uniform props (decor-only modules, the yard) tilt up to 12 deg (SeatLoose, client).
      S.Seat(z1..z4, hx, hy, maxTilt) -> dz, pitch, roll is the shared helper (forts thread told). Verified:
      structure_test 57 passed 0 failed, kits_test 183 passed 0 failed, colony_test 70 passed 0 failed, full suite only
      the old soldier-motion FAIL; live reload ok, no errors. Unverified: the look (no render yet). Known: a building
      finished before this keeps its server slab while a client re-look draws it seated, until it is rebuilt.
      Fixed 06:20 UTC (owner: "the ground is slidy"): that mismatch made client and server floors differ (prediction
      fight). The server now marks each structure NW2 TW_Ghost / TW_Seated (tw_structure MarkGround, also swept over
      standing ones on load) and the client copies exactly that; TW_Seen carries both, so each building redraws once.
      Unverified: the feel (only the owner can say).
      Fixed 06:25 UTC (owner: "buildings just randomly dissapear or appear"): a rebuild (C.Upgrade) removed the old
      building at once. Now sv_colony_run TearDown strips it one stage every C.DEMOLISH_STEP (6 s) in ThumperDust, and
      only the bare plot is swapped for the new build. Unverified live (the owner's map reloaded at 06:22).
      V6d (07:35 UTC) No old structures anywhere: a side with no Build/Look builds K.DEFAULT_STYLE (sv_colony_run StyleOf),
      never the plain box kit. tw_base (handed over by the coordinator): sv_colony_run sets the base's NW2 TW_Build (style)
      and TW_HQ (hq standing or rising); cl_init draws the style's own depot props, untinted, each seated by one brush
      trace, and while TW_HQ swaps the console for a stand (crates; rock for zombies/antlions; Combine keep the console)
      whose top is the console's (65 over the origin), so the holo projector's anchor is unchanged; collision unchanged.
      Dev reloader: `tw_live_reload entities/tw_x/cl_init.lua` / `init.lua` (folder entities; include reads the folder,
      registered only if the file ran). Verified: colony_test 70/0, live_reload_test new checks pass, regression guard
      PASS; live probe `tw_live_report clbase` -> BLUFOR base 7 props with stand, zombie base 2 with stand.
      V6e (11:10 UTC) No visible culling in cl_structure_life (perf audit): lamps ease in/out over 0.5 s and dim to 0 at
      LIGHT_FAR (no cut, no swap pop when the nearest six change); window glows dim with the map's fog (FogKeep: linear
      fog start/end x max density; additive sprites are not fogged by the engine) and to 0 at GLOW_FAR. Verified: syntax,
      guard PASS, live reload ok with no errors. Unverified: the look (no screenshot while the owner plays).
      V6f (20:15 UTC) Release review: "no buildings on Genesis". Cause: tw_colony defaulted to 0 (and the owner's
      server.vdf held 0), so no base founded a settlement. Default now 1 (sh_config), COLONY.md and REFERENCE.md
      updated, live `tw_colony 1` sent. New list-only probe `tw_live_report colonyinfo` (sv_live_colony.lua; films
      nothing). Verified live on gm_genesis 30 s later: OPFOR hq+house standing, Combine raising its hq.
      The living_world dial (sh_broad.lua) now turns colony on from 0.4 (was 0.75) so its middle gives the default;
      full suite 24313 passed, 3 failed, none colony/broad (HeavyERA density, chassis pin, turret height).
      Paused 2026-12-09 02:56 UTC (owner: stop). Left: (1) check.py --internal over my files was stopped before it
      finished; (2) nothing of V6 is committed: the colony/kits/structure files are untracked and the loader, sh_config,
      sh_factions, sv_acf_clans and tw_base hold other threads' hunks too, so a commit needs the coordinator to sequence
      it; (3) unverified looks: seated camps, the base stand and depot props, lamp/glow fades (no screenshot taken).
      V6g (2026-12-12 19:55 UTC, judge round 1 on gm_marsh) Evidence handed in, nothing marked done:
      - "no site for hq" retried on the same ground: Reach ladder (sv_colony.lua C.Missed/Placed/WantAt, Candidates
        ring): each failed pass tries the next ring (1.5x, 2x, 2.5x radius) and 50% more slope (0.3 -> 0.75 at
        REACH_MAX 3); wet and blocked never relaxed; retry 10 s while climbing. colony_test 75/0 (5 new, red first).
      - BLUFOR home was stores under a tarp: house recipes now lean (tier 0) / shed or lean (1, 2) with blast wall,
        floodlight, stores. kits_test 184/0 (new "an army's home has a roof and a bed at every tier", red first).
      - Floating: in the judge's world.json the plan-stage rows (368, 349, 524) are Solid=false with the entity's
        default box [-8,-38,9,44]: no building there yet, only material crates on the ground (jdg6_pol_1). The slope
        rows read corners of the whole bounding box, which can lie between seated groups; jdg3/4/5 show every piece on
        the ground. Open: 407 rebels hq has two corners with no ground within 2048 (over water or a drop?) - unseen.
      - Not loaded live: this game session's tw_live channel is off (command unconsumed); takes effect next map load.
      - Judge's per-piece support check (sv_live_world Unsupported) on pb s 1751: 13 structures with 1-4 pieces with no
        ground. Real cause on our side: SeatPieces seated a group on the lowest of its outline's four corners, so a
        piece over a dip inside the outline hung. Now each group sits on the lowest ground under any of its pieces
        (each piece's centre and corners, the same points the judge traces). structure_test 58/0 (new dip check, red
        first), kits_test 184/0, guard PASS. Shared file: both realms agree after the next map load.
      - "no site for hq (reach 3)" all war (Rebels, gm_marsh, judge seed 408502098, swarm i68 world.txt T 188): Tried
        Cands 0, Floor Nodes 0 / Home false / Ground -33. The base stood on ground the walking graph never reached, so
        Candidates' home piece was nil and every pass (and Expand) returned nothing, whatever the reach. Now C.Home
        takes the floor nearest the centre out to the widest reach; candidates and expansion use that piece.
        colony_test 82/0 (island + expand checks red first; "no floor at centre asks once" became "no floor anywhere
        gives none, bounded asks"), kits 184/0, structure 58/0, guard PASS. Verified in engine: judge run.py --seed
        408502098 --maps gm_marsh --scenes 1 --duration 180 (scene seed 233172996, as i68), slot 18 / i72, tag
        colony_home: Rebels centre (-4719,-3754) Tried Cands 87 (wet 64, blocked 13, steep 3, overlap 3), HQ placed at
        (-5103,-4138,-65) by T 68, no "no site" row, no TW errors. Both HQs then stay at plan, "no money" (economy).
        Split done (economy thread out of the file): siting (Facing/Place, reach ladder, Home, Candidates, Open, Expand,
        Obstacles) moved verbatim to lua/tw/sv_colony_site.lua (145 lines, loader after sv_colony.lua, layers.py, both
        colony tests); sv_colony.lua 245 lines keeps Fund/Earn/Spend unchanged. colony_test 83/0; full suite 24821 passed,
        2 failed (horde hop-off, pack turret height: not colony); guard PASS. Not loaded live (needs a map start).
        Engine check of the split (tag colony_split): Rebels Cands 87, HQ placed, walls by T 188, no TW errors. Its one
        Unsupported piece (probe run colony_seat, i72 seatprobe.txt): hq 234 post 4, group 1, bottom -53 rel. origin,
        seating ground under all 5 points -47/-48 (buried 6 u, as a level group on its lowest ground should be); the
        judge's gap 138 because sv_live_world Gap starts 4 u above the bottom, inside the terrain, and the trace passes
        through to the next surface. Judge-side artifact; fix proposed to the coordinator (judge thread's file).
- [~] V5 (2026-12-07 19:42) **Owner 19:31: looks first, everything ("all hud elements and menu", buildings, forts,
      generated vehicles, requisition recolor missing parented props). Owner 19:39: "i want a NEW MENU", not a recolor.**
      Done: palette and fonts (cl_style.lua: graphite, brass accent, Roboto/Roboto Condensed which ship with GMod),
      new frame (cl_menu.lua: full screen over the blurred game, TWUI_Tab tabs on top, no rail), new Command page
      (cl_menu_command.lua: side tiles left, live TWUI_WarMap centre, alerts/controls/orders/campaign right), HUD
      status board (cl_hud.lua DrawScores: columns, rounded supply). Glance mailbox gained `menu [area]`
      (evidence_test 23/0) to film the menu. Seen: m3 (new menu), hud3 (board). Left, owner's verdict pending: the
      other tabs' pages, the war map look, a new icon (materials/tw/menu.png is the old cyan chevron), then buildings
      (owner 19:34: scaffold pieces not connected, z-fighting on finished buildings), forts, vehicles, recolor.
      19:43 owner rejected the full-screen version: "shouldnt be full screen", "same menus and ideas", "you also cant do a
      TON of things ... the menu is from a super outdated version". Inventory (19:45): every setting is in the menu
      (registry test), but these player actions and systems are not: tw_strike (he 120 / smoke 40), tw_request_armor,
      tw_spot, contracts, career, tw_watch / tw_battlecam, tw_debrief ledger, tw_trial, foundry, settlements,
      buildings, forts, outposts, supply runs. Proposed a windowed menu (Orders, Map, My side, Armory, Spectate,
      Records, Admin); mockup rendered with headless Edge from HTML (scratchpad mock_orders.html).
      19:47 owner: "you cant make a base of a damn faction you want ... you have to do commands". Built (19:55):
      windowed frame (cl_menu.lua: centred window max 1320x840, header with side/career/supply/regions/front, grouped
      rail Play / Watch / Admin, footer), Orders page (cl_menu_orders.lua: every player action as a card; barrage and
      smoke aim with a click), Bases page (cl_menu_bases.lua: pick any faction, click the ground to place it; join, go
      to, remove per base). Server: F.Pick (sh_factions.lua, factions_test 167/0 run alone), base_spawn takes
      `faction`, ENT:TakeFaction(recolour, chosen) in tw_base/init.lua — a folder entity, so the chosen faction only
      applies after a map reload. HUD columns sized to their widest cell. New icon materials/tw/menu.png (shows after a
      game restart). Seen: o1 (Orders), b2 (Bases, HUD). Left: Spectate/Records/admin maintenance actions in the menu,
      scaffold and z-fighting in game, forts, vehicles, recolor.
      20:00 owner away ("50% of the way towards release ... ripping out all this old lame and ugly placeholder stuff"),
      art direction 20:01: the loaded map's rustic, rundown, dark gritty look is the reference for everything.
      Done since: Records page has watch (tw_watch / next / stop, battle cam) and the debrief (w1); Systems has map
      rebuilds, campaign reset and director events, and every dependency now reads optional (y1). Per-base adjust panel
      (cl_menu_adjust.lua): strength, supply rate, give supply (new base_supply, NC.Grant: run_tests net checks), vehicle
      limit, allies (alliance numbers), pause. Building z-fighting: TW.Structure.Faces (sv_structure.lua) hides buried
      and pressed faces, pushes coplanar ones out 0.25 u per earlier face; BuildSurfaces uses it (structure_test 182/0).
      layers.py PASS (sh_ribbon, sv_dress, sv_dress_skin placed). Glance `menu <area> <button>` presses a button
      (evidence_test 24/0).
      Field builds (owner 2026-12-08 02:11Z: buildings are "super ugly cubes ... if we wouldnt build it in a real war
      zone i dont want to see it"): `lua/tw/sv_kits_field.lua` (Shared, after sv_kits; layers.py) gives combine,
      police and rebels a kit of real HL2 props at natural size per kind (Combine bunker01 + barricades + generator,
      booth barracks; rebel stacked containers, plank shack, container depot, chain-link yard; CP booths and barriers).
      Each part's piece is its model's bounds (sizes measured live, model_bounds.json), so collisions follow the
      props; K.Slots draws each part's model at scale 1 plus client-only Decor. kits_test 289/0, colony_test 198/0,
      colony_road_test 158/0, structure_test 182/0. Verified live on rp_salla (glance g12, g22, g42, h11, h31, h51).
      BUG FIXED (verified live by a client probe): a client's util.IsValidModel is false for a stock model nothing has
      loaded (cargo_container01, oildrum001: Valid false, File true), and a client cannot add to the precache table,
      so every skin/dress model not already loaded fell back silently to a textured box. sv_kits_field precaches its
      models on the server; tw_structure.lua `Have` checks the file before precaching. Window glows are skipped
      for field builds (they floated with no wall); the old Dress ring is off for them (scattered barricades); the
      beacon stands on the tallest part (k51: on the bunker roof). SKIN_VERSION 9. Buildings standing in a running game keep their
      old box pieces on the server until a map reload. Kits per-building texture/colour (kits_test) and the scaffold
      (sc1, sc2, sc5) are verified too. HUD board hides while the toolgun is out; supply buttons read Take/Give.
      Forts are already real props (combine_barricade_med02a, concrete_barrier001a; 23 standing, listed live); a cam
      shot cannot see them (props are sent only near the player, who is not moved). Not yet: police build unseen (not on map).
      Glance captures sometimes come back as 0 bytes; retrying after ~15 s works.
      Owner's in-game reports not yet worked (chat.json, 2026-12-07): vehicles spawn inside buildings and cannot drive
      through them; generated hulls throw error materials across the map, are only the hull, and turn small and
      strange; vehicles the player destroys leave no wreck.
      2026-12-07 22:20, round 2 (owner: "is nothing going on? i'm not seeing anything"; owner then allowed moving
      the player for filming while he is away):
      - Kill feed: top right, rounded plates with a strip in the killer's side colour (it sat under the toolgun's
        panel top left). Live, shot v2.
      - Builder's yard (K.FIELD_SITE, sv_kits_field.lua): pallets, crates, cinder blocks, beams, rubble, pipe, drums
        on every field build from foundation through frame; slot.Until hides it at walls. kits 301/0 (yard check
        added), structure 182/0; live shots w2, v6, v7. SKIN_VERSION 13. Building generation now belongs to the
        thread "Generate living war camps and buildings" (coordinator, 2026-12-08).
      - Distant war (cl_ambience.lua): soldiers' firefight events now draw tracer bursts; flashes are larger and
        last longer; a vehicle death leaves a 45 s smoke plume. Bug found: an effect at its true place past the map's
        far clip never drew (rp_salla, 21000 u); now every effect is drawn at PROXY 5000 along the sight line,
        scaled to the same screen size (boosted up to 4x with distance), fog off. Check added in ambience_test.
        Verified with a test probe firing events 15000 u away: shots f2 (before, nothing) and f64 (after).
      - Test stubs brought up to date: net_smoke (player GetActiveWeapon, vgui.GetWorldPanel, chat follows the
        no-chat rule of 12-05), bench mock GetSequence, soldier_vis stubs, drop/ride source checks. net smoke 94/0.
        Still red and not this lane's: run_tests halts at world_test (sv_world.lua GetVelocity on a stub), a soldier
        motion check, and kits gen (the new buildings lane).
      - Forts filmed up close (player moved with the owner's leave, then put back at 10024,-4848,838): walls are
        combine_barricade_med02a (65) and concrete_barrier001a (14) in arcs with a gate; they pass the war-zone rule.
        The white grid seen in his view was his duplicator tool's highlight (gone in a cam shot), not TW.
      - Console-only audit: all 65 server and 18 client settings are on the menu's settings page; every player
        command is on a menu button (faction tools via faction_make/faction_row/faction_update). Left console-only
        on purpose: tw_status, tw_debug, tw_trial, tw_vnav_draw, tw_ways_show, tw_compat, tw_faction_vehicles
        (admin diagnostics). Fixed: the battle cam told players to type tw_battlecam to leave; Jump leaves it now
        and the hint names the player's own key. Regression-guard comment warnings left in sv_kits.lua,
        tw_structure.lua, kits_test.lua (buildings lane) and sv_world.lua.
      - Air traffic (new sv_air.lua / cl_air.lua, net tw_air; air_test 141/0): before, TW fielded no aircraft of its own
        (only the rare cargo dropship). Now when a Combine-look side launches an assault, a dropship and a gunship
        escort fly from its HQ over the zone and on out of sight (once per 40 s per base), and a gunship patrols
        each Combine assault target every 150 s. Client-side models on a fixed climb-cruise path with engine loops;
        cruise 900/1100 above the zone (rp_salla's sky ceiling is z 3594), and a fog-free engine glow and blinking
        beacon so they read through the map's fog. Live shots c2, d3, e2, e3. Other factions: no aircraft yet.
        The client logged "Couldn't include file 'tw\cl_air.lua'" once (loader rerun before the server sent the new
        file); the live reload of cl_air was OK and it clears at the next map load (unverified until then).
      - Air lights pinned to the hull: engine glows and the beacon sit on the models' attachments (dropship FootThruster_L/R
        and RearThruster_L, gunship exhaustl/r and rotor); before, a fixed offset from the origin floated the beacon ~100 u
        ahead of the dropship. Live shot g6. Menu restyle written (warm worn-steel palette in cl_style, UI.Grime/UI.Rivets on
        the frame, header, rail, footer); not filmed yet, because the glance menu verb pops it on the owner's screen.
      2026-12-08, live complaints (owner playing; standing rule: always hot reload):
      - Unseeable shooters: real-gun vehicles engaged across the whole map (MapSize, ~60000 u) on a map fogged out at ~2500 u.
        TW.Truth.Sight() (sv_truth.lua) reads env_fog_controller (fogenable/fogstart/fogend/fogmaxdensity/farz via
        GetInternalVariable, verified live) and TW's fog weather (1100 u); Unit:EngageRange and tw_soldier ViewRange are
        capped to it. truth_test 10/0. Live.
      - Close tracers: soldiers' TracerName is TW's "tw_tracer" (cl_tracer.lua, effects.Register), the distant war's spark
        streak at true size. ambience_test 152/0. Live, not filmed.
      - Fort voice line called PlaceOf before its definition (93 errors); moved below it. Live.
      - Freeze: tw_live_report slowticks 90 showed 100-447 ms ticks with only 1-5 ms in all Lua hooks and entity methods, no
        paste or job: engine-side (physics, ~400 NextBots) or GC. Handed to the framerate thread.
      - Stuck on trees: the stall hits are static props, which the brush-only lane traces already see; stuck units are on
        route=std (the soldier navmesh) 75-1131 u off their waypoints. Handed to the vehicles thread.
      - Soldier cap: 403 live on a 200 cap (WarScale x3 plus war squads). Every max is now a true ceiling (sv_governor.lua
        MaxNPCs/SquadsPerBase, sv_infantry.lua NPCCap); a war only shrinks to fit a small map. war_size 148/0, inf_war 151/0.
      - Settings overhaul (owner: "players give hard limits and broad strokes, mod does all the specifics"; approved the
        8 sliders): first menu page "The game" = max_npcs, max_units, pace, lethality, player_role, living_world,
        spectacle, enabled, war_rounds (sh_config "main" group). sh_broad.lua derives each dial's detailed settings on
        change (50 / role 1 = shipped defaults; pace's vehicle gap 60 s -> 12 s floor at the middle, SPAWN_GAP_MIN; the
        spawn_interval default is 12 to match). Other pages are headed "Advanced and debug". broad_test 185/0. Live;
        the menu page itself not yet filmed.
      - Battle cam did nothing without a vehicle hit in 8 s: TW_Action now falls back to the busiest soldier fight
        (TW.Watch.Busiest, a sample of 80 fighters), held 5 s; the cam shows "waiting for a fight" when there is none.
        watch_test 141/0. Live, not filmed.
        A cam left on drove the body blind under the orbit (owner: "slidy broken ground", cleared by dying): any move,
        fire, use or crouch key now leaves it, CreateMove holds the body still while it shows, a respawn ends it, and
        tw_watch state clears on every spawn. ambience_test 156/0. Live.
      - Yellow flashes (unverified which): tw_tracer is not drawn within 48 u of the eye (a shot at the viewer filled the
        screen); far-fight glows are capped to 0.12 rad on screen and skipped within 3000 u of the camera (battle cam).
        ambience_test 155/0. Live.
      - Scars (cl_scars.lua): four kinds sent with each mark (sh_memory M.SCAR_KIND: scorch, blood, crater, burn) and a
        weight 1..7; drawn as layered decal textures in static IMeshes rebuilt at most once a second (was the costliest
        client hook, 0.9 ms a frame). No scar in water (sv_memory M.Scar). memory_scars_test 16/0. Live.
      - Aircraft (cl_air.lua): lights are read from bone offsets cached at spawn and stand in at LIGHT_PROXY past the
        map's far plane, which follows the fog. air_test 145/0. Live.
      - Contract HUD removed (cl_hud DrawMark/DrawContract/DrawCareer, warmap ring); contract_test asserts it stays gone.
      - Quiet game: every TW note goes through TW.Print / MsgN / Msg / MsgC (sh_config), silent unless tw_debug_print 1
        (menu: "Console notes"). quiet_test fails on a raw printer in shipped lua (debug command files excepted).
      - Projected HUD (owner 2026-12-08: holographic, projected in space, clean 2D where depth must not matter, flickering
        half-working; far-away screen marks = faint flashing lights only). cl_holo.lua (look, pure rules: flicker dips at
        most 2.5/s and never below 45 %, Handover near plate -> far light, Pulse), cl_holo_notice.lua (notices; preload
        from TW_PreloadStep/Done/Total), cl_holo_hud.lua (base plates, aim card, clock, alarm). Plates are for real bases only
        (owner: zones are seen by their built rigs; cl_extract's zone signs removed). Each base's projector light is
        always on, the same at every distance; only the plate fades (Handover). Fog: the projection is
        its own light (fog off while drawn); beams are depth-tested. Base plates not yet seen live (no war running).
        Plates and the aim card are drawn whole over foliage (cam.IgnoreZ) but only while a sight trace (H.Seen, MASK_OPAQUE,
        10 Hz, 0.25 s fade) is clear, so walls still hide them. All text in the projected style (owner): cl_hud scoreboard,
        feed and radio on Glass panes; tw_base's outlined label hidden under holo (the plate shows it, with the depot line);
        fort labels in TW.Holo.Text2D; cl_style palette, fonts and finish are the projected ones (palette_contrast_test
        rewritten for it: WCAG AA kept, accent = projector light, no brass or grime). Officer tags (cl_nemesis) and the
        show screen (cl_battlecam_screen) are passed to their threads. Menus not filmed (not opened while the owner plays). Client settings hud_holo,
        hud_calm, hud_contrast, hud_notice_time, hud_notice_pos. holo_test 147/0. Live, seen in two captures. Left: the
        scoreboard and kill feed in the new look; captions for notices if they ever play a sound.
- [~] V4 (2026-12-07 19:24) Forts built by someone: a piece goes up only at the first free slot with a crew member within
      BUILD_REACH on its floor (F.Builder), rises over 6 s (was 2) to hammer blows (F.KNOCKS). fort_test run alone
      (with sv_works loaded): 213 passed, 0 failed. Loaded fresh at the owner's map restart, no TW errors; not yet seen
      (no war running). Left: screenshots of a scaffold and of a fort piece going up beside its builder.

**Zoom-out 2026-12-07 18:40: read `dev/HANDOFF_LEVEL7_BUILD_OPUS.md` "Read first" before anything below.** Commit
what exists, one play session for every owner-present check, then wave 0 of `dev/PLAN_PROTOTYPE.md` (F7-1 is built as
the "Soul and event" contract there). No level 8.
- [~] W0 (2026-12-07 16:50) Prototype wave 0. Done: `lua/tw/sh_contracts.lua`, `dev/tests/contracts_test.lua` (28
      passed), layers.py, `dev/lanes/README.md`. Left, needs a shell on his PC: loader line `Shared("sh_contracts.lua")`
      before `sh_memory.lua` and a touch of the autorun, `check.py --internal`, the guard, C0 rename, commit.
      (19:15: guard and H6-4 commit done on his PC; the loader line and C0 left to the session working V1 above, which
      holds the loader, sv_kits.lua and tw_structure.lua right now.)
- [x] B-hulk (2026-12-07 19:05, from his screenshot: a wrecked "Rebels fighting vehicle Mk I" stood as a burning black
      sphere) `M.HulkPart` chose a chassis wheel (`sphere1x1`, hidden by alpha 0, not NoDraw) as the hulk. Parts drawn
      with alpha 0 are passed over. hulk_break_test red, then suite 23394 passed, 3 failed (the known three); live
      `tw_live_reload tw/sv_acf_memory.lua` Ok, no new error. Commit 463320e. Hulks already laid keep their sphere
      until broken. Unverified on screen: the next light vehicle's wreck.

**Owner direction 2026-12-06 (the vision; supersedes the order of everything below, keeps its rules).** `dev/VISION.md`
is the page the whole mod is built from: every map is a place nobody ever lived in; immortal souls are reborn into it
without their memories; only the chronicle remembers. First plans under it: `dev/PLAN_HL2.md` (the look, the Alyx
feeling) and `dev/PLAN_ACF.md` (ACF, the first outside mod used as its author meant).

**No stage gates on the owner's side (owner, 2026-12-06: "I don't want any stages, I want to start and then look back
and be done with no mistakes on the way").** Work the queue below top to bottom without asking him. A step is done
when its check output is pasted under it. Nothing unverified goes live in his game: pure logic is tested headless
first, a live reload is followed by a report.json check and is put back if it errors or slows the tick, and anything
only a screen can judge is looked at by the overseer before it is called done (with the glance method,
`dev/docs/LIVE.md` "Seeing", owner 2026-12-07). A decision that is his alone goes under
"Questions for the owner" and work continues with the next step.

**Owner direction 2026-12-06 18:48: "I need to get to the prototyping phase and feel the entire new idea at once."**
`dev/PLAN_PROTOTYPE.md` reorders V2-V9 for that: the thinnest visible slice of every Part on one map, built by seven
lanes in parallel against five frozen contracts, then integrated by the overseer. Its waves supersede the order of the
queue below; the queue's items and checks stay.

**Owner direction 2026-12-06 22:51: "make acf optional. Let's go all in on this vision that requires no dependencies
but has optional modules."** GMod is the only hard dependency; ACF (with CFW and Wire), SProps and every other addon
are optional modules (`dev/VISION.md` "No dependencies", CLAUDE.md, `dev/PLAN_PROTOTYPE.md` 1c). Every TW vehicle
runs through ACF today, so a bare-GMod body and drive (lane Veh5) is now on the critical path.

**Owner direction 2026-12-06 22:54: "incorporate all half life npcs into the base version. Every available one. I want
MAYHEM. And I want to focus on optimizing that!"** `dev/PLAN_PROTOTYPE.md` 1d: every Half-Life 2 NPC as a TW archetype
on the lightweight body (lane L8), and a measured MAYHEM performance lane (P) from a swarm ramp bench.
Owner 22:56: "I want them MUCH better than half life 2 ... It's 2026": each keeps its Half-Life 2 identity (what it is,
what hurts it, its tells) and is far better at it (VISION "Quality", PLAN_PROTOTYPE 1d).

**Owner direction 2026-12-06 23:02: no depth loops.** `dev/FOUNDATIONS.md`: eight foundations at their smallest correct
size first, three facts checked (tw_soldier create/remove cost, where TW persists, a map material on an SProps model),
depth only after all eight exist.
Built since, every pillar a level at a time (FOUNDATIONS.md "Level 1/2/3 built"): level 1 `sv_truth.lua`, level 2
`sv_know.lua` + `cl_know.lua`, level 3 `sv_rules.lua`, level 4 `sv_apply.lua` (each decision applied where the game
already does that job). **Level 5 (the player sees): handoff `dev/HANDOFF_LEVEL5_OPUS.md` (2026-12-07).**
Level 5 built 2026-12-07 (row 845, dev/FOUNDATIONS.md "Level 5 built"): read on his machine by `tw_live_sees`.
Follow-ups for Sonnet, top to bottom, one at a time (each: test first where it is logic, then `tw_live_sees` live):
- [x] F5-1 (cause found 2026-12-07, level 6; the fix is F6-3) Scars stay on his screen. A kept scar was gone from his screen before any cleanup (FOUNDATIONS "Level 5
      built", History). First find why (read r_decal_overlap_count and r_decals on the client; film five scars after a
      fight on the same spot with `tw_live_sees scar`), then fix inside History/TW.Memory. Check: `scar_before.jpg` shows
      the scorch after a fight over it.
- [x] F5-2 (cause found 2026-12-07, level 6: the engine's BecomeRagdoll branch; fix withdrawn, F6-2) A killed soldier stays a server entity 2.0 s after OnKilled (tw_soldier.lua OnKilled asks 0.2 s). Find what
      holds it, fix. Check: `tw_live_sees shoot` reads GoneAfter about 0.2.
- [ ] F5-3 `TW.Apply.Scarred` counts only scars laid: TW.Memory.Scar returns whether it laid one. Check: apply_test.lua.
- [ ] F5-4 Load `sv_live_truth.lua` and `sv_live_sees.lua` through the loader (DevServer in
      lua/autorun/tw_total_warfare.lua), not only by `tw_live_reload`. Check: both commands exist after a map load.
- [ ] F5-5 Players B staged: `tw_arena combine 6 rebels 6 6000` with him facing the far side, `tw_live_sees look` every
      3 s while fighters cross into view. Check: FrozenWhileOnScreen stays 0, or the lag is measured.
- [x] F5-6 (2026-12-07, level 6: 8 squads took sweep/cover live; the cell chosen is not cover from the enemy, F6-1) Map live: a side with no known enemy (fresh arena beyond hearing), `tw_live_rules search` at once. Check:
      orders tagged `post` and that squad's ToGoal shrinking in two looks.
- [ ] F5-7 Vehicles' detail onto `R.IsBody` instead of `TW.HumanSees` (one sight rule for soldiers and vehicles).
- [x] F5-8 (done 2026-12-07 19:27, rp_salla, him playing focused: looks f58a/f58b Unfocused 0; ClientFPS 24 then 30.3,
      avg 39.9/32.4 ms, worst 100 ms, with 210-224 soldiers (SoldierCap 600; it read 203 at 19:26). A look taken while
      he was in another window read Unfocused 47 of ~57 frames, FPS 19: background-limited, not a reading. Open perf
      item: 24-30 FPS on the host with ~220 soldiers.) Client frame rate: `tw_live_sees look` while he plays in the window; Unfocused must be 0.
- [x] F5-9 (2026-12-07: hits are dealt by the world; DamageCredit gives no player) `tw_live_sees shoot` leaves no trace on the player: no aggro with the side and no campaign career credit
      (level 5's runs gave both; HANDOFF_LEVEL6_OPUS.md Traps). Check: his rank and TW_Aggro unchanged after a run.
**Level 6: handoff `dev/HANDOFF_LEVEL6_OPUS.md` (2026-12-07); what level 6 is, is its first question.**
Level 6 decided and built 2026-12-07 (row 846; dev/FOUNDATIONS.md "Level 6: the path's end holds on his screen" and
"Level 6 built"): the last clause of each pillar's path, true on his screen at its smallest size, shown with glance.
Next Opus session: `dev/HANDOFF_LEVEL7_OPUS.md`. Sonnet slices, top to bottom, one at a time (logic: test first under
LuaJIT; then live reload, report.json errors must stay 5, and a glance view of the result with the picture read):
- [x] F6-1 (done 2026-12-07: R.Post, rules_test; seen: the watch post on the prison wall, views w1/w2) Map: cover and watch posts counted from the threat. `R.Order`'s post for a side with a target out of reach
      is today the nearest cell of use "cover"/"watch" by `R.Uses` (cells seen in every direction); live, that cell was
      a terrace corner hidden by two walls and open toward the enemy (FOUNDATIONS "Level 6 built", Map, views m2/m3).
      Smallest correct form: pass the target's cell; "cover" = the nearest cell to home NOT in the target cell's seen
      set (`TW.Know.Map` visibility words), "watch" = the nearest cell that IS in it and sees at least the median; no
      target cell: today's rule. File: lua/tw/sv_rules.lua (R.Order, R.Nearest) and lua/tw/sv_apply.lua (A.Search
      passes the cell). Check: rules_test.lua new cases (a cell hidden from the target wins over a nearer one seen by it)
      fail first, then pass; live: `tw_arena combine 6 rebels 6 6000`, wait 20 s, `tw_live_rules search` then glance
      `state` at once (orders carry `Goal`), `cam` at eye height on one cover goal facing the target: the target's
      side must be blocked in the picture.
- [x] F6-2 (decided 2026-12-07: the engine's 2 s carry the falling body; soldier_death_test green) Bodies: the dead bot's 2 s. Cause known (FOUNDATIONS "Level 6 built", Bodies). Before any change, a second
      view: `tw_live_sees shoot -1` and `tw_live_sees shoot -1 engine`, three each, on soldiers in the open (read the
      `Pos` from sees.json and add a `cam` 300 u above it), with `tw_live_reload` of a tw_soldier.lua that has the
      0.2 s line (dev/tests/soldier_death_test.lua is that target and is red now). If the body never shows with the
      line, leave tw_soldier.lua as it is, close this, and delete nothing; instead make sure a dead bot (Health <= 0)
      is not counted by `Inf.NPCCap` and the rows (grep `FindByClass("tw_soldier")` users that count). If it shows,
      ship the line. Check: soldier_death_test.lua as decided, report errors 5.
- [x] F6-3 (done 2026-12-07 with his answer: drawn by TW, 512 kept; seen h11-h17) History: a mark that lasts. Decals go under the engine's 2048 budget, oldest first (verified, level 6), and
      the kept list is a ring of 48 that a busy fight empties of old scars. Waits for the owner's answer on the form
      (Questions for the owner, "Level 6"). Default if he says "your call": the client draws each kept scar as a
      scorch quad on the ground (no entity, no decal budget), scars sent in the memory snapshot (sh_memory.lua
      NET_VERSION 3, memory_test.lua first); drawn only within 3000 u. Check: glance `l6s1`/`l6s4`-style pair (cam
      120 u above a scar before and after a 60-soldier fight next to it) shows the scorch both times.
- [x] F6-4 (done 2026-12-07 19:27 without the arena: the live war on rp_salla, him alive; three looks f65/f58a/f58b:
      FrozenWhileOnScreen 0 with SoldiersOnScreen 24, 26, 23) Players B: he alive and looking down the field, `tw_arena combine 6 rebels 6 6000`,
      `tw_live_sees look` every 3 s while the far side walks into view. Check: FrozenWhileOnScreen 0 with
      SoldiersOnScreen > 0.
- [x] F6-5 (done 2026-12-07 19:26: rp_salla loaded at server time ~0, no tw_live_reload since (reload.json T=1666 is the
      previous map); at T 254 `state` -> tw_evidence/out/f65.json 50 KB, `tw_live_rules` -> rules.json, `tw_live_sees look
      f65` -> sees.json, all within 8 s) Loader: sv_live_truth.lua, sv_live_sees.lua and sv_evidence.lua load with the dev files (F5-4 extended to
      the mailbox). Check: after a map load, `tw_live_rules`, `tw_live_sees look x` and a `state` request all answer
      with no `tw_live_reload`.
- [~] F6-6 (code and know_test done 2026-12-07; the live half needs him alive and fighting) Minds: "they search where he was". Smallest form: a side he is hostile to (TW_Aggro) gets
      him in its Known as an enemy (sv_know.lua, same record as an enemy side's last seen/heard), so R.Target can pick
      him. Test first in know_test.lua; live only with him playing and choosing to fight.
- [~] F6-7 (2026-12-07 19:30: Players B and Cost done (F6-4, F5-8); Minds left: asked in game chat at 19:27 ("pick ONE
      side, shoot a few, hide, type hid"); no answer in 4 min, his view showed him building with AD2. He is on Combine,
      Hostile {Rebels 0, OPFOR 0, CP 0}. Owner bug report in chat, previous map T 1392: "there is soldiers stuck running
      into map objects and shoot".) The live checks left for level 6, one session with him playing: Players B (F6-4); Minds:
      he shoots at one side and hides; `tw_live_know` shows `player <id>` under that side, and a glance at the
      side's squads 20 s later shows them where he was; Cost: `tw_live_sees look` with the window focused.
- [x] F6-8 (done 2026-12-07 15:55: sv_know_players.lua, 33 lines; sv_know.lua 315; know_test 9 of 9; loaded in the loader and live) sv_know.lua is 335 lines (was 309): split the Minds part (SyncObservers' player records, K.HostileTo) into
      its own file, no change in behaviour; know_test must stay 9 of 9.
- [ ] F7-1 (level 7, headless) History: a soldier killed by a player is a chronicle entry naming him at the place
      (sv_memory.lua Record; sh_memory.lua CleanEntry and Line), test first in memory_test.lua. Check: the entry survives
      Clean and a save round trip; memory_test green; suite as H6-3.
- [~] F6-7 Minds result (2026-12-07 19:33, rp_salla): he shot Rebels (Hostile Rebels 56), hid, typed hid; Rebels'
      Known "player 2" stayed at T 387 (old) and their nearest squads retreated 3.2-3.7 km off. Cause: rp_salla has no
      navmesh (know.json Map NoNav true, Cells 0; Rows InACell 0 of 235), and K's cells are built from the navmesh only,
      so no side sees anything and only the 1000 u muffled hearing is left. The war itself runs on the grid (5109 nodes).
      Fixed 2026-12-07 19:55, commit c53ca29: `lua/tw/sv_know_grid.lua` (included by sv_know.lua, not the loader) builds
      the cells from TW.Nav's nodes when there is no navmesh, sight by eye-to-eye traces within K.GRID_SIGHT 6000 u,
      sliced under K.BUILD_MS; K.MapStale rebuilds an empty map once the grid is ready. know_test red, then 16 passed;
      truth 4, rules 68, apply 4, evidence 23, contracts 28 unchanged. Live on rp_salla: 3733 cells, built in ~4 s CPU
      over ~20 s, SeenPerCell 62, InACell 0 -> ~225 of 250, no errors; know 0.6-0.8 ms, rules 1-4 ms a run; tick avg
      15.0-15.6 ms, worst 80-161 ms steady, with 300-466 ms peaks right after the build finished and after a reload
      (cause unverified: first rules pass over the new cells, or the GC of the build's tables). Heap growth 9-10 MB/s
      vs 6-8 earlier with fewer soldiers: not attributed. check.py: no new FAIL (naming back to the known 12 after
      renaming the new file's locals). Still owed: the Minds behaviour itself (he shoots one side, hides; that side
      learns him and goes where he was), now testable on this map.
- [~] F7-2 result (2026-12-07 19:38, rp_salla): he killed one soldier (T 720), went ~4 km away (fell under the map),
      came back to 2694 u. Reference: the kept scar nearest his kill, (3992, 14019, 555), listed in state NearScars both
      times. Glance cam `3992 13750 900 52 90` (scar dead centre): away_1 and bkcam_1 both plain snow, no scorch, though
      he was inside SCAR_RANGE (3000 u) the second time: a scar the server keeps is not drawn. Unresolved: whether the
      client got it (cl_memory finds its ground once on receipt, when he was ~4 km off). The victim's exact spot was not
      found (truth.json gives counts only); a deaths list with times in `state` would make this check exact.
      Also found: a `shot` and a `cam` queued in the same second come back as one picture (bk_1 and bkcam_1 are
      byte-identical); a lone `shot` a minute later (solo_1) differed, so only the paired case is wrong. Until fixed,
      queue `shot` and `cam` at least one capture apart. Owner reports in chat this session: "ar2s dont use the right projectile tracer"; "i was under the map
      ... there was some people down here" (TW soldiers under terrain: report UnvoidLog); "there is soldiers stuck
      running into map objects and shoot" (previous map).
      Cause found and fixed (b62ea70, 2026-12-08): not the client's copy. The client held the same 512 scars as the
      server (sees: same oldest scar) and drew ~114 a frame, but rp_salla's snow is drawn after
      PostDrawOpaqueRenderables and covered them, even lifted 30 u. A/B on his own screen with the new dev probe
      (`cl tw_live_cl_scarprobe aim 0 [t]`, cl_live_sees.lua): a red box at his aim was invisible in the opaque step
      (eye1, eye3) and solid in the translucent one (eye2). Scars now draw in PostDrawTranslucentRenderables;
      memory_scars 7/0. Owed: one look by him at a real scorch on snow (asked in chat, not done yet).
      Evidence tool fault: `cam` pictures do not reliably show TW's hook drawing (a red box seen once of four, none
      after the fix); judge drawn marks from his own view (`shot`), not `cam`. Also the scar cap: 512 kept, ~6 new a
      minute here (Scarred 691 -> 697), so the list turns over in about an hour; the kill scar of 19:38 had already gone.
      Owner reports 2026-12-08: "damn my framerate" (2-20 FPS measured, 43 after he lowered soldiers to 64); "RAC ammo
      is outside the tank and keeps getting suppleid"; "vehicles keep getting stuck on trees"; soldiers "really getting
      stuck on fences"; "zombies still build the old awful houses". New server errors: sv_extract.lua:109 and :287.
- [ ] F7-2 (level 7, owner present) Live: he kills a soldier, walks away and back; glance `cam` on the place before
      and after, `state` lists the scar; `tw_live_know` shows him under the side. With F6-7 in the same session.
Haiku steps (mechanical, no judgement; stop and report on any difference):
- [x] H6-1 (done 2026-12-07 17:30, cloud copy: one new row, `lua/tw/sv_know_players.lua`; the shoot arguments do not appear because REFERENCE lists no dev-tool subcommand arguments; `docs_ref.py --check`: "dev/docs/REFERENCE.md is current") `python dev/tools/docs_ref.py`, then `git diff --stat dev/docs/REFERENCE.md`: the shoot arguments
      (`-1`, `engine`) appear; commit nothing.
- [x] H6-2 (on his PC 2026-12-07 18:55: guard exit 1 on 43 GMOD_CONTEXT_COMMENT warnings only, no errors; check.py
      --internal as the cloud copy plus two: REFERENCE.md out of date, and sh_ribbon/sv_dress/sv_dress_skin.lua (untracked
      since 2026-12-03) in no layer. Suite here, soldier_vis and world_test skipped: 23393 passed, 3 failed: ride, drop,
      and "armour HeavyERA differs from ACF-3: Density toolkit=10 installed=7.056" (the installed ACF-3, unseen by the cloud).
      Earlier, check.py done 2026-12-07 17:30, cloud copy: lua compile PASS 435 files; tests FAIL (known crash, soldier_vis GetSequence); net smoke FAIL no summary (known); chaos PASS, escaped 0; bench smoke FAIL GetSequence (known); REFERENCE PASS; localization PASS; naming FAIL 12 (known); layers FAIL baseline only after adding sv_know_players to layers.py CORE (was a new 'in no layer'); static scan PASS; addon.json PASS; ship layout PASS 178 files. Guard not run: it is outside the folder this session could open) Run `python dev/tools/check.py --internal` and `python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools`;
      paste the last 5 lines of each under row 846. Expected: the 6 known FAILs of the level-6 handoff, nothing new.
- [x] H6-3 (done 2026-12-07 17:30, cloud copy, soldier_vis_test and world_test skipped as at level 4: 23194 passed, 7 failed; new from level 6: hulk_break_test still counted an engine decal for a hulk's scar, test updated to the owner's decision (kept scar, no decal); voice, tips x2, slow steps fail only on Linux (`dir /b`, CRLF in text mode). After the fix, with a `dir` stand-in and LF endings: "23199 passed, 2 failed" (ride, drop, old)) Run `luajit dev/tests/run_tests.lua` (the whole suite: the session that changed sh_memory.lua, sv_memory.lua,
      cl_memory.lua, sv_rules.lua, sv_apply.lua, sv_know.lua and sv_live_cmd.lua could only run parts of it) and paste
      the last 5 lines under row 847. Stop and report on any FAIL.
- [x] H6-4 (done 2026-12-07 19:00 on his PC, commit fd293af, 23 files; two context comments in soldier_death_test.lua and sv_live_cmd.lua made context-free first) Commit only these, in one commit, if H6-2 and H6-3 show nothing new: dev/FOUNDATIONS.md,
      dev/HANDOFF_LEVEL6_OPUS.md, dev/HANDOFF_LEVEL7_OPUS.md, lua/tw/dev/sv_live_sees.lua, lua/tw/dev/cl_live_sees.lua,
      lua/tw/dev/sv_evidence.lua, lua/tw/dev/sv_live_truth.lua, lua/tw/dev/sv_live_cmd.lua, lua/tw/sv_rules.lua,
      lua/tw/sv_apply.lua, lua/tw/sh_memory.lua, lua/tw/cl_memory.lua, lua/tw/sv_know.lua, dev/tests/soldier_death_test.lua,
      dev/tests/memory_scars_test.lua, dev/tests/rules_test.lua, dev/tests/know_test.lua, dev/tests/memory_test.lua,
      dev/tests/live_reload_test.lua, lua/tw/sv_know_players.lua, and sv_memory.lua only if `git diff` shows no lines but the level-6 ones. Never
      STATE.md, PLAN.md, LIVE.md, REFERENCE.md, the loader or tw_soldier.lua. Looking at
anything is done with the owner's glance method (`dev/docs/LIVE.md` "Seeing"; mailbox `lua/tw/dev/sv_evidence.lua`).

Vision queue:
- [x] V0 The vision, the look plan and the ACF plan are written (`dev/VISION.md`, `dev/PLAN_HL2.md`, `dev/PLAN_ACF.md`).
- [ ] V1 Reading, pure: `lua/tw/sv_reading.lua` sorts ground into what it is good for (interior, roof, street, open,
      choke, edge, wall) from injected ground and trace queries. Check: `dev/tests/reading_test.lua`, suite, guard.
      Written 2026-12-06: `R.Spot(x, y, zHint, ctx)` (at most 17 ground probes, plus optional `ctx.Line` and
      `ctx.Sky`), `R.Tally`, `R.USES`; not in the loader (V2 adds it). `reading_test` alone, under Lua 5.5 (lupa) in
      the overseer's workspace: 29 passed, 0 failed. Unverified, owed on the PC before the box is ticked: the same
      test under LuaJIT inside the suite (`luajit dev/tests/run_tests.lua`; the line is added after placer_test) and
      the regression guard.
      Tried on real maps, 2026-12-06 (owner: "actually try these on some hl2 or super heavy roleplay maps"), with the
      dev tool `lua/tw/dev/sv_live_reading.lua` (`tw_live_reading [cx cy half [z]]` -> `data/tw_live/reading.json`,
      traces only; `tw_live_maps`, `tw_live_map <name>`). No Half-Life 2 map is installed on the owner's PC (no d1_,
      d2_, d3_, ep1_, ep2_ names among 276 maps); the one rp_ map is rp_woodland_warzone.
      - gm_genesis, whole map at 1024 u: 3202 spots in 405 ms, no errors, tick 13.9 ms; the picture at z -8192 shows
        the island, its shore as edge, the canal and the west road as street.
      - rp_woodland_warzone (TW nav source "grid", 5194 nodes), whole map: 959 real spots (open 610, edge 169, wall
        126, roof 15, interior 14, street 11, choke 9, water 5) in 177 ms. The north-west base at 100 u (centre
        -8100, 9200): two blocks of interior ringed by wall with an open yard between, chokes at the gates and inside
        corridors, a long roof on the south side, streets to the west (2446 spots, 341 ms).
      - Three faults found there and fixed: the forest read as built walls (one stopped direction is a post or a
        trunk; a side now needs two neighbouring directions); a hillside and a bunker wall read alike (Probe and
        Line now also say built or grown; a spot carries Made and Built); the tool counted the space under the
        terrain as 879 floors (a lower floor with open sky over it is skipped). `reading_test` after these: 33
        passed, 0 failed (Lua 5.5).
      - Unverified: nobody has looked at these places on screen (the PC was locked), so "the picture matches the
        map" rests on its shape alone. Owed: screenshots at a few sample spots of each kind.
      Six roleplay maps, 2026-12-06 (owner approved: "do all of it for me"). Fetched through Garry's Mod's own
      Workshop download on the host's client (`tw_live_ugc <id>...`; the server realm has no
      steamworks.DownloadUGC), mounted with game.MountGMA, then loaded with changelevel: verified, the mounts
      survive a level change. Nothing was subscribed on the owner's Steam account. Maps: rp_city17_build210
      (150899249), rp_city8 (132913036), cmdr_nova (Nova Prospekt, 3039507013), rp_newexton2_v4h (1318768443, its
      content pack 1565323177), rp_southside (2010286798), rp_nycity_day (2934269060). Each loaded with 0 TW errors.
      Whole-map readings (61 columns), files kept by the overseer:
      - rp_city17_build210 at 353 u: 620 spots, interior 94, wall 148, edge 131, choke 41, street 35; 518 made floors.
      - rp_city8 at 350 u: 310 spots, 101 interior, 88 wall; 283 made floors (dense Half-Life 2 roleplay blocks).
      - cmdr_nova at 531 u: the prison blocks as interior and wall, the coast as edge and water.
      - rp_southside at 512 u: a city block of mixed interior, roof, street and choke beside a harbour.
      - rp_nycity_day at 527 u: two city halves split by a river, the bridge across it read as edge.
      - rp_newexton2_v4h at 544 u: an island; the town reads mostly as open.
      Faults this showed, owed before V2:
      - A regular grid is too coarse for a dense town (New Exton's streets vanish at 544 u; City 17 needed 353 u).
        The live reading should sample where people can walk (the nav graph's nodes), not a fixed grid.
      - One column can cost 40-67 ms in the dev tool's floor walk (rp_newexton2, cmdr_nova): the live reading must
        stop on a trace budget, not between columns.
      Not done: Half-Life 2 & Episodes and Counter-Strike: Source are owned but not installed; installing them
      needs a click in Steam and the PC was locked. Many of these maps show missing textures without them.
      Both faults addressed in `sv_reading.lua` (2026-12-06): `R.Survey(points, ctx)` reads given points (the
      walking graph's nodes) and `R.Step(survey, budget)` reads spots until the next could pass `budget` queries;
      `R.SPOT_COST` (34) is the exact cost of the costliest spot. `reading_test`: 40 passed, 0 failed (Lua 5.5).
      Live on rp_newexton2_v4h through the dev tool `tw_live_survey` (200 queries a tick over TW.Nav.Pos): 4985
      nodes in 812 ticks, 1082 ms in all (1.3 ms a tick on average), 0 errors, tick average 14.8 ms. The picture
      now shows the town's streets, chokes and roofs that the 544 u grid missed; most of it still reads open, which
      fits a suburb of houses set back from wide roads, unverified on screen. Open: the worst tick was 71.5 ms, so a
      query budget alone does not bound time (a few traces cost far more than the rest); the live reading also needs
      a clock budget (an injected ctx.Clock) before it goes into the game. Interiors are rare (22) because TW's grid
      graph seldom enters buildings: rooms the graph never reaches are not read.
      Clock budget added (2026-12-06): `R.Step(survey, budget, ms)` stops before the next spot once `ms` have passed
      on `ctx.Clock`. `reading_test`: 42 passed, 0 failed (Lua 5.5). Live on gm_genesis, 200 queries and 2 ms a
      tick: 26735 nodes in 4697 ticks, 5.5 s in all (1.2 ms a tick on average), tick average 14.8 ms, one tick over
      50 ms in the report window. The worst survey tick was still 56.5 ms, so the cost sits inside a single spot's
      34 traces or in a garbage collection, not between spots. Owed before V2: find which (time each trace of the
      worst spot, and count collections during the survey).
      Owner, 2026-12-06 01:32: installing Half-Life 2 & Episodes and Counter-Strike: Source himself. Once mounted,
      owed: screenshots of the readings on rp_city17_build210, rp_city8 and cmdr_nova.
      Worst-tick cause FOUND (overseer, 2026-12-06 evening, gm_genesis, owner away): the Lua garbage collector, not a
      trace. Dev tool `tw_live_survey` now times every query and notes each tick's heap (`Slow`, `HeapDrops` in
      survey.json); `tw_live_survey nogc` pauses the collector for the survey. Verified live:
      - Collector on: 9 ticks over 10 ms, 46-78 ms each; in every one a single query took 99 % of the tick (Line or
        Probe, anywhere on the map). The same query run again at once: 0.01-0.05 ms. The stalls came every ~3.3 MB of
        heap growth.
      - Collector paused: WorstTickMs 2.13 (budget 2 ms + one spot), no tick over 10 ms, same counts.
      - One full collector cycle timed step by step (`collectgarbage("step", 0)` loop): 38382 steps, worst single step
        43.91 ms, cycle 178 ms. So the stall is one indivisible collector step on the whole server's Lua state; the
        reading only decides how often it comes. The same stall shows idle (report TickPeakMs 33-68 ms with no survey).
      - Allocation: the dev Ctx made fresh Vectors and trace results, ~1.3 KB a query (heap 1.33 GB after 825557
        queries with the collector paused; a full collect then freed it to 97 MB in 1225 ms). Reusing one trace table
        with `output`, three Vectors (`Vector:SetUnpacked`) and the result: 384 bytes a query exactly (AllocKB 309584 for
        825557 queries), same counts, total 3.2 s (was 3.8 s with the collector off). With the collector on: 2 slow
        ticks (42 and 60 ms) instead of 9.
      - Rule for V2: the in-game reading Ctx reuses its trace table, output table and Vectors (as the dev tool now does).
      - The largest Lua tables (`tw_live_bigtables` -> bigtables.json, walk of _G and the registry, 51 ms): TW.VNav.Col
        and .Z 135507 entries, VNav.Start 38026, Ways.* 30000, Nav.* 26735. None is big enough to explain a 44 ms
        step; next lead (perf, open item below): the collector's atomic step (weak tables, thread stacks).
      LuaJIT, 2026-12-06: `reading_test` under LuaJIT 2.1 (lupa luajit21, overseer workspace): 42 passed, 0 failed.
      Still owed on the PC: the whole suite (`luajit dev/tests/run_tests.lua`, the line is in it after placer_test) and
      the regression guard; the overseer has no shell on the PC.
      Screenshots, 2026-12-06 evening (Half-Life 2 & Episodes and Counter-Strike: Source now installed and mounted,
      `tw_live_games`; maps re-mounted with `tw_live_ugc`; host moved to each sample spot of reading.json, in noclip
      after the first fall). Kept in `dev/docs/ledger/v1_*.jpg`.
      - rp_city17_build210: interior (a lit room; an attic under rafters), street (a cobbled street, open sky), choke
        (a narrow fenced passage), roof (the top of a barricade wall over the street), edge (a sloped roof ledge), wall
        (beside a high wall at an alley's end), open (a wide road at a building corner): all match what is seen.
      - FAULT FIXED: the station concourse read "street" though a plaster ceiling is 400 u over it (measured; screenshot
        v1_city17_station_hall_roof.jpg looking up). `R.Spot` tried street before the roofed-interior rule. Now under a
        ceiling (Roofed, < R.ROOF) a spot is never street or open: a hall or a hangar is interior. Tests first, both
        failed before the fix: "a wide way under a ceiling is a hall, not a street", "open floor under a ceiling is
        inside, not open ground". `reading_test` under LuaJIT 2.1: 44 passed, 0 failed. Live reload: street 35 -> 23,
        interior 94 -> 110, report Errors empty, tick avg 15.0 ms, Over50 0.
      - FAULT FIXED (dev tool only): a "choke" at z 752 stood on worldspawn TOOLS/TOOLSNODRAW, the hidden top of a
        building's sealed shell (the host fell through to z 48). The grid floor walk now skips floors with a TOOLS/
        texture: 620 -> 534 spots, 86 sealed floors gone. The in-game reading samples walking-graph nodes, which do not
        reach such places.
      - rp_city8: interior (a room), street (a narrow street between blocks), choke (a plaza narrowing into a lane),
        open (the wasteland past the city's edge): match. cmdr_nova: interior (a concrete room), street (the yard strip
        along the prison wall), roof (atop the cage wall over the yard), void (the sea bed under deep water): match.
      V1 box stays open only for the whole suite and the guard on the PC.
- [ ] V2 Reading, used: a side that the story calls native founds its settlement in or against the map's own
      buildings; only a map with none gets built structures. Check: headless placer test; on gm_genesis the overseer's
      screenshot shows a settlement using a real building.
- [ ] V3 Story, pure: a premise from seed and reading (each force's origin and purpose). Check: test, same seed and
      map give the same premise.
- [ ] V4 Story, past: the coarse run of the premise and its marks stamped through the existing memory and ruins.
- [ ] V5 Souls: a persisted record (name, nature, deeds) for generals, squad leaders and aces; chronicle lines name
      them; a soul's death ends its life, not its record. Check: persist test, a soul returns on the next map.
- [ ] V6 Buildings: `dev/PLAN_HL2.md` A1 to A7 and G1 (prop modules drawn by the client, lights).
- [ ] V7 Voices: `dev/PLAN_HL2.md` C1 and D6 (every line and squad decision is spoken with a stock sound).
- [ ] V8 ACF: `dev/PLAN_ACF.md` steps 1 to 7.
- [ ] V9 Squads, HUD, menu, machines, air: `dev/PLAN_HL2.md` D1 to D5, B1 to B4, E1 to E3, G2, F.
- Open defects that ride along: the TW menu cannot be closed (see the 2026-12-05 overseer entry); buildings are
  placed over standing soldiers (three Combine men wedged by their HQ and depot).


**Owner direction 2026-12-03 (supersedes the workstreams below; plan and research in `dev/HANDOFF_2026-12-03.md`, "revised
plan").** Total Warfare becomes a living civilization ant farm (MineColonies / WorldBox): a faction founds a settlement
in a map corner, builds in stages, has people with jobs and visible logistics, advances and expands, and goes to war
only when war beats its other uses of money. **Headless first:** no visual work at all until the whole mod runs
headlessly exactly as intended (tests and dedicated-server swarm); then every client-facing element is separated into
its own layer. The vehicle generator v2 session keeps its own files (`sv_pack`, `sv_toolkit`, `sv_designer`, `sv_form`).

**Owner direction 2026-12-03, later:** the client section starts now, in its own chat, with the owner's real client and
screenshots allowed ("ok you have the pc now, use the client and take screenshots and do the entire client section in
another chat"). Its handoff: `dev/HANDOFF_CLIENT_OPUS.md`. First slice: colony buildings visible (`tw_structure` draws
nothing on the client today; the owner counted 8 server-side and saw none). Units 3-7 stay headless.

Unit 1, structure and placer (headless):
- [x] 1a `lua/tw/sv_structure.lua` (engine layer, pure Lua): a structure as a list of box pieces with stages
      (plan, foundation, frame, walls, done), build progress, per-piece health, damage running the stages backwards to a
      ruin, footprint and an overlap test between structures. Check: `dev/tests/structure_test.lua`, suite, guard.
      Output: `structure_test` 20 passed, 0 failed; suite `23126 passed, 0 failed` (176 s, while the vehicle session
      ran); `gmod regression guard: PASS (405 files)`; layers PASS; naming 0 to rename. Not in the loader yet (1c).
- [x] 1b `lua/tw/sv_placer.lua` (terrain layer): one site score for every placement (slope, clearance, overlap with
      every structure, road access, water, height), any impossible criterion zeroes it; ground queries injected so
      it runs headless. Check: `dev/tests/placer_test.lua`.
      Done: `Placer.Score(template, x, y, yaw, ctx)` -> 0 and why ("no ground", "wet", "blocked", "steep", "overlap"
      within `Want.Lane` = a vehicle lane) or (1 + weighted mean of slope, road bell, height dominance) / 2;
      `Placer.Best(template, cands, ctx)` -> site, score, refusals by reason. Probe contract is sv_war_place's
      `YardProbe(x, y, z) -> z, wet, wall`. Bounds: 256 candidates, <= 33 probes a site (MAX_PROBES 40). Not in the
      loader yet. Output: `placer_test` 29 passed, 0 failed (four mutations each caught: lane 0, no slope limit, no wet
      check, ring always probed); `check.py --internal`: tests `23168 passed, 1 failed; failed 2 of 5 runs (flaky);
      FAIL: chassis pin: at least 30 recipes build a dupe (0)` (vehicle generator, not this task: nothing there reads
      TW.Structure or TW.Placer; baseline run before this task had 0 failed), guard PASS (408 files), layers PASS,
      naming PASS, REFERENCE.md regenerated (adds sv_placer, sv_structure; now current).
- [x] 1c `tw_structure` entity, server side only: one multi-convex frozen physics object from the pieces
      (`PhysicsInitMultiConvex` + `EnableCustomCollisions(true)`, the ACF base_scalable / starfall_prop pattern), registered
      with Works. Check: GLuaTest (a trace at each piece hits the entity and maps to that piece), no client drawing.
      ACF facts (ACF-3 source, `addons/ACF-3` links to `addons/_disabled/ACF-3`): ACF builds per-convex volume/health from
      `PhysObj:GetMeshConvexes()` (volumetrics_sh.lua:269-402) and re-runs after PhysicsInitMultiConvex (:417-423); a shell
      hit is a ray against each convex's triangles (:534-579), reported as `DmgInfo:GetConvexHits()` {ConvexID, Volume,
      Frac} (damage_sv.lua:113-140); `ENT:ACF_OnDamage(DmgResult, DmgInfo)` replaces prop damage and must return a HitRes
      (`DmgResult:Compute()`; acf_computer/init.lua:213-221). Do NOT set IsACFEntity: it pools damage into one health
      (damage_sv.lua:313-325) and detours SetMass/SetNoDraw. Verified in engine (1e): ACF builds the volumetric mesh only
      for IsACFEntity or its local ArmorableClasses list (volumetrics_sh.lua:125-144, :271; no API to join it), so a
      tw_structure has no `ACF_Volumetric_Mesh` and `GetConvexHits` is empty: ACF damage reaches it by hit position. Verified: `IsRecentlyMutated` (ballistics_sv.lua:393) ghosts an entity
      for `ACF.MutationGhostTime` (30 s) only after a chip moves or freezes it (E2/Starfall setPos/setAng/propFreeze,
      physgun freeze: legality_detours_sv.lua:185-329); server Lua SetPos does not, so a rebuild leaves no gap.
      Prep done (headless): `Structure.Hulls(st)` (8-corner local boxes of the standing pieces, with their piece
      index) and `Structure.PieceAtPoint(st, x, y, z, slack)` (smallest standing piece holding a world point);
      `structure_test` 31 passed, 0 failed.
      Done: `lua/entities/tw_structure.lua` (client side only defines the class), `ent:SetStructure(st)` before Spawn,
      `ent:Rebuild()` after the standing pieces change, `ent:PieceAt(hitPos)`; registers as Works kind `structure`
      (flagged on the war map); `sv_structure.lua` now in the loader before sv_works. Output: `lua/tests/tw/structure.lua`
      `PASS gluatest: 18/18 cases, 8 groups, 20.7 s` (gm_flatgrass; results.json: TW: Structure "pass"). Mutation:
      without `EnableCustomCollisions(true)` the case fails (`Expected [NULL Entity] to equal Entity [72][tw_structure]`:
      engine traces miss the entity entirely), so custom collisions are required, not optional. Main server addon set
      checked clean afterwards.
- [x] 1d Ways learns structures: nodes and links under a structure's footprint (plus the lane) are cut when it is
      placed and restored when it falls (Ways floods once and knows no later obstacle). Check: headless test in
      `dev/tests/ways_test.lua`, then GLuaTest: a soldier routed past a structure arrives without touching it.
      Done: `Ways.Block(key, { X, Y, HX, HY, Yaw, Z0, Z1 })` / `Ways.Unblock(key)` / `Ways.Reblock()` (sv_ways.lua):
      floors under a footprint are counted out of `W.Find` and `W.Nearest`; a change clears the route cache without
      bumping `W.Gen` (that would drop queued requests unanswered); `W.Adopt` re-marks blocks. tw_structure blocks its
      footprint plus 16 u while anything stands and unblocks on ruin and OnRemove. Soldiers already following a route
      keep it until their next request (open: repath when a block lands on a route). Output: `ways_block_test` 18
      passed, 0 failed (5 fail without the Find/Nearest/Adopt hooks); GLuaTest `PASS gluatest: 19/19 cases, 8 groups,
      39.4 s` (case: a route over floors mapped by the real engine before the structure stood goes round it, and
      through again once it is removed; OnRemove runs at the end of the frame, so the case waits two ticks);
      `check.py --internal` ALL PASS (tests `23187 passed, 0 failed x5`). Main server addon set clean.
- [x] 1e Damage: engine damage (`OnTakeDamage`, damage position -> `PieceAt`) and ACF (`ENT:ACF_OnDamage`, each
      `GetConvexHits()` convex centroid -> `PieceAt`) run `Structure.Damage`; a stage drop rebuilds, a ruin is lost to
      Works as "wrecked" and leaves the saved ruin. Check: headless test of the hit -> piece -> stage path, GLuaTest
      (a bullet breaks the hit piece only; ACF case when ACF is loaded).
      Done: `ENT:Hit(pos, amount)` (nearest standing piece within 64 u; `Structure.PieceAtPoint` reach is now a
      distance, not per-axis slack), `OnTakeDamage` -> Hit, `ENT:ACF_OnDamage` -> provider op `StructureDamage`
      (sv_acf_provider.lua: damage at `info.HitPos`, `Kill = false`); a ruin is `Works.Lose(self, "wrecked")` then
      removed, and `structure` is a memory ruin kind (rubble laid from the loss). Piece HP is the default 100 until
      building types set it (unit 2). Unverified: ACF asks a prop-protection addon (CPPI) for the owner on every damage
      (permissions_sv.lua:470); a structure has no player owner, so `Permissions.DefaultCanDamage` decides and a
      server whose damage mode refuses unowned props would leave structures immune to ACF. Output: `structure_test`
      35 passed, 0 failed (the per-axis rule fails the distance check); GLuaTest `PASS gluatest: 21/21 cases, 8
      groups, 18.7 s` (engine damage: a stage drop, nothing out of reach, a ruin lost as "wrecked" and removed; ACF via
      `ACF.Damage.dealDamage`: stage drop, Kill false, entity kept; the clone has no CPPI, so that case gives the one
      entity a no-owner `CPPIGetOwner`).

- [x] 1f Independent review of unit 1 (fresh reviewer, read-only; 9 findings), all fixed except the client one:
      (1) structures could be physgunned or tool-removed: `tw_structure` sets PhysgunDisabled, DoNotDuplicate and a
      refusing CanTool (as ruins do) and is in `TW_CLASSES` (sv_factions.lua); GLuaTest asserts both.
      (2) `StructureDamage` ran unguarded inside ACF's blast loop: now pcall, the error reported with
      ErrorNoHaltWithStack and nil returned (ACF's blank result), so the blast's other targets still take damage.
      (3, 9) three checks could not fail: the re-adopt check now floods a second graph with different spacing (fails
      with Reblock removed, verified by mutation); the giant-footprint check asserts the clamp; the placer's wild-weights
      check asserts MaxSlope clamps to 0.05. (4) routes planned before a structure went up walked into it: blocks moved
      to new `lua/tw/sv_ways_block.lua` (loaded after sv_ways.lua; sv_ways.lua 303 -> 240 lines) with a block
      generation and a 32-entry log; `W.StillOpen(st)` in Follow ends a route whose remaining steps cross a newer block
      (a mutation that always says open fails the test); `W.Find` returns at once when an end is blocked. (5) Mark
      scanned a circle and allocated per empty column: it now walks the turned box's bounds, and each block keeps its
      floor list so Unblock is exact. (7) Smoke's doc comment moved back. (8) `sv_placer.lua` asserts at load that
      MAX_SIDE^2 + RING <= MAX_PROBES. Open (6, unverified): the client has no physics for a structure, so players may
      rubber-band walking into one; belongs to the client layer (after headless). While editing sv_acf_provider.lua
      live, the file held a syntax error for about a minute (an escaped newline written wrongly); the owner's game may
      show one reload error from it. Output: ways_block_test 26/0, placer_test 29/0, kits_test 38/0; layers PASS;
      guard PASS (416 files); naming 0. After the fixes: suite `23237 passed, 0 failed`; `PASS gluatest: 21/21 cases, 8 groups, 23.6 s`.
      Not ours: the vehicle session's new `tw_vehicle_gen` convar text in sh_config.lua mentions ACF (layers counted 3
      against baseline 2 at 04:20; PASS again later, so that session fixed it).

Unit 2 design settled 2026-12-03 in `dev/docs/COLONY.md` (Settlement = Lua actor owned by a tw_base, purse = the
base's points via `Colony.Spend`; `tw_colony` convar; lattice candidates; roads from the door front; people a count
with a crew of up to 3 seated soldiers). Re-sliced below as 2b-2n (was 2b-2h). Read COLONY.md before any of them; the builder's handoff is `dev/HANDOFF_COLONY.md`.
**[H]** = mechanical, written for Haiku: do exactly what it says, run the check, stop on any surprise.
Unit 2, the seed colony, no war (headless; gate: growth-order and no-overlap tests, then a 10-minute solo swarm with
buildings finished, roads connected and the entity count bounded):
- [x] 2a `lua/tw/sv_kits.lua` (engine layer, data): building kits hq, house, depot, workshop as structure templates
      (pieces per stage, footprints in multiples of one grid, a two-soldier-wide gap kept by the placer's Lane), each
      with cost, piece HP, beds, job slots and the placer weights it wants (houses near the HQ, the depot on the road).
      Check: `dev/tests/kits_test.lua` (every kit builds a valid structure through all stages; footprints on the grid).
      Built: four kits from one rule (slab; four posts; walls with a 96 u door in the +x wall; roof), 11 pieces each,
      grid 256; `K.Def`, `K.Door`, `K.Get`; engine layer, not in the loader yet (2f). kits_test 38/0 alone; a mutation with
      a solid front wall fails 8 checks. Registered in run_tests.lua after placer_test.
Pure ledger (no entities, not in the loader until 2i; each test registered in `dev/tests/run_tests.lua` with one
`dofile(...)(Check, Root)` line after kits_test; check after each: the one-test runner, then the suite, guard, layers):
- [x] 2b `lua/tw/sv_colony.lua` (**engine** layer, not core: COLONY.md section 1), the Settlement actor and its Ladder.
      Boot baseline (2026-12-03, Sonnet session, before any unit 2 code): syntax clean; suite `23268 passed, 0 failed`;
      guard `PASS (417 files)`; layers `PASS ... 2 ACF mentions in 2 files (baseline 2)`.
      Built: New (optional 5th arg Yaw, the base's, for 2e), Remove, NextKind, Finish, Births, Spend, Stats, and a
      registry `Colony.All`. colony_test 18/0; 9 mutations each caught (order, STRUCTURES_MAX, beds, bed cap, birth
      scale, full colony, reserve, negative amount, early birth). Mutations run by a scratch script that copies the repo's
      lua/ and dev/tests/ and swaps one line.
      `Colony.New(side, x, y, z)` -> `{ Id, Side, X, Y, Z, Radius, People = 4, Beds = 0, Works = {}, Build = nil,
      Stock = 0, Roads = {}, Trips = {}, NextBirth }`; `Colony.NextKind(s)` (hq, house, depot, workshop, then house
      while People >= Beds and #Works < STRUCTURES_MAX; nil when done); `Colony.Finish(s, st)` adds the kit's Beds;
      `Colony.Births(s, now, rand)` (free bed and >= 2 people; next in (300 + rand*600) * People/Beds s);
      `Colony.Spend(s, amount)` takes amount only when points >= amount + RESERVE (80), else 0, and returns it;
      `Colony.Stats()`. `rand` and `now` injected so tests are exact. Check: `dev/tests/colony_test.lua` (order is
      hq, house, depot, workshop, house...; Beds cap holds; a full colony has no birth; births slower at 7/8 than 3/8
      full; Spend takes nothing below the reserve nor a negative amount; a fake side with GetPoints/SetPoints).
- [x] 2c Builder and the stall rule in sv_colony.lua: `Colony.Work(s, dt)` moves min(BUILD_RATE * dt, s.Stock) into
      `TW.Structure.Work(s.Build, ...)`; with no stock, `s.Builder = { State = "idle", Why = "no supply" }`, else
      "building". Before a depot is done the HQ is paid straight through `Colony.Spend` (bootstrap). A done build calls
      Finish and clears s.Build. Check: colony_test (paid in full it reaches DONE; a dry stock stalls it with Why;
      stock back resumes at the same Progress; the bootstrap builds the HQ with no depot).
      Built: `Colony.Work`, `Colony.Has`, BUILD_RATE 10. **Changed from the literal plan:** the bootstrap pays every build
      until a depot is done, not only the HQ: the order is hq, house, depot, so a house could never be carried to and
      the colony would deadlock (COLONY.md section 7's own reason, "nothing can be carried yet"). A bootstrap with an empty
      purse idles with Why "no money"; a dry stock after the depot, "no supply". colony_test 25/0; 8 mutations caught
      (one missed at first, the cap at the remaining cost: the test now steps 3 s so the last step would overpay).
- [x] 2d Carriers in sv_colony.lua: `Colony.Haul(s, now, tripTime)`: with a finished depot and a build waiting, start
      trips up to `min(CARRIERS, People - 1)`; each takes LOAD through Spend and lands in s.Stock at `now + tripTime`
      (tripTime = route length / CARRY_SPEED, passed in). No depot, no trips. Check: colony_test (no depot, Stock stays
      0 after the HQ; twice the trip time gives half the loads per minute; a dry purse starts no trip).
      Built: `Colony.Haul` (lands due trips first, then starts trips; never carries more than the build still needs),
      CARRIERS 2, LOAD 25. colony_test 30/0 (60 s: 300 vs 150 loaded at 10 s vs 20 s trips); 6 mutations caught; a
      `need > 0` loop guard was redundant (Spend refuses 0) and was removed.
- [x] 2e `Colony.Candidates(s, kind, floorAt)` in sv_colony.lua (COLONY.md section 3): lattice step `TW.Kits.GRID`
      inside s.Radius, nearest first, at most 256; half-cell offset on an axis with an even cell count; yaw the
      multiple of 90 turning +x most toward the centre (the HQ at the centre: the base's yaw rounded); the half-cell
      offset after the turn, per world axis (1x2 depot); `floorAt(x, y, z)` -> z, piece or nil; drop no floor or a
      piece other than the centre's. Check: colony_test (count <= 256; every point on the lattice; door faces inward
      for all four quadrants; a turned depot's edges on the lattice; a different-piece and a no-floor point are dropped).
      Built: the yaw comes from the lattice offset before the half-cell move, and a point at the centre takes the
      settlement's yaw rounded (no `kind == "hq"` case); the lattice is bounded to 12 cells (~450 points before the 256
      cap). colony_test 39/0; 11 mutations caught (the no-floor-at-centre early exit is checked by counting floorAt calls).
      Suite after 2b-2e: `23307 passed, 0 failed`; guard PASS. Layers failed (`sv_colony.lua is in no layer`), so 2i's
      layers.py line moved here for sv_colony only (sv_colony_run joins in 2k: naming a missing file fails too): PASS.
- [x] 2f **[H]** Placer: "road" refusal and Centre bell. In `lua/tw/sv_placer.lua` `P.Score`, after the overlap check:
      if any segment between consecutive `ctx.Roads` points (a point with `Break = true` starts a new road) crosses the
      footprint half extents plus `want.Lane / 2` in the site's turned frame, return 0, "road" (segment vs rectangle:
      clip in the local frame). Then `Add(want.Centre, Bell(dist to ctx.Centre, want.CentreAt, want.CentreSpread))`
      when `ctx.Centre` is given, same shape as `Access`; P.WANT gains Centre = 0, CentreAt = 0, CentreSpread = 768.
      Add to `dev/tests/placer_test.lua`: a road point at the centre refuses; a segment cutting a corner with both
      ends outside refuses; a road at 3x the half extent is allowed; with Centre weight a near site beats a far one
      on flat ground. Check: placer_test all pass; then comment out the new refusal,
      confirm the new cases fail, restore it. Paste both outputs.
      Built (done here, not handed off): `Bell` shared by the road and centre terms; `OnRoad` clips each segment against
      the grown footprint in the site's frame (Liang-Barsky; a lone point is a zero-length segment). placer_test before:
      `32 passed, 4 failed`; after: `36 passed, 0 failed`. Refusal removed: `FAIL: placer: a road point under the
      footprint refuses it`, `FAIL: placer: a road segment cutting a corner refuses it, both ends outside`; 5 more
      mutations caught (Break ignored, Break always joined, unturned frame, grown 4x, Centre dropped).
- [x] 2g Roads in sv_colony.lua (COLONY.md section 4): `Colony.DoorFront(st, spacing)` = `TW.Kits.Door(st)` moved out
      along the yaw by `TW.Structure.ROUTE_MARGIN + spacing` (expose ROUTE_MARGIN = 16 on TW.Structure and use it in
      tw_structure.lua instead of its local); `Colony.AddRoad(s, steps)` keeps points >= ROAD_STEP (128) apart, total
      <= 512; `Colony.RoadGoal(s, x, y)` = nearest road point or the HQ's door front; each road has a deadline (ROAD_WAIT 30 s,
      ROAD_TRIES 3): a nil answer or no answer by then marks the building unconnected and asks again. Check: headless test (in
      ways_block_test style: flood a flat grid with `W.Flood`, place two kit footprints with `W.Block`, route each door
      front to the goal with `W.Find`): every route exists, no step lies inside a block, points thinned; a request with
      no answer past ROAD_WAIT is retried and after ROAD_TRIES counted unconnected.
      Built: `S.ROUTE_MARGIN` (tw_structure.lua uses it; patched in scratch, then copied); `DoorFront`, `AddRoad`,
      `RoadGoal`, `RoadAsks(s, now, spacing)` -> { St, Token, From, Goal }, `RoadAnswer` (stale tokens ignored),
      `Unconnected`. The first building is the road root with no `kind` case (its door front is its own goal).
      `dev/tests/colony_road_test.lua` (registered after ways_block_test: it needs TW.Graph): 11/0; 11 mutations caught.
      Suite after 2f-2g: `23325 passed, 0 failed`; guard `PASS (420 files)`.
- [x] 2g-review: a fresh reviewer read the ledger against COLONY.md (11 findings, each checked against the code and
      found real). Fixed, each test-first with a mutation shown failing:
      - a ruined build no longer drains the purse;
      - `Colony.Lose` drops a ruined/removed building, its beds and its link;
      - a nil road answer waits ROAD_WAIT, and `RoadReset` restores tries on a new Ways graph;
      - Centre wants were added to the hq and house kits (nothing gave Centre weight);
      - a road dropped at the cap counts unconnected;
      - only the first building is the road root;
      - stored roads are thinned by a 16 u tolerance: 128 u points cut a building corner, shown by a new placer check;
      - even kits move half a cell toward the centre, so their doors face it (6 HQ and 12 depot doors were wrong);
      - `now`, trip time and spacing are validated; `NextKind` returns nil mid-build.
      A 4-yaw retry in Candidates turned out to be dead code (mutation missed) and was removed. colony_test 48/0,
      colony_road_test 18/0. Not fixed: links stay keyed by structure table; Export (persistence unit) must re-key them.
      Suite after the fixes: `23341 passed, 0 failed`; guard PASS (420); layers PASS. sv_colony.lua then reached 312
      lines, so the road ledger moved, unchanged, to `lua/tw/sv_colony_road.lua` (engine layer, in layers.py; 202 + 118
      lines); both tests dofile it.
Engine wiring (mechanical):
- [x] 2h **[H]** One placement probe. Move `YardTr`, `YardA/B/W` and `YardProbe` from `lua/tw/sv_war_place.lua:48-61`
      into `lua/tw/sv_placer.lua` as `P.EngineProbe(x, y, z)` (body unchanged; the trace table, its `bit.bor` mask and
      the three Vectors are built on the first call, not at file scope, so the headless placer_test still loads). In sv_war_place.lua
      replace the local with `local YardProbe = function(x, y, z) return TW.Placer.EngineProbe(x, y, z) end`. sv_placer is
      not in the loader yet: add `Server("sv_placer.lua")` right after sv_structure.lua (autorun :132), which is before
      sv_war_place (:146); touch the autorun before saving sv_war_place. Check: syntax ladder,
      placer_test, suite, `python dev/tools/gluatest_ds.py` (war placement is engine code).
      Built here (not handed off): `P.EngineProbe` (body unchanged; trace, mask and vectors made on the first call), a
      headless check that it finds the mocked floor (placer_test 37/0), the loader line after sv_structure, and
      sv_war_place's `YardProbe` now calls it (CRLF kept: 342 CRLF lines). Suite `23342 passed, 0 failed`; guard PASS (421);
      layers PASS. GLuaTest: clone i40 was busy with the vehicle session's server, so `--instance 41`:
      `FAIL gluatest: 22/30 cases, 9 groups`. All 8 failures are in `lua/tests/tw/vehicle_v2.lua`, which the vehicle
      session added minutes before ("pastes with no ACF part disabled", failing at `result.pasted`). The 21 earlier cases
      all pass, and the log has no placer or war-place error. Verified for this change; vehicle_v2 is the other session's.
- [x] 2i **[H]** Wiring. (1) `sh_config.lua`: `Colony = Var("colony", 0, "Factions found settlements and build them
      up (the seed colony; dev/docs/COLONY.md).", 0, 1)` beside the other world switches (not in the vehicle
      session's block). (2) `dev/tools/layers.py`: add "sv_colony" and "sv_colony_run" to ENGINE. (3) Loader
      `lua/autorun/tw_total_warfare.lua`: sv_kits, sv_colony and sv_colony_road after sv_structure, sv_colony_run after sv_supply.lua (:138, so
      after sv_works and sv_infantry too); touch the autorun before saving any file that uses them (CLAUDE.md "Hot-reload"). (4)
      `sv_infantry.lua` Inf.Produce: `if squad.Captive or squad.Work then` (a crew fills no war slot). (4b) A squad on
      an errand is taken (COLONY.md section 5): `Ripe` and `Weak` (`sv_infantry_ride.lua:173, 216`) and
      `Desert.Target` (`sv_director.lua:537-546`) return false/skip when `(squad.Errand or 0) > CurTime()`;
      `Em.PickGunner` (`sv_emplace.lua:82`) adds `not member.TW_Seat`. (5)
      `sv_supply.lua`: move the crate code of Start/End into `Sup.Crate(soldier)` -> crate and `Sup.Uncrate(soldier)`,
      used by Start/End (behaviour unchanged). (6) `python dev/tools/docs_ref.py`. Check: syntax ladder, suite, guard,
      layers, `python dev/tools/check.py --internal` in the background (tail only).
      Built here: `tw_colony` (world group, menu label, localized); loader lines for sv_kits, sv_colony, sv_colony_road
      (sv_colony_run comes with 2k: a loader or layer entry naming a missing file fails); Produce skips `squad.Work`;
      Ripe, Weak and Desert.Target leave a squad on an errand alone; PickGunner skips a seated member; `Sup.Crate` /
      `Sup.Uncrate(soldier, crate)` (crate kept as TW_Crate; Uncrate also takes the crate, so a run whose runner is gone
      still clears it, as End did); REFERENCE.md and the localization file regenerated. New checks in merge_test and
      emplace_test (surrender, merge, seated gunner) plus source checks for deserters and Produce. Each of the 5 rules
      mutated against a full suite copy; all caught by their own check. The naming tool renamed locals in both colony
      tests (camelCase in scope). Gate: `ALL PASS` (tests `23350 passed, 0 failed x5`, net smoke 92/0, chaos, bench,
      guard 422, REFERENCE, localization, naming, layers, static scan, ship layout).
- [x] 2j **[H]** Probe mode `--colony`. **Owner decision 2026-12-03:** no 0-post profile existed (fewest posts: guerrilla 2;
      no convar turns posts off), so asked; the owner chose a new **settler** doctrine in `sh_doctrine.lua` (Posts 0, no forts,
      no nests), one factions may name too. Read: `D.Think` returns with fewer than 2 bases, so the lone probe base keeps it;
      with rivals (unit 3) a losing settler could adapt into dig = fortress (posts): exempt it like swarm then.
      Plan as written: `dev/tools/selftest.py`: `ap.add_argument("--colony", action="store_true",
      help="one base, no army: tw_colony 1, MaxUnits 0, tw_squads_per_base 0 (dev/docs/COLONY.md)")` and
      `("colony", ...)` in the job tuple at :177. Probe (`tw_selftest_probe.lua` Setup): with Job.colony, set tw_colony 1,
      tw_squads_per_base 0, tw_legion_cap 0, tw_director 0, give the base a 0-post doctrine profile (read how
      sh_doctrine.lua picks one; no clean way: stop and report), place only the Red base at A with MaxUnits 0, and skip the "no vehicle ready" fatal (:522) as the
      benches do. Result JSON: `colony = TW.Colony and TW.Colony.Stats()`; Sample rows gain `structures` (count of
      tw_structure) and `npcs` (`TW.Infantry.NPCCount()`). Check: syntax; a 60 s `python dev/tools/swarm.py --maps
      gm_flatgrass --duration 60 --tag colony_smoke --colony` boots and writes result.json with a `colony` key (it may
      be empty until 2k) and no `[TW] Expand` post line in console.log (grep).
      Built: `settler` profile (sh_doctrine.lua, in D.List, Mix {}: Posts 0, no forts or nests, PushShare/PushLead 1 so it
      never launches an offensive, General nil); probe `Job.colony` sets the four convars before `--cvar` (so they still
      override), places only Red with MaxUnits 0 and `TW.Doctrine.Live[Base] = { Name = "settler" }`, skips the
      no-vehicle fatal; result.json `colony`, rows `structures`; `--colony` in selftest.py (swarm.py shares it).
      Test first: doctrine_test (settler complete, empty) and expand_test (`E.Choose` with the settler profile, 1e6 supply:
      nil) failed `23350 passed, 2 failed`, then `23352 passed, 0 failed`; guard PASS (422 files). expand_test now loads
      sh_doctrine itself if absent. Smoke `swarm.py --maps gm_flatgrass --duration 60 --tag colony_smoke --colony --slot 6`:
      reason duration, 61 samples, end_bases 1, end_squads 0, end_npcs 0, no_pb_errors True (war gates fail: no army, as
      expected); result.json `colony = {'Settlements': 0, 'List': []}`, last row `structures 0, npcs 0`;
      `grep -c "[TW] Expand"` = 0.
Engine behaviour:
- [x] 2k `lua/tw/sv_colony_run.lua` (engine layer), the tick (2 s timer, `TW.CV.Enabled` and `TW.CV.Colony`): once
      `TW.Ways.Ready`, each active base with no settlement founds one at its position; each settlement with no build
      asks NextKind, scores `Colony.Candidates` with `TW.Placer.Best` inside a `TW.Job` that yields between candidates
      (ctx: EngineProbe, its structures plus the base as a one-piece structure from its bounding box, its roads,
      Centre, the kit's Want; floorAt from `W.Nearest` + `W.Piece`); with `tw_ways 0` it founds nothing and Stats
      says "no ways"; spawns a `tw_structure` (`TW.Kits.Def`, SetStructure
      before Spawn), runs Work/Haul/Births, calls `ent:Rebuild()` when the stage changes, and on a standing
      foundation requests the road (`W.Request(DoorFront, RoadGoal)` -> AddRoad). `TW_BaseRemoved`: its
      settlements go, their structures are removed (as F.BaseRemoved does for cover). Bounded: one build per
      settlement, STRUCTURES_MAX, SETTLEMENTS_MAX. Check: GLuaTest `lua/tests/tw/colony.lua` (tw_colony 1 and a base on
      flatgrass: within the case's time a settlement exists, the HQ entity exists and its stage rises with paid work,
      a house follows; removing the base removes them), `python dev/tools/gluatest_ds.py`.
      Built (108 lines; roads and carriers split to 2k2): founding, the placing job `colony_place_<id>`, spawn, work,
      Rebuild on a stage change, births, Lose for any work or build whose entity is gone, `TW_BaseRemoved` removal;
      `Placer.Best(template, cands, ctx, yield)` gained the optional per-candidate yield (placer_test: red `37 passed,
      1 failed`, then 38/0). Loader after sv_supply, ENGINE layer. GLuaTest `lua/tests/tw/colony.lua` (own flooded
      graph, PATCH 1024, restored after): `PASS TW: Colony: A base founds a settlement, builds its HQ with paid work,
      then a house; removing the base removes them` (`gluatest_ds.py --instance 41 --timeout 1200`: 30/32, the two
      failures are the vehicle session's vehicle_v2 "Today's tank" line 346; the default 400 s wall clock ran out
      inside vehicle_v2 trials before reaching ours). Mutation on a scratch repo copy (base removal skips finished
      works): `FAIL TW: Colony ... (Expected true to be false line 68)`. Gate: `ALL PASS` (tests `23353 passed,
      0 failed x5`, REFERENCE regenerated). COLONY.md section 7 run-tick note; CHANGELOG line (runs in engine now).
- [x] 2k2 Split from 2k (over the ~150-line cap, 2026-12-03): roads and carriers in the run tick. Each tick the
      settlement's `C.RoadAsks(s, now, W.Spacing)` go to `W.Request(From, Goal, cb)` whose answer is
      `C.RoadAnswer(s, St, Token, steps, CurTime())` (steps are Ways `{x, y, z, kind}` points); a new `W.Gen` calls
      `C.RoadReset` on every settlement; `C.Haul(s, now, trip)` with trip = 2 x depot-door-to-build distance /
      `C.CARRY_SPEED`. Check: GLuaTest colony case extended: once the HQ's foundation stands, `#s.Roads > 0` within the
      case's time; colony_test case for the trip time.
      Built: `C.TripTime(s)` + `C.CARRY_SPEED` 100 in sv_colony.lua (colony_test: error before it existed, then 51/0;
      mutation one-way trip: `50 passed, 1 failed`); run tick: `C.Haul(s, now, C.TripTime(s))` before Work, the local
      `Roads(s, now)` after the stage update, `RoadReset` on every settlement when `W.Gen` changes (126 lines). GLuaTest
      extended (root road once the HQ foundation stands; the house's link Done through a real Ways route, more road
      points): `PASS TW: Colony ...` (29/32; the three failures are vehicle_v2 "Today's tank" tiers 1-3, line 346,
      the vehicle session's). Mutation (scratch copy, no `Roads` call): `FAIL TW: Colony ... (Expected false to be
      true line 58)`. Headless `23356 passed, 0 failed`, guard PASS (424 files). Gate: `ALL PASS`.
- [x] 2l The crew (COLONY.md section 5): per settlement one squad from `Inf.SpawnSquad(side, doorFront, "rifle", n)`,
      n = min(CREW_MAX, People), `squad.Work = s`, `squad.Errand = math.huge`, only when members have `Seat` and the kind is not swarm or
      creatures (else ledger only); a nil SpawnSquad is retried later; the builder seated at the build's door front, each carrier seated at
      the depot then at the site in step with his trip, wearing `Sup.Crate`; respawn at most one member per tick when
      under n and the cap allows. Settles COLONY.md's open "does a seated builder block the route". Check: GLuaTest
      (a crew exists, never more than CREW_MAX, every member seated, a carrier has a crate only while on a trip; after
      a few commander plans the crew is still the settlement's: no Escort, Garrison or gunner seat, same Base).
      Built (sv_colony_run.lua, 189 lines): `Crew(s)` per tick: leader by `SpawnSquad(base, home, "rifle", 1)`, then
      `Inf.AddMember(squad, kind.Weapons[1], spot)` one a tick up to min(CREW_MAX, People) (explicit weapon: no hunter or
      vortigaunt in a crew); `squad.Work`, `squad.Errand = math.huge`; member 1 seated at the build's door front, carrier k
      at the build with `Sup.Crate` while trip k runs, else at the depot; a seat is set only when it changes. GLuaTest case
      `TW: Colony: The crew ...` (setup shared with case 1 via `Setup(state, points)`). Found by it: members added at the
      raw door front stood stuck for good (diag log: vel 0 for 30 s, z on the slab, two at one point, while the
      ground-traced leader walked; line 138, the reach check) -> `SpawnSpot`: a hull traced to the ground on a ring.
      Diagnosed in a scratch copy holding only colony.lua (54 s a run instead of ~12 min). Mutations: no `Crew` call ->
      `FAIL ... line 110`; old raw door-front spawn -> `FAIL ... line 138`; every member aimed at one ring spot still
      PASSES (the hull trace refuses an occupied spot, so the ring only speeds joining: recorded, not a gap). Full run:
      both colony cases PASS, 31/33 (vehicle_v2 "Today's tank" tiers 1 and 3, line 346: the vehicle session's).
      Observed, not ours: `W.Build` sets `W.Spacing` to the new spacing at its start (sv_ways_path.lua:304), before
      Adopt, so door fronts computed during a build use the coming graph's spacing (seen 64 -> 112 mid-case).
      Fixed my 2k founding loop next (2m): it capped settlements at SETTLEMENTS_MAX in all, not per side.
      Gate: every step PASS except tests, red in 2 of 5 runs on `pack:` checks only, while the vehicle session was
      editing sv_pack.lua (17:31) and pack_test.lua (17:17) mid-run; rerun once settled: `23361 passed, 0 failed`.
- [x] 2m Expansion: `Colony.Expand(s, bestScore)` in sv_colony.lua: when the best candidate scores under FOUND_FLOOR
      (or none) and the side has < SETTLEMENTS_MAX, found a new settlement at the best lattice point between 1 and 1.5
      radii out that no settlement's radius covers (`TW.Sectors.Owner` too, when sectors exist); the run tick calls
      it. Check: colony_test (a cramped settlement founds a second outside its radius, never inside any other's; none
      past SETTLEMENTS_MAX).
      Done: `C.Expand(s, bestScore, floorAt, held)` in sv_colony.lua (nil with a Child already, a best score at or over
      FOUND_FLOOR, or the side at SETTLEMENTS_MAX); lattice points with R <= d <= 1.5R (16 cells at most), nearest first,
      the first one in no settlement's radius, not held by another side (`held(x, y)` = TW.Sectors.Owner) and on the
      home floor piece becomes `s.Child`. sv_colony_run.lua Place calls it when the placer finds nothing or scores
      under FOUND_FLOOR. Founding is per side now (`C.Of`, `C.Count`, `C.Found`): fixes my 2k loop, which capped
      settlements at SETTLEMENTS_MAX in all.
      Mutations (scratchpad mutate.py on colony_test): 8 of 9 CAUGHT (the Found guard, the global cap, the radius test,
      the held test, the Child guard, the Count cap, the FOUND_FLOOR guard, the piece test). MISSED, equivalent: the
      ring's inner bound `d2 >= lo * lo` (every point inside the home radius is refused by the radius test anyway;
      kept so those points are never tried). Suite `23370 passed, 0 failed`; guard `PASS (424 files)`.
- [ ] 2n Gate: `python dev/tools/swarm.py --maps gm_construct,gm_flatgrass --duration 600 --colony --tag colony_gate`;
      `analyze.py` gains a colony section (structures by stage over time, roads, unconnected buildings, npcs and
      structures series) and shows: at least the four founding kinds DONE, every DONE building with a road, the
      entity count flat after the last build. Then the owner watches one run: is it absorbing, does the layout need
      sociability (COLONY.md section 6)?
      Done (owner's watch still open): `dev/tools/analyze_colony.py` (the colony section and three gates:
      colony_founding, colony_roads, colony_flat; `--selftest` 8/0, every gate test fails under mutation, 8 of 8);
      analyze.py prints it and judges a colony job by `no_pb_errors, colony_*, restored` instead of the army gates; the
      probe adds `colony = TW.Colony.Stats()` to each row of a colony job; Stats gains BuildStage. Fixed in passing:
      analyze.py's ORIGINAL_LINKS still named ACE-ACF-Profiling (gone since archive row 698), so `restored` was false
      on every run.
      `swarm.py --maps gm_construct,gm_flatgrass --duration 600 --colony --tag colony_gate`, wall 718 s, both:
      `all requested gates pass ['no_pb_errors', 'colony_founding', 'colony_roads', 'colony_flat', 'restored']`.
      gm_construct: hq done 51 s, house 61, depot 77, workshop 171; 14 roads, 0 unconnected; 3 npcs; ents 284..284
      for the last 429 s. gm_flatgrass (grid 28 s): hq 107 s, house 117, depot 133, workshop 187; 9 roads, 0
      unconnected; ents 77..77 for 413 s. People 4 -> 5 of 8 beds, no expansion (sites stayed good). Nothing more
      is built in the last 7 min, by the numbers: the next house waits for People = Beds, and a birth takes
      (BIRTH_BASE + rand * BIRTH_SPREAD) * People / Beds = 190..560 s at 5/8, so about three more births (~20 min).
      Tick (the handoff's open question): mean tick 15.15 ms building vs 15.11 idle, both maps (the frame interval).
      Peaks line up with colony events: flatgrass 548 ms at t=66 (founding, hq at 67) and 215 ms at 135 (workshop
      placement); construct 217 ms at 79 (workshop placement). Idle peaks ~120 ms every ~100 s are not the colony's.
      Unverified which step costs it (C.Candidates' W.Nearest per lattice point runs before the yielding Placer.Best;
      the tw_structure spawn is another suspect). Settle: time Place's parts with SysTime in one swarm run (task 2o).
      Gate (2m + 2n): `python dev/tools/check.py --internal`: ALL PASS (tests `23370 passed, 0 failed x5`).
- [x] 2p Fixes from the fresh review after 2n (read-only reviewer, 10 findings, each checked against source):
      (1) bug: an expansion child is placed blind to its parent: Place's ctx has only its own works and roads, and a
      child centre may sit exactly R out, so its HQ can land on the parent's house or road. Fix: `C.Obstacles(s)` (all
      settlements' works, builds and roads within reach) in sv_colony.lua, tested headless; Place uses it.
      (2) bug: Place reads `BaseBox(base)` before its Live check; a base removed between queueing and the job's first
      resume throws a NULL-entity job error. Fix: Live(s) first. (5) perf: a failed ents.Create/Spawn retries the whole
      placement every tick; give it the NO_SITE_WAIT backoff. (3) latent: the probe's `D.Live` memo lacks
      Killed/Lost, so D.Think throws with two bases; COLONY.md 2j's "adapts into fortress" is wrong (D.Adapt follows
      the home profile). (4) test: the GLuaTest `Shown()` accepts any door front, so swapped seats pass. (6) doc: "no
      ways" is never logged. (7) Stats lacks s.Why and s.Builder.Why. (8) COLONY.md header says 2b-2h. (9) nit: an
      empty road is labelled "roads full". (10) doc: crew home falls back to Works[1], not the HQ.
      Check: colony_test + GLuaTest colony cases, each new check failing under mutation; suite, guard, gate.
      Done, all ten: (1) `C.Obstacles(s)` in sv_colony.lua, Place uses it (the base box first). (2) Place checks Live
      first. (5) a refused spawn sets `Why = "no entity for <kind>"` and NextPlace = now + NO_SITE_WAIT. (3) probe
      memo `{ Name = "settler", Killed = 0, Lost = 0 }`; COLONY.md: D.Adapt never returns settler (sh_doctrine.lua:175-187).
      (4) GLuaTest Shown() wants the exact seat: builder and trip carriers at the build's door front, others at the depot's.
      (6, 8, 10) COLONY.md fixed. (7) Stats rows carry Why and Builder; analyze_colony prints them. (9) Store says
      "no road points" when no step was usable, "roads full" only at MAX_ROADS.
      Tests: colony_test 63/0 (Obstacles 5 of 5 mutations CAUGHT); colony_road_test 20/0 (label test failed first: `(roads
      full)`); new GLuaTest case `A refused spawn waits NO_SITE_WAIT ..., and a placing job outlives its base quietly`
      (holds the queued job back from StepJobs, removes the base, resumes it by hand). Colony-only GLuaTest mutations,
      4 of 4 caught: no Live first (line 180), no backoff (line 165), trip carriers at the depot (line 127), builder at
      the depot (line 127).
      Gate: tests `23375 passed, 0 failed x5`, guard PASS (425 files); two FAILs, both the vehicle session's new
      `lua/tw/sv_dress.lua` (18:52, VEHICLE_GEN_2 5.6, not in the loader yet): "sv_dress.lua is in no layer" (left to
      that session) and REFERENCE.md (regenerated: its one new row). Full GLuaTest 31/34: all 3 colony cases PASS; the
      3 FAILs are vehicle_v2 "Today's tank" tiers 1-3, line 349 (the vehicle session's).
- [x] 2o Colony hitch at founding/placement (perf, from 2n): time C.Candidates, Placer.Best and the structure spawn in
      Place; move the costly part under TW.Yield. Check: swarm --colony peak under 100 ms at founding on both maps.
      Closed, not the colony's: StepJobs prints every job slice of TW.JOB_SLOW_MS (50) or more, Place included (the
      structure spawn runs in the slice). `grep "one slice took" dev/tools/runs/colony_gate-*/console.log`: no
      colony_place line on either map. The peaks are other jobs: flatgrass `ways_build: one slice took 534 ms` (the
      founding waits for the Ways graph, so it follows the build at once), plus 91/92 `*_warmup` precache slices
      (up to 2250 ms, `inf_warmup ... male_01.mdl`). Ways' 534 ms slice is unit 1's: recorded, not changed.

Unit C, the client layer (owner 2026-12-03: "use the client and take screenshots and do the entire client section").
Decision record: `dev/docs/CLIENT.md` (snapshots of pure inputs, rebuilt by shared pure modules; the order; traps).
Live tools for every C task: `python dev/tools/live.py start --map gm_construct`, `python dev/tools/live.py cmd
"tw_colony 1"` (the owner's archived value is 0: set it back with `tw_colony 0` when done), `python dev/tools/live.py cmd
"tw_live_report colony all"` (shots in `garrysmod/data/tw_shots/colony_*.jpg`: open and look at them), `python
dev/tools/live.py cmd "cl tw_live_cl_colony"` (`data/tw_live/colony_cl.json`). Each C task ends with a screenshot read.
- [x] C-a First visible slice: colony buildings drawn in the owner's client. `lua/entities/tw_structure.lua`: network
      vars Kind, Stage, BrokenLo, BrokenHi set in Rebuild; client half rebuilds the pieces from the shared kit template,
      draws one IMesh of standing pieces and a translucent ghost of unbuilt ones, and gives itself the same convexes.
      `sv_structure.lua`: `S.Broken(st)` / `S.SetBroken(st, lo, hi)` (pure, bounded). Loader: `sv_structure.lua` and
      `sv_kits.lua` load Shared. Dev: probe `tw_live_report colony` (`lua/tw/dev/sv_live_colony.lua`, `Live.Film`
      exposed in sv_live.lua), client command `tw_live_cl_colony` (cl_live.lua); `live.py` now sends `cl tw_...` lines
      through the file channel (they went to -hijack and did nothing).
      Output: `structure_test` 38 passed, 0 failed (round-trip test failed first: `attempt to call field 'Broken'`;
      mutation MASK_BITS 31: `FAIL ... (4, 256)`). Live, gm_construct, owner's client: shots `colony_1.jpg` (plan house:
      ghost only) and `colony_3.jpg` (HQ at frame: grey slab and brown posts solid, walls and roof ghost); client vs
      server, 7 of 7 structures same kind, stage and position; every structure past plan `Phys: true`, `Drawn: true`;
      client trace down hits the `tw_structure` on 3 of 6 built (the others hit world first, unverified why).
      Fresh review (read-only agent): 7 findings; fixed: an unknown kind now drops the client physics, a mid-refresh
      look is not cached, a sign-bit test (pieces 32, 64), CLIENT.md counts and line refs; kept: the C0 rename.
      Gates: suite `23387 passed, 2 failed` (both `FAIL: dress: ...`, the vehicle chat's sv_dress.lua, not this work);
      structure_test after the review fixes 39 passed, 0 failed; guard PASS (426 files); layers FAIL only on the known
      `sv_dress.lua is in no layer`; GLuaTest structure + colony groups from a copy `PASS gluatest: 7/7 cases, 2 groups,
      69.0 s` (the new snapshot asserts included); live after the fixes: 8 of 8 done structures drawn with client physics,
      no `tw_structure.lua:` error in the console. `check.py --internal` under `timeout 1500` printed nothing (unverified: killed
      before its buffered output flushed); its parts ran one by one above, and REFERENCE.md was regenerated (again whenever code moves).(docs_ref.py).
- Boot 2026-12-03 (unit C chat 2): syntax clean; suite `23395 passed, 0 failed` (the 2 `dress:` failures are gone);
      guard `PASS (429 files)`; layers FAIL only `sv_dress.lua` and `sv_dress_skin.lua` in no layer (vehicle chat's);
      202 uncommitted paths, HEAD `0b5a1a7`. Live runs move to gm_bigcity_improved (owner 2026-12-03: "use a nice big map").
- [ ] C0 **[H]** Rename `lua/tw/sv_structure.lua` -> `sh_structure.lua` and `lua/tw/sv_kits.lua` -> `sh_kits.lua` (they
      load on both sides now). Only when no other chat has them open (ask the owner). Order for the live addon: copy to
      the new names, change the two loader lines to the new names, touch the autorun, then delete the old files. Update
      every reference: `grep -rn "sv_structure\|sv_kits" lua dev --include=*.lua --include=*.py --include=*.md`
      (tests dofile them; `dev/tools/layers.py` ENGINE list). Check: ladder 1-3, `python dev/tools/layers.py` PASS,
      `python dev/tools/docs_ref.py` regenerated.
- [x] C1 Lit look. The unlit vertex colour glows in dark interiors (`colony_3.jpg`). At mesh build (entity client half,
      `Build`), multiply each face's colour by `render.ComputeLighting(worldPos, worldNormal)` at the face's centre
      (clamped 0..1 per channel, a floor of 0.15 so nothing goes black); rebuild when the snapshot changes, never per
      frame. Move the client half out of the entity into `lua/tw/cl_structure.lua` (`TW.StructureView`, layer ui) if
      the entity passes ~250 lines. Check: ladder 1-3; screenshots of an outdoor and an indoor building, side by side
      with today's; `tw_live_cl_colony` still `Drawn: true` for all.
      Done: `tw_structure.lua` Build bakes `render.GetLightColor + render.GetAmbientLightColor` (static light,
      not `ComputeLighting`: that includes dynamic lights, so a muzzle flash at rebuild time would be baked in; the ACF-3
      `Effects.GetLitColor` pattern, `(L*2)^(1/2.2)` for overbright and gamma) at each face 4 u outside its centre,
      floor 0.15, times the fixed sun shade. Entity 252 lines: the split to `cl_structure.lua` waits for C3's client code.
      Output (gm_bigcity_improved, owner's client, `tw_war_start`, `tw_colony 1`): `tw_live_cl_colony` 8 of 8 structures
      `Drawn: true`, baked light (new `Light` field) sunlit `[0.875, 1.4, 1.334]` (clamps to full), shaded street
      `[0.309, 0.733, 0.774]` (red 0.80: a cool shade); shot `data/tw_shots/c1/c1_lit_shaded_street.jpg` (house in shade
      cool and dim, HQ in sun warm), `c1_lit_hq.jpg`; sent to the owner. No indoor building on this map (the "indoor"
      half of the check is the shaded street; the old glow shot is `tw_shots/before_c1/colony_3.jpg`).
      Fixed on the way (dev tools): `Live.Film` put the player inside city blocks (owner: "youre putting me into a
      building"); from inside solid the client is sent nothing, every structure went `Dormant` and shots showed empty
      streets. Film now pulls the eye in along a hull trace; the colony probe tries 8 directions for a clear view. With
      the eye in open air the client trace hit `tw_structure` on 4 of 4 near buildings: the C-a "3 of 6 hit world" was
      most likely this. Trap: `tw_live_reload tw/dev/sv_live.lua` drops the colony probe; reload `sv_live_colony.lua` after.
      Gates: syntax clean; guard `PASS (431 files)`; suite `23407 passed, 0 failed`.
      Seen, not mine: tanks stall against `tw_structure` again (`contacts: F@8 tw_structure 55%`, unit 1's placer);
      the context-menu HUD names a structure `'error'` (the entity has no model; cosmetic, task C1b below).
- [ ] C1b A structure shows as `'error'` in hover HUDs (the entity has no model). Give it a harmless model path or a
      `PrintName`-based name the HUDs read; check: screenshot of the hover text.
- [ ] C2 Rubber-band check, real prediction: `python dev/tools/live.py start --dedicated --map gm_construct`, `tw_colony
      1`, wait for a done building, then walk into a wall from the client for 3 s (a dev client command that holds
      `+forward` facing the building's centre and logs `LocalPlayer():GetPos()` each frame; with `cl_showerror 1` the
      console prints each prediction error: count them). Pass: the player stops at the wall, no position
      jump over 8 u between frames. Fail: write it under "Known defects" with the log lines. Unverified until run.
- [ ] C3 Roads drawn. Server: `TW.Net.Colony` (new name in `sh_config.lua` TW.Net) carries each settlement's roads
      (`s.Roads` points, Break flags), sent when `C.AddRoad` stores points (coalesced, at most 1 Hz per settlement) and
      in full to a player on `PlayerInitialSpawn`; bounded by `C.MAX_ROADS`. Client: validate every point (finite,
      within the map's bounds), build one flat ribbon IMesh per settlement (64 u wide, 2 u above the points, dirt
      colour, a break starts a new strip). Test first: a pure ribbon builder in a shared file with a headless test
      (quads per segment, breaks, hostile points dropped). Check: ladder 1-4; screenshot of a settlement with roads.
- [ ] C4 Settlement label: the settlement's name, people / beds and why (s.Why) over its HQ within 1500 u, from the
      C3 snapshot (add the three fields). Check: screenshot; strings bounded to 64 characters on both sides.
- [ ] C5 Frame cost: `tw_live_cl_fps` with tw_colony 0 vs 1 on gm_construct after 10 minutes (several settlements),
      three 20 s windows each. Pass: under 3 % frame time difference; record the numbers in `dev/docs/BENCH.md`.
- [ ] C6 (waits for the owner's scope answer) Ruins and place markers as client models drawn from the Memory
      snapshot instead of server props (`sv_memory_ruins.lua`, `sv_memory.lua` SpawnMark): they block nothing today.
- [ ] C7 (waits for the owner's scope answer) War map forts and mines from a snapshot, not `ents.FindByModel`
      (`cl_warmap.lua`).

Owner direction (2026-12-01/02): finish Total Warfare as a living world. Faction-v-faction wars that take over small
maps and leave the map with a story: implied lore through effects, realistic random events that keep the world fresh,
built with the care of the smarter_suspension tool (Half-Life 2, refined; `dev/docs/STYLE_HL2.md`). The favourite mod to
connect to is ACF-3: its own physics (cook-offs, kills, wrecks) feeds the world's memory. Navigation must not depend on
navmeshes: soldiers go everywhere a person could (every floor, ledges, gaps, ladders, doors, glass).

Workstreams:
- [x] Small-map contact probe (row 799).
- [x] HL2 palette and fonts for every TW screen (row 800).
- [x] Ways: the soldiers' own map of the world (row 801): registered; builds live on gm_construct. Not yet watched
      in a client (climbs, gaps, ladders).
- [x] Battlefield Memory: chronicle, ACF-fed hulks and scorch, named places, chronicle panel (row 802).
- [x] World director (rows 803, 808, 818, 819, 827): mythical force with omens, interventions, rumours; scavengers,
      convoys (ambush when cut), markers where places earn names, remembered heat seeding the planners' field, storms
      and fog. Chronicle also keeps last stands and breaches (row 828). Phase 5 left: `sv_events.lua` kinds as deck
      entries.
- [x] Shared job budget (row 804).
- [ ] Redesign plan `dev/docs/REDESIGN.md` (row 805): phases 0-6; phase 1 done (rows 804, 801, 822, 825, 821, 828); phase 2 done headless (rows 831, 832: events, expand, assault, comeback, drop, doctrine speak through TW.Tell); phase 3 done (row 833: Works registry, ruins); next the menu redesign, then buildings, civilians, missions; phase 5 done (sv_events stays separate, owner decision).
- [x] The 3.2-3.8 s stall at war start and ~600 ms per squad spawn (rows 806, 809): unwarmed specialist bodies, fixed
      (row 810). Hitches attributed (row 823): startup model precache (by design) and LuaJIT GC cycles over the whole
      server heap; squad spawns no longer hitch.
- [ ] Ways quality (rows 811, 812, 817): NoRoute 43 -> 13 per 60 s run; routes asked halved and Abandoned 85 % -> 73 %
      (row 817). Open: the remaining abandons are mostly < 500 u near arrival (the formation ring turning as the squad
      closes, unverified); Stuck ~200 and Rests ~100 per 90 s run; ground the flood never reaches (gm_construct
      y > 6400, x 1686 y -3000), suspect the 112 u lattice missing narrow doorways. Rows 820, 822: no corner cutting,
      late routes joined in place, weighted A* (20 % faster), unreachable goals tied to the nearest reachable floor,
      body jams sidestepped. Open: body jams (StuckBody ~290 of ~300 per 90 s run), bigcity's 8 graph pieces (do
      stairs join them?) and its 30000-floor cap.
- [x] tw_nav_source A/B (row 815): grid ground fixed for thick brushes and the 3D skybox; grid works on construct,
      genesis and flatgrass; default stays `auto`. Ways waits for the nav before flooding (row 816).
- [x] Director live (rows 813, 818): windfall, deserters, radio, crows, smoulder, hulk break, convoy, reckoning and
      markers seen in the engine (gm_bigcity_improved_lite). Scavengers seen live through the probe (row 825).
- [ ] Vehicle generator version 2 (row 837): `dev/docs/VEHICLE_GEN_2.md`, approved by the owner 2026-12-02 with
      decisions D1-D6. Phase 0 (measure) done. Phase 1 (competence, tank first) started on the owner's go
      (2026-12-02, "Start phase 1"); its tasks and their state are in that file, section 7 (rows 838 onward).

## Standing priority

Loop continuously. **Big player-visible features first** ("i'd rather have a HUGE buggy mess and work down than a small
perfect system that we keep having to remake"), then the bugs they bring, then performance only where a feature or the
server visibly needs it. **Every big feature condenses:** it absorbs or replaces the existing code and UI it overlaps
(one system where there were several) so the codebase shrinks in concepts as it grows in reach. Keep wars stable; small
regressions are acceptable for a better experience, crashes and stalled wars are not.
**Live runs allowed (owner, 2026-11-25, supersedes 2026-11-22): the whole machine is the owner's for the test; srcds (gmod_server.py, swarm.py up to 6) and client launches (live.py) are fine without asking; the owner is away until the 26th. Kill processes by PID only; never the owner's own srcds except to reload it. Earlier validation notes follow:** Validate
with the headless tests, the bench and static checks; list what needs a live look in the BF table's status.
Every queued live check is gathered, in the order to run it, in dev/docs/RELEASE.md ("Live checklist").

## Open items

- PERF (2026-12-06, overseer, gm_genesis): one Lua collector step takes 44 ms (of a 178 ms cycle) and lands in
  whatever runs: the server's TickPeakMs of 33-68 ms when idle. No table over 135507 entries exists (bigtables.json),
  so it is likely the atomic step. Next: time the cycle's phases (the last step before `collectgarbage("step")`
  returns true is the atomic one), count weak tables (`__mode`) and their sizes, and compare with TW not loaded.
  Fewer allocations make it rarer: the reading's dev Ctx went from ~1.3 KB to 384 B a query.

Rows still open in the archive (status O), shortened; read the full row there before working on one.

| 15 | Can't enter own spawned vehicles | not PB's seat lock (PB units only); suspect frozen server dropping +use | probe `seat_enter` with Nadmod | O |
| 16 | No in-game sound | suspect: singleplayer server stalls starve the mixer (try `snd_restart`) | re-check after 2-3 | O |
| 17 | Vehicle driving generally bad | many causes | 11, 12, 14 first; more after runs | O |
| 21 | CFW `mass_sv.lua:9 newMass nil` on some pastes | a mass modifier path calls SetMass(nil); source not found yet | minor, open | O |
| 25 | Own tank: no links, unarmoured convexes; PB vehicles too | not PB's hooks (headless own-tank paste links and enters; ACF armour modifiers registered live); suspects: owner's ACF dev build, outside addons (ACF-Extras/ACE load errors, SF/E2 Prop Delete Gu … |
| 42 | Hitches 840-940 ms every ~35 s (goal: 66 sv / 60 fps) | Lua GC finishing a cycle on a 136-320 MB heap; ~5.2 MB/s garbage, mostly ACF (clock, turret slew, collision) and arw_afflictions; PB ~5 % | measured (`pb_live_report alloc/gc/hitches`); PB's own ga … |
| 51 | Hitch every ~30 s (200-800 ms, heap drops 40-145 MB in one tick) | NOT PB: Catmull-Rom Cinematic Cameras (workshop 198542384) `lua/catmullromcams/sh_gc_booster.lua` runs `collectgarbage()` (full) every 30 s on server and client (gcspy, live) | owner: di … |
| 141 | Owner: FPS tanks unless zoomed in (listen server) | measured live (cl_phases, focused, FOV 100): 99.5 ms frames, of which render (sky + world + opaque + translucent + after) about 15 ms and Logic 81.8 ms; 2.0 scene views per frame. Logic on a listen se … |
| 153 | Review P1-1 + P1-2: split sv_unit.lua; one Carry mechanism, SetEngines, EngageGear1. Slice 1: Unit:SetEngines(on, t) and Unit:EngageGear1() replace the 5 engine loops and 2 gear blocks (the self-test's copy skipped GearboxEnds/Intermediates: fixed). Sl … |
| 154 | Review P1-5 + P1-6: one strategy layer (general only), G:Think phases, sv_quota; base-owned Income and PB_BaseRemoved. Income already one function (PB.BaseIncome, sv_intel.lua) for all four callers. Slice 1: pb_base OnRemove fires PB_BaseRemoved; infan … |
| 156 | Review P2-1..P2-5: settings registry, data-driven menu, menu tree, true help text, docs drift. Slice 1 (P2-1): Var takes opts { Group, Apply, Notify } and records PB.CVInfo; pb_governor, pb_vnav, pb_banter(_gap), pb_debug_record, pb_ai_insert_max moved … |
| 157 | Review P1-10 + P3: remaining splits and cleanup | queued | see REVIEW.md | O |
| 158 | Owner: generalized, intellectual, fully algorithmic AI (SAIN-like: per-bot knowledge, suppression, hearing, cover, squad coordination) so it feels like a real server with real fighting | queued | after 153-155 | O |
| 164 | Owner: more unit types and intelligent strategy; player actions are accounted for and matter | queued | | O |
| 166 | Owner: vehicles and NPCs use the same intelligence AI with different applications (one shared knowledge/decision layer: perception memory, threat, cover, suppression, squad roles; a vehicle body and a soldier body apply it). Do together with 158 | queu … |
| 167 | Owner: a relatively chill war runs at 20 FPS, dipping below 10 or even 5 | measured live (gm_bigcity_improved, 4 vehicles, 22 soldiers, listen server): client Lua hooks 39 ms/s, server hooks 163 ms/s (arw_afflictions 62, PB scheduler 18, ACF clock 18), … |
| 168 | Owner: spawns take place over several seconds or longer, to reduce the jitters | the paster already capped work at 2.5 ms a slice every other tick, but one part can cost 20-110 ms (acf_crew, acf_gearbox) and the next part followed two ticks later | ove … |
| 198 | Owner: vehicles get stuck staring at walls, wheeled ones above all (not all have a reverse). Fixed: (1) a stall is no net progress over the window (40 u of travel or 20 degrees of turn) instead of any one sample under 2 km/h and 8 deg/s, which a nose g … |
| 199 | Owner: overnight soak: the PC stays on with a war running all night as the live testing ground. Each loop tick reads data/pb_live/report.json: the war is still going (bases, units, production), tick rate steady (target ~33 tps on the owner's own machin … |
| 200 | Owner: AdvDupe2's spawn rate (AdvDupe2_SpawnRate) makes the owner's own vehicles barely lag on spawn; bring that to PB's paster. AD2 (773402917 sv_clipboard AdvDupe2_Spawn): one part per tick at rate 1, then one constraint per tick; every part SetNotSo … |
| 201 | Owner: the game stays in focus tonight: optimize as far as possible and keep it smooth in every situation. From now on every 100 ms+ tick in the live report is real (not background throttling): find what causes it (PB.Slow, Paste.Spikes, and what PB ca … |
| 202 | Owner: a dynamic, ongoing grand-strategy war with minimal player involvement. Slices: (1) "Start war" replaces "Start a war here": two bases equidistant from the map's centre on a randomly chosen good axis (NC.WarAxis); the aim only gives the height (o … |
| 203 | Owner: works on any map, any mod set, any settings, any situation: rock solid, and either deals with it or tells the player exactly what it needs (problem list rows with a fix). Standing acceptance rule for every slice; sweep: missing ACF/AD2/Wire/navm … |
| 204 | Owner: the mod must feel alive and actually intelligent: surprise the player, do things that would be very hard to hard-code, strategy visibly involved, in-game punishment for stupidity and reward for intelligence; two grandmasters on a constantly chan … |
| 205 | Owner: an addon preset for purely ACF (every tool and model wanted for building and testing big ACF systems, all extra stuff dropped), making singleplayer the ultimate build/test environment; then exit and start a new singleplayer/local multiplayer gam … |
| 206 | Owner: GMod load and map-load times are very long, and singleplayer is shockingly laggy on a strong PC. Measure launch-to-PB-loaded and map changes (old full addon set vs the ACF Ultimate preset), find what dominates (Workshop mount, Lua init, map cont … |
| 228 | Live (202 hot zone check, gm_construct seed 19006): a war base on the lake rim lost about 15 of 23 vehicles to the water, never hit, within 1000 u of home; after a yard fix the rest still drove in while fighting | War placement needs a dry yard (NC.Yar … |
| 229 | Direction (204): the general's fixed numbers carry evidence | ReserveFrac 0.25 -> 0.15 | frontier_test +1 (1297 pass); sim A/B 48 and 96 seeds (GENERAL.md tuning log): 0.15 better exchange vs rusher (0.60 -> 0.72) and vs standard (1.09 -> 1.25), zones … |

Unchecked research task: - [ ] **P5 Lua heap floor creeps (found in g3, 2026-11-19).** *(PB side measured offline 2026-11-19: tools/bench/soak.lua, 30 simulated minutes and 97 vehicles turned over -> 8 KB/min, PB tables bounded; no PB leak. Open: the live soak for ACF/other addons' share.)* Per-fifth minimum of collectgarba … |

## Known defects

- **The suite stops early (found 2026-12-07, not from the foundations work).** `luajit dev/tests/run_tests.lua` ends in
  a Lua error at `soldier_vis_test.lua:70` (the test's fake soldier lacks `GetSequence`, which the uncommitted animation
  change in tw_soldier.lua `Act` calls; giving it one moves the crash to the next fake, line 91, and shows a hidden
  "soldier motion: standing still 4 s" failure), and past it at `world_test.lua:18` (`GetVelocity`, sv_world.lua:89).
  Every test after run_tests.lua line 1685 is skipped in a normal run. With both files skipped: 23392 passed, 2 failed
  (ride, drop). Owner of the fix: the session that made those changes.
- **Live overseer session 2026-12-05 (gm_trench, owner playing; data/tw_live/world.json + report.json + chat.json).**
  New dev files: `lua/tw/dev/sv_live_world.lua` (world.json every 10 s: sides, settlements with `Tried` and `Floor`,
  buildings with floor gap, vehicles, soldiers with sequence/gap/slide diagnosis) and a chat bridge in
  `sv_live_cmd.lua` (chat -> tw_live/chat.json; tw_live/say.txt -> "[Overseer]" chat lines). Findings:
  - FIXED, unverified (no test yet; live after the fix: 0 sliders in 56 soldiers and 13 judged, then 1 airborne
    "slide" at 665 u/s with no path, which is not this bug): soldiers ran in their standing pose. The engine swapped
    the activity (judge read GetActivity 30 while CurAct was ACT_HL2MP_RUN_AR2, sequence "idle"; 23 at once) and
    `Act` returned early on `CurAct == want`. `Act` now re-applies when GetActivity differs and the model has the
    activity; `MotionAnim` checks a moving soldier every 0.2 s. Test owed: a soldier whose activity is changed under
    him plays his run again within MOTION_EVERY.
  - OPEN: Ways is flooded once (seeds: spawns, bases present then, nav nodes, players) and cached, so a base spawned
    later stands off the graph: its settlement gets 0 candidates and stays "no site for hq" (both bases the owner
    spawned at t~300: 0 nodes at one, 25 at the wrong height at the other). Live workaround: `tw_ways_rebuild`.
    Needs: extend the graph from a new base's position (see Questions).
  - `sv_colony_run.lua` Place keeps `s.Tried = { Kind, Cands, Fails }` (the placer's refusals) for the overseer.
  - OPEN: friendly fire, BLUFOR 12.7 mm vehicle MG killed a BLUFOR soldier at 264 u (TKLOG t=300, SameBase).
  - OBSERVE: squad brain tools stall repeatedly (flank/walk/direct, chance 0.04-0.27, "stalled").
  - Setting: `tw_colony` defaults to 0; turned on live (the revised plan's colony is otherwise never seen).
  - FIXED, verified live on gm_tankmania (`tw_ways_rebuild` gave the OPFOR settlement 60 candidates and an HQ where it
    had 0): `sv_ways_path.lua` timer `TW_WaysCover` (30 s) rebuilds once per base that stands off the graph (weak
    table, so a base on no standable ground asks only once; skipped while Ways is off or a build runs). Test owed:
    a base off a cached graph gets floors within one cover period.
  - FIXED, unverified (no team kill in the next 2 min; needs a longer window and a test): friendly veto in
    `sv_factions.lua` TW_SoldierDamage. Any hit whose source (soldier, vehicle part TW_Unit, squad missile TW_ATM) is
    a side not hostile to the victim's is dropped; self-damage stays. Seen: OPFOR smg killed OPFOR at 362 u (t=194).
  - OPEN (Unit 1 structure): buildings on a slope hang at a corner. Live corner gaps: OPFOR depot 71/37/0/23, HQ frame
    21/58/68/-1. Needs a foundation reaching the lowest corner, or the slope limit tied to the footprint.
  - HOT RELOAD (live 2026-12-05): files written by the overseer did not reliably re-run on save; every live edit is now
    followed by `tw_live_reload <path>`. `sv_live_cmd.lua` takes `sh:tw/<file>` to reload a file the loader includes as
    Shared despite its sv_ prefix (sv_kits.lua, sv_structure.lua) on server and clients.
  - FIXED, verified in LuaJIT (6 checks; engine unverified): plinth. `sv_kits.lua` K.Def(kind, x, y, z, yaw, owner, drop)
    extends the foundation slab down by the placer's site.Drop (bounded 0-512); `sv_structure.lua` keeps Drop; the
    entity networks Drop (Float 0) so clients build the same slab. Live: every new building's MinsZ = -Drop. The world
    snapshot's corner gaps read ~54 where a plinth corner is buried (a trace starting under a displacement), so they
    are not air; the corner probe should measure from floor level instead (dev tool, open).
  - FIXED, verified in LuaJIT (132 builds: plain kits byte-identical, styled pieces inside the footprint, deterministic,
    bounded): faction building styles, owner request "buildings class-specific and lore-grounded, a virus of their
    side". K.STYLES keyed by faction Look: combine (taller, ribs over the roof, crown, cold grey), police (lighter),
    rebels (uneven walls, loose roof planks with a seeded gap, salvage colours per piece). Style and Seed are networked
    (String 1, Int 3); `sv_colony_run.lua` passes the base's faction Look. Engine look unverified (no styled building
    placed yet when written). NEXT: the "virus" ground spread (client-only set dressing around each building).
  - FIXED, unverified: rocket arming distance (`sv_infantry_missile.lua` ARM = 160): a warhead meeting something within
    160 u of the tube is a dud (an RPG gunner killed himself on his own cover, Dist 0).
  - FIXED, unverified: player friendly veto (`sv_factions.lua` TW_PlayerFriendly): TW fire from a side not hostile to a
    player's joined side does not hurt him (players on Combine reported Combine aiming at and hitting them).
  - REGRESSION FIXED: the slide fix compared activities; Combine models translate activities, so it restarted their run
    every 0.2 s ("crouch-walking, glitching when shooting"). Now compares sequences (TW_ActSeq). Players still called
    them "glitchy" right after; unconfirmed whether that was the guns below.
  - FIXED, unverified until a client stands near Combine: soldiers' client guns lost their parent when a soldier went
    dormant and stayed behind (client check `cl tw_live_cl_guns` -> clguns.json: 40 of 40 guns unparented, 1400-8400 u
    from their soldier). Draw now re-parents with bonemerge when the parent is lost.
  - OPEN: chat removal done (`cl_hud.lua`: TW notes go to the console unless tw_chat_news; supply drop mark removed, the
    drop's smoke column marks it). OPEN (player report): faction settings in the menu cannot be set; "zombies but no horde".
  - LIVE RELOAD RULES learned the hard way (2026-12-05): (1) save AND reload a file that defines a function before
    saving a file that calls it; autorefresh sometimes fires on save, so sv_ways_follow.lua calling TW.SoldierFace
    threw 869 times in 11 s until tw_soldier.lua was reloaded. (2) `tw_live_reload` makes each client include its OWN
    copy, so client-side changes reach a remote player only after he reconnects (`retry`); the host is not told to.
  - FIXED, verified live: ice skating. HL2 NPC models blend runs by move_yaw, which BodyMoveXY left at 0 (6 of 29 moving
    soldiers 53-86 degrees off their facing). BodyUpdate sets move_yaw from the velocity, rate-limited to 720 deg/s
    above 30 u/s (live: skew 179 -> move_yaw 173, 0 before). Facing: `TW.SoldierFace(me, point)` (tw_soldier.lua) faces
    the enemy while a gunner has one and the route otherwise; used by every route-steering call in tw_soldier.lua and
    sv_ways_follow.lua, so route and aim no longer take turns at the facing ("a lot of snapping"). Player look unconfirmed.
  - FIXED, verified live (Combine 2 -> 6 vehicles beside a horde): `sv_quota.lua` Q.Fielding() splits the vehicle cap
    only among bases whose faction fields vehicles (Vehicles ~= false). LuaJIT test 4 passed.
  - OWNER DECISIONS ASKED: whole-hull wrecks (now: one largest-part hulk; Unit 4 of the plan, with a cap on kept hulls);
    player requests: squad structure (leader, sharpshooter, formations, high-command orders), detection before firing
    (no instant shots across the map), zombie "mech" vehicles, zombies "severely underpowered", procedural tank system
    live, faction settings in the menu not settable.
  - OWNER 2026-12-05 22:34: the styled houses "look awful, they need a complete redesign. drop the no-redesigns rule and go
    ham". Taken as lifting CLAUDE.md "Do not redesign" for the buildings' look and shape (not the mod architecture);
    confirm with the owner before applying it wider. Pass 1 DONE (loaded on both realms, look unconfirmed): real HL2
    textures on the building meshes (`sv_kits.lua` K.TEX / K.Tex: candidate lists per style and stage, rebels patchwork
    per piece; `tw_structure.lua` MatFor resolves the first existing texture to an UnlitGeneric material, else plain
    paint; one mesh per material, world-scale UVs at 128 u a tile, baked light kept). Pass 2 TODO: real architecture,
    buildings composed from stock HL2 Combine / City 17 props over the box physics (Combine outpost, rebel scrap
    shack, CP checkpoint), per kind, growing with the stages.
  - Pass 2 (2026-12-05, loaded live, look unconfirmed: needs owner look): model skins. `sv_kits.lua` pieces carry a Role (slab, post, wall, roof, rib, crown; `sv_structure.lua` S.New keeps it); K.SKIN per style lists stock models (names checked against `data/tw_live/models.json`, written by dev `tw_live_models`, `lua/tw/dev/sv_live_models.lua`); K.Slots(st) turns each wall piece into stretched model tiles and adds per-kind extras (door lights, roof machinery, rebel crates, drums, chimneys). The client (`tw_structure.lua` TW_Skin) draws a model in place of a wall's box when the model exists, else the textured box stays; physics, routes and damage are untouched. Verified in LuaJIT-compatible Lua (lupa): 12 style x kind builds, slot count bounded (48), deterministic, plain kit has none. Engine look unverified. Open: roofs and posts are still boxes; per-kind composition (guard booth, rebel container depot) not done.
  - PLAN (2026-12-05, owner: "0% similar to Half-Life 2 ... I want this entire mod 100% similar side by side"): `dev/PLAN_HL2.md` is the plan: the eight-frame side-by-side test, what the overseer saw on the owner's screen, rules, ordered work A-F, four owner decisions (D1 vehicles, D2 numbers, D3 menu, D4 non-HL2 sides). The earlier stretched-prop skin (K.SKIN, K.Slots, Fit) is to be removed by its step A1; the building subagent never started its redesign.
  - OWNER DECISIONS (2026-12-05, recorded in `dev/PLAN_HL2.md` section 6): the target is "Half-Life 2 but more: the Half-Life: Alyx feeling" (plan 2b); keep ACF armour AND field Half-Life machines that act as having ACF components (plan E3, unverified against ACF-3 source); menu Source-grey with the Alyx finish; 24 men a side in squads of 5 by default; non-HL2 sides purely optional.
  - EXPERIMENT, seen on screen (2026-12-05): `lua/tw/dev/sv_live_mock.lua` (`tw_live_mock combine|rebel x y z`, `tw_live_mock_clear`, non-solid prop_dynamic, 21 and 29 pieces) stood beside the Combine base at -8100,1500 and -6900,1500 on gm_genesis. Both read as Half-Life 2 next to the box buildings; layouts rough (barricades edge-on). Loaded by `lua_openscript tw/dev/sv_live_mock.lua`; not in the loader.
  - OPEN, seen on screen (2026-12-05): the TW menu cannot be closed: the X never highlights or clicks, Escape opens the pause menu over it, no client error printed. Still so after the patcher's cl_menu.lua stale-frame fix. With the live patcher.
  - FIXED, verified live (2026-12-05): "fake" frozen soldiers. Soldiers the Watched test calls Far got no animation at all (BodyUpdate returned): world.json showed 37 of them within 6000 u of a living human, 26 moving, 66 of 78 with an unchanged cycle between snapshots, so they glided in a frozen pose when a player turned round. Far soldiers now step FrameAdvance every 0.2 s (`tw_soldier.lua` FAR_STEP): 5 of 96 unchanged after, no new errors, tick avg 14.6 ms (was 15.0). `sv_live_world.lua` rows carry NearHuman and Cycle for Far soldiers, flag FarNearHuman. Look unconfirmed by a player; a 5 Hz step may look stuttery at 2500-6000 u. Test owed: a Far soldier's cycle advances within FAR_STEP.
  - DONE, unverified (2026-12-05): supply drops chose unreachable ground (dboi). `sv_drop.lua` `drop.Site` tries 12 spots, takes dry level ground within SITE_NODE_R 160 u / SITE_DZ 96 u of a nav node in the zone's connected piece (`drop.Reachable`), else the nearest node. Test owed: Site never returns a spot in another Nav.Comp.
  - DONE, unverified (2026-12-05): zombies far too weak (dboi, Merydian9). `sh_arch.lua` zombie 260 HP / run 140 / 24 dmg, fastzombie 90 HP, poisonzombie 420 HP / 38 dmg, zombine 210 HP / run 175. Zombies already alive keep the old stats.
  - DONE (2026-12-05): vehicle rows in world.json carry Health, RetreatAt, Order, Rounds, AmmoUnknown, GunState, OutOfAmmo. Disabled/out-of-ammo IFV retreat: mechanism exists (`Unit:SlowRetreat`, `Unit:OutOfAmmo`), no live vehicle qualified, no repro.
  - DONE, unverified (2026-12-05): soldiers stuck off the map (13 zombies at x 6200-6570, y -4100..-5000, speed 0). `sv_world.lua` `Inf.OffGraphSpot`: 5 world checks (10 s) stationary, and either over 900 u from any nav node or in another Comp than its base, puts the soldier on the nearest node of its base's piece (counter `Inf.OffGraphMoved`). Reload OK, no new errors; world.json had not refreshed afterwards, so the cluster is unchecked. Test owed: OffGraphSpot returns nil for an on-graph soldier.
  - PLAYER REPORTS still open (live 2026-12-05, gm/zombiesurvival_mojave): legs "wonky" when strafing and when soldiers
    jitter in place (move_yaw: raise the speed floor or follow only while TW_Moving); "fake" soldiers that stand, shoot
    the floor, animate oddly and are ignored (likely TW_Far soldiers with no server animation seen by a player whose
    Watched() missed); a disabled IFV does not fall back; infantry do not evade armour; supply drops land in places
    nobody can reach; vehicles and soldiers stuck climbing hills; retreat and regroup when outnumbered (request).
  - OPEN: vehicle stalls, 35 `stuck_driving` in 10 s on gm_tankmania (3 of 4 vehicles stuck 5-11 times). They
    recover (relocations, one recycle), but the vision says no stalls.
  - DONE (live patcher 2026-12-05, gm_genesis): removed `tw_live_bounds` (froze the game: 1,215 entities) from `lua/tw/dev/sv_live_models.lua`; `tw_live_models` kept. The file also calls `concommand.Remove("tw_live_bounds")` and `timer.Remove("TW_LiveBounds")` so the live session loses the old command on reload (drop both lines after a restart). Reload Ok, report Errors empty. Command removal in the running game unverified (not run on purpose).
  - FIXED, verified live (2026-12-05): `TW.SoldierFace` nil at `sv_ways_follow.lua` 171/228/239/282. It is defined in `entities/tw_soldier.lua` (an entity file, loaded after the tw/ files and re-run only by its own reload), so a reload of sv_ways_follow.lua or a load order gap called it while nil (869 errors in 11 s). The four call sites now go through a local `Face` that checks `TW.SoldierFace` first (same pattern as `TW.SoldierRoundPiece and` in `W.RoundPoints`). Reload Ok; report.json Errors empty after, tick avg 14.7 ms (was 14.7). This session's report.json never showed the error.
  - DONE, verified live (2026-12-05): live report Counters now carry `OffGraphMoved` and `Unvoided` (`lua/tw/dev/sv_live.lua`). Reload Ok, Errors empty. Both are since-load totals.
  - VERIFIED live (2026-12-05, gm_genesis): `Inf.OffGraphSpot` rescue works. 5 snapshots (T 301-371), OffGraphMoved 144 -> 179. Soldiers 291, 501, 535, 721, 722 (Combine, raid) stood at z -14500..-15000 (a floor off their base's piece), jumped in one snapshot to z -9888 (the base floor) and ran at 228-257 u/s in the next. Soldiers on the z -15000 and z +13300..14700 floors that walk at 230 u/s with a raid order were left alone (they move). Open: `Unvoided` rises faster (111 -> 192 in ~80 s, about 1/s): soldiers keep leaving the world and being set back to TW_LastGood; probably a few repeaters, not looked at yet. Also: Speed in world.json is the instantaneous velocity; 191 of 200 soldiers are Far here, and many show Speed 0 while moving hundreds of units per 10 s, so Speed 0 alone does not mean stuck.
  - DONE, unverified, needs a look (2026-12-05, live patcher): capture point info box too small (dboi). `cl_hud.lua`: the top-left Regions row (label now TW_Score, squares 16 -> 22 u at 28 u steps, capture bar 3 u high; the panel grew to fit, same top-left anchor) and the in-world zone markers (18-34 -> 25-48 u, capture bar 40x4 -> 56x6, label in TW_Score). Client side: reload ok, no way to read client errors.
  - FIXED, unverified, needs a look (2026-12-05, live patcher): TW menu could not be closed (X, Escape; host's screen). Cause shown from source only: `cl_menu.lua` keeps its frame in a file-local `Menu`; a live reload makes a new local, so the old frame is out of reach of the Escape hook and a second `tw_menu` stacks a second frame. `RemoveOldFrames()` now removes frames an earlier copy made when the file loads. If the menu will not close after a fresh open with no reload in between, the cause is elsewhere (cl_style.lua skin untested).
  - FIXED, verified in one window (2026-12-05, live patcher): "circle in place / jittery" when blocked. `tw_soldier.lua` MotionAnim: after STUCK_S the stuck branch set StillSince = nil, so the re-route's NewGoalAnim restarted the run on the spot every 4 s (a 0.6 s run burst). It now keeps him counted as still (`now - STALL_S`) until he moves. Evidence: world.json T 301-371, soldiers 775 / 253 / 255 / 304 at one spot for 50 s with Seq flipping Idle1_SMG1 / RunALL at Speed 0; report Counters.Anim 2 treadmill + 5 frozen before, 0 + 0 after (T 601), tick 13.6 ms, no errors. One window; watch Counters.Anim.treadmill.
  - FINDING (task 7, nothing changed): Combine soldiers stand inside or between their own buildings for minutes (identical Pos from T 301 to T 601): 253 and 255 at the depot's south edge ([-7064,3134] box x +-128, y +-256: they are at y 2899), 775 inside the HQ footprint ([-7704,3134] +-256: he is at -7469,3368), 304 in the alley between HQ and depot. Placing a building over soldiers (or leaving them walled in) is the likely cause; it is the placer's overlap test (soldiers are not part of it) or a missing "free the people inside" step. Not fixed (sv_structure / sv_kits are off limits). 775 moved after the soldier patch, the other three did not. Vehicles (T 601): 4 vehicles, none upright-trouble; Flags.StuckVehicles 0 now (1 earlier), but the Combine battle tank Mk II at [-4893,7739,-9357] has Stuck 12 and the Civil Protection fighting vehicle Stuck 3 while moving at 68-92 u/s (Why moving); no hill climbing case seen. Nothing changed.
  - DONE, unverified (2026-12-05, live patcher): NPCs notice nothing behind them (dboi). `tw_soldier.lua` ENT:Scan: past 350 u (`HEAR2`) a target in the soldier's rear arc (more than 110 degrees off his facing, `REAR_COS`) is not a candidate and costs no trace; creatures (`Arch`) are exempt. Sight (the LOS trace) before firing already existed; Enemy was already dropped the instant sight broke. Reload Ok, no errors in 80 s; no behaviour data yet.
  - DESIGN (not built, needs more than a small patch): memory and last-known position. Today `self.Enemy` is nil the scan after sight breaks, so a soldier forgets at once and knows nothing of where. Wanted: Scan keeps `self.LastSeen` (Vector copied in place) and `self.LastSeenAt` when it sees a target; for MEMORY s (about 8) after sight breaks the soldier moves toward LastSeen as a squad "investigate" order (the squad owns movement: sv_infantry_brain.lua), faces it (TW.SoldierFace), and does not fire (no Enemy); after MEMORY the record is dropped and the squad returns to its order. Needs: the squad hook for the order, a test, and a decision whether being hit by an unseen shooter should set LastSeen to the shooter's side (today it turns nobody).
  - OPEN, client (2026-12-05, host's screen): the TW menu X and Escape did not close it. Console: OnPauseMenuShow never fired on Escape; the X button was never reached; `vgui.GetHoveredPanel()` returned the same DPanel (808x116 at 24,190, parent plain Panel) with the mouse at two far-apart points, so a hover/capture problem sits above the menu (only `cl_warmap.lua` calls MouseCapture; the panel is not named). `cl_menu.lua` now closes the frame from a Think hook (`TW_MenuClose`): the game UI becoming visible while the frame is open (Escape, with gui.HideGameUI) and a left press inside the X rectangle, neither relying on hover. TEMP `[TWDBG]` lines in `cl_menu.lua` (marked TWDBG) must be removed once the owner has tested.
  - OPEN (2026-12-05, live patcher, evidence for the menu close; the Think-hook bullet above is superseded): on the host's screen after the Think-hook fix, Escape still opened the pause menu with the frame behind it and a click in the X rectangle did nothing; no `close clicked` and no `pause hook` printed. Console: `vgui.GetHoveredPanel()` returned the same DPanel (808x116 at 24,190, in the menu) with the mouse at 1280,800 (screen centre) and at the X; first samples after `tw_menu` read mouse 1280,800 exactly and clicks produced weapon captions ("[Crossbow shot]"), so after opening from the console the game kept the mouse; the frame was `popup true`, keyboard focus the frame, `mouse1 false`. Unknown whether it also fails when opened the normal way (owner to test). The debug lines and timer are removed; `cl_menu.lua` keeps RemoveOldFrames, the Think close (Escape via gui.IsGameUIVisible, a click inside the X rectangle) and a MakePopup when `vgui.CursorVisible()` is false while the frame is open. Unverified.
  - FIXED, verified live (2026-12-05, gm_genesis): `Unvoided` rose about 1.7 a second (594 to 646 in 30 s), each a `SetPos(TW_LastGood)` teleport of 100-300 u. New `Inf.NoteUnvoid` (sv_world.lua) keeps the last 16 in the report as Counters.UnvoidLog: all 16 were five Rebel soldiers (Ent 563, 573, 575, 648, 738) on a floor at z 13312 (x,y within 1600 of the map centre), InWorld true, UnderTerrain true, back to a point on the same floor: `Inf.UnderTerrain` calls a cave or tunnel under a displacement "terrain". Fix: a soldier on the ground inside the world is Inside whatever lies over him (`loco:IsOnGround()` and `util.IsInWorld`), so only one in the air under terrain is the void case. After the reload (T 957): Unvoided stayed at 925 for the next 40 s (was +1.7/s). The tunnel under the terrain is the same case in principle (a tank in it is a unit, not checked here). Test owed: a soldier standing on ground under a displacement is not moved.
  - CHECKED (2026-12-05): tick average after the debug timer went and the above fixes: 15.3, 14.3, 16.1, 14.2 ms (T 885-999); the 24.9 ms read at T 805 was not seen again.
- **(runs t05, p1a) Server hitches** (3.9-4.3 s at start, then 300-540 ms stalls through the run; see 1.1 result, task 1.3). Earlier note: **Server hitch of 4.3 s** (`tick worst 4319 ms`, `PB peak 4157 ms`) during the run; likely the nav
  build or a start-up job not yielding. Locate in task 1.1 (check `Nav.Build` yield points and map-load time);
  Gate 1 must show worst tick < 100 ms after start-up.
- (0.5a) FIXED: `Percentile` ring hole killed the probe's sampler timer (GMod removes a timer that errors).
- FIXED (PB's own paster; 2026-11-24 sweep: 135 maps field vehicles headless) **(run t01, 2026-11-19) No vehicle ever spawns on a headless server:** both bases report
  `no player online to attribute the paste to`; `sv_vehicles.lua` paste attribution needs a player. Phase 1 core
  defect. The homebrew paster (0.8 -> Phase 2) removes the need for a player entirely; until then 1.1 only observes.
- (run t01) FIXED by 0.5a: probe ended on its watchdog because the sampler died.
- (run t01) `base_scalable/init.lua:135 attempt to call field 'SetModel'` comes from ACF-3, not PB (not counted
  by the verdict; it contains no `pb_` marker).

- Harness staging is crash-safe (Gate 0 proven at four kill moments).
- FIXED (0.5a; pb_status prints p99 live on 2026-11-24) `Sched.Percentile` (`sv_scheduler.lua:100`, a file since removed with the scheduler) crashes `attempt to compare number with nil` in `table.sort`
  (seen in run t01): ring buffer likely has holes so `#Ring` is unreliable. Needs a failing test first; schedule
  as task 1.x after Phase 0.
- A 20 s probe run takes ~200 s wall (boot + 240 s deadline slack); check why in 1.1.
- FIXED (zones and spawn spots are placed in the base's nav component: `[PB] zones: placed N in the base's navmesh component`) `gm_construct` navmesh has 45 components; spawn spots, zones and goals are not yet forced into
  one component (Phase 3, but watch for it in Phase 1 results).
- Paste hitch is measured (live report `paste.Spikes`): on 2026-11-24 the worst single creates were ACF crews (`acf_crew` Activate, ACF's volumetric pass) at 20-80 ms each during an event battle's deployment; ACF's cost, not PB's code.
- `sv_factions.lua` `PlayerFrom` treats any entity owner as a player source; review in Phase 5.

## Blocked

(nothing)

## Questions for the owner
- (2026-12-16, War A PL8) Does PL8 "old orders unchanged" mean (a) the order code is unchanged for the same world
  (heaven_write_test already checks it and passes) or (b) end-to-end order counts in a war are unchanged? Since
  f822039 bodies read place value as the design asks ("A body weighs heaven's place value..."), so (b) can no longer
  hold. Coordinator default: (a); war_a.md's PL8 row to be reworded on your word.
- (2026-12-16) "Vehicles look like the old builder": every generated vehicle is bare since BARE. Do you want (a) the dress back
- F2 "brought" needs a piece to come to rest 100 u (proposed) from where it first stood. A forward post's supply point is
  F.Depot (up to 160 u toward the slot) and post slots are 84-170 u from the post, so some pieces are carried 70-100 u.
  Keep 100 (then buy at the post's cache itself and accept some slots fail), or lower it? Coordinator default: keep 100.
- Who digs fort cover when a side can pay but every squad is a colony work crew on its errand or an AT team covering
  armour? (a) an idle colony crew takes a dig job in reach; (b) the AT team digs while Combined.Cover finds no armour;
  (c) nobody: cover waits for a bought squad (today; coordinator default while the owner is away). Evidence: f3_dig2.
  on builder vehicles (reverses BARE; would need visual-only, non-colliding look entities, since prop2mesh looks counted as ACF
  armour), (b) the builder's armour shapes to read more like a real tank (a design change in sv_builder_shell: the drawn armour
  is what stops rounds), or (c) was it only a check that tw_builder 1 took effect (it did: builder=1, IFV 32 parts)?

- (vehicles, 2026-12-13, row BARE) `chassis_pin_test` fails for all 48 recipes again, and the only cause is BARE: the
  looks, paint and markings are gone and the armour carries `tw_bare`, the baseplate `tw_flag`. With those taken out of
  both, the before and after dupes of all 48 recipes serialise byte for byte the same. Re-pin from today's code? (The
  fixture says never rewrite; it was re-pinned with approval once before, 2026-12-08.)
- (vehicles, 2026-12-08) `chassis_pin_test` now fails for all 48 recipes. The only cause is the deliberate look change in
  sv_look (Combine armour grey_steel; kit dark/steel/rubber textured): with the old four materials patched back in, the
  full suite's pin passes (48 dupes, 0 refused). The pin was made to keep v1 output unchanged during the v2 build and says
  never rewrite it. Resolved: the owner approved re-pinning (2026-12-08); fixture rewritten from today's look, the next
  run passes (48 dupes, 0 refused).

- Zoom-out (2026-12-07 18:40): seven foundation levels were built since you asked for the prototype, and none of the
  prototype exists yet (wave 0 never ran; V2-V9 open; vehicles untouched). Proposed: stop adding levels; commit; one
  short play session; then wave 0 and the vehicle lanes. Yours to overrule. Nothing is committed since about 05:00
  and no agent session has had a shell on your PC; from the addon folder in Git Bash:
  `python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools`, then, if it shows
  nothing new, the H6-4 commit (the file list is under H6-4 above).

- Level 7 (2026-12-07 17:30): chosen "the player acts" (dev/FOUNDATIONS.md "Level 7"): what you do (shots, kills,
  presence) becomes truth, knowledge and history the world reads; from VISION "Alive" 4 and 5. Yours to overrule. Most
  of it needs you at the PC, alive and fighting (F6-7, F7-2).
- Level 6 (2026-12-07): answered 15:12 ("yes yes and yes"): marks drawn by TW, more than 48 kept, a purpose per side;
  all three built (row 847). Still yours to overrule: level 6 = "each pillar's path end true on your screen". Left for a
  session with you playing: F6-7 (Players B, Minds live, Cost).
- Level 5 (2026-12-07): (1) Forces: still both sides "emerge", so he cannot watch occupiers act like occupiers; one
  purpose per side? (2) History: scars are decals, which the engine drops when fights pile other marks on the same spot
  (hypothesis, F5-1); if re-laying them is not enough, is a small world prop (a burnt patch) acceptable as the mark?
  (3) Client frame rate could not be read with the game in the background; it needs one reading while you play.
- Level 4 applied these with the safest answer (rules as decided); say if any should change. Also: vehicles still use
  the old sight test (`TW.HumanSees`), and Abstract soldiers are only frozen, not yet rows without entities.
- Level 3 rules, before level 4 applies them (dev/FOUNDATIONS.md "Level 3 built"): (1) Forces: a purpose comes only
  from the seed, map and side name, so on cmdr_nova both sides drew "emerge"; should it also come from what a side is,
  one purpose per side? (2) Minds never forget a last-known enemy (one target was 1720 s old); fade after an age?
  (3) Marks come from the chronicle's last 500 deaths; keep marks themselves so they really stay? (4) Up to a third of
  arena fighters stand off the nav areas and are Bodies only for that.

- Ways for late bases (live 2026-12-05): a base spawned after the graph was built has no floor, so its colony never
  builds. Extend the graph from each new base (a local flood merged into the graph) or rebuild on every new base?
  And should `tw_colony` default to 1 now that the revised plan is the colony?
- Client section scope (2026-12-03, `dev/docs/CLIENT.md` section 2.4). The 22 client files already read snapshots; the
  proposed client section is the colony visuals (STATE C1-C5: lit look, walk-in check, roads, labels, frame cost), then
  ruins and place markers as client models (C6), then the war map reading forts and mines from a snapshot (C7).
  Confirm, or name what else "the entire client section" should cover. Also taste: are the first screenshots'
  flat colours and ghosts the right direction?
- Colony growth (2026-12-03, owner: "i dont really see any growth tbh"). After the founding four nothing is visible:
  births take (BIRTH_BASE 300 + rand * BIRTH_SPREAD 600) * People / Beds s, so a 10-minute run adds one person and no
  house; the crew is capped at CREW_MAX 3; a settlement at STRUCTURES_MAX 12 never expands (`Expand` is called only
  from `Place`, which runs only while NextKind names a kind). Offered: births ~10x faster plus expansion when full
  (recommended), a crew that grows with people, more building kinds, an early second settlement. Not chosen yet.
- Vehicle generator version 2 (row 837; `dev/docs/VEHICLE_GEN_2.md` section 10). Three readings of the owner's
  2026-12-02 answers to confirm: "D4 all" means every vehicle type, aircraft and boats included, after the ground
  classes; "only base acf stuff" means content from the base game and ACF only; "0 waste by tier 3" covers three
  kinds of waste (volume, mass, parts).
- Vehicle generator version 2, new in phase 1 (rows 838-842). None blocks work; each has a default in use:
  1. Game tier 0-3 to designer level 0-2: default 0, 0, 1, 2.
  2. Recipe schools to designer school: default slab/desert/heavy -> protected, dome/cast -> compact, unmanned ->
     unmanned, front/arrow -> frontengine (the prototype's "like" lists).
  3. Armour material: default RHA only, as today. The designer's level-2 front (605 mm line of sight) is 24 inches
     of RHA; silicon carbide would be 11 inches at 19 % of the mass but has 2.5 % of RHA's health, and
     `TANK_DESIGNER.md` calls that the tiny-armoured-box exploit. One best material per face, or the prototype's
     layered arrays, are the other choices.
  4. HEAT: with RHA at the kinetic thickness the designer's chemical target (kinetic x 1.2) is not met.
  5. Reload doctrine: ACF counts gunner and commander as loaders too (sum capped at 2x). Link every turret crewman
     to the gun? An autoloader tops out near 1x.
  6. Crew poses where they cost armour: a standing loader (ergonomics 1) needs about 12 inches more turret height
     than a sitting one (0.85); a full-size gunner in an unmanned tank's hull capsule sets the hull's height. Default:
     the best pose; trials to decide.
  7. Several engines on one gearbox (the ACF school's choice at levels 0 and 1) is left out of phase 1: one engine.
- Vehicle generator version 2, loader (2026-12-03; not a choice, a bookkeeping step waiting on other sessions' edits).
  `lua/tw/sv_dress.lua` (the drawn shell and fittings) still loads by `include` inside `Foundry.DupeV2`, and itself
  includes `lua/tw/sv_dress_skin.lua` (panels, camouflage). Both belong in the server loader list of
  `lua/autorun/tw_total_warfare.lua` (line 82, after `sv_pack.lua`) and in `dev/tools/layers.py` (line 29, after
  `sv_pack`). Both files carry other sessions' uncommitted edits, so whoever
  commits those adds `sv_dress` to both lists in the same step.

## Log (latest rows; earlier ones in the archive)

- 2026-12-08 positions (owner: "tarkov level positioning", "walking around like they know the place"):
  `sv_infantry_posts.lua`: learned spots (0.34 ms each, 14/s, live on gm_marsh), role per gun, arcs, alarm, idle and
  parked-escort squads too. Open: never watched with eligible soldiers (Rebels were wiped); moving between spots while
  advancing is still the old squad march; vehicles and creatures unchanged.

- 2026-12-08 marsh and friend (owner: brush should matter, hit and run; "treat them as a very powerful friendly"):
  `sv_brush.lua` (foliage static props and solid fog shorten spotting, never bullets; live on gm_marsh 1658 props, fog
  3000), `sv_infantry_hitrun.lua`, `sv_infantry_support.lua` + tw_player_friend 1. Launched-NPC clamp (H.Calm) too.
  Open: water behaviour unwatched with soldiers on the field; vehicles do not read brush (sv_unit_sense.lua, not ours).

- 2026-12-08 vault (owner: soldiers stuck on small walls and fences): `sv_infantry_vault.lua` (vault up to 112 u, walk
  round, then the horde escapes). Live: still-with-goal soldiers 12 of 55 -> 2-4. Open: owner saw Combine soldier [359]
  as a "ghost shooting the ground" about a minute after vaulting went live; gone before inspection, server and client
  sweeps clean. Cause unverified; now no firing mid-vault, no vault with an enemy, 6 s between vaults.

- 2026-12-08 melee/horde (owner: melee factions stand and die, get stuck; vortigaunt timing): `sv_infantry_horde.lua`
  (hunt, call, lanes, concealment) and `sv_infantry_horde_move.lua` (leap, rush, climb, stall escapes, hit timing read
  from the models' attack events). Verified: `horde:` tests pass; hot-reloaded live (rp_salla), no errors, still-with-goal
  creatures 34 -> 8 in a 6 s sample. Unverified: combat feel and leap arcs by eye (no fight in view). Left: antlion
  guards are wider than the Ways routes are built for. Uncommitted (shared tree).

| # | Problem | Cause | Fix | Status |
| --- | --- | --- | --- | --- |
| 774 | Emplacement guns sit on a mount on the ground (H8) | The MG nest was the airboat gun 34 u over bare ground and the SAM launcher 18 u up: guns floating with a soldier behind. Each prop kind in Em.KINDS (sv_emplace.lua) now lists Bases (MG: a crate, mortar: a pallet base plate, SAM: a crate): the first installed is set with its foot on the ground and the gun seated on its top, the gun's height from its own bounds at its tilt (Em.Bottom); the mount goes with its gun (DeleteOnRemove). The emplace probe (sv_live.lua) builds at the held frontier cell nearest one of the side's squads (a post builds only with a work crew at it), says why when nothing is built, measures each gun against its mount and the mount against the ground, and films the MG nest (Film helper). Live, twacf gm_genesis: gun 0.0 over its mount, mount foot 0.0 over the ground (dev/docs/ledger/h8_nest.jpg). Tests 2648 pass. |
| 775 | A killed armour plate falls as itself, not the error model (H17); wreck probes (H15) | A generated vehicle's armour is starfall_prop custom props whose model is models/error.mdl (seen in game: the Wire HUD names a plate 'error'). ACF.HEKill/APKill send client debris for any killed entity but a breakable prop_physics, built from its model, so a shot-through plate fell as an error model; ACF already throws a primitive's real mesh (Ent.primitive.result.tris). New client file cl_plate_debris.lua gives every starfall_prop that table, its triangles read from the plate's own physics convexes only when ACF asks (PlateDebris.Tris, face normals and planar uvs, burnt-metal material). New probes (sv_live.lua): `wreck` HE-kills a live vehicle's baseplate and lists what is left (0 looks or plates with no parent, 0 error models: H15 not reproduced that way), `platekill` shoots one plate through with ACF.APKill and films it. Live, twacf gm_genesis after an srcds restart (a client file added after the server started is not sent to clients until then): plate debris and metal gibs, no error model (dev/docs/ledger/h17_plate_debris.jpg). Tests 2651 pass. |
| 776 | Vehicles back off when the gun cannot dip to the target (H14) | A gun laid on its target in bearing but stopped above it (the aim LOW_DEG under the barrel, the barrel no longer dipping for LOW_HOLD 2 s) is at its depression limit, measured from the barrel for any dupe (Units.DepressionShort). The crew backs straight away from the target by the distance that brings the angle inside that limit (Units.BackOffDist, 150-900 u; Unit:DepressionCheck in sv_unit_tactics.lua, called from UpdateFire when the main gun is not on target): a BackOff order the drive reverses to with the nose to the front (Unit:ReverseFacing) and that no order but a retreat replaces for LOW_MOVE_S 6 s (Unit:SetOrder). Never while retreating or without reverse. Probe `tw_live_report depress` (sv_live.lua). Live, twacf gm_genesis: Rebels fighting vehicle, one back-off order, reversed 176 u in 2.5 s, nose still toward the target, the move held against the commander (first try without the hold: the next capture order replaced it and the hull turned tail). Tests 2661 pass. |
| 777 | Soldiers animate for a human in a vehicle (H20) | A soldier animates only when a human could see him (TW.HumanSees, sv_ground.lua): within 2500 u always, within 5000 u with a clear world line from the eye, beyond that also inside the aim cone. Seated in a vehicle the eye is the seat inside the hull (often under its roof line or a crest) and the aim is the seat's, not the vehicle camera's, so soldiers at 2500-5000 u failed the line and froze in their last pose. Now a seated human's eye is TW.SEAT_VIEW_RISE (150 u) above the seat, where vehicle cameras sit, and every direction counts. The unseen rescue (Unit:Rescue) shares the test, so it now treats more as seen from a vehicle (safer). Probe `tw_live_report seatview` (sv_live.lua): seats the human 3500 u from a soldier. Live, twacf gm_genesis: 11 animated, 0 frozen at 2500-5000 u and 6 animated, 0 frozen at 5000-8000 u; one earlier sample had 4 frozen at 2500-5000 u (unexplained: terrain between, or before their next sight scan). Tests 2662 pass. |
| 778 | Physgun drop settles soldiers (H23) | A NextBot keeps whatever pitch, roll and yaw the physgun gives it and nothing in the soldier ever levels him, and a rider (parented to the hull) also kept the turned seat. A PhysgunDrop hook (sv_factions.lua) now calls Inf.Settle (sv_infantry_ride.lua): a rider goes back to the seat and yaw he boarded with (Inf.Mount stores TW_RideAt/TW_RideYaw, Dismount clears them), anyone else stands upright on his own yaw. Test settle_test.lua; probe `settle`. |
| 779 | Riders sit on the rear deck (H16) | Inf.Mount placed riders on a 45 u ring round the cached unit position: the ring is the turret, and on a moving vehicle the stale position put a rider off the hull, parented but running along the ground behind it. Seats are now chosen in the baseplate's own frame (Inf.DeckSeat: pairs left and right on the rear deck, rows filling forward to 42 % of the length, each facing out) and the deck height is traced at the hull's pose now. Test ride_test.lua; probe `rideshot`. |
| 780 | War map refit error fixed; undefined-local gate (E8) | The war map (cl_warmap.lua Refresh) read `zoneCount`, a local renamed away in the PB to TW rename, so every refit threw "'for' limit must be a number" on the client and the map never re-framed; it reads self.Nz now. check.py's compile step now fails any shipped file whose bytecode reads a camelCase global (our locals are camelCase, no GMod or Lua global is): one scan of the tree found only this one. Probe `menushot` captures every TW Command area on the client (in DrawOverlay, after the menus draw); E8 confirmed with it. |
| 781 | Riders stay on the flat deck (H16) | Live after 779: a Combine IFV with its turret further back still seated a rider on the roof, and riders walked or slid off their seats (one 48 u behind the hull, in the air). Seats are now picked by trace (sv_infantry_ride.lua DeckSeats, Inf.DeckRows): rows along the hull whose two seats are flat and level with the lowest flat row (no turret roof, no glacis), farthest from the gun first; with every seat taken the rest stay on foot. A rider never moves by animation (tw_soldier.lua Act and BodyUpdate skip the run for TW_Ride), boards with no carried velocity, and one more than 4 u off his seat is put back each brain tick. Live: 4 riders on the same 4 seats 15 s apart. Probe `unitshots` films each live vehicle (H13 checked with it). |
| 782 | Guns no longer sit empty (H24, H21) | Live gunnery on the running war showed a Combine IFV and a resistance tank Empty with ammo for 20 s: ACF reloads an empty gun only when it fires or gets a Reload input. Unit:KeepLoaded (sv_unit_sense.lua) sends Reload to an Empty gun at most once a second; a Loading or Loaded gun is left alone. Probes: `gunnery live` (no arena, the war itself, hits by target kind and motion) and `vehiclebait` (the player in a generated tank in front of the war). Live after: 119/201 hits, guns cycle. Test: keep_loaded_test.lua. |
| 783 | Gun boxes and elevation motors clear of the gun (H24) | The audit probe (every faction's generated vehicles pasted on gm_flatgrass, ACF read after 50 s) found the Combine AA's belt box disabled as Overlapping its own rotary cannon, and later its elevation motor overlapping the gun. The gun table (sv_chassis.lua GUNS) now carries each gun model's hull about the bore (side, below, top, read from the .mdl headers, scaled by calibre over base). A belt-fed box sits on the gun's top; the elevation motor sits beside the gun's body, smaller where ACF's 11 u reach along the trunnion's axis is tight, and under the gun where even ACF's smallest motor does not fit. The audit now names an overlap's blocker. Audit after: no AA disable, engine x motor and tank motor x gun overlaps gone. Tests: belt box over the gun, motor clear of the gun body. Open: a CP SPG crew seat inside its ammo crate. |
| 784 | Seated crew clear of the ammunition (H24) | The audit found a CP SPG commander disabled as Overlapping its bustle crate: ACF's seated models reach far past the layout's 22 u seat box (the tall one 27.5 u behind its origin, its head leaning back), and the seat was centred in its box. Chassis.SEATED now carries each model's reach (back, front, from the .mdl); Chassis.SeatAlong slides a seat along the hull into the gap between the parts behind and ahead of it, and a bustle crate stops behind any turret crewman's back (a row fewer where tight; tanks still stow 40 with the hull rack). Audit after: no disable on any of the 13 generated vehicles. Test: every seated crewman clear of the ammunition (169 of 1436 were in one). |
| 785 | The war kills a player's vehicle (H21, H24) | Target choice scored a seated player at Power 1.5 whatever he drove, against a unit's price / 100 (up to 6), so the nearest vehicle turned from a heavy player tank 2500 u off to a light AI vehicle far away. Units.SeatedPower: his armed vehicle's weight (PlayerTargets' Value / 100, clamped 1.5..6). A vehicle is knocked out when its crew are dead (ACF; the player is immortal), so weak-spot aim picks a random crewman first, then ammunition (KEY_CLASSES, Unit:RefreshParts crew first), and an unmanned player contraption gets the same aim. vehiclebait now reports crew alive and how many vehicles target him, and finds open ground near any live vehicle. Live: 3 shots 3 hits, crew 4 to 0, tank destroyed by t33. Test: seated_power_test.lua. |
| 786 | Floating looks probe (H15), E1 confirmed | `tw_live_report p2m` (sv_live.lua): every 11 s for 55 s each sent_prop2mesh is matched to the unit holding it and called loose with no parent, no live unit, or 800 u off its hull, with up to four examples (part, parent, unit, height over ground, age). Running war on gm_genesis: none without a parent; only a fresh wreck's looks, still parented, awaiting cleanup. H15 not reproduced, left open. E1 confirmed by the 785 vehiclebait run. |
| 787 | Stall contact ring (H2, H11, H19) | Stall log over several gm_genesis wars: 124 of 231 stalls were stuck_driving (throttle up, nothing in the forward probe, often mid pivot), 19 blocked_world, all on brushes. The forward probe cannot see a side, rear or belly contact, so a stuck_driving stall now also logs Units.ContactRing (sv_unit_stall.lua): eight directions by the hull's heading at 8 and 40 u out to its footprint, naming world, fort prop (by model) or unit, and the belly clearance. A 110 s war after the crew-first aim had no stall at all (vehicles knocked out in 15-34 s). |
| 788 | Straight drives only where no wall stands between (H2, H11) | On gm_construct a vehicle on the learned 'direct' route (straight at a goal 6700 u off) stalled four times on one wall. Unit:Repath now keeps a direct route only when Units.StraightClear sweeps the vehicle's hull (half width, 20-60 u up, map brushes) clear to the goal, as it already did for water; otherwise std. A blocked_world stall also logs its route (half width, class, heading against the waypoint, distances). gm_construct 60 s after: 0 blocked_world stalls (9 of 14 before); three stuck_driving left, the contact ring showing a fort barricade ahead (H19) and a wall along the left side (a corner cut). Test: straight_clear_test.lua. |
| 789 | Routes keep off standing cover (H19) | The nav graph is built before any wall rises, so routes ran into the barriers (788: a vehicle wedged nose-first on a Combine barricade). F.CoverAvoid (sv_fort.lua) adds each standing piece to a vehicle's route avoidances (Avoidances in sv_unit_route.lua): a flat circle half the piece's length plus 0.6 of the hull's footprint, weight 6, the nearest 32; one wall's circles join and its open ends stay drivable. Both planners use the list. gm_construct 60 s: no wedge on cover (few pieces yet); a tank on a 16 u step at -2690,-814 remains (H2). Test: cover_avoid_test.lua. |
| 790 | Obstacle probes see ledges at the hull's floor (H2) | A tank wedged twice on one gm_construct step 16 u over its baseplate (40 u over the ground): the forward probe swept from 16 u, the straight-drive sweep from 20 u. Units.PROBE_LOW = 6 (sv_unit.lua) is now the bottom of Unit:SlowProbe, the shortcut leg check and Units.StraightClear. gm_construct 60 s after: no stall at that step, no direct-route wall hit; seen next: a heavy tank's weak pivot (1-2 km/h with one track braked), a carrier grinding a wall 34 degrees off its waypoint, and an idle vehicle reported as stuck_driving. |
| 791 | Brake-steer pivots back off a wall; slow fight turns named (H2) | Live (gm_construct) a carrier ground a wall with its waypoint behind: a brake-steer pivot holds W and rolls forward round the braked track. Unit drive (sv_unit_drive.lua): blocked ahead, a pivot without neutral steer runs backwards with the turn keys mirrored, latched until lined up (Unit.PivotBack); dev/tests/pivot_back_test.lua. Stall log: Unit.SteerErr and a turning line (yaw rate, turn over the window, steer error, neutral steer) on stuck_driving and the new turn_slow (a fight or hold turn holding W, was idle). Neutral steer via the public IFV's side boxes was tried and dropped: they need 39 u each side of the CVT, generated powerpacks have 24-32, and the CVT was already at its lowest ratio. gm_construct 60 s after: 0 blocked_world, 0 stuck_driving (before 4 blocked_world). |
| 792 | Player ACF damage on TW units confirmed (P7, P8) | Probes (lua/tw/dev/sv_live.lua): vehdmg, a human (else a bot, kicked after) as ACF attacker against a live TW vehicle's crew and baseplate and a live soldier: owner, ACF's permission mode, the ACF_PreDamageEntity answer, health taken by one hit; deadwalk, soldiers at or under 0 hp still in the world over 30 s. gm_construct: the hook allows it, a hit kills tank crew and takes a soldier 15 to 1; every 0 hp soldier was gone by the next 2 s sample. TW parts are world-owned (the 'owner n/a'), which ACF lets players damage. |
| 793 | Infantry AT warhead reaches its 400 mm (P9) | Inf.PenScore (sv_infantry_missile.lua): of ACF's HEAT rockets and missiles at each standoff, any round reaching tw_at_pen beats any short of it, then the nearest; the nearest alone took a 382 mm SPG-9 for 400. dev/tests/pen_score_test.lua. Live gm_construct load: a 125 mm AT-3 HEAT, 536 mm. |
| 794 | One kill notice per soldier death confirmed (P2, P4) | Probe feedcount (lua/tw/dev/sv_live.lua): per TW soldier death over 40 s, the TW_NPCKilled calls TW's feed hears and the game's OnNPCKilled calls. gm_construct: 8 deaths, none heard twice, none in the game's feed. P4 from the day's twacf log: no controller-less paste in 47 map loads. |
| 795 | Turret crew inside the hull; CVT torque rating (H9, H12) | Haiku triage: existing chassis tests already assert every seat inside the hull (run_tests 2707) and every tank's CVT rated for its engine's peak torque (2804). Both pass; not yet seen on a live vehicle. |
| 796 | Stroke B: doctrine army mix and a doctrine that adapts | sh_doctrine.lua: each profile's Mix weights the roles it buys (blitz LT/IFV/Transport, fortress SPG/AA/MBT, swarm and guerrilla INF), read by G:PhasePurchase (Intel.World passes it as w.Mix, a Mult on each role) and the commander's Produce (Fit). D.Fortune (map share against the strongest enemy, exchange weighed by how much was fought) feeds a decaying mood every 10 s (D.Adapt): sinking digs in (fortress), collapsing under 12 % of the map scatters (guerrilla), rising presses (blitz), back near even returns home; swarm never changes. D.Of reads the adapted doctrine, so posts, forts, nests, raids and events follow at once; the general follows (G:SetDoctrine), every change is announced. Tests: dev/tests/doctrine_adapt_test.lua (17; blitz picks LT far more often than fortress in 300 thinks). Live (`tw_live_report doctrine`, twacf gm_construct, 2026-12-01, loaded from the renamed folder): PASS, Rebels guerrilla (general raider, wanting Transport) and Combine standard (wanting MBT); the Rebels' mood pushed to -0.85 dug them in as fortress (general prober, announced), evened out they returned to guerrilla. |
| 797 | Folder renamed to Total Warfare; Workshop publish | The addon folder is `addons/Total Warfare` (dev/tools/rename_folder.ps1 renamed it and re-linked the pb, twacf and twviz server instances; twclean keeps its packaged copy). Tools read the folder's name (package.NAME, S.REPO.name) and log matchers accept both names. dev/tools/publish.py: gmad then gmpublish with dev/workshop/icon.jpg (placeholder), dry run unless --upload, first upload saves the id to dev/workshop/workshop_id.txt. addon.json type npc, tags fun and realism. |
| 798 | Folder renamed again: total_warfare | The addon folder is `addons/total_warfare` (lowercase, underscore: the common practice, safe on case-sensitive Linux servers and unquoted commands); the Workshop title stays "Total Warfare" from addon.json, which is all a subscriber sees (the GMod wiki: the folder name "could be anything"). dev/tools/rename_folder.ps1 now takes -old and -new; log matchers accept all three names. |
| 799 | Small-map contact probe | sv_infantry.lua: Inf.Blind / Inf.ProbeTarget; a raiding side that has known no enemy for Inf.PROBE_BLIND (60 s) sweeps its nearest hostile base. Test probe_contact_test.lua. |
| 800 | HL2 palette and fonts | cl_style.lua palette is HEV amber on near-black (STYLE_HL2.md), every font Trebuchet MS; cl_hud card colours and sv_resupply notify colours follow. palette_contrast_test.lua checks WCAG AA on Panel/Raised and that no cyan or Roboto remains. |
| 801 | Ways: navigation without navmeshes | sv_ways.lua (floors, link kinds WALK/DROP/MANTLE/GAP/LADDER, flood), sv_ways_path.lua (A*, request queue and cache, disk cache data/tw_bases/ways/<map>.txt stamped with the BSP size, tw_ways_rebuild, tw_ways_show), sv_ways_follow.lua (scripted climbs, JumpAcrossGap, doors and breakables); tw_soldier BehaveUpdate tries Ways first and falls back to Path("Follow"). tw_ways 0 is the kill switch. Design dev/docs/WAYS.md; ways_test.lua. Live (gm_construct swarm livingworld): 5284 floors at 112 u in 4.4 s; walk 38066, drop 620, mantle 158, gap 0, ladder 2; cache decode 11 ms / encode 4 ms on that file. |
| 802 | Battlefield Memory | sh_memory.lua / sv_memory.lua / sv_acf_memory.lua / cl_memory.lua / cl_chronicle.lua: chronicle, hulks, scorch, earned place names, per-map save. Save VERSION 1 and wire NET_VERSION 2 are separate (kind field widened to 4 bits for the event kind); the decoder accepts only event names in M.Events. memory_test.lua. |
| 803 | World director v1 | sv_director.lua: one check every 25 s, weighted pick with cooldowns (pure D.Pick): crows on a fresh hulk, a hulk smouldering, side radio about a named place (Overwatch voice for Combine-like factions via TW.FactionData.OfBase). Crows enter the chronicle. tw_director. director_test.lua. |
| 804 | Shared job budget | sv_tick.lua: one TW_Jobs Tick hook runs jobs round-robin until together they spend TW.JOB_MS; the first job a tick always runs. Before, each job had its own hook and its own 2 ms, so N jobs at map start cost N x 2 ms a tick. job_budget_test.lua. Map-start builds now take longer in wall time (vehicle lanes 3.7 s vs 1.2 s on gm_construct). |
| 805 | Redesign blueprint | dev/docs/REDESIGN.md: architecture map and phased plan, with a verification table (job budget confirmed and fixed; "Ways not loaded" stale; "ACF-3 folder empty" wrong: addons/ACF-3 is a junction to addons/_disabled/ACF-3). |
| 806 | Live run livingworld (gm_construct, 90 s, no --war-start) | No TW errors; infantry only (map too small to drive); 3 captures, 11 infantry lost, squads engaged; server tick avg 15 ms. Open: tick_max 3167 ms at t=1, then about 500 ms at each squad spawn (earlier runs about 150-400). Not attributed: the run differs from na2 (no --war-start), and the Ways cache is ruled out. Next: one `--war-start --cpu` run. |
| 807 | Hulks solid and destructible | sv_memory.lua: HP from mass (0.25/kg, 200-3000), EntityTakeDamage and ACF_OnDamageEntity (sv_acf_memory.lua, Compute().Damage, blast x0.1) wear it down; one break: Explosion effect, scar, chronicle hulk_broken, gone for good; TW's own removals and cleanups never count. ACF never kills a frozen prop_physics (doPropDamage Kill=false). M.HulkAvoid feeds vehicle route avoidance (sv_unit_route.lua). hulk_break_test.lua. |
| 808 | Director as a mythical force | sv_director.lua deck: per-map epithet, pure D.Temper (Watching/Restless/Wrathful/Merciful), omen then intervention 30-60 s later then rumour on both radios and a chronicle event. Windfall (supply to the side near collapse, base SetPoints, cap 2500), Reckoning (6 unattributed TW.Boom shells on the dominant side's most forward region, never within 1500 u of a human or in a base exclusion), Deserters (largest free rifle squad of the dominant side re-spawned for the weakest via Infantry.SpawnSquad). Rest 480 s between interventions; tw_director_power 0 = signs only. director_myth_test.lua. Not seen in engine. |
| 809 | Stall hunt and Ways live quality | A 3.2-3.7 s tick at t~1-2 and ~500 ms per squad spawn appear in every gm_construct configuration (war-start or not; ways, memory, director on or off): not the living-world systems. Untested: the job scheduler rewrite, or an environment change since na2. Ways live (r2-ws-on): routed 537, no route 199, stuck 147, rests 221, arrived 20, climbs/ladders/gaps 0: works, fails far too often. |
| 810 | Stall at war start fixed: specialists warmed | Bisected over 14 swarm runs (na2 command: gm_construct, --war-start, 60 s, units 6) from 011c1ad (clean, 116 ms peak) to HEAD: commit 23 baa5dcd (rebel medics on 9 random group03m bodies) brought ~600 ms on each squad spawn, commit 24 5c9996e (vortigaunt specialist) the 3.2-3.8 s tick at t=2; commit 25 adds the hunter body the same way. Not the job scheduler (old per-job sv_tick.lua: 3052 ms), not the environment, not the living-world systems. sv_infantry_warmup.lua: Inf.WarmModels gathers every kind's Models, creature-kind and specialist bodies and specialist models from the data; Inf.WarmPairs spawns each specialist creature body once (tw_soldier only). A specialist's Model may be a list (the medic's nine); faction files may give a list. Test: specialist_warm_test.lua (fails on the old code: vortigaunt and zombie bodies not precached). Live after: peaks 423 ms (t=4), 262 ms; every warm-up row under 50 ms. |
| 811 | Ways: why routes fail | Cached gm_construct graph (5284 floors, 112 u): 5272 in one strongly connected piece, 12 trapped pool floors; offline A* over 400 random pairs finds all, 0 use a mantle (walking round is cheaper; 158 mantle links sit on the pool rim and one roof), 62 ladder and 213 drop steps: 0 live climbs is the map, not a fault. New counters (W.Miss): NoRoute = NoFrom / NoTo (no floor within W.Nearest's reach) / NoPath / Busy with 8 samples; Abandoned = a route dropped because the goal moved. Run fix-stall: Routed 300, Abandoned 225, Arrived 34, NoRoute 43 (NoTo 35, NoFrom 8, NoPath 0), Stuck 70, Rests 52. NoTo goals sat 213-235 u over a floor (on things the graph does not hold), 250-390 u beyond reach, or 400-580 u off mapped ground. |
| 812 | Ways: loose nearest and route retarget | W.Nearest(pos, reach, loose): W.Request retries with W.LOOSE_REACH 4 columns, a floor up to 400 u below or 120 u above. W.Follow keeps its route when the goal stays within W.RETARGET (2) lattice steps of the route's end. ways_test.lua (+5). Run ways-fix (same command as fix-stall): NoRoute 13 (NoTo 3, NoFrom 10, NoPath 2), Rests 29, Routed 536, Abandoned 451, Arrived 29, Stuck 114, Ladders 4. Retarget did not lower Abandoned: the squad brain moves goals further than 224 u. |
| 813 | Director seen live; tw_director_force | sv_director.lua D.Force(id, delay) and `tw_director_force <id> [omen s]` (admin): runs a deck entry now, refusing with a reason when the world gives it nothing (minor entries need their Want). Probe `--inject director` (tw_selftest_probe.lua): forces windfall, reckoning, deserters (10 s omens), lays a hulk and a wreck entry, forces radio, crows, smoulder, then breaks the hulk. Runs director, director2 (gm_construct, 130 s): windfall started (chronicle +1); deserters started both runs; radio started; crows (flock 4) and smoulder (hulk burning) ran on their own from D.Think on the fresh hulk; hulk break: 114 hp, broke once, second hit ignored, entity gone, chronicle hulk_broken. Reckoning: "no target" (run 1), "needs two sides holding different ground" (run 2): unverified. No TW errors once minor entries check Want (the first run threw on nil hulk/entry). |
| 814 | layers.py: terrain and story, every file listed | REDESIGN 0.3. Seven layers, each an explicit list: core, engine, terrain (nav, vnav, graph, route, world, ways x3, field, grid, ground, sectors, regions), story (memory x2, chronicle and memory UI, director, ambience x2, banter), acf, soldier, ui. Core, engine, terrain and story hold no ACF/CFW beyond the baseline (2, unchanged); sv_field, sv_ground and sv_vnav left acf with 0 mentions. A file no layer lists, or two layers list, fails the gate (checked with a throwaway lua/tw file: FAIL, rc 1). |
| 815 | Grid ground: start-solid re-trace and the 3D skybox | tw_nav_source A/B (swarm.py, 90 s, --war-start): grid beat navmesh on gm_flatgrass (143 vs 79 hits), even on gm_bigcity_improved, broken on gm_genesis: every grid node at z 13316 under the 14428 terrain, 20 of 20 vehicles recycled out_of_world. Cause (probe `--inject ground`, tw_selftest_probe.lua): Nav.GridGround's step into solid starts in solid, and that ray passes displacement terrain once it leaves the solid; the start-solid branch now re-traces from where it left (FractionLeftSolid). That exposed the 3D skybox: on gm_construct the re-trace found the skybox room's floor (z 10800-12400; sky_camera at -1428,1645,10991, scale 16), so bases and Ways (19723 floors) went into it. Nav.FindSkyBox's axis-trace box was 570 u wide there and overlapped real terrain on genesis; removed from GridGround. Now Nav.InSkyRoom(x, y, z): a brush line (MASK_SOLID_BRUSHONLY) reaches the sky_camera directly, or up to the point's ceiling, across under it to the camera's column and down (the room's miniatures hide most of its floor). Nav.SkyCam() turns it off when the camera reaches the play area: player spawns and 48 navmesh areas (gm_genesis: camera at 0,0,14016 in the open; its spawn room is closed). grid_roof_test.lua (+5). Live: construct bases at z -30/140, Ways 5293 floors, 3 caps (baseline match: infantry-only map, vehicle shots 0 before too); genesis grid bases at 13922/14857, 63 hits, 1 kill, 0 recycled; flatgrass grid 27-148 hits; genesis navmesh 75 hits. Verdict: grid now works on all three; no case for changing the `auto` default. Tests 2900, check.py ALL PASS. |
| 816 | Ways waits for the squads' nav | Ways built 8 s after InitPostEntity; with the grid nav still building, it flooded from player spawns alone, and on gm_genesis (closed spawn room) and gm_flatgrass that gave 135 and 329 floors, which were cached (also seen under navmesh: nav-auto genesis 135). W.Build now waits for TW_NavReady, up to W.NAV_WAITS (4) retries of TW_WaysRetry, then floods anyway. ways_test.lua (+3). Live: every map builds after the nav: construct 5293, genesis and flatgrass 30000 (cap). |
| 817 | Ways: steadier goals, no stop on a new route | gm_construct swarm, 90 s, seed 7 (W.Stats, new histogram): 799 routed, 678 Abandoned (85 %). Abandons by jump: half were goals moving at least as far as the soldier still had to go, ~300 over 1000 u; Returns (back to the goal before) only 33 of 576, so not flip-flops. Cause: the squad handed members its path's short legs (Waypoint / NC.WaypointPick, made for straight steering), so each leg advance re-routed every member. Fixes: (1) a member Ways routes (W.Routes: NextBot, graph ready, tw_ways on, not resting) is sent to the squad's reach target (flank midpoints kept), engine NPCs and resting soldiers keep the legs; (2) W.Serves: a goal shift is absorbed within max(2 lattice steps, W.RETARGET_FRAC 0.25 x distance to the route's end), the rest routed on arrival (Asked); (3) a climb or jump under way finishes before a new goal (it was dropped mid-wall, body SetPos'd); (4) while a new route is pending he walks the old one (Coast) instead of standing. Stats: Kept, Returns, Jumps, Shares. Same run after: 381 routed, 279 Abandoned (73 %), Kept 157, Arrived 23 (fewer legs), Stuck 201, Rests 116, NoRoute 77, caps 4 (base 5; single runs, noise unmeasured). Follower-only step: 716 / 593. ways_test +9. Tests 2909, check.py ALL PASS, regression guard PASS. |
| 818 | Director: scavengers and convoy (REDESIGN phase 5) | sv_director.lua: scavengers (minor, rest 300): 2-3 npc_citizen walk to a hulk older than CROW_FRESH, linger, strip 40 % of its HP (M.DamageHulk), leave and are removed (cap one group, 120 s hard timeout); convoy (balance, rest 900, window 240 s): 4 riflemen from the weaker side's HQ to its forward region (Frontline, shared with Reckon.Target); arrival pays it 350 (cap SUPPLY_CAP), a wipe pays the other side 150 and records ambush, a timeout pays nothing. squad.Errand (a deadline) makes Inf.AssignEscorts leave the convoy's order alone. Chronicle lines scavenged / convoy / ambush; memory_test checks every M.Events id has a line. director_incidents_test.lua. Live (dedicated, gm_bigcity_improved_lite): forced convoy arrived (chronicle event convoy, Combine B3); forced reckoning started and landed (Rebels B2): the reckoning is seen live (row 813 open item closed). Scavengers not yet seen: every hulk on that map was broken before it was 600 s old. |
| 819 | Markers and Memory seeds Field (REDESIGN phase 5) | sh_memory/sv_memory/cl_memory: a place that earns its name gets one marker prop (gravestone001a-004a for wreck/cookoff places, signpole001 otherwise; stock HL2 content), frozen, debris collision, no physgun or tools, no damage, cap M.MARKERS_MAX 8, saved as optional Marks (old saves load unchanged), respawned at load/restore; the client labels it with the place name within 900 u. sv_field.lua: channel old (half-life 1800 s, never saved) seeded at every restore from remembered heat (0.25 per heat, capped at F.MAX, over a region's size); sv_nav AStar and sv_vnav VN.Search pay F.OLD_K (LOSS_K / 2) for it. memory_marks_test.lua. Live (bigcity): B2 earned its name and a sign pole was planted and saved. Unverified: whether the props' origins sit on the ground. |
| 820 | Ways: no corner cutting, late routes joined in place | Owner screenshot (bigcity): a squad pressed into a wall corner. squads probe (now with per-soldier Way state): the stuck soldiers were on plain walk steps on flat ground, 1-2 fails, the next step 50-1600 u away. Causes: the look-ahead steered at the furthest of the next 3 walk steps with no sight check (cuts round-the-wall routes into the wall), and a route answered after he coasted on started at its step 2, behind him. Fixes: W.Sees (body sweep over brushes, MASK_NPCSOLID_BRUSHONLY) gates the look-ahead, cached per step for W.AIM_EVERY 0.5 s; W.Join starts an arriving route after the step nearest him (height x W.JOIN_DZ 4). ways_test.lua +6. Swarm waysjoin (construct, seed 7, 90 s) vs row 817: Routed 381 -> 294, Abandoned 279 (73 %) -> 178 (61 %), Arrived 23 -> 43, Rests 116 -> 66, NoRoute 77 -> 26, Stuck 201 -> 200 (single runs). Stuck now split StuckWall / StuckBody. |
| 821 | Hulk model never a placeholder (REDESIGN 1.5) | sv_acf_memory.lua M.HulkPart(ents): the largest drawn part with a real loadable model, skipping models/error.mdl, starfall_prop and sent_prop2mesh (generated plates carry a placeholder model) and players. hulk_break_test.lua +2. |
| 822 | Ways: weighted A*, graph pieces, sidestep | REDESIGN 1.3. New `dev/tools/bench/ways_astar.lua <graph> [pairs] [seed] [weights]` (cached graph, plain LuaJIT). gm_bigcity_improved_lite cache (30000 floors, the cap, 112 u), 200 pairs: weight 1.0 found 124, 3.5 ms a search; 1.25 found 123, 2.8 ms, routes x1.005 mean, x1.051 worst; 1.5 found 121, 2.4 ms, x1.013 / x1.080. W.HEURISTIC_W = 1.25. With no expansion cap still 124: every miss is unreachable, not cut off. W.Pieces (union-find at W.Adopt, links either way): bigcity has 8 pieces (streets 24564; strips ~300 u below street level at z -11410, likely canals or underpasses; a sunken NE quarter 3018); 72 of 77 missed pairs were on different pieces, 5 one-way. W.Request ties a goal on another piece to the nearest floor of the soldier's own within W.APART_REACH 6 columns (Stats Nearer), else fails at once (Apart) instead of flooding his piece. Stuck split + W.Sidestep (body held: 56 u aside, alternating, 0.7 s, at most 3 per step, no fail counted): construct seed 7 side7 vs waysjoin: Stuck 200 -> 299 (StuckBody 291, Sidesteps 236), Rests 66 -> 47, Arrived 43 -> 22, NoRoute 26 -> 36; seed 8 note8: Stuck 300 (Body 294), Sidesteps 228, Rests 57, Arrived 10, NoPath 24, Apart/Nearer 0 (construct is one piece). Body jams dominate stuck; the sidestep trades rests for more stuck events, inconclusive within run noise. ways_test +4. |
| 823 | Tick hitches attributed (handoff Q3) | TW.JOB_SLOW_MS 50: a job slice that long is printed and kept in TW.JobSlow with TW.JobNote, the step the job named last (the infantry and vehicle warm-ups name theirs). Run note8 (construct, seed 8, 90 s): inf_warmup 38 slices, 18.6 s of cold PrecacheModel (models/vortigaunt.mdl 3105 ms, group03 male_01 2137 ms, female_01 1248 ms, police 852 ms; disk shared with two other swarms and five gmod clients), veh_warmup 34 precache slices 3.0 s, one part 180 ms: all at startup, by design (first use moved off the battle). In the war: squad spawns at t=11/19/27/43 at 28-31 ms (no hitch); single 192-292 ms ticks at t=5, 48 and 67 coincide with the Lua heap dropping from ~95 MB (95 -> 62 MB, 94 -> 70 MB): LuaJIT's GC finishing a cycle over the whole server heap, mostly ACF and other addons' garbage (row 42, dev/docs/PERF.md). Steady state 28-31 ms. No TW code to change; the earlier '~400 ms at t=4-6' is the startup GC and the Ways build. |
| 824 | 3D skybox over the play area (handoff Q4) | Nav.PlayArea, the set that turns the skybox test off where the sky_camera can reach play: besides player spawns and navmesh areas it now takes living players and up to Nav.SKY_PLAY_PROPS (48) props of Nav.SKY_PLAY_CLASSES (prop_physics*, doors, item_*, weapon_*), so a map with no navmesh and a spawn far from the action no longer reads the real ground as skybox. grid_roof_test +1 (byProp). |
| 825 | Hulks block anti-armour sight (REDESIGN 1.4); scavengers seen live | sv_memory.lua M.HulkBlocks(from, to): a distance check per hulk, then util.IntersectRayWithOBB; Inf.ATVisible (brush-only, so it passes through the target's own props) now also stops at a hulk. Rifle soldiers (MASK_SHOT) and vehicles (Unit:CanSee, MASK_SHOT) already stopped at solid hulks; vehicle routes already avoid hulks (HULK_AVOID). hulk_break_test +4. Scavengers live (bigcity dedicated, `tw_live_report scavengers lay`: a car hulk 2000 u from the player, CROW_FRESH lifted for the probe): 2 npc_citizen walked ~600 u to it without an AI node graph and reached phase strip. |
| 826 | Forts: joined walls, nothing loose (H1, H26) | Owner screenshot (bigcity forward post): a lone Combine barricade tipped with its floor plate in the air; "all props should also be frozen". Probe `--inject forts` (tw_selftest_probe.lua: every piece's lean, frozen, wrecked, nearest piece of its wall, and for one-piece walls the plan size, occupied slots, next build) on gm_bigcity_improved and gm_construct, 180 s: 1-piece walls 5 of 33 and 3 of 35; a blast-thrown piece unfrozen (pitch -81); stuck one-piece walls had not tried to build for 38-128 s (crew gone or cell dropped), and the build order's first two pieces were the two gateposts ~300 u apart. sv_fort.lua: F.PlanWall drops runs shorter than F.WALL_MIN (2) pieces and orders WALL_MIN joined pieces on one side of the gate, then the other, then alternating; Build passes over an occupied slot instead of waiting on it; F.Footing lays a piece level when the ground under it is no plane (F.FOOT_BEND 6 u: a kerb or ledge) or it would lean past F.FOOT_LEAN 30; F.Retire: a wrecked piece stops covering at once (its Strike screens end), tips F.WRECK_TIP and sinks over F.WRECK_LIFE 3 s, frozen; F.Strays retires walls left under WALL_MIN for F.STRAY_AFTER 60 s. sv_emplace.lua Em.Freeze: a pasted dupe emplacement freezes every part after Em.SETTLE 3 s. fort_test.lua (+9), emplace_test.lua (+2). Live after: 0 unfrozen, stranded single pieces gone within 60 s (only a wall's first, fresh piece is ever alone), leans up to 22 deg on real slopes. Tests 3046, check.py ALL PASS. Open: the owner's eyes on a live wall; caches and nests joined to walls (H26) still not done. |
| 827 | Director: weather (REDESIGN phase 5) | sv_director.lua deck entry `weather` (minor, rest 900, Want 3 when wrathful else 1.5, only while no weather is live): storm (chance 0.5, 0.8 when wrathful) or fog for D.WEATHER_MIN..MAX 150-240 s with D.WEATHER_FADE 20 s smoothstep ease; chronicle `storm` / `fog` at the hottest region, a radio line from each base for a storm; net `tw_weather` (kind, duration, elapsed, seed; resent to a late joiner after 8 s). New cl_weather.lua: linear fog on both fog hooks (storm 400-6000 u density 0.5 grey, fog 100-1800 u 0.85 pale), thunder (ambient/atmosphere/thunder1-4, 8-25 s, after a 0.15 s white flash), wind gusts (ambient/wind, all 11 sounds checked in hl2_sound_misc_dir.vpk), hooks only while live; no fog while the war map is open; client convar `tw_weather`. director_weather_test.lua; director_myth_test deck 4 balance / 5 minor. Live (bigcity dedicated): `tw_director_force weather` -> "director weather: started", chronicle `storm` saved; a second force while live: nothing to act on. Client look not yet seen (the owner's client joined before cl_weather existed; reconnect). Open: skybox fog scale unverified; no rain. |
| 828 | Last stands and breaches in the chronicle (REDESIGN 1.6, spine) | Chronicle kind `stand` (appended, wire 4 bits, 10 kinds; heat as an assault): TW_SquadWiped with the last man killed (sv_infantry.lua stamps LastPos, LastDied, LastOrder) while the squad held ground (M.STAND_ORDERS garrison, ambush); a cleanup or a squad cut down on the move is none. Event `breach`: Ways breaking glass or a breakable runs hook TW_Breach(soldier, pos) (terrain layer stays free of memory); memory tells it once per region per M.BREACH_GAP 600 s. memory_test +3, l10n +2. |
| 829 | Soldiers run from danger; what holds a stuck soldier | tw_soldier ENT:Flee(from, dist, secs): straight away, shortened at a wall (hull trace), walked as a Detour with the run animation; riders, gunners, creatures and anyone mid-climb or jump stay. Inf.Scatter(pos, r, run, secs) flees every TW soldier in r and emits sound.EmitHint(SOUND_DANGER) for engine NPCs (API checked on the wiki): a landed frag (Inf.NADE_FLIGHT after the throw, r 260, 240 u, 1.5 s), any cook-off (ACF_PreExplodeAmmo, once per crate, r 600, 450 u, 4 s; own pcall so memory's record never depends on it). Live bigcity (long session): Stuck 9873, StuckWall 1530, StuckBody 5492 (split counted for part of it), Sidesteps 3676, Apart 34, Nearer 26. W.StuckBy: a feet-level hull sweep 32 u toward the aim on every StuckBody, counted by blocking class, `low` (world under the sight sweep: kerb or stair lip) or `none`. Bug found live and fixed: W.Request indexed W.Piece on a graph adopted before the code reload (pieces now labelled on demand). |
| 830 | Props walked round; the stuck nudge walked; H4/H30 evidence | Live StuckBy (bigcity, ~500 body stucks): none 30 %, prop_physics 29 %, low (2-22 u lip) 26 %, tw_soldier 14 %. W.RoundPoints: a prop_physics* at least W.ROUND_MIN 40 u across is walked round by its OBB (TW.SoldierRoundPiece: back out, then the nearer end toward the goal; W.ROUND_S 3 s a point; Stats Rounds); ways_test +2. Swarm round7 (construct, seed 7, 90 s): Stuck 260 (side7 299, note8 300), StuckWall 18, Body 242, Sidesteps 200, Rounds 14, StuckBy none 170 / tw_soldier 56 / prop 14 / low 2; Rests 67, Arrived 8 (single runs). tw_soldier HandleStuck's last resort was SetPos to a SafeNudge spot within 40 u, reached by MotionAnim after 4 s still with a goal: now walked as a Detour (NUDGE_S 1.5 s, run animation), set in place only when the last walked nudge left him within NUDGE_MOVED 12 u. Live 2 min after: 23 shuffles, 0 set in place, 0 errors. H30 (Combine 'jump' moves) evidence: the anims probe (now with sequence ground speeds, RunSpeed, Hops, Stucks, Shuffles, Nudged) shows Combine run sequences at x1.07 of ground speed (RunALL 214 vs 230), citizens x1.29, so not playback rate; 0 hops for every family in 2 min, so not the stuck hop; Combine log ~16x the stucks of citizens (TW_Stucks counts riders too, before the ride check). The teleport nudge was the remaining server-side candidate and is gone; needs the owner's look. H4 server half: every rifleman has a weapon model (TWWep) and a weapon-held sequence; the hands need a client look. |
| 831 | One voice (REDESIGN phase 2, first steps) | sv_voice.lua: TW.Tell(kind, facts) records through Memory (its own chronicle kind, or an "event" naming it when M.Events has it, else not) and says TW.Voice.Lines[kind] (a TW.L literal; To all/side/admin), holding a line equal to the last one for the same kind and side V.HOLD 30 s; a kind with no line is recorded only; TW_Told fires after a line is said. Loaded before sv_events; story layer (layers.py). sv_events.lua migrated: Set tells kind and kind_end, its strings are events.* keys. voice_test.lua (+13), events_test +2. Checked in the cloud copy: run_tests 2968 passed, 4 failed (the same 4 as the untouched copy there: no fixtures, Windows dir); check.py --internal fails only where the untouched copy fails too; layers, l10n, docs_ref, regression guard PASS. Verified on the owner's machine in row 832; unverified in game. | done |
| 832 | One voice done (REDESIGN phase 2): row 831 verified here; expand, assault, comeback, drop, doctrine told | Owner's machine, branch redesign/phase2-voice. Row 831 needed sv_voice.lua's PascalCase local renamed (naming gate, 9 uses); then check.py --internal ALL PASS. Migrated to TW.Tell, words in sv_voice.lua through TW.L: sv_expand.lua post_built / post_fell (Facts.Place = the region's name via TW.Regions.OfCell, so two posts told close together are both said; Memory already records a fall from its TW_PostFell hook, so the voice does not); sv_assault.lua assault_launched / assault_taken / assault_over (its "a region" fallback is TW.L); sv_war.lua War.Comeback (was local) comeback_rally (Percent) / comeback_upkeep, colours kept through Facts.Color; sv_drop.lua drop_landed / drop_claimed (Who = the player's name) / salvaged (to the side), "Promoted to %s!" and the wreck name fallback through TW.L; sv_acf_provider.lua EvolveDoctrine doctrine_evolved (Doctrine, Deaths, Facing, Share, Material, Ammo; the voice builds the sentence, facing words TW.L). New line flag Each: a discrete happening (crate, salvage, evolution) is said every time, never held. voice_test: every literal Tell("kind") in lua/tw (not a general's self:Tell banter) has a line, mutation-checked (removing L.post_fell fails it); it also caught a kind built by concatenation ("comeback_" .. mood), now spelled out. expand_test +3, assault_test 4, war_test +6, drop_test +1, arsenal_test +1, voice_test +8. Tests 3087 passed, check.py --internal ALL PASS, layers (a comment naming the provider file tripped it once; reworded), regression guard PASS. Swarm voice7 (gm_construct, 90 s, seed 7): no TW errors, caps 3, recycled 0; vehicle gates fail as on every gm_construct run (infantry-only map, row 815). Unverified in game: the swarm has no players, so the lines' look in chat is not seen. Still English outside TW.L (not part of phase 2): Ar.LastChange (side rows), the builder's loss report (sv_acf_provider.lua TW_BuilderCredit), sv_war.lua's player replies, PostMeta:GetName. Next: phase 3 (sv_works.lua). | done |
| 833 | Works registry and ruins (REDESIGN phase 3) | sv_works.lua (war layer, loaded before sv_expand): TW.Works.Add(kind, ent, site, owner, parts) for post, cover, mine, nest; owns the TW_Fort flag (mines unflagged, a nest's mount shares its flag); W.Lose(work or ent, why) with why wrecked / taken / retired / gone; W.Near(pos, radius, kind); W.Wreck(pos, radius): each kind's builder registers Works.Kind(kind, { Radius, Wreck }) and a blast loses then takes down every work within its kind's reach; W.Prune; EntityRemoved drops a vanished entity's work; no timer. Deviation from the REDESIGN contract: no Works.Clear (removals already arrive through EntityRemoved; nothing would call it). Expand registers posts (lost as taken or retired in E.Fall); Fort registers cover and mines, F.Retire loses its piece, kind cover Radius F.BREAK_R; Emplace registers nests with the mount as a part, kind nest Radius Em.WRECK_R, PostGone retires them; its two English lines are voice lines nest_built and gun_emplaced. Each builder re-registers what stands when its file reloads. Strike: TW.Blast calls TW.Works.Wreck(pos) once; F.Wreck, Em.Wreck and F.Hit removed. works_test.lua (new, 18 checks), expand_test +3, fort_test +4 (sink test now through the works), emplace_test +4, warmap_test flag check moved to sv_works. Ruins: a work lost as wrecked leaves stock rubble (sh_memory M.RuinModels: props_debris concrete_debris128pile001a/b, concrete_cornerpile01a, checked in hl2_misc_dir.vpk), sv_memory_ruins.lua (story layer): frozen, debris collision, no damage/physgun/tool, one pile per RUIN_GAP 120, cap RUINS_MAX 12 oldest first, kinds cover/nest/post; saved as optional Ruins (M.Clean validates, old saves load unchanged), laid again at load and restore, a player removing one forgets it. Old-save fixture dev/tests/saves/memory_v1_bigcity.lua (the real v1 bigcity file as a Lua table) loads unchanged in memory_marks_test. Headless 3138 passed (3 failures are H51 cami_test, another session's work in progress, not this row), check.py ALL PASS, layers, guard PASS. GLuaTest 17/17. Swarm works7 (gm_construct, --inject works, new probe block): t100 post 1 cover 45 mine 6, fort pieces 45 unregistered 0 unflagged 0; blast: registered false flag false wrecked true; t105 ruins 0 -> 2, concrete_debris128pile001b frozen, piece gone; no TW errors (vehicle gates fail as always on this map, row 815). Unverified in engine: nests (none built in the run). | done |
| 834 | Menu redesign (in progress) | Owner request: a ground-up menu covering every TW.CV, every TW.ClientCV and tw_weather, HL2 amber (cl_style.lua is already the HEV palette). Approved plan: cl_menu.lua (1422 lines) split into cl_menu_*.lua under 300 lines each; areas Command, Forces, Garage, Battlefield, World (new), Settings (generated from the registry, with search), Systems; server groups war, territory, infantry, at, world, access, perf, maintenance, debug; client groups hud, sound, camera; tw_weather, tw_factions, tw_foreign move into the registry; a coverage test fails if a registered setting has no menu row. DONE: registry regrouped (zones->territory, players->access, new at and world; Order field); tw_foreign = TW.CV.Foreign, tw_factions = TW.CV.Factions (string; sv_netcheck NC.StringCvars.factions checks ids, run_tests), tw_weather = TW.ClientCV.Weather (camera group, with battlecam_dead). cl_menu_spec.lua (pages, short titles, Kind toggle/slider/choice/text/key, Rows/Search/Missing) + menu_spec_test.lua (coverage, kinds, order, search, unlabelled setting caught, no setting named by hand). cl_menu.lua split: cl_menu_kit (helpers, TW.MenuKit, K.Area registry, MenuSync handles Text), command (+ Your vehicle card from Tuning), forces, factions (kept as an area: deviation), garage (frame passed to Build), battlefield, settings (new, generated, search, territory layer and maintenance cards), world (new: chronicle, forget memory, world rules, your view), systems; frame cl_menu.lua 294 lines; tw_menu tuning aliases settings. Loader, layers.py UI list, dev/tests/menu_source.lua (all menu files), seven tests moved to it, menu_ranges_test rewritten for the spec. Tests 3174 pass, layers PASS, guard PASS. Closed: net_smoke.lua loads every Client("cl_menu*.lua") in the loader's order (kit, spec, areas, frame) read from the autorun, and checks there is more than one. l10n.py reads every cl_menu*.lua and collects Card titles and notes, K.Area labels, the spec's L.x = { "Title", "Hint" }, page Label/Note, ButtonRow defs { "text", fn } and List columns { "Name"[, w] } (the last two were never collected before the split either); the English file 561 lines; dropped keys only tw.menu.tuning and the old server-rules note. REFERENCE.md regenerated. sv_live.lua menushot areas: command, forces, factions, garage, battlefield, world, settings, systems. CHANGELOG "TW Command menu". Gates: run_tests 3174 passed, 0 failed; net smoke 92 passed, 0 failed; check.py --internal ALL PASS; layers PASS; regression guard PASS (389 files). Unverified in game: every menu file (client-only, no headless vgui): row 835. | done |
| 835 | Menu: in-game look | The owner's client or the menushot probe (`tw_live_report menushot`, lua/tw/dev/sv_live.lua Probes.menushot) over the eight areas; check every Settings page, the search, and that nothing overflows. Known: the probe's last step sends `if IsValid(TW_MenuFrame) then ... Close()`, a global that cl_menu.lua never had (the frame is the local Menu), and `tw_menu` with no area only raises an open menu, so the probe leaves the menu open. | O |
| 836 | Live singleplayer pass: lethality, variety, gunnery | tw_hunt_players (honours ai_ignoreplayers), soldiers see riders, hip aim, roster shuffle and new weapons, 3 foundry marks per load, hordes field only their own works, beyond-target friendly-fire check, map NPCs of a kin are allies, crows shielded, kill-feed names, base removal clears its works, weather off the director deck, OutOfAmmo reads ACF link data (H34), miss feedback (H47). Ledger rows H34, H41, H44, H45, H46, H47, H59, H69, H70, H73, L1-L6. Open: L6 vehicle-gun team kill waits on the extended TeamKillLog row (gun, beyond_aim); none of this seen live yet past the TeamKillLog and Players probes. |
| 837 | Vehicle generator version 2: plan approved, phase 0 baseline | Owner request 2026-12-02 ("objectively the best both in model and practicality procedural vehicles generator for any needed type of vehicle"); the plan was run by the owner and approved with decisions D1-D6: `dev/docs/VEHICLE_GEN_2.md` (inside-out: parts, placement, smallest and simplest armour wrap, a free visual; competence first; "0 waste by tier 3"; every vehicle type; base game and ACF content only; this checkout). Phase 0: `dev/tools/render_tanks.lua` loaded the generator modules from `lua/tw/dev/` (they are in `lua/tw/`), a one-line fix; contact sheets render again for all six classes. New `dev/tools/vehicle_scorecard.lua` (`luajit dev/tools/vehicle_scorecard.lua [seeds=40] [json=<path>]`): mesh, armour and space measures per class and tier. Baseline over 960 designs, tier-2 tank: fill 0.20, armoured volume 2.7x and armour area 2.6x a tight plane wrap of the same parts, 26.8 t of plate, 80 slabs in 8.8 props. Today's parts list omits fuel, gearbox, motors, gyro and crates, so the ratios are an upper bound (table: VEHICLE_GEN_2.md section 8). Checks: `luajit dev/tests/run_tests.lua` 3214 passed, 0 failed; regression guard PASS (394 files); `luajit -bl` OK on both tools; a second scorecard run printed the same report. Nothing under `lua/` changed; nothing committed. Unverified: anything in game. Next: phase 1, on the owner's go. | done |
| 838 | Vehicle generator v2, phase 1 task 1: parts catalogue as Lua data | `lua/tw/sv_toolkit.lua` (`TW.Toolkit`), generated by `dev/tools/toolkit_lua.py` from `dev/tools/vehicle_model/toolkit.json`; `dev/tools/vehicle_model/acf_mounts.py` adds what a packer needs from the installed ACF-3 (model boxes, engine shaft, gearbox ports, gun breech, crew models with scan points and ergonomics, turret drives, motors, gyros, autoloader, container limits). Both generators have `--check`. `dev/tests/toolkit_test.lua` runs the installed ACF-3's own definitions in a sandbox and compares every field. Fixed at the source: the prototype's diesel and petrol densities were swapped against ACF-3 (0.832 / 0.745) and RotaryAutocannon was stale. Not in the game's loader yet (task 9). Checks: standalone `256 checks, 0 failed` after row 841; suite `23029 passed, 0 failed`; regression guard PASS (401 files); naming gate 0. Unverified: sizes against live entities (task 2, in engine). | done |
| 839 | Vehicle generator v2, phase 1 task 3: part choice | `lua/tw/sv_designer.lua` (`TW.Designer`): `Choose(brief)`, `Engine(choice, tonnes, allowed)`, `Fuel(pick)`, `Cut(choice, step)`; the decision chain of `dev/tools/vehicle_model/designer.js` from requirement to fuel. Parity with the prototype is exact at `vary = 0` over 54 briefs and 270 powerpack passes (`dev/tools/designer_fixture.js` writes `dev/tests/designer_fixture.lua`); one named exemption: fuel is compared on mass, because the prototype uses petrol's density for every fuel. No gearbox rule ported: the prototype's (`torque x 2.5 / 700`) is wrong for this ACF-3, `Chassis.GearboxScale` stays the owner. Checks: standalone `19176 checks, 0 failed`. | done |
| 840 | Vehicle generator v2, phase 1 tasks 6-7: armour wrap, shell, thickness | `lua/tw/sv_form.lua` (`TW.Form`): `Wrap(name, boxes, opts)` cuts the bounding box with planes from 60 directions (every 15 degrees in three views), each pushed against the farthest box corner, greedily by armour cost, to a plane budget and a gain stop rule; `Need(normal, need)` turns a line-of-sight target into plate thickness by the face's slope; `Shell(body, need)` moves each face out by its thickness so slabs, which thicken inward, end on the wrap. `sv_slabs.lua`: a face that carries its own `need` keeps it (two lines; today's 1616 slabs over 20 seeds byte-identical). Measured: 0 lost faces in 480 cases; shells pack into 2 to 3 props a tank (today 8.8); wrapping today's parts saves only about 10 % of cost and 5 % of volume over their bounding box, so today's waste (2.7x a tight wrap) is hull size, that is placement. One wrap costs 0.66 ms (LuaJIT, 5 boxes, budget 6). Checks: standalone `375 checks, 0 failed`. | done |
| 841 | Small crew models never spawned | `Chassis.SEATED` named ACF crew models `Sitting_Medium` and `Sitting_Small`; ACF-3 (since its 2026-07-21 class rework) knows them as `SittingMedium` and `SittingSmall`, skips its legacy remap for data that already has `ACF_UserData` (acf/compatibility/acf3/crew.lua) and falls back to the full-size `Sitting` (acf_crew/init.lua GetCrewModel). So row 763's "crew out of the top" fix never took effect for the two smaller models. Found by the catalogue's cross-check (row 838), which failed first; the two ids are fixed in `sv_chassis.lua`. Checks: suite `23029 passed, 0 failed`; guard PASS. **Unverified in game**: low turrets now get the medium model (gunner ergonomics 0.85 instead of the full-size model's 1 with its head through the roof); wants a paste test and a look at crew-to-breech sight on the next server run. | done, live check owed |
| 842 | Vehicle generator v2, phase 1 tasks 4-5: clearances, placement, packer | ACF-3's placement rules read from source and filed (GMod wiki, `wiki/systems/acf-ace.md`): overlap uses real collision shapes and exempts baseplate, turret drives and controller; crew-to-breech, breech-room and autoloader sight lines and what blocks them; the driveshaft angle formula (68 warn, 85 break); manual reload sums Loader, Commander and Gunner and caps at 2; ring and trunnion load limits and the slew formula (a turret balanced over its ring turns fastest); crate, cassette, autoloader, fuel tank and gearbox sizing. Consequences for the design: turret crew may hang into the hull only until their scan point reaches the turret floor; a Trans engine lies across the hull with its port at its origin; today's engine origins sit on the floor so the big V12 hangs 11.6 below it (unverified whether that is hit). `lua/tw/sv_pack.lua` (`TW.Pack`: class sheet as data, real part sizes, turret built round the gun's swept envelope, hull stations with elastic fuel and ammunition, every allowed arrangement scored by the armour that wraps it) is being built to a written contract; file split differs from the plan's note (`sv_toolkit`, `sv_designer`, `sv_form`, `sv_pack`). | in progress **Stopped 2026-12-03 at the owner's request (out of tokens):** the packer contract is written (`C:/Users/owner/Dev/Projects/Scratch/total-warfare-vehicle-generator/CONTRACT_PACKER.md`), the packer agent was stopped after its first step (the `trans` flag on transaxial engines in the catalogue; suite 23029 passed, 0 failed, guard PASS), no packer code exists yet. Open gap: an unmanned turret's hull gunner needs ACF's remote screen (`acf_turret_controller`) placed as a part; its rules are unverified. Resume from `HANDOFF.md` in that folder. **Done 2026-12-03:** `lua/tw/sv_pack.lua` (2678 lines) and `dev/tests/pack_test.lua` (100 briefs by default, `TW_PACK_BRIEFS=1000` for the full run, all 1000 legal); suite 23126 passed, 0 failed (3 min 14 s); an independent audit of 60 fresh briefs found no overlaps, no part outside the armour, fuel and rounds complete, deterministic. Every design warns on the far wheels' driveshaft angle (73-80 deg, ACF warns at 68, breaks at 85). Tasks 8-11 handed to a Haiku runbook with a gate: `C:/Users/owner/Dev/Projects/Scratch/total-warfare-vehicle-generator/HANDOFF_HAIKU.md`. |
| 843 | Foundations levels 1-3: the truth, what TW knows, the rules | Levels 1-2 (sessions of 2026-12-06): `sv_truth.lua`, `sv_know.lua`, `cl_know.lua`, recorded in dev/FOUNDATIONS.md. Level 3: `lua/tw/sv_rules.lua` (TW.Rules): Players Tier/Witness/Heard, Minds Target, Map Uses, Install Allowed, Bodies Hit, Forces Purpose, History Marks, Cost BodyCap; `R.Decide` once a second writes R.Now, applies nothing; `tw_live_rules` -> data/tw_live/rules.json. sv_know uses R.Heard (3000 u open, 1000 u through walls) and R.In; server and client report kind models (cl_know.lua, bounded 64); Install reports `Providers` (TW.Providers.Available) instead of naming ACF; layers.py files the foundations in core, sv_reading in terrain. Checks: rules_test 32 passed, know 6, truth 4; syntax all files OK; check.py --internal: REFERENCE.md and localization regenerated and PASS, naming 37 -> 12 (rest in sv_live_world.lua), layers fail only on sh_ribbon/sv_dress/sv_dress_skin (other chat's work); suite 2 FAIL (ride, drop: text checks on tw_soldier.lua, sv_drop/cl_hud/cl_warmap, files this work did not touch), net smoke stops at cl_menu.lua:22 GetWorldPanel, guard exit 1 on 42 context-comment WARNs in files this work did not touch (none left in the foundation files). Live, cmdr_nova, two arenas: see FOUNDATIONS.md; no new TW error. | done |
| 844 | Foundations level 4: the world does | `lua/tw/sv_apply.lua` (TW.Apply): Players via tw_soldier `Watched` = R.IsBody; Bodies via tw_soldier `ENT:OnTakeDamage` (R.Hit, bad amounts zeroed); Install via sv_infantry `SpawnSoldier` (R.Fielded); Cost via `Inf.NPCCap` (rule cap); Minds/Map/Forces via `Inf.AssignSpare` -> `TW.Apply.Search` (R.Order, R.Nearest); History via `TW.Apply.Tick` -> `TW.Memory.Scar`. sv_rules gained R.Order, R.Nearest, R.IsBody, R.Fielded, mark keys. Checks: rules_test 42, apply_test 4 (written first, seen failing on the reload bug), truth 4, know 6; soldier_vis_test's old view-cone checks rewritten for the rule; syntax all OK; suite ends in the known crash (Known defects), with the two crashing files skipped 23392 passed, 2 failed (ride, drop, older); REFERENCE.md and localization PASS; naming 12 (all sv_live_world.lua); layers only sh_ribbon/sv_dress/sv_dress_skin. Live, cmdr_nova: dev/FOUNDATIONS.md "Level 4 built"; one error at reload (`sv_apply.lua:46`, fixed). | done |
| 845 | Foundations level 5: the player sees | Dev reading `tw_live_sees` (look, shoot, scar) (lua/tw/dev/sv_live_sees.lua + cl_live_sees.lua): his machine samples which soldiers are on his screen, his frames and model validity, and takes the screenshot; the server joins what it froze at the same moments. Live cmdr_nova, owner away: 0 frozen on screen in 1267 pairs (8 readings); all models drawable incl. hunter, vortigaunt; his bullet 138 -> 113 as R.Hit, lethal: OnKilled at 0 s, never drawn again (entity lingers 2.0 s, F5-2); rule search reached squads on his screen; Map branch not reached; cap 260 held (not moved); client FPS unverified (window unfocused); a kept scar was missing on his screen until TW.Memory.Restore (F5-1). Checks: truth 4, know 6, rules 42, apply 4; syntax OK; check.py --internal as baseline plus REFERENCE.md regenerated; report.json errors 5 (baseline) throughout. | done |
| 846 | Foundations level 6: the path's end on his screen | Decided: level 6 = each pillar's last clause of its path, true on his screen at smallest size, shown with glance (FOUNDATIONS "Level 6"). Live cmdr_nova, player dead, unfocused; cmd.txt and the mailbox only. History: decals lost to the engine's global budget (r_decals 2048), not to overlap (views l6s1-l6s4). Map: watch/cover branch fired live (8 squads sweep/cover); the cover cell is open toward the enemy (views m2/m3) -> F6-1. Bodies: shoot dealt by the world (F5-9); the 2.0 s is the engine's BecomeRagdoll branch; a 0.2 s removal (soldier_death_test red->green) ran live at 0.21 s but the body was then not seen, withdrawn -> F6-2. Players B, Minds, Cost need the owner. Checks: truth 4, know 6, rules 42, apply 4, evidence 19 (LuaJIT 2.1 via lupa, cloud copy); report.json errors 5, tick 15.0 ms throughout. check.py, guard and commit not run (no shell on his PC this session): H6-2, H6-3. | done (live parts), checks pending |
| 847 | Level 6 finished with the owner's answers | Forces: purpose from a side's nature (R.NATURE; combine hold, rebels raid live). Map: R.Post counts cover and watch from the threat (watch post seen on the prison wall, w1/w2). History: scars drawn by each client from the kept list (512, snapshot v3), not engine decals (h11-h17; two wrong turns seen and fixed: the decal sheet, a ground seam). Minds: a hostile side knows a player by name where it saw or heard him (know_test). Bodies: engine's 2 s kept for the falling body (soldier_death_test). Dev: tw_live_reload clients compile the current file (LiveCmd.ClientCode); loader loads the live readings. Tests: truth 4, know 9, rules 68, apply 4, evidence 19, memory_scars 6, soldier_death 4, memory 137 and live_reload 7 (mini harness). Errors 5 old, tick 15.0 ms. Not run: run_tests.lua whole, check.py, guard, commit (no shell): H6-2..H6-4. | done; live checks with him: F6-7 |
| 848 | Level 6: what is left | F6-8 done (Minds' player records in sv_know_players.lua, loader line added). Left for level 6, nothing else: F6-7 (him alive and playing: Players B, Minds live, Cost), F6-5 (a map load), H6-1..H6-4 (a shell on his PC: docs_ref, check.py, guard, run_tests.lua, commit). Screen control cannot type into a terminal, so these were not run. Tests 4/9/68/4/19/6/4, memory 137, live_reload 7; errors 5 old; tick 15.0 ms. | waiting on him |
| 849 | Level 6 checks closed; level 7 chosen | Cloud copy of his checkout (no shell on his PC). H6-1 REFERENCE regenerated (+sv_know_players row). H6-3 suite (2 crashing files skipped): 23194/7 -> hulk_break_test counted an engine decal for a hulk scar (stale since level 6's drawn scars), test updated; 4 Linux-only fails (dir /b, CRLF); with stand-ins 23199 passed, 2 failed (ride, drop, old). H6-2 check.py: known fails only after sv_know_players added to layers.py CORE; guard not run (outside the opened folder). H6-4 commit not done (no git). Level 7 = the player acts (FOUNDATIONS "Level 7"), F7-1, F7-2. | done; commit and guard waiting on him |
| 850 | Vehicles: believable paint over the whole contraption, real wrecks, readable Combine tanks | Livery (sv_unit_render Units.Livery) painted only some meshes, in saturated faction colour; hulks picked the acf_baseplate hologram cube or a tiny part; the Combine livery's Citadel metal and flat debugwhite kit read as black slabs on rp_salla; a Lua refresh of sv_vehicles wiped the library (it tested `IsValid(game.GetWorld())`, which is false live) | Livery: every paintable prop and prop2mesh controller (originals copied, idempotent) gets the side's hue desaturated, grimed and knee-compressed with per-panel wear; glass, lamps, tracks and crew left alone. Hulks: M.HulkPick takes a part at least half the vehicle's length, else an HL2 stand-in (APC or car) by length. Foundry.Prebuild builds v2 dressed (falls back undressed). sv_look: overwatch armour phoenix_storms/grey_steel, kit dark/steel/rubber textured (metal_plate, grey_steel, car_tire; all ship with GMod). sv_vehicles republishes on refresh via V.Seeded, and a republish drops V.Cache entries for gen: ids (the same ids get new seeds, so the cached build fielded the old design and paint until a map load). Live trap: GMod auto-refresh logs "Unhandled Lua Refresh" for sv_vehicles.lua and does not run it; reload it with `tw_live_reload tw/sv_vehicles.lua` (paths are under lua/). Dev probes: hulkparts, vehlook, genlist, reseed (sv_live_hulk.lua) | verified: render_lod 16/16 (cache check old FAIL / new PASS), hulk_break 42/42, foundry_v2 dressed-equals-plain 6/6, sv_look harness old FAIL / new PASS; glance on rp_salla: T-85M fully painted, Combine tank grey steel reads against snow. Unverified: a fresh war spawn with the new look; v2 (tw_vehicle_gen 2) not yet on in the live war |
| 851 | Battle cam follows one fighter at street level (gm_grandurbanjungle) | **Cause:** the drone hung a median 1,247 u out and 628 u up, above the trees, and often on an empty point: a soldier was readable in 0-2% of frames. **Change:** it follows one living man (a squad leader with a `TW_Tag` when in reach, kept while he lives), about 425 u out and 120 u up, picking the spot by hull traces outward from his head; behind a mover, over a fighter's shoulder; moves under 500 u go straight instead of climbing; the caption shows his `TW_Tag` (name, doing, why). Files: cl_battlecam{,_fly,_screen}.lua, sv_battlecam{,_clash}.lua, battlecam_test.lua (one assertion changed on purpose: a clash is filmed on one of its two men, not their midpoint). **Verified:** the real client camera files run server-side on gm_grandurbanjungle (screen and keys faked), 6 squads a base: readable soldier 0% -> 91.6%, on a living subject 20% -> 100%, captioned 20% -> 100%, blind 2.6%, longest blind while following 1.6 s; a fighting run (bases <= 9000 u: 307 shots, 96 hits, 4 vehicles, TW gates pass) readable 67%, on a living subject 94%, blind 12.2% of which all but 7 frames are the drone in transit. One run per case. Suite on a copy 25002 pass / 2 fail (sv_atlas.lua:166, cl_atlas TW_AtlasHere: both failed before this); regression guard pass. **Installed** into this checkout with the client closed; suite here 25002 / same 2 fail. Undo: `python C:/Users/owner/Dev/gmodds/tw_cam_work/install_battlecam.py --undo`. Ten dedicated-server launches were used, several while the client was open. **Unverified:** nothing seen in a real client (look, leaf cover, caption layout, motion comfort, frame cost, dormancy); vehicle framing not measured separately. **Assumptions (owner away):** 'gm_urbancity' = gm_grandurbanjungle (owner confirmed); 'never films one person' (BC5) still holds for the story list, the camera now anchors each fight on one of its men; 'no teleport' (BC6) kept. **Seen, not touched:** cl_atlas.lua:171 `A.HERE` is nil on the client (place-name banner dead; client error at load); sv_reason_words says 'Standing watch at X' with X changing as the man walks. **Owner watched it (2026-12-13): it kept closing on a man standing under a bridge.** Cause (mine): `Cam.Anchor` moved a fight onto any named leader within 700 u, idle or not, and kept him. Now the man is chosen by what he is doing (shot/claw 100, hit 80, moved 30, else 0; a name only breaks a tie), and a story whose man does nothing scores `Cam.STILL`, so the director leaves it. Reproduced in `battlecam_test.lua` first; suite 25005 / same 2 fail; guard pass. **Not verified:** in the owner's game; that weapons which fire projectiles (no `EntityFireBullets`) are seen before their first hit. |
| 863 | Wars without vehicles have a commander: the general gets his infantry (`sv_army.lua`, `tw_infantry_command`, `tw_army`) | **Measured cause:** without vehicles every squad was a `Fixed` unit, so the general ordered nobody (untouched copy: 0 orders, 0 scouts, 0 assaults; plan `build-up` on 1493 of 1493 samples). Also: with ACF absent but `tw_max_units` > 0, sides saved supply for a vehicle that could never be built. **Change:** his rifle squads are his units: he sends one to look, stages, strikes or refuses, falls back (a swarm never); an unwatched zone is unknown, not empty; the order is one rung of `Inf.AssignSpare`; `Quota.NoVehicles()` stops vehicle saving. **Before -> after**, 6 paired 600 s wars with no ACF (gm_construct, gm_marsh, gm_genesis; same matchups and seeds; `dev/tools/staleness.py`): general orders 0 -> 168, scouts 0 -> 17.5, assaults 0 -> 3.0, refusals 0 -> 2.3, region captures 4.7 -> 8.3, regions changing owner 0 -> 0.2, wars where the leader got twice the ground and kept it 6/6 -> 2/6, deaths 92 -> 80. **Barely moved:** share of even fights 0.21 -> 0.28, regions still seldom retaken; squads on `raid` fell (273 -> 115 samples). Six wars a side is a small, noisy sample; no faction balance claim. Tests: `dev/tests/army_test.lua`; live tree 25028 passed, 2 failed (the atlas two, failing before); tuned only on gm_flatgrass seed 101. **Not verified:** in the owner's client; the `tw_max_units 0` route with ACF installed (unit-tested only; wars ran with ACF absent); `tw_army` output in game. **Assumptions (owner away):** infantry command on by default and only with no vehicle in the field; `Raiders` shares by doctrine (standard .25, guerrilla .5, swarm 0, fortress .2, blitz .34, settler 0) are guesses; sight stays the existing 4500 u radius (no line of sight); feints, squad-mix countering and supply raids were left out. **Found (also on the untouched copy), cause found and fixed 2026-12-15:** headless servers froze within seconds of war start (6 of 12 baseline wars, all three 4-side ones): not a hang but a 20-40 s one-tick stall, `Inf.PreloadSides` loading every new army's models through `util.IsValidModel` at once (the main thread in `CreateFileA` was the engine probing model files). Now a one-model-a-tick job; see `dev/docs/HANG.md` "Third freeze". |
| 864 | Bigger, busier war inside the tick budget (`dev/tools/warprof.py`, dev/docs/BENCH.md) | **Measured cause:** `EmitSound` by script name took 20-28 ms a call on the dedicated server (by wave path 0.002 ms) and was about 15 of a 48-cap war's tick; armies were also bought from the purse, so a 48 cap fielded about 15 on gm_grandurbanjungle. **Change:** `TW.Emit` plays the script's wave (gunfire, horde, technicals, launchers); a free opening army per side, a squad every 3 s, never where a player sees it (`Inf.Produce`); `MEN_PER_STREAM` 24 -> 48 and `squads_per_base` max 8 -> 12 (cap 96 at the default level); the heap rule reads the rise of the heap floor (`R.HeapGrowth`), not sawtooth swings; `TW_WaysCover` no longer sets `Ways.Ready = false` while it rebuilds, and a search overtaken by a new graph is not cached. **Before -> after** (4 sides, 250 s, window 90-240, cached routes, seeds 7 and 11, general-led infantry on, no human): gm_construct alive 40/41 -> 92/91, tick avg 15.15/15.17 -> 15.15/15.15 ms, p99 47/46 -> 32/38, peak 162/157 -> 151/350, shots 4434/4099 -> 11010/11499, deaths 39/43 -> 78/92, distance (thousand u) 365/334 -> 907/918, sectors taken 6/4 -> 6/5. gm_grandurbanjungle alive 37/39 -> 91/90, avg 15.15/15.30 -> 15.15/15.17, **p99 40/49 -> 92/93**, peak 178/265 -> 272/263, shots 546/349 -> 3527/3024, deaths 12/3 -> 35/49, distance 462/453 -> 1418/1367, sectors 0/0 -> 5/6, vehicle shots 4/11 -> 71/159. All soldiers animating (`--watch-all`, one jungle run, alone): 93 alive, avg 15.15, p99 43. Suite 24846 -> 24854 pass, the same 2 atlas fails before and after; rules_test 68 -> 71. **Open:** the jungle tail is engine path searches that fail (89 in one run, about 90 ms each, 8 s in all; the ones that succeed average 0.4 ms), asked by soldiers Ways gave up on (misses: NoFrom 1227, NoTo 318, Apart 193, NoPath 27). All 89 had start and goal in one connected piece of the navmesh, so refusing by piece would not help; 47 had goals over 64 u off the mesh (a lead, untested). A map with no route cache yet pays the slow search until the graph is built. **Not verified:** anything in the owner's client (frame rate, how the gunfire sounds, far soldiers), the sound cost on a listen server, a hot load into a running game (none was running), headless runs' run-to-run spread (four servers ran at once). An already running game keeps the old `squads_per_base` maximum of 8 until it restarts. **Live tree after install** (`check.py --internal`): 25033 pass, 3 fail (the 2 atlas ones and `chassis pin` on 48 vehicle recipes, in files this work does not touch); naming and comment guards also red, on lines this work did not add. **Assumptions (owner away):** a free opening army is acceptable; the new per-level sizes; the request's 'over budget' 30 ms was the gap between ticks on a 33-tick server (`TW.TickTime`), not TW's cost. |
| 865 | The enemy answers a dominant player: a Hellfire carrier, and the war keeps its hands off the Rival's savings | **Measured cause** (MBT-05 headless, gm_flatgrass, --units 6): front about 995 mm, past every gun and the 400 mm missile team, so the Rival had no answer; the war never judged a player's vehicle at all. **Change:** a player's vehicle is judged like any foe (`Matchup.PlayerFoe`: flank/avoid, remembered 60 s); when the seen front beats every gun the Rival builds an IFV with an AGM-114 rack and laser computer (`Chassis.MISSILES`), holds 5000 u off a side face and walks its own infantry out of the blast (order `Clear`); the vehicle buyer (`Quota.ForVehicles`) and replacement squads leave `RivalHold` alone. Faults found in war and fixed, each with a test: crate with no round length/propellant (missile dropped off the rail), crate with no caliber (every hunter paste failed in the generator). **Verified:** suite 24869 pass, 3 fail (quiet: sv_atlas and the uninstalled bench files; cl_atlas flat text; chassis pin, from the BARE strip), same three as without this change. Staged wars (front known, 400 supply, no infantry): Hellfires flew 4700-6600 u and hit, MBT crew 1/4 and 2/4. One unstaged war: two launches both hit, crew 2/4, then the MBT killed the hunter. **Open:** (1) in most unstaged wars the carrier does not fire or is not bought: one friendly soldier stays about 195 u from the player and the splash veto holds every shot (cause of his not moving unknown, though ordered); (2) a gun hunter is chosen if the front is unseen at the time; (3) one run saw two launches fly away from the tank, not reproduced. **Unverified:** anything on a client (rack and missile looks, Rival card, film), GLuaTest, a live player instead of the bench bot, AT-4 Kornet's penetration (never measured). **Assumptions:** hostile sides share the Rival's knowledge; carrier priced as a tank; only the Rival builds carriers, ordinary war purchases do not. |
| 866 | Someone comes to find you (`sv_arrive.lua`, `sv_acquaint.lua`, `tw_arrive`) | **Why (VISION: a soul with a reason to be where you meet them; a past that knows you):** a player who joined a map and did nothing could stand for minutes and meet nobody. **Built:** the war starts by itself; one side sends 4 from out of sight (nearest ring first); the leader's tag says why they come and he greets the player by name; nobody shoots before the words, then 10 s grace, then normal rules; each side remembers meetings and kills per player in `data/tw_bases/souls.json` and says so. Once per map load. **Verified:** headless `dev/tests/arrive_test.lua`; dedicated server with a held bot (`swarm.py --arrive`): words 8 s after placement (gm_construct, 1046 u), 12 s (gm_flatgrass), 13 s (flatgrass `--no-acf`), no TW Lua errors. **Not verified:** any real client (PlayerInitialSpawn and IsListenServerHost on a listen host, the holo tag, the greeting's sound and timing, frame cost); gamemodes other than sandbox-derived; a player who walks away at 200 u/s (the patrol does 230 and re-aims, so it closes slowly); a second map load reading souls.json on a real install. **Assumptions (Ally away):** default on, only for singleplayer or the listen host (`tw_arrive 2` for bots and dedicated); all sides hold until the words, then only the speaker's for 10 s; a side with blood to settle or holding this ground goes first unless much farther; spawning behind the player's back counts when nothing hides them; a stamped past (wrecks, graves) was not built because of the 2026-12-12 ruling; grace left at 10 s (the guest dies about 12-17 s after the words with `tw_hunt_players 1`). **Harness:** `--arrive` in selftest.py and the probe; the probe holds the server bot still (the engine's bot walks forward by itself, which had made earlier runs look like a slow patrol). **Check:** `check.py --internal` 25098 passed, 3 failed (the same 3 that failed before this work: sv_atlas.lua:166 print, cl_atlas.lua flat text, chassis pin of 48 recipes); regression guard FAIL as before (its warnings in touched files are two old sv_factions.lua lines); naming 74, of which 38 predate this work and 36 are sv_ways_path.lua, changed by another session meanwhile; all other steps PASS. |
| 867 | Jungle hitches from failing path searches (`TW.SearchGoal`, `W.Flat`) | **Measured cause:** the engine's `path:Compute` searched the whole mesh (90-150 ms) and failed when the goal was not a place to stand: of 50 failures, 35 had it off the mesh (set onto it: all succeed, 0.2 ms) and 15 in a blocked area. **Change:** the search is aimed at the mesh under the goal, past a blocked area to an open neighbour; Ways searches read positions from number arrays (60 -> 14 ms on 73k floors). **Before -> after** (gm_grandurbanjungle, 4 sides, 250 s, cached routes, seeds 7/11/13/17): failed searches 67/138/132/100 -> 1/0/4/1; tick p99 64/93/91/87 -> 39/39/42/40 ms; alive about 91 both. **War activity (rechecked):** the first pairs looked quieter on jungle (engaged 14 -> 9), from one run per seed. Repeated under the same load: before 8.2 (2 runs, 4.6-11.8), after 10.6 (6 runs, 8.3-15.8), shots 1538 -> 1633, deaths 39 -> 38: no difference found; one under about 25% cannot be ruled out. Identical code on one seed gave 9.0 and 15.8 engaged. **Open:** in one of six runs 452 search goals were aimed 200-320 u above the point asked (to the nearest mesh); whether that is a roof needs eyes in game. **Tried and backed out:** `W.NODES_MAX` 30000 -> 120000 (jungle's graph is cut off at 30000 of 73k floors): long routes back up the one `ways_path` job, median wait 11 s, war nearly silent (dev/docs/WAYS.md). **Verified:** suite 25098 passed, 3 failed (two atlas, chassis pin; none from these files); headless runs. **Not verified:** anything on a client; `check.py` not rerun. **Note:** swarm slot 12 ends war runs with no vehicle ready. |
| 868 | The Rival's hunter arrives and fires (`sv_rival`, `sv_vehicles`, `sv_quota`, `sv_unit_sense`, `sv_colony`); war vehicles look stock; missile guidance and crate | **Measured causes** (MBT-06 headless, gm_guadalcanal): the hidden spawn spot was moved into view and refused, silently, every time; ordinary buys took every free vehicle slot; the carrier parked where ground hid the mark, or on a goal 1374 u from it; own stranded soldiers held the splash veto for ever; colony works spent the supply being saved; ATGM guidance was lost when the gunner retargeted in flight. **Change:** `FindSpawnSpot` takes an accept rule; a waiting hunter claims a slot (`TWState.RivalSlot`); `HoldPoint` picks a seen point near 5000 u and gives up a blind one; `Unit.Patience` (10 s, hunting carrier only) stops own foot soldiers holding the shot, friendly vehicles and players still do; works leave `RivalHold`; `Unit:GuideHold`/`GuideDot`; ACF parts and tracks keep stock colour; reload crate on the ring inside a bin. **Verified:** suite 25151 pass, 1 fail (chassis pin, red before this work); a failing test first for each rule. Wars with all fixes: seed 11 MBT down at 93 s (3000 supply given), seed 13 down at 139 s (600 given). Before the last fix: seed 12 crew 2/4, seed 13 no hunter. Missile bench 4/4 miss to hits. **Not verified:** anything on the player's client or settings (bench: 8 squads a side, 96 NPCs, 4 units, supply given); a war with no supply given; MBT-05; a moving or shooting-back player; the bot tank is parked. Open: with the vehicle cap full and no losses the hunter still waits. |
| 869 | War speed: wars can run faster than 1x and stay the same war (`tw_speed`, menu War controls, `sv_speed.lua`, `dev/tools/speed.py`, `dev/tools/speed_probe.lua`, `dev/docs/SPEED.md`) | **Root:** the brief's suspect (server gameplay timed on the real clock) is not so: every server `SysTime`/`RealTime` call is a stopwatch, budget, log throttle or one rate limit, and TW's server clock is game time. `game.SetTimeScale` runs more ticks a second at the same 0.01515 s tick, so per tick the war, physics and ACF are unchanged. **Engine limits (gm_flatgrass probe):** SetTimeScale 1/2/4 delivers 1.0/2.0/4.0x; asked 8 or 16 it delivers 5.0x (GetTimeScale still reports the ask); `host_timescale` reaches 8x but needs `sv_cheats` (rejected); `phys_timescale` changes only physics (rejected); tick rate cannot change live. An overloaded server just runs the clock slower (8 ms of work per tick, 4x asked gave 1.78x), nothing is skipped. **Real-clock gameplay was on the client** and moved to game time: `cl_battlecam` keepalive (the server lease is 6 game s, the client sent every 2 real s, so it lapsed above 3x) and drone pilot step, `cl_ambience` sound and rubble travel delay. Left on the real clock on purpose: rifle sound spacing, UI, director cut rhythm of the cam. `sv_tick` job budget stays whole above 1x (listen host frames would otherwise starve design and route jobs in game time). **Control:** `tw_speed <1-5>` and the menu row (destructive tier: host, admin; `TW.Speed.Clamp` to 1..`TW.SPEED_MAX` = 5; only `SetTimeScale`, never `host_timescale`); the governor steps the speed down when the machine delivers under 85% for 3 s and up again with room; it resets to 1 on shutdown. **Twin wars** (tag twin2, 3 maps x 5 seeds x 1/2/3/5x, 900 game s, headless, 3 at a time): gm_flatgrass, gm_marsh, gm_bigcity_improved_lite. Tolerance fixed before reading: a metric differs when means are > 2 standard errors AND > 10% apart; a speed passes with at most 3 of 30 cells differing (chance gives about 1.5). Result: 2x 0 of 30, 3x 1 of 30 (flatgrass men lost +13%), 5x 1 of 30 (flatgrass leader share): all pass; first vehicle at 91-96 game s at every speed; supply, vehicles built, squads within spread. **Ceiling 5 (the engine's own; above it the engine delivers 5.0 anyway).** Delivered on this machine with three wars and other sessions' servers running: 2x 1.93, 3x 2.68 (one 0.62 under load), 5x 4.16 (flatgrass 4.84, marsh 4.47, bigcity 3.16). Cost per tick falls with speed (flatgrass 2.2 ms at 1x, 1.7 at 2-5x; p99 tick gap 30 ms to 21-24 ms); heap unchanged; stalls >100 ms not more at speed (the 1x runs on marsh and bigcity were the contended ones). **Not proven:** no war reached its end in 900 s, so winner = who led at 900 s (leaders flip at every speed on marsh and bigcity, flatgrass stays Combine in 19 of 20 runs); the 1x runs were not repeated, so the noise floor is the seed spread; the Rival (needs a hostile human), the Atlas history and the battle cam were not exercised headless; gm_construct has no navmesh headless (infantry only), so 59 earlier infantry-only wars (tag twin: same result) are not in the table. **Assumptions (Ally away):** director cut rhythm stays real time, drone flight steps by game time; a player's own reactions are slower relative to the war at speed; `cl_air` flights use `RealTime` but nothing sends flights now (dormant, unchanged); radio squelch uses a game-time timer against real-time sound, may cut a line at speed. **Mishap:** I ran `rename_locals.py lua dev/tests dev/tools/bench --dry-run` believing it a preview; the tool has no such flag (only `--check`), so it renamed in-function locals in 8 files that are not mine (dev/tests live_world, predict, purse, reload_angle, requisition, reverse, vnav_pack tests and `sv_ways_path.lua`); bytecode identical (the tool checks), all compile, no earlier copy to restore, left as is. Also added `GetTimeScale` to the suite and bench mocks and `TW.SPEED_MAX` to net_smoke. | Installed live; suite 25250 pass, 1 fail (chassis pin, not mine); chaos gate, net smoke 94/0, bench smoke, REFERENCE, localization, naming, layers pass; regression guard fails on comments in other files. | **Done.** Client only: how it feels at speed, client frame time, battle cam and sounds keeping up. |
| 870 | Minimized (0.6.0): one War page, war presets, AI skill dials (`sh_presets`, `sv_presets`, `cl_menu_war`, `sh_config` skill block, `cl_menu`, `sv_net`, `sv_netcheck`) | **Owner:** open the menu (Tools > Construction > Total Warfare Menu), pick a war preset, step in; delete what the story does not use, keep the generator. **Root:** the menu offered every subsystem as a page; the story needs one page and a war chosen as a whole. **Done:** presets Invasion, Rebellion, Occupation, Uprising, Pitched Battle, Outbreak, Antlion Hive (sides, names, colours, alliances, purse, income, and the living settings each needs; `preset` command replaces `war_start`); dials `tw_skill_aim` (scales TW.Skill.AimError, infantry proficiency and AT missile error), `tw_skill_detect` (TW.Skill.Reaction), `tw_skill_rival` (Rival study time), default 4 = previous full skill; other pages only with `tw_menu_debug 1`. Removed: Atlas, Nemesis, campaign (days, round clock, careers, chat titles, free strikes, contracts), war map, spawn-menu/LVS/VJ/Legion/carrier/far-fight providers, migration, 9 menu pages and their commands, `tw_legion_cap`, `tw_legion_real`, `tw_war_rounds`, and every branch that read them. Backup before deleting: `C:/Users/owner/Dev/_backups/total_warfare_pre_minimize_2026-12-20`. | Syntax 728 files; core 592/0; net smoke 88/0; regression guard PASS; check.py ALL PASS; full suite 25526/0. | **Done, not played.** Not seen in game: the War page, a preset start. Story pieces still to build (listed as "Still coming" on the tiles): Invasion landing at the map edge, a destroyed base ending the war, rebels riding the player's vehicle and giving directions, the Rebellion's hidden camp and vehicle theft, Occupation escalation. The chronicle's day number stays 1 now that no campaign advances it. |
| 871 | The presets tell their story (0.7.0): edge landing, sieges and the won war, hidden camp, vehicle theft, escalation, riders (`sv_siege`, `sv_camp`, `sv_steal`, `sv_hitch`, `sh_presets`, `sv_presets`, `sv_war`, `sv_war_place`, `sv_netcheck` EdgePoint/Compass, `cl_menu_war`) | **Owner:** "get features to a production state": the Combine land at an edge or corner, the base is destroyed and they leave, rebels ride with the player and point the way, the Rebellion's unknown camp and stolen vehicles, Antistasi-style escalation. **Root:** a war had no ends: bases could not fall, sides could not hide, vehicles could not change hands. **Done:** preset side flags Edge, Hidden, Thieves, Escalate and preset Next; a war base's hold drains while enemies alone hold its yard (and from hostile shots at its console), falls at 0, withdraws its army away from the enemy and leaves 45 s later, then the war is won and the next war is offered (Global2 TW_NextWar, War page card); hidden camps are left out of enemy war plans, intel, route avoidance and Go there until an enemy comes within 2500 u; thief squads take a still, unguarded enemy vehicle after 8 s at its hatches (repainted, thieves as escort); occupier escalates at 20/40/60 % of peak ground lost (+25 % income, 120 supply a step); a squad sometimes hitches a ride on a joined player's standing vehicle and any riding escort points out the nearest enemy (ACT_SIGNAL gesture + call). selftest `--preset`, `--fall-after` for live checks. | Syntax clean; core 651/0 (story_test 59 checks); net smoke 88/0; regression guard PASS; layers PASS; full suite 25587/0; check.py ALL PASS. Live (swarm, gm_flatgrass, `--war-start --preset invasion`): the probe showed the preset start placing nothing over a running war (fixed: War.End unregisters its bases at once; war_test, story_test); later live runs could not boot (no heartbeat, a silent tw2 srcds pid 97328), so edge placement, the forced fall and the won war are proven by tests only. | **Done, not played.** Not seen in game or a live run: the edge landing, a base falling and the next war offered, gestures on seated riders, a theft, the menu's side status and next-war card. |
| 872 | The battle cam shows what it says (0.7.1) (`sh_battlecam`, `cl_battlecam`, `cl_battlecam_fly`, `cl_battlecam_screen`, `sv_battlecam_clash`, `sh_bare`, `sv_infantry_ride`, `tw_soldier`, `sv_mind`) | **Measured** (owner's client, gm_marsh at night with a weather addon, screenshots): many shots hidden by foliage, picture median 5-15 of 255, 90 s on one motionless creature titled "closing on". **Root:** the director checked that men were near, never that they were in the picture. **Done:** occlusion query (`util.PixelVisible`) judged by `Fly.Judge`, sides that hide the subject are shunned; exposure from a 16x16 copy of the frame every 2 s (`render.GetLightColor` did not see the weather addon's night); quiet stories only from men who move; storyline names renewed; `Units.SetFlag` copies the flag colour; swarms take no prisoners, `ENT:Disarm`; `cl_battlecam.lua` can be reloaded mid-show. | Clean-tree full suite: 17 more checks pass than on 1c154d4, same failures (all there before: ACF-3 values that moved, models not in the copy); net smoke 88/0, chaos and bench pass. Live: five files reloaded in the running game without errors, before and after frames compared. | Open: check.py is not green (18 ACF-3 drift checks, naming scheme, static scan; all older); vehicles still stick in the marsh's ponds; flag colour and disarmed prisoners not seen in game yet. |
| 873 | A long war keeps moving (0.7.2) (`sv_infantry` Inf.Room, `sv_resupply` R.Service, `sh_task`) | **Measured** (owner's client, gm_marsh, five sides, cap 48, 5 h in, live report every 10 s): two hordes at 500 supply with one squad each, one of them wiped out and not replaced; the Rebels at 3.96 supply for about 5700 s, rising about 0.5 a second from the moment their one vehicle died. **Root:** both rules served whoever was already there. Room was kept at the asker's squad size for every side below that size; the depot service was the one AI spender that skipped Quota.Free. **Done:** fewest men first, a squad of the waiting side's own size kept, up to cap / sides while it can pay; service charges at most Quota.Free; no pop-up for the endless route planners. **Evidence:** cap_share_test, service_test, task_test; an hour simulated with the live numbers: hordes 3 to 10 men, field 39 to 42 of 48; live after the reload: the dead horde back, field 48 of 48, no new errors. **Open:** why that vehicle needed service without end (firing from the depot, or a part that never counts as whole) is not known; the vehicle charge itself has only been tested offline. |
| 874 | Hordes roam (0.7.3) (`sv_sectors` S.Look, S.PickQuiet; `sv_infantry` Inf.Round, Inf.QuietWay, Inf.Roams; `sv_infantry_horde` H.Prowl, H.Ground; `sv_infantry_targets` Inf.HUNTERS) | **Measured** (owner's client, gm_marsh, five sides, share of the ground with a soldier within 3000 u in a minute): 0.7.2 65% (one minute only); an early build of this version 68% and 67% (five minutes each), with nobody near the owner's spot. **Not measured in game:** Inf.Roams (every second creature squad stays out of an attack) and Inf.QuietWay (ground a walker cannot reach is shut to it alone, not marked seen for its side). Offline rehearsal without fights (`S.PickQuiet` on the real path map, six seeds): 7 roaming creatures 84%, 21 95%. **Trap:** `NearHuman` in world.json is written only for soldiers that are not animated, so it never shows the men near a player. A headless clone can hold another job's script in lua/autorun/server (i12: tw_judge.lua), which removes the bases of the war under test. |
| 875 | Orders are worth walking for (0.7.4) (`sv_mind` March, Ahead, Acts; `sv_choose` act.Gain; `sv_events` Ev.QuietHome; `sv_infantry` Inf.Roams; `dev/tools/bench/war*`, `spread*`) | **Measured** offline (real files on a stand-in engine, gm_marsh, five sides, 7 seeds of 40 min each, seeds not used for tuning): near 56.7% on 0.7.2, 71.4% on 0.7.3, 78.1% now; now against 0.7.3 +6.7 (95% +4.0..+9.2). **Root:** the mind moves a squad from its first known enemy at any range on, and its value sum had no term for the squad's order. **Done:** ground gained toward the order is worth WORTH per MARCH = 4000 u, and marching on is one of the acts. 4000 is chosen, not sourced: at 2000 men left good cover for it (mind_test 2), 8000 gained less. Last stands need enemies at the headquarters. All creature squads roam outside an offensive. **Trade:** in the open men now march past a gun ahead of them; they do not leave cover for it. **Not verified in game.** **Open:** human soldiers still average only about 2250 u from home. |
| 876 | Questions are kept and wishes are addressed (0.7.5) (`sv_mind` Start, Look, World) | **Measured** offline (gm_marsh, five sides, 7 seeds of 40 min each, seeds not used before), 0.7.4 against this: men moving 29% to 44%; close 39.2% to 43.5% (95% +2.6..+6.0); near 78.2% to 80.0% (-0.3..+3.7, not proven); deaths 426 to 458; mean distance from home 2169 to 2280 u (no real change). Planning 13.5 to 15.7 ms a game second (3 seeds of 16 min), worst slice 1.0 ms. **Root 1:** Look cleared state.Changed and TW_MindAsk even while another squad's decision ran, so 64-70% of questions were lost and 72-80% of standing followed a lost one. **Root 2:** Gen.Wish rows are filed per side, so a squad ordered elsewhere was paid 25-125 points for standing on another group's waiting cell, against about 9 for a stride toward its order. **Done:** AskAt keeps the question, oldest first; a squad with an order reads place value only on its order's cell. A squad escorting a vehicle or a player still reads every row. **Evidence:** mind_test (six squads ask at once: 6 planned, 1 before), place_reader_test; both new checks fail on 0.7.4. **Not verified in game.** **Open:** why soldiers stay near home: a capture order begins 8184 u away, lasts 50 s, brings the squad 1027 u nearer and 5% arrive; retreat orders are as many as capture orders (174 and 180 in 4 wars of 30 min). |
| 877 | Squads get where they are sent (0.7.6) (`sv_ways_follow` W.Follow, `sv_graph` G.Bridges, `sv_ways_path` W.Bridge, `sv_infantry_pieces` Inf.Bridged, `sv_mind` Ahead) | **Measured** offline (gm_marsh, five sides), 0.7.5 against this. Six paired wars of 14 min: far marches that arrive 2.0% to 6.1% (95% +2.0..+6.2), mean distance from home 2273 to 2913 u (+303..+905), beyond 2800 u 26.8% to 40.3%; with the follower fix alone 4.3%, 2633 u, 31.4%. Seven of 40 min, new seeds: near 80.2% to 84.1% (+1.5..+6.5), close 43.4% to 50.6% (+5.2..+9.2), lonely 5.1% to 1.6%; human sides move 42% to 69% of the time; deaths 490 to 705. Zero Lua errors. Path searches 38 to 66 a second, 20 to 52 ms a game second, in slices (3 seeds of 6 min); joining the marsh's pieces took 28 ms. **Root 1:** W.Follow steers up to LOOK_AHEAD steps past the next one but only the next one counted as reached; a man who cut a bend stood on the later step: 27% of the time men with a far order had a goal, under 4% now. **Root 2:** planners bridged short gaps between graph pieces and Ways did not: 88 of 249 far orders went to ground on another piece of Ways, 0 of 190 on the new build (6 wars of 8 min; two more had no floor near). The bridge alone, before the follower fix, helped nothing measurable (arrivals 2.7% to 1.4%). **Evidence:** ways_test (bend, gap, climb, wall, too wide, too high), mind_test (route that starts with a climb): the new checks fail on 0.7.5. All 46 marsh crossings have navmesh near every step; checked strictly under the line, 14 of 49 have it under every step. **Not verified in game**, the crossings above all. **Open:** 9 of the 12 current saved maps reach W.NODES_MAX and most of those are cut into islands no bridge joins (done in 878); garrisons are told to dig while still marching (Inf.Dig); most path searches are the mind looking for ways to cover. |
| 878 | Big maps are one battlefield (0.7.7) (`sv_ways` NODES_MAX, STAND_MAXS, `sv_ways_far` W.Regions, W.Corridor, `sv_ways_path` Search, W.Find, W.Old) | **Measured** offline (no vehicles, no static props; bodies walk on the full map in both versions), 0.7.6 against this, wars of 10 min. Far requests (over 4000 u) routed to within 600 u of the goal: gm_grandurbanjungle 2% to 99% (8 seeds each), gm_genesis 2% to 98%, gm_shorespace 5% to 99% (4 each), gm_marsh 95% to 99% (6 each). Ground covered: jungle 158 to 234 squares, genesis 99 to 138, shorespace 159 to 142 and marsh 166 to 164 (no real change). Deaths a war: jungle 26 to 33 (noise), genesis 35 to 60, shorespace 28 to 42, marsh 144 to 139. Path search, ms a game second: jungle 0.5 to 18, genesis 4 to 26, shorespace 3 to 13, marsh 92 to 17. Zero Lua errors. **Root 1:** the flood stops at NODES_MAX (30000) from about 100 seeds, leaving islands. **Root 2:** the weighted A* reopened finished floors and spent EXPAND_MAX, so a bigger graph alone made long searches fail; jungle found 56% of its long pairs, 99.8% now. **Root 3:** the standing hull was tested 2 u over the ground, so its uphill edge was in the ground on any slope over about 9 degrees: hillsides were missing on every map. With hillsides on it all four of jungle's bases can walk to each other; on the flat-only map only two could. **Done:** cap 200000 (largest measured 136761 floors, about 70 MB), hull tested from a step up, each floor searched once, routes planned over regions of 8x8 columns, cache version 3 (a version 2 copy serves while the map is flooded again). **Evidence:** ways_test (long routes against a plain walk, no floor searched twice, a built-over plan, old copy, 35 degree slope): each check fails on a copy with its fix taken out. Offline floods give back 98.7 to 100% of the floors the game saved on 8 maps. Full suite 25524 passed, the 144 known failures. **Not verified in game**, build time above all: 30000 floors took 13 to 60 s in game logs, so expect several times that once for each big map. **Open:** nothing new (garrisons that dig while marching: done in 879). |
| 879 | A garrison walks to its post before it digs (0.7.8) (`sv_infantry` Inf.DigReach) | **Measured** offline (gm_marsh, five sides, no vehicles), 0.7.7 against this, 6 seeds of 10 min each: garrison dig orders taken over 1200 u from the post 45 of 138 to 0 of 85; pieces standing at the end 41.5 to 46.0; deaths 138 to 123 a war (chance). No effect on the war is claimed. **Root:** DIG_NEAR was measured from where the squad stood, not from the place it holds, so a marching squad passing its own side's works took the dig job and lost its order. **Done:** a HOLD_DIG squad takes a job only within DIG_NEAR of its order's place. Patrols, raids and parked escorts dig as before. **Evidence:** escort_leash_test (on the way, and there); the first fails on 0.7.7. That test skipped its dig half when run alone; it loads sv_fort_why itself now. **Not verified in game.** |
| 880 | Ordinary GMod look (0.7.9): nothing in the context menu, the tool-panel menu in stock Derma controls, no screen HUD, world text in smaller Tahoma (`cl_menu`, `cl_hud`, `cl_holo`, `cl_battlecam_screen`, `cl_memory`, `sv_net`, `sh_config`, `cl_holo_notice` removed) | **Owner asked** 2026-12-23. **Judgement call**: world font sizes (36/22/18) have no source. **Tested** offline; not yet seen in game. Left: `cl_menu_kit/war/settings/systems.lua` (the old window, unreachable since the tool-panel menu) are still loaded. |

- 851 (vehicles, 2026-12-08): the ACF baseplate is no longer drawn (sv_chassis Baseplate: colour Invisible, like the wheels); it showed
  as a grey grid slab under sloped lower hulls. Test first: foundry_v2_test "the baseplate is not drawn" (seen failing, then green).
  DupeV2 adds design.bayArmour to the armour (realism's request); foundry_v2_test SlabsOf now counts trackArmour and bayArmour in
  Slabs.Pack's order. Chassis pin re-pinned (48 dupes, 0 refused). Scratch suite (soldier_vis and world_test skipped: world_test
  crashes on GetVelocity, another thread's work): 23610 passed, 4 failed (3 palette, HeavyERA). HeavyERA: ACF-3 commit 1e8006c03
  (2026-12-07) changed Density 10 -> 7.056; toolkit.json still has 10; needs a toolkit regeneration (not done).
  Open: the track (sent_tanktracks_auto) does not draw on the client (realism thread found it); probe_chassis_show now logs where it
  pastes, for glance cameras. Not yet verified by eye after the baseplate change.
- 852 (vehicles and navigation, 2026-12-08, live on rp_salla):
  - RAC (aa) ammunition box placed inside the turret: over the gun when a row fits under the roof, else beside it on a
    side no turret crewman takes, else under it through the ring. Test first: foundry_test "an AA turret's ammunition box is
    inside the turret" (120/120 outside before, 0 after); the run_tests belt-fed check now asks "clear of the gun's body
    (over, beside or under)", the invariant ACF needs.
  - Lanes: carriers, IFVs and flak tanks have halfW 75-79 and needed class 2 (120 u, a 240 u gap); rp_salla's forest split
    that class into 594 islands and 99 of 119 lane searches fell back to the people graph (Source "grid": Nav.Wid is empty,
    so graph routes carry no width check) and wedged in the trees. VN.RADII is now { 72, 90, 120, 168, 216 } (VERSION 8);
    tank-sized (RoomyFrac) is class 4+. Live after the rebuild: the 90 u class's largest region is 16551 nodes (was 7483 for
    their class), lane search failures fell from 83 % to 32 % of searches.
  - rp_salla's river (probe_ford: 1000-1800 u wide, 200-570 u deep, no bridge or ford) splits the lattice in two; the
    Rebels are south, the Combine north. VN.Regions (a job per class) and VN.NearestReachable: a non-amphibious vehicle's
    order across water it cannot cross becomes the node of its own region nearest the goal (Unit:SetOrder, after ShoreSafe).
    Test: vnav_test "vnav regions" (3 checks). Follow-up: fording depth. Lanes refuse water over 24 u at the ground and the
    drowning check uses the baseplate's WaterLevel; real AFVs ford about 1 m; raising it needs the lanes, Units.Wet and
    the drowning check moved together (gm_marsh next).
  - Freezes: v1 generated builds (50-270 ms on the main thread) yield between their steps; the paste queue builds a
    generated entry that is not cached in a "veh_prep" job and waits (PrepFailed lets a failed build through to report).
    DupeV2 yields between shells, slabs, props, panels, camouflage and the dupe. kit Fit and look Parts yield per fitting/body.
  - Gun: the drawn barrel ignored the calibre (a 7.62 MG drawn 43 in long and 3.4 in thick; a 20 mm IFV gun 94 in against
    ACF's 41). Style.Shape's barrel is now the ACF gun's reach at the tier's calibre less 11 in (origin 4 in behind the turret
    front, drawn barrel from 7 in ahead), so the drawn muzzle is ACF's; the kit's barrel is 1.7 bores plus 0.5 in across.
  - Dev probes: ford (river depth by x), engines (engine positions server/client), cltracks. Engine sound: server-side the
    engines sit inside the hull; not yet explained (asked the owner where it sounds from).
- 853 (vehicles, gm_marsh, 2026-12-08): tanks "drove well in the water till they hit a bridge" and stuck. probe_vstuck
  (`tw_live_report vstuck`, read only) found 4 of 5 rebel vehicles off the lattice in channels beside the wooden
  boardwalks, one fully under (WaterLevel 3, stuck 13x), all on lane routes. Cause: a lattice node needs dry ground round
  it (RingDry) but an edge between two dry nodes only checked its midpoint ground height (within 48 u of the floors), never
  water, so a channel narrower than a column just under its banks was linked; RingDry also missed a surface 24 u under the
  bank. Fix (VERSION 9): DryAt probes 24 and 72 u down, VN.EdgeDry checks each edge at 1/4, 1/2, 3/4. Test: vnav_test
  "vnav water" (3 checks). Live: rebuilt (same 12158 floors), class 2+ splits into two halves joined only by dry crossings;
  6 vehicles with orders, none in water. Open: the navmesh soft pass (sv_nav AStar strict miss) still lets vehicles into
  water at x8 cost; the vnav build's compress step is one 306 ms slice. Collision and fleet variety moved to their own threads.
- 854 (vehicles, looks and fording, 2026-12-08, live on gm_marsh):
  - Fording (follow-up to 852/853): TW.FORD_DEPTH = 40 u (about 1 m, an AFV unprepared), set in sv_nav (Nav.FORD too) and
    read at call time by the lanes (DryAt, node floors; VERSION 10), Units.Wet and the drowning check (Unit: WaterLevel
    counts only where Units.Wet says deeper than a ford). Navmesh node water flags take it at the next map load. Tests:
    vnav_test "vnav water" (4: deep channel refused, bank dry, ring, a ford shallower than FORD is a lane), water_test.
  - Tank looks: lua/tw/sv_dress_form.lua (Dress.Form, Dress.SupportBody, Dress.FormStyle). Each drawn body is a set of
    plane normals at the support of the armour corners (+STANDOFF) and seeded guide points, so the armour is always inside:
    lower hull with lower glacis, upper hull/sponsons out to the track edge with upper glacis to a nose 4-14 in ahead,
    bevels, rear plates; turret wedge/box/cast, sides leaning 12-26 deg, width capped by 1.1-1.5 x its height over the deck,
    bustle 0.1-0.35 ring diameters behind the ring, flat roof with a sloped front edge. DupeV2 uses it (plain Shell when it
    does not form, printed). Offline: `luajit dev/tools/render_v2.lua <out.json> [tier] [seeds] [school] [parts|plain|bounds]`
    then `python dev/tools/render_tanks.py <out.json> <out.png>`. Live: `tw_live_report restyle` rebuilds the v2 tanks in
    the foundry_v2 job and drops their cached builds; Foundry.V2Built keeps the prebuilt tanks across a refresh of
    sv_foundry (a save used to empty them). Limit: the form only grows outward, so the turret's height and placement are
    the armour's (sv_pack); asked realism for lower, wider, sloped turrets placed further forward.
  - dress_test kit check fixed (was 2 of 3 since the frontal-arc pack shells): the blow-off panels dropped as "not fully
    supported" at x = 0.42 rw over the roof's side bevel; Kit BLOWOFF_ACROSS now tries 0.42, 0.32, 0.24 and backs to 38 in
    (17 of 17 in the focused run of foundry_v2_test + dress_test).
  - Open: light/recon class (Foundry.TYPES "LT") needs a v2 brief and acf_waterjet; engine sound placement.

- 855 (vehicles, 2026-12-08): every class wears the new dress (sv_dress_wear.lua, Foundry.DressV1); IFV turrets 0.6-0.71 of hull. Suite (outside-broken tests skipped, 383 s): only chassis pin fails (48, deliberate look change): re-pin by deleting dev/tests/chassis_pin_fixture.lua and running once. Open: dressed v1 vehicles carry no faction markings; v2 tank not yet built still falls back to v1 (owner wants it to wait); sloped-deck grilles; turret bustle; warmup blocking spawns; marsh stuck recycles; LT class; engine sound. TW.Seats.AddTroops edit NOT made (needs owner yes).
- 2026-12-08 infantry: no seen SetPos (snap_test, world_test, know_test, probe_contact_test pass); contact push +
  Inf.Walkable; Know traces sight when the navmesh has none (gm_genesis: 10440 cells, 8.6 s CPU over 43 s; gm_marsh unchecked).
  H.Calm now also stops sideways flings over 900 u/s (horde_test); that it ends the SetLocalVelocity clamps is unverified. Unverified:
  teleports after the fix, water treadmill on gm_marsh, push over a long run.

- 856 (vehicles, 2026-12-08): hull markings no longer pop in at 3000 u (cl_marks MAX_DIST removed); each fades by its on-screen height (Marks.Fade, gone under 1 px). Test in run_tests (seen failing, then ok, run as an extracted block); reloaded live. Unverified in game by eye. Markings in fog: not handled (as before).

- 857 (vehicles, 2026-12-08, gm_genesis): OPFOR fielded the bundled Norinco dupes, not our designs. OPFOR/BLUFOR now have Works styles (sv_acf_clans), saved bases still listing the old pack are re-pointed (TW.ACFClans.Stale in sv_commander Roster); applied to the live war (3 dupes recycled). Dressed guns are never stubs (Dress.KitShape barrel floor). Focused checks seen failing then ok; 30 clan designs build and dress offline. Full suite NOT run since (owner playing); chassis pin still needs re-pin. Live shots: data/tw_evidence/out/vtank_1.jpg, vifv_1.jpg (before the gun fix). dev/tools/docs_ref.py not rerun (new probes vguns, vdress).
- 858 (vehicles, 2026-12-08): a dead vehicle is its own wreck (new sv_acf_wreck.lua), never a stock APC or car: meshes and tracks stay, charred, turret thrown, markings gone, over an unseen box that is the hulk (max 8, nothing per tick, not saved across map loads). The stock stand-in path is removed. Verified: wreck, hulk_break, memory, memory_marks tests; guard; gm_genesis screenshots of two solid burnt wrecks. Unverified on screen: the lighter char and marking removal (loaded last); one first test wreck rendered see-through and was not reproduced. Full suite and check.py not run (owner playing). layers.py fails on sv_concept_vehicle.lua (no layer; not this change). Owner, 2026-12-08: the see-through was their own doing, not a bug; do not chase it.
- 859 (vehicles, 2026-12-08, owner screenshots): the white 'p2m boxes' were cl_memory's aim brackets around the wreck's unseen box (removed; the story plate stays). The box now keeps the vehicle's tilt; freed tracks move to the hull's position first (they draw from it); burnt paint raised so dark side paint does not go black. Tests seen failing then ok (wreck, hulk_break, memory, memory_marks, holo, memory_scars); reloaded live. Unverified on screen (owner playing).
- 860 (vehicles, 2026-12-08, owner: "i dont like the cam schemes lets keep it flat"): Look.Paints gives every plate group the one base colour (lower hull 0.88 of it, running gear dark), the camo banding step (Dress.Camouflage) and the livery camo colours are removed, and mesh wear is picked by paint colour so equal plates stay equal. Checks: livery block 5/5, dress, render (60/0), foundry + foundry_v2 (106/0), loaded live (5/5 files ok, 8 camo groups repainted, 69 cached builds dropped); full suite and screenshots not run (owner playing). layers.py fails on other files in no layer (sv_emplace_parts, sv_infantry_armor). camo2/camo3 remain as face group names (sv_dress, sv_look PaintPlates, sv_concept_vehicle), and a few comments in sv_dress/sv_foundry still say camouflage.
- 861 (vehicles, 2026-12-08, perf): the plate groups that share the hull paint (camo2, camo3, roof, era) are drawn in one prop2mesh mesh (Look.Parts), up to 4 fewer controllers on each hull, turret and gun, same look. Livery block 6/6 headless; sv_look reloaded live, no console errors. Applies to dupes built from now (cached builds keep the old layout until rebuilt); frame-time gain not measured.
- 862 (vehicles, 2026-12-08, owner: "also wrecks look totally bogus"): a wreck is now the vehicle broken: burnt metal
  tints, hull settled on the ground, gun sagging, turret skewed or (ammo fire) thrown, belts off their wheels, hatches
  open, scorch patches, fire carried on; never removed in view (sv_wreck_shape.lua, sv_acf_wreck_burn.lua,
  sv_acf_wreck.lua; `Memory.TrimHulks` skips vehicle wrecks). Headless: wreck tests 77/0, memory set 327/0,
  regression guard PASS. Loaded live 18:57 (reload ok x4, no errors in 35 s). Unverified: a vehicle dying with it
  (look, prop2mesh debris entity, track netvars).
  PAUSED 2026-12-08 20:55 (owner: "wait stop thats too much"). Engine test written, `lua/tests/tw/wreck.lua`: on a test
  server the ammunition kill passed its numbers (hull 10 u over ground, turret -3, torn metal 0, belts off). The
  knocked-out case read -502: its spawn spot is likely over a drop (unverified), so move the spot before trusting it.
  Open risk from that: Lay() finds ground with MASK_SOLID_BRUSHONLY, so a tank dying on a static-prop bridge or floor
  may drop through it. Fix: trace solids (filtering the vehicle) or cap the drop. The suite run hit its 400 s limit.
- HUD, paused by the owner. Done and live: no flat screen text unless `tw_hud_screen_text 1` (scoreboard only while
  Tab is held; base plates carry alarm, notice and clock; fort tags, wreck cards and place names are in the world);
  distance fades; background-work pop-ups (`sh_task.lua`, `tw_task_popups`, `dev/tools/task_note.py`; reloads now
  wait 3 s). Headless: holo and task tests 154/0, net smoke 94/0. Unverified: how any of it looks in game.
  Left: film the base plates and a pop-up; restyle the opt-in unit markers (`cl_hud.lua` DrawUnits) and the war
  map's weave and orange; the guard and naming gates fail in other areas' files, none of the HUD's as of this note.

### ST2 Stories slice 1: names, buddies, tales for the camera (design: dev/docs/STORIES.md)
- Files written: lua/tw/sv_folk.lua, lua/tw/sv_tales.lua, dev/tests/tales_test.lua (19 checks, 4 rules broken on purpose, each caught); one line in sv_wounded.lua (hook TW_Rescued after a revive); loader, layers.py and run_tests.lua lines.
- Full suite: 24623 passed, 5 failed at first, 4 now (general lone vehicle, foundry outline, chassis pin, pack turret: vehicle code, not mine). The 5th (voice: every Tell has a line) was fixed by naming my method File.
- Unverified: not loaded in the game (the game was closed at 22:39); whether the camera goes to a tale and the names read well. Next: load via cmd.txt `tw_live_reload tw/sv_folk.lua tw/sv_tales.lua tw/sv_wounded.lua` after touching the autorun, when the game is up.

- Game closing (2026-12-10, HUD thread): not a kill. GarrysMod/crashes/gmod_win64_*_accessviolation.mdmp at 17:58 and 22:30 both fault in
  vphysics.dll +aaff0 (the physics solver step, a write to a bad address); 03:09 on 12-08 at +9ab47. The log's last line before the 22:30 one was
  `Clamping SetLocalVelocity(-21443,-114352,-2116) on tw_soldier`: something shoved a soldier at 114 000 u/s. Unverified that it is the cause.
  lua/tw/dev/sv_flight.lua (tw_dev only) now writes any body over 3000 u/s to data/tw_live/runaway.json: read it after the next close.
  Guards added against bad input reaching the solver (verified: contact_test 151/0, paste_test 173/0, loaded live, 0 errors; that they stop the crash is unverified): C.Bounded in
  sv_contact.lua (a NaN or >1500 u/s hull-contact push is dropped or bounded) and a finite, within-32768 check in sv_paste.lua DoGenericPhysics (dupe poses).

### ST3 Stories slice 2a: grief and rarer last-man tales (design: dev/docs/STORIES.md, rewritten for the arc model)
- Changed: sv_folk.lua (F.Grieve: a squad's bonds are made at its first death, a man whose buddy falls keeps Lost/GriefAt; Of() clears a dead buddy only on existing records), sv_tales.lua (a last man needs Lost >= 1; last-man tales 90 s apart, T.GAP_KIND), dev/tests/tales_test.lua (26 checks; grief, no-loss, 90 s gap; three rules broken on purpose, each caught).
- Loaded live 12:42 via cmd.txt (`reload tw/sv_folk.lua: ok`, `reload tw/sv_tales.lua: ok`); no error from these files in 3 minutes. Tales so far this war: last 7, tank 2 (rescue 0, unverified live).
- Not run: the full suite (the live game is up; standing rule). Unverified on screen: that the camera goes to a tale.
- Next: slice 2b stage (fresh/blooded/hardened/haunted/broken) feeding sv_morale per man; rescue tale never seen live (check TW_Rescued fires).

### FL1 Flow F1: the war's tempo, read-only phase plus a bounded nudge hook (design: dev/docs/FLOW.md)
- Written: lua/tw/sv_flow.lua (TW.Flow.Read/Pull/Bias; phase skirmish/buildup/strike/lull from Warplan.Plans/Memo and Assault.Active; published every 2 s as Phase/At/Since/Strength; Bias(pos, who) is the weight the commanders may read: 1..1.25, same for both sides, falls with distance, fades over 180 s, rests 120 s after a strike, half when nobody watches; every use logged in F.Nudges for dev), dev/tests/flow_test.lua (37 checks, 9 rules broken on purpose, each caught), loader line, layers.py, run_tests.lua, `Flow` field in the live report.
- Not loaded live: the game was closed when this was finished. Unverified: that the phases read right in a real war.
- Commanders thread: read TW.Flow.Bias(pos, "<who>") at zone Value, hunt KillWorth/HuntMin and the assault threshold. I do not edit sv_general_think.lua.
- Next: F3 remove the deck's invented signs (weather first; crows, scavengers, wreck signs wait for Ally), F4 remove the scripted scenes in sv_stage.lua / sv_stage_script.lua keeping S.Free/Order/Level/Node/Ground and the stream count.

### FL2 Flow F3: the director's invented signs are gone (owner: "remove all of it", 2026-12-11)
- Out: crows, wreck smoulder, scavenger civilians, weather (server + cl_weather.lua + tw_weather convar + menu rows), D.Pick, the fog-weather sight clamp in sv_truth. lua/tw/sv_director.lua 581 -> 218 lines (temper, radio talk, Think/Force stay). Tests: director_incidents_test and director_weather_test removed with the features; director_test/director_myth_test cut to what remains; cv_registry/menu_spec/holo tests lost their weather lines; scavenger probe in sv_live.lua gone; REFERENCE.md regenerated; CHANGELOG line.
- Ran (scratch copy of the repo, game not touched): suite through the holo test 2010 passed, 1 failed (general lone vehicle: another thread's, present before); director tests 3605 passed same 1 failed. regression guard 0 errors. The full suite now takes over 4 minutes (a slow test from another thread) and requisition_test crashes on sv_vehicles file.Read (another thread's edit): both NOT mine, not run in full.
- Saved live 16:51: sv_director.lua, no errors in 40 s; unverified that it reloaded (old hooks TW_CrowShield/TW_QuietCrow/TW_DirectorWeather stay registered until restart; the last one errors once per player join until then).

### FL3 Flow F4: the scripted scenes are gone (owner: "remove all of it", 2026-12-11)
- Out: sv_stage_script.lua (the three hand-written pieces), the whole scene machine in sv_stage.lua (Begin/Prepare/Cue/Play/Omen/Streams, tw_drama_scene command and its menu card), Scenes field in the spike recorder. sv_stage.lua is now 47 lines: S.Node, S.Free, S.Order (what sv_stage_watch uses); S.Level/S.Ground stay in sv_stage_pieces.lua (the burning wreck there is the engine's own fire and stays). B.STREAMS stays in sh_broad.lua as the sizing unit for tw_performance (soldier cap, squads, max_units): only its wording changed.
- stage_level_test.lua rewritten for what remains (Free, Order, no scene members): scratch-copy suite through stage_body 4699 passed, 1 failed (another thread's general lone-vehicle test, present before).
- Saved live ~17:10 (sv_stage.lua alone first, no errors in 30 s; the rest of F4 right after). On the running game an old TW_Stage timer would call S.Think each second: the new sv_stage.lua removes that timer when it loads. Unverified: reload really took effect (no log line either way); watch the next restart's log.

### FL4 Flow bug: "nothing going on" on High (2026-12-11 ~17:45): MY sv_flow error killed the commander timer
- Cause (verified, console.log): TW.Flow.Bias called `at:DistToSqr(pos)` with a plain-table pos (hunt contacts, sv_general_think.lua:62) -> error in Strategize -> GMod printed "Timer Failed! [TW_Commander]" and removed the timer. No plans, production, orders or income for ~50 min: soldiers stuck at 19, Combine banked 2187 points. Caps were fine (Rules cap 96, squads 8, no warmup).
- Fix: Bias reads x/y numbers (any table); flow_test positions are plain tables now (37 checks pass). Reloaded tw/sv_commander.lua through cmd.txt to recreate the timer: ~2 min later soldiers 19 -> 44, Combine 8 squads and 3 vehicles.
- Lesson: any error inside a TW timer function kills that timer for good in GMod; a new call into the commander's plan must never be able to throw. Dev report now has Counters.Caps (Gov/Rules caps, per-base points, NextSquad).
- Still true on gm_genesis: OPFOR is broke (37 points, 0 zones, 9 soldiers) against Combine: the economy thread's matter (no comeback by owner's rule).

### P0b Cascade dispatcher and the "fire" signal (2026-12-12; design: execution plan, "cause and effect" and "Six multipliers")
- New: lua/tw/sv_cascade.lua (queue, time budget, cooldown, depth 6, chain log, no hook while idle), lua/tw/sv_signal.lua
  ({kind, place, strength} on TW.Field cells; kinds are rows), dev/tests/cascade_test.lua.
- Changed: sv_infantry_heat.lua (runs as signal -> heat -> heat.state / heat.under; no per-squad heat number, no 4 Hz
  TW_Heat timer), heat_test.lua, loader, layers.py, run_tests.lua, ARCHITECTURE.md, REFERENCE.md (regenerated).
- Ran: heat_test 26/0, cascade_test 20/0, check.py quick gates ALL PASS, static scan ok, naming ok.
- Unverified: not loaded in a game (client closed). To load: touch the autorun (it includes the new files), no map change needed.

## Slice 0: heaven and earth contract (BUILD_PLAN section 4), 2026-12-15; coordinator thread

- Contract fixed by the coordinator: `lua/tw/sv_place.lua` (Place.Write/Value/Clear/Prune/Sum; heaven's only output,
  place value by time on TW.Know.CellAt cells) and `lua/tw/sv_abstract.lua` (Abstract.Resolve(rows, ctx), pure Lua,
  from hurt/harm/w/self_regard). Ids HE-PLACE, HE-SCALE, HE-ABSTRACT. sv_farfight.lua not yet rewired (later slice).
- Judge test installed (dev only): `luajit dev/judge/heaven_earth_test.lua "<root>/" [seed]`; README section "Heaven
  and earth, slice 0". Verified before the code exists: prints MISSING, exit 1. Judge's fakes: time-ignoring Place
  59/3 failed; never-moving healing Resolve 46/16 failed; a throwaway reference 62/0 on 9 seeds (deleted).
- Owner 2026-12-15: keep the judge's proposed numbers (rows per side cap 20000, floor 1000; strength decides 90%;
  situation 6 80%; 300 rows x 60 s under 3 s; hostile growth < 1 MB; ratio 1.4; symmetry band 30-70%).
- Baseline after the judge's install (live folder, `python dev/tools/check.py --internal`, exit 1): lua compile 755
  PASS; tests 25154 passed, 1 failed (chassis pin, 48 recipes, known); regression guard FAIL (older context comments
  in dev/tests escort_leash_test.lua:36, flow_test.lua:1, horde_test.lua:124/200, not this slice); naming FAIL 74
  (known); REFERENCE, localization, layers, static scan, addon.json, ship layout, net smoke, chaos, bench PASS.
  The builder's install must add no new red to this list.
- Installed 2026-12-15 (game client not running; loads at next map start; nothing calls it yet): lua/tw/sv_place.lua
  (MAX_ROWS 20000, MAX_VALUE 1000), lua/tw/sv_abstract.lua (death event Who = killer, Whom = victim, as
  TW.Contracts.Death), dev/tests/place_test.lua + abstract_test.lua (53 checks; the old Who/Whom order fails 2),
  loader lines after sv_rules.lua, layers.py CORE, run_tests.lua, ARCHITECTURE.md "Heaven and earth", REFERENCE.md.
  check.py --internal after install: tests 25207 passed, 1 failed (chassis pin); same three reds as the baseline, no
  new one; guard names none of the new files.
- **Judge verdict 2026-12-15: HE-PLACE passed, HE-SCALE passed, HE-ABSTRACT passed.** `heaven_earth_test.lua` 63
  passed, 0 failed on seeds clock, 11, 222, 3333, 44444, 5, 66, 777 (judge) and 909 (coordinator, live folder).
  Judge added a cost check on the real Place with a full cell: 300 rows x 60 s in 1.21 s (bound 3 s, proposed).
- Open from the judge's break attempt (not failures): (1) Place.Value scans a cell's rows (about 90 us at 20000 rows),
  and ended rows stay until Place.Prune(t): whoever writes rows must prune. (2) Abstract.Resolve cuts a run at
  MAX_STEPS 3600 with nothing in `out` saying so (Seconds 7200 at step 1, or 60 s at step 0.01): a silent shrink;
  give `out` a cut flag (follow-up 0b). (3) A row with Hp NaN/0 or a bad Cell returns Dead with no death event and
  is not in Lost (never alive; 0b should state the rule).
- 0b installed 2026-12-15: Abstract.Resolve's out has Steps and Cut (true when more than MAX_STEPS were asked, incl.
  Seconds = math.huge); a row with bad Hp or Cell stays in out.Rows as Dead, Refused, with no event and not in Lost.
  Judge's 0b checks failed first on the old code (73 passed, 7 failed). check.py --internal after install: tests 25220
  passed, 1 failed (chassis pin), same three reds. **Judge verdict: 0b passed**, heaven_earth_test 80 passed,
  0 failed on seeds clock, 7, 808, 90909. Open item (1) stays for the writers: whoever writes rows prunes them (War A).

## Minds slice 2 design pass (Opus, read only), 2026-12-15

- Root (verified by the coordinator in code): both drafts rate the enemy's hit with a fixed `item.Spread`
  (mind_draft/sv_choose.lua:17) though tw_soldier.lua:570 multiplies spread by `TW_ShakeMul`; and they count a man's
  own fire over `left` but harm over `left + horizon` (sv_choose.lua:48-49). So covering fire is worth nothing and far
  places are pure cost; ONHIM/PATIENCE, rescue Place=50, the Helper gate and Opus's `- lost` term papered over it.
- Plan: spoiled aim via H.Spread(level) in the harm term; symmetric window; four terms through TW.Place.Sum; belief
  as P(c) *= 1 - detect(range) with knowing = sum P*detect*stake (FORGET deleted); rescue as the downed mate's expected
  death in harmW. Builder slices, in order (2-4 share sv_mind.lua): 0 probe the 30-86 ms stretch; 1 value core
  (sv_choose.lua, choose_test.lua); 2 belief (sv_belief.lua, sv_mind.lua); 3 rescue (sv_mind.lua, sv_wounded.lua);
  4 candidates and cost (sv_mind_acts.lua, sv_mind.lua); 5 install off by default (loader, tw_soldier.lua,
  sv_infantry_heat.lua). Starts after slice 0 passes. Unverified: fire signal size and half-life, whether a one-man
  gunner squad reaches a heat state, Know.Sees conservative, cause of the slow ticks.
- Builder slice 1 round 1 (scratch, not installed): fire level verified 1:1 with the real signal (sv_infantry_hear.lua
  H.Shot, heat.lua H.Add/H.Level/Cover; TW_ShakeMul is the shooter's own squad's level). Headless 0.12 ms a decision.
  But share_test 6/5 (draft 11/0): one of seven never hides behind the wall (stay -107.3 vs hide -119.5), and the side
  shot pays against an idle gun (+11.3). Design follow-up (Opus, read only): root confirmed, man-by-man greedy never
  scores "whole squad out of sight"; missing facts: (1) the gun's retarget time (Late) is charged only to the mover, not
  to the share handed to mates; (2) mates must stand at their follow-up act, passes repeated until no act changes;
  (3) suppression is one-way in the model though tw_soldier.lua:570 shakes everyone. Place value = points per horizon
  seconds held (window scaling kept). Builder's fixture change street.Place 2.5 -> 1 to keep a check passing: reverted
  (rule 9). Sent back to the same builder 2026-12-15.
- Builder slice 1 round 2 (scratch tw-r2-mind-builder, ready, NOT installed: installs paused while another session
  writes the live folder): retarget time on every handover, two-way suppression (Shake via world.Felt), mates read at
  their follow-up (fixtures), place derived from the crossing's harm in choose_test. choose_test 12/0; run_tests 25037
  passed, 1 failed (chassis pin); rename --check 0; 0.18-0.22 ms a decision headless. share_test (draft, real heat
  modules) 8/11: idle-gun flank now -27.4 vs stay 0; 1500-landed hide -265.7 vs stay -274.1. Still failing, all from
  the draft file's fixtures: scene 1 x2 (lump place 25; must be derived from harm, as choose_test does) and scene 3
  (mates at current spots, stay -223.3 vs hide -226.2; must use follow-up spots). Next Minds slice fixes those two
  fixtures openly, with the derivation in a comment; S1 counts only from the judge's engine scenes.

## War A (heaven writes place), 2026-12-15; coordinator thread
- Installed in live: sv_general.lua (Gen.Stake, Gen.Wish), sv_general_think.lua (G:WishPlace), sv_warplan.lua
  (W.Arrival, plan rows, Unwish, Prune), dev/tests/heaven_write_test.lua (30 checks) + run_tests line. Coordinator ran
  rename_locals on the two War A files (55 uses). check.py --internal: tests 25250 passed, 1 failed (chassis pin);
  naming 74 (unchanged); same three reds. Docs: ARCHITECTURE "Heaven and earth", GENERAL "Wiring".
- Judge verdict (dev/judge/war_a*, runs w2_acf1, w2_bare1 at 3x, tw_speed off; scored dev/judge/runs/war_a_final.txt):
  WAR-PLACE REOPENED. Holds: rows exist, window opens at Start + Far/200 within 4 s, 0 orphan rows, writer gone 10 s
  after plan end, values vary. Fails: (1) 2 of 6 canyons plans wrote no rows: arrival (363 s, 492 s) after the plan's
  own Until (349 s, 481 s); a rush has Time 100 s but Far 22853 u needs 114 s, so heaven wants nothing where the plan
  still sends men. (2) value at the 1000 clamp in 16% of samples (ttt, ACF). PL8 (old orders unchanged) not run.
  WAR-PRUNE: no failure, weak evidence (most held 10 of 20000; 0 stale in 1672 and 622) - not passed; a 1200 s run.
  W2 REOPENED: starts small, saves by judgement, no AT team without armour, no fixed order (bare) all hold. Fails: on
  ttt_alstoybarn_night the Combine side lost its last squad at ~140 s, then held 180-500 points ~280 s and bought
  nothing, both seeds, ACF and bare. Bug in installed economy, cause unverified (judge guesses Inf.Produce/SpawnSquad
  with zero squads); needs a test first.
- Owner questions (judge, all numbers proposed): plan Time scaled by distance, or heaven writes a row anyway? Clamp
  1000 right (fail >10% at clamp)? Test numbers in dev/judge/war_a.md.
- Zero-squad stall: builder (scratch tw-r2-econ-builder, NOT installed). Root (inferred from the judge's tick log, not
  proven in engine): sv_infantry.lua:391 `if Inf.NPCCount() + size > Inf.NPCCap() then return end`; the soldier cap is
  one pool for all sides, first come, so the side with men takes every freed place; Inf.Produce buys but SpawnSquad
  returns nil (bank kept). Fix proposed: Inf.Room = even split of the cap among rifle bases, never under one squad.
  cap_share_test.lua: 5 failed before, 25077 passed / 1 failed (chassis pin) after. HELD: an even split is a balance
  rule (a winning side cannot field more; unused half idles); owner to choose even split or "one squad reserved per
  side, rest first come".

## Building A (F2, carry by hand), 2026-12-15; coordinator thread
- Builder (scratch tw-r2-build-builder, NOT installed): sv_haul.lua (new), sv_fort.lua, haul_test.lua; behind
  `tw_haul` (default 0 = old Rise path). run_tests 25081 passed, 1 failed (chassis pin); rename --check 0. Sent back:
  claim pieces (TW_Fort mark or a field beside it) from purchase, so the judge can see a piece in transit.
- Judge (dev/judge/build_a*, run f2a_today, slot 3, 1x): every F2 check fails today's code on gm_goldencity_v2_day and
  gm_pacific_island_a3 (pieces first seen 94-202 u under ground, frozen, climbing ~59 u with nobody near; never loose;
  first stood 509-1848 u from base). Scorer selftest 15 traces as wanted. The judge's scene must set tw_haul 1 after
  install. Proposed numbers in dev/judge/build_a.md, awaiting owner.
- Found by the judge's blind scan, outside Building A: lua/tw/sv_war_place.lua:147-150 names maps (gm_emp_arid,
  gm_emp_bush, gm_emp_manticore, gm_emp_midbridge, gm_emp_palmbay, gm_emp_commandergrad, gm_bigcity_improved) in
  shipped code (BUILD_PLAN: blind to the test). Open bug, unassigned.

## World A builder (TW.Matter), 2026-12-15; coordinator thread
- Scratch tw-r2-world-builder, NOT installed: sv_matter.lua (Stop(from,to,pen,opts) -> share, rhae, complete;
  Object(ent) -> Burns/Burning/Blast/Movable/Mass; Model, ParseModel, RHAPerUnit, Share), matter_test.lua (46),
  lua/tests/tw/matter.lua (GLuaTest 6/6 on gm_flatgrass with ACF-3, instance 97). run_tests 25071 passed, 1 failed
  (chassis pin). Engine facts learned: prop facts are in util.GetModelInfo(m).ModelKeyValues (KeyValues is physics);
  IsValid(game.GetWorld()) is false and filter functions never see the world (use ignoreworld); GLuaTest `when` must
  return boolean true; IsMoveable() false for frozen props.
- Sent back: three ACF reads were inside sv_matter.lua; moved into sv_acf_driver.lua (CLAUDE.md driver rule), so
  sv_matter.lua goes to the terrain layer. Left behind: swarm clone gmodds/swarm/i97 (junctions; owner to remove).
- Round 2: ACF reads now in sv_acf_driver.lua (Driver.WorldRHA, Armoured, LineArmour, StoredBlast; the driver sets
  TW.Matter.Source at load, sv_matter.lua calls M.Source only and names no ACF; layers.py sv_matter in TERRAIN, PASS,
  baseline 2). GLuaTest 6/6 (instance 97); run_tests 25071 passed, 1 failed (chassis pin); guard none in its files.
  Open: rename_locals --check flags 161 uses in dev/tests/matter_test.lua; the builder's write-mode run was denied by
  the permission system; held for the owner, not run by the coordinator.

## World A judge (WORLD-STOP, WORLD-OBJECT), 2026-12-15; coordinator thread
- Judge files (live, dev/judge/): world_a.md, world_a_run.py (slot 4, --acf both|on|off), world_a_probe.lua,
  world_a_truth.lua, world_a_adapter.lua (only caller of TW.Matter; NAMES table filled after the builder's install),
  world_a_score.py (+ --blind text scan), world_a_score_test.py. Engine truth runs dev/judge/runs/wa1a (gm_construct,
  ACF on) and wa1b (gm_bigcity_improved_rp, bare).
- Truth found: bare bullets stopped by every solid line (0 lines where "solid = stops" is wrong), so bullets-only
  STOP reads INSUFFICIENT by design; ACF AP rounds wrong for "solid = stops" on 12 of 40 line pairs; real exploders
  butane can (last hit/first clear miss 119/143 u), explosive oil drum (250/297), ww2bomb (172/207); 8-10 barrel/tank
  look-alikes per run did nothing. Scoring proof: 20/20 expectations, nine cheap modules each fail their check.
- Both runs: MISSING (TW.Matter not loaded). Proposed thresholds, awaiting owner: band 0.25 on 80% of lines, Brier
  skill 20%, 15 discriminating lines, shove 300 kg m/s -> 1 m/s movable, recall 90% / false 10% / look-alike 20%,
  radius window 0.75-1.25, mass within 25%, 9 of 10 runs; bullet truth = share of a 12-round burst through.
- Judge ran one read-only `git status` against the no-git rule (changed nothing); noted.

## Baseline consolidation, 2026-12-15; new coordinator (takeover)

- Owner 2026-12-15: "yes to everything ... i just want *a* finished product we can work from"; may push to git (private
  repo Ally-for-Hire/total-warfare). Goal: one working, committed baseline. The old coordinator thread stopped after
  writing dev/HANDOFF_COORDINATOR_2026-12-15.md. Owner decisions 1-6 listed there are final.
- World A "tests: no summary" was not a crash: each shard run alone prints a summary (keep pack 25146/1, keep concept
  25110/1, keep foundry_v2 25019/2; the extra fail is the timing check "general: one think < 5 ms" at 6.90 ms while
  ~14 other luajit processes ran). check.py starts 20 suite processes at once; contention, not code. World A kept.
- Installed from scratch (live files predated each builder's copy; diffs were only the intended change; pre-install
  copies kept outside the repo): War A fix (sv_general.lua: Stake is holding worth only, the kill term moved into
  G:Utility; sv_warplan.lua: W.Duration, plan Until = walk of the farthest squad + style time; heaven_write_test.lua),
  economy stall fix (sv_infantry.lua Inf.Room, cap_share_test.lua), Building A haul (sv_haul.lua, sv_fort.lua,
  haul_test.lua; loader before sv_fort; layers ENGINE; behind tw_haul, default 0). Docs: GENERAL.md, ARCHITECTURE.md
  (Stake wording).
- sv_war_place.lua: TW.MapPresets and PresetWants removed (shipped code named seven maps; BUILD_PLAN "blind to the
  test"). Those maps now take the same map-wide placement as every other map.
- Naming gate: 0 to rename (was 74). Regression guard: 71 GMOD_CONTEXT_COMMENT findings reworded in 46 files (dates
  and attributions out, facts kept; comments only); guard PASS (798 files).
- Chassis pin re-pinned (fixture moved aside, one suite run wrote it): the 48 hashes changed only through owner-ordered
  output changes (BARE: no looks on any vehicle, armour byte-identical with looks set aside; CONTAIN-2 breech inside
  the turret). From here a changed hash is a regression again. Old fixture kept outside the repo.
- Suite after all of the above: 25382 passed, 0 failed (single run, then x5 in check.py). check.py --internal: 12 of 14
  PASS; the two reds (REFERENCE out of date, one "ACF" word in a new sv_general.lua comment) fixed and each gate rerun
  alone: PASS. The whole check.py was not rerun after those two.
- Headless war gate: the two "boot hangs" were slow cold boots, not hangs (200 s limit too short; the freeze session's
  note: a cold clone can take ~7 min). With TW_BOOT_S=600 (run baseline1215c, gm_construct, 2 sides, 300 s, slot 6):
  booted, ran the full 300 s, restored; tw_errors none (one outside error, amh_courses "required addon missing").
  Infantry war alive: 69 / 64 soldiers lost, 4 captures, 19 squads at the end. NO VEHICLE in 300 s (units per base 0,
  ready 0, shots 0): verdict fails all_spawned, fired, hit, killed. Not from today's installs: every war run on record
  shows 0 vehicles, incl. hang-gm_construct (12:15, before them) and the freeze session's ten runs. Open: RQ5 (paid
  vehicles never appear), now the main gap in the product.

### Round 3 installs, 2026-12-15 (commits 28dd6f2, aef02a6)

- Ship A (S1 smoothness probe, sv_smooth.lua dev probe, selftest S1 gate): installed 28dd6f2. Judge verdict pending (engine S1 runs on slot 4).
- Building B (F3): pillbox module (28dd6f2); door leaves, built ladder as a Ways rail (W.SetBuilt), gun pit sized from measured gun bounds (aef02a6). Judge verdict pending. Known gap, not fixed: ENT:Block blocks the whole footprint, so Ways never routes into a pillbox interior; the lattice (48-112 u) is coarser than the 56 u door. Owner decision (coordinator, under "yes to everything"): rework routing with per-piece blocks and a finer local lattice as a next-round Ways/World slice. door01_left stays the door model.
- Minds 2: sv_choose joint squad plan, new sv_belief and sv_mind, behind tw_mind (default 0, a squad count; registry setting, Infantry page). tw_soldier SetSchedule yields when TW_Mind is set; sv_wounded.Aid skips mind men. Headless 64 checks pass. Cost not met: 3-5 ms per man per decision (target 1 ms), capped at 1 ms per tick. Engine verdict pending: judge baseline --mind 0 on slot 1 (gm_construct seeds 1-2: S1 FAIL, S1x PASS, S4 FAIL, S5 FAIL, S5x PASS, B1a FAIL); --mind 1 run follows. Decision: at self-regard 1.5 a squad hides from a lone gunner in the open unless the place is worth holding; the old "they shoot it out" fixture was replaced by the derived place-value case.
- Show A (X3 menu): PASSED by the judge, all four checks (COVER, a, b, c) on live, scan exit 0, selftest 7/7. The 10 settings that created their own convars now come from sh_config; dev-only console commands carry "Dev: " help. Decisions: server tw_atlas and tw_nemesis stay unregistered; tw_army stays a dev readout; tw_infantry_command and tw_preload are now saved settings; the 14 "Dev:" commands stay dev tools.
- Gates after aef02a6: full suite TW_TEST_ALL=1 25511 passed, 0 failed; regression guard PASS (804 files); naming 0; layers PASS (baseline 2); l10n current; REFERENCE regenerated.
- Preload test failures (specialist_warm_test) were the freeze session's test counting only WarmModels; fixed there.

### Round 6, 2026-12-16 (commit 4c61b2e)
- Defaults (owner: legacy behind dev switches, new logic default; mind on): tw_mind 64, tw_builder 1, tw_haul 1. The legacy
  switches (infantry_engine, vehicle_gen, ways, squad_mixed_at, builder, haul, mind) moved to the superadmin Debug page.
  Haul r5+r6 installed with it: a piece spawns only in the hands of a crewman at the depot (F.Depot, F.DepotHand, H.Summon).
  Gates: TW_TEST_ALL `25664 passed, 0 failed`; guard PASS (805 files); naming 0; layers PASS (2); l10n current; Show scan PASS.
- Owner report, live on their listen server (gm_flatgrass): "vehicles look like the old builder". Confirmed live, not a switch
  fault: `lua_run` on the server printed `TWCHK builder=1 loaded=true true 32 nil` (the builder designed a tier-3 IFV, 32 parts,
  no refusal). Correction (builder lane tw-r7-builder-dress, verified by reading): no generated vehicle has a dress step on any
  path since BARE (row BARE above: "No setting brings looks back"); Foundry.DupeV2's { dress = true } is a dead argument and
  Look.DupeEntity is used only by dev tools. The builder is as bare as every other generator by the owner's decision, so the
  report is a question for the owner (below), not a defect.
- Flaky: mind_test "a mate down in the sight of a gun that did that to a man: nobody steps into its sight" failed once on
  unchanged code (`25663 passed, 1 failed`) after passing (`25664 passed, 0 failed`). Open.
- F3 rerun (build_b, D1/D2): stopped twice by the owner's CPU needs; no verdict. Run f3_r1 hung on its first map after 605 s.
  The judge briefly ran two servers in parallel against the brief; one server at a time from now on.
- Owner's game crashed (no dump, no Lua error) right after linking their own dupe to an ACF baseplate; cause unknown. The
  client log also carries ~2.9k "Error Vertex File for props_junk\TrashDumpster01a.mdl" lines (a content checksum clash).

- F3 rerun on 4c61b2e (judge, slot 7): REOPENED. gm_construct11_evening (f3_r2a, clean, 1348 s; coordinator re-scored with
  `build_b_run.py --tag f3_r2a --score`): door PASS, slit PASS (1 of 1, blocked 0.58), ladder FAIL ("no ladder stood in a
  work"), pit FAIL (no gun stood), used FAIL ("0 of 1 sites used ... 0 shots fired from works", own man 4% of 57 s), get in
  FAIL (closest 62.5 u; baseline 52). Census: works registry {'structure': 4}, one piece per site, no ladder, no gun, so D1's
  ladder code and D2's nests were never exercised. gm_hhgregg (f3_r2b): "no heartbeat (hang) after 1378 s", unstaged; the
  runner's stand-in ttt_borders built only {'mine': 3}. Next: the probe records post.NestWhy / TWState.PostWhy (sv_emplace.lua,
  sv_expand.lua) so a run says why posts build nothing; get-in last hop still short. The hhgregg hang is the big-map hang again.
- Minds S4 root (coordinator, offline, verified): with mind_test's SysTime scaled x5/x20/x50 the heavy-round check fails every
  time; at x1 it passes by timing. Price prints (C.Value): t=683.6 man3 stay=-150.0 rescue=-103.7 -> rescue; earlier stay=-75.0.
  As the known gun's belief spreads (ENEMY_SPEED, B.Spread) its mass reaches cells that see the men's own spots, standing still
  doubles in cost and the rescue becomes the least bad act. ENEMY_SPEED=0 removes the rescue at x1 and x5; B.STAY=0.5 was tried
  and rejected (breaks belief_test reach checks and two mind checks). Builder lane tw-r7-minds-s4 started.

- Minds S4 fix installed (f157c93, builder tw-r7-minds-s4): root was C.Value/Joint giving the knowing term its full worth for
  an act the man does not live through, so a spread gun belief bought a fatal charge that drew fire off a rescuer. Knowing() is
  now weighed by exp(-harm). Heavy round sends 0, weak sends 1 at test clock x1/x5/x20 (verified on live); TW_TEST_ALL 25666/0.
  Unverified: the engine S4 scene (m4_chain) needs a judge rerun.
- Army first (407f5a5, builder tw-r7-army-first): Q.Free asks Inf.Owed: 0 only while the next squad can be fielded at once
  (price after Produce's hold, 8 s gap passed, no warm-up job, room under the soldier cap); otherwise purse - Held - that
  squad's price. TW_TEST_ALL 25674/0. Open: sv_colony.lua C.Earn still cuts the HQ works' fund on Inf.Short (could use Owed).
  Coordinator choice: with the cap full one squad's price stays held. Engine proof: f3_why2 run (see below when done).

- Engine proof of the economy chain (gm_construct11_evening, seed 1996845984, slot 7, 900 s):
  f3_why2 (after 407f5a5): Free no longer pinned at 0 but negative: purse 10-60 against Held 87-100 (first vehicle's
  reserve); posts [] all war. Posts by payback installed (0fd5431). f3_why3 (after 0fd5431): first post at ~t=300 (Rebels),
  census {'structure': 4, 'post': 1}; door PASS, slit PASS (2 sites), get in PASS (2 of 2, closest 38.2 / 28 u: D1's last hop
  works), ladder/pit/used FAIL. The post's NestWhy: "no work crew at the post" t=300-750, then "cover 0 of 6" t=840-930.
  Next block: a work crew reaching the post and laying cover (the haul path with tw_haul 1). Second post needs 170.

- Fort cover paid before the vehicle reserve (31d9fd3: Q.ForCover, F.Build). f3_why4 (same scene): post again at ~t=300,
  money now there (Rebels purse 57 / 87 / 81 at t=300 / 390 / 750, cover needs 42) but NestWhy "no work crew at the post" at
  most rows and "cover 0 of 6" only at t=480 and 840, when a squad had just spawned at the post and the purse was 15-21.
  door/slit/get in PASS, ladder/pit/used FAIL. Next block: who takes a dig job. Inf.Dig takes one only for a guerrilla
  squad via HoldFort (DIG_REACH 2000), a parked escort, or a squad holding a place within DIG_NEAR 1200; the post is
  2037 u from HQ. Unverified which fails: the probe records no squad roles or orders. Also: fort_test crashes run alone
  (TW_TEST_ONLY=fort_test: "fort_test.lua:209: attempt to index field 'Works'"), passes in the full suite.

- Depot at the nearest supply point (79d25f4). f3_dig2: first fort cover ever laid at a forward post: post A had 2 of 4 at
  t=870 (slots 1-2 occupied); two posts built (census post: 2). door/slit/get in PASS; ladder/pit/used FAIL. Next block: the
  nearest man stays 1500-1650 u from the slots most of the war and the dig job lapses (job left -25 / -35 / -60 s, DIG_LIFE
  20 s) before a crew arrives; money windows at t=450 (62), 690 (69), 810 (58); crew within 326 u only at t=810.

- Crew must be able to carry (this commit's parent: F.Crew Able). Root of the stall per f3_dig2 rows (unverified in engine
  after the fix): whenever the Rebels could pay for cover, their only squads were a colony work crew (Errand) and an AT team
  held by Combined.Cover / Events orders, so nobody could take the dig job. Owner question under "Questions for the owner"; coordinator default (c).

- Crew must carry (e34220c). f3_dig3: first complete fort cover at a forward post, had 2 of 2 at t=570-630 (a man 90 u from
  the slots), then worn to 1 at t=690 and 0 by t=810 (enemy fire assumed, unverified); a job reopened at t=810 (left 15).
  door/slit PASS; ladder/pit/used FAIL; get in FAIL this run (route True, closest 105.2). get in history on this seed:
  62.5 FAIL, 31.5, 25.5, 38.1 PASS, 105.2 FAIL: a flaky verdict on the HQ structure (site 3), which these fort changes do
  not touch; cause not traced (unverified). Open: ladder/pit/used (no gun pit or ladder built at any post yet).

- Ship A rerun sa_r7 (gm_construct, inject plan, slot 7, HEAD 02dd019): the probe measures exactly (AGG-sums 386 = over_total,
  worst 616 ms = judge's clock, 13 checks pass); TRUTH-1/2 NOT RUN: 0 of 6 injected stalls fired (judge tooling, open).
  S1 smooth=False: 384 TW ticks over 50 ms in 260 s. By cause: hook Think/TW_Mind 286 ticks, 22.3 s, worst 217 ms, t=96-267
  (tw_mind 64 is the default since 4c61b2e); hook Tick/TW_Jobs 64 ticks, worst 616 ms, t=2-106; timer TW_Fort 30 ticks,
  worst 312 ms. Next (performance first): the mind keeps to a per-tick budget.

- Mind looks in budgeted slices (de7244a). Ship A sa_r7b (same plan/map): TW ticks over 50 ms 384 -> 122; hook Think/TW_Mind
  286 -> 23 ticks, 22.3 -> 1.4 s, worst 217 -> 73 ms (rest likely Decide's CPU between yields, unverified). Top now: hook
  Tick/TW_Jobs 66 ticks, 8.0 s, worst 666 ms, t=2-247; timer TW_Fort 25 ticks, worst 374 ms. Injector still fires 0 of 6.
  Owner question: should looking get a larger budget of its own (at 12 squads beliefs refresh at about half the old rate)?

- Fort IsValidModel once per model, preload one check a slice (a89d0c7); judge arms on squads (78d0fad); scorer separates
  ticks by the judge's clock (this commit's child). Ship A sa_r7c (gm_construct inject, slot 7): 16 of 16 checks; stalls fire
  and are named (TRUTH-1/2 PASS). TW ticks over 50 ms 384 (sa_r7) -> 122 (sa_r7b) -> 102. TW_Fort 25 -> 2 (first pass
  F.WallModel 335 ms cold, one at t=196). TW_Jobs 67 ticks: 57 are side_preload cold model loads (6.4 s, worst 553 ms,
  one engine call each, not splittable; the preload pays them before the war). TW_Mind 20 ticks, worst 79 ms.
  gm_construct fields no vehicles by design (Gov.CeilingUnits 0: TW.MapVehicles false). S1 smooth still False.

- Building A (F2) judge with tw_haul on, f2a_haul (gm_goldencity_v2_day, 1 scene, 120 s, slot 7, seed 20261215): watched part
  brought, risen, count, interrupt PASS (2 claimed pieces, carried); fixed FAIL (0 of 2 fixed by the end, both loose); look
  away and unwatched FAIL. Unwatched: 13 claimed pieces 1400-2000 u out. Two causes: (1) the judge counted only bases as
  depots, not forward posts (fixed in the judge, this commit's parent); (2) sv_emplace.lua Em.Raise spawns gun-nest parts
  (ammo crates, drums, sandbags) at their place and calls TW.Fort.Rise, ignoring tw_haul: they rise, against F2. Blind scan
  PASS. Next: nest parts brought by hand; why carried pieces are not fixed within 120 s.

- Nest parts by haul, worker held by Seat, held man not put back home (090ba37). F2 rerun f2a_nest (same scene): risen and
  interrupt PASS; brought, fixed, count FAIL: 10 claimed pieces (was 2), 0 fixed with a worker, 2 "fixed" without (the posts'
  ammocrate caches carry the fort-piece claim and stand frozen at their place), 6 carried barricades still loose at t=120,
  2 base pieces dropped, fell ~170 u and vanished with no seen cause; a post piece carried 74 u (judge needs 100, proposed).
  Being diagnosed (one lane).

- Seat over the mind's hold, posts unflagged, hand-brought pieces no strays (d7bb1a4). F2 f2a_seat (same scene): fixed PASS
  (6 fixed with a man working beside them), count PASS, interrupt PASS; brought 9 of 10 (one carried 71 u, judge needs 100,
  proposed: see "Questions for the owner"), risen 8 of 10 (piece 14 first seen 47 u under the ground), look away FAIL (third piece
  31.8 s watched, 67.8 s unwatched, allowed 14.8), unwatched brought/risen FAIL. Next: under-ground spawn, unwatched pace.

- Foot lift and neutral judge watcher (62b47ff). F2 f2a_neutral: risen PASS (both parts), fixed PASS (8 with a man), count
  PASS; look away pace now equal (third piece 29.8 s / 30.4 s) but counts 8 / 13 (allowed 1.3); brought 13 of 14 (98 u,
  proposed 100). interrupt FAIL: piece 1 lay loose at its slot from t=8.8 and froze at t=42.23 with no living man within the
  judge's WORK_R 160 (nearest 328 u; the "shot" carrier 18 was downed and got up). H.REACH is 150, so either a set piece
  is held frozen while unworked (Hold in Lift) and reads as fixed, or a hand the judge does not track took it: unverified,
  the haul's own log is not recorded by the judge. mind_test's walk-stop check is flaky (fails ~1 run in 3 on unchanged
  code; freezing the clock did not help, reverted): being traced.

- Building A f2a_carry (after 2f90417 judge kill-all without a recording hole, 6168ce4 mind_test drain, c7ac523 stranded
  carrier gives up): watched part brought/risen/fixed/count/interrupt all PASS (interrupt passes for the first time: from
  2 s after the side is shot nothing moves or is fixed without a man). look away FAIL (fixed 4 watched vs 7 unwatched,
  allowed 1.0; third piece 40.8 s vs 37.8 s). unwatched brought FAIL: 2 pieces appeared at their slot (57/59 u, the 100 u
  carry question) and 2 (pieces 2 and 12) were flung ~270 u in a rising arc (z 295 -> 347) by c7ac523's give-up: the carrier
  stood still, the piece left his arms and physics shot it out. Unverified root: the piece, not solid while carried, sits
  inside the ledge that stopped him, and Unhand releases it inside the world. Lane next.

- Building A f2a_lay (after 93a8216 Lay): risen PASS (20/20), fixed PASS (14 with a man, 0 without). Piece 13 was still
  flung (z 295 -> 340, 81 u in one sample, ~270 u): the downward sweep does not cover every stranded spot (unverified
  which limit: a step over 44 u, a sideways wall, or the yawed box). interrupt FAIL: piece 1 moved 96 u at t=13.8 with
  no man within 150 u (unread). The unwatched part played a different war (2 pieces claimed vs 20 watched), so look away
  (14 vs 2) is war-to-war spread on one pair of runs, not a watcher effect; that check needs several seeds before it can
  say anything. Coordinator decision: no sideways Lay fallback until the judge's own event log shows the case. The judge
  now records the haul's TW_PieceEvent log (events: t, piece, event, why, at, man, to) so the next run names the path.

- Building A f2a_ev (first run with the haul event log): main 13 bought, 8 fixed, 5 lost "no way to its slot" (38%);
  interrupt 5 more. Two slots sit at z -540, 835 u under the street (the haul path's slot choice has no reach/floor
  check; the legacy F.Builder path does). The other stranded slots are 43-63 u lower and 133-307 u away flat: the step
  theory of 93a8216 was wrong. Pieces 6 and 26 still flung (371/233 u in 3 s) with no fixed piece within 480 u: unverified,
  a wall or fence beside the man. risen and fixed PASS; look away 8 vs 1 (the unwatched war bought 2 pieces). Lane:
  reachable slots plus a let-go fallback toward the man.

- F2 arc, 2026-12-16 (Building A, gm_goldencity_v2_day, judge now logs the haul's TW_PieceEvent): bccdd3d (lane) shared
  F.Builder's reach check with the haul path and laid let-go pieces toward the man, but its stand-by rule stalled buying
  (pieces per part 13/20/4/14 before, 3/0/0/5 after); 28cae8d keeps only the floor test on the haul path (any distance, the
  carrier walks). 5fdfe0e: a slot whose build ground is off the plan's floor is not free. 86df2c9: a corner over a hole
  counts as level when seating (one corner traced 796 u down and sank the piece to z -540). f2a_corner: no deep slot in any
  part; bought 19/11/9, first at 0.85 s; risen, fixed (12 with a man, 0 without), count and interrupt PASS; brought 15/19
  (one 81 u jump in a sample, the rest the 100 u carry question); look away 12 vs 9 (pace 39.6/37.6 s; one war each, spread
  not separated); "no way to its slot" 3 of 19. Coordinator decisions: sv_haul.lua stays one file at 305 lines; no
  sideways Lay fallback until the log shows the case. F2 parked here; next War A.

- War A PL8 (old orders unchanged), current code, gm_realistic_canyons seed 2135064491 scene 576806127, bare, x3:
  FAIL on army:capture. noplace wa5_np 13, wa5_np2 13; place wa5_pl 23 (same code), older place runs 16/18/21. hold
  (56, 71 vs 49-159) and plan:offensive (178, 174 vs 5-205) inside. Two noplace runs agree, so the capture gap is
  placement's effect, not spread: the place value steers armies to capture more. Next: find which army reader takes the
  place value into its capture choice (PL8's intent: place rows must not change the old orders).

- War A PL8, corrected: the capture "effect" was noise. No order code reads place, and the one intended reader (the
  squad mind) looked rows up under TW.SideKey while the writers use the faction name, so both arms ran identical logic
  (13/13 vs 16-23 was chance on a small count). f822039 makes the mind read under the faction name (place_reader_test
  fails before). Bodies now weigh place value as BUILD_PLAN section 4 says, so end-to-end order counts will move with
  it: PL8 owner question above; PL8 not rerun yet.

- Place reader engine check (f822039, canyons seed 2135064491 scene 576806127, bare, x3): no TW Lua error in either arm
  (one unrelated amh_courses.lua "required addon missing" in both). The arms now differ: place wa6_pl offensive 415, hold
  146, capture 9; noplace wa6_np 188, 91, 20. Bodies follow place value, so PL8 (b) cannot hold; see the owner question.
- Closing point, 2026-12-16 (owner: "wrap up feature work, do no more"). Open, not started: F2 brought (100 u carry
  question) and look away (needs several seeds); stranded carries 3 of 19; F3 ladder/pit/used; W2-sit; gm_hhgregg mid-war
  hang; Minds S4 engine rerun (scratch tw-r7-minds-s4 kept); C.Earn vs Inf.Short; H.Lose "timed out" at 300 s; Build B
  census after the post unflag; whether place-driven offensives (415 vs 188) are the wanted strength.

### No world projections, 0.5.0, 2026-12-19 (owner: "remove the stupid palce indicaotr and holo that pops up")

- Owner's client had saved tw_hud_holo 1 and tw_atlas_banner 1 (both default 0 since 0.3.x), so the base plates, the
  aimed-at vehicle card and the walk-in place banner still showed. Removed outright: cl_holo_hud.lua, cl_fort.lua
  (fort label), the atlas walk banner (client + server TW_AtlasWalk + net tw_atlas_here), the two ClientVars and menu
  rows, NW2 TW_FortWhy/TW_FortSite/TW_FortBy and TW_AlarmBase. Notices now draw from cl_hud.lua (screen text or task
  pop-ups only). Kept: cl_holo.lua look (notices, reason tags, nameplates), the atlas sheet, fort reasons in voice.
- Not yet seen in the owner's client.

### Stuck preparation notice and 0.4.2, 2026-12-19 (owner: "tw's loading message stays in the bottom right forever")

- Live report (data/tw_live/report.json, gm_bigcity_improved_lite, 1671 s): tw_enabled 0, 6 TW jobs queued, nav 0
  nodes. TW_Jobs steps only while enabled (sv_tick.lua:97) but TW_PreloadState still published the first queued step,
  so cl_holo_notice.lua showed "Preparing the war" for as long as TW stayed off.
- Fix: the client drops the preload notice while tw_enabled is 0 (no "Ready" flash); holo_test has 4 checks; the old
  code was shown to keep the notice under the same stubs. Not yet seen in the owner's client.

### Fort tick and 0.4.1, 2026-12-19 (owner: "Yes, chase it")

- lean7's 349 ms `timer TW_Fort` tick: the named fort parts summed to ~2 ms of 321 ms; ents.Create and F.Slot ran but
  F.MarkPiece and Haul.Start did not, so the time sat in the mine branch (local `Lay`). Its model,
  `combine_mine01.mdl`, was never warmed: the first mine read it from disk inside the pass.
- Fix: `TW.WarmProps` (name = model) set beside each definition (sv_fort.lua mine, sv_drop.lua crate); Inf.WarmModels
  loads every entry. Test: specialist_warm_test checks a registered prop is warmed.
- lean8 (600 s gm_construct, seed 20261218): all gates pass, tw_ceiling True (78.1 ms worst TW tick in play, first
  pass), no_unexplained_stall True, moved_1500 True, no TW_Fort tick over 50 ms. One seed; mine laying in lean8 not
  confirmed, so the cause rests on source plus lean7's part list, not a direct timing of Lay.
- Still open: TW_Mind Think ticks at 60-75 ms every ~5 s (under the ceiling, over the smooth line); TW_Know BuildMap
  326 ms at T 2 (before play); GC churn.

### Neon asks 1-3 and 0.4.0, 2026-12-19 (owner: "do it! 1, 2, and 3")

- Wars: gm_construct, 600 s, seed 20261218, 4 units (tags lean4-lean7). All eight requested gates pass in each.
- (1) Tick ceiling. New gate `tw_ceiling` (dev/tools/selftest.py TW_CEILING_MS 100, from LIVE.md's hitch line;
  T >= 5 s, analyze.py's window); swarm.py exits 1 on it. Causes found and fixed:
  - side_preload slices (lean3 835 ms): the in-war preload guessed factions by base name and missed; it now loads what
    each base can buy (TW.Commander.Roster). In-war load 85 designs/70.9 s -> 9/1.6 s.
  - TW_Fort 400 ms: F.WallModel's IsValidModel on cold cover models; each kind's Cover and F.MODEL are now warmed.
  - tw_soldier:OnKilled up to 7.1 s: measured, all in BecomeRagdoll (server ragdoll). BecomeRagdollOnClient is
    client-only (absent on the dedicated server, also on the Entity metatable, lean6). Corpses now go to clients by net
    "TW_Corpse". UNVERIFIED in a real client: that the client corpse stays after the bot is removed at 0.2 s.
  - Result lean7: worst server tick 520.6 ms (was 7102), OnKilled gone, TW worst in play 349.3 ms: one TW_Fort Think
    at T 226 with no named probe part (unwrapped: wall prop Spawn, F.Strays/Retire, Tell). Still failing; next run
    should wrap those. Lua GC pauses (heap rising 5-10 MB/s, then dropping) also land in TW code (lean5 TW_UnitSlow
    992 ms with one unit alive).
- (2) Stalls. Root: Unit:Unstick recorded a wedge only as a map-wide 256 u cell centred on the cell, which a repath from
  inside it did not avoid. Units now keep up to 6 wedge points ahead of the nose as heavy flat avoid circles
  (sv_unit_stall.lua, sv_unit_route.lua Avoidances), cleared after 700 u of progress. analyze.py no longer passes a
  stall whose most common reason is `recover`/`moving`: real holds must fill half of it. lean5: no_unexplained_stall
  True, moved_old True; lean7: moved_1500 True (first time), one 45 s `moving` stall (unit 13, battle tank).
- (3) LVS and VJ Base providers (sv_lvs_provider.lua, sv_vj_provider.lua; optional provider ops Caps/MoveTo/Side in
  sv_caps.lua, sv_legion.lua; far-fight thaw now re-provokes). Offline only: neither base is installed here (only
  workshop 3761995624, a player model). UNVERIFIED live: LVS RunAI overwrites its goto target, so LVS vehicles may
  roam rather than take the objective; LVS has two real teams (a third hostile side falls to team 3); VJ units may
  shoot their own side's TW soldiers (no VJ_NPC_Class on them). Live gate list in the provider doc paragraphs.
- Harness: swarm skips Windows device names (a stray `NUL` from `>NUL` in Git Bash broke a run) and a skipped run
  exits 2. Suite 25476/0.

### Neon re-rating (structure and features), 2026-12-19

- Owner: the procedural vehicle generator is ACF support only, not a flagship feature. Recorded in VEHICLE_GEN.md
  "Scope", README, the design strokes, and a one-line pointer atop all 33 generator files (commit 4bea778).
- Re-rating by gemini-4-neon-low (agy fallback, page-level sources): STRUCTURE 7.5, FEATURES 6.5, OVERALL 6.8 (was
  5.5). Strong: the three layers and small contracts, the verification stack, lean defaults. Weak: 835 ms worst tick,
  one flat lua/tw folder of 319 files, 214 settings; vehicle stalls, HL2-only infantry, no Workshop presence.
- Its ranked asks: (1) a hard worst-tick ceiling in the war gate (its "< 33-50 ms" figure is its own, unsourced),
  (2) mobility check passing with 0 stalls over 10 s, (3) first-class LVS and VJ Base providers with the same gates,
  (4) uncoached playtests on 3 maps, (5) subfolders by layer plus a Workshop page and trailer. Cuts: split the
  generator into a separate optional addon; collapse settings into presets (15-25 user-facing).

### Outside review and 0.3.2, 2026-12-19 (owner: "ask neon to judge the entire mod objectively ... then listen to its feedback")

- Review: the gemini-neon-search server (its API was down; answered by the agy fallback, gemini-4-hydrogen-low), from a
  written packet (no code read). Verdict 5.5/10 in a hypothetical cut-throat Workshop: strong engineering, weak first
  10 minutes. Its ranked asks: (1) no war-start/model-load freezes, (2) a no-dependency path to see vehicles, (3) no
  vehicle stalls, better steering/aim, (4) distinct faction presets plus trailer/screenshots, (5) uncoached human
  playtest and 3 preset modes; cut most of the 214 settings from view and the living-world extras (already off).
  Competitors: War Machines NPCs (Workshop 2877566914) and Military SNPCs (305160133) checked real on 2026-12-19, with
  OmniSquad (3822487744), [LVS] NPC boarding (3827940870), [LVS] Navmesh Vehicle AI Spawner (3713566551) and Decent
  Vehicle Basic AI (1587455087) as AI-vehicle rivals; DRGBase and iNPC/ActAI are still unverified.
- Done for (1): tw_preload back to 1. Its own comment says 0 is for test runs; with 0 the warm-up job loaded each model
  in play after the map was up. lean3 (gm_construct, 600 s, same seed as lean2): worst tick 9072 -> 835 ms, gates
  pass, 0 TW errors, shots 1664 -> 3729.
- NEXT for (3): lean2 and lean3 both report mobility no_unexplained_stall False and moved_1500 False.
- Owner-only: (4) trailer/screenshots and Workshop page, (5) human playtest.

### Lean defaults 0.3.0, 2026-12-18 (owner: "cut this back to core functionality ... cut any place the mod interferes with generally playing")

- Decision (owner-standing approval): the default install runs only the war; every extra is off and one setting away
  (README "What stays out of your way", CHANGELOG 0.3.0). No code removed. Performance levels no longer turn the
  living world on (sh_broad B.LEVELS living_world 0 at every level); the Living world dial still does.
- Tests moved to the new contract: broad_test (dials at their defaults give the shipped defaults; levels keep the
  world bare), memory_test (turns tw_memory on itself), requisition_test (req_drop 60 at Living world 50).
- Evidence: fast suite 25438/0; check.py --internal --gma ALL PASS (tests 25762/0 x5, chaos 0 escaped, gma 3983 KB).
  War lean2 (gm_construct, 600 s, defaults, alone on the machine): all gates pass, 0 TW errors, ready 21, shots 1664,
  hits 1105, kills 17, caps 6. Worst tick 9072 ms at t 33 s (prod4: 2419 ms): with tw_preload 0 the infantry warm-up
  loads cold soldier models when the first war starts (one slice: humans/group03/male_01.mdl 5349 ms). Kept on purpose:
  with preload on, the same disk loads land in every sandbox session, war or not. OPEN: a cold model load cannot be
  split; a first-war hitch of several seconds remains once per map load.
- UNVERIFIED: how a player sees it. No client has joined a war on these defaults yet.
- 0.3.1 (owner: "get rid of the floating location icons"): tw_world_markers (client, 0) gates the base name tag, the
  building beacons and the memory place names. Found: the base tag showed whenever tw_hud_holo was off, so 0.3.0 had
  turned it on for everyone. check.py ALL PASS. UNVERIFIED in a client: the owner's archived client settings
  (tw_hud_holo 1 from before) keep the projected plates until changed.

### Production pass 0.2.0, 2026-12-18 (owner: "drop all fancy stuff ... get the mod to a production state")

- Bar used: `check.py --internal --gma` plus 10-minute default wars (`swarm.py`, slot 7, no settings changed).
- Found and fixed: (1) gma build refused `.codegraph/` (addon.json ignore and package.py GMAD_IGNORE). (2) Every
  gm_construct war since at least 12-15 fielded no vehicles: Nav.GridGround returned "sky" on the 3D skybox room's
  sky-textured floor (5183 of 5929 columns), the foot grid took over and TW.MapVehicles went false. The HitSky branch
  now asks Nav.InSkyRoom first (grid_roof_test). The grid log line now names refused columns by reason. (3) sv_mind.lua
  Acts indexed points[nil] for an enemy with an empty belief (15 errors in 10 min). (4) Adopted the other session's
  side_preload freeze fix (3909744) and core suite gating (5080317).
- Defaults: tw_task_popups 0 (developer view); tw_colony 0 and Living world turns it on from 0.6 (High level) because
  TW_Colony ticks reached 999 ms. Nothing deleted.
- Evidence: prod1 (before) 0 vehicles, 15 TW errors; prod4 (after, gm_construct) all war gates pass, ready 15, shots 2667,
  kills 13, 0 TW errors. Remaining slow ticks: first-time model loads in TW_Jobs (696 ms) and tw_soldier:OnKilled
  (652 ms, a spawn in that tick), and an outside addon (2419 ms). Not fixed in this pass.
- gm_flatgrass: prod5 all gates pass, 0 TW errors, but TW_Emplace took 1429 ms in one tick (spawn_count 0): Build's
  layout asked util.IsValidModel about cold models. Em.Known now answers from TW.Fort.Valid and queues unknown models
  for the job emplace_models (emplace_test). prod6: worst tick 369 ms, TW_Emplace gone, all gates pass. UNVERIFIED in
  the engine: that emplacements still go up after the one-pass delay (prod6 built none, but only 1 of 13 stored runs
  ever built one: census Emplace 65 -> 263 in prod5 only). Next look: a war that builds posts with crews.
  Engine check of the delay path: GLuaTest lua/tests/tw/emplace.lua passes on a dedicated server (`gluatest_ds.py
  --only emplace,config`, 4/4): a cold model is answered by the job, not in the asking tick.
- OPEN: the full GLuaTest run hangs in "vehicle_v2 tanks pasted against their plan" (over 10 min, no results.json since
  12-14). `gluatest_ds.py --only <specs>` runs the others meanwhile.

### Round 5, 2026-12-15 night (commits aa75b30, 62f2734, fc3460c)

- Building D installed (62f2734): follower walks the last hop to a level goal in sight (24 u); func_useableladder per built rail; post cover counts complete at the planned wall length, nest faces the nearest enemy when no cell is lost (post.NestWhy, PostWhy name the gate); garrisons hold while the squad keeps its order. F3 rerun on gm_construct11_evening and gm_hhgregg pending.
- Minds 2 PARKED (tw_mind stays 0). Fixed and installed: freeze (e26560e), squad claimed at the shot, stale cover cleared on prop/func create/remove (aa75b30), shooter priced by his heaviest round (fc3460c), tw_mind_trace logs every order with file:line and the mind's own walks with act and price. Engine m4_chain (gm_construct seed 1): S1 FAIL 1 of 8 out of sight (men take "spot" at price -8.5 to -11.8), S1x PASS, S4 FAIL 6 out / 4 at once / 3 lost (step-outs chose "rescue" -59 to -76, "spot" -75 to -77, "route" -42), S5 FAIL (1 of 8 watching A at 15 s), S5x PASS, B1a FAIL (17 samples feet over 8 u). Next attempt starts from dev/judge/runs/m4_chain (minlog in s1.json, s4.json; python -I dev/judge/mindlog_report.py <folder>): the plan prices exposure too cheaply against a known gun.
- Haul (F2) REOPENED; sv_haul fix done in scratch tw-r5-haul (no parenting, carry capped 300 u/s and 36 u/step, work only while still within reach, piece only appears in a living man's hands), not installed: needs sv_fort Build() to spawn only when a hand stands at the depot and a reachable F.Depot point. Owner decisions: forward posts are not F2 pieces (judge excludes them); a second man who re-carries and fixes a piece counts.
- W2 on the fix (wa4_ttt): W2-idle PASS; W2-sit REOPENED narrowly (36 s on >= 450 points while short, max 30 s). WAR-PLACE PL4 clamp REOPENED (2 of 6 scenes over 10% at the 1000 cap, both hoarding ttt runs).
- Ship A: probe keeps every stall cause (33afca8); rerun blocked by boot hangs, queued.
- Usage: from here, one builder or judge lane at a time.

### Round 4, 2026-12-15 evening (commits 778ac54, 8eb9a7b, e26560e, b363479)

- Building C "men get in" installed (778ac54): per-piece route blocks, thin-wall link cuts, door floors joined to the lattice.
- W2 fix installed (8eb9a7b): colony work crews take only Inf.SpareRoom; a short army releases the oldest crews (Inf.MakeRoom). Judge root before the fix (wa3_ttt): Combine sat on 321-500 points at 1 squad, Room 3-4 of a 6-man squad, NPCCount 22-23 of cap 26, only 11 army men. Engine re-run pending.
- Minds fix installed (e26560e): a squad whose men are removed is dropped before release (Think threw every tick after a scene was cleared); every loop bounded; an unseen gun is priced by the round that downed a mate (hook TW_ManDown); men are TW_Mind from the first belief. Cost 2.1-2.8 ms per man per decision (target 1 ms, not met). Engine re-judge (m2) pending.
- Boot wedge: twice a stuck srcds (i14 war_a crawl at war 1070 s; i29 judge door probe in vphysics with "Interpenetrating entities! (tw_soldier and func_door)") made every new boot hang before Lua. Stopping it released them. selftest.py now names silent servers in a boot-hang reason (b363479). A third machine-wide stall at ~19:57 (all new servers 0 CPU) recovered by itself by 20:36; cause not found (not the installs: clones hold their own addon copy; not Google Drive FS, which remounted after).
- Verdicts:
  - Show A (X3): PASSED (all four checks).
  - War A: WAR-PLACE PASSED (PL1-PL7, both ACF and bare); WAR-PRUNE PASSED at 420 s (1200 s not confirmed: the long war crawls); PL8 rule decided as "noplace within min-max of 3 same-arm runs", 3rd run pending; W2 REOPENED then fixed (above).
  - Ship A (S1): REOPENED - the probe keeps only the first 60 events, so causes after ~70 s are lost; per-cause aggregates being built. Measures exactly otherwise (worst tick equal to the judge's clock). Coverage 3 of 9 run types. S1-HANG FAIL on rp_downtown_v2 (stopped 94 s after TW up), ttt_neptunia (131 s), gm_islandrain_v3 (84 s); gm_range_e8 15-61 s gaps during vehicle spawn.
  - Building B (F3): door PASSED (provisional, gap only; leaf not exercised), slit PASSED (one map), ladder REOPENED (no climbable entity), pit REOPENED (no war bought a gun pit), used REOPENED (men inside < 25% of enemy-about time), get in REOPENED (soldier stopped 52 u short). Builders D1 (get in, ladder) and D2 (pit, used) started. GLuaTest case not run (gluatest_ds.py returned no results; harness issue).
  - Minds 2: first engine data with tw_mind 1 (one seed): S1 FAIL (4/8 hidden, no flank), S1x PASS, S4 FAIL (uncovered rescue), S5 FAIL, B1a near pass; scene chain froze after S4 (fixed in e26560e, re-judge pending).

## Minds lane (dev/docs/BUILD_PLAN.md), 2026-12-12; unmarked until the judge scores it

- Slice 1 (`sv_predict.lua`, dev log `sv_choice_log.lua`): the judge's first fail was SourceTV freezing engine spread.
  With `--no-demo` on its three maps: 2971 shots, every band within 5 points, Brier 0.0913 vs 0.1252 (builder's run of
  the judge's recorder; the judge's score is pending). Own spread under SourceTV installed; the recorder needs to read
  `shooter.TW_AimDir` / `TW_AimSpread`. Open: predictor stalls of 15-55 ms (cause unverified).
- Slice 2: not loaded by the mod. Draft in `dev/tools/runs/mind_draft/` (gitignored): `sv_choose.lua`, `sv_mind.lua`
  (cvar `tw_mind` = number of squads; needs two loader lines and `if self.TW_Mind then return end` at the top of
  `ENT:SetSchedule`). Judge scenes on gm_construct + gm_realisticlandscape, seed 7: passes S5x, S1x (when valid),
  S4 sometimes. S1: squads leave the gun's sight (7/7 open ground, 5/9 construct, needs 70%) but nobody flanks. S5: no
  search reaches the window. S4: a man steps out uncovered. B1a: feet gaps (jumps, slopes, ledges). Cost 1.3-1.9 ms a
  man; worst tick still 16-35 ms with the corner search yielding (source not found). Last two edits (corner limit lifted back,
  removed-soldier guard) have no full scene run.
- Learned from per-decision traces (print belief, stay value, best hidden value in `Decide`): change one thing only
  after reading them; scene results swing between runs, so two maps is weak evidence.
- Next: coordination (one man's fire lowers a mate's exposure cost), flanking motive, a search that walks to the spot.

### Minds slice 2: PARKED 2026-12-13 (owner chose the Rival showpiece). Start here to resume

**Live game:** only slice 1's hit prediction (sv_predict.lua), the choice log (lua/tw/dev/sv_choice_log.lua) and the
SourceTV own-spread fix in tw_soldier.lua. No squad-thinking code is installed; squads behave as before.

**Saved, gitignored, in dev/tools/runs/mind_draft/:**
- `sv_mind.lua`, `sv_choose.lua`, `sv_wounded.lua`: the previous draft (the better one). `tw_soldier.tested.lua` is the
  soldier file it was scored with (slide fix + TW_Mind gate; also `feet_slide.patch`). Set `tw_mind` default to "99" in a test copy.
- `opus/`: the redesign (`sv_mind.lua`, `sv_choose.lua`, `tw_soldier.lua`). `tests/`: headless tests
  (`luajit <test> "<addon copy root>/"`; share_test is for the redesign).
- `multi.py`: `python multi.py <addon copy> <tag> <tests> <seeds> [first seed]`. `probe_patch.py <sv_mind.lua>`: prints
  `[SLOW]` with both ends of any unpaused stretch over 8 ms. `scores/`: the two logs below.

**Scoring rule:** each scene 5 seeds per map (gm_construct, gm_realisticlandscape), 1x only (timescale is invalid for
combat), passes at 4 of 5, report medians; 3 seeds is screening only. Single runs swing too much to judge. Slot 1.

**Screening scores, 3 seeds (S1 needs 70% out and a flank shot; S4 counts uncovered steps):**

| Draft | Map | S1 pass | S1 out of sight (median) | S4 pass | S4 notes |
| --- | --- | --- | --- | --- | --- |
| previous | construct | 1/3 | 83% | 0/3 | 3 uncovered, reached 5.8 s |
| previous | realisticlandscape | 0/3 | 71% | 0/3 | never reached in 2 |
| Opus | construct | 0/3 | 60% | 0/3 | 4 uncovered, reached 4.7 s |
| Opus | realisticlandscape | 0/3 | 33% | 1/3 | reached 52 s |

**Opus idea:** each enemy's fire is one stream shared among the bodies it can reach, so a mate drawing the gun lowers
a mover's risk; side shots pay when the gun is busy; no wait rule. Headless 11/11. It lost the gunner scene (about half
as many out of sight on realisticlandscape). Likely (unverified) cause: the judge's gunner has 1e6 HP and the draft
raises believed enemy health by damage seen, so men stand and shoot for a long time. It also cannot make the first man
step out to draw fire for a rescuer who has not committed (each man decides alone).

**Diagnosis:** fire changes nobody's aim in this game, so a value function cannot count covering fire as suppression.
In the rescue, mates mostly have no line to the gunner from their cover, and those who do are refused by the friendly
cone because the squad bunches. ENT:Suppress runs only with no enemy of his own.

**Worth keeping:** the belief changes (cells cut only when seen in front of an observer), TW.Ways.Request with cached
legs for far viewpoints (never TW.Ways.Find with a yield: froze the server twice), the fire-superiority idea (hold
until our rounds answer his; one construct S4 pass, but it is a state with constants), Aid skipping TW_Mind men.
Flank and the S5 8 m search never passed. Floating feet on drops and slopes belong to the soldiers thread.

**Thinking cost:** 3-7 ms per man (target under 1), worst ticks 30-86 ms in most runs of BOTH drafts, about 2 ms in a
few. The loops all call Pause(), so reading did not show the cause; the probe run was stopped before it printed.

**Correction (2026-12-13): the diagnosis above, "fire changes nobody's aim in this game", does not match the code.**
`tw_soldier.lua` ENT:Shoot multiplies spread by `TW_ShakeMul` (up to 2.2x, `sv_infantry_heat.lua`, row G3). The gap is
that neither draft's `sv_choose.lua` counts it, so covering fire cannot spoil an enemy's aim in the value function.
An attempt that adds it to the Opus draft, using the heat module's own numbers, is in
`C:/Users/owner/Dev/Projects/Scratch/tw-suppression/` (`build.sh`, `patch.py`, `suppress_test.lua`): 3 new unit checks
and share_test 11/0 pass; **no engine result** (owner stopped the work). Open: in a gm_construct S4 smoke run the judge's
machine gunner did not spawn (squad 8 of 8 did; cause unknown). One-way only: enemy fire spoiling our aim is not modelled.

### Blocked: Minds slice 2 (2026-12-12, escalation rule: rescue, flank and search each red more than three times)

- State: draft in dev/tools/runs/mind_draft, not installed. Construct S4 passed once (run c4) with that draft.
- Tried for S4 on realisticlandscape: value of covering a waiting mate, then the same with a clear-lane test. One run
  reached him (23 s); the repeat stepped 3 men out, and construct fired 1 round and never reached him. Removed.
- Measured: waiting man's mates mostly have no line to the gunner; those who do are refused by the ally cone.
- Hypothesis: the structure is wrong, not the numbers. The wait-for-cover gate is a behaviour state with its own
  constants (ONHIM, PATIENCE), which the plan rules out, and cover cannot lower exposure inside the value function
  because fire changes nobody's aim in this game. Flank has no motive for the same reason: the value function knows
  nothing of where the enemy's fire is committed. S5: stops short of A; belief cleared from where A is visible.
- Needs a design pass by a stronger model (Opus): how one man's fire changes another's risk, as facts in one value
  function. One scene per map is too noisy to judge small changes; score several seeds.

### Slice 2, night of 2026-12-12 (draft only: dev/tools/runs/mind_draft; live game unchanged)

- Draft files: sv_mind.lua, sv_choose.lua, feet_slide.patch (also holds the SetSchedule gate). Also needed at install:
  sv_wounded.lua Aid must skip `m.TW_Mind` men (their walk orders are ignored, so a helper it picks stalls the rescue).
- Tried and dropped: "mates' fire shortens the enemy's life" in the value function. Fire changes nobody's aim here, so
  it made the open look safe (S1 1 of 9).
- A hidden man waits for covering fire before stepping into sight. Five rounds in 3 s (copied from S4, so suspect):
  S4 PASS on construct. "Our rounds match his, or he is quiet longer than he ever pauses": S4 FAIL on construct and
  realisticlandscape (men out at 2-8 s with nothing done). Found after: the wait tested only a walk's turning points,
  not the legs between; legs are now sampled every 96 u. Untested in engine.
- S1 with the second rule: construct 4 of 9 out of sight, realisticlandscape 7 of 7; nobody flanks on either.
- S5: staying was stored as a finished walk (squad re-decided every 0.25 s), and finding an enemy was worth one man
  (50) against risk up to 75. Both fixed; headless only. Still blocking: belief is A plus one ring, no memory of ground
  seen empty, and FORGET 30 s ends the search before the scene does.
- B1a: sliding fixed in the patch (headless only). Floating feet belong to the soldiers thread, not this lane.
- Cost: 1.4-2.0 ms per man, worst tick 39-52 ms (gap log: heap flat, so not GC; suspected preemption, unproven).
- Scene runs: slot 1 (i4-i7), at most 2 servers, 1x for combat.

- Later the same night (engine, S5/S5x on construct + realisticlandscape, seed 7): soldiers' router (TW.Ways.Find) for
  far vantage points, idle men face the likeliest place, and a belief on a 192 u grid that spreads at walking speed and
  is cleared by sight (FORGET 90 s). S5x pass; S5 at 15 s 6/9 and 6/7 watching, B1a pass, worst tick 1.3-1.6 ms;
  still no man within 8 m of A. Headless search_test "nothing new" fails (49 turns, limit 42): limit not raised.

- **Trap:** never call `TW.Ways.Find` with a yield outside the router's queue (its A* tables are shared: the server
  froze twice). Use `TW.Ways.Request`.
- Latest draft, seed 7, one scene each: construct S4 PASS (reached 3.6 s), S1 78 % out of sight; realisticlandscape S4
  never reached (nobody stepped out, covering fire never matched the MG), S1 60 %. S1 lacks a flank on both. S5 still
  no man within 8 m of A. 4-6 ms per man and a 55 ms tick, measured while the owner played.
- Next, in order: covering fire a squad can actually win (more guns on him, or another way in), flank motive, S5 last 8 m,
  cost. Not installed; install only with no gmod process.

## Performance: first loads moved to map load (2026-12-12)
Mid-war freezes were single engine model loads (soldier warm-up job, vehicle warm-up, first spawn of extraction props).
Installed 18:10: sv_infantry_warmup/sv_vehicles preload the armies in play at map load (later bases when they appear),
sv_extract/sv_supply/sv_expand warm their props. Evidence, gm_warmap_v5 600 s on a test server: worst war frame 351 ms,
25 frames > 50 ms (before, 420 s: 89 s and 490). Suite 24774 pass, 2 fail (chassis pin, pack turret; not this change).
Open: map load is ~60 s longer on this machine (43.8 s sides, 14.8 s props); listen server load unmeasured.
Follow-up (2026-12-12): first-visit route analysis now pauses inside node ordering and path pieces and packs the lane
cache in 128 KB pieces (old caches still read; dev/tests/vnav_pack_test.lua). Test server, warmap 150 s: after war second 8
the worst profiled frame is 71 ms, six frames at 51-71 ms. Suite 24779 pass, same 2 fail.

## Core test suite (owner, 2026-12-15: "maybe 400 tests that have wide ranging implications ... specific features we can test for on their own")
- `luajit dev/tests/run_tests.lua` now runs the core by default: the runner's own checks plus `dev/tests/core.txt` (patches, cv_registry,
  broad, factions, faction_no_vehicles, base_removed, stuck, menu_spec). Nothing deleted. `TW_TEST_ONLY=a_test,b_test` adds feature
  tests; `TW_TEST_ALL=1` runs every test, and `check.py --internal` passes it, so the release gate is unchanged.
- Profile before the change (per file, CPU s): 285 test files, 24919 checks; designer_test alone 19176 (one loop); pack 402 s,
  foundry_v2 284 s, concept 94 s, classes 81 s of 951 s. 144 files make <= 10 checks.
- The runner borrowed two mod files from tests (sv_sectors, sv_regions); it now loads each only if missing.
- Evidence: core `779 passed, 0 failed` in 34 s; `TW_TEST_ALL=1` `25382 passed, 0 failed` (8 m 50 s); `TW_TEST_ONLY=brain_test` `855 passed, 0 failed`; regression guard PASS (798 files).
- Open: 779 is about twice the asked ~400 because the runner's own inline checks are ~430 and include the 288-vehicle kit loop
  (most of the 34 s). Moving those inline blocks into feature test files would reach ~400 checks in a few seconds.
- Follow-up (owner: "yes"): the runner's slow or non-spine inline blocks are now feature blocks, `if Feature(name)` around the
  unchanged code: `dupe` (AdvDupe2 decoder, 65 checks), `debugger` (42), `vehicles` (layout, plates, slabs, chassis, livery,
  marks: 87 checks, ~21 s). Core: `585 passed, 0 failed` in 1.5 s; `TW_TEST_ONLY=dupe,debugger,vehicles` `779 passed, 0 failed`
  (same as before the gates). 585 is above ~400: the rest is spine (net validation 74, income, pathing, tick); trim core.txt if wanted.
- Full run after the gates: `TW_TEST_ALL=1` `25383 passed, 2 failed` (6 m 54 s). Both fails are the 20 uncommitted lines in
  dev/tests/specialist_warm_test.lua (preload as a job, other work, edited 13:39): "preload: a loaded model is not asked
  IsValidModel (asked 6 of 5)" and "7 resumes for 5 models". With `TW_TEST_ONLY=specialist_warm_test` it passes 3 of 3
  (593 passed, 0 failed), so an earlier test in the full order leaks a loaded-model state into it. Not caused by the gates
  (Feature() is true for every block under TW_TEST_ALL). Left for that work's owner.
