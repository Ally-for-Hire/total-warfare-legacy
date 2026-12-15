# Total Warfare: the build plan

Copy of the owner's build plan artifact, https://claude.ai/artifact/WttXMyioHPcgdvHiXfMaJM (version 1797058406-ddde,
copied 2026-12-12). This is the plan of record. If the artifact has changed since, the artifact wins: copy it again.

As of 2026-12-12. Read all of it before building any of it. *Proposed* marks a number the owner has not set. Background
study: [product analysis](https://claude.ai/artifact/MEvpLQAMGa8CTkNeCCTuRW); where they differ, this page wins.

## 1. The product

**Every map is a place someone built and nobody ever lived in. Total Warfare gives it a life, and a war.** Forces with
their own purposes and named people who remember each other fight, build and hunt across the whole map, with Half-Life 2
soldiers, creatures and machines and, with ACF installed, real engineered vehicles. A player can walk in, watch it like a
film, fight in it, or bring a tank of their own and be beaten by an enemy that designed an answer to it.

It is self-contained: it runs on an ordinary PC and needs only Garry's Mod, with everything it uses inside it. ACF is the
one outside tie-in it is built to go deep with. **Out of scope:** wrecks, ruins, graves and salvage made by TW.

The bar is this. A player assumes it works as they expect and is surprised only by how well; an ACF builder wants to build
what they see; it is remarkable beside commercial games.

## 2. What "done" means

This section outranks the rest. It exists so that the cheapest work able to pass is also good work.

1. **The builder does not choose the test.** Map, positions, forces and vehicles are drawn at test time, including maps
   never used while building. Pass is 9 of 10 runs *proposed*.
2. **Someone else judges.** A thread that did not build it runs the tests and tries to break them.
3. **Every test has an opposite.** A result that can be had by overdoing one thing is paired with a test that overdoing
   it fails.
4. **Footage is unbroken and unpicked.** Ten continuous minutes of an ordinary war, started by the tester, never a
   selected moment or a staged set.
5. **It beats what exists.** Shown beside today's version on the same map, unlabelled, the owner picks the new one. A tie
   is a fail.
6. **Done means in the player's hands:** on by default, reachable from the menu, working on a bare install and with ACF,
   seen in game, and the code it replaces deleted.
7. **Words that do not count:** implemented, wired, saved, headless tests pass, should work. Each is a step on the way.
8. **Anything felt or seen ends with the owner.** Looks, drama, fear and fun are passed only by the owner's yes.
9. **Never pass by shrinking.** Fewer units, a smaller map, a narrower case or a loosened number to make a test pass is a
   fail.
10. **A requirement missing from this page is not thereby optional.** The owner's words and `dev/VISION.md` still hold;
    add it here.

### Who may say what

| Role | May | May not |
| --- | --- | --- |
| Builder | Write code and hand in evidence: commit, map and seed, video, log, and the status of every requirement id it was given. | Mark anything done, write or edit its own acceptance test, change this page or a number in it. An id left out of a report counts as not done. |
| Judge (did not build it) | Write each test before the code exists, pick the scenes, run them, mark done, reopen. | Judge from the builder's footage or scenes. |
| Owner | Approve tests, decide anything seen or felt, change the plan. | |

Every passed test is run again after later changes; a failure reopens it. The last test is everything on at once in one
long war, so parts cannot pass only on their own.

### Proofs that are hard to fake

Watching can be fooled. These checks use what a shortcut cannot supply.

| Proof | How | Catches |
| --- | --- | --- |
| Take the fact away | Blank one fact (cover, say). The behaviour that rests on it must vanish. | Scripted behaviour posing as the algorithm. |
| Take the piece away | Remove any fort or armour piece. The attacker must do measurably better. | Decoration posing as design. |
| Beat the dumb version | The same attackers against the built site and against a plain wall of equal cost. The site must cost them at least twice as much *proposed*. | Forts that look busy and do nothing. |
| Turn the threat | Same ground, enemy from another side or with another weapon. The layout must change to match. | Templates with random jitter. |
| Interrupt it | Kill the carrier or builder halfway. The piece stays where it fell and the work stops. | Progress timers with an animation on top. |
| Count the pieces | Every piece and every point is tracked from purchase to loss. Nothing appears or disappears without a cause in the log. | Spawned forts, deleted captures, fake dismantling. |
| Look away | The same job watched and unwatched takes the same time and material and ends alike, within 10% *proposed*. | Cheating where nobody can see, in the name of performance. |
| Was it used | Built positions get manned and fired from; captured ones get used or stripped. | Construction for show. |
| Blind to the test | No code may read whether it is being tested, or know a map or seed. | Code written for the exam. |

## 3. Laws

1. **No condition may name a situation or a behaviour.** No "if under fire", "if wounded", "if tank", no thresholds that
   switch a mode, and no weight or bonus that smuggles one in.
2. **A missing behaviour is a missing fact, effect or possibility.** Fix that.
3. **Know only what was sensed or told.**
4. **One rule for everyone.** Player and AI have the same effects, costs and senses. No adaptive difficulty, no free
   resources.
5. **What it looks like is what it does.** A part shown is a part that works. Nothing fake, nothing appearing or
   vanishing in view, no stand-ins.
6. **Minimum shape, most outcomes, growing with the battle.** Before adding anything: existing parts, then a new data row,
   then a new part only if it unlocks several outcomes. Nothing costs work because time passed.
7. **Generate from requirements.** No typed-in shapes, scripts or lists of models and maps.
8. **Self-contained.** Nothing outside Garry's Mod is required. ACF is central when present. Support for any other mod is
   extra, never something a requirement rests on.

## 4. The decision algorithm

Every soldier, squad and commander asks one question: **of everything physically possible now, what gains the most?**

### Heaven and earth (owner, 2026-12-15)

Two independent systems that never command each other. "The people want to survive. The generals want to win."

- **Earth, the people.** Every body (soldier, crew) acts on its own by the algorithm below and needs no commander:
  with heaven removed, bodies still take cover, fight, rescue and run.
- **Heaven, the generals.** Each side's commander reads a coarse picture (cells, rows, belief) and acts only by writing
  place value by time. It never moves, aims or fires a body.
- **One scale where they meet.** A body weighs heaven's place value against its own `self_regard * harm` in the value
  sum, and the larger need moves it. Holding, going to ground, breaking and last stands all come out of that sum
  (Law 1: no mode for any of them). A side that needs a place badly enough raises its value until men pay for it.
- **Quantization.** Earth is simulated at the depth the watcher needs (`R.Tier`, `sv_rules.lua`): Body where a player
  sees or soon could, Abstract elsewhere. An Abstract row's fights are resolved as outcomes from the same numbers
  (`hurt`, `harm`, `w`, `self_regard`) in larger steps, and become Body again before anyone can see them (Law 5). The
  abstract resolver is a general simulation tool: heaven uses the same resolver to forecast its options. Not built yet:
  today Abstract is only a tier label.
- **Each is tested alone.** Earth: bodies with no commander. Heaven: commanders over Abstract rows, headless, no engine.

### State

| | |
| --- | --- |
| Body | Position, health, size, speed, senses, what it carries, its worth `w` in requisition points (its price; a squad's price split among its men). |
| Item | Measured effect: damage, spread, rate, ammunition, ACF penetration, blast, healing, repair. |
| Map | Cells, which see which, travel time, what each surface or object stops, and whether it burns, explodes or moves. |
| Belief | Per side: for each enemy sensed or told of, where it could be, with probabilities, spreading at that enemy's speed and cut by what is seen empty. |
| Place value | Points for being at or owning a cell, **by time**. This is what an order is, and how two squads arrive together or one feints while another waits. |

### Effects, possibilities, prediction, value

Anything can only move something, damage or restore it, change what someone believes, or change who holds it. A candidate
is `(body, where, item, at what)`, generated from the world.

```
hurt(e)  = sum over cells c: P(e at c) * can_hit(from,c) * hit_chance(item,range,size,time) * gets_through(item,cover,armour)
harm(i)  = the same, for each enemy against our man i, along the path and at the destination
value    = sum w(enemy)*hurt  -  self_regard * sum w(ours)*harm  +  place value gained  +  value of knowing
```

Those four terms are the whole of value. The enemy is predicted with the same algorithm one step deep (their best answer
to our act), which is where suppression and covering fire come from. A squad builds its plan man by man, scoring each
man's act and its best follow-up against what the plan already holds. It redoes this when a belief changes or an act ends.

### Holes a minimum build would fall into, and what closes them

| Cheap build | Required instead |
| --- | --- |
| Looks at three candidates and calls it a selector. | **Regret test:** offline, search everything; the act chosen live is worth at least 90% of the best *proposed*, on unseen scenes. |
| Thinks every few seconds to stay cheap. | A changed belief changes the act within 1 s for anything near a player *proposed*, and the tick stays near the baseline. Both, together. |
| Predicts the average for everything and calls it calibrated. | Of shots rated 20%, about 20% hit, **and** its ratings separate easy from hard shots better than a fixed guess. |
| Trades one man for one man as soon as odds reach 55%, so squads charge. | `self_regard` above 1: a life matters more to its owner than a kill. It is a visible property of the body. |
| Every man identical, so the war feels like clones. | Each body has its own senses, patience and self-regard; named people keep theirs. |
| Never talks, or barks at random. | Every belief passed between bodies is heard as speech that matches it, and no line plays that passes nothing. |
| Right choice, but men slide upright to it. | Requirement B1: a viewer can tell what each man is doing. |
| "Value of knowing" left out as expensive. | Situation 7 below fails without it. |

**Chosen numbers, all of them,** shown in the TW menu: how far ahead a man and a commander look; senses; self-regard; ACF
Advance and Secure prices and income; the CPU budget. Any other constant in decision code is a defect.

### Situations that must come out of it, uncoded

| # | Situation | Must result | And must not (the opposite) |
| --- | --- | --- | --- |
| 1 | A gun opens on a squad in the open near a wall. | Behind it, at different moments. | Hide forever once a flank would pay. |
| 2 | One machine gun covers a street. | Some keep rounds on it while others arrive unseen. | All flank, or all shoot. |
| 3 | An enemy in cover, grenades carried. | He is flushed and shot moving. | Grenades thrown where one rifle would do. |
| 4 | A mate down in a watched street. | The path is made cheap, then one goes. | A queue of rescuers dying. |
| 5 | You fire from a window and leave. | Fire and search start there and spread. | Tracking you unseen, or forgetting you at once. |
| 6 | Outnumbered on worthless ground; then on the last base. | Leave the first, hold the second. | Flee every bad fight. |
| 7 | Nothing known. | Watch the costliest blind spots and go to look. | Everyone wandering off the ground held. |
| 8 | A tank arrives against rifles. | Get out of its sight; word reaches the commander; an answer is bought. | Rifle fire at plate, or an endless hide. |
| 9 | A fuel drum beside an enemy. | Someone shoots it. | Shooting drums beside their own. |

## 5. The finished product

Each line must pass under section 2. "Does not count" is the shortcut that will be tempting. Each also gets a test
write-up (set-up, pass, opposite, measurement) agreed before its code.

### Bodies

| Id | Required | Does not count |
| --- | --- | --- |
| B1 Readable | From 30 m a viewer names what each man is doing: posture, peeking, aiming, reloading, carrying, gesturing. No sliding, T-pose, floating or empty hands. | Correct decisions shown as upright men gliding. |
| B2 Positioning | Tarkov-level: held ground looks prepared. Each man watches a likely approach with something to get behind, and they know the place. | Everyone crouched at the nearest prop facing the player. |
| B3 Alive when quiet | Watch any man for a minute and his purpose becomes clear: searching, looking after mates, talking, resting, building. | Random walking, emotes on a timer. |
| B4 Creatures and machines | Every Half-Life 2 kind keeps its identity (what it does, what hurts it, how it gives itself away), is far better at it, and fights in large numbers. | One soldier mind wearing different models. |

### Machines (ACF)

| Id | Required | Does not count |
| --- | --- | --- |
| M1 Designed from need | Shape, armour, gun, engine and layout follow from the problem, through ACF's own maths, from tiny cheap vehicles upward. | Picking from a library by price; one hull with a bigger gun. |
| M2 Feared | Bring 10 of the owner's vehicles *proposed*: each time the war eventually fields an answer that gets through it and wins most duels, on skill as well as design. | A stronger enemy by free points or armour ACF would not give. |
| M3 Looks | Reads as a real vehicle and as a GMod build. Ten in a row are told apart by silhouette. Flat paint with wear. The owner says "I want to build this". | Constants tuned until one screenshot looks good. |
| M4 True parts | Every visible gun fires, every part is where ACF has it, a crew sits in it and dies as a player would. | Decoration that looks like equipment. |
| M5 Driven | Crosses the map's levels and bridges, backs out, tows, never rights or heals itself, works with infantry. | Stuck vehicles quietly moved or repaired. |

### War

| Id | Required | Does not count |
| --- | --- | --- |
| W1 Commanders | The same algorithm over squads, vehicles and the bank, minutes ahead. Feints, ambushes, combined pushes, raids and relief come out of it. Beats today's general in mirrored matches. | Sending each group to the nearest zone. |
| W2 Economy | AAS scale in every mode, bare install included: start small, save by judgement, spend for the problem. | A fixed build order or price tiers. |
| W3 Flow | Tension builds into large battles over places and named people, by nudging commanders' values equally. The log shows the build-up first; the owner cannot tell it was steered. | Spawning a wave, scripted scenes. |
| W4 Drama and horror | You arrive mid-war and it is frightening: last stands, dragged wounded, routs, near misses, as results. | Louder effects. |
| W5 Story | Each force has an origin and a purpose on this map and a past. Named people keep records across maps, hold grudges, rise and fall, and are heard about on the radio. | A name list with random lines. |
| W6 Balance | Everything can be killed, every strategy countered, no stalemate. Hordes win by strategy. | Raised health or damage. |

### Building and fortification

Forces build the way a player does, design like engineers, and fight over what they built. The front should never look
the same for long.

- **Real pieces, by hand.** Props and ACF parts where present. Each is carried there by a man or vehicle, placed, and
  fixed. It costs requisition. Nothing rises out of the ground or appears. The same pieces can be unfixed, moved, broken
  or taken by anyone, including you.
- **Designed from the problem,** as vehicles are. Inputs: what to protect, where the enemy can come from, what they shoot
  with, the materials and time at hand. A layout is worth what it gains the defender against the attacker's best answer,
  using the same value sum. Firing lines, positions that cover each other, obstacles under fire, cover that stops the
  expected weapon, hidden ways in, fallback positions and depth come from that sum, not from templates.
- **Taken and undone.** A captured work is manned if it helps the new owner, altered if it faces the wrong way, and
  stripped if it helps the enemy more. Material behind a front that has moved on is carried forward.
- **Engine limit.** Source cannot dig the ground, so earthworks are berms and sandbags.

| Id | Required | Does not count |
| --- | --- | --- |
| F1 Real design | The owner can say what each piece is for. A head-on rush fails and a clever attack can succeed. Ten sites on unseen maps give ten layouts that follow their ground. | A line of one wall model, the same fort everywhere, boxes, floating scaffold. |
| F2 Built by hand | Watched from start to finish, every piece is brought and fixed by someone, and stopping them stops the work. | Timers, pieces fading or rising in. |
| F3 Works | Doors open, ladders climb, a slit fires both ways, a gun pit fits its gun, men get in and use it. | A good-looking shell nobody can use. |
| F4 Changes hands | Captured works are used, turned or altered by the other side. | Kept as decoration or deleted on capture. |
| F5 Dismantled | Pieces are taken down, carried off and built into something else. | Removed in one stroke. |
| F6 Never static | Overhead views ten minutes apart show the front built up, breached, moved or taken, each change with a reason in the log. Opposite: no tearing down and rebuilding the same thing. | Random churn. |
| F7 Yours too | You can use, breach and dismantle theirs, and they do the same to what you build. | Player builds ignored or treated as scenery. |

Today (read from the code, not watched): walls of one model are planned automatically and rise out of the ground; captured
cover serves its new owner; no dismantling was found; buildings are a custom entity of box pieces that leaves a ruin. Most
of this is a rebuild.

### World, presentation, shipping

| Id | Required | Does not count |
| --- | --- | --- |
| X1 Any map | Towers, roofs, doors, rooms and cover are used as built, including large roleplay maps never seen. | Working on the maps used to build it. |
| X2 Look and sound | One dark, gritty, rustic direction across structures, vehicles, effects, interface and sound. No 2D text in the world. | A recolour. |
| X3 Menu | A new windowed menu where every action and setting lives. | Anything needing the console. |
| X4 Battle cam | A hands-off drone that always has something happening, one unbroken flight, free look. | Cuts between chosen shots, empty streets. |
| X5 Player | A player is challenged and can be hunted and killed; exploit spots do not beat an army. | Ignoring the player, or cheating against them. |
| S1 Smooth | Large war, 20 minutes, no TW hitch over 50 ms *proposed*, vehicles spawn without a stall. | A good average; a smaller war. |
| S2 Self-contained | On a bare Garry's Mod install the whole war plays with no error. Adding ACF makes it deeper. | Features that quietly need another addon. |
| S3 Release | All release gates pass from a clean copy (6 of 11 failed at last record), safety audit holds, honest AI credit. | Removing a gate. |

## 6. Build order

**Before anything else (step 0):** copy this page into the repository and make `CLAUDE.md` send every builder to it. Then
the judge writes the first tests and builds the tool that picks scenes and records them. No code is written until both
exist.

**Then, one baseline:** load what is written, fix errors, record ten minutes of footage, tick and war movement. Everything
later is compared with it.

Then lanes run side by side, one builder per set of files. A lane moves on only when its requirements pass section 2.

| Lane | 1st | 2nd | 3rd |
| --- | --- | --- | --- |
| Minds | Choice log and prediction only; accuracy tests. | One squad on the algorithm: situations 1, 4, 5. With B1. | All situations, B2 to B4; delete old behaviour code. |
| Machines | Load designer and crews; M4. | M1, M3 on ground vehicles. | M2, M5. |
| War | W2 and place value by time. | W1, W6. | W3, W4, W5. |
| World | Map cells, sight, cover, object properties (Minds needs this first). | X1. | Map reading good enough for layouts. |
| Building | Pieces carried, placed, fixed and unfixed by hand: F2, F3. | Layouts from the problem: F1. | Taking, dismantling, reuse: F4 to F7. |
| Show | Look direction agreed from mockups; X3. | X2. | X4. |
| Ship | S1 measurement in every run. | S2. | S3, last. |

Each step ends with footage for the owner: keep, change or cut.

## 7. How to work

- The mod is `garrysmod/addons/total_warfare`. Read `CLAUDE.md`, `dev/STATE.md` and `dev/VISION.md`. Read installed ACF
  source before calling it.
- Reuse: `sv_cascade.lua` (runs work when something changes, budgeted, cause logged), `sv_signal.lua`, `sv_know`,
  `sv_field.lua`, the ACF driver, `sv_brain.lua` outcome records. The selector is the project's Score mechanism.
- The folder is the live game: add new files to the loader first, write each file in one step, reload through
  `data/tw_live/cmd.txt`, never restart a war the player is in. An error inside a timer removes it for good.
- No whole-tree git commands, no push or Workshop upload without the owner's say.
- Many agents at once: slice and brief them with `dev/docs/AGENT_PROMPT.md`.

## 8. Open decisions and risks

**Where the owner's earlier and later words differ,** this page takes the later: TW-made wrecks, ruins, graves and
scavenging are out of scope, so a force's past is told only through names, talk and records (what ACF itself leaves behind
stays as ACF does it); the flow only nudges (earlier: hand-built scripted scenes); the player is a target (earlier: left
alone).

- **No plan can guarantee quality.** What this one does is stop weak work being marked done. Looks, drama and fun rest on
  the owner watching.
- **Cost is the largest risk** for the algorithm, and nothing in it has been measured. If it cannot meet the regret,
  reaction and tick tests together, say so; do not quietly narrow it.
- **Many built pieces can strain the engine,** which limits entities and welded props. Building needs its own budget and
  frozen pieces, measured from the first step.
- **This is a very large amount of work.** The tests will make progress look slower, because unfinished things stay marked
  unfinished.
