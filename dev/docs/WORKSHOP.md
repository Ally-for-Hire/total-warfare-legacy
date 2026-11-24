# Workshop page (draft for the owner to publish)

Before every upload: `python dev/tools/check.py --internal --gma` must end in ALL PASS. `--gma` runs the game's own
packer (gmad) on the repo; it is the only step that catches a file gmad's whitelist refuses (2026-11-23: the new
`LICENSE` file failed the build until addon.json ignored it). The package it builds holds 90 files: 88 Lua, the menu
icon and the English text file. `python dev/tools/package.py` builds the drop-in folder and zip in dist/.

Copy the block below into the Workshop description (Steam's BBCode). The owner uploads and publishes; nothing here is
sent anywhere. Numbers come from dev/docs/BENCH.md (measured in the owner's own game on gm_construct, 2026-11-20); update
them there first, then here. Still to add before publishing: the trailer link, 6 captioned screenshots, and the
required-items links on the Workshop page itself. Licence: MIT (owner, 2026-11-23; LICENSE, NOTICE.md); say so on the page.

```
[h1]PB NPC Bases: armies of ACF tanks that fight each other, and you[/h1]

Press one button and a war starts on your map: two or more armies, each with a base, real ACF-3 vehicles (the public
dupes that ship with ACF), infantry squads and capture zones. Every vehicle is driven and aimed by PB through ACF's
All-In-One controller: it plans routes, takes cover hull-down, overwatches its friends, pulls its artillery back to
fire support, sends a light tank to scout, and goes in as a wedge. Nobody shoots you until you shoot them.

[h2]Getting started[/h2]
[list]
[*]Hold [b]C[/b] and click [b]PB Command[/b] (or right-click a PB base or zone).
[*]Press [b]Start war[/b]. PB picks the ground, names, colours, vehicles and zones.
[*]Join a side with one click, or just watch. Anything that stops the war appears as one sentence with a fix button.
[/list]

[h2]What you get[/h2]
[list]
[*]Generals that plan: they mass before they attack, keep a reserve, fall back when losing, defend what they hold,
and stop throwing waves at an objective they cannot take.
[*]Vehicles that fight like vehicles: hull-down holds, bounding overwatch, smoke and relocate when hit from cover,
artillery in fire support, scouting light tanks, assault wedges.
[*]Infantry that screens the armour in streets and woods and carries ACF anti-tank launchers.
[*]A HUD you can switch on: zones, unit markers with what each vehicle is doing, a scoreboard, a kill feed,
a countdown while an army is hostile to you. Colour-blind palette, size slider, translatable text.
[*]Hand your own ACF vehicle to the AI, ask for an escort, ping an objective.
[*]Bases and zones saved per map.
[/list]

[h2]How it stays fast[/h2]
Measured in a real game (gm_construct, 12 PB vehicles fighting, other addons loaded):
[list]
[*]PB's own work: about [b]0.05 ms per server tick[/b] once the armies are out (about 4 microseconds per vehicle).
[*]Vehicles far from every player steer and aim less often; parked ones go dormant; one spatial grid answers
every "who is near" question; a load governor fields fewer units while the server lags.
[*]Vehicles are built over many ticks, not at once. Single ACF parts can still take 30-60 ms to create (that work is
inside ACF), so a build can show the odd short hitch.
[*]PB garbage in steady play: about 26 KB per second.
[/list]

[h2]Requirements[/h2]
[list]
[*]ACF-3 (with the All-In-One controller) and what it needs (Wiremod, CFW).
[*]Primitive and prop2mesh (parts of the bundled vehicles).
[*]Recommended: ACF-3-SWEPs for infantry anti-tank launchers (without it the HL2 RPG is used).
[*]Advanced Duplicator 2 is not needed.
[/list]

[h2]Server owners[/h2]
[list]
[*]Default limits are low on purpose ([b]pb_max_units 4[/b]); raise them in PB Command > Tuning.
[*]Non-admins cannot toolgun, physgun, unfreeze or edit PB's vehicles, soldiers, bases or zones.
[*]Every setting and command is listed in dev/docs/REFERENCE.md in the addon folder.
[*][b]pb_debug[/b] in the server console shows PB's status on one screen.
[/list]

[h2]FAQ[/h2]
[b]The vehicles do not move.[/b] Open the PB Menu: if the map has no navigation mesh, PB builds its own driving grid
and says so. Look at a vehicle and run pb_debug_unit look for the reason in one sentence.
[b]They shoot me.[/b] Only after you attack their side; the HUD shows how long they stay hostile.
[b]My server lags.[/b] Check pb_debug_perf: it lists PB's slow ticks and what ran in them. PB is usually a small
share of a server's tick next to physics and other addons.
```
