-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Concept form: which surface angles a body may have, which body covers which part, and what its skin weighs.
-- Second stage of TW.Concept (sv_concept.lua).
TW = TW or {}
local Concept = TW.Concept or {}
TW.Concept = Concept

local max, min = math.max, math.min

local STEEL_KG_PER_IN3, ALLOY_KG_PER_IN3 = 0.1286, 0.0443

-- Length over width each kind wants: water and air resist less when slender, land steers badly when long.
local FINENESS = { truck = { 2.2, 3.4 }, fighter = { 5, 8 }, attack_aircraft = { 5.5, 9 }, transport_aircraft = { 6, 10 },
	attack_helicopter = { 4, 8 }, transport_helicopter = { 3.2, 6 }, patrol_boat = { 3.4, 5 } }

local KEEL = 15 -- how far a V floor's keel reaches under the flat one, in inches

local function Between(rand, a, b) return a + rand() * (b - a) end

-- How the surfaces may lean, from what the body must do. Armour leans where it pays; air wants it thin and smooth.
local function Shapes(m, rand)
	local p = m.protect
	local need = { front = p.front, side = p.side, rear = p.rear, top = p.top, belly = p.belly }
	if m.medium == "air" then
		local heli = m.flight == "rotor"
		local nose = heli and Between(rand, 30, 46) or Between(rand, 16, 28)
		local hull = { sides = 16, rings = 4, tip = heli and 14 or 7, need = need,
			nose = { top = nose, bottom = nose * 0.8, side = nose * 0.8 },
			tail = { top = heli and 28 or 13, bottom = heli and 34 or Between(rand, 11, 18), side = heli and 20 or 11 } }
		return hull, hull, ALLOY_KG_PER_IN3
	end
	if m.medium == "water" then
		return { sides = 8, rings = 3, tip = 12, need = need, nose = { top = 90, bottom = Between(rand, 24, 36), side = Between(rand, 14, 22) },
			tail = { top = 90, bottom = 62, side = 80 } }, { sides = 8, rings = 1, need = need, nose = { top = 50, bottom = 90, side = 60 },
			tail = { top = 80, bottom = 90, side = 80 } }, ALLOY_KG_PER_IN3
	end
	local armoured = p.front >= 12
	local glacis = armoured and max(16, 44 - p.front / 14) + Between(rand, -4, 8) or Between(rand, 40, 70)
	local pike = armoured and rand() < 0.18 -- a pointed prow against the usual flat glacis
	local hull = { sides = 8, rings = 1, need = need, tip = Between(rand, 8, 18), corners = false,
		lean = armoured and rand() < 0.75 and Between(rand, 12, 38) or nil,
		nose = { top = glacis, bottom = Between(rand, 34, 52), side = pike and Between(rand, 52, 70) or 90 },
		tail = { top = Between(rand, 70, 90), bottom = Between(rand, 45, 70), side = 90 } }
	local round = rand() < 0.3 -- cast or rounded turrets against welded flat ones
	local cheek = Between(rand, 25, 55)
	local turret = { sides = round and 14 or 8, rings = round and 3 or 1, need = need, tip = 10,
		corners = round or rand() < 0.5, lean = not round and rand() < 0.7 and Between(rand, 10, 34) or nil,
		nose = { top = Between(rand, 22, 50), bottom = Between(rand, 40, 70), side = cheek },
		tail = { top = Between(rand, 55, 85), bottom = Between(rand, 40, 75), side = Between(rand, 50, 80) } }
	return hull, turret, STEEL_KG_PER_IN3
end

-- The front view of each kind of body: width shares from belly to roof, drawn per vehicle.
local function Section(kind, m, rand, split, tub, shape)
	if kind == "hull" and split then
		local lean = shape.lean and math.tan(math.rad(shape.lean)) or 0
		local knee = Between(rand, 0.15, 0.6)
		local floor = { y = -99, f = tub * Between(rand, 0.75, 0.92) }
		if m.floor == "v" then floor = { y = -KEEL, f = tub * 0.22 } end
		return { floor, { y = -1.5, f = tub }, { y = split, f = tub }, { y = split + 1, f = 1 },
			{ v = knee, f = 1 }, { v = 1, f = max(tub + 0.03, 1 - lean * 0.5 * (1 - knee)) } }
	end
	if kind == "round" then
		local n, out = m.medium == "air" and Between(rand, 1.7, 3.6) or Between(rand, 2, 2.8), {}
		for _, v in ipairs({ 0, 0.07, 0.2, 0.36, 0.52, 0.68, 0.82, 0.93, 1 }) do
			out[#out + 1] = { v = v, f = max(0.3, (1 - math.abs(2 * v - 1) ^ n) ^ (1 / n)) }
		end
		return out
	end
	if kind == "boat" then
		return { { v = 0, f = 0.12 }, { v = Between(rand, 0.18, 0.34), f = Between(rand, 0.72, 0.86) }, { v = 0.45, f = 0.94 }, { v = 1, f = 1 } }
	end
	if kind == "turret" then
		local waist = Between(rand, 0.15, 0.5)
		return { { v = 0, f = Between(rand, 0.78, 0.96) }, { v = waist, f = 1 }, { v = Between(rand, 0.75, 0.9), f = Between(rand, 0.86, 0.99) },
			{ v = 1, f = Between(rand, 0.68, 0.88) } }
	end
	return { { v = 0, f = 0.93 }, { v = 0.1, f = 1 }, { v = Between(rand, 0.5, 0.75), f = 1 }, { v = 1, f = Between(rand, 0.8, 0.94) } }
end

-- The three views of one body, from the same allowed angles the shape carries (see Shapes).
local function View(m, rand, name, shape, split, tub)
	local kind = name == "turret" and (shape.rings > 1 and "round" or "turret") or m.medium == "air" and "round" or m.medium == "water" and "boat"
		or name == "load" and m.soft == "tank" and "round" or m.name ~= "truck" and "hull" or "box"
	if kind == "hull" and not split then kind = "turret" end
	local nose, tail = shape.nose, shape.tail
	local view = { front = Section(kind, m, rand, split, tub, shape), base = split, need = shape.need, tip = shape.tip,
		tol = m.medium == "air" and 1.5 or Between(rand, 2.5, 7),
		top = { front = nose.top, back = tail.top }, bottom = { front = nose.bottom, back = tail.bottom },
		plan = { front = nose.side, back = tail.side }, fair = m.medium ~= "land" }
	if kind == "round" then view.over, view.under = 0.1, 0.1 end
	if kind == "boat" then view.under = 0.3 end
	if kind == "hull" then view.under = 0.07 end
	if kind == "box" then view.over = 0.08 end
	if m.medium == "land" and name == "hull" then
		view.tipWide = 20
		view.fairPlan = true -- seen from above an armoured hull is a few straight plates, not a jog round every part
		-- a plan view may pinch toward the stern or the bow even where the plates are flat
		if m.name ~= "truck" then view.plan = { front = nose.side < 82 and nose.side or Between(rand, 55, 90), back = Between(rand, 60, 90) } end
	end
	return view
end

local function Grown(box, by)
	return { min = { x = box.min.x - by, y = box.min.y - by, z = box.min.z - by }, max = { x = box.max.x + by, y = box.max.y + by, z = box.max.z + by } }
end

local function Shifted(box, dy, dz, dx)
	dx = dx or 0
	return { min = { x = box.min.x + dx, y = box.min.y + dy, z = box.min.z + dz }, max = { x = box.max.x + dx, y = box.max.y + dy, z = box.max.z + dz } }
end

-- Which body each hull item is covered by: one hull, except a soft vehicle's separate cab, hood and load.
local function Groups(m, placed)
	local groups, order = {}, {}
	for _, record in ipairs(placed) do
		local name = "hull"
		if m.name == "truck" then
			if record.item.role then name = "cab" elseif record.item.name == "cargo" then name = "load" else name = "frame" end
		end
		if not groups[name] then groups[name], order[#order + 1] = {}, name end
		groups[name][#groups[name] + 1] = Grown(record.box, 1.5)
	end
	return groups, order
end

-- What the requirements add to the parts before shaping. A slender kind is drawn out to its fineness (the room is
-- buoyancy or fairing). An armoured ground hull reaches out over its running gear above wheel height, as sponsons; the
-- lower hull stays between the tracks. Returns the measure of what the running gear hangs from, or nil for the whole.
local function Bodies(m, bounds, groups, order, fineness, lean, whole)
	local half, z0, z1 = bounds.half + 1.5, bounds.z0, bounds.z1
	if m.medium ~= "land" and groups.hull then
		local want = max(fineness * 2 * half, (m.length or 0) * 39.37)
		local short = want - (z1 - z0)
		if m.medium == "water" then
			local beam = max(half, want / 8.4) -- a planing hull runs about four beams long
			groups.hull[#groups.hull + 1] = { min = { x = -beam, y = bounds.y1 * 0.2, z = z0 }, max = { x = beam, y = bounds.y1 * 0.6, z = z1 } }
		end
		if short > 0 and m.medium == "air" then
			-- a fuselage closes in a curve, not a cone: slices of an ellipse carry the lines out to nose and tail
			local yc, high = bounds.y1 * 0.42, bounds.y1 * 0.42
			for _, tip in ipairs({ { z1, short * 0.55 }, { z0, -short * 0.45 } }) do
				for _, t in ipairs({ 0.35, 0.65, 0.88, 1 }) do
					local share = max(0.12, math.sqrt(1 - t * t))
					local z = tip[1] + tip[2] * t
					local lift = (m.passengers and m.flight == "wing" and tip[2] < 0) and high * 0.9 * t * t or 0
					groups.hull[#groups.hull + 1] = { min = { x = -half * share, y = yc + lift - high * share, z = z - 1 }, max = { x = half * share, y = yc + lift + high * share, z = z + 1 } }
				end
			end
		elseif short > 0 then
			-- a boat ends in a flat stern, so all of its extra length is bow
			local aft = m.medium == "water" and 0 or 0.45
			groups.hull[#groups.hull + 1] = { min = { x = -half * 0.3, y = bounds.y1 * 0.3, z = z0 - short * aft },
				max = { x = half * 0.3, y = bounds.y1 * 0.55, z = z1 + short * (1 - aft) } }
		end
		return nil
	end
	if m.medium ~= "land" or m.name == "truck" or not groups.hull then return nil end
	-- a trench is crossed by length: the running gear needs a hull about 2.6 times as long as the gap
	local more = (m.trench or 0) * 2.6 * 39.37 - (z1 - z0) - 20
	if more > 0 then
		z0, z1 = z0 - more * 0.6, z1 + more * 0.4
		groups.hull[#groups.hull + 1] = { min = { x = -half * 0.7, y = 4, z = z0 }, max = { x = half * 0.7, y = max(24, bounds.y1 * 0.6), z = z1 } }
	end
	local split, out = m.drive == "tracks" and 17 or 26, m.drive == "tracks" and 17 or 11
	local low = -1.5
	if m.floor == "v" and bounds.y1 >= split + 10 then
		-- the keel the blast splits on; the gear hangs below it, which is standoff as well
		low = -KEEL
		groups.hull[#groups.hull + 1] = { min = { x = -half * 0.15, y = low, z = z0 + (z1 - z0) * 0.15 }, max = { x = half * 0.15, y = low + 2, z = z1 - (z1 - z0) * 0.2 } }
	end
	if bounds.y1 < split + 10 then return nil end -- too low to split: one body
	if whole then
		-- three views draw the sponsons in the front section: one body, told where the tub ends
		groups.hull[#groups.hull + 1] = { min = { x = -(half + out), y = split + 1, z = z0 }, max = { x = half + out, y = split + 6, z = z1 } }
		return { width = 2 * half, y0 = low, y1 = bounds.y1, z0 = z0, z1 = z1, length = z1 - z0, height = bounds.y1 - low }, split, half / (half + out)
	end
	local lower, upper = {}, {}
	for _, box in ipairs(groups.hull) do
		if box.min.y < split then
			lower[#lower + 1] = { min = box.min, max = { x = box.max.x, y = min(box.max.y, split), z = box.max.z } }
		end
		if box.max.y > split then
			upper[#upper + 1] = { min = { x = box.min.x, y = max(box.min.y, split), z = box.min.z }, max = box.max }
		end
	end
	if #lower == 0 or #upper == 0 then return nil end
	-- the sponsons narrow upward as far as the side plates lean, and their roof stops short of the nose
	local top, wide = bounds.y1 - 3, half + out
	local knee = split + (top - split) * 0.3
	local narrow = max(half, wide - (top - knee) * math.tan(math.rad(lean or 0)))
	upper[#upper + 1] = { min = { x = -wide, y = split, z = z0 }, max = { x = wide, y = knee, z = z1 } }
	upper[#upper + 1] = { min = { x = -narrow, y = knee, z = z0 }, max = { x = narrow, y = top, z = z1 - (z1 - z0) * 0.12 } }
	groups.hull, groups.sponsons = lower, upper
	order[#order + 1] = "sponsons"
	return { width = 2 * half, y0 = -1.5, y1 = bounds.y1, z0 = z0, z1 = z1, length = z1 - z0, height = bounds.y1 + 1.5 }
end

-- The mass of a closed shell: each face's area times its plate (never under a 2 mm skin).
local function ShellKg(body, density)
	local kg, x, y, z = 0, 0, 0, 0
	for _, face in ipairs(body.faces) do
		local m = face.area * max(face.need or 0, 2 / 25.4) * density
		local cx, cy, cz = 0, 0, 0
		for _, p in ipairs(face.corners) do cx, cy, cz = cx + p.x / #face.corners, cy + p.y / #face.corners, cz + p.z / #face.corners end
		kg, x, y, z = kg + m, x + m * cx, y + m * cy, z + m * cz
	end
	return kg, { x = x / kg, y = y / kg, z = z / kg }
end

-- A round tube along z.
local function Tube(bodies, x, y, z0, z1, r, paint)
	local planes = {}
	for i = 0, 9 do
		local a = math.pi * i / 5
		local n = { x = math.cos(a), y = math.sin(a), z = 0 }
		planes[#planes + 1] = { n = n, d = n.x * x + n.y * y + r }
	end
	local body = TW.Plates.Convex("barrel", planes, { x0 = x - r, x1 = x + r, y0 = y - r, y1 = y + r, z0 = z0, z1 = z1 })
	body.paint = paint or "gun"
	bodies[#bodies + 1] = body
end

local function Barrels(bodies, m, gun, placed, dy, dz, dx)
	for _, record in ipairs(placed) do
		if record.item.name == "gun" then
			local b = record.box
			local x, y, z = (b.min.x + b.max.x) / 2 + (dx or 0), (b.min.y + b.max.y) / 2 + dy, b.max.z + dz
			-- round, with a thicker sleeve at the root and a muzzle ring
			Tube(bodies, x, y, z - 6, z + gun.barrel, gun.bore / 2)
			Tube(bodies, x, y, z - 4, z + gun.barrel * 0.2, gun.bore * 0.85)
			Tube(bodies, x, y, z + gun.barrel * 0.95, z + gun.barrel, gun.bore * 0.72)
		end
	end
end

Concept.FINENESS = FINENESS
Concept.Shapes, Concept.Groups, Concept.Bodies, Concept.View = Shapes, Groups, Bodies, View
Concept.Tube = Tube
Concept.ShellKg, Concept.Barrels, Concept.Between, Concept.Grown, Concept.Shifted = ShellKg, Barrels, Between, Grown, Shifted
