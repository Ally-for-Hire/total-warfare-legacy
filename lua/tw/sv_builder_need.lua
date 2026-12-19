-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- The builder, step 1: what a purpose asks of physics. A purpose is { role, tier, seed, threat (mm the front must stop),
-- kill (mm the gun must get through), budget (t), slope (degrees), kmh, kpa (ground pressure the soil carries) }.
-- Nothing here or in the other builder files knows what a vehicle looks like. Pure Lua.
TW = TW or {}
local B = TW.Builder or {}
TW.Builder = B

B.MM = 25.4 -- millimetres in a unit
B.ARC = 15 -- degrees either side of the nose the sides of a crew bay must hold the front's threat off
B.MARGIN = 1.05 -- armour to spare over the threat
B.MIN_MM = 15 -- no plate is thinner (fragments, rifle fire, and a convex vphysics will take)

-- What each role carries and may weigh. guns: the ACF weapon and the calibres (mm) it is worth building.
B.ROLES = {
	tank = { weapon = "Cannon", lo = 75, hi = 140, rounds = 40, coax = true, budget = 45, troops = 0,
		crew = { "Driver", "Gunner", "Commander", "Loader" } },
	ifv = { weapon = "Autocannon", lo = 20, hi = 60, rounds = 200, coax = true, budget = 28, troops = 6,
		crew = { "Driver", "Gunner", "Commander" } },
	apc = { weapon = "Machinegun", lo = 7.62, hi = 14.5, rounds = 500, budget = 18, troops = 8,
		crew = { "Driver", "Gunner" } },
}

-- Default terrain: the slope to climb, the speed on the flat and the ground pressure the soil carries.
B.TERRAIN = { slope = 15, kmh = 40, kpa = 85 }
local G, ROLLING, DRIVE_EFFICIENCY, CLIMB_MS = 9.81, 0.06, 0.7, 1.5

--- Engine power (kW) to move mass (kg) up the slope at a walking pace and along the flat at the asked speed.
function B.Power(mass, slope, kmh)
	local climb = (math.sin(math.rad(slope)) + ROLLING) * CLIMB_MS
	local flat = ROLLING * kmh / 3.6
	return mass * G * math.max(climb, flat) / DRIVE_EFFICIENCY / 1000
end

local function Entry(list, id)
	for _, entry in ipairs(list) do if entry.id == id then return entry end end
end
B.Entry = Entry

local TALL_FREE, KG_PER_INCH = 46, 60 -- a hull is as tall as a seated driver anyway; past that, height costs armour
--- The engine for kw: of the catalogue's inline-shaft diesel and petrol engines that give it, the one whose own mass and
--- the armour its height costs are least; the strongest where none does.
function B.Engine(kw)
	local best, bestCost, strongest
	for _, e in ipairs(TW.Toolkit.engines) do
		local shaft = e.shaft and e.shaft.pos
		local burns = e.fuel[1] == "Diesel" or e.fuel[1] == "Petrol"
		if burns and not e.trans and e.type ~= "Turbine" and shaft and shaft[1] <= 0 and shaft[2] == 0 then
			if not strongest or e.peak_kw > strongest.peak_kw then strongest = e end
			if e.peak_kw >= kw then
				local cost = e.mass + KG_PER_INCH * math.max(0, e.size_in[3] - TALL_FREE)
				if not bestCost or cost < bestCost then best, bestCost = e, cost end
			end
		end
	end
	return best or strongest
end

--- The smallest calibre in the role's range whose best round gets through kill mm, its round, and the gun's measured box
--- (ACF's model, scaled as ACF scales it): half width, depth under the bore, height over it, length behind the origin.
function B.Gun(role, kill)
	local spec = B.ROLES[role]
	local caliber = TW.Rounds.Caliber(spec.weapon, kill, spec.lo, spec.hi)
	local entry = Entry(TW.Toolkit.guns, spec.weapon)
	local pick = TW.Rounds.Pick(spec.weapon, caliber, kill)
	local s = caliber / entry.cal.Base
	local breech = entry.breech and -entry.breech.pos[1] * caliber / (entry.breech.caliber * 10) or nil
	return { weapon = "ACF.Guns." .. spec.weapon, caliber = caliber, pick = pick, pen = pick and pick.pen, model = entry.model,
		side = -entry.lo_in[2] * s, below = -entry.lo_in[3] * s, above = (entry.size_in[3] + entry.lo_in[3]) * s,
		back = -entry.lo_in[1] * s, breech = breech,
		length = entry.round.MaxLength * s / 2.54, width = caliber / B.MM * entry.round.CaseScale * 1.02,
		mass = entry.mass * s * s * s }
end

--- The purpose filled in: armour per facing (mm), the gun, and the limits.
function B.Need(purpose)
	local role = B.ROLES[purpose.role]
	if not role then return nil, "no role " .. tostring(purpose.role) end
	local tier = purpose.tier or 2
	local class = TW.Rounds.THREATS[purpose.role]
	local threat = purpose.threat or class[tier + 1]
	local need = { role = purpose.role, spec = role, tier = tier, seed = purpose.seed or 1, threat = threat, missile = purpose.missile,
		kill = purpose.kill or class[tier + 1], budget = purpose.budget or role.budget,
		slope = purpose.slope or B.TERRAIN.slope, kmh = purpose.kmh or B.TERRAIN.kmh, kpa = purpose.kpa or B.TERRAIN.kpa }
	need.gun = B.Gun(purpose.role, need.kill)
	return need
end

--- Plate millimetres for a threat: the front square on, a crew bay's sides at the arc's angle, the rest the minimum.
function B.Armour(threat)
	local front = math.max(B.MIN_MM, threat * B.MARGIN)
	return { front = front, side = math.max(B.MIN_MM, front * math.sin(math.rad(B.ARC))), rear = math.max(B.MIN_MM, front * 0.08),
		roof = math.max(20, front * 0.05), belly = B.MIN_MM }
end

return B
