-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Form: the least armour body that holds a set of boxes. The body is a bounding box cut by planes, each cut pushed against
-- the farthest box corner so every plane touches a box and no corner is left outside. Cuts are added greedily, each the
-- one that lowers the armour's cost most, until a budget of cuts is spent or the next cut saves too little.
-- Pure Lua, no engine calls. Frame as sv_style.lua: x across, y up, z forward; 1 unit = 1 inch.
TW = TW or {}
local Form = {}
TW.Form = Form

local abs, cos, floor, huge, max, min, rad, sin = math.abs, math.cos, math.floor, math.huge, math.max, math.min, math.rad, math.sin

local MM_PER_UNIT = 25.4
local ANGLE_STEP = 15 -- degrees between candidate directions in each view
local BEYOND = 1e-6 -- a body point this far past a plane means the plane cuts it (as Plates.Convex counts it)
local MIN_SAVED = 1e-9 -- a cut must lower the cost by more than this to count as a gain
local NEED_KEYS = { "front", "rear", "side", "top", "belly" }

local function Dot(n, p) return n.x * p.x + n.y * p.y + n.z * p.z end

---------------------------------------------------------------------------------------------------------------------
-- Thickness and cost
---------------------------------------------------------------------------------------------------------------------

--- The plate thickness, in units, a face with this outward normal needs. need = { front, rear, side, top, belly }: the
--- line-of-sight protection in mm asked along +z, -z, +-x, +y, -y. A face turned away from a direction needs less plate
--- for the same line of sight: thickness is the largest of need[direction] * max(0, normal . direction). need.arc (degrees,
--- optional) rates the front over every shot within that many degrees each side: a face turned within the arc takes the
--- full front, one turned past it the front times the cosine of how far past, so no shot from inside the arc meets less.
-- How much of a direction's protection a face owes: a face turned off degrees from that direction, within arc of it, owes
-- all of it (every shot from inside the arc meets the full protection); past the arc, the cosine of how far past, times
-- how level the face is.
local function Within(level, off, arc)
	local past = max(0, off - (arc or 0))
	return past < 90 and level * math.cos(math.rad(past)) or 0
end

function Form.Need(normal, need)
	local level = math.sqrt(normal.x * normal.x + normal.z * normal.z)
	local turned = math.deg(math.atan2(abs(normal.x), normal.z)) -- 0 dead ahead, 90 the beam, 180 astern
	local mm = max(need.front * Within(level, turned, need.arc), need.rear * Within(level, 180 - turned, need.rearArc),
		need.side * Within(level, abs(turned - 90), need.sideArc), need.top * max(0, normal.y), need.belly * max(0, -normal.y))
	return mm / MM_PER_UNIT
end

--- The armour a body costs, in cubic units: the sum over its faces of area times the thickness the face needs.
function Form.Cost(body, need)
	local cost = 0
	for _, face in ipairs(body.faces) do cost = cost + face.area * Form.Need(face.normal, need) end
	return cost
end

--- The role name sv_slabs.lua uses for a face: the axis its normal leans to most ("front" +z, "rear" -z, "side" +-x,
--- "roof" +y, "belly" -y). A tie goes to z, then y, then x.
function Form.Role(normal)
	local ax, ay, az = abs(normal.x), abs(normal.y), abs(normal.z)
	if az >= ax and az >= ay then return normal.z >= 0 and "front" or "rear" end
	if ay >= ax then return normal.y >= 0 and "roof" or "belly" end
	return "side"
end

---------------------------------------------------------------------------------------------------------------------
-- Directions
---------------------------------------------------------------------------------------------------------------------

local function DirKey(x, y, z) return string.format("%.6f,%.6f,%.6f", x, y, z) end

-- Every ANGLE_STEP degrees in the side (y-z), plan (x-z) and cross-section (x-y) views, without the six axis
-- directions (the bounding box is those) and without repeats.
local function DefaultDirections()
	local dirs, seen = {}, {}
	for _, s in ipairs({ 1, -1 }) do
		seen[DirKey(s, 0, 0)], seen[DirKey(0, s, 0)], seen[DirKey(0, 0, s)] = true, true, true
	end
	local function Add(x, y, z)
		x, y, z = abs(x) < 1e-12 and 0 or x, abs(y) < 1e-12 and 0 or y, abs(z) < 1e-12 and 0 or z
		local key = DirKey(x, y, z)
		if not seen[key] then seen[key], dirs[#dirs + 1] = true, { x = x, y = y, z = z } end
	end
	for deg = 0, 360 - ANGLE_STEP, ANGLE_STEP do
		local c, s = cos(rad(deg)), sin(rad(deg))
		Add(0, s, c)
		Add(s, 0, c)
		Add(c, s, 0)
	end
	return dirs
end

--- The directions a wrap tries by default: unit normals every 15 degrees in the side, plan and cross-section views,
--- not counting the six axis directions, which are the bounding box itself.
Form.DIRECTIONS = DefaultDirections()

---------------------------------------------------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------------------------------------------------

local function ValidBox(box)
	if type(box) ~= "table" or type(box.min) ~= "table" or type(box.max) ~= "table" then return false end
	for _, axis in ipairs({ "x", "y", "z" }) do
		local low, high = box.min[axis], box.max[axis]
		if type(low) ~= "number" or type(high) ~= "number" or low ~= low or high ~= high or low > high
			or abs(low) == huge or abs(high) == huge then return false end
	end
	return true
end

local function CheckOptions(boxes, opts)
	if type(boxes) ~= "table" or #boxes == 0 then return "no boxes" end
	for i, box in ipairs(boxes) do
		if not ValidBox(box) then return "box " .. i .. " is malformed" end
	end
	if type(opts) ~= "table" then return "no options" end
	if type(opts.need) ~= "table" then return "need is required" end
	for _, key in ipairs(NEED_KEYS) do
		if type(opts.need[key]) ~= "number" or opts.need[key] < 0 then return "need." .. key .. " must be a number of at least 0" end
	end
	if type(opts.budget) ~= "number" or opts.budget < 0 or opts.budget ~= floor(opts.budget) then
		return "budget must be an integer of at least 0"
	end
	if type(opts.gain) ~= "number" or opts.gain < 0 or opts.gain >= 1 then return "gain must be a number from 0 up to 1" end
	return nil
end

-- The corners of every box (and of its mirror image about x = 0 when mirrored), and the bounds they span.
local function CornersOf(boxes, mirror)
	local corners = {}
	local bounds = { x0 = huge, x1 = -huge, y0 = huge, y1 = -huge, z0 = huge, z1 = -huge }
	local function AddBox(x0, x1, box)
		for _, x in ipairs({ x0, x1 }) do
			for _, y in ipairs({ box.min.y, box.max.y }) do
				for _, z in ipairs({ box.min.z, box.max.z }) do
					corners[#corners + 1] = { x = x, y = y, z = z }
					bounds.x0, bounds.x1 = min(bounds.x0, x), max(bounds.x1, x)
					bounds.y0, bounds.y1 = min(bounds.y0, y), max(bounds.y1, y)
					bounds.z0, bounds.z1 = min(bounds.z0, z), max(bounds.z1, z)
				end
			end
		end
	end
	for _, box in ipairs(boxes) do
		AddBox(box.min.x, box.max.x, box)
		if mirror then AddBox(-box.max.x, -box.min.x, box) end
	end
	return corners, bounds
end

---------------------------------------------------------------------------------------------------------------------
-- Candidate cuts
---------------------------------------------------------------------------------------------------------------------

-- The plane with normal n pushed against the farthest corner.
local function PlaneAgainst(n, corners)
	local d = -huge
	for _, p in ipairs(corners) do d = max(d, Dot(n, p)) end
	return { n = n, d = d }
end

local function Unit(n)
	local len = math.sqrt(Dot(n, n))
	return { x = n.x / len, y = n.y / len, z = n.z / len }
end

-- The candidate cuts, in direction order: { normal, planes = { one plane, or a mirrored pair } }. A direction whose
-- mirror image was already listed is left out when mirrored: the pair covers it.
local function Candidates(directions, corners, mirror)
	local list, seen = {}, {}
	for _, dir in ipairs(directions) do
		local n = Unit(dir)
		local key = DirKey(n.x + 0, n.y + 0, n.z + 0)
		if not seen[key] then
			seen[key] = true
			local planes = { PlaneAgainst(n, corners) }
			if mirror and abs(n.x) > 1e-9 then
				local m = { x = -n.x, y = n.y, z = n.z }
				seen[DirKey(m.x + 0, m.y + 0, m.z + 0)] = true
				planes[2] = PlaneAgainst(m, corners)
			end
			list[#list + 1] = { normal = n, planes = planes }
		end
	end
	return list
end

-- Whether any body point lies past a candidate's planes, so cutting changes the body.
local function Reaches(candidate, points)
	for _, plane in ipairs(candidate.planes) do
		for _, p in ipairs(points) do
			if Dot(plane.n, p) - plane.d > BEYOND then return true end
		end
	end
	return false
end

local function BodyPoints(body)
	local points = {}
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do points[#points + 1] = p end
	end
	return points
end

---------------------------------------------------------------------------------------------------------------------
-- The wrap
---------------------------------------------------------------------------------------------------------------------

-- The body the planes leave of the box, and its cost, with the candidate's planes added on the end of the list.
local function TryCut(name, planes, candidate, box, need)
	local count = #planes
	for _, plane in ipairs(candidate.planes) do planes[#planes + 1] = plane end
	local body = TW.Plates.Convex(name, planes, box)
	for i = #planes, count + 1, -1 do planes[i] = nil end
	if not body then return nil end
	return body, Form.Cost(body, need)
end

-- The candidate that lowers the cost most (the first of equals), with its body and cost; dropped candidates are
-- marked dead when they cannot cut the body (a body only shrinks, so they never will).
local function BestCut(state, candidates, dead)
	local points = BodyPoints(state.body)
	local best
	for i, candidate in ipairs(candidates) do
		if not dead[i] then
			if not Reaches(candidate, points) then
				dead[i] = true
			else
				local body, cost = TryCut(state.name, state.planes, candidate, state.box, state.need)
				if body and (not best or state.cost - cost > best.saved) then
					best = { index = i, candidate = candidate, body = body, cost = cost, saved = state.cost - cost }
				end
			end
		end
	end
	return best
end

local function Finish(body, need)
	for _, face in ipairs(body.faces) do
		face.role = Form.Role(face.normal)
		face.need = Form.Need(face.normal, need)
	end
	return body
end

--- The least armour body that holds the boxes. boxes = { { min = { x, y, z }, max = { x, y, z } }, ... }: what must be
--- inside, clearances already added. opts = { need = { front, rear, side, top, belly }, budget = most cuts to add to the
--- bounding box (a mirrored pair is one), gain = stop when the best next cut lowers the cost by less than this share of
--- the current cost (0 up to 1), mirror = the body is symmetric about x = 0 (default true; boxes are mirrored first and
--- cuts with an x part come in mirrored pairs), directions = unit normals to try (default Form.DIRECTIONS) }.
--- need, budget and gain are required. Returns body, info: body is a Plates body whose faces also carry role (Form.Role)
--- and need (their thickness in units); info = { cuts, planes = planes in use (the box's six and each cut's), boxCost,
--- cost, steps = { { normal, saved }, ... } in the order added }. Returns nil, reason on bad input.
function Form.Wrap(name, boxes, opts)
	local reason = CheckOptions(boxes, opts)
	if reason then return nil, reason end
	local mirror = opts.mirror ~= false
	local corners, bounds = CornersOf(boxes, mirror)
	local box = bounds
	local state = { name = name, planes = {}, box = box, need = opts.need }
	state.body = TW.Plates.Convex(name, {}, box)
	if not state.body then return nil, "the boxes have no volume" end
	state.cost = Form.Cost(state.body, opts.need)
	local info = { cuts = 0, planes = 6, boxCost = state.cost, steps = {} }
	local candidates, dead = Candidates(opts.directions or Form.DIRECTIONS, corners, mirror), {}
	while info.cuts < opts.budget do
		if opts.yield then opts.yield() end -- optional: a live build's yield (TW.Yield) between cuts
		local best = BestCut(state, candidates, dead)
		if not best or best.saved <= MIN_SAVED or best.saved < opts.gain * state.cost then break end
		for _, plane in ipairs(best.candidate.planes) do state.planes[#state.planes + 1] = plane end
		dead[best.index] = true
		state.body, state.cost = best.body, best.cost
		info.cuts, info.planes = info.cuts + 1, info.planes + #best.candidate.planes
		info.steps[#info.steps + 1] = { normal = best.candidate.normal, saved = best.saved }
	end
	info.cost = state.cost
	return Finish(state.body, opts.need), info
end

---------------------------------------------------------------------------------------------------------------------
-- The armour's outer body
---------------------------------------------------------------------------------------------------------------------

local SHELL_MARGIN = 1 -- how far the cutting box reaches past the moved planes
local SAME_PLANE = 1e-6

-- The planes of a body's faces, coplanar faces once, each moved out by the thickness it needs.
local function MovedPlanes(body, need)
	local planes, seen, largest = {}, {}, 0
	for _, face in ipairs(body.faces) do
		local n = face.normal
		local thickness = Form.Need(n, need)
		local d = Dot(n, face.corners[1]) + thickness
		local key = string.format("%d,%d,%d,%d", floor(n.x * 1e5 + 0.5), floor(n.y * 1e5 + 0.5), floor(n.z * 1e5 + 0.5), floor(d * 1e4 + 0.5))
		if not seen[key] then
			seen[key] = true
			planes[#planes + 1] = { n = { x = n.x, y = n.y, z = n.z }, d = d }
		end
		largest = max(largest, thickness)
	end
	return planes, largest
end

local function BodyBounds(body, margin)
	local box = { x0 = huge, x1 = -huge, y0 = huge, y1 = -huge, z0 = huge, z1 = -huge }
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do
			box.x0, box.x1 = min(box.x0, p.x - margin), max(box.x1, p.x + margin)
			box.y0, box.y1 = min(box.y0, p.y - margin), max(box.y1, p.y + margin)
			box.z0, box.z1 = min(box.z0, p.z - margin), max(box.z1, p.z + margin)
		end
	end
	return box
end

-- How many of the wrap's faces have no face in the outer body with the same normal on the wrap's plane moved out.
local function LostFaces(body, outer, need)
	local lost = 0
	for _, face in ipairs(body.faces) do
		local n = face.normal
		local d = Dot(n, face.corners[1]) + Form.Need(n, need)
		local found = false
		for _, other in ipairs(outer.faces) do
			local m = other.normal
			if abs(m.x - n.x) <= SAME_PLANE and abs(m.y - n.y) <= SAME_PLANE and abs(m.z - n.z) <= SAME_PLANE
				and abs(Dot(m, other.corners[1]) - d) <= SAME_PLANE then
				found = true
				break
			end
		end
		if not found then lost = lost + 1 end
	end
	return lost
end

--- The armour's outer body for a wrap: each face's plane moved out by the thickness the face needs (Form.Need), so that
--- plates thickened inward from it end on the wrap. Faces carry role and need as Form.Wrap's do. Returns outer, lost:
--- lost is how many of the wrap's faces have no face in the outer body (a thick face between thin ones can shrink to
--- nothing when the planes move). Returns nil, reason on bad input.
function Form.Shell(body, need)
	if type(body) ~= "table" or type(body.faces) ~= "table" or #body.faces < 4 then return nil, "no body" end
	if type(need) ~= "table" then return nil, "need is required" end
	for _, key in ipairs(NEED_KEYS) do
		if type(need[key]) ~= "number" or need[key] < 0 then return nil, "need." .. key .. " must be a number of at least 0" end
	end
	local planes, largest = MovedPlanes(body, need)
	local outer = TW.Plates.Convex(body.name, planes, BodyBounds(body, largest + SHELL_MARGIN))
	if not outer then return nil, "the moved planes leave nothing" end
	return Finish(outer, need), LostFaces(body, outer, need)
end
