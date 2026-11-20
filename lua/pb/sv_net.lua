-- PB Menu protocol (server side): command handling, menu snapshots, HUD markers, kill feed, notices.
-- Every client command goes through PB.NetCheck (size, rate, cooldown, whitelist, clamps) before it touches the game.
-- Menu traffic is JSON + compressed and sent only for sections that changed; HUD markers are a compact bit-packed
-- message at 1 Hz to players who have the HUD enabled; the kill feed is merged and flushed at 2 Hz.

local V, Units = PB.Vehicles, PB.Units
local NC = PB.NetCheck

function PB.Notify(Text, Col, AdminOnly)
	net.Start(PB.Net.Note)
	net.WriteString(string.sub(Text, 1, 400))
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
	if not IsValid(Ply) then return end
	net.Start(PB.Net.Note)
	net.WriteString(string.sub(Text, 1, 400))
	net.WriteColor(Col or color_white, false)
	net.Send(Ply)
end

local function Reply(Ply, Text, Bad)
	if not IsValid(Ply) then return end
	net.Start(PB.Net.Note)
	net.WriteString(string.sub(Text, 1, 400))
	net.WriteColor(Bad and Color(255, 110, 90) or Color(130, 230, 140), false)
	net.Send(Ply)
end
PB.Reply = Reply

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


--- A spot for a base near Pos that is outside every other base's safe radius, or nil. Returns the ground trace result.
local function FreeSpot(Pos)
	for _, B in ipairs(PB.ActiveBases()) do
		local R = B:GetExclusion()
		local Off = Pos - B:GetPos()
		Off.z = 0
		if Off:LengthSqr() < R * R then
			local Dir = Off:LengthSqr() > 1 and Off:GetNormalized() or Vector(1, 0, 0)
			local G = GroundAt(B:GetPos() + Dir * (R * 1.05))
			if not G then return nil, B end
			return G, B
		end
	end
end

-- Snapshots (menu) -----------------------------------------------------------------------------------------------

local Shared = { At = -10, Vehicles = -10, Sec = {} }   -- Sec[name] = { Json, Crc }

local function Section(Name, Tbl)
	local Json = util.TableToJSON(Tbl)
	Shared.Sec[Name] = { Json = Json, Crc = util.CRC(Json) }
end

local function BuildShared(Now)
	if Now - Shared.At < 0.5 then return end
	Shared.At = Now
	local Nav, Stats = PB.Nav, PB.Sched.Stats
	local Inf = PB.Infantry
	Section("Live", {
		Nav = { Source = Nav.Source, Count = Nav.Count, Ready = Nav.Ready },
		Perf = { Avg = Stats.AvgMs, Peak = Stats.PeakMs, Queue = #V.Queue },
		UnitCount = Units.Count(), HasAD2 = AdvDupe2 ~= nil or PB.Paste ~= nil, HasACF = ACF ~= nil,
		HasSweps = Inf and Inf.HasSweps() or false, NPCs = Inf and Inf.NPCCount() or 0, Squads = Inf and #Inf.All() or 0,
	})

	local Bases = {}
	for _, B in ipairs(PB.ActiveBases()) do
		local Cfg = B:GetConfig()
		local C = Cfg.Color
		Cfg.Color = { x = C.x, y = C.y, z = C.z }
		Cfg.Ent = B:EntIndex()
		Cfg.Points = math.floor(B:GetPoints())
		Cfg.Units = B:GetUnitCount()
		Cfg.CapNow = B.GetCapNow and B:GetCapNow() or B:GetMaxUnits()
		Cfg.ZonesHeld = B:GetZonesHeld()
		Cfg.Stats = B.PBState.Stats
		Cfg.LastError = B.PBState.LastError and NC.Humanize(B.PBState.LastError) or nil
		Cfg.AutoDiff = B.PBState.AutoDiff ~= false
		Cfg.DiffNote = B.PBState.DiffNote
		Bases[#Bases + 1] = Cfg
	end
	Section("Bases", Bases)

	local Zs = {}
	for _, Z in ipairs(PB.Zones.All()) do
		local O = Z:GetOwnerBase()
		Zs[#Zs + 1] = { Ent = Z:EntIndex(), Name = Z:GetZoneName(), Radius = Z:GetRadius(), Manual = Z:GetManual(),
			Owner = IsValid(O) and O:GetFactionName() or "Neutral", Progress = Z:GetProgress() }
	end
	table.SortByMember(Zs, "Name", true)
	Section("Zones", Zs)

	if Now - Shared.Vehicles >= 2 or not Shared.Sec.Vehicles then
		Shared.Vehicles = Now
		local Vs = {}
		for ID, E in pairs(V.Library) do
			local P = E.Profile or {}
			Vs[#Vs + 1] = {
				ID = ID, Name = E.Name, Role = E.Role, Type = V.Role(E), AcfType = E.RawType, Mobility = E.Mobility,
				Pack = E.PackName, Author = E.Author, Bundled = E.Bundled, Description = E.Description,
				Enabled = E.Enabled, Price = V.Price(E), Cost = P.Cost or E.MetaCost, Profiled = P.Cost ~= nil,
				Mass = P.Mass or (E.WeightT and E.WeightT * 1000), Caliber = P.Caliber, PW = P.PW, Crew = P.Crew,
				CostOverride = E.CostOverride, Error = (E.Error or E.Unsupported) and NC.Humanize(E.Error or E.Unsupported) or nil,
			}
		end
		table.SortByMember(Vs, "Name", true)
		Section("Vehicles", Vs)
	end
end

local Subs = {}   -- [player] = { Until, Sent = { section = crc } }

local function SendRaw(Ply, Json)
	local Data = util.Compress(Json)
	if not Data or #Data > 60000 then return end
	net.Start(PB.Net.State)
	net.WriteString("state")
	net.WriteUInt(#Data, 32)
	net.WriteData(Data, #Data)
	net.Send(Ply)
end

local function SendTable(Ply, Kind, Tbl)
	local Data = util.Compress(util.TableToJSON(Tbl))
	if not Data or #Data > 60000 then return end
	net.Start(PB.Net.State)
	net.WriteString(Kind)
	net.WriteUInt(#Data, 32)
	net.WriteData(Data, #Data)
	net.Send(Ply)
end

--- Sends the sections that changed since this player's last update (everything the first time).
local function SendState(Ply)
	local Sub = Subs[Ply]
	if not Sub then Sub = { Sent = {}, Until = CurTime() + 5 } Subs[Ply] = Sub end
	BuildShared(CurTime())

	local Edit = PB.CanEdit(Ply)
	local Aggro = {}
	for _, B in ipairs(PB.ActiveBases()) do
		local Left = PB.AggroLeft(Ply, B)
		if Left > 0 then Aggro[#Aggro + 1] = { Name = B:GetFactionName(), Left = math.ceil(Left) } end
	end
	local MineJson = util.TableToJSON({ CanEdit = Edit, MyFaction = Ply.PB_FactionID or "", MyAggro = Aggro, Problems = PB.War.Problems(Edit) })
	local MineCrc = util.CRC(MineJson)

	local Parts = {}
	for Name, S in pairs(Shared.Sec) do
		if Sub.Sent[Name] ~= S.Crc then
			Sub.Sent[Name] = S.Crc
			Parts[#Parts + 1] = '"' .. Name .. '":' .. S.Json
		end
	end
	if Sub.Sent.Mine ~= MineCrc then
		Sub.Sent.Mine = MineCrc
		Parts[#Parts + 1] = '"Mine":' .. MineJson
	end
	if #Parts > 0 then SendRaw(Ply, "{" .. table.concat(Parts, ",") .. "}") end
end

PB.Sched.Every("menu_snapshots", 1, function(Now)
	for Ply, Sub in pairs(Subs) do
		if not IsValid(Ply) or Now > Sub.Until then Subs[Ply] = nil
		else SendState(Ply) end
	end
end)

-- Commands ---------------------------------------------------------------------------------------

local function FindBase(Args) return NC.Str(Args.id, 40) and PB.FindBaseByID(Args.id) or nil end
local function LibEntry(Args)
	local ID = NC.Str(Args.id, 200)
	return ID and V.Library[ID] or nil
end

local function InfantryKind(K) return PB.Infantry and PB.Infantry.Kinds[K] ~= nil end

local Commands = {}

Commands.sub = function(Ply, Args)
	if Args.on == true then
		local S = Subs[Ply]
		if S then S.Until = CurTime() + 5 else SendState(Ply) end
	else
		Subs[Ply] = nil
	end
end

Commands.base_spawn = function(Ply, Args)
	if #PB.ActiveBases() >= NC.MaxBases then return Reply(Ply, "That is the most armies this map can hold (" .. NC.MaxBases .. ").", true) end
	local Pos, Tr = AimPos(Ply)
	if not Tr.Hit then return Reply(Ply, "There is no ground in front of you. Face open ground and try again.", true) end
	local Note
	local Moved, Near = FreeSpot(Pos)
	if Moved then Pos, Tr, Note = Moved.HitPos, Moved, "The spot was inside " .. Near:GetFactionName() .. "'s safe zone, so the base went just outside it. " end
	if not Moved and Near then return Reply(Ply, "That is inside " .. Near:GetFactionName() .. "'s safe zone and there is no flat ground just outside it. Try another spot.", true) end
	local Base = ents.Create("pb_base")
	if not IsValid(Base) then return Reply(Ply, "The server could not create a base (entity limit?).", true) end
	Base:SetPos(Pos + Tr.HitNormal * 2)
	Base:SetAngles(Angle(0, Ply:EyeAngles().y + 180, 0))
	Base:Spawn()
	Base:Activate()
	Base.PBState.OwnerSID = Ply:SteamID64()
	local Cfg = NC.CleanConfig(Args.cfg, InfantryKind)
	if Cfg then
		if Cfg.Color then Cfg.Color = Vector(Cfg.Color.x, Cfg.Color.y, Cfg.Color.z) end
		Base:ApplyConfig(Cfg)
	end
	Reply(Ply, (Note or "") .. "Placed " .. Base:GetFactionName() .. ".")
end

Commands.base_update = function(_, Args)
	local Base = FindBase(Args)
	local Cfg = Base and NC.CleanConfig(Args.cfg, InfantryKind)
	if not Cfg then return end
	if Cfg.Color then Cfg.Color = Vector(Cfg.Color.x, Cfg.Color.y, Cfg.Color.z) end
	Base:ApplyConfig(Cfg)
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
	if Base and Ply:Alive() then Ply:SetPos(Base:GetPos() + Base:GetForward() * 160 + Vector(0, 0, 16)) end
end

Commands.base_join = function(Ply, Args)
	local Base
	if Args.id == "auto" then Base = PB.War.WeakestBase() else Base = FindBase(Args) end
	if Args.id ~= "" and not Base then return Reply(Ply, "That side no longer exists.", true) end
	Ply.PB_FactionID = Base and Base:GetPersistID() or nil
	Reply(Ply, Base and ("You now fight for " .. Base:GetFactionName() .. ". Its units will not shoot you.") or "You left your side. Nobody shoots you unless you attack them.")
end

Commands.war_start = function(Ply, Args)
	PB.War.Start(Ply, { sides = NC.Int(Args.sides, 2, 4, 2), add = Args.add == true })
end

Commands.war_end = function(Ply) PB.War.End(Ply) end

Commands.fix = function(Ply, Args) PB.War.RunFix(Ply, NC.Str(Args.id, 32)) end

Commands.veh_reseed = function(Ply)
	V.SeedBundled()
	Reply(Ply, "Reloaded ACF's bundled public vehicles.")
end

Commands.veh_files = function(Ply)
	SendTable(Ply, "files", V.ListFiles())
end

Commands.veh_add = function(Ply, Args)
	local Path = NC.Str(Args.path, 200)
	if not Path or string.find(Path, "..", 1, true) or string.find(Path, "[:\\]") or string.sub(Path, 1, 1) == "/"
		or string.lower(string.sub(Path, -4)) ~= ".txt" then
		return Reply(Ply, "That is not a dupe file PB can use. Pick one from the list.", true)
	end
	local Role = NC.Str(Args.role, 12)
	if Role and Role ~= "auto" and not PB.Types[Role] then Role = nil end
	local Ok, Err = V.Add(Path, NC.Str(Args.name, 48), Role)
	if not Ok then return Reply(Ply, "Could not add it. " .. NC.Humanize(Err), true) end
	local C, DErr = V.Decode(Path)
	if not C then V.Library[Path].Error = DErr Reply(Ply, "Added, but " .. NC.Humanize(DErr), true)
	else Reply(Ply, "Added " .. V.Library[Path].Name .. ". Use Test Spawn to profile it.") end
end

Commands.veh_update = function(_, Args)
	local E = LibEntry(Args)
	if not E then return end
	local Name = NC.Str(Args.name, 48)
	if Name and Name ~= "" then E.Name = Name E.CustomName = Name end
	if type(Args.role) == "string" and (Args.role == "auto" or PB.Types[Args.role]) then E.Role = Args.role end
	if type(Args.enabled) == "boolean" then E.Enabled = Args.enabled end
	local Cost = NC.Int(Args.cost, 0, 5000)
	if Cost then E.CostOverride = Cost end
	if Args.clearError == true then E.Error = nil V.Cache[E.ID] = nil end
	V.Save()
end

Commands.veh_remove = function(_, Args)
	local ID = NC.Str(Args.id, 200)
	if ID and V.Library[ID] then V.Remove(ID) end
end

-- Test spawn: paste in front of the admin, profile it after it settles, then remove it.
Commands.veh_test = function(Ply, Args)
	local E = LibEntry(Args)
	if not E then return end
	local Pos, Tr = AimPos(Ply)
	if not Tr.Hit then return Reply(Ply, "Face open ground for the test spawn.", true) end
	local List, Controllers, Err = V.Spawn(E, Pos, Ply:EyeAngles().y)
	if not List then return Reply(Ply, "The test vehicle could not be built. " .. NC.Humanize(Err), true) end
	Reply(Ply, "Test spawned " .. E.Name .. "; measuring in 3 s, removing in 20 s.")
	timer.Simple(3, function()
		local Ctrl
		for _, C in ipairs(Controllers) do if IsValid(C) and IsValid(PB.ACFLink(C, "Baseplate")) then Ctrl = C break end end
		if not Ctrl then
			E.Error = "AIO controller has no baseplate linked"
			if IsValid(Ply) then Reply(Ply, E.Name .. ": " .. NC.Humanize(E.Error), true) end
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
	if #PB.Zones.All() >= 40 then return Reply(Ply, "There are already 40 zones, which is plenty. Remove one first.", true) end
	local Pos, Tr = AimPos(Ply)
	if not Tr.Hit then return Reply(Ply, "Face open ground to place a zone.", true) end
	local Name = NC.Str(Args.name, 24)
	PB.Zones.Create(Pos, Name ~= "" and Name or nil, NC.Num(Args.radius, 150, 4000), true)
	hook.Run("PB_ZonesChanged")
end

local function FindZone(Args)
	local Idx = NC.EntIndex(Args.ent)
	local Z = Idx and Entity(Idx)
	if IsValid(Z) and Z.PB_IsZone then return Z end
end

Commands.zone_remove = function(_, Args)
	local Z = FindZone(Args)
	if Z then Z:Remove() hook.Run("PB_ZonesChanged") end
end

Commands.zone_update = function(_, Args)
	local Z = FindZone(Args)
	if not Z then return end
	local R = NC.Num(Args.radius, 150, 4000)
	if R then Z:SetRadius(R) end
	if type(Args.manual) == "boolean" then Z:SetManual(Args.manual) end
	hook.Run("PB_ZonesChanged")
end

Commands.zone_regen = function(Ply)
	local Ok, Err = PB.Zones.AutoGenerate()
	Reply(Ply, Ok and "Creating capture zones..." or ("Zones cannot be made yet. " .. NC.Humanize(Err)), not Ok)
end

Commands.zone_clear_auto = function()
	PB.Zones.ClearAuto()
	hook.Run("PB_ZonesChanged")
end

Commands.nav_rebuild = function(Ply)
	PB.Nav.Build(true)
	Reply(Ply, "Rebuilding the driving map...")
end

Commands.cvar = function(Ply, Args)
	local Name = NC.Str(Args.name, 40)
	local Cv = Name and PB.Convars[Name]
	if not Cv then return end
	local Val = NC.CvarValue(Name, Cv, Args.value)
	if Val == nil then return Reply(Ply, "That value is not allowed for this setting.", true) end
	RunConsoleCommand("pb_" .. Name, Val)
end

Commands.save = function(Ply)
	PB.Persist.Save()
	Reply(Ply, "Saved PB layout for " .. game.GetMap())
end

local CmdGate = NC.NewGate(12, 30)
local Warned = {}

net.Receive(PB.Net.Cmd, function(Len, Ply)
	if not IsValid(Ply) or Len > NC.MaxCmdBits or Len < 32 then return end
	local Cmd = net.ReadString()
	local Spec = #Cmd <= 24 and NC.CmdSpec[Cmd]
	local Fn = Spec and Commands[Cmd]
	if not Fn then return end

	local Ok, Why = CmdGate:Allow(Ply, Cmd, Spec.Cost, Spec.Cool, CurTime())
	if not Ok then
		if Why == "rate" and CurTime() - (Warned[Ply] or 0) > 5 then
			Warned[Ply] = CurTime()
			Reply(Ply, "Slow down: too many clicks at once.", true)
		end
		return
	end
	if not Spec.Public and not PB.CanEdit(Ply) then return Reply(Ply, "Only admins can change that. You can still join a side from the menu.", true) end

	local Size = net.ReadUInt(16)
	if Size == 0 or Size > NC.MaxCmdBytes or Size * 8 > Len then return end
	local Json = util.Decompress(net.ReadData(Size), NC.MaxJsonBytes)
	if not Json or #Json > NC.MaxJsonBytes then return end
	local Args = util.JSONToTable(Json)
	if type(Args) ~= "table" or not NC.Bounded(Args, 4, 400, 512) then return end

	local Done, Err = pcall(Fn, Ply, Args)
	if not Done then
		ErrorNoHaltWithStack("[PB] command " .. Cmd .. ": " .. tostring(Err) .. "\n")
		Reply(Ply, "That did not work. The server console has the details.", true)
	end
	if not Spec.Public and IsValid(Ply) then SendState(Ply) end
end)

hook.Add("PlayerDisconnected", "PB_Net", function(Ply) Subs[Ply] = nil CmdGate:Forget(Ply) Warned[Ply] = nil end)

-- HUD markers ------------------------------------------------------------------------------------

PB.TypeIndex = {}
for I, T in ipairs(PB.TypeOrder) do PB.TypeIndex[T] = I end

local MAX_VEH, MAX_SQUAD, MAX_WORDS = 96, 24, 15
local Mk = { N = 0, X = {}, Y = {}, Z = {}, Base = {}, Role = {}, Health = {}, Eng = {}, Word = {}, Count = {}, Tac = {} }
local Words, WordIdx = {}, {}
local BaseIdx = {}

local function Word(Text)
	local I = WordIdx[Text]
	if I then return I end
	if #Words >= MAX_WORDS then return 0 end
	Words[#Words + 1] = Text
	WordIdx[Text] = #Words
	return #Words
end

local function Q(N) return math.Clamp(math.floor(N + 0.5), -32768, 32767) end

--- Per-second income of a base (the same formula the commander uses to pay it; see sv_commander.lua).
local function Income(B)
	local D = PB.Difficulty[math.Clamp(B:GetDifficulty(), 1, 4)]
	return (5 + 2.5 * B:GetZonesHeld()) * D.Income * B:GetIncomeMult()
end

local function Collect()
	table.Empty(Words) table.Empty(WordIdx)
	local Now = CurTime()
	local N = 0
	for _, U in ipairs(Units.All()) do
		if N >= MAX_VEH then break end
		local BI = U.Alive and U.Activated and U.Pos and IsValid(U.Base) and BaseIdx[U.Base]
		if BI then
			N = N + 1
			Mk.X[N], Mk.Y[N], Mk.Z[N], Mk.Base[N] = Q(U.Pos.x), Q(U.Pos.y), Q(U.Pos.z), BI
			Mk.Role[N] = PB.TypeIndex[U.Role] or 0
			Mk.Health[N] = math.Clamp(math.floor(U.Health * 15), 0, 15)
			Mk.Eng[N] = U.Target ~= nil and U.Target.Visible == true
			local O = U.Order
			Mk.Word[N] = Word(NC.OrderText(O and O.Type, O and IsValid(O.Zone) and O.Zone:GetZoneName() or nil))
			Mk.Count[N] = 0
			Mk.Tac[N] = U.Tactic and U:Tactic(Now) or 0
		end
	end
	if PB.Infantry then
		local S = 0
		for _, Sq in ipairs(PB.Infantry.All()) do
			if S >= MAX_SQUAD then break end
			local BI = Sq.Pos and IsValid(Sq.Base) and BaseIdx[Sq.Base]
			if BI then
				S = S + 1
				N = N + 1
				Mk.X[N], Mk.Y[N], Mk.Z[N], Mk.Base[N] = Q(Sq.Pos.x), Q(Sq.Pos.y), Q(Sq.Pos.z), BI
				Mk.Role[N], Mk.Health[N], Mk.Eng[N] = 0, 15, false
				local O = Sq.Order
				Mk.Word[N] = Word(NC.OrderText(O and O.Type, O and IsValid(O.Zone) and O.Zone:GetZoneName() or nil))
				Mk.Count[N] = math.Clamp(#Sq.Members, 0, 15)
				Mk.Tac[N] = 0
			end
		end
	end
	Mk.N = N
end

local function HuntFor(Ply, Out)
	-- Which armies are hunting this player right now: units whose current target is them (the general may also flag it).
	table.Empty(Out)
	local Here = Ply:GetPos()
	for _, U in ipairs(Units.All()) do
		local T = U.Alive and U.Target
		local BI = T and T.Ply == Ply and U.Pos and IsValid(U.Base) and BaseIdx[U.Base]
		if BI then
			local H = Out[BI]
			if not H then H = { N = 0, D = math.huge } Out[BI] = H end
			H.N = H.N + 1
			local D = U.Pos:DistToSqr(Here)
			if D < H.D then H.D, H.X, H.Y, H.Z = D, U.Pos.x, U.Pos.y, U.Pos.z end
		end
	end
	for B, I in pairs(BaseIdx) do
		local S = IsValid(B) and B.PBState
		if S and S.HuntTarget == Ply and not Out[I] then
			local P = B:GetPos()
			Out[I] = { N = 1, D = P:DistToSqr(Here), X = P.x, Y = P.y, Z = P.z }
		end
	end
end

local Hunt = {}

PB.Sched.Every("hud_units", 1, function()
	local To = {}
	for _, P in ipairs(player.GetHumans()) do
		if P:GetInfoNum("pb_hud", 1) ~= 0 then To[#To + 1] = P end
	end
	if #To == 0 then return end

	local Bases = PB.ActiveBases()
	table.Empty(BaseIdx)
	local HB = {}
	for I = 1, math.min(#Bases, NC.MaxBases) do BaseIdx[Bases[I]] = I - 1 HB[I] = Bases[I] end
	Collect()

	for _, P in ipairs(To) do
		net.Start(PB.Net.Units)
		net.WriteUInt(#HB, 4)
		for _, B in ipairs(HB) do
			local St = B.PBState.Stats
			net.WriteUInt(B:EntIndex(), MAX_EDICT_BITS)
			net.WriteUInt(math.Clamp(St.Kills or 0, 0, 4095), 12)
			net.WriteUInt(math.Clamp(St.Lost or 0, 0, 4095), 12)
			net.WriteUInt(math.Clamp(math.floor(Income(B) * 60), 0, 4095), 12)
			net.WriteString(type(B.PBState.Plan) == "string" and string.sub(B.PBState.Plan, 1, 16) or "")
		end
		net.WriteUInt(#Words, 4)
		for _, W in ipairs(Words) do net.WriteString(string.sub(W, 1, 40)) end
		local NMk = P:GetInfoNum("pb_hud_units", 0) ~= 0 and Mk.N or 0 -- markers only for players who show them
		net.WriteUInt(NMk, 7)
		local Tac = NMk > 0 and P:GetInfoNum("pb_hud_tactics", 0) ~= 0 -- tactic words only for players who asked for them
		net.WriteBool(Tac)
		for I = 1, NMk do
			net.WriteUInt(Mk.Base[I], 3)
			net.WriteInt(Mk.X[I], 16) net.WriteInt(Mk.Y[I], 16) net.WriteInt(Mk.Z[I], 16)
			net.WriteUInt(Mk.Health[I], 4)
			net.WriteUInt(Mk.Role[I], 3)
			net.WriteBool(Mk.Eng[I])
			net.WriteUInt(Mk.Word[I], 4)
			net.WriteUInt(Mk.Count[I], 4)
			if Tac then net.WriteUInt(Mk.Tac[I], 5) end
		end
		HuntFor(P, Hunt)
		local K = 0
		for _ in pairs(Hunt) do K = K + 1 end
		net.WriteUInt(K, 4)
		for I, H in pairs(Hunt) do
			net.WriteUInt(I, 3)
			net.WriteUInt(math.min(H.N, 63), 6)
			net.WriteUInt(math.min(math.floor(math.sqrt(H.D) / 2), 16383), 14)
			net.WriteInt(Q(H.X or 0), 16) net.WriteInt(Q(H.Y or 0), 16) net.WriteInt(Q(H.Z or 0), 16)
		end
		net.Send(P)
	end
end)

-- Kill feed ----------------------------------------------------------------------------------------

local Feed = {}
-- kinds: victim 0 soldier / 1 vehicle / 2 player; killer 0 unknown / 1 soldier / 2 vehicle / 3 player

local function Actor(Ent)
	if not IsValid(Ent) then return 0, 0, 0 end
	if Ent.PB_Unit then
		local B = Ent.PB_Unit.Base
		return 2, IsValid(B) and B:EntIndex() or 0, PB.TypeIndex[Ent.PB_Unit.Role] or 0
	end
	if Ent.PB_Squad then
		local B = Ent.PB_Squad.Base
		return 1, IsValid(B) and B:EntIndex() or 0, 0
	end
	if Ent:IsPlayer() then return 3, 0, 0, Ent:Nick() end
	return 0, 0, 0
end

local function Record(VK, VB, VR, VN, KK, KB, KR, KN)
	NC.FeedAdd(Feed, { VK = VK, VB = VB, VR = VR, VN = VN, KK = KK, KB = KB, KR = KR, KN = KN, N = 1 }, 16)
end

hook.Add("PB_UnitDied", "PB_Feed", function(U, Killer)
	if not IsValid(U.Base) then return end
	local KK, KB, KR = 0, 0, 0
	if Killer and IsValid(Killer.Base) then KK, KB, KR = 2, Killer.Base:EntIndex(), PB.TypeIndex[Killer.Role] or 0 end
	Record(1, U.Base:EntIndex(), PB.TypeIndex[U.Role] or 0, "", KK, KB, KR, "")
end)

hook.Add("OnNPCKilled", "PB_Feed", function(NPC, Attacker, Inflictor)
	local Sq = NPC.PB_Squad
	if not (Sq and IsValid(Sq.Base)) then return end
	local KK, KB, KR, KN = Actor(Attacker)
	if KK == 0 then KK, KB, KR, KN = Actor(Inflictor) end
	Record(0, Sq.Base:EntIndex(), 0, "", KK, KB, KR, KN or "")
end)

hook.Add("PlayerDeath", "PB_Feed", function(Victim, Inflictor, Attacker)
	local KK, KB, KR = Actor(Attacker)
	if KK == 0 then KK, KB, KR = Actor(Inflictor) end
	if KK == 1 or KK == 2 then Record(2, 0, 0, Victim:Nick(), KK, KB, KR, "") end
end)

PB.Sched.Every("hud_feed", 0.5, function()
	if #Feed == 0 then return end
	local To = {}
	for _, P in ipairs(player.GetHumans()) do
		if P:GetInfoNum("pb_hud", 1) ~= 0 and P:GetInfoNum("pb_hud_feed", 0) ~= 0 then To[#To + 1] = P end
	end
	if #To > 0 then
		net.Start(PB.Net.Feed)
		net.WriteUInt(#Feed, 5)
		for _, E in ipairs(Feed) do
			net.WriteUInt(E.VK, 2) net.WriteUInt(E.VB, MAX_EDICT_BITS) net.WriteUInt(E.VR, 3)
			net.WriteUInt(E.KK, 2) net.WriteUInt(E.KB, MAX_EDICT_BITS) net.WriteUInt(E.KR, 3)
			net.WriteUInt(E.N, 5)
			net.WriteString(string.sub(E.VN or "", 1, 24))
			net.WriteString(string.sub(E.KN or "", 1, 24))
		end
		net.Send(To)
	end
	table.Empty(Feed)
end)
