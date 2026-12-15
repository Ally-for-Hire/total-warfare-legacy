-- General vehicle design, step 1: what the requirements ask of each function (move, power, crew, carry, shoot, protect).
-- No vehicle types: tracks or wheels, where the engine sits and how tall it stands follow from the numbers.
-- Metres, tonnes, kilowatts. Pure Lua. Block sizes are engineering rules of thumb, not measured per vehicle.
TW = TW or {}
local Need = TW.VehNeed or {}
TW.VehNeed = Need

local ceil, max, min = math.ceil, math.max, math.min

-- what it must survive: line-of-sight armour thickness (m) and its density (t/m3)
Need.THREAT = {
	rifle = { t = 0.012, rho = 7.8 },
	hmg = { t = 0.036, rho = 7.8 },
	autocannon = { t = 0.09, rho = 7.8 },
	tankgun = { t = 0.62, rho = 3.8 }, -- composite array
}
-- a gun: calibre, breech reach behind the trunnion, recoil, barrel length (calibres), mount mass, tonnes per 100 rounds
Need.GUN = {
	cannon120 = { cal = 0.120, back = 1.0, recoil = 0.37, lcal = 44, mass = 3.2, rounds = 2.4, sleeve = true },
	cannon125 = { cal = 0.125, back = 0.9, recoil = 0.32, lcal = 48, mass = 2.6, rounds = 2.4, sleeve = true },
	auto30 = { cal = 0.030, back = 0.75, recoil = 0.05, lcal = 81, mass = 0.5, rounds = 0.1 },
	howitzer155 = { cal = 0.155, back = 1.15, recoil = 0.9, lcal = 52, mass = 4.6, rounds = 5.5, sleeve = true,
		headroom = 2.0, wide = true }, -- shells and charges handled standing, ready racks down both sides
	hmg127 = { cal = 0.0127, back = 0.5, recoil = 0.02, lcal = 90, mass = 0.3, rounds = 0.015 },
}

--- Reads a requirement set and decides everything that does not depend on the weight.
function Need.Decide(req)
	local gun = assert(Need.GUN[req.gun], "unknown gun")
	local front = assert(Need.THREAT[req.frontThreat], "unknown threat")
	local side = assert(Need.THREAT[req.sideThreat], "unknown threat")
	local d = { req = req, gun = gun, front = front, side = side, why = {} }
	local function Why(text) d.why[#d.why + 1] = text end
	d.dismounts = max(0, min(12, req.dismounts or 0))
	d.crewed = req.turretCrew > 0
	-- how the gun is carried: a turret, a fixed casemate, or a small remote station
	local mount = req.mount or ((gun.cal >= 0.025 or d.crewed) and "turret" or "station")
	d.casemate = mount == "casemate"
	d.manned = mount ~= "station" -- the gun has a house of its own, crewed or not
	d.autoloader = d.manned and (req.loader == "auto" or not d.crewed)
	d.hullCrew = max(1, min(3, req.hullCrew or 1))
	if d.casemate then Why("no turret: lower, lighter and cheaper, but the whole vehicle must turn to aim sideways") end
	if d.manned and not d.crewed then Why("nobody in the turret: it shrinks and the crew sit together under the hull armour") end
	if d.autoloader and d.crewed then Why("autoloader: one crewman fewer and a lower, smaller turret") end
	-- troops leave by the rear, so the engine cannot be there
	d.engineFront = d.dismounts > 0 or req.rearDoor == true
	Why(d.engineFront and "engine in front: the rear must open for people" or "engine in the rear: the front is all armour and crew")
	-- steel or composite: what the front weighs per square metre follows from the threat
	-- plate thicknesses; armourScale is what the design gives up when it must save weight
	local give = req.armourScale or 1
	d.front = { t = front.t * give, rho = front.rho }
	d.roofT = (req.frontThreat == "tankgun" and 0.025 or max(0.01, side.t * 0.5)) * give
	d.sideT = (req.frontThreat == "tankgun" and 0.05 or side.t) * give
	d.floorT = d.roofT + (d.dismounts > 0 and 0.025 or 0) -- troops need a mine floor
	TW.VehArmour.Decide(d)
	return d
end

--- The mass the layout g (sv_veh_side.lua) would have, in tonnes.
function Need.Mass(d, g)
	local front, gun = d.front, d.gun
	local armour = g.width * (g.roof - g.floor) * front.t * front.rho * 0.8
	armour = armour + 2 * g.length * (g.roof - g.floor) * d.sideT * 7.8
	armour = armour + g.length * g.width * (d.roofT + d.floorT) * 7.8
	if g.turret then
		local t = g.turret
		armour = armour + 2 * t.halfW * t.height * front.t * front.rho * 0.8
		local flank = d.req.frontThreat == "tankgun" and 0.15 * (d.req.armourScale or 1) or d.sideT
		armour = armour + 2 * (t.front - t.rear) * t.height * flank * (d.req.frontThreat == "tankgun" and 4.2 or 7.8)
		armour = armour + (t.front - t.rear) * t.halfW * 2 * d.roofT * 1.2 * 7.8
	end
	local parts = {
		armour = armour,
		power = g.powerKW * 0.0048, -- engine, gearbox, cooling, fuel
		weapon = gun.mass + gun.rounds * d.req.rounds / 100,
		people = (d.req.turretCrew + d.hullCrew + d.dismounts) * 0.12,
		fittings = g.length * g.width * 0.08 + d.kit.addMass,
	}
	local sum = 0
	for _, v in pairs(parts) do sum = sum + v end
	parts.gear = sum * (g.tracked and 0.18 or 0.17) / (1 - (g.tracked and 0.18 or 0.17))
	return sum + parts.gear, parts
end

--- Tracks or wheels, from the weight and the ground it must cross.
function Need.Tracked(d, mass)
	if d.req.ground == "soft" then return true, "tracks: soft ground needs low ground pressure" end
	local axles = ceil(mass / 9.2)
	if axles > 4 then return true, "tracks: too heavy for four axles" end
	return false, "wheels: light enough, and it must cover road distances"
end
