-- Structures: everything a side builds, as data. A structure is a list of box pieces around an origin, each piece
-- appearing at one stage of the build (plan, foundation, frame, walls, done). Work paid in raises the stage; a broken
-- piece drops the structure below that piece's stage, and a broken foundation leaves a ruin. Footprints are oriented
-- rectangles, so every placement asks one overlap test. Pure Lua: no engine calls (the entity is built from this).
TW = TW or {}
local S = TW.Structure or {}
TW.Structure = S

S.STAGES = { "plan", "foundation", "frame", "walls", "done" }
S.MAX_PIECES, S.MAX_HALF, S.MIN_HALF, S.MAX_OFFSET, S.MAX_HP = 64, 2048, 1, 4096, 1e6
S.MAX_DOORS, S.MIN_DOOR = 4, 16 -- doors a structure may hold, and the narrowest or lowest gap one fills
S.ROUTE_MARGIN = 16 -- routes keep this far (units) off a structure's footprint: half a soldier's hull
local DONE, FOUNDATION = #S.STAGES, 2
local abs, cos, sin, rad, min, max, floor, ceil = math.abs, math.cos, math.sin, math.rad, math.min, math.max, math.floor, math.ceil

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local function Clamp(v, lo, hi, def) if not Finite(v) then return def end return min(hi, max(lo, v)) end

--- A structure from Def { Kind, Owner, Cost, X, Y, Z, Yaw, Pieces = { { X, Y, Z, HX, HY, HZ, Stage, HP } } }, or nil
--- when the origin is not a finite position or no piece is given. Every field is bounded; at most MAX_PIECES pieces.
function S.New(def)
	if type(def) ~= "table" or type(def.Pieces) ~= "table" or #def.Pieces == 0 then return nil end
	if not (Finite(def.X) and Finite(def.Y) and Finite(def.Z)) then return nil end
	local st = { Kind = type(def.Kind) == "string" and def.Kind or "work", Owner = def.Owner, X = def.X, Y = def.Y, Z = def.Z,
		Yaw = Clamp(def.Yaw, -360, 360, 0), Cost = Clamp(def.Cost, 1, 1e7, 100), Stage = 1, Progress = 0, Pieces = {},
		Drop = Clamp(def.Drop, 0, S.MAX_OFFSET, 0), -- the kit's plinth depth, networked so clients build the same slab
		Style = type(def.Style) == "string" and #def.Style <= 16 and def.Style or nil, Seed = floor(Clamp(def.Seed, 0, 65535, 0)) } -- the side's build
	st.Doors = {}
	for _, d in ipairs(type(def.Doors) == "table" and def.Doors or {}) do
		if #st.Doors >= S.MAX_DOORS then break end
		if type(d) == "table" and Finite(d.X) and Finite(d.Y) and Finite(d.W) and Finite(d.H) then
			st.Doors[#st.Doors + 1] = { X = Clamp(d.X, -S.MAX_OFFSET, S.MAX_OFFSET, 0), Y = Clamp(d.Y, -S.MAX_OFFSET, S.MAX_OFFSET, 0),
				Z = Clamp(d.Z, -S.MAX_OFFSET, S.MAX_OFFSET, 0), W = Clamp(d.W, S.MIN_DOOR, S.MAX_HALF, S.MIN_DOOR),
				H = Clamp(d.H, S.MIN_DOOR, S.MAX_HALF, S.MIN_DOOR), Yaw = Clamp(d.Yaw, -360, 360, 0), Group = Finite(d.Group) and floor(Clamp(d.Group, 0, 255, 0)) or nil }
		end
	end
	for i = 1, min(#def.Pieces, S.MAX_PIECES) do
		local p = type(def.Pieces[i]) == "table" and def.Pieces[i] or {}
		local hp = Clamp(p.HP, 1, S.MAX_HP, 100)
		st.Pieces[i] = { X = Clamp(p.X, -S.MAX_OFFSET, S.MAX_OFFSET, 0), Y = Clamp(p.Y, -S.MAX_OFFSET, S.MAX_OFFSET, 0),
			Z = Clamp(p.Z, -S.MAX_OFFSET, S.MAX_OFFSET, 0), HX = Clamp(p.HX, S.MIN_HALF, S.MAX_HALF, S.MIN_HALF),
			HY = Clamp(p.HY, S.MIN_HALF, S.MAX_HALF, S.MIN_HALF), HZ = Clamp(p.HZ, S.MIN_HALF, S.MAX_HALF, S.MIN_HALF),
			Stage = floor(Clamp(p.Stage, FOUNDATION, DONE, FOUNDATION)), MaxHP = hp, HP = hp,
			Role = type(p.Role) == "string" and #p.Role <= 12 and p.Role or nil, -- what the piece is, for the client's skin (sv_kits.lua)
			Group = Finite(p.Group) and floor(Clamp(p.Group, 0, 255, 0)) or nil, Ghost = p.Ghost == true or nil } -- S.SeatPieces
	end
	return st
end

function S.StageName(st) return st.Stage == 0 and "ruin" or S.STAGES[st.Stage] end
function S.Done(st) return st.Stage == DONE end

--- How many pieces stand: built (their stage reached) and not broken.
function S.Standing(st)
	local n = 0
	for _, p in ipairs(st.Pieces) do if p.Stage <= st.Stage and p.HP > 0 then n = n + 1 end end
	return n
end

-- Each stage past the plan costs an equal share; reaching a stage mends that stage's pieces.
local function Share(st) return st.Cost / (DONE - 1) end
local function Mend(st, stage) for _, p in ipairs(st.Pieces) do if p.Stage == stage then p.HP = p.MaxHP end end end

--- Pays Points of work in. Returns the points taken (0 for a done structure or a ruin).
function S.Work(st, points)
	if st.Stage == 0 or st.Stage == DONE or not Finite(points) or points <= 0 then return 0 end
	local taken = min(points, st.Cost - st.Progress)
	st.Progress = st.Progress + taken
	local stage = min(DONE, 1 + floor(st.Progress / Share(st) + 1e-9))
	while st.Stage < stage do st.Stage = st.Stage + 1 Mend(st, st.Stage) end
	return taken
end

--- Takes Amount off piece Index. Returns "ruined" (its foundation broke), "stage" (it dropped a stage), "damaged"
--- (still standing as it was), or nil (no such standing piece, or already a ruin).
function S.Damage(st, index, amount)
	local p = st.Pieces[index]
	if st.Stage == 0 or not p or p.HP <= 0 or p.Stage > st.Stage or not Finite(amount) or amount <= 0 then return nil end
	p.HP = max(0, p.HP - amount)
	if p.HP > 0 then return "damaged" end
	local lowest = DONE + 1
	for _, q in ipairs(st.Pieces) do if q.HP <= 0 and q.Stage <= st.Stage then lowest = min(lowest, q.Stage) end end
	local stage = lowest <= FOUNDATION and 0 or min(st.Stage, lowest - 1)
	if stage >= st.Stage then return "damaged" end
	st.Stage, st.Progress = stage, max(0, stage - 1) * Share(st)
	return stage == 0 and "ruined" or "stage"
end

-- The client's snapshot (lua/entities/tw_structure.lua) names broken pieces in two masks of MASK_BITS pieces each.
local MASK_BITS = 32

--- The broken pieces (no HP left) as two masks: pieces 1..32 in lo, 33..64 in hi. Returns lo, hi.
function S.Broken(st)
	local lo, hi = 0, 0
	for i, p in ipairs(st.Pieces) do
		if p.HP <= 0 then
			local b = bit.lshift(1, (i - 1) % MASK_BITS)
			if i <= MASK_BITS then lo = bit.bor(lo, b) else hi = bit.bor(hi, b) end
		end
	end
	return lo, hi
end

--- Breaks the pieces masks Lo, Hi name (S.Broken's answer, maybe from the network): a value that is not a finite
--- number breaks nothing.
function S.SetBroken(st, lo, hi)
	lo, hi = Finite(lo) and floor(lo) or 0, Finite(hi) and floor(hi) or 0
	for i, p in ipairs(st.Pieces) do
		if bit.band(i <= MASK_BITS and lo or hi, bit.lshift(1, (i - 1) % MASK_BITS)) ~= 0 then p.HP = 0 end
	end
end

-- Local (x, y) turned by the structure's yaw and moved to its origin.
local function ToWorld(st, x, y)
	local a = rad(st.Yaw)
	local c, s = cos(a), sin(a)
	return st.X + x * c - y * s, st.Y + x * s + y * c
end

--- World centre (x, y, z) of piece Index.
function S.PieceAt(st, index)
	local p = st.Pieces[index]
	local x, y = ToWorld(st, p.X, p.Y)
	return x, y, st.Z + p.Z
end

--- The leaves that fill Door's gap, for a model with Bounds ({ mins, maxs } tables): the fewest of one size whose width
--- covers the gap, the size no taller than the gap. Returns a list of { Scale, Along (the leaf's centre across the gap from
--- its middle, in units) }, or nil when the model or the gap has no size.
function S.DoorLeaves(door, bounds)
	if not (bounds and bounds.mins and bounds.maxs and door) then return nil end
	local dx, dy, dz = bounds.maxs.x - bounds.mins.x, bounds.maxs.y - bounds.mins.y, bounds.maxs.z - bounds.mins.z
	local width = max(dx, dy)
	if not (Finite(width) and Finite(dz) and width > 0 and dz > 0) then return nil end
	local tall = Clamp(door.H / dz, 0.25, 4, 1)
	local n = max(1, ceil(door.W / (width * tall) - 0.1))
	local scale = min(tall, door.W / (n * width))
	local out = {}
	for i = 1, n do out[i] = { Scale = scale, Along = -door.W / 2 + (i - 0.5) * door.W / n } end
	return out
end

--- Where one leaf (S.DoorLeaves) of Door stands in the world and how it turns: the model's origin and yaw such that its
--- box is centred on the leaf's place in the gap with its wide side along the gap, standing on the floor. Returns
--- { X, Y, Z, Yaw, Scale }. Door.Group's seat shift (S.SeatPieces) lifts it with the pieces it sits among.
function S.DoorPlace(st, door, leaf, bounds)
	local face = rad(door.Yaw)
	local lx = door.X - sin(face) * leaf.Along
	local ly = door.Y + cos(face) * leaf.Along
	local x, y = ToWorld(st, lx, ly)
	local alongX = bounds.maxs.x - bounds.mins.x >= bounds.maxs.y - bounds.mins.y
	local yaw = st.Yaw + door.Yaw + 90 - (alongX and 0 or 90)
	local c, s = cos(rad(yaw)), sin(rad(yaw))
	local ox, oy = (bounds.mins.x + bounds.maxs.x) / 2 * leaf.Scale, (bounds.mins.y + bounds.maxs.y) / 2 * leaf.Scale
	local seat = door.Group and st.Seats and st.Seats[door.Group] or 0
	return { X = x - (ox * c - oy * s), Y = y - (ox * s + oy * c), Z = st.Z + door.Z + seat - bounds.mins.z * leaf.Scale, Yaw = yaw, Scale = leaf.Scale }
end

S.LADDER_OUT, S.LADDER_STAND = 24, 20 -- a ladder's foot and head floors lie this far off its face; a climbing body hangs this far off it

--- The rails of the standing ladder pieces (Role "ladder": a thin box up a wall) of a structure, in the world, as plain
--- { x, y, z } points: { Foot, Head (the floors at the two ends), Low, High (where a body's climb starts and ends) }. A
--- ladder faces away from the structure's middle along its thin axis; its foot is on the ground at its base and its head
--- on the floor at its top, a step in from the face. A piece under 48 tall is no ladder.
function S.Rails(st)
	local out = {}
	for _, p in ipairs(st.Pieces) do
		if p.Role == "ladder" and p.Stage <= st.Stage and p.HP > 0 and 2 * p.HZ >= 48 then
			local thinX = p.HX <= p.HY
			local ox, oy = 0, 0
			if thinX then ox = p.X >= 0 and 1 or -1 else oy = p.Y >= 0 and 1 or -1 end
			local fx, fy = p.X + ox * p.HX, p.Y + oy * p.HY -- the climbing face
			local z0, z1 = st.Z + p.Z - p.HZ, st.Z + p.Z + p.HZ -- (seated pieces already carry their shift in Z)
			local function At(d, z) local x, y = ToWorld(st, fx + ox * d, fy + oy * d) return { x = x, y = y, z = z } end
			out[#out + 1] = { Foot = At(S.LADDER_OUT, z0), Head = At(-S.LADDER_OUT, z1), Low = At(S.LADDER_STAND, z0 + 4), High = At(S.LADDER_STAND, z1 + 4) }
		end
	end
	return out
end

--- The oriented rectangle that covers every piece: centre x, y, half extents hx, hy (in the structure's frame), yaw,
--- and the height range z0, z1.
function S.Footprint(st)
	local x0, y0, z0, x1, y1, z1 = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, p in ipairs(st.Pieces) do
		x0, x1, y0, y1 = min(x0, p.X - p.HX), max(x1, p.X + p.HX), min(y0, p.Y - p.HY), max(y1, p.Y + p.HY)
		z0, z1 = min(z0, p.Z - p.HZ), max(z1, p.Z + p.HZ)
	end
	local cx, cy = ToWorld(st, (x0 + x1) / 2, (y0 + y1) / 2)
	return cx, cy, (x1 - x0) / 2, (y1 - y0) / 2, st.Yaw, st.Z + z0, st.Z + z1
end

--- The floors routes must not use, one oriented rect per standing piece (built, not broken, not a ghost): { X, Y, HX, HY,
--- Yaw, Z0, Z1 } in the world, each piece's half sizes grown by ROUTE_MARGIN, its top lowered by Step (a floor on top of a
--- piece is a step up from it, not under it). Never more than MAX_PIECES.
function S.RouteRects(st, step)
	local out = {}
	step = Finite(step) and max(0, step) or 0
	for _, p in ipairs(st.Pieces) do
		if p.Stage <= st.Stage and p.HP > 0 and not p.Ghost and #out < S.MAX_PIECES then
			local x, y = ToWorld(st, p.X, p.Y)
			local z0, z1 = st.Z + p.Z - p.HZ, st.Z + p.Z + p.HZ
			out[#out + 1] = { X = x, Y = y, HX = p.HX + S.ROUTE_MARGIN, HY = p.HY + S.ROUTE_MARGIN, Yaw = st.Yaw, Z0 = z0, Z1 = max(z0, z1 - step) }
		end
	end
	return out
end

S.DOOR_REACH_MIN, S.DOOR_REACH_MAX = 24, 72 -- how far off a door gap's middle its two floors lie: the least, and the most tried

--- The two floors of each door gap of a finished structure, as { Out, In } plain { x, y, z } points on either side of the
--- gap's middle along its normal, each far enough off for no standing piece (grown by ROUTE_MARGIN) to hold it. Out is on
--- the side away from the middle of the pieces. A door no clear distance exists for gets none. At most MAX_DOORS.
function S.DoorLinks(st)
	local out = {}
	if not S.Done(st) then return out end
	local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(st.Pieces) do x0, x1, y0, y1 = min(x0, p.X - p.HX), max(x1, p.X + p.HX), min(y0, p.Y - p.HY), max(y1, p.Y + p.HY) end
	local mx, my = (x0 + x1) / 2, (y0 + y1) / 2
	local function Held(lx, ly, fz)
		for _, p in ipairs(st.Pieces) do
			if p.Stage <= st.Stage and p.HP > 0 and not p.Ghost and abs(lx - p.X) <= p.HX + S.ROUTE_MARGIN and abs(ly - p.Y) <= p.HY + S.ROUTE_MARGIN
				and st.Z + p.Z + p.HZ > fz + 20 and st.Z + p.Z - p.HZ < fz + 64 then return true end
		end
		return false
	end
	for _, door in ipairs(st.Doors or {}) do
		if #out >= S.MAX_DOORS then break end
		local face = rad(door.Yaw)
		local nx, ny = cos(face), sin(face)
		if nx * (door.X - mx) + ny * (door.Y - my) < 0 then nx, ny = -nx, -ny end
		local fz = st.Z + door.Z + (door.Group and st.Seats and st.Seats[door.Group] or 0)
		local d = S.DOOR_REACH_MIN
		while d <= S.DOOR_REACH_MAX and (Held(door.X + nx * d, door.Y + ny * d, fz) or Held(door.X - nx * d, door.Y - ny * d, fz)) do d = d + 8 end
		if d <= S.DOOR_REACH_MAX then
			local ox, oy = ToWorld(st, door.X + nx * d, door.Y + ny * d)
			local ix, iy = ToWorld(st, door.X - nx * d, door.Y - ny * d)
			out[#out + 1] = { Out = { x = ox, y = oy, z = fz }, In = { x = ix, y = iy, z = fz } }
		end
	end
	return out
end

-- Faces of a box piece, as the client draws them: { axis (1 x, 2 y, 3 z), side (+1 or -1) }: top, bottom, +x, -x, +y, -y.
S.FACE_AXIS = { { 3, 1 }, { 3, -1 }, { 1, 1 }, { 1, -1 }, { 2, 1 }, { 2, -1 } }
S.FACE_PUSH = 0.25 -- a coplanar face is drawn this far out per earlier face it overlaps (no depth tie, so no z-fighting)
local FACE_TOL = 0.01

local function Bounds(p)
	local c, h = { p.X, p.Y, p.Z }, { p.HX, p.HY, p.HZ }
	local lo, hi = {}, {}
	for a = 1, 3 do
		local v, e = c[a], h[a]
		if not (type(v) == "number" and type(e) == "number" and v == v and e == e and abs(v) < 1e6 and e >= 0 and e < 1e6) then return nil end
		lo[a], hi[a] = v - e, v + e
	end
	return lo, hi
end

--- Which faces of Pieces (boxes in one frame) to leave out and how far to push the rest. Returns Hidden and Push,
--- both indexed [piece][face]: Hidden is true for a face inside another piece or pressed against it (pointing into it),
--- or for every face of a piece identical to an earlier one; Push is how far out to draw a face that shares its plane
--- and direction with an overlapping face of an earlier piece. Pure: the client calls it once per snapshot.
function S.Faces(pieces)
	local n, lo, hi, hidden, push = #pieces, {}, {}, {}, {}
	for i = 1, n do lo[i], hi[i] = Bounds(pieces[i]) hidden[i], push[i] = {}, {} end
	local function Same(i, j) for a = 1, 3 do if abs(lo[i][a] - lo[j][a]) > FACE_TOL or abs(hi[i][a] - hi[j][a]) > FACE_TOL then return false end end return true end
	for i = 1, n do
		if lo[i] then
			for j = 1, n do
				if j ~= i and lo[j] then
					if j < i and Same(i, j) then
						for f = 1, 6 do hidden[i][f] = true end
					elseif not (j > i and Same(i, j)) then
						for f, fa in ipairs(S.FACE_AXIS) do
							local axis, side = fa[1], fa[2]
							local plane = side > 0 and hi[i][axis] or lo[i][axis]
							local inside, overlap = true, true -- the face's rectangle inside j's box (closed); overlapping j's face (open)
							for a = 1, 3 do
								if a ~= axis then
									if lo[i][a] < lo[j][a] - FACE_TOL or hi[i][a] > hi[j][a] + FACE_TOL then inside = false end
									if min(hi[i][a], hi[j][a]) - max(lo[i][a], lo[j][a]) <= FACE_TOL then overlap = false end
								end
							end
							local jPlane = side > 0 and hi[j][axis] or lo[j][axis]
							local onOuter = abs(plane - jPlane) <= FACE_TOL -- on j's face that points the same way
							if inside and not onOuter and plane >= lo[j][axis] - FACE_TOL and plane <= hi[j][axis] + FACE_TOL then
								hidden[i][f] = true
							elseif onOuter and overlap and j < i then
								push[i][f] = (push[i][f] or 0) + S.FACE_PUSH
							end
						end
					end
				end
			end
		end
	end
	return hidden, push
end

--- The standing pieces as convex hulls for the physics: an array of 8-corner boxes ({ x, y, z } tables, in the
--- structure's own frame) and, parallel to it, the index of the piece each hull stands for.
function S.Hulls(st)
	local hulls, owners = {}, {}
	for i, p in ipairs(st.Pieces) do
		if p.Stage <= st.Stage and p.HP > 0 and not p.Ghost then
			local box = {}
			for _, sx in ipairs({ -1, 1 }) do
				for _, sy in ipairs({ -1, 1 }) do
					for _, sz in ipairs({ -1, 1 }) do box[#box + 1] = { x = p.X + sx * p.HX, y = p.Y + sy * p.HY, z = p.Z + sz * p.HZ } end
				end
			end
			hulls[#hulls + 1], owners[#owners + 1] = box, i
		end
	end
	return hulls, owners
end

--- The standing piece nearest a world point (X, Y, Z), at most Reach (default 0) outside its box: a trace's hit lands
--- on a face (a small reach), a blast's centre may stand off the wall (a larger one). Among pieces at the same distance
--- (a point inside several: a wall set in a frame) the smallest. Nil for air, a broken piece or a ruin.
function S.PieceAtPoint(st, x, y, z, reach)
	if not (Finite(x) and Finite(y) and Finite(z)) or st.Stage == 0 then return nil end
	reach = Finite(reach) and max(0, reach) or 0
	local a = rad(st.Yaw)
	local c, s = cos(a), sin(a)
	local dx, dy, lz = x - st.X, y - st.Y, z - st.Z
	local lx, ly = dx * c + dy * s, -dx * s + dy * c
	local best, bestDist, bestSize
	for i, p in ipairs(st.Pieces) do
		if p.Stage <= st.Stage and p.HP > 0 and not p.Ghost then
			local ox, oy, oz = max(0, abs(lx - p.X) - p.HX), max(0, abs(ly - p.Y) - p.HY), max(0, abs(lz - p.Z) - p.HZ)
			local dist, size = math.sqrt(ox * ox + oy * oy + oz * oz), p.HX * p.HY * p.HZ
			if dist <= reach and (not best or dist < bestDist or (dist == bestDist and size < bestSize)) then
				best, bestDist, bestSize = i, dist, size
			end
		end
	end
	return best
end

-- Ground. A ghost piece (a field build's slab, sv_kits.lua) keeps its place in the stages but is neither solid nor hit:
-- the build stands on the ground itself. S.Seat is shared with anything that sets a thing down on uneven ground.
local CORNERS = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }

--- The seat of an item on uneven ground: Z1..Z4 the ground under its corners (-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)
--- in its own frame (a missing one reads as 0). Returns DZ, its base height, and Pitch, Roll (degrees, Source angles in
--- its frame) of the plane through them, tilted at most MaxTilt degrees (0: level) and lowered so no corner floats.
function S.Seat(z1, z2, z3, z4, hx, hy, maxTilt)
	local zs = { Clamp(z1, -1e5, 1e5, 0), Clamp(z2, -1e5, 1e5, 0), Clamp(z3, -1e5, 1e5, 0), Clamp(z4, -1e5, 1e5, 0) }
	hx, hy = Clamp(hx, 1, 1e5, 1), Clamp(hy, 1, 1e5, 1)
	local lim = math.tan(rad(Clamp(maxTilt, 0, 45, 0)))
	local a = (zs[1] + zs[2] + zs[3] + zs[4]) / 4
	local bx = Clamp(((zs[2] + zs[3]) - (zs[1] + zs[4])) / (4 * hx), -lim, lim, 0)
	local by = Clamp(((zs[3] + zs[4]) - (zs[1] + zs[2])) / (4 * hy), -lim, lim, 0)
	local sink = -math.huge
	for i, c in ipairs(CORNERS) do sink = max(sink, a + bx * c[1] * hx + by * c[2] * hy - zs[i]) end
	return a - sink, -math.deg(math.atan(bx)), math.deg(math.atan(by))
end

--- Seats St's grouped pieces on the ground, once: each Group moves as one, level, onto the lowest ground under any of
--- its pieces (each piece's centre and corners; Probe(x, y) in St's own frame -> ground height above St.Z, or nil), so a
--- roof stays on its posts and no piece is left above a dip inside the group's outline. Base is the height they were
--- laid out on. A group with no ground under it sits at the site's height. Returns St.Seats, group -> the shift.
local UNDER = { { 0, 0 }, { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }
function S.SeatPieces(st, probe, base)
	if st.Seats then return st.Seats end
	local lows, seats = {}, {}
	for _, p in ipairs(st.Pieces) do
		if p.Group and not p.Ghost then
			for _, c in ipairs(UNDER) do
				local z = probe(p.X + c[1] * p.HX, p.Y + c[2] * p.HY)
				if Finite(z) then lows[p.Group] = min(lows[p.Group] or math.huge, Clamp(z, -1e5, 1e5, 0)) end
			end
			lows[p.Group] = lows[p.Group] or false
		end
	end
	for g, low in pairs(lows) do seats[g] = (low or 0) - (base or 0) end
	for _, p in ipairs(st.Pieces) do
		if p.Group and seats[p.Group] then p.Z = Clamp(p.Z + seats[p.Group], -S.MAX_OFFSET, S.MAX_OFFSET, p.Z) end
	end
	st.Seats = seats
	return seats
end

-- Half length of a rectangle (half extents hx, hy, axes ux, uy and vx, vy) projected on axis (ax, ay).
local function Reach(hx, hy, ux, uy, vx, vy, ax, ay) return hx * abs(ux * ax + uy * ay) + hy * abs(vx * ax + vy * ay) end

--- True when the footprints of A and B overlap or come within Gap of each other (separating axis test on the two
--- oriented rectangles, then the height ranges).
function S.Overlaps(a, b, gap)
	gap = Finite(gap) and max(0, gap) or 0
	local ax, ay, ahx, ahy, ayaw, az0, az1 = S.Footprint(a)
	local bx, by, bhx, bhy, byaw, bz0, bz1 = S.Footprint(b)
	if az0 > bz1 + gap or bz0 > az1 + gap then return false end
	local ra, rb = rad(ayaw), rad(byaw)
	local aux, auy, bux, buy = cos(ra), sin(ra), cos(rb), sin(rb)
	local avx, avy, bvx, bvy = -auy, aux, -buy, bux
	local dx, dy = bx - ax, by - ay
	for _, axis in ipairs({ { aux, auy }, { avx, avy }, { bux, buy }, { bvx, bvy } }) do
		local px, py = axis[1], axis[2]
		local span = Reach(ahx, ahy, aux, auy, avx, avy, px, py) + Reach(bhx, bhy, bux, buy, bvx, bvy, px, py)
		if abs(dx * px + dy * py) > span + gap then return false end
	end
	return true
end
