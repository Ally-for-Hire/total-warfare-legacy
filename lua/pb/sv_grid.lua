-- One spatial grid for every "who is near X" question (docs/MODEL.md G3): PB vehicles, PB soldiers and human players are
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

local function Key(CX, CY) return (CX + 32768) * 65536 + (CY + 32768) end

local function Put(K, R, A, Px, Py, Pz)
	N = N + 1
	Kind[N], Ref[N], Aux[N], X[N], Y[N], Z[N] = K, R, A, Px, Py, Pz
	local S = G.Size
	local Ck = Key(floor(Px / S), floor(Py / S))
	local B = Cells[Ck]
	if not B then B = { n = 0 } Cells[Ck] = B end
	if B.n == 0 then UsedN = UsedN + 1 Used[UsedN] = B end
	B.n = B.n + 1
	B[B.n] = N
end

--- Largest query radius the grid answers (the engage range, at least MIN_R).
function G.MaxRange()
	local CV = PB.CV and PB.CV.EngageRange
	return max(CV and CV:GetFloat() or MIN_R, MIN_R)
end

--- Rebuilds when the last build is PERIOD old (or Force). Entries: PB vehicles (Ref = unit), soldiers (Ref = NPC,
--- Aux = squad), living humans (Ref = player).
function G.Build(Now, Force)
	if not Force and Now - G.BuiltAt < PERIOD and Now >= G.BuiltAt then return end
	G.BuiltAt, G.Builds = Now, G.Builds + 1
	for I = 1, UsedN do Used[I].n = 0 end
	UsedN, N = 0, 0
	for I = #Ref, 1, -1 do Ref[I], Aux[I] = nil, nil end -- no stale references keep dead entities alive
	G.Size = G.MaxRange() + MARGIN
	local Units = PB.Units and PB.Units.List
	if Units then
		for _, U in ipairs(Units) do
			local P = U.Alive and U.Pos -- callers apply their own conditions (Activated, side, safe zone)
			if P then Put(1, U, nil, P.x, P.y, P.z) end
		end
	end
	local Inf = PB.Infantry
	if Inf and Inf.Squads then
		for _, Sq in ipairs(Inf.Squads) do
			for _, M in ipairs(Sq.Members) do
				if IsValid(M) then
					local P = M:GetPos()
					Put(2, M, Sq, P.x, P.y, P.z)
				end
			end
		end
	end
	for _, Ply in ipairs(player.GetAll()) do
		if Ply:Alive() then
			local P = Ply:GetPos()
			Put(3, Ply, nil, P.x, P.y, P.z)
		end
	end
	G.Count = N
end

--- Fills Out with the slots of every entry that can be within R of (Px, Py) (a superset; see the header) and returns
--- their number. R must not exceed G.MaxRange().
function G.Near(Px, Py, R, Out)
	local S = G.Size
	local CX, CY = floor(Px / S), floor(Py / S)
	local Lim = (R + MARGIN) * (R + MARGIN)
	local K = 0
	for Dx = -1, 1 do
		for Dy = -1, 1 do
			local B = Cells[Key(CX + Dx, CY + Dy)]
			if B then
				for I = 1, B.n do
					local Slot = B[I]
					local Ex, Ey = X[Slot] - Px, Y[Slot] - Py
					if Ex * Ex + Ey * Ey <= Lim then K = K + 1 Out[K] = Slot end
				end
			end
		end
	end
	for I = K + 1, #Out do Out[I] = nil end
	return K
end

--- Forgets the last build (tests, or after teleporting many entities).
function G.Invalidate() G.BuiltAt = -math.huge end
