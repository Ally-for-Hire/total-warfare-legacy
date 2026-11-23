# PB brains (`lua/pb/sv_brain.lua`)

Owner direction (2026-11-19): every brain is a predict -> attempt -> record machine that treats everything as an
outcome it is attempting, with a given set of tools for each; per vehicle, purely probabilistic, no training; when no
tool works, attempt random tools. Things must never "do things forever".

- **Predict:** a tool's chance for an outcome = (successes + Prior * 2) / (tries + 2) from the owner's own record (each
  vehicle has its own; nothing is shared or saved). Expected time = the owner's mean time to success with that tool, else
  the caller's estimate. A tool is drawn with weight chance^3. Both are
  `PB.Adapt.Beta` and `PB.Adapt.Weight`, the same estimate and draw weight the Adapt selectors use (sv_adapt.lua).
  A caller may pass per-call priors (`Begin(..., exclude, priors)`): vehicle movement starts each tool at what
  `Units.Route` learned for that tool from every vehicle of this hull size heading to the goal's 1024 u cell
  (`Unit:RouteContext`), so the type's own record refines a map-wide one instead of a fixed guess.
- **Attempt:** one tool, a deadline of 2.5x the expected time (clamped per tool), and a progress probe: no gain of `Gain`
  for `Stall` seconds ends it. Clocks pause while the owner is busy on purpose (`Try:Hold`).
- **Record:** done / stalled / expired go into the record; a replaced goal aborts without a lesson. Records are shared
  by name (one per vehicle type, one per squad kind) and saved per map (`data/pb/brains/<map>.json`), so later vehicles
  start from what earlier ones of the same type found. Outcomes are keyed by coarse start and goal cells (4096 u),
  falling back to the kind's overall record for places the type has not seen.
  A failed tool is excluded for the current goal; once every tool has failed, tools are drawn uniformly at random.
- **Why:** an attempt can fail with a cause (`Try:Fail(now, "killed:at")`). Each outcome keeps its recent causes
  (older ones fade x0.7 per new failure; in memory only, the situation changes); the strongest is its problem
  (`Brain:Problem`). While there is one, tools are judged on fixing it: chances come from the `fix:<cause>` record,
  starting at the remedy priors the brain was made with (`Brain.New(name, tools, { [cause] = { [tool] = 0.75 } })`)
  and every other tool's own prior. Remedies that keep failing drop below the rest, so the draw turns to anything
  else on the list; a success clears the problem. Every result is logged with its start time, cause and the problem
  it was fixing. Cost: one decision is O(tools); memory O(outcomes x (tools + causes)), bounded at save.

## Converted

| Brain | Outcome | Tools | Probe |
|---|---|---|---|
| squad movement (`sv_infantry_brain.lua`) | reach the squad order's goal | `direct`, `flank_left` / `flank_right` (via a point 800 u to the side), `walk` | squad centre to goal; gain 150 u per 15 s; done within 400 u; paused while fighting or taking cover; escorts follow their vehicle as before |
| vehicle movement (`sv_unit.lua`) | reach the order's goal | `lane` (PB vehicle lanes), `std` / `wide` / `alt` (general nav route styles), `direct` | distance to goal; gain 200 u per 12 s; expected = distance / 250 u/s + 8 s; paused while fighting, holding, yielding or recovering |

The unstick ladder's rungs 1-3 (reverse and turn, mark the spot bad, nudge) stay as reflexes inside an attempt; the old
"give up and hold" and goal shuffling are gone (the attempt stalls and the brain switches tool).

## Bounded without a tool set

- Squad cover: at most 25 s against one threat, then 30 s of carrying on with the order (the AT soldier keeps engaging).
- General assaults: 300 s from launch without taking the objective ends the assault as a failure (`AssaultMax`).
- Anti-armour missiles: end by fuse, impact, lost target or lifetime (`sv_infantry_missile.lua`).

## Next

Cover spot choice, anti-armour weapon choice (already adaptive) and general objective choice as full tool sets.
Owner direction (2026-11-22), queued in this order:
1. DONE (STATE 265): the general as a brain (`G:StartTry` / `G:NoteLoss` / `G:EndTry`, `Gen.Remedies`). An objective
   is an attempt "take:<zone>"; its tool is the force new resources go to. Taken at a fair price = done; taken while
   losing over 2x what it killed + 150 = failed "costly"; not taken = failed with the killer class that cost the most
   ("at" for anti-tank teams; "held" when nothing died). Without a problem the learned counter's pick is the force and
   is booked to the attempt; against a problem the remedy force gets the purchases. Sim A/B (48 seeds, vehicle-only):
   brain on rusher 0.90 / +126, off 0.91 / +142, head to head +8 (mirror noise about 18): neutral.
2. DONE (STATE 267): context. Outcome keys carry "@<geometry>:<players>:<load>" (`Gen.Context`: geometry from the
   vehicle lanes' share of tank-sized clearance, `VNav.RoomyFrac`, tight < 0.25 < mixed < 0.6 < open; pvp when a
   human is among the threats; lag when the governor's scale is under 0.75). Lookups fall back context -> outcome ->
   kind, and results are recorded into each, so learning carries over. Derived start: prior = the learned counter's
   effectiveness x `Gen.ContextMult` (tight: INF 1.3, MBT 0.7, SPG 0.6; open: MBT 1.15, SPG 1.2, INF 0.85; load:
   infantry up to x1.15, vehicles down to x0.95), also applied to ordinary purchases. Brain records persist per map,
   so later battles there start from what earlier ones learned. Offline sim pretraining was not done: the toy sim has
   no infantry and no geometry, so what it would teach is not what the real war rewards.
3. Driving as a brain over the controls: learn each input's effect on forward speed and yaw per vehicle type (an
   online least-squares fit, O(inputs^2) per update) and drive any dupe by choosing the inputs whose learned effects
   best produce the wanted motion.

## One machine (owner direction 2026-11-22: the smallest core that produces the most outcomes)

The mod is one input-output machine: game events in, orders out. Two shared parts carry the intelligence, and a
behaviour that can be an outcome of them is not written separately:

- **What worked** (`PB.Adapt` estimates, `PB.Brain` attempts and causes): learned per context, already shared by
  every picker.
- **Where things happen** (`PB.Field`, `lua/pb/sv_field.lua`): decaying weights on 256 u map cells, one channel per
  kind of event (influence maps; events add, read by position so both route planners share it). Every system that
  weighs ground reads it instead of keeping its own list of bad places.

No arbitrary gates (owner, 2026-11-22): no "wait N s" or "once per N s" decision rules. A behaviour acts, observes
what followed, and keeps a confidence that tests raise or lower and that fades without fresh evidence. In the field
a failure deposits weight and a safe passage takes weight away; time decay only stands for confidence fading.

- **Who costs what** (Intel tolls, `sv_intel.lua`): what each contact has killed of a side, fading. The general's
  hunts and every gunner's target choice (`Units.TollMult`: 1 + toll / own price) read the same numbers, so a
  player, squad or vehicle that keeps killing a side draws its guns and its hunts without a rule naming it.

Steps (each lands with the code it deletes):
1. DONE (STATE 272-273): `PB.Field` with the "stuck" channel, replacing `Nav.PenW/PenT` (`Nav.MarkBad` writes it,
   A* reads it).
2. DONE (STATE 274): a `loss:<side>` channel: every PB vehicle or soldier death deposits price / 100 within 500 u
   where it fell; both planners pay `LOSS_K` x that per cell for the side's own routes, so going around an ambush, an
   AT nest or a kill zone is one rule. A vehicle leaving a cell unhit and unwedged is a safe passage
   (`Field.Walk`, `Field.Pass`): the cell keeps 80% of its stuck and loss weight. A squad that crosses a cell losing
   nobody books the same passage on its side's loss channel (not on stuck: soldiers getting through proves nothing for tracks).
   A watchdog recycle of a vehicle that had driven marks "trap" (half-life 1800 s of play, saved per map): both
   planners pay it like stuck, clean passages lighten it, and `War.TrapNear` keeps a war's base yards off it on the
   first placement pass. The map's traps are learned once, not once per session.
3. DONE (STATE 275): the general reads the field: `G:Utility` adds the side's loss weight at the objective (x
   `Field.COST`) to the expected loss, and travel pays 1 + its stuck weight; `FailWeight`, `Cfg.Stalemate` and
   `Units.GoalFails` are gone (a failed goal is a stuck deposit, `Units.GoalFailed`).
4. DONE (STATE 276): one slot rule, `Cmd.Reassign`: a base holding every slot it may gives one up (`Quota.Victim`)
   to a starved rival, to squads, or to an upgrade, with no cooldown (`YIELD_EVERY`, `UPGRADE_EVERY`, `TRADE_AFTER`,
   `TRADE_EVERY` deleted): the freed slot gates the next, since nothing goes again until it is filled. Whether
   trading for infantry pays is learned where the want is drawn (the general's counter and brain), not per trade.
5. Timer gates to evidence: `GIVEUP_MEMORY` and `FailHalf` are gone (steps 3-4). `Cfg.WantHold` is not a gate but a
   trade-off: in the sim every hold rule (timed, until bought, until its evidence moves or falls, while its threat
   stands) lies on one exchange-versus-ground curve, and 90 s is its best point (GENERAL.md tuning log, 2026-11-22).
   A learned hold (`PB.Adapt` over 45 / 90 / 180 s, each cycle reported as gain / (gain + loss) with a zone at
   ZoneWorth once) was rejected: it bought exchange with ground (GENERAL.md, 2026-11-22). Counting ground as zone-time
   (what held zones pay over the cycle) was rejected too (GENERAL.md, 2026-11-22): a per-cycle outcome sees the exchange
   a long hold wins but not the ground it costs over the game. 90 s stays until an outcome spans the game. `TollHalf`
   and the like follow.

Open queue (2026-11-22, owner direction: every behaviour an outcome of cost and intelligence):
- Learned hunts: a hunt as a brain attempt ("hunt:<contact>"), resolved by whether the side's losses fell after it, so
  whether killing a contact pays is learned instead of weighted (TollWorth stays the prior).
- DONE (STATE 271, timers removed in 276): an INF want with the vehicle share full trades the cheapest calm vehicle
  for squads, one vehicle always kept.
- DONE (STATE 269): the purchase want is held `Cfg.WantHold` 90 s per threat class instead of re-drawn every think.
- Controls learning for driving (item 3 above).

Live: `pb_live_report` includes `Brain.Stats` and the last 10 results; the console logs `[PB-brain]` on each failed attempt.
