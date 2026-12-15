# Coordinator handoff, 2026-12-15

Written by the outgoing coordinator thread on request of the new coordinator session. Details and pasted evidence for
every row are in dev/STATE.md (sections "Slice 0", "Minds slice 2 design pass", "War A", "Building A",
"World A builder", "World A judge"). The plan of record is dev/docs/BUILD_PLAN.md; briefs follow dev/docs/AGENT_PROMPT.md.

## Lanes

| Lane / slice | Status | Installed in live? |
| --- | --- | --- |
| Slice 0 + 0b (sv_place.lua, sv_abstract.lua) | Judge PASSED (HE-PLACE, HE-SCALE, HE-ABSTRACT; 0b 80/0) | yes |
| War A (heaven writes place: Gen.Stake, Gen.Wish, G:WishPlace, plan rows) | Judge REOPENED WAR-PLACE (plans arriving after Until wrote no rows; value at the 1000 clamp in 16% of samples); WAR-PRUNE no failure, weak evidence; PL8 not run | yes (first version) |
| War A fix (plan time by distance, stake without the enemy term) | Builder done, headless green (25072/1 in its copy); 4 new checks failed before, pass after | NO: scratch tw-r2-war-fix |
| W2 economy stall (side with no men never re-buys) | Root: sv_infantry.lua:391 first-come soldier cap. Fix per owner: cap first come, each other rifle side short of one squad keeps room for one (Inf.Room). Builder done (25078/1 in copy) | NO: scratch tw-r2-econ-builder |
| Minds slice 1 (value core sv_choose.lua) | Builder done; choose_test 12/0; draft share_test 8/11 (3 failing from the draft file's fixtures, see STATE). Not loaded by the mod | yes (sv_choose.lua + choose_test.lua + run_tests line; layers.py core) |
| Building A (F2 haul, behind `tw_haul` default 0) | Builder done (25084/1 in copy), pieces marked TW_FortPiece from purchase; judge ready (dev/judge/build_a*, selftest green, sets tw_haul 1 + a tw_haul 0 opposite part) | NO: scratch tw-r2-build-builder |
| World A (TW.Matter + ACF reads in sv_acf_driver.lua) | Builder done; GLuaTest 6/6; judge files ready (dev/judge/world_a*, adapter NAMES table to fill) | yes, just now (see "Not clean") |
| Ship A, Machines A, Minds slices 2-5 | Deferred to round 3 | no |

## Install state of the live folder (not clean)

- World A was installed last: lua/tw/sv_matter.lua (new), lua/tw/sv_acf_driver.lua (replaced), dev/tests/matter_test.lua,
  lua/tests/tw/matter.lua, loader line after sv_predict.lua, run_tests line after choose_test, layers.py (sv_matter in
  TERRAIN, sv_choose in CORE), REFERENCE.md regenerated. Syntax checked. `luajit dev/tests/run_tests.lua` run directly:
  25308 passed, 1 failed (chassis pin only) = predicted.
- But `python dev/tools/check.py --internal` reported `tests: no summary ... failed 5 of 5 runs`. check.py runs the suite
  as shards with TW_TEST_SKIP (SLOW_TESTS = pack_test, foundry_v2_test, concept_test). Shard skipping all three:
  24984 passed, 1 failed (fine). The other three shards were running in the background (the thread's shell task) when
  this was written; one of them likely crashes because matter_test or choose_test needs something a skipped slow test
  loads. UNRESOLVED: rerun `TW_TEST_SKIP=foundry_v2_test,concept_test luajit dev/tests/run_tests.lua` (and the other
  two) and read the tail. If not fixed quickly, revert World A (remove the 4 files, restore sv_acf_driver.lua from
  scratch tw-r2-world-builder's base? no base kept: the live original is the version before the builder's appended
  functions; the builder appended only, so delete the four appended Driver functions and the TW.Matter.Source line).
- The game client was not running during installs (no hot reload). One srcds.exe (swarm clone i12) runs, not started
  by this thread.
- Another session (adds `tw_speed`: sv_speed.lua, sh_config, sv_net, sv_netcheck, cl_menu_command, SECURITY.md) has
  also been writing the live folder and dev/STATE.md. Owner said to keep installing alongside it.

## Scratch folders (C:/Users/owner/Dev/Projects/Scratch/)

| Folder | Installed? | Action |
| --- | --- | --- |
| tw-r2-war-builder, tw-r2-war-base | War A first version installed | delete |
| tw-r2-mind-builder | installed | delete |
| tw-r2-world-builder | installed (pending the shard issue) | keep until check.py is green |
| tw-r2-war-fix | not installed | install: sv_general.lua, sv_warplan.lua, heaven_write_test.lua; update GENERAL.md/ARCHITECTURE.md (Stake no longer includes the enemy term) |
| tw-r2-econ-builder | not installed | install: sv_infantry.lua, dev/tests/cap_share_test.lua, run_tests line after inf_war_test.lua |
| tw-r2-build-builder | not installed | install: sv_haul.lua, sv_fort.lua, haul_test.lua; loader `Server("sv_haul.lua")` before sv_fort; run_tests after fort_test; layers.py ENGINE after "sv_fort"; regenerate REFERENCE (tw_haul) |

Swarm clones i91 and i97 were deleted (owner OK) with swarm.remove_tree.

## Child agents started by this thread

All finished; none running: Minds builder 1, Minds Opus designer, War A builder (also did the fix), War A judge,
Building A builder, Building A judge, World A builder, World A judge, economy-stall builder. Judges to resume after
install: War A judge (rerun WAR-PLACE, WAR-PRUNE with a 1200 s run, W2 on ttt_alstoybarn_night), Building A judge
(rerun with tw_haul), World A judge (fill the adapter NAMES with TW.Matter.Stop/Object and score wa runs).

## Owner decisions given 2026-12-15 (record in STATE if not yet)

1. Keep installing while the tw_speed session writes the live folder: yes.
2. A side with no men cannot act; it waits to requisition more: implemented as "one squad of room kept per side".
3. World A builder may run rename_locals in write mode on matter_test.lua: yes (done by the coordinator after the OK).
4. Judges' proposed pass marks (World A, Building A) kept: yes.
5. A plan's time limit grows with the distance to its target: yes (in tw-r2-war-fix).
6. Place value cap stays 1000: yes.
Delete swarm clones i91, i97: OK given, done.

## Still open

- Minds next slice: fix share_test's two draft fixtures openly (place derived from harm; mates at follow-up spots).
- lua/tw/sv_war_place.lua:147-150 names maps in shipped code (judge's blind scan): open bug, unassigned.
- War A rows valued at group costs in sv_general_think.lua may still exceed 1000 with ACF (unverified).
- Builder briefs should always require `rename_locals.py --check` on changed files.

## Shard result (finished after this file was first written)

All four check.py shards print a summary when run one at a time after the World A install: skip-all-three 24984/1,
skip foundry_v2+concept 25146/1, skip pack+foundry_v2 25183/1, skip pack+concept first 25022/3 then on rerun
25022+2/1 (only the chassis pin). So no shard crashes alone. The 2 extra failures did not repeat (flaky: state leak
between tests, which check.py's 5 runs exist to catch; names not captured). The "no summary" from check.py is
unexplained; unverified guess: 20 parallel luajit runs on a machine already running srcds. Rerun check.py --internal
on a quieter machine before deciding to revert World A.
