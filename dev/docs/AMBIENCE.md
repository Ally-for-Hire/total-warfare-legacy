# Distant war

Owner (2026-11-19): "the war should feel like something happening around you no matter your involvement". A fight
2 km away used to be silent: the game's own gun sounds carry only so far.

**Server** (`lua/pb/sv_ambience.lua`). PB already knows when its guns fire (the main gun's `State` leaves `Loaded`
while PB holds the trigger), when vehicles die (`PB_UnitDied`) and when soldiers fire (one event per soldier per 4 s).
Events go into a fixed 24-slot queue. Every 0.5 s each player with `pb_ambience 1` (client convar, userinfo) gets up to
6 events between 4500 u (inside that the game's own sound covers it) and 80000 u, deaths and the biggest guns first:
`pb_amb` message, 3 bits count, then per event x/y/z at 2 u (16 bits each), kind (2 bits: gun, death, rifles) and size
(2 bits: calibre < 50, < 90, < 130, larger mm).

**Client** (`lua/pb/cl_ambience.lua`). A glow flash at the event at once (light is instant: 0.12 s for a gun, 0.4 s for
a death), then the sound after distance / 343 m/s, placed 500 u toward the event (directional, not attenuated away).
Further is quieter and deeper (pitch falls with distance and calibre). Deaths add falling rubble; firefights play an HL2
distant-battle bed (at most one every 2.5 s). Caps: 32 pending sounds, 8 flashes.

Assets are HL2 content every client has (paths checked in `sourceengine/hl2_sound_misc_dir.vpk` and
`hl2_misc_dir.vpk`): `ambient/explosions/explode_1-9`, `weapons/mortar/mortar_explode1-3`,
`ambient/levels/streetwar/building_rubble1-5`, `ambient/levels/streetwar/city_battle1-19`,
`sprites/light_glow02_add`.

Toggle: PB menu > Settings > "Hear and see distant battles", or `pb_ambience 0`. Tests: `dev/tests/ambience_test.lua`.

## Capture stingers

When a region changes hands (sv_regions.lua `PB_RegionTaken` / `PB_RegionLost`) each player hears what it means to them (sv_ambience.lua `Sting`, cl_ambience.lua): their side
took it (radio click, blip, click), their side lost it (radio click, warning bell, click), or, with no side, a soft blip
when it happened within 8000 u. Two bits per player per capture (net message `pb_zone`, kept by name). `pb_stingers 0` or the menu turns it off.
Sounds: `npc/combine_soldier/vo/on1-2`, `off1-2`, `buttons/blip1`, `ambient/alarms/warningbell1` (HL2, checked).

## Radio barks

A side's players hear its radio (sv_ambience.lua `A.Bark`, cl_ambience.lua): a vehicle acquiring its first visible
target ("contact", "contact confirmed", "engaging", "target my radial"), a vehicle lost ("one down", "heavy resistance",
"requesting reinforcement"), a vehicle breaking contact ("displace"). Squelch on and off around the line; at most one
per side and kind every 20 s. Players without a side hear nothing. `pb_radio 0` or the menu turns it off. Sounds:
`npc/combine_soldier/vo/*` (HL2, checked).
