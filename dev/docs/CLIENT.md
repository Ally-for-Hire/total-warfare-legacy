# Client layer: decision record (2026-12-03)

The owner asked for the client section now, with the real client and screenshots ("ok you have the pc now, use the client
and take screenshots and do the entire client section in another chat"). This record settles the open questions of
`dev/HANDOFF_CLIENT_OPUS.md` section 6 with evidence, fixes the data contract between server and client, and orders the
work. Build tasks: `dev/STATE.md` "Now", unit C.

## 1. The rule

The server owns the world; the client draws it from **snapshots** (`dev/docs/REDESIGN.md:31`). A snapshot carries the
fewest inputs from which a **pure shared module** rebuilds what is drawn, never the drawn result:

| What | Snapshot | Rebuilt on the client by |
| --- | --- | --- |
| a building or wall line (`tw_structure`) | network vars on the entity: `Kind`, `Stage`, `BrokenLo`, `BrokenHi` | `TW.Kits.Def` + `TW.Structure.New` + `TW.Structure.SetBroken` (shared, pure) |
| a settlement's roads, name, people, why | one `TW.Net.Colony` message per settlement on change, full set on join (unit C, C3) | a pure road-ribbon builder (C3) |
| the crew | nothing new: crew are `tw_soldier` squads (already networked); a carrier's crate is a server `prop_dynamic` (`sv_supply.lua:109`) | the engine |

Every networked value is hostile at the client's door: the kind must name a shipped kit, the stage is clamped, a mask
that is not a finite number breaks nothing (`TW.Structure.SetBroken`), road lists are bounded by `C.MAX_ROADS`.

## 2. Questions settled

1. **How the client learns a building's shape: settled, verified.** The shape is a pure function of the kit kind, the
   stage and which pieces are broken: kits are static templates (`lua/tw/sv_kits.lua`, built once at load) and
   `TW.Structure.New` is deterministic (`lua/tw/sv_structure.lua:20-34`). Pieces do carry HP, but the look needs only
   standing or broken, so two 32-piece masks (`S.MAX_PIECES` 64) cover it. Position and yaw come from the entity itself.
   Both files are pure Lua and now load on both sides (`Shared(...)` in the loader). Their `sv_` prefix now breaks the realm-by-prefix rule (`REDESIGN.md:31`);
   the rename to `sh_` is task C0 (deferred: sibling chats may be editing those untracked files).
   Evidence: `structure_test` 38 passed, 0 failed (new round-trip test failed first: `attempt to call field 'Broken'`;
   mutation MASK_BITS 31 caught: `(4, 256)`); in the owner's client, `data/tw_live/colony_cl.json` against the server's
   `colony.json`: 7 of 7 structures match kind, stage and position.
2. **Rubber-banding: half settled.** The client now builds the same convexes (`PhysicsInitMultiConvex` +
   `EnableCustomCollisions(true)` + `EnableMotion(false)`, and a `CalcAbsolutePosition` that pins it: the ACF
   base_scalable pattern, `ACF-3/lua/entities/base_scalable/cl_init.lua:26-36, 69-78`). Verified in the owner's client:
   every structure past "plan" has a client physics object, and a client trace down onto it hits the `tw_structure`
   (3 of the 6 built ones in the first client probe; the other 3 hit world first, unverified why: likely map geometry above them, e.g. the HQ placed inside a
   gm_construct building). **Unverified:** the walk-in test itself. Singleplayer does not show prediction errors, so it
   needs a dedicated server and a joined client (`live.py start --dedicated`): task C2.
3. **Drawing: settled.** One `IMesh` per structure for its standing pieces, plus one translucent ghost mesh for the
   pieces still to rise: at most two draw calls a building, rebuilt only when the snapshot changes. ClientsideModels
   per piece would be up to 64 entities per building; `render.DrawBox` would be one call per piece per frame. The
   placeholder look is unlit vertex colour with faces shaded by a fixed sun, which ignores the map's light (it glows
   in a dark interior): task C1 bakes `render.ComputeLighting` into the vertex colours at mesh build. **Unverified:**
   frame cost with several settlements (task C5).
4. **What "the entire client section" covers: proposed, owner to confirm (STATE "Questions for the owner").** The 22
   `cl_*.lua` files already read snapshots: `TW.Net` channels (`sh_config.lua:204-217`: State, Units, Note, Feed, Amb,
   Zone, Sectors, Bark, Say, Strike, Memory, plus weather's own), Global2 vars and networked entity vars. Two read
   entities by model (`cl_warmap.lua`: mines and forts) instead of a snapshot. The server does visual-only work in one
   place: battlefield ruins and place markers are frozen debris-collision props (`sv_memory_ruins.lua:1-5`, markers in
   `sv_memory.lua:258`) that block nothing, so they can be client models drawn from the Memory snapshot. Fort, cover,
   emplacement and hulk props are gameplay (they block) and stay on the server. The vehicle's drawn shell
   (`sv_dress.lua`) belongs to the vehicle generator chat. So the client section is: the colony visuals (C1-C5), then
   ruins and markers as client models (C6), then the war map reading forts and mines from a snapshot (C7).
5. **Screenshots: settled, verified.** `render.Capture` on the client through the dev probes' `Live.Film(at, eye,
   name)` writes `garrysmod/data/tw_shots/<name>.jpg`. New probe: `python dev/tools/live.py cmd "tw_live_report colony
   [over|all|<n>]"` (shots plus `data/tw_live/colony.json`), and `python dev/tools/live.py cmd "cl tw_live_cl_colony"`
   (the client's own view: drawn, ghost, physics, a trace; `data/tw_live/colony_cl.json`). Fixed on the way: `live.py`
   sent `cl tw_...` lines through `-hijack`, where they did nothing; they now go to the file channel.
6. **How players tell what they see: first look shown, taste open.** Stages read as: plan = a faint ghost of the whole
   building; foundation = a grey slab with the rest as ghost; frame = brown corner posts; walls = pale walls with a door
   gap; done = a red-brown roof. A ruin has no entity (the server removes it and `sv_memory_ruins.lua` lays rubble).
   Roads, crew labels and textures wait for the owner's reaction to the first screenshots.

## 3. Order

C0 rename (mechanical) -> C1 lit look -> C2 rubber-band check on a dedicated server -> C3 roads -> C4 settlement label
-> C5 frame cost -> C6 ruins and markers client-side -> C7 war map snapshot for forts and mines. C6 and C7 wait for the
owner's answer on scope.

## 4. Traps found

- A new dev file added while the client is booting is not loaded until `tw_live_reload tw/dev/<file>`.
- The file channel's first lines can wait a minute while the warm-up jobs run (`inf_warmup` slices up to 759 ms).
- Entity indexes are reused fast in a war: two probes a minute apart named different HQs (the first were ruined and
  the settlements refounded at the same spots). Compare by position, not index.
- In the owner's earlier session tanks stalled against `tw_structure` (`[TW-stall] contacts: ... tw_structure`): the
  colony builds on vehicle lanes or the lanes do not know buildings. Not the client's: recorded for unit 1's placer.
