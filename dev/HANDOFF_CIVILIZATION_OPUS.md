# Fresh start (Opus): design the seed colony against the code that exists, then hand the build down

**Superseded for "what next" by `dev/HANDOFF_COLONY.md` (2026-12-03): the design is settled in `dev/docs/COLONY.md`;
this file stays the history.**

You are taking over Total Warfare (a Garry's Mod addon) with no memory of earlier sessions. The last session (Sonnet)
finished unit 1 of the civilization plan (structures, placer, the structure entity, route blocks, damage), had it
reviewed by a fresh reviewer and fixed eight of nine findings, and built task 2a (building kits). This session should
settle the design questions that unit 2 (the seed colony) raises against the existing faction, economy and war code,
write that down, re-slice unit 2 for a Sonnet builder, and hand off. This file supersedes `dev/HANDOFF_CIVILIZATION.md`
for what to do next; that file stays the history (its "Progress notes" hold the unit 1 entry).

Repo: `C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare` (branch
`redesign/phase2-voice`; 87 modified and 84 untracked files, most from before this work; nothing committed by the last
session: the owner commits).
On arrival read, in order: `CLAUDE.md` (repo rules), this file, `dev/STATE.md` "Now" (unit 1 rows 1a-1f, unit 2 rows
2a-2h), `dev/HANDOFF_CIVILIZATION.md` sections 1-6, `dev/reports/Living civilization sandbox design.md` (the design
research; sections "One loop, one purse", "Settlements grow by scored seeds", "Life is what the player sees moving").

## Summary

Unit 1 is done and verified headless and in engine. Unit 2 is sliced in STATE (2a-2h) but the slices were written
before anyone checked how a Settlement fits the existing base entity, purse, war start and expansion code. That fit is
the open design work. Settle it, record the decision, re-slice 2b-2h if needed, and hand the build to Sonnet.

## 1. What winning looks like

The owner's words (2026-12-03, `dev/HANDOFF.md` "owner direction and revised plan"): a real "ant farm". *"Each
faction founds a settlement in a map corner, builds buildings and emplacements in visible stages, has citizens with
jobs and visible logistics, advances (research, upgrades), expands and conquers, like MineColonies or WorldBox.
Factions 'want to murder each other, but not stupidly': war competes with everything else they could spend on."*
Also: *"Mesh everything into as few meshes as possible. Condense the mod a lot."*

The owner's instruction to the last session, still in force: *"Work through the plan unit by unit without waiting
for me between tasks; stop only for taste questions or anything hard to undo. Headless only: no visual work until the
whole mod runs headlessly as intended. Another chat owns the vehicle generator files listed in the handoff; leave them
alone. Commit only when I ask."*

Unit 2's gate (revised plan): headless growth-order and no-overlap tests, then a 10-minute solo swarm with buildings
finished, roads connected and the entity count bounded. The owner judges whether watching it is absorbing ("If
watching it alone is not absorbing, rivals will not fix it").

## 2. Your job, as questions

Settle each with evidence from the source (file:line), or mark it unverified with what would settle it.

1. **What is a Settlement in code, and who owns the purse?** Today a side is a `tw_base` entity with a points purse
   (`SetPoints`/`GetPoints`), paid by `TW.BaseIncome(base)` (`lua/tw/sv_intel.lua:166`: 5 + territory share, times
   difficulty, mult and comeback). Forward posts (`lua/tw/sv_expand.lua`: sites, `POST_COST` 120, `POST_INCOME` 1.5/s)
   are a second earner whose supply walks home (`lua/tw/sv_supply.lua`). Hypothesis (last session's, untested): the
   first Settlement is the side's base (HQ structure placed by `TW.Placer.Best` near it), the purse stays the base's
   points, and a forward post becomes the first stage of a new settlement (the design report says so). Against: the
   base entity is placed by the war start (`lua/tw/sv_war_place.lua`), not founded in a corner; unit 3 replaces the
   spenders with one auction, so a colony that spends the purse now may be rewritten then.
2. **How does a colony run with no war?** The gate is a solo swarm, but everything today starts from a war
   (`TW.ActiveBases()`). Is there a peace or solo mode to reuse, or does a convar (say `tw_colony`) start settlements
   for the factions with no war? Check `lua/tw/sv_war.lua`, `dev/tools/swarm.py` and `analyze.py` for what a run
   can start and what it reports.
3. **Where do placement candidates come from?** `TW.Placer.Best(template, cands, ctx)` takes a list (cap 256) and a
   ground probe. Options: a ring of points around the centre; the route graph's nodes (`TW.Ways.Pos`, already only
   walkable floor); sector cells (`TW.Sectors`). The probe must be an engine trace wrapper (`ctx.Probe(x, y, z)` returns
   ground z, wet, blocked; see `lua/tw/sv_placer.lua` and `dev/tests/placer_test.lua`).
4. **Roads.** The placer's Road criterion reads points `{x, y}`. Task 2e plans a road as the Ways route from a door
   (`TW.Kits.Door`) to the nearest road point or the HQ. Is the route graph flooded early enough on a fresh map (it is
   built in a background job and cached on disk; see `lua/tw/sv_ways_path.lua` and `dev/docs/WAYS.md`), and must the
   road route avoid the building it starts from (the door is on the slab, inside its own block)?
5. **People: count or entities?** Unit 7 says population is a number with real entities only near players. For unit
   2, should builders and carriers be `tw_soldier` entities (visible, walking) or counts with timers, and what bounds
   the entity count? The supply runner in `lua/tw/sv_supply.lua` already walks a soldier with a crate; STATE 2d says to
   reuse it.
6. **Placer sociability.** The design report lists sociability (attraction at a preferred distance to other
   buildings). The placer has only slope, road access and height. The last session chose the road bell instead (roads
   radiate from the HQ, so houses gather along them) to keep the code minimal. Is that enough for a readable layout?

Rejected already (do not repeat): a per-axis slack for hit tests (a blast off a corner hit the piece; replaced by a
Euclidean reach); ACF convex mapping for structures (ACF builds no volumetric mesh for our class, verified in engine,
so the hit position decides); bumping `W.Gen` on every block (it would reroute every walking soldier whenever any
building rose; replaced by `W.StillOpen`).

## 3. How to work

1. **Boot.** Run the checks in section 5, read `git status`, record the baseline in STATE.
2. **Research the questions above** in the source; read 40-80 lines around each hit. Use `codegraph_explore` first
   in this repo (it is indexed); ACF-3 and AdvDupe2 are not indexed, so grep there.
3. **Write the decision record** as a new section of `dev/HANDOFF_CIVILIZATION.md` or `dev/docs/COLONY.md` (and add it
   to `dev/tools/package.py` `DEV` if you add a top-level file; check.py's "ship layout" fails otherwise).
4. **Ask for an independent check** of the decision: a fresh reviewer given the decision and the source paths.
5. **Re-slice unit 2** in `dev/STATE.md` "Now" (tasks under ~150 lines of diff each, each with a check command), then
   hand off to Sonnet with the handoff skill. Do not spend the budget on routine coding.
6. Ask the owner only taste questions (what looks right to watch); find everything else out alone.

## 4. Fixed rules

All in `CLAUDE.md`. The ones that bit last session:
- **This checkout is the live addon.** Every save hot-reloads in the owner's game. Write each change in one step and
  syntax-check at once. A new `lua/tw` file loads only after it is added to `lua/autorun/tw_total_warfare.lua` and the
  autorun is touched; `lua/entities/` files autoload (write in scratch, check, then copy).
- **Every `lua/tw` file is in exactly one layer** of `dev/tools/layers.py`; core, engine, terrain and story files must
  not name any mod.
- **Vehicle generator files belong to the other chat:** `sv_pack.lua`, `sv_toolkit.lua`, `sv_designer.lua`,
  `sv_form.lua`, `pack_test.lua`, `toolkit_test.lua`, `designer_test.lua`, `form_test.lua`; also its convars in
  `sh_config.lua`.
- No commit, push or Workshop publish unless the owner asks. Kill processes by PID only; never start the game client.
- Third-party calls go behind a guard (pcall, type-checked result) in that dependency's driver
  (`lua/tw/sv_acf_provider.lua` for ACF).

## 5. Checks

```
for f in $(find lua dev/tools -name "*.lua"); do luajit -bl "$f" > /dev/null || echo "FAIL $f"; done
luajit dev/tests/run_tests.lua                     # about 3 min under load; last lines give passed/failed
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools
python dev/tools/layers.py
python dev/tools/gluatest_ds.py                    # in-engine, about 1 min, on a swarm clone
python dev/tools/check.py --internal               # full gate; reruns flaky suites up to 5x, 15-20 min
```

One test alone: `luajit <scratch>/one_mock.lua dev/tests/<name>_test.lua` with a tiny runner that mocks `Vector`,
`CurTime`, `hook`/`timer` and loads `lua/tw/sv_graph.lua` (the last session's copy is in its scratchpad, which may be
gone; it is 15 lines, rebuild it from `dev/tests/run_tests.lua`'s mocks).

Known failures that are not this work's: `chassis pin: at least 30 recipes build a dupe` flakes in check.py (the
vehicle generator's).

## 6. Where things stand (2026-12-03)

**Done (verified):**
- Unit 1, STATE rows 1a-1e: `lua/tw/sv_structure.lua`, `lua/tw/sv_placer.lua`, `lua/entities/tw_structure.lua`, route
  blocks, engine and ACF damage. Gate before the review: suite `23187 passed, 0 failed` x5 (check.py ALL PASS);
  GLuaTest `21/21 cases`.
- Review fixes, STATE row 1f: move/tool protection, the guarded ACF damage path, `lua/tw/sv_ways_block.lua` (blocks
  moved out of `sv_ways.lua`, `W.StillOpen`, exact unblock), three checks that could not fail made real (each
  mutation-checked), the placer probe bound asserted at load. Output: ways_block_test 26/0, placer_test 29/0; layers
  PASS; guard PASS (416 files). Suite and GLuaTest after the fixes: suite `23237 passed, 0 failed`; GLuaTest `PASS gluatest: 21/21 cases, 8 groups, 23.6 s` (includes the new move/tool assertions).
- 2a built: `lua/tw/sv_kits.lua` (hq, house, depot, workshop from one rule, 11 pieces, grid 256, 96 u door) and
  `dev/tests/kits_test.lua` (38/0 alone; a solid-wall mutation fails 8). Not in the loader yet (planned for 2f).

**Next:** section 2 is settled (`dev/docs/COLONY.md`); build STATE "Now" 2b onward.

**Open and unverified:**
- ACF damage with a real prop-protection addon: ACF asks `CPPIGetOwner` on every damage
  (`ACF-3/lua/acf/damage/permissions/permissions_sv.lua:470`); a structure has no player owner, so
  `Permissions.DefaultCanDamage` decides. TW already installs a CPPI owner guard (`lua/tw/sv_acf_guards.lua:110`,
  `cppi_owner`) for `CPPISetOwner`; whether that covers this case is unread. ACF also ships
  `ACF-3/lua/acf/compatibility/cppi_compatibility.lua` (unread: it may supply `CPPIGetOwner` when no prop-protection
  addon does, which would make the test's stub unnecessary). Settle by reading both, then on a server with a CPPI addon.
- The client has no physics for a structure (server-only entity): players may rubber-band walking into one. Client
  layer, after headless.
- Piece HP defaults come from the kits now (`K.DEFS[kind].HP`); damage tuning is untested in play.

**Traps:**
- CRLF files (`sv_ways_path.lua`, `lua/tests/tw/structure.lua`, others): Python patches must detect `\r\n`. Writing
  `"\\n"` through a Bash heredoc into Python once produced a real newline inside a Lua string in the live
  `sv_acf_provider.lua`; use the Edit tool for any edit that contains an escape.
- GLuaTest: `OnRemove` runs at the end of the frame (wait two ticks after `Remove`); there is no `beTruthy`; the clone
  has no CPPI addon.
- `dev/tools/rename_locals.py` renames file-level locals it thinks are in-function (`local S` became `sValue` once).
- The full gate takes 15-20 minutes; run it in the background and read only its tail.

## Progress notes

(Append one entry per finished unit, newest last.)

### Unit 2 design settled (2026-12-03, Opus session, not committed)

- The six questions of section 2 are answered with file:line evidence in `dev/docs/COLONY.md`. In short: a Settlement
  is a Lua actor owned by a `tw_base` (the purse stays its points; every colony spend goes through `Colony.Spend`); a
  `tw_colony` convar runs colonies with or without war, and a `--colony` probe mode runs the solo gate; candidates are a
  256 u lattice with doors facing the centre, filtered by Ways piece; roads start outside the door, and the placer
  refuses a footprint on a road; people are a count with a crew of at most 3 seated soldiers; no sociability term yet.
- Unit 2 re-sliced in `dev/STATE.md` as 2b-2n; [H] marks the mechanical steps for Haiku. `sv_colony` belongs in the
  **engine** layer, not core. `sv_placer.lua` is still not in the loader (2h adds it).
- Not done here: no code, no checks run (documents only).
