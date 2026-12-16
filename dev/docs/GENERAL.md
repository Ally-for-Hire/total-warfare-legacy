# The general (R6): intel, plans, counters, economy

Files: `lua/pb/sv_general.lua` (pure Lua strategy layer), `lua/pb/sv_general_think.lua` (`G:Think`, one method per phase:
PhaseCount, Hunts, Sync, LocalDefence, Reserve, Objective, Pressure, Main, Orders, Purchase, Plan), `lua/pb/sv_intel.lua` (fog memory, exact player profiles,
engine-side world picture, learning hooks), `lua/pb/sv_commander.lua` (`Strategize`: world -> general -> unit orders,
`Produce` buys the general's request), toy war `dev/tests/general_sim.lua`, tests at the end of `dev/tests/run_tests.lua`.

## What it does (one think per base every 4 s, on the existing `PB_Commander` timer)

1. **Intel** (`PB.Intel.World`): own vehicles and squads exact; **players exact** (omniscient: on foot = 40, seated =
   their contraption priced on the same scale as `V.Price`: `100 x ACF cost / cheapest library vehicle`, clamped
   40..5000, +40 per missile rack, x(1 + 0.15 x kills on PB units, max 6), class `air` if more than 350 u above
   ground in the last 30 s, `heavy` >= 400, `armor` >= 200 or calibre >= 75 mm, else `light`; re-measured every 5 s,
   CFW contraption walk capped at 600 entities). **Enemy AI is belief only**: seen within 4500 u of one of our units,
   held zones or the base; unseen contacts halve every 60 s and are dropped after 240 s; looking at a remembered spot
   and not seeing the contact there forgets it (negative information).
2. **Zone estimates** (influence field): `Contact` = enemy cost on the zone (2.2 radii, 3 for our own zones);
   `Enemy` = Contact plus enemy within a further 5000 u weighted down linearly, so a roaming army a few seconds away
   counts. `EnemyCls` = the same per threat class.
3. **Plans** (`G:Think`, sv_general_think.lua), all scored in cost units:
   - **Local defence**: a threat to a held zone up to 30 % of the army is answered by spare units within 5000 u
     (reserve, pressure, free; never the main body) with 1.5x the threat, or not at all.
   - **Main effort**: one concentrated body. Candidates are every zone we do not hold, every held zone under threat
     that local defence did not take, and **hunts** (every contact seen in the last 8 s worth 90+, sized by all the
     enemy that could join that fight). Score = expected net value: `P(win) x (zone worth x {enemy 1.6, ours 1.3,
     neutral 1} + destroyed cost x KillWorth) - expected losses (Lanchester square: winner loses
     C(1 - sqrt(1 - 1/R^2)))` - what that ground already cost the side (its loss field x `Field.COST`), discounted by
     the wait to gather `1.5 x effective enemy` and by travel (times 1 + the stuck weight at the objective, so a goal
     vehicles were recycled short of costs what its routes would). KillWorth is
     0.5 for zones (destroyed units are rebought, a zone keeps paying), 1 for hunts, 1.25 for players.
   - **Stage then assault**: the body gathers at a rally point *behind* our zone nearest the target (toward home,
     where the reachable enemy is under half the body) and launches only when the gathered cost is at least the need
     and at least 75 % of the body is there (or after 150 s). Only the gathered wave attacks; latecomers wait. An
     objective with no known enemy needs no massing: the whole body goes at once (found on gm_bigcity_improved, where
     staging before empty zones delayed every capture past the 150 s run).
   - **Fall back**: a wave under 0.7x of what it faces (or emptied) returns to staging. A threatened rally moves.
   - **Let go**: a threatened zone that is neither defended locally nor the best objective is given up on purpose
     (logged once: "let z go"), so no units are fed into a lost fight.
   - **Reserve**: once any enemy is known, 25 % of the army (from 5 units; a 3-unit army split three ways won nothing on
     gm_bigcity_improved) holds behind the zone nearest home; it
     joins the main body when the main body defends one of our zones, and is rebuilt from the waiting main body.
   - **Pressure**: up to 20 % of the army (cheapest, fastest units first) takes empty zones and probes faded ones,
     front first: zones nearest the line equidistant from our home and the nearest enemy base (`W.Foes`), zones on the
     enemy's half weighted 3x, so the first small fights happen in the middle early.
   - **Evade**: a waiting unit (reserve or staging) that a stronger enemy can reach (1.2x our cost around it) falls
     back home instead of being overrun where it stands, unless a fresh contact is already within `EvadeFightD`
     (2000 u): running under fire cost more than fighting in the toy war.
   - **Assault threshold, learned**: each new zone objective draws its ratio from `Cfg.AssaultRatios` (1.2/1.5/2) via
     `PB.General.Assault` (`PB.Adapt`, saved in the per-map adapt file, so it is learned per map). When the assault
     ends (taken, fell back, objective gone) it reports `0.65 x killed/(killed+lost) + 0.35 x taken`. Hunts keep the
     fixed 1.5 and teach nothing (a fresh contact is now or never).
   - Plan label (menu/probe): `defend`, `counter` (building against a player threat), `hold`, `retake` (a zone lost
     in the last 180 s), `flank` (attacking an enemy zone under half the strongest enemy zone), `assault`,
     `build-up`, `stage`.
4. **Composition request**: per threat class, known threat cost (players x1.25) minus how much our army covers it
   (`cost x learned effectiveness x 2`); the class with the largest gap is answered by `PB.General.Counter`
   (`PB.Adapt`, context `vs:<class>`, prior = the seed table in `sv_general.lua`). The commander buys that role
   (`Cmd.Buy` still picks the dupe, context unchanged `role:<role>`; the unit also records `BuyPlan`, `BuyCls`).
   Infantry is one of the options (`INF`, while infantry is on): a general that wants infantry buys no vehicle and
   its empty vehicle slots become squads instead (`Inf.WarSlots`, two per slot, anti-tank teams while the want is
   against armour). With every slot filled, the commander trades its cheapest calm vehicle no player is near for
   squads (`Cmd.Reassign`, `Quota.Victim`; the last vehicle kept; the freed war slot stops a second trade). A dug-in objective (enemy estimate `Gen.DUG_IN` 600 or more, `Cfg.DugIn`) halves infantry's draw
   weight (`Gen.DugInMult`, an option `Mult` in `PB.Adapt` Choose), so armour answers a fortress.
5. **Learning**: every PB death reports the killer's class did well against the victim's class and the victim's
   badly against the killer's, weighted by victim cost / killer cost (0.2..1) and capped per source (`PB.Adapt`).
   Player kills on PB units and PB kills on players are learned the same way, and so are soldiers: a soldier's death
   (`Intel.SoldierDied`) books its share of the squad price lost and killed and teaches the killer's class against
   `INF`; a vehicle killed within 15 s of a squad's hit (`LastSquad`) credits that squad (`INF` against its class). The table persists per map with the
   purchase learner (`data/pb_bases/adapt/<map>.json`, key `Counter`).

Orders are deduplicated per unit (same type, zone id, task and within 600 u = no new order; a chase re-orders only
when the quarry moved 2000 u), so a unit is re-pathed about every 24 s on average (toy war: 2.4-2.9 orders per
unit-minute).

## Cost

One think: 0.16-0.24 ms in LuaJIT for 20 zones, 60 units, 40 threats (test `general: one think`). Work is
O(zones x threats + units x (units + threats)) with small constants (rally/evade safety checks walk the threat list);
at PB's sizes (<= 30 units per base, ~10 zones) that is a few thousand arithmetic operations every 4 s per base.
Measured in game under the existing `commander.plan` span (see Evidence).

## Toy war (dev/tests/general_sim.lua) and what it shows

Seven zones between two homes 24000 u apart, unit cap 14 per side, Lanchester-style fire in cost units with a hidden
true effectiveness table, capture in 10 s, each side seeing the other only through its own intel memory.

Gates in `run_tests.lua` (all pass): builds up instead of attacking when too weak; assaults only massed (launch ratio
>= 1.5) and together while a reserve stays back; falls back when the wave is outmatched; picks the weakly held zone;
keeps 25 % reserve; local defence for a small threat, lets a hopeless zone go without sending anyone; hunts a lone
1500-cost player tank with 30 massed units; answers a player aircraft with AA, then switches to IFV after AA keeps
dying; 20-minute two-general war: >= 5 assaults each, reserve held >= 80 % of thinks, <= 12 objective switches and
<= 4 orders per unit-minute, no errors.

**Honest result against a naive rusher** (every unit drives to the nearest zone it does not hold, all the time),
8 seeds x 20 minutes: the general **wins on territory** (4.6 vs 2.4 zones held at the end on average, ahead on 6 of
8 seeds) and loses very little (1 550 cost in total over 8 games), but in the few fights it takes its exchange ratio
is still **below 1 (0.55)**. The naive army is a single blob at the unit cap; the general never gets the 1.5x local
superiority it requires, so it dodges it and takes zones elsewhere. The leftover version lost 12 000 cost per game at
0.7, 70 % of it feeding defences at under 0.5x local strength. Next lever: a learned assault ratio (adapt the 1.5
from wave outcomes) and defender advantage, which the toy does not model. Smart vs smart is roughly even (0.55-1.83
per side per seed).

**2026-11-19 (engage task)**: 150 seeds x 20 min (seeds 501-650, same harness both sides): main 0.56 (43 750 killed /
78 800 lost), now **0.65-0.67** with **1.8x as much fighting** (76 700-80 150 killed). What moved it: no flight from
an enemy within 2000 u (0.54 -> 0.62 alone on seeds 1-120) and no reserve under 5 units (0.60 -> 0.65). Front-line
probes alone cost exchange (0.72 -> 0.58: lone probes meet the rush) and are only a net gain together with the
no-flee rule. KillWorth 1 reached 0.78 with 5x the fighting but breaks the "chooses the weakly held zone" contract
test, so it stays 0.5. Harness: `dev/tests/general_sim.lua` via a seed loop (see dev/docs/ENGAGE.md).

Fixed on the way: the order dedupe compared rebuilt zone tables, so every member was re-ordered every think
(7.5 orders per unit-minute); and an emptied assault wave could stay in `go` forever against an empty zone.

## Wiring (`sv_commander.lua`)

`Strategize(Base, S, Mine)` builds `PB.Intel.World`, runs the base's general (`Base.PBState.General`), applies orders
as `U:SetOrder({ Type, Zone = zone entity or nil, Pos, Task })` and returns `Infos` (the old zone assessment, the
general's objective first) for infantry and the production fallback. `Produce` buys `R.Want`. Decisions are logged
as `[PB] general <faction>: ...` (objective, ASSAULT, fall back, let go, took). `PB.Commander.GeneralStats()` gives
plan, army, reserve, assaults, fallbacks, let-go count, switches, groups, orders, evades, killed/lost cost and the
exchange per faction; the self-test probe stores it in every row as `gen`.

Beside the orders, each think ends its `PhasePlan` with `G:WishPlace`, which writes what the general just chose as place
value by time (`Gen.Wish.Set`, valued with `Gen.Stake`, the holding worth in `G:Utility`'s gain; the enemy kill worth stays out of it, since bodies weigh that as hurt): the BUILD_PLAN "heaven" output
that bodies will weigh in one value sum (dev/docs/ARCHITECTURE.md, "Heaven and earth"). Nothing reads it yet.

## Banter (`sv_banter.lua`)

The two generals trash-talk each other on a HUD radio feed (bottom centre, up to 3 lines that fade after 7 s, also
printed to the console; never the chat box), and every line is a real decision: `G:Tell(kind, zone)` follows each
decision log line and calls the general's `Intent` callback (set in `sv_commander.lua` to `PB.Banter.Intent`). Kinds:
objective, assault, forced (attacking under strength), took, timeout (stalled, regrouping), fallback, abandon (let a
threatened zone of its own go) hunt (sent units after one raider; the line names its class, "your artillery") and rearm (one of its units
rearmed at a zone it holds, sv_resupply.lua R.Rearmed: that zone is feeding its army; a home rearm says nothing).
A hunt speaks once, when picked. The rival answers with chance 0.6 after 3-6 s. Lines are rate-limited per general
(`pb_banter_gap`, default 20 s; took, assault, fallback and forced wait at most 8 s) and globally (6 s between any two
lines); a speaker never repeats its last line of a kind. `pb_banter 0` silences it for everyone; the feed is faction intel,
opt-in per player with `pb_hud_intel 1` (PB menu > Settings > Faction intel); the server sends banter only to those players. Probe: `pb_live_report banter`.

## Evidence (server runs, 150 s, seed 11, slot 2)

| Run | Code | Map | Gates failed | Notes |
| --- | --- | --- | --- | --- |
| general-1 | fbb56f9 | gm_construct | none | 14 general decisions, exchange Red 0.4 / Blue 1.0 |
| general-1 | fbb56f9 | gm_bigcity_improved | moved, killed, captured | regression: staging before empty zones |
| general-base | main 8167e45 | gm_bigcity_improved | killed | baseline for the regression |
| general-2 | d34ccae | gm_construct | killed | 4 captures, 85 hits, 0 kills in 150 s |
| general-2 | d34ccae | gm_bigcity_improved | captured | units on capture orders crawl (0-13 km/h, stuck counts rising, 6 recycled); baseline captured 1 |

No PB errors in any run. `killed` and `captured` at 150 s are single-event gates (0 vs 1) and moved between runs of
the same code; longer runs are needed to judge them. Probe rows carry `gen` (plan, assaults, fallbacks, let-go,
switches, groups, orders, evades, killed/lost cost, exchange per faction).

## Tuning knobs

`PB.General.Cfg` (sv_general.lua) and `PB.Intel.Cfg` (sv_intel.lua); every value is commented in place. The ones
with the most effect in the toy war: `ReserveMinUnits`, `EvadeFightD`, `KillWorth`, `EvadeRatio`.

## Not done

- Infantry squads are counted (fixed, cost 45 each) but not ordered by the general; `Inf.Plan` still escorts and
  follows the general's objective zone. Garrisons (squads holding front zones) are not A/B'd: in the toy war a
  zone flips when one side stands on it alone, so a garrison would win by the model's own contest rule. It needs live
  evidence of what PB squads do on a zone first. Live so far (STATE 247): in 240 s war runs zones change hands once or
  twice and none was ever retaken, so a garrison cannot show an effect there; 900 s soaks (STATE 248) retook none either. Spare squads now
  sweep to the general's hunt objective (the anti-tank team used to stand idle through every hunt).
- Flank axis from the influence field (a second approach route) is not chosen: "flank" today means attacking a
  weakly held enemy zone; routes are still `sv_unit.lua` avoidance (`U.Diff.Flank`).
- Reserve share is a fixed number (0.15, sim A/B in the tuning log), not learned; it forms only at 5+ army units. The assault ratio is learned (above) but not yet verified to converge
  in a long server soak.
- Aircraft are not bought (roster excludes them); `air` threats are answered by AA vehicles and learned substitutes.

## Territory (the front)

A zone we do not hold whose nearest other zone is ours is the front (`z.Front`, set each think in PhaseObjective; nearest
neighbour, so it works at any map scale). Its zone worth counts `FrontierBonus` (0.3) more in `G:Utility`, so the
general grows a connected front instead of reaching for isolated deep zones it cannot hold. `Cfg.Frontier`, on.

## Doctrines

A live general draws a doctrine when its base first plans (`Gen.PickDoctrine`, `Gen.Cfg.Doctrines`, on by default) and
logs it (`[PB] general <name>: doctrine raider`). A doctrine is a Cfg overlay between the general's own Cfg and
`Gen.Cfg`; `Gen.New` without one is standard, so tests and sims stay deterministic. Offered, among those the war's other generals are not playing (any, once all are taken), drawn by this map's record
(`Gen.DoctrineAdapt`, saved with the map's lessons as "Doctrine"): every learned assault of a general that drew a
doctrine reports the same outcome the assault ratio learns from (exchange plus whether it took the objective), so the
draw leans to what has worked on this map and still tries the rest. `standard`;
`raider` (PressureFrac 0.35, ProbeCost 100, HuntMin 60: more cheap units taking and probing zones, smaller hunts);
`hunter` (HuntMin 45, HuntTol 1500: chases smaller, staler contacts); `prober` (ProbeCost 140: probes
more strongly held zones). Tried and not offered: aggressive (Patience 45, FallbackRatio 0.75, SwitchMargin 1.2,
MinCommit 15), cautious (Patience 150, FallbackRatio 1.05, EvadeRatio 1.0), flanker (DistScale 20000, RallyMin 2600),
screen (PressureFrac 0.3, ProbeCost 80), patient (Patience 120, MinCommit 40); numbers in the tuning log.

## Tuning log

| Date | Change | Evidence |
| --- | --- | --- |
| 2026-11-22 | HuntAge (8 s) and TollAge (30 s) deleted: a contact is a hunt while its believed cost (fading unseen, Intel HalfLife) or its toll is HuntMin+, and Intel:Sweep ends it once its spot is seen empty | Sim 48 seeds (scratchpad knobs_huntage, huntage.out), rusher exch / margin, vs standard exch / margin: with ages 1.17 / +110, 0.87 / -20; without 1.18 / +112, 0.88 / -18; hunter without 1.11 / +102, 0.87 / -24. Within noise (hunts rarely decide the sim): the clocks earned nothing |
| 2026-11-22 | No change: the learned want hold with ground as zone-time (each hold cycle's outcome gain / (gain + loss), gain = enemy cost killed + what our zones paid over the hold, loss = cost lost + what theirs paid, 2.5 a zone per second) rejected | Sim 48 seeds (scratchpad knobs_learnhold*, zonetime.out): fixed 90 s 1.19 / +100, vs standard 0.88 / -16; learned carried 1.41 / +42, 0.93 / +18; learned fresh 1.47 / +48, 0.93 / -16. Valuing ground by its income did not move the learner off the exchange end of the curve: per cycle, kills (thousands) still outweigh zone income (hundreds), and a long hold wins the exchange it measures while the ground it gives up shows only over the whole game. A per-cycle outcome cannot see the trade; 90 s stays |
| 2026-11-22 | No change: a learned want hold (`PB.Adapt` over 45 / 90 / 180 s per map, each cycle reported as gain / (gain + loss), ground at ZoneWorth per zone taken or lost) rejected | Sim 48 seeds (scratchpad knobs_learnhold*): fixed 90 s 1.19 / +100, vs standard 0.88 / -26; learned carried over battles 1.37 / +40, 0.95 / -4; learned from fresh 1.52 / +34, 0.90 / +10. It learned long holds because a zone counted once at ZoneWorth while kills run to thousands: the cycle outcome undervalues ground that pays income for as long as it is held |
| 2026-11-22 | No change: evidence rules in place of the 90 s purchase-want hold (`Cfg.WantHold`) all rejected | Sim 48 seeds (scratchpad knobs_want*), rusher exch / margin, vs standard exch / margin: old 90 s 1.19 / +110, 1.01 / +0 (rerun 1.20 / +102); release on purchase 1.24 / +46; re-draw when the held want's estimate moves 1.29 / +70, 0.84; both 1.22 / +50; re-draw when it falls 1.23 / +70, 0.89; release on purchase + falls 1.27 / +38; hold while the main threat class stands (no timer) 1.40 / +60, 0.91; no hold 0.95 / +132. Every hold rule lies on one curve (commitment buys exchange, costs ground) and 90 s is its best point so far: the length is a trade-off to learn per map (BRAIN.md step 5), not a rule to replace |
| 2026-11-22 | Stalemate memory (FailPenalty 150 / FailHalf 180) and the failed-goal list (90 s, 800 u) removed; the objective score subtracts the side's loss field at the objective and travel pays its stuck weight; sim units book loss deposits and safe passages like the game | Sim 48 seeds (scratchpad knobs_recall), rusher exch / margin, vs standard exch / margin: stalemate (old) 1.21 / +104, 0.88 / -12; field 1.19 / +100, 0.84 / +18; both 1.26 / +98, 0.91 / -2; neither 1.24 / +100, 0.87 / +6. All within noise: the penalty no longer earned anything (the brain's take:<zone> attempts cover it); the field is the evidence-based memory that also reaches routes |
| 2026-11-21 | No change: second knob sweep against the new standard (ZoneWorth 300, LocalFrac 0.45, ReserveFrac 0.15) | Sim 48 seeds (scratchpad knobs_ab3), rusher exch / margin, vs standard exch / margin. Standard 0.91 / +142, 1.01 / -4. SwitchMargin 1.2 0.84 / +150, 1.07 / -18; 1.6 0.87 / +138, 1.02 / -8. Patience 60 0.82 / +132, 1.04 / -10; 120 0.92 / +136, 1.02 / +0. MinCommit 15 0.85 / +108; 40 0.79 / +110. PressureFrac 0.1 0.78 / +124, 0.95 / -36; 0.3 0.74 / +126, 1.09 / +8. ProbeCost 40 0.66 / +130; 90 0.79 / +112, 1.01 / +20. ScoutD 1800 0.86 / +110; 3500 0.81 / +130, 1.10 / -18. SupportD 1600 0.79 / +132; 3000 0.92 / +118, 0.91 / -6. HuntMin 60/120, AssaultMax 200/420, FailPenalty 75/300: (nearly) identical to standard, they rarely fire in the sim. None better on all four: the current values are a local optimum for this sim |
| 2026-11-21 | ZoneWorth 400 -> 300, LocalFrac 0.3 -> 0.45 | Sim, fresh learned state per game, overlay on side 1 (scratchpad knobs_ab): 48 seeds (standard rusher exch 0.67 margin +130, vs standard 1.11 / -12): ZoneWorth 300 0.82 / +144, 1.14 / -4; 550 0.65 / +142, 1.10 / +6; KillWorth 0.3 0.62 / +116, 0.99 / -20; 0.8 0.60 / +154, 1.11 / +2; DefendRatio 1.2 0.65 / +146, 1.07 / -10; 2.0 0.69 / +160, 1.06 / -20; EvadeRatio 1.0 0.68 / +146, 1.04 / +8; 1.5 0.71 / +148, 0.94 / +18; LocalFrac 0.2 0.58 / +142, 1.11 / -16; 0.45 0.79 / +136, 1.12 / -6; StageMax 150 and 360 identical to standard (never fires in the sim). 96 seeds (standard 0.74 / +262, 1.03 / -2): ZoneWorth 300 0.85 / +262, 1.06 / -4; 250 0.93 / +238 (zones lost), 1.06 / -6; LocalFrac 0.45 0.79 / +272, 1.02 / +6; 0.6 0.77 / +266, 1.01 / +12; both 0.85 / +274, 1.06 / +0: better on all four. Doctrines re-measured against the new standard (96 seeds): rusher exch all 0.85, margin raider +244, hunter +262, prober +242 (standard +274); vs standard raider 1.11 / +15, hunter 0.98 / -8, prober 0.95 / +32: kept. Frontier and the hot zone not re-measured |
| 2026-11-21 | ReserveFrac 0.25 -> 0.15 (the reserve forms only with ReserveMinUnits 5 or more army units, so live wars of 2-4 per side rarely have one) | Sim, fresh learned state per game, overlay on side 1 (scratchpad reserve_ab): 48 seeds: standard rusher exch 0.61 margin +144, vs standard 1.19 / -30; min3 and min2 (reserve forms sooner) 0.59 / +144, 1.01 / +2; no reserve 0.88 / +146, 1.80 / -30; 0.35 0.42 / +98, 0.87 / -13. 96 seeds: standard 0.60 / +268, 1.09 / -28; no reserve 0.88 / +252, 1.73 / -56 (kills for zones); 0.15 0.72 / +262, 1.25 / +2: better exchange both ways, zones level or better |
| 2026-11-21 | REJECTED, not shipped: capture intel (a zone that turns enemy with no known enemy near it adds an unseen contact there, cost 150 armor, for hunts and zone estimates). Idea from a live 2 v 2 capture race on emp_alpinerush_b3 (no contact in 300 s) | Sim general vs general, 24 seeds x 900 s, fresh learned state per game, the flag on one side, sides swapped: 2 units a side, zones held by the capture-intel side -0.29 / -0.37 against off/off, deaths per run 1.2 -> 1.0-1.1 (no extra contact); 4 units -0.13 / +0.34. It chases a zone the enemy has already left instead of taking ground |
| 2026-11-21 | Doctrines: a live general draws standard or raider per match (Cfg.Doctrines) | Sim, fresh learned state per game, the doctrine on side 1 vs the rusher and on alternating sides vs a standard general, 24 / 48 seeds x 1200 s. Standard: rusher exchange 0.80 / 0.59, margin +52 / +120; vs standard 0.94 / 1.00, margin +3 / -8 (the noise floor). Raider: 0.53 / 0.51, +82 / +146; vs standard 1.03 / 1.02, +10 / +4 (more zones, fewer kills: kept). Aggressive 0.61 / 0.47, +42 / +114; vs standard margin -8 / -15. Cautious 0.53 / 0.44, +66 / +132; vs standard -9 / -6. Flanker 0.42 / 0.40, +54 / +120; vs standard exchange 0.85 / 0.89. The last three are not offered |
| 2026-11-21 | Doctrines hunter and prober added | Same harness, 24 / 48 / 96 seeds. Standard: rusher exchange 0.80 / 0.59 / 0.49, margin +52 / +120 / +224; vs standard 0.94 / 1.00 / 0.97, margin +3 / -8 / -16 (noise floor). Hunter: 0.73 / 0.55 / 0.47, +50 / +118 / +222; vs standard 0.97 / 0.99 / 0.97, +9 / +6 / -10 (neutral: kept for variety). Prober: 0.66 / 0.57 / 0.45, +52 / +124 / +270; vs standard 1.09 / 1.03 / 1.04, +10 / +18 / +0 (kept; not the default, it gives up some exchange). Screen (PressureFrac 0.3, ProbeCost 80) 0.56 / 0.47 and patient (Patience 120, MinCommit 40) 0.57 / 0.50 lost exchange: not offered |
| 2026-11-21 | Frontier on (FrontierBonus 0.3): the front is worth more | `PB_GEN_AB=Frontier`, 48 seeds: rusher exchange 0.59 -> 0.61, margin +120 -> +144, general vs general deaths 958 -> 1139 (more fighting). Doctrine harness (one side on, sides alternating), 48 / 96 seeds: rusher exchange 0.59 / 0.49 -> 0.61 / 0.60, margin +126 / +224 -> +144 / +268; vs a standard general margin +24 / +22 (standard vs itself -8 / -16). Bonus 0.5: 0.63 / 0.65, +122 / +258; 0.8 (48 seeds): 0.55, +132. A fixed distance (4000-6000 u) never fired: sim zones are 8000+ apart, so the front is the nearest neighbour |
| 2026-11-21 | REJECTED, not shipped: reach (a zone also faces ReachFrac 0.3 / 0.6 of the enemy that can reach it) | `PB_GEN_AB=Reach`, 48 seeds: on and off identical. `Intel.ZoneEstimates` already adds every contact within `Influence` of the zone on a fading kernel, so `z.Enemy` is the reachable enemy: "flank where the enemy is thin" is already what the utility does |
| 2026-11-21 | REJECTED, not shipped: counter-attack window (after a won fight, decayed kills >= ExploitMin and > ExploitMargin x losses, half-life 20 s, a staging wave launches at ExploitCut of its need) | `PB_GEN_AB=Exploit`, 48 seeds, off: rusher exchange 0.61, margin +144. Min 300 / margin 2 / cut 0.75: identical; 150 / 1.5 / 0.75: 0.60, +144; 150 / 1.5 / 0.5: 0.62, +138; 300 / 2 / 0.5: 0.61, +144. One side on vs a standard general (alternating): margin -30 (standard vs itself) -> -30 / -24. No measurable effect: a won fight already shrinks the estimate the launch uses |
| 2026-11-21 | Hot zone (pb_hot_zone 300): the war names one zone, not a base's home zone, worth Intel.HOT_VALUE 2 to every general for 300 s, announced and framed orange on the HUD | Scratch sim (hot zone rotating every 300 s through the five middle zones), 48 seeds x 1200 s. Value 1 (off): general vs general flips 67.6 / game, deaths 23.7; rusher exchange 0.61, margin +144. Value 2: 68.2, 25.3; 0.62, +158 (kept). Value 3: 68.2, 25.4; 0.69, +130 (costs zones). The point is a moving front players can follow; the generals do not lose by it |
| 2026-11-30 | Territory: objectives are regions (sv_regions.lua: 3 x 3 sector cells, Value = worth over the average region, Pos = the side's next cell in it); the hot zone is replaced by announced assaults (sv_assault.lua: the launched main body's region worth x2 to every general while it lasts); a launch also waits for Supply >= min(sent, enemy estimate) (Stats.SupplyWaits) | Unit tests (regions_test, assault_test); headless war STATE 699. Not re-simmed: the sim has no supply, so the new launch rule never binds there |
| 2026-11-21 | REJECTED, not shipped: hot zone prize (the holder when it moves on earns 30 / 60 s of its income) | Same scratch sim, 48 seeds: prize 0 / 30 / 60 s all identical (flips 68.1, deaths 25.0, mean abs margin 2.21, rusher 0.62 / +158). Both sides sit at the unit cap with supply to spare, so more supply buys nothing; a reward has to be something the cap does not block |
| 2026-11-21 | Hot zone holder may field one vehicle over its cap, fair share and the global cap (Quota.HOT_SLOTS 1) | Same scratch sim (holder's AtCap and purchase cap +N), 48 seeds: +0: mean abs end margin 2.17, deaths 24.9, rusher 0.62 / +158; +1: 1.46, 25.0, 0.62 / +150; +2: 1.88, 26.8, 0.64 / +130. 96 seeds: +0: 2.02, 25.2, 0.63 / +284; +1: 1.58, 26.5, 0.58 / +296. Kept for closer wars (the reward is worth fighting for and changes hands) |
| 2026-11-22 | REJECTED part: a dug-in objective also weighing MBT/IFV/SPG up 1.5x | Vehicle-only sim, 24 seeds: rusher exch 0.89 / +58 on vs 0.93 / +68 off, vs standard within the mirror noise (-16). Kept only the infantry half (x0.5 at a fortress), which the vehicle-only sim cannot see; the counter table learns infantry's real exchange |
| 2026-11-22 | Purchase want held WantHold 90 s while the main threat class stays the same (it was re-drawn every think: live ws90 cycled LT, AA, SPG, INF within minutes) | 48 seeds, rusher exch / margin: hold 0 0.87 / +118; 45 s 1.25 / +80; 90 s 1.20 / +102 and 1.19 / +108; 120 s 1.40 / +46; 180 s 1.40 / +84. Shipped 90: ground as without a hold within noise, exchange +37% |
| 2026-11-22 | SUPERSEDED the row below (owner: no special player relations; every behaviour an outcome of cost and intelligence). Contacts carry a toll (Intel: cost of ours each killed, halving per 120 s; booked for PB vehicles, squads and players alike); a toll of HuntMin+ makes a hunt candidate even cheap and for TollAge 30 s, kill worth 0.75 + TollWorth x toll / cost (max +1.25), RampageToll 400 taken at once; purchases weigh cost + toll / 2 and plan "counter" means the threat comes from contacts that have been killing us. Players are fogged like any contact (Intel.Cfg.PlayerFog) | Sim (now books tolls and fogs players), 48 seeds, rusher exch / margin: no toll 0.89 / +126; TollWorth 0.5 0.96 / +14 (every variant beat it head to head by +20..30); 0.25 1.05 / +68; 0.1 0.87 / +118; 0 0.89 / +108. Shipped 0.1: as good as none on territory; higher worths trade territory for exchange |
| 2026-11-21 | Player hunts harder (owner): any known player hunted for HuntPlayerAge 30 s after last seen whatever his cost, kill worth HuntPlayerWorth 2, re-ordered per HuntPlayerTol 1000 u, taken up at once (even mid-assault), and HuntPlayerFirst puts a winnable player hunt before every zone. Vehicle contacts unchanged | dev/tests/player_hunt_test.lua. Risk, known: the 2026-11-19 row below saw generals that over-valued hunts never take zones; this only applies while a side knows a hostile player, so AI-vs-AI wars are unaffected |
| 2026-11-19 | Hunt objectives value a kill at 0.75 (a player 1.0), was 1.0 / 1.25 | With 1.0 the generals only hunted once contact was made and never took zones (war-start runs: 0 captures). Sim vs naive rusher: zones 2-5 -> 5-2 |
| 2026-11-19 | FallbackRatio 0.9, was 0.7 | Sim sweep (fallback x assault ratio x evade ratio): 0.9 is the only setting with exchange 1.00 and zones 6-1; neighbours drop to 0.0-0.4. War-start runs on construct, bigcity, flatgrass: all gates pass (ws8) |
| 2026-11-19 | ZoneWorth kept at 400 | 550 and 700 won zones but traded 0.20 |
| 2026-11-19 | Fire support: in a wave with direct-fire vehicles, SPGs hold SupportD = 2200 back on the rally side of the objective (Task "support") | The sim gave every role a 2000 u range, so SPGs held back never fired; it now gives SPGs 3000 (`Sim.RangeOf`; in the game they engage to 9000 and already stop at a 2500 standoff). Same sim, vs naive rusher: old general exchange 0.20, zones 4-3; with fire support 0.50, zones 6-1. War-start runs: not yet (no game while the owner plays) |
| 2026-11-19 | Scouting: while the main body stages, its lowest-id LT holds ScoutD = 2500 in front of the objective (Task "scout"; counts as gathered, goes with the wave; Cfg.Scout) | Sim vs naive rusher over 8 seeds (1-8): off killed 4000 / lost 8650 (0.46), zone margin +16; on 4100 / 9250 (0.44), margin +22. Kept for the zones; the scout is sometimes lost. War-start runs: not yet |
| 2026-11-19 | CORRECTION to the scouting row: its 8-seed numbers ran each game on the learned state the previous games left (Gen.Counter / Gen.Assault are global), so they were confounded. Clean A/B (`PB_GEN_AB=Scout PB_GEN_AB_SEEDS=24 luajit dev/tests/run_tests.lua`, fresh learned state per game) | Formations off, 24 seeds vs rusher: scouting off exchange 0.42, zone margin +62; on 0.53, +74. Scouting kept |
| 2026-11-19 | Formations: assault wedge on the objective (heaviest vehicle at the point, rows inside 0.8 of the zone radius) on; staging line abreast at the rally (inside 0.8 of GatherR) off | 24 seeds vs rusher with scouting: neither 0.53 / +74; wedge 0.80 / +50; line 0.59 / +56; both 0.65 / +24. Without scouting: neither 0.42 / +62, both 0.44 / +64. The wedge buys exchange for some territory; the line only cost territory. War-start runs: not yet |
| 2026-11-19 | CORRECTION to the fire-support row: its 0.20 -> 0.50 was one back-to-back run (confounded like the scouting one). Clean A/B with a Cfg.Support switch (`PB_GEN_AB=Support PB_GEN_AB_SEEDS=24`, scouting and wedge on) | Off: exchange 0.61, zone margin +56; on: 0.80, +50. Fire support kept |
| 2026-11-19 | Stalemate memory: each failed assault takes FailPenalty = 150 off that objective's utility, halving every FailHalf = 180 s; taking it clears the record (Cfg.Stalemate) | 24 seeds vs rusher: exchange 0.80 both, zone margin +50 -> +52 (the rusher never builds a defence that stalls an assault, so this sim cannot show the case it is for); general vs general deaths 616 -> 486 (fewer waves fed into one objective). Kept; war-start runs: not yet |
| 2026-11-20 | No progress (Cfg.ForceProgress, NoProgress = 300 s): a side at its unit cap (its own or the global, governor-scaled one) that has not launched for 300 s attacks with what it has gathered; a forced wave falls back only after losing half its launch cost; forced launches teach the assault threshold nothing | Live 2-hour soak: two capped, evenly matched armies (each saw the other's 6 vehicles at ~2700-3200 cost; main bodies 1786 and 2152) staged for 2-2.6 hours and never attacked. Live after the fix: "NO PROGRESS: assault Charlie anyway" after 870 s (the first version then turned back on the next think: fixed; after the fix a forced wave of 2 (1200 vs est 1062) fought
until destroyed, and the restarted war kept moving: assaults on both sides, Bravo and Alpha changed hands). The toy sim never stalls this way (A/B identical; capped 4-unit sim: 0 forced launches) |

The sim is sensitive (single-parameter changes swing the exchange ratio from 1.00 to 0.00), so every change here is
checked in real war-start runs, not only in dev/tests/general_sim.lua. Compare features with the A/B mode, never with
back-to-back single runs: `PB_GEN_AB=<Cfg flags> [PB_GEN_OFF=<flags>] [PB_GEN_AB_SEEDS=24] luajit dev/tests/run_tests.lua`
runs each flag off and on over many seeds from fresh learned state.

## Player pings

A player of a side runs `pb_ping` (or the menu button) aiming at or near a zone: for 120 s that side's world model gives
the zone `Value = 2.5` (sv_intel.lua `Intel.Ping`). Gain in `G:Utility` scales with Value, so the general pushes for the
pinged zone when the trade is worth it and still refuses a losing one.

## Forward depots seen

A unit rearming at a zone its side holds (sv_resupply.lua `R.Rearmed`) is seen by every enemy side that has it fresh in
its intel (seen within `DEPOT_SEEN_S` 15 s): that side marks the zone and its general values it `DEPOT_VALUE` 1.8 times
for `DEPOT_FOR` 120 s (`Intel.DepotValue`, multiplied with a ping). The rearm is said on the radio (banter `rearm`); the
rival answers only if it saw it, so its "on the target list" reply is true. dev/tests/depot_intel_test.lua.

## Infantry army

In a war without vehicles (`tw_max_units 0`, ACF absent, or a map too small to drive on) the same general commands the
rifle squads (`sv_army.lua`, `tw_infantry_command`, default 1). `tw_army` prints each side's plan.

| What he does | How |
| --- | --- |
| Stages and masses | the army thinks as for vehicles; a squad's price is scaled to one unit (100) by the men still standing |
| Scouts | one squad is sent short of the objective; a zone nobody has looked at in 45 s is unknown, not empty |
| Strikes or refuses | the assault is launched when the gathered squads cover what was seen there, otherwise the side waits or picks another zone |
| Falls back | a beaten wave retreats; a swarm never does |
| Raiders | a share of squads set by the doctrine (`sh_doctrine.lua` `Raiders`) stay on the guerrilla rules; anti-tank teams, escorts and keepers are never marched |

An order reaches a squad as one rung of `Inf.AssignSpare`: below holding a post or building and the side's defensive
alarms, above the frontier and a pact's attack. Sides without ACF also stop saving supply for a vehicle that can never
be built (`Quota.NoVehicles`).

Limits: sight is a radius (no line of sight), and with any vehicle in the field the squads follow the old rules.
