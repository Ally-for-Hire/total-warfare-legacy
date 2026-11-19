-- PB Menu protocol (server side): command handling, menu snapshots, HUD unit markers, notices.
-- Menu traffic is low-frequency, so it is JSON + LZMA compressed; HUD markers are a compact
-- bit-packed broadcast at 1 Hz to players who have the HUD enabled.

local V, Units = PB.Vehicles, PB.Units

function PB.Notify(Text, Col, AdminOnly)
	net.Start(PB.Net.Note)
	net.WriteString(Text)
	net.WriteColor(Col or color_white, false)
	if AdminOnly then
		local To = {}
		for _, P in ipairs(player.GetHumans()) do if PB.CanEdit(P) then To[#To + 1] = P end end
		net.Send(To)
	else
		net.Broadcast()
	end
end

function PB.NotifyPlayer(Ply, Text, Col)
	net.Start(PB.Net.Note)
	net.WriteString(Text)
	net.WriteColor(Col or color_white, false)
	net.Send(Ply)
end

local function Reply(Ply, Text, Bad)
	net.Start(PB.Net.Note)
	net.WriteString(Text)
	net.WriteColor(Bad and Color(255, 110, 90) or Color(130, 230, 140), false)
	net.Send(Ply)
end

-- Where the player means to place something: under the crosshair when that is usable ground, otherwise open ground
-- a few metres in front of them. The player never has to aim precisely (sky, walls, steep slopes, far away all work).
local DownData = { mask = MASK_SOLID_BRUSHONLY, output = {} }

local function GroundAt(Pos)
	DownData.start, DownData.endpos = Pos + Vector(0, 0, 300), Pos - Vector(0, 0, 1500)
	local R = util.TraceLine(DownData)
	if R.Hit and not R.HitSky and not R.StartSolid and R.HitNormal.z >= 0.7 then return R end
end

local function AimPos(Ply)
	local Tr = Ply:GetEyeTrace()
	if Tr.Hit and not Tr.HitSky and Tr.HitNormal.z >= 0.7 and Tr.StartPos:DistToSqr(Tr.HitPos) < 6000 * 6000 then return Tr.HitPos, Tr end
	local Fwd = Ply:EyeAngles():Forward()
	Fwd.z = 0
	Fwd:Normalize()
	for _, Dist in ipairs({ 500, 250, 0 }) do
		local R = GroundAt(Ply:GetPos() + Fwd * Dist)
		if R then return R.HitPos, R end
	end
	return Tr.HitPos, Tr
end

-- Snapshot ---------------------------------------------------------------------------------------

local function Snapshot(Ply)
	local S = {
		CanEdit = PB.CanEdit(Ply), MyFaction = Ply.PB_FactionID or "",
		Nav = { Source = PB.Nav.Source, Count = PB.Nav.Count, Ready = PB.Nav.Ready },
		Perf = { Avg = PB.Sched.Stats.AvgMs, Peak = PB.Sched.Stats.PeakMs, Queue = #V.Queue },
		UnitCount = Units.Count(), HasAD2 = AdvDupe2 ~= nil, HasACF = ACF ~= nil, HasSweps = PB.Infantry and PB.Infantry.HasSweps() or false,
		NPCs = PB.Infantry and PB.Infantry.NPCCount() or 0, Squads = PB.Infantry and #PB.Infantry.All() or 0, MyAggro = {},
		Bases = {}, Vehicles = {}, Zones = {},
	}
	for _, B in ipairs(PB.ActiveBases()) do
		local Left = PB.AggroLeft(Ply, B)
		if Left > 0 then S.MyAggro[#S.MyAggro + 1] = { Name = B:GetFactionName(), Left = math.ceil(Left) } end
		local Cfg = B:GetConfig()
		Cfg.Ent = B:EntIndex()
		Cfg.Points = math.floor(B:GetPoints())
		Cfg.Units = B:GetUnitCount()
		Cfg.ZonesHeld = B:GetZonesHeld()
		Cfg.Stats = B.PBState.Stats
		Cfg.LastError = B.PBState.LastError
		S.Bases[#S.Bases + 1] = Cfg
	end
	for ID, E in pairs(V.Library) do
		local P = E.Profile or {}
		S.Vehicles[#S.Vehicles + 1] = {
			ID = ID, Name = E.Name, Role = E.Role, Type = V.Role(E), AcfType = E.RawType, Mobility = E.Mobility,
			Pack = E.PackName, Author = E.Author, Bundled = E.Bundled, Description = E.Description,
			Enabled = E.Enabled, Price = V.Price(E), Cost = P.Cost or E.MetaCost, Profiled = P.Cost ~= nil,
			Mass = P.Mass or (E.WeightT and E.WeightT * 1000), Caliber = P.Caliber, PW = P.PW, Crew = P.Crew,
			CostOverride = E.CostOverride, Error = E.Error or E.Unsupported,
		}
	end
	table.SortByMember(S.Vehicles, "Name", true)
	for _, Z in ipairs(PB.Zones.All()) do
		local O = Z:GetOwnerBase()
		S.Zones[#S.Zones + 1] = { Ent = Z:EntIndex(), Name = Z:GetZoneName(), Radius = Z:GetRadius(), Manual = Z:GetManual(),
			Owner = IsValid(O) and O:GetFactionName() or "Neutral", Progress = Z:GetProgress() }
	end
	table.SortByMember(S.Zones, "Name", true)
	return S
end

local function SendTable(Ply, Kind, Tbl)
	local Data = util.Compress(util.TableToJSON(Tbl))
	if not Data then return end
	net.Start(PB.Net.State)
	net.WriteString(Kind)
	net.WriteUInt(#Data, 32)
	net.WriteData(Data, #Data)
	net.Send(Ply)
end

local Subscribers = {}

PB.Sched.Every("menu_snapshots", 1, function(Now)
	for Ply, Until in pairs(Subscribers) do
		if not IsValid(Ply) or Now > Until then Subscribers[Ply] = nil
		else SendTable(Ply, "state", Snapshot(Ply)) end
	end
end)

-- Commands ---------------------------------------------------------------------------------------

local function FindBase(Args) return isstring(Args.id) and PB.FindBaseByID(Args.id) or nil end

local Commands = {}
local Public = { sub = true, base_join = true }

Commands.sub = function(Ply, Args)
	Subscribers[Ply] = Args.on and CurTime() + 5 or nil
	if Args.on then SendTable(Ply, "state", Snapshot(Ply)) end
end

Commands.base_spawn = function(Ply, Args)
	local Pos, Tr = AimPos(Ply)
	if not Tr.Hit then return Reply(Ply, "Aim at the ground to place a base.", true) end
	local Base = ents.Create("pb_base")
	Base:SetPos(Pos + Tr.HitNormal * 2)
	Base:SetAngles(Angle(0, Ply:EyeAngles().y + 180, 0))
	Base:Spawn()
	Base:Activate()
	Base.PBState.OwnerSID = Ply:SteamID64()
	if istable(Args.cfg) then Args.cfg.ID = nil Base:ApplyConfig(Args.cfg) end
	Reply(Ply, "Spawned base " .. Base:GetFactionName())
end

Commands.base_update = function(Ply, Args)
	local Base = FindBase(Args)
	if not Base or not istable(Args.cfg) then return end
	Args.cfg.ID = nil
	if istable(Args.cfg.Color) then Args.cfg.Color = Vector(Args.cfg.Color.x or 1, Args.cfg.Color.y or 1, Args.cfg.Color.z or 1) end
	Base:ApplyConfig(Args.cfg)
	PB.Commander.Replan(Base)
end

Commands.base_remove = function(_, Args)
	local Base = FindBase(Args)
	if Base then Base:Remove() end
end

Commands.base_clear_units = function(_, Args)
	local Base = FindBase(Args)
	if Base then for _, U in ipairs(Units.ForBase(Base)) do U:Despawn(0) end end
end

Commands.base_goto = function(Ply, Args)
	local Base = FindBase(Args)
	if Base then Ply:SetPos(Base:GetPos() + Base:GetForward() * 160 + Vector(0, 0, 16)) end
end

Commands.base_join = function(Ply, Args)
	local Base = FindBase(Args)
	Ply.PB_FactionID = Base and Base:GetPersistID() or nil
	Reply(Ply, Base and ("You now fight for " .. Base:GetFactionName()) or "You left your faction.")
end

Commands.veh_reseed = function(Ply)
	V.SeedBundled()
	Reply(Ply, "Reloaded ACF's bundled public vehicles.")
end

Commands.veh_files = function(Ply)
	SendTable(Ply, "files", V.ListFiles())
end

Commands.veh_add = function(Ply, Args)
	local Ok, Err = V.Add(Args.path, Args.name, Args.role)
	if not Ok then return Reply(Ply, "Add failed: " .. tostring(Err), true) end
	local C, DErr = V.Decode(Args.path)
	if not C then V.Library[Args.path].Error = DErr Reply(Ply, "Added, but: " .. tostring(DErr), true)
	else Reply(Ply, "Added " .. V.Library[Args.path].Name .. ". Use Test Spawn to profile it.") end
end

Commands.veh_update = function(_, Args)
	local E = isstring(Args.id) and V.Library[Args.id]
	if not E then return end
	if isstring(Args.name) and Args.name ~= "" then E.Name = string.sub(Args.name, 1, 48) E.CustomName = E.Name end
	if isstring(Args.role) and (Args.role == "auto" or PB.Types[Args.role]) then E.Role = Args.role end
	if isbool(Args.enabled) then E.Enabled = Args.enabled end
	if isnumber(Args.cost) then E.CostOverride = math.Clamp(math.floor(Args.cost), 0, 5000) end
	if Args.clearError then E.Error = nil V.Cache[E.ID] = nil end
	V.Save()
end

Commands.veh_remove = function(_, Args)
	if isstring(Args.id) then V.Remove(Args.id) end
end

-- Test spawn: paste in front of the admin, profile it after it settles, then remove it.
Commands.veh_test = function(Ply, Args)
	local E = isstring(Args.id) and V.Library[Args.id]
	if not E then return end
	local Pos, Tr = AimPos(Ply)
	if not Tr.Hit then return Reply(Ply, "Aim at open ground for the test spawn.", true) end
	local List, Controllers, Err = V.Spawn(E, Pos, Ply:EyeAngles().y)
	if not List then return Reply(Ply, "Test spawn failed: " .. tostring(Err), true) end
	Reply(Ply, "Test spawned " .. E.Name .. "; profiling in 3s, removing in 20s.")
	timer.Simple(3, function()
		local Ctrl
		for _, C in ipairs(Controllers) do if IsValid(C) and IsValid(C.Baseplate) then Ctrl = C break end end
		if not Ctrl then
			E.Error = "AIO controller has no baseplate linked"
			if IsValid(Ply) then Reply(Ply, E.Name .. ": " .. E.Error, true) end
			return
		end
		local P = V.Profile(E, Ctrl)
		if IsValid(Ply) and P then
			Reply(Ply, string.format("%s: cost %.0f, %.1f t, %dmm, %.1f kW/t, %d crew -> %s (price %d)",
				E.Name, P.Cost, P.Mass / 1000, P.Caliber, P.PW, P.Crew, V.Role(E), V.Price(E)))
		end
	end)
	timer.Simple(20, function() V.RemoveEnts(List) end)
end

Commands.zone_add = function(Ply, Args)
	local Pos, Tr = AimPos(Ply)
	if not Tr.Hit then return end
	PB.Zones.Create(Pos, isstring(Args.name) and Args.name ~= "" and string.sub(Args.name, 1, 24) or nil,
		isnumber(Args.radius) and math.Clamp(Args.radius, 150, 4000) or nil, true)
	hook.Run("PB_ZonesChanged")
end

Commands.zone_remove = function(_, Args)
	local Z = isnumber(Args.ent) and Entity(Args.ent)
	if IsValid(Z) and Z.PB_IsZone then Z:Remove() hook.Run("PB_ZonesChanged") end
end

Commands.zone_update = function(_, Args)
	local Z = isnumber(Args.ent) and Entity(Args.ent)
	if not (IsValid(Z) and Z.PB_IsZone) then return end
	if isnumber(Args.radius) then Z:SetRadius(math.Clamp(Args.radius, 150, 4000)) end
	if isbool(Args.manual) then Z:SetManual(Args.manual) end
	hook.Run("PB_ZonesChanged")
end

Commands.zone_regen = function(Ply)
	local Ok, Err = PB.Zones.AutoGenerate()
	Reply(Ply, Ok and "Regenerating auto zones..." or ("Cannot generate: " .. tostring(Err)), not Ok)
end

Commands.zone_clear_auto = function()
	PB.Zones.ClearAuto()
	hook.Run("PB_ZonesChanged")
end

Commands.nav_rebuild = function(Ply)
	PB.Nav.Build(true)
	Reply(Ply, "Rebuilding navigation graph...")
end

Commands.cvar = function(_, Args)
	if not isstring(Args.name) or not PB.Convars[Args.name] then return end
	if Args.value == nil then return end
	RunConsoleCommand("pb_" .. Args.name, tostring(Args.value))
end

Commands.save = function(Ply)
	PB.Persist.Save()
	Reply(Ply, "Saved PB layout for " .. game.GetMap())
end

local RateLimit = {}
net.Receive(PB.Net.Cmd, function(Len, Ply)
	if Len > 65536 * 8 then return end
	local Now = CurTime()
	local R = RateLimit[Ply] or { T = Now, N = 0 }
	if Now - R.T > 1 then R.T, R.N = Now, 0 end
	R.N = R.N + 1
	RateLimit[Ply] = R
	if R.N > 15 then return end

	local Cmd = net.ReadString()
	local Size = net.ReadUInt(16)
	local Args = util.JSONToTable(util.Decompress(net.ReadData(Size)) or "{}") or {}

	local Fn = Commands[Cmd]
	if not Fn then return end
	if not Public[Cmd] and not PB.CanEdit(Ply) then return Reply(Ply, "You need admin rights to change PB settings.", true) end

	local Ok, Err = pcall(Fn, Ply, Args)
	if not Ok then
		ErrorNoHaltWithStack("[PB] command " .. Cmd .. ": " .. tostring(Err) .. "\n")
		Reply(Ply, "Command failed: " .. tostring(Err), true)
	end
	if not Public[Cmd] then Subscribers[Ply] = Subscribers[Ply] or CurTime() + 5 SendTable(Ply, "state", Snapshot(Ply)) end
end)

hook.Add("PlayerDisconnected", "PB_Net", function(Ply) Subscribers[Ply] = nil RateLimit[Ply] = nil end)

-- HUD unit markers -------------------------------------------------------------------------------

PB.Sched.Every("hud_units", 1, function()
	local To = {}
	for _, P in ipairs(player.GetHumans()) do
		if P:GetInfoNum("pb_hud", 1) ~= 0 then To[#To + 1] = P end
	end
	if #To == 0 then return end

	local List = {}
	for _, U in ipairs(Units.All()) do
		if U.Activated and U.Alive and IsValid(U.Base) and U.Pos then List[#List + 1] = U end
		if #List >= 255 then break end
	end

	net.Start(PB.Net.Units, true)
	net.WriteUInt(#List, 8)
	for _, U in ipairs(List) do
		net.WriteUInt(U.Base:EntIndex(), MAX_EDICT_BITS)
		net.WriteVector(U.Pos)
		net.WriteUInt(math.Clamp(math.floor(U.Health * 15), 0, 15), 4)
		net.WriteUInt(PB.TypeIndex[U.Role] or 0, 3)
		net.WriteBool(U.Target ~= nil and U.Target.Visible == true)
	end
	net.Send(To)
end)

PB.TypeIndex = {}
for I, T in ipairs(PB.TypeOrder) do PB.TypeIndex[T] = I end
