# Total Warfare: the vision

Owner, 2026-12-06. Everything in the mod is built from this page. A feature that does not follow from it is folded
into something that does, or cut.

**Every map is a place someone built and nobody ever lived in. The same immortal souls are reborn into it without
their memories, and take up a war older than any of them can recall.** The game needs life; this mod is where it
comes from. The forces, the war, ACF and the Half-Life look are ways of giving a place a life.

**The core: places forget, souls forget, only the chronicle remembers.**

- *A place* is a map: built by someone, never lived in, reset when the server changes level. It is mortal.
- *A soul* is a persistent named identity: a general, a squad's leader, an ace crew, and each player. It is reborn
  into every new world without its memories. It keeps its nature (how it fights, what it wants), its earned
  strength, and a record it cannot read. Few souls, many bodies: ordinary soldiers are mortal bodies, a few dozen
  souls per world lead them.
- *The chronicle* is the only thing that crosses lives and servers: who betrayed whom, who held which place, who
  killed whom last time. Generals, doctrine, veterans, aces, grudges and the campaign are one thing: a soul and
  its record.

**How the story is written** (the houses-and-betrayals kind): every soul and house wants something specific and the
wants collide; no side is the good side; alliances and betrayals follow interest plus history, so two houses that
bled each other three lives ago distrust each other now without knowing why; named people matter and can fall;
death is not permanent, so the stake is legacy, what the chronicle will say. And it must be heard: names,
reputations spoken on the radio, an enemy who greets a player as if he knows him. The ideas are free to build on;
no other work's names, places or characters go into the mod.

**No dependencies; everything else is an optional module.** Owner, 2026-12-06 22:51: "make acf optional. Let's go all
in on this vision that requires no dependencies but has optional modules." Garry's Mod is the only requirement (its
Half-Life 2 content ships with it). Everything the mod is today, plus the vision, must run on a bare install: soldiers,
vehicles, buildings, the story, the souls. Each outside mod is a module the mod senses and uses when it is there and
never misses when it is not: ACF (and the CFW and Wire it needs) for real armour, guns and drivetrains; SProps for
structure; the Half-Life 2 episodes and Counter-Strike: Source for more content; other NPC, weapon and vehicle bases.
A module makes a thing deeper, never possible: a war without ACF is the same war with simpler bodies. The base version
fights with every Half-Life 2 creature and machine the install has mounted, in large numbers (owner, 22:54: "I want
MAYHEM"), each keeping its Half-Life 2 identity and far better at being it.

**Things other people built.** A mod is the same case as a map: something an author made that never got a life.
Souls use every such thing the way its author meant it, through its own front door (its seats, inputs, hooks and
public functions), never by reaching inside it or replacing it. Three depths, one contract:

1. *Any thing* is read for what it offers (moves how, carries what, shoots what, is hurt how, needs what) from its
   class and base: a weapon is carried and fired, a seat-driven vehicle is driven, another mod's NPC is a foreign
   fighter, the rest is furniture.
2. *A driver per framework, never per addon* (ACF, the vehicle bases, the weapon bases, the NPC bases, Wire, prop
   protection, the big gamemodes), so one driver gives life to everything built on that base. Each sits behind the
   Guard, checks every function before relying on it, and is optional.
3. *A showcase* where a framework's depth becomes story. ACF is the first, an optional module over the Body law:
   real builds run through ACF's own crew, ammunition, fuel and drivetrain; souls as crews whose records set their
   skill; resupply, repair and salvage as things that physically travel; every penetration and cook-off written to
   the chronicle; an ace's vehicle known by name; Half-Life machines given component sheets. Read the
   installed ACF-3 source before each step.

**Alive means five things**, and one test covers them: stand at a random spot on a random map for one minute; you
should see someone with a reason to be there, using the place the way its maker meant it.

1. *Purpose.* Everyone seen is going somewhere to do something, and following them shows it happen.
2. *The place is used as built.* Rooms are lived in, roofs watched from, roads travelled, crossings fought over,
   read from the map's shape (enclosed, high, open, narrow, connected), never from names.
3. *Rhythm.* Things change without the player: quiet and loud, building up and wearing down.
4. *Consequence.* What happens leaves marks, and the marks change what happens next.
5. *It does not wait.* It goes on unwatched; a player can step in, and it notices.

**Quality: it works the way the player expects it to.** Owner, 2026-12-06 20:16: "What separates quality is the
ability for the player to assume everything works exactly as they predict it does, which reduces energy in use so
the fun can be more had." Every effort a player spends checking whether something really works is taken from the
fun. So:

- *One rule for everyone.* The same cause has the same effect everywhere, for a player and a soldier, a tank and a
  strider, on every map. No hidden rules, no special cases, no help for the AI that a player does not get.
- *What it looks like is what it does.* A generated vehicle shows its own armour, plain, with
  no dress, paint or markings; only its side's flag flies over it (owner, 2026-12-13). A part shown is a part that is there and works there (the engine where the vents are,
  wheels where the tyres are, armour thick where it looks thick, a door that looks open lets you through). A thing
  meant as decoration only looks like decoration.
- *It keeps the promises of what the player already knows.* GMod's physics and tools and ACF's guns and armour behave
  as they do everywhere else. Half-Life 2's creatures and machines keep their identity (what each is, what it can do,
  what hurts it, how it gives itself away) and are far better at it than Half-Life 2 ever made them (owner, 22:56:
  "I want them MUCH better than half life 2. Half life 2 is old. It's 2026"): smarter, more aware, working together,
  moving and reacting like something alive. The player is right about what a thing is and surprised by how well it
  does it.
- *Surprise comes from people, not rules.* The souls, the story and the war may surprise; how anything works never
  does.

The test: before acting, a player says what will happen; if the world does something else and he was right by these
rules, that is a bug and goes in the bug ledger.

**Context: a story with a history nobody saw.** A world does not start at zero.

- *Premise.* On arrival the mod writes one from a seed and its reading of the map: for each force an **origin**
  (native: it lived here; sent: dispatched from outside with orders; drifted: survivors of somewhere else; emerged:
  it came up from below) and a **purpose** tied to something on this map (hold the crossing, strip the depot, find
  what is in the tunnels, contain the infestation, get out). A force acts on its purpose, not on "win the map": an
  extraction force leaves when it is done, a native one never leaves, a quarantine holds a line and does not expand.
- *The unseen past.* The same rules that run the live war run the premise forward for some days at coarse grain,
  with no entities. What that run produced is stamped on the map before the first frame: ruins, wrecks, graves, an
  abandoned post, old barricade lines facing the wrong way, places named for what happened there. The marks are
  true because their causes were simulated, not decorated.
- *The outside.* A sent force has a patron off the map with its own agenda and patience: it sends orders the men
  do not explain, reinforces, escalates or recalls. Everything from outside still arrives where it can be watched.
- *Never told, always findable.* The history is learned the Half-Life way: from what lies around, from what
  soldiers say on the radio, from place names and from grudges that shape what a side does next.
- *Kept.* The chronicle persists per map and server. Each session continues the last, so with time the generated
  past is replaced by one that really happened there.

```
Story = Premise(seed, MapReading)          -- who, origin, purpose
Past  = Simulate(Story, days, coarse)      -- the live rules, no entities
Stamp(Past.marks)                          -- ruins, wrecks, old lines, names
Start the live world from Past.end         -- never from zero
Keep the chronicle; the next session continues it
```

**A native guest in any existence.** The mod will be dropped onto servers it has never seen: any map, gamemode,
content and neighbours. It senses a profile of the world (map shape and size, mounted content, gamemode rules,
other addons, tick and entity budget) and each force expresses itself in the best form that profile allows. It
takes the host's rules as given, costs nothing when idle and never breaks the host's game. Half-Life 2 with the
Alyx feeling is how it looks where the content allows; it is the default dress, not the spine.

**Laws** (the kernel; the only code that is not data): be a native guest; use every thing as its maker meant;
everything arrives, nothing spawns; the
world tells you, the screen is the last resort; one body (a body sheet of armour, vitals and weapons for a man, a tank
and a strider alike: TW's own rules on a bare install, ACF's own rules when the ACF module is there); one mind (sense, remember, decide, say it, act); the war leaves marks.

**Parts** (about sixty subsystems fold into these; a feature that is none of them, and no law, is cut):

| Part | What it is | Absorbs today's |
| --- | --- | --- |
| Reading | What each part of the map is good for | nav, sectors, regions, placer |
| Story | Souls and their records, premise, unseen past, chronicle, the outside | director, campaign, events, memory, ruins, generals' grudges |
| Things | What each outside mod's creations offer, and their drivers | providers, caps, foreign, the ACF files |
| Place | What each force does to the map, its own buildings first | colony, kits, forts, emplacements |
| Flow | How things arrive | supply, drops, carriers, resupply |
| Body | What can be hurt and how | ACF vehicles, soldiers, machines |
| Mind | What they know, want and decide | squad brains, generals, intel, doctrine |
| Voice | How the world tells you | voice, banter, ambience, HUD, menu |

A **force** is data filling the same slots (origin and purpose, place verb and modules, flow, body sheets, mind
numbers, voice), so one from any setting plugs in. The Combine graft, the Resistance scavenge, Xen infests.

**Order of work under the vision:** Reading (what the map offers, moving into its own buildings), Story (premise
and the stamped past), then the look, each judged by the one-minute test as well as its frame.

## Half-Life 2 decisions (owner, 2026-12-05)

- **D1. Vehicles:** keep the generated ACF armour, dressed by school, and also field Half-Life machines that
  behave as if built from ACF components.
- **D2. Numbers:** yes. 24 a side in squads of 5 by default, the old numbers as a setting.
- **D3. Menu:** Source-grey, with the Half-Life: Alyx feeling. The same holds for the whole mod.
- **D4. Sides outside Half-Life 2:** purely optional; out of the default war, and each names a school.
