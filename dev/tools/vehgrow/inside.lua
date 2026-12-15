-- Where everything inside has to be. Only people, machines and ammunition at their real sizes; the shell is grown
-- around these points afterwards. y = 0 is the ground, z forward.
local Inside = {}

local cos, max, min, rad, sin, tan = math.cos, math.max, math.min, math.rad, math.sin, math.tan

Inside.GUN = {
	[120] = { back = 1.05, recoil = 0.37, half = 0.27, round = 0.99, long = 6.9, tube = 0.085 },
	[125] = { back = 0.95, recoil = 0.32, half = 0.26, round = 0.69, long = 6.7, tube = 0.085 },
	[30] = { back = 0.62, recoil = 0.05, half = 0.16, round = 0.29, long = 3.0, tube = 0.04 },
}
-- litres of swept room per horsepower, and the block's proportions: how tall, how much of the hull's width
Inside.ENGINES = {
	{ id = "diesel set across", litre = 2.0, tall = 0.95, across = 1.0, burn = 1.0, cost = 0.2 },
	{ id = "diesel V12 lengthways", litre = 2.4, tall = 1.15, across = 0.7, burn = 1.0, cost = 0.1 },
	{ id = "gas turbine", litre = 1.5, tall = 0.85, across = 0.75, burn = 1.7, cost = 0.8 },
}

local function Box(points, x, y0, y1, z0, z1)
	for _, y in ipairs({ y0, y1 }) do
		for _, z in ipairs({ z0, z1 }) do
			points[#points + 1] = { x, y, z }
			points[#points + 1] = { -x, y, z }
		end
	end
end

local function Block(points, x0, x1, y0, y1, z0, z1)
	for _, x in ipairs({ x0, x1 }) do
		for _, y in ipairs({ y0, y1 }) do
			for _, z in ipairs({ z0, z1 }) do points[#points + 1] = { x, y, z } end
		end
	end
end

--- The hull. d: { engine, front (engine ahead of the crew), lie (0 upright .. 1 driver flat), up (crew in the turret),
--- carousel, ring (radius), hp, track (width), half (hull half width), wheel }.
function Inside.Hull(brief, d)
	local points, at = {}, {}
	local belly = 0.38 + 0.18 * brief.people
	local floor = belly + 0.05
	local top = d.wheel + 0.22 -- the track runs under here; the hull may widen over it only above
	local tub = d.half - d.track - 0.05
	-- the driver, feet first: lying back buys height at the price of length
	local long, tall = 1.0 + 0.75 * d.lie, 1.3 - 0.5 * d.lie
	local z = 0
	at.driver = { d.front and -tub * 0.45 or 0, floor + tall, -long + 0.2 }
	local dx = at.driver[1]
	Block(points, dx - 0.3, dx + 0.3, floor, floor + 0.3, -0.25, z)
	Block(points, dx - 0.32, dx + 0.32, floor, floor + tall, -long, -long + 0.35)
	z = -long
	local volume = d.hp * d.engine.litre / 1000
	local high = d.engine.tall
	local wide = tub * 2 * d.engine.across - (d.front and 0.75 or 0)
	local run = max(0.75, volume / (high * wide))
	if d.front then
		local x0 = tub - wide
		Block(points, x0, tub, floor, floor + high, -run - 0.35, -0.35)
		at.engine = { (x0 + tub) / 2, floor + high, -run / 2 - 0.35, run, wide }
		z = min(z, -run - 0.35)
	end
	-- the turret ring, and the basket below it
	-- turret crew stand partly in the hull and partly in the turret, so they do not set the roof; a carousel under
	-- their feet does take hull height
	local depth = d.carousel and 1.15 or d.up == 3 and 1.0 or 0.9
	if brief.mount ~= "turret" then depth = 0 end
	local roof = max(floor + depth, floor + tall + 0.05, top + 0.25)
	local ring = d.ring
	at.ring = { 0, roof, z - 0.1 - ring }
	if brief.mount == "turret" then
		Box(points, min(ring * 0.75, d.half - 0.1), roof - 0.3, roof, at.ring[3] - ring * 0.75, at.ring[3] + ring * 0.75)
		Box(points, min(ring + 0.08, d.half - 0.05), roof - 0.05, roof, at.ring[3] - ring * 0.7, at.ring[3] + ring * 0.7)
		Box(points, tub, floor, floor + 0.4, at.ring[3] - ring, at.ring[3] + ring)
		z = at.ring[3] - ring
	else
		at.ring[3] = z - 0.6
		Block(points, -0.75, -0.15, floor, floor + 1.45, z - 1.0, z - 0.3)
		at.commander = { -0.45, floor + 1.45, z - 0.65 }
		roof = max(roof, floor + 1.5)
		z = z - 1.1
	end
	if brief.carries then
		local rows = math.ceil(brief.carries / 2)
		local stand = floor + 1.35 + 0.15 * brief.people
		Box(points, tub - 0.05, floor, stand - 0.3, z - rows * 0.58, z)
		Box(points, tub * 0.7, stand - 0.3, stand, z - rows * 0.58, z)
		at.troops = { 0, stand, z, rows * 0.58 }
		z = z - rows * 0.58
		roof = max(roof, brief.mount == "turret" and roof or stand)
	end
	if not d.front then
		Box(points, wide / 2, floor, floor + high, z - run - 0.1, z - 0.1)
		at.engine = { 0, floor + high, z - run / 2 - 0.1, run, wide }
		z = z - run - 0.1
	end
	-- transmission and final drives, low, at whichever end the engine is
	local drive = d.front and -0.15 or z - 0.45
	Box(points, tub, floor, floor + 0.45, drive, drive + 0.4)
	z = min(z, drive)
	-- fuel rides over the tracks where it is not needed inside
	local litres = d.hp * brief.range * 0.0019 * d.engine.burn
	local room = max(0.1, (d.half - tub) * 2 * 0.3)
	local along = min(-z - 0.6, litres / 1000 / room)
	Box(points, d.half, top, top + 0.3, z + 0.3, z + 0.3 + along)
	at.fuel = { litres = litres }
	local shift = -z / 2
	for _, p in ipairs(points) do p[3] = p[3] + shift end
	for _, v in pairs(at) do if v[3] then v[3] = v[3] + shift end end
	at.belly, at.top, at.roof, at.tub, at.floor, at.length = belly, top, roof, tub, floor, -z
	return points, at
end

--- The turret, about the ring centre at (0, y0, z0). hull: grown hull faces' corner points, to clear with the gun.
function Inside.Turret(brief, d, at, hull)
	local gun, points, inner = Inside.GUN[brief.gun], {}, {}
	local y0, z0, ring = at.roof, at.ring[3], d.ring
	local pivot = z0 + ring * 0.55
	local dip, lift = rad(brief.depression), rad(18)
	-- the trunnion sits as high as the gun needs to dip over its own hull, wherever the hull happens to end
	local ty = y0 + 0.3
	for _, p in ipairs(hull) do
		if p[3] > pivot + 0.5 and math.abs(p[1]) < d.half then ty = max(ty, p[2] + (p[3] - pivot) * tan(dip) + gun.tube + 0.03) end
	end
	-- the breech swept through its whole travel
	for _, a in ipairs({ -dip, 0, lift }) do
		local back = gun.back + (a == 0 and gun.recoil or 0)
		for _, h in ipairs({ -0.22, 0.22 }) do
			for _, s in ipairs({ -gun.half, gun.half }) do
				local y = ty - sin(a) * back + cos(a) * h
				points[#points + 1] = { s, max(y0 + 0.05, y), pivot - cos(a) * back - sin(a) * h }
				points[#points + 1] = { s, max(y0 + 0.05, ty + cos(a) * h), pivot + 0.15 }
			end
		end
	end
	local x = gun.half + 0.05
	local function Head(side, z, who)
		local hy = max(y0 + 0.3, at.floor + (d.carousel and 1.75 or who == "loader" and 1.7 or 1.45))
		Block(points, side * x, side * (x + 0.5), y0 + 0.05, hy, z - 0.25, z + 0.25)
		inner[who] = { side * (x + 0.27), hy, z }
	end
	if d.up >= 2 then
		Head(-1, z0 + 0.05, "gunner")
		Head(d.up == 3 and -1 or 1, z0 - 0.6, "commander")
		if d.up == 3 then Head(1, z0 - 0.35, "loader") end
	end
	Box(points, ring * 0.9, y0 + 0.04, y0 + 0.2, z0 - ring * 0.6, z0 + ring * 0.6)
	-- rounds behind the crew must clear whatever the hull carries behind the ring
	local rear = pivot - gun.back - gun.recoil - 0.05
	if d.up > 0 then rear = min(rear, z0 - (d.up == 3 and 0.8 or 0.55)) end
	if not d.carousel and brief.gun ~= 30 then
		local deck = y0
		for _, p in ipairs(hull) do if p[3] < z0 - ring then deck = max(deck, p[2]) end end
		local low = max(y0 + 0.06, deck + 0.05)
		Box(points, 0.85, low, low + 0.42, rear - gun.round - 0.1, rear)
		inner.bustle = { 0, low + 0.42, rear - gun.round / 2, low }
	end
	inner.pivot, inner.rear = { 0, ty, pivot }, rear
	return points, inner
end

return Inside
