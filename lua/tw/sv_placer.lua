-- Placer: one site score for every placement. A site is a structure (sv_structure.lua) set down at (x, y, yaw). Any
-- impossible criterion (no ground, water, something solid, an overlap or less than a vehicle lane from another
-- structure, too steep, a road across the footprint) makes the score 0 and names why; otherwise the score is (1 + the weighted mean of the criteria,
-- each in [-1, 1]) / 2, so every possible site scores above 0 and at most 1. Ground comes from an injected probe
-- Probe(x, y, zHint) -> ground z (nil: none), wet, wall, so the placer runs headless; probes per site are bounded.
TW = TW or {}
local P = TW.Placer or {}
TW.Placer = P

P.MAX_CANDIDATES, P.MAX_STRUCTURES, P.MAX_ROADS, P.MAX_PROBES = 256, 1024, 512, 40
P.SAMPLE_STEP, P.MAX_SIDE, P.RING = 128, 5, 8
P.CLEAR_LIFT, P.CLEAR_INSET = 16, 8 -- the clear box starts this far above the ground and is this much smaller per side
-- One site asks the ground at most a full sample grid plus the ring: the bound holds by these numbers, not by luck.
assert(P.MAX_SIDE * P.MAX_SIDE + P.RING <= P.MAX_PROBES, "placer: the sample grid and ring exceed MAX_PROBES")
-- The default wants: criterion weights, the slope limit (rise over run), the lane kept clear of other structures, the
-- preferred road distance and its spread, the ring radius and height scale for height dominance, and the preferred
-- distance to the settlement centre and its spread.
P.WANT = { Slope = 1, Road = 0.5, Height = 0, Centre = 0, MaxSlope = 0.3, Lane = 96, RoadAt = 384, RoadSpread = 768,
	HeightR = 512, HeightScale = 256, CentreAt = 0, CentreSpread = 768 }
local BOUNDS = { Slope = { -10, 10 }, Road = { -10, 10 }, Height = { -10, 10 }, Centre = { -10, 10 }, MaxSlope = { 0.05, 2 },
	Lane = { 0, 1024 }, RoadAt = { 0, 8192 }, RoadSpread = { 16, 8192 }, HeightR = { 64, 4096 }, HeightScale = { 16, 4096 },
	CentreAt = { 0, 8192 }, CentreSpread = { 16, 8192 } }
local MIN_SCORE = 0.001
local abs, sqrt, exp, cos, sin, rad, min, max, ceil = math.abs, math.sqrt, math.exp, math.cos, math.sin, math.rad, math.min, math.max, math.ceil

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local function Clamp(v, lo, hi) return min(hi, max(lo, v)) end

-- The wants for one call: the defaults, overridden by bounded numbers from Want.
local function Wants(want)
	local out = {}
	for k, v in pairs(P.WANT) do
		local given = type(want) == "table" and want[k]
		out[k] = Finite(given) and Clamp(given, BOUNDS[k][1], BOUNDS[k][2]) or v
	end
	return out
end

-- Ground z at (x, y) from the probe, or nil and why.
local function Sample(probe, x, y, zHint)
	local z, wet, wall = probe(x, y, zHint)
	if wall then return nil, "blocked" end
	if wet then return nil, "wet" end
	if not Finite(z) then return nil, "no ground" end
	return z
end

-- Ground over the footprint on a grid of at most MAX_SIDE x MAX_SIDE samples: the highest z, the drop to the lowest,
-- and the steepest gradient of any grid cell; or nil and why.
local function Ground(probe, cx, cy, hx, hy, yaw, zHint)
	local nu, nv = Clamp(ceil(2 * hx / P.SAMPLE_STEP) + 1, 2, P.MAX_SIDE), Clamp(ceil(2 * hy / P.SAMPLE_STEP) + 1, 2, P.MAX_SIDE)
	local du, dv = 2 * hx / (nu - 1), 2 * hy / (nv - 1)
	local c, s = cos(rad(yaw)), sin(rad(yaw))
	local z, top, low = {}, -math.huge, math.huge
	for i = 1, nu do
		z[i] = {}
		for j = 1, nv do
			local u, v = -hx + (i - 1) * du, -hy + (j - 1) * dv
			local g, why = Sample(probe, cx + u * c - v * s, cy + u * s + v * c, zHint)
			if not g then return nil, why end
			z[i][j], top, low = g, max(top, g), min(low, g)
		end
	end
	local steepest = 0
	for i = 1, nu - 1 do
		for j = 1, nv - 1 do
			local gu = (z[i + 1][j] - z[i][j] + z[i + 1][j + 1] - z[i][j + 1]) / (2 * du)
			local gv = (z[i][j + 1] - z[i][j] + z[i + 1][j + 1] - z[i + 1][j]) / (2 * dv)
			steepest = max(steepest, sqrt(gu * gu + gv * gv))
		end
	end
	return top, top - low, steepest
end

-- Height of the footprint's ground over the mean ground on a ring around it, scaled to [-1, 1]; 0 with no ring ground.
local function Dominance(probe, cx, cy, z, want)
	local sum, n = 0, 0
	for k = 0, P.RING - 1 do
		local a = k * 2 * math.pi / P.RING
		local g = Sample(probe, cx + cos(a) * want.HeightR, cy + sin(a) * want.HeightR, z)
		if g then sum, n = sum + g, n + 1 end
	end
	if n == 0 then return 0 end
	return Clamp((z - sum / n) / want.HeightScale, -1, 1)
end

-- A bell on distance D: 1 at At, falling to -1 far off.
local function Bell(d, at, spread)
	local off = (d - at) / spread
	return 2 * exp(-off * off) - 1
end

local function Point(r) return type(r) == "table" and Finite(r.x) and Finite(r.y) end

-- Whether the segment A-B, in the site's frame (centre Cx, Cy turned by C = cos, S = sin), meets the rectangle of half
-- extents Ex, Ey (Liang-Barsky clipping; a zero-length segment is a point test).
local function Crosses(a, b, cx, cy, c, s, ex, ey)
	local ax, ay = (a.x - cx) * c + (a.y - cy) * s, -(a.x - cx) * s + (a.y - cy) * c
	local bx, by = (b.x - cx) * c + (b.y - cy) * s, -(b.x - cx) * s + (b.y - cy) * c
	local dx, dy, t0, t1 = bx - ax, by - ay, 0, 1
	for _, pq in ipairs({ { -dx, ax + ex }, { dx, ex - ax }, { -dy, ay + ey }, { dy, ey - ay } }) do
		local pp, q = pq[1], pq[2]
		if pp == 0 then
			if q < 0 then return false end
		else
			local t = q / pp
			if pp < 0 then t0 = max(t0, t) else t1 = min(t1, t) end
			if t0 > t1 then return false end
		end
	end
	return true
end

-- Whether any road (consecutive points; a point with Break starts a new road) crosses the footprint grown by Grow.
local function OnRoad(roads, cx, cy, hx, hy, yaw, grow)
	if type(roads) ~= "table" then return false end
	local c, s = cos(rad(yaw)), sin(rad(yaw))
	for i = 1, min(#roads, P.MAX_ROADS) do
		local r, prev = roads[i], roads[i - 1]
		if Point(r) then
			local from = (not r.Break and Point(prev)) and prev or r
			if Crosses(from, r, cx, cy, c, s, hx + grow, hy + grow) then return true end
		end
	end
	return false
end

-- A bell on the distance to the nearest road point: 1 at RoadAt, falling to -1 far off; nil with no road known.
local function Access(roads, cx, cy, want)
	if type(roads) ~= "table" then return nil end
	local best
	for i = 1, min(#roads, P.MAX_ROADS) do
		local r = roads[i]
		if Point(r) then
			local d = (r.x - cx) ^ 2 + (r.y - cy) ^ 2
			if not best or d < best then best = d end
		end
	end
	if not best then return nil end
	return Bell(sqrt(best), want.RoadAt, want.RoadSpread)
end

--- The score of Template (a structure from TW.Structure.New) set down at (X, Y) turned Yaw. Ctx: Probe (required),
--- Z (height hint, default 0), Clear (optional: Clear(x0, y0, z0, x1, y1, z1) -> false when something solid is in that
--- world box), Structures (array of structures already placed), Roads (array of {x, y}; consecutive
--- points are a road's segments, Break = true starts a new road), Centre ({x, y}), Want (overrides of P.WANT). Returns score, site { X, Y, Z, Yaw, Drop } when possible, else 0 and why.
function P.Score(template, x, y, yaw, ctx)
	if type(template) ~= "table" or type(template.Pieces) ~= "table" or #template.Pieces == 0 then return 0, "no structure" end
	if not (Finite(x) and Finite(y)) then return 0, "no position" end
	if type(ctx) ~= "table" or type(ctx.Probe) ~= "function" then return 0, "no probe" end
	local want = Wants(ctx.Want)
	local site = { X = x, Y = y, Z = Finite(ctx.Z) and ctx.Z or 0, Yaw = Finite(yaw) and Clamp(yaw, -360, 360) or 0,
		Pieces = template.Pieces }
	local structure = TW.Structure
	local cx, cy, hx, hy = structure.Footprint(site)
	local top, drop, steepest = Ground(ctx.Probe, cx, cy, hx, hy, site.Yaw, site.Z)
	if not top then return 0, drop end
	if steepest > want.MaxSlope then return 0, "steep" end
	site.Z = top
	if type(ctx.Structures) == "table" then
		for i = 1, min(#ctx.Structures, P.MAX_STRUCTURES) do
			local other = ctx.Structures[i]
			if type(other) == "table" and type(other.Pieces) == "table" and #other.Pieces > 0 and structure.Overlaps(site, other, want.Lane) then
				return 0, "overlap"
			end
		end
	end
	if OnRoad(ctx.Roads, cx, cy, hx, hy, site.Yaw, want.Lane / 2) then return 0, "road" end
	if type(ctx.Clear) == "function" then -- nothing solid (a tree, a map prop, a fortification) inside the building
		local _, _, _, _, _, _, z1 = structure.Footprint(site)
		local c, s = abs(cos(rad(site.Yaw))), abs(sin(rad(site.Yaw)))
		local ex, ey = hx * c + hy * s, hx * s + hy * c -- the turned footprint's world box
		if not ctx.Clear(cx - ex, cy - ey, top + P.CLEAR_LIFT, cx + ex, cy + ey, max(z1, top + P.CLEAR_LIFT + 1)) then return 0, "blocked" end
	end
	local sum, weight = 0, 0
	local function Add(w, c) if c and w ~= 0 then sum, weight = sum + w * c, weight + abs(w) end end
	Add(want.Slope, 1 - 2 * steepest / want.MaxSlope)
	Add(want.Road, Access(ctx.Roads, cx, cy, want))
	if Point(ctx.Centre) then Add(want.Centre, Bell(sqrt((ctx.Centre.x - cx) ^ 2 + (ctx.Centre.y - cy) ^ 2), want.CentreAt, want.CentreSpread)) end
	if want.Height ~= 0 then Add(want.Height, Dominance(ctx.Probe, cx, cy, top - drop / 2, want)) end
	local mean = weight > 0 and sum / weight or 0
	return max(MIN_SCORE, (1 + mean) / 2), { X = x, Y = y, Z = top, Yaw = site.Yaw, Drop = drop }
end

--- The best site among Cands (array of { x, y, z, yaw }, at most MAX_CANDIDATES looked at; equal scores go to the
--- first). Returns site, score and the count of refusals by reason; nil, 0 and the counts when none is possible.
--- Yield (optional, e.g. TW.Yield) runs after each candidate, so a job can pause between them.
function P.Best(template, cands, ctx, yield)
	local best, bestScore, fails = nil, 0, {}
	if type(cands) ~= "table" or type(ctx) ~= "table" then return nil, 0, fails end
	local hint = ctx.Z
	for i = 1, min(#cands, P.MAX_CANDIDATES) do
		local c = cands[i]
		if type(c) == "table" then
			ctx.Z = Finite(c.z) and c.z or hint
			local score, site = P.Score(template, c.x, c.y, c.yaw, ctx)
			if score > 0 then
				if score > bestScore then best, bestScore = site, score end
			else
				fails[site] = (fails[site] or 0) + 1
			end
		end
		if yield then yield() end
	end
	ctx.Z = hint
	return best, bestScore, fails
end

-- The engine's ground probe for Ctx.Probe (one for every placement): a brush trace down from above Z that also stops
-- at water surfaces, so a deep lake reads as wet instead of as a drop. Its trace and vectors are made on the first
-- call, not at load, so this file still loads headless.
local YardTr, YardA, YardB, YardW
function P.EngineProbe(x, y, z)
	if not YardTr then
		YardTr = { mask = bit.bor(MASK_SOLID_BRUSHONLY, CONTENTS_WATER), output = {} }
		YardA, YardB, YardW = Vector(), Vector(), Vector()
	end
	YardA:SetUnpacked(x, y, z + 160)
	YardB:SetUnpacked(x, y, z - 1200)
	YardTr.start, YardTr.endpos = YardA, YardB
	util.TraceLine(YardTr)
	local o = YardTr.output
	if o.StartSolid then return z, false, true end
	if not o.Hit then return nil, false end
	YardW:SetUnpacked(o.HitPos.x, o.HitPos.y, o.HitPos.z - 4)
	return o.HitPos.z, bit.band(util.PointContents(YardW) or 0, CONTENTS_WATER) ~= 0
end

-- The engine's clear probe for Ctx.Clear: the box swept in place against everything solid (brushes, static props such
-- as trees, props, fortifications) except people, who walk away. Same lazy setup as EngineProbe.
local ClearTr, ClearA, ClearMin, ClearMax
local function NotPeople(ent) return not (ent:IsNPC() or ent:IsPlayer() or ent:IsNextBot()) end
function P.EngineClear(x0, y0, z0, x1, y1, z1)
	if not ClearTr then
		ClearTr = { mask = MASK_SOLID, filter = NotPeople, output = {} }
		ClearA, ClearMin, ClearMax = Vector(), Vector(), Vector()
	end
	local i = P.CLEAR_INSET
	local hx, hy, hz = max((x1 - x0) / 2 - i, 1), max((y1 - y0) / 2 - i, 1), max((z1 - z0) / 2, 1)
	ClearA:SetUnpacked((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
	ClearMin:SetUnpacked(-hx, -hy, -hz)
	ClearMax:SetUnpacked(hx, hy, hz)
	ClearTr.start, ClearTr.endpos, ClearTr.mins, ClearTr.maxs = ClearA, ClearA, ClearMin, ClearMax
	util.TraceHull(ClearTr)
	return not (ClearTr.output.Hit or ClearTr.output.StartSolid)
end
