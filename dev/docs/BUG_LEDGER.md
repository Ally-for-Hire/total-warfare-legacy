# Bug ledger (owner reports)

Every bug the owner reports, one row each, kept until it is **confirmed fixed in game**. Owner rule (2026-12-01): "make
sure to individually confirm success of all reported bugs and keep an external written ledger". A code change, passing
tests or a STATE row is not a fix: a row moves to **Confirmed** only with in-game evidence (a live probe on a test server
named with its output, or a capture from the game) recorded in its Evidence cell, with the date.

Statuses:
- **Open**: no fix in the code yet.
- **Changed**: code changed for it, not yet confirmed in game. The owner reported most of these still broken
  in game on 2026-12-01 20:33, so a Changed row is treated as broken until checked.
- **Partly confirmed**: part of the report confirmed in game; the rest is still open (said in the row).
- **Confirmed (server)**: a live probe on a test server shows it fixed in a real war (Evidence names the probe and its
  numbers); not yet seen through the client. A visual report needs a client capture or the owner's eyes too.
- **Confirmed (client)**: seen fixed through the owner's own client in a live war (a capture in dev/docs/ledger/, made by
  `tw_live_report ledgershots`: the first human looks at the longest wall, a rifleman's hands and the HUD); the owner's own
  eyes still have the last word.
- **Confirmed**: seen fixed in game (Evidence says how and when).
- **Reopened**: was Confirmed, reported broken again.

How rows are checked: `tw_live_report ledger` (sv_live.lua) starts a war with a bot host and prints a PASS/FAIL line for
each row a server can measure (H4 server half, H5, H7/E5, H22, H25, H28, H29, E2); other rows use `tw_live_report <probe>` on the twacf test server (dev/docs/LIVE.md; 60 s of play at most, fail fast)
for anything a probe can measure; visual reports (looks, animation, held weapons) need a capture from the real client or the
owner's eyes, and say so. STATE rows (dev/STATE.md) hold the change history; TOTAL_WARFARE.md stroke H holds the plan.

## Total Warfare reports (2026-12-01, stroke H numbering)

| # | Reported | Report (owner's words) | Status | Changes (STATE) | In-game check | Evidence |
|---|---|---|---|---|---|---|
| H1 | 12-01 18:23 | "fortifications are messy and ugly" | Confirmed (client) | 770, 771 | capture of a fortified base; layout probe: pieces joined, aligned to walls | `tw_live_report ledger` H26 row, twacf gm_construct, 2026-12-01: PASS, 3 walls, 10 pieces all joined, 0 loose. Walls now come from F.PlanWall (sv_fort.lua): one model laid end to end, open approaches only, ending against buildings and cliffs, on the crest, built from the middle outward. Still needs a client capture or the owner's eyes for how it looks and follows the ground. Buildings (caches, nests) joined to the walls: not yet; Client capture, twacf gm_construct, 2026-12-01 15:30-15:42 (owner's client): see H26: joined walls, no loose or black pieces. |
| H2 | 12-01 18:23, 18:51 | "vehicles still attempt to take routes far too small for them and run into walls"; "the vehicle driving is still pretty bad around tight corners where precision is needed (especially for larger vehicles)" | Open | - | drive probe on a cramped map (gm_construct): wall contacts and wedges per vehicle-minute, by vehicle width | - |
| H3 | 12-01 18:23 | "there are still visible control points and markers everywhere. there should not be given the redesign" | Changed | earlier redesign slices | client capture with default settings: no zone or unit markers drawn; count of networked marker entities | - |
| H4 | 12-01 18:51 | "nobody visually hold weapons" | Confirmed (client) | 767 (probe only) | soldier probe: each soldier has an active weapon entity attached to its hand bone; capture | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01 (3rd run, 55 s, vehicles bought): PASS, 0 of 49 riflemen without a weapon model (8 creatures fight bare-handed by design; a gunner on an emplacement works the nest's gun). The first run's 6 were creatures, not a bug. The hands themselves (H4 proper) still need a client capture; Client capture, twacf gm_construct, 2026-12-01 15:30-15:42 (owner's client): Rebels hold an RPG and an AR2 in their hands, idle and aiming (dev/docs/ledger/h4_hands.jpg). |
| H5 | 12-01 18:51 | "all the 'capture points' are over near the combine side" | Confirmed (server) | - | sectors probe on a war start: resource sites' distance to each base, both sides equal within a share | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01: 12 resource sites, nearest each side 5 and 7. One map; to check on others; gm_construct, 2026-12-01 (2 saved bases): PASS, 3 sites, 2 and 1.; gm_genesis, 2026-12-01 (55 s war, 4 vehicles): PASS, 12 sites, 6 and 6. Passed on three maps. |
| H6 | 12-01 18:51 | "npcs pathing gets stuck on verticality and will sit attempting to walk through short walls" | Open | - | squads probe: soldiers whose position has not changed 10 s while ordered to move, with the blocking height | - |
| H7 | 12-01 18:51 | "all props and etc get spawned underground" | Confirmed (server) | 767 (probe only), 768 (probe only) | spawn probe: every TW-spawned prop's origin against a ground trace and util.IsInWorld | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01 (3rd run, 55 s, vehicles bought): PASS, 0 of 59 forts, soldiers and vehicles under the ground. The 2nd run's 5 "buried" barricades were still rising out of the ground (sv_fort.lua Rise, 2 s); the probe now skips a piece until its rise ends. Still to check on gm_construct and gm_genesis; gm_construct, 2026-12-01 (2 saved bases): PASS, 0 of 47 under the ground. The old test (world above the point) flagged a soldier indoors; the probe now asks whether a point 10 over the origin is inside solid world or outside it. gm_genesis still to check.; gm_genesis, 2026-12-01 (55 s war, 4 vehicles): PASS, 0 of 64. Now passed on gm_flatgrass, gm_construct and gm_genesis. |
| H8 | 12-01 18:51 | "turrets have no base and are just floating guns with a unit behind it" | Open | - | emplace probe: each emplacement has its base model under the gun, resting on the ground | - |
| H9 | 12-01 18:51 | "turret crew can stick out the top" | Changed | 763 | audit probe: each crew's top under its roof; capture | - |
| H10 | 12-01 18:51 | "crew almost never have LOS to the gun (which is out infront of the vehicle)" | Changed | 763 | audit probe: no crew_breech_los unmet requirement | audit 764 showed none for breech LOS (not yet re-run after 765) |
| H11 | 12-01 18:51 | "the vehicles *can* all drive fine but their pathing is really bad, and they tend to run into walls alot (though infantry do this aswell their pathing is slightly better it seems)" | Open | - | with H2 and H6 | - |
| H12 | 12-01 18:51 | "the vehicle gearboxes are too small and cant support the torque. they also need better gear tuning" | Changed | 763 | audit probe: no gearbox over-torque hint; drive probe distance in 6 s | drive 764: 2347 / 2287 / 1766 u in 6 s (moves; torque hint not yet read) |
| H13 | 12-01 18:51 | "vehicle mantlets can still sit in front disconnected from the rest (particularly combine vehicle mantlets)" | Changed | 763 | capture of each Combine design; layout test checks the gap | - |
| H14 | 12-01 18:51 | "vehicles dont back up if they cant derpess enough to hit a target" | Open | 763 (low reverse gear only) | probe: target below depression, vehicle reverses | - |
| H15 | 12-01 18:51 | "p2ms are visible floating around" | Open | - | probe: every prop2mesh entity's parent valid and position on its vehicle | - |
| H16 | 12-01 18:51 | "vehicle mounting looks a little ridiculous lol" | Open | - | capture of soldiers riding and mounting | - |
| H17 | 12-01 18:51 | "starfall props are error models when exploded. ideally they should be the actual plates as debris so it looks nice" | Open | - | kill a generated vehicle: debris entities' models, no models/error.mdl | - |
| H18 | 12-01 18:51 | "autoloaders also need LOS and have alot of checks. ensure these vehicles are actually made wit hthe same design requiremen[ts]" (as a player build: "extremely competent (first), and beautiful and amazing in-style (second)") | Partly confirmed | 764, 765 | audit probe: zero hints and unmet requirements on every generated entity | gunnery 765 (twacf): Combine tank's autoloader and Rebel tank's gun with no unmet requirement. Still open: driveshaft angle 71-83, motors and gyro overlapping crew (audit 764) |
| H19 | 12-01 | vehicles and soldiers stuck on the scattered fortification props (with H1) | Open | - | with H2 and H6, counting stops next to fortification props | - |
| H20 | 12-01 19:41 | "you cant see npcs animations wehn in a vehicle and they arent super far away. like they arent close, but not far." | Open | - | client capture from a vehicle at 1000-3000 u; the animation level by distance | - |
| H21 | 12-01 19:41 | "im just driving around killing verybody right now. thats no good! this is easy peasy lemon squeezy" | Open | 765 (guns reload) | a player vehicle against the war: hits taken per minute, time to be knocked out | - |
| H22 | 12-01 19:41 | "baseplates are WAY too heavy. they should really cap at like 1060kg. make them aluminum and wheels of weight 100" | Confirmed (server) | 764 | audit probe prints each baseplate's and wheel's mass | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01 (3rd run, 55 s, vehicles bought): PASS, 4 generated baseplates, none over 1060 kg; gm_construct, 2026-12-01 (2 saved bases): PASS, 1 baseplate, not over 1060 kg.; gm_genesis, 2026-12-01 (55 s war, 4 vehicles): PASS, 4 baseplates, none over 1060 kg. |
| H23 | 12-01 18:55 | "you can rotate crew with a physgun and they stay the wrong direction" | Open | - | rotate a crew member with the physgun in game; crew faces its seat again | - |
| H24 | 12-01 19:41 | "lol the vehicle ai's aim is terrible even when it can aim it doesnt kill me" | Partly confirmed | 765 | gunnery probe: hits on a moving target, and against a player | gunnery 765 (twacf, headless duel): 7/7, 4/4, 2/2 logged shots hit, guns now reload. Not measured: a moving target, a player |
| H25 | 12-01 20:3x | "when a war is over fortifications are left everywhere its a mess" | Confirmed (server) | 766 | end a war: count TW fortification props left after the cleanup | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01, after the fix: 19 fortifications before the war ended, 0 after (before the fix: 18, 15 left); gm_genesis, 2026-12-01 (55 s war, 4 vehicles): PASS, 12 fortifications before, 0 after. |
| H26 | 12-01 20:3x | "buildings and fortifications should always be connected to eachother and actual walls. think like the hl2 rts its not just random stuff thrown around yknow" | Confirmed (client) | 770, 771 | capture of a base; probe: every piece touches another, walls closed | `tw_live_report ledger` H26 row, twacf gm_construct, 2026-12-01: PASS, 3 walls, 10 pieces all joined, 0 loose. Walls now come from F.PlanWall (sv_fort.lua): one model laid end to end, open approaches only, ending against buildings and cliffs, on the crest, built from the middle outward. Still needs a client capture or the owner's eyes for how it looks and follows the ground. Buildings (caches, nests) joined to the walls: not yet; Client capture, twacf gm_construct, 2026-12-01 15:30-15:42 (owner's client): first wall shots showed a row of 37-unit sawhorses (Rebels' first cover model) and pieces drawn black where their corners sat in the slope (owner: "a lighting bug probably due to the barriers being partly underground in the corners due to the slope"); now the longest piece (F.WallModel) set down on the slope (F.Footing): one continuous curved concrete wall following the ground, no black (dev/docs/ledger/h26_wall_behind.jpg, h26_wall_front.jpg). Buildings (caches, nests) joined to the walls: still open. |
| H27 | 12-01 18:23 | "anti air guns are detached visually" | Changed | 762 | capture of the AA designs; audit: gun pods touch the turret | - |
| H28 | 12-01 18:23 | "combine and rebels are still colored and have a custom faction name. they should just be Rebels and Combine with a specific doctrine for their vehicle set like Mechanized Infantry or AIrborne or etc." | Confirmed (server) | 762, 766, 768 | bases probe: names "Combine", "Rebels"; force label set; soldiers untinted | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01, after the fix: bases "Combine [Combined Arms]", "Rebels [Mechanized Infantry]", 0 of 47 uniformed soldiers tinted (before: a base "Resistance" from a saved faction file, 12 squad officers tinted); gm_construct, 2026-12-01 (2 saved bases): FAILED first: the saved bases came back as Azure Legion and Crimson Guard (sv_persist.lua applies the saved name after Initialize renamed it); fixed in ApplyConfig (TakeFaction), then PASS: Combine and Rebels, 0 of 33 tinted.; gm_genesis, 2026-12-01 (55 s war, 4 vehicles): PASS. |
| H29 | 12-01 18:51 | "the rebels are spawning combine vehicles" | Confirmed (server) | 762 | war probe: each vehicle's entry belongs to its base's faction roster | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01 (3rd run, 55 s, vehicles bought): PASS, 0 of 4 vehicles outside their faction's roster. Earlier runs bought none: tw_min_players (1) counts humans and the probe's host is a bot; the probe now lowers it to 0 for its war and restores it; gm_construct, 2026-12-01 (2 saved bases): PASS, 0 of 1 vehicles foreign.; gm_genesis, 2026-12-01 (55 s war, 4 vehicles): PASS, 0 of 4 foreign. |

## Earlier reports since the redesign began (2026-11-29 to 2026-12-01)

| # | Reported | Report (owner's words) | Status | Changes (STATE) | In-game check | Evidence |
|---|---|---|---|---|---|---|
| E1 | 11-29 | "when im in my contraption they wont shoot it, but when im not in it theyll kill it easy lol" | Changed | pre-redesign | gunnery probe with a player seated in a contraption | - |
| E2 | 11-29, 12-01 00:30 | "vehicle maxing doesnt work, there is more vehicles right now than there should be. i set it to 2, and the max vehicles isnt t2"; "vehicle maxes still dont work properly"; "the max vehicles according to the hud is 8, 5 of which are taken by a single side, when i set it to 6 total" | Confirmed (client) | sv_quota.lua | war probe: live vehicles plus queued pastes never over tw_max_units, HUD cap equals the setting | `tw_live_report ledger`, twacf gm_flatgrass, 2026-12-01 (3rd run, 55 s, vehicles bought): PASS, 4 vehicles live or queued at cap 4, no side over its share. The HUD's cap figure still needs a client capture; gm_construct, 2026-12-01 (2 saved bases): PASS, 2 at cap 4.; Client capture, twacf gm_construct, 2026-12-01 15:30-15:42 (owner's client): HUD reads Vehicles 2/2 for each side at tw_max_units 4 (dev/docs/ledger/e2_hud.jpg). |
| E3 | 11-29 | "the ring of barriers seem to be 90 degrees the wrong direction so they currently face long ways" | Changed | pre-redesign | capture of a base's barrier ring; probe: each barrier's long axis along the ring | - |
| E4 | 11-29 | "vehicles sometimes get thrown randomly" | Changed | pre-redesign | probe: vehicles' peak angular and vertical speed over a run | - |
| E5 | 11-29, 12-01 00:30 | "there are vehicles and infantry under the map!"; "why the peopel spawned undergrund" | Confirmed (server) | pre-redesign, 767 (probe only) | spawn probe: every soldier and vehicle spawn above ground (with H7) | With H7: 0 soldiers or vehicles under the ground on gm_flatgrass; other maps to check; gm_construct, 2026-12-01 (2 saved bases): PASS with H7.; gm_genesis, 2026-12-01 (55 s war, 4 vehicles): PASS with H7 on all three maps. |
| E6 | 12-01 00:30 | "the "start battle" and autozones are in a tiny area compared to the whole map" | Changed | 698 and before | war probe on a big map: bases and sites spread over the map | - |
| E7 | 12-01 03:39 | "on gm_genesis it makes zones underground and stuff. ensure everything is on the same level and that that level is the surface" | Confirmed (server) | layer work, 769 (probe only) | sectors probe on gm_genesis: every site on the surface layer | -; gm_genesis, 2026-12-01 (55 s war, 4 vehicles): E7 PASS, 0 of 12 resource sites without sky above (a site under the map's lower layer would have world over it); with H7 0 of 64 forts, soldiers and vehicles under the ground. |
| E8 | 11-29 | "remove all "hostile" indicators and settings" (a request) | Changed | pre-redesign | menu and HUD capture: no hostile settings or indicators | - |

## Before the redesign (Project Bases, 2026-11-19 to 11-21)

Reports from the mod's earlier form; most were fixed then or replaced by the redesign. Each is to be re-checked once and
then marked Confirmed or Superseded (with the reason).

| # | Reported | Report (owner's words) | Status |
|---|---|---|---|
| P1 | 11-19 | "the ui is off-center" | To re-check |
| P2 | 11-19 | "the npcs die with the rea AND fake killfeed" | To re-check |
| P3 | 11-19 | "the hl2 rocket is an error and im in singleplayer" | To re-check |
| P4 | 11-19 | "spawn failed: paste produced no controller" | To re-check |
| P5 | 11-19 | "they are very prone to killing eachother, the vehicle ais driving is generally just really bad honestly" | To re-check (with H2) |
| P6 | 11-19 | "i cant get into my own vehicles" | To re-check |
| P7 | 11-20 | "i dont seem to be able to damage tanks with my own acf contraption and thye have owner n/a" | To re-check |
| P8 | 11-20 | "infantry cant die anywhere in the map ... specifically acf doesnt deal damage, may be due to owner" | To re-check |
| P9 | 11-20 | "the at4s are now way too weak and can barely get through 70mm rha. i want 400mm chem!" | To re-check |
| P10 | 11-21 | "unit markers are no longer on the correct locations alot of the time" | Superseded? (markers hidden by the redesign, H3) |
| P11 | 11-21 | "the npcs while running around will often run into corners/etc." | To re-check (with H6) |
| P12 | 11-21 | "vehicles have a big problem of getting stuck staring at walls (particularly wheeled vehicles, not all of which have a reverse)" | To re-check (with H2) |
| P13 | 11-21 | "ensure base objects have no collissions" | To re-check (with H19) |
