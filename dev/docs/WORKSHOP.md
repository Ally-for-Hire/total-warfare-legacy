# Workshop page (draft for the owner to publish)

Before every upload `python dev/tools/check.py --gma` must end in ALL PASS (`--gma` runs the game's own packer, the only
step that catches a file its whitelist refuses), and the checklist in RELEASE.md must be done.
`python dev/tools/package.py` builds the drop-in folder and zip in `dist/` (235 files, 2.7 MB on 2026-12-25).

Upload: `python dev/tools/publish.py --upload` (gmad then gmpublish, icon `dev/workshop/icon.jpg`; dry run without the flag).
Copy the block below into the Workshop description (Steam's BBCode). Only the owner publishes. Still to add there: a trailer
link, about 6 captioned screenshots, and the required-items links. "Tank Track Tool" is named from the class
`sent_tanktracks_auto`; its Workshop title is unconfirmed. Rewritten for 0.23.0; every command and label it names exists.

```
[h1]Total Warfare Legacy: throw two armies on any map, then lead one[/h1]

Pick a side in the toolgun menu, click the ground, and its base and army arrive there. Do it again with another side and
the war is on. A side loses when its base is destroyed. Fight for one, lead its soldiers, or just watch.

[h2]Getting started[/h2]
[list]
[*]Hold [b]Q[/b], open [b]Tools > Construction > Total Warfare[/b], pick a side under [b]Throw in[/b] and click the ground.
[*]Click again somewhere else with another side.
[*]Walk up to a soldier and press [b]E[/b]: you are on his side now, and his squad follows you.
[/list]

[h2]Five sides, five ways to arrive[/h2]
[list]
[*][b]Combine[/b] march in as a column from out of sight.
[*][b]Rebels[/b] step out of the woodwork in pairs, all over the map.
[*][b]Civil Protection[/b] turn up on the enemy's flank.
[*][b]Zombies[/b] land in headcrab canisters.
[*][b]Antlions[/b] dig up out of the ground, and the holes stay open until somebody blows them up.
[/list]
That is only the usual. How a side comes, where it gets more men and what it is like (thieves, hoarders, men who never fall
back) are drawn anew each time, or picked by you. Splinter groups break off and fight their old side.

[h2]Lead them[/h2]
[list]
[*][b]E[/b] on a soldier brings his squad along. Do it with as many squads as you like. E on a man who follows makes his squad hold.
[*][b]Middle mouse[/b] sends everyone you lead: at an enemy, or to hold a spot. At your own feet it calls them back.
[*]They take cover around you, shoot whoever shoots you, and ride on your vehicle.
[*]Die, and you come back beside them. It costs your side one man.
[*]It works on zombies and antlions too.
[*][b]Dressed like you[/b] puts a whole army in the player model you are wearing.
[/list]

[h2]Soldiers that think[/h2]
[list]
[*]A squad acts on what it has seen and heard, not on where you really are. It weighs what an order is worth against what it will cost.
[*]Generals mass before an attack, keep a reserve, and stop throwing men at ground they cannot take.
[*]In longer wars they dig in: walls, machine-gun nests, mortar pits, and missile sites once they have seen your aircraft.
[*]Choose how long a side lasts: quick (a few minutes), long, or endless.
[/list]

[h2]With ACF-3[/h2]
The sides also field the public vehicles that ship with ACF, exactly as their builders made them, with real ACF armour, crews
and ballistics. Two mechanized sides join: OPFOR and BLUFOR. Fight them in your own ACF vehicle or with satchel charges.

[h2]It stays out of your way[/h2]
[list]
[*]Until you place the first base it does nothing at all.
[*]No HUD, no chat messages, no floating text. Kills show in the game's own kill feed.
[*]Nobody shoots you until you hurt their side.
[*]The first base of a side loads its models, which can stutter for a moment, longest with many addons installed. The tool says so beforehand.
[/list]

[h2]Requirements[/h2]
[list]
[*]None for wars between soldiers and creatures.
[*]For vehicles: ACF-3 with the All-In-One controller, and what it needs (Wiremod, CFW). Its bundled vehicles are built from
Primitive, prop2mesh and Tank Track Tool parts; a part the server cannot make is skipped and the alert list names it.
[*]Optional: ACF-3-SWEPs gives infantry ACF launchers. Advanced Duplicator 2 is needed only for [b]tw_enlist[/b], which lets your
side build copies of your own vehicle.
[/list]

[h2]Server owners[/h2]
[list]
[*]Only admins can place bases by default ([b]tw_menu_admin_only[/b]). Everybody can join a side and lead soldiers.
[*]Players cannot toolgun, physgun or edit an army's vehicles, soldiers or bases.
[*]Limits are low on purpose ([b]tw_max_units 4[/b] vehicles). Every setting has help text: type [b]find tw_[/b] in the console.
[*][b]tw_enabled 0[/b] removes everything and switches it off.
[*]It sends nothing off your server and runs no code from strings. To make AI vehicles without an owner work it replaces five
functions of ACF and prop protection, only as far as its own vehicles need; [b]tw_compat_patches 0[/b] removes them.
[/list]

[h2]FAQ[/h2]
[b]No vehicles, or they look incomplete.[/b] The Total Warfare tool lists what is missing under Alerts.
[b]A vehicle does not move.[/b] As superadmin, look at it and run [b]tw_debug_unit look[/b]: it gives the reason in one sentence.
[b]They shoot me.[/b] You hurt their side. It wears off after a few minutes.
[b]My server lags.[/b] [b]tw_debug_perf[/b] lists the slow ticks and what ran in them.

MIT licence. Source: github.com/Ally-for-Hire/total-warfare-legacy
```
