-- ACF switches off a part that pokes into another (acf/combat/overlap_check_sv.lua: points sampled inside one ACF
-- entity's mesh, shrunk by ACF.OverlapInset, traced into the others). This finds the same on a dupe before it is pasted,
-- with each part's collision convexes (sv_fit_table.lua; a crate is a box). The turret, controller and baseplate are exempt, as in ACF.
-- Pure: TW.Fit.Overlaps(dupe) -> { { a, b, ia, ib, depth } }, TW.Fit.Settle(dupe, keep) -> the pairs left
TW = TW or {}
local Fit = TW.Fit or {}
TW.Fit = Fit

local abs, max, min, sqrt = math.abs, math.max, math.min, math.sqrt
local INSET = 0.5
-- A moved part keeps this much air: these meshes are not ACF's own to the last fraction of a unit (a thin coax within
-- INSET of a screen here was still switched off in game).
local AIR = 0.75
local CM_PER_INCH = 2.54

-- A convex: { points = { { x, y, z } }, normals, lo, hi }, each face's direction listed once.
local function Add(list, seen, x, y, z)
	local length = sqrt(x * x + y * y + z * z)
	if length < 1e-4 then return end
	x, y, z = x / length, y / length, z / length
	if x < -1e-3 or (abs(x) <= 1e-3 and (y < -1e-3 or (abs(y) <= 1e-3 and z < 0))) then x, y, z = -x, -y, -z end
	local key = string.format("%.1f %.1f %.1f", x, y, z)
	if not seen[key] then seen[key], list[#list + 1] = true, { x, y, z } end
end

local function Convex(points, faces)
	local c = { points = points, normals = {}, lo = { 1e9, 1e9, 1e9 }, hi = { -1e9, -1e9, -1e9 } }
	local normal = {}
	for f = 1, #faces, 3 do
		local a, b, d = points[faces[f]], points[faces[f + 1]], points[faces[f + 2]]
		local ux, uy, uz, vx, vy, vz = b[1] - a[1], b[2] - a[2], b[3] - a[3], d[1] - a[1], d[2] - a[2], d[3] - a[3]
		Add(c.normals, normal, uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx)
	end
	for _, p in ipairs(points) do
		for k = 1, 3 do c.lo[k], c.hi[k] = min(c.lo[k], p[k]), max(c.hi[k], p[k]) end
	end
	return c
end

local BOX_FACES = { 1, 2, 3, 2, 4, 3, 5, 7, 6, 6, 7, 8, 1, 5, 2, 2, 5, 6, 3, 4, 7, 4, 8, 7, 1, 3, 5, 3, 7, 5, 2, 6, 4, 4, 6, 8 }
local function BoxMesh(x, y, z)
	local points = {}
	for i = 0, 7 do points[i + 1] = { i % 2 == 0 and -x or x, math.floor(i / 2) % 2 == 0 and -y or y, i < 4 and -z or z } end
	return { { points = points, faces = BOX_FACES } }
end

-- The part's mesh in its own frame and the scale ACF gives it.
local function Mesh(e)
	local data = e.ACF_UserData or {}
	if e.Class == "acf_ammo" then
		local round, weapon = data.AmmoType and data.AmmoType.Data, data.Weapon
		if not (round and round.RoundLength and weapon) then return nil end
		local case = 1.37
		for _, gun in pairs(TW.Chassis.GUNS) do if gun.weapon == weapon.Type then case = gun.case end end
		local length, wide = round.RoundLength / CM_PER_INCH, weapon.Data.Caliber / 25.4 * case
		return BoxMesh(data.CrateProjectilesX * length / 2, data.CrateProjectilesY * wide / 2, data.CrateProjectilesZ * wide / 2), 1
	end
	local hulls = TW.FitHulls and TW.FitHulls[e.Model]
	if not hulls then return nil end
	local convexes = {}
	for i, hull in ipairs(hulls) do
		local points = {}
		for p = 1, #hull.points, 3 do points[#points + 1] = { hull.points[p], hull.points[p + 1], hull.points[p + 2] } end
		convexes[i] = { points = points, faces = hull.faces }
	end
	local scale = 1
	if e.Class == "acf_turret_motor" then scale = data.CompSize or 1 end
	if e.Class == "acf_gun" then
		for class, gun in pairs(TW.Chassis.GUNS) do
			if gun.model == e.Model and class ~= "supply" then scale = data.Weapon.Data.Caliber / gun.base end
		end
	end
	return convexes, scale
end

--- The part's convexes in the dupe's frame, or nil for a part the check does not know.
function Fit.Convexes(e)
	local mesh, scale = Mesh(e)
	local at = e.PhysicsObjects and e.PhysicsObjects[0]
	if not (mesh and at) then return nil end
	local yaw = math.rad(at.Angle and at.Angle.y or 0)
	local c, s, p = math.cos(yaw), math.sin(yaw), at.Pos
	local out = {}
	for i, convex in ipairs(mesh) do
		local points = {}
		for k, q in ipairs(convex.points) do
			local x, y = q[1] * scale, q[2] * scale
			points[k] = { p.x + x * c - y * s, p.y + x * s + y * c, p.z + q[3] * scale }
		end
		out[i] = Convex(points, convex.faces)
	end
	return out
end

local function Span(points, x, y, z)
	local lo, hi = 1e9, -1e9
	for i = 1, #points do
		local p = points[i]
		local d = p[1] * x + p[2] * y + p[3] * z
		if d < lo then lo = d end
		if d > hi then hi = d end
	end
	return lo, hi
end

-- How deep two convexes reach into each other: the least overlap along their face normals (nil once it is
-- `limit` or less; a limit under zero asks for that much air between them).
-- Edge pairs are not tried: they can only find less overlap, at twenty times the cost, so this errs towards clear room.
local function Depth(a, b, limit)
	for k = 1, 3 do
		if min(a.hi[k], b.hi[k]) - max(a.lo[k], b.lo[k]) <= limit then return nil end
	end
	local depth = 1e9
	local function Try(x, y, z)
		local alo, ahi = Span(a.points, x, y, z)
		local blo, bhi = Span(b.points, x, y, z)
		depth = min(depth, min(ahi - blo, bhi - alo))
		return depth > limit
	end
	for _, n in ipairs(a.normals) do if not Try(n[1], n[2], n[3]) then return nil end end
	for _, n in ipairs(b.normals) do if not Try(n[1], n[2], n[3]) then return nil end end
	return depth
end

-- The same convexes moved: a slide changes none of a convex's face directions.
local function Slid(convexes, x, y, z)
	local out = {}
	for i, c in ipairs(convexes) do
		local points = {}
		for k, p in ipairs(c.points) do points[k] = { p[1] + x, p[2] + y, p[3] + z } end
		out[i] = { points = points, normals = c.normals,
			lo = { c.lo[1] + x, c.lo[2] + y, c.lo[3] + z }, hi = { c.hi[1] + x, c.hi[2] + y, c.hi[3] + z } }
	end
	return out
end

local function Name(e)
	local data = e.ACF_UserData or {}
	return (e.Class:gsub("^acf_", "")) .. (data.CrewTypeID and " " .. data.CrewTypeID or data.Weapon and " " .. data.Weapon.Data.Caliber or "")
end

-- The deepest any convex of one part reaches into one of the other, past limit (INSET: what ACF lets pass), or 0.
local function Reaching(a, b, limit)
	local depth = 0
	for _, x in ipairs(a) do
		for _, y in ipairs(b) do
			local d = Depth(x, y, limit or INSET)
			if d then depth = max(depth, limit and limit < 0 and 1 or d) end
		end
	end
	return depth
end

-- The ids of the parts with a shape, in order, and each one's convexes.
local function Parts(dupe)
	local ids, parts = {}, {}
	for id, e in pairs(dupe.Entities) do
		local convexes = Fit.Convexes(e)
		if convexes then ids[#ids + 1], parts[id] = id, convexes end
	end
	table.sort(ids)
	return ids, parts
end

--- Every pair of parts that reach into each other by more than ACF allows.
function Fit.Overlaps(dupe)
	local ids, parts = Parts(dupe)
	local found = {}
	for i = 1, #ids do
		for j = i + 1, #ids do
			local depth = Reaching(parts[ids[i]], parts[ids[j]])
			if depth > 0 then
				found[#found + 1] = { a = Name(dupe.Entities[ids[i]]), b = Name(dupe.Entities[ids[j]]), ia = ids[i], ib = ids[j], depth = depth }
			end
		end
		if TW.Yield then TW.Yield() end
	end
	return found
end

-- Which part of a clashing pair gives way (the first of these that is in it), and how far it may be moved.
local GIVES = { "acf_turret_gyro", "acf_turret_motor", "acf_turret_controller", "acf_crew", "acf_ammo" }
local REACH = { acf_turret_gyro = 24, acf_turret_motor = 21, acf_turret_controller = 18, acf_crew = 9, acf_ammo = 9 }
local STEP = 1.5

local offsets = {} -- reach -> every step of a lattice within it, nearest first
local function Offsets(reach)
	if offsets[reach] then return offsets[reach] end
	local list, n = {}, math.floor(reach / STEP)
	for i = -n, n do
		for j = -n, n do
			for k = -n, n do
				local x, y, z = i * STEP, j * STEP, k * STEP
				local d = x * x + y * y + z * z
				if d > 0 and d <= reach * reach then list[#list + 1] = { x, y, z, d } end
			end
		end
	end
	table.sort(list, function(a, b)
		if a[4] ~= b[4] then return a[4] < b[4] end
		if a[1] ~= b[1] then return a[1] < b[1] end
		if a[2] ~= b[2] then return a[2] < b[2] end
		return a[3] < b[3]
	end)
	offsets[reach] = list
	return list
end

-- ACF's own placement rules for the parts that move: a motor stays by its drive (acf_turret_motor ValidatePlacement:
-- within ring radius * 1.2 + 12 + size * 7.5 across the axis, 12 along it), a hull gunner's screen stays in the gunner's
-- view cone (acf_turret_controller: 60 degrees of dead ahead).
local function Allowed(dupe, id, pos)
	local e = dupe.Entities[id]
	if e.Class == "acf_turret_motor" then
		for _, drive in pairs(dupe.Entities) do
			local data = drive.ACF_UserData
			if drive.Class == "acf_turret" and data and data.Motor == id then
				local at = drive.PhysicsObjects[0].Pos
				local x, y, z = pos.x - at.x, pos.y - at.y, pos.z - at.z
				local reach = (data.RingSize / 2) * 1.2 + 11 + (e.ACF_UserData.CompSize or 1) * 7.5
				if drive.Model == "models/acf/core/t_ring.mdl" then return sqrt(x * x + y * y) <= reach and abs(z) <= 11 end
				return abs(x) <= 11 and sqrt(y * y + z * z) <= reach
			end
		end
	elseif e.Class == "acf_turret_controller" then
		local crew = dupe.Entities[e.ACF_UserData.Crew]
		if crew then
			local at = crew.PhysicsObjects[0].Pos
			local eye = TW.Chassis.SEATED[1]
			for _, seated in ipairs(TW.Chassis.SEATED) do if seated.model == crew.Model then eye = seated end end
			local x, y, z = pos.x - at.x, pos.y - at.y - eye.eyeY, pos.z - at.z - eye.eyeZ
			return y > 0 and y / sqrt(x * x + y * y + z * z) >= 0.56
		end
	end
	return true
end

--- Moves parts that ACF would switch off to the nearest place that is clear of every other, in place. Returns the pairs
--- that could not be parted. keep(id, pos), when given, refuses a place by returning false (a box must stay in its armour).
function Fit.Settle(dupe, keep)
	local found = Fit.Overlaps(dupe)
	if #found == 0 then return found end
	local ids, parts = Parts(dupe)
	local function Move(id, partner, limit)
		local e = dupe.Entities[id]
		local at = e.PhysicsObjects[0]
		local from, home, blocker = at.Pos, parts[id], partner
		for i, o in ipairs(Offsets(REACH[e.Class])) do
			local pos = Vector(from.x + o[1], from.y + o[2], from.z + o[3])
			if Allowed(dupe, id, pos) and (not keep or keep(id, pos)) then
				local moved = Slid(home, o[1], o[2], o[3])
				-- the part that stopped the last place is tried first: neighbouring places usually meet it too
				if Reaching(moved, parts[blocker], limit) == 0 then
					local clear = true
					for _, other in ipairs(ids) do
						if other ~= id and Reaching(moved, parts[other], limit) > 0 then clear, blocker = false, other break end
					end
					if clear then at.Pos, parts[id] = pos, moved return true end
				end
			end
			if TW.Yield and i % 32 == 0 then TW.Yield() end
		end
		return false
	end
	for _, class in ipairs(GIVES) do
		for _, pair in ipairs(found) do
			for _, id in ipairs({ pair.ia, pair.ib }) do
				local other = id == pair.ia and pair.ib or pair.ia
				if dupe.Entities[id].Class == class and Reaching(parts[id], parts[other]) > 0 and not Move(id, other, -AIR) then Move(id, other, INSET) end
			end
		end
	end
	return Fit.Overlaps(dupe)
end

return Fit
