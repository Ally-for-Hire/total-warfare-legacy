-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Detail for aircraft (see sv_detail.lua): canopies and windows over the people, intakes and nozzles by the engines,
-- nacelles, pylons with stores under the wings, sensors, exhausts and probes.
TW = TW or {}
local Detail = TW.Detail or {}
TW.Detail = Detail

local abs, atan, deg, max, min, rad, tan = math.abs, math.atan, math.deg, math.max, math.min, math.rad, math.tan

-- A canopy over the seats from a0 to a1: a low fair body of glass standing on the roof, with its frames.
local function Canopy(kit, hull, z0, z1, wide, high)
	local zm = (z0 + z1) / 2
	local roof = min(kit.Roof(hull, z0), kit.Roof(hull, z1)) - 3
	local flat = { front = 28, back = 22 }
	local inner = TW.Views.Body("canopy", { { min = { x = -wide, y = roof, z = zm - (z1 - z0) * 0.22 }, max = { x = wide, y = roof + high, z = zm + (z1 - z0) * 0.18 } },
		{ min = { x = -wide * 0.5, y = roof, z = z0 }, max = { x = wide * 0.5, y = roof + 3, z = z1 } } },
		{ front = { { v = 0, f = 1 }, { v = 0.55, f = 0.86 }, { v = 0.85, f = 0.6 }, { v = 1, f = 0.28 } }, top = flat, bottom = { front = 90, back = 90 },
			plan = flat, tip = 3, tol = 1, fair = true })
	if not inner then return end
	inner.paint, inner.detail = "glass", true
	kit.concept.bodies[#kit.concept.bodies + 1] = inner
	for _, z in ipairs({ zm - (z1 - z0) * 0.22, zm + (z1 - z0) * 0.18 }) do kit.Box(-wide * 0.6, roof + high - 0.6, z - 0.8, wide * 0.6, roof + high + 0.8, z + 0.8, "paint") end
end

-- One store on its pylon: a finned round body.
local function Store(kit, x, y, z, long, r)
	kit.Box(x - 1, y - 6, z - long * 0.2, x + 1, y + 1, z + long * 0.2, "metal")
	local cy = y - 6 - r
	kit.Round("z", z - long / 2, z + long / 2, x, cy, r, "hatch", 8)
	kit.Round("z", z + long / 2, z + long / 2 + r * 1.2, x, cy, r * 0.55, "metal", 8)
	kit.Box(x - r * 2.2, cy - 0.4, z - long / 2, x + r * 2.2, cy + 0.4, z - long / 2 + r * 2.4, "metal")
	kit.Box(x - 0.4, cy - r * 2.2, z - long / 2, x + 0.4, cy + r * 2.2, z - long / 2 + r * 2.4, "metal")
end

-- Flaps and ailerons standing a shade proud along the trailing edge, wingtip lights, and a rail missile on a fighter.
local function Surfaces(kit, wing, rails)
	local function At(s)
		local x = wing.x + wing.panel * s
		local chord = wing.root + (wing.tip - wing.root) * s
		return x, chord, wing.lead - wing.panel * s * tan(rad(wing.sweep)) - chord, wing.y + wing.panel * s * tan(rad(wing.dihedral))
	end
	for _, side in ipairs({ -1, 1 }) do
		for _, span in ipairs({ { 0.06, 0.48 }, { 0.53, 0.92 } }) do
			local x0, c0, te0, y = At(span[1])
			local x1, c1, te1 = At(span[2])
			local body = TW.Loft.Surface("aileron", { root = c0 * 0.24, tip = c1 * 0.24, span = x1 - x0, thickness = 0.27, side = side,
				sweep = deg(atan((te0 + c0 * 0.24 - te1 - c1 * 0.24) / (x1 - x0))), dihedral = wing.dihedral, at = { x = side * x0, y = y, z = te0 + c0 * 0.235 } })
			body.paint, body.detail = "turret", true
			kit.concept.bodies[#kit.concept.bodies + 1] = body
		end
		local x, chord, te, y = At(1)
		local out = side * x
		kit.Box(out - 1, y - 1, te + chord * 0.8, out + 1, y + 1, te + chord * 0.95, side < 0 and "red" or "light")
		if rails then
			kit.Box(out, y - 1.6, te - 8, out + side * 3, y + 1.6, te + chord + 8, "metal")
			Store(kit, out + side * 5, y + 7, te + chord * 0.5, 100, 3.2)
		end
	end
end

-- An air intake: a duct standing off the fuselage side, open in front and fairing back into the body.
local function Intake(kit, side, x, y0, y1, z, long, wide)
	local flat = { top = 90, bottom = 90, side = 90 }
	local body = TW.Loft.Body("intake", { { min = { x = min(x, x + side * wide), y = y0, z = z - 14 }, max = { x = max(x, x + side * wide), y = y1, z = z } },
		{ min = { x = min(x, x + side * 2), y = y0 + 3, z = z - long }, max = { x = max(x, x + side * 2), y = y1 - 3, z = z - long + 4 } } },
		{ sides = 8, rings = 1, nose = flat, tail = { top = 20, bottom = 20, side = 12 } })
	body.paint, body.detail = "paint", true
	kit.concept.bodies[#kit.concept.bodies + 1] = body
	kit.Box(x + side * 1.5, y0 + 2.5, z - 1, x + side * (wide - 1.5), y1 - 2.5, z + 0.6, "dark")
	kit.Box(x + side * 0.5, y0 + 1, z - 1, x + side * (wide + 0.5), y0 + 2.5, z + 3, "metal")
end

local function Seats(kit)
	local z0, z1 = 1e9, -1e9
	for _, record in ipairs(kit.parts.crew or {}) do z0, z1 = min(z0, record.box.min.z), max(z1, record.box.max.z) end
	if z1 < z0 then
		local a, b = kit.Ends(kit.body)
		return b - (b - a) * 0.3, b - (b - a) * 0.2
	end
	return z0, z1
end

function Detail.Plane(kit)
	local concept, rand = kit.concept, kit.rand
	local hull, m, wing = kit.body, concept.mission, concept.support.wing
	local a, b = kit.Ends(hull)
	local c0, c1 = Seats(kit)
	local mid = (c0 + c1) / 2
	local _, _, half = TW.Views.At(hull, mid)
	if m.passengers then
		-- an airliner nose: windscreen band and a row of cabin windows
		local y = kit.Roof(hull, c1) - 12
		for _, side in ipairs({ -1, 1 }) do
			for i = 0, 2 do
				local z = c1 + 8 - i * 11
				local x = side * kit.Side(hull, y, z)
				kit.Box(x - side * 3, y - 3, z - 4.5, x + side * 0.7, y + 6, z + 4.5, "glass")
			end
			for z = a + (b - a) * 0.3, c0 - 30, 34 do
				local x = side * kit.Side(hull, y - 8, z)
				kit.Box(x - side * 2, y - 12, z - 5, x + side * 0.7, y - 2, z + 5, "glass")
			end
		end
	else
		Canopy(kit, hull, c0 - 8, c1 + 18, half * 0.5, 17)
	end
	local engines = concept.pick.count
	if m.passengers or m.name == "transport_aircraft" then
		-- nacelles under the wing with their propellers
		for _, share in ipairs({ 0.28, -0.28 }) do
			local x = (share > 0 and 1 or -1) * (wing.x + wing.panel * abs(share))
			local lead = wing.lead - wing.panel * abs(share) * tan(rad(wing.sweep))
			local y = wing.y - 9
			kit.Round("z", lead - 70, lead + 26, x, y, 17, "paint", 12)
			kit.Round("z", lead + 26, lead + 36, x, y, 8, "metal", 10)
			kit.Box(x - 66, y - 3.5, lead + 29, x + 66, y + 3.5, lead + 30.5, "blade")
			kit.Box(x - 3.5, y - 66, lead + 29, x + 3.5, y + 66, lead + 30.5, "blade")
		end
	else
		-- side intakes beside the engine and the nozzles at the tail
		local e = kit.parts.engine and kit.parts.engine[1].box
		local z = e and min(b - 40, e.max.z + 50) or (a + b) / 2
		local top, bottom = kit.Roof(hull, z), select(2, TW.Views.At(hull, z))
		local y0, y1 = bottom + (top - bottom) * 0.18, bottom + (top - bottom) * 0.68
		local podded = m.name == "attack_aircraft" and rand() < 0.5
		for _, side in ipairs({ -1, 1 }) do
			if podded then
				-- engines carried high on the rear shoulders, out of the way of ground fire from either side
				local pz = a + (b - a) * 0.3
				local top2, _, wide = TW.Views.At(hull, pz)
				local px, py = side * (wide + 17), top2 - 4
				kit.Round("z", pz - 42, pz + 38, px, py, 13, "paint", 14)
				kit.Round("z", pz + 38, pz + 42, px, py, 14, "metal", 14)
				kit.Round("z", pz + 42, pz + 43, px, py, 10.5, "dark", 14)
				kit.Round("z", pz - 56, pz - 42, px, py, 9, "metal", 12)
				kit.Box(side * (wide - 3), py - 2, pz - 24, px - side * 10, py + 2, pz + 18, "paint")
			else
				Intake(kit, side, side * (kit.Side(hull, (y0 + y1) / 2, z) - 4), y0, y1, z, 110, 17)
			end
		end
		local _, floorY = TW.Views.At(hull, a)
		local tail = (kit.Roof(hull, a) + floorY) / 2
		local r = max(7, min(15, (kit.Roof(hull, a) - floorY) * 0.55))
		for i = 1, min(2, engines) do
			local x = engines > 1 and (i == 1 and -r or r) or 0
			kit.Round("z", a - 14, a + 3, x, tail, r, "metal", 12)
			kit.Round("z", a - 14.4, a - 14, x, tail, r * 0.75, "dark", 12)
		end
		kit.Round("z", b, b + 26, 0, (kit.Roof(hull, b) + select(2, TW.Views.At(hull, b))) / 2, 0.7, "metal", 5)
	end
	for _, body in ipairs(concept.support.bodies) do
		if body.name == "leg" then
			local p = body.faces[1].corners[1]
			local top2, bottom2 = p.y, p.y
			local x2, z2 = p.x, p.z
			for _, face in ipairs(body.faces) do
				for _, c in ipairs(face.corners) do top2, bottom2, x2, z2 = max(top2, c.y), min(bottom2, c.y), max(x2, c.x), max(z2, c.z) end
			end
			kit.Box(x2 + 3, bottom2 + (top2 - bottom2) * 0.35, z2 - 11, x2 + 4, top2, z2 + 8, "paint")
		end
	end
	Surfaces(kit, wing, m.name == "fighter")
	-- stores on pylons under both wings
	local count = math.floor((m.stores or 0) / 2)
	for i = 1, count do
		local share = i / (count + 1)
		local x = wing.x + wing.panel * share * 0.85
		local lead = wing.lead - wing.panel * share * 0.85 * tan(rad(wing.sweep))
		local y = wing.y + x * tan(rad(wing.dihedral)) * 0.8 - 2
		local big = (i == 1 and rand() < 0.6)
		for _, side in ipairs({ -1, 1 }) do Store(kit, side * x, y, lead - 22, big and 96 or 70, big and 8 or 4) end
	end
	kit.Box(-0.8, kit.Roof(hull, mid - 70) - 1, mid - 80, 0.8, kit.Roof(hull, mid - 70) + 10, mid - 66, "metal")
end

function Detail.Helicopter(kit)
	local concept, rand = kit.concept, kit.rand
	local hull, m = kit.body, concept.mission
	local a, b = kit.Ends(hull)
	local c0, c1 = Seats(kit)
	local _, _, half = TW.Views.At(hull, (c0 + c1) / 2)
	if m.passengers then
		local y = kit.Roof(hull, c1) - 8
		for _, side in ipairs({ -1, 1 }) do
			for i = 0, 1 do
				local z = c1 + 4 - i * 16
				local x = side * kit.Side(hull, y - 8, z)
				kit.Box(x - side * 5, y - 18, z - 7, x + side * 0.8, y, z + 7, "glass")
			end
			-- the sliding cabin door and its windows
			local z = c0 - 60
			local x = side * kit.Side(hull, y - 18, z)
			kit.Box(x - side * 2, y - 44, z - 26, x + side * 0.8, y - 4, z + 26, "hatch")
			for i = -1, 1 do kit.Box(x + side * 0.8, y - 18, z + i * 15 - 5, x + side * 1.3, y - 8, z + i * 15 + 5, "glass") end
		end
	else
		local seats = {}
		for _, record in ipairs(kit.parts.crew or {}) do seats[#seats + 1] = record.box end
		table.sort(seats, function(p, q) return p.min.z < q.min.z end)
		if #seats == 2 and seats[2].min.z > seats[1].max.z - 8 then
			-- one seat behind the other: the pilot sits higher and looks over the gunner
			Canopy(kit, hull, seats[1].min.z - 6, seats[1].max.z + 2, half * 0.5, 22)
			Canopy(kit, hull, seats[2].min.z - 2, seats[2].max.z + 12, half * 0.42, 15)
		else
			Canopy(kit, hull, c0 - 2, c1 + 8, half * 0.5, 18)
		end
		-- the nose sensor ball
		local _, belly = TW.Views.At(hull, b - 6)
		kit.Round("y", belly - 4, belly + 6, 0, b - 4, 7, "metal", 10)
		kit.Round("z", b + 2.6, b + 3.6, 0, belly + 1, 3, "glass", 8)
	end
	-- engine pods with intakes and exhausts on the roof shoulders
	local e = kit.parts.engine and kit.parts.engine[1].box
	local z = e and (e.min.z + e.max.z) / 2 or (a + b) / 2
	local top = kit.Roof(hull, z)
	local _, _, wide = TW.Views.At(hull, z)
	for _, side in ipairs({ -1, 1 }) do
		local x = side * wide * 0.55
		kit.Round("z", z - 28, z + 22, x, top - 3, 9, "paint", 10)
		kit.Round("z", z + 22, z + 24, x, top - 3, 6.5, "dark", 10)
		kit.Round("z", z - 38, z - 28, x + side * 2, top - 2, 5.5, "metal", 8)
	end
	-- the rotor head
	local hubY = concept.support.hubY
	kit.Round("y", hubY - 3, hubY + 5, 0, concept.support.mastZ, 8, "metal", 10)
	if m.stores then
		local y = kit.Roof(hull, z - 20) * 0.45
		for _, side in ipairs({ -1, 1 }) do
			local x = side * kit.Side(hull, y, z - 20)
			kit.Box(x - side * 2, y - 2, z - 36, x + side * 42, y + 1, z - 8, "paint")
			Store(kit, x + side * 22, y - 1, z - 18, 56, 7)
			Store(kit, x + side * 38, y - 1, z - 18, 46, 3.5)
		end
	end
	kit.Antenna(kit, 0, kit.Roof(hull, a + 30), a + 30)
	if rand() < 0.5 then kit.Box(-0.8, kit.Roof(hull, c0) - 1, c0 - 40, 0.8, kit.Roof(hull, c0) + 12, c0 - 26, "metal") end
end
