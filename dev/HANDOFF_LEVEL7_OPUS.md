# Fresh start: after foundations level 6 (2026-12-07)

**Superseded by `dev/HANDOFF_LEVEL7_BUILD_OPUS.md` (2026-12-07 17:30). Kept for history.**

You are taking over the foundations of Total Warfare with no memory of earlier sessions. Levels 1-5 are built for all
eight pillars (engine gives -> TW knows -> the rule -> the world does -> the player sees). Level 6 was decided and
built on 2026-12-07: **each pillar's path end (the last clause the owner wrote for it at 23:08) made true on his
screen at its smallest size, shown with glance views**. Supersedes `dev/HANDOFF_LEVEL6_OPUS.md` (kept for history).

Repo: `C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons\total_warfare` (branch
`redesign/phase2-voice`, many uncommitted files from other sessions). On arrival read, in order: `CLAUDE.md`, this
file, `dev/FOUNDATIONS.md` ("Level 6: the path's end holds on his screen", "Level 6 built"), `dev/docs/LIVE.md`
"Seeing", `dev/STATE.md` "Now" (F6-1..F6-6, H6-1..H6-3) and "Questions for the owner".

## Summary

Level 6 is built for every pillar that can be built without the owner at the PC (FOUNDATIONS "Level 6 finished",
STATE row 847). He answered the three questions ("yes yes and yes"): scars are drawn by TW from a kept list of 512 and
no longer vanish; each side's purpose comes from what it is (the Combine holds, the rebels raid); cover and watch posts
are counted from the threat (a Combine watch post was seen on the prison wall over the yard); a hostile side keeps
where it last saw or heard him. Left: the live checks that need him playing (F6-7), a file split (F6-8), and the
whole-suite run, check.py, guard and commit (H6-2..H6-4), since no session so far had a shell on his PC.

## 1. Open questions (lead with these)

**Q1. What is level 7?** Not named. Candidates, unweighted: H2 of the level-6 handoff (each pillar's first depth step:
rows without entities, vehicles onto the rule, marks as their own records); H3 (the player acts: his presence, shots and
kills flow down to level 1 as history and as Minds' knowledge; F6-6 is its first step and is built). Settle by: the
owner's words in FOUNDATIONS and `dev/VISION.md` "Alive means five things"; record the choice and why at the top of a
"Level 7" section, and under STATE "Questions for the owner".

**Q2. Do F6-7's live checks hold?** Players B, Minds and Cost have only headless or indirect evidence. Settle by: one
session with him playing, F6-7's steps.

## 2. Fixed rules

As in `dev/HANDOFF_LEVEL6_OPUS.md` section 4 (no redesign, test first, files under ~300 lines, one file per save then
`python dev/tools/check.py --internal`; commit only wholly-foundations files; never push or publish; never launch the
client; do not move, respawn, god-mode or shoot as his player). New: `tw_live_sees shoot` now deals its hits from the
world and is safe to run; `shoot -1` takes any soldier, `shoot -1 engine` holds back TW's removal for that one kill.

## 3. Checks

```
for t in truth know rules apply evidence; do luajit dev/tests/${t}_test.lua | tail -1; done
luajit dev/tests/soldier_death_test.lua
luajit dev/tests/memory_scars_test.lua
luajit dev/tests/run_tests.lua
python dev/tools/check.py --internal
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools
```

Baseline 2026-12-07 16:00: truth 4, know 9, rules 68, apply 4, evidence 19, memory_scars 6, soldier_death 4; report.json
errors 5 (all old, last at T 21597); tick 15.0 ms.

Live: `garrysmod/data/tw_live/cmd.txt`; load `tw_live_reload tw/dev/sv_live_truth.lua tw/dev/sv_live_sees.lua
tw/dev/sv_evidence.lua` first until F6-5. Glance mailbox `garrysmod/data/tw_evidence/req/`; `state` now carries the
8 kept scars nearest him (`TW.NearScars`) and each soldier's order `Goal`.

## 4. Traps

- His player has been dead since level 5 (03:23): his view is fixed on his own body, so nothing staged elsewhere is
  ever on his screen. Players B needs him alive (F6-4).
- The war re-orders a squad the rule sent within about 3 s; read `state` in the same second as `tw_live_rules search`.
- GProfiler wraps `timer.Simple` on his machine (its timers were on time: 0.19 s for 0.2 s).
- A `cam` at a soldier's position can land inside rock or a channel: put cameras 300 u above, or check the picture
  before concluding "nothing there".
- `MAX_SCARS` is 48: a busy fight pushes old scars out of the kept list as well as off the screen.

- `tw_live_reload` of a client file used to run the copy the client had at startup, silently; it now compiles the
  current file (`LiveCmd.ClientCode`). After a reload, check a client change with `tw_live_sees look x` (it reports the
  client's scar list) or a view, never by "Ok" alone.
- `tw_arena` puts a temporary base where he is: a camera at his spot can be inside its flat box (a single-colour view).
- The client keeps each scar's ground spot from when it first arrived; a change to how scars are placed needs the cache
  key changed (`SetScars`), or the old spots stay.
- Old knowledge entries stay: "player" (any player's shots before level 6) and "blast" (an explosion's noise) are
  still keys in some sides' Known; nothing fades (an owner question since level 3).

## Progress notes

(Append one entry per finished unit, newest last.)
- 2026-12-07 16:00 (Opus, no shell on his PC). The owner answered; F6-1, F6-2, F6-3 done and seen; F6-6 code done; F6-5
  loader lines in. Wrong turns, seen and fixed: the arena box over his spot, the decal sheet drawn whole, a ground seam
  taken for a drawing fault, client reloads running startup copies.
- 2026-12-07 17:30 (Opus, cloud copy of the checkout, no shell on his PC). Q1 settled: level 7 = the player acts
  (FOUNDATIONS "Level 7", STATE question, F7-1/F7-2). H6-1 and H6-3 done, H6-2 done but the guard; the suite found one
  level-6 regression (hulk_break_test expected an engine decal), fixed; sv_know_players added to layers.py. Left: the
  guard and the commit (H6-2, H6-4: a shell on his PC), F6-5 (a map load), F6-7/F7-2 (him playing), then F7-1.
