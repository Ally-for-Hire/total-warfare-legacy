-- PB debug overlays for superadmins: pb_debug_overlay <layers> (units,paths,nav,zones,spawn,missiles,plan | all | off).
-- The server packs a compact frame of what is near each subscriber twice a second (one net message, schema in
-- sh_debuglog.lua) and cl_debug.lua draws it. No task runs while nobody is subscribed.

local D, Dbg = PB.DebugLog, PB.Debug
local Safe, Reply = Dbg.Safe, Dbg.Reply
local NET = "pb_debug_ov"
util.AddNetworkString(NET)

local RADIUS, NAV_RADIUS, MAX_SUBS, CELL = 7000, 1600, 4, 512
Dbg.Subs = Dbg.Subs or {} -- [player] = mask

local function Col(B)
	local C = IsValid(B) and Safe(B.GetFactionColor, B)
	local function B8(V) return math.floor(math.Clamp((tonumber(V) or 0.8) * 255, 0, 255)) end
	return C and { B8(C.x), B8(C.y), B8(C.z) } or { 200, 200, 200 }
end

local function Near(P, Center, R) return P and P:DistToSqr(Center) < R * R end

-- Spawn candidates: the same ring geometry as PB.Vehicles.FindSpawnSpot, with the reason each spot fails a ground
-- check. HullClear and nav-component rejects are inside sv_vehicles (local); those need a PB_SpawnProbe hook.
local SpawnCache = {}
local function SpawnSpots(B, Now)
	local C = SpawnCache[B]
	if C and Now < C.At then return C.List end
	local List, Center, Facing = {}, B:GetPos(), B:GetAngles().y
	local Nav = PB.Nav
	local Root = Nav and Nav.Ready and Nav.Nearest(Center)
	local Comp = Root and Nav.Comp[Root]
	for Ring = 1, 4 do
		local Dist = 250 + 150 * 1.4 * Ring
		for I = 0, 11 do
			local Yaw = Facing + math.ceil(I / 2) * 30 * (I % 2 == 0 and 1 or -1)
			local P = Center + Angle(0, Yaw, 0):Forward() * Dist
			local Tr = util.TraceLine({ start = P + Vector(0, 0, 300), endpos = P - Vector(0, 0, 800), mask = MASK_SOLID_BRUSHONLY })
			local Why
			if not Tr.Hit then Why = "no ground" elseif Tr.StartSolid then Why = "inside solid" elseif Tr.HitNormal.z <= 0.8 then Why = "too steep"
			elseif Comp then
				local N, D2 = Nav.Nearest(Tr.HitPos, Comp)
				if not N or D2 >= 250 * 250 then Why = "off the base's nav component" end
			end
			List[#List + 1] = { Pos = Tr.Hit and Tr.HitPos or P, Ok = Why == nil, Label = Why or "ok (hull not checked)" }
		end
	end
	SpawnCache[B] = { At = Now + 3, List = List }
	return List
end

local function NavFrame(Center)
	local Nav = PB.Nav
	if not (Nav and Nav.Ready and Nav.Hash) or (Nav.InWorld and not Nav.InWorld(Center)) then return { Nodes = {}, Edges = {} } end -- inf center: endless grid loop (docs/HANG.md)
	local Nodes, Index, Edges = {}, {}, {}
	local CX, CY = math.floor(Center.x / CELL), math.floor(Center.y / CELL)
	local Span = math.ceil(NAV_RADIUS / CELL)
	for X = CX - Span, CX + Span do
		for Y = CY - Span, CY + Span do
			for _, N in ipairs(Nav.Hash[X * 65536 + Y] or {}) do
				local P = Nav.Pos[N]
				if #Nodes < D.OverlayCaps.nav and Near(P, Center, NAV_RADIUS) then Nodes[#Nodes + 1] = P Index[N] = #Nodes end
			end
		end
	end
	for N, I in pairs(Index) do
		for _, M in ipairs(Nav.Adj[N] or {}) do
			local J = Index[M]
			local Back = false
			if J then for _, K in ipairs(Nav.Adj[M] or {}) do if K == N then Back = true break end end end
			if J and (I < J or not Back) then -- each two-way edge once; one-way edges always
				local A, B = Nav.Pos[N], Nav.Pos[M]
				local Flat = math.sqrt((A.x - B.x) ^ 2 + (A.y - B.y) ^ 2)
				-- Bad: one-way, crosses components, very long, or steeper than ~35 degrees.
				local Bad = not Back or Nav.Comp[N] ~= Nav.Comp[M] or Flat > CELL * 3 or math.abs(A.z - B.z) > math.max(Flat, 1) * 0.7
				Edges[#Edges + 1] = { I, J, Bad }
			end
		end
	end
	return { Nodes = Nodes, Edges = Edges }
end

local function Frame(Ply, Mask, Now)
	local Center = Ply:GetPos()
	local F = { Mask = Mask }
	local Has = function(L) return D.HasLayer(Mask, L) end
	local Units = PB.Units and PB.Units.List or {}
	if Has("units") or Has("paths") then
		F.units, F.paths = {}, {}
		for _, U in ipairs(Units) do
			if U.Alive and Near(U.Pos, Center, RADIUS) then
				local O = U.Order
				local Zone = O and IsValid(O.Zone) and Safe(O.Zone.GetZoneName, O.Zone)
				F.units[#F.units + 1] = { Id = U.Id, Pos = U.Pos + Vector(0, 0, 90), Col = Col(U.Base),
					Label = string.format("u%d %s %s%s %.0f%%%s", U.Id, tostring(U.Role), O and tostring(O.Type) or "idle", Zone and (" " .. Zone) or "",
						(U.Health or 0) * 100, (U.StuckCount or 0) > 0 and " STUCK" or ""),
					Tgt = U.Target and (U.AimPoint or U.Target.Point) or nil }
				if U.Path and #F.paths < D.OverlayCaps.paths then
					local Pts = { U.Pos }
					for I = U.PathIdx or 1, #U.Path do
						if #Pts >= D.OverlayCaps.pathpts then break end
						Pts[#Pts + 1] = U.Path[I]
					end
					F.paths[#F.paths + 1] = { Id = U.Id, Pts = Pts }
				end
			end
		end
	end
	if Has("nav") then F.nav = NavFrame(Center) end
	if Has("zones") then
		F.zones = {}
		for _, Z in ipairs(Safe(PB.Zones.All) or {}) do
			local Owner, Cap = Safe(Z.GetOwnerBase, Z), Safe(Z.GetCapBase, Z)
			F.zones[#F.zones + 1] = { Pos = Z:GetPos(), Radius = Safe(Z.GetRadius, Z) or 0, Col = Col(Owner),
				Label = string.format("%s: %s%s%s", tostring(Safe(Z.GetZoneName, Z)), tostring(Dbg.BaseName(Owner) or "neutral"),
					IsValid(Cap) and string.format(", %s capturing %.0f%%", tostring(Dbg.BaseName(Cap)), (Safe(Z.GetProgress, Z) or 0) * 100) or "",
					Safe(Z.GetContested, Z) and ", CONTESTED" or "") }
		end
	end
	local Bases = Safe(PB.ActiveBases) or {}
	if Has("spawn") then
		F.spawn = {}
		for _, B in ipairs(Bases) do
			if Near(B:GetPos(), Center, RADIUS) then
				for _, S in ipairs(SpawnSpots(B, Now)) do F.spawn[#F.spawn + 1] = S end
			end
		end
	end
	if Has("missiles") then
		F.missiles = {}
		for _, M in ipairs(PB.Infantry and PB.Infantry.Missiles or {}) do
			if IsValid(M.Ent) then F.missiles[#F.missiles + 1] = { Pos = M.Ent:GetPos(), Tgt = M.Target and M.Target.Pos } end
		end
	end
	if Has("plan") then
		F.plan = {}
		for _, B in ipairs(Bases) do
			F.plan[#F.plan + 1] = { Pos = B:GetPos() + Vector(0, 0, 160), Col = Col(B),
				Label = string.format("%s HQ  money %.0f  %s", tostring(Dbg.BaseName(B)), Safe(B.GetPoints, B) or 0, Safe(B.GetBaseActive, B) and "" or "PAUSED") }
			local Goals = {}
			for _, U in ipairs(Units) do
				local O = U.Alive and U.Base == B and U.Order
				if O and O.Pos then
					local K = tostring(O.Type) .. (IsValid(O.Zone) and (" " .. tostring(Safe(O.Zone.GetZoneName, O.Zone))) or "")
					local G = Goals[K]
					if not G then G = { Pos = O.Pos, N = 0 } Goals[K] = G end
					G.N = G.N + 1
				end
			end
			for K, G in pairs(Goals) do F.plan[#F.plan + 1] = { Pos = G.Pos + Vector(0, 0, 120), Col = Col(B), Label = string.format("%s: %s x%d", tostring(Dbg.BaseName(B)), K, G.N) } end
		end
	end
	return F
end

local W = { UInt = net.WriteUInt, Float = net.WriteFloat, String = net.WriteString, Bool = net.WriteBool }

local function Send(Now)
	local Any = false
	for Ply, Mask in pairs(Dbg.Subs) do
		if not IsValid(Ply) or not Ply:IsSuperAdmin() then
			Dbg.Subs[Ply] = nil
		else
			Any = true
			local F = Safe(Frame, Ply, Mask, Now)
			if F then
				net.Start(NET)
				local Ok = pcall(D.PackOverlay, W, F)
				if Ok then net.Send(Ply) else net.Abort() end
			end
		end
	end
	if not Any then PB.Sched.Tasks.debug_overlay = nil end
end

Dbg.Command("pb_debug_overlay", "<units,paths,nav,zones,spawn,missiles,plan | all | off>", function(Ply, _, ArgStr)
	if not IsValid(Ply) then Reply(Ply, "[PB-debug] overlays draw on a superadmin's client; run this in your game console") return end
	local Mask, Err = D.ParseLayers(ArgStr)
	if not Mask then Reply(Ply, "[PB-debug] " .. Err) return end
	if Mask == 0 then
		Dbg.Subs[Ply] = nil
		net.Start(NET) net.WriteUInt(0, 8) net.Send(Ply) -- empty frame clears the client
		Reply(Ply, "[PB-debug] overlay off")
		return
	end
	local N = 0
	for P in pairs(Dbg.Subs) do if P ~= Ply then N = N + 1 end end
	if N >= MAX_SUBS then Reply(Ply, "[PB-debug] " .. MAX_SUBS .. " overlay viewers already; try later") return end
	Dbg.Subs[Ply] = Mask
	if not PB.Sched.Tasks.debug_overlay then PB.Sched.Every("debug_overlay", 0.5, Send) end
	Reply(Ply, "[PB-debug] overlay on: " .. ArgStr .. " (refreshes twice a second; pb_debug_overlay off to stop)")
end)
