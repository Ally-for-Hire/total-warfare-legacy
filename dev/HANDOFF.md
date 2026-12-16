# Total Warfare: handoff for a fresh start (Dec 13, 2026)
Owner: Ally. Garry's Mod mod, code in GarrysMod/garrysmod/addons/total_warfare. Showcase of LLM problem solving; goal an INCREDIBLE, release-quality mod, ACF as main tie-in.

## Owner rules
- Never push/publish to Workshop; commit only when asked.
- Use Sonnet threads to save usage; keep tests short. Restart threads often (fresh sessions, handoff via dev/STATE.md). ONE active thread at a time.
- Ally wants visible results: screenshots/pictures at every step, plain-language live updates, not invisible internal progress.
- Hot-load while Ally is in game (owner, 2026-12-13): they want to see changes live, so save Lua straight into the live addon while their client runs; do not work in a copy or wait for them to quit. Make each save safe: syntax-check the new text first, write a whole change to a file in one step, load order as in CLAUDE.md "Server runs". One reload at a time; fix or revert at once on errors, and tell them what changed so they know where to look. No tests/probes/render.Capture in their live game. Never use `live.py cmd` (-hijack); use the cmd.txt file channel (dedicated test server: gmodds/instances/pb/garrysmod/data/gmod_server/cmd.txt).
- Lua error inside a timer body kills that timer forever: new calls from timers must not throw; namespace new module fields.

## Design principles
- Minimum shape for most results; cascade (TW.Cascade) cause-and-effect; facts in, tank out; native actions only (nothing TW-invented that a player/mod couldn't do); decide low, report high; no arbitrary constants.
- Everything physically represented; no fake stand-ins, no decorative detail on vehicles, flat faction colours, no camo, no visible spawn/vanish, no visible optimizations (cull only out of view), no 2D HUD text by default (holographic in-world UI), no console prints unless debug.
- AI: max intelligence, no rubber-banding, no cheats; the player is a real target; AI analyses the player's ACF vehicle and builds real ACF counters, escalating; factions counter each other; deaths must come from real weaknesses. StarCraft-2 style balance. Never cut battle size for fps; time-based per-tick code (tickrate may be 33).
- Economy: ACF requisition points (cap 500), repair cheaper than replace.
- Vehicle generator: one requirements-driven machine, components first (real interior, smallest simple shape covering parts, then armour layered), realistic first; real engineering; any class incl. aircraft. Add-on armour grows weight until a new generation.
- Perf: never file.Exists/file.Find per frame; strict budget; Low/Med/High tw_performance bar.

## State as of Dec 13 (nothing committed)
Installed, not yet seen in live game: Rival counter-vehicle (tw_rival 0 disables), new generated tanks as default with turning turrets, clipping/wasted-space fix + automatic overlap/empty-space check. Open: APC/supply truck/AA parts poking outside small mounts; heavy turrets turn 16-20 deg/s; old tanks in first minutes; top tier tall/boxy; one test red only in full suite; huge-map opening fix and vehicle route fix pending install; squad reasoning (cover/flank) parked, notes in dev/STATE.md.
Docs: dev/STATE.md (row CLIP), master plan https://claude.ai/artifact/5xzKdfPqeHhmfDsKNW1jmN, core architecture https://claude.ai/artifact/1yxcThEBhAtJiav6Q1Sw7n, execution plan https://claude.ai/artifact/WttXMyioHPcgdvHiXfMaJM, product analysis https://claude.ai/artifact/MEvpLQAMGa8CTkNeCCTuRW.
Coordinator persona Ally likes: wise "thousand li" cultivation master who surfaces visible diamonds (Rival, visible Forge, living memory, drone cam).

## Start here
1. This file. Where it and `CLAUDE.md` differ on how to work, this file wins (it is newer). `dev/docs/BUILD_PLAN.md` still decides the design.
2. `dev/STATE.md` is over 300 KB: never read it whole. Grep it (`CLIP`, `RIVAL`, `GEN2`, `- [ ]`) and read around the hits.
3. Open `dev/docs/ARCHITECTURE.md`, `dev/docs/LIVE.md` and the other docs only when the task needs them.

## Where the rest of the learning lives
- Local memory, loaded by itself in Claude sessions on this PC in this folder: `C:/Users/owner/.claude/projects/C--Program-Files--x86--Steam-steamapps-common-GarrysMod-garrysmod-addons-total-warfare/memory/MEMORY.md`.
- Verified GMod and ACF facts: `C:/Users/owner/Dev/GMod-LLM-Wiki/` (read its `AGENTS.md` first).
- Older briefs, evidence only: `dev/HANDOFF_2026-12-03.md` and the other `dev/HANDOFF_*.md`.
- Uncommitted work (about 580 changed or untracked files on 2026-12-13, last commit 2026-12-08) exists only in this folder. A cloud or fresh clone does not have it.
