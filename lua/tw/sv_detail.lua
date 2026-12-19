-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Detail: the fittings a finished vehicle wears (hatches, optics, grilles, guards, skirts, stowage, antennas), placed on
-- the surfaces the three views drew and next to the parts they serve, so each sits where it has a job. Cosmetic bodies
-- only (body.detail = true): they weigh and armour nothing. Pure Lua. Frame as sv_form.lua, inches.
TW = TW or {}
local Detail = TW.Detail or {}
TW.Detail = Detail

local abs, cos, floor, max, min, pi, sin = math.abs, math.cos, math.floor, math.max, math.min, math.pi, math.sin

-- The tools every kind shares, bound to one concept.
local function Kit(concept, rand)
	local kit = { concept = concept, rand = rand }
	local function Add(body, paint)
		if not body then return end
		body.paint, body.detail = paint, true
		concept.bodies[#concept.bodies + 1] = body
		return body
	end
	function kit.Box(x0, y0, z0, x1, y1, z1, paint)
		return Add(TW.Plates.Convex("fit", {}, { x0 = min(x0, x1), x1 = max(x0, x1), y0 = min(y0, y1), y1 = max(y0, y1),
			z0 = min(z0, z1), z1 = max(z0, z1) }), paint or "hatch")
	end
	-- a round thing: axis "x", "y" or "z", from a to b along it, centred on (p, q) in the other two (in xyz order)
	function kit.Round(axis, a, b, p, q, r, paint, sides)
		local planes = {}
		for i = 0, (sides or 8) - 1 do
			local angle = 2 * pi * (i + 0.5) / (sides or 8)
			local u, v = cos(angle), sin(angle)
			local n = axis == "x" and { x = 0, y = u, z = v } or axis == "y" and { x = u, y = 0, z = v } or { x = u, y = v, z = 0 }
			planes[#planes + 1] = { n = n, d = u * p + v * q + r }
		end
		local box = axis == "x" and { x0 = a, x1 = b, y0 = p - r, y1 = p + r, z0 = q - r, z1 = q + r }
			or axis == "y" and { x0 = p - r, x1 = p + r, y0 = a, y1 = b, z0 = q - r, z1 = q + r }
			or { x0 = p - r, x1 = p + r, y0 = q - r, y1 = q + r, z0 = a, z1 = b }
		return Add(TW.Plates.Convex("fit", planes, box), paint or "hatch")
	end
	for _, shell in ipairs(concept.shells) do kit[shell.name] = shell.outer end
	kit.body = kit.hull or kit.cab or concept.shells[1].outer
	function kit.Roof(body, z)
		local top = TW.Views.At(body, z)
		return top
	end
	function kit.Side(body, y, z) return TW.Views.Side(body, y, z) end
	function kit.Ends(body) return body.stations[1].z, body.stations[#body.stations].z end
	kit.parts = {}
	for _, record in ipairs(concept.placed) do
		local list = kit.parts[record.item.role and "crew" or record.item.name:gsub("%d+$", "")] or {}
		kit.parts[record.item.role and "crew" or record.item.name:gsub("%d+$", "")] = list
		list[#list + 1] = record
	end
	return kit
end

-- A hatch ring with its lid and vision blocks, on a roof.
local function Hatch(kit, x, z, y, cupola)
	local r = cupola and 11 or 9.5
	kit.Round("y", y - 1, y + (cupola and 4.5 or 1.6), x, z, r, "hatch", 10)
	kit.Round("y", y, y + (cupola and 6 or 2.6), x, z, r * 0.72, "paint", 10)
	kit.Box(x - 3, y + 2.6, z - r * 0.5, x + 3, y + 3.6, z - r * 0.3, "metal")
	for i = -1, 1 do
		local bx, bz = x + i * r * 0.75, z + r * (i == 0 and 1.05 or 0.75)
		kit.Box(bx - 2.2, y, bz - 1.4, bx + 2.2, y + (cupola and 5 or 3.2), bz + 1.4, "hatch")
		kit.Box(bx - 1.7, y + (cupola and 2.6 or 1.2), bz + 1.4, bx + 1.7, y + (cupola and 4.4 or 2.8), bz + 1.7, "glass")
	end
end

local function Antenna(kit, x, y, z)
	kit.Round("y", y - 1, y + 4, x, z, 2, "metal", 6)
	kit.Round("y", y + 4, y + 40 + kit.rand() * 30, x, z, 0.45, "metal", 4)
end

local function Turret(kit)
	local turret = kit.turret
	if not turret then return end
	local m, rand = kit.concept.mission, kit.rand
	local z0, z1 = kit.Ends(turret)
	local long = z1 - z0
	local middle = (z0 + z1) / 2
	local _, _, half = TW.Views.At(turret, middle)
	local shift = 0
	for _, face in ipairs(turret.faces) do
		for _, p in ipairs(face.corners) do shift = shift + p.x / (#face.corners * #turret.faces) end
	end
	local function X(x) return x + shift end
	-- the ring it turns on, filling down to the lowest roof under it
	local floorY, lowest = select(2, TW.Views.At(turret, middle)), 1e9
	for i = -2, 2 do
		local z = middle + i * long * 0.16
		lowest = min(lowest, kit.Roof(kit.body, z))
	end
	if floorY > lowest - 1 then kit.Round("y", lowest - 3, floorY + 2, shift, middle, min(half * 0.85, long * 0.42), "hatch", 16) end
	local small = long < 40
	local side = rand() < 0.5 and -1 or 1
	if not small then
		for index, record in ipairs(kit.parts.crew or {}) do
			if record.turret then
				local z = max(z0 + 11, min(z1 - 14, (record.box.min.z + record.box.max.z) / 2))
				Hatch(kit, X((index % 2 == 0 and 1 or -1) * half * 0.42), z, kit.Roof(turret, z), record.item.role == "Commander")
			end
		end
	end
	-- the gunner's sight, armoured box with a window, and the commander's independent one on a post
	local zs = z1 - long * 0.28
	local y = kit.Roof(turret, zs)
	local sx = X(side * half * 0.5)
	kit.Box(sx - 5, y, zs - 6, sx + 5, y + 7, zs + 6, "hatch")
	kit.Box(sx - 3.6, y + 2, zs + 6, sx + 3.6, y + 5.8, zs + 6.5, "glass")
	if m.protect.front >= 40 or m.medium ~= "land" then
		local zc = z0 + long * 0.45
		local top = kit.Roof(turret, zc)
		local cx = X(-side * half * 0.4)
		kit.Round("y", top, top + 6, cx, zc, 2.6, "metal")
		kit.Box(cx - 4, top + 6, zc - 4, cx + 4, top + 13, zc + 4, "hatch")
		kit.Box(cx - 2.8, top + 7.6, zc + 4, cx + 2.8, top + 11.6, zc + 4.4, "glass")
	end
	-- smoke dischargers on each cheek
	local zd = z1 - long * 0.2
	local yd = kit.Roof(turret, zd) - 6
	for _, s in ipairs({ -1, 1 }) do
		local edge = X(s * kit.Side(turret, yd, zd))
		for i = 0, 3 do
			local zi = zd - i * 4.6
			kit.Round("z", zi - 2, zi + 5, edge + s * 2.2, yd + i * 0.3, 1.9, "metal", 6)
		end
		kit.Box(edge - s * 1, yd - 3, zd - 18, edge + s * 1.4, yd - 2, zd + 6, "metal")
	end
	-- the bustle basket and what crews keep in it, and the antennas
	if not small and m.medium == "land" then
		local back = z0 - 11
		local top = kit.Roof(turret, z0 + 4)
		local low = top - 14
		local w = half * 0.8
		for _, h in ipairs({ low, top - 5 }) do
			kit.Box(X(-w), h, back, X(w), h + 1, back + 1, "metal")
			kit.Box(X(-w), h, back, X(-w + 1), h + 1, z0 + 2, "metal")
			kit.Box(X(w - 1), h, back, X(w), h + 1, z0 + 2, "metal")
		end
		for i = 0, 5 do
			local x = -w + i * (2 * w - 1) / 5
			kit.Box(X(x), low, back, X(x + 1), top - 4, back + 1, "metal")
		end
		local x = -w + 3
		while x < w - 12 do
			local wide = 8 + rand() * 10
			kit.Box(X(x), low + 1, back + 2, X(min(w - 2, x + wide)), low + 6 + rand() * 6, z0, rand() < 0.5 and "canvas" or "hatch")
			x = x + wide + 2
		end
		Antenna(kit, X(half * 0.6), kit.Roof(turret, z0 + 7), z0 + 7)
		if rand() < 0.7 then Antenna(kit, X(-half * 0.6), kit.Roof(turret, z0 + 7), z0 + 7) end
	end
end

-- Grilles over the engine, exhausts beside it, hatches over the hull crew, lights on the nose.
local function Deck(kit)
	local hull, rand, m = kit.body, kit.rand, kit.concept.mission
	local z0, z1 = kit.Ends(hull)
	local turretZ0, turretZ1 = 1e9, -1e9
	if kit.turret then turretZ0, turretZ1 = kit.Ends(kit.turret) end
	for _, record in ipairs(kit.parts.engine or {}) do
		local b = record.box
		local from, to = max(z0 + 4, b.min.z), min(z1 - 8, b.max.z)
		local zm = (from + to) / 2
		local _, _, half = TW.Views.At(hull, zm)
		local w = half * 0.55
		for z = from, to - 4, 6 do
			local y = max(kit.Roof(hull, z), kit.Roof(hull, z + 3))
			if z + 3 < turretZ0 or z > turretZ1 then kit.Box(-w, y - 0.5, z, w, y + 0.9, z + 3, "metal") end
		end
		-- exhaust on the side nearer the engine
		local s = b.min.x + b.max.x >= 0 and 1 or -1
		local y = kit.Roof(hull, zm) - 12
		local x = s * kit.Side(hull, y, zm)
		kit.Box(x - s * 1, y - 5, zm - 11, x + s * 4, y + 5, zm + 11, "hatch")
		for i = -2, 2 do kit.Box(x + s * 4, y - 3.5, zm + i * 4 - 1, x + s * 4.5, y + 3.5, zm + i * 4 + 1, "metal") end
	end
	for _, record in ipairs(kit.parts.crew or {}) do
		if not record.turret then
			local z = max(z0 + 10, min(z1 - 12, (record.box.min.z + record.box.max.z) / 2))
			local x = (record.box.min.x + record.box.max.x) / 2
			if z + 10 < turretZ0 or z - 10 > turretZ1 then Hatch(kit, x, z, kit.Roof(hull, z), false) end
		end
	end
	if kit.parts.troops then
		for i = -1, 1, 2 do
			local b = kit.parts.troops[1].box
			local z = b.min.z + (b.max.z - b.min.z) * (i < 0 and 0.28 or 0.7)
			if z + 12 < turretZ0 or z - 12 > turretZ1 then
				local y = kit.Roof(hull, z)
				kit.Box(i * 4, y - 0.5, z - 12, i * 22, y + 1.4, z + 12, "hatch")
				kit.Box(i * 11, y + 1.4, z - 2, i * 15, y + 2.4, z + 2, "metal")
			end
		end
		-- the rear door with its frame, hinges and window
		local y = kit.Roof(hull, z0 + 2)
		kit.Box(-17, 3, z0 - 1.5, 17, y - 5, z0, "hatch")
		kit.Box(-4, y - 15, z0 - 2, 4, y - 10, z0 - 1.5, "glass")
		for _, h in ipairs({ 8, y - 12 }) do kit.Box(-20, h, z0 - 2.2, -15, h + 3, z0 - 1.5, "metal") end
	end
	-- headlights in guards, tow eyes and a spare run of track on the nose
	local zl = z1 - 5
	local yl = kit.Roof(hull, zl)
	local _, _, half = TW.Views.At(hull, zl)
	for _, s in ipairs({ -1, 1 }) do
		local x = s * half * 0.68
		kit.Round("z", zl - 2, zl + 2.5, x, yl + 2.6, 2.8, "metal")
		kit.Round("z", zl + 2.5, zl + 3, x, yl + 2.6, 2.1, "light")
		kit.Box(x - 4.5, yl + 5.8, zl - 3, x + 4.5, yl + 6.4, zl + 4, "metal")
		kit.Box(s * half * 0.4, yl - 9, z1 - 1, s * half * 0.4 + 3, yl - 5, z1 + 3, "metal")
		kit.Box(s * half * 0.4, yl - 9, z0 - 3, s * half * 0.4 + 3, yl - 5, z0 + 1, "metal")
		kit.Box(s * half * 0.9, kit.Roof(hull, z0 + 3) - 8, z0 - 1.5, s * half * 0.78, kit.Roof(hull, z0 + 3) - 5, z0, "red")
	end
	if m.drive == "tracks" and rand() < 0.6 then
		for i = -3, 2 do
			local x = i * 6.2
			kit.Box(x, yl - 15, z1 - 0.5, x + 5.4, yl - 9, z1 + 1.8, "metal")
		end
	end
	if not kit.turret then Antenna(kit, half * 0.6, kit.Roof(hull, z0 + 8), z0 + 8) end
end

--- Dresses a solved concept in the fittings of its kind. rand = a 0..1 source.
function Detail.Dress(concept, rand)
	if not (concept.shells[1] and concept.shells[1].outer.stations) then return end
	local kit = Kit(concept, rand)
	kit.Hatch, kit.Antenna = Hatch, Antenna
	local m = concept.mission
	if m.medium == "land" and m.name ~= "truck" then
		Deck(kit)
		Turret(kit)
		Detail.Gear(kit)
	elseif m.name == "truck" then Detail.Truck(kit)
	elseif m.medium == "water" then
		Turret(kit)
		Detail.Boat(kit)
	elseif m.flight == "rotor" then Detail.Helicopter(kit)
	else Detail.Plane(kit) end
end
