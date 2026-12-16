# Fresh start: vehicle generator version 2, phase 2 (visual), tank first

You are taking over Total Warfare's vehicle generator version 2 with no memory of earlier sessions. Earlier sessions
finished phase 1 (competence: parts packed, armour slabs, ACF dupes), made the plan's mass match what ACF weighs live,
and ran three phase 2 spikes: v2 next to today's tank in the real client, a drawn chamfered shell with paint groups,
and today's fittings catalogue placed on that shell. This chat carries phase 2 on, spike by spike, then builds it.
This file supersedes the runbook at `C:/Users/owner/Dev/Projects/Scratch/total-warfare-vehicle-generator/HANDOFF_HAIKU.md`
for this work; its "Progress notes" hold the full history (phase 1 gate lines, mass model, spikes 1 to 3).

Repo: `C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare` (branch
`redesign/phase2-voice`, last commit `0b5a1a7`, about 197 uncommitted changes from several sessions; commit nothing).
**This checkout is the live addon:** a saved file runs in the owner's game on the next reload.
On arrival read, in order: `CLAUDE.md`, this file, `dev/docs/VEHICLE_GEN_2.md` sections 5.6 (visual, with the first
cut's results under it) and 7 (phases; phase 2 at "Phase 2. Visual"), `dev/docs/LIVE.md` (live tools), and the
runbook's last three progress notes.

## 1. What winning looks like

The owner's words, in order:
- "go! continue until the entire system is finished" (the standing request: all of `VEHICLE_GEN_2.md`'s phases)
- "Fix the mass model" (done), "Start phase 2 (client)", "Launch it now" (the go-ahead to start the game client for
  phase 2), "Yes, build spike 2" (done)
- "dont ask, just pick one" (choose the next spike yourself), then "Skip shots" (no screenshots for spike 3)

Phase 2's gate (`VEHICLE_GEN_2.md` section 7): F8 (no armour outside the drawn shell); look scores L1, L2, L4 better
than the baseline; triangles inside the budget the spikes set; the owner's blind pick and an in-game screenshot.
Outcomes a stranger can check:
- The remaining client spikes have numbers: `vsmooth` on round parts, stock models inside prop2mesh, frame rate
  with six vehicles at rising triangle counts (this sets the triangle budget), a ground contact shadow, which stock
  materials read as painted steel.
- `sv_dress.lua` gains panels and camouflage as a pattern; the fittings that are always dropped on v2 are explained
  and fixed or recorded.
- The headless suite stays at 0 failed, with the new work under test.

## 2. Serve the user's intent

The owner gives short, fast direction and wants work to keep moving: pick the next step yourself ("dont ask, just
pick one"), report objective numbers rather than your judgement of slack or results, and ask only for taste
questions or anything hard to undo. Quote their words when a decision rests on them.

## 3. How to work

1. **Boot.** Run the checks in section 5 and record the baseline numbers.
2. **Take the next task** from section 6 "Next". Say in one line what changes and how it will be proven.
3. **Test first, then build.** Headless checks go in `dev/tests/dress_test.lua` (called at the end of
   `dev/tests/pack_test.lua`, because `dev/tests/run_tests.lua` carries other sessions' uncommitted edits).
4. **In game:** `python dev/tools/live.py cmd "tw_live_reload tw/<file>.lua"` (result in
   `garrysmod/data/tw_live/reload.json`), then the show probe (section 5). Before any screenshot, check the game is
   free: read `garrysmod/console.log` for other sessions' probes (`sftool`) and `data/tw_live/report.json` "Map".
   A shot teleports the player.
5. **Leave a trail:** a progress note at the bottom of this file per finished unit, and results under
   `VEHICLE_GEN_2.md` section 5.6.
6. Coding subagents on Sonnet; spell the contract out in the prompt. Code comments are context-free (no dates,
   people, sessions or private tools).

**Escalation:** three failed attempts at one task; a fix that needs a new mechanism, layer or a design change;
facts that contradict this file; anything hard to undo. Then stop, write a "Blocked" note here with the evidence,
and say Opus should take it.

## 4. Fixed rules

- Never commit, push or publish. Never touch GShade (`GarrysMod/bin/win64/d3d9.dll`).
- Launching the game client: allowed for phase 2 ("Launch it now"). It runs as PID 18788 now and has been moved to
  `gm_freespace_09_extended` with a war round by someone else; do not relaunch or change its map without asking.
- `live.py cmd` only with `tw_*` commands. Anything else uses `-hijack`, which opens a second gmod.exe.
- The server suite runs only through `python -u dev/tools/gluatest_ds.py`; never start srcds by hand.
- Do not edit other sessions' uncommitted work: `lua/autorun/tw_total_warfare.lua`, `dev/tools/layers.py`,
  `dev/tests/run_tests.lua`, `lua/tests/tw/structure.lua`, the `tw_colony` rows of `dev/docs/REFERENCE.md`. No
  stash, reset or branch switch.
- `gate/` in the scratch folder is frozen; never change pinned values or `chassis_pin_fixture.lua`.
- Do not change `sv_form.lua`, `sv_designer.lua`, `sv_slabs.lua`, `sv_look.lua`; `sv_toolkit.lua` is generated
  (regenerate only through its tool). Phase 2's plan names `sv_look.lua` (`vsmooth` per part): ask the owner before
  the first change there.
- Today's tanks (v1) must not change: new shape fields stay optional (`shape.pivot`, `shape.skirtW` are the pattern).
- Cite an ACF fact by file and line, or write "unverified". Keep "ACF" out of the core layers.

## 5. Checks

```
cd "C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare"
luajit dev/tests/run_tests.lua 2>&1 | tail -3
python -u dev/tools/gluatest_ds.py --map gm_flatgrass --timeout 2400
python dev/tools/live.py cmd "tw_live_report chassis show tank4301t2v1 tank4301t2v2d tank4301t3v2d"
python dev/tools/live.py cmd "tw_live_report chassis shot 7"
```

- Headless suite: about 5 minutes when the machine is busy; last result `23384 passed, 0 failed` (2026-12-03).
- Live suite: about 40 minutes; v1 tanks fail on one known ACF overlap (tiers vary by run), not this work's.
- Show picks: `tank<seed>t<tier>v<1|2>[d]`, `d` = dressed (shell, paint, fittings). Each slot has its own livery
  (desert, woodland, winter): compare shapes, not colours, across slots. Shots land in `garrysmod/data/tw_shots/`;
  views 1-4 the row, 5-7 front three-quarter of vehicles 1-3, 8-10 rear, 11-13 along the gun, 14-16 top.

## 6. Where things stand (2026-12-03)

**Decided:**
- The drawn shell stands 1.5 u outside the armour; one chamfer plane per hard edge (over 15 degrees), 0.1 u
  outside the armour's edge (F8 holds by construction).
- Fittings come from today's catalogue (`sv_kit.lua`) through `Dress.KitShape`, a shape derived from the drawn
  shells, rather than a new catalogue: the mount validator drops what does not fit and counts it. The kit draws the gun
  at the ACF gun's origin (`shape.pivot`); `Dress.Barrel` stays the fallback for a rear-facing gun.
- v2's hull sits between its tracks, so `W` is the hull's half-width and the skirts hang at `skirtW` (the track's outer
  edge) from flat fenders (`Dress.Fenders`).

**Done (with evidence):**
- Mass model: live run 7, every v2 total within 0.12 % of the plan (runbook note "mass model").
- Spike 1 (v2 beside today's tank in the client) and spike 2 (dressed shell): runbook notes; shots in
  `garrysmod/data/tw_shots/` (1, 5-10, 14, 15 of spike 2).
- Spike 3 (fittings): headless 90 builds, 29.5 placed and 8.7 dropped a build; in game tier 2 placed 30 / dropped 10,
  tier 3 41 / 6 (`console.log` "[TW] dress kit"). No screenshots (owner: "Skip shots").
- `dev/tests/dress_test.lua`: 9 checks (sealed, armour inside, chamfers, kit taken, gun on the ACF gun, at least 15
  fittings at tier 2, fenders, v1 pivot unchanged). Suite `23384 passed, 0 failed`.
- Files of this work: `lua/tw/sv_dress.lua` (new), `lua/tw/sv_pack.lua` (new, phase 1), `lua/tw/sv_foundry.lua`
  (`DupeV2(recipe, opts)`), `lua/tw/sv_kit.lua` and `lua/tw/sv_style.lua` (two optional hooks),
  `lua/tw/dev/probe_chassis_show.lua`, `dev/tests/{pack,foundry_v2,dress}_test.lua`, `lua/tests/tw/vehicle_v2.lua`,
  `dev/docs/VEHICLE_GEN_2.md`.

**Next, in this order:**
1. Done: the always-dropped fittings (progress note "fittings").
2. Noted, not done: registering `sv_dress.lua` and `sv_dress_skin.lua` in the loader and `layers.py` waits on other
   sessions' edits to those files (`dev/STATE.md` "Questions for the owner", "Vehicle generator version 2, loader").
3. Done headless, unverified in game: raised panels and camouflage as a pattern (progress note "skin").
4. Next: when the game is free, show `tank4301t2v2d tank4301t3v2d` and take shots of the new skin and fittings;
   then the remaining client spikes (section 1), each with numbers; the frame-rate spike sets the triangle budget the
   skin's 339 / 675 / 967 triangles a build (tiers 1-3) must fit. Then pulled-in panels and `vsmooth` (ask the owner
   before touching `sv_look.lua`).

**Open questions and unverified claims:**
- The design-mass median of the 100 test designs moved from 22323 to 22719 between two suite runs without this work
  touching the plan; likely another session's edit, unchecked.
- In spike 2's shots the muzzle block read as oversized and the edge paint barely visible; spike 3 replaced that
  barrel with the kit's gun, so check both again in the next shots.
- The game's HUD (TW status bar, DetectionPP owner box) still draws over shots despite `cl_drawhud 0`.
- The three test tanks from the last show stand at the spawn point of the owner's current game.

**Traps:**
- Python edits of Lua: `"\\n"` in a Python string becomes a real newline in Lua; check with grep after.
- A crate weighs its capacity (ACF fills it), not the rounds asked for.
- `Slabs.ForBody` moves inner corners by t/(1+1e-3); hand-worked volumes must use it.
- The headless fittings check is `luajit dev/tools/dress_kit_check.lua` (from the addon root): placed and dropped per
  build and the reasons; last result `kit over 90 builds: placed 35.2, dropped 3.0 per build; no kit 0`. `Mount.Place`
  reports only the last origin's reason: to see every origin's, wrap it in a scratch script and call it one origin at a time.

## Progress notes

(Append one entry per finished unit, newest last.)

**Fittings (2026-12-03).** Cause: the adapter, not the shell. v1's `W` includes a deck over the tracks; a v2 hull sits
between its tracks, its nose narrows in plan (side faces at 30 degrees) and its turret is nearly as wide as the hull,
so the kit's offsets from `W` landed off the nose (headlights, periscopes at x = -42) or under the turret's sweep
(pioneer tools, rear bins), and the fenders were never cast against. Fix, all optional so v1 is unchanged (grep shows
`fenderX` and `driverAt` only in `sv_kit.lua` and `sv_dress.lua`): `Dress.KitSurfaces` (shells plus fenders);
`shape.fenderX` for headlights, pioneer tools, rear bins and the infantry phone (on the right fender's back end, as on
an Abrams); `shape.driverAt` (from the packed driver) for the periscopes, with two tow-cable fallbacks when they take
its spot. `dress_kit_check`: `placed 35.2, dropped 3.0 per build` (was 29.5 / 8.7); none dropped in every build.
`dress_test` 11 checks; suite `23394 passed, 0 failed`. Hot reloads of `sv_kit`, `sv_dress`, `sv_foundry` in the
owner's game: `ok`.

**Skin (2026-12-03).** `lua/tw/sv_dress_skin.lua` (new; included by `sv_dress.lua`): `Dress.Panels`, `Dress.Camouflage`,
called in `DupeV2` after the kit. `dress_test` 16 checks (sealed after the cut, no stripe changes colour across a
plate edge, three colours, panels within their raise, tier 1 untouched). Triangles in `dress_kit_check`'s "skin" lines.
Not yet seen in game: the client was on gm_construct with another session's colony probe running.
`dev/docs/REFERENCE.md` was regenerated by `docs_ref.py` (it wrote the file when given an unknown flag); it is generated
from source, so it now also carries other sessions' pending rows.

