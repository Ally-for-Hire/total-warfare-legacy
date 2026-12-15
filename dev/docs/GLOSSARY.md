# Glossary

The words TW's code and docs use, and what each one means. When a name in code disagrees with this page, this page
says what is meant; rename the code when you touch it.

| Word | Meaning | Where |
| --- | --- | --- |
| **side** / **base** | One army in the war. A base entity (`tw_base`) is a side's home and identity; `TW.ActiveBases()` lists them, `TW.BasesHostile(a, b)` says who fights whom. | `entities/tw_base`, `sv_factions.lua` |
| **faction** | The look and voice a side plays as (Combine, rebels, ...): models, names, radio voice. | `sh_factions.lua` (`TW.FactionData`) |
| **cell** / **sector** | One square of the territory grid laid over the map (about 12 across). Sides take sectors by holding them. | `sv_sectors.lua` |
| **region** | A named group of cells that changes hands as a whole and is what assaults target. Older code says **zone** for this. | `sv_regions.lua` |
| **site** | A resource cell a side can build a post on (Expand). Fort uses the word loosely for "a cell or a base". | `sv_expand.lua`, `sv_fort.lua` |
| **post** | A small outpost a side builds on a site. | `sv_expand.lua` |
| **work** | Anything a side builds in the world: post, cover, mine, nest. | `sv_expand.lua`, `sv_fort.lua`, `sv_emplace.lua` |
| **unit** | One AI vehicle (an ACF contraption under TW's control). | `sv_unit*.lua` |
| **squad** | A group of infantry with one order. | `sv_infantry*.lua` |
| **general** | A side's strategic brain: objectives, purchases, assaults. | `sv_general*.lua` |
| **doctrine** | A general's style (hunter, raider, fortress, ...), shaping what it buys and how it fights. | `sh_doctrine.lua` |
| **nav** | The strategic ground graph (`TW.Nav`): TW's own grid, or the map's navmesh / AI nodes when allowed. | `sv_nav.lua` |
| **vehicle lanes** | The vehicles' own column lattice of drivable floors (`TW.VNav`). | `sv_vnav.lua` |
| **ways** | The soldiers' own map of every floor, ledge, gap and ladder (`TW.Ways`). | `sv_ways*.lua`, [WAYS.md](WAYS.md) |
| **field** | Decaying heat maps by position (danger, traps, losses) that planners read. | `sv_field.lua` |
| **job** | Long work run as a coroutine under the shared per-tick budget (`TW.Job`, `TW.Yield`). | `sv_tick.lua` |
| **trace** | Something that happened at a place: one chronicle entry. | `sh_memory.lua`, `sv_memory.lua` |
| **mark** | What a trace leaves in the world: a hulk, a scorch scar. | `sv_memory.lua` |
| **hulk** | The frozen, darkened remains of a destroyed vehicle, solid and destructible. | `sv_memory.lua`, `sv_acf_memory.lua` |
| **place** | A region with a history: its heat, and the name it earns. | `sh_memory.lua` |
| **happening** / **incident** | One event the director starts between battles; it ends in a trace. | `sv_director.lua` |
| **director** | The unseen force that chooses happenings, from crows on a wreck to interventions that change a war. | `sv_director.lua` |
| **provider** | A layer that plugs a mod into the engine through `TW.Providers` (ACF vehicles, soldiers). | `sv_providers.lua`, `dev/tools/layers.py` |
