# Fresh start: build foundations level 7 (2026-12-07)

You are taking over the foundations of Total Warfare with no memory of earlier sessions. Levels 1-6 are built for all
eight pillars. Level 7 was chosen on 2026-12-07 17:30, for the owner to overrule: **the player acts**. What he does
(where he is, his shots, his kills) now has to flow back into the truth, into what each side knows and into the
history, so the path runs up as well as down. This file supersedes `dev/HANDOFF_LEVEL7_OPUS.md` (kept for history).

Repo: `C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons\total_warfare` (branch
`redesign/phase2-voice`, many uncommitted files from other sessions). On arrival read, in order: `CLAUDE.md`, this
file, `dev/FOUNDATIONS.md` ("Level 6 checks closed", "Level 7"), `dev/docs/LIVE.md` "Seeing", `dev/STATE.md` "Now"
(F6-5, F6-7, F7-1, F7-2, H6-2, H6-4) and "Questions for the owner".

## Read first: zoom-out (2026-12-07 18:40, Opus, no shell on his PC)

Before building F7-1, step back. Since the owner said "I need to get to the prototyping phase and feel the entire new
idea at once" (2026-12-06 18:48), seven foundation levels were built, each chosen by an agent for him to overrule.
Meanwhile none of the prototype exists: wave 0 of `dev/PLAN_PROTOTYPE.md` never ran, V2-V9 are all open, and
vehicles, which he called "the goal honestly", have not moved. Every level since 5 ends on checks that need him at
the PC and alive, and nothing has been committed since the level-5 commit (about 05:00). The level loop has become
the depth loop his 23:02 words warned about.

So the order is now:

1. **Commit what exists.** Needs a shell on his PC (H6-2 guard, H6-4 commit, list in STATE). If you have none, the
   owner can run them; the two commands are in STATE "Questions for the owner".
2. **One play session with him** closes every owner-present check at once: F5-8, F6-5, F6-7, F7-2. Ask; do not wait
   on it.
3. **No level 8.** Start wave 0 of `dev/PLAN_PROTOTYPE.md`: freeze the five contracts as harmless stubs. F7-1 belongs
   there, not as a new memory kind: it is the "Soul and event" contract (one event format for every death, chronicle
   lines name souls; a player is a soul). Build it as that contract's first use, so a player's kill and a soldier's
   go through the same event, and lane L3 inherits it.
4. Then wave 1, vehicle lanes first (Veh5, Veh1), as the plan says.

The steps below are kept for reference; read them through this section.

## Where things stand

- Level 6: built and checked headless. The suite (two crashing files skipped) is 23199 passed, 2 failed (ride, drop,
  both old). One level-6 regression was found and fixed (`hulk_break_test` expected an engine decal). check.py shows
  only the known failures.
- Not done for level 6: the regression guard and the commit (H6-2, H6-4), one map load (F6-5), and the live checks
  that need the owner playing and alive (F6-7).
- Level 7: decided and tabled in FOUNDATIONS "Level 7". Nothing built yet.

## What to do, in order

1. **If you have a shell on his PC:** run the guard, then H6-4's commit (the list is in STATE, including
   `dev/tests/hulk_break_test.lua` and `dev/tools/layers.py`). Commit nothing else. If you have no shell, skip this
   and say so at the end.
2. **F7-1, headless.** A soldier killed by a player becomes a chronicle entry that names him, at the place, and its
   scar is kept. Write the test first in `dev/tests/memory_test.lua`, watch it fail, then the smallest change in
   `sv_memory.lua` (Record) and `sh_memory.lua` (CleanEntry, Line). The entry must survive Clean and a save round trip.
   Keep one rule for everyone: a player's kill is recorded the way a soldier's is, plus his name.
3. **With the owner at the PC** (ask him; never launch the client): one session for F6-5 (a map load), F6-7 (Players
   B, Minds live, Cost focused) and F7-2 (he kills, leaves, comes back; glance `cam` before and after, `state` lists
   the scar). Read every picture yourself and write it as a glance node.
4. Record results in FOUNDATIONS ("Level 7 built"), a STATE row, and a progress note below.

## Fixed rules

As in `dev/HANDOFF_LEVEL6_OPUS.md` section 4: no redesign, test first, files under ~300 lines, one file per save then
`python dev/tools/check.py --internal`; commit only wholly-foundations files; never push or publish; never launch
the client; do not move, respawn, god-mode or shoot as his player. `tw_live_sees shoot` deals its hits from the world
and is safe.

## Checks

```
for t in truth know rules apply evidence; do luajit dev/tests/${t}_test.lua | tail -1; done
luajit dev/tests/soldier_death_test.lua
luajit dev/tests/memory_scars_test.lua
luajit dev/tests/run_tests.lua
python dev/tools/check.py --internal
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools
```

Baseline 2026-12-07 17:30: truth 4, know 9, rules 68, apply 4, evidence 19, memory_scars 6, soldier_death 4; suite
23199 passed, 2 failed (soldier_vis_test and world_test skipped: they crash on `GetSequence`, a known defect).

## Traps

- **Working without a shell on his PC.** Stage the files into the cloud session, run the checks there, write
  changed files back with an mtime guard. On Linux four suite checks fail for reasons that are not bugs: voice, tips
  x2 (`dir /b` is Windows-only) and slow steps (`sv_unit.lua` has CRLF endings, read in text mode). A `dir` stand-in
  that writes `2>nul` leaves a file named `nul` in the repo root, which then fails "ship layout": delete it.
- His player has been dead since level 5: his view is fixed on his own body. Anything about his screen needs him alive.
- The war re-orders a squad the rule sent within about 3 s; read `state` in the same second as `tw_live_rules search`.
- A `cam` at a soldier's position can land inside rock: put cameras 300 u above, or check the picture first.
- After `tw_live_reload` of a client file, check the change with `tw_live_sees look x` or a view, never "Ok" alone.
- The client keeps each scar's ground spot from when it first arrived; changing how scars are placed needs the cache
  key changed (`SetScars`).
- Old knowledge entries ("player", "blast") stay in some sides' Known; nothing fades (an open owner question).

## Progress notes

(Append one entry per finished unit, newest last.)
- 2026-12-07 18:40 (Opus, cloud, no shell on his PC). Zoomed out instead of building F7-1 (section "Read first").
  Nothing in `lua/` changed. Not run: guard, commit, live checks (no shell, owner away). STATE "Now" and "Questions
  for the owner" point here.
- 2026-12-07 16:50 (Opus, cloud, owner away). Wave 0, the part that cannot touch his running game:
  `lua/tw/sh_contracts.lua` (School, Premise, Soul, Event, Say stub; F7-1 as `C.Death`, one rule for a player's kill
  and a soldier's) and `dev/tests/contracts_test.lua` (red without the file, then 28 passed, LuaJIT 2.1 via lupa);
  `sh_contracts` added to layers.py STORY; `dev/lanes/README.md`. Not in the loader on purpose: the loader line
  (`Shared("sh_contracts.lua")` before `sh_memory.lua`), the C0 rename, the suite and the guard need a shell on his PC.

