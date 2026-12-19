-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Concept: a vehicle solved from a mission. One path for every kind: draw the requirements (TW.Mission), turn them into
-- parts of real size (the ACF catalogue), place them by their spacing rules (TW.Arrange), shape and armour the bodies
-- round them (TW.Loft), fit tracks, wheels, wings, rotor or waterline round the mass (TW.Support), weigh it, and do it
-- again with the real mass until it settles. TW.Concept.Design(mission, seed, over) -> concept | nil, why.
-- Pure Lua, no engine calls. Frame as sv_form.lua: x across, y up, z forward, inches; kilograms; millimetres of armour.
TW = TW or {}
local Concept = TW.Concept or {}
TW.Concept = Concept

local abs, atan, deg, max = math.abs, math.atan, math.deg, math.max

local PASSES = 6
local GEAR_SHARE = { tracks = 0.18, wheels = 0.11, wings = 0.3, rotor = 0.28, water = 0.22 } -- running gear or airframe

local FINENESS = Concept.FINENESS
local Engines, Parts, Shapes, Groups, Bodies, ShellKg, Barrels, Between, Grown, Shifted = Concept.Engines, Concept.Parts, Concept.Shapes, Concept.Groups, Concept.Bodies, Concept.ShellKg, Concept.Barrels, Concept.Between, Concept.Grown, Concept.Shifted

local function Solve(m, tonnes, rand, yield, views)
	local pick = Engines(m, tonnes, rand)
	local hullItems, turretItems, gun = Parts(m, pick, rand)
	local hullShape, turretShape, density = Shapes(m, rand)
	local p = m.protect
	local drag = m.medium == "air" and 60 or 0
	local weights = { front = p.front + 20 + drag, rear = p.rear + 20, side = p.side + 20, top = p.top + 20, belly = p.belly + 20 }
	local maxHalf = m.width and max(26, m.width / 2 - (m.drive == "tracks" and 19 or m.name == "truck" and 6 or 13) - p.side / 25.4)
		or m.medium == "air" and (m.passengers and 76 or 40) or nil
	local fine = FINENESS[m.name] or { 1.5, 2.4 }
	-- tall enough for a seated crew and the tallest load, and no taller: height is what gets a ground vehicle hit
	local tallest = m.medium == "air" and 86 or 58
	for _, item in ipairs(hullItems) do tallest = max(tallest, item.size.y + 4) end
	local arranged, why = TW.Arrange.Place(hullItems, { weights = weights, maxHalf = maxHalf, maxHeight = tallest, aspect = fine[2], rand = rand,
		long = m.trench and m.trench * 2.6 * 39.37 or nil,
		yield = yield })
	if not arranged then return nil, why end
	local concept = { mission = m, pick = pick, gun = gun, placed = arranged.placed, bodies = {}, shells = {} }
	local mass, mx, my, mz = 0, 0, 0, 0
	local function Weigh(kg, at) mass, mx, my, mz = mass + kg, mx + kg * at.x, my + kg * at.y, mz + kg * at.z end
	local function Centre(box) return { x = (box.min.x + box.max.x) / 2, y = (box.min.y + box.max.y) / 2, z = (box.min.z + box.max.z) / 2 } end
	local split, tub
	local function Shell(name, boxes, shape, paint)
		local inner, outer
		if views then
			inner, outer = TW.Views.Body(name, boxes, Concept.View(m, rand, name, shape, name == "hull" and split or nil, tub))
		else
			inner, outer = TW.Loft.Body(name, boxes, shape)
		end
		if not inner then return nil, outer end
		outer.paint = paint
		concept.shells[#concept.shells + 1] = { name = name, inner = inner, outer = outer, boxes = boxes }
		concept.bodies[#concept.bodies + 1] = outer
		local kg, at = ShellKg(outer, density)
		Weigh(kg, at)
		concept.armourKg = (concept.armourKg or 0) + kg
		return outer
	end
	for _, record in ipairs(arranged.placed) do Weigh(record.item.mass, Centre(record.box)) end
	local groups, order = Groups(m, arranged.placed)
	local gearHull
	gearHull, split, tub = Bodies(m, arranged.bounds, groups, order, fine[1], hullShape.lean, views)
	local hull
	for _, name in ipairs(order) do
		local shape = hullShape
		if name == "sponsons" then
			shape = { sides = 8, rings = 1, need = hullShape.need, tip = 6, corners = false, lean = hullShape.lean,
				nose = { top = hullShape.nose.top, bottom = 90, side = hullShape.nose.side },
				tail = { top = hullShape.tail.top, bottom = 90, side = 90 } }
		end
		if m.name == "truck" then
			shape = { sides = 8, rings = 1, need = hullShape.need, tip = 20, nose = { top = name == "cab" and Between(rand, 55, 80) or 90, bottom = 90, side = 86 },
				tail = { top = 90, bottom = 90, side = 90 } }
			if name == "load" and m.soft == "tank" then shape.sides, shape.rings = 16, 2 shape.nose = { top = 60, bottom = 60, side = 60 } shape.tail = shape.nose end
		end
		local body, reason = Shell(name, groups[name], shape, name == "load" and m.soft == "bed" and "canvas" or "paint")
		if not body then return nil, reason end
		hull = hull or body
	end
	if yield then yield() end
	-- the hull's overall measure, over every hull body
	local all = { faces = {} }
	for _, shell in ipairs(concept.shells) do
		for _, face in ipairs(shell.outer.faces) do all.faces[#all.faces + 1] = face end
	end
	local measure = TW.Loft.Measure(all)
	if gun then Barrels(concept.bodies, m, gun, arranged.placed, 0, 0) end

	if #turretItems > 0 then
		-- a turret is about as long as it is wide: a long one turns slowly and is a bigger target from the side
		local up = TW.Arrange.Place(turretItems, { weights = weights, rand = rand, yield = yield, aspect = 1.2,
			maxHalf = maxHalf and maxHalf + 8 })
		if not up then return nil, "the turret does not fit" end
		local boxes = {}
		for _, record in ipairs(up.placed) do boxes[#boxes + 1] = Grown(record.box, 1.5) end
		local b = up.bounds
		local basket = arranged.byName.basket
		local at = basket and (basket.box.min.z + basket.box.max.z) / 2
		if not at then
			local share = m.mountAt or (m.medium == "water" and 0.72) or Between(rand, 0.4, 0.62)
			at = measure.z0 + measure.length * share
		end
		local chin = m.mount == "chin"
		-- it stands on the roof where it is, not on the highest point of the vehicle
		local roof, belly = measure.y1, measure.y0
		local first = concept.shells[1].outer
		if first.stations then
			roof, belly = -math.huge, math.huge
			for i = 0, 4 do
				local top, bottom = TW.Views.At(first, at + (b.z1 - b.z0) * (i / 4 - 0.5) * 0.8)
				-- a roof mount clears the highest point under it; a chin mount reaches the highest belly over it
				roof = max(roof, top)
				belly = chin and max(belly == math.huge and bottom or belly, bottom) or math.min(belly, bottom)
			end
		end
		local dy = chin and belly - b.y1 + 4 or roof + 1
		local dz = at - (b.z0 + b.z1) / 2
		-- sideways: over the ring that was placed; a mount with no basket may stand anywhere on the roof it fits
		local dx = basket and (basket.box.min.x + basket.box.max.x) / 2 or 0
		if not basket and m.medium == "land" and (m.mount == "remote" or m.mount == "unmanned") and rand() < 0.8 then
			dx = (rand() < 0.5 and -1 or 1) * max(0, measure.width / 2 - b.half - 8) * Between(rand, 0.45, 1)
		end
		for i, box in ipairs(boxes) do boxes[i] = Shifted(box, dy, dz, dx) end
		local body, reason = Shell("turret", boxes, turretShape, "turret")
		if not body then return nil, reason end
		for _, record in ipairs(up.placed) do
			local c = Centre(record.box)
			Weigh(record.item.mass, { x = c.x + dx, y = c.y + dy, z = c.z + dz })
			concept.placed[#concept.placed + 1] = { item = record.item, box = Shifted(record.box, dy, dz, dx), turret = true }
		end
		Barrels(concept.bodies, m, gun, up.placed, dy, dz, dx)
	elseif m.mount == "chin" and gun then
		local z = measure.z1 - measure.length * 0.16
		local under = measure.y0
		local first = concept.shells[1].outer
		if first.stations then under = select(2, TW.Views.At(first, z)) end
		concept.bodies[#concept.bodies + 1] = TW.Plates.Convex("chin", {}, { x0 = -9, x1 = 9, y0 = under - 11, y1 = under + 5, z0 = z - 12, z1 = z + 10 })
		local barrel = TW.Plates.Convex("barrel", {}, { x0 = -gun.bore / 2, x1 = gun.bore / 2, y0 = under - 7, y1 = under - 7 + gun.bore, z0 = z, z1 = z + gun.barrel })
		barrel.paint = "gun"
		concept.bodies[#concept.bodies + 1] = barrel
		Weigh(gun.mass, { x = 0, y = under - 5, z = z })
	end

	local cg = { x = mx / mass, y = my / mass, z = mz / mass }
	local kind = m.medium == "land" and m.drive or m.medium == "water" and "water" or m.flight == "rotor" and "rotor" or "wings"
	local dry = mass + (m.stores and m.flight == "wing" and m.stores * 350 or 0) -- stores hang under the wings, about the mass
	local total = dry / (1 - GEAR_SHARE[kind])
	local support
	if kind == "tracks" then support = TW.Support.Tracks(m, gearHull or measure, total, cg, m.pressure)
	elseif kind == "wheels" then support = TW.Support.Wheels(m, gearHull or measure, total, cg, m.pressure)
	elseif kind == "wings" then support = TW.Support.Wings(m, measure, total, cg, concept.shells[1].outer)
	elseif kind == "rotor" then support = TW.Support.Rotor(m, measure, total, cg, concept.shells[1].outer)
	else support = TW.Support.Water(m, measure, total) end
	for _, body in ipairs(support.bodies) do concept.bodies[#concept.bodies + 1] = body end
	concept.support, concept.measure, concept.cg, concept.mass = support, measure, cg, total
	concept.hpPerTonne = pick.kw * TW.Toolkit.torque_mult * TW.Toolkit.globals.KwToHp / (total / 1000)
	return concept
end

--- What physics says about a concept: a list of { check, value, limit, ok }. Only what physics breaks is not ok.
function Concept.Check(concept)
	local out, s, m, cg = {}, concept.support, concept.mission, concept.cg
	local function Add(check, value, limit, ok) out[#out + 1] = { check = check, value = value, limit = limit, ok = ok } end
	local outside = 0
	for _, shell in ipairs(concept.shells) do
		for _, box in ipairs(shell.boxes) do
			for _, x in ipairs({ box.min.x, box.max.x }) do
				for _, y in ipairs({ box.min.y, box.max.y }) do
					for _, z in ipairs({ box.min.z, box.max.z }) do
						if shell.inner.contains then
							if not shell.inner.contains(x, y, z) then outside = outside + 1 end
						else
							for _, face in ipairs(shell.inner.faces) do
								local n, c = face.normal, face.corners[1]
								if n.x * (x - c.x) + n.y * (y - c.y) + n.z * (z - c.z) > 0.01 then outside = outside + 1 break end
							end
						end
					end
				end
			end
		end
	end
	Add("parts inside the shell", outside, 0, outside == 0)
	if s.kind == "tracks" or s.kind == "wheels" then
		local height = cg.y - s.ground
		local tip = deg(atan(s.span / 2 / height))
		Add("side slope before rolling, deg", tip, 30, tip >= 30)
		local off = (cg.z - s.z) / s.contact
		Add("centre of mass off the middle of the gear", off, 0.3, abs(off) <= 0.3)
	elseif s.kind == "wings" then
		Add("centre of mass behind the quarter chord, share of chord", (s.quarter - cg.z) / s.mac, 0.15, abs(s.quarter - cg.z) / s.mac <= 0.15)
	elseif s.kind == "rotor" then
		Add("centre of mass from the mast, in", abs(cg.z - s.mastZ), 12, abs(cg.z - s.mastZ) <= 12)
	else
		Add("freeboard share of the hull", s.freeboard / concept.measure.height, 0.25, s.freeboard / concept.measure.height >= 0.25)
	end
	if m.medium == "land" then
		local width = max(s.span, concept.measure.width)
		Add("width, in", width, 170, width <= 170)
	end
	Add("power, hp per tonne", concept.hpPerTonne, m.power * 0.6, concept.hpPerTonne >= m.power * 0.6)
	return out
end

--- A vehicle for a mission (a Mission.LIST name or table), a whole-number seed, and fields of the mission to override
--- (over = { gun = ..., protect = ... }). opts = { yield, planes = true to shape by clipped planes (TW.Loft) instead of
--- three views (TW.Views) }. Returns concept = { mission, placed, shells, bodies, support,
--- measure, cg, mass, hpPerTonne, checks, seed } or nil and why.
function Concept.Design(name, seed, over, opts)
	opts = opts or {}
	local concept, why
	for try = 0, 5 do
		local rand = TW.Style.Rng(seed * 31 + try * 7907)
		local mission, reason = TW.Mission.Draw(name, rand, over)
		if not mission then return nil, reason end
		local tonnes = mission.tonnes or 20
		local state = seed * 977 + try
		local last
		for _ = 1, PASSES do
			-- the same draws every pass, so only the mass changes what is built
			concept, why = Solve(mission, tonnes, TW.Style.Rng(state), opts.yield, not opts.planes)
			if not concept then break end
			last = concept
			local settled = abs(concept.mass / 1000 - tonnes) < max(0.5, tonnes * 0.05)
			tonnes = concept.mass / 1000
			if mission.limit and tonnes > mission.limit then
				-- over the weight limit: armour is what a designer gives up
				local keep = max(0.7, 1 - 1.3 * (1 - mission.limit / tonnes))
				for face, mm in pairs(mission.protect) do mission.protect[face] = max(face == "front" and 20 or 4, mm * keep) end
				tonnes = mission.limit
			elseif settled then break end
		end
		if concept or last then
			concept = concept or last
			concept.seed, concept.checks = seed, Concept.Check(concept)
			if TW.Detail then TW.Detail.Dress(concept, TW.Style.Rng(state + 7)) end
			return concept
		end
	end
	return nil, why
end
