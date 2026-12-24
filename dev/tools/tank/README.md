# tank: one generator

Owner 2026-12-08: one input/output generator with the fewest rules, from nothing to tanks, making trucks by accident.
`WHY.md` holds the reasoning (written from memory, unverified). `tank.lua` is the generator; `briefs.lua` holds
requirements only.

    luajit dev/tools/tank/tank.lua out.json
    python dev/tools/vehsolve/draw.py out.json out.png board

State 2026-12-09 03:20 UTC: all 8 briefs build; the lorry and technical come out as trucks. Layout now follows from
physics, not a bonus: the hull is armoured for a narrow front arc (the vehicle faces the enemy, the turret covers the
rest), an engine ahead of the crew counts as protection, an off-centre weight costs, and the driver must see the ground
within about 6 m through a roof periscope. Result: Abrams, Leopard, T-72 engine at the back; Merkava engine beside the
driver; IFV engine in front. Each run prints a mass breakdown.
Open:
- T-72 still picks a human loader and weighs 49 t (real about 41).
- Crew-cab glass does not show on the trucks.
- Coordinator 2026-12-09: the live (old) generator fails the full suite, "pack: no turret stands more than 0.65 of the
  hull's height above its roof"; may be moot once this replaces sv_pack.
- Earlier generators `dev/tools/vehsolve` and `dev/tools/vehgrow` are superseded once this covers them.
- Coordinator 2026-12-09 (from the nav thread): the chassis pin test fails because two headless runs of sv_chassis give
  different hull mesh order. Make the mesh order repeatable, then re-pin all 48 recipes (dev/STATE.md, VE6). Waits
  behind this generator work.

## State 2026-12-09: plan first, shape second (Ally: "it shouldnt be able to make a bad design ... alot of variety")

- Make() has three stages: A. plan limits (tracks hold a line and turn, ground carries them), B. shape, C. shaped
  limits (trim under the tracks, tip angle, driver sight, width). A design that breaks one returns nil with a reason;
  nothing is patched afterwards. Design() prints the reasons when no design survives.
- Variety: round 2 picks at random among sound designs within `req.spread` (default 4) of the best; `req.seed` fixes it.
  `dev/tools/tank/asks.lua` = the Abrams brief three times plus seven random asks.
- Open: the Merkava picks engine-beside + turret at the back (looks wrong); random asks 4-6 find no design (all
  "tips over" or "rear engine blocks the door" — the tip check uses the unarmoured rest of the weight at run.top, check that);
  turret-height limit was removed from C because it rejected every Abrams: lower the turret by design instead.

## State 2026-12-09 b: situations, not vehicles (Ally: "dont think merkava think of what produced the merkava")

- `Needs(s)` in tank.lua (step 0, before the stress test's cut marker) turns a situation into requirements: enemy
  (pen, rod, light, armour, artillery), ground (soil, close, hills, roads), nation (wealth, industry, crews, people,
  many, width, reach), job (fight / carry / goods). A brief with `enemy` goes through it; old briefs still work.
- `dev/tools/tank/situations.lua`: eight situations, no vehicle names. All eight give a sound design (verified, run 2026-12-09).
- New physics/value rules: a crew worth saving (`exit` = 3 x crews) values a rear door, so the engine leaves the back;
  a non-rear layout may add stowage length behind (0 / 0.8 / 1.6 m, a search choice) so the tracks fit under the weight;
  facet cost scales with front thickness (thin welded plate is cheap to angle).
- Open: militia truck's separate boxes look odd; lorry bed drawn as a closed hull; asks.lua still randomises
  requirement fields, should randomise situations instead; tank_stress.lua still reads briefs.lua.

## State 2026-12-09 c: why tanks are boxy (Ally: "figure out why and implement")

- Welded hulls: face normals only in the fore-aft or side-to-side planes (rolled plate, straight seams); `req.cast`
  (industry < 0.5) lets turrets use compound faces. Room is valued at what lengthening the hull costs (side, roof,
  belly plate per metre over section area), counting only room the tracks don't take. The driver's sight line to the
  ground 7 m ahead is a forced plane on the hull before armour is weighed; only rigid contents may block it.
- Fixed: Clip added a duplicate face when a cut lay on an existing face (room and mass counted twice).
- Counter vehicles: `enemy` may be the game's measured brief {front_mm, side_mm, top_mm, mass_t, gun_mm, pen_mm, speed};
  `Measured()` converts it (values clamped). Verified with one 90 mm / 300 mm brief: 34 t design in 0.8 s.
- Open: the four tank situations now come out alike (the small nation lost its engine-beside layout: the engine
  top blocks the driver's sight line across the full width); in game it needs a GMod port (no io/os/arg),
  time-slicing (designs take 0.2-8 s), and a bridge from parts to TW's builder.

## State 2026-12-09 d: one generator, runnable in game (offline-proven, not loaded)

- The generator's core now lives in `dev/tools/tank/sv_tankgen.lua` (sets `TW.TankGen` when included; nothing includes it
  yet). `dev/tools/tank/tank.lua` is only the offline runner and `dofile`s it. With fixed seeds the runner's text and
  JSON are byte-identical to before the move (verified 2026-12-09).
- Time-slicing: `TW.TankGen.Job(req, rng)` returns `step(budget, clock)`; call it each frame until it returns true
  (then the vehicle, or nil and reasons). Pauses sit in every cut tried and every layout tried.
  `luajit dev/tools/tank/job_test.lua`: all 8 situations give the same design stepped as straight through (PASS);
  at a 4 ms budget steps mostly measure 4-6 ms, one 9 ms (offline os.clock has 1 ms resolution; in game use SysTime).
- tank_stress.lua still cuts tank.lua's source at the briefs marker; the runner now exposes the same names before it.
- Held: the bridge from its parts to TW's builder (looks thread owns sv_foundry).
