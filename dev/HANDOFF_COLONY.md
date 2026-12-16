# Fresh start: build unit 2, the seed colony, from a settled design

You are taking over Total Warfare (a Garry's Mod addon), with no memory of earlier sessions. Unit 1 (staged
structures, the placer, the `tw_structure` entity, route blocks, damage) and task 2a (building kits) are done. The
last session (Opus) settled how unit 2 fits the existing code and wrote the result to `dev/docs/COLONY.md`. A fresh
reviewer checked that record against the source (11 findings, all folded in). This session builds unit 2: STATE
tasks 2b-2n. This file supersedes `dev/HANDOFF_CIVILIZATION_OPUS.md` for what to do next; that file and
`dev/HANDOFF_CIVILIZATION.md` stay as history.

Repo: `C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare` (branch
`redesign/phase2-voice`; 87 modified and 86 untracked files, most from before this work; nothing committed: the owner
commits).
On arrival read, in order: `CLAUDE.md` (repo rules), this file, `dev/docs/COLONY.md` (the design, with file:line
evidence), `dev/STATE.md` "Now" (rows 2b-2n), then `dev/HANDOFF_CIVILIZATION_OPUS.md` sections 4-6 (rules, checks,
traps).

## 1. What winning looks like

The owner (2026-12-03): *"Each faction founds a settlement in a map corner, builds buildings and emplacements in
visible stages, has citizens with jobs and visible logistics, advances (research, upgrades), expands and conquers,
like MineColonies or WorldBox. Factions 'want to murder each other, but not stupidly'."* And: *"Mesh everything into
as few meshes as possible. Condense the mod a lot."* Their standing instruction: *"Work through the plan unit by unit
without waiting for me between tasks; stop only for taste questions or anything hard to undo. Headless only: no
visual work until the whole mod runs headlessly as intended. Another chat owns the vehicle generator files; leave them
alone. Commit only when I ask."*

Unit 2 is won when:
- `luajit dev/tests/run_tests.lua` passes with `colony_test` covering the founding order, the bed cap, births, the
  stall rule, carriers, candidates, roads and expansion. Each new check is shown to fail under a mutation.
- GLuaTest `lua/tests/tw/colony.lua` passes: a settlement founds, the HQ rises with paid work, a house follows, the
  crew stays the colony's, and removing the base removes it all.
- The 10-minute solo swarm (`--colony`, gm_construct and gm_flatgrass) shows the four founding kinds done, every done
  building connected by a road, and the entity count flat after the last build (STATE 2n).
- The owner watches one run and judges whether it is absorbing ("If watching it alone is not absorbing, rivals will
  not fix it").

## 2. Serve the owner's intent

The owner's requests are fast and informal, and their ideas grow during a conversation. Fold a new request into the
plan. Ask only taste questions (what looks right to watch, layout feel) or anything hard to undo; find everything
else by reading the code or running it. Where the literal plan would hurt the product, do the better thing and say why
in one line in STATE.

## 3. How to work

1. **Boot.** Run section 5's checks 1-3, read `git status`, and write the baseline (suite passed/failed) at the top
   of STATE row 2b.
2. **Take the top unchecked task** in STATE "Now" (2b first). Say in one line what changes and how it will be proven.
   Tasks marked **[H]** are mechanical. You may hand them to a Haiku subagent with the row text as its brief, then
   check its diff and output yourself.
3. **Test first.** Write the colony_test case, watch it fail for the right reason, then build. Paste the real last
   lines of output under the task, tick it, take the next. Keep each task under ~150 lines of diff; split it in STATE
   first if it grows.
4. **Review per unit:** after 2g (the pure ledger) and again after 2n, send a fresh reviewer the diff and COLONY.md,
   not your conclusions. Fix what it finds and rerun.
5. **Leave a trail:** STATE rows; a CHANGELOG line in player language once the colony runs in engine; a progress note
   at the bottom of this file at the end of the unit. If the design changes, edit COLONY.md in the same step.
6. **CodeGraph:** the index in `.codegraph/` is stale (built by v1.5, the engine is v1.6). Indexing is the owner's
   call, so use Grep in this repo and read 40-80 lines around each hit.

## 4. Fixed rules

All in `CLAUDE.md`; these bit before:
- **This checkout is the live addon.** Every save hot-reloads in the owner's game. Write each change in one step and
  syntax-check at once (`luajit -bl <file>`). A new `lua/tw` file loads only after it is added to
  `lua/autorun/tw_total_warfare.lua` and the autorun is touched, **before** any file that uses it is saved.
  `lua/entities/` files autoload: write them in the scratchpad, check, then copy.
- **Layers:** every `lua/tw` file is in exactly one layer of `dev/tools/layers.py`. `sv_colony` and `sv_colony_run`
  go in ENGINE (COLONY.md section 1). Core, engine, terrain and story files must not name any mod.
- **Vehicle generator files belong to another chat:** `sv_pack.lua`, `sv_toolkit.lua`, `sv_designer.lua`,
  `sv_form.lua`, `pack_test.lua`, `toolkit_test.lua`, `designer_test.lua`, `form_test.lua`, and their convars in
  `sh_config.lua`.
- No commit, push or Workshop publish unless the owner asks. Kill processes by PID only; never start the game client.
  Swarm runs only through `dev/tools/swarm.py`.
- Third-party calls go behind a guard in that dependency's driver. No new mechanism: the colony fits Actor, Order,
  Score, Influence field, Ladder, Budget, Guard and Handle (COLONY.md says which is which).

**Escalation (stop, write a "Blocked" note in STATE with the task, what you tried, the exact output and your best
hypothesis, and ask for Opus):** three failed attempts at one task; a fix that needs a new mechanism, layer or design
change beyond COLONY.md; source that contradicts COLONY.md and cannot be explained; anything hard to undo. One known
fork in the plan: 2j needs a 0-post doctrine profile for the probe. If `sh_doctrine.lua` offers no clean way, stop
and ask; do not invent one.

## 5. Checks

```
for f in $(find lua dev/tools -name "*.lua"); do luajit -bl "$f" > /dev/null || echo "FAIL $f"; done
luajit dev/tests/run_tests.lua                     # about 3 min under load; last lines give passed/failed
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools
python dev/tools/layers.py
python dev/tools/gluatest_ds.py                    # in-engine, about 1 min, on a swarm clone (2h, 2i, 2k, 2l)
python dev/tools/check.py --internal               # full gate, 15-20 min: run it in the background, read the tail
python dev/tools/swarm.py --maps gm_construct,gm_flatgrass --duration 600 --colony --tag colony_gate   # 2n only
```

One test alone: a tiny runner that mocks `Vector`, `CurTime`, `hook`/`timer` and loads `lua/tw/sv_graph.lua` (about
15 lines; rebuild it from `dev/tests/run_tests.lua`'s mocks into the scratchpad).

Known failures that are not this work's:
- `chassis pin: at least 30 recipes build a dupe` flakes in check.py (the vehicle generator's).
- `python dev/tools/docs_ref.py --check` says `dev/docs/REFERENCE.md is out of date` as of 2026-12-03, before any unit
  2 code. Regenerate it in 2i (`python dev/tools/docs_ref.py`) and check the diff touches nothing of the vehicle
  session's that is mid-change.

## 6. Where things stand (2026-12-03)

**Decided** (full reasons and evidence in `dev/docs/COLONY.md`):
- A Settlement is a Lua actor owned by a `tw_base`. The purse stays the base's points. Every colony spend goes
  through `Colony.Spend`, which keeps a reserve (80). Unit 3's auction replaces only Spend's body.
- `tw_colony` (default 0) gates it. With no war, any active base founds a settlement where it stands. Founding in a
  map corner belongs to unit 3.
- Candidates are a 256 u lattice around the centre, doors facing inward, filtered by Ways piece. The placer gains a
  Centre bell and a "road" refusal (segments, not points), because it keeps the highest score and ignores
  candidate order. The base entity is passed as a structure.
- Roads are Ways routes from the door front. Each has a deadline (`W.Drain` can drop queued callbacks).
- People are a count. A crew of at most 3 seated `tw_soldier`s shows the work, on a standing `squad.Errand`, with the
  merge, surrender, desertion and gunner paths taught to leave it alone.
- Rejected: forward posts as the first settlement in unit 2 (they live on territory cells, and their spender is unit
  3's); a ring or sector cells as candidates; the HQ wherever the ground is highest; a crew as a normal war squad.

**Done:**
- Unit 1 and 2a, from the earlier session (STATE rows 1a-1f, 2a): suite `23237 passed, 0 failed`; GLuaTest `21/21`.
  **Not rerun by the last session**; your boot step re-establishes it.
- The last session wrote documents only: `dev/docs/COLONY.md` (new), STATE 2b-2n (re-sliced), a pointer in
  `dev/docs/ARCHITECTURE.md` ("Living world"), and a progress note plus a "Next" line in
  `dev/HANDOFF_CIVILIZATION_OPUS.md`. `python dev/tools/layers.py`: PASS (2 ACF mentions, baseline 2).

**Next:** STATE 2b, `lua/tw/sv_colony.lua` and `dev/tests/colony_test.lua`.

**Open questions and unverified claims:**
- How a base's doctrine profile is chosen (for the probe's 0-post profile): 2j reads `sh_doctrine.lua`.
- Whether a seated builder at the door front blocks his own route or the carriers': the 2l GLuaTest.
- Whether `TW.Placer.EngineProbe` placement inside a `TW.Job` keeps tick time flat: watch the swarm's tick numbers
  in 2n.
- From unit 1, still open: ACF damage on a structure with a real CPPI prop-protection addon; client-side physics for
  structures (client layer, after headless).

**Traps:**
- `sv_placer.lua` is **not in the loader** yet (2h adds it). `sv_kits.lua` isn't either (2i).
- `YardProbe`'s trace table, mask and Vectors are built at file scope in `sv_war_place.lua:49-50`. Moved as they are,
  they break the headless placer_test.
- `ENT:Seat` beats schedule orders only; a creature's `Melee` and `StopGoal` bypass it.
- CRLF files exist (`sv_ways_path.lua`, `lua/tests/tw/structure.lua`, others). Python patches must keep the newline
  style, and an edit that contains an escape goes through the Edit tool, never a Bash heredoc.
- GLuaTest: `OnRemove` runs at the end of the frame (wait two ticks after `Remove`), and there is no `beTruthy`.

## Progress notes

(Append one entry per finished unit, newest last.)

### 2026-12-03: unit 2 (seed colony) built, 2b-2p
- Done: STATE 2b-2p (plus 2k2, 2o, 2p added on the way), each with evidence and every new check shown failing under
  a mutation. New files: `lua/tw/sv_colony.lua`, `sv_colony_road.lua`, `sv_colony_run.lua`, `dev/tools/analyze_colony.py`;
  the `settler` doctrine; `--colony` in selftest/swarm. COLONY.md section 7 records what was built.
- Gate 2n (`swarm.py --colony --duration 600`, gm_construct + gm_flatgrass): all five colony gates pass on both. The
  four founding kinds done in 171 / 187 s, 14 / 9 roads, 0 unconnected, entities flat for about 7 minutes after.
- Reviews: after 2g and after 2n, by fresh read-only reviewers; all findings fixed or recorded (2p).
- Last checks: suite `23375 passed, 0 failed x5`; GLuaTest colony 3/3. The gate's only FAILs are the vehicle session's
  new `sv_dress.lua` (no layer yet) and its vehicle_v2 cases.
- Open for the owner: watch one `--colony` run. Is it absorbing? Does the layout need sociability (COLONY.md section 6)?
  A 600 s run reaches 5 of 8 people; the next house needs about 20 more minutes of births.
- For unit 3: exempt a settler from D.Adapt like swarm; Links are keyed by structure table (persistence must re-key);
  Ways' `ways_build` has 534 ms slices on gm_flatgrass (seen in 2o; not the colony's).
- Nothing is committed (owner's call).

