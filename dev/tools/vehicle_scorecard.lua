-- Vehicle scorecard: measures what the procedural vehicle generator makes, per class and tier, over a run of seeds.
-- Each design is built as the foundry builds it (fit, shape, painted plates, kit) and measured for:
--   mesh   - plate shell and kit faces and triangles, fittings placed and left off, bodies convex and sealed;
--   armour - slab and prop counts, plate area, armour volume and its mass as rolled homogeneous armour;
--   space  - the armoured volume, the interior left after the plates, the layout's parts (with their clearance) and how
--            much of the interior they fill, and a tight plane-cut wrap of the same parts (a hull body and a turret body)
--            to compare the armour against: how much bigger the armour is than the least that would hold the parts.
-- The tight wrap cuts a box with planes at fixed directions (the six axes, and every 15 degrees in the side, plan and
-- cross-section views), each pushed against the group's farthest corner. It is a convex hull approximation, so it is an
-- upper bound on the true tight volume of the group.
-- Pure Lua with no engine calls. Run from the addon root:
--   luajit dev/tools/vehicle_scorecard.lua [seeds=40] [json=<path>] [gen=1|2|both] [from=<first seed>]
-- Prints a Markdown report to stdout; with a path, also writes the per-design records as JSON. gen=1 (the default) is the
-- report over every class from seed 1; gen=2 measures version 2 tanks (Foundry.Brief, Designer.Choose, Pack.Design) and
-- gen=both pairs them with today's tanks of the same tier and seed, both from seed 1001 unless from= is given.
-- Units are the generator's: 1 unit = 1 inch, x across, y up, z forward.

TW = {}
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis" }) do
	dofile("lua/tw/" .. name .. ".lua")
end
local Style, Layout, Plates, Slabs, Look, Kit = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Look, TW.Kit

local abs, max, min, huge = math.abs, math.max, math.min, math.huge

local TIERS = { 0, 1, 2, 3 }
local FIT_TIER = 2 -- the tier a design is fitted at (as the foundry does)
-- The gap the layout keeps between a part and the armour (CLEAR in sv_layout.lua, a local there).
local CLEAR = 2
-- Rolled homogeneous armour: 7.84 g/cm3, and 1 cubic inch is 16.387 cm3.
local RHA_KG_PER_LITRE = 7.84
local LITRES_PER_CUBIC_INCH = 0.016387
local CONVEX_TOLERANCE = 0.005 -- a body re-cut from its own face planes within this share of its volume is convex
local WRAP_MARGIN = 1 -- how far the cutting box extends beyond a group's bounds
local WRAP_EPS = 1e-6
local ANGLE_STEP = 15 -- degrees between wrap directions in each view
-- Parts that turn with the turret, besides any part flagged inTurret.
local TURRET_PARTS = { breech = true, recoil = true, ram = true, ammo = true }

---------------------------------------------------------------------------------------------------------------------
-- Command line
---------------------------------------------------------------------------------------------------------------------

-- seeds (a number), json=<path> (or a bare path), gen=1|2|both, from=<first seed>. gen=1 is today's report over every class;
-- gen=2 and gen=both measure tanks only, from seed 1001 unless from= says otherwise.
local seedCount, jsonPath, gen, firstSeed = 40, nil, "1", nil
for _, given in ipairs(arg) do
	if given:match("^json=") then jsonPath = given:sub(6)
	elseif given:match("^gen=") then gen = given:sub(5)
	elseif given:match("^from=") then firstSeed = math.floor(tonumber(given:sub(6)) or error("from= takes a seed number"))
	elseif tonumber(given) then seedCount = math.floor(tonumber(given))
	else jsonPath = given end
end
if seedCount < 1 then error("seeds must be at least 1") end
if gen ~= "1" and gen ~= "2" and gen ~= "both" then error("gen must be 1, 2 or both") end
local V2_FIRST_SEED = 1001 -- the report's seeds for version 2: fresh, the packer's tests use others
firstSeed = firstSeed or (gen == "1" and 1 or V2_FIRST_SEED)

---------------------------------------------------------------------------------------------------------------------
-- Mesh measures
---------------------------------------------------------------------------------------------------------------------

local function Count(list)
	local faces, tris = 0, 0
	for _, body in ipairs(list) do
		for _, face in ipairs(body.faces) do faces, tris = faces + 1, tris + #face.corners - 2 end
	end
	return faces, tris
end

local function Key(p) return string.format("%.3f,%.3f,%.3f", p.x, p.y, p.z) end

-- Sealed: every edge is used by exactly two faces.
local function IsSealed(body)
	local uses = {}
	for _, face in ipairs(body.faces) do
		local c = face.corners
		for i, p in ipairs(c) do
			local a, b = Key(p), Key(c[i % #c + 1])
			if a > b then a, b = b, a end
			local id = a .. "|" .. b
			uses[id] = (uses[id] or 0) + 1
		end
	end
	for _, n in pairs(uses) do if n ~= 2 then return false end end
	return true
end

local function BodyBounds(body, margin)
	local b = { x0 = huge, x1 = -huge, y0 = huge, y1 = -huge, z0 = huge, z1 = -huge }
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do
			b.x0, b.x1 = min(b.x0, p.x - margin), max(b.x1, p.x + margin)
			b.y0, b.y1 = min(b.y0, p.y - margin), max(b.y1, p.y + margin)
			b.z0, b.z1 = min(b.z0, p.z - margin), max(b.z1, p.z + margin)
		end
	end
	return b
end

local function IsConvexBody(body)
	local recut = Plates.Convex(body.name, Plates.FacePlanes(body), BodyBounds(body, 1))
	if not recut then return false end
	local volume = abs(Plates.Volume(body))
	return abs(abs(Plates.Volume(recut)) - volume) <= CONVEX_TOLERANCE * volume
end

local function SmallestExtent(body)
	local b = BodyBounds(body, 0)
	return min(b.x1 - b.x0, b.y1 - b.y0, b.z1 - b.z0)
end

---------------------------------------------------------------------------------------------------------------------
-- Tight wrap of the parts
---------------------------------------------------------------------------------------------------------------------

-- The fixed wrap directions: the six axes and every ANGLE_STEP degrees in each of three views, without repeats.
local function WrapDirections()
	local dirs, seen = {}, {}
	local function Add(x, y, z)
		if abs(x) < 1e-12 then x = 0 end
		if abs(y) < 1e-12 then y = 0 end
		if abs(z) < 1e-12 then z = 0 end
		local key = string.format("%.6f,%.6f,%.6f", x, y, z)
		if not seen[key] then seen[key], dirs[#dirs + 1] = true, { x = x, y = y, z = z } end
	end
	for _, s in ipairs({ 1, -1 }) do Add(s, 0, 0) Add(0, s, 0) Add(0, 0, s) end
	for deg = 0, 360 - ANGLE_STEP, ANGLE_STEP do
		local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
		Add(0, s, c) -- side view: y-z
		Add(s, 0, c) -- plan view: x-z
		Add(c, s, 0) -- cross-section: x-y
	end
	return dirs
end
local DIRECTIONS = WrapDirections()

-- A part's box grown by the clearance on every side.
local function Grown(part)
	return { x0 = part.min.x - CLEAR, x1 = part.max.x + CLEAR, y0 = part.min.y - CLEAR, y1 = part.max.y + CLEAR,
		z0 = part.min.z - CLEAR, z1 = part.max.z + CLEAR }
end

local function BoxCorners(box)
	local corners = {}
	for _, x in ipairs({ box.x0, box.x1 }) do
		for _, y in ipairs({ box.y0, box.y1 }) do
			for _, z in ipairs({ box.z0, box.z1 }) do corners[#corners + 1] = { x = x, y = y, z = z } end
		end
	end
	return corners
end

-- The grown boxes split into the hull group and the turret group. A box that crosses the hull roof height is cut
-- there: the lower piece joins the hull group, the upper piece the turret group.
local function GroupParts(parts, roofY)
	local hull, turret = {}, {}
	for _, part in ipairs(parts) do
		local box = Grown(part)
		local turns = TURRET_PARTS[part.name] or part.inTurret == true
		if box.y0 < roofY and box.y1 > roofY then
			local low, high = {}, {}
			for k, v in pairs(box) do low[k], high[k] = v, v end
			low.y1, high.y0 = roofY, roofY
			hull[#hull + 1], turret[#turret + 1] = low, high
		else
			local list = turns and turret or hull
			list[#list + 1] = box
		end
	end
	return hull, turret
end

local function FaceArea(body)
	local area = 0
	for _, face in ipairs(body.faces) do area = area + face.area end
	return area
end

-- Whether a point is inside a convex body (behind every face plane, within WRAP_EPS).
local function InsideBody(body, p)
	for _, face in ipairs(body.faces) do
		local n, c = face.normal, face.corners[1]
		if n.x * (p.x - c.x) + n.y * (p.y - c.y) + n.z * (p.z - c.z) > WRAP_EPS then return false end
	end
	return true
end

-- The tight wrap of one group of boxes: volume, face area, how many box corners lie outside it, and the wrap body (nil
-- when there are no boxes or the cut left nothing).
local function Wrap(name, boxes)
	if #boxes == 0 then return 0, 0, 0, nil end
	local corners = {}
	for _, box in ipairs(boxes) do
		for _, p in ipairs(BoxCorners(box)) do corners[#corners + 1] = p end
	end
	local bounds = { x0 = huge, x1 = -huge, y0 = huge, y1 = -huge, z0 = huge, z1 = -huge }
	for _, p in ipairs(corners) do
		bounds.x0, bounds.x1 = min(bounds.x0, p.x), max(bounds.x1, p.x)
		bounds.y0, bounds.y1 = min(bounds.y0, p.y), max(bounds.y1, p.y)
		bounds.z0, bounds.z1 = min(bounds.z0, p.z), max(bounds.z1, p.z)
	end
	local planes = {}
	for _, n in ipairs(DIRECTIONS) do
		local d = -huge
		for _, p in ipairs(corners) do d = max(d, n.x * p.x + n.y * p.y + n.z * p.z) end
		planes[#planes + 1] = Plates.Plane(n, { x = n.x * d, y = n.y * d, z = n.z * d })
	end
	local body = Plates.Convex(name, planes, { x0 = bounds.x0 - WRAP_MARGIN, x1 = bounds.x1 + WRAP_MARGIN,
		y0 = bounds.y0 - WRAP_MARGIN, y1 = bounds.y1 + WRAP_MARGIN, z0 = bounds.z0 - WRAP_MARGIN, z1 = bounds.z1 + WRAP_MARGIN })
	if not body then return 0, 0, #corners, nil end
	local outside = 0
	for _, p in ipairs(corners) do if not InsideBody(body, p) then outside = outside + 1 end end
	return abs(Plates.Volume(body)), FaceArea(body), outside, body
end

---------------------------------------------------------------------------------------------------------------------
-- One design
---------------------------------------------------------------------------------------------------------------------

local function Measure(class, tier, seed)
	local design, _, _, misfit = Layout.Fit(Style.Vehicle(seed, { class = class, tier = tier }), FIT_TIER)
	local shape = Style.Shape(design, tier)
	local bodies = Plates.Mesh(shape)
	Look.PaintPlates(bodies, shape, tier, seed)
	local kit, placed, dropped = Kit.Bodies(design, shape, tier, bodies)
	local r = { class = class, tier = tier, seed = seed, fit = misfit == nil }

	r.shellFaces, r.shellTris = Count(bodies)
	r.kitFaces, r.kitTris = Count(kit)
	r.fittings, r.dropped = placed or 0, dropped and #dropped or 0
	r.bodies, r.convex, r.sealed = #bodies, 0, 0
	for _, body in ipairs(bodies) do
		if IsConvexBody(body) then r.convex = r.convex + 1 end
		if IsSealed(body) then r.sealed = r.sealed + 1 end
	end

	-- Armour. Slabs.Build sets each face's thickness (its role's armour, capped by the body's smallest extent).
	local slabs = Slabs.Build(bodies)
	r.slabs, r.props = #slabs, #Slabs.Pack(slabs)
	r.armourArea, r.armourVolume, r.armouredVolume = 0, 0, 0
	for _, body in ipairs(bodies) do
		local smallest = SmallestExtent(body)
		for _, face in ipairs(body.faces) do
			r.armourArea = r.armourArea + face.area
			r.armourVolume = r.armourVolume + face.area * (face.thickness or Slabs.Thickness(face.role, smallest))
		end
		r.armouredVolume = r.armouredVolume + abs(Plates.Volume(body))
	end
	r.armourTonnes = r.armourVolume * LITRES_PER_CUBIC_INCH * RHA_KG_PER_LITRE / 1000
	r.interiorVolume = r.armouredVolume - r.armourVolume

	-- Space: the parts at the tier being measured.
	local parts = Layout.Parts(design, shape)
	r.partCount, r.partsVolume = #parts, 0
	for _, part in ipairs(parts) do
		local b = Grown(part)
		r.partsVolume = r.partsVolume + (b.x1 - b.x0) * (b.y1 - b.y0) * (b.z1 - b.z0)
	end
	r.fill = r.interiorVolume > 0 and r.partsVolume / r.interiorVolume or 0
	local hullBoxes, turretBoxes = GroupParts(parts, shape.Hy)
	local hv, ha, hout = Wrap("hullWrap", hullBoxes)
	local tv, ta, tout = Wrap("turretWrap", turretBoxes)
	r.wrapVolume, r.wrapArea, r.wrapViolations = hv + tv, ha + ta, hout + tout
	r.volumeRatio = r.wrapVolume > 0 and r.armouredVolume / r.wrapVolume or 0
	r.areaRatio = r.wrapArea > 0 and r.armourArea / r.wrapArea or 0
	return r
end

local function Encode(v)
	local kind = type(v)
	if kind == "number" then return string.format("%.6g", v) end
	if kind == "boolean" then return tostring(v) end
	if kind == "string" then return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"' end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = k end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = Encode(k) .. ":" .. Encode(v[k]) end
	return "{" .. table.concat(parts, ",") .. "}"
end

---------------------------------------------------------------------------------------------------------------------
-- Run
---------------------------------------------------------------------------------------------------------------------

local started = os.clock()
local records, failures, firstError = {}, {}, {}
local function Cell(class, tier) return class .. "/" .. tier end

if gen == "1" then -- the other modes measure tanks only (RunVersionTwo)
	for _, class in ipairs(Style.CLASS_ORDER) do
		for _, tier in ipairs(TIERS) do
			for seed = firstSeed, firstSeed + seedCount - 1 do
				local ok, result = pcall(Measure, class, tier, seed)
				if ok then
					records[#records + 1] = result
				else
					local cell = Cell(class, tier)
					failures[cell] = (failures[cell] or 0) + 1
					firstError[cell] = firstError[cell] or ("seed " .. seed .. ": " .. tostring(result))
				end
			end
		end
	end
end
local elapsed = os.clock() - started

---------------------------------------------------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------------------------------------------------

local function CellRecords(class, tier)
	local list = {}
	for _, r in ipairs(records) do if r.class == class and r.tier == tier then list[#list + 1] = r end end
	return list
end

local function Stat(list, field)
	if #list == 0 then return 0, 0, 0 end
	local sum, lo, hi = 0, huge, -huge
	for _, r in ipairs(list) do
		local v = r[field]
		sum, lo, hi = sum + v, min(lo, v), max(hi, v)
	end
	return sum / #list, lo, hi
end

local function Number(v, digits)
	if abs(v) >= 1000 then return string.format("%.0f", v) end
	return string.format("%." .. digits .. "f", v)
end
local function Mean(list, field, digits) return Number((Stat(list, field)), digits) end
local function Spread(list, field, digits)
	local mean, lo, hi = Stat(list, field)
	return string.format("%s (%s-%s)", Number(mean, digits), Number(lo, digits), Number(hi, digits))
end

-- columns: { header, function(list) -> text }
local function Table(columns)
	local out = {}
	local head, rule = {}, {}
	for _, column in ipairs(columns) do head[#head + 1], rule[#rule + 1] = column[1], "---:" end
	out[1] = "| class | tier | n | " .. table.concat(head, " | ") .. " |"
	out[2] = "| --- | ---: | ---: | " .. table.concat(rule, " | ") .. " |"
	for _, class in ipairs(Style.CLASS_ORDER) do
		for _, tier in ipairs(TIERS) do
			local list = CellRecords(class, tier)
			local cells = {}
			for _, column in ipairs(columns) do cells[#cells + 1] = #list > 0 and column[2](list) or "-" end
			out[#out + 1] = string.format("| %s | %d | %d | %s |", class, tier, #list, table.concat(cells, " | "))
		end
	end
	return table.concat(out, "\n")
end

local function Sum(list, field)
	local total = 0
	for _, r in ipairs(list) do total = total + r[field] end
	return total
end

---------------------------------------------------------------------------------------------------------------------
-- Version 2 (gen=2 and gen=both): tanks through Foundry.Brief, Designer.Choose and Pack.Design, measured the same way, and
-- with gen=both paired with today's tanks of the same tier and seed. Measuring only: no thresholds are applied here.
---------------------------------------------------------------------------------------------------------------------

-- Today's role armour (Slabs.ARMOUR_MM) as a need in mm along front, rear, side, top and belly: the need version 1's tight
-- wrap is costed at, so both versions' waste is armour as built over the tight wrap's armour at the same needs.
local V1_NEED = { front = Slabs.ARMOUR_MM.front, rear = Slabs.ARMOUR_MM.rear, side = Slabs.ARMOUR_MM.side, top = Slabs.ARMOUR_MM.roof,
	belly = Slabs.ARMOUR_MM.belly }
local FILL_AGREE = 0.01 -- the share within which design.fill and the fill recomputed here must agree
local PERCENTILE_LOW, PERCENTILE_HIGH = 0.1, 0.9

-- A packer box ({ min, max }) as a scorecard box ({ x0, x1, ... }).
local function FromPackBox(box)
	return { x0 = box.min.x, x1 = box.max.x, y0 = box.min.y, y1 = box.max.y, z0 = box.min.z, z1 = box.max.z }
end

local function PackBoxVolume(box)
	return max(0, box.max.x - box.min.x) * max(0, box.max.y - box.min.y) * max(0, box.max.z - box.min.z)
end

-- The bounds of a list of packer boxes, as a packer box.
local function PackBounds(boxes)
	local lo, hi = { x = huge, y = huge, z = huge }, { x = -huge, y = -huge, z = -huge }
	for _, box in ipairs(boxes) do
		for _, axis in ipairs({ "x", "y", "z" }) do lo[axis], hi[axis] = min(lo[axis], box.min[axis]), max(hi[axis], box.max[axis]) end
	end
	return { min = lo, max = hi }
end

-- The volume of a packer box clipped to another.
local function ClippedVolume(box, clip)
	local lo, hi = {}, {}
	for _, axis in ipairs({ "x", "y", "z" }) do lo[axis], hi[axis] = max(box.min[axis], clip.min[axis]), min(box.max[axis], clip.max[axis]) end
	return PackBoxVolume({ min = lo, max = hi })
end

-- Today's tank at this tier and seed (Measure), with its waste: the armour volume over the armour its tight wrap would
-- need at today's role armour (V1_NEED).
local function MeasureV1Tank(tier, seed)
	local r = Measure("tank", tier, seed)
	local design = Layout.Fit(Style.Vehicle(seed, { class = "tank", tier = tier }), FIT_TIER)
	local shape = Style.Shape(design, tier)
	local hullBoxes, turretBoxes = GroupParts(Layout.Parts(design, shape), shape.Hy)
	local _, _, _, hullWrap = Wrap("hullWrap", hullBoxes)
	local _, _, _, turretWrap = Wrap("turretWrap", turretBoxes)
	r.wrapArmour = (hullWrap and TW.Form.Cost(hullWrap, V1_NEED) or 0) + (turretWrap and TW.Form.Cost(turretWrap, V1_NEED) or 0)
	r.waste = r.wrapArmour > 0 and r.armourVolume / r.wrapArmour or 0
	r.gen = 1
	return r
end

-- A version 2 tank: the record, or nil and why it was refused.
local function MeasureV2Tank(tier, seed)
	local recipe = { Class = "tank", Seed = seed, Tier = tier }
	local choice, whyChoice = TW.Designer.Choose(TW.Foundry.Brief(recipe))
	if not choice then return nil, "designer: " .. tostring(whyChoice) end
	local design, whyDesign = TW.Pack.Design(choice, { seed = seed })
	if not design then return nil, "packer: " .. tostring(whyDesign) end
	local r = { class = "tank", tier = tier, seed = seed, gen = 2, problems = 0 }
	for _, problem in ipairs(design.problems or {}) do
		if not problem.warn then r.problems = r.problems + 1 end
	end

	-- armour: the shells moved into the generator's frame (as Foundry.DupeV2 does), their slabs and props
	local move = TW.Chassis.FromPack(design).move
	local bodies = {}
	for _, item in ipairs({ { design.hull.shell, "hull" }, { design.turret.shell, "turret" } }) do
		local faces = {}
		for i, face in ipairs(item[1].faces) do
			local copy, corners = {}, {}
			for key, value in pairs(face) do copy[key] = value end
			for j, corner in ipairs(face.corners) do corners[j] = move(corner) end
			copy.corners = corners
			faces[i] = copy
		end
		bodies[#bodies + 1] = { name = item[2], faces = faces }
	end
	local slabs = Slabs.Build(bodies)
	r.slabs, r.props = #slabs, #Slabs.PropSpecs(Slabs.Pack(slabs))
	r.armourArea, r.armourVolume = 0, 0
	for _, body in ipairs(bodies) do
		for _, face in ipairs(body.faces) do
			r.armourArea = r.armourArea + face.area
			r.armourVolume = r.armourVolume + face.area * face.thickness
		end
	end
	r.armourTonnes = r.armourVolume * LITRES_PER_CUBIC_INCH * RHA_KG_PER_LITRE / 1000

	-- space: the wraps' volume (the armour's inside), the parts' boxes and the voids, and the fill share
	local hullInner, turretInner = Plates.Volume(design.hull.wrap), Plates.Volume(design.turret.wrap)
	r.innerVolume = abs(hullInner) + abs(turretInner)
	r.partsVolume = 0
	for _, part in ipairs(design.parts) do r.partsVolume = r.partsVolume + PackBoxVolume(part.box) end
	for _, void in ipairs(design.voids or {}) do r.partsVolume = r.partsVolume + PackBoxVolume(PackBounds(void.sweep)) end
	r.fill = r.innerVolume > 0 and r.partsVolume / r.innerVolume or 0
	-- the packer's fill (design.fill) recomputed from the boxes: hull parts clipped to the hull's inner box; turret parts (their
	-- cover where they have one) and voids clipped to the turret's inner box above its deck
	local inner, turret = design.hull.inner, design.turret
	local turretClip = { min = { x = turret.inner.min.x, y = turret.deck, z = turret.inner.min.z }, max = turret.inner.max }
	local hullTaken, turretTaken = 0, 0
	for _, part in ipairs(design.parts) do
		if part.mount == "hull" then
			hullTaken = hullTaken + ClippedVolume(part.box, inner)
		else
			turretTaken = turretTaken + ClippedVolume(part.cover and part.cover[1] and PackBounds(part.cover) or part.box, turretClip)
		end
	end
	for _, void in ipairs(design.voids or {}) do turretTaken = turretTaken + ClippedVolume(PackBounds(void.sweep), turretClip) end
	r.fillHull, r.fillTurret = design.fill.hull, design.fill.turret
	r.fillHullHere = hullInner > 0 and hullTaken / hullInner or 0
	r.fillTurretHere = turretInner > 0 and turretTaken / turretInner or 0
	r.fillAgrees = abs(r.fillHullHere - r.fillHull) <= FILL_AGREE * max(abs(r.fillHull), 1e-9)
		and abs(r.fillTurretHere - r.fillTurret) <= FILL_AGREE * max(abs(r.fillTurret), 1e-9)

	-- waste: the armour over the armour of today's tight wrap of the same boxes at the same needs
	local hullBoxes, turretBoxes = {}, {}
	for _, box in ipairs(design.hull.boxes) do hullBoxes[#hullBoxes + 1] = FromPackBox(box) end
	for _, box in ipairs(design.turret.boxes) do turretBoxes[#turretBoxes + 1] = FromPackBox(box) end
	local _, _, _, hullWrap = Wrap("hullWrap", hullBoxes)
	local _, _, _, turretWrap = Wrap("turretWrap", turretBoxes)
	r.wrapArmour = (hullWrap and TW.Form.Cost(hullWrap, design.hull.need) or 0) + (turretWrap and TW.Form.Cost(turretWrap, design.turret.need) or 0)
	r.waste = r.wrapArmour > 0 and r.armourVolume / r.wrapArmour or 0

	-- mass, and mass per unit of protection (the hull's front need, mm)
	r.massTonnes = design.mass.total / 1000
	r.frontNeed = design.hull.need.front
	r.tonnesPerMm = r.frontNeed > 0 and r.massTonnes / r.frontNeed or 0
	return r
end

-- The value at a share of a sorted list (nearest rank).
local function Percentile(sorted, share)
	return sorted[math.max(1, math.min(#sorted, math.ceil(share * #sorted)))]
end

local function SortedOf(list, field)
	local values = {}
	for i, r in ipairs(list) do values[i] = r[field] end
	table.sort(values)
	return values
end

-- A table over the tank tiers: columns { header, function(list) -> text }.
local function TierTable(list, columns)
	local out = {}
	local head, rule = {}, {}
	for _, column in ipairs(columns) do head[#head + 1], rule[#rule + 1] = column[1], "---:" end
	out[1] = "| tier | n | " .. table.concat(head, " | ") .. " |"
	out[2] = "| ---: | ---: | " .. table.concat(rule, " | ") .. " |"
	for _, tier in ipairs(TIERS) do
		local cell = {}
		for _, r in ipairs(list) do if r.tier == tier then cell[#cell + 1] = r end end
		local cells = {}
		for _, column in ipairs(columns) do cells[#cells + 1] = #cell > 0 and column[2](cell) or "-" end
		out[#out + 1] = string.format("| %d | %d | %s |", tier, #cell, table.concat(cells, " | "))
	end
	return table.concat(out, "\n")
end

local function RunVersionTwo()
	for _, name in ipairs({ "sv_toolkit", "sv_form", "sv_designer", "sv_pack", "sv_foundry" }) do dofile("lua/tw/" .. name .. ".lua") end
	local begun = os.clock()
	local v1, v2, refusals, thrown = {}, {}, {}, {}
	for _, tier in ipairs(TIERS) do
		for seed = firstSeed, firstSeed + seedCount - 1 do
			if gen == "both" then
				local ok, result = pcall(MeasureV1Tank, tier, seed)
				if ok then v1[#v1 + 1] = result else thrown[#thrown + 1] = string.format("v1 tier %d seed %d: %s", tier, seed, tostring(result)) end
			end
			local ok, result, why = pcall(MeasureV2Tank, tier, seed)
			if not ok then
				thrown[#thrown + 1] = string.format("v2 tier %d seed %d: %s", tier, seed, tostring(result))
			elseif result then
				v2[#v2 + 1] = result
			else
				refusals[#refusals + 1] = string.format("tier %d seed %d: %s", tier, seed, tostring(why))
			end
		end
	end

	local out = {}
	local function Put(text) out[#out + 1] = text or "" end
	local common = {
		{ "slabs", function(l) return Mean(l, "slabs", 0) end },
		{ "props", function(l) return Mean(l, "props", 1) end },
		{ "armour vol", function(l) return Mean(l, "armourVolume", 0) end },
		{ "armour t", function(l) return Spread(l, "armourTonnes", 1) end },
		{ "fill", function(l) return Spread(l, "fill", 2) end },
		{ "waste", function(l) return Spread(l, "waste", 2) end },
	}
	Put("# Vehicle scorecard: version 2 tanks" .. (gen == "both" and " paired with today's" or ""))
	Put()
	Put(string.format("Class tank, tiers 0-3, seeds %d-%d per tier. Units: 1 unit = 1 inch; volumes in cubic inches. Cells are mean with (min-max) where a spread matters. "
		.. "Armour is the sum over the shell faces of area times slab thickness, as RHA at 7.84 g/cm3. Waste is that armour volume over the armour volume "
		.. "of the plane-cut tight wrap of the same boxes at the same needs (version 1 at its role armour, version 2 at its design's needs); 1.00 = no waste, "
		.. "and below 1 means the wrap here is looser than the shell. Fill: version 1 is its grown part boxes over the interior after the plates; version 2 is "
		.. "its part boxes and voids over the volume inside its wraps.", firstSeed, firstSeed + seedCount - 1))
	if gen == "both" then
		Put()
		Put("## Today's tanks (gen=1)")
		Put()
		Put(TierTable(v1, common))
	end
	Put()
	Put("## Version 2 tanks (gen=2)")
	Put()
	Put(TierTable(v2, common))
	Put()
	Put(TierTable(v2, {
		{ "inner vol", function(l) return Mean(l, "innerVolume", 0) end },
		{ "parts vol", function(l) return Mean(l, "partsVolume", 0) end },
		{ "fill hull", function(l) return Spread(l, "fillHull", 2) end },
		{ "fill turret", function(l) return Spread(l, "fillTurret", 2) end },
		{ "fill agrees", function(l)
			local agree = 0
			for _, r in ipairs(l) do if r.fillAgrees then agree = agree + 1 end end
			return string.format("%d/%d", agree, #l)
		end },
		{ "mass t", function(l) return Spread(l, "massTonnes", 1) end },
		{ "t per mm front", function(l) return Spread(l, "tonnesPerMm", 3) end },
		{ "problems", function(l) return Mean(l, "problems", 1) end },
	}))
	Put()
	Put(string.format("Fill agrees: design.fill (hull and turret) and the same share recomputed here from the boxes, within %d %%.", FILL_AGREE * 100))
	if gen == "both" then
		Put()
		Put("## Paired (v2 / v1)")
		Put()
		Put("Per tier, over the seeds both versions built: the median and the 10th-90th percentile of v2 over v1.")
		Put()
		Put("| tier | pairs | armour mass | waste | fill |")
		Put("| ---: | ---: | ---: | ---: | ---: |")
		local byKey = {}
		for _, r in ipairs(v1) do byKey[r.tier .. ":" .. r.seed] = r end
		for _, tier in ipairs(TIERS) do
			local ratios = { armourTonnes = {}, waste = {}, fill = {} }
			local pairCount = 0
			for _, r in ipairs(v2) do
				local old = byKey[r.tier .. ":" .. r.seed]
				if r.tier == tier and old then
					pairCount = pairCount + 1
					for field, list in next, ratios do
						if old[field] ~= 0 then list[#list + 1] = { ratio = r[field] / old[field] } end
					end
				end
			end
			local cells = {}
			for _, field in ipairs({ "armourTonnes", "waste", "fill" }) do
				local sorted = SortedOf(ratios[field], "ratio")
				cells[#cells + 1] = #sorted > 0 and string.format("%.2f (%.2f-%.2f)", Percentile(sorted, 0.5), Percentile(sorted, PERCENTILE_LOW),
					Percentile(sorted, PERCENTILE_HIGH)) or "-"
			end
			Put(string.format("| %d | %d | %s |", tier, pairCount, table.concat(cells, " | ")))
		end
	end
	Put()
	Put("## Checks")
	Put()
	Put(string.format("- Version 2 refused: %d of %d", #refusals, #TIERS * seedCount))
	for _, line in ipairs(refusals) do Put("  - " .. line) end
	Put(string.format("- Threw: %d", #thrown))
	for _, line in ipairs(thrown) do Put("  - " .. line) end
	Put()
	Put(string.format("Run time: %.1f s", os.clock() - begun))
	print(table.concat(out, "\n"))

	if jsonPath then
		local handle = assert(io.open(jsonPath, "w"))
		local rows = {}
		for _, list in ipairs({ v1, v2 }) do
			for _, r in ipairs(list) do rows[#rows + 1] = Encode(r) end
		end
		handle:write("[" .. table.concat(rows, ",\n") .. "]\n")
		handle:close()
	end
end

if gen ~= "1" then
	RunVersionTwo()
	return
end

local report = {}
local function Line(text) report[#report + 1] = text or "" end

Line("# Vehicle scorecard")
Line()
Line(string.format("Seeds %d-%d per class and tier (%d designs measured), fitted at tier %d. Units: 1 unit = 1 inch; volumes in cubic inches, areas in square inches. Cells are mean with (min-max) where a spread matters.",
	firstSeed, firstSeed + seedCount - 1, #records, FIT_TIER))
Line()
Line("## Mesh")
Line()
Line(Table({
	{ "shell tris", function(l) return Spread(l, "shellTris", 0) end },
	{ "kit tris", function(l) return Spread(l, "kitTris", 0) end },
	{ "shell faces", function(l) return Mean(l, "shellFaces", 0) end },
	{ "kit faces", function(l) return Mean(l, "kitFaces", 0) end },
	{ "fittings placed", function(l) return Mean(l, "fittings", 1) end },
	{ "fittings left off", function(l) return Spread(l, "dropped", 1) end },
	{ "bodies", function(l) return Mean(l, "bodies", 1) end },
	{ "convex", function(l) return string.format("%d/%d", Sum(l, "convex"), Sum(l, "bodies")) end },
	{ "sealed", function(l) return string.format("%d/%d", Sum(l, "sealed"), Sum(l, "bodies")) end },
}))
Line()
Line("## Armour")
Line()
Line("Armour volume is the sum over plate faces of area times the slab thickness the slabs carry (the role's armour, capped by the body's smallest extent). Mass is RHA at 7.84 g/cm3.")
Line()
Line(Table({
	{ "slabs", function(l) return Mean(l, "slabs", 0) end },
	{ "props", function(l) return Mean(l, "props", 1) end },
	{ "area", function(l) return Mean(l, "armourArea", 0) end },
	{ "volume", function(l) return Mean(l, "armourVolume", 0) end },
	{ "mass t", function(l) return Spread(l, "armourTonnes", 1) end },
}))
Line()
Line("## Space")
Line()
Line("Armoured volume is the sum of the plate bodies' volumes (overlaps between bodies counted as they are). Interior is that minus the armour volume. Parts volume is the layout's part boxes each grown by "
	.. CLEAR .. " units on every side. Fill is parts over interior. The tight wrap is the plane-cut wrap of the same parts (hull and turret groups); the ratios are the armoured volume and the armour area over the wrap's.")
Line()
Line(Table({
	{ "armoured vol", function(l) return Mean(l, "armouredVolume", 0) end },
	{ "interior vol", function(l) return Mean(l, "interiorVolume", 0) end },
	{ "parts vol", function(l) return Mean(l, "partsVolume", 0) end },
	{ "fill", function(l) return Spread(l, "fill", 2) end },
	{ "wrap vol", function(l) return Mean(l, "wrapVolume", 0) end },
	{ "volume ratio", function(l) return Spread(l, "volumeRatio", 1) end },
	{ "area ratio", function(l) return Spread(l, "areaRatio", 1) end },
}))
Line()
Line("## Checks")
Line()
local unfit, unsealed, violations, thrown = {}, 0, 0, 0
for _, r in ipairs(records) do
	if not r.fit then unfit[#unfit + 1] = string.format("%s tier %d seed %d", r.class, r.tier, r.seed) end
	unsealed = unsealed + (r.bodies - r.sealed)
	violations = violations + r.wrapViolations
end
for _, n in pairs(failures) do thrown = thrown + n end
Line(string.format("- Designs that failed to fit: %d of %d%s", #unfit, #records, #unfit > 0 and (" (" .. table.concat(unfit, "; ", 1, min(#unfit, 20)) .. (#unfit > 20 and "; ..." or "") .. ")") or ""))
Line(string.format("- Plate bodies not sealed: %d of %d", unsealed, Sum(records, "bodies")))
Line(string.format("- Wrap violations (grown box corners outside their wrap): %d", violations))
Line(string.format("- Designs that threw: %d", thrown))
for _, class in ipairs(Style.CLASS_ORDER) do
	for _, tier in ipairs(TIERS) do
		local cell = Cell(class, tier)
		if failures[cell] then Line(string.format("  - %s tier %d: %d thrown, first: %s", class, tier, failures[cell], firstError[cell])) end
	end
end
Line()
Line(string.format("Run time: %.1f s", elapsed))
print(table.concat(report, "\n"))

---------------------------------------------------------------------------------------------------------------------
-- JSON
---------------------------------------------------------------------------------------------------------------------

if jsonPath then
	local out = assert(io.open(jsonPath, "w"))
	local rows = {}
	for i, r in ipairs(records) do rows[i] = Encode(r) end
	out:write("[" .. table.concat(rows, ",\n") .. "]\n")
	out:close()
end
