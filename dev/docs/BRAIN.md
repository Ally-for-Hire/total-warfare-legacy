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

Live: `pb_live_report` includes `Brain.Stats` and the last 10 results; the console logs `[PB-brain]` on each failed attempt.
