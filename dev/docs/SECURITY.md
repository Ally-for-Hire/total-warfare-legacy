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

## Still to audit

- Every net.Receive and concommand: admin gating, rate limits, input bounds (sv_net.lua, sv_netcheck.lua, sv_debug_cmd.lua).
- `Fixes.nav_generate` (runs the engine's nav_generate): who can reach it.
- pb_dev: what a server owner enabling it exposes; confirm lua/pb/dev is absent from the built package (dist).
- Client code: anything reading local files, other addons' data or player identity beyond the HUD's needs.
- The lethal-check wrapper is not restored on ShutDown (harmless; make it a registry entry).
- Licensing: GuardedPenetrateMapEntity is a modified copy of an ACF-3 function; confirm ACF-3's licence allows it and credit it.
