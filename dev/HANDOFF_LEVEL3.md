# Handoff: Level 3, the rules (2026-12-07)

You are continuing the foundations of Total Warfare. Read `dev/FOUNDATIONS.md` first: it holds the owner's direction,
the eight pillars, their bottom-to-top paths, and the results of levels 1 and 2.

## How the owner wants this built

- Every pillar moves up one level together. Finish level 3 for all eight before deepening any one of them.
- Build the smallest correct version. Check only the facts a step cannot be built without. Avoid depth loops.
- Each pillar knows its whole truth from the real game and decides only from it. Nothing guesses.
- After each level, read it live in the game and record what was seen in FOUNDATIONS.md.

## The five levels

1. The engine gives: `lua/tw/sv_truth.lua` (done)
2. TW knows: `lua/tw/sv_know.lua`, `lua/tw/cl_know.lua` (done)
3. **The rule: what each pillar decides from what TW knows (this handoff)**
4. The world does: the decisions are applied
5. The player sees: confirmed on screen

Level 3 decides but does not act. Its decisions are written down and read, not yet applied to the game. That keeps
it safe to run in a live game and lets the owner judge each rule before level 4 makes it real.

## What level 2 gives you (TW.Know)

| Pillar | Read it from |
| --- | --- |
| Map | `K.Map` (cells: `N`, `W`, `X/Y/Z`, `Vis` rows of 32-bit words), `K.Sees(from, to)`, `K.CellAt(x, y, z)` |
| Players | `K.Players[userid]` = `{ Cell, Soon (words), Known = { {T, Kind, X, Y, Z, Cell} } }`; Now is `K.Map.Vis[Cell]` |
| Minds | `K.Sides[side]` = `{ Souls, Now (words), Known = { [enemy side] = {T, X, Y, Z} } }` |
| Bodies | `K.Rows` = `{ N, Ent, X, Y, Z, Side, HP, Cell }` (columns; Cell 0 means no nav area under it) |
| Install | `K.Shared()` = what the server and every client have: `SProps`, `Episodes`, `Providers` (was `ACF`), `Waiting` |
| Forces | `K.Forces()` = `{ Map, Seed, Sides = { [side] = souls } }` |
| History | `K.Chronicle` = `{ {T, Side, X, Y, Z} }` (deaths, saved per map in data/tw_know) |
| Cost | `K.Budget()` = `{ TickMs, WorstGapMs, HeapKB, HeapGrowKBs, EdictRoom, KnowMs, MapBuildMs }` |

## Level 3: the smallest rule for each pillar

From the paths in FOUNDATIONS.md. Write each as a pure function of level-2 numbers, in one new file
`lua/tw/sv_rules.lua` (`TW.Rules`), so the headless tests can prove it.

| Pillar | The rule | Its output |
| --- | --- | --- |
| Players | A row is a body when its cell is in any player's Now or Soon; otherwise it may be abstract. Nothing a player has in Known may be contradicted. | per row: `Body` or `Abstract`; the list of rows a player has witnessed (they may not vanish) |
| Minds | A side fights only what it knows, and searches where it last knew it. | per side: a target position (last known enemy) or none |
| Map | Each cell gets a use from its place. Start from what the cells already hold: open, seen by many cells (a watch post) or few (cover). The Reading's kinds (sv_reading.lua) join later. | per cell: a use |
| Install | A kind is fielded only if every machine has its content; SProps is used only if every machine has it. | the list of kinds and parts allowed |
| Bodies | One `Hit(row, amount)` for everyone, the same for a row and a body. | new HP for the row; dead or not |
| Forces | Each side gets a purpose from the seed and what the map is: hold, raid or emerge. | per side: a purpose (written once per world, kept) |
| History | A death leaves a mark where it happened; marks stay. | the list of marks |
| Cost | The number of bodies allowed comes from the measured budget: fewer when the worst gap or heap growth is high. | the body cap |

A `tw_live_rules` command (next to `tw_live_know` in `lua/tw/dev/sv_live_truth.lua`) writes every decision to
data/tw_live/rules.json. Use the same `Guarded` wrapper so errors land in a file.

## Open items from level 2 to settle in level 3

- Hearing is generous: every shot within 3000 u counts as heard by a player. Decide the real rule (distance by
  weapon, or walls muffling) as part of the Players rule.
- 5 of 45 fighters stood where no nav area is (`Cell` 0). The Players rule must say what such a row is: a body, to
  be safe.
- A ~48 ms worst tick appears once a second in every fight. Levels 1 and 2 cost 0.1 to 0.2 ms, so the cause is
  elsewhere. The Cost rule should use it as measured, and not try to explain it now.
- The cells are rebuilt on each map load (about 1 s of work, sliced). Caching them to the data folder can wait.

## How to work in the live game

The game runs on the owner's PC. You reach it through files.

- Folders: the addon is `C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons\total_warfare`;
  the live channel is `garrysmod\data\tw_live`.
- To change a file: stage it, edit your copy, commit it back. Commit `cmd.txt` with the `expectedMtimeMs` from staging
  it first (the game empties it after reading).
- `cmd.txt` takes one TW command per line, every 2 seconds. Useful ones:
  - `tw_live_reload tw/sv_rules.lua tw/dev/sv_live_truth.lua` loads a file into the running game
    (results in reload.json)
  - `tw_live_truth`, `tw_live_know`: the level 1 and level 2 readings
  - `tw_arena combine 6 rebels 6` starts a small fight in front of the player; `tw_arena_clear` removes it.
    Zombies against rebels did not engage in two tries; use combine against rebels.
- Errors in any TW code appear in report.json under `Errors`, with a count. Check it after every reload.
- A file reloaded into a running game keeps its old tables (`X = X or ...`). When you add a field to a kept table,
  give old tables the field too (level 2 broke for 108 s on exactly this).
- Headless tests: `dev/tests/truth_test.lua` and `dev/tests/know_test.lua` run under LuaJIT from the addon folder.
  Add `dev/tests/rules_test.lua` the same way.

## When level 3 is done

Every pillar has its rule in `sv_rules.lua`, a headless test proves each rule, `tw_live_rules` has been read in a real
fight, and a "Level 3 built" section in FOUNDATIONS.md records what was seen, like the level 1 and level 2 sections.
Then tell the owner what each rule decided in that fight, in plain words, and wait before starting level 4.
