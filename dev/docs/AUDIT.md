# What is actually in the mod (audit, 2026-11-28)

Every claim below was checked against `lua/`, not against other docs. "In play" means a normal war (no `pb_dev`) reaches
it; behaviour in a real client is still largely unverified (STATE has ~150 "not seen" markers).

## In play
- War loop: two or more bases, capture zones (auto from the nav graph or placed), supply income, purchases from the
  vehicle library, rounds won at 3/4 of the zones (needs at least 2 zones), campaign and careers, contracts.
- Vehicles: only the dupe library, which holds ACF pack dupes, `data/pb_vehicles` or `advdupe2` files, and designs players
  add with `pb_enlist`. The commander buys by role (`sv_commander.lua` `Cmd.Buy`, context `role:<want>`, shared by both
  sides) with an adaptive selector.
- General: doctrines (standard, raider, hunter, prober) change strategy only, not vehicles. Intel, staging, reserve,
  formations, scouting, fire support. The doctrine line is still sent to players in chat.
- Units: brains, stuck recovery, hull-down, break contact, sidestep, smoke, retreat, dormancy (`pb_unit_sleep` 1).
- Infantry: NextBot soldiers by default (`pb_infantry_engine` 1; HL2 NPCs with 0), AT teams with missiles, cover, mines, satchels, medics, salvage, surrender,
  riders, and forts (6 barriers per zone, 8 per base, then mines).
- Physical strikes and smoke fired by real vehicles; hot zones with a supply crate; event battle (`pb_war_start battle`).
- Players: enlist, insert/recall, escort, wingman (`pb_request_armor`), spot, ping, strike; menu with 6 pages.
- Caps: `pb_max_units` (default 4) is the most vehicles ever. The hot-zone slot applies only while the global cap has
  room; over the ceiling the base holding most hands a calm vehicle back, and a player's insert at the ceiling replaces a
  calm vehicle of their side (fixed after this audit).

## Built but not reachable in a war
- Procedural vehicle generator: `sv_style`, `sv_mount`, `sv_layout`, `sv_plates`, `sv_slabs`, `sv_look`, `sv_kit`,
  `sv_chassis`, `sh_marks`/`cl_marks`, about 4,000 lines, moved to `lua/pb/dev/` after this audit (since STATE 758 they ship
  again in `lua/tw/` and the foundry, `sv_foundry.lua`, fields them in war): it loaded only with
  the dev tools (`pb_dev`) and does not ship. `Chassis.Dupe` is called only by `lua/pb/dev/probe_chassis*.lua`
  (`pb_live chassis`). Liveries, markings and `Style.DOCTRINES` exist only inside it.

## Off by default (opt-in settings)
`pb_render_trim`, `pb_chat_titles`, `pb_hud_tactics`, `pb_hud_intel`, idle GC (`Sched.GcMs` 0). Since this audit,
`pb_infantry_engine`, `pb_fake_drive_unseen` and `pb_unseen_rescue` are on by default, and `pb_fake_drive`,
`pb_soldier_fake_walk`, `pb_ghost_travel` and `pb_detail_lod` were removed with their code.

## Prototype only (offline, nothing in `lua/` loads it)
`dev/tools/vehicle_model/` (vehicle-statistics model and tank designer), `dev/prototypes/tank_style_generator.html`,
and `dev/tools/capabilities.py` (CAPABILITIES.md is its report; roles still come from type labels).

## Paper only (no code)
Factions with unit types, research tiers, schools, per-doctrine arsenals and evolving designs (STATE BF16). Generals
building bases, and resource sites replacing zones (BF0). Admin approval of enlisted designs: any player's enlist goes
in enabled. Hash-trusted chips: `sv_chips.lua` strips every non-suspension chip. The PLAN Phase 2 layered layout with
`drivers/`, and the 300-line file budget (40 files exceed it). The first-run guide, colour-blind palette and vehicle
thumbnail gallery. `dev/docs/RESULTS.md`.

## Docs that are wrong (fix when touched)
- PARALLELISM section 6 and PASTE 3e: idle GC is off (`GcMs` 0, no collector parameter set), not 1 ms.
- PASTE 3c, MODEL, PERF: paste slices are 2.5 ms every 2 ticks, not 5 ms every tick.
- SWEPS, DEPENDENCIES: the ACF SWEP pack is optional (PB falls back to its own missile), not required.
- RELEASE, WORKSHOP, SECURITY pass 8: file counts are stale (95 shipped files now); `dist/` (2026-11-25) does not match
  the tree.
- REVIEW P1-3 overstates; P1-4 and P1-9 name paths that do not exist. DEBUGGING: `pb_debug_mem` and
  `pb_debug_course` are dev only.
- MOBILITY first bullet (removed 8 s `E.Immobile` rule); ADAPTIVE "not done" items 1 and 2 are done; UX `pb_units` takes
  63 words, and the menu has Tuning, not Settings.
- STATE "Blocked: (nothing)" and PLAN "Honest current state (2026-11-19)" are stale.
- CHANGELOG fake-drive default, `pb_hud_banter`, `pb_aggro_max` and "Settings" were fixed with this audit. Also
  wrong in CHANGELOG: old `docs/` and `tools/` paths (now under `dev/`), and "about 380 mm" (`pb_at_pen` is 400).

## Seen in the live match (gm_only_desert, 20 minutes)
- No round end: one manual zone and `pb_zone_count 0`, so `C.Dominant` can never fire.
- The commander task crashed when a vehicle without a position was weighed for recycling (`Q.Victim`). Fixed with this
  audit.
- 64 ten-second windows had a tick over 100 ms (worst 384 ms), with a 15 ms average. Not yet attributed to PB or
  others.
- Recycles: Testbed 2 several times without ever moving, plus SPG-152, LT2, and the owner's inserted build. Team kills:
  1 at a time, cleared.
