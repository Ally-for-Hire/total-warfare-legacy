# Live testing in the owner's own client

Headless runs (`dev/tools/swarm.py`) cannot see the client: HUD, sound, FPS, entering vehicles, the owner's other addons.
Live testing runs PB in the owner's real game and reads what happens.

The live tools live in `lua/pb/dev/` (never shipped). The server loads them only when `data/pb_bases/dev.txt` exists or
`pb_dev 1` was set before the map loaded; without that, none of `pb_live*` exists.

A probe is one entry in `sv_live.lua`'s `Probes` table: `Probes.<name> = function(ply, args)`, run by
`pb_live_report <name> [args]` (args[1] is the name). It writes `data/pb_live/<name>.json` and stays read-only unless its
note says otherwise; any other name writes the regular report.

| Command | What it does |
|---|---|
| `python dev/tools/live.py start [--map M]` | launches the client into singleplayer M with `-condebug` and `pb_live 1`; if it is already running, turns logging and live reports on |
| `python dev/tools/live.py start --dedicated [--map M] [--players N] [--tools] [--preset NAME]` | runs PB on a dedicated server with the bare-minimum "pb" addon profile (plus the map's Workshop item; `--tools` adds small building tools) (srcds instance `pb` from `GMod-LLM-Wiki/tools/gmod_server.py`, data/pb, pb_bases, pb_live shared with the client so reports work unchanged) and joins it with the client: server tick cost without client frames folded in. The server starts with the owner's own PB settings (every plain `pb_*` value in the client's `cfg/server.vdf`; without them it ran PB's defaults, HL2 NPCs instead of PB soldiers), and `cmd`/probes go through gmod_server.py's channel (`data/gmod_server/cmd.txt` in the instance): PB's `cmd.txt` runs on listen servers only. Close the client first; `watch` then follows the server's console.log |
| `python dev/tools/live.py cmd "<cmd>"` | runs console commands in the running client (`gmod.exe -hijack`) |
| `python dev/tools/live.py report [--seats]` | `pb_live_report`: writes and prints `data/pb_live/report.json` |
| `python dev/tools/live.py watch` | follows `garrysmod/console.log` and prints PB problem lines only (errors, recycles, give-ups, paste failures, team kills) |

With `pb_live 1` the server also writes the report every 10 s (short windows, so bursts a player feels are not averaged away) (`lua/pb/dev/sv_live.lua`): server tick health (average,
worst, frames over 50/100 ms), PB's own ms per tick and heap, Lua errors from every addon (deduplicated, PB's flagged),
units and their trouble, team kills, paste and prop-protection counters, and each human player's own seats with the
ACF state that decides entry (unlinked crew, all crew killed, seat legality). `report --seats` additionally asks every
`CanPlayerEnterVehicle` hook by name which one refuses (explicit only: ACF's hooks show the player a warning when asked).

Deaths: `Counters.Deaths` counts every vehicle death by cause (crew, no_ammo, heavy_damage, knocked_out, immobile,
disarmed, health, flipped, removed). Stalls: `Counters.Stalls` counts every vehicle stall by cause and `Counters.WaterEscapes` every water escape, uncapped.
Use them, not the console: `[PB-stall]` lines stop after 300 per rolling hour (a flood guard), so counting console
lines in a long session undercounts (it once read "no stalls" while vehicles were still stalling).

Commands reach the client two ways: `gmod.exe -hijack` (worked for a client live.py launched; a Steam-launched 64-bit
client ignored it) and PB's file channel `data/pb_live/cmd.txt`, read every 2 s, which runs only `pb_*` commands and
`con_logfile`. Lua cannot turn on console logging (`con_logfile` is refused from Lua), so a client started without
`-condebug` writes no console.log; `watch` then follows the live report instead (new errors, recycles, give-ups, team
kills, lag windows).

`pb_live_report features` runs `lua/pb/dev/smoke_features.lua` (first run: starts a war and joins the first human; later runs exercise careers, streaks, strikes, spotting, wingman, escort, contracts, drops, forts, officers, alarm and blast wreck once each in pcall -> `pb_live/features.json`); `pb_live_report buy` (`smoke_buy.lua`) says per library entry which roster filter drops it (Struck, Immobile, error, aircraft) and per base which purchase gate holds. Both files are re-read on every call, so they change without a reload. `lua_run` and `lua_openscript` are blocked through the cmd.txt channel (`game.ConsoleCommand blocked!`); new probes reach a running server through autorefresh of `sv_live.lua`.

`pb_live_report <sub>` probes (write `data/pb_live/<sub>.json`; send through `cmd.txt`, e.g. `pb_live_report gc 90`):

| Sub | What it measures |
|---|---|
| `seats`, `owners`, `ents`, `armor`, `autotest`, `pastetest [file <path> / bare]`, `trim`, `clinfo` | entry, ownership, entity and paste checks |
| `soldierdmg [shadow]` | nearest soldier: hooks blocking damage, real damage and bullet health change, physics object and ACF.Check; `shadow` gives soldiers without one a physics shadow |
| `acfdmg` | one ACF hit on a soldier outside its safe zone, scaled and unscaled (the ratio is `tw_soldier_vehicle_damage`), the infantry missile warheads, and its speed 0.3 s after a non-lethal blast with a huge push |
| `botcost` | microseconds per call of each step of a soldier's movement tick (Approach, FaceTowards, IsStuck, GetPos, path:Update, path:GetCurrentGoal) and of a whole BehaveUpdate, on one live soldier; plus stuck and goal counts and the average / slowest speed of soldiers with a goal |
| `entthink` | 5 s: ms per second each live scripted entity class spends in its own Think, BehaveUpdate, BodyUpdate and physics methods (what hook profiles cannot see); class tables are restored exactly |
| `dmgcheck` | why a player cannot hurt PB vehicles: per unit spawn protection and distance home, and every `ACF_PreDamageEntity` hook that refuses a hit from the host on one part (with its source) |
| `baseplates` | every ACF baseplate: owner, PB or not, solidity, size vs physics box, 4 plate-only traces through its centre, its seat pods; every scalable ACF entity's scaled mesh vs real physics box (convex count, dupe mods); each human's crosshair hit, what lies behind it, and PB's CanTool / PhysgunPickup answer (selection faults) |
| `bases` | each base entity's faction, collision group and solid type (bases collide with nothing) |
| `banter` | whether the general banter is loaded, lines said, per base whether its general's intent callback is hooked and its target |
| `squads` | each squad's order distance, escort and path; per soldier position, speed, goal and leg distance, enemy |
| `prof` | server hook/timer cost by name |
| `alloc` | garbage per hook (KB/s) and total heap growth, ACF_OnTick listeners included |
| `hitches` | the last 40 ticks over 100 ms with entity churn, ACF damage, paste, PB ms and heap drop |
| `gc [W]` | Vector/Angle/Entity finalizers, one full collect timed, slow ticks with step multiplier default vs 400 (W s each) |
| `gcspy [W]` | wraps `collectgarbage` for W s (default 120): every caller (except reads) with time, and whether slow ticks had one |
| `physab`, `renderab` | A/B windows: physics frozen, PB vehicles/soldiers hidden |
| `animhealth` | every infantry member judged, seen or not (sv_live_anim.lua): T-pose (ragdoll/reference sequence), slide (moving over 40 u/s on a sequence without ground speed), treadmill (a moving sequence on the spot), frozen (cycle unchanged since the last sample). The 10 s report's `Counters.Anim` counts the same for members a human could see; `Persistent` = flagged 3 samples running. `selftest.py --watch-all` makes every PB soldier count as watched, so a run with no human judges them too. `--cvar pb_name=value` (repeatable, `pb_*` only) sets a PB convar for the run (selftest and swarm). `selftest.py --phys-ab` alternates 10 s windows of live / frozen PB vehicle parts from 120 s and samples srcds CPU every second (`runs/<tag>/cpu.json`, marks in `result.json` `phys_ab`); `selftest.py --cpu` samples the same CPU file without the A/B. A `nodrive` stall line is followed by `drive: ...` (missing gearbox link or wheels, then any links ACF's clocks broke in the last 60 s: `broken links: source->target reason N s ago`; or each engine on / off / destroyed / disabled with ACF's reason; for an engine that is off: the vehicle's fuel tanks, their fuel, how many are on, `linked` = usable tanks linked to the off engines (ACF burns only from tanks sharing the engine's parent), `destroyed` = tanks shot to zero health). A `stuck_driving` stall line (drivetrain fine, nothing ahead, not moving) is followed by `drivestate: gear G, rpm R, throttle T, brakes L/R, latched N/W` (wheels the ACF controller welded to the plate as a parking lock). An awake unit whose engines are merely off switches them on again every 2 s at most, counted in `result.json` `engine_restarts`. `all_spawned` expects each base's fair share of the global cap (`pb_max_units`, default 4: two bases get 2 each) when that is below `--units`; the probe records the cap in `result.json` (`cap`). Maps that ship as Workshop archives (bigcity, the Empires maps) load only through `swarm.py` (it extracts them); `selftest.py` on one hangs at boot. `selftest.py --alloc` runs `pb_debug_alloc 60` 60 s in (report in the run's console.log) and result.json carries `paste_gc` (garbage KB by paste phase: Copy, Place, Create, Finish, Parts) |

Client side: `pb_live_cl_prof`, `pb_live_cl_fps <tag>`, `pb_live_cl_classab`. The report also carries `Rescue` (rescued,
righted and relocated vehicles; dev/docs/PERF.md).

`prof` and `alloc` wrap only hooks named by a string. A hook keyed by an object (an entity) is called with that
object as self; re-adding a wrapper under such a key broke ACF crew in the owner's game (every crew Think errored with
`EnforceGForces` nil, 6011 times, until a map reload; DLib's hook library was loaded). Object-keyed hooks are not
profiled. `pb_debug_alloc [s]` counts PB's own garbage per scheduler task and the unit pump; `pb_debug_perf` prints PB's
slow ticks with their spans and the incremental paste's worst ticks and slow parts.

`python dev/tools/soak_live.py --minutes 120 --units 24 --restore "pb_max_units 4"` is the PLAN Phase 7
soak: it sets a test population, records the live report every 10 s to `data/pb_live/soak.csv` (units,
soldiers, entities, hooks, PB tasks, heap, PB ms, tick health, recycles, pastes, errors) and restores the given settings
at the end whatever happens; read the current values first. Do not edit PB's Lua during a soak (the game reloads it).

Rules: launching or sending commands brings the game window forward, so only when the owner asked for live testing.
Never change the owner's settings or addons from here; read, report, fix PB.

### Client frame tools (`cl` prefix in cmd.txt)

- `cl pb_live_cl_phases`: 6 s split of each frame into Logic (frame start to RenderScene: on a listen server this holds
  the server ticks run in the same process, plus client Think), Sky, World, Opaque, Gap, Translucent and After (effects,
  HUD, present, GPU wait), with scene views per frame and the client render settings, read only ->
  `cl_phases.json`. Use it first: it is measured on the same frames, so a moving camera does not skew it.
- `cl pb_live_cl_classab [repeats] [class ...]`: hides entity classes in turn (client-side) against a fresh baseline.
  Noise is about +-8 ms per window while the owner plays (no-op classes "saved" 5-9 ms); repeat 3+ times, keep the window
  focused (an unfocused GMod window caps near 20 fps).

`report.json` `Counters.TurnChanges` / `ThrottleChanges`: every change of a vehicle's turn or throttle command since load
(two reports a known time apart give presses per vehicle-minute: the wiggle measure).

`tw_live_report works [class|shot|clean]`: the foundry's vehicles of one class (tank, ifv, apc, spg, aa) side by side, captured from the first player's view to the client's data/tw_shots; wait about 20 s and use `works shot` for a capture after the meshes have streamed. Probes are called as (ply, args): args[2] is the first word after the probe name.
