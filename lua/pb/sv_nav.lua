-- Navigation graph + pathfinding.
-- Sources, best first:
--   1. Source navmesh (.nav)              - navmesh.* API, area centers as nodes
--   2. AI node graph (maps/graphs/*.ain)  - the "map nodes" HL2 NPCs use, parsed from disk
--   3. Procedural trace grid              - sampled around bases/zones when a map has neither
-- Graph build and every path search run inside the time-budgeted scheduler, so a 10k-node map
-- never causes a hitch. Searches reuse generation-stamped arrays (no per-search garbage).

local Vector, SysTime, math_floor, math_sqrt = Vector, SysTime, math.floor, math.sqrt
local util_TraceLine, util_TraceHull = util.TraceLine, util.TraceHull

PB.Nav = PB.Nav or { Source = "none", Count = 0, Ready = false, Pos = {}, Adj = {}, Comp = {}, Hash = {} }
local Nav = PB.Nav

local CELL = 512
local function CellKey(CX, CY) return CX * 65536 + CY end
local function Cell(V) return math_floor(V.x / CELL), math_floor(V.y / CELL) end

--- True for a usable map position. Hang fix (docs/HANG.md): an inf or huge coordinate (a flung or exploded entity, a
--- contact estimated from one) made Cell() return inf, and `for X = CX - 1, CX + 1` never ends there (inf + 1 == inf).
--- Every grid walk over a caller's position checks this first. The comparisons are false for NaN too.
local WORLD_LIM = 1e6
function Nav.InWorld(P)
	return P ~= nil and P.x > -WORLD_LIM and P.x < WORLD_LIM and P.y > -WORLD_LIM and P.y < WORLD_LIM
end

-- Graph construction helpers ---------------------------------------------------------------------

local function NewGraph() return { Pos = {}, Adj = {}, Count = 0, Wid = {}, Rough = {} } end

local function AddNode(G, Pos)
	local N = G.Count + 1
	G.Count, G.Pos[N], G.Adj[N] = N, Pos, {}
	return N
end

local function Link(G, A, B)
	local L = G.Adj[A]
	for I = 1, #L do if L[I] == B then return end end
	L[#L + 1] = B
end

local Yield = function() PB.Sched.Yield() end

local function Finalize(G, Source)
	-- Connected components (so zones/goals are only chosen where a base can actually drive).
	local Comp, NextComp = {}, 0
	for Start = 1, G.Count do
		if not Comp[Start] then
			NextComp = NextComp + 1
			local Stack, Top = { Start }, 1
			Comp[Start] = NextComp
			while Top > 0 do
				local N = Stack[Top]
				Stack[Top] = nil
				Top = Top - 1
				local L = G.Adj[N]
				for I = 1, #L do
					local M = L[I]
					if not Comp[M] then
						Comp[M] = NextComp
						Top = Top + 1
						Stack[Top] = M
					end
				end
			end
			Yield()
		end
	end

	-- Spatial hash for Nearest() lookups.
	local Hash = {}
	for N = 1, G.Count do
		local CX, CY = Cell(G.Pos[N])
		local K = CellKey(CX, CY)
		local Bucket = Hash[K]
		if not Bucket then Bucket = {} Hash[K] = Bucket end
		Bucket[#Bucket + 1] = N
	end

	-- Water at a node (24 u above its floor): vehicles do not route through it (AStar), infantry may.
	local Water, WP = {}, Vector()
	for N = 1, G.Count do
		local P = G.Pos[N]
		WP:SetUnpacked(P.x, P.y, P.z + 24)
		if bit.band(util.PointContents(WP), CONTENTS_WATER) ~= 0 then Water[N] = true end
		if N % 256 == 0 then Yield() end
	end
	Nav.Water, Nav.HasWater = Water, next(Water) ~= nil
	-- Dry pieces: connected through dry nodes only (islands joined by water are separate). War sites and zones must share
	-- a dry piece, so a non-amphibious vehicle can reach every objective without swimming.
	local Dry, NextDry = {}, 0
	for Start = 1, G.Count do
		if not Dry[Start] and not Water[Start] then
			NextDry = NextDry + 1
			local Stack, Top = { Start }, 1
			Dry[Start] = NextDry
			while Top > 0 do
				local N = Stack[Top]
				Stack[Top] = nil
				Top = Top - 1
				local L = G.Adj[N]
				for I = 1, #L do
					local M = L[I]
					if not Dry[M] and not Water[M] then Dry[M] = NextDry Top = Top + 1 Stack[Top] = M end
				end
			end
			Yield()
		end
	end
	Nav.DryComp = Dry

	Nav.Pos, Nav.Adj, Nav.Comp, Nav.Hash, Nav.Count = G.Pos, G.Adj, Comp, Hash, G.Count
	-- Wid[n]: corridor width at the node (navmesh area's short side; nil when the source has no width), Rough[n]: true on soft ground.
	Nav.Wid, Nav.Rough = G.Wid, G.Rough
	Nav.PenW, Nav.PenT = {}, {} -- decaying "vehicles got stuck here" memory (Nav.MarkBad)
	Nav.Source, Nav.Ready, Nav.Generation = Source, G.Count > 0, (Nav.Generation or 0) + 1
	Nav.PathCache = {}

	print(string.format("[PB] Nav ready: %s, %d nodes, %d components", Source, G.Count, NextComp))
	hook.Run("PB_NavReady", Source, G.Count)
end

-- Source 1: navmesh ------------------------------------------------------------------------------

local RoughOut = {}
local RoughTr = { output = RoughOut, mask = MASK_SOLID_BRUSHONLY }

local function BuildFromNavmesh()
	if not (navmesh and navmesh.IsLoaded and navmesh.IsLoaded()) then return end
	if navmesh.GetNavAreaCount() < 30 then return end

	local G, IdOf = NewGraph(), {}
	local Areas = navmesh.GetAllNavAreas()

	for _, Area in ipairs(Areas) do
		if not Area:IsUnderwater() and Area:GetSizeX() >= 40 and Area:GetSizeY() >= 40 then
			local N = AddNode(G, Area:GetCenter())
			IdOf[Area:GetID()] = N
			G.Wid[N] = math.min(Area:GetSizeX(), Area:GetSizeY())
			-- Soft ground (grass, dirt, sand) is slow and bogs wheels: roads and paving are preferred. One short trace per area.
			RoughTr.start = G.Pos[N] + Vector(0, 0, 24)
			RoughTr.endpos = G.Pos[N] - Vector(0, 0, 24)
			util_TraceLine(RoughTr)
			local MT = RoughOut.MatType
			if RoughOut.Hit and (MT == MAT_GRASS or MT == MAT_DIRT or MT == MAT_SAND or MT == MAT_SNOW or MT == MAT_FOLIAGE) then G.Rough[N] = true end
		end
		Yield()
	end

	for _, Area in ipairs(Areas) do
		local I = IdOf[Area:GetID()]
		if I then
			for _, Other in ipairs(Area:GetAdjacentAreas()) do
				local J = IdOf[Other:GetID()]
				if J and G.Pos[J].z - G.Pos[I].z < 72 then Link(G, I, J) end
			end
		end
		Yield()
	end

	if G.Count < 30 then return end
	return G
end

-- Source 2: AI node graph (.ain, format version 37) ----------------------------------------------
-- Layout (Source SDK 2013 ai_network): int version, int mapversion, int numNodes,
-- per node: float x,y,z, float yaw, float offsets[NUM_HULLS=10], byte type, ushort info, short zone;
-- int numLinks, per link: short src, short dest, byte moves[NUM_HULLS].
local AIN_VERSION, NUM_HULLS, NODE_GROUND = 37, 10, 2
local HULL_PREFERENCE = { 8, 6, 3, 1 } -- 1-based: LARGE, MEDIUM, WIDE_HUMAN, HUMAN
local CAP_MOVE_GROUND = 1

local function BuildFromAIN()
	local Path = "maps/graphs/" .. game.GetMap() .. ".ain"
	if not file.Exists(Path, "GAME") then return end

	local F = file.Open(Path, "rb", "GAME")
	if not F then return end

	local Ok, G = pcall(function()
		local Version = F:ReadLong()
		F:ReadLong() -- map version
		local NumNodes = F:ReadLong()
		if Version ~= AIN_VERSION or NumNodes <= 0 or NumNodes > 65535 then return end

		local G, Map = NewGraph(), {}
		for I = 0, NumNodes - 1 do
			local X, Y, Z = F:ReadFloat(), F:ReadFloat(), F:ReadFloat()
			F:ReadFloat() -- yaw
			for _ = 1, NUM_HULLS do F:ReadFloat() end
			local Type = F:ReadByte()
			F:ReadUShort()
			F:ReadShort()
			if Type == NODE_GROUND then Map[I] = AddNode(G, Vector(X, Y, Z)) end
			if I % 256 == 0 then Yield() end
		end

		local NumLinks = F:ReadLong()
		if NumLinks < 0 or NumLinks > 1000000 then return end

		local Links, HullCount = {}, { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
		for I = 1, NumLinks do
			local Src, Dst = F:ReadShort(), F:ReadShort()
			local Moves = {}
			for H = 1, NUM_HULLS do
				local M = F:ReadByte()
				Moves[H] = M
				if bit.band(M, CAP_MOVE_GROUND) ~= 0 then HullCount[H] = HullCount[H] + 1 end
			end
			Links[I] = { Src, Dst, Moves }
			if I % 512 == 0 then Yield() end
		end

		-- Use the biggest hull that still has a usable share of the human-hull links.
		local Hull = 1
		for _, H in ipairs(HULL_PREFERENCE) do
			if HullCount[H] >= HullCount[1] * 0.35 and HullCount[H] > 0 then Hull = H break end
		end

		for I = 1, #Links do
			local L = Links[I]
			local A, B = Map[L[1]], Map[L[2]]
			if A and B and bit.band(L[3][Hull], CAP_MOVE_GROUND) ~= 0 then
				Link(G, A, B)
				Link(G, B, A)
			end
		end

		return G
	end)

	F:Close()
	if not Ok then ErrorNoHalt("[PB] .ain parse failed: " .. tostring(G) .. "\n") return end
	if not G or G.Count < 20 then return end
	return G
end

-- Source 3: procedural grid ----------------------------------------------------------------------

local GRID_SPACING, GRID_HALF = 420, 30 -- 61x61 samples ~ 25k units square
local HULL_MINS, HULL_MAXS = Vector(-44, -44, 0), Vector(44, 44, 48)

local function GridCenters()
	local Centers = {}
	for _, Base in ipairs(PB.ActiveBases()) do Centers[#Centers + 1] = Base:GetPos() end
	if #Centers == 0 then
		for _, Ply in ipairs(player.GetAll()) do Centers[#Centers + 1] = Ply:GetPos() end
	end
	-- At map start there are neither bases nor players: spawn points give real ground. The map origin did not (a map
	-- whose ground lies at z = -8000 got a grid of 0 nodes: every down-trace ended above the ground).
	if #Centers == 0 then
		for _, Cls in ipairs({ "info_player_start", "info_player_deathmatch", "info_player_combine", "info_player_rebel" }) do
			for _, E in ipairs(ents.FindByClass(Cls)) do Centers[#Centers + 1] = E:GetPos() end
		end
	end
	if #Centers == 0 then Centers[1] = Vector(0, 0, 0) end
	return Centers
end

local function BuildFromGrid()
	local Centers = GridCenters()
	local Mid, MinZ, MaxZ = Vector(0, 0, 0), math.huge, -math.huge
	for _, C in ipairs(Centers) do
		Mid:Add(C)
		MinZ, MaxZ = math.min(MinZ, C.z), math.max(MaxZ, C.z)
	end
	Mid:Div(#Centers)

	local G, Index = NewGraph(), {}
	local Tr = {}
	local TraceData = { mask = MASK_SOLID_BRUSHONLY, output = Tr }
	local Top, Bottom = MaxZ + 2500, MinZ - 4000

	for GX = -GRID_HALF, GRID_HALF do
		for GY = -GRID_HALF, GRID_HALF do
			local X, Y = Mid.x + GX * GRID_SPACING, Mid.y + GY * GRID_SPACING
			TraceData.start = Vector(X, Y, Top)
			TraceData.endpos = Vector(X, Y, Bottom)
			util_TraceLine(TraceData)
			if Tr.Hit and not Tr.StartSolid and not Tr.HitSky and Tr.HitNormal.z > 0.75
				and bit.band(util.PointContents(Tr.HitPos + Vector(0, 0, 8)), CONTENTS_WATER) == 0 then
				Index[GX * 1024 + GY] = AddNode(G, Tr.HitPos + Vector(0, 0, 4))
			end
			Yield()
		end
	end

	local HullTr = {}
	local HullData = { mins = HULL_MINS, maxs = HULL_MAXS, mask = MASK_PLAYERSOLID_BRUSHONLY, output = HullTr }
	local Up = Vector(0, 0, 40)
	for GX = -GRID_HALF, GRID_HALF do
		for GY = -GRID_HALF, GRID_HALF do
			local A = Index[GX * 1024 + GY]
			if A then
				for DX = 0, 1 do
					for DY = -1, 1 do
						if DX == 1 or DY == 1 then
							local B = Index[(GX + DX) * 1024 + GY + DY]
							if B and math.abs(G.Pos[A].z - G.Pos[B].z) < GRID_SPACING * 0.55 then
								HullData.start = G.Pos[A] + Up
								HullData.endpos = G.Pos[B] + Up
								util_TraceHull(HullData)
								if not HullTr.Hit then
									Link(G, A, B)
									Link(G, B, A)
								end
							end
						end
					end
				end
			end
			Yield()
		end
	end

	return G
end

-- Build orchestration ----------------------------------------------------------------------------

function Nav.Build(Force)
	if PB.Sched.JobRunning("nav_build") then return end
	if Nav.Ready and not Force then return end

	local Forced = PB.CV.NavSource:GetString()
	PB.Sched.Job("nav_build", function()
		local G
		if Forced == "auto" or Forced == "navmesh" then
			G = BuildFromNavmesh()
			if G then return Finalize(G, "navmesh") end
		end
		if Forced == "auto" or Forced == "ain" then
			G = BuildFromAIN()
			if G then return Finalize(G, "ai nodes") end
		end
		Finalize(BuildFromGrid(), "grid")
	end)
end

hook.Add("InitPostEntity", "PB_NavBuild", function() timer.Simple(4, function() Nav.Build() end) end)
-- No usable graph yet (a map with neither navmesh nor nodes whose first grid found no ground): build again around the
-- players and bases once there are some.
timer.Create("PB_NavRetry", 10, 0, function()
	if Nav.Ready or PB.Sched.JobRunning("nav_build") then return end
	if #player.GetAll() > 0 or #PB.ActiveBases() > 0 then Nav.Build(true) end
end)
concommand.Add("pb_nav_rebuild", function(Ply)
	if IsValid(Ply) and not PB.CanEdit(Ply) then return end
	Nav.Build(true)
end, nil, "Rebuild PB's navigation for this map (slow; the result is cached).")

-- Queries ----------------------------------------------------------------------------------------

--- Nearest node to Pos (optionally restricted to a connected component). Returns id, distSqr.
function Nav.Nearest(Pos, Comp)
	if not Nav.Ready or not Nav.InWorld(Pos) then return end
	local CX, CY = Cell(Pos)
	local Best, BestD = nil, math.huge
	local Hash, NPos, NComp = Nav.Hash, Nav.Pos, Nav.Comp

	for Ring = 0, 4 do
		for X = CX - Ring, CX + Ring do
			for Y = CY - Ring, CY + Ring do
				if Ring == 0 or X == CX - Ring or X == CX + Ring or Y == CY - Ring or Y == CY + Ring then
					local Bucket = Hash[CellKey(X, Y)]
					if Bucket then
						for I = 1, #Bucket do
							local N = Bucket[I]
							if not Comp or NComp[N] == Comp then
								local D = NPos[N]:DistToSqr(Pos)
								if D < BestD then Best, BestD = N, D end
							end
						end
					end
				end
			end
		end
		-- Anything found within this ring is guaranteed closer than anything two rings out.
		if Best and BestD < ((Ring) * CELL) ^ 2 then break end
	end

	if not Best then
		for N = 1, Nav.Count do
			if not Comp or NComp[N] == Comp then
				local D = NPos[N]:DistToSqr(Pos)
				if D < BestD then Best, BestD = N, D end
			end
		end
	end

	return Best, BestD
end

-- A* (binary heap, generation-stamped scratch arrays) ---------------------------------------------

local GScore, Came, Stamp, Closed = {}, {}, {}, {}
local HeapId, HeapF = {}, {}
local Gen = 0
local SliceT = 0
local Empty = {}

local function HeapPush(Size, Id, F)
	Size = Size + 1
	local I = Size
	while I > 1 do
		local P = math_floor(I / 2)
		if HeapF[P] <= F then break end
		HeapId[I], HeapF[I] = HeapId[P], HeapF[P]
		I = P
	end
	HeapId[I], HeapF[I] = Id, F
	return Size
end

local function HeapPop(Size)
	local TopId = HeapId[1]
	local LastId, LastF = HeapId[Size], HeapF[Size]
	Size = Size - 1
	local I = 1
	while true do
		local C = I * 2
		if C > Size then break end
		if C < Size and HeapF[C + 1] < HeapF[C] then C = C + 1 end
		if HeapF[C] >= LastF then break end
		HeapId[I], HeapF[I] = HeapId[C], HeapF[C]
		I = C
	end
	if Size > 0 then HeapId[I], HeapF[I] = LastId, LastF end
	return TopId, Size
end

-- Route modes (learned per goal area and vehicle size through PB.Adapt, see Unit:Repath): 1 = shortest, 2 = stay on wide
-- roads and hard ground, 3 = a deliberately different route (per-node cost jitter) for when the others got stuck.
Nav.Modes = { "std", "wide", "alt" }
local NARROW_K, ROUGH_K = { 2, 5, 3 }, { 0.3, 1, 0.5 }

--- Stamps a "got stuck here" penalty on the nodes around Pos; it fades linearly to nothing over TTL seconds, so a
--- one-off blocker (a wedged unit, a prop) is forgotten while a real choke stays avoided as long as it keeps happening.
local BAD_TTL, BAD_MAX = 150, 400
function Nav.MarkBad(Pos, Weight, Radius)
	if not Nav.Ready or not Nav.InWorld(Pos) then return end
	local Now, R2 = CurTime(), (Radius or 350) ^ 2
	local CX, CY = Cell(Pos)
	local PenW, PenT, NPos = Nav.PenW, Nav.PenT, Nav.Pos
	Nav.BadCount = Nav.BadCount or 0
	for X = CX - 1, CX + 1 do
		for Y = CY - 1, CY + 1 do
			local Bucket = Nav.Hash[CellKey(X, Y)]
			if Bucket then
				for I = 1, #Bucket do
					local N = Bucket[I]
					if NPos[N]:DistToSqr(Pos) < R2 then
						local Left = PenT[N] and math.max(0, (PenT[N] - Now) / BAD_TTL) or 0
						local W = math.min(20, (PenW[N] or 0) * Left + Weight)
						if not PenW[N] then Nav.BadCount = Nav.BadCount + 1 end
						PenW[N], PenT[N] = W, Now + BAD_TTL
					end
				end
			end
		end
	end
end

local function PruneBad()
	local Now, PenW, PenT, N = CurTime(), Nav.PenW, Nav.PenT, 0
	if not PenW then return end
	for K, T in pairs(PenT) do
		if T < Now then PenW[K], PenT[K] = nil, nil else N = N + 1 end
	end
	Nav.BadCount = N
end

local function NodePenalty(Pos, Avoid)
	local P = 0
	for I = 1, #Avoid do
		local A = Avoid[I]
		local C = A[1]
		if A[4] then -- flat (x/y only): learned choke cells carry no height
			local Dx, Dy = Pos.x - C.x, Pos.y - C.y
			if Dx * Dx + Dy * Dy < A[2] then P = P + A[3] end
		elseif Pos:DistToSqr(C) < A[2] then P = P + A[3] end
	end
	return P
end

--- Returns an array of node ids from Start to Goal, or nil. Avoid = { {pos, radiusSqr, weight[, flat]}, ... }.
--- Width (hull width the vehicle needs) and Mode (1..3) shape the cost; Seed varies mode 3. Yields inside the nav_solve job.
local STEEP_K = 8
local HARD_NARROW = 0.5
local function AStar(Start, Goal, Avoid, MaxIter, Width, Mode, Seed, Strict, AllowWater)
	Gen = Gen + 1
	local NPos, NAdj, NWid, NRough, PenW, PenT = Nav.Pos, Nav.Adj, Nav.Wid or Empty, Nav.Rough or Empty, Nav.PenW or Empty, Nav.PenT or Empty
	local NWater = Nav.Water or Empty
	local GoalPos = NPos[Goal]
	local Size, Now = 0, CurTime()
	local NK, RK = NARROW_K[Mode] or 2, ROUGH_K[Mode] or 0.3
	Width = Width or 0
	Seed = Seed or 0
	local Gen0 = Nav.Generation
	SliceT = SysTime()

	Stamp[Start], GScore[Start], Came[Start], Closed[Start] = Gen, 0, nil, nil
	Size = HeapPush(Size, Start, NPos[Start]:Distance(GoalPos))

	local Iter = 0
	while Size > 0 do
		local Cur
		Cur, Size = HeapPop(Size)
		if Cur == Goal then
			Nav.LastIter = Iter
			local Out, N = {}, Goal
			while N do
				Out[#Out + 1] = N
				N = Came[N]
			end
			-- reverse in place
			local L = #Out
			for I = 1, math_floor(L / 2) do Out[I], Out[L - I + 1] = Out[L - I + 1], Out[I] end
			return Out
		end

		if Closed[Cur] ~= Gen then
			Closed[Cur] = Gen
			Iter = Iter + 1
			if Iter > MaxIter then Nav.LastIter = Iter return end
			if Iter % 192 == 0 then
				local St, T1 = Nav.Stats, SysTime()
				if (T1 - SliceT) * 1000 > St.WorstSliceMs then St.WorstSliceMs = (T1 - SliceT) * 1000 end
				local Ticks = PB.Sched.Stats.Ticks
				Yield() -- the shared scratch arrays are only touched by this job, so waiting mid-search is safe
				if PB.Sched.Stats.Ticks ~= Ticks then SliceT = SysTime() end -- it really yielded: a new slice starts
				if Nav.Generation ~= Gen0 then return end -- graph rebuilt underneath us
			end

			local CurPos, CurG = NPos[Cur], GScore[Cur]
			local L = NAdj[Cur]
			for I = 1, #L do
				local Nb = L[I]
				local Wd = NWid[Nb]
				-- A gap under half the hull width the vehicle needs is not a cheaper route, it is a wall: vehicles drove
				-- into spaces their size could never pass and wedged there. Walkers (Width 0) are unaffected.
				local Wet = Width > 0 and not AllowWater and NWater[Nb]
				if Closed[Nb] ~= Gen and not (Strict and ((Wd and Wd < Width * HARD_NARROW) or Wet) and Nb ~= Goal) then
					local NbPos = NPos[Nb]
					local Mul = 1
					if Avoid then Mul = Mul + NodePenalty(NbPos, Avoid) end
					if Wd and Wd < Width then Mul = Mul + (1 - Wd / Width) * NK end
					if NRough[Nb] then Mul = Mul + RK end
					if Wet then Mul = Mul + 8 end -- soft pass only: water is a last resort for vehicles
					local PT = PenT[Nb]
					if PT and PT > Now then Mul = Mul + PenW[Nb] * (PT - Now) / BAD_TTL end
					if Mode == 3 then Mul = Mul + ((Nb * 7919 + Seed * 104729) % 1009) / 1009 * 0.9 end
					local D = CurPos:Distance(NbPos)
					if Width > 0 then -- vehicles: steep links (stairs, ramps over ~14 degrees) cost more; walkers do not care
						local Dz = math.abs(NbPos.z - CurPos.z)
						local H2 = D * D - Dz * Dz
						if Dz > 0.25 * D then Mul = Mul + (H2 > 1 and Dz / math_sqrt(H2) - 0.25 or 4) * STEEP_K end
					end
					local TG = CurG + D * Mul
					if Stamp[Nb] ~= Gen or TG < GScore[Nb] then
						Stamp[Nb], GScore[Nb], Came[Nb], Closed[Nb] = Gen, TG, Cur, nil
						Size = HeapPush(Size, Nb, TG + NbPos:Distance(GoalPos))
					end
				end
			end
		end
	end
	Nav.LastIter = Iter
end

-- Hull-aware smoothing (task mobility-2: wide hulls scraped walls on bigcity street corners). Traces are world-only
-- (props move, units are handled by the drive probe) and time-sliced with the search.
local WallTr = { mask = MASK_PLAYERSOLID_BRUSHONLY, output = {} }
local LIFT, Traces = Vector(0, 0, 48), 0
local function Sliced() Traces = Traces + 1 if Traces % 16 == 0 then Yield() end end
local function HullClear(A, B, Half)
	WallTr.start, WallTr.endpos = A + LIFT, B + LIFT
	WallTr.mins, WallTr.maxs = Vector(-Half, -Half, 0), Vector(Half, Half, 40)
	util_TraceHull(WallTr)
	Sliced()
	return not WallTr.output.Hit
end
local function WallDist(P, Dir, Range)
	WallTr.start, WallTr.endpos = P + LIFT, P + LIFT + Dir * Range
	util_TraceLine(WallTr)
	Sliced()
	return (WallTr.output.Fraction or 1) * Range
end

-- Drops near-collinear nodes so vehicles get a few long legs instead of dozens of short ones. With a hull width, a node is
-- only dropped when the straight leg past it is clear for that hull, and every kept waypoint is moved toward the middle
-- of the corridor (between the walls within reach), so a wide vehicle following the legs keeps its flanks off the walls.
-- Always builds new vectors: the inputs are the graph's own node positions.
local function Simplify(Ids, From, To, Width)
	local NPos = Nav.Pos
	local Half = math.min((Width or 0) * 0.5, 120)
	local Pts = { From }
	for I = 1, #Ids do Pts[#Pts + 1] = NPos[Ids[I]] end
	Pts[#Pts + 1] = To

	local Out = { Pts[1] }
	for I = 2, #Pts - 1 do
		local A, B, C = Out[#Out], Pts[I], Pts[I + 1]
		local D1, D2 = (B - A), (C - B)
		D1.z, D2.z = 0, 0
		local L1, L2 = D1:Length(), D2:Length()
		local Keep = L1 > 1 and L2 > 1 and D1:Dot(D2) / (L1 * L2) < 0.985 or math.abs(B.z - A.z) > 96
		if Keep or A:DistToSqr(B) > 2500 * 2500 or (Half > 0 and not HullClear(A, C, Half)) then Out[#Out + 1] = B end
	end
	Out[#Out + 1] = Pts[#Pts]
	if Half > 0 then
		local Range = Half + 100
		for I = 2, #Out - 1 do
			local Dir = Out[I + 1] - Out[I - 1]
			Dir.z = 0
			local L = Dir:Length()
			if L > 1 then
				local Side = Vector(-Dir.y / L, Dir.x / L, 0)
				local Shift = (WallDist(Out[I], Side, Range) - WallDist(Out[I], Side * -1, Range)) * 0.5
				Out[I] = Out[I] + Side * Shift
			end
		end
	end
	table.remove(Out, 1) -- the vehicle is already at From
	return Out
end

-- Request queue (drained inside the scheduler budget by the nav_solve job) -------------------------------------

Nav.Queue = Nav.Queue or {}
Nav.Stats = Nav.Stats or { Searches = 0, Fails = 0, Iter = 0, MaxIter = 0, WorstSliceMs = 0, WorstSearchMs = 0, TotalMs = 0 }

--- Asynchronously finds a path. Callback(pathVectors|nil, why). Requester is any table (dedupes requests).
--- Opts (all optional): Width = hull width the vehicle needs, Mode = 1..3 (see Nav.Modes), Seed = variation for mode 3.
function Nav.Request(Requester, From, To, Avoid, Callback, Opts)
	for I = #Nav.Queue, 1, -1 do
		if Nav.Queue[I].Requester == Requester then table.remove(Nav.Queue, I) end
	end
	Nav.Queue[#Nav.Queue + 1] = { Requester = Requester, From = From, To = To, Avoid = Avoid, Callback = Callback, Opts = Opts }
	if not PB.Sched.JobRunning("nav_solve") then PB.Sched.Job("nav_solve", Nav.Drain) end
end

local function Solve(Req)
	if not Nav.Ready then return nil, "nonav" end
	-- The goal decides the component: a vehicle whose nearest node sits on a tiny disconnected island (kerbs, pads,
	-- fenced yards on big maps) must route from the nearest node of the goal's component, not strand itself.
	local S, G = nil, Nav.Nearest(Req.To)
	if G then
		local Near, D = Nav.Nearest(Req.From, Nav.Comp[G])
		if Near and D < 900 * 900 then S = Near end
	end
	if not S then
		S = Nav.Nearest(Req.From)
		if not S then return nil, "nonav" end
		G = Nav.Nearest(Req.To, Nav.Comp[S])
	end
	if not G then return nil, "nogoal" end
	if S == G then return { Req.To }, "ok" end

	local O = Req.Opts or {}
	-- Strict first (gaps far narrower than the hull are walls); a map whose only way out is measured narrower (dense
	-- city blocks) falls back to the soft penalty rather than leaving the vehicle with no route at all.
	local Ids = AStar(S, G, Req.Avoid, 40000, O.Width, O.Mode, O.Seed, (O.Width or 0) > 0, O.Water)
	if not Ids and (O.Width or 0) > 0 then
		Nav.Stats.StrictMiss = (Nav.Stats.StrictMiss or 0) + 1
		Ids = AStar(S, G, Req.Avoid, 40000, O.Width, O.Mode, O.Seed, false, O.Water)
	end
	if not Ids then return nil, "noroute" end
	return Simplify(Ids, Req.From, Req.To, O.Width), "ok"
end

function Nav.Drain()
	local St = Nav.Stats
	while #Nav.Queue > 0 do
		local Req = table.remove(Nav.Queue, 1)
		local T0 = SysTime()
		local Ok, Path, Why = pcall(Solve, Req)
		if not Ok then ErrorNoHalt("[PB] path: " .. tostring(Path) .. "\n") Path, Why = nil, "error" end
		local Ms = (SysTime() - T0) * 1000 -- includes time spent yielded; the slice cost is bounded by the scheduler budget
		St.Searches, St.Iter = St.Searches + 1, St.Iter + (Nav.LastIter or 0)
		St.MaxIter = math.max(St.MaxIter, Nav.LastIter or 0)
		St.TotalMs = St.TotalMs + Ms
		if not Path then St.Fails = St.Fails + 1 end
		Req.Callback(Path, Why)
		Yield()
	end
end

PB.Sched.Every("nav_cache_flush", 30, PruneBad)

--- Synchronous helper for setup code (zone generation). Not for per-tick use.
function Nav.Connected(A, B)
	local NA, NB = Nav.Nearest(A), Nav.Nearest(B)
	return NA and NB and Nav.Comp[NA] == Nav.Comp[NB]
end
