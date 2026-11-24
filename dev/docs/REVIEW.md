# Cleanliness and cohesiveness review (owner-supplied, reviewed at f333322)

The owner asked for this review to be read and taken very seriously. It is the work list for STATE 151-157. Line
numbers are from f333322, before the dev/ split (paths like `tests/` and `tools/` are now under `dev/`); re-grep
before editing. Do one work order per commit; write a failing test first for every P0; moves keep public `PB.*` names
working; large splits are mechanical first (move, tests green), refactor in a follow-up.

Scores: Cleanliness 54/100, Cohesiveness 58/100. Slices (clean/cohesive): vehicle unit 50/62, infantry 58/62,
strategy 58/68, infra+debug 58/50, menu/HUD/net 52/60; 32 of ~131 settings/commands not doing what their text says.
Target when done: no runtime file over ~400 lines, no dev code in end-user loads, every setting true; ~80 / ~85.

## P0: bugs and unsafe behaviour

- **P0-1 "End war" deletes hand-placed persistent bases (data loss).** *(verified done 2026-11-23 (STATE 409): war bases carry WarMade and End removes only those)* sv_war.lua:388-394 `War.End` removes every
  `PB.ActiveBases()`; pb_base OnRemove fires PB_BaseChanged and sv_persist SaveSoon rewrites the map file without them.
  War bases are persistent too, so a war returns after restart. Fix: tag war-made bases (`PBState.War`, mirrored in a
  NetworkVar or dupe modifier), make them non-persistent, remove only tagged bases; a "remove every base" action is a
  separate confirmed admin action. Test: manual persistent base + war; after End the manual base exists and is saved.
- **P0-2 Command-file poller ungated, allowlist bypassable.** *(verified done: sv_live.lua no longer ships)* sv_live.lua:1061-1083 `PB_LiveCmd` reads
  data/pb_live/cmd.txt every 2 s even with pb_live 0; only the first token is checked but the whole line runs
  (`pb_status; sv_cheats 1`); `cl pb_*` lines likewise. Fix: timer only while pb_live 1 and singleplayer/listen; reject
  lines with `;`, `"` or newline; match the full command name against an explicit set.
- **P0-3 Permanent global Entity:Remove patch.** *(verified done: went with sv_live.lua)* sv_live.lua:1129-1142 replaces the Entity metatable Remove at load,
  never restored. Fix: install only while paste-watch is active (pb_live 1) via the patch registry, or use the
  EntityRemoved hook plus debug.traceback.
- **P0-4 GC can be left stopped.** *(verified done: no collectgarbage("stop") left)* sv_live.lua:607-611 `collectgarbage("stop")` then fn() without pcall. Fix: pcall,
  always restart, then rethrow/log.
- **P0-5 Classify has side effects.** *(verified done: Classify only sets self.Why; Unit:RecycleIfNoDrive returns whether it removed the unit)* sv_unit.lua:1825-1858 can return `self:Recycle()`; callers (Unstick ~1968,
  Slow ~1802) continue on a despawned unit. Fix: pure Classify; nodrive recycle in the watchdog; check `self.Alive`
  after any step that can remove the unit.
- **P0-6 pb_menu_admin_only 0 opens destructive commands to everyone.** *(verified done: PB.Allowed(ply, tier) in sh_config.lua)* PB.CanEdit gates pb_clear_units,
  pb_war_start/end, pb_nav_rebuild, pb_status; pb_vnav_* and pb_live_report use IsAdmin/host, not CAMI. Fix: one
  `PB.Allowed(ply, tier)` with tiers info | edit | destructive | debug; admin_only relaxes only edit; destructive and
  debug are always admin/CAMI; used by every concommand and net command.
- **P0-7 Small fixes.** *(verified done: PB.DiffOf clamps, DRIVE_LOD_FAR2, Platoon, no P.HookRun)* sv_commander.lua:239 unclamped `PB.Difficulty[...]` (fold into Base:Income); sv_unit.lua:108
  vs 2644 `LOD_FAR2` declared twice (rename DRIVE_LOD_FAR2 / DETAIL_FAR2); sv_unit.lua:1111 + 865-880 `Overwatching()` (now `Unit:Platoon`, STATE 312)
  with side effects in a short-circuit (compute once per slow step); sv_paste.lua:155-158 hook.Run original kept in
  module field `P.HookRun`, re-entry can lose it (keep in a local or Patch.With).

## P1: structure

- **P1-1 Split sv_unit.lua (2669 lines)** into core, spawn, route, sense, fire, drive, tactics, health, dormancy,
  sv_world (not Unit), render; methods on Units.Meta; shared constants in Units.K; each Slow sub-step returns true when
  the unit was removed; load right after sv_unit.lua; then drop the include-on-refresh hack (sv_unit.lua:20) and the
  load-order guards in hot paths.
- **P1-2 One carry mechanism.** *(verified done: PB.Carry (sv_carry.lua), one SetEngines/EngageGear1; STATE 409 one SetTurrets)* ghost (2328-2367), rescue (2504-2535), fakedrive (sv_fakedrive.lua:138-204) and the
  freeze loops (256-261, 2179-2200) → `PB.Carry` Begin/Place/End. Also `Unit:SetEngines(on)` (pasted 5x: 271, 1878,
  2113, 2202, 2218) and `Unit:EngageGear1()` (272-274, 1879; SelfTest copy lacks GearboxEnds/Intermediates).
- **P1-3 Dev telemetry out of the shipped runtime** *(verified done 2026-11-23: live/AD2/smoke code lives in lua/pb/dev/)* (~2,900 lines: sv_live, sv_debug, sv_debug_cmd, sv_debug_overlay,
  cl_debug, sh_debuglog, cl_hud.lua:514-778). `lua/pb/dev/` loaded only with boot convar pb_dev 1 or
  data/pb_bases/dev.txt. sv_live → live_report.lua plus one file per probe (`Probes[name] = fn` replacing the
  ~810-line if-chain); sv_debug_cmd → inspect/actions/course; pb_live_cl_* → dev/cl_live.lua; AdvDupe2 test paths
  (sv_vehicles.lua:227-262, 621-632, pastetest) → dev/ad2_harness.lua. Keep in runtime: pb_debug/pb_debug_status, a
  short status, pb_debug_unit look (README promises it), the overlay decoder only if the overlay stays user-facing.
  Probes read-only: soldierdmg's PhysicsInitShadow fix (sv_live.lua:674-685) moves to pb_soldier if still needed;
  acfdmg must not mutate soldiers. Live hooks (PB_LiveSpawner, hitch counters) registered in a change callback.
- **P1-4 One patch registry** *(verified done: sv_patches.lua; sv_acf_compat (link readers) stays apart from the guards on purpose)* `lua/pb/core/patches.lua`: entries { Name, Get, Set, Make, Verify }; Install,
  RestoreAll (ShutDown, before refresh), one watch timer re-verifying all, `Patch.With(tbl, key, value, fn)`. Migrate
  CPPISetOwner, GetImpactType, seat guard, PenetrateMapEntity, Entity.Remove (dev), hook.Run and
  DisablePropCreateEffect (sv_paste.lua:155, 417-482), duplicator owner stub (dev), five profiling wrappers. Merge
  sv_acf_compat into sv_acf_guards as drivers/acf.lua.
- **P1-5 One strategy layer.** *(verified done: commander assessment gone; sv_general_think, sv_quota, sv_war_place, sv_problems exist)* Delete commander Assess/WantedRole/EnemyHeaviness (sv_commander.lua:42-104, 135-155,
  317-321); pass the general's r.Target.Ent or r.Rally.Ent to Infantry.Plan and take spawn yaw from it; keep AFFINITY.
  Split G:Think (sv_general.lua:276-701) into phases (SyncGroups, Hunts, LocalDefence, Reserve, ChooseObjective,
  Pressure, MainState, IssueOrders, Purchase, PlanLabel) in sv_general_think.lua. New sv_quota.lua (one
  Share/Starved/OverShare/CapNow/Yield/AtCap/GlobalCap; fixes sv_intel.lua:217-223 AtCap disagreeing with Produce),
  sv_war.lua (start/end/pending/director), sv_war_place.lua (Ground/Outdoors/NavCandidates with Thin(nodes, 700)),
  sv_problems.lua.
- **P1-6 Base-owned state and events.** *(verified done 2026-11-23: one PB.BaseIncome, PB_BaseRemoved hooks per module, one NewState; per-base tables added since are weak-keyed.)* `ENT:Income()` replaces 4 copies of `(5 + 2.5*zones)*diff.Income*mult`
  (sv_commander.lua:239,355, sv_intel.lua:154-157, sv_net.lua:473). OnRemove fires PB_BaseRemoved; modules clear their
  own state (replaces Commander.OnBaseRemoved, sv_commander.lua:375-388). Units read difficulty through self.Base, not
  the spawn-time copy (sv_unit.lua:141). One NewState() for PBState (3x at pb_base/init.lua:65,126,131); drop Saving.
- **P1-7 Infantry: one AT composition, one target list.** *(range part verified done 2026-11-23: Inf.WEAPON_RANGE is the one table, pb_soldier reads Inf.WeaponRange; one PB.Friendly.)* Squads get ATCount (teams fixed, rifles 0, Adapt 0/1/2 with
  squad_mixed_at); SpawnSoldier arms the first N; contact reruns the same function (replaces team Role + slot%4 +
  ComposeAT; spawn-time ComposeAT loops over an empty list). `Inf.BuildSoldier(kind, weapon, pos, squadName)` shared
  with warm-up (sv_infantry_warmup.lua:51-63); name the spawn-flags constant. Split sv_infantry_at.lua into doctrine,
  sv_infantry_missile.lua, sv_infantry_targets.lua (BuildCands/TState/Hostile), sv_infantry_plan.lua (Hunt, Plan split
  Produce/AssignEscorts/AssignSpare). One weapon-range table (pb_soldier.lua:25-31 duplicates sv_infantry.lua:129-132,
  ignores PB_Range). One `Units.Friendly(ent, base)` (sv_unit.lua:960-963, 922-939, 615-622).
- **P1-8 One Score learner, one route learner.** *(verified done: Brain uses PB.Adapt's estimate, Units.Route is the reach prior, Adapt.PersistSelector registers saves)* sv_brain.lua:53-90 re-implements sv_adapt.lua:67-100; Brain uses
  Adapt's estimate and keeps only attempts/deadlines. Units.Route Choose/RouteTried (sv_unit.lua:27-38, 414-507)
  barely consulted: feed it as the Brain prior or delete. Adapt.Registry so sv_persist.lua:152-165 stops hand-listing.
- **P1-9 Navigation front door.** *(verified done 2026-11-23: Graph.Label/Graph.Heap in sv_graph.lua, PB.Route.Request is the one front door, VN.Build is staged.)* nav/route.lua with one Request choosing lanes or graph (moves the choice out of
  sv_unit.lua:490); util/heap.lua and one Flood(g, start, pass, mark) (3x at sv_nav.lua:48-69, 92-110, 333-354;
  sv_nav.lua:486-514 and sv_vnav.lua:438-465 are verbatim copies); split VN.Build into Seed/Nodes/Edges/Pack; delete
  dead Nav.PathCache and reporters (sv_nav.lua:118, sv_debug.lua:364).
- **P1-10 Remaining oversize files.** cl_menu → cl_menu_war/adv/widgets (from the P2-2 spec); ~~cl_hud HUD only~~ (STATE 444: the corpse cleanup moved to pb_soldier.lua) (corpse
  cleanup to soldier code); sv_net.lua:449-658 → sv_hud_net.lua; sv_netcheck → sh_validate (merged with D.Finite /
  D.NewLimiter), sv_placement, sv_war_text; sv_vehicles → sv_vehicle_library, sv_spawnspot, sv_paste_queue + warm-up
  (PlayerSpawnedSENT hook to pb_base); sv_zones Generate → Candidates/Lanes/PlaceNext and one Add(base, power).

## P2: settings and menu

- **P2-1 One settings registry.** *(verified done 2026-11-23, STATE 413: only pb_dev (boot) and two undocumented internal userinfo flags are outside sh_config.lua)* All convars via Var()/ClientVar() in sh_config.lua (move pb_governor, pb_vnav,
  pb_banter*, pb_debug_record, pb_live, pb_ai_insert_max, all pb_hud_*, pb_ambience, pb_stingers, pb_radio). Entries
  carry { Group, MenuMin, MenuMax, Apply = live|new|rebuild, Tier, Notify }. FCVAR_NOTIFY only for gameplay-visible
  vars. Live-apply callbacks: pb_vnav gates each VN.Request; pb_nav_source validated with a warning; pb_infantry 0
  recalls/despawns or says "stops new squads". Hide pb_live_focus from docs. New names may use pb_perf_*, pb_inf_*,
  pb_debug_* with old names as aliases.
- **P2-2 Data-driven menu.** *(ranges verified 2026-11-23: rule sliders read cv:GetMin/GetMax; the Bases form and NC.CleanConfig share PB.BaseLimits, STATE 404.)* One PB.MenuSpec drives Rules, My HUD and the Bases form (Fields iterated by Cfg, Fill
  and the enable list; three hand-synced lists today at cl_menu.lua:499-575); infantry combo from PB.Infantry.Kinds;
  ranges from the registry or GetMin/GetMax; refresh each state tick. Fixes slider/cvar range mismatches (max_units
  64/128, capture_time 180/600, engage_range 40000/60000, spawn_exclusion 12000/20000, wreck_time 300/600, budget_ms
  10/20), stale sliders and four different non-admin disable strategies (Bases misses infBox and roster).
- **P2-3 Menu tree.** First screen: big button (one side: "Add an enemy side"; drop the duplicate addBtn and one_base
  fix row), Problems | Sides, "My side" row (give aimed vehicle, take vehicles back, escort, ping objective), bottom:
  End the war [confirm] | My HUD... | Advanced options.... My HUD per player, never greyed (master > markers, tactic
  labels, scoreboard, kill feed, rings, colour-blind, size; sound: battles, stingers, radio, banter feed). Advanced
  (admin; non-admins get a read-only notice): Armies | Vehicles | Zones; Rules: War | Zones | Players | Infantry & AT |
  Performance | Debug | Maintenance; Status. pb_hud has 3 controls/labels (:205, 792, 899) and a wrong label.
  Confirm(text, fn) + Danger flag for despawn base vehicles (:526), remove zone (:733), clear auto zones (:735),
  despawn ALL (:815, becomes a net command), vehicle remove (:635). Plain wording (Vehicles help, Enabled column +
  "Remove from library", "Try again", "Keep this zone (don't regenerate)", "Most vehicles for this army (global cap
  still applies)"). Every visible string through LT/PB.L (*2026-11-23: RowBtn gone; war map orders and the war map's LT text now localized, STATE 405*; RowBtn never calls LT; cl_menu.lua:338-847,
  cl_hud.lua:191,475); regenerate with dev/tools/l10n.py.
- **P2-4 True help text.** (STATE 406: all texts checked; boot message, debug_draw decoupling and the 500 exclusion min done; STATE 408 folded the convars into KINDS (Inf.ATSpec); at_filler stays a blast-only setting.) Done. engage_range caps only MG-only vehicles (sv_unit.lua:583-598): apply to all or say so.
  at_range is base x adaptive 0.55-1.0 (1.5 light) and hunt standoff, launches limited by sight and reach (speed x 30
  s); fix sh_config.lua:38 comment. at_cooldown real range ~0.38-2.4x. debug_draw also turns on the recorder
  (sv_debug.lua:406,425): decouple; fix header "pb_debug 1". governor also scales spawn interval and budget_ms;
  budget_ms also throttles pastes at 1.5x (sv_vehicles.lua:640). safe_zone protects soldiers too; spawn_exclusion
  applies to new bases only, align min (300 vs 500). stingers also play for unaligned players near a zone. Boot
  message and sv_infantry.lua:28-37 wrongly say infantry cannot hurt armour without SWEPs; sv_infantry_at.lua header
  ("guided SMAW", "1 Hz job per soldier") wrong. Fold at_speed/at_turn/at_aim_error/at_filler into the KINDS row as
  defaults with convars as overrides read once at launch. ~~PB.Types.*.Capturer is dead~~ (STATE 403: the general's pressure probes read it).
- **P2-5 Docs drift.** (STATE 407: README name, paste gap, table split, REFERENCE link, Dbg.Command and the README name gate done.) README pb_aggro_max → pb_aggro_max_minutes; "Known gaps" (synchronous paste, not live-tested)
  false; console table misses ~28 convars and pb_war_*, pb_ping, pb_ai_*, pb_vnav_* (essentials + link to REFERENCE);
  type/difficulty tables omit gates (stop-to-shoot and angling Veteran+, flank Regular+; add Income and Retreat).
  docs_ref.py:94-95 misses Dbg.Command( outside sv_debug_cmd. check.py fails on registry/README/REFERENCE drift.

## P3: cleanup

- Dead exports: ~~Sched.Elapsed, P.Quarantine, G.SpawnR, Inf.AT_SWEP, pb_soldier HoldWhenEngaged~~ (removed, STATE 401).
  Re-checked 2026-11-23 and kept: War.Say (sv_problems), A.Pending (ambience_test), Inf.Price (sv_escort); Cmd.Yield,
  Chips.Moving, PB_WeaponClass, Hunt.TextW no longer exist; missile precaches kept (cheap, the engine rpg_missile). Missile: MISSILE_MODEL, w_missile precache, unreachable rpg_missile fallback
  (sv_infantry_at.lua:215-224). pb_soldier: PB_WeaponClass, HoldWhenEngaged, Disposition, self.Weapons. HUD:
  Hunt.TextW/DetailW. ~~base_spawn cfg path, orphan "Warm-up" header~~ (removed, STATE 402); RebuildSides' canEdit already gone; Disposition
  and Give's Weapons stub kept (NPC API other addons call); the rpg_missile fallback kept (pb_missile missing).
- Write-only counters: deleted (STATE 291); Trimmed is render state and MuzzleBlocked feeds the probe. Drop load-order
  guards in hot paths once loader order holds.
- Duplicates: ~~water test → Units.Wet~~ (done: ClearAt asks Units.Wet; the planner's dip-aware WetUnder is a different question); ~~outdoors probe → PB.Nav.Outdoors~~ (done); ~~player damage attribution → one handler~~ (done: PB_Attribution names every hitter)
  field; ~~one WriteNote~~ (STATE 442: StartNote in sv_net.lua); one Btn helper; ~~one chip class set~~ (STATE 443: Packs.CHIPS); one paste stats object; ~~PB.KMH (0.09144)~~ (STATE 442: written once as Units.K.KMH in sv_unit.lua; a config-level PB.KMH would need every test harness's bare PB patched); Units.Clock(lane,
  ms, u); Sched.Stop(name).
- Half-finished: ~~FD.Learned read but never written~~ (re-checked STATE 420: FD.Learned is Units.Hull, the learned hull
  table sv_unit_spawn seeds and updates). sv_general.lua:29 FormLine=false experiment → general_sim; drop always-on toggles;
  FrontLean into Cfg.
- Leftovers: ~~PB_EarlyRemove traceback (sv_unit.lua:237-246)~~ (removed, STATE 436); idle-GC stepping off by default (sv_scheduler.lua:92-130; STATE 436: it no longer reads the collector's pause by setting it)
  → dev; stale comments (sv_unit.lua:52,69,542,2257, sv_vehicles.lua:15,224, sv_war.lua:199 vs 310). Misplaced: zone
  ping → intel/zones; "player takes the wheel" release → sv_insert; HUNTED text (sv_general) → sv_banter.
- Hot-path allocations: ~~pb_zone/shared.lua:25 new Color per frame~~ (STATE 420: one neutral colour); ~~missile TState 3x per step~~ (STATE 421: one TPos per step); ~~per-frame
  Measure/GetFontHeight (cl_hud.lua:352,451)~~ (STATE 423: remembered per font and string); ~~Status tab RichText rebuilt at 1 Hz~~ (the rewritten menu has no RichText; alerts and sides rebuild on a signature change, and STATE 424 gave the lists the same rule).
- Style: camelCase locals in sv_fakedrive → repo rule. Archive completed STATE sections into dev/docs/history/.

## Preserve

Hot-path discipline (pooled vectors, numeric math, budgeted scheduler, lanes, dormancy); pure headless-testable cores
and the real-fixture suite; net input validation and server gating; bounded flavour systems; the one-click war screen
and the problems-with-fix-buttons list.

## Order

P0-1..P0-7; P1-4 then P1-3; P1-1 + P1-2; P1-5 + P1-6; P1-7 + P1-8, then P1-9; P2-1..P2-5; P1-10 and P3.
