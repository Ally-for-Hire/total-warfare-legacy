# Release audit: scope, safety, exploitability

Standing rule (owner, 2026-11-23): the addon's scope is purely itself in use. Anything invasive, suspicious or
exploitable is a release blocker. This file is the audit record; add a row per pass, never delete findings. What is
left before release, and the live checks each pass queued, are in RELEASE.md.

## Pass 1 (STATE 427): risky-API sweep of the shipped tree (lua/ minus lua/pb/dev, lua/tests, lua/gluatest)

Clean (grep, zero hits): http.*, HTTP(), RunString, CompileString, CompileFile, SendLua, BroadcastLua,
game.ConsoleCommand, steamworks, sql.*, gui.OpenURL, setfenv/getfenv, _G writes, require(), cookie.*.

| Finding | Risk | Outcome |
| --- | --- | --- |
| sv_paste.lua swapped Entity.PhysicsInit/SetModel/Spawn/PhysicsInit*Convex and four ACF functions around every part it created (profiler), and shipped a debug.sethook + jit.off line sampler | Invasive instrumentation of engine and ACF functions in release | Moved to lua/pb/dev/sv_paste_prof.lua (not shipped, P.DevCreate). The release paster calls its factory directly. |
| pb_live_focus: every client reported window focus; the governor trusted any player's value | Privacy; any player could type `pb_live_focus 0` and switch off a lag signal | Server reads the listen host only (Gov.HostUnfocused); clients of a dedicated server report nothing. |
| Four outside function patches (sv_acf_guards.lua) plus the lethal-check hook wrapper were undocumented for server owners and had no off switch | Scope: behaviour of ACF/prop protection changed without notice | README "What PB changes outside itself"; `pb_compat_patches 0` removes and blocks the four patches (Patch.Allowed). |
| Advanced Duplicator 2 status and no_paste problem (STATE 426) | Untrue status text | Fixed earlier. |

Reviewed and kept: `activator:ConCommand("pb_menu")` (pb_base Use: opens PB's own menu for the player who pressed
Use); SetClipboardText (problem-list link button, on click); RunConsoleCommand of PB's own commands from menu buttons;
sv_net.lua cvar set (admin-gated, pb_ names only, validated by NC); file.Delete (own debug folder, rotation);
enlist path (SteamID64 + slot); veh_add path (rejects "..", ":", backslash, leading "/", non-.txt); AdvDupe2.SpawningEntity
is saved and restored around each part; hook.GetTable is read-only (ACF_PreFireWeapon, AdvDupe_FinishPasting).

Not narrowed, on purpose: the CPPISetOwner and GenerateLuaSeat guards act on any owner-less call, not only PB's. ACF
creates entities for PB vehicles after the paste (missiles, regenerated seats) that carry no PB mark, so narrowing by
entity or by "PB is pasting" would break them and cannot be verified offline. Both only change calls that would
otherwise throw. Revisit with a live test.

## Pass 2 (STATE 428): every server net receiver and console command

One server receiver (sv_net.lua PB.Net.Cmd): bit-length bounds, per-player cost/cooldown gate (NC.NewGate), tier check
before the payload is read, bounded decompress and JSON, NC.Bounded argument table, pcall around the handler. Sound.
Admin console commands are tier-gated (destructive or debug); sv_debug_cmd.lua commands are superadmin-only and rate
limited. Player gameplay commands (pb_spot, pb_ping, pb_request_*, pb_mine, pb_satchel, pb_strike, pb_ai_insert)
validate the caller and cost supply or toggle cheap state.

War speed (`tw_speed`, net command `speed`): the "destructive" tier (host, admin), the net gate costs 3 with a 1 s cooldown, and the value is read
with `TW.Speed.Clamp` (a finite number, kept inside 1 to `TW.SPEED_MAX`; anything else is refused). Only `game.SetTimeScale`
is called, never `host_timescale`, so `sv_cheats` stays off. The speed is put back to 1 on shutdown and when anything else changes the time scale.

| Finding | Risk | Outcome |
| --- | --- | --- |
| The `cvar` command was edit-tier: with pb_menu_admin_only 0 any player could change every PB setting (budget, governor, debug recorder, compat patches, the admin switch itself) | Privilege: griefing and lag by a non-admin on servers that opened editing | NC.CvarTier: perf, debug, maintenance settings and menu_admin_only always need an admin; war rules stay edit-tier. |
| `veh_add` blocked traversal but accepted any .txt under data/ | A non-PB data file could be named: existence probe of other addons' data, and its path stored in the shared library | NC.DupePath: only files inside V.SEARCH_ROOTS (pb_vehicles, advdupe2). |
| `Fixes.nav_generate` ran the engine's nav_generate (minutes-long freeze); no problem row offered it any more | Dead code holding the only engine command PB could run | Removed. |
| `pb_enlist` had no cooldown: each call copies, encodes, writes and decodes a whole vehicle | Any player could bind it and lag the server | 10 s per player (I.ENLIST_COOL), checked before anything is copied. |

## Pass 3 (STATE 429): client code and pb_dev

Clean: the client reads no files, no SteamIDs and no convars but PB's own and gmod_language; it plays only stock
sounds; no HTML panels or URLs. CreateClientsideRagdoll acts on PB soldiers' corpses only (NWBool PB_Inf); the fog
hooks act only while PB renders its own war-map picture; the spot key (middle mouse) does and says nothing for a
player without a side. pb_dev is a server convar (console only) and the loader also needs lua/pb/dev/sv_live.lua,
which addon.json excludes: in a release install it does nothing (dist/pb_npc_bases has no lua/pb/dev, lua/tests or
lua/gluatest).

| Finding | Risk | Outcome |
| --- | --- | --- |
| OnPlayerChat "PB_Title" replaced the chat line of every player with a PB title (everyone: "Private" at score 0) and returned true | Suppressed the gamemode's and other addons' chat formatting for all chat while pb_hud was on (the default) | Opt-in client setting pb_chat_titles (default 0), with a My HUD toggle that says what it does. |
| pb_battlecam_dead defaulted to 1: CalcView took every dead player's camera whenever a war had action | Overrode the gamemode's death and spectator cameras by default | Default 0 (opt-in). |
| The welcome message told players to "Say !pb" (retired chat command) | Wrong instruction | Points at the context menu (hold C, PB Command). |

## Pass 4 (STATE 430): server hooks on shared events, and the entities

Every server hook on a non-PB event was read (56). Those that return a value (CanTool, CanProperty, PhysgunPickup,
GravGun*, CanPlayerUnfreeze, CanPlayerEnterVehicle, EntityTakeDamage, ACF_PreDamageEntity, ACF_OnPushEntity,
OnNPCKilled, PlayerUse) test for a PB entity first (PB_Unit, PB_Squad, a pb_ class, a PB charge) and return nothing
otherwise. Two set a PB-named marker on non-PB things (contraption PB_HitAt, player PB_HurtAt); harmless. OnLuaError
only records while an admin has the recorder on. pb_base and pb_zone are Spawnable + AdminOnly; pb_soldier and
pb_missile are not spawnable. pb_base Use opens PB's own menu for the user.

| Finding | Risk | Outcome |
| --- | --- | --- |
| A pb_base or pb_zone inside a player's dupe was created or refused by the duplicator addon's own rules; PB checked nothing | A non-admin might paste a base (a war's worth of AI vehicles) where the duplicator does not honour AdminOnly | PB.PasteWarEntity is the registered duplicator factory for all four PB classes: bases and zones need the "edit" tier, soldiers and missiles are never pasted. |
| ENT:ApplyConfig took a dupe's PB_BaseConfig with an unbounded ID string, unchecked colour components (NaN, non-numbers) and an unbounded roster | Malformed dupe data: oversized networked string, errors, memory | ID at most 40 chars, colour components finite and 0..1, roster 64 entries of at most 160 chars. |

## Pass 5 (STATE 431): licences, the last outside patch, chat broadcasts

| Finding | Risk | Outcome |
| --- | --- | --- |
| GuardedPenetrateMapEntity is a modified copy of an ACF-3 function; ACF-3 is MIT (local install's LICENSE, Copyright (c) 2019 Stooberton) and the shipped file carried no notice | Licence breach on release | The MIT notice is reproduced in sv_acf_guards.lua (comments ship; .md files do not). NOTICE.md added for the repository. |
| The paster and dupe reader follow AdvDupe2's procedure and file format with no credit | Attribution | "Credit: AdvDupe2" headers in sv_paste.lua, sv_paste_constraints.lua, sv_dupecodec.lua. They are PB's own code; no AdvDupe2 source is included. |
| The ACF lethal-check hook wrapper was installed by its own timer, outside the patch registry | Not restored on ShutDown; ignored pb_compat_patches | Registry entry acf_lethal: watched, restored, switched off with the rest. |
| PB.Notify broadcasts (round, campaign, territory news) were printed to every player's chat, also with the PB HUD off | Chat noise for players who opted out | The note carries a broadcast bit; a client with pb_hud 0 does not print broadcasts. Personal lines always show. |

Follow-up (STATE 432, owner: "give it MITs license"): PB is MIT (LICENSE; holder written as "PB NPC Bases
contributors", the owner may put a name there). AdvDupe2's licence was read on GitHub (wiremod/advdupe2 LICENSE): Apache
License 2.0, no NOTICE file. Whether following its paste procedure makes PB's paster a derivative work is a legal
question; PB complies as if it were: the three files name the licence, say they were changed, and the full Apache 2.0
text ships in lua/pb/licenses.lua (comments only) with PB's and ACF-3's MIT texts.

## Pass 6 (STATE 433): the dupe decoder, read line by line

sv_dupecodec.lua: every read is bounds-checked (Need), depth and value counts are capped, NaN keys are refused, the
container asks util.Decompress for a capped size, and nothing throws. Who can feed it a file: bundled ACF packs, an
admin's veh_add (files under pb_vehicles or advdupe2 only) and pb_enlist (encoded by AdvDupe2 from live entities).

| Finding | Risk | Outcome |
| --- | --- | --- |
| Back-references (tag 247) let a small file expand without limit: MaxValues counted values read, not values reachable. Ten references per level over eight levels is 238 bytes naming 10^8 values | Memory and CPU exhaustion by one crafted dupe file | Each finished table records its expanded size; a table over MaxValues is refused ("dupe expands to too many values"). |

Not a finding: back-references to a table still being read (cycles). A first version of this fix refused them and the
oracle test failed on all 16 bundled dupes: real ACF dupes hold cycles (each part's _contraption.CostObj.Contraption).
PB walks dupe data only through table.Copy, which tracks visited tables, so a cycle is one pointer. Do not refuse
cycles; anything new that walks a dupe recursively must track visited tables.

## Pass 7 (STATE 434): every file PB reads back from the data folder

Read: sv_persist.lua (map save, learned choices), sv_brain.lua Brain.Load, sv_adapt.lua ImportAll, sv_vehicles.lua
V.Load, sv_campaign.lua C.Clean. The map save, brains and campaign validate every field; learned choices import under
a pcall per learner.

| Finding | Risk | Outcome |
| --- | --- | --- |
| V.Load took vehicles.json as it came: no size cap, entries of any type, fields of any type, and each entry's File and Root (what PB then reads) straight from the file | A damaged or edited library made code that expects tables of plain fields throw every second (state snapshot, problems list), and could point PB at any file under the game folder | Packs.CleanLibrary: string id, table entry, a .txt inside ACF's packs (GAME, data_static/) or the dupe folders (DATA), plain fields plus one level (the profile), 2000 entries, file under 8 MB. The owner's real library passes whole (21 of 21). |
| P.Load rebuilt a saved base's colour as Vector(x or 0, ...) before ApplyConfig | A save without a colour painted the base black; a non-numeric component threw after the base had spawned | The colour goes to ApplyConfig as saved (typed and bounded there); none keeps the default. |
| A zone named twice in a save was created twice | Duplicate zones | P.Clean keeps the first of each name. |
| Quarantine renamed a bad save to .bad without removing an older .bad | file.Rename does not overwrite: the bad save stayed and was re-read at every map load | The older .bad is deleted first. |

## Pass 8 (STATE 435): what ships

Rebuilt dist/ (package.py: 95 files, 1253 KB) and built the Workshop package with gmad (check.py --gma: 90 files, 1.2 MB;
88 Lua, materials/pb/menu.png, resource/localization/en/pb_npc_bases.properties). Neither holds anything from dev/,
lua/pb/dev, lua/tests or lua/gluatest; the only non-Lua files are the icon and the text file.

| Finding | Risk | Outcome |
| --- | --- | --- |
| The LICENSE file added in STATE 432 has no extension; gmad's whitelist refused it and the Workshop build failed. The default gate does not run gmad | The release could not have been built | addon.json ignores LICENSE; package.py requires that ignore (and *.md), so the default gate now fails without it. The licence texts reach Workshop users in lua/pb/licenses.lua. |

## Pass 9 (STATE 436): second sweep of the shipped tree, different patterns

Clean (grep of dist/pb_npc_bases/lua, zero real hits): Kick, Ban, KickID, SetUserGroup, ULib/ulx calls, IPAddress,
StripWeapons, GodEnable, Freeze, Spectate, SetTeam, SetFrags, ScreenFade, SetEyeAngles, SetViewEntity, loadstring,
escaped-byte strings, jit.*, game.CleanUpMap, changelevel, sv_cheats, rcon. Global writes (LuaJIT bytecode listing,
GSET, every shipped file): only `PB`. Player state PB sets: health at a depot (R.Medic, up to the player's own maximum)
and PB-named fields.

| Finding | Risk | Outcome |
| --- | --- | --- |
| pb_debug_timescale (superadmin) called game.SetTimeScale | A shipped command changing the whole server's time scale | Moved to lua/pb/dev/sv_debug_dev.lua (not shipped). The other shipped debug commands act on PB's own units only. |
| sv_scheduler.lua read the collector's pause by setting it to 200 and back at load | A global collector parameter written, for an idle-GC feature that is off by default | Uses LuaJIT's default (2) as a constant; PB sets no collector parameter. |
| sv_unit_spawn.lua printed a debug.traceback when a vehicle's baseplate was removed in its first 12 s | Leftover diagnostic: stack traces naming other addons' files in the server console | Removed. |

## Pass 10 (STATE 437): the debug recorder, and PB on a server without its dependencies

Recorder (sv_debug.lua): off by default; pb_debug_record is an admin-tier setting (pass 2); it records player
nicknames only (no SteamID, no address); dump file names are the map, a reason stripped to [A-Za-z0-9_] and a numeric
unit id; the folder is pruned to 300 files each time the recorder turns on (Safe(PruneDir)), with at most 20 error and
60 death dumps a session. No finding.

Load without dependencies (LuaJIT bytecode listing of every shipped file's main chunk): no file reads ACF, AdvDupe2,
WireLib, CFW, CPPI, Primitive or prop2mesh at load; the one top-level dependency read is CAMI, guarded. PB loads
clean on a server with nothing else installed.

| Finding | Risk | Outcome |
| --- | --- | --- |
| War.Start did not check for ACF-3: without it (or with a controller-less ACF) the bases were placed and "War started" announced, and no vehicle ever came | Works-as-intended failure on the most likely install mistake; the reason sat only in the Alerts list | War.Blocked: Start refuses with the problem list's own sentence and places nothing (menu button, pb_war_start and a start waiting for navigation all pass through it). |

## Pass 11 (STATE 438): missing optional dependencies at run time

The bundled ACF vehicles (16 fixtures) are built of primitive_shape (383 parts), prop_physics (271), sent_prop2mesh
(82), ACF parts, primitive_convex_hull (36), sent_tanktracks_auto (13) and Wiremod parts. A class with no duplicator
factory goes through the paster's generic path.

| Finding | Risk | Outcome |
| --- | --- | --- |
| A part whose class the server cannot make was skipped silently (the reason was kept only by the warm-up), and ents.Create was called for every such part | Without Primitive or prop2mesh vehicles came out without their hull or shell and nothing said why; one engine console error per part (hundreds per vehicle) | P.Missing records each class once (not for a scripted class, not when the server is out of edicts) and skips later parts without asking the engine; the problem list's missing_parts row names up to four classes with their addon (NC.AddonOf). README lists Tank Track Tool. |
| ErrorText still held "Advanced Duplicator 2 is not installed ... PB cannot build vehicles yet"; only a dev file emits that error | Dead text with a false claim | Removed. |

## Pass 12 (STATE 440): static checks on code that has never run in the game

Three scans of the shipped tree, none needing the game:

- Global reads (LuaJIT bytecode listing, GGET): 190 names, every one a real GMod global, enum or library. Client-only
  names read in server or shared files (render, Material, ClientsideModel, CreateClientConVar, language) all sit in
  `if CLIENT` blocks or behind a guard; CFW is guarded.
- Calls into PB's own modules (564 distinct `Module.Function(` calls, module aliases resolved per file): every one has
  a definition. The scan was proved by removing two definitions in memory (both reported).
- Method names called once and defined nowhere in PB (147): engine, Derma, NextBot and NetworkVar methods, plus five ACF
  methods; the unguarded ones (RegroupWeapons, LaseTarget, GetShiftTime) exist in the installed ACF-3 controller.

| Finding | Risk | Outcome |
| --- | --- | --- |
| PB calls six methods of ACF-3's controller directly (ProcessDrivetrain, ProcessDrivetrainLowFreq, ProcessTurrets, RegroupWeapons, LaseTarget, AnalyzeCams). The old_vehicle_mod row only covered a missing controller class | An ACF-3 of another version with the class but without a method: errors on every vehicle every tick, no explanation | NC.CONTROLLER_METHODS and NC.ControllerLacks: War.Facts checks the installed controller's entity table, the old_vehicle_mod row names the missing method and War.Blocked refuses the start. ProcessGuidance is optional (Unit:AIO backs off). A test keeps the list in step with the unit code. |

## Pass 13 (STATE 441): more name cross-checks, player text, and the scans made permanent

Clean: every PB.CV / PB.ClientCV reference (130) names a registered setting and every PB.Net name is registered; every
PB_ hook that is listened for (15) is fired (five are fired with no shipped listener: the extension points of
EXTENDING.md); every PB_ networked name (17) is both set and read, with one type. Player-chosen text (faction, vehicle
and player names; server-built sentences): no string.find / match / gsub takes a variable pattern, and no name is ever
a format string (the menu's LT(text) with non-literal text passes no arguments, so nothing is formatted; PB.L formats a
translation under pcall). That closes the menu state item.

No finding. The scans of passes 9, 12 and 13 are now `dev/tools/static_scan.py`, a step of `check.py --internal`: it
seeds six faults in memory on every run and fails if it does not report each one.

## Pass 14 (STATE 445-446): what PB tells people, checked against the code

The Workshop draft and the README were read claim by claim against the source (defaults, constants, behaviour).
Correct as written: pb_budget_ms 2, the difficulty table's reaction times, the type table (MBT 25 deg, SPG 2500 u),
squad and safe-zone defaults, the depot radius.

| Finding | Risk | Outcome |
| --- | --- | --- |
| "Nobody shoots you unless you attack them" (four in-game messages, README, Workshop draft) while pb_armed_hostile defaults to 1 | A neutral player in an armed ACF vehicle is shot after being told otherwise | NC.NeutralStance gives the true sentence for the server's two settings; all texts corrected (STATE 445). |
| The server console called the optional ACF SWEP pack a REQUIRED component | Wrong instruction to server owners | "Optional" (STATE 445). |
| README: "falls back to AdvDupe2 only if its own paster fails"; V.PasteAD2 exists only in lua/pb/dev | A promise the shipped mod does not keep | README says only pb_enlist uses AdvDupe2 (STATE 446). |
| README: "Pastes are attributed to the base's placer"; PBState.OwnerSID (the placer's SteamID64) was written in three places and read nowhere | A stored player identifier with no use, and a stale claim | The writes and the PlayerSpawnedSENT hook are removed; README states the vehicles are world-owned (STATE 446). |
| Workshop draft pointed server owners at dev/docs/REFERENCE.md "in the addon folder" | The package holds no docs | `find pb_` in the console (STATE 445). |

Also read and correct as written (2026-11-24): the ten field tips (War.TIPS): field repair once a minute
(R.FIELD_EVERY 60), salvage on foot within D.SALVAGE_R, the officer's warm tint, and every command they name
(tips_test already requires each to exist). The setting help texts were checked in STATE 406.

## Still to audit

Nothing open offline. What is left needs the game: RELEASE.md, "Live checklist".
