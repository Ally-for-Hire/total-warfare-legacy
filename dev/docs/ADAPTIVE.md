# Adaptive choice (R2): `lua/pb/sv_adapt.lua`

Owner directive: every player-facing backend system keeps adjusting its choices from what happened, and keeps working
whatever fails. This file is the one small mechanism for that. It extends Score + Ladder; it is not a ninth mechanism.

## API

```lua
local S = PB.Adapt.New({ Decay = 0.95, Floor = 0.15 })    -- one selector per decision kind
local Key = S:Choose(Context, { { Key = "mbt", Prior = 0.6 }, { Key = "ifv", Prior = 0.5 } })
S:Report(Context, Key, Outcome, Source, Weight)           -- Outcome 0..1; returns true if it counted
S:Estimate(Context, Key, Prior)                            -- 0..1, for display and tests
S:Export() / S:Import(Table)                               -- plain numbers only; Import validates everything
```

`Context` is a string naming the situation (base id, zone id, map). `Key` names the option. `Prior` is the designer's
belief in 0..1 (for example the existing Score, normalised). `Source` identifies who reported (a unit, a player).

## Rule

Per (context, option) it stores decayed `Win` and `Lose`. Estimate = `(Win + a*Prior) / (Win + Lose + a)`, so a new option
starts at its prior and moves as evidence arrives. Choose draws an option with probability proportional to
`estimate ^ Sharp`, with every option held to at least `Floor` of an even share: a recovered option is always retried.
Each report decays that option's counts by `Decay`, so old evidence fades and a favourite that starts failing loses its lead
within about 20-40 reports (measured in `dev/tests/run_tests.lua`, headless simulation with a fixed random seed).

## Defences

- Outcome clamped to 0..1, non-finite numbers rejected, one report weighs at most `MaxWeight`.
- Per-source allowance (`SourceCap` total weight per context and option, recovering slowly): a source flooding 500 reports
  moved the estimate by at most about 3 reports' worth (test).
- Memory bounded (`MaxContexts`); `Import` caps counts and key lengths.
- Pure Lua, no engine calls: it cannot fail the game; callers must still pass a fallback when `Choose` returns nil.

## Uses

1. **Vehicle purchase (wired, 2026-11-19).** `sv_commander.lua` `Produce`: every affordable roster entry is a candidate; its
   Prior is its existing Score relative to the best (0.15-0.95); context is `role:<wanted type>`; `Cmd.Buy:Choose` picks.
   Outcome (on `PB_UnitDied`): `min(1, lifetime/180*0.6 + min(kills,2)*0.2)`, source `unit:<id>`. Saved per map to
   `data/pb_bases/adapt/<map>.json` every 120 s when changed, on shutdown, loaded at InitPostEntity (`sv_persist.lua`). Every learner registers itself
   where it is made (`PB.Adapt.Persist(name, export, import)` or `PB.Adapt.PersistSelector(name, get)`); the file holds
   one key per registered name (Buy, Route, Spot, Counter, Assault, Drive, Choke, Hull). A new learner needs only that line.
   Not yet verified in a long run that the learned estimates move play in a useful direction: check `Export()` after a soak.

## Not done yet (next steps)

1. Second use: spawn spot (Prior from clearance; outcome = reached its zone / got stuck).
2. Third use: route choice (Prior from path length; outcome = arrived without a stuck event).
3. Capability use (owner: "use the full functionality of the vehicle"): see `dev/docs/CAPABILITIES.md`; the selector can rank
   per-vehicle control modes (AIO only, AIO plus trusted chip, chip removed) once the inventory is read by code.
4. Show the learned estimates in the PB Menu (admin view) and a reset button.
