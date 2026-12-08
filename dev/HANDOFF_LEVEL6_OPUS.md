# Fresh start: foundations level 6, seen right (2026-12-07)

You are taking over the foundations of Total Warfare with no memory of earlier sessions. Levels 1-5 are built for all
eight pillars (engine gives -> TW knows -> the rule -> the world does -> the player sees); the last session built
level 5, read it on the player's machine, and made the owner's new `glance` skill the project's way of looking. This one
decides what level 6 is, proves that choice against the evidence, builds it at its smallest correct size, and hands
the routine work down. Supersedes `dev/HANDOFF_LEVEL5_OPUS.md` (kept for history).

Repo: `C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons\total_warfare` (branch
`redesign/phase2-voice`; about 100 modified and 130 untracked files, most from other sessions; see section 4).
On arrival read, in order: `CLAUDE.md`, this file, `dev/FOUNDATIONS.md` (the pillars table, "Paths, bottom to top",
"Level 5 built"), `dev/docs/LIVE.md` "Seeing", `dev/STATE.md` "Now" (F5-1..F5-8) and "Questions for the owner".

## Summary

Level 5 showed: Players, Install and Bodies hold on his screen; Minds shows for sides only; Map's branch never fired;
Forces is as drawn (both "emerge"); History **fails** on screen (a kept scar was gone before any cleanup); Cost's client
frame rate was never read (window unfocused). Level 6 is not defined anywhere. The working hypothesis below is yours to
confirm or replace.

## 1. Open questions (lead with these)

**Q1. What is level 6?** Nothing names it; the owner said only "handoff for level 6" (2026-12-07, away).
- Hypothesis H1 (this session's): **"seen right"**: every pillar's level-5 fact made true on his screen and judged with
  glance against references, closing what level 5 found failing or unverified, before any pillar deepens. For: the
  working rule in FOUNDATIONS ("build every foundation at its smallest correct size before deepening any of them") and
  the owner's 23:04/23:06 words ("bring them entirely down into actual reality ... nothing guesses"); level 5 left
  real gaps (History fails, Map and Cost unverified). Against: it reads as "finishing level 5" rather than a new level.
- H2: **the first depth step of each pillar** (rows without entities for Players/Bodies, vehicles onto the rule, one
  purpose per side, marks that are their own records). For: FOUNDATIONS says depth waits only "until all of them
  exist", and they now do. Against: depth on a failing level 5 builds on sand.
- H3: **the player acts** (level 6 = his actions feed back down to level 1: his shots, his presence, his kills as
  history). For: the path's last word was him seeing; the vision is a world that remembers him. Against: no owner
  words point there yet.
- Settle by: rereading the owner's quotes in FOUNDATIONS.md and `dev/VISION.md`, then picking the one that makes the
  owner's level-5 targets (FOUNDATIONS "Paths, bottom to top", the last clause of each) true soonest. Record the choice
  and why in FOUNDATIONS.md as the first lines of "Level 6", and under STATE "Questions for the owner" for him to
  overrule.

**Q2. Why did a kept scar vanish from his screen?** Evidence: `tw_live_sees scar` pictures
(`garrysmod/data/tw_shots/sees_scar_before|wiped|restored.jpg`): no scorch before, none wiped, a clear one after
`TW.Memory.Restore`. Hypothesis (unverified): the engine's decal limits (r_decals, r_decal_overlap_count) evicted it
under blood and bullet decals on the same spot. Settle: read both convars on the client, fight over one scar, film it
with glance `cam` before and after. If decals cannot hold, the mark needs another form (owner question 2 below).

**Q3. Why does a killed soldier stay a server entity 2.0 s after `OnKilled`?** Evidence: `tw_live_sees shoot`, three
runs: OnKilled at 0 s, gone at 2.01 s every time, never drawn after the hit (FOUNDATIONS "Level 5 built", Bodies).
`tw_soldier.lua` OnKilled asks `SafeRemoveEntityDelayed(self, 0.2)`. Ruled out: thinning of thinks (each had a goal,
so thought every tick); the medic module. Open: what holds it (another hook on TW_NPCKilled, the corpse rule, the
engine). Invisible to him, so low priority; it does cost entities in a big fight.

**Q4. Players B (pop-in while watched)**: 0 frozen soldiers on his screen in 1267 checks, but only for arenas already
in his Soon. Settle with a spread arena (`tw_arena combine 6 rebels 6 6000`) and glance `burst` as fighters cross in.

**Q5. Map's watch-post and cover branch** never fired live (every side always had a fresh target). Settle with a side
that has heard nothing (STATE F5-6), then glance `cam` on the post it walks to: is it really a place that watches?

**Q6. Cost on his machine**: needs him at the PC with the window focused (`tw_live_sees look` reports Unfocused). Do
not fake it; leave it owner-present.

Rejected already: moving or god-moding the player to film (render.RenderView makes it unnecessary); a separate
`tw_evidence` addon (a new dependency; the mailbox is TW's own dev tool); `Live.Film` for level-5 evidence.

## 2. The vision and the owner's words

- 2026-12-06 23:02: "I'm worried you'll start doing steps and get into depth loops. The bare minimum implementation of
  all of this hypothetically isn't very much work."
- 23:04/23:06: every pillar brought "entirely down into actual reality": it knows its whole truth from the real game
  and decides only from it. Nothing guesses.
- 23:08: each pillar runs one path on five levels, ending in "the player sees".
- Level 3: "Build every pillar's rule together at its smallest correct size. Read it live in a real fight and record it
  in FOUNDATIONS.md." Level 4: "ok so level 4". Level 5 asked the same way.
- 2026-12-07 (away): "look at my new "glance" skill and incorporate this entire the entire mod and the phases, then
  handoff for level 6". Done as: `dev/docs/LIVE.md` "Seeing" is the one home of the method; PLAN.md section 5 and
  STATE's screen rule point to it; the CLAUDE.md pointer was blocked by the session's safety check (instruction file)
  and is listed for the owner.
- The whole-mod vision: `dev/VISION.md`; memory "military ant farm" (recovery, cost analysis, real doctrine).

Done for level 6 means: the choice of Q1 recorded with reasons; each pillar's level-6 fact shown with glance views
(nodes written, compared with `state`), at the smallest correct size, all pillars together; a "Level 6 built" section
in FOUNDATIONS.md; STATE row; commit of wholly-foundations files only; Sonnet slices for the routine rest; then tell
the owner in plain words what he would see per pillar, and wait.

## 3. How to work

1. **Boot.** Run section 5; note report.json `Errors` (baseline 5) and whether the player is alive (see Traps).
2. **Settle Q1 first**, in writing, before code.
3. **Look with glance** (`dev/docs/LIVE.md` "Seeing"): `state` first, then cameras chosen from it; one node per view;
   compare with state; name references for any "looks right". Read every picture yourself.
4. **Test first** for logic (`dev/tests/*_test.lua` under LuaJIT); live reload and report.json after each change.
5. **Second line of evidence** for each conclusion (a second view, or state against picture). The owner's rule U026:
   no external reviewer unless he asks.
6. **Hand down** routine work as Sonnet slices in STATE (F5-1..F5-8 exist; add F6-n), mechanical sweeps as Haiku steps.

## 4. Fixed rules

- `CLAUDE.md`: no redesign, no special cases, every bug a test first, files under ~300 lines, check ladder,
  hot-reload order. This checkout is the live addon: every save runs in his game; one file per step, then
  `python dev/tools/check.py --internal`.
- Commit only files wholly foundations work (FOUNDATIONS.md, handoffs, `sv_live_sees.lua`, `cl_live_sees.lua`,
  `sv_evidence.lua`, `evidence_test.lua`, the four level 1-4 tests). STATE.md, PLAN.md, LIVE.md, REFERENCE.md, the
  loader and `tw_soldier.lua` hold other sessions' uncommitted edits: edit, never commit, unless the owner says so.
- Never push or publish. Never launch the client or kill by image name. Never edit CLAUDE.md (blocked; owner's).
- Do not move, respawn or god-mode his player; do not shoot as him (see Traps).

## 5. Checks

```
for t in truth know rules apply evidence; do luajit dev/tests/${t}_test.lua | tail -1; done
python dev/tools/check.py --internal
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools
```

Baseline 2026-12-07 03:45: truth 4, know 6, rules 42, apply 4, evidence 19, all passing. check.py --internal: 6 known
FAILs, none from this work (suite stops at soldier_vis_test / world_test GetSequence/GetVelocity, ride and drop;
net smoke; bench smoke GetSequence; guard comment warnings; naming 12 in sv_live_world.lua; layers sh_ribbon /
sv_dress / sv_dress_skin). REFERENCE.md must be regenerated (`python dev/tools/docs_ref.py`) after any new command.

Live: `garrysmod/data/tw_live/cmd.txt` (one `tw_*` command per line, read every 2 s). Load the dev readings first:
`tw_live_reload tw/dev/sv_live_truth.lua`, `tw_live_reload tw/dev/sv_live_sees.lua`, `tw_live_reload
tw/dev/sv_evidence.lua` (not in the loader yet, F5-4). Then glance's mailbox `garrysmod/data/tw_evidence/req/`.

## 6. Where things stand (2026-12-07 03:45)

**Decided:** levels 1-4 as in FOUNDATIONS; level 5's reading method (his machine, no player move); glance as the one
way to look, with TW's own mailbox; level-3 owner questions still unanswered, defaults stand.

**Done (verified):** commit 698f54d (level 5, `tw_live_sees`); the glance mailbox (`sv_evidence.lua`, client half in
`cl_live_sees.lua`, evidence_test 19 passed) answered `state` and `shot` live within a second; FOUNDATIONS "Level 5
built" holds every figure.

**Next:** Q1, then the level-6 build.

**Owner actions waiting (not doable by an agent here):** add the glance pointer to CLAUDE.md "Hard rules" (text in
`dev/STATE.md` "Questions for the owner"); decide about his campaign rank (below); answer Forces / scars / FPS.

**Traps:**
- **Shooting as him has side effects.** Level 5's `tw_live_sees shoot` fired bullets with him as attacker: that gives
  him aggro with the side (and he was dead by 03:23, likely shot by the arena while away), and every kill was credited
  to his campaign career (his HUD went from Private 0/10 to 8/10; saved every 120 s by sv_campaign.lua). Before any
  further Bodies test: make the shot leave no aggro and no career credit, or use a non-player attacker and say so.
- A reload empties a dev tool's tables unless kept on `TW.*` (fixed for sees.json).
- The game window was unfocused all session: captures still work, frame rates do not mean anything.
- The safety check blocks edits to CLAUDE.md: do not retry, list it for the owner.
- Old traps from HANDOFF_LEVEL5_OPUS.md section 6 still hold (old tables after reload, layers naming ACF, combine
  against rebels engage, zombies do not).

## Progress notes

(Append one entry per finished unit, newest last.)
- 2026-12-07 14:30 (Opus, no shell on his PC: files and the live game only). Q1 decided: level 6 = each pillar's path
  end true on his screen (FOUNDATIONS "Level 6"). Q2: decals lost to the global budget (r_decals 2048), not overlap;
  views l6s1-l6s4. Q3: the engine's BecomeRagdoll branch holds the bot 2.0 s; a 0.2 s removal ran live (0.21 s) but
  the body was then not seen, withdrawn. Q5: the cover branch fired (8 squads); the cell is open toward the enemy.
  Q4 not reachable (player dead), Q6 owner-present. "Level 6 built" written; STATE F6-1..F6-6, H6-1..H6-3, row 846.
  Next: `dev/HANDOFF_LEVEL7_OPUS.md`. check.py, guard and the commit were not run (H6-2, H6-3).
