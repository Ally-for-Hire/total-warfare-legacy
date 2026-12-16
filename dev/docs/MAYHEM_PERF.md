# MAYHEM performance: the horde is data, bodies are a view

Owner, 2026-12-06 22:58: "research and find the most optimized abstraction and solution for our performance issue."
The target is `dev/PLAN_PROTOTYPE.md` 1d: every Half-Life 2 NPC, in large numbers, smarter than Half-Life 2, at
66 server ticks and 60 FPS on the owner's PC.

## What the cost actually is (evidence)

1. **The garbage collector's atomic step, driven by userdata.** LuaJIT's atomic step (the one step of a cycle that
   cannot be split) walks the main thread's whole userdata list to separate the ones to finalize, then re-processes
   the gray-again list and clears weak tables (LuaJIT source `lj_gc.c`: `atomic`, `lj_gc_separateudata`). In GMod
   every Vector, Angle and Entity handle is userdata, so the step grows with how many of them were made during the
   cycle, dead or alive. This matches TW's own numbers: dead userdata cost a full collect about 3x dead tables and
   gave 25x worse worst frames (`dev/docs/PERF.md`); raising the step multiplier did not change the worst stall; the
   live stall tonight is one 44 ms step in a 178 ms cycle, and no Lua table is big enough to explain it
   (`bigtables.json`). Every engine getter that returns a Vector (GetPos, GetVelocity, trace results) adds to it.
2. **Per-entity engine cost.** Each NextBot thinks, paths and moves on the server's one thread; repathing on a timer
   instead of every tick is several times cheaper; a bigger navmesh makes each path dearer (Facepunch wiki on
   NextBots; supercraft.host). Entities are also capped: 8192 networked in GMod, and `ents.Create` fails between
   8064 and 8176 (Valve Developer wiki; Facepunch wiki `ents.GetEdictCount`).
3. **Client drawing.** Many animated models are a CPU cost on the client (bone setup per model per frame); the common
   fix everywhere is fewer animated models near the camera and a lower animation rate with distance. TW already
   animates only bodies a human could see (`PB.SoldierWatched`).
4. **What is not available:** FFI and the JIT's attach and introspection are disabled in GMod (Facepunch wiki `jit`),
   so no C arrays; plain Lua tables of numbers are the tool.

## The abstraction

One idea from simulation level of detail (the games and research name: "simulation LOD" or "LOD AI"): **every
fighter is a row of numbers; an entity is only a view of a row, made where a human could notice.**

```
Rows   one table per field, indexed by row number (structure of arrays): X, Y, Z, Kind, Side, HP, Goal,
       State, Soul. No per-fighter tables, no Vectors, no closures. This is the war's truth.

Tiers, by one rule: what could a human perceive or touch?
  A  Body      within a weapon's reach and sight of any human (with a margin): the row is bound to a real
               tw_soldier (NextBot) with full senses, animation, physics and damage. Count capped by budget.
  B  Drawn     visible but beyond reach: no server entity. The server sends compact batches of row positions;
               the client draws them as client-only models, animation rate falling with distance.
  C  Abstract  unseen: the row moves along shared flow fields on the Ways graph; fights between rows are
               resolved per sector from the two sides' strengths (what sv_farfight and sv_legion approximate).

Promotion  a row becomes a body where it stands, with its state, before a human can see it (the margin);
           demotion the reverse. Nothing appears in view ("everything arrives, nothing spawns").

Flow fields  one Dijkstra from each goal over the Ways graph (per movement class: ground, wheeled, air) gives
             every node its next node; every row heading there reads it. Cost per goal, not per fighter.
Neighbours   a uniform grid of buckets of row numbers (sv_grid.lua): a target scan touches neighbours only.
Budget       rows update round-robin inside a fixed slice of milliseconds per tick.
Allocation   hot paths make no userdata: numbers in, numbers out; one reused trace table and output table;
             engine getters read once per think and kept as numbers; Vector:SetUnpacked on reused vectors.
             Userdata made per second is a tracked budget (selftest --alloc), because it sets the stall.
```

Why this is the best fit and not just one option: it is the only shape in which the expensive things (entities,
userdata, animated models) are bounded by what humans can perceive, not by horde size. Thousands of rows cost
arithmetic on numbers (cheap in LuaJIT); entities and animated models stay at tier A's cap whatever the horde.

## The quality rule binds the tiers

VISION "Quality": one rule for everyone. A fight resolved in tier C must end as it would have in tier A, or a
player who watches it happen learns the world is lying. So tier C's fight rates are fitted to measured tier A
fights (the bench records kills per second per kind pair at each distance), and re-fitted when a kind changes.
Tier B never takes or deals damage: anything a weapon could reach is tier A by definition.

## Order of work (lane P)

1. Bench (swarm ramp, 100 -> 1000, gm_construct and rp_city17_build210): server ms per tick split into Lua,
   NextBot, physics; userdata made per second by caller; client FPS; per-kind cost.
2. Allocation pass on the hot paths the bench names (the measured root cause, and it helps every tier).
3. Rows and tier C with flow fields; demote unseen bodies; bench again.
4. Tier B drawing and its net batches (quantized positions, nearest first, sent over the unreliable channel).
5. Fit tier C's fight rates to tier A; the side-by-side test that a watched and an unwatched fight end alike.

Unverified: every number above for TW's own case comes from the bench in step 1; the design is the standard one
from games and research, adapted to GMod's measured limits, not yet proven here.

Sources: LuaJIT 2.1 `lj_gc.c` (docs.rs mirror of luajit2); Facepunch wiki (`jit`, `ents.GetEdictCount`,
Understanding NextBots, net library); Valve Developer wiki (Entity limit); supercraft.host (GMod nextbots);
Chenney, "Simulation Level-Of-Detail" (2001); Brom et al., "Simulation Level of Detail for Virtual Humans" (2007);
O'Sullivan et al., "Levels of Detail for Crowds and Groups" (2002); Osborne and Dickinson, "Improving Games AI
Performance using Grouped Hierarchical Level of Detail"; flow fields: Fieldrunners 2 chapter (Game AI Pro),
Photon Quantum Flow Fields; TW's own `dev/docs/PERF.md`, `dev/docs/SOLDIER.md`, tonight's live measurements.
