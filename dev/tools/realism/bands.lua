-- Real-world bands the realism audit judges generated output against. Data only; every band names where it came from.
-- A band is { lo, hi } (either may be nil: no limit that side), the unit, the source, and the generator lever a failure
-- points back to. "rule" sources are design rules of thumb, not measured vehicles: they are marked unverified.
-- Sources: weaponsystems.net, gdls.com, army-guide.com, Wikipedia pages of each vehicle.
-- Reference MBTs: Leopard 2A4 55.2 t 27.2 hp/t 0.83 kg/cm2 1200 L 3.70 m wide 2.48 m tall; M1A1 61.3 t 24.5 hp/t
-- 0.97 kg/cm2 1909 L 3.66 m 2.44 m; T-72B 44.5 t 18.9 hp/t 0.90 kg/cm2 1200 L 3.59 m 2.23 m; Challenger 2 62.5 t
-- 19.2 hp/t 0.90 kg/cm2 1592 L 3.50 m 2.49 m; Leclerc 54.5 t 27.5 hp/t 0.90 kg/cm2 1300 L 3.60 m 2.53 m; T-90 46.5 t
-- 18.1 hp/t 0.94 kg/cm2; Merkava 4 65 t 23.1 hp/t 1400 L 3.72 m 2.66 m; Type 10 44 t 27.3 hp/t 650 L 3.24 m 2.30 m.

local REF = "Leopard 2A4, M1A1, T-72B, Challenger 2, Leclerc, T-90, Merkava 4, Type 10"

return {
	tank = {
		hpPerTonne = { lo = 18, hi = 30, unit = "hp/t", source = REF .. ": 18.1 to 27.5",
			lever = "sv_designer.lua SCHOOLS[].hpt, POWER_MARGIN; ACF TorqueMult 2.5 counted" },
		groundPressure = { lo = 0.5, hi = 1.0, unit = "kg/cm2", source = REF .. ": 0.83 to 0.97",
			lever = "sv_pack.lua running gear: track width (gear.trackWidth) and road wheel span" },
		steerRatio = { lo = 1.25, hi = 1.8, unit = "L/C", source = "rule (TANK_DESIGNER.md step 9, sheet.steer); unverified",
			lever = "sv_pack.lua sheet.steer and hull length" },
		clearance = { lo = 0.40, hi = 0.55, unit = "m", source = "M1 0.48 m, Leopard 2 0.54 m; mine kits want 0.40-0.45 m",
			lever = "sv_pack.lua sheet.clearance" },
		fuelPerTonne = { lo = 14, hi = 32, unit = "L/t", source = REF .. ": Type 10 650 L/44 t to M1A1 1909 L/61 t",
			lever = "sv_designer.lua FUEL_HOURS (15 min at 40% throttle, a gameplay choice)" },
		widthM = { lo = 3.2, hi = 3.8, unit = "m", source = REF .. ": 3.24 to 3.78 (road and rail limit ~3.8)",
			lever = "sv_pack.lua hull W and running.trackX" },
		heightM = { lo = 2.1, hi = 2.7, unit = "m", source = REF .. ": 2.23 to 2.66 to the turret roof",
			lever = "sv_pack.lua turret rise and hull H" },
		turretShare = { lo = 0.25, hi = 0.40, unit = "of mass", source = "Leopard 2A4 ~29%, M1 35-39%, T-72 28-30%",
			lever = "sv_designer.lua need.side x school.side on the turret; sv_pack.lua FinishTurret" },
		depression = { lo = 6, unit = "deg", source = "Leopard 2 -9, M1 -10, Merkava -8, T-72 -6",
			lever = "sv_pack.lua sheet.arc (wants 10, accepts 3) and turret rise" },
		rollover = { lo = 45, unit = "deg", source = "rule: real tanks are rated for 17-22 deg side slopes with wide margin; unverified",
			lever = "centre of gravity height against running.trackX" },
		balance = { lo = -0.08, hi = 0.08, unit = "of span", source = "MBTs within 5% of track contact length, 8% practical limit, 16.7% lifts the track (Bekker/Wong: peak pressure p0(1+6e/L))",
			lever = "sv_pack.lua station order and turret ring position (ringZ)" },
		sideMm = { lo = 30, hi = 80, unit = "mm", source = "baseline steel side hull 30-80 mm", lever = "sv_designer.lua LEVELS[].side x school.side" },
		roofMm = { lo = 20, hi = 45, unit = "mm", source = "baseline roofs 20-45 mm", lever = "sv_designer.lua LEVELS[].roof" },
		bellyMm = { lo = 20, hi = 70, unit = "mm", source = "baseline belly 20-30 mm; TM-62 (7.5 kg) needs 50-70 mm",
			lever = "sv_pack.lua hull.need.belly" },
	},
	-- Where a failed threat or layout check points in the generator.
	levers = {
		turretFrontArc = "sv_pack.lua turret shell: cheek and side plates are sized for a head-on hit (need/cos), not the 30 deg worst case",
		hullFrontArc = "sv_pack.lua hull shell side need, and sv_kit skirts (heavy front skirt plates)",
		sideKPV = "sv_designer.lua LEVELS[].side", rearKPV = "sv_pack.lua hull.need.rear",
		sideRPG = "sv_kit skirts and ERA (tier 3 upgrade package)",
		ammoWithTurretCrew = "sv_pack.lua ammo plan (bustle, carousel) and a missing blast-door part",
		bustleNoBlastDoor = "sv_pack.lua: add a blast door and blow-off panel part to bustle racks",
		ammoHighInHull = "sv_pack.lua ammo placement: floor first (carousel)",
		packerProblem = "sv_pack.lua design.problems",
		streetsClosed = "sv_pack.lua hull W and track width; the faction's brief (a town army asks for narrow vehicles)",
		cornersClosed = "sv_pack.lua hull length (station order) and width: the footprint round a corner",
	},
	-- Threats a shell must stand up to, as millimetres of rolled steel along the line of fire.
	-- Anything physically possible is allowed. These checks fail only when the vehicle physically breaks: it tips, it
	-- cannot fit the map, or its armour fails its own rated threat or the KPV. Every other check is "unusual": possible,
	-- but unlike real tanks, and reported as guidance.
	breaks = { rollover = true, streetsClosed = true, cornersClosed = true, turretFrontArc = true, hullFrontArc = true,
		sideKPV = true, rearKPV = true },
	threats = {
		kpv500 = { mm = 32, name = "14.5 mm KPV at 500 m", source = "B-32 API ~32 mm RHA at 500 m" },
		kpv1000 = { mm = 20, name = "14.5 mm KPV at 1000 m", source = "B-32 API ~20 mm RHA at 1000 m" },
		apfsds30 = { mm = 110, name = "30 mm APFSDS at 1000 m", source = "Mk258 / PMC287 100-120 mm RHA" },
		pg7v = { mm = 260, name = "RPG-7 PG-7V", source = "~260 mm RHA (Western estimates to 330)" },
	},
}
