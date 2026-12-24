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
| 891 | 0.15.1 | **Owner:** "validate offline and get numbers even. loop until complete". `python dev/tools/evenwar.py` plays thousands of wars offline with the real placing, squads, merging, veterans, sieges, infection, guns and creatures. It found soldiers shooting under spawn protection (`march` far ahead of `raid`), blasts that ignored their charge without ACF, risen dead that cost nothing and sources that paid good and poor men alike; those are fixed, and `D.Parts`, `D.Kinds`, `D.Against` were set by it. On fresh seeds: quick (8,000 wars) factions 48-53 %, parts 47-52 %, worst pairing 11 off; long (3,000) factions 48-52 %, parts 46-61 % (`hoards` 61), worst pairing 14 off. Open: how far men see moves it (sight 1000 u: antlions about 61 %, rebels 36 %). It has no vehicles, cover, walls or morale, so with ACF the sides that field vehicles may be stronger than this says; each rule added to it moved factions by up to about 10. Nothing was seen in the game. |
| 890 | 0.15.0 | **Owner:** "i don't want it arbritrary like that, i want a genuinely good game"; "too many pre-determined decisions. i want more variety and optional longevity"; rebels "being really thin and wide". `sv_match.lua` (clock, balance) is gone; `sv_draw.lua` draws a side from three parts and counts its men, `sv_arrive.lua` has holes and the woodwork, `War.Bring` places a side without a player. The men each part brings (`D.Parts`) and `WIDE_S` were set on a stand-in war: the real placing, draw, arrival, squad and siege code with simple walking and shooting, both sides Combine. It has no vehicles, retreats or real aim, so thieves and stubborn are untested there and factions could not be compared by it (891 can). Nothing was seen in the game. |
| 889 | 0.14.0 | **Owner:** "the tool should primarily be for spawning bases with initial conditions ... outcomes should basically always be 50-50 ... 5 minutes per involved base at most". A toolgun tool (`stools/total_warfare.lua`, `War.ThrowIn`), entrances per infantry kind (`sv_arrive.lua`), a clock and a balance (`sv_match.lua`). Measured on a stand-in war only (`match_test.lua`, 300 wars a pairing, three seeds): armies up to 1 against 4 win 41 to 59 % (0 to 100 % without the balance), two bases never past 600 s, three never past 900 s; a player killing steadily for a side wins it 89 to 99 %. The canister's behaviour was read from Valve's published source. Nothing seen in the game yet. |
| 888 | 0.13.1 | **Owner:** "just drop chat messages". Nothing is written to the chat: the siege lines, `tw_chat_news`, answers to console commands and FCVAR_NOTIFY are gone. Offline checks only. |
| 887 | 0.13.0 | **Owner:** "drop vehicle generator and just use the public dupes as-is (not recolored) with proper flags ... the floating text looks unprofessional, there is no win condition (which i want to be destroying the bases like an invasion mod)". The generator, arsenal and liveries are gone (about 11,000 lines); rosters name ACF's public packs; `cl_flags.lua` draws a real flag per side (the old one read the base prop's render colour, always white); bases have health and are destroyed; all world text is gone, with `tw_reason` and `tw_arrive`, which spoke through it. The Rival picks its hunter from the library. Offline only. |
| 886 | Legacy (0.12.0) | **Owner:** "kill all the stuff keeping us slow ... it just needs to be put into the best state it can be". Tests cut from about 25,000 checks to 629 that run in seconds, one gate (`dev/tools/check.py`, about 15 s), and the server harness, benches, judge and old generators' tools removed. Fixed: ACF's bundled vehicles (`sv_packs` Packs.Index reads `pack.json`), the chaos war's loader. Removed: `sv_abstract.lua` (no caller), a nameplate nothing set. |
