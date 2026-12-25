# Changelog

## 0.23.2 (2026-12-25)

Played in the game from start to finish. What that found:

- **The squad you lead keeps up.** Soldiers with an enemy in sight stood and planned while you walked off. A squad that has
  fallen behind now comes along first, shooting as it goes, and picks its own ground again once it has caught up.
- **Your own men no longer block doors.** Walk into a soldier of your side and he lets you through. Bullets still hit him.
- Winners cheer again: the save that runs when a base falls kept the others from hearing of it. The same mistake at map
  change could keep other addons from saving.
- A side alone on the map no longer gains men while it waits, so the next side meets the army it should.
- Zombies and antlions are loaded ahead like everyone else; an error stopped it halfway.
- Rebels call out an enemy once per fight instead of at every new sighting.

## 0.23.1 (2026-12-25)

- A dead man keeps the shirt he wore: dyed player models turned grey-blue the moment they fell.
- Two hints pointed at a menu entry that is gone; they now say to press E on a soldier, or name the tool.

## 0.23.0 (2026-12-25)

- **Dressed like you** (a box under Throw in): the men of the side you bring in wear the player model you have on, any
  installed one, and their shirts the side's colour. They stay Combine, Rebels or Civil Protection in everything else;
  creatures keep their bodies. A saved base remembers it.

## 0.22.2 (2026-12-25)

- When a base goes up, the enemies who have nobody left to shoot at shout and fire into the air.
- A side that has won stands at full strength again, so whoever comes next meets a full army instead of the few men the
  last war left.
- The check no longer fails by bad luck in about 7 of 100 runs: one test drew too few armies to see every kind.

## 0.22.1 (2026-12-25)

- A soldier you kill shows in the game's own kill feed, by the name the game has for him ("Combine Soldier", "Fast
  Zombie"), and other addons hear of it like of any NPC's death: hit sounds, kill counters, money. Soldiers killing each
  other stay out of the feed, as before.

## 0.22.0 (2026-12-25)

- Die on a side and you come back beside the soldiers you lead, or at your base if you lead none. It takes one of your
  side's men; with none left the map decides where you come back. `tw_respawn 0` turns it off.

## 0.21.1 (2026-12-25)

- With `tw_base_health 0`, sides raise more men, split and end their hoarding again: the setting had switched all of it off.
- Loading a sandbox save no longer leaves bases without squads for as long as the old session had run, nor cover, mines,
  crates and burrow holes that belong to nobody.
- `tw_enabled 0` also removes burrow holes and the supply crate, and the tool says that the mod is switched off instead of
  placing a base that does nothing.
- Players who are not admins can join a side with the tool's right click. Only admins can press the fix buttons, one of
  which removes other players' props.
- Turning off "Fight other NPCs and NextBots" also counts for those already on the map.
- What a side knew of its enemies goes with its base, and so do the sight blocks of walls that are gone.

## 0.21.0 (2026-12-25)

- Press E on a soldier: you fight for his side and his squad follows you, any number of squads. E on a man who follows
  makes his squad hold there, E again brings it along. He answers in his own voice.
- Middle mouse sends everyone you lead: at an enemy, to hold open ground, or back to you (`tw_order_key`, which replaces
  `tw_spot_key`; it does nothing while you lead nobody).
- Followers keep beside you and out of your line of fire, take cover around the place where you stop, shoot at whoever
  shoots you, and wait half a minute for you when you die. Losing their officer no longer sends them home.
- A squad you lead keeps up with you in sight of the enemy; it used to stay where the fight began.
- Riders get off your vehicle when they stop following you; they used to stay on it for good.

## 0.20.0 (2026-12-24)

- **Loading ends before the fighting starts.** Every war loaded some 200 building models, though settlements are off by
  default and a quick war seldom builds a rig. They now load when somebody first wants to build. Rebels wear 8 faces
  instead of 18 and their medics 3 instead of 9, because with many addons installed each face froze the game for a moment.
- **A base cannot be hurt while its own soldiers are still loading.** One placed second could lose most of its hold before
  its first defender existed.
- **Lighter soldiers.** A squad acts on its plan for two seconds before it makes the next one, and looking and planning share
  half a millisecond a tick instead of taking one each. A walking soldier still moves every tick, but aims and looks for a
  blow only when that is due.
- A truck is handed to a squad only once its model is loaded; before, the first one froze the game.

## 0.19.1 (2026-12-24)

- **Soldiers no longer turn into statues.** Since 0.14.0 a soldier on foot could freeze where he stood, never act again and
  take no damage, so a war could stall for good: two features used the same field name.
- Squads holding a place send men on errands again: an error stopped their idle life for the rest of the map.
- The check now finds both kinds of mistake: one field with two meanings, and any read of a name that no longer exists.

## 0.19.0 (2026-12-24)

- **Ordinary hits no longer hurt ACF vehicles.** Bullets, claws and HL2 guns do nothing to them again, and creatures leave
  them alone. Whether such hits count belongs to ACF, where it is proposed, so Total Warfare no longer does it itself.
- **Hordes bring more bodies against a side with vehicles**, since nothing of theirs can hurt one. Without a vehicle mod
  their numbers are as before.

## 0.18.1 (2026-12-24)

- **Models load when a base is placed, not before.** Holding the tool or opening its menu loads nothing. The first base of a
  side loads that side's models and no other's; the tool's help text and the menu say so beforehand.

## 0.18.0 (2026-12-24)

- **Nothing runs until you want a war.** A map used to load a war's models, build routes and spawn test soldiers whether or
  not you played one. Now that starts when the tool or its menu comes out, a war is started or a base stands, and only the
  sides you chose are made ready.
- **Long work is cut into small steps.** Sectors, sight cells, map size, saved wrecks, vehicle files and the vehicle lanes'
  cache each did their work in one go; they now share 2 ms a tick with the rest. The lanes' cache has a new format, so each
  map builds its lanes once more in the background.
- **Models are read in the background first.** Loading a model still stops the game for that moment, because the engine cannot
  split it, but its files are read beforehand.
- A squad ordered in a map's first moments waits for its models, and up to 30 seconds for the walking routes.

## 0.17.0 (2026-12-24)

- **Uses ACF's own handling of ordinary hits when it has it.** If the installed ACF offers it, war hits on vehicles are handed
  to ACF, which knows what single weapons fire (an RPG's or a crossbow bolt's warhead). Any other ACF gets the same hits as
  before. Nothing new is added to weapons here.
- **Total Warfare Legacy.** The project has its new name; folder, commands and saves stay as they were. The manual is in
  `GUIDE.md`, and the README introduces the project.

## 0.16.0 (2026-12-24)

- **Ordinary hits hurt ACF vehicles.** A soldier's bullet, a creature's claw or your HL2 gun used to do nothing to one. On a
  war vehicle such a hit is now a small ACF round: it is spent on the plates in its way and wounds the crew if anything is
  left. Falls, crushing and fire do not count, a side's stray rounds do not hurt its own vehicles, and builds outside the war
  are hurt only by war soldiers.
- **Creatures hunt vehicles.** Zombies and antlions could not even notice one. They go for the side where the crew is least
  covered, and leave alone what they cannot get through.
- **Even sides, with walls and vehicles.** The offline wars are fought on the ground of nine real maps, with ACF's public
  vehicles, missiles and satchel charges, and the number of men each side brings was set again by them.In quick wars every
  faction wins 46-53 %, with vehicles or without; in long ones 42-57 %. If a vehicle's guns hit far more often than
  assumed, the armies come out ahead of the creatures.

## 0.15.1 (2026-12-24)

- **Even sides.** Each side brings its own number of men, few Combine or many zombies, and whoever comes second brings what
  that enemy takes. In thousands of simulated wars (no vehicles, no walls) every side, entrance and source of men wins
  about half; long wars are a little less even than quick ones.
- **Spawn protection ends when a soldier attacks.** He could shoot for 30 seconds near his base without being hurt.
- **Grenades are grenades.** Without ACF every blast was the same huge one, whatever its charge.
- **The risen count.** A man a zombie turns is one of those the horde had still to come, not an extra one.
- **More men in proportion.** Ground, spread and the dead bring a side men by what one of them is worth. In a long war
  they run dry too, later than in a quick one.
- Civil Protection carries one pistol less and one submachine gun more.

## 0.15.0 (2026-12-24)

- **Sides are drawn, not fixed.** How a side comes, where more of its men come from and what it is like are three parts,
  each picked in the tool or left to chance: 80 different sides, whatever uniform they wear. Each side leans to its usual.
- **Men are counted.** A side brings about 40 (`tw_side_men`), weak parts bring more, and each man raised is one less.
  Squads of a thrown-in side cost no supply. A base with nobody left goes up a minute later.
- **Quick, long or endless.** A side lasts until its men run out, as long as men keep coming (more men, a tougher base), or for ever: when its base
  falls somebody else moves in.
- **Rebels go thin and wide.** They step out of corners all over the map in pairs, and the wider they are spread the more
  join them. The citizen disguise is gone.
- **Holes stay open.** Diggers leave one; any side that holds it can come up through it, and a blast shuts it.
- **No timer, no hidden help.** `tw_war_minutes`, the base that wore down by itself, and the weighting of damage and
  income are gone.

## 0.14.0 (2026-12-24)

- **A tool that throws armies in.** Tools > Construction > Total Warfare: pick a side, click the ground, and its base and
  army come in there. Right click joins or leaves the side of the base you aim at, reload removes it, undo works.
- **Every side arrives its own way, for the whole war.** Zombies fall between the bases in headcrab canisters. Antlions dig
  out of the ground, first round their base, later under the front. The Combine and the armies march in from out of sight
  in a column; Civil Protection comes in on the enemy's flank. Rebels walk among the citizens, unarmed and ignored, until
  an enemy is near; then they draw, and plain citizens nearby join them.
- **Splinter groups.** Thrown in, one takes up to a third of the nearest side's squads with it, and steals vehicles.
- **Wars end.** Two bases are decided within 10 minutes, three within 15 (`tw_war_minutes`, 5 a base; 0 = no limit). In
  the second half of the time for the next fall nothing mends, and the base doing worst wears down until it is destroyed.
- **Even sides.** What the sides do to each other, and what they earn, is weighted until they stand level, and what a
  match-up taught is remembered. What players do is never evened out.

## 0.13.1 (2026-12-24)

- Nothing is written to the chat any more: not a destroyed base, not a won war, not a changed setting. `tw_chat_news` is
  gone, and the commands that answered in chat answer in the console.

## 0.13.0 (2026-12-24)

- **Wars are won by destroying bases.** Bullets, shells, rockets and satchel charges from a base's enemies all break it
  (`tw_base_health`, default 3000 damage; 0 = off). Vehicles shell an enemy base they can see when nobody is left to fight,
  and squads carry charges to it. Its flag sinks, it smokes, it burns, it blows up, and the last side standing wins. Bases
  placed by hand can be destroyed too, and stand again at the next map load.
- **Flags.** Every side has its own flag, over each of its vehicles and on a tall pole at its base. Before, every flag was
  white.
- **ACF's public vehicles, as they are.** The vehicle generator, the generals' redesigns of armour and the side paint are
  gone. Each side drives its own pick of the packs ACF-3 ships.
- **No text in the world.** Base name tags, wreck cards, place names, squad leader tags, the Rival's hologram and the
  beacons over buildings are gone, with their settings. `tw_reason` and `tw_arrive`, which spoke through them, went too.
- The Rival sends the cheapest of its side's vehicles whose gun beats what it saw of yours.

## 0.12.0 (2026-12-24)

- Fixed: with a current ACF-3 none of its bundled vehicles were in the library, because ACF now lists each pack in
  `pack.json` and TW read only `pack.txt`. Both are read.
- Development tools and tests that no longer earn their time are gone. `python dev/tools/check.py` is the whole gate.

## 0.11.0 (2026-12-24)

The same war from less code. Nothing plays differently.

- What each part wrote for itself is written once, in `lua/tw/sh_common.lua`: the clock that runs while TW is on, picking
  the nearest or best of a list, saving a table and reading it back, checking a number, and a console command that answers
  the player who typed it.
- Functions nothing in the mod called are gone; the ones only tests measured with moved to the tests.
- A refused `tw_ping`, `tw_spot`, `tw_request_armor` or `tw_request_escort` is answered in red, as every other refusal is.

## 0.10.0 (2026-12-24)

Vehicles and generals feel the ground too.

- A signal row can have a `Toll`: what the ground costs a route. Vehicles drive round the place a missile was launched at
  their side from, mines, burning wrecks and fire. It counts when a route is planned; one under way is not replanned for it.
- Both route searches now pay one shared list of ground costs in place of four reads each: the same sum in half the time.
- A general's reserve stands where the war is loud, and goes home when it is quiet.
- A rifleman takes up a rocket launcher (`weapon_rpg`) left on the ground when his squad has none.
- Men keep off mines (`combine_mine`, `npc_tripmine`, `npc_satchel`).
- When a player who has joined a side is hurt, that side's idle squads come toward him.
- A thing lying about is fetched by the man it is worth most to, not by all of them.
- The numbers are first guesses. Tested offline; not yet seen in game.

## 0.9.0 (2026-12-24)

Soldiers feel the ground they stand on.

- What happens at a place is a signal that lands on the ground and fades, and a kind of signal is now one row
  (`TW.Signal.Kind`): how far, how long, who feels it, what makes it and what it is worth. A soldier's mind weighs it with
  everything else, so no row says what to do. New rows (`sv_senses.lua`):
  - men keep off ground where their own just died, burnt-out wrecks and open flames;
  - a live grenade (`npc_grenade_frag`) clears the ground round it, also with no enemy about;
  - an engine drives off men with no launcher, and the man with one works from a distance;
  - a wounded soldier walks to a healthkit or vial within 1200 units and is healed by it: found, or put there by a player;
  - patrols and hordes with nothing to do go toward gunfire, and toward a man of their own calling for help.
- Other addons can add rows (`dev/docs/EXTENDING.md`, "Add something soldiers feel").
- `tw_feel` (console, needs the debug permission) lists what each side feels where you stand.
- The worths are first guesses. Tested offline on the real mind; not yet seen in game.

## 0.8.0 (2026-12-23)

The same war from a fifth less code.

- The mod ships 241 Lua files and 56,141 lines in `lua/tw`, down from 282 and 69,480. What went could not be reached from
  any setting: the old menu window's kit and pages, a concept generator that was switched off in code, the drawn hull
  dressing, markings and fittings no vehicle wore, and helpers nothing called.
- One list builds vehicles (`Foundry.Maker` in `sv_foundry.lua`): each generator registers itself with an order and what it
  handles, and a recipe goes to the first that builds it. A new generator is one file and one call. The builder and the
  styled generator are on it; with default settings each vehicle still comes from the same generator as before.
- The older version 2 tank generator is a developer tool now (`lua/tw/dev`, with `tw_dev 1`): `tw_vehicle_gen` is gone from
  the menu and exists only there.
- The chronicle (`tw_chronicle`) is a stock GMod window with a list.
- Copied code became shared code: a base's spoken line, the frozen props of marks and ruins, the parts of an overlap
  check, the box around a map's candidate spots.
- Documents nothing used are gone from the repository; they stay in its history (`git show 41610dc:<path>`).
- Not yet seen in game.

## 0.7.9 (2026-12-23)

Total Warfare looks like the rest of Garry's Mod.

- Nothing of Total Warfare sits in the context menu: the desktop icon and the right-click entry on a base are gone. The
  menu is in the spawn menu (Tools > Construction), on a base's Use key, and `tw_menu`.
- The menu is built from stock GMod controls (collapsible sections, checkboxes, sliders, combo boxes, buttons) in the
  default font.
- No screen HUD: the scoreboard, unit markers and card, kill feed, radio lines, alarm banner, notices, place name and
  the battle cam's bars, captions and sight are gone, with the server messages only they read and their settings
  (`tw_hud_units`, `tw_hud_tactics`, `tw_hud_scores`, `tw_hud_feed`, `tw_hud_colorblind`, `tw_hud_notice_*`,
  `tw_hud_screen_text`). War notes and radio lines go to the console. The developer's `tw_debug_overlay` is unchanged.
- Text in the world is GMod's own face (Tahoma), smaller, with a plain shadow instead of the glow and colour fringes.
- Not yet seen in game.

## 0.7.8 (2026-12-22)

A garrison walks to its post before it digs.

- A squad sent to hold a place dug any works within 1200 units of where it stood, so one that was still marching stopped at
  its own side's works and lost its order. It now digs only once it is within 1200 units of the place it holds
  (`Inf.DigReach` in `sv_infantry.lua`).
- Measured offline only, gm_marsh, six wars of ten minutes for each version, without vehicles: garrisons that began to dig
  away from their post fell from 45 of 138 to 0 of 85, and as many works were standing at the end (42 and 46 on average).
  No other change in the war was larger than chance. Not yet seen in game.

## 0.7.7 (2026-12-22)

Big maps are one battlefield.

- The soldiers' map of a level stopped at 30,000 floors. On a big map that left islands, and an order to go from one to
  another got no route. The whole level is mapped now (`W.NODES_MAX` is a guard at 200,000; the largest map measured holds
  137,000, about 70 MB).
- Hillsides are on the map. A soldier's body was tested so close to the ground that any slope over about 9 degrees counted
  as blocked (`sv_ways.lua`).
- Long routes are found, and found sooner. A route is planned over regions first and then searched floor by floor inside
  them (`sv_ways_far.lua`). A search also no longer goes over the same floors again, which used up its limit.
- A map saved by an earlier version still serves while the new one is built behind it, once for each level. A level never
  visited before waits longer for its first map than it did.
- Measured offline only, without vehicles or props, ten-minute wars. Long marches that get a route the whole way:
  gm_grandurbanjungle 2% to 99% (eight wars each), gm_genesis 2% to 98% and gm_shorespace 5% to 99% (four each), gm_marsh
  95% to 99% (six each). Finding routes costs 13 to 26 ms a game second on the three big maps (0.5 to 4 when most requests
  failed at once) and 17 on gm_marsh (92). Not yet seen in game.

## 0.7.6 (2026-12-22)

Squads get where they are sent.

- A soldier who cut a corner of his route stopped at the far side of it. He steers straight at a later step when he can see
  it, but only reaching the very next step counted, so he stood on the later one until something gave the route up
  (`sv_ways_follow.lua`). Reaching the step he steers at now counts.
- The soldiers' map and the planners' map disagree no longer about what can be walked to. Planners already joined ground
  split by a short level gap with nothing solid across it; soldiers did not, and 35% of far orders on gm_marsh went to
  ground they had no way to. Both now use one rule (`Graph.Bridges` in `sv_graph.lua`).
- A soldier marches on a route that begins with a climb, a drop or a gap (`sv_mind.lua`).
- Measured offline only, on gm_marsh, without vehicles. Seven wars of 40 minutes for each version: 50.6% of the ground has
  someone moving within 1500 units in a minute (43.4% on 0.7.5), 84.1% has someone within 3000 (80.2%), and ground mostly
  without anyone fell from 5.1% to 1.6%. Soldiers of the human sides move 69% of the time (42%). Far marches that arrive:
  6.1% (2.0%), six wars of 14 minutes. Deaths rose from 490 to 705 a war, and finding routes costs about 52 ms a game
  second (20). Not yet seen in game.

## 0.7.5 (2026-12-22)

Soldiers who ask for orders get an answer.

- One squad is planned at a time, and a squad that asked while another was being planned lost its question: about two of
  three questions were dropped, and its men stood where they were until something else changed. A question now stays open,
  and the squad that has waited longest is planned next (`sv_mind.lua`). The 1 ms a tick the planning may take is unchanged.
- What a general wants held is worth something only to the squads he sends there. Squads ordered elsewhere used to be paid
  for standing on another group's rally point, and stayed on it.
- Measured offline only, seven wars of 40 minutes on gm_marsh for each version, without vehicles: soldiers are moving 44%
  of the time (29% on 0.7.4), and 43.5% of the ground has someone moving within 1500 units in a minute (39.2%). Deaths rose
  from 426 to 458 a war and the planning costs about a sixth more. How far from home soldiers get did not change. Not yet
  seen in game.

## 0.7.4 (2026-12-22)

Orders are worth walking for, so soldiers leave home.

- A soldier who knows of an enemy weighs the way he makes toward his squad's order against the harm of walking it, and can
  choose to march on (`sv_mind.lua`). Until now an order was worth nothing to him from the moment his squad knew of any
  enemy, however far: squads sent 8000 units out stood about 2000 from home, held by men seen across the marsh.
- Every creature squad roams while its side has no attack under way; every second one while it has (`Inf.Roams`).
- A side makes its last stand only while enemies are at its headquarters, and ends it after a quiet minute. It used to call
  every squad home and hold them there until it owned 30% of the map again, which it could not do from home.
- Whole wars can be fought and scored without the game (`dev/docs/BENCH.md`, "Whole war offline").
- Measured offline only, seven wars of 40 minutes on gm_marsh for each version, soldiers and creatures without vehicles:
  ground with someone within 3000 units in a minute 57% on 0.7.2, 71% on 0.7.3, 78% now. Not yet seen in game.

## 0.7.3 (2026-12-22)

Hordes spread over the map.

- A horde squad that keeps a forward post no longer stands on it in a clump. Its creatures scatter, each walking to the
  ground its side has not seen for longest, away from where the others are going. The first to meet prey calls every
  creature within 4000 units; the rest prowl on. Men still hold their posts: they work the rigs and guns there.
- Every second squad of a horde keeps roaming while the others attack. A big attack used to take every creature the side
  had. When their side defends, all of them answer (`Inf.Roams`).
- Allies share which ground they have seen, so two allied hordes do not walk to the same place.
- Ground a walker cannot reach is shut to that walker alone. It used to be marked as seen for its whole alliance.
- Raiders with no ground left to raid go and look at quiet ground.
- Creatures no longer follow vehicles, which nothing they carry can hurt. At most two squads of an alliance hunt one.
- An ally's men near a cell no longer count as enemies there (`Sectors.EnemyAround`).
- Not measured in game: the roaming squads during attacks and the unreachable-ground fix. An earlier build of this
  version had a soldier within 3000 units of 67-68% of gm_marsh in a minute, against 65% in the one minute recorded on
  0.7.2. In an offline rehearsal without fights, 21 roaming creatures covered 95% and 7 covered 84%.

## 0.7.2 (2026-12-21)

A long war keeps moving. Found by watching a five-sided war that had stood still for over an hour.

- When soldier places run short, the side with the fewest men recruits first (`Inf.Room`): always up to one squad, and
  up to an even share of the cap while it can pay. Room used to be kept at the size of the side that asked, so a horde,
  whose squads are big, stood at one squad with a full purse, or stayed dead.
- Repairs and rearming at a depot are paid from spare supply only, after the side's next squad and vehicle. One vehicle
  parked at a depot took its side's whole income, and that side bought nothing for over an hour.
- Route planning no longer puts up a background-work pop-up: it has no end in a busy war, so its card stayed for good.

## 0.7.1 (2026-12-21)

The battle cam shows what it says it shows, found by watching a night war on gm_marsh.

- The drone asks the graphics card whether the man it follows can be seen. Leaves, reeds and smoke stop no trace, so it
  used to film a tree with a soldier behind it. Hidden for a second, it tries other sides (also low, under branches);
  hidden for seven, it goes to another story.
- The picture opens up in the dark (up to 3x, by the picture itself, every 2 s), so a night, a fog or a weather addon no
  longer leaves it black. Daylight is unchanged.
- With no fight on, it films men on their way, one story for each two rival sides, and says "on the move" when they are
  walking away. When nobody moves it says "All quiet". It used to stare at the nearest pair as "closing on".
- A storyline's name follows its story and passes on when that story ends ("opening fire" stayed up for minutes).
- Broken squads no longer surrender to creatures, and prisoners really give up their guns: ours kept them and fired for
  their captor.
- A vehicle's flag keeps its side's colour when its base is out of your sight (it turned white). Vehicles fielded from
  now on.
- Fixed: a squad's planning threw an error when a man died in the middle of it (`sv_mind.lua`, NULL entity).

## 0.7.0 (2026-12-20)

The presets tell their whole story: wars land, fall, end and lead to the next.

- Invasion: the Combine land at the far edge or a corner of the map's open ground (a random one of eight) and the
  Rebels hold its middle; everyone hears which side they landed on.
- Sieges (`lua/tw/sv_siege.lua`): a war base has a hold, 0-100. Enemies in its yard with none of its own drain it (a
  full push takes about 90 s), shots at its console wear it down, an empty yard mends it. Both sides hear it at 75, 50
  and 25 %. At 0 the base falls: its army withdraws away from the enemy and the base leaves the map 45 s later. When
  the war's sides left are at peace the war is won, and the War page offers the preset's next war for that winner
  (Invasion: Rebels won -> Rebellion, Combine won -> Occupation). Hand-placed bases never fall.
- Rebellion: The Splinter's camp is hidden (`lua/tw/sv_camp.lua`): enemy generals do not aim at it or route round it
  and Go there refuses until an enemy comes within 2500 u, then everyone hears roughly where it is. Its squads steal
  vehicles (`lua/tw/sv_steal.lua`): one squad at a time stalks an enemy vehicle standing still with no guard, and two
  men at its hatches for 8 s take it over where it stands, repainted, the thieves as its escort.
- Occupation: the Combine escalate (`lua/tw/sv_camp.lua`) at 20, 40 and 60 % of their peak ground lost: +25 % income
  and 120 supply a step, never back down.
- Riders (`lua/tw/sv_hitch.lua`): sitting still in a vehicle as a joined player, the nearest squad of your side within
  900 u sometimes climbs on (no more than once every 3 minutes after the last ride). Any escort riding with you points
  out the nearest enemy every 10 s with a hand signal and a call ("enemy tank on our left, 340 m").
- The War page shows each side's base hold, a fallen base, a hidden camp and the escalation step, and offers the next
  war once one is won. The presets' "still coming" lines are gone.
- Fix: starting a preset while a war ran only ended that war. A removed base stayed in the list of active bases until
  the engine deleted it, so the new war saw a war still running and placed nothing; War.End now takes its bases off
  the list at once.

## 0.6.0 (2026-12-20)

Minimized around one way to play: open the menu, pick a war, step into it.

- The menu is one page, War, under Tools > Construction > Total Warfare Menu (Q menu): Watch Battle and End war during a
  war, the alerts with their fix buttons, each side with Go there and Join, seven war presets, three AI skill dials and
  the settings. The other pages show only with Show debug settings (`tw_menu_debug 1`).
- War presets (`lua/tw/sh_presets.lua`): Invasion, Rebellion, Occupation, Uprising, Pitched Battle, Outbreak and Antlion
  Hive. Each sets the sides' factions, names, colours, alliances, supply and income, and turns on what its war needs.
  Menu command `preset` replaces `war_start`.
- AI skill dials, 1-4, default 4 (full skill, as before): `tw_skill_aim` scales every miss (vehicle crews, riflemen,
  missile teams), `tw_skill_detect` how long a vehicle crew takes from seeing a target to firing, `tw_skill_rival` how
  long the Rival studies your vehicle before ordering its counter.
- Removed: the Atlas (the map's simulated past), Nemesis (remembered commanders), the campaign (days, round clock,
  careers, chat titles, kill-streak free strikes, contracts), the war map, the spawn-menu, LVS, VJ, Legion, carrier
  and far-fight providers, the save migration, and the menu pages Command, Forces, Factions, Garage, Battlefield,
  World, Orders, Adjust and Bases with their commands. Settings `tw_legion_cap`, `tw_legion_real` and `tw_war_rounds`
  are gone. The chronicle's day number stays 1.
- Combine and Civil Protection squad leaders greet in the Combine voice.

## 0.5.0 (2026-12-19)

Nothing projected over the world.

- Removed the projected HUD (`tw_hud_holo`): the plate over each base and the card that popped up over the vehicle
  you aimed at. The screen HUD's own unit card shows instead when unit markers are on.
- Removed the place banner (`tw_atlas_banner`): a place's name no longer appears ahead of you as you walk into it.
  The atlas sheet (`tw_atlas`) is unchanged.
- Removed the label over forts (who dug it and why). Forts still say why in their side's voice.
- Both settings were already off by default, but a game that had saved them on kept showing them; they are gone,
  so no saved value brings them back. Notices show only with `tw_hud_screen_text 1` (or `tw_task_popups 1`).

## 0.4.2 (2026-12-19)

- The "Preparing the war" notice no longer stays in the corner while TW is off. The server pauses its preparation
  while TW is off, and the notice kept showing the step it stopped on; it now leaves, and comes back with the real
  progress when TW is turned on.

## 0.4.1 (2026-12-19)

- The mine model and the supply crate load with the map. The first mine an army laid read its model from disk
  inside the fort pass and froze the server for 321 ms. Modules list the props they spawn mid-war in
  `TW.WarmProps`, and the map-start warm-up loads every one.

## 0.4.0 (2026-12-19)

Freezes and stuck vehicles.

- A soldier's corpse is made by each player's own game; the server no longer builds one. A server ragdoll cost
  30-200 ms per death and up to 7 s for a single body, all in one tick.
- The models a war needs load with the map: each side's buyable vehicles (what its bases can actually buy, not a
  guess from its name) and the wall pieces its engineers build. The load in play went from 85 designs (71 s of
  stalls) to 9 designs (1.6 s).
- A vehicle that wedges remembers where its nose stopped and routes around that spot, instead of driving back into
  the same pocket for half a minute.
- LVS vehicles and VJ Base NPCs can be named in a faction roster (`lvs` and `vj` providers): LVS vehicles drive and
  fight with LVS's own AI on a team per side, VJ NPCs take a relationship class per side. Inert without the mod.
  Live play with either mod installed is not yet verified.
- Test harness: a hard tick ceiling (`tw_ceiling`: no tick TW causes over 100 ms once play begins) fails the war
  run; a stall made mostly of recovering counts as a stall; a run that could not start no longer reports success.

## 0.3.2 (2026-12-19)

- Models load with the map again (`tw_preload 1`, the 0.2.0 behaviour). With it off, 0.3.0 loaded each one in play
  instead, and one cold load froze the server for 5-9 s shortly after the map came up.

## 0.3.1 (2026-12-18)

- Nothing floats over places by default: each base's name tag (shown whenever the projected HUD was off), the beacon
  glow over buildings and the memory's place names now need `tw_world_markers 1`.

## 0.3.0 (2026-12-18)

Lean defaults: Total Warfare does nothing until a war is started, and then only the war runs. Every extra below is
still there, one setting away; the README's "What stays out of your way" lists them.

- No war starts by itself when you join a map, and no patrol comes to greet you (`tw_arrive 0`).
- Soldiers leave players alone until they attack a side (`tw_player_role 0`, `tw_hunt_players 0`); 30 s spawn protection.
- No screen elements by default: the Tab scoreboard, kill feed, projected HUD, place banners, radio, reason tags and
  the Rival readout are off (`tw_hud_scores`, `tw_hud_feed`, `tw_hud_holo`, `tw_atlas_banner`, `tw_radio`,
  `tw_reason_tags`, `tw_rival_readout`).
- No key binds or camera takeover: middle-mouse spotting (`tw_spot_key 0`) and the battle cam on death
  (`tw_battlecam_dead 0`) are off.
- The living world is opt-in at every Performance level: chronicle and hulks, director, banter, settlements, supply
  drops (`tw_living_world 0`). Remembered commanders (`tw_nemesis 0`), the map's simulated past (`tw_atlas 0`), the
  Rival (`tw_rival 0`), squad leaders' reasons (`tw_reason 0`) and drama (`tw_drama 0`) are off.
- War models are no longer loaded at map load (`tw_preload 0`); they load when a war needs them.

## 0.2.0 (2026-12-18)

Production pass: a default install, a map and a war, with nothing to set first.

- Vehicles fight on maps whose 3D skybox room hangs over the play area (gm_construct among them). TW's ground survey
  stopped on the room's sky-textured floor, found no ground a vehicle could use and ran those maps as infantry-only
  wars. On gm_construct a 10-minute default war now fields its vehicles (15 built, 2667 shots, 13 kills) where it had none.
- A base added during a war no longer freezes the server for 20 to 40 seconds while its soldiers' models load.
- The squad mind no longer throws an error when it knows of an enemy but not where he is.
- Building a gun emplacement no longer freezes the server for over a second: the models it needs are checked in the
  background, one at a time, and the emplacement goes up on the next pass (worst server tick on gm_flatgrass 1429 ms
  before, 369 ms after).
- Quieter by default: background job pop-ups (`tw_task_popups`) are off, and settlements (`tw_colony`) are off at the
  Medium level, where their building ticks cost up to a second of server time. High, or Living world 60 and up, keeps them.
- The Workshop package builds again.

## Earlier changes (after 0.1.0)

- War speed: `tw_speed 1-5` (admin) and a War speed row in the menu run the war up to 5x and keep it the same war
  (twin wars on three maps); it lowers itself if the machine cannot keep up. The battle cam no longer drops its feed above 3x.
- A side now comes to find you: join a map with no war and one starts, a patrol walks up, and its leader greets you by
  name before anyone may shoot. Sides remember meeting you across maps (`tw_arrive 0` turns it off).
- Generated vehicles are pure function: what you see is the armour itself, plain, with no shell, camouflage, paint or
  markings over it. The only colour is a flag in the side's colours flying above each vehicle; it has no collision and
  no armour. Each vehicle has three fewer entities and is designed 3 to 14 times faster.
- Ammunition no longer sticks out of generated vehicles: every crate and the coaxial machine gun sit inside the turret's
  armour, the Rival missile carrier's reloads in an armoured bin (shots that reached a vital part unarmoured: 2.4%
  before, 0.3% now; ammunition: up to 40% before, none now).
- Main guns no longer stand out of their turrets: on raked turret fronts the gun's breech sat under a roof too low for
  it, and now sits further back inside the turret, the barrel and mantlet where they were (main-gun breeches hit
  unarmoured: up to 20% on anti-aircraft vehicles before, none now; no gun lost elevation or depression).
- Battles field over twice the soldiers. Gunshots no longer stall the server (a sound played by its script name cost
  about 20 ms a call on a dedicated server; its wave is now played with the script's level, pitch and volume), each side
  marches its standing army out free at the start of a war (never in a player's sight), the Performance levels allow
  more men and squads, and soldiers keep using their own routes while the route map is rebuilt.
- Big maps hitch less. A soldier's engine path search is now aimed at walkable ground: a goal just off it, or in a
  blocked area, made the engine search the whole map and fail, about a tenth of a second each time. The soldiers' own
  route searches are also about 4 times cheaper.
- Wars without vehicles now have a commander: each side's general scouts before he commits, masses, strikes what is
  weak, refuses what is strong and falls back when beaten, while some squads raid on their own (`tw_army` prints the
  plans, `tw_infantry_command 0` for the old behaviour). Sides without ACF no longer hoard supply for vehicles.
- The battle cam (`tw_battlecam`) now films from street level: it follows one fighter close behind (under the trees, inside rooms), whoever near the fight is shooting or being hit, and names who they are, what they are doing and why.
- Every squad leader is someone with a reason: a name over him, what he is doing and why (from his real order and the
  map's past), and he greets you by name, differently if you have killed his side's men (`tw_reason`, `tw_reason_tags`).
- The Atlas (`tw_atlas`, or the Map page): every map now has a past. Its places are read from the ground itself, and
  sixteen years of war are written over them: who arrived and why, sieges, commanders who fell and came back
  remembering nothing, pacts and betrayals, places renamed for what happened there. Play the years on a survey sheet of
  the map. The war you then start inherits it: its commanders, their grudges and the names of the ground. Walk into a place and its
  name, and what it is remembered for, is projected into the world ahead of you (`tw_atlas_banner 0` hides it).
- The Rival: the side fighting your war vehicle studies it, builds what beats its weakest armour, hunts you with it and builds better if you win (`tw_rival`).
- The Rival's armour figures count every part on the way to your crew and ammunition (they stopped after three, and added the far wall in), with HEAT protection figured apart. In the driver's seat its readout no longer covers your view (`tw_rival_readout`).
- Tracks no longer cut through the hull, fenders, skirts or fittings on tracked vehicles.
- Vehicle guns now carry a round chosen to get through what they are built to fight (tanks load sabot against tank armour instead of plain AP).
- Tanks, carriers and howitzers have a real coaxial machine gun the crew fires. The drawn roof guns and missile boxes that did nothing are gone.
- Gun barrels no longer dip through their own hull; where a turret has no room to dip, its traverse is limited instead.
- Crew, turret motors and other parts are placed clear of each other, so ACF no longer switches them off on newly built vehicles.
- Faction tanks (all three marks) come from the new generator by default: one packed design each, turret motors sized to
  their weight so the turret really turns. Designs build in the background at map start (about three minutes for all of
  them); until then the previous generator's tank stands in, and the one a side asks for is built first.
- Every side fights at full skill: no difficulty settings, no automatic difficulty and no comeback income.
- Nothing helps the losing side: no event moves supplies, shells or soldiers between sides.
- The world no longer invents signs: no crows, no hulk smoke, no scavenger civilians and no storm or fog weather (`tw_weather` is gone). The director only
  has radio talk about places the war has changed; what you see on the field is what the forces actually did.
- Requisition points replace supply, on the scale of ACF's Advance and Secure mode: a side banks at most 500 (tw_req_cap),
  earns 25 a minute before the ground it holds and up to 50 with the whole map (tw_req_income), and a vehicle costs its ACF
  cost in points. Soldiers, anti-tank teams, repairs, forts, mines, emplacements and strikes are priced on the same scale,
  there is no upkeep, and every side starts on a small purse (30 to 90) so wars open on the cheapest vehicles and a side
  saves up to four minutes ahead for a better one. The settings tw_supply_cap, tw_base_income and tw_supply_drop are
  replaced by tw_req_cap, tw_req_income and tw_req_drop. With only Half-Life 2 and TW the same numbers apply.
- Armies attack on a rhythm. Allied bases hit one target together, from different sides, timed to arrive at once, and
  commanders drop the ways of attacking that keep failing. Only a rush marches past ground nobody holds.
- Artillery is no longer sent to take ground: it stays back and fires onto it.
- An empty vehicle driving off to rearm is no longer called back by its general.
- Repairing and rearming a vehicle costs its side supply, always less than a new one. A damaged vehicle is fixed and
  sent back instead of scrapped, and working vehicles are only swapped out when supply would otherwise be lost.
- Wars with hand-placed bases can be won; the new day puts those bases back where they stood, fresh.
- A side with supply to spare buys vehicles even while its general favours infantry.
- Two sides of the same kind no longer fly the same emblem.

- Vehicles can no longer drive through each other: hulls shove one another by weight, and an off-centre hit turns them.

### Movement and contact

- Soldiers cross small gaps in a broken navmesh, so a cut-off base can attack, and nobody is moved or removed in view.
- Melee packs attack together: they gather out of sight, flank, pick off whoever stands alone, and allied packs charge at once.
- The AR2 draws Half-Life 2's pulse tracer and impact, and a crossbow bolt draws no bullet tracer.
- Anti-armour soldiers carry the ACF weapon pack's SMAW and fire its ACF missile at ACF vehicles.
- Soldiers keep away from ground where their side just lost men: they go round, get down, or cross in bounds.
- Hunter and fast zombie attack animations stop after one swing instead of looping.
- Soldiers a little way inside terrain or a floor are lifted back onto it (or, wedged under something, moved to clear ground beside them once nobody is watching), men riding a vehicle are no longer moved by the under-map guard, and a man getting down is set on the ground under where the vehicle now is.
- Soldiers no longer stand in a T-pose: player-model factions crouch properly in cover, and a Combine soldier with a pistol runs and walks with it.
- Bodies are no longer removed while anyone, the battle cam included, can see them.
- A soldier shot while riding a vehicle is no longer flung across the map.
- Machine-gun nest gunners are no longer empty handed.
- Soldiers with nothing to do watch their own sectors, kneel or sit, talk, check their weapons and stroll, each on his own
  clock, instead of standing in a row staring one way.
- Soldiers get out of the way of moving vehicles, and squads with no anti-tank weapon take cover or pull back from armour.
- Wounded soldiers keep hold of their gun, crouch or sit with their back to cover when there is some, and no longer
  sit bolt upright in the open.
- Men and creatures are no longer set to a new spot while someone can see them; burrowers surface without sliding.
- Squads take position on any order once there, or after a march that goes nowhere: spread out, not on each other's
  spots, two in three kneeling where there is nothing to hide behind, and holding longer before shifting.
- Soldiers no longer stay stuck in a jump pose, and flick between standing and running far less.
- A side with nobody fighting marches on the nearest enemy base it can walk to.
- Maps whose navmesh has no visibility data are traced instead, so sides are no longer blind there.

### Brush, fog and hit and run

- Bushes, reeds and trees on the map hide men and players on foot from sight, not from bullets. Firing gives you away.
- Soldiers no longer see through fog thick enough to hide the map.
- Guerrilla squads (and standard raiders on brushy maps) shoot, break off into cover to one side, lie quiet, then strike again.
- Soldiers know the ground: marksmen take long high views, gunners the flanks, riflemen cover they can shoot over,
  shotguns the brush. Holding squads split their arcs (one watches behind), keep weapons up, crouch between shots and
  turn on whoever fires at them. Veteran and officer-led squads choose better and hold longer.
- Players are friends by default (tw_player_friend): no side targets or hurts you, and two nearby squads take your flanks,
  shoot back for you and push where you push. "You in the war": fair game or hunted turns it off.
- Creatures and soldiers are no longer flung into the sky, and coming back into view no longer drags them across the map.

### Hordes fight like hordes
- Soldiers vault low walls and fences, walk round tall ones, and free themselves when stuck.
- Zombies and antlions charge whoever shoots them, even from far beyond their sight, and the packs nearby join in.
  They come from several sides, move between cover under fire, rush, leap and claw up walls (higher when bunched).
- Stuck creatures get out: through their own pack, out of deep water, over walls, antlions under the ground.
- Claw swings and vortigaunt zaps land when the animation does, not as it starts.

### What soldiers know and do (foundations)
- A soldier is animated where a player can see him or could soon (from where the player stands or one step away),
  whichever way the player looks; out of every player's sight he is not. This replaces the old distance and view
  cone guess.
- A creature (zombies, antlions, hunters...) is fielded only if every connected player has its models, so nobody sees
  error models. A squad the war gives nothing to do goes where its side last heard the enemy, or holds a watch post
  or a covered spot near its base, as its side's purpose says. Shots are heard 3000 units away in the open, 1000
  through walls.
- Where soldiers die, the ground keeps a mark (a scorch, kept with the battlefield memory). The soldier cap shrinks
  on its own while the server's tick gaps or memory growth run high.

### Total Warfare
- The mod is now **Total Warfare**. Everything named `pb_` is `tw_` (console commands, settings, entities, saved data). Settings return to their defaults; saved bases, the vehicle library, the campaign and learned data are copied over once on first start, and old dupes with `pb_base` entities still paste.

### Buildings (groundwork, not yet built by any side)
- Buildings are coming: a building is one solid object made of pieces that rise in stages (plan, foundation, frame,
  walls, done). Shots and shells break the piece they hit; losing a piece drops the building a stage, and losing its
  foundation leaves rubble. Soldiers route around a building that went up after they mapped the ground, and through
  again once it falls. Sites are chosen by one score (dry, flat enough, clear, a vehicle's width from other buildings,
  near the road, high ground where wanted).
- New setting `tw_colony` (default off, early): each base founds a settlement and builds it up, an HQ first, then
  houses, a depot and a workshop, paid from its supply while keeping a reserve. A removed base takes its settlement
  with it. A new `settler` doctrine keeps no forward posts, forts or nests.
- Buildings are now visible in game: each stage shows (a faint outline of the plan, then the slab, posts, walls and
  roof).
- Buildings take the map's light: one in a shaded street or indoors is drawn dim instead of glowing.

### Dangerous and varied
- New setting `tw_hunt_players` (default on): a player who has not joined a side is fair game, and every side shoots
  and hunts them on sight. GMod's own Ignore Players (`ai_ignoreplayers 1`) still makes every side ignore players.
- Soldiers now see and shoot a player through the vehicle they are riding in.
- Vehicle gunners aim at a soldier's or player's hips and their misses scatter both ways, instead of always falling
  short at the feet.
- Squads of one faction are no longer identical: each draws its kind's roster in a random order, so specialists such
  as the Combine hunter show up in ordinary squads. New soldier weapons: a marksman's crossbow rifle (Rebels) and the
  .357 (Civil Protection); Rebels also carry shotguns and the Combine more pulse rifles.
- Each generated vehicle class now comes in three marks, and every map load designs them anew.
- The zombie horde and the antlion hive field no vehicles at all; their vehicle slots become more squads. A faction file can say the same with `Vehicles = false`.
- Soldiers no longer shoot a friend standing just past their target or right beside the line of fire, and they allow
  for their weapon's spread: a friend a little off the line far downrange holds the shot too.
- Vehicle guns hold fire while a friend stands anywhere a round can pass, not only on the exact line to the target
  (a cannon burst no longer cuts down its own riflemen in front of it).
- Fewer hitches in large wars: a squad hemmed in by walls no longer makes the route planner test every spot on the
  map in one go.
- Soldiers no longer see or shoot through a thin wall next to their target.
- A knocked-out vehicle's crew climb out only if they are still alive.
- Text boxes in the TW menu show what is typed in them again.
- The war's news no longer fills the chat: it goes to the console. The new client setting `tw_chat_news 1` ("War news in chat") brings it back for debugging.
- Map NPCs of a side's own kind (a zombie horde's zombies, the Combine's metrocops) are its allies, not its foes.
- The director's crows can no longer be killed by stray fire and no longer show in the kill feed.
- The kill feed names a war vehicle by its side and design, and a soldier as that side's infantry, instead of a raw class name.
- A base that is removed takes its fort pieces, mines and outposts with it.
- A vehicle whose main gun is out of ammunition now pulls back to resupply instead of staring down its foe.
- A vehicle gunner that misses the same vehicle three times in a row lays the gun again; after five it looks for
  another target for a while instead of emptying its racks.
- The director no longer starts storms or fog (`tw_director_force weather` still does, for testing).

### One voice
- The war's announcements (counter-attacks, offensives, last stands and their ends) now come from one place, are
  translatable, and are said once: the same line for the same side is not repeated within 30 seconds.
- Forward posts, assaults, a side rallying or stretched thin, supply crates and salvage, and a doctrine reworking its
  vehicles after losses now speak through the same voice and are translatable. Posts now say where they stand
  ("builds a forward post at B2"). Crates, salvage and doctrine changes are said every time they happen.
- A side building a machine-gun nest or digging in a gun is now announced too.

### Ruins
- Everything a side builds (forward posts, cover, mines, nests) is now kept in one place, so an artillery or air
  strike takes cover and nests down the same way everywhere and the war map shows exactly what stands.
- Cover or a nest that a strike destroys leaves a pile of rubble where it stood: frozen, no collision for
  vehicles or soldiers, one pile per spot, at most 12 per map (the oldest goes first). Rubble is remembered with the
  map's battlefield memory and laid again after a restart or a cleanup; old memory files load as before.

### TW Command menu
- The menu now has eight areas: Command, Forces, Factions, Garage, Battlefield, World, Settings and Systems. Every
  server and personal setting has a row, grouped into pages (War, Territory, Infantry, Anti-tank, World, Access,
  Performance, Maintenance, Debug; HUD, Sound, Camera and view), and Settings has a search box that finds any of them.
- World gathers the chronicle, forgetting a map's memory, and the world's own rules. Weather (`tw_weather`), faction
  order (`tw_factions`) and fighting other mods' units (`tw_foreign`) are now ordinary settings with menu rows.
- `tw_menu tuning` opens Settings, where the old Tuning page now lives. All menu text, including every setting's
  name and hint, buttons and list columns, is in the English translation file.

### Battlefield memory
- The war leaves a trace on the map. A chronicle (`tw_chronicle`) records regions changing hands, posts overrun,
  assaults, days won, wrecks and ammunition cook-offs; a region where enough happens earns a permanent name (shown
  once as you enter it); some destroyed vehicles stay as frozen, darkened hulks you can take cover behind (aim at one
  for its story) and cook-offs scorch the ground. All of it is kept per map. Settings: `tw_memory`, `tw_memory_hulks`;
  `tw_memory_clear` (admin) wipes a map's memory.
- Hulks are solid and can be destroyed: each has health from its weight, takes any damage (shells, blasts, gunfire),
  and when it is blown apart it leaves a scorch mark, a line in the chronicle, and is gone for good. AI vehicles plan
  their routes around standing hulks.
- Between battles the world keeps moving: crows settle on fresh wrecks, a hulk smoulders and scorches the ground, and a
  side's radio talks about what happened at a named place (Overwatch speaks like a machine). Each happening joins the
  chronicle. Setting: `tw_director`.
- Scavengers: civilians come out of hiding to strip old wrecks, linger a while and slip away again (whoever finds
  them in the open may shoot them). A stripped hulk is weaker and the chronicle remembers it.
- Convoys: a side near collapse may get supplies the hard way. A small detail sets off from its HQ for its front
  line; if it gets through, the side's treasury fills; if it is cut down on the road, the enemy takes a share of the
  spoils and the ambush earns a place in the chronicle.
- A named place gets a marker you can find on the ground (a gravestone where vehicles died, a sign post where ground changed hands), and the places where many
  died stay feared: armies route around old killing grounds for a long while after the fighting moved on.
- Hulks always show a real piece of the wreck, never an error model or a hologram.
- Weather: now and then a storm breaks over the battlefield (rolling thunder after a flash of lightning, gusting wind,
  a grey haze) or a thick fog rolls in for a few minutes; the radio talks about the storm and the chronicle remembers
  both. The war map stays clear. Setting: `tw_weather 0` turns it off for you.
- A squad holding ground (a garrison or an ambush) that is killed to the last man is remembered as a last stand, and
  counts toward the place earning its name; soldiers smashing their way through windows leave a line in the chronicle.
- Soldiers run from danger: a frag that lands among them, or a vehicle whose ammunition starts cooking off. Half-Life 2
  soldiers and citizens nearby take cover from it too.
- Anti-tank soldiers cannot see or shoot through wreck hulks.

### Soldiers go everywhere
- Soldiers no longer depend on the map's navmesh. They build their own map of every floor, ledge, gap and ladder (kept
  per map), climb onto crates and ledges, jump gaps between roofs, take ladders, open doors and break glass on the way.
  Setting: `tw_ways` (0 returns to the navmesh); `tw_ways_show` draws it; `tw_ways_rebuild` (admin) maps it again.
- On small maps a raiding side that has seen no enemy for a minute sends a squad to probe the nearest enemy base
  instead of waiting forever.
- Soldiers find a way to far more of their goals: a goal on top of something, or just past the mapped ground, is
  reached through the nearest floor instead of being given up on, and a goal that shifts a little keeps its route.
- Soldiers walk to where their squad is going instead of stopping to rethink at every short leg of the squad's path,
  keep walking while they work out a new way, and always finish a climb before turning to a new goal.
- Soldiers no longer pile up against walls: they only cut a corner when the way past it is clear, and a route that
  arrives late is joined where they stand instead of sending them back to where they asked for it.
- Maps with hills built over thick brushes (gm_genesis) get their ground mapped where it really is, so armies and
  vehicles start on the hills instead of under them; the 3D skybox's miniature scenery is never taken for ground.
- Soldiers' map of the world covers the whole map on maps whose spawn room is closed off (gm_genesis, gm_flatgrass),
  instead of only the spawn room.
- On maps whose 3D skybox sits right over the playable area, ground near players and loose props is never mistaken
  for the skybox.
- A soldier sent somewhere he cannot reach (a roof with no way up, a sealed room) goes to the nearest point he can
  reach instead of standing still, and route searches are faster on big maps.
- A soldier blocked by another soldier or a prop steps aside and carries on instead of giving up on his route.
- A soldier blocked by a car, a crate stack or a wreck walks round it instead of pushing into it.
- A soldier that stood still with somewhere to go no longer snaps a few steps sideways or forward: he shuffles there
  on foot (being set in place is kept only for one truly wedged).

### Looks like Half-Life 2
- Cover walls go up as joined walls: the first pieces stand together instead of as lone gateposts, a gap too short
  for two pieces gets none, a place something stands on is passed over instead of stalling the wall, and a wall
  abandoned at one piece sinks away. Pieces lie level over kerbs and ledges instead of tipping. Every fortification
  stays frozen: a blast sinks a piece into the ground in dust instead of throwing it loose, and a pasted gun
  emplacement is frozen once it has settled.
- Every TW screen uses the HEV amber palette and Trebuchet MS, with contrast checked for readability.

### Smoother map start
- Long background work (navigation builds, path searches, warm-ups) now shares one time budget per server tick instead
  of each job taking its own, so several running at map start no longer add up into a stall.
- No more multi-second freeze when the first squads spawn: specialists (vortigaunts, hunters, medics, elites) are
  loaded at map start with the rest of the troops, so neither the war's first squad nor later ones hitch the server.
- Admins can call a happening directly to see it: `tw_director_force <crows|smoulder|radio|scavengers|weather>`.

### Plays better
- Simpler inside: PB runs on plain GMod timers and hooks. The time-budgeted scheduler, its task breaker and self-pause,
  the load governor and the far-vehicle slow lanes are gone, with `pb_budget_ms` and `pb_governor`. Vehicles step at
  fixed rates; the menu's Systems page shows the server's tick time instead of PB's own cost.
- **Territory:** the map is split into sectors (about 12 across). A side takes one by keeping soldiers, vehicles or
  players in it with no enemy there (about 20 s for an empty sector with a squad, twice that for an enemy's), and keeps
  it while nobody takes it back. The war map tints each side's ground and the HUD shows each side's share (Map %).
  Who holds more ground now drives the comeback income and the automatic difficulty; capture zones still work beside it.
  Sectors are worth more for what the map puts there (objectives such as capture or resource points and bomb sites,
  buildings, high ground); the war map shows valuable ground faintly before anyone holds it. A side's share of the
  map's worth pays its income (half the map pays what all three zones did); zones no longer pay. Sealed rooms and
  rooftops off the main ground are no territory.
- **Guerrilla war:** squads with no other job now work the frontier instead of all massing on one zone. Rifle squads
  raid the best weakly held sector next to their side's ground, one sector each, and move on once it is taken; they
  leave strong points (two vehicles or six soldiers around) alone. Anti-tank squads lie in wait on the frontier where
  enemy ground touches theirs. One rifle squad in three still joins the general's push, and the general's reserve now
  covers the frontier instead of waiting by the base.
- **Regions and assaults:** the generals now fight over regions (blocks of 3 x 3 sectors, named by grid square such as
  C2) instead of capture zones. A side holds a region when it holds over half of its worth. Vehicles and squads sent to
  a region sweep it sector by sector, so cheap vehicles probe and raid along the frontier while the main body gathers
  behind its own ground. Now and then a general has massed enough to beat what it knows of the enemy in one region and
  has the supply to replace its expected losses: it launches an assault, announced to everyone. While the assault
  lasts that region is worth twice as much to every general (attackers commit, defenders rally) and a supply cache
  lands in it. This replaces the hot zone (`pb_hot_zone` is gone); `pb_supply_drop` now sets the cache of each assault.
- **Fortified frontier:** soldiers dig concrete cover and lay mines in their side's frontier sectors instead of in
  zones: up to six sectors per side, the most valuable and exposed first, facing the ground the side does not hold.
  Nobody digs in where the enemy stands.
- **One layer of ground:** the territory is laid only over the surface (ground under open sky) of the map's main
  connected piece of ground (the piece a base stands on, else the one with the most open sky, never just the largest: on
  gm_genesis that one lies under the map), so no sector, region or order lies in a tunnel, cellar or under the map. Soldiers and
  vehicles count toward a sector only at its own height. Admins can pin the territory to another level: PB Command >
  Tuning > Territory layer > Use my height (stand on the ground you want), or Back to the surface; `pb_territory_layer`
  and `pb_territory_layer_z`. Changing the layer lays the territory again, so held ground restarts.
- **Capture zones are gone.** The territory is the whole objective now: no zone entities, auto zones or zone editing.
  The war map draws the territory under a region grid lettered like the region names, marks each region's heart with
  its holder's colour, the strongest challenger's share as a ring and an Assault tag; click a region to push for it or
  leave it alone. The HUD shows the regions near you (up to eight) and any region under assault. Scores count regions
  held. Removed settings: `pb_zone_count`, `pb_zone_radius`, `pb_capture_time`. Older save files' zones are ignored.
  Hooks for other addons: `PB_RegionTaken(region, base)` and `PB_RegionLost(region, oldBase)` replace
  `PB_ZoneCaptured` and `PB_ZoneLost`.
- The war uses the whole map. At map start a navmesh or AI-node graph that spans under 15% of the map (one that only
  covers a spawn room) is skipped for PB's own grid, which now covers the whole world and looks for open ground from
  the top down, skipping the 3D skybox: "Start battle", zones and soldiers no longer end up in a room under the map
  (gm_desertdriving_2017). "Start war" rebuilds such a navigation graph by itself before placing the armies.
- The vehicle cap is split evenly: each side fields at most its share of `pb_max_units` (6 with two sides: 3 each)
  and no longer borrows a rival's unused slots, so the HUD reads n/3 on both sides. The hot zone's extra vehicle is gone.
- Vehicles always drive on real physics: parked-vehicle dormancy and the unseen fake drive are gone, with
  `pb_unit_sleep` and `pb_fake_drive_unseen`. Righting flipped vehicles and the unseen rescue (`pb_unseen_rescue`) stay.
- The vehicle paster builds a little of the vehicle every tick (2 ms), with no skipped ticks or rest after a slow part:
  vehicles appear sooner; a dupe with many heavy ACF parts can make a few ticks longer while it builds.
- Fewer settings: `pb_fake_drive`, `pb_soldier_fake_walk`, `pb_ghost_travel` and `pb_detail_lod` are gone (unseen vehicles
  skip physics through `pb_fake_drive_unseen`, on by default). `pb_unseen_rescue` is now on: a stuck vehicle no player can see
  is carried to the next clear spot of its route instead of being re-pasted.
- Nothing ends up under the map any more. Unseen vehicles that met a steep rise stop instead of driving into the hill,
  soldiers dismount and spawn only on open ground, and anything found under the terrain is brought back or recycled.
- New defaults from a tuned owner server: NextBot soldiers, 3 squads of 4 per side (24 soldiers in all), 3 zones of 840 u,
  vehicles every 6 s, 6430 u engage range, AT teams at 10000 u every 5 s, 8x ACF damage to soldiers, 6 s wrecks, a 1 ms
  budget with unseen vehicles moved without physics, and scoreboard, kill feed and the battle cam after death shown.
- `pb_max_units` is now a hard limit: a big map or a battle no longer raises it (it had grown to 6 on big maps). Small maps still field fewer.
- Start a battle (PB menu, War controls, or `pb_war_start battle`): a set-piece event battle. Both armies deploy in full at once, with `pb_battle_mass` times the infantry and every vehicle slot filled, then drive to the fight.
- Soldiers are no longer crushed by their own side's vehicles.
- Vehicles spawn inside buildings with low ceilings (gm_mall) instead of on the roof, and big maps broken into pieces keep their vehicles.
- Vehicles no longer steer off a bridge when they swerve round each other.
- The HUD's unit markers are sent only when something changed, so an idle war costs no network traffic.
- Soldiers indoors no longer stand facing a wall when they drift off their path: they head for the next point they can walk to, or find a new way.
- Vehicles in cities keep the route they are driving: a route around a block counts as progress, so they no longer drop it as stalled and try another every 12 seconds.
- Wars now start inside buildings too (mansions, small indoor arenas): base sites are found under a ceiling, and soldiers' routes pass through doors.
- Anti-tank soldiers no longer fire when the warhead would land on themselves or their own side.
- Dense city and bunker maps get a finer driving network, so vehicles find more routes and more zones fit.
- Indoor and multi-level maps (offices, ships, bunkers) now get a connected walking network built outward from the player spawns, so both armies field infantry, zones appear inside, and soldiers stop walking into the floor above.
- Maps with a very thick sky ceiling had no navigation, so no war could start; PB's driving grid now finds the ground under it.
- Very small maps now get capture zones (zone size and spacing follow the distance between the bases), and a small map too cramped for vehicles is fought by infantry that can use its corridors and stairs.
- Maps without a navmesh whose sky is low (many small maps) had no navigation at all, so no war could start on them; PB's own driving grid now finds their ground.
- War size follows map size (`pb_map_scale`, on by default): fewer vehicles, soldiers and zones on a small map, up to three times the soldiers and zones on a big one (never more vehicles than `pb_max_units`), and an infantry-only war on a map too small to drive on.
- One rule for players without a side: nobody shoots you until you attack, on foot or in a vehicle; attacking makes that
  side hostile for a minute per kill (more for repeats, up to 5 minutes). The `pb_players_hostile`, `pb_armed_hostile`,
  `pb_aggro_minutes_per_kill` and `pb_aggro_max_minutes` settings and every "treats you as an enemy" notice and HUD
  countdown are gone.
- If the server lacks an addon the vehicles are built from (Primitive, prop2mesh, Tank Track Tool, Wiremod), the Alerts list now names the missing parts instead of fielding incomplete vehicles without a word.
- Starting a war on a server without ACF-3 (or with one too old) now says so and starts nothing, where it used to place the bases and never field a vehicle.
- A saved base with no colour is no longer restored black, and a damaged vehicle library or map save can no longer break loading.
- With the PB HUD off (`pb_hud 0`) the war's news no longer appears in your chat; messages about your own actions still do.
- A PB base or zone saved in a dupe can only be pasted by someone allowed to create one from the menu.
- Career titles in chat and the battle cam while dead are now off until you turn them on (My HUD), so PB no longer overrides the gamemode's chat lines or death camera by default.
- With `pb_menu_admin_only 0`, players can still manage armies and war rules, but performance, debug and maintenance settings now always need an admin.
- Enlisting a design has a 10 second cooldown per player.
- New setting `pb_compat_patches`: 0 removes PB's compatibility patches over ACF and prop protection. The README now lists everything PB changes outside itself.
- A player can no longer weaken the lag governor by changing a client setting; only a listen-server host's window focus is considered.
- The Systems page no longer says Advanced Duplicator 2 is ready when it is not installed; it says it is optional and what needs it.
- The menu's army and vehicle lists no longer rebuild every second while open, so rows stay put under the cursor.
- The problems list now says so when the installed ACF-3 has no All-In-One controller, with the link to update it.
- Killing your own side or an ally no longer raises your career score or kill streak.
- You can no longer bury mines or spot enemies while dead; war-map pings and strike calls still work.
- Ending a war now also removes its sandbag cover and any unclaimed supply crate; they no longer pile up across wars.
- A vehicle sent for a supply crate that pulls back hurt or empty is replaced at once, and rejoins its general after rearming instead of idling.
- Prisoners no longer count as their captor's squads: taking prisoners no longer stops a side from recruiting, and prisoners no longer throw smoke or claim supply crates for their captors.
- Contracts never target a squad officer who has surrendered, and shooting a prisoner pays no bounty.
- The HUD, battle cam, war map and menus no longer look up their translated text every frame; phrases are looked up once per language.
- `pb_debug_draw` only draws now; it no longer starts the flight recorder and its disk autosave. The no-SWEP boot message now says AT soldiers fire PB's guided missile. Per-base exclusion radius minimum is 500, matching `pb_spawn_exclusion`.
- The war map's right-click orders, legend and hints can be translated like the rest of the menu.
- Applying a base's settings in the menu no longer cuts a safe radius, income or alliance number that was set outside the old slider range.
- A broken squad riding a vehicle no longer surrenders while still sitting on it.
- Prisoners and crews walking home no longer defuse mines or build forts on the way.
- Kill feed wording ("Blue soldier", "Red MBT") can be translated like the rest of the HUD.
- On maps with many zones every HUD marker keeps its order text (it used to go blank after the 15th different order).
- The HUD unit markers are built once per kind of view and sent to every player who has it, not rebuilt for each player (much less server work on a full server).
- Soldiers who surrender mid charge run no longer plant the satchel, and prisoners never take up a dropped launcher.
- When two battered squads merge, a launcher either one dropped is still picked up, and the merged squad is not patched up at a depot while either half is still under fire.
- Squads only look for a depot when someone is hurt or a launcher is dry, and the satchel check reuses its target tables (less server work each tick).
- Launcher pickup and charge clearing share one nearest-soldier search (smaller code, same behaviour).
- PB squads take prisoners too: broken remnants near a strong enemy squad give up and are marched to that side's HQ.
- Infantry markers say when a squad is broken (ripe for surrender), walking in as prisoners, or a crew heading home.
- Mines now go off with a visible explosion.
- Friendly infantry near a vehicle with a charge on it run over and tear it off.
- `pb_satchel` (PB menu: "Plant a charge on the enemy vehicle I touch"): sneak up on an enemy vehicle on foot and stick a charge on it, 15 supply.
- A satchel charge on your vehicle can be torn off: get out and press Use on it before it goes.
- Satchel charges: park near enemy infantry and a rifleman runs up and plants a charge on your vehicle; keep moving or shoot him first.
- PB squads resting at a friendly HQ, held zone or beside another squad heal their wounded and refill launchers that ran dry.
- Prisoners: walk up on foot to the last one or two men of a broken enemy squad and they surrender, drop their guns and walk to your HQ, worth 25 supply each.
- Launcher pickup: kill a squad's anti-tank soldier and a rifleman runs to his body and takes up the launcher; finish the squad or the launcher keeps coming.
- Captured orders: kill an enemy officer (the warm-tinted soldier) and his side's vehicles and squads near him are marked for your side for 45 s.
- Worn-down PB squads close together join into one full squad instead of fighting on as stragglers.
- Veteran and elite squads are named on their HUD markers, and an escort call brings your side's best squad nearby, not just the closest.
- Veteran squads: PB infantry squads that kill 2 (veteran) and 5 (elite) enemies shoot straighter, and a bailed tank crew keeps its kills on foot.
- Frag grenades: PB riflemen in a firefight lob a real frag at the soldier or player they are fighting (never at point blank or onto their own men).
- Medics: standing near friendly infantry, a held zone or your HQ on foot slowly heals you and hands you a magazine for your gun once a minute.
- Field tips: once you pick a side, a short tip every few minutes shows you the next thing to try.
- Your infantry escort climbs onto your vehicle when you drive off and jumps down when you stop or a fight starts.
- Forward observers: infantry that spot a valuable enemy vehicle call their side's guns onto it.
- Lay your own anti-tank mines (`pb_mine` or the PB menu) from your side's supply; their kills count on your career.
- Field repair: park next to a friendly infantry squad and they patch up and rearm your vehicle (once a minute, out of fire).
- The war map shows minefields in their side's colour and wrecks worth salvaging.
- Salvage: walk up to a wreck (or have infantry nearby) to strip it for 15 % of the vehicle's price in supply for your side.
- Crews bail out: when an AI vehicle is knocked out, its surviving ACF crew climb out of the wreck and run for home. A veteran crew that makes it back takes the base's next vehicle, veterancy and all.
- Minefields: once a held zone is fortified, its engineers bury anti-tank mines on the enemy approach. Hostile vehicles, players' included, set them off; once one blows, enemy vehicles route around that field for 10 minutes. Enemy infantry defuse mines they reach, and a shot mine goes off where it lies.
- Enlist your own ACF vehicle (`pb_enlist` or the PB menu): bases build copies of your design for the war; every kill a copy makes earns you a design assist, and the Garage shows each design's kills and losses.
- Vehicles built with ACF's suspension tool roll on round wheels even on servers without the Make Spherical addon (they scraped along on flat plates).
- Armies field tanks again on maps where earlier sessions had written off every vehicle type: those write-offs now last one session only.
- Contracts can target an enemy squad's officer when the enemy has no vehicle worth one.
- Barrages and missiles blow fortification barriers apart, opening the lines of sight they blocked; the zone rebuilds them over time.
- Officers: every AI squad is led by a gold-tinted officer; kill it and the squad breaks and falls back for 30 seconds, and your side earns a bigger bounty.
- The Campaign card lists the last five completed contracts: who took out what, for which side, and the reward.
- Spot assists: when a vehicle you spotted is destroyed by someone else while still marked, you earn career score.
- Spotting an enemy sends your wingman vehicle and escort squad after it for 30 seconds, then they come back to you.
- Wingman: on a side, ask for armour (war map right-click, or pb_request_armor) and the nearest free friendly vehicle follows and fights beside you until you dismiss it.
- Spotting works on middle mouse with no setup (change it with pb_spot_key, 0 = off), and enemy infantry squads can be spotted too.
- Spotting: bind a key to pb_spot and press it at an enemy vehicle; your side hears about it, its AI general learns of it, and it is framed in orange on every HUD for 15 s.
- The war map shows fortification barriers, and its right-click menu can request (or dismiss) an infantry escort.
- Base alarm: when enemy vehicles get inside your side's base perimeter you hear about it and the HUD flashes BASE UNDER ATTACK.
- When a day is won, everyone hears the best soldier of the day, and each player gets their own kills and score for the day.
- Kill streaks: every third vehicle you kill without dying banks a free strike for the war map (no supply needed); the HUD shows your streak and banked strikes.
- Supply drops: every new hot zone gets a supply crate under a smoke column; the first side to reach it uncontested gets 250 supply (pb_supply_drop), marked on the HUD and the war map.
- Your career title shows on your HUD with your score and progress to the next title, and in front of your name in chat.
- Veteran and elite crews show gold bars above their HUD marker and say so in their label.
- Veteran crews: an AI vehicle that keeps scoring kills fights a tier better at 2 kills and two at 5, and its side hears about it.
- The HUD shows which side is about to win the day and how long it has left.
- Victory: a side that holds three quarters of the zones for 3 minutes wins the day (with a 1-minute warning), and the war starts over with the campaign's armies (pb_war_rounds 0 turns it off).
- Contracts: your side is offered the enemy's most valuable vehicle as a target, marked in gold on your HUD and war map; destroying it pays your side half its price and counts on your career.
- Player careers: your kills build a record and a title (Private to Colonel) that last across maps, and each kill on an enemy of your side earns your side supply.
- A side buys a rifle squad for every transport or IFV that has none, so carriers drive loaded.
- A vehicle's smoke launchers now blind the AI too: enemies lose sight of it behind its smoke.
- Soldiers prefer to escort (and ride) transports and IFVs over tanks.
- PB Command shows the campaign: the day and every army's wins, losses and rank.
- Defensive fire: a side shells enemy vehicles taking one of its zones when none of its own are near; every barrage and smoke screen now shows on the war map until it ends.
- Campaign: armies come back map after map with their names, colours and win/loss record; winners field aces, beaten sides regulars, and each war's end scores the day (pb_campaign_reset starts over).
- Fortifications: held zones and bases slowly grow concrete barriers facing the enemy, from spare supply; tanks go hull-down behind them and soldiers take cover there.
- Commander mode: on the war map, tell your side to push or ignore a zone, and right-click to call a barrage or smoke screen from your side's supply.
- Mounted infantry: soldiers escorting a vehicle now ride on its hull while it travels, so they keep up with the armour, and jump off when the shooting starts, when they arrive, or when their ride is hit.
- Off-map support: when a general sends its army in, it can spend supply on a smoke screen that hides the attack from the defenders (the AI really cannot see through it) and, against a strong defence with no friends nearby, an artillery barrage on the objective.
- Platoons: vehicles sent to the same objective now travel together on one road, the ones in front easing off so the group arrives as one, and leapfrog once they meet the enemy. The HUD and war map show them as "column".
- New war map: PB Command's Battlefield area now shows the whole war from above, with every base, zone and unit live, what each unit is doing, and where the fighting is. Click a zone to make it your side's objective. Scroll to zoom, drag to pan. Bind it with `bind m "pb_menu battlefield"`.
- A side no longer scraps a healthy, freshly bought vehicle to free a slot for a rival whose replacement is already on its way.
- Generals keep chasing an enemy they lost sight of while it is still believed worth it, and drop the chase once they look and it is gone, instead of forgetting it after a few seconds.
- Vehicles learn the spots where they got hung up on the ground, not only where they hit a wall, so later vehicles spawn and route around them.
- Vehicles leapfrogging toward the enemy now cover by position: the one a bound ahead waits for its friends while they close, then moves on, and never waits on a friend that is stuck.
- A holding vehicle whose gun is blocked by cover edges forward until its gun clears, and gives up after a hull length instead of nudging on a timer.
- A side stops singling out a shooter once it has made that shooter pay back what it cost, instead of carrying the grudge on a timer.
- A side holding the hot zone no longer scraps a healthy vehicle and buys it straight back again and again.
- Vehicles stay alert as long as whoever shot them is still out there, and relax as soon as the shooter dies or leaves, instead of on fixed timers.
- A base that loses a vehicle stays angry at the player who hit it last, however long the fight took.
- A squad that loses its tank to speed takes up the next nearby vehicle straight away instead of standing off for a minute.
- PB remembers where vehicles got stuck for good on each map: later routes avoid those spots, and a new war never puts a base yard beside one.
- Gunners stop staring at the corner a tank drove away from, and keep their guns on one that is still hiding there.
- A tank finished off by a player or squad is credited to whoever hit it last, so the side hunts the real killer even after a long fight.
- Squads take cover from a vehicle that is hunting them (aiming at them or killing their side) and keep moving past one that is busy elsewhere.
- Vehicles keep their front armour and guns on the spot a hidden gun fired from while it is still there, even as they move, and escorts keep the side away from it.
- On infantry maps, ground where squads were cut down stops being avoided once later squads cross it unharmed.
- A vehicle being picked off by a gun it cannot see moves after the third hit at the same spot, however slowly they come, and moves again if the gun finds it at the new spot.
- A hidden gun that keeps firing from one spot stays a target for the vehicles it hit; once it relocates they stop shooting at where it was.
- A vehicle under fire turns its guns on whoever is hurting it in proportion to the damage done, not for a fixed few seconds after each hit.
- Gunners focus whoever has been killing their side: a player, squad or vehicle with a body count draws every gun in reach, and that pull fades once it stops.
- Generals steer clear of objectives that have been bleeding their troops, and stop sending vehicles where earlier ones got stuck for good; both fade as later troops get through safely, instead of after a fixed time.
- Each side remembers where it lost troops and routes its vehicles around those kill zones; every vehicle that gets through a spot safely makes it trusted again.
- A general that decides infantry is the answer no longer has to wait for a tank to die first: it sends an idle vehicle back to base and fields squads in its place (it always keeps one vehicle).
- Generals no longer single players out: anyone, player or AI, who keeps killing a side's troops becomes that side's priority target, and a player who stays out of the fight is left alone. Players are only known where a side can see them.
- Generals read the battlefield: on cramped maps they lean on infantry and anti-tank teams, on open ground on tanks and artillery, and on a struggling server on the cheaper soldier; what they learn is remembered per situation and per map.
- Infantry that cannot keep up with the vehicle it escorts lets it go and joins the fight instead of trailing it across the map.
- Each general remembers why its attacks on a point failed (what killed its troops) and commits a force that answers it next time.
- The generals now weigh infantry against vehicles by what each actually trades: against tanks they may answer with masses of anti-tank teams instead of another tank, and against a heavily held point they lean on armour instead of feeding in infantry.
- A vehicle stuck on a lake bank pulls forward up it instead of reversing into the water.
- On maps where vehicles cannot get around, bases fight an infantry war instead: the vehicle slots they cannot fill become extra rifle squads, and vehicle types that keep getting stuck are no longer bought again.
- Vehicles boxed in by water back off and find another way instead of steering into the lake, and dodge obstacles toward dry ground.
- Vehicles told to hold a spot that lies in water hold the nearest dry ground instead of driving in and drowning.
- A vehicle trapped in a pit is given up on after 4 minutes instead of circling in it for the rest of the battle.
- Vehicles steer around ground where one of them flipped, instead of rolling over on the same slope again.
- Commanders stop sending vehicles one after another to hunt at a spot the last one could not reach.
- A vehicle that rolls over in a corner teaches its model to take corners slower, on that map from then on.
- No hitch when the first infantry squad of a war spawns on maps without player starts (Empire maps).
- No hitch on the first infantry missile of a war: its models, sound and warhead are loaded at map start.
- A side that has fallen behind gets its share of vehicle slots back sooner, so it can rebuild instead of saving up
  supply it cannot spend.
- Infantry squads with nothing else to do now join their general's hunt for enemy infantry instead of standing at
  their base.
- Vehicles that back out of water keep reversing until they are clear of the bank, instead of turning around at the
  waterline and sliding back in, and routes avoid a shore where a vehicle just got wet.
- Vehicle routes no longer jump gorges between two points of a mountain road.
- A vehicle that flips while you are watching is no longer written off after 16 seconds: it gets its righting help once
  out of sight.
- Vehicles no longer drift off causeway edges at corners, and one that got wet plans a fresh dry way on instead of
  heading back across the same water.
- On rolling maps the vehicle route network has fewer gaps: a gentle rise between two route points no longer splits them.
- Vehicles stop driving back into flooded hollows: route shortcuts check the ground for water, not a line above it.
  A vehicle stranded on a small patch of the route map heads for the main network instead of straight at its goal.
- Vehicles no longer cut across streams: the shortcut past a waypoint checks the whole way for water, and routes
  avoid links that cross a creek between two dry spots.
- Wars start on maps whose ground is far from the map center and has no player spawns (emp_fuel_a3_2013): PB reads
  the map's capture and resource points to find where play happens.
- A vehicle that drives into water backs straight out the way it came instead of turning around (which took it
  deeper down sloping banks).
- Lanes for wide vehicles need dry ground under the whole hull, not just its center (lake edges).
- Vehicles no longer spawn facing off a ledge: a spawn spot's way out must have ground under it.
- Vehicles stop at the top of a cliff instead of driving down it to an order spot at its foot.
- Wars start on maps with no player spawn points (emp_blackmountain): PB's own navigation was being built on the
  outside roof of the map, so no base fit anywhere. Bases on sloped ground are no longer rejected as blocked.
- Big armies keep a smaller reserve at home (15 % instead of 25 %): in the toy war it trades better and holds as
  much ground.
- Generals answer raids on their zones with more of the army nearby and stop over-valuing far zones: in the toy war
  they trade better and hold slightly more ground.
- A war no longer puts a base on the edge of a lake or a cliff: its yard must be dry ground. Vehicles that back up,
  slide or get pushed while fighting now see water behind them and brake instead of drowning.
- Vehicles see lakes on maps whose navigation has no point in the water (gm_construct): every water check was
  off there, and vehicles drove straight in. Routes also keep wide vehicles off lake edges when there is another way.
- A side at its vehicle limit no longer sits on supply it cannot spend: once it has 1500 of the 2500 it can hold, it trades
  its cheapest idle vehicle (not fighting, never one a player is near) for a clearly better one, at most once a minute.
  Holding the hot zone no longer stops it.
- PB soldiers no longer run on the spot: one that is blocked, waiting or at its goal stands in its stance and
  starts running again when it moves, even while its squad keeps re-ordering it. One stuck for 4 s (on a cliff face,
  off the walkable ground) is nudged to a safe spot and routed again. A new soldier no longer shows a T-pose for its
  first moment.
- Vehicles climbing slowly toward their objective (hills, rough ground) are no longer taken off the field as "stuck"
  after 30-60 s: progress was measured against half a second earlier, so anything slower than ~55 km/h straight at
  its goal counted as not getting closer. Nor is one taking the long way round (out and back on a city block): any
  vehicle still driving counts as alive; one that drives for 3 minutes without getting anywhere is swapped out.
- A vehicle wedged in place (rocking a few metres back and forth) is now carried free or swapped for a working
  one after a minute, as intended: every new route it tried counted as progress, so one sat stuck for the whole war.
  A vehicle that is not getting anywhere also stops halting to cover its friends (bounding overwatch) and keeps
  driving. A vehicle type that wedges like that twice on a map is not bought there again while other types exist.
- Ghost travel (`pb_ghost_travel 1`, still off by default) no longer drops vehicles under city maps: a ghost found the
  ground through roads the trace passes through and sank floor by floor; it now rides and sets down at its route's
  height. A ghost cutting a building corner is no longer recycled as lost.
- A vehicle that woke from dormancy with its engines still off (fuel to spare, nothing wrong with them) switches them
  on again within a couple of seconds instead of sitting dead until it is recycled. An engine that lost its link to
  the fuel tanks on its own parent is paired with them again first; one whose engine or fuel was shot out (a mobility
  kill) is left as it is, and the stall log says so.
- A vehicle set back on its tracks on a slope it cannot hold, rolling straight back over, is given up after 16 s upside
  down in all instead of a fresh 16 s per roll (seen: 74 s of flip, right, flip).
- Two vehicles bounding forward under fire now really take turns: some pairs halted to cover each other at the same
  time and went nowhere (seen: 31 s), because turns followed their id numbers.
- A stuck vehicle is no longer hidden from the stuck watchdog by halting to cover a friend (seen: 59 s in place), nor by
  being re-ordered to the same spot again and again (seen: 95 s): it is carried free or swapped as intended.
- On a dedicated server the war is no longer cut to a quarter of its size while the server runs fine: the load
  governor took the normal ~30 ms gaps between batched ticks for lag. Only a hitch a player feels (50 ms) counts now.
- A side that is being beaten rallies: it earns up to 75% more income until it is back in the fight, and a side that
  holds far more than its share pays upkeep for it (up to 15% less). Both are announced. `pb_comeback` sets how strong
  it is (0 turns it off). Nothing about how well either side shoots or drives changes.
- **Start war** replaces "Start a war here": the two armies stand equidistant from the centre of the map on an axis
  the war picks (different from war to war), at the height you are aiming at, so a map with separate areas at very
  different heights starts the war on the level you look at. The PB Command button and `pb_war_start` both do this.
- Vehicles no longer sit staring at a wall. One grinding its nose on a wall, or pushing into one while turning toward an
  enemy, now counts as stuck and backs off; a vehicle with no reverse gear rolls back on full lock instead of driving
  into the wall again, and one wrongly marked as having no reverse finds out it does.
- Several setting descriptions said something the code does not do; they now match it (`pb_engage_range`,
  `pb_budget_ms`, `pb_at_range`, `pb_at_cooldown`, `pb_governor`, `pb_stingers`). A saved base can no longer set a
  spawn exclusion below 500, the setting's own minimum.
- The Settings page keeps up while it is open: a setting changed by another admin or from the console shows its new
  value (not while you are dragging it). The Bases page's roster list is read-only for non-admins like the rest.
- Every Settings slider now covers its setting's full range (several stopped short: 64 vehicles of 128, a 180 s capture
  time of 600, ...), so a value set from the console no longer snaps back the next time someone drags the slider.
- Changing a performance, debug or maintenance setting (load governor, vehicle lanes, faked drive, the debug recorder,
  ...) no longer posts a server chat line to every player; gameplay settings still announce their change.
- Turning `pb_vnav` off takes effect at once (vehicles stop routing on the lanes); turning it on mid-session builds them.
- A mistyped `pb_nav_source` (or one in capitals) now warns once and builds the best graph it can, instead of silently
  falling back to the coarse grid.
- Spare infantry squads now join the zone the general is actually attacking (or rallying at) instead of a zone the
  commander ranked on its own; while the general holds, they stay put. New vehicles face that zone as they spawn.
- A general no longer holds its army back waiting for reinforcements while the vehicle cap is already filled by
  vehicles still being pasted: it now sees the cap exactly as its commander does.
- When the automatic difficulty sharpens or eases a side mid-war, its vehicles already in the field follow at once
  (aim, reactions, retreat rules); they used to keep the difficulty they spawned with until they died.
- Parts a builder froze on purpose stay frozen when PB hands a faked vehicle back to physics (fake drive used to wake
  every part).
- A vehicle whose gearbox is a chain of boxes no longer fails its drive self-test and gets refunded: the test now puts
  every box in first gear, as spawning does.
- A vehicle that changes its mind about a route no longer gets its new path overwritten by the answer to its old
  request (lane and road routes could land out of order).
- A new vehicle type picks its first routes from what every vehicle of its size learned about getting to that part of
  the map, instead of a fixed guess, and then learns its own.
- Big maps get more fronts: the auto zone count grows with the distance between the bases, up to twice
  `pb_zone_count` (14 instead of 7 on a bigcity-sized war), so a map-wide war has something to fight over all along.
- Held zones are forward supply depots: a zone a side holds and nobody contests repairs, rearms and refuels that side's
  vehicles, and players not at war with it, inside the zone's radius. Taking ground now keeps an army in the fight.
- A PB vehicle that runs dry but is still whole falls back to its side's nearest supply point (a held zone near the
  front, or home if nearer), rearms and rejoins; a badly hurt one still goes home to be recycled.
- The generals' radio says when one of their vehicles rearms at a held zone (with faction intel on), and the rival
  answers when it saw the rearm, and then really does go for that zone for two minutes: a forward depot spotted
  in use is worth taking out.

### Weighs less
- How each vehicle drives (top speed, acceleration, climb, pivot rate, braking, turning circle) is remembered per map across sessions,
  so a new session's first vehicles already plan corners and fake-drive on measured numbers.
- Vehicles build over several seconds: after a part that took long to create (an ACF crew seat or gearbox can take
  20-110 ms), the paster rests for as long as it overran, so slow parts never come back to back.
- Soldiers nobody can see (out of sight behind buildings, or far away) walk their path without the engine's NextBot
  movement, which was most of a soldier's cost: live, 44 soldiers had held the frame rate near 6 FPS.
- Vehicles no player can see skip physics: PB drives them itself from each vehicle's engine, mass and tracks, and
  hands them back to physics as soon as anyone could see them (`pb_fake_drive_unseen`, opt-in, off by default). Live A/B: freezing
  three vehicles' physics alone took a war from 12.5 to 15.9 FPS on a listen server.
- Soldiers' movement costs less than half as much per tick: no behaviour coroutine, and the engine path follower runs
  5 times a second instead of every tick.
- Parked vehicles go dormant: frozen, engines and turrets off, one look around a second; they wake on orders, targets,
  hits or being moved (`pb_unit_sleep`).
- Calm turrets are switched off after resting (ACF slewed every active turret every tick); turrets aim at 2 Hz when
  there is nothing to fight; the gun handler only runs while firing; health is kept by events.
- One spatial grid for every "who is near" question (vehicle and soldier sensing, the friendly-fire check, zone
  capture): linear in army size, measured by `tools/bench`.
- Soldiers think only when they have something to do, and are not animated when no player could see them.
- Load governor: PB fields fewer vehicles and soldiers while the server is lagging and more when it recovers
  (`pb_governor`).
- Stuck vehicles nobody can see are carried on along their route instead of being deleted and pasted again.
- The first infantry squad of a war no longer freezes the server for over a second: PB soldiers are warmed up at map
  start too (live: the first squad's spawn tick went from 1229 ms to under 30 ms).
- Target choice traces only the candidates that could still win (about half the line-of-sight traces in a firefight).
- Vehicles parked in a hold and already facing the enemy steer 5 instead of 15 times a second until they need to turn.
- Vehicles far from every player, with nothing to fight, also run their turret and gun bookkeeping 2.5 instead of 10
  times a second (a new target switches them back at once).
- Vehicles far from every player steer less often while they are on course (5 instead of 15 times a second); any
  real turn, contact or obstacle brings back the fine steering at once.
- Ghost travel (off by default, `pb_ghost_travel 1`): unseen vehicles ride their route frozen.
- Measured, not guessed: `docs/MODEL.md` (the problem written down, lower bounds per feature), `docs/BENCH.md`,
  `docs/PERF.md`, and live probes (`pb_live_report alloc / gc / gcspy / hitches / calib / war`).

### Looks and sounds better
- **Unit markers** (`pb_hud_units`) sit on the vehicle or soldier itself: each follows its entity live while your game
  has it, and the server's position (now twice a second, from the hull or the squad's lead soldier, not the squad's
  centre) otherwise. Point at a marker for a card with its side, type and tactic, orders, health and distance; markers no longer pop up
  text on their own when you are near.
- **PB Command**, the new menu: a dark instrument-panel window with six clearly labelled areas (Command, Forces, Garage,
  Battlefield, Tuning, Systems), live telemetry in the header, toggle switches and cards for every setting, and the
  performance shortcuts in their own card. Open it from the context menu: hold C and click **PB Command**, or right-click
  a PB base or zone to jump straight to it. The `!pb` chat command is gone (`pb_menu [area]` still works in the console).
- Soldiers hold, aim and fire shotguns as shotguns, and AR2s fire with their own gesture, instead of SMG poses.
- Treads and other small parts stay visible at any range. PB's two visual shortcuts are now opt-in settings, off by
  default: `pb_detail_lod` (far vehicles skip small parts) and `pb_render_trim` (hide props under a visual mesh).
- The distant war: far gunfire, vehicle deaths and firefights flash on the horizon and are heard after the real sound
  delay, from the right direction (`pb_ambience`).
- Capture stingers: your side taking or losing a zone plays a short radio cue (`pb_stingers`).
- Your side's radio: contact, unit down and displacing calls, only to your side's players (`pb_radio`).
- Aggro countdown: factions hostile to you, and for how long, on the HUD.
- PB missiles have a model; PB vehicles with a visual mesh are drawn once, small parts culled at distance.

### Fights smarter
- PB vehicles now fight a player in a vehicle: a seated player reports noclip movement, so PB never took them (or their tank) as
  a target, and they could not hold or contest zones. They now aim at the tank's ammo, engine or gun (Veteran and up) or its
  hull, never the seat; lead from the hull's movement; weigh every candidate before tracing the best six instead of only
  the six nearest; and answer a player who hit them from out of sight.
- Every difficulty leads moving targets fully (Recruit and Regular aimed short of anything driving), and automatic
  difficulty no longer eases a side below Veteran.
- Generals fight for connected territory: a zone next to ground they already hold is worth more to them than an
  isolated one deep in enemy land, so the front grows outward instead of jumping (sim: more zones held, better trades).
- Generals no longer all play alike: each base's general draws a doctrine for the match, one its opponents are not
  playing and, over time, one that has won assaults on this map, and announces its style to players (also in the console): standard, raider (more cheap vehicles out taking empty zones), hunter (chases smaller, older sightings) or
  prober (probes better-held zones).
- Anti-tank soldiers are their own unit: small anti-tank teams bought separately (they cost more), with limited
  missiles, a slower cadence, gunner aim error and many `pb_at_*` settings; rifle squads no longer carry launchers.
  With `pb_squad_mixed_at 1`, a big rifle squad (6-8) carries the one or two launchers its composition chose, not an
  extra one per four soldiers.
- Infantry close to about half their weapon's range and kill each other faster (`pb_infantry_damage`, default 2).
- Anti-tank rockets penetrate about 380 mm (ACF HEAT), up from about 40-70 mm.
- Range by weapon: shotguns close, pistols short, SMGs mid, rifles far. Anti-armour and anti-air soldiers, and vehicles with any gun but a machine gun, engage anything they can see.
- Player contraptions with loaded ACF ammo are targets (`pb_armed_hostile`); one that runs dry is dropped.
- Guns above 30 mm save their rounds for vehicles and anti-armour soldiers.
- Infantry missiles are a guided SMAW (82 mm HEAT, command to line of sight) against ground targets and a Stinger (FIM-92, infrared proportional navigation) against aircraft, with limited turn rates: they can miss.
- Ping an objective: the zone you aim at is worth 2.5x to your side's general for 2 minutes (`pb_ping`, PB menu).
- Request an escort: the nearest friendly infantry squad comes and follows you (PB menu, `pb_request_escort`; again to dismiss).
- Insert AI: give your own ACF vehicle (with an AIO controller) to your side's AI; get in or recall to take it back (PB menu, `pb_ai_insert`, `pb_ai_recall`). PB never deletes it.
- A vehicle hit three times by something it cannot see pops smoke and relocates sideways out of that gun's lane.
- Bounding overwatch: near the enemy, vehicles advancing on one objective take turns, half moving while half covers.
- Formations: an attack goes in as a wedge with its heaviest vehicle at the point.
- Scouting: while an attack gathers, a light tank watches the objective from 2500 u out, so the general knows what is
  there before it commits.
- Armour backs up its infantry: vehicles prefer whatever their own soldiers are fighting right now.
- Infantry screen armour in close terrain: in streets and woods, a squad escorting an advancing tank walks ahead of
  it to find the rocket team first, and drops back behind the hull once shooting starts.
- Fire support: artillery (SPGs) in an attack wave stays back on the friendly side of the objective and shells it
  while the tanks go in, instead of driving into the zone with them.
- The PB Menu's problem list and its fix and link buttons are translatable too (by problem id); rows that show live
  values stay in English.
- HUD and PB Menu text can be translated: `resource/localization/en/pb_npc_bases.properties` (generated by
  `tools/l10n.py`) holds the English phrases; copy it to another language folder and translate the right-hand side.
- HUD size (menu slider, `pb_hud_scale` 0.75 - 2): PB's HUD text and zone markers scale together.
- Colour-blind safe HUD colours (menu: "Colour-blind safe faction colours", `pb_hud_colorblind 1`): factions are drawn
  from the Okabe-Ito palette, which stays apart under red-green and blue-yellow colour blindness.
- Tactics labels (menu: "Label each vehicle's tactic", `pb_hud_tactics 1`): every vehicle marker says what it is
  doing: engaging, overwatch, bounding, hull-down, breaking contact, staging, assault, evading, stuck...
- Hull-down: a vehicle holding ground with a known threat moves to a nearby spot where its gun clears a crest and its
  hull does not (Regular and up; a few traces a half-second while it searches, none once found).
- Vehicles watch where their side last saw the enemy: turrets face known contacts before they appear.
- Zones are contested only by comparable power: one soldier no longer freezes a zone four tanks hold.
- Hunting squads are leashed to where the hunt began: a vehicle backing away cannot drag them across the map.

### Added
- **Enable by pack:** each base's Roster (PB menu, Forces) has a Pack picker. "Only this pack" ticks every vehicle of one ACF pack, "Add this pack" mixes in another, then Apply changes. Give two bases different packs to watch those packs fight each other.
- Hot zones: every 5 minutes the war names one contested zone that every side wants (announced, orange frame and
  "HOT" on the HUD), so the front keeps moving. `pb_hot_zone` sets how long each lasts; 0 turns it off.
- **Supply depots:** every base keeps glowing supply crates by its HQ. Park within `pb_resupply_radius` (600) of a base you
  are not at war with and your vehicle is repaired, rearmed and refuelled for free, as often as you like (not while it is
  being shot). A PB vehicle that went home out of ammo is rearmed there and goes back to the fight instead of being
  recycled. `pb_resupply 0` turns depots off.
- **All settings in the menu:** PB Command > Tuning ends with an "All settings" card holding every server setting not
  already on the page, so nothing customizable needs the console.
- Everything for developing the mod now lives in `dev/`; `python dev/tools/package.py` builds a clean copy with only
  what players need.
- The two generals trash-talk each other on a fading HUD radio feed (not the chat box; shown with `pb_hud_intel`, off by default); every line says what that general really just decided (next target, attack, capture, retreat, hunt). `pb_banter`, `pb_banter_gap`.

### Fixed
- Vehicles no longer get thrown when you look at them: a vehicle PB moved while nobody could see it could sink a corner
  into a slope or a dip, and physics shot it out the moment it was handed back. It is now lifted clear first. Fort
  barriers no longer rise into a vehicle, prop or player standing on their spot.
- `pb_max_units` is a hard limit: the hot zone's extra vehicle no longer goes over it, lowering it (or a smaller war)
  hands back the extra vehicles one at a time instead of waiting for them to die, and giving the AI your vehicle at the
  limit makes your side hand back a calm one for it.
- Fort barriers stand along their ring as a wall; they were turned 90 degrees, end-on to the enemy.
- Smoke blocks sight: PB soldiers saw through every smoke cloud, and nobody saw a barrage's or a supply drop's smoke at
  all. Now soldiers and vehicles are blind through PB's smoke screens and through ACF smoke clouds (rounds and launchers,
  anyone's).
- Mounted infantry: riders no longer keep walking (and sinking into the hull) while carried; they get off onto clear
  ground outside the vehicle instead of under it or inside a slope, stand upright instead of keeping the hull's tilt, and
  move with their own movetype again. A squad whose vehicle vanished under it gets off instead of riding forever. Crews
  bailing out of a wreck land on clear ground the same way. Soldiers turn to face a target before firing at it.
- The general no longer stops for a tick when a vehicle that is still spawning has no position yet (the vehicle-recycle check read its position).
- Vehicles remember how their type drives: top speed, pivot rate, braking and turning circle measured by one vehicle
  are used by the next of the same type from its first corner, and by PB's background driving (which read these numbers
  but nothing ever wrote them).
- Wars start map-wide: the armies stand most of the drivable map apart around its middle (they were never more than
  8000 u apart, around the crosshair), and the zones between them spread to match.
- Factions keep their plans to themselves: no more "you are being hunted" warning, and the generals' banter is
  opt-in (PB menu > Tuning > HUD > Faction intel, `pb_hud_intel`). Players are hunted
  harder: a side that knows about you hunts you first, on foot or not, and keeps after you for 30 s after losing sight.
- Vehicles stop ramming walls while their route is worked out: when the way ahead goes through a wall, a straight
  try is dropped for a planned route at once and the vehicle waits for it, instead of sidestepping and turning back
  into the same wall.
- A vehicle part with a broken (NaN) position no longer breaks the "who is near" grid for everyone.
- Vehicles stop shooting over infantry: soldiers are aimed at low (a high shot still hits, a low one bursts at their
  feet) and the main gun waits until it is on a soldier, not on a vehicle-sized circle around him.
- Bases stop spawning vehicles where they cannot get out: a vehicle that has tried to leave its spawn for 45 s marks
  that spot bad at once, and the spot search then looks further out instead of offering the same walled-in spots
  (seen on bigcity: generation after generation stuck in one yard).
- Vehicles drive with far fewer inputs and stay on the road: throttle is pressed once and held, speed is kept with the
  brake, steering only corrects when the vehicle would really miss, and corners are planned: brake on the straight
  before them and start the turn early, from each vehicle's own measured braking and turning circle. On a three-corner
  test route: one throttle press instead of up to 41, 2-4 turn presses, at most 92-221 u off the route instead of
  330-1170 u (corners used to be overshot into the wall), and wheeled vehicles arrive in 27 s instead of 50.
- Vehicle wiggle: a turn was held at least 0.3 s even when steering let go, so every small correction overshot and the
  hull swung left and right. Letting go is now immediate; only starting a turn or throttle waits.
- **Soldiers running into corners:** between path updates a soldier steered at a point 150 u ahead on its path, a
  straight line that cut every bend; it now aims shorter (90 or 45 u) wherever that line would leave the path.
- **Soldiers' weapons floated beside them at zero angles:** the weapon is now drawn by your game, merged onto the
  soldier's hand bones, instead of a separate server prop (also one networked entity fewer per soldier).
- **Units clipping through the map, teleporting, fighting under it:** the background shortcuts for things nobody watches
  (vehicles moved by PB instead of physics, soldiers slid along their path) are now opt-in (`pb_fake_drive_unseen`,
  `pb_soldier_fake_walk`, both 0). A stuck soldier is only nudged to a checked spot (inside the world, in reach, ground
  under it), a soldier found outside the world goes back to where it last stood inside it, and a vehicle outside the
  world is recycled. Lifting a stuck vehicle along its route while nobody watches is opt-in too (`pb_unseen_rescue`) and
  now also checks that nobody is looking that way.
- **Vehicles seeing through walls:** a line of sight blocked in the last 3 % of the distance counted as clear (300 u of
  building at 10 000 u), and a target out of sight was still tracked live, so turrets followed you behind cover. Sight
  is now blocked by anything more than 40 u short of the target, a hidden target is aimed at where it was last seen
  (no lead), and an enemy nobody sees only becomes a target if it just shot that vehicle.
- **Vehicles recycled as "stuck" while driving:** the stall watchdog only counted getting closer to the goal in a
  straight line, so a route that first leads away (out of a walled spawn, round a block) looked like no progress for
  60 s. Reaching the route's next waypoint now counts; a wedged vehicle is still caught (repaths do not count).
- **Faked driving (`pb_fake_drive`, and vehicles nobody can see):** a vehicle under an overpass, bridge or roof was put
  on top of it (the ground probe started 360 u up); it now only looks one climbable step above its own ground. Taking a
  vehicle over and handing it back to physics keep its speed instead of stopping it dead.
- **Vehicles that drove off fine and then blew up, or died "randomly":** ACF reads crew G-force from how far a crew
  member moves each frame, and PB sometimes moves vehicles by position (fake driving, the hand-off for vehicles nobody
  sees, unstick and flip lifts). That read as 9+ G, killed the crew, and ACF then destroys the whole vehicle. PB crews no
  longer take G-force damage (shells, fire and spall still kill them); a vehicle you hand back to yourself feels G again.
- A PB vehicle that ran out of ammo was written off on the spot; with supply depots on it now drives home and rearms.
- Every PB vehicle death prints one `[PB-death]` console line (cause, age, time since last hit, fake drive), so any
  death that is not combat stands out.
- Everything you own counts as you: hits from your tank (whether the seat is built into it or not), your chip-driven
  turrets, hand weapons and thrown props make that side hostile to you. Before, a tank whose seat was not part of the
  hull's contraption could shoot PB freely and never be shot back.
- GMod's "Ignore Players" option (ai_ignoreplayers) and notarget now work on PB soldiers and vehicles: they leave such
  players and their contraptions alone.
- Every function PB replaces in another addon (ACF guards, prop protection owner guard) goes through one registry:
  never wrapped twice, put back on shutdown only while still PB's, re-checked every 15 s. Pasting no longer resets
  another addon's `DisablePropCreateEffect` setting.
- No spawn camping: AI units leave enemies sitting in their own base alone unless those enemies fight back.
- Soldiers point their weapon at what they shoot, run with the gun up while fighting, and keep animating far
  away while you can see them.
- Opening the PB menu to every player (`pb_menu_admin_only 0`) no longer lets them despawn everything or end the war:
  those stay admin-only, and debug tools stay superadmin-only.
- PB soldier deaths no longer fill GMod's kill feed; PB's own feed (optional) sits top left, under the scoreboard.
- You can hurt PB vehicles and soldiers near their base again: the base safe zone is now spawn protection
  (`pb_safe_zone_time`, 20 s) instead of permanent invulnerability while they stay home.
- Ending a war no longer deletes bases you placed yourself (or their saved copy); `pb_war_end all` still removes
  every base.
- Nothing collides with a base any more; you can still press E on it and pick it up with the physgun.
- No more ACF `CheckLimit` errors when a PB vehicle's baseplate seat is regenerated.
- Vehicles wiggle less: they steer with as few presses as possible, drive straight until they must turn, and stop
  pulsing the throttle at a speed cap.
- Vehicles route on maps with height: bridges, underpasses, ramps and car parks are separate floors; a waypoint
  under a bridge is not reached from the deck, and shortcuts never cross a canyon or leave a deck.
- PB infantry take real ACF damage (`pb_soldier_acf_damage`, default 4x) and are no longer launched by blasts and fragments.
- Soldiers run at full speed until they are close to their goal.
- ACF guns and explosions now hurt PB infantry (they had no physics object, which ACF needs to deal damage).
- Map-wide wars on big open maps: when the map's own nodes or navmesh do not reach every base, PB uses its own driving
  grid (built in seconds, sized to cover every base) instead, and vehicles spawn on any clear ground near a base.
  PB no longer suggests generating a navmesh, which froze the server for minutes.
- Infantry stood still with an order (since the idle-soldier optimisation); they move again, in short legs along PB's
  own path where the map has no usable nodes.
- Destroyed vehicles no longer keep driving: a vehicle out of ammo dies at once; one with half its mass or half its
  crew gone, no driver or gunner left, or no working engine or gun dies after a short grace. Wrecks are cleaned up a
  few parts per tick instead of all at once.
- Vehicles build in over a few seconds at a small share of each tick instead of in one burst.
- `pb_max_units 0` now means no vehicles (it still allowed one; with two bases the fair share also handed one out).
- Saved bases could be lost: a base spawned or changed in the first seconds after a map load (a perma-prop addon
  restoring its copy, a fast admin) saved over the previous session's file before PB had read it.
- Pasting ACF parts no longer logs "entity modifier mass" errors (ACF-3 passed an unknown mass on; CFW threw).
- In-engine test suite (GLuaTest, `tools/gluatest_ds.py`) for settings, CFW data, faked drive, scheduler, bases,
  persistence and water; not shipped in the Workshop package.
- The war HUD and menu show how many vehicles a side can field now (server cap, lag governor and fair share), not its paper cap; Escape closes the PB menu.
- A finished war no longer leaves its bases' infantry and planning memory (and the dead vehicles it named) in memory.
- Vehicles no longer wedge against their own base's console right after spawning: routes steer around it.
- The vehicle cap is shared fairly between the bases: one side could fill it and leave the other with nothing for good;
  a side over its share now hands back a parked vehicle no player is near.
- Vehicles that cannot swim no longer drive into water: the look-ahead probe and the waypoint shortcut check for it
  (free on maps without water).
- Vehicles that keep getting stuck on a map are bought less: each vehicle that needs the unstick hop counts against its
  type, each that reaches its goal cleanly counts for it, and a type that keeps stalling leaves the roster for that map.
- Parked vehicles (holding, hull-down, overwatching) were treated as stuck while they turned to face a threat: the
  watchdog reversed them, dropped their route and sometimes rebuilt them.
- PB tanks took no damage from anyone (ACF treated their owner-less parts as world on impact).
- War bases were placed under the map on some maps, and not where the player aimed.
- Vehicles drove into water, spawned into it, and rebought types that never moved.
- Tanks pasted on ACF dev lost their links; PB reads both ACF link formats.
- Prop protection (Nadmod) deleting owner-less parts; the paste fallback freezing the server.
- Steering oversteer and input spam; vehicles that cannot reverse; endless retry loops (bounded attempts with learned
  tools per vehicle type, saved per map).
- Corpses piling up; soldiers' weapons and animations.
- Save files are validated on load: a damaged file is set aside, never crashes or hangs the server.

### Server owners
- The live-testing and profiling tools are no longer part of the mod players get (`lua/pb/dev/`, loaded only with
  `pb_dev 1` or `data/pb_bases/dev.txt`).
- Non-admins cannot toolgun, use properties, gravity-gun or unfreeze PB vehicles, soldiers, bases or zones.
- Stalemates: a general that fails to take an objective tries a different one instead of feeding waves into it, and an
  army that cannot grow any more attacks with what it has after 5 minutes without progress instead of waiting forever.
- Players in noclip, spectating or in god mode no longer hold or contest capture zones.
- Body-shielding: a friendly player standing in a vehicle's line of fire makes it hold fire for 4 s, then move
  sideways for a new angle (it never shoots through you, and it no longer waits forever).
- Waiting out the hostility timer and attacking again no longer starts from scratch: each repeat within 10 minutes
  adds a minute (still capped at 5 minutes); 10 friendly minutes clear the record.
- If errors keep escaping PB's tick, PB pauses itself for a minute (longer if it keeps happening), says why, and
  resumes by itself. Nothing is removed; it never shuts down for good.
- A PB background task that keeps erroring is switched off for 30 s (doubling up to 10 minutes) and retried by
  itself, with one console line per trip instead of a stack every run, and a note in the PB Menu while it is off.
- Props boxing a base in: the PB Menu's problem list names the base, how many player props sit in its spawn area and
  whose they are, with an admin button that removes exactly those props. PB never shoots or deletes them on its own.
- Renamed: the debug overlay convar is now `pb_debug_draw` (`pb_debug` is the debug status command; the two names
  clashed). Every convar, command and hook is listed in `docs/REFERENCE.md`, generated from the source.
- `docs/EXTENDING.md`: PB's hooks with their arguments and how to add tasks, behaviours, settings, text and infantry kinds.
- `docs/ARCHITECTURE.md` for developers; `docs/REFERENCE.md` also lists every file with its purpose.
- `python tools/check.py --gma`: compile, tests, regression guard, addon.json and a Workshop package build in one go.
