# Total Warfare contracts

The war engine (core, engine, terrain and story layers, `dev/tools/layers.py`) names no mod. It talks to two contracts. Everything a mod
adds sits behind them. Plan and reasons: `TOTAL_WARFARE.md`.

## Provider (`TW.Providers`, `sv_providers.lua`)
A provider is a table registered under a name: `TW.Providers.Register("acf", { ... })`.

| Field | Meaning |
| --- | --- |
| `Available()` | the mod is installed (absent = always available) |
| `Has(entry)` | the provider can field this entry (optional) |
| `Catalog()` | what it can field: rows `{ Id, Label, Roles }` (optional) |
| `Repair(parts)` | repair and refill a list of entities; returns how many needed work |
| `Blast(pos, filler, attacker, inflictor)` | one explosion through the mod's own damage; true when done |
| `Smoke(a, b)` | the segment passes through a smoke cloud of the mod |
| `Measure(vehicle)` | mass, calibre, guns, racks, raw cost of a player's vehicle (nil when not its kind) |
| `Contraption(vehicle)` | (state table, list of parts) of a vehicle, or nil |
| `Mounted(controller)` | a spawned controller is linked and drivable |
| `Side(unit, base)` | put a unit the provider spawned on its base's side in the mod's own terms (team number, relationship class); the legion calls it (optional) |
| `MoveTo(unit, pos)` | the mod's own way to send a unit; true when an order was given; replaces the stock ways (optional) |
| `Caps(unit)` | rungs (`Moves`, `Hostile`) that replace what `sv_caps.lua` found by looking at the entity (optional) |
| `Problems(facts)` | problem rows for the admin's list (asked even when the mod is missing) |
| `Facts(facts)` | adds what is installed to the facts table (asked even when the mod is missing) |

The engine calls an operation across providers with `Sum`, `First`, `Any`, `Collect` (lists) or `Merge` (fact tables).
A provider that lacks an operation is skipped: a mod with no support plays at the bottom rung (spawn, hostile, hold
ground by standing on it, priced by results). Registered today: `acf` (vehicles), `soldier` (our infantry engine), `spawnmenu` (any spawn-menu NPC), `lvs` (LVS Framework vehicles) and `vj` (VJ Base NPCs).

## Unit (what a provider fields)
Required: `Pos`, `Alive`, `Side` (the base), `Cost`, `Weight`, `Kind`. Optional capabilities, each degrading to the rung
below when absent: `MoveTo`, `Attack`/`Hold`, `SetHostile`, `Health`, `Mount`/`Carry`, `Design`. Today the vehicle `Unit`
(`sv_unit*.lua`) and the soldier squad implement it implicitly; making it explicit is phase 2.

## Faction (`TW.FactionData`, `sh_factions.lua`)
A table, not code: `Id`, `Name`, `Look` (infantry kind), `Color`, `Voice`, `Doctrine`, `Roster` of
`{ Provider, Entry, Role }` rows. Roles: line, assault, heavy, armor, support, scout, air, static. `Register` refuses a
malformed faction and says why; `Available` filters a roster to what the installed providers can field. A base whose
name is a faction's takes that faction's `Look` (`Inf.KindFor`).

## Layers (`dev/tools/layers.py`)
core, engine, terrain, story, acf, soldier, ui; every `lua/tw` file is listed in exactly one. Core, engine, terrain and
story files hold no ACF/CFW word beyond `dev/tools/layers_baseline.json`, which may only fall (gate step `layers`).
