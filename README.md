# Total Warfare Legacy

**Faction wars for Garry's Mod, fought by armies that plan, learn and hold ground on any map.**

![Combine soldiers and prison guards advancing with a Hunter](dev/media/infantry.jpg)

Pick a side, click the ground, and its base and army arrive there: zombies in headcrab canisters, antlions out of the
ground, Combine in a marching column, rebels stepping out of corners all over the map. Do it again with another side and
the war is on. A side loses when its base is destroyed. Press E on a soldier and his squad follows you, or just watch.

It runs on plain Garry's Mod. With [ACF-3](https://github.com/ACF-Team/ACF-3) installed, the armies also field real
physics vehicles with simulated armour, crews and ballistics.

This is the first Total Warfare. It is kept working and small while its successors are built.

## What is inside

- **Soldiers with their own engine.** NextBot infantry with their own movement, aim, morale and squad planning. A squad
  acts on what it has seen or heard, not on where the enemy really is.
- **A squad behind you, or five.** Press E on a soldier to fight for his side and lead his squad, and point where it should
  go. It takes cover around you, rides on your vehicle, and you come back beside it when you die. Zombies follow too.
- **Generals that plan, squads that judge.** A general picks objectives, masses for an attack and keeps a reserve. Each squad
  weighs what its order is worth against the risk of carrying it out, so holding, attacking and falling back come from one
  sum.
- **Vehicles that drive themselves.** Ground vehicles that players built and shared for ACF are decoded, spawned a piece at a
  time, and driven through their real controls: route planning, steering, gunnery with lead and drop, and recovery when stuck.
- **Ground that remembers.** Gunfire, losses, mines and wedged vehicles leave fading marks on the map that everybody's
  routes and choices read.
- **Eighty kinds of army.** Each side is drawn from three parts: how it comes, where more men come from, what it is like.

## Engineering notes

**One graph for a whole map.** Soldiers' routes used to stop at 30,000 floor cells, which cut big maps into islands. Routes
are now planned over regions first and searched inside them after. On `gm_grandurbanjungle`, long marches that have a route
went from 2 % to 99 %.

![Ground a soldier can reach from the first base, before and after](dev/media/routes.png)

**Balance by simulation.** `dev/tools/evenwar.py` plays thousands of wars without the game, using the mod's own squad,
siege and spawning code on ground taken from nine real maps. In short wars every faction wins 46 to 53 % of the time, and in
long ones 42 to 57 %, with no hidden bonus for whoever is losing.

**Work that fits in a tick.** Long jobs such as building a route graph are coroutines that share 2 ms of each server tick,
so a war starts without freezing the server.

**Other people's code is not trusted.** Calls into other addons go through one driver per addon, behind a guard. Values
from players, saved files and shared vehicles are checked and bounded before use. The core names no vehicle addon, and a
check fails if it starts to.

**A gate that takes seconds.** One command compiles every file, runs about 700 headless tests, fuzzes the network messages, fights
a war with faults injected, and checks that the generated reference still matches the source:

```
python dev/tools/check.py
```

## How it fits together

```mermaid
flowchart LR
    Senses["What a side has seen"] --> General
    General -- "orders and their worth" --> Squads["Squads and vehicles"]
    Field["Marks on the ground"] --> Squads
    Squads -- "act in the world" --> World["Garry's Mod"]
    World --> Senses
    World -- "fire, losses, traps" --> Field
    Driver["ACF-3 driver (optional)"] <--> Squads
```

| Path | What it holds |
| --- | --- |
| `lua/tw/` | The mod: about 50,000 lines of Lua |
| `lua/entities/`, `lua/weapons/` | The base, the soldier, the missile, and the tool that places armies |
| `dev/tests/` | Headless tests that run the real files against a small mock of the engine |
| `dev/tools/` | The gate, the war simulator, the packager and the reference generator |
| `dev/docs/` | [Architecture](dev/docs/ARCHITECTURE.md), [how to extend it](dev/docs/EXTENDING.md), [full reference](dev/docs/REFERENCE.md), [everything else](dev/docs/README.md) |

## Install

Put this repository in `garrysmod/addons/total_warfare`, start a map, hold Q and open
**Tools > Construction > Total Warfare**. The [guide](GUIDE.md) covers playing, every setting that matters, and running it on
a server.

## Status

Version 0.23.1 passes its automated checks. The wars themselves were last played in the game with 0.20.0; leading soldiers,
coming back beside them and dressed armies came after that and have been tested outside the game only. The pictures are from
development builds of December 2026. Known defects are in [dev/STATE.md](dev/STATE.md)
and changes in [CHANGELOG.md](CHANGELOG.md).

## How it was made

I design it, direct it and decide what goes in. The code is written with Claude to my direction, and every change has to pass
the checks above. The commit history is condensed into readable steps, with the original 1,384 commits kept on
[`archive/full-history`](../../tree/archive/full-history).

## License

[MIT](LICENSE). Credits to ACF-3 and Advanced Duplicator 2 are in [NOTICE.md](NOTICE.md).
