-- PB vehicle lanes (docs/VNAV.md): a vehicle-only navigation lattice. The NPC navmesh is sized for people, so wide
-- hulls were routed into gaps they could not pass. Lanes are built by sweeping vehicle-sized hulls, cached per map,
-- and corrected by experience: edges vehicles drove cleanly become proven, wedges count against an edge until it is
-- dropped. Routing prefers proven, roomy ground and pays for exposure to known enemies.
--
-- Layout (compact, no per-cell tables): lattice of Step units from (X0, Y0), W x H cells, cell i = Y * W + X + 1.
--   Z[i]   ground height, or false when the cell is not drivable
--   Cl     string, byte i = clearance class 0..4 of the cell (largest RADII hull that fits there)
--   E      string, byte (i - 1) * 8 + d = class of the edge from cell i in direction d (0 = no edge)
--   Trust  [edge key] = proven (+) / failed (-) count; key = lower cell * 8 + forward direction

PB.VNav = PB.VNav or { Ready = false, Trust = {}, Stats = { Searches = 0, Fails = 0, Fallbacks = 0, Iter = 0 } }
local VN = PB.VNav
local math_floor, math_abs, math_max, math_min, math_sqrt = math.floor, math.abs, math.max, math.min, math.sqrt
local string_byte, SysTime, Vector = string.byte, SysTime, Vector

local VERSION = 2 -- 2: water cells are not drivable
local BASE_STEP, MAX_CELLS = 160, 90000
VN.RADII = { 72, 120, 168, 216 }      -- clearance classes: hull half-size in units
local RADII = VN.RADII
local DX = { 1, 1, 0, -1, -1, -1, 0, 1 }
local DY = { 0, 1, 1, 1, 0, -1, -1, -1 }
local DLEN = { 1, 1.4142, 1, 1.4142, 1, 1.4142, 1, 1.4142 }
local function Opp(D) return (D + 3) % 8 + 1 end
local UNKNOWN_K, TIGHT_K, FAIL_K, STEEP_K, DROP_AT = 0.35, 0.25, 1.5, 2, -3
local TRUST_MAX, TRUST_MIN = 10, -6

local Yield = function() PB.Sched.Yield() end

--- Clearance class a vehicle of half-width HalfW needs (1..4); nil when it is wider than every class.
function VN.NeedClass(HalfW)
	for K, R in ipairs(RADII) do if R >= HalfW then return K end end
	return nil
end

-- Cell helpers -------------------------------------------------------------------------------------------------------

local function CellXY(X, Y) return math_floor(X / VN.Step) - VN.X0, math_floor(Y / VN.Step) - VN.Y0 end
local function Index(CX, CY)
	if CX < 0 or CY < 0 or CX >= VN.W or CY >= VN.H then return nil end
	return CY * VN.W + CX + 1
end
local function Center(I)
	local CX, CY = (I - 1) % VN.W, math_floor((I - 1) / VN.W)
	return (CX + VN.X0 + 0.5) * VN.Step, (CY + VN.Y0 + 0.5) * VN.Step
end
local function EdgeClass(I, D) return string_byte(VN.E, (I - 1) * 8 + D) or 0 end
local function Neighbor(I, D)
	local CX, CY = (I - 1) % VN.W, math_floor((I - 1) / VN.W)
	return Index(CX + DX[D], CY + DY[D])
end
local function EdgeKey(I, D)
	if D <= 4 then return I * 8 + D end
	return Neighbor(I, D) * 8 + Opp(D)
end
VN.EdgeKey, VN.Neighbor, VN.EdgeClass = EdgeKey, Neighbor, EdgeClass

--- Installs a lattice (from a build, the cache, or a test).
function VN.FromArrays(T)
	VN.Step, VN.X0, VN.Y0, VN.W, VN.H = T.Step, T.X0, T.Y0, T.W, T.H
	VN.Z, VN.Cl, VN.E = T.Z, T.Cl, T.E
	VN.Gen = (VN.Gen or 0) + 1
	VN.Ready = true
end

--- Nearest drivable cell to Pos for class Need: the cell itself, else the closest within Rings, at a height near Pos.
function VN.Nearest(Pos, Need, Rings)
	if not VN.Ready or not PB.Nav.InWorld(Pos) then return nil end
	local CX, CY = CellXY(Pos.x, Pos.y)
	local Best, BestD
	for R = 0, Rings or 3 do
		for OX = -R, R do
			for OY = -R, R do
				if math_max(math_abs(OX), math_abs(OY)) == R then
					local I = Index(CX + OX, CY + OY)
					local Z = I and VN.Z[I]
					if Z and math_abs(Z - Pos.z) < 220 and (string_byte(VN.Cl, I) or 0) >= Need then
						local D = OX * OX + OY * OY
						if not BestD or D < BestD then Best, BestD = I, D end
					end
				end
			end
		end
		if Best then return Best end
	end
end

-- Building (time-sliced job) -----------------------------------------------------------------------------------------

local GTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local HTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local Mins, Maxs = {}, {}
for K, R in ipairs(RADII) do Mins[K], Maxs[K] = Vector(-R, -R, 0), Vector(R, R, 64) end
local TA, TB = Vector(), Vector()
local Traces = 0
local function Counted() Traces = Traces + 1 if Traces % 8 == 0 then Yield() end end

local function Ground(X, Y, ZHint)
	TA:SetUnpacked(X, Y, ZHint + 150) TB:SetUnpacked(X, Y, ZHint - 260)
	GTr.start, GTr.endpos = TA, TB
	util.TraceLine(GTr)
	Counted()
	local O = GTr.output
	if not O.Hit or O.StartSolid or O.HitNormal.z < 0.72 then return nil end
	return O.HitPos.z
end

local function Fits(X, Y, Z, K)
	TA:SetUnpacked(X, Y, Z + 28)
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TA, Mins[K], Maxs[K]
	util.TraceHull(HTr)
	Counted()
	return not HTr.output.Hit
end

local function Sweeps(AX, AY, AZ, BX, BY, BZ, K)
	TA:SetUnpacked(AX, AY, AZ + 28) TB:SetUnpacked(BX, BY, BZ + 28)
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TB, Mins[K], Maxs[K]
	util.TraceHull(HTr)
	Counted()
	return not HTr.output.Hit
end

--- Builds the lattice over the area the NPC graph covers (its nodes seed ground heights). Runs inside a PB job.
function VN.Build()
	local Nav = PB.Nav
	if not Nav.Ready or Nav.Count == 0 then return end
	local T0 = SysTime()
	local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge
	for N = 1, Nav.Count do
		local P = Nav.Pos[N]
		if Nav.InWorld(P) then
			MinX, MinY, MaxX, MaxY = math_min(MinX, P.x), math_min(MinY, P.y), math_max(MaxX, P.x), math_max(MaxY, P.y)
		end
	end
	local Step = math_max(BASE_STEP, math.ceil(math_sqrt((MaxX - MinX) * (MaxY - MinY) / MAX_CELLS)))
	local X0, Y0 = math_floor(MinX / Step) - 2, math_floor(MinY / Step) - 2
	local W, H = math_floor(MaxX / Step) + 3 - X0, math_floor(MaxY / Step) + 3 - Y0
	local N = W * H
	-- Seed heights from the NPC graph (the node nearest each cell centre), then let neighbours of seeded cells try too.
	local Hint, HintD = {}, {}
	for Node = 1, Nav.Count do
		local P = Nav.Pos[Node]
		if Nav.InWorld(P) then
			local CX, CY = math_floor(P.x / Step) - X0, math_floor(P.y / Step) - Y0
			local I = CY * W + CX + 1
			local Mx, My = (CX + X0 + 0.5) * Step, (CY + Y0 + 0.5) * Step
			local D = (P.x - Mx) ^ 2 + (P.y - My) ^ 2
			if not HintD[I] or D < HintD[I] then Hint[I], HintD[I] = P.z, D end
		end
	end
	for I in pairs(HintD) do
		local CX, CY = (I - 1) % W, math_floor((I - 1) / W)
		for D = 1, 8 do
			local NX, NY = CX + DX[D], CY + DY[D]
			if NX >= 0 and NY >= 0 and NX < W and NY < H then
				local J = NY * W + NX + 1
				if not Hint[J] then Hint[J] = Hint[I] end
			end
		end
	end
	Yield()

	local Z, Cl = {}, {}
	for I = 1, N do Z[I], Cl[I] = false, 0 end
	for I, ZH in pairs(Hint) do
		local CX, CY = (I - 1) % W, math_floor((I - 1) / W)
		local X, Y = (CX + X0 + 0.5) * Step, (CY + Y0 + 0.5) * Step
		local G = Ground(X, Y, ZH)
		-- Water deeper than a hull's belly drowns engines and floats tanks off their tracks: not a lane.
		if G then TA:SetUnpacked(X, Y, G + 24) if bit.band(util.PointContents(TA), CONTENTS_WATER) ~= 0 then G = nil end end
		if G then
			local K = 0
			while K < #RADII and Fits(X, Y, G, K + 1) do K = K + 1 end
			if K > 0 then Z[I], Cl[I] = G, K end
		end
	end

	local E = {}
	for I = 1, N * 8 do E[I] = 0 end
	local Edges = 0
	for I = 1, N do
		local ZA = Z[I]
		if ZA then
			local CX, CY = (I - 1) % W, math_floor((I - 1) / W)
			local AX, AY = (CX + X0 + 0.5) * Step, (CY + Y0 + 0.5) * Step
			for D = 1, 4 do
				local NX, NY = CX + DX[D], CY + DY[D]
				local J = (NX >= 0 and NY >= 0 and NX < W and NY < H) and NY * W + NX + 1 or nil
				local ZB = J and Z[J]
				if ZB then
					local Len = Step * DLEN[D]
					local BX, BY = (NX + X0 + 0.5) * Step, (NY + Y0 + 0.5) * Step
					if math_abs(ZB - ZA) <= Len * 0.6 then
						local G = Ground((AX + BX) * 0.5, (AY + BY) * 0.5, (ZA + ZB) * 0.5)
						if G and math_abs(G - (ZA + ZB) * 0.5) < 48 then
							for K = math_min(Cl[I], Cl[J]), 1, -1 do
								if Sweeps(AX, AY, ZA, BX, BY, ZB, K) then
									E[(I - 1) * 8 + D], E[(J - 1) * 8 + Opp(D)] = K, K
									Edges = Edges + 1
									break
								end
							end
						end
					end
				end
			end
		end
	end

	local Bytes = {}
	for I = 1, N * 8 do Bytes[I] = string.char(E[I]) end
	local ClB = {}
	for I = 1, N do ClB[I] = string.char(Cl[I]) end
	local T = { V = VERSION, Map = game.GetMap(), MapSize = file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME"), Step = Step,
		X0 = X0, Y0 = Y0, W = W, H = H, Z = Z, Cl = table.concat(ClB), E = table.concat(Bytes) }
	VN.FromArrays(T)
	VN.Save(T)
	VN.Stats.BuildS, VN.Stats.Cells, VN.Stats.Edges = SysTime() - T0, N, Edges
	print(string.format("[PB] vehicle lanes: %dx%d cells of %d u, %d edges, built in %.1f s (cached)", W, H, Step, Edges, SysTime() - T0))
end

-- Cache --------------------------------------------------------------------------------------------------------------

local function CachePath() return "pb/vnav/" .. game.GetMap() .. ".dat" end
local function TrustPath() return "pb/vnav/" .. game.GetMap() .. "_trust.txt" end

function VN.Save(T)
	file.CreateDir("pb/vnav")
	local Z = {}
	for I = 1, T.W * T.H do Z[I] = T.Z[I] and math_floor(T.Z[I] + 0.5) or false end
	local Out = { V = T.V, Map = T.Map, MapSize = T.MapSize, NavSource = PB.Nav.Source, NavCount = PB.Nav.Count, Step = T.Step, X0 = T.X0, Y0 = T.Y0, W = T.W, H = T.H, Z = Z,
		Cl = util.Base64Encode(T.Cl, true), E = util.Base64Encode(T.E, true) }
	file.Write(CachePath(), util.Compress(util.TableToJSON(Out)))
end

function VN.Load()
	local Raw = file.Read(CachePath(), "DATA")
	local T = Raw and util.JSONToTable(util.Decompress(Raw) or "")
	if not T or T.V ~= VERSION or T.MapSize ~= file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME") then return false end
	-- Lanes are seeded from the general graph: a new navmesh (or other source) on this map means a better seed, so build
	-- once more (a few seconds, sliced) and cache that.
	if T.NavSource and (T.NavSource ~= PB.Nav.Source or math.abs((T.NavCount or 0) - PB.Nav.Count) > PB.Nav.Count * 0.2) then return false end
	-- An untrusted cache must not drive a huge loop: sane dimensions, numbers and arrays, else rebuild.
	local function N(X) return type(X) == "number" and X == X and X > -1e7 and X < 1e7 end
	if not (N(T.W) and N(T.H) and N(T.Step) and N(T.X0) and N(T.Y0) and T.W >= 1 and T.H >= 1 and T.Step > 0
		and T.W * T.H <= MAX_CELLS * 4 and type(T.Z) == "table" and type(T.Cl) == "string" and type(T.E) == "string") then return false end
	T.Cl, T.E = util.Base64Decode(T.Cl), util.Base64Decode(T.E)
	if not (T.Cl and T.E and #T.E == T.W * T.H * 8) then return false end
	for I = 1, T.W * T.H do if T.Z[I] == nil then T.Z[I] = false end end
	VN.FromArrays(T)
	local TR = util.JSONToTable(file.Read(TrustPath(), "DATA") or "") or {}
	VN.Trust = {}
	for K, V in pairs(type(TR) == "table" and TR or {}) do
		local Key, Val = tonumber(K), tonumber(V)
		if Key and Val then VN.Trust[Key] = math.Clamp(Val, TRUST_MIN, TRUST_MAX) end
	end
	print(string.format("[PB] vehicle lanes: loaded %dx%d cells of %d u from cache", T.W, T.H, T.Step))
	return true
end

function VN.SaveTrust()
	if not VN.TrustDirty then return end
	VN.TrustDirty = false
	file.CreateDir("pb/vnav")
	file.Write(TrustPath(), util.TableToJSON(VN.Trust))
end

-- Experience ---------------------------------------------------------------------------------------------------------

local function DirBetween(I, J)
	for D = 1, 8 do if Neighbor(I, D) == J then return D end end
end

--- A vehicle moved from cell A to the neighbouring cell B along an edge: one more proof that edge drives.
function VN.Drove(PA, PB_)
	if not VN.Ready then return end
	local CX, CY = CellXY(PA.x, PA.y)
	local I = Index(CX, CY)
	local BX, BY = CellXY(PB_.x, PB_.y)
	local J = Index(BX, BY)
	if not (I and J) or I == J then return end
	local D = DirBetween(I, J)
	if not D or EdgeClass(I, D) == 0 then return end
	local K = EdgeKey(I, D)
	VN.Trust[K] = math_min((VN.Trust[K] or 0) + 1, TRUST_MAX)
	VN.TrustDirty = true
end

--- A vehicle wedged at Pos facing Fwd: the edge it was trying counts against itself.
function VN.Wedged(Pos, Fwd)
	if not VN.Ready then return end
	local CX, CY = CellXY(Pos.x, Pos.y)
	local I = Index(CX, CY)
	if not I then return end
	local Best, BestDot
	for D = 1, 8 do
		local L = DLEN[D]
		local Dot = (DX[D] * Fwd.x + DY[D] * Fwd.y) / L
		if EdgeClass(I, D) > 0 and (not BestDot or Dot > BestDot) then Best, BestDot = D, Dot end
	end
	if not Best or BestDot < 0.5 then return end
	local K = EdgeKey(I, Best)
	VN.Trust[K] = math_max(math_min(VN.Trust[K] or 0, 0) - 1, TRUST_MIN)
	VN.TrustDirty = true
end

-- Search -------------------------------------------------------------------------------------------------------------

local Stamp, GS, Came, HeapN, HeapF = {}, {}, {}, {}, {}
local SGen = 0

local function Push(Size, N, F)
	Size = Size + 1
	local I = Size
	while I > 1 do
		local P = math_floor(I / 2)
		if HeapF[P] <= F then break end
		HeapN[I], HeapF[I] = HeapN[P], HeapF[P]
		I = P
	end
	HeapN[I], HeapF[I] = N, F
	return Size
end
local function Pop(Size)
	local Top = HeapN[1]
	local LN, LF = HeapN[Size], HeapF[Size]
	Size = Size - 1
	local I = 1
	while true do
		local C = I * 2
		if C > Size then break end
		if C < Size and HeapF[C + 1] < HeapF[C] then C = C + 1 end
		if HeapF[C] >= LF then break end
		HeapN[I], HeapF[I] = HeapN[C], HeapF[C]
		I = C
	end
	if Size > 0 then HeapN[I], HeapF[I] = LN, LF end
	return Top, Size
end

local function AvoidPenalty(X, Y, Avoid)
	local P = 0
	for I = 1, #Avoid do
		local A = Avoid[I]
		local D2 = (X - A[1].x) ^ 2 + (Y - A[1].y) ^ 2
		if D2 < A[2] then P = P + A[3] * (1 - D2 / A[2]) end
	end
	return P
end

--- A* over the lattice for class Need. Returns the cell list from start to goal, or nil.
function VN.Search(S, G, Need, Avoid, MaxIter)
	SGen = SGen + 1
	local Gen, Gen0 = SGen, VN.Gen
	-- Pinned for this search: the lattice can be rebuilt while a search is paused between slices.
	local W, Step, Z, Trust, E = VN.W, VN.Step, VN.Z, VN.Trust, VN.E
	local GX, GY = (G - 1) % W, math_floor((G - 1) / W)
	local function H(I)
		local DXc, DYc = math_abs((I - 1) % W - GX), math_abs(math_floor((I - 1) / W) - GY)
		return (math_max(DXc, DYc) + 0.4142 * math_min(DXc, DYc)) * Step
	end
	Stamp[S], GS[S], Came[S] = Gen, 0, nil
	local Size = Push(0, S, H(S))
	local Iter = 0
	while Size > 0 do
		local Cur
		Cur, Size = Pop(Size)
		if Cur == G then
			local Out, N = {}, G
			while N do Out[#Out + 1] = N N = Came[N] end
			for I = 1, math_floor(#Out / 2) do Out[I], Out[#Out - I + 1] = Out[#Out - I + 1], Out[I] end
			VN.LastIter = Iter
			return Out
		end
		Iter = Iter + 1
		if Iter > (MaxIter or 60000) then break end
		if Iter % 256 == 0 then
			Yield()
			if VN.Gen ~= Gen0 then return nil end
		end
		local CG, ZC = GS[Cur], Z[Cur]
		local Base = (Cur - 1) * 8
		for D = 1, 8 do
			local K = string_byte(E, Base + D) or 0
			local Nb = K >= Need and Neighbor(Cur, D)
			if Nb and Z[Nb] then
				local T = Trust[EdgeKey(Cur, D)]
				if not (T and T <= DROP_AT) then
					local Len = Step * DLEN[D]
					local Mul = 1 + (T == nil and UNKNOWN_K or (T < 0 and -T * FAIL_K or 0)) + (K == Need and TIGHT_K or 0)
					Mul = Mul + math_abs(Z[Nb] - ZC) / Len * STEEP_K
					if Avoid and #Avoid > 0 then
						local X, Y = Center(Nb)
						Mul = Mul + AvoidPenalty(X, Y, Avoid)
					end
					local TG = CG + Len * Mul
					if Stamp[Nb] ~= Gen or TG < GS[Nb] then
						Stamp[Nb], GS[Nb], Came[Nb] = Gen, TG, Cur
						Size = Push(Size, Nb, TG + H(Nb))
					end
				end
			end
		end
	end
	VN.LastIter = Iter
	return nil
end

--- True when a straight drive from cell A to cell B stays on edges of class Need (samples every half cell).
function VN.Straight(A, B, Need)
	local AX, AY = Center(A)
	local BX, BY = Center(B)
	local L = math_sqrt((BX - AX) ^ 2 + (BY - AY) ^ 2)
	local Steps = math.ceil(L / (VN.Step * 0.5))
	local Prev = A
	for S = 1, Steps do
		local F = S / Steps
		local CX, CY = CellXY(AX + (BX - AX) * F, AY + (BY - AY) * F)
		local I = Index(CX, CY)
		if not I then return false end
		if I ~= Prev then
			local D = DirBetween(Prev, I)
			if not D or EdgeClass(Prev, D) < Need then return false end
			local T = VN.Trust[EdgeKey(Prev, D)]
			if T and T < 0 then return false end
			Prev = I
		end
	end
	return true
end

--- Cell list -> few long legs: each leg is as long as the lattice allows a straight drive (at most 24 cells).
function VN.Smooth(Cells, Need, To)
	local Out, A, I = {}, 1, 1
	while A < #Cells do
		local Far = A + 1
		for K = math_min(#Cells, A + 24), A + 2, -1 do
			if VN.Straight(Cells[A], Cells[K], Need) then Far = K break end
		end
		local X, Y = Center(Cells[Far])
		Out[#Out + 1] = Vector(X, Y, VN.Z[Cells[Far]] + 8)
		A = Far
		I = I + 1
		if I % 8 == 0 then Yield() end
	end
	if To then Out[#Out] = To end
	return Out
end

-- Requests (same contract as PB.Nav.Request; falls back to it when the lattice cannot answer) -------------------------

VN.Queue = VN.Queue or {}

function VN.Request(Requester, From, To, Avoid, Callback, Opts)
	local Need = Opts and Opts.Need
	if not (VN.Ready and Need) then return PB.Nav.Request(Requester, From, To, Avoid, Callback, Opts) end
	for I = #VN.Queue, 1, -1 do if VN.Queue[I].Requester == Requester then table.remove(VN.Queue, I) end end
	VN.Queue[#VN.Queue + 1] = { Requester = Requester, From = From, To = To, Avoid = Avoid, Callback = Callback, Opts = Opts }
	if not PB.Sched.JobRunning("vnav_solve") then PB.Sched.Job("vnav_solve", VN.Drain) end
end

function VN.Drain()
	local St = VN.Stats
	while #VN.Queue > 0 do
		local Req = table.remove(VN.Queue, 1)
		local Need = Req.Opts.Need
		local S, G = VN.Nearest(Req.From, Need), VN.Nearest(Req.To, Need, 6)
		local Cells = S and G and (S == G and { S } or VN.Search(S, G, Need, Req.Avoid))
		St.Searches, St.Iter = St.Searches + 1, St.Iter + (VN.LastIter or 0)
		if Cells then
			Req.Callback(VN.Smooth(Cells, Need, Req.To), "lane")
		else
			-- Off the lattice or no lane for this hull: the general graph still gives a route rather than none.
			St.Fails, St.Fallbacks = St.Fails + 1, St.Fallbacks + 1
			local Why = not S and "NoStart" or (not G and "NoGoal" or "NoRoute")
			St[Why] = (St[Why] or 0) + 1
			St["Need" .. tostring(Need)] = (St["Need" .. tostring(Need)] or 0) + 1
			PB.Nav.Request(Req.Requester, Req.From, Req.To, Req.Avoid, Req.Callback, Req.Opts)
		end
		Yield()
	end
end

-- Lifecycle ----------------------------------------------------------------------------------------------------------

local VNavCV = CreateConVar("pb_vnav", "1", FCVAR_ARCHIVE, "1 = vehicles route on PB's own vehicle lanes (built once per map, cached).", 0, 1)

hook.Add("PB_NavReady", "PB_VNav", function()
	if not VNavCV:GetBool() then return end
	VN.Ready = false
	if VN.Load() then return end
	PB.Sched.Job("vnav_build", VN.Build)
end)

timer.Create("PB_VNavTrust", 60, 0, function() if VN.Ready then VN.SaveTrust() end end)

-- Debug: draw the lanes near the caller for 15 s (colour = clearance class; red = failed, green = proven).
concommand.Add("pb_vnav_draw", function(Ply)
	if IsValid(Ply) and not (Ply:IsListenServerHost() or Ply:IsAdmin()) then return end
	if not VN.Ready then MsgN("[PB] vehicle lanes not ready") return end
	local P = IsValid(Ply) and Ply:GetPos() or Vector()
	local CX, CY = CellXY(P.x, P.y)
	local Cols = { Color(120, 120, 120), Color(80, 140, 255), Color(255, 220, 60), Color(255, 255, 255) }
	for OX = -25, 25 do
		for OY = -25, 25 do
			local I = Index(CX + OX, CY + OY)
			if I and VN.Z[I] then
				local AX, AY = Center(I)
				for D = 1, 4 do
					local K = EdgeClass(I, D)
					local J = K > 0 and Neighbor(I, D)
					if J then
						local BX, BY = Center(J)
						local T = VN.Trust[EdgeKey(I, D)]
						local C = T and (T < 0 and Color(255, 40, 40) or Color(40, 255, 80)) or Cols[K]
						debugoverlay.Line(Vector(AX, AY, VN.Z[I] + 12), Vector(BX, BY, VN.Z[J] + 12), 15, C, true)
					end
				end
			end
		end
	end
	MsgN(string.format("[PB] vehicle lanes drawn around you (step %d u, %d searches, %d fallbacks)", VN.Step, VN.Stats.Searches, VN.Stats.Fallbacks))
end, nil, "Draw the vehicle lanes around you for a while (debug overlay, listen/singleplayer).")

concommand.Add("pb_vnav_rebuild", function(Ply)
	if IsValid(Ply) and not (Ply:IsListenServerHost() or Ply:IsAdmin()) then return end
	VN.Ready = false
	PB.Sched.Job("vnav_build", VN.Build)
end, nil, "Rebuild the vehicle lanes for this map (cached afterwards).")
