# State

**Total Warfare is finished as it stands (owner, 2026-12-24): legacy, kept in its best state while the sequels are made.**
Fix what breaks; add nothing unasked. The full history, open ideas, removed tests and tools are in git at `3e302f0`
(`git show 3e302f0:dev/STATE.md`, `git show 3e302f0:<path>`), and older rows at `41610dc`.

## Known defects

- Styled vehicles (`sv_style.lua`, `Chassis.RunningGear`): the hull reaches 1.18 inches into the track belt. Not looked at in
  game.
- Buildings on a slope can hang at a corner.
- A first-time model load can cost one server tick of 0.3-0.7 s.

## Not seen in the game

0.8.0 to 0.12.0 were checked only headless. `dev/docs/RELEASE.md` has the live checklist and what a Workshop upload needs.

## Log

| # | Row | Result |
| --- | --- | --- |
| 886 | Legacy (0.12.0) | **Owner:** "kill all the stuff keeping us slow ... it just needs to be put into the best state it can be". Tests cut from about 25,000 checks to 629 that run in seconds, one gate (`dev/tools/check.py`, about 15 s), and the server harness, benches, judge and old generators' tools removed. Fixed: ACF's bundled vehicles (`sv_packs` Packs.Index reads `pack.json`), the chaos war's loader. Removed: `sv_abstract.lua` (no caller), a nameplate nothing set. |
