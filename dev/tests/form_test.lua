-- Form (lua/tw/sv_form.lua): the least armour body that holds a set of boxes, as a box cut by planes.
-- Each wrap is checked for what must always hold: every box corner inside, the body sealed and convex, every plane tight
-- against a box corner, each face's thickness and role as Form.Need and Form.Role give them.
return function(check, root)
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_form" }) do
		local module = name:gsub("^sv_", "")
		module = module:sub(1, 1):upper() .. module:sub(2)
		if not TW[module] then dofile(root .. "lua/tw/" .. name .. ".lua") end
	end
	local form, plates, style, layout, slabs = TW.Form, TW.Plates, TW.Style, TW.Layout, TW.Slabs
	local abs, max, min, huge = math.abs, math.max, math.min, math.huge
	local eps = 1e-6
	local needValue = { front = 100, rear = 30, side = 45, top = 25, belly = 20 }

	local function Box(x0, y0, z0, x1, y1, z1) return { min = { x = x0, y = y0, z = z0 }, max = { x = x1, y = y1, z = z1 } } end
	local function Wrap(boxes, budget, gain, extra)
		local opts = { need = needValue, budget = budget, gain = gain }
		for k, v in pairs(extra or {}) do opts[k] = v end
		return form.Wrap("t", boxes, opts)
	end

	-- Need ---------------------------------------------------------------------------------------------------------
	local c60, s60 = math.cos(math.rad(60)), math.sin(math.rad(60))
	check(abs(form.Need({ x = 0, y = 0, z = 1 }, needValue) - 100 / 25.4) < eps, "form: a face straight forward needs the front protection")
	check(abs(form.Need({ x = 0, y = s60, z = c60 }, needValue) - max(100 * c60, 25 * s60) / 25.4) < eps, "form: a 60 degree glacis needs the larger of its two lines of sight")
	-- A frontal arc (need.arc degrees each side): every shot from within it meets the front protection, as real tanks rate
	-- their frontal arc. A face turned within the arc takes the full front; one turned past it the front times the cosine
	-- of how far past; height is judged as before.
	local arcNeed = { front = 100, rear = 30, side = 45, top = 25, belly = 20, arc = 30 }
	local c30, s30 = math.cos(math.rad(30)), math.sin(math.rad(30))
	check(abs(form.Need({ x = s30, y = 0, z = c30 }, arcNeed) - 100 / 25.4) < eps, "form: a cheek turned 30 degrees takes the full front in a 30 degree arc")
	check(abs(form.Need({ x = s60, y = 0, z = c60 }, arcNeed) - 100 * c30 / 25.4) < eps, "form: a face turned 60 degrees takes the front times cos 30 in a 30 degree arc")
	check(abs(form.Need({ x = -1, y = 0, z = 0 }, arcNeed) - max(45, 100 * s30) / 25.4) < eps, "form: a side face takes the larger of the side and the front times sin 30")
	check(abs(form.Need({ x = 0, y = s60, z = c60 }, arcNeed) - max(100 * c60, 25 * s60) / 25.4) < eps, "form: a glacis is judged as before in an arc")
	local worstLos = math.huge
	for turn = -90, 90, 5 do
		local n = { x = math.sin(math.rad(turn)), y = 0, z = math.cos(math.rad(turn)) }
		local t = form.Need(n, arcNeed) * 25.4
		for shot = -30, 30, 1 do
			local c = n.x * math.sin(math.rad(shot)) + n.z * math.cos(math.rad(shot))
			if c > 1e-3 then worstLos = min(worstLos, t / c) end
		end
	end
	check(worstLos > 100 - 1e-6, string.format("form: no shot within the arc meets less than the front protection (worst %.2f mm)", worstLos))
	-- Side and rear arcs (need.sideArc, need.rearArc degrees each side of the beam and of dead astern) hold the same way:
	-- a rear corner plate turned 30 degrees off the back must stop a shot from 30 degrees behind the beam at side strength.
	local allArcs = { front = 100, rear = 30, side = 45, top = 25, belly = 20, arc = 30, sideArc = 30, rearArc = 30 }
	local worstSide, worstRear = math.huge, math.huge
	for turn = 0, 359, 5 do
		local n = { x = math.sin(math.rad(turn)), y = 0, z = math.cos(math.rad(turn)) }
		local t = form.Need(n, allArcs) * 25.4
		for shot = 0, 359, 1 do
			local c = n.x * math.sin(math.rad(shot)) + n.z * math.cos(math.rad(shot))
			local beam = abs(abs((shot + 180) % 360 - 180) - 90)
			if c > 1e-3 and beam <= 30 then worstSide = min(worstSide, t / c) end
			if c > 1e-3 and abs((shot % 360) - 180) <= 30 then worstRear = min(worstRear, t / c) end
		end
	end
	check(worstSide > 45 - 1e-6, string.format("form: no shot within 30 degrees of the beam meets less than the side protection (worst %.2f mm)", worstSide))
	check(worstRear > 30 - 1e-6, string.format("form: no shot within 30 degrees of astern meets less than the rear protection (worst %.2f mm)", worstRear))
	check(abs(form.Need({ x = s30, y = 0, z = -c30 }, allArcs) - 45 * c30 / 25.4) < eps, "form: a rear corner turned 30 degrees off astern takes the side times cos 30")
	check(abs(form.Need({ x = 0, y = 0, z = -1 }, allArcs) - max(30, 45 * c60) / 25.4) < eps, "form: the back plate takes the larger of the rear and the side times cos 60")
	check(abs(form.Need({ x = 1, y = 0, z = 0 }, needValue) - 45 / 25.4) < eps and abs(form.Need({ x = -1, y = 0, z = 0 }, needValue) - 45 / 25.4) < eps, "form: a side face needs the side protection on both sides")
	check(abs(form.Need({ x = 0, y = 0, z = -1 }, needValue) - 30 / 25.4) < eps and abs(form.Need({ x = 0, y = 1, z = 0 }, needValue) - 25 / 25.4) < eps and abs(form.Need({ x = 0, y = -1, z = 0 }, needValue) - 20 / 25.4) < eps, "form: rear, top and belly faces need their own protection")
	check(form.Need({ x = 0.3, y = 0.5, z = 0.8 }, { front = 0, rear = 0, side = 0, top = 0, belly = 0 }) == 0, "form: no protection asked needs no plate")
	check(form.Need({ x = 0, y = 0, z = 1 }, needValue) > form.Need({ x = 0, y = 0.6, z = 0.8 }, needValue) and form.Need({ x = 0, y = 0.6, z = 0.8 }, needValue) > 0, "form: leaning a face away lowers the plate it needs")
	check(form.Role({ x = 0, y = 0, z = 1 }) == "front" and form.Role({ x = 0, y = 0, z = -1 }) == "rear" and form.Role({ x = -1, y = 0, z = 0 }) == "side"
		and form.Role({ x = 0, y = 1, z = 0 }) == "roof" and form.Role({ x = 0, y = -1, z = 0 }) == "belly" and form.Role({ x = 0, y = 0.7, z = 0.6 }) == "roof",
		"form: a face's role is the axis its normal leans to most")
	check(#form.DIRECTIONS == 60, "form: the default directions are 20 per view without the axes")

	-- Invariants of one wrap ---------------------------------------------------------------------------------------
	local function Mirrored(boxes)
		local all = {}
		for _, b in ipairs(boxes) do
			all[#all + 1] = b
			all[#all + 1] = Box(-b.max.x, b.min.y, b.min.z, -b.min.x, b.max.y, b.max.z)
		end
		return all
	end
	local function CornersOf(boxes)
		local list = {}
		for _, b in ipairs(boxes) do
			for _, x in ipairs({ b.min.x, b.max.x }) do
				for _, y in ipairs({ b.min.y, b.max.y }) do
					for _, z in ipairs({ b.min.z, b.max.z }) do list[#list + 1] = { x = x, y = y, z = z } end
				end
			end
		end
		return list
	end
	local function Dot(n, p) return n.x * p.x + n.y * p.y + n.z * p.z end
	local function Key(p) return math.floor(p.x * 1000 + 0.5) .. "," .. math.floor(p.y * 1000 + 0.5) .. "," .. math.floor(p.z * 1000 + 0.5) end
	local function Sealed(body)
		local uses = {}
		for _, face in ipairs(body.faces) do
			for i, p in ipairs(face.corners) do
				local a, b = Key(p), Key(face.corners[i % #face.corners + 1])
				if a > b then a, b = b, a end
				uses[a .. "|" .. b] = (uses[a .. "|" .. b] or 0) + 1
			end
		end
		for _, n in pairs(uses) do if n ~= 2 then return false end end
		return true
	end
	local function Bounds(body)
		local b = { x0 = huge, x1 = -huge, y0 = huge, y1 = -huge, z0 = huge, z1 = -huge }
		for _, face in ipairs(body.faces) do
			for _, p in ipairs(face.corners) do
				b.x0, b.x1, b.y0, b.y1, b.z0, b.z1 = min(b.x0, p.x - 1), max(b.x1, p.x + 1), min(b.y0, p.y - 1), max(b.y1, p.y + 1), min(b.z0, p.z - 1), max(b.z1, p.z + 1)
			end
		end
		return b
	end
	local function Convex(body)
		local recut = plates.Convex("c", plates.FacePlanes(body), Bounds(body))
		return recut ~= nil and abs(abs(plates.Volume(recut)) - abs(plates.Volume(body))) <= 0.005 * abs(plates.Volume(body))
	end
	local function Invariants(label, body, info, boxes, mirror, need)
		need = need or needValue
		local corners = CornersOf(mirror and Mirrored(boxes) or boxes)
		local inside, tight, needs = true, true, true
		for _, face in ipairs(body.faces) do
			local d = Dot(face.normal, face.corners[1])
			local touches = false
			for _, p in ipairs(corners) do
				if Dot(face.normal, p) - d > eps then inside = false end
				if abs(Dot(face.normal, p) - d) <= eps then touches = true end
			end
			tight = tight and touches
			needs = needs and face.role == form.Role(face.normal) and abs(face.need - form.Need(face.normal, need)) < eps
		end
		check(inside, label .. ": every box corner is inside the body")
		check(tight, label .. ": every face plane touches a box corner")
		check(Sealed(body), label .. ": the body is sealed")
		check(Convex(body), label .. ": the body is convex")
		check(needs, label .. ": each face carries its role and thickness")
		check(abs(form.Cost(body, need) - info.cost) < 1e-6 * max(1, info.cost), label .. ": info.cost is the body's cost")
	end

	-- One box -----------------------------------------------------------------------------------------------------
	local single = { Box(-3, 0, -10, 3, 5, 10) }
	for _, budget in ipairs({ 0, 1, 8 }) do
		local body, info = Wrap(single, budget, 0)
		check(body and #body.faces == 6 and info.cuts == 0 and abs(info.cost - info.boxCost) < eps, "form: one box stays a box at budget " .. budget)
		if body then Invariants("form one box", body, info, single, true) end
	end

	-- An L in the side view ---------------------------------------------------------------------------------------
	local ell = { Box(-5, 0, -30, 5, 4, 30), Box(-5, 4, 10, 5, 14, 30) }
	local b0, i0 = Wrap(ell, 0, 0)
	local b1, i1 = Wrap(ell, 1, 0)
	check(b0 and #b0.faces == 6 and i0.cuts == 0, "form: budget 0 is the bounding box")
	check(b1 and i1.cuts == 1 and #b1.faces == 7 and i1.cost < i1.boxCost, "form: one cut gives a sloped face and costs less than the box")
	if b1 then
		local sloped = false
		for _, face in ipairs(b1.faces) do
			if abs(face.normal.x) < eps and abs(face.normal.y) > 0.1 and abs(face.normal.z) > 0.1 then sloped = true end
		end
		check(sloped, "form: the L's cut is a face leaning in the side view")
		Invariants("form L", b1, i1, ell, true)
	end

	-- Budget, gain, mirror ----------------------------------------------------------------------------------------
	local rough = { Box(-6, 0, -30, 6, 5, 30), Box(-4, 5, -10, 4, 12, 20), Box(-2, 12, 0, 2, 15, 12), Box(3, 0, 28, 8, 3, 40) }
	local previous = huge
	local costs, counts = {}, {}
	for k = 0, 8 do
		local body, info = Wrap(rough, k, 0)
		costs[k], counts[k] = info.cost, info.cuts
		check(info.cuts <= k and #info.steps == info.cuts, "form: budget " .. k .. " is not exceeded")
		check(info.cost <= previous + 1e-9, "form: cost does not rise from budget " .. (k - 1) .. " to " .. k)
		previous = info.cost
		Invariants("form rough budget " .. k, body, info, rough, true)
	end
	check(counts[8] > 0 and costs[8] < costs[0], "form: cuts lower the cost of an uneven set of boxes")
	local noCut, noInfo = Wrap(rough, 8, 0.999)
	check(noInfo.cuts == 0 and #noCut.faces == 6, "form: a gain near 1 takes no cut")
	local free, freeInfo = Wrap(rough, 100, 0)
	local stopped = false
	if free then
		local again, againInfo = Wrap(rough, 200, 0)
		stopped = freeInfo.cuts == againInfo.cuts and freeInfo.cuts < 100
	end
	check(stopped, "form: gain 0 cuts until no candidate lowers the cost")
	local picky, pickyInfo = Wrap(rough, 100, 0.05)
	check(pickyInfo.cuts < freeInfo.cuts, "form: a larger gain stops sooner")
	for _, step in ipairs(pickyInfo.steps) do check(step.saved > 0, "form: every step saves cost") end

	local off = { Box(2, 0, -30, 8, 4, 10), Box(2, 0, 10, 4, 4, 30), Box(4, 4, -10, 8, 9, 0) }
	local function Symmetric(body)
		for _, face in ipairs(body.faces) do
			local found = false
			for _, other in ipairs(body.faces) do
				if abs(other.normal.x + face.normal.x) < eps and abs(other.normal.y - face.normal.y) < eps and abs(other.normal.z - face.normal.z) < eps and abs(other.area - face.area) < eps then found = true end
			end
			if not found then return false end
		end
		return true
	end
	for _, budget in ipairs({ 1, 2, 4 }) do
		local mb, mi = Wrap(off, budget, 0)
		check(mi.cuts > 0, "form: the off-centre boxes get a cut at budget " .. budget)
		Invariants("form mirrored " .. budget, mb, mi, off, true)
		check(Symmetric(mb), "form: a mirrored wrap is symmetric about x = 0 at budget " .. budget)
		local expected = 6
		for _, step in ipairs(mi.steps) do expected = expected + (abs(step.normal.x) > eps and 2 or 1) end
		check(mi.planes == expected, "form: a mirrored cut with an x part adds a pair of planes and counts as one cut")
	end
	local zero, zeroInfo = Wrap(rough, 8, 0, { need = { front = 0, rear = 0, side = 0, top = 0, belly = 0 } })
	local _, wide = Wrap(off, 4, 0)
	local crossing = false
	for _, step in ipairs(wide.steps) do crossing = crossing or abs(step.normal.x) > eps end
	check(crossing, "form: the off-centre boxes take a cut with an x part")
	check(zero and zeroInfo.cuts == 0, "form: when no cut lowers the cost none is taken")
	local ub, ui = Wrap(off, 4, 0, { mirror = false })
	Invariants("form unmirrored", ub, ui, off, false)
	check(ui.cuts > 0 and ui.cost < ui.boxCost, "form: an unmirrored wrap of off-centre boxes costs less than their box")
	local custom, customInfo = Wrap(ell, 3, 0, { directions = { { x = 0, y = 1, z = -1 } } })
	check(customInfo.cuts == 1 and abs(customInfo.steps[1].normal.y - math.sqrt(0.5)) < eps, "form: given directions are the only ones tried")

	-- Bad input ---------------------------------------------------------------------------------------------------
	local function Refused(boxes, opts, label)
		local body, reason = form.Wrap("t", boxes, opts)
		check(body == nil and type(reason) == "string", "form: " .. label)
	end
	Refused(single, { budget = 2, gain = 0 }, "a missing need is refused")
	Refused(single, { need = needValue, gain = 0 }, "a missing budget is refused")
	Refused(single, { need = needValue, budget = 2 }, "a missing gain is refused")
	Refused({}, { need = needValue, budget = 2, gain = 0 }, "no boxes is refused")
	Refused({ { min = { x = 0, y = 0, z = 0 } } }, { need = needValue, budget = 2, gain = 0 }, "a box with no max is refused")
	Refused({ Box(1, 0, 0, 0, 1, 1) }, { need = needValue, budget = 2, gain = 0 }, "a box with min above max is refused")
	Refused(single, { need = needValue, budget = 2, gain = 1 }, "a gain of 1 is refused")
	Refused(single, { need = needValue, budget = 1.5, gain = 0 }, "a fractional budget is refused")
	Refused(single, { need = { front = 1 }, budget = 2, gain = 0 }, "a need with missing directions is refused")
	Refused({ Box(0, 0, 0, 0, 1, 1) }, { need = needValue, budget = 2, gain = 0 }, "boxes with no volume are refused")

	-- Real designs ------------------------------------------------------------------------------------------------
	local clear = 2
	local TURRET_PARTS = { breech = true, recoil = true, ram = true, ammo = true }
	local function Grown(part)
		return Box(part.min.x - clear, part.min.y - clear, part.min.z - clear, part.max.x + clear, part.max.y + clear, part.max.z + clear)
	end
	local function Groups(parts, roofY)
		local hull, turret = {}, {}
		for _, part in ipairs(parts) do
			local box = Grown(part)
			if box.min.y < roofY and box.max.y > roofY then
				hull[#hull + 1] = Box(box.min.x, box.min.y, box.min.z, box.max.x, roofY, box.max.z)
				turret[#turret + 1] = Box(box.min.x, roofY, box.min.z, box.max.x, box.max.y, box.max.z)
			else
				local list = (TURRET_PARTS[part.name] or part.inTurret == true) and turret or hull
				list[#list + 1] = box
			end
		end
		return hull, turret
	end
	local designNeed = { front = slabs.ARMOUR_MM.front, rear = slabs.ARMOUR_MM.rear, side = slabs.ARMOUR_MM.side, top = slabs.ARMOUR_MM.roof, belly = slabs.ARMOUR_MM.belly }
	for seed = 1, 10 do
		local design = layout.Fit(style.Vehicle(seed, { class = "tank", tier = 2 }), 2)
		local shape = style.Shape(design, 2)
		local hull, turret = Groups(layout.Parts(design, shape), shape.Hy)
		for label, boxes in pairs({ hull = hull, turret = turret }) do
			if #boxes > 0 then
				local opts = { need = designNeed, budget = 8, gain = 0.01 }
				local body, info = form.Wrap(label, boxes, opts)
				check(body ~= nil, "form: seed " .. seed .. " " .. label .. " wraps")
				if body then
					Invariants("form seed " .. seed .. " " .. label, body, info, boxes, true, designNeed)
					check(info.cuts <= 8, "form: seed " .. seed .. " " .. label .. " stays inside the budget")
					local again, againInfo = form.Wrap(label, boxes, opts)
					local same = #again.faces == #body.faces and againInfo.cost == info.cost and againInfo.cuts == info.cuts
					for i, face in ipairs(body.faces) do
						local other = again.faces[i]
						same = same and other and other.area == face.area and other.normal.x == face.normal.x and other.normal.y == face.normal.y and other.normal.z == face.normal.z
					end
					check(same, "form: seed " .. seed .. " " .. label .. " gives the same wrap twice")
				end
			end
		end
	end


	-- The armour's outer body and its slabs ------------------------------------------------------------------------
	local report = os.getenv("TW_FORM_REPORT") ~= nil
	local heavy = { front = 660, side = 300, rear = 60, top = 35, belly = 35 }
	local NEED_SETS = { { name = "today", need = designNeed }, { name = "heavy", need = heavy } }
	local directions = { front = { x = 0, y = 0, z = 1 }, rear = { x = 0, y = 0, z = -1 }, top = { x = 0, y = 1, z = 0 },
		belly = { x = 0, y = -1, z = 0 }, sideRight = { x = 1, y = 0, z = 0 }, sideLeft = { x = -1, y = 0, z = 0 } }
	local DIRECTION_NEED = { front = "front", rear = "rear", top = "top", belly = "belly", sideRight = "side", sideLeft = "side" }
	local KG_PER_TONNE = 1000
	local RHA_KG_PER_LITRE = 7.84
	local LITRES_PER_CUBIC_INCH = 0.016387

	local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

	-- The volume of the convex hull of a point set: one pyramid from the centre per hull facet.
	local function HullVolume(points)
		local centre = { x = 0, y = 0, z = 0 }
		for _, p in ipairs(points) do centre.x, centre.y, centre.z = centre.x + p.x / #points, centre.y + p.y / #points, centre.z + p.z / #points end
		local facets = {}
		for i = 1, #points - 2 do
			for j = i + 1, #points - 1 do
				for k = j + 1, #points do
					local a, b, c = points[i], points[j], points[k]
					local u, v = { x = b.x - a.x, y = b.y - a.y, z = b.z - a.z }, { x = c.x - a.x, y = c.y - a.y, z = c.z - a.z }
					local n = { x = u.y * v.z - u.z * v.y, y = u.z * v.x - u.x * v.z, z = u.x * v.y - u.y * v.x }
					local len = math.sqrt(Dot(n, n))
					if len > 1e-9 then
						n = { x = n.x / len, y = n.y / len, z = n.z / len }
						local d = Dot(n, a)
						if Dot(n, centre) > d then n, d = { x = -n.x, y = -n.y, z = -n.z }, -d end
						local outside = false
						for _, p in ipairs(points) do if Dot(n, p) - d > 1e-7 then outside = true break end end
						if not outside then
							local key = string.format("%d,%d,%d,%d", math.floor(n.x * 1e5 + 0.5), math.floor(n.y * 1e5 + 0.5), math.floor(n.z * 1e5 + 0.5), math.floor(d * 1e4 + 0.5))
							facets[key] = facets[key] or { n = n, d = d }
						end
					end
				end
			end
		end
		local volume = 0
		for _, facet in pairs(facets) do
			local on = {}
			for _, p in ipairs(points) do if abs(Dot(facet.n, p) - facet.d) <= 1e-7 then on[#on + 1] = p end end
			local mid = { x = 0, y = 0, z = 0 }
			for _, p in ipairs(on) do mid.x, mid.y, mid.z = mid.x + p.x / #on, mid.y + p.y / #on, mid.z + p.z / #on end
			local helper = abs(facet.n.x) < 0.9 and { x = 1, y = 0, z = 0 } or { x = 0, y = 1, z = 0 }
			local u = { x = facet.n.y * helper.z - facet.n.z * helper.y, y = facet.n.z * helper.x - facet.n.x * helper.z, z = facet.n.x * helper.y - facet.n.y * helper.x }
			local w = { x = facet.n.y * u.z - facet.n.z * u.y, y = facet.n.z * u.x - facet.n.x * u.z, z = facet.n.x * u.y - facet.n.y * u.x }
			local angle = {}
			for _, p in ipairs(on) do
				local q = { x = p.x - mid.x, y = p.y - mid.y, z = p.z - mid.z }
				angle[p] = math.atan2(Dot(q, w), Dot(q, u))
			end
			table.sort(on, function(a, b) return angle[a] < angle[b] end)
			local area = 0
			for i, p in ipairs(on) do
				local q = on[i % #on + 1]
				local cx, cy, cz = (p.y - mid.y) * (q.z - mid.z) - (p.z - mid.z) * (q.y - mid.y), (p.z - mid.z) * (q.x - mid.x) - (p.x - mid.x) * (q.z - mid.z), (p.x - mid.x) * (q.y - mid.y) - (p.y - mid.y) * (q.x - mid.x)
				area = area + Dot(facet.n, { x = cx, y = cy, z = cz }) / 2
			end
			volume = volume + abs(area) * (facet.d - Dot(facet.n, centre)) / 3
		end
		return volume
	end

	-- Every real design's hull and turret box groups: { seed, label, boxes }.
	local cases = {}
	for seed = 1, 40 do
		local design = layout.Fit(style.Vehicle(seed, { class = "tank", tier = 2 }), 2)
		local shape = style.Shape(design, 2)
		local hull, turret = Groups(layout.Parts(design, shape), shape.Hy)
		if #hull > 0 then cases[#cases + 1] = { seed = seed, label = "hull", boxes = hull } end
		if #turret > 0 then cases[#cases + 1] = { seed = seed, label = "turret", boxes = turret } end
	end

	-- A wrap's shell and slabs for each case of one seed together (so props pack hull and turret): the aggregate numbers.
	local function Measure(needSet, budget)
		local m = { lostMin = huge, lostMax = 0, lostCases = 0, depthMin = huge, depthMax = -huge, intrusion = 0, props = 0, propMax = 0,
			slabMass = 0, costMass = 0, slabVolume = 0, shellVolume = 0, seeds = 0, bad = {} }
		local function Bad(what) m.bad[what] = (m.bad[what] or 0) + 1 end
		local bySeed = {}
		for _, case in ipairs(cases) do
			local body, info = form.Wrap(case.label, case.boxes, { need = needSet.need, budget = budget, gain = 0 })
			local outer, lost = form.Shell(body, needSet.need)
			if not outer then Bad("shell") else
				m.lostMin, m.lostMax, m.lostCases = min(m.lostMin, lost), max(m.lostMax, lost), m.lostCases + (lost > 0 and 1 or 0)
				if not Sealed(outer) then Bad("sealed") end
				if not Convex(outer) then Bad("convex") end
				local faceOf = {}
				for _, face in ipairs(outer.faces) do faceOf[face.normal] = face end
				local built = slabs.Build({ outer })
				if #built ~= #outer.faces then Bad("slabCount") end
				m.shellVolume = m.shellVolume + abs(plates.Volume(outer)) - abs(plates.Volume(body))
				local corners = CornersOf(Mirrored(case.boxes))
				for _, slab in ipairs(built) do
					local face = faceOf[slab.normal]
					if not face or abs(slab.thickness - face.need) > 1e-9 then Bad("thickness") end
					local ratio = slabs.DepthRatio(slab)
					m.depthMin, m.depthMax = min(m.depthMin, ratio), max(m.depthMax, ratio)
					local largest = 0
					for key, dir in pairs(directions) do
						local along = Dot(slab.normal, dir)
						local asked = needSet.need[DIRECTION_NEED[key]]
						if along > 1e-9 then
							if slab.thickness / along * 25.4 < asked - 1e-6 then Bad("protected") end
							largest = max(largest, asked * along)
						end
					end
					if abs(slab.thickness * 25.4 - largest) > 1e-6 then Bad("overProtected") end
					local deepest = huge
					for _, p in ipairs(slab.inner) do deepest = min(deepest, Dot(slab.normal, p)) end
					for _, c in ipairs(corners) do m.intrusion = max(m.intrusion, Dot(slab.normal, c) - deepest) end
					m.slabVolume = m.slabVolume + HullVolume(slab.points)
					m.slabMass = m.slabMass + HullVolume(slab.points) * LITRES_PER_CUBIC_INCH * RHA_KG_PER_LITRE / KG_PER_TONNE
				end
				m.costMass = m.costMass + info.cost * LITRES_PER_CUBIC_INCH * RHA_KG_PER_LITRE / KG_PER_TONNE
				bySeed[case.seed] = bySeed[case.seed] or {}
				table.insert(bySeed[case.seed], outer)
			end
		end
		for _, bodies in pairs(bySeed) do
			local props = slabs.Pack(slabs.Build(bodies))
			m.props, m.seeds = m.props + #props, m.seeds + 1
			for _, prop in ipairs(props) do m.propMax = max(m.propMax, #prop.slabs) end
		end
		return m
	end

	for _, needSet in ipairs(NEED_SETS) do
		local result = {}
		for _, budget in ipairs({ 0, 4, 8 }) do result[budget] = Measure(needSet, budget) end
		for _, budget in ipairs({ 0, 4, 8 }) do
			local m, label = result[budget], "form shell " .. needSet.name .. " budget " .. budget
			check(next(m.bad) == nil, label .. ": every outer body is sealed and convex, every slab matches its face and its protection exactly")
			check(m.propMax <= slabs.MAX_CONVEXES, label .. ": no prop holds more than the convex limit")
			check(m.depthMin > 0.85 and m.depthMax < 1.1, label .. ": slabs are as thick as asked")
			check(abs(m.slabVolume - m.shellVolume) < 0.05 * m.shellVolume, label .. ": the slabs fill the space between the wrap and the outer body")
			check(m.intrusion < 0.5, label .. ": the hollow holds the parts")
			if report then
				local bad = {}
				for what, count in pairs(m.bad) do bad[#bad + 1] = what .. "=" .. count end
				print(string.format("[form] %s lost min %d max %d cases>0 %d of %d | depth %.4f..%.4f | intrusion %.4f | props/seed %.2f max %d | slab %.3f t, cost %.3f t | slabs/shell %.4f | bad %s",
					label, m.lostMin, m.lostMax, m.lostCases, #cases, m.depthMin, m.depthMax, m.intrusion, m.props / m.seeds, m.propMax,
					m.slabMass / m.seeds, m.costMass / m.seeds, m.slabVolume / m.shellVolume, table.concat(bad, ",")))
			end
		end
	end
	local shellBody, shellReason = form.Shell({ faces = {} }, designNeed)
	check(shellBody == nil and type(shellReason) == "string", "form: a shell of no body is refused")
end
