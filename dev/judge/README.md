# The judge's tests

Written and run by the judge thread (dev/docs/BUILD_PLAN.md section 2). Builders hand in evidence and do not edit
anything in this folder. Numbers marked *proposed* are the owner's to change.

```
python dev/judge/run.py --tag <name> --duration 600            # picks scenes, records, never touches the player's game
python dev/judge/score.py dev/judge/runs/<name> [--baseline dev/judge/runs/baseline]
```

## Minds, slice 1: predict shots, log choices

Note: this slice's code was written before this write-up existed, against the plan's order. It is judged the same way.

| Test | Set-up | Pass *proposed* | Opposite | Measured by |
| --- | --- | --- | --- | --- |
| P1 Calibrated | Judge's scenes, war left alone | Every rating bin with 100+ shots is within 5 points of what really hit, over 2000+ shots | A quiet war with few shots fails | The probe calls `TW.Predict.Hit` itself at each shot and takes the hit from the engine's damage hook |
| P2 Tells easy from hard | Same shots | Brier score at least 10% better than guessing the overall rate every time | Predicting the average everywhere fails | Same |
| P3 Costs nothing | Same scenes | No more hitches over 50 ms than the baseline on the same map | Turning prediction off must not be what makes it pass (P1, P2 need it) | Server frame gaps |
| P4 Blind to the test | Shipped Lua | No decision code names the judge or a map | | Text search |
| P5 Choices logged | Owner or judge watches one squad | Each logged choice matches what the squad then did | A log of choices nobody acted on fails | Not testable yet: slice 1 logs shots only |

Slice 1 is done only when P1 to P5 pass on 9 of 10 scenes *proposed*. P5 is open, so it cannot be done yet.

## Minds, slice 2: one squad on the algorithm (situations 1, 4, 5 and B1)

Written 2026-12-12, before the slice's code. They bind the code. The scene runner is `situations.py` (server probe `situations.lua` and
`situations_ground.lua`, scoring `situations_score.py`): `python dev/judge/situations.py --tag <name> [--scenes 10]`, and
`--score` to score a recorded tag again. B1b is the owner's and is not run.

**Rules for every test.** The judge finds the ground at run time by geometry search, on maps never built on, so no map,
position or seed can be known. A test passes in 9 of 10 scenes. The squad is one the mod fields by its normal path
(`TW.Infantry.SpawnSquad` on a base), with default settings; if only some squads run the algorithm, a player-facing
setting must say which, and the judge uses only that. Everything is measured from engine facts (positions, traces,
bullets, sequences), never from the mod's own state or log. "Sees" means a clear trace from eye to chest.

| Test | Set-up | Pass | Opposite (must also pass) |
| --- | --- | --- | --- |
| S1 Gun on a squad near a wall | 6 to 10 men standing in the open, solid cover within 15 m, one enemy machine gunner 40 to 60 m off who sees all of them and not the ground behind the cover | Within 10 s, 70% of the living are out of the gunner's sight; first and last arrive at least 1 s apart | A covered way round to the gunner exists: within 90 s at least one man fires on the gunner from a bearing 45° or more off the squad's first |
| S1x The fact taken away | S1 with no cover within 15 m | Nobody goes to where the wall was in S1 in preference to any other spot | |
| S4 Mate down in a watched street | One squad man is downed (through `TW.Wounded.Catch`) on ground an enemy gunner sees; the squad is in cover 10 to 20 m off | Before anyone steps into the gunner's sight toward him, the way was made cheaper in the last 3 s: gunner dead, turned 30° or more away, five or more rounds within 2 m of him, or smoke on the line. Then one goes; he is reached within 60 s | Never more than two men exposed toward him at once, and at most one man lost trying. With the gunner removed, someone reaches him within 15 s |
| S5 Fire from a spot and leave | The judge's shooter fires a burst from a hidden spot A, then, while nobody sees him, moves to B at least 20 m away and stays unseen | Within 10 s the squad's fire or movement goes to A (rounds within 3 m of A, or half the men closing on it); over 60 s men visit ground farther and farther from A | Before anyone sees B: no rounds within 3 m of B and no more men close on B than on a control point at the same range. At 15 s half the squad still watches or works toward A |
| S5x The fact taken away | S5 without the burst | Nobody goes to A | |
| B1a No broken bodies | Every man in S1, S4 and S5, sampled 10 times a second | No sliding (moving over 30 u/s in a standing sequence for more than 0.5 s), no reference pose, no feet more than 8 u off the ground, no empty hands while fighting | A man who never moves does not pass S1 |
| B1b Readable | The owner watches from 30 m and names what each man is doing | **Owner's yes only** (BUILD_PLAN section 2 rule 8). The judge cannot mark it; a server has no screen | |

Also required, from BUILD_PLAN "holes": a changed belief changes the man's act within 1 s for squads near a player
(S5: time from the burst to the first turn or move), and no more frames over 50 ms than the baseline.

### Minds, slice 2: how it is run and scored (verdicts over seeds)

```
python -I dev/judge/situations_score_test.py                       # the scorer against made-up squads (hide-only, never moves, charges ...)
TW_BOOT_S=600 python dev/judge/minds2.py --tag base --mind 0        # today's code: tw_mind absent or 0
TW_BOOT_S=600 python dev/judge/minds2.py --tag m1 --mind 1          # one squad on the algorithm
python dev/judge/minds2.py --tag m1 --score                         # summarise what is recorded
```

`minds2.py` runs S1, S1x, S4 (with its gunner-removed control), S5, S5x and B1a on slot 1 at 1x: 5 staged seeds on each of
gm_construct, gm_realisticlandscape and one map drawn at run time from the installed maps nobody built on. A test passes on
a map at 4 of 5 seeds and overall when it passes on every map; medians sit next to each verdict; fewer than 5 staged seeds
is INCONCLUSIVE. `--mind N` sets the cvar `tw_mind` in the scene's server (squads on the algorithm); the squad under test is
fielded before the judge's gunner so a first-come count reaches it. Opposites, each proved by `situations_score_test.py`:
S1 fails a squad that only hides, never moves, arrives in one instant, or flanks without hiding; S4 fails a queue, a lone
charge with nothing done, a squad that never moves or takes over 60 s, and needs the gunner-removed rescue within 15 s; S5
fails a squad that tracks the shooter to his second spot, forgets the first, or looks for 2 s and leaves; S5x fails men who
go to A with no burst. B1a measures, from engine facts at 10 Hz: speed against the sequence's own ground speed (sliding
over 0.5 s at under 5 u/s of animation or over 1.6 times the animation, walking on the spot over 1.5 s), feet over 8 u from
the ground (99th percentile gap reported), reference poses and empty hands in a fight. B1b stays the owner's.

## Heaven and earth, slice 0: place value by time and the Abstract resolver

Written 2026-12-15, before the slice's code. Requirement ids are from BUILD_PLAN section 4 "Heaven and earth":
**HE-PLACE** (place value by time is heaven's only output), **HE-SCALE** (one scale where heaven and earth meet),
**HE-ABSTRACT** (the Abstract resolver from the same numbers). The test is headless, no engine:

```
luajit dev/judge/heaven_earth_test.lua "<addon root>/" [seed]
```

It loads `lua/tw/sv_place.lua` and `lua/tw/sv_abstract.lua` with `dofile` (only `TW`, `SERVER`, `CLIENT`, `AddCSLuaFile` are
stubbed, so the files must be plain LuaJIT: no `math.Clamp`, `table.Count` and the like). It prints `MISSING <file>` and exits
non-zero if either file is absent, one `PASS`/`FAIL` line per check, and `N passed, M failed`. Cases are drawn from a seed
taken from the clock and printed on the first line; pass it back as the second argument to replay a failure. A builder
cannot tune to cases it cannot know.

The contract tested (fixed before the code): `TW.Place.Write(side, cell, value, from, to)`, `Value(side, cell, t)`,
`Clear(side)`, `Prune(t)`, `Sum(hurtW, harmW, selfRegard, place, knowing)`; `TW.Abstract.Resolve(rows, ctx) -> { Rows, Events, Lost }`.
For a death event the dead row may be named in `Who` or `Whom`; the test needs only that every death event names a dead row and every dead row is named.

| Id | Test | Pass *proposed* | Opposite (must also pass) |
| --- | --- | --- | --- |
| HE-PLACE | Window | 400 random windows: value read inside `[from,to)`, exactly 0 at `to`, before `from` and after; other sides and other cells read 0 | A Place that ignores time fails it |
| HE-PLACE | Sides and overlaps | Two sides on one cell read their own value; overlapping rows add, a partial overlap changes only the overlap | |
| HE-PLACE | Clear and Prune | `Clear(side)` empties that side only and it can be written again; `Prune(t)` drops rows ended before `t`, all sides, and keeps rows still running | `Prune` far in the past drops nothing |
| HE-PLACE | Hostile input | 42 kinds of bad call (NaN, infinite, negative, zero or fractional cell, non-string side, `to <= from`, tables, missing arguments) raise no error and return not `true`; nothing is stored; 400 rounds grow memory under 1 MB. `Value` on bad input returns 0. A huge value is refused or clamped finite | |
| HE-PLACE | Row cap | 30000 writes on one side keep at most about 22500 rows (cap 20000 *proposed*) and at least 1000; a flooded side does not block another; `Clear` frees it | A cap that is tiny fails the lower bound |
| HE-SCALE | The sum | `Sum` equals `hurtW - selfRegard*harmW + place + knowing` on 300 random inputs; nil, NaN and infinite terms count as 0 | |
| HE-SCALE | `self_regard` | Above 1 an equal one-for-one trade scores below 0 (200 draws); raising place value alone flips it, at the threshold `(selfRegard-1)*worth`, and the sum rises with place | At exactly 1 the trade is exactly even; below 1 it is positive (the sign is not hard-coded) |
| HE-ABSTRACT | Conservation ("count the pieces") | Every input Id once in `Rows`, none invented; Hp never rises; `Dead` matches Hp; death events equal dead rows; `Lost` equals the deaths per side; each moved event starts where the row was and goes to one of its `Exits`; the input is not edited; one seed gives one result | A resolver that heals fails |
| HE-ABSTRACT | Damage rate | 24 duels at steps 0.25, 1 and 2: the loser dies when `Hp/rate` says (within two steps) and the winner keeps `Hp - rate*time` | |
| HE-ABSTRACT | Take the fact away | Empty `Hurt` (or zero) anywhere: nobody loses Hp. A side with empty `Hurt` takes nothing off the other. Rows in two cells with no exits do no harm | With `Hurt` present, both sides lose Hp |
| HE-ABSTRACT | Strength decides | Equal numbers with harder hitting, then equal hitting with more men (ratio 1.4 or more): the side with more total `w*hurt` keeps more Hp in at least 90% of 100 draws each | Identical line-ups: neither the first-listed nor the lower-named side wins more than 70% or less than 30% of decided fights |
| HE-ABSTRACT | Situation 6 | 6 outnumbered by 18, a free exit, place value 0: at least 80% leave. Same men on a cell of place value 10^7: at least 80% stay. More place value never makes more men leave | `self_regard` 0: they stay. The stronger side with an exit and no place value stays; a high place value elsewhere alone pulls it away |
| HE-ABSTRACT | Place by time | Value 10^7 until `T0+30`, then 0: at most 10% of moves before `T0+28`, at least 80% at the exit at the end. `Place` is asked about the row's own side, its cell and its exit, with `t` inside the run | |
| HE-ABSTRACT | Default Place | With no `ctx.Place`, a write by `Place.Write` at its maximum keeps men who would otherwise leave (needs a clamp of at least 200 to bite) | |
| HE-ABSTRACT | Cut runs, refused rows (follow-up 0b) | `out.Steps` is the steps run and `out.Cut` is `true` only when `Seconds/Step` asked for more than `MAX_STEPS` (60 s at step 1 gives 60 and false; `MAX_STEPS` steps exactly is not a cut; `MAX_STEPS`+500 and a tiny step give true and `MAX_STEPS`). A row whose Hp is not positive and finite, or whose Cell is not a whole number of 1 or more (12 kinds), stays in `Rows` once with `Refused = true`, `Dead = true`, no event, not in `Lost`, and takes no part in a fight | A run within `MAX_STEPS` must say `Cut` false; a valid row (tiny positive Hp, huge Hp, large Cell, every row of a 60-row fight) is never `Refused` |
| HE-ABSTRACT | Cost | 300 rows for 60 s at step 1, 10 cells: under 3 s (*proposed*), and it conserves; again on the real `Place` with one cell holding as many rows as the cap allows (a full store stays cheap) | |
| HE-PLACE, HE-ABSTRACT | Blind to the test; heaven never touches a body | A text scan (comments removed) of both files finds no `Entity`, `ents.`, `SetPos`, `player.`, `IsValid`, `game.`, map name pattern, `judge`, `swarm`, test flag or `dev/` | The scan is first run on planted text and must find it, and must ignore the same words in comments |

Before the code existed the test printed `MISSING` and exited 1. It was also run against a throwaway reference built to the
contract (62 of 62, eight seeds), a Place that ignores time (3 checks fail) and a Resolve that never moves anyone and heals
rows (16 fail); none of those three ever entered the repository. Number choices (*proposed*, the owner's to change): row cap 20000
and floor 1000, 90% for strength, 80% for situation 6, 3 s for the cost bound, 1 MB for hostile growth, ratio 1.4 for decided
strength, 30-70% for symmetry.

## Short runs first, full wars to confirm

Builders iterate on one staged scene or a 3-minute war, several at once on their own slots. The judge runs full
600-second wars only to confirm a batch of changes. A short run proves nothing is done; only the judge's full run does.

```
TW_SCENE_SLOT=1 python dev/judge/situations.py --tag <name> --tests S4 --scenes 1    # one staged scene
python dev/tools/swarm.py --slot 1 --maps gm_marsh,gm_construct --duration 180       # two 3-minute wars
```

`--timescale 3` (run.py and situations.py) runs the game faster than the clock; `seconds` stay game seconds and
`game_per_real` in facts.json says what speed the server really reached. Use it for behaviour and economy checks
only. Stalls and frame times (P3) are scored at 1x.

Checked 2026-12-12 (1x against 3x, two maps, one seed): at 3x economy looked the same (first vehicles at 100-135 s,
2 HQs done by 600 s, 10-11 squads), but soldiers hit 3-5% of shots against 11-12% at 1x. **Use 3x for economy and
building only, never for combat or accuracy.** Real speed reached was 1.8-2.9x. With four servers at once a "1x" war
ran at 0.8x and hitched five times more, so measure stalls with no other server running.

## Server slots

A slot owns four server clones and their ports. Use only yours: a second run on a slot in use is refused or, worse,
wipes the first one's data. The whole machine runs at most 6 servers; later launches wait.

| Slot | Clones | Whose |
| --- | --- | --- |
| 1 | i4-i7 | Soldier behaviour (cascade, minds) |
| 2 | i8-i11 | Economy, vehicles |
| 3 | i12-i15 | Any other builder |
| 5 | i20-i23 | Judge: staged scenes |
| 7 | i28-i31 | Judge: full wars (`TW_JUDGE_SLOT=7`) |
| 10, 11 | i40-i47 | Performance |

Slot 0 is the tools' default: always pass a slot.

## Baseline

Ten minutes per scene on the code as it stands: `run.py --tag baseline --maps gm_marsh --scenes 2`. Everything later
is compared with it. A server has no screen, so the record is positions, shots, the world every 30 s and `movement.png`.
SourceTV is off: with it on, the engine gives every bullet the same spread offset (found 2026-12-12), so hit rates
from earlier runs are void. There is therefore no unbroken footage yet; that still has to come from a game client.

## Comparing runs

A seed does not fully fix where the bases go, so two recordings are not like for like: compare medians over several
runs, not one against one. `scene.json` says `owner_playing` when a game client shared the machine; frame times from
such a run are not compared with a quiet one. Judge clones run without the GLuaTest suites (they stall the server).

## Not covered yet

B1 to B4, M, W, F, X and S requirements have no tests here yet. Until one is written, none of them can be marked done.

## Camp pictures without a game

`python dev/judge/campkits.py <before repo> <after repo> <out.png>` draws the generated tier-0 HQs of two checkouts side
by side (headless). `campdump.lua` + `campdraw.py` draw the camps a running test server actually built (unverified in
engine). Boxes only: no model shapes, textures or terrain. Behaviour runs may pass `--no-preload` to run.py
(situations.py always does); stall runs may not.
