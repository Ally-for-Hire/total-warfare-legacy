# The general (R6): intel, plans, counters, economy

Files: `lua/pb/sv_general.lua` (pure Lua strategy layer), `lua/pb/sv_intel.lua` (fog memory, exact player profiles,
engine-side world picture, learning hooks), `lua/pb/sv_commander.lua` (`Strategize`: world -> general -> unit orders,
`Produce` buys the general's request), toy war `tests/general_sim.lua`, tests at the end of `tests/run_tests.lua`.

## What it does (one think per base every 4 s, inside the existing `commander` PB.Sched job)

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
3. **Plans** (`G:Think`), all scored in cost units:
   - **Local defence**: a threat to a held zone up to 30 % of the army is answered by spare units within 5000 u
     (reserve, pressure, free; never the main body) with 1.5x the threat, or not at all.
   - **Main effort**: one concentrated body. Candidates are every zone we do not hold, every held zone under threat
     that local defence did not take, and **hunts** (every contact seen in the last 8 s worth 90+, sized by all the
     enemy that could join that fight). Score = expected net value: `P(win) x (zone worth x {enemy 1.6, ours 1.3,
     neutral 1} + destroyed cost x KillWorth) - expected losses (Lanchester square: winner loses
     C(1 - sqrt(1 - 1/R^2)))`, discounted by the wait to gather `1.5 x effective enemy` and by travel. KillWorth is
     0.5 for zones (destroyed units are rebought, a zone keeps paying), 1 for hunts, 1.25 for players.
   - **Stage then assault**: the body gathers at a rally point *behind* our zone nearest the target (toward home,
     where the reachable enemy is under half the body) and launches only when the gathered cost is at least the need
     and at least 75 % of the body is there (or after 150 s). Only the gathered wave attacks; latecomers wait.
   - **Fall back**: a wave under 0.7x of what it faces (or emptied) returns to staging. A threatened rally moves.
   - **Let go**: a threatened zone that is neither defended locally nor the best objective is given up on purpose
     (logged once: "let z go"), so no units are fed into a lost fight.
   - **Reserve**: 25 % of the army (from 3 units) holds behind the zone nearest home; it joins the main body when the
     main body defends one of our zones, and is rebuilt from the waiting main body afterwards.
   - **Pressure**: up to 20 % of the army (cheapest, fastest units first) takes empty zones and probes faded ones.
   - **Evade**: a waiting unit (reserve or staging) that a stronger enemy can reach (1.2x our cost around it) falls
     back home instead of being overrun where it stands.
   - Plan label (menu/probe): `defend`, `counter` (building against a player threat), `hold`, `retake` (a zone lost
     in the last 180 s), `flank` (attacking an enemy zone under half the strongest enemy zone), `assault`,
     `build-up`, `stage`.
4. **Composition request**: per threat class, known threat cost (players x1.25) minus how much our army covers it
   (`cost x learned effectiveness x 2`); the class with the largest gap is answered by `PB.General.Counter`
   (`PB.Adapt`, context `vs:<class>`, prior = the seed table in `sv_general.lua`). The commander buys that role
   (`Cmd.Buy` still picks the dupe, context unchanged `role:<role>`; the unit also records `BuyPlan`, `BuyCls`).
5. **Learning**: every PB death reports the killer's class did well against the victim's class and the victim's
   badly against the killer's, weighted by victim cost / killer cost (0.2..1) and capped per source (`PB.Adapt`).
   Player kills on PB units and PB kills on players are learned the same way. The table persists per map with the
   purchase learner (`data/pb_bases/adapt/<map>.json`, key `Counter`).

Orders are deduplicated per unit (same type, zone id, task and within 600 u = no new order; a chase re-orders only
when the quarry moved 2000 u), so a unit is re-pathed about every 24 s on average (toy war: 2.4-2.9 orders per
unit-minute).

## Cost

One think: 0.16-0.24 ms in LuaJIT for 20 zones, 60 units, 40 threats (test `general: one think`). Work is
O(zones x threats + units x (units + threats)) with small constants (rally/evade safety checks walk the threat list);
at PB's sizes (<= 30 units per base, ~10 zones) that is a few thousand arithmetic operations every 4 s per base.
Measured in game under the existing `commander.plan` span (see Evidence).

## Toy war (tests/general_sim.lua) and what it shows

Seven zones between two homes 24000 u apart, unit cap 14 per side, Lanchester-style fire in cost units with a hidden
true effectiveness table, capture in 10 s, each side seeing the other only through its own intel memory.

Gates in `run_tests.lua` (all pass): builds up instead of attacking when too weak; assaults only massed (launch ratio
>= 1.5) and together while a reserve stays back; falls back when the wave is outmatched; picks the weakly held zone;
keeps 25 % reserve; local defence for a small threat, lets a hopeless zone go without sending anyone; hunts a lone
1500-cost player tank with 30 massed units; answers a player aircraft with AA, then switches to IFV after AA keeps
dying; 20-minute two-general war: >= 5 assaults each, reserve held >= 80 % of thinks, <= 12 objective switches and
<= 4 orders per unit-minute, no errors.

**Honest result against a naive rusher** (every unit drives to the nearest zone it does not hold, all the time):
over 8 seeds the general holds about as many zones (2.5-3.6 vs 3.4-4.5 on average depending on tuning) but its
exchange ratio is **below 1 (0.57-0.68)**. The naive army is a single blob at the unit cap, and the general never
gets the 1.5x local superiority it requires, so it mostly dodges and grabs zones rather than winning fights. Before
this pass the leftover version lost far more (12 000 cost per 20 minutes at 0.7, 70 % of it feeding defences at under
0.5x local strength); the current one loses 8 000-11 000. Not solved: making a careful general beat a relentless
blob needs either a learned assault ratio (adapt the 1.5 from outcomes) or a real defender advantage (cover, hull-down)
that the toy does not model. Smart vs smart is roughly even (0.6-1.8 per seed), as it should be.

Fixed on the way: the order dedupe compared rebuilt zone tables, so every member was re-ordered every think
(7.5 orders per unit-minute); and an emptied assault wave could stay in `go` forever against an empty zone.

## Wiring (`sv_commander.lua`)

`Strategize(Base, S, Mine)` builds `PB.Intel.World`, runs the base's general (`Base.PBState.General`), applies orders
as `U:SetOrder({ Type, Zone = zone entity or nil, Pos, Task })` and returns `Infos` (the old zone assessment, the
general's objective first) for infantry and the production fallback. `Produce` buys `R.Want`. Decisions are logged
as `[PB] general <faction>: ...` (objective, ASSAULT, fall back, let go, took). `PB.Commander.GeneralStats()` gives
plan, army, reserve, assaults, fallbacks, let-go count, switches, groups, orders, evades, killed/lost cost and the
exchange per faction; the self-test probe stores it in every row as `gen`.

## Tuning knobs

`PB.General.Cfg` (sv_general.lua) and `PB.Intel.Cfg` (sv_intel.lua); every value is commented in place. The ones
with the most effect in the toy war: `ReserveFrac`, `AssaultRatio`, `KillWorth`, `EvadeRatio`.

## Not done

- Infantry squads are counted (fixed, cost 45 each) but not ordered by the general; `Inf.Plan` still escorts and
  follows the general's objective zone.
- Flank axis from the influence field (a second approach route) is not chosen: "flank" today means attacking a
  weakly held enemy zone; routes are still `sv_unit.lua` avoidance (`U.Diff.Flank`).
- Assault ratio and reserve share are fixed numbers, not learned (next: `PB.Adapt` over ratio options, outcome =
  exchange of the wave).
- Aircraft are not bought (roster excludes them); `air` threats are answered by AA vehicles and learned substitutes.
