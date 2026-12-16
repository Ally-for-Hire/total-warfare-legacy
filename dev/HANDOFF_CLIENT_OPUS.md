# Fresh start: Total Warfare's client layer, beginning with visible colony buildings

You are taking over Total Warfare (a Garry's Mod addon) with no memory of earlier sessions. The last session built
unit 2, the seed colony (`dev/HANDOFF_COLONY.md`, STATE 2b-2p): bases found settlements and raise buildings, roads
and a working crew, all server-side. The owner then tried it in their own game and could not see the buildings,
because `tw_structure` draws nothing on the client. They asked for the client section to be done now, in this chat,
with the real game client and screenshots. This chat designs that layer, proves the first visible slice, and hands
the rest down as build tasks.

Repo: `C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare` (branch
`redesign/phase2-voice`, last commit `0b5a1a7`, about 195 uncommitted changes from several sessions: commit nothing
unless the owner asks). **This checkout is the live addon:** every save runs in the owner's game at once.
On arrival read, in order: `CLAUDE.md`, this file, `dev/STATE.md` (top: owner direction; then "Now" rows 2b-2p and
"Questions for the owner"), `dev/docs/COLONY.md` (what the colony is), `dev/HANDOFF_CIVILIZATION.md` section 1 (the
vision) and `dev/docs/REDESIGN.md` (shape; "the client reads snapshots only", line 30), `dev/docs/LIVE.md` (live tools).

## 1. What winning looks like

The owner's words, in order (2026-12-03):
- "i dont really see any growth tbh"
- "wait wait just like. it seems identical to before, i dont see any colony behaviour"
- "how do i see the buildings? i do see semi competent fortifications around but no buildings"
- "oh 8 exist" (after `lua_run print(#ents.FindByClass("tw_structure"))` in their game, with `tw_colony 1`)
- "ok you have the pc now, use the client and take screenshots and do the entire client section in another chat"

Outcomes a stranger can check:
- In the owner's client, with `tw_colony 1`, every colony building is visible at its current stage (ghost,
  foundation, scaffold, walls, roof, ruin), its roads are visible, and walking into a building does not rubber-band.
  Proven by screenshots you take and look at, and by a GLuaTest or probe where one fits.
- A written decision record for the whole client layer: what "separate every client-facing element into its own
  layer" (`dev/HANDOFF_CIVILIZATION.md:36`) means for the 22 `lua/tw/cl_*.lua` files and the server's visual work, in
  what order, and with what data contract between server and client.
- Build tasks for Sonnet (units with acceptance checks, each under ~150 lines of diff) and mechanical steps for Haiku,
  written into `dev/STATE.md` "Now", then a handoff down with the handoff skill.

## 2. Serve the owner's intent

The owner is fast and informal; their direction grows during a conversation. They judge by looking: a screenshot
beats a paragraph. Fold new wishes into the vision. Ask one short question only for taste or for anything hard to
undo. They were disappointed twice in a row ("no growth", "identical to before"): the first deliverable should be
something they can see in their own game soon, not a long design phase.

**New direction, recorded:** the plan said "headless first, no visual work until the whole mod runs headlessly"
(`dev/STATE.md:12`, `dev/HANDOFF_CIVILIZATION.md:36`). On 2026-12-03 the owner asked for the client section now.
The rule "never start the game client" (`dev/HANDOFF.md` section 4, `CLAUDE.md` Server runs) is lifted for this work:
the owner said "you have the pc now, use the client". Units 3-7 (economy, sortie ledger, lines, soldiers, detail by
distance) are not yours; they stay headless in their own chats.

## 3. How to work

1. **Boot.** Run the checks in section 5 (1-3), read `git status`, record the baseline in `dev/STATE.md`.
2. **Settle the open questions in section 6** against the source and the engine, cheapest evidence first.
3. **First visible slice early:** colony buildings drawn on the client, one screenshot, shown to the owner. Then the
   decision record, then the slices.
4. **Test first** (`CLAUDE.md` "Every bug becomes a test first"); show each new check failing under a mutation.
5. **Independent check** of the decision record and the first slice: a fresh read-only reviewer given the diff and
   the acceptance checks, not your conclusions.
6. **Leave a trail:** STATE rows with real output, `dev/docs/COLONY.md` (or a new `dev/docs/CLIENT.md`), `CHANGELOG.md`,
   a progress note at the bottom of this file.
7. **Work in the open** (the owner's global rule): one line before each tool call, one after.

## 4. Fixed rules

- `CLAUDE.md` holds them: hard rules, check ladder, server runs, style (tabs, camelCase locals in functions,
  PascalCase at file level, files under ~300 lines). New lua/tw files go into the loader
  `lua/autorun/tw_total_warfare.lua` and a layer in `dev/tools/layers.py` (`check.py` fails otherwise).
- **Live addon:** write each change to a file in one step and run `luajit -bl <file>` at once. `lua/entities/` files
  autoload: draft them in a scratch folder first. A new file loads only after the autorun is touched (`CLAUDE.md`).
- **The owner's client:** you may start it (`python dev/tools/live.py start`), run commands in it and take
  screenshots. Restore any setting you change; never touch their saves or other addons. Kill processes by PID only.
- **Not yours:** the vehicle generator chat's files (`sv_pack`, `sv_toolkit`, `sv_designer`, `sv_form`, their tests and
  convars, and the new `lua/tw/sv_dress.lua` with `dev/docs/VEHICLE_GEN_2.md`: the vehicle's drawn shell). Read them;
  do not edit them. If the client layer needs a change there, write it under "Questions for the owner" in STATE.
- **No commit, push or Workshop publish** unless the owner asks. Escalation triggers as in `CLAUDE.md`.
- Everything from the network is hostile: validate and bound every value the client reads (`CLAUDE.md`).

## 5. Checks

```
for f in $(find lua dev/tools -name "*.lua"); do luajit -bl "$f" > /dev/null || echo "FAIL $f"; done   # instant
luajit dev/tests/run_tests.lua                                   # ~3 min; baseline 23375 passed, 0 failed
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools   # PASS (425 files)
python dev/tools/check.py --internal                             # ~15 min, run in the background
python dev/tools/gluatest_ds.py --instance 41 --timeout 1500     # ~8-12 min; default 400 s times out
python dev/tools/live.py start [--map gm_construct]              # the owner's client, singleplayer, tw_live 1
python dev/tools/live.py cmd "<console command>"                 # run a command in the running client
```

Known failures that are not this work's (2026-12-03): `check.py` fails "layers: sv_dress.lua is in no layer" (the
vehicle chat's new file); GLuaTest vehicle_v2 "Today's tank" tiers 1-3 fail at line 349 (the vehicle chat's). The
colony's own: GLuaTest `TW: Colony` 3/3 PASS.

## 6. Where things stand (2026-12-03)

**Decided:**
- One `tw_structure` entity per building (or wall line): one frozen multi-convex body, custom collisions
  (`lua/entities/tw_structure.lua`). Merged meshes are the plan's choice ("mesh everything into as few meshes as
  possible"); research says client IMesh per building is feasible (`dev/HANDOFF.md` "revised plan", line ~190).
- The client reads snapshots only (`dev/docs/REDESIGN.md:30`).
- Rejected earlier: forward posts as the first settlement, a crew as a war squad (`dev/HANDOFF_COLONY.md`).

**Done (verified):**
- Unit 1 (structure, placer) and unit 2 (seed colony, 2b-2p): see STATE rows and `dev/HANDOFF_COLONY.md` progress notes.
  2n swarm (`--colony`, 600 s, two maps): all colony gates pass; 8 buildings in the owner's own game (their count).
- `tw_structure` is server-only on purpose: `if CLIENT then return end` (`lua/entities/tw_structure.lua:12`), comment
  lines 1-4 "the client knows the class and draws nothing". Nothing in `lua/tw/cl_*.lua` or `lua/tw/dev/` draws it
  (grep for `tw_structure` and `Colony`: none).

**Open questions (hypotheses; settle each):**
1. *How the client learns a building's shape.* Hypothesis: the shape is a pure function of kit kind, position, yaw and
   stage (`TW.Kits.Def`, `TW.Structure.New`, `S.Hulls` in `lua/tw/sv_structure.lua`, `lua/tw/sv_kits.lua`), so making
   those two files shared and networking `{kind, x, y, z, yaw, stage, damaged pieces}` lets the client rebuild it,
   instead of sending pieces. For: the server builds it from those inputs only. Against: unread whether pieces carry
   per-piece state (HP, damage) the look needs, and both files are in server layers (`dev/tools/layers.py`). Settle by
   reading both files.
2. *Rubber-banding.* The client has no physics for a structure, so players may rubber-band walking into one
   (`dev/HANDOFF_CIVILIZATION_OPUS.md:147`). Hypothesis: the client needs the same `PhysicsInitMultiConvex` plus
   `EnableCustomCollisions` from the same data. Unverified; settle in the owner's client by walking into a building.
3. *Drawing.* IMesh per building vs ClientsideModels per piece vs `render.DrawBox`. Plan says merged meshes; measure FPS
   with several settlements.
4. *What "the entire client section" covers.* The 22 `cl_*.lua` files (HUD, menus, war map, territory, chronicle,
   weather, ambience, marks, memory, plate debris, debug) already exist. Decide with evidence which need separating
   (server visual work moved to the client, snapshots instead of direct reads), and confirm the scope with the owner in
   one short question before building beyond the colony visuals.
5. *Screenshots.* Untested in this repo: no tool saves one. Options: GMod's `jpeg` or `screenshot` console command via
   `live.py cmd` (files under `garrysmod/screenshots/`), then read the image; or desktop computer use. Settle by trying
   the console command once.
6. *How players tell what they see.* Stage looks (ghost transparent? scaffold?), roads (decals, ribbons, flattened
   strips), crew crates. Taste: show the owner a screenshot before polishing.

**Open, not this chat's but related (recorded in STATE "Questions for the owner"):** growth is too slow to see. Births
take (300..900 s) × people/beds, so a 10-minute run adds one person and no house; the visible crew is capped at 3; a
settlement that reaches 12 buildings never expands (`Expand` is only called from `Place`). Tunables and one rule; the
owner has not chosen yet.

**Traps:**
- Live addon: a half-written edit throws thousands of errors in the owner's game; one-step writes only.
- `lua/entities/` autoloads; draft there in a scratch folder.
- CRLF files exist; Python patches must keep the newline style.
- GLuaTest: `OnRemove` runs at the end of the frame (wait two ticks after `Remove`); no `beTruthy`.
- A fast single-group GLuaTest: copy the repo without `.git`, `dist`, `.codegraph`, `dev/tools/runs` and zips into a
  scratch folder, delete every `lua/tests/tw/*` file but yours, run `python <copy>/dev/tools/gluatest_ds.py --instance
  41 --timeout 600` from the copy (about 60 s), then delete the copy.
- `check.py` refuses unknown flags; it takes `--help`.

## Progress notes

(Append one entry per finished unit, newest last.)

**2026-12-03, client chat (Sonnet 5.5): first visible slice, decision record, tasks.** Colony buildings draw in the
owner's client (STATE C-a: network vars Kind/Stage/BrokenLo/BrokenHi on `tw_structure`, the client rebuilds the pieces
from the now-shared `sv_kits.lua` + `sv_structure.lua`, one IMesh plus a ghost, same convexes client-side). Screenshots
`garrysmod/data/tw_shots/colony_1.jpg`, `colony_3.jpg` sent to the owner. Section 6 settled in `dev/docs/CLIENT.md`
(1, 3, 5 verified; 2 half: client physics verified, the walk-in needs a dedicated run, C2; 4 proposed, owner question in
STATE; 6 waits for the owner's taste). Build tasks C0-C7 in STATE "Now". New live tools: `tw_live_report colony`,
`cl tw_live_cl_colony`; `live.py` now routes `cl tw_...` through the file channel.
