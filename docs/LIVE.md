# Live testing in the owner's own client

Headless runs (`tools/swarm.py`) cannot see the client: HUD, sound, FPS, entering vehicles, the owner's other addons.
Live testing runs PB in the owner's real game and reads what happens.

| Command | What it does |
|---|---|
| `python tools/live.py start [--map M]` | launches the client into singleplayer M with `-condebug` and `pb_live 1`; if it is already running, turns logging and live reports on |
| `python tools/live.py cmd "<cmd>"` | runs console commands in the running client (`gmod.exe -hijack`) |
| `python tools/live.py report [--seats]` | `pb_live_report`: writes and prints `data/pb_live/report.json` |
| `python tools/live.py watch` | follows `garrysmod/console.log` and prints PB problem lines only (errors, recycles, give-ups, paste failures, team kills) |

With `pb_live 1` the server also writes the report every 60 s (`lua/pb/sv_live.lua`): server tick health (average,
worst, frames over 50/100 ms), PB's own ms per tick and heap, Lua errors from every addon (deduplicated, PB's flagged),
units and their trouble, team kills, paste and prop-protection counters, and each human player's own seats with the
ACF state that decides entry (unlinked crew, all crew killed, seat legality). `report --seats` additionally asks every
`CanPlayerEnterVehicle` hook by name which one refuses (explicit only: ACF's hooks show the player a warning when asked).

Commands reach the client two ways: `gmod.exe -hijack` (worked for a client live.py launched; a Steam-launched 64-bit
client ignored it) and PB's file channel `data/pb_live/cmd.txt`, read every 2 s, which runs only `pb_*` commands and
`con_logfile`. Lua cannot turn on console logging (`con_logfile` is refused from Lua), so a client started without
`-condebug` writes no console.log; `watch` then follows the live report instead (new errors, recycles, give-ups, team
kills, lag windows).

Rules: launching or sending commands brings the game window forward, so only when the owner asked for live testing.
Never change the owner's settings or addons from here; read, report, fix PB.
