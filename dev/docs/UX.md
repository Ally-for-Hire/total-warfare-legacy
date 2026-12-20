# Player experience: menu, HUD, errors, network (owner directive: out-intuit the player)

> **Superseded for the menu (0.6.0).** The menu is now one War page (`lua/tw/cl_menu_war.lua`: presets, AI skill, settings)
> under Tools > Construction > Total Warfare Menu; the pages described below were removed. See CHANGELOG 0.6.0. The rule in
> section 1 still holds.

Status: written 2026-11-19 on branch `ws/client`. **No game client has ever connected.** Everything below that touches the
client realm (menu layout, HUD drawing) is verified only by Lua syntax, the regression guard and API checks against the
installed GMod Lua source; the server side is covered by headless tests and one dedicated-server load check. The checklist at
the end is how the owner closes that gap in five minutes.

## 1. The rule

The player never decides something the server can infer. Count decisions removed, not features added.

| Before | Now |
| --- | --- |
| Aim at ground, press "Spawn new base", repeat, set names, colours, alliance numbers, difficulty | One button, **Start war**. The server picks two flat, dry, clear spots equidistant from the centre of the largest open area at the aimed height, on an axis it chooses (varied from war to war), names and colours from the free palette slot, difficulty adapts |
| Choose a side by clicking a base then a button | **Fight for the side that needs help** (weakest side by vehicles, supply, territory), or one Join button per side |
| Difficulty slider per base | None on the first screen. `PB.NetCheck.AdaptDifficulty` (sv_war.lua `war_director`, every 30 s) eases a side that stays far ahead and sharpens one far behind, within Regular..Ace, two readings in a row and a 90 s cooldown. The Advanced Bases tab can turn it off per base |
| Read the console for why nothing spawns | The menu lists every problem as one sentence, with a button where a fix exists |
| Know a command | None: hold C, click **PB Command**, or right-click a PB base (also `pb_menu [area]`, Spawnmenu > Utilities). The `!pb` chat command is retired. The server also tells every player once, 12 s after joining, that a war is running and how to join |
| Wonder who is shooting at you | Nothing tells you (owner, 2026-11-21: a faction's decisions are its own; the full-screen hunted warning is gone). Faction intel (`pb_hud_intel`, opt-in) shows the generals' banter and which factions treat you as an enemy |

PB Command (2026-11-20 redesign) is one dark instrument-panel window (`lua/pb/cl_style.lua`: palette, PBLux Derma skin,
cards, toggles, telemetry read-outs) with a rail of six areas: **Command** (this first screen), **Forces** (bases),
**Garage** (vehicle library), **War map** (the war from above: territory under a lettered region grid, regions to push for or leave; area key `battlefield`), **Tuning** (every setting in labelled cards: War rules, Production,
Battlefield, Infantry, Performance with the opt-in shortcuts, HUD and sound, Your vehicle, Maintenance) and **Systems**
(cost and dependency read-outs). The header carries live telemetry (AI cost, vehicles, infantry, regions); the footer the
alert count and access level. Nothing outside Command is ever required.

## 2. First screen (`lua/pb/cl_menu.lua`)

Top to bottom: headline ("NO WAR YET" / "RED LIONS VS BLUE WOLVES"), one sentence about what happens to *me*
("You are on nobody's side. Join a side to fight, or just watch.", "You are fighting for X"), the big
button; below it the Sides card (one row per side: colour, vehicles bar, supply, regions held, kills, a Join button) and on the
right the Alerts card (each problem with its fix) and War controls (Add another side, End the war, War HUD).

The big button is one of: *Start war* (admin, fewer than two sides), *Waiting for an admin to start the war*
(disabled, non-admin), *Fight for the side that needs help*, *Leave X*. Admin-only buttons are hidden for non-admins, not
greyed out. *End the war* asks for confirmation (it removes every army).

### Server flow for "Start war" (`lua/pb/sv_war.lua`, ground in `sv_war_place.lua`, decisions in `sv_netcheck.lua`)

1. Admin gate (`PB.CanEdit`) and rate limit (cost 8, 4 s cooldown per player, 12 tokens/s with burst 30).
2. Navigation not ready: remember the request, start the navigation build, tell the player; the war starts by itself on
   `PB_NavReady` (90 s timeout, then it starts with ring placement).
3. Candidates: open-sky nav nodes of the largest connected piece within 1500 u of the height the player aims at (owner,
   STATE 202: maps with separate areas at very different heights), else of the largest open piece anywhere; strided to
   about 700. Wanted points: two points opposite each other around the middle of that area (`NC.WarCenter`) on the axis
   `NC.WarAxis` picks (12 axes scored by ground near both ends and equal distance from the centre; a random one of the
   near-best, so wars vary; the aim's direction plays no part), spaced by most of the area (`WarSeparation`: 75 % of its extent, 3500 u minimum, at most
   85 %). Map-wide by design (owner, STATE 185): the cap at 8000 u kept a war on bigcity inside one district.
4. `PickSpots` takes the nearest candidate to each wanted point that keeps its distance from existing bases, stays in the
   same connected piece as the first pick, and passes the ground check (down-trace, slope, no water, no sky, clear hull).
   At most 60 ground checks per point; spacing relaxes by half before giving up. Failure message: "There is no clear, flat
   ground big enough for another army near here. Try again from a more open part of the map."
5. Bases are created and their safe radius shrinks on small maps (`ExclusionFor`); the territory is laid over the
   navigation and each side is given the ground around its base.
6. A server-wide notice says who is at war and that nobody shoots a player who has not attacked them.

Caps: 8 armies (palette size). Add-another-side places the new base on the far side of the existing ones.

## 3. Problems and fix buttons

`NC.Diagnose(facts)` is a pure function (tested). `War.Facts()` gathers the facts at most once a second. The list is sent in
the per-player `Mine` snapshot section; the client sends only a problem *id*, never a function name, and the server runs the
fix only if that problem exists right now.

| Id | Sentence (shortened) | Button |
| --- | --- | --- |
| paused | PB is paused | Resume |
| no_vehicle_mod | ACF-3 is not installed | Copy ACF-3 link |
| old_vehicle_mod | This ACF-3 has no All-In-One controller, so PB's vehicles cannot drive | Copy ACF-3 link |
| missing_parts | Vehicles are being built without some of their parts, because this server cannot make: class (addon), ... | (none: install the addons) |
| no_vehicles | No vehicles available | Reload ACF's vehicles |
| nav_building | Preparing the map | none (information) |
| nav_missing | Navigation is not ready | Build it now |
| nav_grid | No navigation mesh, PB built its own grid; works, a real navmesh is smarter | Generate a navmesh (only when the admin is alone; the engine freezes for minutes; PB never sets `sv_cheats`) |
| no_sweps | The ACF weapon pack is not installed, so infantry use the built-in HL2 RPG fallback | Copy SWEP pack link |
| one_base | Only one army exists, so nothing will fight | Add an enemy army |
| spawn_N | A base could not build a vehicle + plain reason (`NC.Humanize`) | Try again |

Severity 3 blocks the war, 2 hurts it, 1 is information. Severity 2+ problems are also announced once in chat to admins
(with where to open PB Command). Non-admins see the same sentences with "Ask an admin to fix it." instead of a button. Raw errors that reach the
UI go through `NC.Humanize` (known causes become instructions; unknown ones are shortened and prefixed "Something went wrong").

## 4. HUD (`lua/pb/cl_hud.lua`, `lua/entities/pb_base/cl_init.lua`)

Scoreboard (supply, income per minute, vehicles, share of the map, regions held, kills, losses, current plan per army),
one square per region shown (the up to eight nearest within 9000 u, and any region under assault) in its holder's colour
with a flashing outline while another side holds part of it and a bar for the strongest challenger's share, world rings
and region markers (the assaulted one framed orange), unit markers with class and current order ("MBT - Capturing Bravo"), kill feed (merged: thirty identical kills are
one line with a count), faction intel (banter feed and enemy countdown). Cvars (client, saved): `pb_hud`, `pb_hud_units`, `pb_hud_scores`, `pb_hud_feed`, `pb_hud_rings`, `pb_hud_intel`.

**Default is minimal:** only region markers (`pb_hud 1`, every other part 0). The war is meant
to be felt around the player, not read off the screen; the parts are opt-in in PB menu > Settings. PB runs in the background:
a PB soldier's death never reaches GMod's own kill feed (sv_factions `OnNPCKilled` hook `PB_QuietDeath` hands it to PB's
`PB_NPCKilled` listeners and stops the gamemode's handler; the NextBot soldier raises `PB_NPCKilled` directly). The PB
feed is opt-in and draws top left, below the scoreboard when that is shown. The server sends unit markers and the feed
only to players who show them.

Cost rules: text and colours are built when data arrives (1 Hz markers, 2 Hz feed) or on a 0.5 s refresh, never per frame.
Per frame only numbers go to `surface.*`. Remaining per-frame allocation is the engine's own: `ToScreen()` tables (capped at
48 markers plus the regions shown) and `EyePos()`. Culling: markers beyond 14000 u are skipped, labels
only for the 14 nearest within 5000 u, region text within 6000 u, base 3D2D text within 3000 u and rebuilt twice a second.

## 5. Network protocol and limits (`sv_net.lua`, `sv_netcheck.lua`)

| Message | Direction | Rate | Bound |
| --- | --- | --- | --- |
| `pb_cmd` | client to server | token bucket 12/s burst 30 per player, per-command cost and cooldown (`NC.CmdSpec`) | whole message <= 8264 bytes, compressed payload <= 8192, decompressed <= 32768, decoded table depth <= 4, <= 400 nodes, strings <= 512; unknown or over-long command names dropped silently |
| `pb_state` | server to client | 1 Hz while the menu is open (subscription lapses after 5 s without a ping) | only sections whose CRC changed (`Live`, `Bases`, `Regions`, `Vehicles`, `Mine`); vehicles section at most every 2 s; compressed <= 60000 bytes |
| `pb_units` | server to client | 1 Hz, only players with `pb_hud 1` | <= 96 vehicles + 24 squads, 8 armies, 15 distinct order words, positions quantised to 16 bits |
| `pb_feed` | server to client | 2 Hz, only when something happened | <= 16 merged entries per flush |
| `pb_note` | server to client | event | text <= 400 chars |

Every command is refused unless it has a row in `NC.CmdSpec` (a test fails if `sv_net.lua` gains a handler without a row or
the table keeps a dead row). Only `sub` and `base_join` are open to all players; everything else needs `PB.CanEdit`. Handlers
run under `pcall`; a thrown error becomes "That did not work. The server console has the details." Client-supplied base
configs go through `NC.CleanConfig` (whitelist, clamps, NaN and infinity rejected, roster capped at 64 ids), console
variables through `NC.CvarValue` (convar's own min/max; the only string convar, `nav_source`, is whitelisted), file paths for
adding a vehicle are checked for `..`, drive letters, absolute paths and extension.

## 6. Tests

`luajit dev/tests/run_tests.lua` (section "Net validation, rate limits, placement, diagnosis, auto difficulty") covers: scalar
sanitising, string truncation without cutting UTF-8, decoded-table bounds, the rate gate (burst, refill, cooldown, flood of
1000 commands in one second, clock going backwards), config and cvar cleaning, command table completeness, placement
(opposite sides, connected-piece rule, bounded ground checks, relaxed spacing on tiny maps), auto difficulty (two readings,
cooldown, bounds, alternating signal), every problem sentence and its fix, error humanising, feed merging and bounds.

`luajit dev/tests/net_smoke.lua` loads the real `sv_net.lua`, `cl_hud.lua` and `cl_menu.lua` against mocks. `net` is strict: each
client Read must match the server Write in kind and bit width, and every UInt write must fit its width (this caught a 3-bit
hunt counter that could not hold 8 armies). It also feeds the command receiver oversized, unknown, flooding, deeply nested,
wrong-rank and path-traversal packets, checks a throwing handler is contained, and runs the menu and HUD code with Derma and
`surface` replaced by catch-all proxies, so nil globals and bad state shapes surface. It cannot show layout or pixels.

## 7. What is not verified

- Client realm: the menu layout, fonts, HUD pixels, and the net receive code on the client have never run in a game client.
- `util.Decompress(data, maxSize)`, `Vector:SetUnpacked`, `MAX_EDICT_BITS`, `DFrame:SetMinWidth`, `DLabel:SetAutoStretchVertical`,
  `DCheckBoxLabel:SetConVar` were checked against the installed GMod Lua (`lua/includes`, `lua/vgui`) or the project wiki; none
  were executed on a client.
- Placement quality on real maps (ground check on `gm_construct` slopes, preset spawn pairs for `gm_emp_*`, which are not
  installed here) is checked by the dedicated-server load check only as far as the server accepts the code, not by watching
  a war start.
- "Hunted by X" uses the units' current target and an optional general flag `PBState.HuntTarget` that nothing sets yet.

## 8. Owner checklist: first real client connection (5 minutes)

Before you start: the dedicated server (or your listen server) is running with this addon and no `[PB]` error is in its
console. Start the game yourself; automation never does.

1. (30 s) Join. Open the client console (`~`). **Expect:** no red `[PB]` or `pb_` Lua errors. If any: copy the first three
   lines, they are the whole bug report. Also look at `garrysmod/clientside_errors.txt`.
2. (15 s) Hold C and click **PB Command**. **Expect:** a dark window with PB COMMAND top left, six areas on the left
   rail, a headline and a big button. If it does not open, run `pb_menu` in the console and note which worked.
3. (30 s) Press **Start war** (you need to be admin, or in single player). **Expect:** chat message "Getting the map
   ready..." or "War started: A vs B", two bases appear far apart on open ground, their names and colours differ, and the
   war map shows each side's ground around its base within a few seconds. **Report:** whether a base landed somewhere silly (inside a wall, in water, on a slope).
4. (30 s) Look at the menu: sides list shows both armies with vehicles, supply, regions; the problem list is either empty or
   each line has a button. If you see "HL2 RPG fallback" or "navigation grid" that is information, not a fault.
   Press any fix button once. **Expect:** a chat message in green or red, and the line disappears or changes.
5. (30 s) Close the menu. **Expect on screen:** scoreboard top left with two rows and a row of region squares, region markers
   with their names ("C2") and distance, small squares over vehicles with a label like "MBT - Capturing Bravo", kill lines top right
   when something dies. **Report:** anything overlapping, unreadable, or flickering.
6. (60 s) Shoot an enemy vehicle until its side turns on you. **Expect:** no warning on screen (with Faction intel on,
   the enemy countdown top right). Its units come after you. Hold C, open **PB Command**, press **Fight for the
   side that needs help**. **Expect:** the units stop treating you as a target (chat confirms which side you are on).
7. (30 s) Click each area on the rail once (Forces, Garage, Battlefield, Tuning, Systems). **Expect:** no console
   errors. Turn the HUD off with the War HUD switch (Command > War controls), confirm everything disappears, turn it back
   on. Right-click a base in the C menu: **PB Command** opens Forces with that base selected.
8. (30 s) Press **End the war**, confirm. **Expect:** all armies and vehicles vanish; the headline reads "No war yet."
9. (frame rate) With the war running and the HUD on, open `cl_showfps 1` or `net_graph 1` and compare against HUD off. Note both
   numbers; a drop of more than a few fps is a bug to report.

A pass is: steps 1 to 9 with no console error and nothing you had to think about. A "thought about it" moment (any step
where you wondered what to press next) is itself a finding: write it down, it becomes a change to this screen.
