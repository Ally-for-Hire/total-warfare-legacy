# Chips in the bundled vehicles, and what PB does instead

Owner directive (2026-11-19): "for public vehicles strip the chips when we use them and just use their functionality".
PB never runs a bundled vehicle's E2/Starfall chips. `PB.Chips.Strip` (lua/pb/sv_chips.lua) removes them at decode
with their constraints and the Wire links they fed; links it understands become bindings that PB drives at 10 Hz from
the unit's own drive intent (`Unit.Actions`, the same W/A/S/D the AIO controller receives). Each decode prints one line:
`[PB] <vehicle>: stripped N chip(s) (...); PB drives M input(s) itself; dropped ...`.

Read from the stored sources (tools/capabilities.py + tools/ad2_decode.py) and the dupes' WireDupeInfo links:

| Vehicle | Chip (@name) | What it did | Wired to | PB replacement |
| --- | --- | --- | --- | --- |
| y-266_g | Customs | Throttle = 100 while any of W/A/S/D on the pod; F toggles FLIR | engine Throttle, controller FLIR | throttle from drive intent; FLIR off. **Without this the engine never revs headless** (the pod has no driver) |
| y-266_g | (Starfall, empty source) | nothing | - | removed |
| boomba_porjee_lt1 | TVMC | transmission: throttle 100 on any key, reverse = last gear on S, RPM shifting, transfer-case steering | engine Throttle, gearbox Gear | throttle from intent; gear: last on reverse, else 1 per 15 km/h (approximation of its RPM shifting); transfer cases were not wired |
| boomba_porjee_lt1 | WSWSWSWS / ADADADADAD | turret Bearing = +-45 from W/S or A/D (steering mounts) | 3 acf_turret Bearing | exact |
| boomba_porjee_lt1 | Hydroplane Buoyancy / NO BUOYANCY | prop buoyancy 0.2-0.25 / 0 on marked props | (emarker lists) | dropped (water only) |
| didikrup LT2 | Hydrawlic (CDUMod) | hydraulic suspension lengths from the seat's keys (kneel/lean) | 6 hydraulics Length, Constant, Damping | rest values: lengths 29 (rear 31.7/30.7 where wired), Constant 30000, Damping 3300; no kneeling |
| to_let_bol | A (x2) | while Fire: props in Array non-solid | Fire <- controller Active; Array unwired | removed (no-op: its Array is empty) |
| wfv25 | Hinge E2 | animated door on a key | primitive Fade <- State | removed (cosmetic) |
| boomba_randee_lt1 | (prop2mesh toggle) | swaps a mesh when the gun is ready | - | removed (cosmetic) |
| Bandidi helicopter | rotor/flight E2s | helicopter flight control | rotors, gearboxes | removed; the vehicle is typed Aircraft by its parts and not bought (PB drives ground vehicles only) |

Open: verify in a server run that y-266_g and boomba_porjee_lt1 now drive (both were in the stall lists), and add an
adaptive gear choice if the speed approximation is too slow for TVMC vehicles.
