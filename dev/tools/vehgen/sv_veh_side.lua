-- General vehicle design, step 2: THE SIDE VIEW. Every part is a named outline { z (forward from the stern), y (up from
-- the ground) } placed by what it does and what it touches. Nothing here has a width; sv_veh_form.lua gives it one and
-- may not move anything along z or y. Pure Lua.
TW = TW or {}
local Side = TW.VehSide or {}
TW.VehSide = Side

local abs, ceil, cos, floor, max, min, pi, rad, sin, tan = math.abs, math.ceil, math.cos, math.floor, math.max, math.min,
	math.pi, math.rad, math.sin, math.tan

local TRACK_T = 0.07
local ROAD_R = 0.35 -- a road wheel

local function Rect(z0, y0, z1, y1) return { { z0, y0 }, { z1, y0 }, { z1, y1 }, { z0, y1 } } end
local function Circle(z, y, r, n)
	local out = {}
	for i = 0, (n or 20) - 1 do
		local a = 2 * pi * i / (n or 20)
		out[#out + 1] = { z + r * cos(a), y + r * sin(a) }
	end
	return out
end
Side.Rect, Side.Circle = Rect, Circle

-- the numbers of the layout at a given mass
local function Frame(d, mass)
	local req = d.req
	local g = { mass = mass, parts = {} }
	g.tracked, g.gearWhy = TW.VehNeed.Tracked(d, mass)
	g.powerKW = mass * req.powerPerTonne
	g.floor = (req.clearance or 0.48) + 0.05
	g.width = min(req.maxWidth, g.tracked and 3.7 or 3.0)
	-- what the tallest thing under the roof needs
	local driver, troops = 0.95, d.dismounts > 0 and 1.5 or 0
	local engineH = 0.95
	local axles = not g.tracked and max(2, ceil(mass / 9.2)) or 0
	if g.tracked then
		g.idlerY, g.endR = 0.78, 0.34
		g.guard = g.idlerY + g.endR + 0.04 -- the sponson floor: over the track's return run
		g.roof = max(g.floor + max(driver, troops, engineH) + 0.03, g.guard + 0.27)
	else
		local load = mass / (2 * axles)
		g.axles = axles
		g.tyreR = max(1.0, min(1.35, 1.0 + (load - 2.5) * 0.17)) / 2
		g.guard = 2 * g.tyreR + 0.12 -- clear of the tyre at full bump
		g.roof = max(g.floor + max(driver + 0.3, troops, engineH) + 0.05, g.guard + 0.55)
	end
	-- along the length, stern to nose
	local inner = g.width - (g.tracked and 1.45 or 1.1)
	local engineL = max(1.1, -- engine, gearbox, cooling and fuel; a compact transverse pack saves length at the price of power
		g.powerKW * (d.kit.turbine and 0.0032 or d.autoloader and 0.0045 or 0.005) / (inner * engineH))
	local gun = d.gun
	g.ring = d.manned and min(g.width - 1.1, max(1.45, 2 * (gun.back + gun.recoil) * (d.autoloader and 0.86 or 0.8))) or 0.7
	if d.casemate then g.ring = 1.9 end -- the crew compartment's length; nothing turns
	g.noseY = g.guard + 0.03
	g.glacis = max(1.45, (g.roof - g.noseY) * 2.6)
	local z = 0.12
	if d.engineFront then
		z = z + 0.1
		-- behind the rear door: seats for the section, or else a magazine long enough for the rounds it must carry
		local bay = d.dismounts > 0 and ceil(d.dismounts / 2) * 0.72 + 0.3 or max(1.0, d.req.rounds * gun.rounds * 0.0095)
		g.bay = { z, z + bay }
		z = g.bay[2] + 0.1
		-- a small turret's crew can share the section's headroom; a big one needs the compartment to itself
		if d.manned then g.fight = { z, z + (g.ring < 1.8 and g.ring * 0.55 or g.ring + 0.15) } z = g.fight[2] end
		g.engine = { z, z + max(1.9, engineL) } -- beside the driver, under the glacis
		g.driverZ = z + 0.45
		z = g.engine[2]
		g.glacisZ = g.driverZ + 0.55
		g.length = max(z + 0.5, g.glacisZ + g.glacis)
	else
		g.engine = { z, z + engineL }
		z = g.engine[2] + 0.1
		g.fight = { z, z + g.ring + (d.autoloader and 0.25 or 0.35) }
		z = g.fight[2]
		g.driverZ = z + 0.45
		g.glacisZ = z + (d.casemate and 1.2 or 1.0)
		g.length = g.glacisZ + g.glacis
	end
	g.glacis = g.length - g.glacisZ
	return g
end

-- the turret or weapon station, from the gun, the crew and how far down it must aim
local function Turret(d, g)
	local req, gun = d.req, d.gun
	local ringZ
	if d.manned then ringZ = g.fight[1] + (g.fight[2] - g.fight[1]) * (d.engineFront and 0.5 or 0.52)
	else ringZ = d.engineFront and (g.driverZ - 1.35) or (g.fight[1] + g.fight[2]) / 2 end
	local t = { ringZ = ringZ, base = g.roof + 0.06 }
	if d.casemate then t.base = g.roof end
	local half = d.manned and 0.2 or 0.1 -- half the breech's height
	t.trunnionY = t.base + half + 0.1
	t.trunnionZ = ringZ + (d.casemate and 0.7 or g.ring * (d.manned and 0.5 or 0.3))
	local dep = rad(req.depression)
	-- the barrel at full depression must clear the nose
	local reach = g.length - t.trunnionZ
	local over = g.roof - (g.glacisZ < g.length and (g.roof - g.noseY) or 0)
	t.trunnionY = max(t.trunnionY, over + reach * tan(dep) + gun.cal * 0.8 + 0.04,
		g.roof + max(0, g.glacisZ - t.trunnionZ) * tan(dep) + gun.cal * 0.8 + 0.04)
	-- the roof must clear the breech when the muzzle goes down, and the people under it
	local roof = t.trunnionY + gun.back * sin(dep) + half + d.roofT
	if d.casemate then roof = max(roof, g.floor + 1.3 + d.roofT) end
	if d.manned and d.crewed and not d.casemate then
		local headroom = gun.headroom or d.autoloader and (0.4 + 1.15) or 1.65 -- a carousel under seated men, or a loader on their feet
		roof = max(roof, g.floor + headroom + d.roofT)
	end
	t.roof = roof
	t.height = roof - t.base
	local plate = (d.casemate or d.req.frontThreat == "tankgun") and 0.55 or 0.06 -- a casemate's gun sits behind a deep sloped front
	t.front = t.trunnionZ + (d.manned and plate or 0.2)
	if d.manned and not d.casemate and d.req.frontThreat == "tankgun" then
		-- the cheeks angle back from beside the gun, so the nose stands far enough ahead for a face of full thickness
		local a = rad(d.kit.arc / 2)
		local inner = d.crewed and g.ring / 2 or g.ring / 2 * 0.7
		t.front = t.trunnionZ + 0.4 * d.front.t / math.cos(a) + max(0, inner - max(0.28, gun.cal * 3.3)) * math.tan(a)
	end
	t.bustle = d.manned and not d.casemate and ((d.autoloader and d.crewed) and 0.15 or max(1.0, gun.cal * 9)) or 0
	t.rear = d.manned and max(0.3, ringZ - g.ring / 2 - t.bustle) or (ringZ - 0.35)
	t.halfW = d.manned and min(g.width / 2 - 0.06, g.ring / 2 + (d.req.frontThreat == "tankgun" and (d.autoloader and 0.28 or 0.45) or 0.08))
		or 0.35
	if d.manned and not d.crewed then t.halfW = g.ring / 2 * 0.72 + 0.12 end
	if gun.wide then t.halfW = g.width / 2 - 0.12 end
	if d.casemate then
		t.rear = g.fight[1]
		t.halfW = g.width / 2 - 0.2
	end
	return t
end

--- The layout of a decided requirement set: the weight and the shape settle together.
function Side.Settle(d)
	local mass = 20
	local g, parts
	for _ = 1, 12 do
		g = Frame(d, mass)
		g.turret = Turret(d, g)
		local now
		now, parts = TW.VehNeed.Mass(d, g)
		mass = (mass + now) / 2
	end
	g = Frame(d, mass)
	g.turret = Turret(d, g)
	g.mass, g.massParts = TW.VehNeed.Mass(d, g)
	return g
end
