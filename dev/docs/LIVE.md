# Live testing in the owner's own client

Headless runs (`dev/tools/swarm.py`) cannot see the client: HUD, sound, FPS, entering vehicles, the owner's other addons.
Live testing runs TW in the owner's real game and reads what happens.

The live tools live in `lua/tw/dev/` (never shipped). The server loads them only when `data/tw_bases/dev.txt` exists or
`tw_dev 1` was set before the map loaded; without that, none of `tw_live*` exists.

A probe is one entry in `sv_live.lua`'s `Probes` table: `Probes.<name> = function(ply, args)`, run by
`tw_live_report <name> [args]` (args[1] is the name). It writes `data/tw_live/<name>.json` and stays read-only unless its
note says otherwise; any other name writes the regular report.

| Command | What it does |
|---|---|
| `python dev/tools/live.py start [--map M]` | launches the client into singleplayer M with `-condebug` and `tw_live 1`; if it is already running, turns logging and live reports on |
| `python dev/tools/live.py start --dedicated [--map M] [--players N] [--tools] [--preset NAME]` | runs TW on a dedicated server with the bare-minimum "pb" addon profile (plus the map's Workshop item; `--tools` adds small building tools) (srcds instance `pb` from `GMod-LLM-Wiki/tools/gmod_server.py`, data/tw, tw_bases, tw_live shared with the client so reports work unchanged) and joins it with the client: server tick cost without client frames folded in. The server starts with the owner's own TW settings (every plain `tw_*` value in the client's `cfg/server.vdf`; without them it ran TW's defaults, HL2 NPCs instead of TW soldiers), and `cmd`/probes go through gmod_server.py's channel (`data/gmod_server/cmd.txt` in the instance): TW's `cmd.txt` runs on listen servers only. Close the client first; `watch` then follows the server's console.log |
| `python dev/tools/live.py cmd "<cmd>"` | runs console commands in the running client (`gmod.exe -hijack`) |
| `python dev/tools/live.py report [--seats]` | `tw_live_report`: writes and prints `data/tw_live/report.json` |
| `python dev/tools/live.py watch` | follows `garrysmod/console.log` and prints TW problem lines only (errors, recycles, give-ups, paste failures, team kills) |

With `tw_live 1` the server also writes the report every 10 s (short windows, so bursts a player feels are not averaged away) (`lua/tw/dev/sv_live.lua`): server tick health (average,
worst, frames over 50/100 ms), TW's own ms per tick and heap, Lua errors from every addon (deduplicated, TW's flagged),
units and their trouble, team kills, paste and prop-protection counters, and each human player's own seats with the
ACF state that decides entry (unlinked crew, all crew killed, seat legality). `report --seats` additionally asks every
`CanPlayerEnterVehicle` hook by name which one refuses (explicit only: ACF's hooks show the player a warning when asked).

Deaths: `Counters.Deaths` counts every vehicle death by cause (crew, no_ammo, heavy_damage, knocked_out, immobile,
disarmed, health, flipped, removed). Stalls: `Counters.Stalls` counts every vehicle stall by cause and `Counters.WaterEscapes` every water escape, uncapped.
Use them, not the console: `[TW-stall]` lines stop after 300 per rolling hour (a flood guard), so counting console
lines in a long session undercounts (it once read "no stalls" while vehicles were still stalling).

Commands reach the client two ways: `gmod.exe -hijack` (worked for a client live.py launched; a Steam-launched 64-bit
client ignored it) and TW's file channel `data/tw_live/cmd.txt`, read every 2 s, which runs only `tw_*` commands and
`con_logfile`. The channel runs only while `tw_live` is already 1, so on a Steam-launched client (`gmod_win64.exe`, no
`-condebug`) the owner types `tw_live 1` and `con_logfile console.log` in the console once; `tw_live` is saved, and from
then on the channel works. Lua cannot turn on console logging (`con_logfile` is refused from Lua), so a client started without
`-condebug` writes no console.log; `watch` then follows the live report instead (new errors, recycles, give-ups, team
kills, lag windows).

`tw_live_report features` runs `lua/tw/dev/smoke_features.lua` (first run: starts a war and joins the first human; later runs exercise careers, streaks, strikes, spotting, wingman, escort, contracts, drops, forts, officers, alarm and blast wreck once each in pcall -> `tw_live/features.json`); `tw_live_report buy` (`smoke_buy.lua`) says per library entry which roster filter drops it (Struck, Immobile, error, aircraft) and per base which purchase gate holds. Both files are re-read on every call, so they change without a reload. `lua_run` and `lua_openscript` are blocked through the cmd.txt channel (`game.ConsoleCommand blocked!`); autorefresh of saved files is not reliable: the owner's Steam-launched client (no launch options) ran the old code after a save, even a new probe (2026-12-02). `tw_live_reload <path> ...` (`sv_live_cmd.lua`, loaded at map start like the other dev files) reloads TW files in place through the channel: paths under `lua/` such as `tw/sv_unit_sense.lua`, `tw/dev/sv_live.lua`, `tw/cl_hud.lua` or `entities/tw_soldier.lua`; each is compiled first (a file that does not compile is reported and the old code keeps running), `sv_` runs on the server, `cl_` is included by every human client from its own disk, `sh_` and entities both (an entity is registered again under its class; its bare `AddCSLuaFile()` is skipped, the client gets the file through the reload itself). Results: `tw_live/reload.json`. A reloaded file's running coroutine jobs keep the old code until they finish (`nav_solve` restarts once its queue empties). `tw_live_report slowticks [s]` lists the ticks over 100 ms with the Lua hooks and entity thinks inside them and every TW job slice over 50 ms with its step (`TW.JobNote`); timers, net messages and entity creation are not wrapped, so a slow tick with little Lua in it is not proof of engine cost. The report's `Nav.Stats` carries the route planner's worst step times (`WorstEndsMs`, `WorstGapMs`, `WorstCallbackMs`). Client probes go through fixed SendLua snippets (`tw_live_report clcheck`, `clprof`, `clclassab`: the client's hide-by-class frame A/B, `tw_live/cl_classab.json`); `cl <command>` lines through cmd.txt did not run on the owner's client (cause unknown). `tw_live_report ammo [s]` samples every vehicle for s seconds (default 120): main-gun rounds, out-of-ammo and withdrawing, miss streaks, re-lays, targets given up, and each death's living and dead crew and bail count (`tw_live/ammo.json`).

`tw_live_report <sub>` probes (write `data/tw_live/<sub>.json`; send through `cmd.txt`, e.g. `tw_live_report gc 90`):

| Sub | What it measures |
|---|---|
| `seats`, `owners`, `ents`, `armor`, `autotest`, `pastetest [file <path> / bare]`, `trim`, `clinfo` | entry, ownership, entity and paste checks |
| `soldierdmg [shadow]` | nearest soldier: hooks blocking damage, real damage and bullet health change, physics object and ACF.Check; `shadow` gives soldiers without one a physics shadow |
| `acfdmg` | one ACF hit on a soldier outside its safe zone, scaled and unscaled (the ratio is `tw_soldier_vehicle_damage`), the infantry missile warheads, and its speed 0.3 s after a non-lethal blast with a huge push |
| `botcost` | microseconds per call of each step of a soldier's movement tick (Approach, FaceTowards, IsStuck, GetPos, path:Update, path:GetCurrentGoal) and of a whole BehaveUpdate, on one live soldier; plus stuck and goal counts and the average / slowest speed of soldiers with a goal |
| `entthink` | 5 s: ms per second each live scripted entity class spends in its own Think, BehaveUpdate, BodyUpdate and physics methods (what hook profiles cannot see); class tables are restored exactly |
| `dmgcheck` | why a player cannot hurt TW vehicles: per unit spawn protection and distance home, and every `ACF_PreDamageEntity` hook that refuses a hit from the host on one part (with its source) |
| `baseplates` | every ACF baseplate: owner, TW or not, solidity, size vs physics box, 4 plate-only traces through its centre, its seat pods; every scalable ACF entity's scaled mesh vs real physics box (convex count, dupe mods); each human's crosshair hit, what lies behind it, and TW's CanTool / PhysgunPickup answer (selection faults) |
| `bases` | each base entity's faction, collision group and solid type (bases collide with nothing) |
| `banter` | whether the general banter is loaded, lines said, per base whether its general's intent callback is hooked and its target |
| `squads` | each squad's order distance, escort and path; per soldier position, speed, goal and leg distance, enemy |
| `prof` | server hook/timer cost by name |
| `alloc` | garbage per hook (KB/s) and total heap growth, ACF_OnTick listeners included |
| `hitches` | the last 40 ticks over 100 ms with entity churn, ACF damage, paste, TW ms and heap drop |
| `gc [W]` | Vector/Angle/Entity finalizers, one full collect timed, slow ticks with step multiplier default vs 400 (W s each) |
| `gcspy [W]` | wraps `collectgarbage` for W s (default 120): every caller (except reads) with time, and whether slow ticks had one |
| `physab`, `renderab` | A/B windows: physics frozen, TW vehicles/soldiers hidden |
| `animhealth` | every infantry member judged, seen or not (sv_live_anim.lua): T-pose (ragdoll/reference sequence), slide (moving over 40 u/s on a sequence without ground speed), treadmill (a moving sequence on the spot), frozen (cycle unchanged since the last sample). The 10 s report's `Counters.Anim` counts the same for members a human could see; `Persistent` = flagged 3 samples running. `selftest.py --watch-all` makes every TW soldier count as watched, so a run with no human judges them too. `--cvar tw_name=value` (repeatable, `tw_*` only) sets a TW convar for the run (selftest and swarm). `selftest.py --phys-ab` alternates 10 s windows of live / frozen TW vehicle parts from 120 s and samples srcds CPU every second (`runs/<tag>/cpu.json`, marks in `result.json` `phys_ab`); `selftest.py --cpu` samples the same CPU file without the A/B. A `nodrive` stall line is followed by `drive: ...` (missing gearbox link or wheels, then any links ACF's clocks broke in the last 60 s: `broken links: source->target reason N s ago`; or each engine on / off / destroyed / disabled with ACF's reason; for an engine that is off: the vehicle's fuel tanks, their fuel, how many are on, `linked` = usable tanks linked to the off engines (ACF burns only from tanks sharing the engine's parent), `destroyed` = tanks shot to zero health). A `stuck_driving` stall line (drivetrain fine, nothing ahead, not moving) is followed by `drivestate: gear G, rpm R, throttle T, brakes L/R, latched N/W` (wheels the ACF controller welded to the plate as a parking lock). An awake unit whose engines are merely off switches them on again every 2 s at most, counted in `result.json` `engine_restarts`. `all_spawned` expects each base's fair share of the global cap (`tw_max_units`, default 4: two bases get 2 each) when that is below `--units`; the probe records the cap in `result.json` (`cap`). Maps that ship as Workshop archives (bigcity, the Empires maps) load only through `swarm.py` (it extracts them); `selftest.py` on one hangs at boot. `selftest.py --alloc` runs `tw_debug_alloc 60` 60 s in (report in the run's console.log) and result.json carries `paste_gc` (garbage KB by paste phase: Copy, Place, Create, Finish, Parts) |

Client side: `tw_live_cl_prof`, `tw_live_cl_fps <tag>`, `tw_live_cl_classab`. The report also carries `Rescue` (rescued,
righted and relocated vehicles; dev/docs/PERF.md).

`prof` and `alloc` wrap only hooks named by a string. A hook keyed by an object (an entity) is called with that
object as self; re-adding a wrapper under such a key broke ACF crew in the owner's game (every crew Think errored with
`EnforceGForces` nil, 6011 times, until a map reload; DLib's hook library was loaded). Object-keyed hooks are not
profiled. `tw_debug_alloc [s]` counts TW's own garbage per scheduler task and the unit pump; `tw_debug_perf` prints TW's
slow ticks with their spans and the incremental paste's worst ticks and slow parts.

`python dev/tools/soak_live.py --minutes 120 --units 24 --restore "tw_max_units 4"` is the PLAN Phase 7
soak: it sets a test population, records the live report every 10 s to `data/tw_live/soak.csv` (units,
soldiers, entities, hooks, TW tasks, heap, TW ms, tick health, recycles, pastes, errors) and restores the given settings
at the end whatever happens; read the current values first. Do not edit TW's Lua during a soak (the game reloads it).

Unattended runs (nobody at the keyboard): use `--dedicated`. A singleplayer client whose window is not in focus (or that
shows a menu) is paused, so it never reads `cmd.txt` and writes no report; `-hijack` sends to it then leave a stray
`gmod.exe` per call (an "only one instance" dialog). A dedicated server ticks whatever the client does, and the joined
client still shows the HUD and catches client errors.

Rules: launching or sending commands brings the game window forward, so only when the owner asked for live testing.
Never change the owner's settings or addons from here; read, report, fix TW.

### Client frame tools (`cl` prefix in cmd.txt)

- `cl tw_live_cl_phases`: 6 s split of each frame into Logic (frame start to RenderScene: on a listen server this holds
  the server ticks run in the same process, plus client Think), Sky, World, Opaque, Gap, Translucent and After (effects,
  HUD, present, GPU wait), with scene views per frame and the client render settings, read only ->
  `cl_phases.json`. Use it first: it is measured on the same frames, so a moving camera does not skew it.
- `cl tw_live_cl_classab [repeats] [class ...]`: hides entity classes in turn (client-side) against a fresh baseline.
  Noise is about +-8 ms per window while the owner plays (no-op classes "saved" 5-9 ms); repeat 3+ times, keep the window
  focused (an unfocused GMod window caps near 20 fps).

`report.json` `Counters.TurnChanges` / `ThrottleChanges`: every change of a vehicle's turn or throttle command since load
(two reports a known time apart give presses per vehicle-minute: the wiggle measure).

`tw_live_report colony [over|all|<n>]`: films the colony (dev/docs/CLIENT.md) on the first player's client into data/tw_shots/colony_*.jpg (over: each settlement from above; all: every building close; n: one) and lists every tw_structure in data/tw_live/colony.json. `live.py cmd "cl tw_live_cl_colony"`: the client's own view of each tw_structure (drawn, ghost, physics, a trace down onto it) in data/tw_live/colony_cl.json.

`tw_live_report works [class|shot|clean]`: the foundry's vehicles of one class (tank, ifv, apc, spg, aa) side by side, captured from the first player's view to the client's data/tw_shots; wait about 20 s and use `works shot` for a capture after the meshes have streamed. Probes are called as (ply, args): args[2] is the first word after the probe name.

## Seeing: the glance method (owner, 2026-12-07)

A `cam` view draws one warm-up frame off screen first: tanktracks (and anything else that updates only after being
drawn) would otherwise be pictured where it was last seen. Do the same in any new one-frame capture.

Everything visual in TW (a soldier, a vehicle, a build, a scar, a whole fight) is checked by **looking**, with the
owner's `glance` skill, never judged from coordinates or part lists alone. This section is the one home of that rule;
CLAUDE.md, dev/PLAN.md section 5, dev/FOUNDATIONS.md and the handoffs point here.

The method, one view at a time: write a node (view: from where, facing where, how wide; regions: up to seven things with
shape, size, colour; relations: in front of, resting on, inside, overlapping, gap; unknowns: too fine -> zoom, hidden ->
move, ambiguous -> another angle or layer), then resolve the unknowns that bear on the question, each as a child node.
Compare what the views show with the game state and report every difference (looks solid but nothing is there; there
but invisible; drawn in one place, located in another; floating or overlapping). "Looks right" needs references named.

How to get views in TW, strongest first:

| Need | Request (`garrysmod/data/tw_evidence/`) | Answer |
| --- | --- | --- |
| where things are | `req/s_<id>.txt`: `state` | `out/<id>.json`: map, players, every NPC and NextBot (class, position, health, model) and, for TW soldiers, side, frozen and order; TW's purposes, cap, marks, scars |
| his view now | `req/c_<id>.txt`: `shot` | `out/<id>_1.jpg` |
| zoom or move | `req/c_<id>.txt`: `cam x y z pitch yaw` | `out/<id>_1.jpg`, rendered from that point: the player is never moved |
| change over time | `req/c_<id>.txt`: `burst n seconds` (n 1-20, 0-30 s) | `out/<id>_1.jpg` .. `_n.jpg` |
| a pillar's fact on his machine | `tw_live_sees look <tag> / shoot / scar` (cmd.txt) | `tw_live/sees.json`, `tw_shots/sees_<tag>.jpg` (dev/FOUNDATIONS.md "Level 5 built") |

The mailbox is TW's own dev tool (`lua/tw/dev/sv_evidence.lua`, client half in `cl_live_sees.lua`), not a separate
addon: load it with `tw_live_reload tw/dev/sv_evidence.lua` until the loader carries it (STATE F5-4). It answers only
while `tw_live` is 1 on a listen server, at most 8 requests a second, and refuses any malformed line
(dev/tests/evidence_test.lua). Captures are colour only and need the game window not minimised; an unfocused window
still renders, but its frame rate is the background limit. A description built from `state` alone is not a view: label
it so.
