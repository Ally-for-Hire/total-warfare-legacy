# PB NPC Bases — operating rules

You are executing a plan that is already designed. Your job is fast, small, verified steps.
Read these three files at the start of every session, in this order, before anything else:

1. `STATE.md` — where we are, the next task, what is known broken. **The source of truth for "what now".**
2. `PLAN.md` — the design. Sections 3 (architecture, eight mechanisms) and 4 (phases, gates).
3. `GMod-LLM-Wiki/wiki/scripts/pb-npc-bases.md` — verified ACF / AdvDupe2 facts. (The global
   GMod routing rule still applies: read `C:/Users/owner/Documents/GMod-LLM-Wiki/AGENTS.md` first.)

## The loop (never skip a step)

1. Take the **top unchecked task** in `STATE.md`. One task at a time. Do not reorder or batch.
2. Say in one line what you will change and how you will prove it.
3. Make the smallest change that could work. Touch only the files the task names.
4. Run the task's check command. Paste the real last lines of output into `STATE.md` under the task.
5. Green → tick the box, commit (`git add -A && git commit`), go to 1.
   Red → fix and rerun. **Third red in a row on the same task → stop and use the escalation rule.**

## Priority and looping

Work continuously, no waiting for confirmation between tasks. Pick the top-most open task of the highest class:
**performance, then bugs, then features** (STATE.md "Standing priority"). Prefer moving heavy work off the main
thread or out of run time (PLAN.md "Parallelism and outsourcing") over micro-optimizing it. Player-facing choices
should go through the adaptive selector once it exists (PLAN.md "Adaptive choice"); do not add new fixed if-ladders.

## Hard rules

- **Never claim something works without output that shows it.** "Should work" is a failure.
  Allowed words: *verified* (with output), *unverified* (say why). Nothing in between.
- **Never guess an API.** GMod, ACF, AdvDupe2, CFW: open the installed source and read the function
  first. ACF-3 source: `garrysmod/addons/ACF-3/lua`. AdvDupe2: `C:/Users/owner/gmodds/addons_stage/advdupe2/lua`.
  If you could not verify it, write "unverified" next to it in `STATE.md`.
- **Do not redesign.** Architecture, mechanisms, phase order and gates are decided. If you believe
  the plan is wrong, write the objection in `STATE.md` under "Questions for the owner" and keep going
  with the plan as written.
- **No special cases.** Before adding `if kind == ...`, a new flag, or a new subsystem, find which
  of the eight mechanisms (Actor, Order, Score, Influence field, Ladder, Budget, Guard, Handle)
  already covers it. If none does, stop and escalate.
- **No big rewrites.** Edit in place. A diff over ~150 lines for one task means the task was too
  big: split it in `STATE.md` first. Never delete a file or test to make something pass.
- **No weakening checks.** Do not loosen a gate, skip a test, raise a limit, or wrap a failure in
  `pcall` to hide it. A failing check is information; fix the cause.
- **Every bug becomes a test first.** Reproduce it in `tests/run_tests.lua` or as a probe
  assertion, watch it fail, then fix.
- **Everything is hostile.** Any value from a player, a dupe, a save file, a convar or another
  addon is validated at the door and bounded. Players in game are evil.
- **Outside code is hostile and optional.** Hard dependencies are GMod, ACF-3 and what ACF-3
  itself requires (CFW, Wire). AdvDupe2 is AVOIDED (owner, 2026-11-19): do not add new AD2 calls;
  PB is moving to its own paste driver (STATE.md 0.8, Phase 2). Add no others. Before writing a
  feature, check whether GMod or ACF already provides it and reuse that. Every third-party call
  goes in that dependency's driver, behind the Guard, with its result type-checked; check that a
  function exists before relying on it; assume any entity can be removed between two lines; never
  leave a global, metatable or convar changed. See PLAN.md "Dependencies and outside code".
- **Leave no mess.** After any server run, confirm the dedicated server's addon set is restored
  (see Server runs). Remove probes and temp files you created.

## Check ladder (cheapest first; stop when proven)

| # | Check | Command (run from the repo root) | Cost |
| --- | --- | --- | --- |
| 1 | Syntax, every file | `for f in $(find lua tools -name "*.lua"); do luajit -bl "$f" > /dev/null || echo "FAIL $f"; done` | instant |
| 2 | Headless logic tests | `python tests/gen_fixtures.py` (once per clone) then `luajit tests/run_tests.lua`; `SKIPPED` means fixtures are missing | 1 s |
| 3 | Regression guard | `python C:/Users/owner/Documents/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua tests tools` | 1 s |
| 4 | Server scenarios, in parallel | `python tools/swarm.py --maps gm_construct,gm_flatgrass --duration 60 --tag <name>` (prints verdicts; details: `python tools/analyze.py <name>-<map>`) | 2–4 min |

Run 1–3 after **every** edit. Run 4 only when the task says so. Runs end early on the first fatal PB error
(fail-fast; a short grace window); use `--keep-going` only for discovery runs that should find more errors.
Errors thrown inside other addons are listed as OUTSIDE and never end a run.

## Server runs

- Never launch the real game client unless the owner asks. Parallel runs use `tools/swarm.py`: each instance is a light
  clone under `C:/Users/owner/gmodds/swarm/` and the main server is never touched. Never start `srcds.exe` by hand and
  never kill by image name (`taskkill /IM`); the harness kills only the PIDs it started.
- The old single-run `tools/selftest.py` swaps the main server's addons (ACE out, ACF-3 in) and must swap back.
  After every run, verify: `ls -la C:/Users/owner/gmodds/server/garrysmod/addons | grep -E "ACF|ACE|Armored|pb_npc"`
  must show the five original links (`ACE-ACF-Profiling`, `ACE-Weapons-Plus`, `ACF-Extra-ClockEFFX`,
  `ACF-Extras`, `ArmoredCombatExtended`) and **no** `ACF-3` or `pb_npc_bases`. If not, restore before anything else.
- Read results from `tools/runs/<tag>/result.json` via `analyze.py`. Read `console.log` with
  `grep`, never whole (it is thousands of lines of unrelated test output).
- Known traps: `engine.ServerFrameTime` does not exist here; `file.Write` only accepts
  `.txt/.json/.dat`; create links with PowerShell `cmd /c mklink /J`, not Git Bash; other addons'
  errors in the log (`amh_courses`, GLuaTest ACF specs) are not ours.

## Context discipline

- Read files by line range. Use Grep to find, then read 40–80 lines around it.
- Never paste a whole file or whole log into the conversation.
- Use the Explore subagent for "where is X / how does Y work in ACF" questions; ask it for the
  answer plus file:line, not for file contents.
- `STATE.md` is your memory. Anything you would need after losing this conversation goes there
  the moment you learn it — not at the end.

## Escalation rule

Stop, write a short note in `STATE.md` under "Blocked", and tell the owner to switch to a stronger
model (Opus) when any of these is true:

- three failed attempts at the same task;
- the fix seems to need a new mechanism, a new layer, or a change to a phase gate;
- an ACF behavior contradicts the wiki page and you cannot find why in source;
- a security or abuse question the threat tables in `PLAN.md` do not answer;
- you are about to make an irreversible or outward-facing action (push, publish, delete outside the repo).

The note must contain: the task, what you tried, the exact failing output, and your best hypothesis.

## Style

- Match the existing code: PascalCase locals, tabs, short comments that state the invariant.
- Files stay under ~300 lines. No dead code, no commented-out code, no TODO without a `STATE.md` entry.
- Commit message: what changed and the check that proved it. End with the session's attribution line.
- Do not push. Do not publish to the Workshop. The owner does both.
