# Fresh start: foundations level 5, the player sees (2026-12-07)

You are taking over the foundations of Total Warfare with no memory of earlier sessions. The last session built
levels 3 (the rules, `lua/tw/sv_rules.lua`) and 4 (the world does, `lua/tw/sv_apply.lua`) for all eight pillars,
read both live and recorded them. This one builds level 5: each pillar's decision **confirmed on the player's screen**.
This supersedes `dev/HANDOFF_LEVEL3.md` (kept for history; its live-channel notes still hold).

Repo: `C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons\total_warfare` (branch
`redesign/phase2-voice`; about 100 modified and 129 untracked files, most from other sessions; see section 4).
On arrival read, in order: `CLAUDE.md`, this file, `dev/FOUNDATIONS.md` (all of it: the pillars table, "Paths, bottom
to top", and the "Level 1-4 built" sections), `dev/STATE.md` "Now" and "Questions for the owner".

## 1. What winning looks like

The owner's direction for the foundations (FOUNDATIONS.md, 2026-12-06):
- 23:02: "I'm worried you'll start doing steps and get into depth loops. The bare minimum implementation of all of
  this hypothetically isn't very much work."
- 23:04/23:06: every pillar must be brought "entirely down into actual reality": it knows its whole truth from the
  real game and decides only from it. Nothing guesses.
- 23:08: each pillar runs one path on five levels: the engine gives -> TW knows -> the rule -> the world does ->
  **the player sees**.
- Level 3 request: "Build every pillar's rule together at its smallest correct size. Read it live in a real fight and
  record it in FOUNDATIONS.md." Level 4: "ok so level 4". Level 5 is asked the same way.

Done means:
- For each of the eight pillars, one observable on-screen fact (or a client-side measurement of what the player's
  machine actually drew or heard) that matches what levels 3 and 4 decided. Targets are the last clause of each
  pillar's path in FOUNDATIONS.md "Paths, bottom to top" (written for rp_city17_build210; the game now runs on
  cmdr_nova, so restate each target there). Short form:

  | Pillar | The player sees |
  | --- | --- |
  | Players | soldiers in view move and fire; he never sees one freeze, pop in or vanish while watched |
  | Minds | after he breaks sight, enemies search where he was, not where he is |
  | Map | fighters use watch posts and cover the rule picked (only headless so far) |
  | Install | every spawned kind renders with its real model on his machine (no errors, no missing models) |
  | Bodies | a hit he lands takes effect: damage and death follow `R.Hit` |
  | Forces | sides act on their purpose (hold / raid / emerge) where he can see it |
  | History | scorch marks stand where soldiers died, and are still there after a cleanup or reload |
  | Cost | his client keeps its frame rate while the cap moves (client FPS was never read in levels 1-4) |

- Built at the smallest correct size, every pillar together; a "Level 5 built" section in FOUNDATIONS.md like the
  others; STATE.md row; commit (no push).
- Then tell the owner in plain words what he would see for each pillar, and wait.

## 2. Serve the user's intent

The owner gives short, fast direction ("ok so level 4") and is often away. Fold his words in as rules; do not stop
to ask him for in-game steps (project rule U021: keep working, pick the safest option, record the choice). Decisions
only he can make go under STATE.md "Questions for the owner", and work continues. Report in plain words, without code
names, what each pillar did.

## 3. How to work

1. **Boot.** Run the checks in section 5; read `data/tw_live/report.json` `Errors` and note the baseline count.
2. **Settle the first fact:** how to see the player's screen without disturbing him (below, question A).
3. **For each pillar, the smallest proof:** one screenshot or one client-side reading per pillar, taken in one
   arena fight where possible. Add code only where a pillar cannot be seen at all (e.g. a client counter).
4. **Test first** for any pure logic (headless, `dev/tests/*_test.lua` under LuaJIT); live reload and report.json
   check after every change.
5. **Look at every screenshot yourself** before calling it done (Read the .jpg). Record what was seen, not inferred.
6. **Independent check:** before writing "Level 5 built", give a fresh reviewer the screenshots and the claimed
   facts, without your conclusions.
7. **Hand down:** routine follow-ups (rows without entities, vehicles onto the rule) go out as Sonnet task slices in
   STATE.md, not built by you.

## 4. Fixed rules

- `CLAUDE.md` holds the project rules (no redesign, no special cases, every bug becomes a test first, files under ~300
  lines, check ladder, hot-reload order). This checkout is the live addon: every save runs in the owner's game at
  once. Write a change to one file in one step and run `python dev/tools/check.py --internal` before the next save.
- Commit only files that are wholly foundations work. `lua/tw/sv_infantry.lua`, `lua/entities/tw_soldier.lua`,
  `dev/tests/soldier_vis_test.lua`, `lua/autorun/tw_total_warfare.lua`, STATE.md, CHANGELOG.md and the docs hold
  level-4 edits mixed with other sessions' uncommitted work; leave them uncommitted unless the owner says otherwise.
- Never push, never publish. Never launch the game client or kill processes by image name.
- Do not move or god-mode the owner's player without recording it, and put him back where he was.

## 5. Checks

From the repo root (Git Bash):

```
for t in truth know rules apply; do luajit dev/tests/${t}_test.lua | tail -1; done
python dev/tools/check.py --internal
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools
```

Baseline 2026-12-07: truth 4, know 6, rules 42, apply 4 passed, 0 failed. Known failures that are not this work's:
the full suite (`luajit dev/tests/run_tests.lua`) stops at `soldier_vis_test.lua:70` (fake soldier lacks
`GetSequence`) and `world_test.lua:18` (`GetVelocity`); with both skipped, 23392 passed and 2 failed (ride, drop).
Also older: net smoke at `cl_menu.lua:22`, the guard's 42 context-comment warnings, layers on sh_ribbon / sv_dress /
sv_dress_skin, 12 naming hits in `sv_live_world.lua`.

Live channel (`garrysmod/data/tw_live/`): `cmd.txt` takes one TW command per line (read every 2 s, then emptied).
- `tw_live_reload <paths under lua/>` -> reload.json
- `tw_live_truth`, `tw_live_know`, `tw_live_rules [search]` -> truth.json, know.json, rules.json (rules.json carries
  `Applied`: frozen soldiers, hits, rejected hits, scars, live cap, every squad's order)
- `tw_arena combine 6 rebels 6 [gap]` starts a fight in front of the player; `tw_arena_clear` removes it
- report.json `Errors`: baseline 5 at the end of the last session (4 old, the last at 18316; 1 from a reload,
  `sv_apply.lua:46`, fixed)

## 6. Where things stand (2026-12-07)

**Decided:** levels 3 and 4 as recorded in FOUNDATIONS.md. The owner did not answer the level-3 questions, so these
defaults stand: knowledge never fades; purposes as drawn (both sides drew "emerge" on cmdr_nova); marks are kept
only as scars; rows with no nav cell are Bodies.

**Done (verified, figures in FOUNDATIONS.md "Level 4 built"):** commits 10e3a0f (levels 1-3) and 415bc19 (level 4).
Live on cmdr_nova: frozen soldiers matched Abstract (12/11, 6/6); 239 hits through `R.Hit`, 0 rejected; cap
260 -> 173 -> 260 with heap growth; `search` sent all 22 squads to the last-heard enemy; 17 new scars for 40 deaths;
tick 15.0 ms average.

**Open questions (each a hypothesis to settle):**
- **A. How to see the player's screen.** `Live.Film` (`lua/tw/dev/sv_live.lua:584`) noclips, god-modes and moves the
  first human, then grabs a `render.Capture` into `data/tw_shots/<name>.jpg`. It is used only inside probes; there is
  no general `tw_live_shot` command. Hypothesis: a shot from where the player stands (no move) is the honest level-5
  evidence for Players; a moved camera is fine for History and Map. Settle: read `Film` and the colony probe
  (`sv_live_colony.lua:47`) and choose. Earlier note: screenshots failed once because the PC was locked (STATE V1).
- **B. Players: a pop-in while watched.** Soldiers re-test `Watched` every 0.5 s, the rule decides every 1 s, so a
  soldier entering view may freeze for up to ~1.5 s on screen. Evidence for: 12 frozen vs 11 Abstract in the spread
  fight. Settle with two shots 0.5 s apart as a fighter walks into view, or a client log of frozen-while-visible.
- **C. Abstract soldiers still exist** as entities and still fight; only animation and tracers stop. Hypothesis: the
  player cannot tell while they are out of view, so level 5 holds; rows without entities is depth, later.
- **D. Vehicles still use `TW.HumanSees`**, not the rule. A vehicle and a soldier side by side can disagree. Record it
  if seen; fixing it is a Sonnet slice.
- **E. Minds and Map live:** the war almost never leaves a squad idle on cmdr_nova, so the rule's order is rarely in
  play. `tw_live_rules search` forces it once. Watch-post and cover were never reached live.
- **F. Forces:** both sides "emerge"; does the owner want one purpose per side? (unanswered owner question).
- **G. Cost on the client:** no client frame time was ever read. `cl_prof.json` / `fps_*.json` in tw_live suggest
  older client probes exist; find them before writing a new one.
- **H. History saving:** the chronicle keeps 500 deaths; scars are saved by `TW.Memory`. Check that a scar survives
  `tw_arena_clear` plus a cleanup on screen.

**Traps from the last session:**
- A reloaded file keeps its old tables. Give old tables every new field, and have consumers skip data without it
  (the `sv_apply.lua:46` error came from exactly this).
- The layers check forbids the core naming ACF (use `TW.Providers.Available`); the naming check forbids PascalCase
  locals inside functions.
- Zombies against rebels did not engage; use combine against rebels.
- Do not try to fix the suite's early stop in `soldier_vis_test.lua` (it belongs to other unfinished animation work;
  an attempt caused a depth loop and was reverted).

## Progress notes

(Append one entry per finished unit, newest last.)

- 2026-12-07 03:30, level 5 built (Opus). `tw_live_sees look|shoot|scar` (lua/tw/dev/sv_live_sees.lua, cl_live_sees.lua)
  reads every pillar on the player's machine; results in dev/FOUNDATIONS.md "Level 5 built", follow-ups F5-1..F5-8 in
  dev/STATE.md "Now", owner questions added. A-H settled there. Step 6 (an independent reviewer) was not run: the
  owner's global rule U026 says no external reviewer unless he asks; the screenshots were looked at directly instead.
- 2026-12-07 03:45: superseded by `dev/HANDOFF_LEVEL6_OPUS.md`; glance incorporated (`dev/docs/LIVE.md` "Seeing",
  mailbox `lua/tw/dev/sv_evidence.lua`).
