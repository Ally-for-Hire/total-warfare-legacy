# War speed

`tw_speed <1-5>` (or the War speed row in the menu's War controls) runs the war faster. Admin or listen host only.
`tw_speed` alone prints the speed asked and the speed applied.

## What it does

`game.SetTimeScale` runs more ticks per real second at the same tick length (0.01515 s at 66 tick). `CurTime`, timers,
`Think` (1.0 per tick) and physics stay locked to the tick, so per tick the war is unchanged. The server's own clock is
game time; its `SysTime`/`RealTime` calls are stopwatches, budgets and log throttles and stay on the real clock.

Gameplay on the client that used the real clock follows game time now: the battle cam keepalive and drone step, and the
sound travel delay in `cl_ambience`.

## Limits (measured, gm_flatgrass, headless)

| Knob | Result |
| --- | --- |
| `game.SetTimeScale` 1 / 2 / 4 | 1.0 / 2.0 / 4.0x delivered |
| `game.SetTimeScale` 8 or 16 | 5.0x delivered (the engine clamps; `GetTimeScale` still reports the ask) |
| `host_timescale` | reaches 8x but needs `sv_cheats`; not used |
| `phys_timescale` | changes physics only, not the clock; not used |
| tick rate | fixed at launch |
| an overloaded server | the clock runs slower than asked (8 ms of work per tick, 4x asked gave 1.78x); nothing is skipped |

So the ceiling is `TW.SPEED_MAX` = 5, and the speed a machine really delivers is about 1000 / (66 x CPU ms per tick),
at most 5. `TW.Speed` (`sv_speed.lua`) steps the speed down when under 85% is delivered for 3 s and up again with room,
and resets it to 1 on shutdown. A listen host's slow frames count too.

## Proof: twin wars

`python dev/tools/speed.py --tag <name> --maps <a,b,c> --seeds 1,2,3,4,5 --speeds 1,2,3,5 --duration 900 --slot 20 --parallel 3`
runs the same map, seed and sides at each speed on headless clones (own slot; `--report` prints the tables again). The
recorder is `dev/tools/speed_probe.lua`; a bot spectates, so the war has `tw_min_players 0`. A map with no navmesh
headless (gm_construct) fields infantry only.

A metric differs from 1x when the means are more than 2 standard errors and more than 10% apart; a speed passes with at
most 3 of its 30 cells (10 metrics x 3 maps) differing. Result (tag twin2, gm_flatgrass, gm_marsh,
gm_bigcity_improved_lite, 5 seeds each): 2x 0, 3x 1, 5x 1 cells differ, so 5x passes. First vehicle fell at 91 to 96
game seconds at every speed.

Not covered headless: how it feels, client frame time, the battle cam and sounds at speed, and the Rival (it needs a
hostile human). No war reached its end in 900 s, so the winner is who led at 900 s.
