-- Where a settlement builds (dev/docs/COLONY.md section 3), part of the ledger in sv_colony.lua: the lattice of
-- candidate sites round its centre on its soldiers' floor, the reach ladder when a pass finds none, expansion when
-- cramped, and what its placer keeps clear of. Pure Lua: the floor and the territory are passed in.
TW = TW or {}
local C = TW.Colony

-- The multiple of 90 that turns +x most toward (Dx, Dy); the centre itself keeps Yaw rounded.
local function Facing(dx, dy, yaw)
	if dx == 0 and dy == 0 then return (math.floor(yaw / 90 + 0.5) * 90) % 360 end
	if math.abs(dx) >= math.abs(dy) then return dx > 0 and 0 or 180 end
	return dy > 0 and 90 or 270
end

-- Half a cell toward the centre on an axis the kit spans an even number of cells (cell index I; the centre cell moves +).
local function Half(i, cells, g) if cells % 2 == 1 then return 0 end return i > 0 and -g / 2 or g / 2 end

-- Lattice cell (I, J) set down for Def, relative to the centre: the yaw whose door (+x) faces the centre and the
-- offset of the turned kit. The half cell goes toward the centre, so the door still faces it from where it stands.
local function Place(i, j, yaw, def, g)
	local try = Facing(-i, -j, yaw)
	local turned = try % 180 == 90
	return try, i * g + Half(i, turned and def.D or def.W, g), j * g + Half(j, turned and def.W or def.D, g)
end

-- Reach (a Ladder): each pass that finds no site looks one ring further out (REACH_RING radii a step) and allows a
-- steeper slope (REACH_SLOPE of the placer's limit a step), up to REACH_MAX; a placed building starts near the centre
-- again. Wet and blocked ground are never allowed, at any reach.
C.REACH_MAX, C.REACH_RING, C.REACH_SLOPE = 3, 0.5, 0.5
function C.Missed(s) s.Reach = math.min((s.Reach or 0) + 1, C.REACH_MAX) end
function C.Placed(s) s.Reach = 0 end
--- The kind's Want (placer overrides) at Reach: a copy with only MaxSlope raised.
function C.WantAt(want, reach)
	local out = {}
	for k, v in pairs(type(want) == "table" and want or {}) do out[k] = v end
	local base = out.MaxSlope or (TW.Placer and TW.Placer.WANT.MaxSlope) or 0.3
	out.MaxSlope = base * (1 + C.REACH_SLOPE * math.Clamp(math.floor(tonumber(reach) or 0), 0, C.REACH_MAX))
	return out
end

--- S's home piece: the soldiers' floor under its centre, else the floor of the lattice point nearest the centre that
--- has one, out to the widest reach (a base set down on a patch the walking graph missed still builds beside it). Nil
--- when no floor is that close. Not kept: the graph can be rebuilt with new piece numbers.
function C.Home(s, floorAt)
	local _, home = floorAt(s.X, s.Y, s.Z)
	if home ~= nil then return home end
	local g = TW.Kits.GRID
	local hi = s.Radius * (1 + C.REACH_RING * C.REACH_MAX)
	local cells, pts = math.ceil(hi / g), {}
	for i = -cells, cells do
		for j = -cells, cells do
			local d = i * i + j * j
			if d > 0 and d * g * g <= hi * hi then pts[#pts + 1] = { i, j, d } end
		end
	end
	table.sort(pts, function(a, b) if a[3] ~= b[3] then return a[3] < b[3] end if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
	for _, p in ipairs(pts) do
		_, home = floorAt(s.X + p[1] * g, s.Y + p[2] * g, s.Z)
		if home ~= nil then return home end
	end
end

--- Where Kind may go in S (COLONY.md section 3): lattice points one kit grid apart inside S.Radius (at reach R > 0, the
--- ring between R - 1 and R steps out: the ground the last pass tried is skipped), nearest the centre first, at most MAX_CANDIDATES, each { x, y, z, yaw } with its door (+x) toward the centre, moved half a cell on a
--- world axis where the turned kit spans an even number of cells (so its edges lie on the grid lines). FloorAt(x, y, z)
--- -> z, piece (or nil) lifts each to the soldiers' floor; no floor, or a piece other than S's home (C.Home), is dropped.
function C.Candidates(s, kind, floorAt)
	local def, g = TW.Kits.Get(kind), TW.Kits.GRID
	local home = def and C.Home(s, floorAt)
	if not def or home == nil then return {} end
	local reach = s.Reach or 0
	local lo2 = reach > 0 and (s.Radius * (1 + C.REACH_RING * (reach - 1))) ^ 2 or -1
	local hi = s.Radius * (1 + C.REACH_RING * reach)
	local cells, out = math.min(math.floor(hi / g), 16), {} -- 16 cells hold ~800 points, more than the cap
	local pts = {}
	for i = -cells, cells do
		for j = -cells, cells do
			local d2 = (i * i + j * j) * g * g
			if d2 > lo2 and d2 <= hi * hi then pts[#pts + 1] = { i, j, i * i + j * j } end
		end
	end
	table.sort(pts, function(a, b) if a[3] ~= b[3] then return a[3] < b[3] end if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
	local cap = TW.Placer and TW.Placer.MAX_CANDIDATES or 256
	for _, p in ipairs(pts) do
		if #out >= cap then break end
		local yaw, x, y = Place(p[1], p[2], s.Yaw, def, g)
		local z, piece = floorAt(s.X + x, s.Y + y, s.Z)
		if z and piece == home then out[#out + 1] = { x = s.X + x, y = s.Y + y, z = z, yaw = yaw } end
	end
	return out
end

-- Whether (X, Y) is open to Side: inside no settlement's radius and in no cell another side holds (Held(x, y) -> the
-- holder, or nil / false; optional).
local function Open(side, x, y, held)
	for _, o in ipairs(C.All) do
		if (x - o.X) ^ 2 + (y - o.Y) ^ 2 < o.Radius * o.Radius then return false end
	end
	local holder = held and held(x, y)
	return not holder or holder == side
end

--- S is cramped (its best site for the next build scored BestScore; nil: none): founds one more settlement of its side
--- at the nearest lattice point 1 to 1.5 radii out that is Open and has a floor on S's own piece (FloorAt as in
--- Candidates). At most once per settlement and SETTLEMENTS_MAX per side. Returns the new settlement or nil.
function C.Expand(s, bestScore, floorAt, held)
	if s.Child or (bestScore and bestScore >= C.FOUND_FLOOR) or C.Count(s.Side) >= C.SETTLEMENTS_MAX then return nil end
	local home = C.Home(s, floorAt)
	if home == nil then return nil end
	local g, lo, hi, pts = TW.Kits.GRID, s.Radius, s.Radius * 1.5, {}
	local cells = math.min(math.ceil(hi / g), 16)
	for i = -cells, cells do
		for j = -cells, cells do
			local d2 = (i * i + j * j) * g * g
			if d2 >= lo * lo and d2 <= hi * hi then pts[#pts + 1] = { i, j, d2 } end
		end
	end
	table.sort(pts, function(a, b) if a[3] ~= b[3] then return a[3] < b[3] end if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
	for _, p in ipairs(pts) do
		local x, y = s.X + p[1] * g, s.Y + p[2] * g
		if Open(s.Side, x, y, held) then
			local z, piece = floorAt(x, y, s.Z)
			if z and piece == home then
				s.Child = C.New(s.Side, x, y, z, s.Yaw)
				return s.Child
			end
		end
	end
end

--- What S's placer keeps clear of: S's works, build and roads first, then those of every settlement whose radius meets
--- S's (an expansion child stands 1 to 1.5 radii from its parent). Returns structures, roads (each road's first point
--- carries Break, so the roads of several settlements still read as separate roads).
function C.Obstacles(s)
	local structures, roads = {}, {}
	local function Take(o)
		for _, st in ipairs(o.Works) do structures[#structures + 1] = st end
		if o.Build then structures[#structures + 1] = o.Build end
		for _, p in ipairs(o.Roads) do roads[#roads + 1] = p end
	end
	Take(s)
	for _, o in ipairs(C.All) do
		if o ~= s and (o.X - s.X) ^ 2 + (o.Y - s.Y) ^ 2 < (o.Radius + s.Radius) ^ 2 then Take(o) end
	end
	return structures, roads
end
