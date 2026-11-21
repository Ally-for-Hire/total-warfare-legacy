# Chips in the bundled vehicles, and what PB does instead

Owner directive (2026-11-19): "for public vehicles strip the chips when we use them and just use their functionality".
Update: "use AIO functionality where applicable ... the only chips that should be left are suspension chips".
`PB.Chips.Strip` (lua/pb/sv_chips.lua) keeps a chip only when every wire it drives goes into a suspension part
(hydraulic, winch, elastic, muscle). Other chips are removed at decode with their constraints and the Wire links they
fed. Drivetrain links (throttle, gear, clutch, brake) become the AIO's job: after the paste the controller is linked to
the gearbox those links fed (or the engine's gearbox), and the AIO drivetrain then throttles, shifts and steers itself.
Links the AIO has no equivalent for become bindings PB drives at 10 Hz from the unit's drive intent (`Unit.Actions`). Each decode prints one line:
`[PB] <vehicle>: stripped N chip(s) (...); PB drives M input(s) itself; dropped ...`.

Read from the stored sources (dev/tools/capabilities.py + dev/tools/ad2_decode.py) and the dupes' WireDupeInfo links:

| Vehicle | Chip (@name) | What it did | Wired to | PB replacement |
| --- | --- | --- | --- | --- |
| y-266_g | Customs | Throttle = 100 while any of W/A/S/D on the pod; F toggles FLIR | engine Throttle, controller FLIR | AIO drivetrain (controller linked to the engine's gearbox); FLIR off. **With the chip the engine never revs headless** (the pod has no driver) |
| y-266_g | (Starfall, empty source) | nothing | - | removed |
| boomba_porjee_lt1 | TVMC | transmission: throttle 100 on any key, reverse = last gear on S, RPM shifting, transfer-case steering | engine Throttle, gearbox Gear | AIO drivetrain (linked to the gearbox the chip shifted): throttle, gears, reverse and transfer-case steering |
| boomba_porjee_lt1 | WSWSWSWS / ADADADADAD | turret Bearing = +-45 from W/S or A/D (steering mounts) | 3 acf_turret Bearing | exact |
| boomba_porjee_lt1 | Hydroplane Buoyancy / NO BUOYANCY | prop buoyancy 0.2-0.25 / 0 on marked props | (emarker lists) | dropped (water only) |
| didikrup LT2 | Hydrawlic (CDUMod) | hydraulic suspension lengths from the seat's keys (kneel/lean) | 6 hydraulics Length, Constant, Damping | **kept running** (suspension chip); headless it holds rest height (lengths 29, Constant 30000, Damping 3300) |
| to_let_bol | A (x2) | while Fire: props in Array non-solid | Fire <- controller Active; Array unwired | removed (no-op: its Array is empty) |
| wfv25 | Hinge E2 | animated door on a key | primitive Fade <- State | removed (cosmetic) |
| boomba_randee_lt1 | (prop2mesh toggle) | swaps a mesh when the gun is ready | - | removed (cosmetic) |
| Bandidi helicopter | rotor/flight E2s | helicopter flight control | rotors, gearboxes | removed; the vehicle is typed Aircraft by its parts and not bought (PB drives ground vehicles only) |

Open: verify in a server run that y-266_g and boomba_porjee_lt1 now drive (both were in the stall lists).
