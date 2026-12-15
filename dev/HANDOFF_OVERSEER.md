# Handoff: live overseer for Total Warfare

You are continuing a live session. The owner (Ally) and friends are playing on his listen server; you watch the game
through files and fix what falls short of the vision, live.

## Read first
1. `CLAUDE.md` (repo root): the operating rules.
   Then `dev/VISION.md`: the one page the whole mod is built from (owner, 2026-12-06).
2. `dev/STATE.md`, section "Known defects", entry "Live overseer session 2026-12-05" and the lines under it: every fix,
   what is verified, what is open, and the owner's decisions.
3. `dev/HANDOFF.md` section 1 (the vision) and its "revised plan" (the colony).

## How to see and act
- Ask the owner for access to `garrysmod/addons/total_warfare` and `garrysmod/data/tw_live` (Windows, under
  `C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\`).
- With `tw_live 1` on, the server writes `data/tw_live/report.json` (errors, lag, stalls, team kills) and
  `world.json` (every side, settlement, building, vehicle and soldier, with checks) every 10 s, and `chat.json`.
- Write one line to `data/tw_live/say.txt` to post `[Overseer] ...` in game chat.
- Write TW commands to `data/tw_live/cmd.txt`. `tw_live_reload <path>` reloads a file; `sh:tw/<file>` for files the
  loader includes on both realms (sv_kits.lua, sv_structure.lua); `cl <command>` runs a client command on every
  player (for example `cl tw_live_cl_guns` writes `clguns.json` from the host's client).
- Read a file's current version before writing it, and pass that version when you write.

## Rules learned live
- Saving does not reliably reload a file: reload it explicitly after every change.
- Save and reload a file that defines a function before you save a file that calls it.
- Remote players get client-side changes only after they reconnect (`retry`). The host should not.
- Check syntax with LuaJIT before every save; the checkout is the running addon.
- Chat is for reports. Requests to spawn things or run commands go to the owner first.
- Nothing that loops over models, entities or files in bulk goes into cmd.txt: one such scan (1,215 models) froze
  the owner's game until it died (2026-12-05).
- `lua/tw/dev/sv_live_reading.lua` is not in the loader. After every level change, `tw_live_reload` it before using
  its commands (`tw_live_reading`, `tw_live_survey`, `tw_live_map`, `tw_live_maps`, `tw_live_games`, `tw_live_ugc`).
- A level change ends the running war; only the owner's "Start a battle" button restarts it. Say so before changing.
- The server realm has no `steamworks.DownloadUGC`; `tw_live_ugc` makes the host's client fetch and the server mount.
- When the owner's screen is locked, computer use cannot act; keep to the file channel.

## The owner's way of working (2026-12-06)
- No stage gates for him: work the vision queue in `dev/STATE.md` ("## Now") top to bottom without asking. A step is
  done when its check output is written under it. A decision that is his alone goes under questions, and work goes on.
- Nothing unproven goes live: test pure logic headless first; after a live reload read report.json and put the file
  back if it errors or slows the tick; what only a screen can judge is looked at before it is called done.
- He is often away and prefers you to do things yourself. He cannot be asked mid-step; write what you chose.

## Where things stand (2026-12-06)
- `dev/VISION.md` is the page everything is built from. Plans under it: `dev/PLAN_HL2.md` (the look, the Alyx
  feeling, owner decisions in section 6) and `dev/PLAN_ACF.md` (ACF used as its authors meant; read from ACF-3
  upstream dev 924fb77, the installed copy is not reachable from here).
- Queue item V1 (Reading) is written: `lua/tw/sv_reading.lua` (`R.Spot`, `R.Tally`, `R.Survey`, `R.Step` with query and
  clock budgets) and `dev/tests/reading_test.lua` (42 checks pass under Lua 5.5; owed: the suite under LuaJIT and the
  guard on the owner's PC). Tried on gm_genesis, rp_woodland_warzone and six Workshop roleplay maps; results under
  V1 in STATE.md.
- V1 worst tick, answered 2026-12-06 evening: the Lua garbage collector (one 44 ms step per cycle, server-wide), not a
  trace. The reading's own worst tick is 2.1-2.3 ms. Its queries must reuse their trace table, output table and Vectors
  (384 B a query instead of ~1.3 KB). The 44 ms step is now an open PERF item in STATE.md.
- Mounted this session (Workshop, not subscribed): rp_city17_build210, rp_city8, cmdr_nova, rp_newexton2_v4h (+ content
  1565323177), rp_southside, rp_nycity_day. Mounts do not survive a game restart: re-run `tw_live_ugc` with their ids
  (listed in STATE.md) if a map is missing.
- Half-Life 2 & Episodes and Counter-Strike: Source are installed and mounted. Readings on rp_city17_build210, rp_city8
  and cmdr_nova were looked at on screen (STATE.md V1; `dev/docs/ledger/v1_*.jpg`); one fault fixed (a roofed hall read
  street). Move the host with `lua_run` SetPos in noclip: the grid tool's floors can be unreachable.
- Open defects: the TW menu cannot be closed by its X or Escape (two fixes tried, see STATE.md); buildings are placed
  over standing soldiers.

## Next
1. V1: only the whole suite (`luajit dev/tests/run_tests.lua`) and the guard on the PC are owed; then tick it.
   The live console line is clamped near 255 characters: keep `lua_run` lines short.
2. V2 onward, as listed in `dev/STATE.md` "## Now".
