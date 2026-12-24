# State

What is open, and the latest rows. The full ledger up to 0.7.9 (every row, measurement and closed item) is in git:
`git show 41610dc:dev/STATE.md`; `(L123)` below is a line of that file. Older rows:
`git show 41610dc:dev/docs/ledger/STATE_ARCHIVE_2026-12-01.md`. If this file and reality disagree, fix this file first.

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

Cut to their first lines on 2026-12-23 and not checked again: read the full item before working on one, since some may be
done or belong to code that has gone. `[~]` is built and waiting for a check, mostly a look in the game.

- [ ] BUILDER (2026-12-14) Owner: a new builder that knows physics and the parts catalogue and no shapes. Built beside the old generator: lua/tw/sv_builder{,_need,_pack,_shell}.lua (~720 lines). Input: ... (L9)
- [ ] BARE (2026-12-13) Owner: "move 100% of vehicle generation from looks to function"; "the rival shouldn't attempt to decorate at all! ... no material or color, and a flag flying above". Removed from ... (L42)
- [ ] BARE-2 Retire the dress subsystem, now unused by any vehicle: sv_dress*.lua, sv_dress_wear.lua, Look.Parts/ DupeEntity/PaintPlates/Paints, Kit.Bodies, vehicle Marks, Foundry.DressV1; dev tools ... (L74)
- [ ] CONTAIN (2026-12-14, relayed by the coordinator) Ally: "the ammo is ticking out the side, infact all current vehicles have various parts completely able to be taken out without meeting any ... (L78)
- [ ] RIVAL-READ (2026-12-13) Owner playtest: "the intel text is a bit obstructive of vehicle cameras, and the armor analysis ... severely understates the strength of the player contraption". Two causes, ... (L134)
- [ ] REASON (2026-12-13) Every squad leader says why he is there (dev/VISION.md, Voice; the one-minute test). A name, what he is doing and why hang over him; near a player he greets him by name with a ... (L156)
- [ ] ATLAS (2026-12-13, finished 2026-12-14; open only for Ally's client) Every map has a past (dev/docs/ATLAS.md: every promise, where the live war reads each inheritance, timings, what is not done). Not ... (L180)
- [ ] CLIP (2026-12-13, Ally: "clipping components ... and a TON of wasted space"). Fixed and installed with the game closed, not committed. Causes: (1) the ring motor, sized for 24 deg/s on a heavy ... (L204)
- [ ] GEN2 (2026-12-13) New vehicle generator is the default (`tw_vehicle_gen` 2); installed with the game closed, not committed (shared tree). Fixed: turret motor sized by ACF's slew formula with 15% ... (L216)
- [ ] RIVAL (2026-12-13) The side fighting a player's war vehicle studies it (armour by face from what its units can see, guns, mobility, crew), builds or sends its counter out of view, hunts, and ... (L227)
- [ ] VC1 (2026-12-12) Autoloader variant with a fixed carousel (`sv_pack.lua` Carousel): the gun keeps ACF's smallest cassette (stage 1, elevates) and the other ready rounds lie in a Box crate on the ... (L238)
- [ ] RQ8 (2026-12-12, W2 scale) Four built-up posts paid up to 324 a minute on top of the ground's. A side's income now never passes twice tw_req_income (E.Scale): posts fill what territory leaves. ... (L260)
- [ ] RQ9 (2026-12-12, "count the pieces") Purse book: every change of a base's points summed by the file that made it, shown by tw_debug_base. Written and its test passes in a copy; NOT installed while ... (L265)
- [ ] RQ7 (2026-12-12, no HQ finished in 600 s) The squads-first rule gave builders nothing until a side had three squads. Now: a side's first building gets half of income from the start; after it, works ... (L269)
- [ ] RQ6 (2026-12-12, judge: quiet war) Saving and the works split starved squads (gm_marsh: 13 soldiers, 0 shots). Now: until a side has tw_squads_per_base squads (Inf.Short) saving and works hold ... (L278)
- [ ] RQ5 (2026-12-12, judge: paid vehicles never appeared, gm_excess_construct_13) The paste queue waited for `veh_warmup`; loading models cold it was still running at 954 s. The wait is removed ... (L285)
- [ ] RQ4 (2026-12-12, judge: saving never ran, building too slow) Saving needed 2+ vehicles while the share was 2; now Q.Worth (score x seconds had within SAVE_WITHIN), saved and suite-clean; NOT yet ... (L291)
- [ ] RQ3 (2026-12-12, W2 "save by judgement") A commander saving for a better vehicle now holds its price from squads, forts and the colony (state.SavingFor, read by Q.Held); before, only the purchase was ... (L298)
- [ ] RQ2 (2026-12-12, judge round 1: economy starved the war) Building costs a fifth (HQ 80, house 20, depot 30, workshop 40; BUILD_RATE 2, LOAD 5, so build time is as before). C.Spend takes what there is ... (L305)
- [ ] RQ1 (2026-12-11, owner via project: requisition points matching ACF AAS) Economy rescaled to AAS's numbers, read from LiddulBOFH/advanceandsecure (modes/default.lua, libs/requisition.lua) and ACF-3 ... (L321)
- [~] G6 (2026-12-12, silent war on gm_marsh, seed 408502098) With one war squad a side the quiet-map march sent each to where the other had stood: they swapped places. Both now march to one place between ... (L335)
- [~] G5 (2026-12-12, judge baseline) No squad was bought until the first vehicle was saved for (no soldiers 80 to 140 s, first shot 200 s): the first squad is exempt (`sv_infantry.lua` Produce). Idle ... (L340)
- [~] G4 (2026-12-12, watch on gm_marsh, dedicated server; G2 and G3 seen live) Under fire: in ~100 s 28 squads in fire, 11 pinned, 5 men returning fire. Fixed and reloaded live: errand men were never told ... (L344)
- [~] G3 (2026-12-12, owner via project: react to bullets passing close) `lua/tw/sv_infantry_heat.lua` + `tw_soldier.lua` `ENT:Suppress`; `luajit dev/tests/heat_test.lua` 25 passed, 0 failed. Now the ... (L351)
- [~] G2 (2026-12-11, owner: squads that arrive keep acting: snoop, clear buildings, post up, talk) `lua/tw/sv_infantry_occupy.lua`, called from `Inf.IdleLife`; design in dev/docs/ARCHITECTURE.md "Living ... (L355)
- [ ] G1 (2026-12-09, owner via project: use the map like navmeshes cannot; garrison its buildings, small walls) sv_ways_ladders.lua joins the map's info_ladder / func_useableladder to the floor map with a ... (L361)
- [ ] BC7 (2026-12-11, owner: bored, the cam flies around and stares at empty frames; on gm_bigcity Low, ~24 men) The camera films live fights only. New lua/tw/sv_battlecam_clash.lua: every living man is ... (L385)
- [ ] CL1 (2026-12-10, owner: a universal counter loop; every side reads every other side's vehicles and tactics, the player is one more participant; real ACF penetration decides; "upgun" when countered) ... (L411)
- [ ] WP3 (2026-12-09) Director balance events and tw_director_power removed (live, no errors); watched ground weighs more (TW.Attention in sv_warplan/sv_intel). War plan counts ground now: only "rush" ... (L429)
- [~] CA1 (2026-12-08 22:25 UTC) Combined arms, rebel HL2 kit, rippling orders. New: sv_ripple.lua (reaction delays, spacing), sv_combined.lua (barrage H-hour, escorts ahead near known infantry, AT ambush ... (L458)
- [~] VE1 (2026-12-08) Vehicles sat and watched, drove up to ones they could not hurt, and shot at nothing. Not committed. Measured (`tw_live_aim`, 6 vehicles, 150 s): silent mostly while holding or ... (L482)
- [~] VE2 (2026-12-08) Stagnant war: a vehicle's own move (engage, back-off, sidestep) was never undone, because the general sends an order once. Fixed: the move keeps the war's order and returns to it. ... (L535)
- [~] VN1 (2026-12-08, gm_genesis live) Vehicles could not move between levels. Not committed (shared tree). Causes and fixes: (a) lane clearance used a level box 28 u over the ground, so ramps closed to ... (L539)
- [~] VG1 (2026-12-08) General vehicle generator, 17 kinds, blueprint scores, search (dev/docs/GENERATOR.md). Layout now follows weighted reasons (allround, ambush, see, shield, mud, march, mines; ... (L581)
- [~] DR1 (2026-12-08 13:30 UTC) Choreographed chaos and horror (owner: "professionally choreographed chaos ... tension, drama and the horror ... this war is scary"). New: sv_drama.lua (tw_drama, seen ... (L595)
- [~] DR4 (2026-12-10) Owner: "the dramatic deaths are cool but at the end the infantry get flung away", "still slowly moving corpses or appearing ones from underground". Likely cause: the death ragdoll ... (L623)
- [~] DR3 (2026-12-08) The battle cam directs the war, sv_stage_watch.lua (TW.Attention). Owner: "have the battle cam BE the director ... the entire map happens in ripples around the battle cam", and "i ... (L628)
- [~] DR2 (2026-12-08) Owner: "i see alot of soldiers just, appear, inline with the scene. i want dramatic scenes and big set pieces but they need to be build manually then executed perfectly". Supersedes ... (L636)
- [~] C1 (2026-12-08 07:40 UTC) Tanks drove through each other (owner). Cause: armour is parented (no VPhysics), wheels are world-only, so only the thin floor plates met; ACF's own repulsion ... (L680)
- [~] S1 (2026-12-08 07:40 UTC) Infantry seats (owner: boarding by teleport is distracting). `sv_seats.lua` (prisoner pods on the hull first, else deck seats; troop pods for a dupe: Seats.AddTroops), ... (L693)
- [~] N1 (2026-12-08 06:55 UTC) Commanders (owner: nemesis system). `sh_nemesis.lua` (pure: ranks, scars, grudges, temperaments, lore), `sv_nemesis.lua` (roster in data/tw_bases/nemesis.json, officers head ... (L755)
- [ ] P14 (2026-12-09, gm_marsh, 126 soldiers; owner: "just do stuff while im ingame") 20 s vprof, focused: frame avg 42.3 ms (profiler on), server 29.1 ms of it over 3 ticks, CViewRender 5.3, particles ... (L773)
- [ ] P15 (2026-12-09 00:13Z) Loaded: TW_WorldGuard takes 1/20 of soldiers each 0.1 s (world_test 21/21), TW_Commander one side per 0.1 s (commander_turn_test 3/3). Reload ok, no errors. NO measurable ... (L774)
- [ ] P16 (2026-12-09 02:55Z, perf/persistence thread PAUSED by the owner: "wait stop thats too much") Left: re-profile after nav's AvoidPenalty change (needs the owner in game, heavy tests finished); ... (L775)
- [ ] P12 (2026-12-08, gm_marsh lag, existing data only) data/tw_live/report.json: tick gaps avg 15 ms (keeps up) but 39 over 50 ms and 3 over 100 ms in a 9 s window, game focused; 126 soldiers (74 ... (L776)
- [ ] P13 (2026-12-08, persistence stage 2) Bodies darken, then fade over 30 s instead of vanishing (cl_drama.lua, chaos's file). Staged in the performance thread's scratch (cl_drama2.lua, body2.lua): ... (L777)
- [ ] P11 (2026-12-08, owner: corpses and wrecks stay and degrade into nothing, visible lasting damage, no lag) Design: dev/docs/PERSISTENCE.md. Stage 1 (cl_scars.lua fade + per-texture rebuild) staged in ... (L778)
- [ ] P10 (2026-12-08, owner: corpses slide, clip into the ground and jiggle) Fixed in cl_drama.lua: a part sunk into terrain was counted as raised and pushed deeper; a creeping body never counted as ... (L779)
- [ ] P9 (2026-12-08) Cost of piled objects, client draw CPU in view (one 8 s phase each, live, baseline 15-16.6 ms): 150 static ClientsideModel crates +0.2 ms; 150 hidden +1.2 (noise); 20 client physics ... (L780)
- [ ] P8 (2026-12-08) Heavier live battle (7 vehicles, ~1080 client ents): p50 25 ms, p99 111, max 240. Server is 65% of frame time at ~9 ms a tick, 2.7 ticks a frame, so slow frames pile ticks up. No ... (L781)
- [~] P7 (2026-12-08) Live frames while playing (fresh game, gm_genesis, focused): p99 231 ms, max 561 before. vprof: soldier Path:Compute 3.1 s of 38 s, peak 208 ms (unreachable goals search the whole ... (L783)
- [~] P6 (2026-12-08) Spawn stalls and 1% lows. Crew pastes cost 20-40 ms inside ACF.ComputeVolumetricMesh (rebuilt per entity; not ours to cache) on <2% of parts. The 242/279 ms pastes spent only 16/5 ms ... (L784)
- [~] P5 (2026-12-08) Slow airfield view (gm_genesis). Idle PC: 18-23 ms a frame, not 45 (test suites loaded the machine). cl_nemesis Cloth() made ~230 KB of Vectors a draw; now scalar math (same 22400 ... (L785)
- [~] P4 (2026-12-08) Owner: speed shortcuts are visible. Fixed: battle cam view counts as seen (TW.CamSees: soldier animation, nudges, teleports, vehicle lifts, far-fight markers), a navmesh with no ... (L786)
- [~] P3 (2026-12-08 07:15 UTC) Frame rate and stall. Job budget now follows the listen host's frame time (tw_frame_ms, 2 ms at 60 fps down to 0.4 ms). Live after it: frames 15-25 ms, 62 soldiers, 2 ... (L787)
- [~] P2 (2026-12-08 07:00 UTC) Long ticks on gm_marsh. Fixed: a save of the loader re-ran all of TW in the live game (it now includes and sends only new files, 13 ms; dev/tests/loader_test.lua). Measured, ... (L788)
- [~] P1 (2026-12-08 06:25 UTC) Performance (owner: smooth framerate, share the machine). Method: `vprof_on` / `vprof_generate_report_hierarchy` from Lua works on the listen server (it accumulates across ... (L789)
- [~] X1 (2026-12-08 05:50 UTC) Supply rework (owner): resource zones made physical. `lua/tw/sv_extract.lua`: each sv_expand site gets a kind from its ground (building -> scrap yard, hill -> quarry, else ... (L800)
- [~] F1 (2026-12-08 04:45) Forts with reasons: lua/tw/sv_fort_why.lua (TW.FortWhy) scores frontier cells by enemy sightings (Intel threats), the side's loss field, a neck test (Sectors.Ring), the HQ-to-HQ ... (L817)
- [~] R3 (2026-12-07 20:55) Street probe `tw_live_report streets` (lua/tw/dev/probe_streets.lua, registered in sv_live.lua) and audit `streets=` lens; synthetic file matches hand arithmetic. Not run live ... (L879)
- [ ] R4 (2026-12-07 21:05) Nose-heavy tanks: cause not found yet. Disproved: missing powerpack mass. Real kg per in-game kW (Leopard 2 6120 kg / 1100 kW, M1 3855 kg / 1120 kW) less ACF engine + gearbox ... (L881)
- [~] R9 (2026-12-08 06:30) Corners: the audit's pivot-circle rule closed 26% of rp_salla's corners to a 6.9 m hull, asking for more than physics does. Now the rigid rectangle round a corner ... (L921)
- [~] R12 (2026-12-08) Rounds, secondaries, gun clipping, part overlap (owner reports). Headless 24345/1 (the R11 turret check). Rounds from the target (sv_rounds*, dev/tools/rounds.lua); 7.62 coax on ... (L938)
- [ ] R14 (2026-12-08, owner) general vehicle generator rebuild, replacing TW.Concept: any vehicle type from requirements + a designer's doctrine; generic functional blocks; drawn SIDE VIEW FIRST then ... (L944)
- [ ] R13 (2026-12-08, owner: "fake combine vehicles flying around ... want them REAL") sv_air.lua/cl_air.lua are client-side models only. Replace with generated aircraft: ACF Aircraft baseplate, ACF gun, ... (L965)
- [~] V1 (2026-12-07 19:15) Visible prototype 1, colonies lived in: `lua/tw/cl_structure_life.lua` (window glow, lamp, smoke or beam beacon from K.STYLES Life), tw_structure always transmitted. Live: ... (L968)
- [~] V3 (2026-12-07 19:19) Construction with a cause: ghost hologram removed from tw_structure; unfinished buildings get a scaffold of posts and rails and a material pile (cl_structure_life.lua). ... (L977)
- [~] V6 (2026-12-08 04:40 UTC) Generated colony buildings, camp -> outpost -> base (owner via coordinator: generated "like the vehicle generator", start as field camps, grow permanent; anything physically ... (L981)
- [~] V5 (2026-12-07 19:42) **Owner 19:31: looks first, everything ("all hud elements and menu", buildings, forts, generated vehicles, requisition recolor missing parented props). Owner 19:39: "i want a ... (L1081)
- [~] V4 (2026-12-07 19:24) Forts built by someone: a piece goes up only at the first free slot with a crew member within BUILD_REACH on its floor (F.Builder), rises over 6 s (was 2) to hammer blows ... (L1225)
- [~] W0 (2026-12-07 16:50) Prototype wave 0. Done: `lua/tw/sh_contracts.lua`, `dev/tests/contracts_test.lua` (28 passed), layers.py, `dev/lanes/README.md`. Left, needs a shell on his PC: loader line ... (L1233)
- [ ] F5-3 `TW.Apply.Scarred` counts only scars laid: TW.Memory.Scar returns whether it laid one. Check: apply_test.lua. (L1287)
- [ ] F5-4 Load `sv_live_truth.lua` and `sv_live_sees.lua` through the loader (DevServer in lua/autorun/tw_total_warfare.lua), not only by `tw_live_reload`. Check: both commands exist after a map load. (L1288)
- [ ] F5-5 Players B staged: `tw_arena combine 6 rebels 6 6000` with him facing the far side, `tw_live_sees look` every 3 s while fighters cross into view. Check: FrozenWhileOnScreen stays 0, or the lag is ... (L1290)
- [ ] F5-7 Vehicles' detail onto `R.IsBody` instead of `TW.HumanSees` (one sight rule for soldiers and vehicles). (L1294)
- [~] F6-6 (code and know_test done 2026-12-07; the live half needs him alive and fighting) Minds: "they search where he was". Smallest form: a side he is hostile to (TW_Aggro) gets him in its Known as an ... (L1338)
- [~] F6-7 (2026-12-07 19:30: Players B and Cost done (F6-4, F5-8); Minds left: asked in game chat at 19:27 ("pick ONE side, shoot a few, hide, type hid"); no answer in 4 min, his view showed him building ... (L1341)
- [ ] F7-1 (level 7, headless) History: a soldier killed by a player is a chronicle entry naming him at the place (sv_memory.lua Record; sh_memory.lua CleanEntry and Line), test first in memory_test.lua. ... (L1349)
- [~] F6-7 Minds result (2026-12-07 19:33, rp_salla): he shot Rebels (Hostile Rebels 56), hid, typed hid; Rebels' Known "player 2" stayed at T 387 (old) and their nearest squads retreated 3.2-3.7 km off. ... (L1352)
- [~] F7-2 result (2026-12-07 19:38, rp_salla): he killed one soldier (T 720), went ~4 km away (fell under the map), came back to 2694 u. Reference: the kept scar nearest his kill, (3992, 14019, 555), ... (L1366)
- [ ] F7-2 (level 7, owner present) Live: he kills a soldier, walks away and back; glance `cam` on the place before and after, `state` lists the scar; `tw_live_know` shows him under the side. With F6-7 in ... (L1389)
- [ ] V1 Reading, pure: `lua/tw/sv_reading.lua` sorts ground into what it is good for (interior, roof, street, open, choke, edge, wall) from injected ground and trace queries. Check: ... (L1414)
- [ ] V2 Reading, used: a side that the story calls native founds its settlement in or against the map's own buildings; only a map with none gets built structures. Check: headless placer test; on ... (L1518)
- [ ] V3 Story, pure: a premise from seed and reading (each force's origin and purpose). Check: test, same seed and map give the same premise. (L1521)
- [ ] V4 Story, past: the coarse run of the premise and its marks stamped through the existing memory and ruins. (L1523)
- [ ] V5 Souls: a persisted record (name, nature, deeds) for generals, squad leaders and aces; chronicle lines name them; a soul's death ends its life, not its record. Check: persist test, a soul returns ... (L1524)
- [ ] V6 Buildings: `dev/PLAN_HL2.md` A1 to A7 and G1 (prop modules drawn by the client, lights). (L1526)
- [ ] V7 Voices: `dev/PLAN_HL2.md` C1 and D6 (every line and squad decision is spoken with a stock sound). (L1527)
- [ ] V8 ACF: `dev/PLAN_ACF.md` steps 1 to 7. (L1528)
- [ ] V9 Squads, HUD, menu, machines, air: `dev/PLAN_HL2.md` D1 to D5, B1 to B4, E1 to E3, G2, F. (L1529)
- [ ] 2n Gate: `python dev/tools/swarm.py --maps gm_construct,gm_flatgrass --duration 600 --colony --tag colony_gate`; `analyze.py` gains a colony section (structures by stage over time, roads, unconnected ... (L1870)
- [ ] C0 **[H]** Rename `lua/tw/sv_structure.lua` -> `sh_structure.lua` and `lua/tw/sv_kits.lua` -> `sh_kits.lua` (they load on both sides now). Only when no other chat has them open (ask the owner). Order ... (L1958)
- [ ] C1b A structure shows as `'error'` in hover HUDs (the entity has no model). Give it a harmless model path or a `PrintName`-based name the HUDs read; check: screenshot of the hover text. (L1987)
- [ ] C2 Rubber-band check, real prediction: `python dev/tools/live.py start --dedicated --map gm_construct`, `tw_colony 1`, wait for a done building, then walk into a wall from the client for 3 s (a dev ... (L1989)
- [ ] C3 Roads drawn. Server: `TW.Net.Colony` (new name in `sh_config.lua` TW.Net) carries each settlement's roads (`s.Roads` points, Break flags), sent when `C.AddRoad` stores points (coalesced, at most 1 ... (L1994)
- [ ] C4 Settlement label: the settlement's name, people / beds and why (s.Why) over its HQ within 1500 u, from the C3 snapshot (add the three fields). Check: screenshot; strings bounded to 64 characters ... (L2000)
- [ ] C5 Frame cost: `tw_live_cl_fps` with tw_colony 0 vs 1 on gm_construct after 10 minutes (several settlements), three 20 s windows each. Pass: under 3 % frame time difference; record the numbers in ... (L2002)
- [ ] C6 (waits for the owner's scope answer) Ruins and place markers as client models drawn from the Memory snapshot instead of server props (`sv_memory_ruins.lua`, `sv_memory.lua` SpawnMark): they block ... (L2004)
- [ ] C7 (waits for the owner's scope answer) War map forts and mines from a snapshot, not `ents.FindByModel` (`cl_warmap.lua`). (L2006)
- [ ] Redesign plan `dev/docs/REDESIGN.md` (row 805): phases 0-6; phase 1 done (rows 804, 801, 822, 825, 821, 828); phase 2 done headless (rows 831, 832: events, expand, assault, comeback, drop, doctrine ... (L2026)
- [ ] Ways quality (rows 811, 812, 817): NoRoute 43 -> 13 per 60 s run; routes asked halved and Abandoned 85 % -> 73 % (row 817). Open: the remaining abandons are mostly < 500 u near arrival (the formation ... (L2030)
- [ ] Vehicle generator version 2 (row 837): `dev/docs/VEHICLE_GEN_2.md`, approved by the owner 2026-12-02 with decisions D1-D6. Phase 0 (measure) done. Phase 1 (competence, tank first) started on the ... (L2041)

- PERF (2026-12-06, overseer, gm_genesis): one Lua collector step takes 44 ms (of a 178 ms cycle) and lands in
  whatever runs: the server's TickPeakMs of 33-68 ms when idle. No table over 135507 entries exists (bigtables.json),
  so it is likely the atomic step. Next: time the cycle's phases (the last step before `collectgarbage("step")`
  returns true is the atomic one), count weak tables (`__mode`) and their sizes, and compare with TW not loaded.
  Fewer allocations make it rarer: the reading's dev Ctx went from ~1.3 KB to 384 B a query.

## Known defects

- Styled vehicles (`sv_style.lua`, `Chassis.RunningGear`): the hull reaches 1.18 inches into the track belt on all six
  classes. `track_clip_test` fails on it (six checks) and stays red until the hull or the track moves. Measured 2026-12-23;
  the same number at commit 41610dc, where the test measured a drawn shell that no setting fielded. Not looked at in game.
- Buildings on a slope can hang at a corner; colonies whose base came after the first graph build rely on the 30 s
  `TW_WaysCover` rebuild. More, with their history: `## Known defects` in the full ledger.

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

## Log (latest rows)

| # | Row | Result |
| --- | --- | --- |
| 876 | Questions are kept and wishes are addressed (0.7.5) (`sv_mind` Start, Look, World) | **Measured** offline (gm_marsh, five sides, 7 seeds of 40 min each, seeds not used before), 0.7.4 against this: men moving 29% to 44%; close 39.2% to 43.5% (95% +2.6..+6.0); near 78.2% to 80.0% (-0.3..+3.7, not proven); deaths 426 to 458; mean distance from home 2169 to 2280 u (no real change). Planning 13.5 to 15.7 ms a game second (3 seeds of 16 min), worst slice 1.0 ms. **Root 1:** Look cleared state.Changed and TW_MindAsk even while another squad's decision ran, so 64-70% of questions were lost and 72-80% of standing followed a lost one. **Root 2:** Gen.Wish rows are filed per side, so a squad ordered elsewhere was paid 25-125 points for standing on another group's waiting cell, against about 9 for a stride toward its order. **Done:** AskAt keeps the question, oldest first; a squad with an order reads place value only on its order's cell. A squad escorting a vehicle or a player still reads every row. **Evidence:** mind_test (six squads ask at once: 6 planned, 1 before), place_reader_test; both new checks fail on 0.7.4. **Not verified in game.** **Open:** why soldiers stay near home: a capture order begins 8184 u away, lasts 50 s, brings the squad 1027 u nearer and 5% arrive; retreat orders are as many as capture orders (174 and 180 in 4 wars of 30 min). |
| 877 | Squads get where they are sent (0.7.6) (`sv_ways_follow` W.Follow, `sv_graph` G.Bridges, `sv_ways_path` W.Bridge, `sv_infantry_pieces` Inf.Bridged, `sv_mind` Ahead) | **Measured** offline (gm_marsh, five sides), 0.7.5 against this. Six paired wars of 14 min: far marches that arrive 2.0% to 6.1% (95% +2.0..+6.2), mean distance from home 2273 to 2913 u (+303..+905), beyond 2800 u 26.8% to 40.3%; with the follower fix alone 4.3%, 2633 u, 31.4%. Seven of 40 min, new seeds: near 80.2% to 84.1% (+1.5..+6.5), close 43.4% to 50.6% (+5.2..+9.2), lonely 5.1% to 1.6%; human sides move 42% to 69% of the time; deaths 490 to 705. Zero Lua errors. Path searches 38 to 66 a second, 20 to 52 ms a game second, in slices (3 seeds of 6 min); joining the marsh's pieces took 28 ms. **Root 1:** W.Follow steers up to LOOK_AHEAD steps past the next one but only the next one counted as reached; a man who cut a bend stood on the later step: 27% of the time men with a far order had a goal, under 4% now. **Root 2:** planners bridged short gaps between graph pieces and Ways did not: 88 of 249 far orders went to ground on another piece of Ways, 0 of 190 on the new build (6 wars of 8 min; two more had no floor near). The bridge alone, before the follower fix, helped nothing measurable (arrivals 2.7% to 1.4%). **Evidence:** ways_test (bend, gap, climb, wall, too wide, too high), mind_test (route that starts with a climb): the new checks fail on 0.7.5. All 46 marsh crossings have navmesh near every step; checked strictly under the line, 14 of 49 have it under every step. **Not verified in game**, the crossings above all. **Open:** 9 of the 12 current saved maps reach W.NODES_MAX and most of those are cut into islands no bridge joins (done in 878); garrisons are told to dig while still marching (Inf.Dig); most path searches are the mind looking for ways to cover. |
| 878 | Big maps are one battlefield (0.7.7) (`sv_ways` NODES_MAX, STAND_MAXS, `sv_ways_far` W.Regions, W.Corridor, `sv_ways_path` Search, W.Find, W.Old) | **Measured** offline (no vehicles, no static props; bodies walk on the full map in both versions), 0.7.6 against this, wars of 10 min. Far requests (over 4000 u) routed to within 600 u of the goal: gm_grandurbanjungle 2% to 99% (8 seeds each), gm_genesis 2% to 98%, gm_shorespace 5% to 99% (4 each), gm_marsh 95% to 99% (6 each). Ground covered: jungle 158 to 234 squares, genesis 99 to 138, shorespace 159 to 142 and marsh 166 to 164 (no real change). Deaths a war: jungle 26 to 33 (noise), genesis 35 to 60, shorespace 28 to 42, marsh 144 to 139. Path search, ms a game second: jungle 0.5 to 18, genesis 4 to 26, shorespace 3 to 13, marsh 92 to 17. Zero Lua errors. **Root 1:** the flood stops at NODES_MAX (30000) from about 100 seeds, leaving islands. **Root 2:** the weighted A* reopened finished floors and spent EXPAND_MAX, so a bigger graph alone made long searches fail; jungle found 56% of its long pairs, 99.8% now. **Root 3:** the standing hull was tested 2 u over the ground, so its uphill edge was in the ground on any slope over about 9 degrees: hillsides were missing on every map. With hillsides on it all four of jungle's bases can walk to each other; on the flat-only map only two could. **Done:** cap 200000 (largest measured 136761 floors, about 70 MB), hull tested from a step up, each floor searched once, routes planned over regions of 8x8 columns, cache version 3 (a version 2 copy serves while the map is flooded again). **Evidence:** ways_test (long routes against a plain walk, no floor searched twice, a built-over plan, old copy, 35 degree slope): each check fails on a copy with its fix taken out. Offline floods give back 98.7 to 100% of the floors the game saved on 8 maps. Full suite 25524 passed, the 144 known failures. **Not verified in game**, build time above all: 30000 floors took 13 to 60 s in game logs, so expect several times that once for each big map. **Open:** nothing new (garrisons that dig while marching: done in 879). |
| 879 | A garrison walks to its post before it digs (0.7.8) (`sv_infantry` Inf.DigReach) | **Measured** offline (gm_marsh, five sides, no vehicles), 0.7.7 against this, 6 seeds of 10 min each: garrison dig orders taken over 1200 u from the post 45 of 138 to 0 of 85; pieces standing at the end 41.5 to 46.0; deaths 138 to 123 a war (chance). No effect on the war is claimed. **Root:** DIG_NEAR was measured from where the squad stood, not from the place it holds, so a marching squad passing its own side's works took the dig job and lost its order. **Done:** a HOLD_DIG squad takes a job only within DIG_NEAR of its order's place. Patrols, raids and parked escorts dig as before. **Evidence:** escort_leash_test (on the way, and there); the first fails on 0.7.7. That test skipped its dig half when run alone; it loads sv_fort_why itself now. **Not verified in game.** |
| 880 | Ordinary GMod look (0.7.9): nothing in the context menu, the tool-panel menu in stock Derma controls, no screen HUD, world text in smaller Tahoma (`cl_menu`, `cl_hud`, `cl_holo`, `cl_battlecam_screen`, `cl_memory`, `sv_net`, `sh_config`, `cl_holo_notice` removed) | **Owner asked** 2026-12-23. **Judgement call**: world font sizes (36/22/18) have no source. **Tested** offline; not yet seen in game. Left: `cl_menu_kit/war/settings/systems.lua` (the old window, unreachable since the tool-panel menu) are still loaded. |
| 881 | Smaller (0.8.0) (`sv_foundry` Foundry.Makers, `lua/tw/dev/sv_foundry_v2`, `sv_builder`, `sv_kit`, docs) | **Owner:** "scrap most docs that arent directly being used ... getting the mod nice and small. using composition instead of inheritance! ... should be removing lines not adding". `lua/tw` 69,480 -> 56,141 lines, 282 -> 241 files; docs, reports and this ledger cut to what a tool, a rule file or live code uses. Everything removed is at commit 41610dc. Not yet seen in game. |
| 882 | Signals are rows, and the mind weighs them (0.9.0) (`sv_signal` S.Kind, S.Value, S.Pulls; `sv_senses`; `sv_mind` Acts; `sv_sectors` Called) | **Owner:** "find something equally as long or not much longer that does what we want and more! how much can we make with the shape". `lua/tw` 56,141 -> 56,318 lines. **Measured** offline (`mind_test`): a grenade at three men's feet leaves the nearest over 250 u off after 2.5 s; a man at 40 health walks 510 u to a kit and has 65; a vehicle 700 u off leaves a rifleman 1,585 u and a launcher man 479 u from it. Cost: 0.0003 ms an act weighed, 0.058 ms a gunshot kept (one per side, patch and 3 s). The worths are guesses. Not yet seen in game. |
| 883 | Vehicles and generals feel signals (0.10.0) (`sv_field` F.Tolls, F.Toll; `sv_signal` Toll, S.Tolls, S.Pulls; `sv_senses` launch, mine, launcher; `sv_general_think` PhaseReserve) | **Owner:** "awesome look for more". `lua/tw` 56,318 -> 56,387 lines. **Measured** offline: ground cost of a route step 432 -> 211 ns, same sum to 1e-9 over 3,000 points (`loss_field_test`); both searches drive round paid ground (`vnav_test`, `run_tests`); reserve, launcher, mines, hurt player in `run_tests` and `mind_test`. Still unused: `sv_abstract.lua` (`Abstract.Resolve` has no caller; BUILD_PLAN.md keeps it for the forecast step). The numbers are guesses. Not yet seen in game. |
| 884 | A general who rehearses attacks with `Abstract.Resolve`: tried, not shipped | **Owner:** "i dont want it to be a staple feature but it can be a level to the general's intelligence". Units against believed contacts, far ones arriving later, effectiveness from `Gen.Eff`; one rehearsing general against a plain one in `dev/tests/general_sim.lua`, 20 min wars, sides swapped, fresh learners. **Measured** (exchange of the rehearsing side; control 1.00): launch only when the rehearsal wins 1.00 (600 wars), as a veto 0.99 (600), deciding the retreat 0.93 (192, worse), choosing the target 1.01 (75), weighing purchases 0.98 (147) and with a stronger say 1.02 (169). As a forecast it ties the formula: telling taken from failed 0.747 against 0.752 over 1,074 attacks. **Limit:** the sim sees only large differences: a general with plainly bad habits (attacks at 0.8 strength, retreats at 0.3, no scout, no wedge) scores 0.92 and holds as much ground. A sharper offline war is needed before any general feature can be called smarter. |
| 885 | The same war from less code (0.11.0) (`sh_common.lua`: TW.Every, Least, NearestEnemyBase, SaveFile, LoadFile, Finite, Ask) | **Owner:** "continue generalizing and condensing". `lua/tw` 56,387 to 55,945 lines. 50 clocks, about 30 pick-the-best loops, the save files, 13 number checks and 8 player commands now share one function each. Loops that run every frame per soldier or vehicle were left as they are. Functions with no caller are gone (`Unit:Tactic` and its word list, `Air.Patrol`, `W.Busiest`, `F.CoverModel`, `S.HeldAll`, `T.Separated`, `Plates.Outlined`); `Ar.Legal`, `Plates.OpenEdges` and `Driver.Layups` moved to the tests and tools that use them. **Checked:** full suite 24,959 passed, 7 failed (all known: pack dupes, hull / belt); 64 vehicles identical; net smoke 51. Not seen in game. **Left:** `sv_abstract.lua` has no caller in the mod (row 884). |
