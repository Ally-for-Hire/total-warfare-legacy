-- One spatial grid for every "who is near X" question (dev/docs/MODEL.md G3): PB vehicles, PB soldiers and human players are
-- binned into square cells, rebuilt at most every PERIOD seconds, and a query visits the 3x3 cells around a point.
--
-- Correctness (superset): cells are Size = R_max + MARGIN wide, where MARGIN bounds how far anything moves in PERIOD
-- (600 u in 0.25 s is 8640 km/h for a vehicle, far above any). An entity within R <= R_max of the query point now was
-- within R + MARGIN <= Size of it at build time, so its build-time cell differs from the point's by at most one in each
-- axis: the 3x3 cells contain it. Near() therefore returns every entity that can be within R (and some that are not);
-- callers keep their own exact distance tests, so their results are the same as an all-pairs scan.
-- Cost: Build O(M) per PERIOD (M = vehicles + soldiers + humans; reused arrays, no garbage once warm), a query O(9 + k)
-- with k the entities in those cells, instead of O(M) per query.

PB = PB or {}
PB.Grid = PB.Grid or {}
local G = PB.Grid

local floor, max = math.floor, math.max
local PERIOD, MARGIN, MIN_R = 0.25, 600, 3200

G.KIND_UNIT, G.KIND_SOLDIER, G.KIND_HUMAN = 1, 2, 3
local Kind, Ref, Aux, X, Y, Z = {}, {}, {}, {}, {}, {}
G.Kind, G.Ref, G.Aux, G.X, G.Y, G.Z = Kind, Ref, Aux, X, Y, Z
local Cells, Used = {}, {}
local N, UsedN = 0, 0
G.BuiltAt, G.Size, G.Builds = -math.huge, MIN_R + MARGIN, 0

local function Key(cx, cy) return (cx + 32768) * 65536 + (cy + 32768) end

local function Put(k, r, a, px, py, pz)
	-- A NaN or infinite position (a part ACF broke) has no cell: left out of this build rather than throwing out of it.
	if px - px ~= 0 or py - py ~= 0 then return end
	N = N + 1
	Kind[N], Ref[N], Aux[N], X[N], Y[N], Z[N] = k, r, a, px, py, pz
	local s = G.Size
	local ck = Key(floor(px / s), floor(py / s))
	local b = Cells[ck]
	if not b then b = { n = 0 } Cells[ck] = b end
	if b.n == 0 then UsedN = UsedN + 1 Used[UsedN] = b end
	b.n = b.n + 1
	b[b.n] = N
end

--- Largest query radius the grid answers (the engage range, at least MIN_R).
function G.MaxRange()
	local cv = PB.CV and PB.CV.EngageRange
	return max(cv and cv:GetFloat() or MIN_R, MIN_R)
end

--- Rebuilds when the last build is PERIOD old (or Force). Entries: PB vehicles (Ref = unit), soldiers (Ref = NPC,
--- Aux = squad), living humans (Ref = player).
function G.Build(now, force)
	if not force and now - G.BuiltAt < PERIOD and now >= G.BuiltAt then return end
	G.BuiltAt, G.Builds = now, G.Builds + 1
	for i = 1, UsedN do Used[i].n = 0 end
	UsedN, N = 0, 0
	for i = #Ref, 1, -1 do Ref[i], Aux[i] = nil, nil end -- no stale references keep dead entities alive
	G.Size = G.MaxRange() + MARGIN
	local units = PB.Units and PB.Units.List
	if units then
		for _, u in ipairs(units) do
			local p = u.Alive and u.Pos -- callers apply their own conditions (Activated, side, safe zone)
			if p then Put(1, u, nil, p.x, p.y, p.z) end
		end
	end
	local inf = PB.Infantry
	if inf and inf.Squads then
		for _, sq in ipairs(inf.Squads) do
			for _, m in ipairs(sq.Members) do
				if IsValid(m) then
					local p = m:GetPos()
					Put(2, m, sq, p.x, p.y, p.z)
				end
			end
		end
	end
	for _, ply in ipairs(player.GetAll()) do
		if ply:Alive() then
			local p = ply:GetPos()
			Put(3, ply, nil, p.x, p.y, p.z)
		end
	end
	G.Count = N
end

--- Fills Out with the slots of every entry that can be within R of (Px, Py) (a superset; see the header) and returns
--- their number. R up to G.MaxRange() visits the 3x3 cells; a larger R visits ceil((R + MARGIN) / Size) rings (the
--- header's argument with that many cells per axis), so the result is still a superset.
function G.Near(px, py, r, out)
	local s = G.Size
	local cx, cy = floor(px / s), floor(py / s)
	local lim = (r + MARGIN) * (r + MARGIN)
	local span = r + MARGIN > s and math.ceil((r + MARGIN) / s) or 1
	local k = 0
	for dx = -span, span do
		for dy = -span, span do
			local b = Cells[Key(cx + dx, cy + dy)]
			if b then
				for i = 1, b.n do
					local slot = b[i]
					local ex, ey = X[slot] - px, Y[slot] - py
					if ex * ex + ey * ey <= lim then k = k + 1 out[k] = slot end
				end
			end
		end
	end
	for i = k + 1, #out do out[i] = nil end
	return k
end

--- Forgets the last build (tests, or after teleporting many entities).
function G.Invalidate() G.BuiltAt = -math.huge end
