# Release audit: scope, safety, exploitability

Standing rule (owner, 2026-11-23): the addon's scope is purely itself in use. Anything invasive, suspicious or
exploitable is a release blocker. This file is the audit record; add a row per pass, never delete findings.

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

| Finding | Risk | Outcome |
| --- | --- | --- |
| The `cvar` command was edit-tier: with pb_menu_admin_only 0 any player could change every PB setting (budget, governor, debug recorder, compat patches, the admin switch itself) | Privilege: griefing and lag by a non-admin on servers that opened editing | NC.CvarTier: perf, debug, maintenance settings and menu_admin_only always need an admin; war rules stay edit-tier. |
| `veh_add` blocked traversal but accepted any .txt under data/ | A non-PB data file could be named: existence probe of other addons' data, and its path stored in the shared library | NC.DupePath: only files inside V.SEARCH_ROOTS (pb_vehicles, advdupe2). |
| `Fixes.nav_generate` ran the engine's nav_generate (minutes-long freeze); no problem row offered it any more | Dead code holding the only engine command PB could run | Removed. |
| `pb_enlist` had no cooldown: each call copies, encodes, writes and decodes a whole vehicle | Any player could bind it and lag the server | 10 s per player (I.ENLIST_COOL), checked before anything is copied. |

## Still to audit

- pb_dev: what a server owner enabling it exposes; confirm lua/pb/dev is absent from the built package (dist).
- Client code: anything reading local files, other addons' data or player identity beyond the HUD's needs.
- The lethal-check wrapper is not restored on ShutDown (harmless; make it a registry entry).
- Licensing: GuardedPenetrateMapEntity is a modified copy of an ACF-3 function; confirm ACF-3's licence allows it and credit it.
