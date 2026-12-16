# Show A judge: X3 Menu

Requirement (BUILD_PLAN section 5, X3): a new windowed menu where every action and setting lives. Does not count:
anything needing the console. Written before the builder's slice was read. Whether the menu looks right is the
owner's (section 2, rule 8); nothing here judges looks.

Run: `python dev/judge/show_a_scan.py` from the mod folder (`--json` for data, `--selftest` proves each opposite below
is caught by a planted fault). Exit 0 = PASSED, 1 = REOPENED. Pure static scan with its own Lua tokenizer: it reads
`lua/` only, never the builder's menu_spec data or tests.

## What is player-facing and what is internal (decided before the first scan)

| Class | Rule |
| --- | --- |
| Dev-only | Defined under `lua/tw/dev/` (loaded only with `tw_dev`) or `lua/autorun/`; or help text starting `Internal:`, `Dev:`, `Developer`, `TW debug` (the superadmin console tools of sv_debug_cmd.lua) |
| Player-facing setting | Any `tw_` convar not dev-only: a registry `Var`/`ClientVar` in sh_config.lua, or a direct `CreateConVar`/`CreateClientConVar` |
| Player-facing action | Any `concommand.Add` not dev-only; every `Commands.<name>` in sv_net.lua except `cvar` (the settings channel). `tw_x` and net command `x` are one action |
| Ambiguous | A non-dev convar with no FCVAR_ARCHIVE (server) or save=false (client). Counts as player-facing until its help says `Internal:`; the builder binds it or marks it |
| Data requests | Client net messages other than `tw_cmd` (atlas ask, know install ...) are reported, not failed |

A menu file is `cl_menu*.lua` or any file that calls `K.Area`.

## Checks

| Id | Pass | Opposite (must fail) | How |
| --- | --- | --- | --- |
| X3-COVER | Every player-facing setting and action has a menu control: a settings-page row (page of its realm, label in the plan) or `SetConVar`/`RunConsoleCommand`/`TW.Cmd` naming it in a menu file | A setting or command with nothing in the menu | Scan list vs menu facts |
| X3-a | Every setting, command and net name a menu control names exists (convar or concommand defined, `Commands.<n>` in sv_net.lua and a `CmdSpec` row, cvar name in the registry) | A control naming a ghost | Menu literals vs defined set |
| X3-b | Every control's callback reaches its named setting/command: the cvar channel is live end to end (server handler sets only `TW.Convars`, so a direct `CreateConVar` setting cannot be reached through it), table-driven buttons run what they name | A button whose callback does nothing, or goes through a path that cannot set it | Callback bodies, one level of local calls followed |
| X3-c | No dev-only setting or command appears in any menu control or settings page | A dev convar/command in the menu | Menu literals and registry pages vs dev set |

Pass for the slice: all four PASS, and ambiguous list empty. Cannot be judged here (owner): looks, layout, wording,
whether a flow is easy. Not covered by a static scan (reported honestly): runtime behaviour of a click in the real
client; the opposite there is the owner's play check.
