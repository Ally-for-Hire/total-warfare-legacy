-- General vehicle design: HOW protection is provided, and the surfaces that follow. A turret seen from above is the space
-- inside it pushed out by the armour each direction needs; the maker's means (built-in plate, added wedges, reactive
-- bricks, casting) are chosen from money, weight and age, never from a vehicle's name. Pure Lua.
TW = TW or {}
local Armour = TW.VehArmour or {}
TW.VehArmour = Armour

local abs, cos, floor, max, min, rad, sin, sqrt = math.abs, math.cos, math.floor, math.max, math.min, math.rad, math.sin, math.sqrt

--- The means of protection a design can afford and carry.
function Armour.Decide(d)
	local req = d.req
	local money = req.money or 0.7
	local heavy = req.frontThreat == "tankgun"
	local tight = req.maxMass ~= nil and req.maxMass < 58
	local k = {
		arc = max(20, min(120, req.arc or 60)), -- the frontal arc (degrees) that must stop the front threat
		cast = req.industry == "cast" or (money < 0.35),
		era = heavy and money < 0.85, -- reactive bricks: the most protection per tonne and per coin
		wedge = heavy and money >= 0.45 and money < 0.9 and (tight or req.upgraded == true), -- spaced modules bolted ahead
		turbine = req.powerPerTonne >= 23 and money >= 0.8, -- compact and strong, if the fuel can be paid for
		deepSkirt = heavy and money >= 0.8,
	}
	-- thickness carried by add-ons need not be built into the turret
	k.share = 1 - (k.wedge and 0.18 or 0) - (k.era and 0.12 or 0)
	-- how far the face leans back: thick built-in plate is raked to deflect; behind add-ons it can stand upright
	k.rake = (k.wedge or k.era) and 0.18 or (k.cast and 0.5 or heavy and 0.7 or 0.1)
	k.addMass = (k.wedge and 1.6 or 0) + (k.era and 1.8 or 0) + (k.deepSkirt and 1.2 or 0)
	d.front.t = d.front.t * k.share
	d.kit = k
	local why = d.why
	if k.era then why[#why + 1] = "reactive bricks: the cheapest protection for its weight" end
	if k.wedge then why[#why + 1] = "wedge modules ahead of the face: more protection without a heavier turret ring" end
	if k.cast then why[#why + 1] = "cast turret: cheap to make in numbers" end
	if k.turbine then why[#why + 1] = "gas turbine: the power needed in a short space, paid for in fuel" end
	return k
end

-- a convex polygon { x, z } cut down to n . p <= h
local function Clip(poly, nx, nz, h)
	local out = {}
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local da, db = a[1] * nx + a[2] * nz - h, b[1] * nx + b[2] * nz - h
		if da <= 1e-9 then out[#out + 1] = a end
		if (da < -1e-9 and db > 1e-9) or (da > 1e-9 and db < -1e-9) then
			local f = da / (da - db)
			out[#out + 1] = { a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f }
		end
	end
	return out
end
Armour.Clip = Clip

--- The turret seen from above: the room inside (inner half width, back to the trunnion) pushed out by the armour in each
--- direction, on the few flat faces a welder makes or the many a casting allows.
function Armour.Plan(d, g, w)
	local t, k = g.turret, d.kit
	local half = t.halfW
	local poly = { { -half, t.back }, { half, t.back }, { half, t.front }, { -half, t.front } }
	local heavy = d.req.frontThreat == "tankgun"
	local function Face(nx, nz, h)
		poly = Clip(poly, nx, nz, h)
		poly = Clip(poly, -nx, nz, h)
	end
	if d.casemate then -- the hull's own front: one flat face
	elseif k.cast then
		-- a casting curves all the way round: faces touching one ellipse from the nose to the flank
		local z0 = t.trunnionZ - 0.15 -- widest at the back of the gun slot
		-- long enough that the dome still reaches the nose beside the gun
		local long = (t.front - z0) / sqrt(1 - min(0.8, (w.mantlet + 0.1) / half) ^ 2)
		for a = 12, 76, 16 do
			local nx, nz = sin(rad(a)), cos(rad(a))
			Face(nx, nz, sqrt((half * nx) ^ 2 + (long * nz) ^ 2) + z0 * nz)
		end
	elseif heavy then
		-- flat cheeks turned half the arc off the nose, meeting the face beside the gun
		local a = rad(k.arc / 2)
		Face(sin(a), cos(a), (w.mantlet + 0.08) * sin(a) + t.front * cos(a))
	else -- thin plate gains nothing by angling in plan: only the corners are taken off
		local nx, nz = sin(rad(30)), cos(rad(30))
		Face(nx, nz, (half - 0.22) * nx + t.front * nz)
	end
	-- rear corners: no armour is wasted on the empty corner behind the room
	local corner = k.cast and 52 or 20
	local nx, nz = sin(rad(90 + corner)), cos(rad(90 + corner))
	local h = (half - 0.12) * nx + t.back * nz
	poly = Clip(poly, nx, nz, h)
	poly = Clip(poly, -nx, nz, h)
	return poly
end

--- Where the cheek starts (x at the front face) and where it meets the side (z at full width).
function Armour.Corners(plan, t)
	local x1, zc = 0, t.back
	for _, p in ipairs(plan) do
		if abs(p[2] - t.front) < 1e-6 then x1 = max(x1, p[1]) end
	end
	for _, p in ipairs(plan) do
		if p[1] > t.halfW - 1e-6 then zc = max(zc, p[2]) end
	end
	return x1, min(zc, t.front)
end
