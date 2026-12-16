# Fresh start: build Total Warfare's client layer (unit C) inside the settled design

You are taking over Total Warfare (a Garry's Mod addon) with no memory of earlier sessions. The last session made the
colony's buildings visible in the owner's real game client (STATE row C-a), settled the client layer's design in
`dev/docs/CLIENT.md`, and wrote the build tasks C0-C7 into `dev/STATE.md` "Now". You build them. This file supersedes
`dev/HANDOFF_CLIENT_OPUS.md` for the build phase (that file keeps the design brief and its progress notes).

Repo: `C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare` (branch
`redesign/phase2-voice`, last commit `0b5a1a7`, about 201 uncommitted changes from several sessions: commit nothing
unless the owner asks). **This checkout is the live addon:** every save runs in the owner's game at once.
On arrival read, in order: `CLAUDE.md`, this file, `dev/docs/CLIENT.md` (whole, short), `dev/STATE.md` "Unit C" rows
(grep `^Unit C`) and "Questions for the owner" (first item), `dev/docs/LIVE.md` (grep `colony`).

## 1. What winning looks like

The owner's words (2026-12-03): "how do i see the buildings? i do see semi competent fortifications around but no
buildings", then "ok you have the pc now, use the client and take screenshots and do the entire client section in
another chat". Before that, twice: "i dont really see any growth tbh", "it seems identical to before".

Outcomes a stranger can check:
- In the owner's client with `tw_colony 1`: buildings look right in light and shade (C1), walking into one does not
  rubber-band on a dedicated server (C2), roads show (C3), each settlement has a readable label (C4), and the colony
  costs under 3 % of frame time (C5). Each proven by a screenshot you open and look at, plus the task's check.
- C6 and C7 only after the owner answers the scope question in STATE.
- Every unit: STATE row ticked with real output pasted; CHANGELOG line where a player would notice.

## 2. Serve the owner's intent

The owner is fast and informal and judges by looking: a screenshot beats a paragraph. Send them a screenshot
(`SendUserFile`) after each visible unit. Ask one short question only for taste (colours, textures, road look) or for
anything hard to undo. Fold new wishes into STATE as tasks. They were disappointed twice by invisible progress: keep
each step visible.

## 3. How to work

1. **Boot.** Run checks 1-3 (section 5), `git status`, record the baseline in STATE under unit C.
2. **Take the next task:** C1 (C0 is a Haiku step that needs the owner's OK first; see section 6). Say in one line what
   changes and how it is proven.
3. **Test first** where logic is pure (C3's ribbon builder, any parser): headless test in `dev/tests/`, watch it fail,
   then build; show the check failing under one mutation.
4. **Live proof:** start the client, film, open the shot (section 5). Restore `tw_colony 0` when done.
5. **Independent review per unit:** a fresh read-only agent given the files and the acceptance checks, not your
   conclusions. Check each finding against source before acting.
6. **Trail:** STATE rows, `dev/docs/CLIENT.md` when a decision changes, `CHANGELOG.md`, a progress note below.
7. **Work in the open** (owner's global rule): one line before each tool call, one after.

## 4. Fixed rules

- `CLAUDE.md` holds them (hard rules, check ladder, style, escalation). New `lua/tw` files go into the loader and a
  layer in `dev/tools/layers.py`.
- **Live addon:** write each change to a file in one step (a Python replace or one Edit), then `luajit -bl <file>` at
  once. A new file loads only after the autorun is touched, or with `tw_live_reload tw/<path>` in a running game.
- **The owner's client is allowed for this work** (owner, 2026-12-03). Restore any setting you change; never touch
  their saves or other addons; kill processes by PID only (the game's own Chromium helpers are also `gmod.exe`).
- **Not yours:** the vehicle generator chat's files (`sv_pack`, `sv_toolkit`, `sv_designer`, `sv_form`, `sv_dress.lua`,
  `dev/docs/VEHICLE_GEN_2.md`). Units 3-7 (economy and the rest) run headless in their own chats and may edit
  `sv_colony*.lua`: keep server edits there small and say so in STATE.
- **No commit, push or Workshop publish** unless the owner asks.
- Every networked value is hostile at the client's door (`CLIENT.md` section 1).

## 5. Checks

```
for f in $(find lua dev/tools -name "*.lua"); do luajit -bl "$f" > /dev/null || echo "FAIL $f"; done   # instant
luajit dev/tests/run_tests.lua                                   # ~3 min; now 23387 passed, 2 failed (both dress:)
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools   # PASS (426 files)
python dev/tools/layers.py                                       # FAIL only "sv_dress.lua is in no layer" (not yours)
python dev/tools/live.py start --map gm_construct                # the owner's client (~3 min to load)
python dev/tools/live.py cmd "tw_colony 1"                       # then wait ~1 min for buildings
python dev/tools/live.py cmd "tw_live_report colony all"         # shots: garrysmod/data/tw_shots/colony_*.jpg
python dev/tools/live.py cmd "cl tw_live_cl_colony"              # client view: garrysmod/data/tw_live/colony_cl.json
python dev/tools/live.py cmd "tw_colony 0"                       # restore the owner's value when done
```

A fast single-group GLuaTest: the recipe in `dev/HANDOFF_CLIENT_OPUS.md` section 6 "Traps" (copy without `.git`,
`dist`, `.codegraph`, `dev/tools/runs`, zips; keep only your `lua/tests/tw/*` files; `--instance 41 --timeout 600`;
about 70 s; delete the copy). Last run: `PASS gluatest: 7/7 cases, 2 groups, 69.0 s` (structure + colony).
`check.py --internal` takes 15+ minutes: run it in the background **without** a `timeout` pipe (under `timeout 1500
... | tail` it printed nothing).

Known failures that are not this work's: suite `FAIL: dress: ...` (2), layers `sv_dress.lua`, GLuaTest vehicle_v2
"Today's tank" tiers 1-3.

## 6. Where things stand (2026-12-03)

**Decided** (`dev/docs/CLIENT.md`): the client draws from snapshots of pure inputs, rebuilt by shared pure modules. A
`tw_structure` carries network vars `Kind`, `Stage`, `BrokenLo`, `BrokenHi`; the client rebuilds its pieces from
`TW.Kits` + `TW.Structure` (both files now load Shared), draws one IMesh plus a ghost, and gives itself the same
convexes. Settlement data (roads, label) goes in one new `TW.Net.Colony` message (C3). Rejected: per-piece
ClientsideModels (up to 64 entities a building), `render.DrawBox` per piece per frame, sending piece lists.

**Done (verified):** STATE row C-a with its output: first slice live (screenshots `colony_1.jpg`, `colony_3.jpg` in
`garrysmod/data/tw_shots/`, sent to the owner); client and server agree on 7 of 7 structures; the review's fixes in
(unknown kind drops client physics, a mid-refresh look is not cached, sign-bit test). `structure_test` 39 passed.

**Next:** C1 (lit look), then C2-C5 in order. C0 (rename `sv_structure`/`sv_kits` to `sh_`) is mechanical, marked
[H] for Haiku, and waits until the owner confirms no other chat has those files open.

**Open questions and unverified claims:**
- Rubber-banding is unverified: client physics exists (verified), the walk-in needs a dedicated server (C2).
- 3 of 6 built structures were hit by a client trace from above; the other 3 hit world first, cause unverified
  (likely map geometry above them).
- Owner: scope of "the entire client section" and taste of the first look (STATE "Questions for the owner").
- The owner has not chosen how fast the colony grows (STATE "Questions for the owner", colony growth). Not yours.

**Traps:**
- `live.py cmd` sends lines not starting with `tw_` (or `cl tw_`) through `-hijack`, where they do nothing useful.
- A dev file added while the game boots is not loaded: `tw_live_reload tw/dev/<file>`.
- The file channel can lag a minute during warm-up (`inf_warmup` slices).
- Entity indexes are reused fast in war: compare structures by position.
- An HQ was placed inside a gm_construct building; tanks in the owner's earlier log stalled against `tw_structure`.
  Both are the placer's (unit 1), not the client's: record, do not fix here.
- The "over" shot often lands in battle smoke; "all" (close per building) reads better.
- CRLF files exist (`CHANGELOG.md`, `dev/docs/LIVE.md`, `lua/tw/dev/cl_live.lua`): keep each file's newline style.

**Escalate to Opus** (stop, write a "Blocked" note in STATE with the evidence): three failed attempts at one task; a
fix that needs a new mechanism, layer or a change to the snapshot contract; an engine behaviour that contradicts
`CLIENT.md`; anything hard to undo.

## Progress notes

(Append one entry per finished unit, newest last.)
