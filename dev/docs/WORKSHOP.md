# Workshop page (draft for the owner to publish)

Before every upload: `python dev/tools/check.py --gma` must end in ALL PASS (`--gma` runs the game's own
packer, the only step that catches a file gmad's whitelist refuses), and the clean-install check in RELEASE.md must pass
on the packaged folder. `python dev/tools/package.py` builds the drop-in folder and zip in dist/ (115 files, 1.5 MB on
2026-12-01).

Upload: `python dev/tools/publish.py --upload` (gmad then gmpublish, icon `dev/workshop/icon.jpg`; dry run without the flag). Copy the block below into the Workshop description (Steam's BBCode). The owner uploads and publishes; nothing here is
sent anywhere. The page was rewritten for Total Warfare on 2026-12-01 (STATE 743) and checked against the code: every
command and menu label it names exists (REFERENCE.md, cl_menu.lua). Still to add before publishing: the trailer link,
6 captioned screenshots, the required-items links on the Workshop page itself, and fresh performance numbers (old ones, `git show 3e302f0:dev/docs/BENCH.md`:
the vehicle numbers there are from PB NPC Bases, 2026-11-20; the infantry number below is STATE 717). "Tank Track Tool"
is named from the class `sent_tanktracks_auto`; its Workshop title is unconfirmed. Licence: MIT (LICENSE, NOTICE.md).

```
[h1]Total Warfare: faction wars on any map, fought by armies that think[/h1]

Start a war and watch it happen. Factions set up bases, field soldiers and vehicles, take ground sector by sector,
fortify what they hold and come for what they do not. the Combine, the Rebels and Civil Protection fight in
Half-Life 2 style with their own tactics; a Zombie Horde and an Antlion Hive swarm. Or drop one faction base on any map
and call them in to hold and expand around you. Nobody shoots you until you shoot them.

With [b]ACF-3[/b] installed the war gets real armour: the public vehicles that ship with ACF, driven and aimed through
ACF's All-In-One controller, dealing and taking real ACF damage. Fight them on foot or in your own ACF vehicle.

[h2]Getting started[/h2]
[list]
[*]Hold [b]C[/b], open [b]Utilities > TW NPC Bases > TW Command[/b] (or right-click a TW base; console [b]tw_menu[/b]).
[*]Press [b]Start war[/b]. TW picks the spots, factions, colours and vehicles and lays out the territory.
[*]Join the side that needs help with one click, or just watch. Anything that stops the war shows up as one sentence
with a fix button.
[/list]

[h2]What you get[/h2]
[list]
[*]Supply has to walk home: a forward post's goods are carried to the HQ by one of its soldiers with a crate on his back.
Kill him and your side takes half. The same stock rearms and repairs your side's vehicles at the post, so a starved front runs dry. Raiders that have seen a runner come back to lie in wait on his route.
[*]Every Half-Life 2 faction fields its own procedurally designed armour: Combine slate firepower tanks, Civil Protection
protected carriers and howitzers, crude Rebel builds in rust.
[*]With ACF installed, two mechanized clans join: OPFOR (Norinco Ground's many light vehicles, a blitz) and BLUFOR (the heavy
tanks of Bathroom Pass, Pack-a-Punch and Y-2), in Counter-Strike gear. Add a dupe to a pack and its clan fields it.
[*]Fly at them and they answer: a side that sees your aircraft digs SAM sites in at its posts, and their gunners launch
Stingers at you.
[*]Forward posts dig in machine-gun nests and mortar pits, and real ACF gun emplacements from your dupe library, manned by their garrison: the gun turns on what its gunner sees,
the mortar shells whatever any soldier of its side spots (and hurts tanks).
[*]Five doctrines that change the whole war: a Fortress walls in everything it holds, a Blitz grabs ground and attacks
early, Guerrillas raid, a Swarm spreads everywhere and never falls back.
[*]Generals that plan: each picks a doctrine, masses before attacking, keeps a reserve, falls back when losing and stops
throwing waves at ground it cannot take.
[*]An arsenal that evolves: each doctrine keeps a book of vehicle designs built on the bundled chassis (armour facings,
armour material, ammunition mix). Designs that die are reworked from where they were hit and what killed them.
[*]Results decide prices: every unit type keeps a ledger of what it cost and what it destroyed, and the end-of-day
debrief names the best and worst.
[*]Your vehicles in the war: give any library vehicle to any faction from the Garage ([b]Give to faction...[/b]). Your
own dupes keep their look; bundled and designed vehicles wear their faction's colour.
[*]Make your own faction on the [b]Factions[/b] page (or [b]tw_faction_make[/b]): soldiers or creatures, a doctrine, a colour
and a roster, saved as a file you can edit and share. Units from other mods in the spawn menu's NPC list can join a faction's roster.
[*]A proving ground: [b]tw_trial[/b] fights two infantry kinds or two vehicles (or one against the other), sides
swapped each round, and ranks them.
[*]Watch it: [b]tw_watch[/b] is a free camera nobody shoots at; [b]tw_watch next[/b] follows the biggest fight, then the next.
[*]Big wars stay cheap: units far from every player fight as light markers that move at real speed along the map's
paths, and become real again when you come near.
[/list]

[h2]How it stays fast[/h2]
[list]
[*]300 soldiers held 66 ticks per second on gm_flatgrass (dedicated server).
[*]Behaviour is held until something changes: only changes are computed and sent to players.
[*]Vehicles are built over many ticks, not at once. Single ACF parts can still take 30-60 ms to create (that work is
inside ACF), so a vehicle arriving can show the odd short hitch.
[/list]

[h2]Requirements[/h2]
[list]
[*]None for soldier and creature wars.
[*]For vehicles: ACF-3 with the All-In-One controller, and what it needs (Wiremod, CFW). Primitive, prop2mesh and Tank
Track Tool: ACF's bundled vehicles are built from their parts; a part the server cannot make is skipped and the alert
list names it.
[*]Optional: ACF-3-SWEPs gives infantry ACF launchers (without it they fire TW's own guided missile).
[*]Optional: Advanced Duplicator 2, only for "Enlist my design". Wars do not need it.
[/list]

[h2]What it touches[/h2]
TW sends nothing off your server and runs no code from strings. To make owner-less AI vehicles work it replaces a few
functions of ACF and prop protection, each only as far as its own vehicles need, all restored on shutdown;
[b]tw_compat_patches 0[/b] removes them. It writes only its own data folders. Licence: MIT.

[h2]Server owners[/h2]
[list]
[*]Default limits are low on purpose ([b]tw_max_units 4[/b] vehicles); raise them in TW Command's settings.
[*]Non-admins cannot toolgun, physgun, unfreeze or edit TW's vehicles, soldiers, bases or zones.
[*]With [b]tw_menu_admin_only 0[/b] players may manage armies and war rules; performance, debug and maintenance
settings always need an admin.
[*]Every setting has help text: type [b]find tw_[/b] in the console.
[*][b]tw_debug[/b] (server console or superadmin) shows TW's status on one screen.
[/list]

[h2]FAQ[/h2]
[b]No vehicles, or they look incomplete.[/b] Open TW Command: the alert list names a missing ACF-3 or the addon a
missing part comes from. Soldier wars need neither.
[b]The vehicles do not move.[/b] If the map has no navigation mesh, TW builds its own and says so. As superadmin, look at
a vehicle and run [b]tw_debug_unit look[/b] for the reason in one sentence.
[b]They shoot me.[/b] Only after you attack their side, on foot or in a vehicle; it wears off after a few minutes.
[b]My server lags.[/b] [b]tw_debug_perf[/b] lists TW's slow ticks and what ran in them.
[b]I was called PB NPC Bases.[/b] Yes: the settings moved from pb_ to tw_ and start at their defaults.
```
