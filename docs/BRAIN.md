# PB brains (`lua/pb/sv_brain.lua`)

Owner direction (2026-11-19): every brain is a predict -> attempt -> record machine that treats everything as an
outcome it is attempting, with a given set of tools for each; per vehicle, purely probabilistic, no training; when no
tool works, attempt random tools. Things must never "do things forever".

- **Predict:** a tool's chance for an outcome = (successes + Prior * 2) / (tries + 2) from the owner's own record (each
  vehicle has its own; nothing is shared or saved). Expected time = the owner's mean time to success with that tool, else
  the caller's estimate. A tool is drawn with weight chance^3.
- **Attempt:** one tool, a deadline of 2.5x the expected time (clamped per tool), and a progress probe: no gain of `Gain`
  for `Stall` seconds ends it. Clocks pause while the owner is busy on purpose (`Try:Hold`).
- **Record:** done / stalled / expired go into the owner's record; a replaced goal aborts without a lesson.
  A failed tool is excluded for the current goal; once every tool has failed, tools are drawn uniformly at random.

## Converted

| Brain | Outcome | Tools | Probe |
|---|---|---|---|
| vehicle movement (`sv_unit.lua`) | reach the order's goal | `lane` (PB vehicle lanes), `std` / `wide` / `alt` (general nav route styles), `direct` | distance to goal; gain 200 u per 12 s; expected = distance / 250 u/s + 8 s; paused while fighting, holding, yielding or recovering |

The unstick ladder's rungs 1-3 (reverse and turn, mark the spot bad, nudge) stay as reflexes inside an attempt; the old
"give up and hold" and goal shuffling are gone (the attempt stalls and the brain switches tool).

## Next

Squad movement and cover (`sv_infantry_brain.lua`, `sv_infantry_cover.lua`), anti-armour launches (`sv_infantry_at.lua`),
general objectives (`sv_general.lua`): same machine, their own outcomes and tools.

Live: `pb_live_report` includes `Brain.Stats` and the last 10 results; the console logs `[PB-brain]` on each failed attempt.
