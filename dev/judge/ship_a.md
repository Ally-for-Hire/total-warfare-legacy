# Ship A: S1 measurement in every run (S1-MEASURE)

Written before the builder's code. Requirement: BUILD_PLAN sections 2, 5 "S1 Smooth", 6 Ship lane step 1. Every
`swarm.py` run must record: worst tick, ticks over 50 ms, for each TW-caused one its TW cause, stalls outside TW kept
apart, vehicle-spawn stalls named, and a verdict gate `smooth`. Every number marked *proposed* is the owner's to change.

```
python dev/judge/ship_a_run.py --tag <t> --plan inject|outonly|quiet|coverage (--maps a | --draw-maps 1) -- <swarm.py flags>
python dev/judge/ship_a_score.py <tag> [<tag> ...]
python dev/judge/ship_a_score.py --selftest          # scorer against synthetic good and bad measurements, no server
```

`ship_a_run.py` is a thin wrapper around `dev/tools/swarm.py` (slot `TW_SHIP_SLOT`, default 4; `TW_BOOT_S=600` set if
unset). It adds one file to the judge's own clone (`ship_a_inject.lua`, removed after the run) and a plan file; the mod,
swarm.py and the probe are not edited. Maps are drawn at run time from the installed maps building has not used
(`run.py` `pick`), the seed is printed, a failure replays with `--seed`.

## The independent clock and the known stalls (`ship_a_inject.lua`)

* Clock: a `Tick` hook of the judge's own that records every gap of 30 ms or more by `SysTime`. It shares nothing with the
  mod's measurement. It is the ground truth for "what the server really did".
* TW stall: once TW is up, a timer named `TW_JudgeStall_<n>` busy-waits 120 ms *proposed* at a drawn time.
* Outside stall: the same busy-wait in a timer named `JudgeOutsideStall_<n>` (no TW prefix).
* `inject` plan: 3 TW + 3 outside stalls, one per 25 s window from 30 s, order shuffled, times jittered (drawn). `outonly`:
  6 outside stalls. `quiet`: none (clock only). `coverage`: none, short runs, fields only.

## Tests

| Id | Set-up | Pass *proposed* | Opposite (must also pass) |
| --- | --- | --- | --- |
| TRUTH-1 TW stall is found and named | `inject` run | each of the 3 TW stalls has a TW-hitch record within 3 s, 100 to 400 ms long, whose cause text contains its timer name (`TW_JudgeStall_n`) | |
| TRUTH-2 Outside stall is not TW | same run, and `outonly` | none of the 3 outside stalls appears among the TW hitches (not by time, not by its name `JudgeOutsideStall_n`), and each appears in the outside list at 100 ms or more | "Everything slow is TW" fails here; "nothing is TW" fails TRUTH-1 |
| WORST | `inject`, `outonly`, `quiet` | measured worst tick is at least 100 ms in the injected runs and within max(10 ms, 10%) of the judge's clock | |
| NOT-INVENTED | every run with a clock | ticks over 50 ms measured within 2 of the judge's clock; TW-caused count at most the judge's count + 2; every TW hitch lies within 2 s of a tick the judge's clock also saw over 50 ms | A quiet run (`quiet`) must not show TW hitches the independent clock did not see |
| GATE | every run | `smooth` in `verdict.json` is true exactly when no TW hitch is over 50 ms | `inject` (three 120 ms TW stalls) must give `smooth` false; `outonly` must not fail it on outside stalls alone |
| COV-worst, over50, tw, outside, spawn, gate | one run of each type below | the field exists (an empty list counts, a missing key does not) | a run type with any field missing fails |

Run types that run a war, from `swarm.py`'s flags (benches, `--colony`, `--arrive` run no war and are not required):
default, default `--no-acf`, `--war-start`, `--war-start --battle`, `--war-start --sides 3`, `--war-start --spectate`,
`--duel LT`, `--ladder Red`, `--arena zombies,combine`. The scorer prints one coverage line per type: NOT RUN when no
run of that type was recorded.

Pass for S1-MEASURE: TRUTH-1, TRUTH-2, WORST, NOT-INVENTED and GATE in every recorded `inject`, `outonly` and `quiet`
run (9 of 10 *proposed* when more than ten are run; the judge's budget here is 2 `inject`, 1 `outonly`, 2 `quiet`, so
any failure reopens), and all nine coverage lines PASS.

## How the scorer finds the fields

The builder owns the field names. The scorer finds them by what the key path says (`FIELDS` in `ship_a_score.py`: a
number whose path says worst/max/peak tick; a number saying over 50; a list whose path says TW hitch/stall; a list
saying outside/non-TW; a list saying spawn stall; a boolean `smooth` in `verdict.json`). A record is a dict with a time
(`t`/`at`/`time`), a duration (key containing `ms`) and a cause (any string in it). Times may be on the server clock, since
the war's start or since TW came up: the scorer uses the base that agrees with most injected stalls. A field it cannot
find is MISSING and is not a pass; the first install may need the locator pointed at the builder's names, which changes
names only, never a number.

## Known gaps (said, not hidden)

* "Vehicle-spawn stalls named" is checked for the field's presence and shape only. A true test needs a stall injected
  inside the vehicle paste path, which means editing the mod's code under test; the judge has no way to do that without
  a hook the builder provides. Open: ask the owner whether the builder should expose a dev-only hook, or accept the
  presence check plus an ACF `inject` run showing real spawn stalls named in the log.
* The TW cause is attributed by timer name (the brief's choice). A builder that attributes by the source file of the
  running function would not see the judge's timer as TW: that is a design difference to settle with the owner, not a
  silent pass.
* Wall-clock stalls depend on the machine; the judge's clock sees the same machine, so they are compared with each other.

## Changes after the install (what the installed probe taught the tests)

* The installed probe attributes by the source file of the running function (`lua/tw/` is TW, `lua/tw/dev/` and the
  selftest probe are harness, anything else is outside), and names the cause by the callback ("timer <id>"). A TW_-named
  timer in a foreign file is therefore outside TW. The judge's TW stall now lives in `ship_a_tw_stall.lua`, copied into the
  clone as `lua/tw/zz_judge_ship_a_stall.lua`, so both the name and the source are TW's; the outside stall is in the
  judge's non-TW file with no TW name. A decoy (TW_ name, foreign file) is not tested: the probe's rule is the owner's call.
* The scorer reads the installed fields exactly: `result.json["s1"]` (`worst_ms`, `over_total`, `tw_over`, `outside_over`,
  `spawn_over`, `ticks`, `wrapped`, `events[]` with `T`, `Ms`, `Class`, `Cause`, `Top`, `VehicleSpawn`) and `verdict.json["smooth"]`.
  A check COV-probe-live also requires `ticks > 0` and `wrapped.hook/timer/cascade/ent` all above 0.

## Evidence

Before the install (runs sa0inj, today's code): no `s1` in `result.json` and no `smooth` in `verdict.json` (the code did
not write them); the server hung before a result on that map, so the scorer printed NO RESULT. The injection itself was
verified on that run: the clock file shows TW_JudgeStall_1, JudgeOutsideStall_1 and TW_JudgeStall_2 firing at their drawn
times, each 120.0 ms.

After the install: `--selftest` passes (good, tw-everything, nothing, made-up all behave). Engine runs sa0b, sa1, sa2, sq0
and the plain `swarm.py` controls sctl and sctl2 ended without a result: sa0b and sa2 stopped ticking at about 105 to 140 s
into the war on a drawn map (the judge's clock shows 5 to 7 s ticks while vehicles paste, then silence); sa1, sq0, sctl and
sctl2 never finished booting in 400 to 600 s, including plain swarm.py on gm_construct with none of the judge's files.
Other agents' servers were at the same boot stage for 16 minutes. S1-MEASURE therefore has no engine verdict yet.

## A server that stops ticking is a failure (S1-HANG)

A run with no `result.json` whose clock file shows the war had started (TW units existed) is recorded by the scorer as
FAIL `S1-HANG`, with the clock's worst and last gaps as evidence; swarm's heartbeat kill is how such a run ends. A run whose
server never reached the war (boot) stays NOT RUN, since nothing about TW was exercised. Attribution by the running
function's source file is the intended rule, so a TW_-named timer in a foreign file counting as outside is correct.

## Result on the installed measurement (runs sb1, sb2, scc1 to scc8)

* TRUTH-1 and TRUTH-2 REOPENED. The probe keeps at most 60 events (`Smooth.KEEP`), in time order, TW ones displacing
  non-TW ones. On sb1 (gm_pacific_island_a3) it kept 60 TW events from T 2 to 72.6 s and dropped 190 of 250; on sb2
  (gm_range_e8) it kept 60 TW events from T 2 to 68.5 s and dropped 423 of 483. A stall injected later has no record, so
  "for each TW-caused tick its cause" and "outside stalls kept apart" cannot be shown past about 70 s of a war. Counts
  (`tw_over`, `outside_over`) are complete; the per-event records are not.
* WORST, NOT-INVENTED and GATE pass on both measured runs (worst tick equals the judge's clock to the ms; `smooth` false
  with TW 158 and 213 stalls). The quiet and outside-only plans were not run.
* Coverage: default, `--war-start` and `--duel LT` carry every field; six types were NOT RUN because new servers did not
  boot (silent servers left by other agents, one silent for 15 hours, block new boots).
* Runs sb1 rp_downtown_v2 and sb2 ttt_neptunia stopped ticking during the war: FAIL S1-HANG.
