# War A: place value from the war plan (WAR-PLACE), pruning (WAR-PRUNE), economy (W2)

Written 2026-12-15 by the judge for War A. WAR-PLACE and WAR-PRUNE were written before the builder's code reached the
repository; W2's code (STATE rows RQ3 to RQ6) existed and was judged here for the first time. Every number marked
*proposed* is the owner's to change. Index line for `dev/judge/README.md` is the coordinator's.

```
python dev/judge/war_a.py run --tag <name> --scenes 2 --duration 420 --timescale 3 [--no-acf] [--sides 1] [--noplace] [--maps a,b] [--seed N] [--scene-seed N]
python dev/judge/war_a_score.py dev/judge/runs/<name> [more runs] [--noplace-arm dev/judge/runs/<armtag>]
```

`TW_SCENE_SLOT` names the slot (default 2); at most 2 servers at once. Maps are drawn at run time from the installed
maps the builders did not use and are printed with every seed (`seed`, `scene seeds`), so a failure replays with
`--maps`, `--seed`, `--scene-seed`. `war_a_probe.lua` is the recorder (copied into the judge's clone as `tw_judge.lua`,
never part of the mod). It reads the mod's tables only: bank, saving, purse book, units and squads per side, the
general's want, `TW.Warplan.Plans`, `TW.Place.Rows`, and counts of the old orders (it wraps `TW.Army.Give`,
`TW.Ripple.Order` and `TW.Warplan.Directive` to count and returns what they returned). With `--noplace` it makes
`TW.Place.Write` refuse everything: the arm that shows the old orders alone. Scoring is `war_a_score.py`; it prints
PASS, FAIL or NOT RUN (a check the run never exercised is not a pass).

## What a cheap build would get away with

WAR-PLACE: writing one row per plan with a constant value and a window of the whole plan (no lag, no distance), or rows
that are never removed. W2: a fixed first purchase and "save when the price is over X". Each test below has the
opposite that catches it.

## WAR-PLACE and WAR-PRUNE (engine, from the probe's `place.txt`)

Cell scheme: the probe turns a plan's target position into a cell with `TW.Know.CellAt`, which `TW.General.Wish.Cell` uses (confirmed in the installed code); sides are faction names.

| Test | Set-up | Pass *proposed* | Opposite (must also pass) |
| --- | --- | --- | --- |
| PL1 Rows exist | Any two-side war of 420 s; the war makes at least one plan | At least one row is held while a plan exists; `TW.Place.Write` is loaded | A war with no plan is NOT RUN, not a pass |
| PL2 The target carries value | Each plan (key, start) seen | For every side in the plan: a row on the plan's target cell with value above 0 inside `[plan.Start, plan.Until)` | |
| PL3 Arrival | Each plan: its `Far` (farthest squad's distance) and `Start` | The window on the target cell opens within 4 s of `Start + Far / W.SPEED` (the common arrival: the farthest squad leaves at once, nearer ones wait `W.Lag` and land with it), and `Far` differs across plans so the start differs | A constant start fails. (Revised after the builder's code: my first draft asked for one row per squad at `Start + W.Lag(d, Far)`; the installed design writes one window at the common arrival, which is the same fact seen from the target, so the test was changed, and the owner may prefer the other.) |
| PL4 Value in points | All sampled rows | `0 < abs(value) <= 1000` (`TW.Place.MAX_VALUE`), not one constant, and at most 10% of samples sitting at the clamp (a clamped row no longer says how much is wanted) | A constant value, or a clamp that most rows hit, fails |
| PL5 Take the fact away | A plan ends | 10 s later the plan's own writer (`warplan:<key>`) is gone from `TW.General.Wish.Of`; value may stay where the general or a new plan wants the cell | Rows that outlive their plan fail |
| PL6 Every row has a writer | Active rows (From <= now < To) | Each is listed in `Wish.Of` under some writer; the war-plan writer's cells are the plan's target or second target | Orphan rows (written, never owned) fail |
| PL7 Nothing to want, nothing written | `--sides 1` war: no hostile base, no target | Zero rows in 420 s | |
| PL8 Old orders unchanged | The same map and scene seed twice, once with `--noplace` | Counts of each order kind (army, ripple, plan directive) with 20 or more events are within 30% of the noplace arm | A builder whose place value changes the old orders fails |
| PR1 Stale rows go | Held rows sampled every 2 s | At most 5% (or 5 rows) of the sampled rows ended over 30 s earlier | |
| PR2 Far from the cap | | Most rows held is at most 25% of `MAX_ROWS` | |
| PR3 Never prunes what is wanted | Consecutive dumps | No row of a still-living plan disappears before its `To` | A pruner that clears everything fails PL2 as well |
| PR4 Count is true | | `counts[side]` summed equals the rows listed | |

Limits the judge knows: the probe lists at most 400 rows a dump, so PR3 skips dumps over 400 rows; a 420 s war at
3x is short for a long-war prune test (the war launches a plan every 34 s at most, so rows never approach the cap in
that time): PR1 and PR3 are what a short war can prove, PR2 only rules out the gross. A longer run (1200 s at 3x, 7
real minutes) is the confirmation. Staging and "each group's target zone" rows are not named in the checks: the probe
cannot know their cell scheme, so PL6 counts them unexplained until the builder says where they are written
(`TW.Place.Rows[side].cells[...]` plus a `TW.Place.Kind` the probe can read; that is a question for the owner).

### WAR-PLACE and WAR-PRUNE now (before the builder's code)

See "Evidence" below.

## W2: AAS-scale economy (engine, from `war_a.txt`)

| Test | Set-up | Pass *proposed* | Opposite |
| --- | --- | --- | --- |
| E1 Starts small | Every base, first sample | Bank at most 30% of the supply cap and no vehicle before 60 s | A side that starts with a full bank or a tank fails |
| E2 Saves by judgement (ACF) | A side whose `SavingFor` is above 0 for 10 s or more | The bank grows by at least half of what it lacked and, within 90 s of the end, a vehicle priced above the bank at the start of the episode appears | A side that saves and then buys what it could have bought at the start fails; a side that never saves is NOT RUN |
| E3 Saving ends | The same episodes | None lasts over 300 s without a purchase | Saving for ever starves the war |
| E4 Never sits on a full bank while short | Every sample | At most 30 s with at least 90% of the cap while short of its standing army or of vehicles it may field | |
| E5 Anti-tank only against armour | ACF: other side's vehicles; bare: none exist | A side with AT squads has met an enemy vehicle; on a bare install no AT squad and no vehicle is ever bought | |
| E6 No fixed order | The first five paid purchases of every side across the runs | At least 4 sides recorded and not all sequences equal | Same order everywhere fails (a fixed build order) |

Not covered, and so W2 cannot be marked passed on these alone: "turn the threat" (the same map with a different enemy
mix changes what is bought) needs a staged arm the judge has not built, and the recorded runs only show correlation by
accident of what the war drew. See the verdict.

## Evidence

Runs (slot 2, 3x, 420 game seconds, `tw_speed` not set in any run: the convar does not exist, it is a command, and
`summary.json` records `tw_speed: none`; the only speed-up is the judge's `host_timescale 3`, reaching 2.3 to 2.8x):

| Tag | Maps (drawn by the judge; the first batch hung on a saturated machine, so these two, which booted earlier, were named) | Seeds | ACF |
| --- | --- | --- | --- |
| `w2_acf1` | gm_realistic_canyons, ttt_alstoybarn_night | 822197924 (scenes 719255285, 1022388550) | yes |
| `w2_bare1` | same | 2135064491 (scenes 576806127, 1017625448) | no |
| `w2_bare1_noplace` | same, `--noplace` | 2135064491 | no. Never got a heartbeat in 1179 s (machine busy): **PL8 not run** |

Replay: `python dev/judge/war_a.py run --tag x --scenes 2 --maps gm_realistic_canyons,ttt_alstoybarn_night --seed <seed> --timescale 3 [--no-acf]`.
`w2_acf1`'s place checks were scored with a probe that labelled sides by alliance key and the rows by faction name,
so its "0/6 carries value" lines are the probe's mistake and are not evidence; `w2_bare1` used the corrected probe.
The scored output is in `dev/judge/runs/war_a_final.txt`.

WAR-PLACE now (code installed, `w2_bare1`): rows are held (6 war plans, up to 10 rows), open at `Start + Far/200` (4/4 and
7/7 within 4 s; Far from 680 to 22853 u), lie only on plan cells, go with the plan, vary (50 to 1000, 363 distinct).
**Two real findings.** (1) gm_realistic_canyons: 2 of 6 plans wrote nothing, because their arrival (363 s and 492 s) is
after their own end (349 s and 481 s): a rush has a fixed `Time` of 100 s but its farthest squad needs 114 s to arrive
at `SPEED` 200 (Far 22853 u); the writer refuses `to <= from`, so heaven wants nothing where the plan still sends men.
(2) Values hit the clamp: 5% of samples at 1000 on ttt (bare), 16% on ttt (ACF run, 121 of 759): the stake of a
base saturates, so the scale stops saying how much is wanted. PL8 (old orders unchanged) not run; the recorded
old-code order counts (`w2_bare1/*/orders.json`: plan directives 189 and 116, army holds 154 and 47) are the baseline for it.

WAR-PRUNE now: 0 stale rows in 1672 and 622 samples, most held 10 of 20000, count equals rows listed, no live-plan row
dropped. Weak in this length: a 420 s war launches at most 7 plans, so rows can never approach the cap; PR2 only rules
out the gross. A 1200 s run (7 real minutes at 3x) is the confirmation.

W2 now: **reopened.** Starts small (bank 80 of 500; at most one 100-point vehicle before 60 s), saves by judgement (ACF:
canyons, both sides: bank 80 to 100 then bought a 195 and a 100 point IFV, 4 of 5 episodes ended in a vehicle priced above
the starting bank), no AT team without armour, no vehicle or AT team on a bare install, no fixed order in 4 bare sides.
But on ttt_alstoybarn_night the Combine side lost its last squad by about 140 s and then held 180 to 500 points for
280 s with no squad (bare: bank 500, squads 0; ACF run: bank 465, squads 0): one side on one map twice, two seeds, with and
without ACF. It never bought again, so "never sits on a full bank while short of what it needs" fails; cause not found
(unverified: `Inf.Produce` or `Inf.SpawnSquad` not buying with zero squads). Also not exercised: turn-the-threat for what is
bought (needs a staged enemy mix), and ttt on ACF never saved or bought a vehicle for either side.
