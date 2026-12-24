# Extending TW

For addon authors and contributors. How the parts fit: [ARCHITECTURE.md](ARCHITECTURE.md); every convar, command,
hook and file: [REFERENCE.md](REFERENCE.md). Before you finish anything: `python dev/tools/check.py` must say ALL PASS (five general checks, see "Check your work").

## Listen to TW from another addon

TW fires these server hooks (`hook.Add("<name>", "MyAddon", fn)`); return values are ignored.

| Hook | Arguments | When |
|---|---|---|
| `TW_UnitReady` | unit | a pasted vehicle is handed to its AI and starts driving |
| `TW_UnitDied` | unit, killer unit or nil | a TW vehicle is destroyed (or shut down for good) |
| `TW_UnitRecycled` | unit | a stuck TW vehicle is removed to be rebuilt |
| `TW_SquadSpawned` | squad | an infantry squad is spawned |
| `TW_SquadWiped` | squad | its last soldier died |
| `TW_SquadComp` | squad, outcome | a squad's anti-armour composition is scored (learning) |
| `TW_RegionTaken` | region, base | a side takes a region |
| `TW_RegionLost` | region, previous owner base | a held region is lost |
| `TW_SectorsBuilt` | (none) | the map's sectors were built |
| `TW_NPCKilled` | soldier, attacker, inflictor | a TW soldier or creature died |
| `TW_LegionFielded` | unit | a third-party unit was fielded for a base |
| `TW_AssaultLaunched` | base, target | a general launched an assault |
| `TW_BaseRemoved` | base | a base is being removed: drop anything you keyed by it (TW's own modules do the same) |
| `TW_NavReady` | source, node count | TW's navigation for the map is ready |
| `TW_ATLaunched`, `TW_ATDetonated`, `TW_ATOutcome`, `TW_ATEnded`, `TW_ATDamage`, `TW_ATKill` | see sv_infantry_missile.lua / sv_infantry_targets.lua | infantry anti-armour missiles and their results |

A unit is a table: `U.Base` (its tw_base entity), `U.Role` ("MBT", "LT", ...), `U.Pos`, `U.Alive`, `U.Ents` (its parts),
`U.Target`, `U.Order`. Read it; do not keep it after `TW_UnitDied` / `TW_UnitRecycled`. Example:

```lua
hook.Add("TW_ZoneCaptured", "MyAddon_Announce", function(Zone, Base)
	PrintMessage(HUD_PRINTTALK, Base:GetFactionName() .. " took " .. Zone:GetZoneName())
end)
```

## Add periodic work

```lua
TW.Every("TW_MyTask", 2, function(now) -- every 2 s while tw_enabled is on
	...
end)
```

`lua/tw/sh_common.lua` has the other things every part needs: `TW.Least(list, cost, under, ok)` picks the nearest, cheapest or
best of a list, `TW.SaveFile` / `TW.LoadFile` keep a table in `data/`, `TW.Finite` checks a number, and
`TW.Ask(name, help, act)` is a console command that answers the player who typed it.

Keep it cheap. For long work use a job (`TW.Job("name", function() ... TW.Yield() ... end)`): a coroutine resumed
once a tick that pauses at `TW.Yield()` after 2 ms. `tw_debug_alloc` shows the garbage vehicle methods make.

## Add something soldiers feel

Anything that happens at a place can be a signal: it lands on the ground, fades, and each man weighs it with everything
else he knows, in points (a man is worth 50). You say what it is worth, never what to do about it. One row, from a server
file, once TW has loaded:

```lua
hook.Add("InitPostEntity", "MyAddon_Gas", function()
	if not (TW and TW.Signal and TW.Signal.Kind) then return end
	TW.Signal.Kind("gas", { Reach = 400, Half = 10, From = "all", Worth = -30, Wakes = true,
		Every = 1, Find = function(emit)
			for _, cloud in ipairs(ents.FindByClass("my_gas_cloud")) do emit(cloud:GetPos()) end
		end })
end)
```

The fields are listed above `S.Kind` in `lua/tw/sv_signal.lua`; TW's own rows are `lua/tw/sv_senses.lua`. `Worth` changes
where men stand, `Pull` makes them fetch it, `Call` brings squads that have nothing to do (hordes too) and the general's
reserve, `Toll` makes vehicles drive round it. A bad row is
refused: `Kind` returns nil and the reason. `tw_feel` in the console lists what each side feels where you stand.

## Add a vehicle behaviour

Vehicle code lives in `sv_unit.lua` as `Unit:` methods called from the three lanes (Slow 2 Hz, Fast 10 Hz, Drive
15 Hz, see ARCHITECTURE.md). Pick the slowest lane that works. Rules that keep TW
light (dev/docs/MODEL.md):

- No new Vector/Angle/table per call on hot paths: compute in numbers, reuse buffers.
- Traces are the expensive engine calls (6-8 us each in the owner's game): cache, spread them over slow ticks, or
  bound them (see `Unit:HullDown` and the branch-and-bound in `Unit:Sense`).
- "Who is near" goes through `TW.Grid.Near`.
- Test it headless: `dev/tests/hulldown_test.lua` builds a unit table with `setmetatable({...}, TW.Units.Meta)` and stubs
  traces with the `TestTrace(T, O)` hook of `dev/tests/run_tests.lua`. Register the file at the end of `run_tests.lua`.

## Add a strategy feature

The general (`sv_general.lua`) is pure Lua with no engine calls. Give a feature a switch in `Gen.Cfg` and measure it:

```powershell
$env:TW_GEN_AB = 'MyFlag'; $env:TW_GEN_AB_SEEDS = '24'; luajit dev/tests/run_tests.lua
```

runs it off and on over 24 seeds from fresh learned state against the naive rusher and general vs general; keep it
only if the numbers say so, and log the result in dev/docs/GENERAL.md's tuning log.

## Add a setting

Server convars: `Var("name", default, "one-line help", min, max)` in `sh_config.lua` (it becomes `tw_name`, never a
`CreateConVar` in the system's own file), and its name in `GROUP_OF` above it (war, zones, players, infantry, perf, debug,
maintenance: the menu's Rules tab; cv_registry_test fails on a setting with none) and, if it does not apply on use, in
`APPLY_OF` ("new": what is created next; "rebuild"). Perf, debug and maintenance settings change without the chat line
every player sees; metadata lands in `TW.CVInfo`. Client
ones (each player's own): `Key = ClientVar("name", default, "help", userInfo, min, max)` in the `TW.ClientCV` table of
`sh_config.lua` (metadata in `TW.ClientCVInfo` on both realms; the convar exists only on the client). A `CreateClientConVar`
whose help starts with "Internal:" is engine state, kept out of REFERENCE.md. Run `python dev/tools/docs_ref.py` to update REFERENCE.md (`check.py --internal`
flags it until you do).

## Add player-facing text

HUD: `TW.L("hud.key", "English text %s", value)`. Menu: `LT("English text %s", value)` in cl_menu.lua (the menu
helpers `Btn`, `Label`, `Check`, `Slider` translate their labels themselves). Then `python dev/tools/l10n.py` updates the
English language file (`check.py --internal` flags it until you do). Translations go in
`resource/localization/<language>/tw_total_warfare.properties`.

## Add an infantry kind

A row `{ Id, Label }` in `TW.InfantryKinds` (`sh_config.lua`: the default order and the base menu's choices, label
translated by `dev/tools/l10n.py`) and its spawn data in `Inf.Kinds` in `sv_infantry.lua` (engine NPC class, key values,
weapons, health; infantry_kinds_test fails on a listed kind without it); for TW's own soldiers (`tw_infantry_engine 1`)
also a model in `BOT_MODELS`. The warm-up builds every kind and weapon at map start by itself.
Creature shots: an archetype's optional `Tracer` and `Impact` (engine effect names) show its ranged attack: a line to the
target and a burst where it lands, skipped while no player can see the creature.

Cover by kind: `Cover = { model, ... }` on a kind sets what its engineers build (`sv_fort.lua` `F.WallModel`: the
longest installed one; with none installed, the plain concrete barrier). Combine raise Combine barricades, the Resistance
scrap barricades; swarm kinds build no cover at all.

Specialists by squad slot: `Special = { [slot] = { Name, Model (path or function), Health (multiple), Medic, Arch } }` on a
kind (Arch: the slot is a creature body from `sh_arch.lua`; if that body's model is not installed the slot stays a plain soldier).
A slot number past the weapon list fires only for that exact slot; lower slots also repeat every weapon-list length. Combine squads lead with an Elite (super soldier, 1.6x health)
and keep a prison-guard shotgunner, and a full squad (6 or more) brings a hunter (flechettes at mid range); rebel squads carry a vortigaunt (a heavy ranged zap) and a medic who heals the most hurt squadmate in reach (`sv_medic.lua`, `TW.Medic`).

## Naming

- `SCREAMING_SNAKE` for constants (`local GHOST_SPEED = 250`). Short all-caps names inside functions are variables and
  camelCase too (`t0`, `npc`, `bp`); the few in-function constants are listed in `dev/tools/rename_locals.py` KEEP_CAPS.
- `PascalCase` for anything that lives or is affected outside the current scope: file-level locals (module aliases and
  shared state), module tables and their fields (`TW.Units`, `Units.Hull`, `self.Target`), globals, and functions
  that change things beyond what is passed in (methods, local functions).
- `camelCase` for variables in scope: locals declared inside a function, parameters and loop variables.

`check.py --internal` checks the camelCase part. `python dev/tools/rename_locals.py lua dev/tests dev/tools/bench` fixes it: scope-aware, it
renames only in-function locals and parameters (never fields, keys, globals, strings or comments), picks a readable name
when the plain one would hide a global (`List` -> `items`, `Ents` -> `entList`), and writes a file only when LuaJIT's
instruction listing of the new file is identical to the old one (names are debug information only).

## Test it in the engine (GLuaTest)

What the headless tests can only mock (real convars, entities and NetworkVars, CFW, the engine's LocalToWorld, ticks
and timers) is tested with GLuaTest: one file per group in `lua/tests/pb/`, returning `{ groupName, cases = {...} }`.
Helpers are in `lua/gluatest/extensions/pb.lua` (`TWTest`): a case with `async = true, coroutine = true` calls
`TWTest.WaitForReady()` first and `TWTest.WaitUntil(cond, timeout)` instead of counting ticks, and ends with `done()`;
spawn through `TWTest.SpawnProp` / `TWTest.SpawnBase` and set convars through `TWTest.SetConvar` with
`afterEach = TWTest.Cleanup`, so the server is left as found. `expect` exists only inside a case function (GLuaTest
sets it in that function's environment): a file-level helper returns a value and the case asserts it. Addons that
install detours late (ACF-3's PhysObj and Entity detours run 1 s after Initialize) may not be live yet when the
suite starts: wait for them and check the live function before testing through them. Only GLuaTest's own matchers exist (`equal`,
`beTrue`, `beLessThan`, ...; see its `skills/gluatest/LLM_GUIDE.md`). Run: `python dev/tools/gluatest_ds.py` (a swarm clone
with ACF-3 and CFW, about a minute; the main server is not touched).

## Check your work

`python dev/tools/check.py` is the gate: five general checks (every Lua file compiles; a headless war under injected
faults runs with no escaped error; the client/server messages round-trip; addon.json is valid; the package ships only
the mod). That is all a change has to pass. `--internal` adds the maintainers' detailed suite (dev/tests, thousands of
narrow checks: a tool for catching wrong assumptions, not a spec to design against), the bench smoke, the regression
guard and the generated-file and naming checks. In the engine, `python dev/tools/gluatest_ds.py`. For cost, the bench: `luajit dev/tools/bench/tw_bench.lua --sizes 24 --only fight
--calib dev/tools/bench/calib/owner_2026-11-20.txt` (counted calls and traces are exact; time is noisy on a busy machine:
use `--repeat`).

## Write a provider (a mod Total Warfare can field)
A provider is one file registered under a name. The minimum is this:

```lua
TW.Providers.Register("mymod", {
	Available = function() return MyMod ~= nil end,      -- is the mod installed
	Has       = function(entry) return MyMod.Defs[entry] ~= nil end,
	Catalog   = function() return { { Id = "grunt", Label = "Grunt", Roles = { "line" } } } end,
	Spawn     = function(entry, pos) return ents.Create(MyMod.Defs[entry].Class) end, -- return the entity, spawned
})
```
A unit that only spawns still fights at the bottom rung: it is made hostile where its entity allows it, it is sent to the
objective when it offers a way to move (a stock NPC, or a nextbot with `GoTo`), and it holds ground
by standing on it. You may add the optional operations (`Repair`, `Blast`, `Smoke`, `Measure`, `Contraption`, `Problems`,
`Facts`) as the mod allows; see `sv_acf_provider.lua` for the fullest example. Anything in the spawn menu's NPC list needs
no provider at all: the `spawnmenu` provider already fields it, and `tw_compat <entry>` says what a war can ask of it.

A provider whose units have a side of their own in the mod may add `Side(unit, base)` (the legion calls it when a unit is fielded
and again when a far-fight marker becomes real), `MoveTo(unit, pos)` (the mod's own way to send it, replacing the stock ways) and
`Caps(unit)` (rungs that replace what looking at the entity found). Two providers use them:

- **`lvs`** (`lua/tw/sv_lvs_provider.lua`): vehicles of the LVS Framework. An entry is the class of any spawn-menu entity based on
  `lvs_base`. A vehicle is spawned with LVS's own AI on (`SetAI`) and put on an LVS AI team from its base (`SetAITEAM`): hostile
  bases take team 1 and 2, allied bases share one, and a base hostile to both falls back to team 3 (hostile to everyone). LVS's AI does
  the driving, aiming and firing; wheeled vehicles are also given the objective through `AISetMovementTarget`. Without LVS the
  provider is inert. Spawning, moving, firing and killing on a real server with LVS installed is not yet verified.
- **`vj`** (`lua/tw/sv_vj_provider.lua`): NPCs of VJ Base (the classes `VJ.AddNPC` lists). A unit is made by the spawn-menu path and
  given one `VJ_NPC_Class` per base (one per alliance for allied bases), so VJ's own AI treats the same side as allies and every other
  side as enemies. An NPC with no enemy is sent to the objective with VJ's `SCHEDULE_GOTO_POSITION`; one in a fight is left to VJ.
  Without VJ Base the provider is inert. Live spawn, move, fire and kill with VJ Base installed is not yet verified.

## Write a faction
A faction is a table (`sh_factions.lua`), or a JSON file in `data/tw_bases/factions/<id>.json`:

```lua
TW.FactionData.Register({ Id = "mine", Name = "My Army", Look = "rebels", Color = Color(200, 40, 40), Doctrine = "standard",
	Roster = { { Provider = "soldier", Entry = "rebels", Role = "line" }, { Provider = "spawnmenu", Entry = "npc_zombie", Role = "line" } } })
```
`Register` refuses a malformed faction and says why. Set `tw_factions mine` to make new bases take it. Rows whose provider is
not installed are skipped, so one faction file works on every server.

Without writing a file: `tw_faction_make <id> <name_with_underscores> <look> [doctrine] [r g b]` makes and saves one from an
infantry look (combine, rebels, police, zombies, antlions), e.g. `tw_faction_make plague Plague_Swarm zombies swarm 90 200 60`;
`tw_faction_list` lists them. `tw_factions` wins over the campaign's returning sides when a war starts. A taken id is refused
(never overwrites a shipped or shared faction); change one with `tw_faction_set <id> <name|look|doctrine|color> <value>`, see it with
`tw_faction_show <id>`, take a row out with `tw_faction_remove <id> <provider> <entry>`. In the menu the **Factions** page does
all of this: make, name, look, doctrine, colour, and add any soldier kind or spawn-menu NPC with a role.

**Doctrines** (`lua/tw/sh_doctrine.lua`) decide how the whole faction fights, not just its general: `standard` (masses,
keeps a reserve), `guerrilla` (raids, few posts, little cover), `swarm` (spreads everywhere, digs nothing, never falls
back), `fortress` (fortifies every cell it holds, pushes only when sure) and `blitz` (expands fast, attacks early,
builds little). Each profile sets the general's doctrine, how many forward posts it keeps, how much it fortifies, how
many squads raid, when it launches an offensive, whether it makes a last stand, and the emplacements (`Nests`: `mg`,
`mortar`, `dupe`, in build order, repeats allowed; `dupe` pastes a vehicle-library dupe with no engine and mobility
'Other', such as ACF's bundled mortar emplacement, as a static unit that takes one of the map's vehicle slots) each forward post digs in once its cover is complete (`lua/tw/sv_emplace.lua`;
a garrison soldier mans each one). Add a profile there to add a doctrine; add a kind to `Em.KINDS` to add an emplacement.
A side that has seen hostile aircraft near its HQ or a post in the last ten minutes builds a SAM site (`aa`) first at
each post, whatever its doctrine lists (a doctrine with no emplacements, a horde, builds none). Emplacements are built
and rebuilt only while a work crew of the side stands at the post, as with its cover.

A faction's vehicles: `tw_faction_vehicles <id> <entry>...` adds acf rows (`clear` removes them). An entry is a pack (its folder or
pack name: every vehicle in it), a dupe path, or a vehicle's name, so a faction can field one ACF bundled pack, a few chosen
dupes, or your own saved vehicles (an old clan's pack against another's). A base that becomes the faction may buy only those
(`TW.Providers.Roster`, the provider's `Roster` op); rows matching nothing leave the whole library.
`tw_faction_add <id> <provider> <entry> [role]` adds one row for any provider (the generic form). A faction's named vehicles
are bought even when switched off in the vehicle menu (naming them is the choice); ones TW cannot drive (boats, emplacements,
aircraft) are not, and `tw_faction_vehicles` says how many of the matches are drivable. `tw_debug_base` prints why a base's
last vehicle pass bought nothing ("general wants infantry", "nothing in its roster (unsupported 4, ...)", "saving for ...").

**A faction's own emplacements.** A row with role `static` names a dupe the faction's forward posts dig in as a gun
emplacement (`lua/tw/sv_emplace.lua`): any library dupe, your own included, even a tank, which then never drives. It is
never bought to drive, it is built first, and a faction that names one builds it whatever its doctrine lists. Quote a
library id in the console, because the console splits words at `:`:
`tw_faction_add resistance acf "acf:y-2_series/y-266_g" static`.

A clan war, all from the console (ACF's bundled packs are afloorida_fazel, bathroom_pass, norinco_ground, pack-a-punch,
y-2_series; your own saved dupes work the same way by name or path). Give each clan its crews' look with `Troops.Models`
in its file (above):

```
tw_faction_make norinco Norinco combine standard 200 40 40
tw_faction_vehicles norinco norinco_ground
tw_faction_make y2 Y-2_Series rebels guerrilla 40 120 200
tw_faction_vehicles y2 y-2_series
tw_factions norinco y2
tw_war_start
```

Live: each base buys only its clan's dupes (`tw_debug_base`: "vehicles it may buy: 1 / 10 chosen (its roster)").

### A faction's own troops

A faction file may carry `Troops`: its own infantry, built on a base kind (`Base`, default the faction's `Look`) with any of
`Weapons`, `Special`, `Cover`, `Models` (.mdl paths), `Health` (1-5000), `SquadMult` (0.5-3) and `Swarm` replaced
(`sv_infantry.lua` `Inf.DeriveKind`; lists capped at 16, bad entries dropped). A weapon name that is an archetype
(`sh_arch.lua`) makes that slot a creature, so a faction can mix men and creatures. Example
(`data/tw_bases/factions/xen_pact.json`, then `tw_factions xen_pact resistance` and `tw_war_start`):

```json
{"Id":"xen_pact","Name":"Xen Pact","Look":"combine","Doctrine":"swarm","Color":{"r":150,"g":60,"b":200},
 "Roster":[{"Provider":"soldier","Entry":"combine","Role":"line"}],
 "Troops":{"Base":"combine","Weapons":["weapon_ar2","antlionguard","weapon_smg1","antlion"],"Health":70,
  "Special":{"3":{"Name":"crab","Arch":"headcrab"}},"Cover":["models/props_wasteland/barricade001a.mdl"]}}
```

Live (60 s against the Resistance): squads of combine soldiers, antlions, antlion guards and headcrabs, its own cover.

## Creatures and their specials
Creatures are archetypes on the soldier body (`sh_arch.lua`: model, hull, speeds, melee or spit, senses, animations), so a
horde costs what soldiers cost. A creature kind is `Swarm` (no cover, grenades, officer or anti-tank team). Specials are
small event-driven files: `sv_infection.lua` makes a man a zombie kills rise in the killer's squad (Combine as zombines)
and lets a dead zombie's headcrab go (`TW.Infection`, chances at its top); new members go through `Inf.AddMember`, which
keeps the NPC cap. An archetype with `Burrow = { Min, Gap, Time }` reaches far enemies underground (antlions: unseen and
untargetable for Time s, up on the nearest walkable node short of the enemy). Add an archetype with `TW.Arch.Register(name, def)` (checked by `TW.Arch.Check`).

## Fight NPCs that are not TW's (zombie-survival maps)
`sv_foreign.lua` tracks every NPC and NextBot TW did not spawn (a map's own, a survival wave, the spawn menu). An engine NPC
that hates the players, or any NextBot, is hostile: TW soldiers and rifle-armed vehicles target it through the grid (kind 4),
and hostile engine NPCs are told to hate TW soldiers. Friendly citizens stay friendly. `tw_foreign 0` turns it off. Place a
base on a survival map and its squads clear the horde around it. Dev check: `tw_arena rebels 8 npc_zombie 12`.

## Where the rules live
The core, engine, terrain and story files name no mod (`python dev/tools/layers.py`, part of the gate; a new file must
be added to one layer's list there). Mod code goes in a provider file;
the engine asks providers (`Providers.Sum`, `First`, `Any`, `Collect`, `Merge`). Prices come from the ledger
(`sv_ledger.lua`); never hand-balance a unit.

### Clans from dupe packs and player models

A faction may set `Doctrine = "arsenal"`: its doctrine is then read from the vehicles it fields (mostly light vehicles: blitz;
mostly SPGs: fortress; else standard; `sh_doctrine.lua` `D.FromTypes`), again every 30 s as packs grow. An `acf` roster row
naming a pack (its folder or pack name) gives every vehicle in that pack, including dupes added to it later.
`Requires = "acf"` keeps a faction off new bases while that provider is not installed. `Troops.Models` may name any model:
the soldier plays HL2 NPC animations when the model has them and the player (HL2MP) set otherwise, so player models from
Counter-Strike or the workshop work. `lua/tw/sv_acf_clans.lua` (OPFOR and BLUFOR) is the worked example.

### A faction's own generated vehicles

`lua/tw/sv_foundry.lua` builds vehicles in a faction's style with the procedural generator (dev/docs/VEHICLE_GEN.md) and puts
them in the vehicle library under the pack `works_<id>`; the faction's roster gets that pack. Shipped styles: Combine,
Civil Protection, Resistance (`Foundry.STYLES`). A faction file sets its own with `Works = { Schools = { "slab", "dome" },
Bias = "protection", Tier = 2, Classes = { "tank", "ifv" }, Livery = "woodland" }` (schools: `Style.SCHOOLS`; bias:
protection, mobility or firepower; tier 0-3; classes tank, ifv, apc, spg, aa; liveries `Look.LIVERIES`), or `Works = false`
to field the library instead. The vehicles are built from fixed seeds each map, never saved as files.
