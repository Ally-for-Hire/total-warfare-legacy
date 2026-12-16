# Lanes: where each starts (prototype wave 1, dev/PLAN_PROTOTYPE.md section 3)

Wave 0 froze the contracts in `lua/tw/sh_contracts.lua` (test: `luajit dev/tests/contracts_test.lua`). Build against
those shapes; change a body, never a shape. Write results and requests for the integrator under your lane below.

- L1 Place: V2, the reading in the loader; native side settles in a building. Reads the Premise's Origin.
- L2 Story: V3 premise (replace `C.Premise`'s body; keep its shape), V4 short coarse past.
- L3 Souls: V5. `C.Soul`, `C.PlayerSoul`, `C.Death` and `C.Line` exist; hook `TW_NPCKilled` to `C.Death` (F7-1's live
  half), persist souls, name leaders.
- L4 Look: A1-A5, G1, E1 by `C.School`.
- L5 Voice: the real `TW.Voice.Say` in sv_voice.lua (the stub only stands in when it is absent).
- L6 Squads: D1-D3; every decision calls `TW.Voice.Say`.
- Veh5, Veh1 first: the vehicle chain is the critical path.
