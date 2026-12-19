# Release readiness

Where the release stands and what is left, in the order to do it. Update this page when an item closes; the audit record
is SECURITY.md, the page text is WORKSHOP.md, the tools are LIVE.md.

## Status (2026-11-24)

| Area | State |
| --- | --- |
| Tick ceiling | Every war run prints `tw_ceiling`: no tick TW caused may exceed 100 ms once play can have begun (T >= 5 s); the limit is LIVE.md's hitch line. `swarm.py` exits non-zero when it fails. Lua GC pauses land inside whatever TW code is running and count against it. |
| Offline gate | `python dev/tools/check.py --internal --gma` ends in ALL PASS (unit suite, net smoke, headless war, regression guard, static name cross-checks, Workshop package build). |
| Package | Workshop package: 115 files, 1.5 MB (2026-12-01). `dist/` rebuilt by `python dev/tools/package.py`. |
| Clean install | Passed 2026-12-01 (STATE 741): the packaged folder alone, empty data, on a fresh instance boots without TW errors and `tw_war_start battle` starts a Resistance vs Combine Overwatch war (21 fielded in 60 s). Repeat before upload: `gmod_server.py create twclean --legacy ACF-3 wire starfallex --workshop <the pb profile's Workshop ids>` (no `--profile pb`: it shares saved data), copy `dist/<folder name>` into the instance's addons, `start twclean --map gm_flatgrass`, `join twclean`, start a war, read the log. |
| Scope and safety audit | Thirteen passes recorded in SECURITY.md; every finding fixed and tested offline. Nothing open offline. |
| Licence | MIT (`LICENSE`). ACF-3's MIT notice and AdvDupe2's Apache 2.0 text ship in `lua/pb/licenses.lua`; credits in `NOTICE.md`. |
| Headless servers | Wars run on dedicated servers across the installed Workshop maps (`dev/tools/swarm.py --maps`, `dev/tools/map_report.py`; STATE 447-452): 140 of the 146 indexed maps run (tag `all`): 135 start a war, place zones and field armies sized to the map (750 u to 32 000 u of open ground, war scale 0.25 to 3.0). The 5 that do not are map load failures, not PB: `gm_mountainside` and `rp_riverden_v1a` stop the server while loading; `rp_coutances`, `rp_southside` and `rp_southside_day` are not found. Open (STATE 455-460): vehicles wedge in tight town streets (`gm_northbury`, `gm_yanov`, gm_bigcity), `gm_hinamizawa` routes vehicles into a riverbed, `md_ironsky_a6` has no zones, and several small infantry-only maps show no contact in a 150 s run. Valley and woods were not run. |
| In-game verification | **Not done with a real client.** The headless sweeps cover start, navigation, zones, fielding, firing and capture; nothing a player sees or clicks (HUD, menu, war map, the features of section 2) has been checked since 2026-11-22. |

The last row is the release blocker. Everything below it exists to close it.

## Before upload

First: every line of [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) (what the owner has caught by hand) passes.

1. Run the live checklist below and fix what it finds.
2. Measure the performance floor (66 tick, 60 fps, prop2mesh rendering on) in a full war on a small and a large map; put the numbers in BENCH.md and the Workshop text.
3. Confirm the Workshop names and links of the required items (ACF-3, Wiremod, Primitive, prop2mesh, Tank Track Tool). "Tank Track Tool" was named here from the class `sent_tanktracks_auto` and is unconfirmed.
4. Confirm which ACF-3 the Workshop serves has the All-In-One controller (`acf_controller`). PB was built against the 2026 `dev` branch layout; without the controller PB refuses to start a war and says why.
5. Decide the copyright line in `LICENSE` (it reads "PB NPC Bases contributors").
6. Screenshots, trailer link, and the Workshop page text (WORKSHOP.md).
7. Re-run the gate with `--gma`, rebuild `dist/`, upload: `python dev/tools/publish.py --upload` (dry run without the flag; the first upload creates the item and saves its id to `dev/workshop/workshop_id.txt`, later ones need `--changes "..."`). Replace the placeholder icon `dev/workshop/icon.jpg` (512x512 JPEG) with a real screenshot first.

## Live checklist

Ordered so the first session finds the most. Tools: `python dev/tools/live.py` (LIVE.md); the dev smoke script
`lua/pb/dev/smoke_features.lua` (needs `pb_dev 1`) steps through most of section 2 by itself and writes
`data/pb_live/features.json`.

### 1. A war works at all (singleplayer, small map)

- [ ] The addon loads with no Lua error; `pb_status` answers.
- [ ] Hold C, PB Command, Start war: two bases, zones, vehicles spawn complete (hull, shell, tracks), drive, fight, capture.
- [ ] Vehicles take damage from the player and from each other (the ACF impact patch) and die.
- [ ] Infantry spawn, fight, fire the guided missile at armour; their corpses vanish after 8 s and never pile past 6.
- [ ] End war removes the war's bases, zones, cover and crates. Start again works.
- [ ] Map change and return: persistent bases and manual zones come back; the campaign day counts.

### 2. Features never run in the game (STATE 352-405)

- [ ] Battle cam (`pb_battlecam`; opt-in while dead).
- [ ] Physical fire support and smoke: `pb_strike he|smoke`, infantry smoke and frag grenades.
- [ ] Enlist (`pb_enlist`, 10 s cooldown), the design's kill record, AI insert and recall.
- [ ] Minefields, known fields, sappers, shootable mines, player mines (`pb_mine`) and mine credit.
- [ ] Bail-out, veteran crews coming home, salvage and the salvage detour, field repair.
- [ ] Escort and wingman requests, escort riders, forward observers, spotting (`pb_spot`, middle mouse).
- [ ] Medics, squad resupply, squad merge, veteran squads and their HUD marker.
- [ ] Officers and captured orders, launcher pickup, surrender and prisoners (player and AI captors).
- [ ] Satchel charges, tear-off, `pb_satchel`.
- [ ] Supply drops, forts, contracts, kill streak and free strike, career titles (chat titles are opt-in: `pb_chat_titles`).
- [ ] War map: mines, wrecks, right-click orders. Field tips appear one at a time.
- [ ] Arsenal: doctrine generals field "(raider mk1)"-style designs; each side row shows its arsenal line (mark, armour per facing, last change); after 6 losses of one doctrine an "... engineers thickened the ... armour" event appears and the mark goes up.

### 3. Changes from the audit (STATE 419-438)

- [ ] Killing your own side or an ally gives no career score or streak.
- [ ] Menu: lists do not rebuild under the cursor; switching areas mid-war shows current data in each.
- [ ] `pb_compat_patches 0`, wait 15 s, then 1: the five patches come off and go back (console lines; vehicles take damage again).
- [ ] With Nadmod (or another prop protection) installed: vehicles spawn complete and are world-owned.
- [ ] Paste a dupe holding a `pb_base`, as admin and as a plain player, with AdvDupe2 and with the sandbox duplicator: only the admin gets a base.
- [ ] With `pb_menu_admin_only 0`, a plain player can edit armies and war rules, not performance, debug or maintenance settings.
- [ ] `pb_hud 0`: no war news in chat; your own action messages still show.
- [ ] `pb_dev 1` at boot loads the dev tools (profiler, `pb_debug_timescale`); without it they do not exist.

### 4. Missing dependencies (a second, bare server)

- [ ] No ACF-3: PB loads without errors; Start war refuses with the ACF-3 sentence; the Alerts list shows it with the link.
- [ ] ACF-3 without `acf_controller`, or whose controller lacks a method PB needs (NC.CONTROLLER_METHODS): Start war refuses with the controller sentence.
- [ ] No Primitive (or no prop2mesh): a war starts, and the Alerts list names the missing classes and their addons; the console is not flooded.
- [ ] No AdvDupe2: wars work; Systems shows it as optional; `pb_enlist` says it needs AdvDupe2.

### 5. Multiplayer (two or more real clients, dedicated server)

- [ ] Both clients see the HUD, zones, markers; joining sides; side chat lines reach the right players.
- [ ] A plain player cannot open admin-only actions; `pb_live_focus` is not reported by dedicated-server clients.
- [ ] One client alt-tabbed does not change the lag governor.

### 6. Performance

- [ ] 10-second windows (not 60): server tick and client frame in a full war, small map and large map (gm_bigcity, an EMP map).
- [ ] Menu open during a war: no hitch each second.
- [ ] Missile-heavy fight: no hitch on launch.
