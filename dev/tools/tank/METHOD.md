# How the vehicle generator designs: the engineers' method

Owner's ask (2026-12-09): redesign from how real engineers design vehicles; one standard formula that outputs any
vehicle in layers, in one pass; optional passes for composite, reactive armour and add-ons; FULL real-life sizes, not
GMod part sizes. The input stays the country's situation (`Needs()`).

## The method (from the research below)

Engineers design **inside out** and then **iterate the weight** (the "design spiral"):

1. Requirements become hard numbers: gun and its depression, rounds, crew, troops or cargo, the threat by arc, speed
   and power per tonne, range, ground pressure, width (rail gauge ~3.7 m, road 2.55 m), weight limit.
2. **Pack the payload at real size**: crew stations, gun breech and recoil, ammunition, troops or cargo, radios.
3. **Size the automotive layer** from the current weight guess: power = weight x kW/t; powerpack volume = power /
   power density; fuel = range x consumption; cooling is a third of a diesel pack.
4. **Size the running gear**: track width from ground pressure, contact length 1.4-1.8 x track centres, road wheels
   0.55-0.8 m spaced 1.05-1.25 diameters, belly 0.43-0.54 m; or axles from 6-10 t per axle and tyres from load.
5. **Arrange** the packed volumes along the hull (layout choice), between and over the tracks.
6. **Wrap the protected volume in armour**, zone by zone and arc by arc: most of the armour mass to the +-30 deg
   frontal arc, sides against cannon and rockets, roof and belly against fragments and mines. Armour mass = surface
   area x areal density, so every cubic metre inside costs armour outside.
7. **Sum the mass**, and go round again from 3 until it stops changing (1 kg added grows the vehicle 1.5-2.5 kg).
8. **Check the hard limits**; a design that breaks one is rejected, never patched. Among the designs that pass, the
   buyer's worth picks.

Optional passes after the base design: composite arrays (thicker flat blocks on the frontal arc), explosive reactive
tiles over faces met by the threat, skirts, slat, add-on roof armour.

## Real sizes used (each verified against a source in the research, or marked unverified)

| Item | Size | Source |
| --- | --- | --- |
| Driver reclined | 1.65-1.85 m long, 0.75-0.85 m tall, 0.60-0.65 m wide | crew-station search (MIL-STD-1472 / ANSUR summary) |
| Driver upright | 1.20-1.35 m long, 1.10-1.20 m tall | same |
| Turret crew seated | floor to roof 1.35-1.45 m (compact) / 1.50-1.65 m (Western); station 0.65-0.75 m wide | same; T-72 station 667 mm in a 1934 mm ring |
| Loader | 1.55-1.75 m tall, 0.70-0.85 m wide, 1.2-1.4 m long; 1.5-1.8 m3 | same |
| 120 mm round | 0.984 m long, rim 0.169 m; rack pitch 0.185-0.195 m | same (STANAG 4385) |
| 125 mm two-piece | charge 0.408 m x 0.172 m; projectile 0.57-0.74 m | same |
| Carousel autoloader | 1.8 m across, 0.45-0.5 m tall, 22 rounds | same |
| Bustle rack | 1.05-1.15 m deep, 0.6-0.7 m tall | same |
| Diesel powerpack | 185-370 kW per m3 installed (Leopard 2 ~190, EuroPowerPack ~340; T-72 bay 3.1 m3 for 626 kW) | powerpack search (MTU, Honeywell, UVZ via Wikipedia) |
| Gas turbine engine | 1.1-1.35 m3 bare for 1118 kW; large air filters and ducts | Honeywell AGT1500 sheet |
| Cooling | about a third of a diesel pack's volume; fans take 10-15% of power | powerpack search (unverified figure) |
| Road wheels | MBT 0.635-0.8 m, IFV 0.55-0.7 m; spacing 1.05-1.25 diameters; 6-7 a side | running-gear search |
| Track | MBT 0.58-0.65 m wide, IFV 0.38-0.55 m; contact / centres 1.4-1.8 | same |
| Belly height | MBT 0.43-0.54 m, IFV 0.40-0.50 m | same |
| Sprocket and idler centres | 0.75-0.95 m up (MBT) | same |
| Axle load | trucks 6-11.5 t per axle, 8x8 APCs 9-10.5 t | wheeled search (unverified: no source returned) |
| Tyres | 1.04 m for 3-3.5 t, 1.18-1.24 m for 5-5.5 t, 1.34 m for 6-6.5 t | same (unverified) |
| Internal volume | 3-crew autoloaded tank ~11-12 m3, 4-crew Western 17-19 m3 | design-process search |
| Mass shares | armour 50-55%, running gear 16-20%, powerpack 8-12%, firepower 8-12%, rest 6-10% | mass search (unverified: no source returned) |

Sources the searches returned are listed in the thread report of 2026-12-09; figures from searches that returned no
source are marked unverified above and are used only as checks, not as inputs.
