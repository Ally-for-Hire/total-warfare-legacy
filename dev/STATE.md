# State

**Total Warfare 1 stays small while the sequels are made (owner, 2026-12-24). Improvements are welcome when the owner asks
for them (0.13.0); nothing is added unasked.** The full history, open ideas, removed tests and tools are in git at `3e302f0`
(`git show 3e302f0:dev/STATE.md`, `git show 3e302f0:<path>`), and older rows at `41610dc`.

## Known defects

- Buildings on a slope can hang at a corner.
- A first-time model load can cost one server tick of 0.3-0.7 s.

## Not seen in the game

0.8.0 to 0.13.1 were checked only headless. `dev/docs/RELEASE.md` has the live checklist and what a Workshop upload needs.

## Log

| # | Row | Result |
| --- | --- | --- |
| 888 | 0.13.1 | **Owner:** "just drop chat messages". Nothing is written to the chat: the siege lines, `tw_chat_news`, answers to console commands and FCVAR_NOTIFY are gone. Offline checks only. |
| 887 | 0.13.0 | **Owner:** "drop vehicle generator and just use the public dupes as-is (not recolored) with proper flags ... the floating text looks unprofessional, there is no win condition (which i want to be destroying the bases like an invasion mod)". The generator, arsenal and liveries are gone (about 11,000 lines); rosters name ACF's public packs; `cl_flags.lua` draws a real flag per side (the old one read the base prop's render colour, always white); bases have health and are destroyed; all world text is gone, with `tw_reason` and `tw_arrive`, which spoke through it. The Rival picks its hunter from the library. Offline only. |
| 886 | Legacy (0.12.0) | **Owner:** "kill all the stuff keeping us slow ... it just needs to be put into the best state it can be". Tests cut from about 25,000 checks to 629 that run in seconds, one gate (`dev/tools/check.py`, about 15 s), and the server harness, benches, judge and old generators' tools removed. Fixed: ACF's bundled vehicles (`sv_packs` Packs.Index reads `pack.json`), the chaos war's loader. Removed: `sv_abstract.lua` (no caller), a nameplate nothing set. |
