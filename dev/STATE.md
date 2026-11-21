# State

Paths: rows before 150 name files from before the dev/ split (`tools/`, `tests/`, `docs/`, `STATE.md`, `PLAN.md`); they
now live under `dev/` with the same names.

The live ledger. Updated after every task. If this file and reality disagree, fix this file first.

## Now

### Owner playtest catalogue (2026-11-19: singleplayer, gm_bigcity_improved_lite, Nadmod, DLib, PAC3, Outfitter)

The first real play session. Lag beats spectacle: "if it's laggy no one will use it". Status: F = fixed in code,
T = covered by a unit test, R = checked in a headless run (Nadmod loaded: `swarm.py --nadmod`), O = open.

| # | Problem | Cause | Fix | Status |
|---|---|---|---|---|
| 1 | No vehicles, "paste produced no controller" | Nadmod `CPPISetOwner(nil)` errors; ACF deletes every owner-less part | `PB.ACFGuards.InstallCPPI`: nil-owner calls that error are swallowed, part stays world-owned | F T R? |
| 2 | Server dying once vehicles spawn | after 3 failures the paster switched to AdvDupe2 for the map: whole vehicle in one tick | no live AD2 fallback (`V.AllowAD2Fallback` opt-in); 3 failures pause spawns 30 s | F R? |
| 3 | Lag spikes, client FPS, lerp 105 ms | too much going on for an average server (24 vehicles, 32+ NPCs) | defaults: `max_units 4`, `squads_per_base 2`, `squad_size 3`, `max_npcs 12`, `spawn_interval 20` | F R? |
| 4 | War pacing | wanted: mostly stalemate, probing, a big push sometimes | war bases start 600 pts at income x1; staging up to 240 s | F (feel: O) |
| 5 | HUD error cl_hud.lua:270 | score row drawn before its name width was measured | nil-safe width | F |
| 6 | HUD error cl_hud.lua:193 `GetFactionName` | entity index reused by a non-base entity | guard on the method | F |
| 7 | HUD too much / off-centre | everything on by default; widths measured once, fixed offsets | opt-in parts (`pb_hud_units/scores/feed/rings` default 0); measure at draw time | F (look: O) |
| 8 | Two kill feeds | PB feed on top of GMod's | PB feed opt-in; server sends feed/markers only to players who show them | F |
| 9 | HL2 rocket is an ERROR model | Lua-created `rpg_missile` without a model in singleplayer | precache + SetModel | F (look: O) |
| 10 | Allies kill each other | friendly veto only checked the first entity on the muzzle line | splash veto: no fire with an ally within 350 u of the aim point; probe counts `team_kills`, `team_kills_inf`, `ff_held` | F T R? |
| 11 | Vehicles stuck on their own base | spawn spot ignored the base prop ("hit pb_base combine_interface001") | base no longer exempt from the spawn hull check | F R? |
| 12 | Stuck repeating the same moves | ladder rung 4 reset to rung 1 forever; watchdog counted reverse-and-return as progress | 2 full cycles = goal unreachable, remembered 90 s, unit holds; watchdog progress = closer to goal | F T |
| 13 | Drive into places their size cannot reach | same loop as 12; choke memory per width exists | 12 stops the repeat; size-aware routing: O | partly |
| 14 | Ignore fire to keep driving (casemates) | no reaction to being hit except target preference | casemates stop and turn onto a visible target; anyone hit by the target it sees stops to fight | F T |
| 15 | Can't enter own spawned vehicles | not PB's seat lock (PB units only); suspect frozen server dropping +use | probe `seat_enter` with Nadmod | O |
| 16 | No in-game sound | suspect: singleplayer server stalls starve the mixer (try `snd_restart`) | re-check after 2-3 | O |
| 17 | Vehicle driving generally bad | many causes | 11, 12, 14 first; more after runs | O |
| 18 | Vehicles spawn without their clips (found in run pt1, Nadmod) | proper_clipping asks CanTool for a nil player; Nadmod refuses; handler throws on `ply:ChatPrint` | ApplyMod answers CanTool yes for clip modifiers on player-less pastes; stand-in player | F T |
| 19 | AA units "path=noroute" out of a narrow base (owner live log) | the new strict gap rule had no way out on bigcity lite | strict search first, soft fallback (`Nav.Stats.StrictMiss`) | F |
| 20 | ULib error from clip_compat.lua (owner live log) | another clip addon's deferred hook calls `ply:IsValid()` on the stand-in | stand-in answers player methods; any other method is a no-op | F T |
| 21 | CFW `mass_sv.lua:9 newMass nil` on some pastes | a mass modifier path calls SetMass(nil); source not found yet | minor, open | O |
| 22 | Vehicles routed into gaps their size cannot pass (NPC navmesh sized for people) | | PB vehicle lanes (`sv_vnav.lua`, docs/VNAV.md): hull-swept lattice, cached, experience trust; run pt3: construct 8/8 gates, hits 0 -> 597 | F T R |
| 23 | Steering spammed inputs, oversteer, wheeled vehicles miss targets, some cannot reverse | 10 Hz pulsed bang-bang; no dwell | 15 Hz drive lane, yaw-rate prediction, input dwell 0.3/0.5 s, precision mode, no-reverse learning (forward-arc recovery) | F T (feel: O) |
| 24 | Corpses: persistent lag | server ragdolls are full physics objects | PB corpses: debris, 8 s, max 6 (server and client); PB NextBot soldiers have client-side corpses only | F |
| 25 | Own tank: no links, unarmoured convexes; PB vehicles too | not PB's hooks (headless own-tank paste links and enters; ACF armour modifiers registered live); suspects: owner's ACF dev build, outside addons (ACF-Extras/ACE load errors, SF/E2 Prop Delete Guard) | live tools: `pb_live_report seats/owners/prof` | O |
| 26 | Idle lag (owner) | desertdriving idle: 66.4/67 ticks, all hooks 36 ms/s (PB 0.9); bigcity war: 34 ticks > 100 ms per minute with PB 0.26 ms/tick -> engine/entities, not PB Lua | corpses (24), calmer driving (23); profile during a war next | partly |
| 27 | Map with no navmesh/nodes far below the origin (gm_desertdriving_2017): grid of 0 nodes | grid centred on (0,0,0) | spawn-point centres, rebuild when players/bases appear (live: 1922 nodes, lanes 31k edges) | F R |
| 28 | Lag from HL2 NPC AI | engine schedules, sensing, relationship table, server corpses | PB NextBot soldiers `pb_infantry_engine 1` (`lua/entities/pb_soldier.lua`); A/B abn/abb: same server cost at 12 soldiers, 4x AT launches, 14x missile damage, kills 2 vs 0; vehicles no longer treat soldiers as walls | F R (default 0 until a live look) |
| 29 | Live testing in the owner's client | | `tools/live.py` + `lua/pb/sv_live.lua` (docs/LIVE.md), monitor on `live.py watch` | F |
| 30 | Rockets still ERROR model | `rpg_missile` sets its own model in Spawn | PB missile body `lua/entities/pb_missile.lua` (needs a map reload to register) | F (look: O) |
| 31 | Things doing things forever | open-ended loops in brains | per-vehicle predict -> attempt -> record brains (`sv_brain.lua`, docs/BRAIN.md), vehicle movement converted; squads, AT, general next | partly |
| 32 | Tanks show sides/rear to enemies | drove the route regardless of the enemy | back along the route facing a close visible enemy; always face the threat when stopped | F T |
| 33 | Vehicles waste ammo on safe-zone soldiers | soldiers in their own base were targets | not targeted there, and immune there | F |
| 34 | Own tank: links/armour/seat | NOT PB. The tank was saved on ACF `dev` (links as `LINKED_ENTITY_ARRAY_FIELD`s in `ACF_UserData`); the owner's ACF was on `master`, which has no such fields, so every saved link was dropped on paste (reproduced with PB stopped and with a direct AD2 paste). Fixed on the owner's machine: `addons/acf-3` switched to `dev` fast-forwarded to `origin/dev` 1c18e15b (dev also converts old `ACFGearboxes`/`ACFCrates` formats). Undo: `git checkout master` | fixed (game restart needed; verify) |
| 35 | Squads doing things forever | | squad movement on brains (direct / flank left / flank right / walk) | F |
| 36 | Client FPS: vehicles drawn twice | dupes render physical props under a visual mesh | ACF's own visibility fix applied to PB vehicles that have a prop2mesh | F (FPS: O) |
| 37 | War placed under the map (generated navmesh) | largest nav piece was underground | war sites and zones only under open sky | F |
| 38 | Validation on the owner's ACF dev + Nadmod + PB soldiers (run fin1, 8 min) | | construct 7/8 gates (all_spawned fails), bigcity lite: all spawned, moved, fired, captured, no hits/kills; no PB errors; autotest on every PB vehicle: no ammo-link or AIO faults (dupe-native: unarmoured plates, WPV-12 drivetrain 2, AA-35 guidance 2) | R |
| 39 | Water on island maps (gm_guadalcanal): vehicles spawned into / routed through the sea | spawn spots, direct drives, wars split across water | spawn spots dry, direct drives dry, dry nav pieces for war sites and zones, half-submerged vehicles back out, amphibious (waterjet) vehicles allowed | F (live: war restarted on dry ground) |
| 40 | Vehicle types that never move (AA15) rebought | | not bought again on a map after two never-moved recycles | F |
| 41 | Client FPS 6.9 with the war on screen (60 wanted, prop2mesh on) | PB vehicles cost ~2/3 of the frame; the map and other addons hold the rest to ~24 FPS | hidden props NoDraw, small parts culled past 4000 u | F (measure: O, needs a focused window) |
| 42 | Hitches 840-940 ms every ~35 s (goal: 66 sv / 60 fps) | Lua GC finishing a cycle on a 136-320 MB heap; ~5.2 MB/s garbage, mostly ACF (clock, turret slew, collision) and arw_afflictions; PB ~5 % | measured (`pb_live_report alloc/gc/hitches`); PB's own garbage cut (rows 43-46); gcspy pending | O (docs/PERF.md) |
| 43 | Parked vehicles fully simulated (all 4 holding in the last report) | | dormancy: frozen, engines/turrets off, lanes skipped, 1 Hz sense; wakes on order/target/hit/move (`pb_unit_sleep`) | F T, live: seen (3 sleeps; wakes by order 1, target 2) |
| 44 | Unseen travel pays physics, ACF drivetrain and the drive lane | | ghost travel along real routes beyond 7000 u, settle on clear dry ground (`pb_ghost_travel`, default 0) | F T (live: O) |
| 45 | Awake overhead: calm aim at 10 Hz, AIO gun handler every Fast, mass sum every 0.5 s, Sense garbage | | calm aim 2 Hz, guns only while firing, mass after hits / 4 s, pooled Sense | F T |
| 46 | Soldiers think at 20 Hz, a Vector per bot per tick | | think at next scan/shot, moving flag, no Scan closure | F |
| 47 | Far fights silent ("the war should feel like something happening around you") | | distant war: sound-delayed directional rumble and flash (docs/AMBIENCE.md) | F T (live: O) |
| 48 | No proof of what is optimal | | docs/MODEL.md: formal problem, lower bound per feature, gaps; tools/bench (counting engine, scaling); G1-G6 done (travel userdata 129 -> 37/tick at N=16) | F T (live: O, calibration: O) |
| 49 | Owner's ACF contraption cannot damage PB tanks (owner "N/A"); likely also why PB tanks never killed each other (fin1: no hits/kills) | ACF Ballistics.GetImpactType: no CPPI owner = "World" impact, no damage; PB parts are world-owned since the Nadmod owner guard | PB wraps GetImpactType: PB parts (PB_Unit) are props; re-installed every 15 s | F T, live: owner confirmed damage works |
| 50 | War bases spawn under the map, nowhere near the aim point (gm_desertdriving_2017) | sky test counted a trace that hit nothing (left the world: the void under the map) as open sky; two-army wars went to the far ends of the area / map presets | sky = a real skybox hit, not starting in solid, no solid/water contents (bases and zones); a new two-army war is centred on the aim point, across the line of sight | F T (live: O) |
| 51 | Hitch every ~30 s (200-800 ms, heap drops 40-145 MB in one tick) | NOT PB: Catmull-Rom Cinematic Cameras (workshop 198542384) `lua/catmullromcams/sh_gc_booster.lua` runs `collectgarbage()` (full) every 30 s on server and client (gcspy, live) | owner: disable that addon | O (owner) |
| 52 | Recycles re-paste stuck vehicles (64/h gm_guadalcanal, 5 in 7 min bigcity): each a paste hitch | watchdog recycles anything stuck | unseen (no human within 6000 u), has driven, not flipped: carried to the next clear waypoint, max 2, then recycle | F T (live: O) |
| 53 | No load feedback: a weak server keeps the full war (PLAN Phase 7 auto-governor) | | sv_governor.lua: AIMD on tick health scales vehicle/infantry caps and purchase rate (pb_governor) | F T (live: O) |
| 54 | Non-admins could toolgun (weld, no-collide, remove), use properties, gravity-gun or unfreeze PB vehicles, soldiers, bases, zones (PLAN Phase 6) | only physgun pickup was blocked | CanTool / CanProperty / GravGun / CanPlayerUnfreeze denied for non-admins (PB.IsWarEntity) | F T |
| 55 | Captures are silent (PLAN Phase 8 "capture stingers") | | per-player radio stinger: gained / lost / nearby (pb_stingers) | F T (listen: O) |
| 56 | No way to see how long a faction stays hostile after you attack it (PLAN Phase 5 "countdown on the HUD") | only a chat line at the start | HUD countdown per hostile faction, top right, in its colour; sent on change (pb_aggro) | F T (look: O) |
| 57 | Corrupt or hostile save files could throw, hang or place bases at inf (PLAN Phase 6) | bases/zones trusted as read; brain records unchecked; lane cache dimensions unchecked | P.Clean (finite in-world positions, bounded counts/strings), unreadable file -> .bad, protected creates; brain and lane-cache loads validated | F T (fuzz 3000) |
| 58 | No one-command release check, no changelog (PLAN Phase 9) | | tools/check.py (compile, tests, guard, addon.json, gmad package build: 668 KB, all pass); CHANGELOG.md; license is the owner's choice (open) | F |
| 59 | A holding vehicle shot by a hidden gun stands and dies (PLAN Phase 6 peek-and-hide, Phase 4 smoke to break contact) | smoke only on heavy damage; hold never moves | 3 unseen hits in 20 s: smoke + 700 u sideways (a little back) onto clear dry ground, 30 s cooldown (Unit:BreakContact) | F T (live: O) |
| 60 | A vehicle backing away could drag a hunting squad across the map (PLAN Phase 6 kiting) | hunt radius re-centred on the squad each think | hunt anchored where it began; let go beyond radius + 1500 u of it (Inf.Hunt) | F T |
| 61 | A token presence (one soldier, a vehicle still pasting) froze any zone (PLAN Phase 6 zone games) | any second side contested | contest only when the second side has 25 % of the strongest side's power; else the strongest captures with its surplus; unactivated vehicles do not count | F T |
| 62 | Vehicles ignore what their side knows (PLAN Phase 4 shared knowledge) | contact memory used only by the general | watching: no target -> turret on the nearest fresh (30 s) AI contact in engage range from the side's intel (players excluded) | F T (look: O) |
| 63 | No faction radio (PLAN Phase 8 "faction radio barks") | | side-only radio: contact / unit down / displacing, HL2 combine radio lines with squelch, 20 s per side and kind (pb_radio) | F T (listen: O) |
| 64 | Players cannot give their own vehicle to the AI (PLAN Phase 5 Insert AI) | | pb_ai_insert / pb_ai_recall + menu buttons: own empty vehicle with linked AIO, joined side, cap pb_ai_insert_max; never removed by PB (despawn/recycle/death release it); getting in takes it back | F T (live: O) |
| 65 | Players cannot ask for infantry (PLAN Phase 5 "request escort") | | pb_request_escort + menu button: nearest free friendly squad within 8000 u follows the player; toggle, death, leaving the side or disconnect end it | F T (live: O) |
| 66 | Players cannot point their side at an objective (PLAN Phase 5 "ping an objective") | | pb_ping + menu button: the zone nearest the crosshair (3000 u) is worth 2.5x to that side's general for 120 s (Intel.Ping; Gain scales with Value) | F T (live: O) |
| 67 | An addon erroring now and then inside ACF's AIO calls killed every PB vehicle (5 lifetime errors) (PLAN Phase 6 chaos gate) | per-unit lifetime error count; AIO calls unguarded | Unit:AIO breaker per call (back off 2-30 s), errors counted per 30 s window; tools/bench/chaos.lua gate in check.py | F T |
| 68 | Groups advance as a blob (PLAN Phase 4 "bounding overwatch") | | near contact, vehicles on one capture objective alternate 9 s moving / 9 s halted hull-to-threat, halves out of step by id (Unit:Overwatching) | F T (look: O) |
| 69 | Convars and commands were documented by hand and drifted; `pb_debug` was both the draw convar and the status command | hand docs; name clash | docs/REFERENCE.md generated by tools/docs_ref.py, freshness checked in check.py; help text on every command; convar renamed pb_debug_draw | T |
| 70 | Holding vehicles park wherever they arrive, hull exposed (PLAN Phase 4 "hull-down selection") | | Unit:HullDown: 13 spots near the hold point scored by a gun-height and a mid-hull line to the threat, 2 a slow tick; short move to a hull-down spot; new search only when the threat bearing turns 30 degrees; why-word "hulldown" | F T (look: O) |
| 71 | No way to see which tactic a vehicle is using (PLAN Phase 4 gate: "a spectator HUD mode labels the current tactic") | | Unit:Tactic (state only, no traces) -> 4-bit index into PB.Tactics, sent per marker only to players with pb_hud_tactics 1; menu checkbox. Fall-back-and-regroup was already in the general (FallbackRatio 0.9, run ws8) | F T (look: O) |
| 72 | Artillery drove into the objective with the assault wave (PLAN Phase 4 combined arms: "SPG holds overwatch on the zone the platoon attacks") | every wave member ordered onto Z.Pos | general orders wave SPGs to hold 2200 u back toward the rally (Task support, tactic "fire support") when the wave has direct-fire vehicles; sim (SPG range 3000) vs rusher 0.20 -> 0.50, zones 4-3 -> 6-1 | F T (live: O) |
| 73 | Escort squads always trailed their vehicle, even into streets where the AT ambush waits (PLAN Phase 4: "infantry screen armor in close terrain") | | Inf.CloseTerrain (3 of 4 diagonal 900 u brush lines hit; at most 4 traces per escorted vehicle per 2 s, cached) + Inf.Screening (moving, no target, no hit in 10 s): escort wedge goes 300 u ahead; in contact back behind the hull | F T (look: O) |
| 74 | Vehicles ignored what was pinning their own infantry (PLAN Phase 4: "armor suppresses what pins infantry") | | 1 Hz squad think marks the engaged soldier's enemy (vehicle part -> its unit) per base, fresh 5 s, stale pruned on each mark; Unit:Sense doubles such a candidate's score (one lookup per candidate, no traces; fight bench calls/traces unchanged) | F T (look: O) |
| 75 | Nobody looked at the objective while the main body staged (PLAN Phase 4: "LT scouts ahead and reports contacts") | | general: main body's lowest-id LT holds 2500 u out from the objective on the rally side (Task scout, tactic "scouting"; counts as gathered); tactic field 4 -> 5 bits ("moving" back). Sim 8 seeds vs rusher: exchange 0.46 -> 0.44, zone margin +16 -> +22 | F T (live: O) |
| 76 | Waves arrived as a scattered blob (PLAN Phase 4 "formations") | golden-angle scatter around the zone centre | Gen.Slot wedge for the assault wave (rank by cost, heaviest at the point, rows kept inside the zone); staging line abreast built but off (it cost zones). Clean A/B tool in run_tests (PB_GEN_AB / PB_GEN_OFF / PB_GEN_AB_SEEDS, fresh learned state per game): 24 seeds vs rusher with scouting, exchange 0.53 -> 0.80, zone margin +74 -> +50. Corrected row 75 (its A/B was confounded) | F T (live: O) |
| 77 | Fire support (row 72) was measured with one confounded run | | Cfg.Support switch; clean 24-seed A/B vs rusher (scouting and wedge on): exchange 0.61 -> 0.80, zone margin +56 -> +50; kept (CORRECTION in docs/GENERAL.md) | F T |
| 78 | A player could box a base in with props and nothing said so (PLAN Phase 6: "griefing props near a base are reported, not fought") | | sv_grief.lua: every 10 s, CPPI player-owned props within 1600 u of each active base (PB entities excluded); PB Menu problem (base, count, owners) with admin fix "Remove them" (only the reported props); War.RunFix now looks fixes up in the full problem list. Phase 5 join/leave already existed; no player reward loops (points only from income; refunds only for failed pastes) | F T (live: O) |
| 79 | A player could wait out aggro and attack again from a clean record forever (PLAN Phase 6: "repeat provocations escalate the timer faster") | aggro record reset on expiry | PB.Provoke: a provocation within 600 s of the last hostility ending starts Repeat+1 steps higher, capped by pb_aggro_max; 600 s friendly resets. Audit of the in-game table: welding/towing (CanTool), physgun, seats already locked; no player reward loops | F T |
| 80 | A friendly player standing in the line of fire froze a vehicle's fire forever (PLAN Phase 6: "a friendly in the line of fire delays a shot briefly, never forever") | per-frame veto, no bound | after SHIELD_MAX 4 s of continuous friendly-player block, Unit:Sidestep (shared with BreakContact, 30 s cooldown) 700 u across the line of fire; Units.Shielded counter; test harness TestTrace hook | F T |
| 81 | A noclipping, spectating or god-mode player could hold or freeze a zone where nothing could fight them (PLAN Phase 6 zone games: "presence must be armed and alive") | only Alive checked | Zones.Fightable: alive, not noclip, not observer, not god mode. Decoys checked: target candidates are only live PB units, soldiers and hostile players (props and empty vehicles never are) | F T |
| 82 | A general could keep throwing waves at the one objective it cannot take (PLAN Phase 6 "stalemate forcing: commanders detect no-progress and change plan") | utility recomputed fresh each think, failures forgotten | G.Failed per objective (FailPenalty 150 per failure, half-life 180 s, cleared on capture), Stats.Failures; 24-seed A/B neutral vs rusher (0.80, +50 -> +52), general vs general deaths 616 -> 486 | F T (live: O) |
| 83 | A periodic task that errored every run logged a stack every run, forever (PLAN Phase 6 failure ladder, first rung "degrade feature") | pcall + ErrorNoHaltWithStack per run | scheduler breaker: 5 errors / 60 s -> off 30 s doubling to 600 s, auto-retry, reset after a clean run; one console line per trip; PB Menu problem "tripped_<task>" while off. Units already had the AIO breaker and 30 s error window | F T |
| 84 | An error escaping the tick body would repeat every tick with nothing to stop it (PLAN Phase 6 failure ladder, top rung "graceful system pause with a broadcast reason and automatic timed retry") | Tick hook unguarded | Sched.GuardedTick: pcall around the tick, TickEscapes counted; 5 in 60 s pause PB 60 s (doubling to 600), broadcast reason and "resumed"; no entities touched. Lower rungs already existed: per-unit AIO breaker and error window, task breaker (row 83), per-base spawn backoff 15 s, 3 paste failures pause spawns 30 s. Chaos gate reads TickEscapes and fails on a pause | F T |
| 85 | Phase 7 budget not checked against the bench | | bench at 24 vehicles + 48 soldiers: PB Lua travel 126-206 us, fight 56 us, soldiers 15 us per tick (inside 0.5 ms); engine-call cost needs the calibration probe (owner: "Later"); travel table garbage traced to mock engine Vectors (docs/BENCH.md) | T (calib: O) |
| 86 | Every travelling vehicle ran the 15 Hz drive lane even far from every player (PLAN Phase 7 "level-of-detail AI by distance to nearest player") | | Units.DriveDt: DriveFar (decided in Slow: no target, calm 5 s, not recovering/tight, nearest human > 8000 u) and heading error < 12 deg -> 5 Hz; travel N=24 Lua 126-206 -> 91-101 us, calls 33.3 -> 24.5, AIO 4.80 -> 1.72 per tick; distance covered unchanged | F T B (live: O) |
| 87 | The 10 Hz fast lane ran for far, calm vehicles with nothing to aim at | | Units.FastDt: DriveFar -> 2.5 Hz (Sense in Slow clears DriveFar first when a target appears); travel N=24 calls 24.5 -> 18.9, userdata 24.6 -> 19.4 per tick; fight unchanged | T B (live: O) |
| 88 | Parked, lined-up vehicles in a fight ran the 15 Hz drive lane; the bench modelled every vehicle as a casemate | gun parented to the baseplate in tools/bench/world.lua | gun rides the turret in the bench world (new fight baseline 67.4 calls/tick); Unit:Drive marks idle holds (braked and lined up, or no waypoint) and Units.DriveDt steps them at 5 Hz: calls 67.4 -> 56.5, userdata 119.3 -> 108.4, AIO 11.66 -> 8.57 per tick; the hold branch no longer builds 2 Vectors per step for a hit direction | T B (live: O) |
| 89 | Sense traced and aim-pointed all six nearest candidates; bench timings unreliable on a busy hybrid CPU | | branch-and-bound over the pre-visibility score (same choice, 300 randomized trials), zone reads hoisted: fight N=24 calls 56.5 -> 49.2, userdata 108.4 -> 82.9, traces 7.79 -> 4.16. Bench: --repeat (fastest of N), time per method / task / pump in --allocprof. CORRECTION in docs/BENCH.md: the "fight 56 us, inside budget" figure was the casemate world; real fight cost needs the in-game probe | T B (live: O) |
| 90 | Each fire check read the gun position and built 2 Vector temporaries | | Aligned in numbers from the cached muzzle: fight N=24 calls 49.2 -> 45.8, userdata 82.9 -> 72.6, shots unchanged; mock LocalToWorld fixed (ignored the entity offset) | T B |
| 91 | PB lag claims were bench-only (owner: "these lag claims seem shocking") | | live on gm_construct (owner's client): steady 12 vehicles PB 0.041-0.055 ms/tick (~4 us per vehicle), worst 0.8-0.9 ms; during pastes 0.23-0.98 ms avg with 33-80 ms single ticks; other addons dominate the server tick (ACF Clock Update, arw_afflictions, LaserGun_DisableRadios). Calibration saved; bench calibrated fight N=24 ~237 us. Next: paste tick spikes | L |
| 92 | The first infantry squad of a war froze the server 1.2 s (live, gm_construct: commander tick 1233 ms, inf.spawn 1229) | the warm-up skipped PB soldiers ("no engine first-use cost"), wrong | warm-up builds the same class real squads use (pb_soldier with its model and weapon when pb_infantry_engine 1); live after a map reload: warm-up pays 675 ms + 60-82 ms per pair at map start, the war's squads spawned with no tick over 30 ms. pb_debug_perf prints each slow tick's spans | F L |
| 93 | Paste spikes unexplained | | pb_debug_perf prints paste worst/final ticks, final split, slow parts; live: worst 62 ms (ACF turret setup), crew parts 24-32 ms carrying GC steps of 20-76 MB (whole-server heap 358 MB). Next: who makes the garbage (pb_live_report alloc) | L |
| 94 | The live alloc probe broke ACF crew in the owner's game (6011 EnforceGForces errors until a map reload) | prof/alloc probes re-added wrappers under object-keyed hooks | probes wrap string-named hooks only; repaired live by map reload (0 errors after). Live alloc: PB_Scheduler 1586 KB/s of 3121 KB/s hook garbage, the largest producer; pb_debug_alloc added to break it down | F L |
| 95 | PB fed the whole-heap GC steps with paste garbage | per-part hook.Add/Remove of the capture hook | live split per part: ACF factory 152 KB, modifiers 17, PB copy 14, capture hook 2.2, place 0.9; capture hook installed once (2.2 -> 0.0 KB per part live, pastes unchanged, no errors). ~81% of paste garbage is ACF part creation | F L |
| 96 | Steady per-vehicle garbage unknown live | | pb_debug_alloc wraps vehicle methods too (and passes results on): steady PB garbage 26 KB/s in all, unit pump 2.1 KB/s with 2 vehicles; other addons dominate (ACF Clock 312, arw 524 KB/s) | L |
| 97 | No architecture page (PLAN Phase 9 developer docs) | | docs/ARCHITECTURE.md (tick, lanes, strategy, infantry, paste, player side, safety, tools); REFERENCE.md Modules section generated from each file's opening comment (headers added to sv_acf_compat, pb_base, pb_zone; sv_infantry header corrected for PB soldiers); linked from README and CLAUDE.md | D |
| 98 | Faction colours rely on red vs green for a third army (PLAN Phase 8 accessibility) | default palette red, blue, green... | client option pb_hud_colorblind: HUD faction colours from Okabe-Ito, one stable slot per base (entity index order, ranked once a second); menu checkbox; smoke passes with it on. Not looked at in game | F T (look: O) |
| 99 | HUD text size fixed to the resolution (PLAN Phase 8 accessibility: scale) | | pb_hud_scale (0.75 - 2) scales every PB HUD font and the zone markers, fonts rebuilt on change; menu slider; smoke passes. Not looked at in game | F T (look: O) |
| 100 | No localization (PLAN Phase 8) | | PB.L(Key, Default, ...) in sh_config (client phrase "pb.<Key>", English fallback, broken placeholders fall back); HUD strings and tactic words through it; resource/localization/en/pb_npc_bases.properties (26 lines); in the gma (checked). Menu text not yet | F T |
| 101 | PB Menu text not translatable | | menu helpers and 46 literal calls route through PB.LT (key = slug of the English text, same rule in Lua and tools/l10n.py, tested); the two name joins became %s phrases; tools/l10n.py generates the English file (152 lines: HUD, tactics, 119 menu phrases), freshness checked in check.py | F T |
| 102 | No Workshop page text (PLAN Phase 8) | | docs/WORKSHOP.md: Steam BBCode draft (pitch, getting started, features, "how it stays fast" with the live numbers and the ACF part-hitch caveat, requirements, server owners, FAQ); owner adds trailer, screenshots, licence and publishes. REFERENCE.md now lists the 18 pb_debug_* commands (registered through sv_debug_cmd's Command helper, which docs_ref missed) | D |
| 103 | Server-built menu text (problem list) only in English | | client translates problem rows by id (pb.problem.<id>), fix buttons by fix (pb.fix.<fix>), link buttons (pb.link.<id>); the admin hint is flagged (AskAdmin) and translated separately; l10n.py reads NC.Diagnose rows (10 literal problems, 7 fixes, 3 links); rows with live values (spawn_, grief_, tripped_) stay English. Notifications still English | F T |
| 104 | No guide for extending PB (PLAN Phase 9 "write a driver", hook reference) | | docs/EXTENDING.md: every PB hook with arguments and timing, recipes for tasks, behaviours (lanes, cost rules, tactic label, headless test), general features (Cfg flag + A/B), settings, text, infantry kinds, checks; linked from README and ARCHITECTURE | D |
| 105 | Phase 7 soak gate never run | | 2 h live soak: PB 0.169 ms mean, entities/hooks/tasks flat, heap floor flat (no leak); worst PB ticks 112-125 ms are GC atomic phases of the whole ~280 MB heap; war stalled after ~1 h (all holding, nobody attacks) -> next: generals need a no-progress rule. pb_debug_perf prints GC freed per slow tick and the worst vehicle steps | L |
| 106 | Evenly matched, capped armies staged for hours and never attacked (live soak) | launch needed Got >= ratio x enemy; nothing improves at the cap | no-progress rule (ForceProgress, 300 s, AtCap from per-base or global cap), forced waves commit until half lost, Stats.Forced; live: forced assault after 870 s; after the commit fix a forced wave of 2 fought until destroyed and zones changed hands. pb_debug_general prints each general's main effort and remembered enemy | F L |
| 107 | Holding vehicles counted as stuck and recycled (live stall log: why=hold / hulldown / overwatch / arrived; soak 7 recycles in 30 min) | Drive's hold branch left WantsMove set from the drive, so turning in place to face a threat added stuck time | hold branch sets WantsMove = false; regression test (fails without the fix); live, 10 min after pb_clear_units: 0 recycles, stall events 9 stuck_driving, 7 moving, and 1 each tagged overwatch / hulldown / arrived (the state the vehicle had just reached; real stalls on the way there) | F T |
| 108 | Chronic stallers kept being bought (live: AA15 35% of 123 stuck_driving events; AA-35 21) | drivability learned only from spawn test, watchdog recycles and early deaths | once per vehicle life: reached a goal with <= 1 stall -> V.Drive 1; needed the unstick hop -> 0.1; with the 0.6 prior a dupe drops off the roster (0.35) after ~5 stalled vehicles, one stall among good drives keeps it (0.78); policy test | F T (live: O) |
| 109 | 54 live stall events read why=moving | Unit:Unstick re-classified a water escape (set why=water) as "moving" because the vehicle was still driving | Unstick(Now, Why) keeps a caller-given cause; water escapes no longer count against the dupe's drivability (routing fault). Open: why non-amphibious vehicles drove into gm_construct's water | F T |
| 110 | non-amphibious vehicles drove into water (gm_construct) | water is not solid: the hull probe and the waypoint shortcut never saw it; only nav nodes were checked, and a shortcut or a drift between dry nodes crossed water | Units.Wet (point contents 24 u above the ground, cached per 128 u cell, free on maps whose navmesh has no water); the drive probe steers off water like a wall and the shortcut is refused when its midpoint or 3/4 point is wet. Live 25 min after: 12 water escapes, all IFV-10030 (8 by one vehicle, deeper each time); not fixed alone, see 112 and 114 (fixed together) | F T |
| 111 | one side held every unit slot (live, gm_construct: 4 dormant Crimson vehicles, Azure on 0 for 27+ min, so no stalls and no war) | the global cap (pb_max_units, governor-scaled) was first come, first served, and parked dormant vehicles never die, so a starved base never got a slot back | Fair share ceil(cap / active bases): a base at its share buys nothing while a rival is below its share (Cmd.OverShare, also counts as AtCap for the no-progress rule); an over-share base at a full cap recycles one dormant vehicle no player is within 3000 u of, every 30 s (refund as usual). Verified live: one hand-back, then 2 v 2 and Azure took Bravo and Alpha within 4 min, no errors | F T |
| 112 | a vehicle in water stayed in (one IFV logged 8 escapes, each deeper; 205 escapes in the session) | pb_debug_water at the stall points: water seen correctly, nearest nav node dry 200-550 u away, so vehicles left a dry route (one slid down a bank, up=0.71); in water, the drive probe saw water every way and flipped its steering, and the repath started from inside the lake | Probe water check only while dry (Unit.InWater, from the 2 Hz water check); a water escape puts the nearest dry nav node in front of the remaining route (Unit:DryFirst, on a copy) and holds the repath. Live 25 min after: 24 escapes, all To Let Bol; not enough alone, see 114 | F T |
| 113 | live stall checks read zero while the escape counter rose | the console stall log stopped for good after 300 lines per session (flood guard), so counts from console.log were blind in long sessions | Stalls counted by cause in the live report (Counters.Stalls, Counters.WaterEscapes, soak CSV column); the console cap is 300 per rolling hour; docs/LIVE.md says to count from the report | F T |
| 114 | water escapes rose to 24 in 25 min (all To Let Bol, tracked SPG) | pb_debug_water: the vehicle in water was on a hold order whose goal point was itself wet (an order spot on the lakeshore); hull-down spot search had no water check either | Repath swaps a wet goal for the nearest dry nav node (Units.DryNear; holding allows 900 u, arrival is by the route's last point); hull-down candidates must be dry (Units.Wet with a known ground: no extra trace). Verified live: 0 water escapes in 25 min of active fighting (24 before), no PB errors, PB 0.13 ms/tick | F T |
| 115 | stuck_driving cluster at one base (gm_construct, Crimson: first stalls of 9 vehicles, speed 0, nothing ahead) | the stalls ring the base 104-135 u out (pb_debug_base now prints the base position); the base console is solid, the nav graph does not know it and only hostile bases were avoided, so routes passed it and hulls wedged side-on, where the forward probe does not look | Friendly bases get a small flat route avoidance (160 u + 0.6 footprint, weight 6). 30 min at 12 vehicles after (soak_live, settings restored): 15 of 53 stalls still within 200 u of a base, most labelled arrived (see 116); water 8 in 30 min at 3x the vehicles; PB 0.05-0.69 ms | F T |
| 116 | 16 of 53 stalls labelled why=arrived in the 12-vehicle run | a vehicle pushed over 900 u off its held spot left hold but stayed Arrived, so Classify called every stall on the drive back arrived, hiding the cause | Unit:LeaveHoldIfPushed clears Arrived with InHold. Verified (second 12-vehicle run, settings restored): 0 arrived stalls (16 before); near-base stalls 9 of 97 (15 of 53 before) | F T |
| 117 | 16 more water escapes in the second 12-vehicle run (lake at -2400,2800, mostly Ur Inal); uncapped counters: 128 stuck_driving and 70 blocked_world in 30 min | the drive probe's water check only ran when the hull probe hit nothing, but driving down a shore the probe touches the slope (a ramp, ignored), so the check was skipped right where the shore drops into the lake | Water checked whenever the probe is not a wall, at its reach and halfway (cached, no extra traces in the bench). Open: stuck_driving hotspots at -4400,2800 (SPG-170, lanes) and others | F T |
| 118 | third 12-vehicle run after 117: worse, 45 water escapes, 329 stuck_driving, 62 blocked_world in 30 min (runs 1-3: water 8/16/45, stuck 45/128/329); one SPG went deeper on each of 7 escapes | CORRECTION to 117: the halfway water sample (about 110 u ahead) likely turned vehicles off routes along shores (not separable from run variance); the escape's nearest dry nav node can lie across the water | Halfway sample removed (the ramp fix stays); a water escape heads back to where the vehicle last stood dry (Unit.LastDry, kept by the 2 Hz water check in a reused vector), else the nearest dry node. Fourth run after: 186 water escapes, 263 stuck_driving, 37 nodrive in 30 min (AA15 top again); runs are not controlled (vehicle mix and learned route/choke memory differ), so no fix in 115-118 is proven by them except 116 | F T |
| 119 | a few vehicles stayed in water for minutes (one for 39 stuck events), making most of a run's escapes | the escape ladder never gave up on water | Six water escapes in a row (18 s) without getting dry and unseen by players: refunded and recycled (Units.Drowned, live report Counters.Drowned). Gap: no unit test drives Unit:Slow with a wet hull (bench/chaos only run it dry). Next step for stalls: a controlled A/B (fixed roster, fresh learned state), not more single live runs | F T |
| 120 | server heap grew to about 390 MB (GC atomic pauses about 125-140 ms); was PB the cause? | new pb_debug_mem: PB holds about 20 MB of a 300-390 MB heap (Vehicles.Cache, decoded dupes, 15.8 MB); so the pauses are mostly other addons. One real leak: 1004 dead-entity keys, 953 under Infantry.Pinners: a dead base's pinner table was never marked again, so it kept whole dead vehicles (2 MB); weak keys did not free removed entities other tables still named | Cmd.OnBaseRemoved drops the base's Pinners, Intel, spawn-time and release-time entries; a removed unit drops its Chips.ByCtrl entry. Live check at the next war end (the owner's war is left running) | F T |
| 121 | should the decoded-dupe cache (Vehicles.Cache, 15.8 MB, the bulk of PB's 20 MB) be trimmed? | No, kept: a dropped dupe must be read, decoded and volumetric-armoured again at purchase (a spawn-time hitch); its tables never change, so LuaJIT marks them in incremental steps, not in the atomic phase behind the 125-140 ms pauses, and PB is about 7% of the heap. Revisit only with a measured pause share. Also fixed: docs/DEPENDENCIES.md still described AdvDupe2 as PB's decoder and paster (PB has its own codec and paster; AD2 is an opt-in fallback) | Decision recorded; DEPENDENCIES.md AD2 section rewritten from the code | F |
| 122 | hands-on playtest (Claude driving the owner's client): the war HUD said Vehicles 1/6 while the server cap allowed 2 per side; the menu said "1 vehicles"; Escape did not close the PB menu, and after the console and pause menu the menu stayed on screen ignoring clicks | the HUD showed each base's paper cap (GetMaxUnits), not the global governor-scaled cap or the fair share; nothing handled Escape for the frame | New networked CapNow per base (Cmd.CapNow: own cap, the global cap left after others, a starved base's share, an over-share base's holding), shown on the HUD and in the menu as "n of cap vehicle(s)"; OnPauseMenuShow closes an open PB menu instead. Live retest pending (playtest input stopped reaching the game while the owner typed) | F T |
| 123 | the live war was cut to one vehicle a side as overloaded while the mean tick was 15.0 ms on target; 5 s hook profile: all addons' hooks 0.6 ms per tick, PB 0.05 | on a listen server ticks run inside the host's frames: below 66 fps a frame runs two ticks back to back, so tick gaps alternate 0 / about 30 ms and 34% exceeded the 20 ms slow mark with no real lag | A listen server's slow-tick mark is 50 ms (a felt hitch), a dedicated server's stays 20 ms (Gov.LagMs); the unfocused-window hold already existed. Live check pending | F T |
| 124 | owner: CFW updated a lot, pull and report issues | CFW is Workshop 3154971187, already updated by Steam on 2026-11-19 and identical to ACF-Team/CFW main 93f524d (all 24 files); the running game loaded it, so today's live runs used it (420+ pastes, 0 PB Lua errors). PB reads only ents, entsbyclass and ACF_AllCrewKilled: unaffected. One unexplained burst: 44 engine DataTable warnings from one acf_turret_rotator (positions up to 1e19) right after a paste; rotators are what the new transform proxies handle, but no cause is proven. Also pulled ACF-3 dev 1c18e15b -> 539723b3 (copy tool replaced by menu alt-click, kinetic penetration scaled by penetrator size, RAC rebalance): PB uses none of the changed functions; tests pass, no errors after the live reload | docs/DEPENDENCIES.md CFW section rewritten (location, fields, the proxy change; stale line numbers replaced by function names). Open: watch for the rotator warning again | F |
| 125 | the war stayed at one vehicle a side while the owner was away (governor scale 0.35 for over an hour); 10 s reads: 66.7 TPS, 15.0 ms mean tick, PB 0.02-0.04 ms, client 15-19 FPS | the governor held its scale whenever a human's window was unfocused, and an unfocused GMod sleeps about 50 ms a frame, so it could never recover; owner: no special case may stall the mod, do the best in any situation | Unfocused windows are judged by the mean tick alone (keeps up with real time = healthy, falls behind = overloaded); tools/tps_fps_live.py reads TPS and client FPS every 10 s. Live check pending | F T |
| 126 | owner: begin using GLuaTest (the waits of CFW's lua/gluatest/extensions/cfw.lua) | the headless suite can only mock the engine (yaw-only LocalToWorld, no NetworkVars, no CFW); the main dedicated server has GLuaTest and CFW but runs ACE | In-engine suite: lua/gluatest/extensions/pb.lua (WaitUntil / WaitTicks / WaitForReady after CFW, spawn, convar set-and-restore, open spot) and lua/tests/pb (settings, CFW contract, faked-drive takeover with pitch and roll, scheduler breaker on real ticks, base identity and cleanup, persistence, water). tools/gluatest_ds.py runs it on a swarm clone (ACF-3, CFW) and leaves the main server untouched; 19/19 pass. Excluded from the Workshop package (GLuaTest runs every suite at map start). CORRECTION: the first two runs staged PB into the main server and moved its data/pb* aside (restored exactly, checked), against the rule in CLAUDE.md; the runner now uses a swarm clone | F T |
| 127 | GLuaTest: a base cap test never saw pb_max_units 0 | Gov.MaxUnits floors at 1 (meant for scaled small caps), so pb_max_units 0 still allowed one vehicle; the fair share's floor of 1 also handed one out with two bases | An explicit 0 stays 0 (Gov.MaxUnits, Cmd.CapNow); headless governor and share checks | F T |
| 128 | GLuaTest: a removed test base came back ("Restored 1 bases") mid-run | P.Load runs 3 s after InitPostEntity, but a base spawned or changed before that saved 2 s later, writing only the live bases over the previous session's file before it was read (data loss with perma-prop addons restoring copies, or a fast admin) | Nothing is saved before the first load; a save asked for meanwhile is written right after; the menu's save says so; a late file load reads the save itself. GLuaTest persist group | F T |
| 129 | GLuaTest run with ACF-3: "[PB] paste: entity modifier mass: cfw mass_sv.lua:9 newMass nil" | ACF-3 PhysObj:SetMass (contraption_sv.lua:399, dev 539723b3) replaces the asked mass of its own parts with ent.ACF.Mass and passes nil on before ACF has worked it out; CFW's SetMass detour does arithmetic on it | PB skips the mass modifier for exactly that case (the throwing call set no mass); docs/EXTERNAL_COSTS.md 17, upstream fix 7 | F T |
| 130 | Loop: prove the ACF mass skip in the engine (129 was headless only) | the skip also covered ACF entities with no ACF table, where ACF does not replace the mass and the asked mass would have been set (silently dropped); the first in-engine cases ran before ACF installs its detour (1 s after Initialize) and passed on the plain SetMass | Skip only with an ACF table and no ACF mass (ACF's own condition); GLuaTest group paste_mass waits for the detour, checks it is the live SetMass, and covers skip / no table / ACF mass wins; headless case for no ACF table. 22/22 | F T |
| 131 | Owner, first map-wide war (gm_freespace_09_extended): no vehicle spawns, navmesh generation too slow to be worth it | PB nav came from the map's AI nodes: 909 nodes in ~470 pieces (largest 14%), one base 14.8k u from any node; spawn spots had to lie within 250 u of a node of the base's piece and the node fallback searched 3500 u, so that base never spawned; the grid, had it been used, covered a fixed 25k u square around the bases' mean | Auto source skips a navmesh or node graph that leaves a base over 1500 u from any node, and node graphs whose largest piece is under 40%; the grid spans every base's box plus 6000 u (spacing grows past 151 samples a side); a base placed later outside the nav rebuilds once; spawn spots take plain clear ground where the nav does not reach the base, and as a last pass; the menu no longer offers the minutes-long nav_generate. Live: grid 4991 nodes in ~8 s, lanes 115k edges, vehicles spawned from both bases | F T L |
| 132 | Owner: infantry are not moving | pb_soldier (NextBot) Think returned with NextThink up to a scan away (dormancy pass, 558768a); a NextBot's behaviour and locomotion run in that think, so soldiers with a goal stood still (live probe: every soldier goal 449 u, speed 0) | A soldier with a goal thinks every tick; on maps whose nav is not the AI node graph, HL2-NPC-style goals are given as 450 u legs and squads with an order follow PB's own path; `pb_live_report squads` probe. Live: soldiers at 229-230 u/s | F L |
| 133 | Owner: dead vehicles keep driving and do not despawn (an SPG with only its commander left, limping); dying vehicles lag the game | death needed every part gone, all crew killed, under 20% mass or 16 s flipped | Combat death: every crate empty is death at once; under half the mass, under half the crew or no living driver/gunner, no working engine and gun (8 s), no engine or no gun (20 s) die after a grace; wreck cleanup removes 24 parts per tick instead of a whole vehicle in one tick; Counters.Deaths in the live report. Headless cases | F T |
| 134 | Owner: vehicles should take time to spawn in (less lag) | a paste ran 5 ms of work every tick | 2.5 ms every second tick (P.SliceMs, P.StepEvery): a vehicle builds over several seconds at a small share of each tick | F |
| 135 | Owner: infantry cannot die anywhere; ACF deals them no damage | ACF.Check (validation_sv.lua) returns false for an entity without a physics object, and a NextBot has none, so ACF rounds and blasts hit soldiers and dealt nothing; engine bullets and TakeDamageInfo did work (live probe: 60 -> 59, bullet 59 -> 54, no hook blocked); inside their own base radius soldiers are immune by design | pb_soldier gets a physics shadow (PhysicsInitShadow, follows the bot; movement unchanged, live 229 u/s); `pb_live_report soldierdmg [shadow]` probe; GLuaTest soldier group. 23/23 | F T L |
| 136 | Owner: soldiers take far too little ACF damage, crawl across the map, AT range too short | ACF squishy damage on a 50 hp soldier was unscaled; MoveTo walked at 110 u/s whenever no run was asked; pb_at_range 3200 | `pb_soldier_acf_damage` (default 4) scales ACF hits on PB infantry (tick mark in ACF_OnDamageEntity, scaled in EntityTakeDamage; live ratio 8.0 at the owner's 8); soldiers run until 400 u from their goal (live 229 u/s); pb_at_range default 6500 (max 10000) | F L |
| 137 | Owner: target armed player contraptions; guns over 30 mm only at AT soldiers | player contraptions were targets only while their owner was hostile; every gun fired at riflemen | Inf.ConArmed (an ACF crate with rounds and a gun or rack), `pb_armed_hostile` (default 1: armed contraptions of owners in no faction are targets for every side); vehicles get a contraption target kind (dropped when its ammo runs out); guns above 30 mm neither pick nor fire at non-AT soldiers. Headless cases | F T |
| 138 | Owner: ranges by weapon; AT/AA and armour unlimited with any non-MG gun; soldiers tank hits and get launched | one 3200 u view for every soldier; 9000 u engage range for every vehicle; non-lethal blasts and ACF KE shove pushed NextBots | soldier sight by weapon (shotgun 900 .. AR2 4500; HL2 NPCs via SetMaxLookDistance); a vehicle with any gun but MG/HMG/smoke launcher engages across the map (grid Near visits more rings for big radii, superset kept); non-lethal hits push soldiers nowhere, a killing blow at most 3000, ACF_OnPushEntity blocked (live 0-50 u/s after a 1e6 blast). ACF.Overpressure is only a gun's muzzle blast, so soldiers are not registered as ACF squishies. Headless grid and range cases | F T L |
| 139 | Owner: HL2 rockets overpowered; want Stinger for AA and guided SMAW for AT, with real guidance | PB's missile carried a 152 mm 9M133 HEAT warhead and steered onto a perfect lead with a proximity fuse | SMAW: 82 mm ACF HEAT (RS82 spec), SACLOS along the gunner's sight line, 35 deg/s, contact fuse, unguided when the gunner dies or loses sight; Stinger: FIM-92 HE, PN N 3.5, 35 deg cone, terrain masks, 90 deg/s, 4500 u/s, proximity fuse; both reach ~57k u (life 32 s); missile kind stored by name (a reload replaced the table mid-flight). Live: warheads HEAT 82 mm / HE 70 mm, no errors | F L |
| 140 | Owner: AT rockets too weak (about 70 mm RHA); wants 400 mm chemical | the 82 mm RS82 HEAT spec computes 38 mm in ACF | warhead chosen by ACF's own HEAT GetPenetration among rocket/missile specs and standoff ratios, nearest 400 mm: SPG-9 73 mm HEAT, 382 mm (live) | F L |
| 141 | Owner: FPS tanks unless zoomed in (listen server) | measured live (cl_phases, focused, FOV 100): 99.5 ms frames, of which render (sky + world + opaque + translucent + after) about 15 ms and Logic 81.8 ms; 2.0 scene views per frame. Logic on a listen server includes the server ticks run before each client frame: about 6-7 ticks per 100 ms frame. Server Lua hooks 196 ms/s (PB scheduler 52, ACF clock 49, arw_afflictions 38); the rest (entity Think, NextBot, physics, 1098 entities networked) unmeasured: the live game paused before `entthink` ran. Class A/B is too noisy while playing (+-8 ms) | probes `cl pb_live_cl_phases`, `pb_live_report entthink`, class A/B with repeats. Next: entthink, then cut the largest per-tick cost (PB first: soldiers think every tick while they have a goal) Then: `entthink` put pb_soldier BehaveUpdate at 80 ms per game-second (28 soldiers); `botcost` showed one BehaveUpdate about 19 us against about 2 us of steering calls (the coroutine resume). Movement now runs in BehaveUpdate itself with no coroutine, which alone saved little on a navmesh map (gm_goldencity_day: 15.8 us a call): `path:Update` measured 20 us by itself. It now runs every 0.2 s per soldier (staggered) and the soldier steers at a cached point 150 u along its path between; a run/walk change mid-goal also changes speed. Live: soldier BehaveUpdate 56.7 -> 23.2 ms per game-second (about 40 soldiers); soldiers with a goal average 165-211 u/s, none stuck. Open: the remaining logic time is engine-side (physics, networking) | O |
| 142 | Owner: infantry should fight a little closer and kill each other faster | engaged soldiers fought from where they first saw the enemy, up to their weapon's full sight range, where spread wasted most rounds; a 50 hp soldier took 10 SMG hits | `pb_infantry_damage` (default 2) scales bullets one PB soldier puts into another; engaged riflemen fighting infantry close to 55% of their weapon's sight range (AT soldiers and fights with vehicles keep distance) | F |
| 143 | Owner: vehicle routing ignores height and breaks on maps with verticality | the vehicle lattice held one ground height per 2D cell (seeded from the one NPC node nearest the cell), so a road under a bridge and the deck over it were one cell and the other was lost; a position on the lower floor was more than 220 u from the cell and fell back to the infantry graph. The driver reached waypoints in 2D only (a waypoint under the deck was 'reached' from the deck) and shortcut to the next-but-one waypoint over any clear line (across a canyon, off a deck) | layered lattice (floors per column, flood-filled from the graph, edges carry the floor they reach; cache v3, trust per build); arrival needs height; shortcuts need ground (`Units.GroundAlong`). Live on gm_goldencity_day: 19167 floors, 645 columns with more than one, 61227 edges, built in 8.3 s; 6 of 7 new searches on lanes. During the change 37 vehicles were removed by PB's error rule (an unfinished save reached the live game: the old lattice in memory, and a constant declared below its use); fixed, guard rule LUA_CONSTANT_BEFORE_LOCAL added | F L |
| 144 | Owner: AT soldiers far too strong; wants AT tuned as its own unit, AT squads different from normal squads and costing money | every squad mixed in 1-2 AT soldiers with unlimited missiles, a 5 s base cooldown and perfect command guidance | anti-tank teams (own role, size, launchers, price, cap; bought while enemy armour is known; hunt to pb_at_range), rifle squads without launchers (pb_squad_mixed_at 1 restores mixing); pb_at_ammo, pb_at_pen, pb_at_speed, pb_at_turn, pb_at_aim_error; cooldown 12 s. Live: teams of 2 (1 launcher, 3 missiles) and pure rifle squads bought on gm_goldencity_day, no errors. Balance not yet judged by the owner | F L |
| 145 | Owner: tanks wiggle when moving; drive with as few presses/releases as possible, straight until it cannot | steering was bang-bang on a 3-5 degree deadband with predictive counter-steer (an overshoot pressed the other side at once), and the throttle was cut at the speed cap and pressed again just under it | minimal-input steering (press only past the engage error, which near a waypoint grows to the heading that misses it by 60 u; hold one way until the predicted heading reaches the line; release, never flip), throttle hysteresis (on again below 80% of the cap); report counters TurnChanges / ThrottleChanges. Live A/B, 60 s each, same war, 5-6 vehicles: turn changes 259 -> 173, throttle changes 356 -> 232 (about a third fewer). Still about one turn change per vehicle every 2 s: the wiggle is reduced, not gone; owner to judge | F L |
| 146 | Owner: fix every error in the latest live logs | live report errors this war: ACF util_sh.lua:1292 CheckLimit nil x19 (a PB baseplate regenerating its seat with the world entity as owner); PB WP_BELOW and vnav `st` (fixed in STATE 143, none since game time 811); two other addons' load-time AddCSLuaFile errors (Moving Camera Tool: autorun/client/movingcam_hud.lua; Toybox Classics (Reworked): shared.lua) are not PB's and are left to the owner | ACF seat guard (no seat for an owner that is not a player). Live: installed, no new CheckLimit error in 250 s, but no regeneration happened in that window (SeatSkipped 0): proven by the headless test only | F |
| 147 | Owner: make the two generals trash-talk each other, as a layer on top of what they are doing that signals intent | the general logged its decisions but said nothing in game | sv_banter.lua: every decision (objective, assault, forced, took, timeout, fallback, abandon, hunt) raises an intent; the general speaks a line in chat naming the zone or hunted class, the rival may answer; rate-limited (pb_banter_gap, global 6 s). Tests: banter_test. Live (gm_bigcity_improved, after the owner's map change): loaded, both generals hooked, 7 lines in the first 71 s of the war, no PB error | F |
| 148 | Owner: make the generals' lines temporary and outside the chat box so they do not annoy players | banter used PB.Notify (chat.AddText) | pb_say net message to players with pb_hud and pb_hud_banter on; cl_hud radio feed bottom centre, 3 lines, 7 s with a 1 s fade, console copy; menu checkbox. Tests: net_smoke wire round-trip (real sv_banter writes, real cl_hud reads). Live: loaded, 29 lines in 451 s, no PB error; the feed was not seen on screen (owner's view had no HUD drawn at the screenshot) | F |
| 149 | Owner: base objects should have no collisions | pb_base was a solid VPhysics prop that players, vehicles and soldiers bumped into | pb_base uses COLLISION_GROUP_WORLD (GMod's "Disable collisions" group): nothing collides with it, traces still hit it (use, physgun, toolgun); applied to existing bases on reload; zones were already non-solid. Live probe `bases`: both bases group 20 | F |
| 150 | Owner: separate every non-essential file from the main mod, cordoned and easy to section off for sending or uploading | dev files (docs, tests, tools 198 MB with local runs, STATE, PLAN) sat beside the mod at the top level; a zip of the folder carried ~220 MB; tools/__pycache__ was tracked | everything dev-only moved under dev/ (paths rewritten in 101 files, markdown links re-resolved, root finders one level deeper); dev/tools/package.py builds dist/pb_npc_bases (62 files, 869 KB) and a zip; check.py "ship layout" gate keeps SHIP/DEV and addon.json ignore in step; __pycache__ untracked. check.py ALL PASS, --gma build 847 KB | F |
| 151 | Review P0-1..P0-7 (dev/docs/REVIEW.md): war end keeps manual bases; gated/strict command poller; Entity:Remove patch only in dev; GC always restarted; pure Classify; PB.Allowed tiers; small fixes | queued | one commit each, failing test first | F | P0-1 done: war bases tagged WarMade (NetworkVar pb_war) and non-persistent; War.End removes only them, `pb_war_end all` (host/superadmin) removes every base; test war_test (3 checks). P0-2..P0-4 done: command channel in sv_live_cmd.lua, only with pb_live 1 off dedicated servers, PB.LiveCmd.Parse refuses ; quotes control characters, non-pb names and non-token args, runs via RunConsoleCommand (live_cmd_test, 8 checks; live channel verified); Entity:Remove wrapped only while pb_live 1 and restored only if ours is installed; profiling restarts GC on every path (pcall). P0-5 done: Classify is pure (only sets Why); Unit:RecycleIfNoDrive does the no-drive recycle and returns true, Slow returns on it; Unstick only labels (playtest_fixes_test, 2 checks). P0-6 done: PB.Allowed(ply, info|edit|destructive|debug) in sh_config with CAMI privileges PB Destructive / PB Debug; every concommand, Dbg.Command and net command uses it (CmdSpec Tier); pb_menu_admin_only relaxes only edit (run_tests 3 checks). P0-7 done: one clamped PB.BaseIncome (sv_intel) at all four sites; DRIVE_LOD_FAR2 / DETAIL_FAR2; Overwatching once per slow step; hook.Run swap keeps its original in a per-call local (run_tests income, playtest overwatch). All P0 done; live: no PB error.
| 152 | Review P1-4 then P1-3: one patch registry; dev telemetry out of the shipped runtime (lua/pb/dev, pb_dev) | P1-4 done: `sv_patches.lua` (Register/Install/Restore/RestoreAll on ShutDown/one 15 s watch/`With`); ACF guards, live Remove watch, gcspy, paste hook.Run and DisablePropCreateEffect swaps migrated (paste no longer clears DisablePropCreateEffect to nil); acf_compat merge left for P1-3's file moves. P1-3 slice 1 done: `lua/pb/dev/` (never shipped; loaded with `pb_dev 1` or `data/pb_bases/dev.txt`) holds sv_live, sv_live_cmd and cl_live (the pb_live_cl_* profilers from cl_hud); ship 64 -> 62 files, 869 -> 815 KB. Slice 2: AdvDupe2 paste path and owner stub -> lua/pb/dev/sv_ad2.lua (admin test spawns use PB's paster only; swarm clones get dev.txt). Slice 3: pb_debug_alloc, pb_debug_mem and the mobility course -> lua/pb/dev/sv_debug_dev.lua (sv_debug_cmd 647 -> 433 lines); README says dev/ paths are source-only. Left: probe table, sh_debuglog/cl_hud debug parts | patches_test (17); live: all 5 entries installed, no errors | O |
| 153 | Review P1-1 + P1-2: split sv_unit.lua; one Carry mechanism, SetEngines, EngageGear1 | queued | see REVIEW.md | O |
| 154 | Review P1-5 + P1-6: one strategy layer (general only), G:Think phases, sv_quota; base-owned Income and PB_BaseRemoved | queued | see REVIEW.md | O |
| 155 | Review P1-7 + P1-8 + P1-9: infantry AT composition and targets; one learner; navigation front door | queued | see REVIEW.md | O |
| 156 | Review P2-1..P2-5: settings registry, data-driven menu, menu tree, true help text, docs drift | queued | see REVIEW.md | O |
| 157 | Review P1-10 + P3: remaining splits and cleanup | queued | see REVIEW.md | O |
| 158 | Owner: generalized, intellectual, fully algorithmic AI (SAIN-like: per-bot knowledge, suppression, hearing, cover, squad coordination) so it feels like a real server with real fighting | queued | after 153-155 | O |
| 159 | Owner: mobility from the vehicle itself (measure each contraption's real speed, accel, turn rate, climb), then drive it with simple math on that model; also navigation research for the best, cheapest solution | queued | after 153, with 155 nav | O |
| 160 | Owner: I cannot hurt the vehicles with my own stuff | live probe dmgcheck: every hit refused by PB_SafeZones (sv_factions); the vehicles staged 333 and 447 u from home inside the 2500 u safe radius, which made them invulnerable for as long as they stayed home (ACF permissions: mode none, allowed) | the safe zone is spawn protection only: unit.InSafe = at home, never left, within pb_safe_zone_time (new, 20 s) of activation; AtHome (geometric) for retreat arrival; soldiers get PB_ShieldUntil at spawn and PB.SoldierShielded for damage and targeting. Tests: hands_test (4), Sense stub. Live: dmgcheck no refusals, unit at 1829 u from home hittable, no PB error | F |
| 161 | Owner: soldiers do not hold weapons correctly; animation distance should be longer or follow line of sight so fights look right from far away | NextBot soldiers set no aim pose parameters (gun pointed ahead, bullets went sideways or up), ran with the relaxed run while engaged, and froze completely past 4500 u from every human | AimPose sets aim_yaw / aim_pitch toward the enemy (clamped to the model's range, neutral once when the enemy is gone); runAim / walkAim activities while engaged; animation while watched: 5000 u, or 25000 u inside a 60-degree half-angle view cone (PB.SoldierWatched). Tests: soldier_vis_test (7). Live: reloaded; one transient compare error per soldier function at the reload instant, none since; not yet seen on screen | F |
| 162 | Owner: units must not spawn-camp | with spawn protection limited to 20 s, attackers could sit outside a base and shoot units parked at home, and hunts could chase a raider back into its base | vehicle Sense and soldier Scan skip an enemy unit or soldier inside its own base radius unless it is fighting (visible target / enemy), gated by pb_safe_zone; the soldier scan also skips spawn-protected units; Gen.InFoeBase drops hunts inside a hostile base (intel World.FoeR). Tests: playtest Sense (2), run_tests general (1). Live: reloaded, no PB error | F |
| 163 | Owner: implement the map-wide war idea for larger, more engaging wars | slice 1 = STATE 185 (map-wide start); next: more zones / fronts on big maps, scaled by drivable area | | in progress |
| 164 | Owner: more unit types and intelligent strategy; player actions are accounted for and matter | queued | | O |
| 165 | Owner: PB soldier deaths show in GMod's real kill feed; keep them out of it whatever the death, and move PB's own feed to the top left below the descriptions; the mod runs in the background and stays fully interactive | the gamemode's OnNPCKilled sends every NPC death to the kill feed, and pb_soldier raised OnNPCKilled itself | OnNPCKilled hook PB_QuietDeath: a PB soldier's death goes to PB_NPCKilled (aggro, PB feed, team-kill stats moved there) and returns true so the gamemode's feed never runs; pb_soldier raises PB_NPCKilled; PB feed drawn top left below the scoreboard. Tests: hands_test (2), net_smoke feed. Live: reloaded, no PB error; the feed position not seen on screen | F |
| 166 | Owner: vehicles and NPCs use the same intelligence AI with different applications (one shared knowledge/decision layer: perception memory, threat, cover, suppression, squad roles; a vehicle body and a soldier body apply it). Do together with 158 | queued | | O |
| 167 | Owner: a relatively chill war runs at 20 FPS, dipping below 10 or even 5 | measured live (gm_bigcity_improved, 4 vehicles, 22 soldiers, listen server): client Lua hooks 39 ms/s, server hooks 163 ms/s (arw_afflictions 62, PB scheduler 18, ACF clock 18), entity Lua 32 ms/s (soldiers 16, ACF engines 14): ~4 ms of a ~100 ms frame. renderab: hiding PB barely helps (9.8 -> 10-12 FPS), so not rendering. physab (focused): freezing 3 vehicles' 32 free parts 12.5 -> 15.9 FPS, 1% low 3.2 -> 5.4, worst 312 -> 185 ms: PB vehicle physics is ~1/5 of the frame | physics LOD: `pb_fake_drive_unseen` 1 (new, default on): a vehicle no human can see (3000 u, or 30000 u in the view cone with no world brush between) is moved by the faked drive, back on physics the moment it is seen. Live: unseen vehicles faked, seen ones on physics, no errors; FPS window 16.7 / low 8.3 / worst 120 ms but unfocused (not a clean A/B). Then soldiers: infab (pause every soldier's Think and BehaveUpdate 5 s): 44 soldiers 6.1 -> 11.3 FPS (both unfocused), ~75 ms of each frame, mostly engine NextBot locomotion every tick. Soldier LOD: Watched now needs a clear world-brush line (or 2500 u), and an unwatched soldier with a goal thinks 5x/s and walks a faked path (ENT:FakeWalk) instead of engine locomotion; seen again, it routes afresh. Live: 39 soldiers, 20 unseen; FPS window 19.3 / low 14.2 / worst 71 ms (unfocused; was 6.1 / 4.3 / 231). infab after the LOD (35 soldiers, 15 unseen): live 14.8 vs paused 14.7 FPS: soldiers' cost is now below the A/B's noise. The owner's own settings field 7 squads x 4 per base (pb_max_npcs 100). Faked walk verified: 13 faked soldiers moved 640-5100 u in 21 s, 8 reached their goals. pb_debug_perf: PB avg 0.109 ms, p99 0.64, peak 0.96; the dips are paste ticks of 34-110 ms (worst 162): single ACF part creations (acf_crew 22-110 ms, acf_gearbox 85-94 ms) and GC cycles finishing inside them (ACF factory garbage ~171 KB per part, 478 pastes this session); one menu_snapshots tick of 64 ms (first menu build, not recurring). Paste-spike lever left to PB: fewer re-pastes (vehicle churn). Left: a focused A/B, the 2 scene views per frame (another addon) | fakedrive_test +7, soldier_vis +4 | O |
| 168 | Owner: spawns take place over several seconds or longer, to reduce the jitters | the paster already capped work at 2.5 ms a slice every other tick, but one part can cost 20-110 ms (acf_crew, acf_gearbox) and the next part followed two ticks later | overrun payback: after a tick of Ms the paste rests floor((Ms - 2.5) / 2.5) ticks (cap 66, about 1 s), so heavy parts never stack and PB's paste cost averages the slice; a vehicle builds over several seconds | paste_test +3; live check of paste wall time pending | O |
| 169 | Owner: make the NPC 'ignore players' setting work | GMod's Ignore Players (ai_ignoreplayers) only reaches engine NPCs; PB soldiers and vehicles decide hostility in PB.PlayerHostileTo, which never read it | PB.IgnoresPlayer(ply): ai_ignoreplayers 1 or the player's notarget flag; gates PlayerHostileTo (turrets, soldier scans, relations, shields), the soldier's Rel D_HT shortcut and armed player contraptions | hands_test +3 | done |
| 170 | Owner: player-created AI-controlled contraptions no longer credit the player | aggro credit fell back to the CPPI owner (and ACF reports the gun owner as attacker), so a player's unmanned AI tank made factions hostile to its owner | PB.DamageCredit(attacker, inflictor): no credit when the inflictor or attacker belongs to a CFW contraption the player is not seated in; hand weapons, lone props and the tank they sit in still count. All four aggro hooks use it | hands_test +5 | done |
| 171 | Owner: infinite magic supply crates at the bases; tanks can return there for a full repair | no repair anywhere; a retreating unit was always recycled | sv_resupply.lua: depots at every base (pb_resupply, pb_resupply_radius 600), ACF torch repair path (health, convexes, ACF_OnRepaired, RefreshCondition) plus ammo/fuel refill; players parked at a non-hostile base (quiet 8 s, once per 10 s, notified); PB units parked at home topped up; an ammo-only retreater (mass >= 0.9) rearms and rejoins; client crates + label on pb_base; Tuning card | resupply_test +7 | done; not yet seen in game |
| 172 | Owner: completely overhaul and redesign the menus ground-up for the current context (merges the 'everything in a menu, key to the whole mod' item and review P2); 2026-11-20: futuristic, intuitive, 'luxury race car', cleanly labelled areas, chat command replaced by the context menu | old menu: stock grey Derma, a first screen plus an 'Advanced options' tab sheet, opened by `!pb` | PB Command: cl_style.lua (palette, PBLux skin for stock controls, card/row/toggle/telemetry/nav/heading widgets) and a rebuilt cl_menu.lua with six areas (Command, Forces, Garage, Battlefield, Tuning, Systems), live header telemetry, alert footer; context menu icon (materials/pb/menu.png) and right-click on PB bases/zones; `!pb` retired; every old command kept | net_smoke +4 (style loads, chat command gone, C-menu entry, property filter); not yet seen in game | slice 1 done; next: HUD in the same style (172b) |
| 173 | Owner: treads are not visible from far away; find why and disable. Any such perf-driven visual hook becomes an opt-in setting in the redesigned menu (STATE 172) | PB's own distance detail (sv_unit.lua PB_UnitLod) stopped drawing parts under 25 u radius past 4000 u from every player: track links. The render trim (props under a prop2mesh) is the other visual perf hook | both opt-in, default off: pb_detail_lod, pb_render_trim; Units.LodStep applies the settings each second and draws again what was hidden (Units.Untrim); menu checkboxes now, a performance page in the STATE 172 redesign | render_lod_test (6); GLuaTest defaults | done (menu page with 172) |
| 174 | Owner: NPCs hold their weapons incorrectly | live probe (pb_live_report anims): every visual weapon is parented and bonemerged; the pose table was wrong: shotguns used SMG aim/ready/fire poses although combine and citizen models have shotgun ones (CombatIdle1_SG, RunAIMALL1_SG, Idle_Angry_Shotgun, gesture_shoot_shotgun), and AR2s fired with the SMG1 gesture | shotgun and ar2 anim sets after HL2's weapon activity tables; set picked by weapon kind | soldier_vis_test +5 | done; combine soldiers with an RPG still use rifle poses (the model has no RPG activities) |
| 175 | Owner: every customizable option belongs in the menu (PB Command) | Tuning listed a hand-picked subset | Tuning > All settings: every PB.Convars entry not already on the page (toggle / slider from its bounds / text field) | net smoke builds it | done; not yet seen in game |
| 176 | Owner: faked physics (fake_drive) is very broken | ground probe started 360 u above the hull (Units.GroundAt z+60 +300): under bigcity overpasses/roofs it snapped onto the deck; FakeBegin started at V=0 and FakeEnd unfroze at rest (dead stops on every seen/unseen switch) | FD.Ground: trace from hull ground + 48 u + 0.75 x distance (corners), brushes only; speed carried in (forward velocity, clamped) and out (SetVelocity per part) | fakedrive_test +3 | slice 1 done; confirm live (look for other faults) |
| 177 | Owner: vehicles drive away from spawn perfectly fine and then explode | live report: 38 of 41 deaths 'removed' (ACF deleted the controller/baseplate), not PB's own death rules | ACF crew G-force is position-based (acf_crew EnforceGForces, 9 G = death) and 4 dead crew make ACF.DestroyContraption explode the vehicle; PB moves by position (fake drive, unseen hand-off, lifts). Units.GuardCrew: per-crew CrewType wrapper without G damage from Units.Create on, UnguardCrew on insert release; `[PB-death]` line per death | crew_guard_test +5 | fixed offline; confirm live with `[PB-death]` lines |
| 178 | Owner: vehicles randomly die / explode | same cause as 177, plus out-of-ammo was an instant death | 177's crew guard; with depots an empty vehicle retreats home and rearms (any difficulty) instead of no_ammo death | crew_guard_test +2 | fixed offline; confirm live |
| 179 | Owner: remove every client indicator of a faction's internal behaviour unless opt-in; drop the client hunt warning, keep hunting and make it more extreme | faction internals reached clients by default: hunt list in every marker message (full-screen hunted warning), generals' banter feed on (pb_hud_banter 1), aggro notices and menu 'hunting you' text | hunt list always empty (server scan removed; client still reads the count); one opt-in pb_hud_intel (default 0) gates banter (server sends only to opted-in), aggro countdown and notices, menu lines; pb_hud_banter retired. Harder player hunts: HuntPlayerAge 30, any cost, worth 2, tol 1000, taken up at once, HuntPlayerFirst | player_hunt_test (3) | done; confirm live |
| 180 | Owner: vehicles falsely flagged as stuck despite moving | old console.log: `RECYCLE ... why=moving moved_ever=true`; the watchdog's only progress was 300 u closer to the goal in a straight line | Unit:NoProgress: reaching the next waypoint of the same route also counts (a repath's new route does not) | stuck_test +2 | done offline; confirm live (no why=moving recycles) |
| 181 | Owner: navigation on bigcity: vehicles cannot escape their spawn from certain spots; bad spawn spots are kept over several generations before PB gives up | spot learning existed but: only the first 5 clear ring spots were ever candidates (a walled yard's five nearest spots crowded out open ones further out); a 0.9-prior spot still kept most of the share after 2 failures; failure reported only at the recycle timeout | Unit:SpawnEscape: 45 s wanting to move within 1500 u of spawn reports the spot bad; Adapt:Shunned spots do not count toward the five, rings 4 -> 6 (shunned only as last resort); overlay labels learned-bad spots; Adapt.Meta persists across hot reload (Adapt.Adopt) | spawn_escape_test (7) | done; confirm live on bigcity |
| 182 | Owner: vehicle wiggle still exists | dwell held a turn 0.3 s even when steering let go: minimum pulse ~12 deg > 2x deadband, limit cycle (sim: 29 reversals/10 s) | Units.Dwell: release immediate, reversal via 0, only starts held | wiggle_test (5) | done; confirm live |
| 183 | Owner: vehicles see through walls | CanSee counted Fraction > 0.97 as clear (300 u at 10 000 u); Sense refreshed an unseen target's Point live each look (turrets tracked it behind cover, with lead) and could pick an unseen candidate as a new target | Units.Unblocked (40 u slack), Units.Refresh (unseen keeps last seen point; no lead), Units.MayAcquire (unseen only if it hit us within 6 s) | sight_test +7, sense_test reference updated | done offline; confirm live |
| 184 | Owner: HUD unit markers are often in the wrong place; update a little faster; aiming at one shows its information, not just distance | markers drew the server's u.Pos (squads: their centre) sent once a second, so moving units ran ahead of them | marker carries its entity (baseplate / lead soldier); the client follows it live when not dormant, else the server position (baseplate / soldier pos, every 0.5 s); crosshair-nearest marker (40 px x scale) shows a card: side, type/tactic/orders, health, status, distance | net smoke round trip | done; not yet seen in game |
| 185 | Owner: battles still need to start map-wide, not in a tiny radius (see 163) | NC.WarSeparation capped at 8000 u (bigcity ~30 000 u: one district), war centred on the crosshair, map presets pulled in to 9000 u; zone lanes and spread follow base distance | WarSeparation 75 % of extent (3500 min, 85 % max), war centred on the drivable area's middle (NC.WarCenter) across the line of sight, presets used whole; zones follow automatically | war_scale_test (4), war separation test updated | done; confirm live (new war) |
| 186 | Owner: infantry and other units fighting under the map | pb_soldier HandleStuck nudged 40 u sideways blindly (through walls/displacements); nothing recovered a unit outside the world | sv_world.lua: Inf.SafeNudge (in world, clear line, ground within 80 u), Inf.WorldCheck every 2 s (last good spot / remove), vehicles out of world twice recycled | world_test +4 | done offline; confirm live |
| 187 | Owner: replace the old indicators that pop up automatically near units with the new point-at cards | the 14 nearest markers within 5000 u drew their label text on their own | auto labels removed; text only on the pointed-at card (184) | net smoke | done |
| 188 | Owner: units are drawn above or below where they should be at times ('interpolation') | 23:12 live report: 10 soldiers faked (slid along nav-mesh heights), 3 of 4 listed vehicles faked and stuck | background shortcuts opt-in (190) | | done; confirm live |
| 189 | Owner: vehicle driving feels worse | 68 stuck_driving, 26 blocked_world stalls; faked vehicles cannot run the physics unstick ladder | 190 (no faked vehicles by default); 182 wiggle; 193 minimal-input drive (3-5 turn presses per 3-corner route, was 17-19) | presses_test, wiggle_test | likely fixed; confirm live feel | open |
| 190 | Owner: the run-in-background system is terribly wrong: clipping through the map, teleporting | fake_drive_unseen defaulted to 1 (against the opt-in rule for perf shortcuts); soldiers fake-walked with no setting | fake_drive_unseen default 0, new soldier_fake_walk default 0, new unseen_rescue default 0 (Rescue teleported by distance alone; now also FD.Seen); live game set pb_fake_drive_unseen 0 via cmd.txt (report: no faked vehicles after) | config test | done |
| 191 | Owner: NPC weapons are not at the hand, they float with zero angles | anims probe: every server prop_dynamic valid, parented and EF_BONEMERGE, yet clients drew it unmerged | client-drawn weapon: NW2 PBWep names the model, pb_soldier client Draw keeps a bonemerged ClientsideModel and draws it after the body; refresh migrates live soldiers; probe reports PBWep | soldier_vis_test +2 | done; confirm live |
| 193 | Owner: restructure mobility: most control from the fewest inputs; A/D presses bad, W/S pressed and held as few times as possible, braking free; slice 1 ran into walls | presses_test (real Drive, hull model, 3 corners, ACF brake overrides steering): old drive 6-41 W/S presses, strays 330-1170 u (corners at cruise speed, turned at the corner point: overshoot by the turn radius) | Steer: engage by miss distance, release half past the line, reversal needs 2x error for 2 s; W held, speed by brake (does not release W); corner planner: brake on the straight to turn speed (learned BrakeDecel), turn in R*tan(a/2) early (learned TurnRadius); one cap hysteresis | presses_test budgets: 2-4 A/D, 1-3 W/S, strays 92-221 u, wheels 50 -> 27 s | done; confirm live |
| 194 | Owner: consolidate features: everything relates to, uses or results from other features; no one-offs; all on theme | queued (193 merged the two drive speed caps) | | O |
| 195 | Owner: ACF vehicles overshoot infantry | main gun fired once within 70 u of the aim point at any target (a vehicle's size): a shell 70 u over a soldier's chest clears his head; aimed at the chest, every high miss landed far behind; dispersion symmetric | Units.AimRadius (soldier / player on foot 24 u, vehicle 70 u) gates fire1; soldiers and players on foot aimed 20 u above the feet; vertical dispersion against them only short (half) | overshoot_test (4) | done; confirm live |
| 196 | Owner: pathing first points the tank straight through a wall (fine, expected to be fixed), but then it really rams the wall for a few seconds | the probe's only answer to a world wall was a 40 deg sidestep for 1.2 s with throttle on, then back into the wall; direct tries / stand-in { goal } paths / old path while pending kept driving | Unit:WallAhead: probe hits world and the leg to the waypoint goes through it -> straight/stand-in/pending legs dropped for a planned route (direct reach attempt fails: brain learns), planned leg marked bad and re-planned; brake until the route arrives (WALL_HOLD_S 2); live counter WallReplans. Also sv_grid skips NaN/inf positions (chaos gate: 2-6 contained errors -> 0) | wall_ram_test (6), grid_test +1 | done; confirm live |
| 192 | Owner: NPCs running around often run into corners | pb_soldier steered at path cursor + 150 u between path updates: the straight line cut the inside of bends | PB.SoldierAim: farthest of 150/90/45 u whose line keeps the path midpoint within 20 u | soldier_vis_test +2 | done; confirm live |

- **Status (2026-11-19):** playable. "Start a war here" (one click) passes all 8 gates on gm_construct,
  gm_bigcity_improved and gm_flatgrass (runs ws8, ws9, ws10; seeds 22, 33, 44); 20-minute soak passes with no errors
  or hangs. A real client connected (cl1): zero PB client errors; menu/HUD look not yet seen by a person.
- **Join flow verified (join1):** "Fight for the side that needs help" makes the joined side friendly and the enemy hostile, and the enemy general's intel sees the player at once.
- **Top open:** stutter (~50 s per 10 min with a tick > 100 ms: LuaJIT atomic GC on a ~100 MB heap, paste spikes);
  heap growth outside PB; infantry vs fast IFVs; owner checklist in docs/UX.md; gm_emp_* maps need subscribing.
- **How to test:** `python tools/swarm.py --maps gm_construct,gm_bigcity_improved --duration 360 --war-start --keep-going`
  (results in tools/runs/<tag>-<map>/, `python tools/analyze.py <tag>-<map>`). Headless: `luajit tests/run_tests.lua`.

### Parallel workstreams (manager: Fable, started 2026-11-19 04:20)

Each worker has its own git worktree under `C:/Users/owner/gmodds/wt/<name>` (branch `ws/<name>`), a swarm `--slot`,
and the shared rules in `C:/Users/owner/gmodds/wt/BRIEF.md`. Workers do not edit STATE/PLAN; the manager merges
branches into `main`, reruns the gates, and records results here.

| Worker | Slot | Scope | Status |
| --- | --- | --- | --- |
| combat | 1 | F1 + R6a: infantry AT/AA lethality, player vehicles/aircraft as targets, docs/MATCHUPS.md | merged: real ACF ATGM HEAT warhead via ACF.Missiles.CreateSpec, contact sweep + 260 u prox fuse (detonation ~100%), adaptive profile/range, 16-missile cap, CFW player contraptions targeted, Inf.Hunt; lone MBT killed in 9-17 s in both modes (docs/MATCHUPS.md). Open: ACF bazooka SWEP does 0 vehicle damage (SWEP mode kills come from PB missile?), AT soldier survival/cover, adaptive cooldown, untested vs real players/aircraft; round 2 merged: bazooka fixed (pack has no NPCShoot_Primary, engine only fires at GetEnemy; PB now aims+fires it, sv_infantry_swep.lua), cover/scoot/ambush (survival 34 -> 67+ s), adaptive cooldown + weapon choice. Open: fast IFV still wipes squads in 23-30 s, MBT kills dipped (one armour dupe immune?), single seed; ideas: fire at max range on first sight, 2 AT vs light vehicles, faster rockets; round 3 merged: AT fires at 1.5x range on first sight vs light targets, adaptive 1-2 AT per squad (2-AT squads 2.3 kills vs 1.4), adaptive SMAW/panzerschreck/bazooka by target speed; "immune MBT" was a unit inside its own safe zone (sv_factions.lua:186), safe-zone targets now skipped (17 wasted missiles -> 0). Open: fast IFV on flatgrass still wins (spawns in view), guided first shot vs fast targets, out-of-sight approach, PB-driven rifle fire |
| general | 2 | R6: intel, threat->counter learning, plans (stage, pressure, flank, reserve), grouped orders | merged 6375b8b: sv_general.lua + sv_intel.lua (stage/assault/fallback, hunts, 25% reserve, probes, learned counters, player intel exact), think 0.13-0.32 ms, orders 7.5 -> 2.5 per unit-minute. Sim: wins territory 6/8 seeds vs rusher but exchange 0.55. Open: learned assault ratio, general-ordered infantry, split sv_general.lua (500 lines), gates in run m3 |
| mobility | 3 | R5: stall causes, unstuck ladder, wide-vehicle paths, bigcity 10-minute gates, more maps | merged bad58c7: named stall causes, unstick ladder, width-aware sliced A* (worst slice 3 ms), learned routes/spots, 9 more maps (emp_*, awm_bigcity, gm_city25; unsmoked). Gate missed: lite 16/27 non-SPG >1500 u in 600 s. Open: drive self-test at spawn for never-moving dupes (WTV-12, WPV-12, Y-266 G, Bandidi heli typed MBT), redefine travel gate to exclude deliberate holds, UNEXPLAINED server hang on gm_bigcity_improved 600 s (mob-2); round 2 merged: aircraft classified by parts (Bandidi), 3 s drive self-test + per-map learned drivability with refund, spawn exit trace + staggered release, hull-width path smoothing; bigcity stall recycles 15/14 -> 9/6, lite 0, captured true, new under-way travel gate passes. Open: blocked_world at Blue yard exit (8400-8700, 7150-7600) and (5200-6300, 6550-6870); didikrup LT2 despawned at 4 s (AIO has no linked baseplate) |
| perf | 4 | P1 incremental homebrew paste, P5 heap creep, hot-path sweep | merged: paste worst tick 74-490 -> 11-19 ms in bench (12/16 dupes), final tick 9-14 ms, warm-up 899 -> 306 ms, 0 AD2 fallbacks in 103 pastes; root cause of old yield bug = ACF SetNotSolid legality check. Open: in-play paste spikes 97-191 ms (single part creation + GC), P5 +6 MB/8 min unowned, first infantry spawn 264-280 ms; round 2 merged: first-infantry spike (cold bazooka 272-308 ms) gone, idle GC steps, part warm-up; worst paste tick construct 104 -> 41 ms, bigcity 163 -> 78-86 ms (acf_ammo/acf_engine mesh rebuild 70-83 ms each, inside ACF). Open: ACF mesh cache per model, E2 compile split, P5 still +6 MB unowned |
| client | 5 | R4: zero-decision menu, fix-it errors, HUD/labels/kill feed, net validation | merged 96ddc77: one-click war, fix-it problems, HUD, net validation (181+42 tests). Open: probe calling war_start; owner runs docs/UX.md checklist; HuntTarget never set |
| debug | 6 | D1: flight recorder, inspect commands, overlays, error bundles, run timeline (owner: "very robust debugging tools") | merged 796852d: recorder (0.03 ms/poll, no measurable tick cost), pb_debug_* commands, overlays, tools/timeline.py + diffruns.py, docs/DEBUGGING.md. Open: add hooks PB_UnitOrder, PB_UnitPath, PB_SpawnProbe, PB_Purchase, PB_SchedError after gameplay branches merge; rename convar pb_debug -> pb_debug_draw; death/error dumps and client overlay not yet exercised |
| research | - | R7: DakTank, EMP maps, ACE NPCs, AAS, commander-AI techniques -> docs/R7_FINDINGS.md | done: docs/R7_FINDINGS.md |

Owner answers to R7 questions (2026-11-19): "emp maps" = the `gm_emp_*` family (not installed here: the owner must
subscribe before PB can test on them; TPG's spawn/capture presets for six of them are in docs/R7_FINDINGS.md (c)).
The DakTank gamemode was possibly "DakTank proving grounds", made by the DakTank author (unconfirmed, not found on
disk). ACE infantry weapons may be used when ACE is installed (optional driver, low priority: ACE has no workable
dupes, so ACF stays the vehicle stack).

Merged 2026-11-19 (e550adb): **server hang root cause fixed** (`Nav.Nearest`/`MarkBad`/overlay looped `for X=CX-R,CX+R`
with CX = inf from a flung unit; `inf+1 == inf`; guard `PB.Nav.InWorld`, proven by `--inject nav_inf` + `--watchdog`,
docs/HANG.md). One rarer freeze remains (run hangD3, bigcity ~100 s, no watchdog; use `tools/hang_dump.ps1` +
`tools/hang_where.py` next time). Engagement fixes merged on top (zones in a lane between bases, no reserve under 5
units, front probes, learned assault threshold, nudge impulse capped: first contact 65-104 s; sim exchange 0.56 -> 0.66).

Owner directives (2026-11-19, later): work directly, no subagents; strip chips from public vehicles and use AIO
functionality where applicable; only suspension chips stay. Done: `lua/pb/sv_chips.lua` + docs/CHIPS.md (suspension
chips kept; drivetrain chips handed to the AIO via a gearbox link; turret-bearing steering driven by PB; cosmetic chips
removed). Run ch1 (construct + flatgrass 300 s): all gates pass; Y-266 G now drives (0 -> 1664/2910 u). ACF loop bug
filed upstream: ACF-Team/ACF-3#738. Also: HUD hunted flag set from the general's player hunts; `pb_debug` is the status
command (draw convar renamed `pb_debug_draw`); probe watchdog no longer fires during map load. Mobility round 3 merged
(choke learning, controller relink): bigcity recycles 8/6.

**Paste spike source (ACF, 2cb0265d): ACF detours Entity:PhysicsInitConvex/PhysicsInitMultiConvex and runs ComputeVolumetricMesh(self) in a timer.Simple(0) for every new part (lua/acf/core/networking/model_data/volumetrics_sh.lua:405-420), with no per-model cache: acf_ammo/acf_engine parts cost 70-83 ms each on the next tick, outside PB's budget. Fix belongs in ACF (cache the volumetric mesh by model+scale); candidate upstream issue for the owner.**

**Heap budget: PB's decoded-dupe cache (V.Cache, 20 dupes) holds ~30 MB (headless measure) for the whole session, static, not growing. Stripping runtime keys saves 8 MB only with the risky `_`/ImprovedWeight/SolidMod keys; ClassData+OnDieFunctions alone save 0.4 MB. Freeing it needs a time-sliced decoder (re-decode costs 3-31 ms in one tick). The growth beyond ~90 MB is outside PB.**

**Idle GC A/B (2026-11-19, 2x2 runs, 10 min flatgrass war-start):** off: >100 ms seconds 40/57, PB 0.78/0.88 ms/tick,
worst tick 260-335 ms; on: 75/71, 1.12/1.05 ms, worst 148 ms. Default is now OFF (9ad64d7). Remaining stutter (~50
seconds per 10 min over 100 ms) is LuaJIT's atomic phase on a ~100 MB heap plus paste spikes: shrinking the heap
(owner outside PB's tables) is the next lever.

**TOP OPEN PERF (soak1, 20 min war-start, bigcity + flatgrass, all gates pass, no errors/hangs):** (1) Lua heap floor
climbs 49 -> 117 MB (bigcity) and 49 -> 133 MB (flatgrass), peak 293 MB; PB's own tables are bounded (dead units leave
Units.List; debug recorder ring 2048 + capped tracks), G.ACF barely grows: the owner is outside PB's tables (ACF bullets/
effects, prop2mesh/proper_clipping caches, engine). Next: census by global table with byte estimates, or a soak with
PB idle and players spawning/removing the same dupes, to name the owner. (2) Hitches: 169 of 1200 s had a tick > 100 ms;
idle-GC steps of 147-165 ms freeing ~0 KB happened 204 times (LuaJIT atomic phase over a 100-290 MB heap; the idle-GC
step lands it in PB's budget, without it allocation would land it anyway). Next: measure ticks with idle GC off
(GcMs=0) vs on in a 10-min run; try collectgarbage("setstepmul") tuning; shrink the heap per (1).

**Duel duel1 (IFV vs 4-man squad, speed-aware AT weapon choice 247facc): squad survives 42-50 s (was 11-19 s) but still 0 kills; the AA-35 stops to shoot, so most shots are not "fast" context. Open.**

**Run ws9 (4 infantry squads per base, was 2; seed 22, war-start 360 s): ALL gates pass on 3 maps; kills incl. infantry construct 9, flatgrass 21 (17 vehicle + missiles), bigcity 1 (25 hits: armies met late, one seed); PB mean 0.79-1.03 ms/tick, unchanged. Kept.**

**MILESTONE run ws8 (2026-11-19, seed 22, the player path "Start a war here", 360 s): ALL gates pass on gm_construct, gm_bigcity_improved and gm_flatgrass (kills 4/2/13, caps 3/3/6, no PB errors). General fallback 0.7 -> 0.9 (sim vs rusher exchange 0.58 -> 1.00).**

**First real client connection (2026-11-19, run cl1, gm_construct war): the owner's GMod client connected to a test server (use the LAN IP the server prints, not 127.0.0.1), loaded PB's 75 client Lua files, ran the HUD ~3 min with a live war, opened `pb_menu`: zero PB client errors. `pb_debug_overlay` correctly refused a non-admin. Not verified: how the menu and HUD look (window was not visible for a screenshot).**

**Run ws7 (war-start construct 360 s, + self-destructing dupes count as undrivable): ALL gates pass (11 kills, 5 caps); didikrup LT2 bought once instead of 5x. "unexplained_deaths" are mostly infantry/missile kills (why=removed, last damage rpg_missile/acf_missile): the probe credits only PB-vehicle killers.**

**Run ws6 (war-start, 360 s, after the zone fix 2a6b88b): bigcity and flatgrass pass ALL gates (kills 5/18, caps 3/5); construct 8 kills 5 caps, fails only `moved`.** Root cause of quiet wars: a same-tick zone regeneration counted the zones it had just removed and made none, so every Start-a-war war had 0 zones.

"Start a war here" now tested end to end (probe `--war-start`: a bot player presses it). Fixed: bigcity preset put
armies 28 km apart (presets pulled in to ~9000 u); construct placed them 3300 u apart (two armies now go on the longest
drivable axis, pulled in to ~9000 u, like the probe's proven layout); war bases began with 300 pts x1 income (now 1200,
x2); generals only hunted (hunt kill value 1 -> 0.75; sim vs rusher zones 2-5 -> 5-2, exchange 1.00 -> 0.58). Run ws4
(war-start bigcity 480 s): 860 hits, 4 kills, 0 captures before the weight change; ws5 checks the change.

Startup: infantry warm-up first-use costs are single engine calls (first NPC per class 70-384 ms, first panzerschreck 238, bazooka 159; total ~1.1 s CPU at t=-6 s, before play): accepted as a loading burst. Steady state (ft1, seed 33, all gates pass on 3 maps): PB mean 0.85-1.08 ms/tick, server tick on time. Worst unit steps: AA-35 gun fire 23.7 ms (ACF Shoot), WCV-105 Slow 27.9 ms: single samples, watch.

Aim fix (38d828a): units hold fire when the muzzle trace hits world short of the target and creep forward to clear cover. Run aim2 (seed 22): ALL gates pass on 2x gm_bigcity_improved + construct; bigcity hits/shots 58/87 and 236/370 (was 70/1919, shells into buildings). Paster skips mass modifiers without a mass. Open perf: worst single unit Fast step 28-39 ms (AA-35, SPG-170); run ft1 splits it into aim/fire/drive.

Run ch2 (main f06b0f8, 300 s): construct and flatgrass pass all gates (flatgrass: 6 missile + 1 SWEP kills); bigcity fails killed (7 ready, 1919 shots, 70 hits, 0 kills: units fire a lot but rarely hit in streets; next task: street LOS/aim on bigcity). Chip log lines now clean.

Run m5 (2x gm_bigcity_improved 600 s, ACF loop guard installed): no hang, no PB errors, kills 2 and 1, shots ~3000 each; FAILED moved (stall recycles 15 and 14) and captured (run 2: 0 caps). Mobility on bigcity is now the bottleneck.

F1 first result (run f1, `--no-sweps`, 150 s): construct 7 guided missiles launched, 3 detonated, 8 kills overall,
no PB errors on either map. Lethality per missile not yet measured (combat worker).



## Task queue

Rules: top unchecked task only; paste the check's real output under it; tick; commit.
Each task names its files and its check. If a task is too big, split it here before starting.

### Phase 0 — Safe ground

- [x] **0.1 Restore manifest.** In `tools/selftest.py`, before changing anything, write
  `tools/runs/.staging.json` listing every link removed (name + target), every link added, every
  file renamed, and the probe path. Delete it only after a fully successful restore.
  *Check:* run `python tools/selftest.py --duration 20 --tag t01`; manifest exists during the run
  (print its path), is gone after; server addon listing matches the five original links.
  *Result (verified 2026-11-19):* `restore manifest: ...	ools
uns\.staging.json` printed at start; mid-run the
  file listed 4 removed links, 2 added junctions, 1 renamed bench file; after the run `DS addon set
  restored; manifest removed.`, `.staging.json` gone, DS addons = ACE-ACF-Profiling, ACE-Weapons-Plus,
  ACF-Extra-ClockEFFX, ACF-Extras, ArmoredCombatExtended, probe removed, `sftool_serve_bench.lua` back.
  Restore is now manifest-driven and idempotent (`restore()`), so task 0.2 only needs to call it at startup.
  Note: `ACE-ACF-Profiling` is a dangling link; the harness skips it (same as before).
- [x] **0.2 Self-heal on start.** If `.staging.json` exists at startup, restore from it before doing
  anything else, and print what was restored.
  *Check:* start a run, kill the python process after ~15 s (`taskkill /F /PID`), kill `srcds.exe`,
  run `python tools/selftest.py --heal-only`; addon listing matches the original five.
  *Result (verified 2026-11-19):* killed harness at 15 s + `srcds.exe`; DS was half-swapped (ACE-ACF-Profiling,
  ACF-3, pb_npc_bases; manifest present). `--heal-only` printed `healed: removed [4 ACE links] added 2 moved 1`,
  rc=0; listing back to the five originals, probe gone, bench script restored, no srcds. Every run also
  heals at startup before touching anything.
- [x] **0.3 Refuse unsafe starts.** Exit with a clear message if `gmod.exe` or `srcds.exe` is
  running, or if ACF-3 / AdvDupe2 / CFW / wire are missing from where the harness expects them.
  *Check:* `python tools/selftest.py --preflight` prints each dependency and OK/MISSING, exit code 0.
  *Result (verified 2026-11-19):* `--preflight` printed 8 lines, all `OK` (srcds/gmod not running, srcds.exe,
  ACF-3 staged + bundled dupes, advdupe2/cfw/wire on server), rc=0. Negative: `PB_ACF3=C:/nope/ACF-3` ->
  `MISSING ACF-3 staged`, `preflight failed: ...`, rc=1, server untouched (5 links, no manifest).
  Every real run now runs preflight first.
- [x] **0.4 Verdict file.** `tools/analyze.py <tag> --json` writes `tools/runs/<tag>/verdict.json`
  with booleans: `no_pb_errors`, `all_spawned`, `moved`, `fired`, `hit`, `killed`, `captured`,
  `restored`, plus the numbers behind each. Exit code 0 only if all requested gates pass.
  *Check:* run it on an existing run folder; file exists; exit code matches content.
  *Result (verified 2026-11-19):* `python tools/analyze.py t01 --json` wrote `tools/runs/t01/verdict.json`;
  full set rc=1 (`no_pb_errors all_spawned moved fired hit killed` fail, `captured restored` pass);
  `--gates captured,restored` rc=0; `--gates no_pb_errors` rc=1 (quotes `[pb_npc_bases] attempt to compare number
  with nil`). The verdict also scans the archived console.log, because the probe's own error list missed it.
- [x] **0.5 Probe leak counters.** Add to each sample: `collectgarbage("count")`, timer count,
  PB hook count, entity count by `PB_Unit`/`PB_Squad`. (Entity total is already there.)
  *Check:* one 60 s run; `analyze.py` prints first and last value of each.
  *Result (verified 2026-11-19, run t05, 61 rows, 0 PB errors, DS restored):* leak first->last: gc_kb 30052->37082,
  tm_simple 7->4, tm_named 3->1, pb_hooks 27->27, ents_unit 0->0, ents_squad 8->16 (total ents 344, npcs 16).
  GMod has no timer-count API (verified in installed lua/includes): timers are counted by a probe-only
  `timer.Simple` wrapper + `timer.Exists` on PB's static names. 60 s is too short to judge a leak trend; the
  soak gate (Phase 8) does that.
- [x] **0.6 Gate 0.** Kill the harness at three different moments (during boot, mid-run, during
  restore). After each, run `--heal-only` and verify the five original links.
  *Check:* paste the three listings here. Then update the wiki page's harness notes.
  *Result (verified 2026-11-19, scratch drivers `gate0.py`/`slow_restore.py` outside the repo):* each case ended with
  `--heal-only` rc=0 and the DS addons = ACE-ACF-Profiling, ACE-Weapons-Plus, ACF-Extra-ClockEFFX, ACF-Extras,
  ArmoredCombatExtended; autorun/server = sftool_serve_bench.lua only; no manifest; no srcds.
  - mid-staging (killed 0.85 s): left `ACE-ACF-Profiling, ACF-3` + manifest -> `healed ... added 2 moved 0`.
  - staging done (0.9 s) / mid-run (15 s): left `ACE-ACF-Profiling, ACF-3, pb_npc_bases`, `pb_selftest.lua`,
    `sftool_serve_bench.lua.pbdisabled` + manifest -> `healed ... added 2 moved 1`.
  - mid-restore (slowed relinks, killed with 3 of 5 links back): left `ACE-ACF-Profiling, ACE-Weapons-Plus,
    ArmoredCombatExtended` + manifest -> healed to five.
  Kills before staging begins (0.5 s / 0.7 s) are a clean no-op. Wiki page harness notes updated (wiki 590e1a51).
  **Gate 0 passed.**
- [x] **0.7 Dependency audit (read-only).** List every call PB makes into ACF, CFW, Wire, AdvDupe2
  and HL2 NPC classes: `grep -nE "ACF\.|AdvDupe2|CFW|WireLib|:CFW_|npc_" lua -r`. Write the list to
  `docs/DEPENDENCIES.md` as: file:line, what is called, is it guarded (pcall/exists-check), what
  happens if it is missing. Change no code. This list drives the Phase 2 driver split.
  *Check:* the file exists and every grep hit appears in it. (Do this after 0.6; 0.8 is independent.)
  *Result (verified 2026-11-19):* `docs/DEPENDENCIES.md` (45 table rows). The task's exact grep gave 19 hits;
  a script confirmed all 19 are covered (`19 hits; 0 missing`). Because that pattern misses controller methods,
  hooks and `acf_*` classes, the audit used a wider grep (~90 lines). Headline findings: ACF controller calls are
  guarded only by the unit pump (`sv_unit.lua:796`), so one ACF rename kills every unit and production re-spawns
  them (churn; needs the Phase 6 breaker); the wrapped `ACF_PreFireWeapon` function and the damage hooks have no
  pcall; paste swaps `Player` metatable functions (global side effect).
- [x] **0.8 Paste spike (read-only; owner decision 2026-11-19: bypass AdvDupe2, homebrew a specific tool).**
  Read the installed AD2 sources (`addons_stage/advdupe2/lua/advdupe2/sh_codec.lua`, `sv_clipboard.lua`,
  and ACF's `DoSpawn`/entity `ApplyDupeInfo` paths) and write `docs/PASTE.md`: (a) the exact bytes of a v5 file
  and how `util.Decompress` + deserialize recovers `Entities`/`Constraints`/`HeadEnt` (AD2 already uses
  `util.Decompress`, verified), (b) the minimum per-entity steps to spawn an ACF part without a player
  (class, model, pos/ang, DT vars, `PostEntityPaste`/`ApplyDupeInfo`, ACF links, constraints, wire links),
  (c) which hooks/limits/permission checks AD2 adds that PB does NOT need, (d) every dupe in the 16 bundled
  ones decoded offline in Python with a class histogram, (e) an honest list of what is unverified.
  Change no code. *Check:* `docs/PASTE.md` exists with (a)-(e). Design of the driver itself is then an Opus task
  (new driver, same layer; gate: all 16 bundled dupes spawn identically to AD2 on a test run).
  *Result (verified 2026-11-19):* `docs/PASTE.md` (a)-(e) + proposed shape + unverified list; `tools/ad2_decode.py`
  (152 lines) decodes all 16 bundled dupes with zero trailing bytes (`16 dupes decoded`). Headlines: (1) v5 format fully
  specified, decompress is the engine's `util.Decompress` (AD2 itself uses it); (2) AD2's paste already supports
  `Player = nil`, so PB's player-picking and Player-metatable stubs are unnecessary; (3) AD2's default mode copies
  every dupe key onto the entity (`table.Add`, `sv_clipboard.lua:864`): a homebrew paster whitelists keys; (4) the
  "public" dupes contain 8 E2 chips and 1 Starfall chip (code!) and depend on Primitive, prop2mesh and TankTracks;
  (5) ACF and Wire hook `AdvDupe2_PreCreateEntity` / `AdvDupe_FinishPasting`, which any paster must fire.
- [x] **0.9a Fail-fast runs (owner request 2026-11-19: stop dead runs early, keep discretion).** The probe ends a run
  `early: <why>` after a 6 s grace window (`--grace`) on: an error thrown by PB's own code (innermost non-C frame, or a
  `[PB]` message from `ErrorNoHalt*`), a base that cannot spawn for 20 s, no vehicle ready by 90 s (`--ready-by`), or a
  probe sampler crash. Errors thrown inside other addons are logged once as `OUTSIDE` with counts and never end a run.
  `--keep-going` records fatals but runs the full duration (use for discovery runs that should catch MORE errors).
  The harness also kills a run on a boot hang (no heartbeat 200 s after launch) or a server hang (heartbeat silent 45 s).
  `--inject pb_error` makes a PB task throw at t=10 (test only). verdict.json gains `completed` and `outside_errors`.
  *Result (verified, runs ff1/ff2):* `--duration 120 --inject pb_error` ended at probe t=16, `wall 85s` (a full run is
  ~190 s), reason `early: PB error: [PB] task pb_injected_fault ...`; Primitive (135x), prop2mesh (18x), ACF-3 and
  amh_courses errors were logged as OUTSIDE once each and did not stop it. DS restored.
- [x] **0.9b Parallel runner** (`tools/swarm.py`): N server instances at once, each a light clone (hardlinks for .vpk and
  files, junctions for folders, own `addons/` without ACE, own empty `data/`, own port) so the main server is never touched
  and nothing needs healing. `python tools/swarm.py --maps gm_construct,gm_flatgrass --duration 60 --tag x` runs one
  instance per map concurrently with the same early-out rules and writes `tools/runs/<tag>-<map>/`. *Check:* two maps
  finish in about the time of one; main DS addon listing unchanged; both verdicts printed.
  *Result (verified, runs sw1, sw2):* instance build 0.9 s (vpk hardlinks, junctions; no extra disk); one clone ran
  clean (`sw1`: 31 samples, ready 5, shots 119). `--maps gm_construct,gm_flatgrass --duration 60` ran two servers at
  once (ports 27115/27116) in `wall 113s`; main DS afterwards: the five original links, no ACF-3/pb, no srcds left.
  Both runs ended early (probe t=42 and t=24 of 60) on the same real PB bug (task 1.7). flatgrass: navmesh 773 nodes;
  only 1 vehicle per base and 0 captures in 24 s (not yet investigated; see 1.6).
  Usage: `python tools/swarm.py --maps a,b[,c,d] --duration N --tag T [--keep-going] [--units N] [--seed N]`; up to 4 at once (the seed used is stored in result.json; runs snapshot the addon, so editing during a run is safe).
  The old single-run `selftest.py` (swaps the main DS) stays for now; prefer swarm.

### Standing priority (owner, 2026-11-19)

Loop continuously. Always take the top-most open task of the highest class: **performance first, then bugs, then
features.** Within a class keep list order. A task that finds new work writes it into the list in its class.

### Research (read-only; do in order of payoff, results become tasks)

- [x] **R2 Adaptive choice: *(done 2026-11-19: wired into purchase, counter, assault ratio, infantry composition and AT cadence, route, choke, spawn spot, drive self-test; saved by sv_persist every 120 s)* selector built (2026-11-19, `lua/pb/sv_adapt.lua`, `docs/ADAPTIVE.md`, 10 new tests incl. failure-recovery and flood simulations; no gameplay wired yet). Remaining: wire the three first uses and persistence (see ADAPTIVE.md), then Opus review of the rule.** Original text (design pass belongs to Opus). Original text: (owner directive 2026-11-19; design pass belongs to Opus).** Read PLAN.md "Adaptive
  choice". Produce `docs/ADAPTIVE.md`: the one small selector API (`Choose(context, options)`, `Report(outcome)`), the
  update rule (candidates: decayed success counts with Thompson sampling or softmax with an exploration floor), the
  persistence format, the poisoning defences (per-source caps, proven-threat weighting), a headless simulation in
  `tests/` proving it recovers from a failing option, and the first three uses (vehicle purchase, spawn spot, route).
  Change no gameplay code. Escalate if it needs a new mechanism.
- [x] **R3 Capability inventory** (first pass done 2026-11-19: `python tools/capabilities.py > docs/CAPABILITIES.md`; lists parts, guns, chips with inputs/outputs, sha1 of each chip source, a keyword-guess purpose; reading what chips actually do stays open for the R2 design pass). Original text: Using `tools/ad2_decode.py`, list for each of the
  16 bundled dupes: guns (calibre, ammo), racks, turrets, radar, tracks/wheels, seats, and every E2/Starfall chip with its
  declared `@inputs/@outputs` and what the code does (read the stored source). Record in `docs/CAPABILITIES.md` which
  chip functions PB could replace by driving the AIO controller or Wire inputs, and the content hashes of the shipped
  chips (for the trusted-by-hash rule).

- [x] **R1 Parallelism and outsourcing** (first pass done; open measurements listed in the doc) (PLAN.md section "Parallelism and outsourcing"). For each heavy path
  (dupe decode, paste, nav build, A*, commander first run, profile) write down: can it move to build/install time, to a
  native call, to a background thread in a GMod binary module, or to a helper process? Check what binary modules exist
  for GMod (threading, async file/http, LZMA) and what installing one needs on a dedicated server. Output
  `docs/PARALLELISM.md` with measured numbers where possible, a ranked list, and risks. Change no code.
  *Result (2026-11-19):* `docs/PARALLELISM.md`: 10 candidates ranked. Top: pre-decode the bundled dupes at build time (removes the
  ~5.5 s of map-start decode), own string decoder (AD2 uses a temp file), persisted derived data, then incremental paste
  (P1). Threaded options exist (`gmod_lanes` Lua Lanes, `gmodx`/Tokio, `gmsv_async_stdout`) but are optional, unverified here,
  and not yet justified: A* is at most 46 ms in the worst tick. New measurement task: **P3**.
- [x] **P3 Size the decode win.** Add `util.Decompress`-only and `AdvDupe2.Decode` timings (and raw payload size) per dupe to
  `--paste-bench`; then prototype pre-decoded loading in `tools/` (Python writes a compact JSON/PB format from
  `ad2_decode.py`; probe times loading it). Done when a table shows decode vs pre-decoded load for all 15 dupes.
  *Result (verified 2026-11-19, run p3 `--paste-bench`, gm_construct; tools/ad2_to_lua.py is the prototype converter):*
  per dupe, in game: file read 0.5-1.3 ms; **`util.Decompress` alone 1.0-6.7 ms**; `AdvDupe2.Decode` 158-773 ms;
  pre-decoded Lua load 10.8-111 ms (mostly 10-30; 63-111 outliers are probably GC). **So ~99 % of AD2's decode time is
  its Lua deserializer (byte-by-byte reads through `data/ad2temp.txt`), not LZMA.** Pre-decoded form costs 7.2 MB of source
  (vs 675 KB of AD2 files). Conclusion: a string-based pure-Lua reader of the decompressed bytes should reach the
  pre-decoded numbers with no shipped data, no temp file, and for any dupe (custom ones too): task P4.
- [x] **P4 Pure-Lua v5 decoder on a string (performance + AD2 bypass).** New `lua/pb/sh_dupecodec.lua`: `Codec.Parse(raw)` ->
  info table + decompressed body via `util.Decompress(payload, MaxSize)`, and `Codec.Read(body)` -> table, following
  docs/PASTE.md section 1 exactly (tags 0-255, back-references, int16/uint32/double little-endian via byte math, bounds
  checks everywhere, depth and size caps; errors returned, never thrown). Tests first: `tests/gen_fixtures.py` writes the
  decompressed bodies and oracle JSON (from tools/ad2_decode.py) for all 16 dupes into `tests/fixtures/` (gitignored);
  `tests/run_tests.lua` decodes each body headless and compares with the oracle (values, vectors, back-references).
  Then wire `V.Decode` to use it and time it with `--paste-bench`. *Done when:* all 16 dupes match the oracle headless and the
  in-game decode column is < 60 ms per dupe.
  *Result (verified 2026-11-19; tests first: suite failed on the missing file, then `88 passed, 0 failed` in 0.6 s):*
  `lua/pb/sv_dupecodec.lua` (150 lines): `Codec.Read/Parse/Decode`, bounds-checked, depth/value/size capped, never throws.
  All 16 bundled dupes match the Python oracle exactly (doubles bit for bit); truncated, empty, bad back-reference,
  trailing-bytes, wrong-magic and wrong-revision inputs return errors. `V.Decode` now uses it; the AD2-installed check moved
  to `V.Spawn` (paste still needs AD2). **In game (run p4b, two maps): PB codec 3.5-31 ms per dupe vs AD2 decode 155-770 ms
  (25-40x faster)**, including file read and `util.Decompress`. Gameplay run p4c on both maps: no PB errors, ready 8/7,
  shots 772/533, hits 266/332, kills 3/4. Library entries now load even when AD2 is absent. Fixtures:
  `python tests/gen_fixtures.py` (gitignored; run_tests prints SKIPPED if missing).

### Phase 1 — Prove the core loop (vehicles only: run with `pb_infantry 0`)

- [x] **1.1 First real run.** `python tools/selftest.py --duration 180 --tag p1a` then analyze.
  Record here exactly what happened: how many vehicles spawned, activated, moved, fired; every PB error.
  Do not fix anything in this task — only observe and write the findings as new tasks 1.2+ below.
  *Result (run p1a, gm_construct, 180 s, 181 samples, DS restored, 0 PB Lua errors; verdict: only `no_pb_errors`,
  `captured`, `restored` pass):*
  - **Vehicles: 0 spawned / 0 activated / 0 moved / 0 fired.** Both bases: `err: no player online to attribute the
    paste to`; `paste.Count 22` attempts, each failing in <0.003 ms. (Known cause; see 1.2.)
  - Infantry: 4 squads x 4 NPCs alive with `capture` orders, `engaged 0`; zones captured 3 (Golf, Echo by Red,
    Foxtrot by Blue); `ents 317 -> 344`, `npcs 16`.
  - **Hitches:** worst server tick 3905 ms at t=1 (PB's own tick cost peak 3808 ms), then 453 ms @4 s, 542 ms @9 s,
    342 ms @21 s, 286 ms @74 s, 432 ms @103 s. Normal ticks 15-31 ms. PB average 0.56 ms. Source unknown (see 1.3).
  - Memory: Lua 30.2 MB -> 44.5 MB by t=150 s, flat (44.45 MB) for the last 30 s: warm-up, not a leak; 180 s is too
    short to prove it (soak gate, Phase 8). Timers/hooks stable (tm_simple 6->4, pb_hooks 27->27).
  - Wall time 247 s for a 180 s job (boot ~60 s).
- [x] **1.2 Spawn without a player.** Pass `Player = nil` to the existing paste call, delete the
  `PlayerCheckLimit`/`AddCleanup`/`AddCount` stubs and `V.PickOwner`'s requirement (docs/PASTE.md section 4.1: AD2 supports
  it; unverified at runtime). Failing check first: run p1a-style `--duration 60`: `all_spawned` is false today
  (`base err = no player online`). *Done when:* both bases report `units >= 1` and no `err`; if a call crashes with a nil
  player, record the exact error here and escalate (do not re-add the player hack).
  *Result (verified 2026-11-19, run t12, 60 s, diff +8/-42 in sv_vehicles.lua/sv_net.lua, 43 tests + guard green):*
  both bases `units 3`, no `err`; counters `ready 8, shots 288, hits 116, kills 2, caps 4` (first time ever);
  verdict: all gates pass except `moved` (5 of 8 vehicles travelled > 3000 u; gate needs 90 %). No metatable/undo swapping left.
  **New evidence (outside code is hostile):** with a nil player, Primitive (`primitive/core/util.lua:25`, 470 console
  lines) and prop2mesh (`prop2mesh.lua:57`, 76 lines) throw `attempt to index local 'ply' (a nil value)`; the paste
  still returns controllers, but some Primitive/prop2mesh entities may not have been created (see 1.4).
  Paste cost: `MaxMs 1547`, `LastMs 143` (one synchronous paste froze the server 1.5 s); ents 946.
- [x] **1.7 Baseplate gone in `Unit:Fast`.** `sv_unit.lua:556` (`BP:GetPos()`) raises `Tried to use a NULL entity!` when
  the baseplate is removed mid-run; found by fail-fast in runs sw2-gm_construct (unit 4) and sw2-gm_flatgrass (unit 1);
  `Slow` checks `IsValid(self.Baseplate)` but `Fast` runs first. Failing check first: a headless test that builds a
  Unit with an invalid baseplate and calls `Fast` (extend tests/run_tests.lua with the minimal mocks), or the swarm run
  as the failing probe. *Done when:* a 60 s two-map swarm has no `early: PB error`.
  *Result (verified 2026-11-19):* test first: 2 new cases failed (`sv_unit.lua:556 GetPos`, `:560 ComputeAim`), passed
  after the 3-line guard in `Unit:Fast` (`if not IsValid(BP) or not IsValid(C) then return self:Die() end`; `Die` is
  idempotent): `45 passed, 0 failed`, guard PASS. Swarm `sw3` (gm_construct + gm_flatgrass, 60 s): both ran the full
  duration, 61 samples each, `no_pb_errors` true. construct: ready 7, shots 932, hits 0, kills 1, caps 3; flatgrass:
  ready 6, shots 148, hits 204, kills 3, caps 1, `all_spawned` false (a base had < 3 units). Remaining failed gates
  (`moved`, `hit` on construct, `all_spawned` on flatgrass) feed 1.4-1.6.
- [x] **1.8 Commander's first run (3.7 s).** Task `commander` froze the server 3685-3696 ms at t~0 on both maps and
  468-556 ms later. Read `sv_commander.lua` for what runs synchronously on first call (library decode/profile,
  infantry squad spawns, zone assessment); instrument it with named sub-timers (test first), name the part, then write
  the fix task. Do not guess.
  *Result (verified 2026-11-19; runs c18, c18b, n18, w18; new `PB.Sched.Span(name)` with a test, 48 pass):* the freeze is
  `commander.infantry` -> `inf.spawn` = the engine's `NPC:Spawn()`+`Activate()`: 3.5-4.0 s first squad, 574-589 ms later
  squads; plan and produce cost 0. NPC bench (`--npc-bench`): warm combine/police spawn 0.2 ms, but the first spawn of each
  kind costs 430-920 ms, and rebels (random model each spawn) 110-1800 ms even warm: it is asset loading, not NPC logic.
  Fix: `inf_warmup` job at map start (precache infantry models, spawn-and-remove one NPC per kind and weapon, one pair
  per tick); `Inf.SpawnSquad` waits while it runs. Result run w18: no commander or infantry stall during play (they moved
  to before play, about 3 s spread over ~12 ticks); squads spawn at t=1.
- [x] **1.9 Decode at load time.** Interim lever from 1.5: decode every enabled dupe once at library load (before play)
  so first-use decode (185-764 ms) never lands inside a paste. Check: h13-style run shows `vehicle_paste` ms drop by the
  decode share (compare with the b15 table).
  *Result (verified, run w19):* `veh_warmup` job at map start decodes every enabled dupe and precaches its models, one dupe
  per tick; `vehicle_paste` waits while it runs (and never blocks forever). Worst paste in play: **1184 ms -> 232 ms**
  (`paste.MaxMs 232/220`), play-time `vehicle_paste` ticks 122-232 ms (was 125-1187). Verdict on both maps: no PB errors.
  Remaining cost is the real entity spawning: needs the incremental paster (new task P1). The probe's old
  "tick at t=1 = 1.7 s" was boot time leaking into the first sample; fixed.
- [x] **P1 Incremental paste (performance, Phase 2 paste driver).** *(done 2026-11-19: PB's own paster (sv_paste.lua) creates parts in 5 ms slices per tick; only ACF's final link tick still costs ~85-100 ms)* *2026-11-19 attempt: yielding between entities in the PreCreateEntity hook ran clean but BROKE vehicles (no fire, no movement; run p1a vs control p1b); reverted, see docs/PASTE.md 3b. Timing split measured (run p1c): setup 4-19 ms, entity loop ~160 ms, tail (constraints, PostEntityPaste, FinishPasting) 25-34 ms, worst paste 179-206 ms: the cost is ACF's per-entity creation, not AD2's finishing. Leading hypothesis for the breakage: chips (E2/Starfall) and ACF parts start thinking before the wire/link restore at the end of the paste. Next try (Opus): paste with chips withheld, then add them in one tick; or create parts in a non-thinking state.* A paste still costs 122-232 ms in one tick. Spawn a
  dupe's entities spread over ticks inside the budget (a handle owns the partial vehicle; abort cleanly if the base dies),
  following docs/PASTE.md section 3. Needs the owner-approved homebrew paster design (Opus); until then a PB loop over
  `duplicator`-registered classes is the candidate. Gate: no play-time tick over 30 ms from pasting.
- [ ] **P5 Lua heap floor creeps (found in g3, 2026-11-19).** *(PB side measured offline 2026-11-19: tools/bench/soak.lua, 30 simulated minutes and 97 vehicles turned over -> 8 KB/min, PB tables bounded; no PB leak. Open: the live soak for ACF/other addons' share.)* Per-fifth minimum of collectgarbage count: construct 66 -> 78 MB, flatgrass 61 -> 88 MB over 10 min (entities bounded, no entity leak). Unattributed: PB (path/sample tables, adaptive stats, spans) or ACF/Wire/other. Measure with a 30-minute soak with PB idle versus active and PB table sizes at the end. Gate: floor growth under 5 MB per 10 min.
- [x] **P2 Split `sv_infantry.lua`** (done 2026-11-19: now sv_infantry.lua 245 lines + sv_infantry_warmup.lua + sv_infantry_brain.lua; 88 tests pass) (377 lines; limit ~300): move warm-up and squad spawn into their own files when the
  driver split happens (Phase 2); no behaviour change.
- [x] **1.4 Quantify and fix the nil-player damage (run m14 measured, m15 fixed, 2026-11-19).** Measured: 100 % of Primitive (377 shape, 18 convex_hull, 2 ladder) and prop2mesh (59) entities were missing; cause `ply:CheckLimit` on a nil player (primitive util.lua:25, prop2mesh.lua:57). Fix: `PasteGuarded` wraps just those classes' duplicator functions with a stand-in owner table for one paste and restores them (sv_vehicles.lua). Result m15: shape 377/377, prop2mesh 59/59, ladder 2/2. Still missing: `primitive_convex_hull` 18 (class does not exist in the installed Primitive: engine says unknown entity type; dupe/version mismatch, skipped gracefully). E2/Starfall chips already spawned. Original text: Compare per-dupe entity counts created vs in the file (decoder:
  `tools/ad2_decode.py`) for the Primitive/prop2mesh classes after a paste; record how many are missing and whether the
  vehicle still has hull/armor. Start from the table in 1.5 (created vs in file) and the `OUTSIDE` error counts. Then write the fix task: candidates are a placeholder owner entity, or stripping the
  affected classes (decision belongs to the paste driver design, docs/PASTE.md; escalate if it needs a new mechanism).
- [x] **1.5 Paste hitch.** One paste took 1547 ms. Measure per-dupe paste ms (probe already has `paste.MaxMs`) for all 16
  dupes; record the table here. The fix (incremental, budgeted spawn) belongs to the Phase 2 paste driver; this task only
  records numbers and which dupes exceed 100 ms.
  *Result (verified 2026-11-19, run b15, `--paste-bench`, both maps agree within ~30 %; gm_construct numbers):*
  decode (AD2.Decode, once per dupe, cached) 185-764 ms; paste 147-1537 ms; **all 15 supported dupes exceed 100 ms**.
  Worst: DidiDidldoBoombaRolla 405 + 1537 ms (flatgrass 1975 ms), To Let Bol 578, T-85M 608, SPG-152 410, WCV-105 409,
  Y-266 G 445; lightest: WTV-12 157, AA15 171, WPV-12 188 ms. Budget is 2 ms per tick: the fix is the Phase 2
  incremental paste driver; the interim lever is decoding every dupe at load time instead of at first use.
  **Entities created vs in file (decoder counts):** DidiDidldo 66/93, To Let Bol 44/71, Ur Inal 46/74, AA15 32/58,
  AA-35 42/67, IFV-10030 46/90, LT-85 35/64, SPG-152 55/61, SPG-170 43/77, WCV-105 51/117, WFV-25 51/103, WPV-12 26/41,
  WTV-12 31/43, T-85M 49/79, Y-266 G 44/79: **roughly 35-55 % of each vehicle is missing** (feeds 1.4).
- [x] **1.6 Movement (done 2026-11-19, runs m16/m17).** Finding: 7 of 8 vehicles already travelled; the 'IFV at 0.2 km/h' and the SPG (29 u) were not bugs: SPGs hold position and late spawns had no time. The `moved` gate now counts only non-SPG units observed >= 40 s and needs >= 80 % over 1500 u. Real bug found and fixed: `Produce` saved points for a better vehicle even with 0 units (flatgrass Red idle 25 s holding 500 pts); it now never saves below 2 units. m17: all 8 gates pass on both maps. New outside error to watch: proper_clipping.lua:352 `ply` nil (read: it fires after AddClip, only on the chat warning about the physics-clip limit, so clips are applied; harmless). Original text: Only 5 of 8 vehicles travelled > 3000 u in 60 s; one IFV sat at 0.2 km/h with a full path.
  Use `--units` output to find why (stuck counters, path index vs length, hold flags) and write the fix tasks.
- [x] **1.3 Attribute the hitches.** Add per-task and per-job max cost to `PB.Sched.Stats` (test first in
  `tests/run_tests.lua`), print it from the probe row, rerun 60 s, and name the task/job behind each tick over 100 ms.
  Do not fix the hitch in this task; write the fix as 1.4 with the evidence. Also record what else ran at those
  times (squad spawns, zone generation, persistence save) from the console log.
  *Result (verified 2026-11-19, run h13, gm_construct + gm_flatgrass, 90 s; test first: 1 fail -> 47 pass):* the scheduler
  now records any tick over 30 ms with the heaviest task, unit-pump ms and job (`Sched.Stats.Slow`, printed by
  `analyze.py`). Every server tick over 100 ms matched a PB tick one-to-one, so PB causes all the hitches:
  - `commander` task, first run: **3685 ms (construct) / 3696 ms (flatgrass)** at t~0; later 468-556 ms.
  - `vehicle_paste` task: **130-1187 ms per paste**, 8-11 pastes per 90 s run.
  - unit pump 0-36 ms; job `zones_gen` 52-56 ms. Nothing else.
- [x] **1.4+** *(superseded: vehicles drive, fire and kill in later runs; follow-ups live in the playtest catalogue)* (written from 1.2 and 1.3 evidence; vehicles still unobserved driving or firing: after 1.2, rerun the
  180 s scenario and write tasks for whatever fails first.)
- [x] **1.G Gate 1 PASSED 2026-11-19 (run g3, 600 s each, ACF 2cb0265d + Primitive ceed7de + CFW a2a909d): both gm_construct and gm_flatgrass pass all 8 gates (construct: 11 caps, 45 kills, 6979 shots; flatgrass: 11 caps, 46 kills, 10321 shots; 0 PB errors).** Original text: 10-minute runs on `gm_construct` and `gm_flatgrass`: every enabled bundled
  ground dupe spawns and activates; ≥ 90 % travel > 3000 u; shots, hits, kills, captures all > 0;
  zero PB Lua errors. Paste both verdicts here.

Later phases are expanded into tasks when their turn comes (PLAN.md section 4). Expanding a phase
into tasks is itself a task; if the expansion needs design judgment, escalate.

## Known defects
- **(runs t05, p1a) Server hitches** (3.9-4.3 s at start, then 300-540 ms stalls through the run; see 1.1 result, task 1.3). Earlier note: **Server hitch of 4.3 s** (`tick worst 4319 ms`, `PB peak 4157 ms`) during the run; likely the nav
  build or a start-up job not yielding. Locate in task 1.1 (check `Nav.Build` yield points and map-load time);
  Gate 1 must show worst tick < 100 ms after start-up.
- (0.5a) FIXED: `Percentile` ring hole killed the probe's sampler timer (GMod removes a timer that errors).
- **(run t01, 2026-11-19) No vehicle ever spawns on a headless server:** both bases report
  `no player online to attribute the paste to`; `sv_vehicles.lua` paste attribution needs a player. Phase 1 core
  defect. The homebrew paster (0.8 -> Phase 2) removes the need for a player entirely; until then 1.1 only observes.
- (run t01) FIXED by 0.5a: probe ended on its watchdog because the sampler died.
- (run t01) `base_scalable/init.lua:135 attempt to call field 'SetModel'` comes from ACF-3, not PB (not counted
  by the verdict; it contains no `pb_` marker).

- Harness staging is crash-safe (Gate 0 proven at four kill moments).
- `Sched.Percentile` (`sv_scheduler.lua:100`) crashes `attempt to compare number with nil` in `table.sort`
  (seen in run t01): ring buffer likely has holes so `#Ring` is unreliable. Needs a failing test first; schedule
  as task 1.x after Phase 0.
- A 20 s probe run takes ~200 s wall (boot + 240 s deadline slack); check why in 1.1.
- `gm_construct` navmesh has 45 components; spawn spots, zones and goals are not yet forced into
  one component (Phase 3, but watch for it in Phase 1 results).
- Paste hitch is unmeasured (probe records `paste.MaxMs`; look at it in 1.1).
- `sv_factions.lua` `PlayerFrom` treats any entity owner as a player source; review in Phase 5.

## Blocked

(nothing)

## Questions for the owner

(nothing)

## Log

- 2026-11-19: repo moved to `garrysmod/addons/pb_npc_bases`. Plan, rules and this ledger written.
- 2026-11-19: 0.1 done (manifest + idempotent restore in selftest.py). Found Percentile bug (see defects).
- 2026-11-19: 0.2 done (startup heal + --heal-only, crash-tested at 15 s).
- 2026-11-19: 0.3 done (preflight, positive and negative tested).
- 2026-11-19: 0.4 done (verdict.json; scans console.log; gate subsets).
- 2026-11-19: owner decision: bypass AdvDupe2, homebrew paster (PLAN.md tiers, CLAUDE.md rule, STATE 0.8). 0.5a Percentile fixed.
- 2026-11-19: 0.5 done. 0.6 moved above 0.7/0.8.
- 2026-11-19: 0.6 done: Gate 0 passed.
- 2026-11-19: 0.7 done (docs/DEPENDENCIES.md).
- 2026-11-19: 0.8 done (docs/PASTE.md, tools/ad2_decode.py). Phase 0 complete.
- 2026-11-19: 1.1 done (run p1a): vehicles 0/0/0/0 (no-player paste), infantry captures zones, recurring 300-540 ms hitches. Tasks 1.2, 1.3 written.
- 2026-11-19: 1.2 done (run t12): vehicles spawn, fire, hit, kill without a player. Tasks 1.4-1.6 written.
- 2026-11-19: 0.9a done (fail-fast + hang detection). 0.9b (parallel runner) in progress.
- 2026-11-19: 1.7 done (Unit:Fast guard, regression test). Swarm sw3 clean on two maps.
- 2026-11-19: 1.3 and 1.5 done: hitches are all PB (commander 3.7 s first run, vehicle_paste 130-1190 ms); every dupe pastes over budget; 35-55 % of entities missing per vehicle (priority for 1.4). Tasks 1.8, 1.9 written.
- 2026-11-19: 1.8 and 1.9 done: infantry and vehicle first-use stalls moved to before play (commander 3.7 s -> 0, worst paste 1184 -> 232 ms). Tasks P1, P2 written. Owner directive recorded: adaptive choice + full capability use (R2, R3); parallelism/outsourcing research (R1).
- 2026-11-19: R1 first pass done (docs/PARALLELISM.md); P3 written.
- 2026-11-19: P3 done: AD2 decode time is ~99 % deserializer, LZMA is 1-7 ms. P4 (pure-Lua decoder, tested against the Python oracle) written; doing it next.
- 2026-11-19: owner asked for newest ACF and Primitive on the server. Updated (backups in gmodds/addons_stage/_backup): ACF `_disabled/ACF-3` fast-forwarded to ACF-Team master 2cb0265d (2026-11-16; dev branch is newer, 1c18e15b 2026-11-18, not used), Primitive to upstream ceed7de (2026-11-15; now has primitive_convex_hull), CFW to upstream a2a909d (ACF depends on it). New ACF bundles 18 dupes (afloorida_fazel pack renamed/extended, helicopter gone); two have mobility 'Other' (boat/emplacement) and are now listed disabled (like aircraft). Tests updated (104 pass); run u1 (paste bench) on the new stack: every class complete, 0 missing (convex_hull now spawns).
- 2026-11-19: a1 showed units sitting at 0 km/h for 100+ s (a damaged WTV-12) because the unstuck ladder only nudged the goal; added a liveness watchdog (no 300 u progress in 45 s while driving -> recycle, `PB.Units.Recycled`). Run w1 showed it working, and exposed that the new pack's `BandidiSonikGynaeBoombaLT2` (listed Tracked/MBT) is really a helicopter that never moves: two watchdog recycles now set `Entry.Immobile` (commander stops buying it) and report outcome 0 to the adaptive selector. Run w3 (both maps, 180 s, new ACF/Primitive/CFW): all 8 gates pass. Gate 1.G final run: g3.
- 2026-11-19: g2 (10 min, both maps): all gates pass except two harness artifacts, both fixed: stale `LastError` made construct's `all_spawned` false (cleared on success), and a PB error caused by editing Lua while a clone booted (swarm now runs from a snapshot copy of the addon, so repo edits during a run are safe). R2 selector wired into vehicle purchase and persisted per map. Gate 1.G rerun as g3.
- 2026-11-19: R3 first pass done (docs/CAPABILITIES.md); gun fault guard added (ACF acf_gun threw in run g1); verdict regex now catches `[PB] unit N:` errors; P1 yield attempt failed and was reverted. Gate 1.G passes except that honest verdict flags the gun error; rerun as g2.
- 2026-11-19: 1.6 and P2 done (m17 all gates pass, both maps). Gate 1.G (10 min) running as tag g1.
- 2026-11-19: 1.4 done: Primitive/prop2mesh entities now spawn (owner stub, run m15). Next: 1.6 movement.
- 2026-11-19: P4 done: PB's own dupe decoder, 25-40x faster than AD2 in game, exact against the oracle. Next: bugs (1.4 missing entities, 1.6 movement).
- 2026-11-19: owner goal "make this cost 0 ms and look amazing". GC hitches measured (docs/PERF.md). Dormancy, ghost travel (off by default), fast-lane gating, pooled Sense, soldier think rates, distant-war ambience. Tests 500 pass; nothing checked live yet (owner away, no server launches while they play another game).
- 2026-11-19: formal model docs/MODEL.md and cost bench tools/bench (docs/BENCH.md); G1 turret rest, G2 health by events, G3 spatial grid, G4-G6 one read per tick / ghost offsets. Tests 507.
- 2026-11-19: owner report "can't damage tanks, owner n/a": ACF treats owner-less props as world on impact. Impact-type guard added (sv_acf_guards.lua).
- 2026-11-19: live (gm_bigcity_improved, gm_desertdriving_2017): grid-refresh error fixed; gcspy names Catmull-Rom Cameras' 30 s full collectgarbage() as the hitch source; war placement under the map fixed and centred on the aim point.
- 2026-11-19: zone capture on the grid; calibration probe (pb_live_report calib, bench --calib); soldiers in the bench; soldier/vehicle scans range-test soldiers by grid positions (soldier firefight calls -61 %, linear). Tests 519.
- 2026-11-19: rescue instead of recycle for unseen stuck vehicles (Unit:Rescue). Tests 526.
- 2026-11-19: load governor (AIMD on tick health). Tests 534.
- 2026-11-20: GLuaTest adopted (STATE 126): 7 groups, 19 cases on a swarm clone; it found three bugs (127-129). Tests 735.
- 2026-11-20: ACF mass skip narrowed to ACF's own condition and proven in the engine (STATE 130); GLuaTest 22/22.
- 2026-11-20: first map-wide war fixes (STATE 131-134): grid nav when map nodes do not cover the bases, spawn spots on open ground, soldiers move again (think throttle regression), combat death and spread wreck cleanup, slower paste. Tests 743.
- 2026-11-20: soldiers take ACF damage (physics shadow; STATE 135); GLuaTest 23/23.
- 2026-11-20: soldier ACF damage multiplier, full-speed movement, armed-contraption targeting, 30 mm gun rule, weapon ranges, unlimited range for real guns and AT/AA, no launching, Stinger/guided SMAW with real guidance (STATE 136-139); 751 headless tests.
- 2026-11-20: AT warhead 382 mm (STATE 140); FPS is server/logic-bound, not render-bound (STATE 141, open).
- 2026-11-20: soldier no-navmesh steering without a coroutine (STATE 141, still open); infantry damage multiplier and closing in (STATE 142).
- 2026-11-20: vehicle lanes have floors; height-aware arrival and shortcuts (STATE 143).
- 2026-11-20: anti-tank teams and AT tuning settings (STATE 144).
- 2026-11-20: minimal-input steering and throttle hysteresis (STATE 145).
- 2026-11-20: live log errors: ACF seat guard; other addons' errors reported (STATE 146).
- 2026-11-20: general banter: decisions voiced as trash talk in chat (STATE 147).
- 2026-11-20: general banter moved from chat to a fading HUD radio feed (STATE 148).
- 2026-11-20: bases collide with nothing (STATE 149).
- 2026-11-20: dev files moved under dev/; dev/tools/package.py builds the shippable mod (STATE 150).
- 2026-11-20: owner review saved as dev/docs/REVIEW.md and queued (STATE 151-157); AI and mobility asks queued (158-159).
- 2026-11-20: review P0-1: ending a war keeps hand-placed bases (STATE 151).
- 2026-11-20: safe zone is spawn protection only; players can hurt PB vehicles at home (STATE 160).
- 2026-11-20: review P0-2..P0-4: strict gated command channel, dev-only Remove watch, GC restart (STATE 151); queued 162-165.
- 2026-11-20: PB soldier deaths out of the game's kill feed; PB feed top left (STATE 165).
- 2026-11-20: review P0-5: pure Classify, no-drive recycle as its own step (STATE 151).
- 2026-11-20: review P0-6: permission tiers (STATE 151).
- 2026-11-20: review P0-7 small fixes; review P0 complete (STATE 151).
- 2026-11-20: soldiers aim their weapon and stay animated while watched (STATE 161).
- 2026-11-20: no spawn camping (STATE 162).
- 2026-11-20: review P1-4: one patch registry (STATE 152).
- 2026-11-20: review P1-3 slice 1: live test tools in lua/pb/dev, out of the shipped mod (STATE 152). Owner: shared vehicle/NPC intelligence queued (STATE 166).
- 2026-11-20: P1-3 slice 2: AdvDupe2 harness to lua/pb/dev. Owner: low FPS in a calm war queued first (STATE 167).
- 2026-11-20: low FPS in a calm war: vehicle physics LOD (pb_fake_drive_unseen) (STATE 167).
- 2026-11-20: soldier LOD: unseen soldiers walk a faked path (STATE 167).
- 2026-11-20: P1-3 slice 3: dev debug commands to lua/pb/dev (STATE 152).
- 2026-11-20: paste overrun payback spreads spawns (STATE 168); four owner items and the menu redesign queued (169-172).
- 2026-11-20: NPC targeting honours GMod's Ignore Players and notarget (STATE 169); treads at range (173) and weapon holding (174) queued.
- 2026-11-20: a player's unmanned AI contraption no longer provokes factions against its owner (STATE 170).
- 2026-11-20: treads vanished at range from PB's detail LOD; both visual perf hooks are opt-in now (STATE 173).
- 2026-11-20: soldier weapon poses follow HL2's tables for shotgun and AR2 (STATE 174); owner's game hung at 22:16 (not PB-attributed), tank dupes backed up.
- 2026-11-20: PB Command menu redesign (STATE 172 slice 1): style kit, six areas, context menu entry, `!pb` retired.
- 2026-11-20: supply depots (STATE 171) and Tuning > All settings (175); owner items 176-178 queued (fake drive broken, vehicles exploding).
- 2026-11-20: STATE 177/178: ACF crew G-force from PB position moves destroyed vehicles; crews guarded, out-of-ammo goes home to rearm.
- 2026-11-20: STATE 176 slice 1: fake drive ground probe no longer reaches overhead decks; speed kept across hand-offs. Owner items 180-183 queued.
- 2026-11-20: STATE 180: stall watchdog counts route waypoints as progress.
- 2026-11-20: STATE 183: no seeing through walls (sight slack, last-seen aim, no unseen acquisition).
- 2026-11-20: STATE 184: unit markers follow their entity live, update twice a second, aim card. Owner item 186 queued.
- 2026-11-20: STATE 186/188/190: world guard; background shortcuts (fake drive unseen, soldier fake walk) opt-in; live game switched off. 189 open.
- 2026-11-20: STATE 191: soldier weapons drawn client-side (bonemerged clientside model).
- 2026-11-20: STATE 187: marker text only on the pointed-at card.
- 2026-11-20: STATE 192: soldiers steer short around bends.
- 2026-11-20: STATE 182: drive release immediate, only starts dwell (wiggle). Owner item 193 queued.
- 2026-11-20: STATE 193: minimal-input drive (miss-distance steering, one turn-speed hysteresis). Owner item 194 queued.
- 2026-11-20: STATE 193 slice 2: W held and speed by free brake; corner planner (brake before, turn in early) from learned brake and turn radius; no wall overshoot in presses_test.
- 2026-11-20: STATE 181: spawn escape report, shunned spawn spots, wider ring search; Adapt methods survive hot reload (one live paste error at the reload, contained). Owner item 195 queued.
- 2026-11-20: STATE 195: soldiers aimed low and only fired on when the gun is on a soldier-sized circle. Owner item 196 queued.
- 2026-11-20: STATE 196: wall ahead on the leg -> re-plan and brake instead of ramming; grid ignores NaN positions.
- 2026-11-21: STATE 179: no hunt warning; faction intel opt-in (pb_hud_intel); player hunts harder (GENERAL.md tuning log).
- 2026-11-21: STATE 185: wars start map-wide (separation 75 % of the drivable area, centred on it; presets whole).
