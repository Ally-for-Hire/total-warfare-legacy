# Fresh start: make Total Warfare a living civilization ant farm

**Superseded for "what next" by `dev/HANDOFF_CIVILIZATION_OPUS.md` (2026-12-03): unit 1 is done; unit 2's design
questions go to Opus first. This file stays the history and the rules.**

You are taking over Total Warfare, a Garry's Mod addon, with no memory of earlier sessions. The last session surveyed
the whole mod, researched what makes great games and living simulations, and agreed a new direction with the owner.
Your job is to build that direction well: smart, condensed, and proven. The owner will look away while you work and
expects to come back to something clearly better than what they asked for.

Repo: `C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/total_warfare` (its own git repo,
branch `redesign/phase2-voice`, about 150 uncommitted files from earlier sessions).
On arrival read, in order: the addon's `CLAUDE.md`, this file, `dev/STATE.md` ("Now" only), then the two research
reports in `dev/reports/`. `dev/HANDOFF.md` is the previous handoff plus the survey; consult it, do not follow its
first six-unit plan (superseded).

## 1. What winning looks like

The owner's words: "a hyper intelligent ant farm (except the ants have construction equipment and engineering knowledge
and guns)". "Ant farm ant farm. I want buildings, emplacements, an entire civilization, like those sandbox world games.
I should walk around and be like 'wow this feels alive', or enjoy spawning it in the corner of a map and watching it
spread out and conquer and create a society." Named model: MineColonies (Minecraft); also WorldBox.

- **A society first, an army second.** A faction founds a settlement in a map corner: headquarters, beds, a workshop,
  a depot. Builders raise each building through visible stages; carriers move supply between buildings; population
  fills the beds; when room runs out, a new settlement is founded just past the border.
- **War is one purchase, not the whole mod.** "They should want to murder each other certainly but not stupidly. They
  have other things to spend money on, a whole society to advance and expand." Every order (build, upgrade, hire,
  research, haul, repair, recover, attack) is priced in one currency and competes in one auction after a small
  protected economic floor. A faction attacks only when a priced conquest beats its best building or research bid.
- **A real military.** Cost analysis everywhere; tactics after Squad, Arma and real doctrine. Armies learn from
  vehicles that come home or get repaired, as in WW2 (at Kursk about 57 % of one division's damaged tanks returned to
  duty). Learning only from returners is survivorship bias (Wald): record every trip's end and correct for it.
- **Few concepts.** The mod has about 150 Lua files and does the same jobs in several places. Every unit you build
  replaces the code it overlaps. Mesh everything into as few meshes as possible (one entity per building or wall line).
- **Headless first.** No visual work for now. Get the whole mod working headlessly exactly as intended (tests,
  dedicated-server swarm runs), then separate every client-facing element into its own layer.

## 2. Serve the owner's intent

The owner's requests are fast and informal, and their direction grows during a conversation (it went from "AAA war mod"
to "military ant farm" to "a civilization like MineColonies" in one day). Fold each new request into the vision rather
than starting over. Fix root systems, not reported instances. Where a literal request would hurt the product, do the
better thing and say why in one line. Ask only about taste or hard-to-undo choices; find everything else by reading the
code or running it.

## 3. How to work

1. **Boot.** Run the check ladder (section 5), read `git status`, and record the baseline.
2. **Take the top unchecked task** in `dev/STATE.md` "Now". Tasks are slices under ~150 lines of diff; split a bigger
   one in STATE first. Say in one line what you change and how you will prove it.
3. **Test first.** Write the test, watch it fail or pass for the right reason, then the code. Paste real output into
   STATE under the task, tick it, take the next.
4. **Verify independently** at the end of each unit (not each slice): send a reviewer subagent with a fresh context the
   diff and the unit's acceptance check, not your conclusion. Fix what it finds and rerun.
5. **Zoom out after every unit.** Would a person watching the colony notice? If not, step back up a level.
6. **Leave a trail.** STATE row, CHANGELOG line in player language, and a progress note at the bottom of this file.
   Turn a mistake made twice into a test or a check.
7. **Use CodeGraph** for this repo: one `codegraph_explore` call before any grep (the index is in `.codegraph/`,
   refresh with `codegraph sync`). Grep for ACF-3 and AdvDupe2 source, which are not indexed.
8. **Delegate bounded reading** (surveys, ACF source questions) to subagents and keep their conclusions. Build the
   code yourself.

## 4. Fixed rules

- **Commit only when the owner asks.** Never push or publish to the Workshop.
- **Another session owns the vehicle generator v2** (`dev/docs/VEHICLE_GEN_2.md`; files `sv_pack.lua`,
  `sv_toolkit.lua`, `sv_designer.lua`, `sv_form.lua`, `pack_test.lua`, `toolkit_test.lua`, `designer_test.lua`,
  `form_test.lua`). Do not edit them. Their unfinished state causes three `check.py` failures (REFERENCE.md, naming,
  layers for `sv_pack.lua`); those are not yours.
- **This checkout is the live addon.** If the owner's game is running, each save reloads at once. New files load only
  when listed in `lua/autorun/tw_total_warfare.lua`; keep new modules out of the loader until their tests pass.
- **Processes:** kill by PID only. Headless servers (`dev/tools/swarm.py`, `gmod_server.py`) are yours to use; the
  owner's game client is theirs.
- **GLua:** tabs; no globals except `TW`; player text through `TW.L`; all network input hostile; never guess an API
  (GMod wiki, ACF-3 source in `addons/ACF-3/lua`); comments are context-free (no dates, people or history); engine,
  core, terrain and story files never mention ACF (`dev/tools/layers.py`); every `lua/tw` file is listed in exactly
  one layer there.
- **Tests:** a test file returns `function(check, root)` and is registered with one `dofile(...)(Check, Root)` line in
  `dev/tests/run_tests.lua`.
- **Mechanisms:** fit new behaviour into the existing eight (Actor, Order, Score, Influence field, Ladder, Budget,
  Guard, Handle). The civilization maps onto them with no ninth (see the second report's table).

## 5. Check ladder

```
luajit -bl <file>
luajit dev/tests/run_tests.lua
python C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py lua dev/tests dev/tools
python dev/tools/layers.py
python dev/tools/rename_locals.py --check <files>
python dev/tools/check.py --internal
python dev/tools/gluatest_ds.py                      # engine-facing code
python dev/tools/swarm.py --maps gm_construct --duration 90 --keep-going --war-start --tag <name>
```

- The suite takes about 3 minutes while the vehicle session also runs (about 1 s is stale).
- `check.py --internal` passes everything except the three vehicle-generator failures above.

## 6. Where things stand (2026-12-03)

**Research (read these):**
- `dev/reports/Great game design for Total Warfare.md`: readability, Valve's methods, condensation, watchable armies,
  WW2 recovery and operational research, cost analysis.
- `dev/reports/Living civilization sandbox design.md` ("Make every faction earn its war"): the seven nouns, the growth
  loop, the war-versus-development auction (Stellaris budget posts, Civ IV war gates, Kohan II region value,
  MineColonies' raid threat and adaptive difficulty from its source), placement (Emilien et al. 2012), staged
  construction, what feels alive, performance.
- Notes behind both: `dev/research_notes/`. Several claims are marked unverified there; keep them as tunable data.

**What the survey found** (file:line evidence in `dev/HANDOFF.md`, 2026-12-03 section):
- Economy is one income (`TW.BaseIncome`, `sv_intel.lua:166`); the commander, expansion, forts and emplacements each
  spend from it with no single decision.
- About nine learners, mostly scored only on death (`Cmd.Buy` reports on `TW_UnitDied`, `sv_commander.lua:380`): a
  vehicle that retreats, is repaired and returns is never scored. Damaged vehicles already retreat and are repaired
  through ACF at 90 % mass (`sv_resupply.lua`); cost exchange is computed in about six places; `sv_ledger.lua` exists
  and nothing that buys reads it.
- Five "who is winning" judges, four route planners, seven placement methods.
- Works registry (`sv_works.lua`) and saved ruins (`sv_memory_ruins.lua`) are the start of the building life cycle.
- Merged-mesh structures are feasible: one entity, `PhysicsInitMultiConvex`, per-convex ACF damage
  (`ACF-3/lua/acf/core/networking/model_data/volumetrics_sh.lua:409`, `ACF-3/lua/acf/damage/damage_sv.lua:313`). Unverified: how NPCs,
  NextBots and bullet traces treat a frozen multi-convex entity, and what else ACF's `IsACFEntity` switches on.

**The plan** (STATE "Now" holds the sliced tasks):
1. Structure and placer: `sv_structure.lua` (data), `sv_placer.lua` (one site score), `tw_structure` entity (server
   only). Prove in engine that soldiers walk around it and traces hit the right piece.
2. The seed colony, no war: founding order, builders, carriers, beds, new settlements past the border. If watching it
   alone is not absorbing, rivals will not fix it.
3. One economy, one auction: war bids against building and research; replaces the five judges and the spenders.
4. Sortie ledger and recovery: every trip's end recorded with Wald's correction; workshop repair; recovery on held
   ground; replaces the learners.
5. Fortified lines: structure lines along held boundaries, in tiers, emplacements docked in, a war-wide cap.
6. Soldiers that work: friendly veto at damage time, suppression, plan-driven barks (logic only for now).
7. Detail by distance: population as a number, real entities only near players, the off-screen routine keeps running.
Then: separate the client layer completely.

**Done:** task 1a, `lua/tw/sv_structure.lua` with `dev/tests/structure_test.lua` (20 checks; suite 23126 passed,
0 failed). **Next:** task 1b, `sv_placer.lua`.

## Progress notes

(Append one entry per finished unit, newest last.)

### Unit 1: structure and placer (2026-12-03, done, not committed)

- `sv_structure.lua`: a structure is staged box pieces. `S.Hulls` gives the physics convexes, and `S.PieceAtPoint`
  names the piece a hit or blast reaches (a Euclidean reach). `sv_placer.lua` (terrain layer) scores sites with the
  Emilien 2012 interest score: zero if impossible, else a weighted slope, road and height score. `P.Best` returns
  the fail counts by reason.
- `tw_structure` entity: one frozen multi-convex body (`EnableCustomCollisions` is required, or traces miss it). It
  is a registered Work (`structure`), blocks the soldiers' route graph (`W.Block`/`W.Unblock`, re-applied on
  `W.Adopt`), and breaks pieces from engine damage and from ACF (`StructureDamage` provider, never `Kill`).
- Gates: suite 23187 passed x5; GLuaTest 21/21 (`lua/tests/tw/structure.lua`, 4 cases). The main server stayed clean.
- Open: ACF damage permission with a real CPPI addon is unverified (the test stubs a no-owner `CPPIGetOwner`); piece
  HP defaults to 100 until unit 2 sets costs; soldiers mid-route keep their old route until they next ask; the
  `chassis pin` flake in check.py belongs to the vehicle generator session.
