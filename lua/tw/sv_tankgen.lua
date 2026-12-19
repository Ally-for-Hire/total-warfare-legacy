-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Total Warfare vehicle generator: a situation or requirements in, a vehicle out. No shape, angle or layout is written
-- here; dev/tools/tank/WHY.md gives the reason for each rule. Plain Lua with no dependencies, run offline by
-- dev/tools/tank/tank.lua and, in game, as TW.TankGen (not loaded yet: nothing includes this file).
--   TW.TankGen.Job(req, rng) -> step(seconds, clock): resume it each frame within a time budget until it returns true.
-- inside a job each facet and each layout tried is a place to pause; called outside one it does nothing
local running, yield = coroutine.running, coroutine.yield
local function Pause() if running() then yield() end end
local abs, ceil, cos, floor, max, min, rad, sin, sqrt, tan = math.abs, math.ceil, math.cos, math.floor, math.max, math.min, math.rad, math.sin, math.sqrt, math.tan
local G, STEEL = 9.81, 7.85

-- 1. Convex solids, as faces { n, h, loop }; inside is n . p <= h.
local function Dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function Cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function Unit(v) local l = sqrt(Dot(v, v)) return { v[1] / l, v[2] / l, v[3] / l } end

local function Cuboid(lo, hi)
	local solid = {}
	for k = 1, 3 do
		local a, b = k % 3 + 1, (k + 1) % 3 + 1
		for _, s in ipairs({ 1, -1 }) do
			local loop = {}
			for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }) do
				local p = {}
				p[k], p[a], p[b] = s > 0 and hi[k] or lo[k], c[1] == 1 and hi[a] or lo[a], c[2] == 1 and hi[b] or lo[b]
				loop[#loop + 1] = p
			end
			local n = { 0, 0, 0 }
			n[k] = s
			solid[#solid + 1] = { n = n, h = s > 0 and hi[k] or -lo[k], loop = loop }
		end
	end
	return solid
end

local function Clip(solid, n, h)
	-- a plane with nothing beyond it cuts nothing (one lying on a face would otherwise add that face twice)
	local beyond = false
	for _, f in ipairs(solid) do for _, p in ipairs(f.loop) do if Dot(n, p) - h > 1e-7 then beyond = true end end end
	if not beyond then return solid end
	local out, rim = {}, {}
	for _, f in ipairs(solid) do
		local loop = {}
		for i = 1, #f.loop do
			local a, b = f.loop[i], f.loop[i % #f.loop + 1]
			local da, db = Dot(n, a) - h, Dot(n, b) - h
			if da <= 1e-7 then loop[#loop + 1] = a end
			if abs(da) <= 1e-7 then rim[#rim + 1] = a end
			if (da < -1e-7 and db > 1e-7) or (da > 1e-7 and db < -1e-7) then
				local t = da / (da - db)
				local p = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
				loop[#loop + 1], rim[#rim + 1] = p, p
			end
		end
		if #loop >= 3 then out[#out + 1] = { n = f.n, h = f.h, t = f.t, loop = loop } end
	end
	if #rim >= 3 then
		local c = { 0, 0, 0 }
		for _, p in ipairs(rim) do for k = 1, 3 do c[k] = c[k] + p[k] / #rim end end
		local u = Unit({ rim[1][1] - c[1] + 1e-9, rim[1][2] - c[2], rim[1][3] - c[3] })
		local w, at = Cross(n, u), {}
		for _, p in ipairs(rim) do
			local d = { p[1] - c[1], p[2] - c[2], p[3] - c[3] }
			at[p] = math.atan2(Dot(d, w), Dot(d, u))
		end
		table.sort(rim, function(a, b) return at[a] < at[b] end)
		local loop = {}
		for _, p in ipairs(rim) do
			local q = loop[#loop]
			if not q or abs(p[1] - q[1]) + abs(p[2] - q[2]) + abs(p[3] - q[3]) > 1e-5 then loop[#loop + 1] = p end
		end
		if #loop >= 3 then out[#out + 1] = { n = n, h = h, loop = loop } end
	end
	return out
end

local function Body(planes)
	local s = Cuboid({ -40, -40, -40 }, { 40, 40, 40 })
	for _, p in ipairs(planes) do
		s = Clip(s, p.n, p.h)
		if #s < 4 then return nil end
	end
	for _, f in ipairs(s) do for _, p in ipairs(planes) do if p.n == f.n then f.t = p.t end end end
	return s
end

local function Area(loop)
	local x, y, z, a = 0, 0, 0, loop[1]
	for i = 2, #loop - 1 do
		local u, v = { loop[i][1] - a[1], loop[i][2] - a[2], loop[i][3] - a[3] }, { loop[i + 1][1] - a[1], loop[i + 1][2] - a[2], loop[i + 1][3] - a[3] }
		local c = Cross(u, v)
		x, y, z = x + c[1], y + c[2], z + c[3]
	end
	return sqrt(x * x + y * y + z * z) / 2
end

local function Box(x0, x1, y0, y1, z0, z1)
	return { { n = { 1, 0, 0 }, h = x1 }, { n = { -1, 0, 0 }, h = -x0 }, { n = { 0, 1, 0 }, h = y1 }, { n = { 0, -1, 0 }, h = -y0 }, { n = { 0, 0, 1 }, h = z1 }, { n = { 0, 0, -1 }, h = -z0 } }
end

local function Bar(a, b, r, sides)
	local d = Unit({ b[1] - a[1], b[2] - a[2], b[3] - a[3] })
	local u = Unit(Cross(d, abs(d[2]) < 0.9 and { 0, 1, 0 } or { 1, 0, 0 }))
	local v = Cross(d, u)
	local planes = { { n = d, h = Dot(d, b) }, { n = { -d[1], -d[2], -d[3] }, h = -Dot(d, a) } }
	for i = 0, sides - 1 do
		local t = 2 * math.pi * (i + 0.5) / sides
		local n = { u[1] * cos(t) + v[1] * sin(t), u[2] * cos(t) + v[2] * sin(t), u[3] * cos(t) + v[3] * sin(t) }
		planes[#planes + 1] = { n = n, h = Dot(n, a) + r }
	end
	return planes
end

-- where a surface's top stands over (x, z), or nil off its footprint
local function TopOf(planes, x, z)
	local y = 1e9
	for _, p in ipairs(planes) do
		local rest = p.h - p.n[1] * x - p.n[3] * z
		if p.n[2] > 0.05 then y = min(y, rest / p.n[2]) elseif abs(p.n[2]) <= 0.05 and rest < 0 then return nil end
	end
	return y < 1e8 and y or nil
end

-- 2. What a plate facing n must stop: shots along each threat line, seen through the plate's slope; a plate met
-- very obliquely throws full-bore shot off, less so long rods.
local function Threat(req, arc)
	local shots = {}
	for az = -arc / 2, arc / 2, 15 do shots[#shots + 1] = { d = { sin(rad(az)), 0, cos(rad(az)) }, r = req.front } end
	for az = 0, 345, 30 do shots[#shots + 1] = { d = { sin(rad(az)), 0, cos(rad(az)) }, r = req.side } end
	shots[#shots + 1] = { d = { 0, 1, 0 }, r = req.top }
	return { shots = shots, least = req.side > 0 and max(req.side * 0.4, 0.007) or 0.002, rod = req.rod or 0, gain = req.gain or 1 }
end

local function Need(th, n)
	local t = th.least
	for _, s in ipairs(th.shots) do
		local c = Dot(n, s.d)
		if c > 0 then t = max(t, s.r * c * (c < 0.35 - 0.18 * th.rod and 0.5 or 1)) end
	end
	return t
end

-- 3. The cheapest convex shell holding the points: a new facet only where it saves more weight than it costs to make,
-- and more than the room it takes away is worth.
-- Rolled plate is cut and welded flat along straight seams, so a welded shell only tilts its faces fore-and-aft or
-- side-to-side; a face leaning both ways at once needs a casting.
local DIRS, CAST = {}, {}
for el = -60, 90, 15 do for az = 0, 180, 22.5 do
	if el < 90 or az == 0 then
		local n = { sin(rad(az)) * cos(rad(el)), sin(rad(el)), cos(rad(az)) * cos(rad(el)) }
		CAST[#CAST + 1] = n
		if az % 90 == 0 or el == 0 then DIRS[#DIRS + 1] = n end
	end
end end
-- what a convex solid holds: each face's area times its distance from the origin, over three
local function Volume(solid) local v = 0 for _, f in ipairs(solid) do v = v + Area(f.loop) * f.h / 3 end return v end

local function Grow(points, th, plate, low, cast, belt, sight)
	local lo, hi = { 1e9, 1e9, 1e9 }, { -1e9, -1e9, -1e9 }
	for _, p in ipairs(points) do for k = 1, 3 do lo[k], hi[k] = min(lo[k], p[k]), max(hi[k], p[k]) end end
	hi[1] = max(hi[1], -lo[1])
	lo[1], lo[2] = -hi[1], min(lo[2], low)
	local solid, memo = Cuboid(lo, hi), {}
	if sight then solid = Clip(solid, sight[1], sight[2]) end
	local function T(n) local t = memo[n] or Need(th, n) memo[n] = t return t end
	local function Weigh(s) local m = 0 for _, f in ipairs(s) do m = m + Area(f.loop) * T(f.n) * STEEL / (th.gain or 1) end return m end
	local cuts = {}
	for _, n in ipairs(cast and CAST or DIRS) do
		local h = -1e9
		for _, p in ipairs(points) do h = max(h, Dot(n, p), Dot(n, { -p[1], p[2], p[3] })) end
		cuts[#cuts + 1] = n[1] > 1e-6 and { { n, h }, { { -n[1], n[2], n[3] }, h } } or { { n, h } }
	end
	-- room counts only where something can go: not down beside the tub, where the tracks or wheels run
	local function Room(s)
		local v = Volume(s)
		if belt then for _, side in ipairs({ -1, 1 }) do v = v - Volume(Clip(Clip(s, { 0, 1, 0 }, belt[1]), { -side, 0, 0 }, -belt[2])) end end
		return v
	end
	local mass, faces, room = Weigh(solid), 6, Room(solid)
	-- room cut away must be found again (fuel, rounds, radios, air) by making the hull longer, which adds side, roof and
	-- belly plate but no front: what a metre of that costs, over the room a metre holds
	local wide, tall = hi[1] - lo[1], hi[2] - lo[2]
	local worth = (2 * tall * T({ 1, 0, 0 }) + wide * (T({ 0, 1, 0 }) + T({ 0, -1, 0 }))) * STEEL / (th.gain or 1) / max(wide * tall, 0.1)
	while faces < 34 do
		Pause()
		local best, gain, found, weight, kept = nil, 0, nil, nil, nil
		for _, pair in ipairs(cuts) do
			Pause()
			local s = solid
			for _, c in ipairs(pair) do s = Clip(s, c[1], c[2]) end
			local m, v = Weigh(s), Room(s)
			local g = mass - m - plate * #pair - worth * (room - v)
			if g > gain then best, gain, found, weight, kept = pair, g, s, m, v end
		end
		if not best then break end
		solid, mass, faces, room = found, weight, faces + #best, kept
	end
	-- the armour goes on the outside of what it protects
	local planes = {}
	for i, f in ipairs(solid) do planes[i] = { n = f.n, h = f.h + T(f.n), t = T(f.n) } end
	return { planes = planes, mass = mass, faces = #solid }
end

-- 4. Contents at real size. A gun is described by its bore alone.
local function Gun(c)
	return { back = max(0.45, 8.75 * c), half = max(0.1, 2.25 * c), recoil = max(0.04, 3 * c), long = (c < 0.05 and 75 or 50) * c,
		tube = max(0.02, 0.7 * c), round = c >= 0.1 and 8 * c or 0.3, mass = 3.2 * (c / 0.12) ^ 2, perRound = 0.02 * (c / 0.12) ^ 2 }
end
local ENGINES = { diesel = { litre = 3.5, burn = 1, kg = 5, price = 0 }, turbine = { litre = 2.5, burn = 1.5, kg = 4, price = 1.2 } }

--- req, a choice of layout, and the mass and length it is expected to come out at -> the vehicle.
local function Make(req, ch, mass, length)
	local wValue, v = req.width, req.speed / 3.6
	-- ground: the fewest axles of tyres the soil can carry, else tracks wide enough to spread the weight
	local run, axles = {}, nil
	for n = 2, 4 do if mass * G / (n * 2 * 0.09) <= req.soil then axles = n break end end
	if axles then
		run.D = max(0.9, min(1.45, 0.75 + mass / (axles * 2) * 0.12))
		run.w, run.top, run.belly, run.f = 0.25 + run.D * 0.12, run.D + 0.08, run.D * 0.5, 0.025
	else
		run.d = 0.45 + req.speed * 0.005
		run.w = max(0.3, min(0.8, mass * G / (2 * min(length * 0.85, 1.8 * (wValue - 0.55)) * req.soil)))
		run.top, run.belly, run.f = run.d + 0.18, max(0.4, run.d * 0.6), 0.08
	end
	local tub, floorY = wValue / 2 - run.w - 0.06, run.belly + 0.05
	if ch.apart then floorY = run.belly + 0.47 end
	-- 2. the width limit is the outside of the armour, so contents stop short of it by the side plate
	local edge = wValue / 2 - Need(Threat(req, 30), { 1, 0, 0 }) - 0.02
	local engine = ENGINES[ch.engine]
	local power = mass * G * v * (run.f + 0.02)
	local fuel = power * req.range * 0.0038 * engine.burn
	local armoured = req.front + req.side > 0
	local gun = req.gun and Gun(req.gun)
	-- a weapon that must cover a wide arc turns on a ring; with armour around it and its crew, that is a turret
	local turret = gun and req.arc > 40 and armoured
	local upCrew = turret and (ch.load == "auto" and 2 or ch.load == "belt" and 2 or 3) or 0
	local crew = max(req.crew, 1 + upCrew)
	local slabs, heads = {}, {}
	local function Slab(name, len, enclose) local s = { name = name, len = len, items = {}, enclose = enclose } slabs[#slabs + 1] = s return s end
	local function Item(s, x0, x1, y0, y1, z0, z1) s.items[#s.items + 1] = { x0, x1, y0, y1, z0, z1 } end
	-- the engine, as near a cube as the hull allows, with its fuel where there is no room over running gear
	local ev = power * engine.litre / 1000 + (axles and fuel / 1000 or 0)
	local eh = min(0.95, max(0.6, ev ^ (1 / 3)))
	local ew = ch.layout == "beside" and 2 * tub - 0.8 or min(2 * tub, max(0.6, ev ^ (1 / 3) * 1.2))
	local el = max(0.6, ev / (eh * ew))
	local function Engine(s, x0) Item(s, x0, x0 + ew, floorY, floorY + eh, 0, -el) s.engine = { x0 + ew / 2, floorY + eh, -el / 2, el, ew } end
	-- the driver: lying back buys height for length
	local dl, dh = 1.0 + 0.7 * ch.lie, 1.2 - 0.45 * ch.lie
	local seats = { "driver" }
	for _ = 1, crew - upCrew - 1 do seats[#seats + 1] = "crew" end
	if ch.load == "hull" then seats[#seats + 1] = "rack" end
	local function Seats(s, list, x, xmax)
		local over = {}
		for _, who in ipairs(list) do
			local w = who == "rack" and 0.6 or 0.72
			if x + w > xmax + 1e-6 then over[#over + 1] = who else
				local tall, long = who == "driver" and dh or who == "rack" and 1.0 or 1.25, who == "driver" and dl or 0.9
				-- a seated body: head and torso at the back of its place, legs reaching forward low
				local torso = who == "rack" and long or min(long, 0.6)
				Item(s, x, x + w, floorY, floorY + tall, -long + torso, -long)
				-- knees high by the seat, feet low at the pedals
				if torso < long then
					local mid = (-long + torso) / 2
					Item(s, x, x + w, floorY, floorY + 0.6, mid, -long + torso)
					Item(s, x, x + w, floorY, floorY + 0.35, 0, mid)
				end
				s.len = max(s.len, long)
				if who ~= "rack" then heads[#heads + 1] = { s = s, x = x + w / 2, y = floorY + tall, z = -long + 0.3, who = who } end
				x = x + w
			end
		end
		return over
	end
	local lead = Slab("crew", 0, "cover")
	local over
	if ch.layout == "beside" then
		Engine(lead, tub - ew)
		over = Seats(lead, seats, -tub, -tub + 0.8)
		lead.len = max(lead.len, el)
	else
		local width = #seats == 1 and 0.72 or 2 * tub
		over = Seats(lead, seats, -width / 2, width / 2)
	end
	while #over > 0 do
		local s = Slab("crew", 0, "cover")
		over = Seats(s, over, -tub, tub)
	end
	local ring
	if turret then
		ring = min(edge, gun.half + 0.1 + (upCrew == 3 and 0.75 or 0.6))
		local s = Slab("turret basket", 2 * ring, "cover")
		local basket = 1.0 + (ch.load == "auto" and 0.3 or 0)
		Item(s, -min(ring * 0.75, tub), min(ring * 0.75, tub), floorY, floorY + basket, -ring * 0.25, -ring * 1.75)
		Item(s, -ring, ring, floorY + basket - 0.05, floorY + basket, -ring * 0.3, -ring * 1.7)
		s.ring = { floorY + basket, -ring }
	end
	if ch.load == "rear" then
		local s = Slab("ammunition", gun.round + 0.25, "cover")
		Item(s, -min(tub, ceil(req.rounds / 6) * 0.09), min(tub, ceil(req.rounds / 6) * 0.09), floorY, floorY + 6 * 0.17, 0, -s.len)
	end
	if req.troops then
		local s = Slab("troops", ceil(req.troops / 2) * 0.6 + 0.2, "cover")
		Item(s, -min(tub, 0.85), min(tub, 0.85), floorY, floorY + 1.45, 0, -s.len)
		s.door = true
	end
	if req.cargo then
		local w = 2 * min(edge, 1.2)
		local s = Slab("cargo", req.cargo / w, armoured and "cover" or "walls")
		Item(s, -w / 2, w / 2, run.top, run.top + 1.0, 0, -s.len)
		s.door = true
	end
	-- a crew worth saving leaves by the back, away from the enemy: a passage with a door, if nothing else back there has one
	-- and the hull runs as far back as its tracks need, the room left over carrying stowage
	local out = ((req.exit or 0) > 0 and not (req.troops or req.cargo)) and 1.0 or 0
	if ch.layout ~= "rear" and out + ch.stow > 0 then
		local s = Slab(out > 0 and "way out" or "stowage", out + ch.stow, "cover")
		Item(s, -0.35, 0.35, floorY, floorY + 1.15, 0, -s.len)
		s.door = out > 0
	end
	local motor = Slab("engine", el, "cover")
	if ch.layout ~= "beside" then Engine(motor, -ew / 2) else motor.len = 0 end
	-- soldiers and loads leave by the back, so the engine cannot be there
	local order = {}
	for _, s in ipairs(slabs) do if s ~= motor or ch.layout == "rear" then order[#order + 1] = s end end
	if ch.layout == "front" then table.insert(order, 1, motor) end
	if ch.layout == "rear" and (req.troops or req.cargo) then return nil, "soldiers and loads cannot get out past a rear engine" end
	-- line the groups up front to back
	local gap, z, points = ch.apart and 0.12 or 0, 0, {}
	for _, s in ipairs(order) do
		if s.len > 0 then
			s.z, s.points = z, {}
			for _, b in ipairs(s.items) do
				for _, x in ipairs({ b[1], b[2] }) do for _, y in ipairs({ b[3], b[4] }) do for _, zz in ipairs({ b[5], b[6] }) do
					local p = { x, y, z + zz }
					s.points[#s.points + 1], points[#points + 1] = p, p
				end end end
			end
			z = z - s.len - gap
		end
	end
	local long, inner = -z, #points
	-- A. THE PLAN must stand before it is given a shape: tracks long enough to hold a line and short enough to turn,
	-- on ground that carries them
	if not axles then
		local gauge = wValue - run.w
		run.contact = min(long * 0.85, 1.8 * gauge)
		if run.contact < 1.2 * gauge then return nil, "too short to hold a straight line on tracks" end
		local need = mass * G / (2 * run.contact * req.soil)
		if need > 0.8 then return nil, "sinks: no track it can carry spreads the weight" end
		run.w = max(run.w, need)
	end
	-- B. THE SHAPE, from here on
	-- fuel rides over the tracks, outside the crew's box but inside the outline
	if not axles and edge > tub + 0.1 then
		local along = min(long * 0.8, fuel / 1000 / (2 * (edge - tub) * 0.35))
		for _, x in ipairs({ tub + 0.02, edge }) do for _, y in ipairs({ run.top + 0.02, run.top + 0.37 }) do
			for _, zz in ipairs({ z + 0.3, z + 0.3 + along }) do
				points[#points + 1] = { x, y, zz }
				if motor.points then motor.points[#motor.points + 1] = { x, y, zz } end
			end
		end end
	end
	-- the hull keeps its nose to the enemy and only the turret covers the wide arc; an engine ahead of the crew is
	-- itself a block of steel in the way
	-- the engine stands between a shot and the crew over the share of the front it covers
	local shield = ch.layout ~= "rear" and min(1, ew * eh / (2 * tub * (1.25 + floorY - run.belly))) or 0
	local th, out = Threat(req, 30), { parts = {}, ch = ch, run = run, axles = axles, long = long, power = power, fuel = fuel }
	local function Add(name, paint, planes) local b = Body(planes) if b then out.parts[#out.parts + 1] = { name = name, paint = paint, body = b } end end
	-- the driver must see the ground a few metres ahead, so nothing in front of his eye may rise above the line from it
	-- to that ground: the hull's nose is shaped by his sight before any armour is weighed
	local sight
	for _, h in ipairs(heads) do
		if h.who == "driver" then
			local ey, ez, dValue = h.y + 0.1, h.s.z + h.z + 0.3, 7
			local l = sqrt(dValue * dValue + ey * ey)
			sight = { { 0, dValue / l, ey / l }, (dValue * ey + ey * ez) / l }
			-- only what holds its shape counts; fuel fills whatever room is left under the line
			for i = 1, inner do
				local p = points[i]
				if p[3] > ez + 0.05 and Dot(sight[1], p) > sight[2] + 1e-3 then return nil, "something ahead of the driver blocks his view" end
			end
		end
	end
	-- 5. Enclose: together in one shell, or each group in its own
	local shells, shellMass, faces = {}, 0, 0
	local function Enclose(pts, s)
		local g = Grow(pts, th, req.plate, run.belly, false, { run.top, tub }, sight)
		shells[#shells + 1] = { g = g, slab = s }
		shellMass, faces = shellMass + g.mass, faces + g.faces
	end
	if ch.apart then
		for _, s in ipairs(order) do
			if s.points and s.enclose ~= "walls" then Enclose(s.points, s) end
			if s.enclose == "walls" then shellMass = shellMass + s.len * 2.4 * 0.5 * 0.004 * STEEL * 2 end
		end
	else
		local inside = {}
		for _, s in ipairs(order) do
			if s.points then for _, p in ipairs(s.points) do if s.enclose ~= "walls" then inside[#inside + 1] = p end end end
			if s.enclose == "walls" then shellMass = shellMass + s.len * 2.4 * 0.5 * 0.004 * STEEL * 2 end
		end
		for i = inner + 1, #points do inside[#inside + 1] = points[i] end
		Enclose(inside)
	end
	local hullPlanes = shells[1].g.planes
	-- 6. The turret: the gun dips over whatever hull lies ahead of it
	local top = 0
	inner = {}
	for _, sh in ipairs(shells) do for _, f in ipairs(Body(sh.g.planes) or {}) do for _, p in ipairs(f.loop) do top = max(top, p[2]) end end end
	local hullTop = top
	local tMass = 0
	if turret then
		local basket
		for _, s in ipairs(order) do if s.ring then basket = s end end
		local roof, rz = basket.ring[1], basket.z + basket.ring[2]
		for _, sh in ipairs(shells) do
			for i = 0, 11 do roof = max(roof, TopOf(sh.g.planes, ring * cos(i * math.pi / 6), rz + ring * sin(i * math.pi / 6)) or -9) end
		end
		local pz = rz + ring * 0.6
		local ty = roof + 0.3
		for _, sh in ipairs(shells) do for _, f in ipairs(Body(sh.g.planes)) do for _, p in ipairs(f.loop) do
			if p[3] > pz + 0.3 then ty = max(ty, p[2] + (p[3] - pz) * tan(rad(req.depression)) + gun.tube + 0.05) end
		end end end
		local tp, dip = {}, rad(req.depression)
		for _, a in ipairs({ -dip, 0, rad(18) }) do
			local back = gun.back + (a == 0 and gun.recoil or 0)
			for _, hh in ipairs({ -0.2, 0.2 }) do for _, s in ipairs({ -gun.half, gun.half }) do
				tp[#tp + 1] = { s, max(roof + 0.05, ty - sin(a) * back + cos(a) * hh), pz - cos(a) * back - sin(a) * hh }
				tp[#tp + 1] = { s, ty + cos(a) * hh, pz + 0.15 }
			end end
		end
		local function Head(x, z, tall, who)
			for _, dx in ipairs({ -0.25, 0.25 }) do for _, dz in ipairs({ -0.25, 0.25 }) do tp[#tp + 1] = { x + dx, max(roof + 0.2, floorY + tall + 0.08), z + dz } end end
			inner[#inner + 1] = { x = x, y = max(roof + 0.12, floorY + tall), z = z, who = who }
		end
		local side = gun.half + 0.35
		local lift = ch.load == "auto" and 0.3 or 0
		Head(-side, rz + 0.1, 1.45 + lift, "gunner")
		Head(upCrew == 3 and -side or side, rz - 0.55, 1.55 + lift, "commander")
		if upCrew == 3 then Head(side, rz - 0.3, 1.62, "loader") end
		for i = 0, 11 do tp[#tp + 1] = { ring * cos(i * math.pi / 6), roof + 0.05, rz + ring * sin(i * math.pi / 6) } end
		local rear = min(pz - gun.back - gun.recoil - 0.05, rz - (upCrew == 3 and 0.8 or 0.55))
		if ch.load == "bustle" then
			local w = min(0.9, ceil(req.rounds / 4) * 0.17 / 2 + 0.1)
			for _, x in ipairs({ -w, w }) do for _, y in ipairs({ roof + 0.08, roof + 0.5 }) do for _, zz in ipairs({ rear, rear - gun.round - 0.1 }) do tp[#tp + 1] = { x, y, zz } end end end
			inner.bustle = rear - gun.round / 2
		end
		local tth = Threat(req, req.arc)
		local g = Grow(tp, tth, req.plate, roof + 0.04, req.cast)
		tMass, faces = g.mass, faces + g.faces
		out.turret, out.pivot, out.ring = g.planes, { 0, ty, pz }, { roof, rz, ring }
		for _, f in ipairs(Body(g.planes) or {}) do for _, p in ipairs(f.loop) do top = max(top, p[2]) end end
	end
	-- 7a. Balance: a nose- or tail-heavy vehicle loads one end of its running gear, which must be sized for that end
	local zm, ym, mm, wide = 0, 0, 0, 0
	local function Put(m, y, z) zm, ym, mm = zm + m * z, ym + m * y, mm + m end
	for _, planes in ipairs({ out.turret or false, unpack((function() local l = {} for i, sh in ipairs(shells) do l[i] = sh.g.planes end return l end)()) }) do
		for _, f in ipairs(planes and Body(planes) or {}) do
			local cy, cz = 0, 0
			for _, p in ipairs(f.loop) do cy, cz, wide = cy + p[2] / #f.loop, cz + p[3] / #f.loop, max(wide, abs(p[1])) end
			Put(Area(f.loop) * (f.t or 0) * STEEL / (req.gain or 1), cy, cz)
		end
	end
	for _, s in ipairs(order) do
		if s.engine and s.z then Put(power * engine.kg / 1000, floorY + eh / 2, s.z + s.engine[3]) end
	end
	if out.ring and gun then Put(gun.mass, out.pivot[2], out.pivot[3]) end
	local lean = mm > 0 and abs(zm / mm + long / 2) / long or 0
	-- 7b. The driver must see the ground close ahead: everything in front of their eye, in their line, shades it
	local blind = 0
	for _, h in ipairs(heads) do
		if h.who == "driver" then
			local ex, ey, ez = h.x, h.y + 0.08, h.s.z + h.z + 0.3
			if armoured then
				-- through a periscope set in the roof over their head, whatever the armour's thickness
				for _, sh in ipairs(shells) do ey = max(ey, (TopOf(sh.g.planes, ex, ez) or 0) + 0.06) end
			else
				ey, ez = h.y - 0.05, h.s.z + 0.05
			end
			for _, sh in ipairs(shells) do
				for z = ez + 0.1, ez + 8, 0.1 do
					local y = TopOf(sh.g.planes, ex, z)
					if y and y > 0 then blind = max(blind, y >= ey and 99 or (z - ez) * ey / (ey - y)) end
				end
			end
		end
	end
	out.blind = blind
	-- 7. Weight, which the next round sizes power, fuel and running gear from
	out.mass = shellMass + tMass + power * engine.kg / 1000 + fuel * 0.00085 + (gun and gun.mass + (req.rounds or 0) * gun.perRound or 0)
		+ crew * 0.1 + (req.troops or 0) * 0.11 + (req.load or 0) + mass * (axles and 0.1 or 0.2) + (ch.apart and 0.03 * mass + 0.3 or 0) + 1 + mass * (armoured and 0.1 or 0.03)
	out.split = string.format("hull %.0f, turret %.0f, engine %.0f, running %.0f t; weight %.0f%% off centre; driver sees the ground from %.0f m", shellMass, tMass, power * engine.kg / 1000, mass * (axles and 0.1 or 0.2), lean * 100, out.blind or 0)
	-- C. A shaped design that breaks a limit is thrown away, never patched: the rest of the weight sits low and central
	local rest = max(0, out.mass - mm)
	Put(rest, run.top, -long / 2)
	local cg, span = zm / mm, run.contact or long * 0.72
	if run.contact then
		-- the designer centres the tracks under the weight, shortening them if the hull ends too near
		span = min(span, 2 * (min(cg + long, -cg) - 0.15))
		if span < 1.2 * (wValue - run.w) then return nil, "too unbalanced to put its tracks under its weight" end
		local need = out.mass * G / (2 * span * req.soil)
		if need > 0.8 then return nil, "sinks: its tracks, centred under it, cannot carry it" end
		run.contact, run.w = span, max(run.w, need)
	end
	run.mid = max(-long + span / 2 + 0.15, min(-span / 2 - 0.15, cg))
	local trim, tip = (cg - run.mid) / span, math.deg(math.atan((wValue / 2 - run.w / 2) / (ym / mm)))
	if abs(trim) > 0.08 then return nil, "nose or tail heavy" end
	if tip < 40 then return nil, "tips over on a side slope" end
	if blind > 8 then return nil, "the driver cannot see the ground ahead" end
	if wide > wValue / 2 + 0.05 then return nil, "wider than allowed" end
	-- 8. What this country thinks of it
	local life = (turret and ((ch.load == "bustle" or ch.load == "rear") and 1 or ch.load == "hull" and 0.4 or ch.load == "belt" and 0.6 or 0) or 0.6) + shield * 0.6
		-- a crew that can leave by the back, away from the enemy, lives
		+ (ch.layout ~= "rear" and (req.exit or 0) or 0)
	local price = (ch.load == "auto" and 0.5 or 0) + engine.price + faces * 0.01
	local w = req.worth
	out.score = -w.mass * out.mass * (1 + 3 * lean) - w.size * top + w.life * life - price * (1.2 - req.money) * 6 - crew * (1 - req.people) * 6 - ch.lie * 0.5 - max(0, blind - 6) * 2
	out.top, out.shells, out.hullPlanes, out.heads, out.inner, out.order, out.gun, out.turretOn = top, shells, hullPlanes, heads, inner, order, gun, turret
	return out
end

-- 9. Fittings, each where the thing it serves ended up
local function Dress(out, req)
	local run, wValue, add = out.run, req.width, function(name, paint, planes)
		local b = Body(planes)
		if b then out.parts[#out.parts + 1] = { name = name, paint = paint, body = b } end
	end
	local armoured = req.front + req.side > 0
	for _, sh in ipairs(out.shells) do
		local body = Body(sh.g.planes)
		local glass = not armoured and (not sh.slab or sh.slab.name == "crew")
		for _, f in ipairs(body or {}) do
			-- without armour the crew look through glass; with it, through hatches and blocks
			out.parts[#out.parts + 1] = { name = "hull", paint = glass and f.n[3] > 0.3 and f.n[2] < 0.8 and f.loop[1][2] > run.top + 0.2 and "glass" or "hull", body = { f } }
		end
	end
	for _, s in ipairs(out.order) do
		if s.enclose == "walls" and s.z then
			local w, y = 2 * min(wValue / 2 - 0.05, 1.2), run.top
			add("bed floor", "hull", Box(-w / 2, w / 2, y - 0.06, y, s.z - s.len, s.z))
			for _, x in ipairs({ -1, 1 }) do add("bed side", "hull", Box(x > 0 and w / 2 - 0.04 or -w / 2, x > 0 and w / 2 or -w / 2 + 0.04, y, y + 0.5, s.z - s.len, s.z)) end
			add("bed tailboard", "hull", Box(-w / 2, w / 2, y, y + 0.5, s.z - s.len, s.z - s.len + 0.04))
		end
	end
	if out.ch.apart then
		for _, x in ipairs({ -0.5, 0.5 }) do add("frame rail", "dark", Box(x - 0.06, x + 0.06, run.D and run.D / 2 + 0.07 or run.belly, run.belly + 0.47, -out.long, 0)) end
	end
	-- running gear: tyres on axles, or road wheels in a belt driven from the engine's end
	local front = out.ch.layout ~= "rear"
	if out.axles then
		for i = 0, out.axles - 1 do
			local z = run.mid - out.long * 0.36 + out.long * 0.72 * i / (out.axles - 1)
			add("axle", "dark", Bar({ -(wValue / 2 - run.w * 0.5), run.D / 2, z }, { wValue / 2 - run.w * 0.5, run.D / 2, z }, 0.07, 8))
			for _, s in ipairs({ -1, 1 }) do add("tyre", "rubber", Bar({ s * (wValue / 2 - run.w), run.D / 2, z }, { s * wValue / 2, run.D / 2, z }, run.D / 2, 16)) end
		end
	else
		local r, yc = run.d / 2, run.d / 2 + 0.05
		local z0, z1 = run.mid - run.contact / 2 + r, run.mid + run.contact / 2 - r
		local n = max(4, floor((z1 - z0) / (run.d * 1.05)) + 1)
		for _, s in ipairs({ -1, 1 }) do
			local circles = {}
			for i = 0, n - 1 do
				local z = z0 + (z1 - z0) * i / (n - 1)
				add("road wheel", "dark", Bar({ s * (wValue / 2 - run.w + 0.03), yc, z }, { s * (wValue / 2 - 0.03), yc, z }, r, 14))
				circles[#circles + 1] = { z, yc, r }
			end
			-- the belt runs the hull's length: sprocket and idler sit raised at its two ends, only the middle meets the ground
			local hi = run.top - 0.2
			local zf, zb = max(z1 + r * 0.6, -0.1 - r * 0.75), min(z0 - r * 0.6, -out.long + 0.1 + r * 0.75)
			circles[#circles + 1] = { front and zf or zb, hi, r * 0.75 }
			circles[#circles + 1] = { front and zb or zf, hi, r * 0.65 }
			add(front and "drive sprocket" or "idler", "dark", Bar({ s * (wValue / 2 - run.w + 0.05), hi, circles[n + 1][1] }, { s * (wValue / 2 - 0.05), hi, circles[n + 1][1] }, r * 0.75, 14))
			local belt = { { n = { s, 0, 0 }, h = wValue / 2 - 0.04 }, { n = { -s, 0, 0 }, h = -(wValue / 2 - run.w) } }
			for deg = 0, 345, 15 do
				local n, h = { 0, sin(rad(deg)), cos(rad(deg)) }, -1e9
				for _, c in ipairs(circles) do h = max(h, n[3] * c[1] + n[2] * c[2] + c[3] + 0.05) end
				belt[#belt + 1] = { n = n, h = h }
			end
			add("track", "rubber", belt)
		end
	end
	-- hatches over heads when armoured
	local function Hatch(planes, x, z)
		local y = TopOf(planes, x, z)
		if y then add("hatch", "dark", Bar({ x, y - 0.05, z }, { x, y + 0.05, z }, 0.25, 12)) end
		return y
	end
	for _, h in ipairs(out.heads) do
		local sh = out.ch.apart and h.s.points and (function() for _, x in ipairs(out.shells) do if x.slab == h.s then return x end end end)() or out.shells[1]
		if armoured and sh then Hatch(sh.g.planes, h.x, h.s.z + h.z) end
	end
	-- engine cooling grilles over the engine, wherever it went
	for _, s in ipairs(out.order) do
		if s.engine and s.z then
			local e, sh = s.engine, out.shells[1]
			for _, x in ipairs(out.shells) do if x.slab == s then sh = x end end
			for i = 0, max(0, floor(e[4] / 0.25) - 1) do
				local z = s.z + e[3] - e[4] / 2 + 0.12 + i * 0.25
				local y = TopOf(sh.g.planes, e[1], z)
				if y then add("grille", "dark", Box(e[1] - e[5] * 0.35, e[1] + e[5] * 0.35, y - 0.03, y + 0.03, z - 0.06, z + 0.06)) end
			end
		end
	end
	local gun = out.gun
	if out.turretOn then
		local t, pv = out.turret, out.pivot
		local face = pv[3] + 0.3
		for _, f in ipairs(Body(t)) do for _, p in ipairs(f.loop) do if abs(p[2] - pv[2]) < 0.25 and abs(p[1]) < gun.half * 1.5 then face = max(face, p[3]) end end end
		add("turret", "hull", t)
		add("turret ring", "dark", Bar({ 0, out.ring[1] - 0.06, out.ring[2] }, { 0, out.ring[1] + 0.05, out.ring[2] }, out.ring[3], 20))
		-- the mantlet covers the opening the gun swings through, wider than the gun by its cradle
		add("mantlet", "hull", Box(-gun.half * 1.6, gun.half * 1.6, pv[2] - gun.half * 1.3, pv[2] + gun.half * 1.3, pv[3], face + 0.12))
		add("barrel", "hull", Bar({ 0, pv[2], face + 0.1 }, { 0, pv[2], pv[3] + gun.long }, gun.tube, 12))
		for _, h in ipairs(out.inner) do Hatch(t, h.x, h.z) end
	elseif gun then
		-- no armour to turn: the weapon stands on a ring mount over the crew
		local h = out.heads[#out.heads]
		local sh = out.shells[1]
		for _, x in ipairs(out.shells) do if x.slab == h.s then sh = x end end
		local y = TopOf(sh.g.planes, h.x, h.s.z + h.z) or out.top
		add("ring mount", "dark", Bar({ h.x, y, h.s.z + h.z }, { h.x, y + 0.06, h.s.z + h.z }, 0.45, 16))
		add("post", "dark", Bar({ h.x, y, h.s.z + h.z }, { h.x, y + 0.45, h.s.z + h.z }, 0.04, 8))
		add("weapon", "dark", Box(h.x - 0.08, h.x + 0.08, y + 0.4, y + 0.55, h.s.z + h.z - gun.back, h.s.z + h.z + 0.2))
		add("barrel", "dark", Bar({ h.x, y + 0.48, h.s.z + h.z + 0.2 }, { h.x, y + 0.48, h.s.z + h.z + gun.long }, gun.tube, 8))
	end
end

-- 10. Try every way of arranging it; weight feeds back until it settles
local function Design(req, rng)
	local loads = not req.gun and { "none" } or req.gun < 0.075 and { "belt" } or { "bustle", "hull", "rear", "auto" }
	local engines = req.money >= 0.8 and { "diesel", "turbine" } or { "diesel" }
	local mass, length, best, why = req.guess, 6, nil, {}
	for round = 1, 2 do
		local found = {}
		for _, layout in ipairs({ "rear", "front", "beside" }) do for _, lie in ipairs({ 0, 1 }) do for _, load in ipairs(loads) do
			for _, eng in ipairs(engines) do for _, apart in ipairs({ false, true }) do for _, stow in ipairs(layout == "rear" and { 0 } or { 0, 0.8, 1.6 }) do
				local ch = { layout = layout, lie = lie, load = load, engine = eng, apart = apart, stow = stow }
				Pause()
				local o, no = Make(req, ch, mass, length)
				if o then found[#found + 1] = o else why[no or "?"] = (why[no or "?"] or 0) + 1 end
			end end end
		end end end
		if #found == 0 then return nil, why end
		table.sort(found, function(a, b) return a.score > b.score end)
		best = found[1]
		if round == 2 and rng then
			local near = {}
			for _, o in ipairs(found) do if o.score >= found[1].score - (req.spread or 4) then near[#near + 1] = o end end
			best = near[rng(#near)]
		end
		for _ = 1, 3 do
			local o = Make(req, best.ch, best.mass, best.long)
			if not o then break end
			best = o
		end
		mass, length = best.mass, best.long
	end
	Dress(best, req)
	return best
end

-- 0. A country's situation, which every requirement follows from: nothing here names a vehicle.
--   enemy:  pen (m of steel their best anti-tank gun pierces where they fight), rod (0..1 of it long rods), light (what
--           their machine guns and cannon pierce), armour (their tanks' front), artillery (0..1)
--   ground: soil (kPa), close (0..1 of fighting in towns and broken hills), hills (0..1), roads (0..1)
--   nation: wealth, industry (0..1), crews (0..1: how hard a lost crew is to replace), people (0..1: what a soldier costs),
--           many (0..1: how many it needs), width (m it may be, rail or roads), reach (km between refuels)
--   job:    "fight", "carry" (squad soldiers) or "goods" (tonnes)
local CALIBRES = { 0.0127, 0.03, 0.105, 0.12, 0.125, 0.14 }
-- A measured enemy vehicle, as the game's threat brief gives it ({front_mm, side_mm, top_mm, mass_t, gun_mm, pen_mm,
-- speed}), is an enemy like any other: its gun is what we must stop, its armour what our gun must pierce
local function Measured(v)
	local num = function(x, lo, hi) x = tonumber(x) or 0 return max(lo, min(hi, x)) end
	local gun, pen = num(v.gun_mm, 0, 200), num(v.pen_mm, 0, 2000) / 1000
	return { pen = pen, rod = gun >= 90 and 1 or 0, light = gun < 50 and pen or 0.03, armour = num(v.front_mm, 0, 2000) / 1000,
		artillery = 0.3, speed = num(v.speed, 0, 150) }
end

local function Needs(s)
	local e, g, n, job = s.enemy, s.ground, s.nation, s.job
	if e.front_mm or e.pen_mm then e = Measured(e) end
	local r = { name = s.name, fights = s.fights, seed = s.seed, spread = s.spread }
	-- armour: stop what the enemy fires where it is met, as far as the nation can pay for it; under 5 mm is not worth fitting
	local afford = min(1, n.wealth * 3)
	r.front = (job == "fight" and e.pen or job == "carry" and e.light * (1 + 3 * g.close) or e.light * g.close) * afford
	r.side = max(e.light, g.close * e.pen * 0.25) * afford * (job == "fight" and 1 or 0.5)
	if r.front < 0.005 then r.front, r.side = 0, 0 end
	r.top, r.rod = r.front > 0 and max(0.006, 0.03 * e.artillery * afford) or 0, e.rod
	-- the gun: a fighter pierces the enemy's tanks (a round pierces about four calibres, six with good industry);
	-- the others keep off soldiers and light vehicles
	local want = job == "fight" and e.armour / (4 + 2 * n.industry) or (job == "carry" and e.light > 0.02 and n.wealth > 0.5) and 0.03
		or (job == "carry" or g.close > 0.3) and 0.0127 or nil
	if want then for _, c in ipairs(CALIBRES) do if c >= want * 0.97 then r.gun = c break end end r.gun = r.gun or CALIBRES[#CALIBRES] end
	r.arc = r.gun and (job == "fight" and 30 + 120 * g.close or 360) or 0
	r.depression = floor(4 + 8 * g.hills)
	r.rounds = r.gun and (r.gun > 0.05 and 40 or r.gun > 0.02 and 900 or 600) or nil
	r.crew = job == "fight" and 3 or 2
	if job == "carry" then r.troops = s.squad elseif job == "goods" then r.cargo, r.load = s.tonnes * 2.4, s.tonnes end
	r.speed = floor(45 + 25 * (1 - g.close) + 35 * g.roads)
	-- to catch, or get away from, an enemy we have measured
	if e.speed then r.speed = max(r.speed, floor(e.speed * 1.1)) end
	r.range, r.soil, r.width = n.reach, g.soil, n.width
	r.money, r.people, r.gain = n.wealth, n.people, 1 + 0.9 * n.industry
	-- thick composite comes in flat blocks, so good industry makes each extra facet of a heavy front dear; casting, and
	-- welding thin plate, keep them cheap
	r.plate = 0.02 + 0.33 * n.industry * min(1, r.front / 0.3)
	-- a nation without big rolling mills and composite casts its turrets; hulls are welded everywhere
	r.cast = n.industry < 0.5
	r.guess = 6 + r.front * 80 + (r.gun or 0) * 100
	-- what the buyer pays for: weight when many must move by rail and road, a low outline when the enemy sees far,
	-- the crew when crews are scarce, and a way out away from the enemy for them
	r.worth = { mass = 0.2 + 0.6 * n.many + 0.4 * (1 - g.roads), size = 1 + 10 * (1 - g.close) * (r.front > 0 and 1 or 0.1) * (0.4 + 0.6 * n.many), life = 1 + 19 * n.crews }
	r.exit = 3 * n.crews
	return r
end

-- A design run in steps: step(budget, clock) resumes it until it finishes or the budget (seconds, on clock) runs out.
-- Returns done, then the vehicle (or nil and the reasons nothing passed).
local function Job(req, rng)
	if req.enemy then req = Needs(req) end
	local co = coroutine.create(function() return Design(req, rng) end)
	-- the longest recent slice (it fades, so one slow slice does not shrink every later step): a step starts another
	-- only if one that long still fits
	local slowest = 0
	return function(budget, clock)
		local t0 = clock()
		repeat
			local t1 = clock()
			local ok, o, w = coroutine.resume(co)
			if not ok then error(o, 0) end
			slowest = max(slowest * 0.9, clock() - t1)
			if coroutine.status(co) == "dead" then return true, o, w end
		until clock() - t0 + slowest >= budget
		return false
	end
end

local Core = { Design = Design, Needs = Needs, Measured = Measured, Job = Job, Body = Body, Area = Area, TopOf = TopOf, Dot = Dot }
if TW then TW.TankGen = Core end
return Core

