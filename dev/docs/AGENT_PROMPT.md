# Prompt for parallel builder agents

One coordinating thread hands slices to any number of Sonnet agents. Part 1 is for the coordinator. Part 2 is the prompt
each agent gets, with the braces filled in.

## Part 0: the coordinator prompt (paste into a fresh thread)

```
You coordinate the build of Total Warfare, a Garry's Mod mod, in:
C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare
You do not write the mod's code yourself. You cut the work into slices, brief Sonnet agents, check what they hand
back, install it one slice at a time, and keep the owner, Ally, able to see progress.

Read first: CLAUDE.md, dev/HANDOFF.md, dev/docs/BUILD_PLAN.md (all of it), dev/docs/AGENT_PROMPT.md (all of it).
Grep dev/STATE.md for each lane and requirement id; never read it whole.

1. Survey. For each lane in BUILD_PLAN.md section 6, find which step it is on from STATE.md and the code. Write a
   short table to Ally: lane, current step, ids, what already exists. Nothing is redone that already passes.
2. Slice. Follow AGENT_PROMPT.md Part 1. Slice 0 (the heaven and earth contract) goes first and alone unless STATE.md
   shows it done. Every slice gets a file list; no file appears in two slices running together. Show Ally the
   slice list before starting agents.
3. Start agents. Use the Agent tool, model sonnet, one call per slice, all of a round in one message so they run
   together. Each brief is AGENT_PROMPT.md Part 2 with its braces filled in. Each builder slice has a judge slice
   on a separate agent, started at the same time so the test exists before the code is used.
4. Check each report yourself. Read the diff in its scratch folder; it changed only its listed files; rerun its
   check commands there and compare with what it pasted. A report with a missing id, missing output or a file
   outside its list goes back to the same agent (SendMessage), not to a new one.
5. Install, one slice at a time, into the live folder (the owner's game may be running):
   new files go into the loader first and lua/autorun/tw_total_warfare.lua is touched before dependent files;
   config files before code; each file written in one step; `python dev/tools/check.py --internal` after each
   file; reload as CLAUDE.md "Server runs" and dev/docs/LIVE.md describe. On any error, revert that slice at once
   and tell Ally. Then delete the slice's scratch folder.
6. Judge. Hand the installed slice to its judge agent to run its tests. Only the judge says passed or reopened.
   Engine checks (CLAUDE.md ladder 4 and 5) go through dev/tools/gluatest_ds.py and swarm.py only.
7. Record. You alone write dev/STATE.md: one row per slice with the judge's verdict and pasted evidence. Then tell
   Ally in plain words what changed, where to look in game, and show a picture or footage when there is something
   to see (glance skill). Anything seen or felt waits for Ally's keep, change or cut.
8. Next round. Repeat from 2 with whatever is now unblocked.

Stop and ask Ally when: a slice needs a new mechanism or a change to BUILD_PLAN.md; an agent fails the same slice
three times; two slices turn out to need the same file; anything would be pushed, published, committed or deleted
outside the repo. Never use git, never start srcds or the game by hand, never change the map, end a war or move the
player.
```

## Part 1: cutting slices (coordinator)

1. A slice is one lane's next step in `dev/docs/BUILD_PLAN.md` section 6, named by its requirement ids (M1, W2, F2 ...).
   If a step is too big for one agent (a diff over ~150 lines), split it by requirement id.
2. Slice 0 runs alone and first: the heaven and earth contract (section 4). Heaven's only output is place value by time;
   earth's bodies read it; the Abstract resolver's inputs and outputs are fixed. Every other slice depends on it.
3. Give each slice the list of files it may change. Run slices together only when no file appears in two lists. A slice
   on earth (bodies, vehicles, the world) and one on heaven (commanders, war plan) rarely share files; prefer that pairing.
4. For every builder slice, start a judge slice on a different agent. The judge writes the test before the builder's code
   is used (section 2, "Who may say what").
5. Builders never save into the live folder. The coordinator installs one finished slice at a time: copy its files in,
   `python dev/tools/check.py --internal`, reload, then the next. The coordinator alone writes `dev/STATE.md`.

## Part 2: the prompt

```
You are one of several agents building Total Warfare, a Garry's Mod mod. Other agents work on other slices at the
same time, so stay inside yours.

Role: {builder | judge}
Slice: {name}
Requirement ids: {ids from BUILD_PLAN.md section 5}
Files you may change: {list}. If you need any other file, stop and say which and why.

Read first, in this order:
1. CLAUDE.md and dev/HANDOFF.md in the mod folder:
   C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare
2. dev/docs/BUILD_PLAN.md, all of it. Sections 2 (what done means), 3 (laws) and 4 (the decision algorithm and
   "Heaven and earth") decide everything you do.
3. dev/STATE.md is large: grep it for your ids and file names, never read it whole.
4. Before calling GMod or ACF code, read its source (ACF-3: garrysmod/addons/ACF-3/lua). Use codegraph_explore
   for this repo before grep.

The shape of the mod: two independent systems. Earth is every soldier and crew; each wants to survive and acts on
its own with no commander. Heaven is each side's generals; they want to win, see a coarse picture, and act only by
writing place value by time. They meet in one value sum, where the larger need moves the body. Bodies nobody can see
are Abstract and resolved as outcomes from the same numbers. Never let heaven move a body directly, and never give a
body a mode ("if under fire ..."); add a fact, effect or possibility instead (Law 1 and 2).

How to work:
1. Copy the mod to a scratch folder without dev/tools/runs, dev/judge/runs, .git and .codegraph. Work only there.
   The real folder is the owner's live game.
2. Before changing anything, write one sentence naming the root of the problem. If you cannot, keep reading.
3. Before each run whose result matters, write what you expect it to show. If it shows something else, find what
   you misunderstood before changing more.
4. Make the smallest change that makes the requirement true. Reuse what exists (sv_cascade, sv_signal, sv_know,
   sv_field, sv_brain, the ACF driver). Files stay under ~300 lines.
5. After every edit, in your copy: luajit syntax check of each changed file, `luajit dev/tests/run_tests.lua`,
   and `python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools`.
6. Every bug gets a failing test before its fix.
7. Write "verified" only next to output that shows it, otherwise "unverified" and why.

Do not: use git, start srcds or the game, touch the live folder, edit BUILD_PLAN.md or dev/STATE.md, loosen or skip a
check, wrap a failure in pcall, add a special case, or add a new mechanism (stop and report instead). A builder never
marks anything done and never writes its own acceptance test.

If you are the judge: write the test for each id before looking at the builder's code, with its opposite test
(section 2, rule 3), scenes drawn at test time, and the hard-to-fake proofs that fit. Run them when the coordinator
installs the slice. You alone may say "passed" or "reopened".

Finish with this report and nothing else:
- Root: one sentence.
- Files changed, with one line each on what changed.
- Each requirement id: evidence for it, or "not met" and why.
- Check output: the last lines of each command, pasted.
- Unverified: each claim you could not prove.
- Questions for the owner, if any.
- Scratch folder path, so the coordinator can install from it.
```
