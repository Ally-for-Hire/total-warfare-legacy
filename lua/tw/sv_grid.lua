-- One spatial grid for every "who is near X" question (dev/docs/MODEL.md G3): TW vehicles, TW soldiers and human players are
-- binned into square cells, rebuilt at most every PERIOD seconds, and a query visits the 3x3 cells around a point.
--
-- Correctness (superset): cells are Size = R_max + MARGIN wide, where MARGIN bounds how far anything moves in PERIOD
-- (600 u in 0.25 s is 8640 km/h for a vehicle, far above any). An entity within R <= R_max of the query point now was
-- within R + MARGIN <= Size of it at build time, so its build-time cell differs from the point's by at most one in each
-- axis: the 3x3 cells contain it. Near() therefore returns every entity that can be within R (and some that are not);
-- callers keep their own exact distance tests, so their results are the same as an all-pairs scan.
-- Cost: Build O(M) per PERIOD (M = vehicles + soldiers + humans + foreign NPCs; reused arrays, no garbage once warm), a query O(9 + k)
-- with k the entities in those cells, instead of O(M) per query.

TW = TW or {}
TW.Grid = TW.Grid or {}
local G = TW.Grid

local floor, max = math.floor, math.max
local PERIOD, MARGIN, MIN_R = 0.25, 600, 3200

G.KIND_UNIT, G.KIND_SOLDIER, G.KIND_HUMAN, G.KIND_FOREIGN = 1, 2, 3, 4
local Kind, Ref, Aux, X, Y, Z = {}, {}, {}, {}, {}, {}
G.Kind, G.Ref, G.Aux, G.X, G.Y, G.Z = Kind, Ref, Aux, X, Y, Z
local Cells, Used = {}, {}
local N, UsedN = 0, 0
G.BuiltAt, G.Size, G.Builds = -math.huge, MIN_R + MARGIN, 0

local function Key(cellX, cellY) return (cellX + 32768) * 65536 + (cellY + 32768) end

local function Put(kind, ref, aux, posX, posY, posZ)
	-- A NaN or infinite position (a part a weapon broke) has no cell: left out of this build rather than throwing out of it.
	if posX - posX ~= 0 or posY - posY ~= 0 then return end
	N = N + 1
	Kind[N], Ref[N], Aux[N], X[N], Y[N], Z[N] = kind, ref, aux, posX, posY, posZ
	local cellSize = G.Size
	local cellKey = Key(floor(posX / cellSize), floor(posY / cellSize))
	local bucket = Cells[cellKey]
	if not bucket then bucket = { n = 0 } Cells[cellKey] = bucket end
	if bucket.n == 0 then UsedN = UsedN + 1 Used[UsedN] = bucket end
	bucket.n = bucket.n + 1
	bucket[bucket.n] = N
end

--- Largest query radius the grid answers (the engage range, at least MIN_R).
function G.MaxRange()
	local cv = TW.CV and TW.CV.EngageRange
	return max(cv and cv:GetFloat() or MIN_R, MIN_R)
end

--- Rebuilds when the last build is PERIOD old (or Force). Entries: TW vehicles (Ref = unit), soldiers (Ref = NPC,
--- Aux = squad), living humans (Ref = player), living foreign NPCs and NextBots (Ref = entity, sv_foreign.lua).
function G.Build(now, force)
	if not force and now - G.BuiltAt < PERIOD and now >= G.BuiltAt then return end
	G.BuiltAt, G.Builds = now, G.Builds + 1
	for i = 1, UsedN do Used[i].n = 0 end
	UsedN, N = 0, 0
	for i = #Ref, 1, -1 do Ref[i], Aux[i] = nil, nil end -- no stale references keep dead entities alive
	G.Size = G.MaxRange() + MARGIN
	local units = TW.Units and TW.Units.List
	if units then
		for _, unit in ipairs(units) do
			local pos = unit.Alive and unit.Pos -- callers apply their own conditions (Activated, side, safe zone)
			if pos then Put(1, unit, nil, pos.x, pos.y, pos.z) end
		end
	end
	local infantry = TW.Infantry
	if infantry and infantry.Squads then
		for _, squad in ipairs(infantry.Squads) do
			for _, soldier in ipairs(squad.Members) do
				if IsValid(soldier) then
					local pos = soldier:GetPos()
					Put(2, soldier, squad, pos.x, pos.y, pos.z)
				end
			end
		end
	end
	for _, ply in ipairs(player.GetAll()) do
		if ply:Alive() then
			local pos = ply:GetPos()
			Put(3, ply, nil, pos.x, pos.y, pos.z)
		end
	end
	local foreign = TW.Foreign and TW.Foreign.List
	if foreign then
		for _, ent in ipairs(foreign) do
			if IsValid(ent) and ent:Health() > 0 then
				local pos = ent:GetPos()
				Put(4, ent, nil, pos.x, pos.y, pos.z)
			end
		end
	end
	G.Count = N
end

--- Fills Out with the slots of every entry that can be within R of (Px, Py) (a superset; see the header) and returns
--- their number. R up to G.MaxRange() visits the 3x3 cells; a larger R visits ceil((R + MARGIN) / Size) rings (the
--- header's argument with that many cells per axis), so the result is still a superset.
function G.Near(pointX, pointY, radius, out)
	local cellSize = G.Size
	local cellX, cellY = floor(pointX / cellSize), floor(pointY / cellSize)
	local limitSqr = (radius + MARGIN) * (radius + MARGIN)
	local span = radius + MARGIN > cellSize and math.ceil((radius + MARGIN) / cellSize) or 1
	local count = 0
	for dx = -span, span do
		for dy = -span, span do
			local bucket = Cells[Key(cellX + dx, cellY + dy)]
			if bucket then
				for i = 1, bucket.n do
					local slot = bucket[i]
					local relX, relY = X[slot] - pointX, Y[slot] - pointY
					if relX * relX + relY * relY <= limitSqr then count = count + 1 out[count] = slot end
				end
			end
		end
	end
	for i = count + 1, #out do out[i] = nil end
	return count
end

--- Forgets the last build (tests, or after teleporting many entities).
function G.Invalidate() G.BuiltAt = -math.huge end
