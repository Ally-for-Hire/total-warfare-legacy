-- Reading (dev/VISION.md, part "Reading"): what a spot of any map is good for, read from its shape and never from names.
-- One spot asks the ground under it, DIRS directions out to NEAR and FAR, and the ceiling: at most MAX_PROBES ground
-- probes. Everything comes from injected queries, so this runs headless:
--   ctx.Probe(x, y, zHint) -> ground z (nil: none), wet, wall, made    (the placer's probe, sv_placer.lua; made: the
--                             ground is something built, a floor or a road, not earth)
--   ctx.Line(x, y, z, x2, y2) -> true when something solid stands between the two points at standing height, and
--                             whether that thing is built (a wall, a fence) and not the land itself (optional)
--   ctx.Sky(x, y, z) -> the clear height over the ground, nil or huge for open sky (optional)
-- Kinds, first match: "water", "void" (no ground), "roof" (the ground falls away on most sides, open sky), "interior"
-- (a ceiling over it: a room, a hall, a hangar), "choke" (a way through no wider than 2 NEAR: an alley, a door, a tunnel, a bridge),
-- "edge" (a drop or water on some sides: a ledge, a shore), "wall" (something solid within NEAR on some side: the foot
-- of a building, a cliff base), "street" (a way through walled within FAR, open sky), "open".
-- The middle of a roof wider than 2 FAR reads "open": compare Z between spots to know it is high.
-- Made and Built say whether people shaped the spot (seen on rp_woodland_warzone: a steep hillside and a
-- bunker wall both read "wall"; only the second is a place someone built). A map's own buildings are the spots with
-- a made floor or built sides. One stopped direction alone is a post or a tree trunk, not a wall: a side counts as
-- closed or built only where two neighbouring directions are stopped (same map: the forest read as built walls).
TW = TW or {}
local R = TW.Reading or {}
TW.Reading = R

R.DIRS, R.NEAR, R.FAR, R.MAX_PROBES = 8, 128, 384, 20
assert(R.DIRS % 4 == 0 and 1 + 2 * R.DIRS <= R.MAX_PROBES, "reading: the rings exceed MAX_PROBES")
R.STEP, R.DROP, R.ROOF = 64, 192, 512 -- a rise that stops a man, a fall that is a drop, a ceiling that makes a room
-- What each kind is good for; a force's place verb picks from these (dev/VISION.md "The place is used as built").
R.USES = { interior = { "live", "store", "hold" }, roof = { "watch" }, choke = { "block", "ambush" }, edge = { "watch", "defend" },
	wall = { "lean", "cover" }, street = { "travel", "patrol" }, open = { "build", "muster", "land" }, water = {}, void = {} }
local cos, sin, pi = math.cos, math.sin, math.pi

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- How far a man walks from (x, y, z) toward direction K: 0 (stopped inside NEAR), 1 (reaches NEAR) or 2 (reaches FAR),
-- whether what stopped him was a drop or water, and whether it was something built.
local function Reach(ctx, x, y, z, k)
	local a = k * 2 * pi / R.DIRS
	local reach = 0
	for step, dist in ipairs({ R.NEAR, R.FAR }) do
		local px, py = x + cos(a) * dist, y + sin(a) * dist
		if type(ctx.Line) == "function" then
			local blocked, built = ctx.Line(x, y, z, px, py)
			if blocked then return reach, false, built == true end
		end
		local ground, wet, wall, made = ctx.Probe(px, py, z)
		if wall then return reach, false, made == true end
		if wet or not Finite(ground) or z - ground > R.DROP then return reach, true, false end
		if ground - z > R.STEP then return reach, false, false end
		reach = step
	end
	return reach, false, false
end

-- Whether some line through the spot is walkable to Level both ways while both sides across it are not.
local function Corridor(reach, level)
	local half, quarter = R.DIRS / 2, R.DIRS / 4
	for k = 0, half - 1 do
		if reach[k] >= level and reach[k + half] >= level and reach[(k + quarter) % R.DIRS] < level and reach[(k + quarter + half) % R.DIRS] < level then
			return true
		end
	end
	return false
end

-- How many of the DIRS directions are marked in Set together with a neighbour: a surface, not a post.
local function InRuns(set)
	local n = 0
	for k = 0, R.DIRS - 1 do
		if set[k] and (set[(k + 1) % R.DIRS] or set[(k - 1) % R.DIRS]) then n = n + 1 end
	end
	return n
end

--- Reads the spot at (x, y). Returns { Kind, Z, Roofed, Far (directions walkable to FAR), Near (to NEAR), Drops, Closed
--- (neighbouring directions stopped inside NEAR by something solid), Built (neighbouring directions stopped by something
--- built), Made (the ground here is built) }.
function R.Spot(x, y, zHint, ctx)
	if type(ctx) ~= "table" or type(ctx.Probe) ~= "function" or not (Finite(x) and Finite(y)) then return { Kind = "void" } end
	local z, wet, _, made = ctx.Probe(x, y, zHint)
	if wet then return { Kind = "water" } end
	if not Finite(z) then return { Kind = "void" } end
	local reach, far, near, drops, stopped, builtAt = {}, 0, 0, 0, {}, {}
	for k = 0, R.DIRS - 1 do
		local got, dropped, byBuilt = Reach(ctx, x, y, z, k)
		builtAt[k] = byBuilt
		reach[k] = got
		if got == 2 then far = far + 1 end
		if got >= 1 then near = near + 1 end
		if dropped then drops = drops + 1 else stopped[k] = got == 0 end
	end
	local closed, built = InRuns(stopped), InRuns(builtAt)
	local clear = type(ctx.Sky) == "function" and ctx.Sky(x, y, z) or nil
	local roofed = Finite(clear) and clear < R.ROOF
	local kind = "open"
	if drops > R.DIRS / 2 and not roofed then kind = "roof"
	elseif roofed and far <= 1 then kind = "interior"
	elseif Corridor(reach, 1) then kind = "choke"
	elseif drops >= 1 then kind = "edge"
	elseif closed >= 1 then kind = "wall"
	elseif Corridor(reach, 2) and not roofed then kind = "street"
	elseif roofed then kind = "interior" end -- under a ceiling nothing is street or open ground: a hall, a hangar
	return { Kind = kind, Z = z, Roofed = roofed, Far = far, Near = near, Drops = drops, Closed = closed, Built = built, Made = made == true }
end

--- Counts the kinds of a list of spot readings. Returns { kind = count } and the commonest kind that is not void or water.
function R.Tally(spots)
	local counts, best, bestN = {}, nil, 0
	for i = 1, math.min(type(spots) == "table" and #spots or 0, 4096) do
		local kind = type(spots[i]) == "table" and spots[i].Kind
		if R.USES[kind] then
			counts[kind] = (counts[kind] or 0) + 1
			if kind ~= "void" and kind ~= "water" and counts[kind] > bestN then best, bestN = kind, counts[kind] end
		end
	end
	return counts, best
end

-- Reading a whole map (measured: a regular grid at 544 u walked over New Exton's streets, and one grid column
-- cost 40-67 ms). A survey reads the spots people can reach (the caller passes them, e.g. the walking graph's nodes)
-- a few at a time: each Step stops before the next spot could go past Budget queries (ground probes, lines and
-- ceilings together), so one call has a fixed cost on any map, and the survey resumes where it stopped.
R.SPOT_COST = 1 + 2 * 2 * R.DIRS + 1 -- the most queries one spot makes: its ground, a line and a probe each way at NEAR and FAR, its ceiling

--- A survey of Points ({ { x, y, z }, ... }, at most MAX_SURVEY), read with Ctx.
R.MAX_SURVEY = 65536
function R.Survey(points, ctx)
	local list = {}
	if type(points) == "table" then
		for i = 1, math.min(#points, R.MAX_SURVEY) do
			local p = points[i]
			if type(p) == "table" and Finite(p[1]) and Finite(p[2]) then list[#list + 1] = { p[1], p[2], Finite(p[3]) and p[3] or nil } end
		end
	end
	return { Points = list, Next = 1, Spots = {}, Queries = 0, Ctx = ctx }
end

-- The same queries as Ctx, counted into Survey.Queries.
local function Counted(survey)
	local ctx, out = survey.Ctx, {}
	for _, name in ipairs({ "Probe", "Line", "Sky" }) do
		if type(ctx) == "table" and type(ctx[name]) == "function" then
			local fn = ctx[name]
			out[name] = function(...) survey.Queries = survey.Queries + 1 return fn(...) end
		end
	end
	return out
end

--- Reads spots of Survey until the next one could go past Budget queries in this call, or Ms milliseconds have passed
--- on Ctx.Clock (optional, seconds; measured: 200 queries once took 71 ms, so a count alone does not bound
--- time). At least one spot per call, so a survey always ends. Returns true when every point has been read.
function R.Step(survey, budget, ms)
	if type(survey) ~= "table" or type(survey.Points) ~= "table" then return true end
	budget = Finite(budget) and math.max(budget, R.SPOT_COST) or R.SPOT_COST
	local ctx, used, start = Counted(survey), 0, survey.Queries
	local clock = type(survey.Ctx) == "table" and type(survey.Ctx.Clock) == "function" and Finite(ms) and survey.Ctx.Clock or nil
	local began = clock and clock()
	local first = true
	while survey.Next <= #survey.Points and used + R.SPOT_COST <= budget do
		if not first and clock and (clock() - began) * 1000 >= ms then break end
		first = false
		local p = survey.Points[survey.Next]
		local spot = R.Spot(p[1], p[2], p[3], ctx)
		spot.X, spot.Y = p[1], p[2]
		survey.Spots[survey.Next] = spot
		survey.Next = survey.Next + 1
		used = survey.Queries - start
	end
	return survey.Next > #survey.Points
end
