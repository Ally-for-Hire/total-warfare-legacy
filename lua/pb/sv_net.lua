-- PB Menu protocol (server side): command handling, menu snapshots, HUD markers, kill feed, notices.
-- Every client command goes through PB.NetCheck (size, rate, cooldown, whitelist, clamps) before it touches the game.
-- Menu traffic is JSON + compressed and sent only for sections that changed; HUD markers are a compact bit-packed
-- message at 1 Hz to players who have the HUD enabled; the kill feed is merged and flushed at 2 Hz.

local V, Units = PB.Vehicles, PB.Units
local NC = PB.NetCheck

--- The chat note every PB message to a player is (cl_hud.lua prints it). Broadcast marks the war's news: a client with
--- the PB HUD off does not print those, so a player who opted out is not sent them; lines for one player always show.
local function StartNote(text, col, broadcast)
	net.Start(PB.Net.Note)
	net.WriteString(string.sub(text, 1, 400))
	net.WriteColor(col or color_white, false)
	net.WriteBool(broadcast)
end

--- A chat line for everyone, or for every editor (AdminOnly).
function PB.Notify(text, col, adminOnly)
	StartNote(text, col, not adminOnly)
	if adminOnly then
		local to = {}
		for _, p in ipairs(player.GetHumans()) do if PB.CanEdit(p) then to[#to + 1] = p end end
		net.Send(to)
	else
		net.Broadcast()
	end
end

function PB.NotifyPlayer(ply, text, col)
	if not IsValid(ply) then return end
	StartNote(text, col, false)
	net.Send(ply)
end

--- The menu's answer to the player who clicked: green, or red when Bad.
local REPLY_OK, REPLY_BAD = Color(130, 230, 140), Color(255, 110, 90)
local function Reply(ply, text, bad) PB.NotifyPlayer(ply, text, bad and REPLY_BAD or REPLY_OK) end
PB.Reply = Reply

-- Where the player means to place something: under the crosshair when that is usable ground, otherwise open ground
-- a few metres in front of them. The player never has to aim precisely (sky, walls, steep slopes, far away all work).
local DownData = { mask = MASK_SOLID_BRUSHONLY, output = {} }

local function GroundAt(pos)
	DownData.start, DownData.endpos = pos + Vector(0, 0, 300), pos - Vector(0, 0, 1500)
	local trace = util.TraceLine(DownData)
	if trace.Hit and not trace.HitSky and not trace.StartSolid and trace.HitNormal.z >= 0.7 then return trace end
end

local function AimPos(ply)
	local tr = ply:GetEyeTrace()
	if tr.Hit and not tr.HitSky and tr.HitNormal.z >= 0.7 and tr.StartPos:DistToSqr(tr.HitPos) < 6000 * 6000 then return tr.HitPos, tr end
	local fwd = ply:EyeAngles():Forward()
	fwd.z = 0
	fwd:Normalize()
	for _, dist in ipairs({ 500, 250, 0 }) do
		local ground = GroundAt(ply:GetPos() + fwd * dist)
		if ground then return ground.HitPos, ground end
	end
	return tr.HitPos, tr
end


--- A spot for a base near Pos that is outside every other base's safe radius, or nil. Returns the ground trace result.
local function FreeSpot(pos)
	for _, base in ipairs(PB.ActiveBases()) do
		local exclusion = base:GetExclusion()
		local offset = pos - base:GetPos()
		offset.z = 0
		if offset:LengthSqr() < exclusion * exclusion then
			local dir = offset:LengthSqr() > 1 and offset:GetNormalized() or Vector(1, 0, 0)
			local ground = GroundAt(base:GetPos() + dir * (exclusion * 1.05))
			if not ground then return nil, base end
			return ground, base
		end
	end
end

-- Snapshots (menu) -----------------------------------------------------------------------------------------------

local Shared = { At = -10, Vehicles = -10, Sec = {} }   -- Sec[name] = { Json, Crc }

local function Section(name, data)
	local json = util.TableToJSON(data)
	Shared.Sec[name] = { Json = json, Crc = util.CRC(json) }
end

local function BuildShared(now)
	if now - Shared.At < 0.5 then return end
	Shared.At = now
	local nav, tickTime = PB.Nav, PB.TickTime
	local infantry = PB.Infantry
	Section("Live", {
		Nav = { Source = nav.Source, Count = nav.Count, Ready = nav.Ready },
		Perf = { Avg = tickTime.AvgMs, Peak = tickTime.PeakMs, Queue = #V.Queue }, -- the server's tick time (sv_tick.lua)
		UnitCount = Units.Count(), HasAD2 = AdvDupe2 ~= nil, HasACF = ACF ~= nil,
		HasSweps = infantry and infantry.HasSweps() or false, SwepsUnused = infantry and infantry.UseBots and infantry.UseBots() or false, NPCs = infantry and infantry.NPCCount() or 0, Squads = infantry and #infantry.All() or 0,
	})

	local bases = {}
	for _, base in ipairs(PB.ActiveBases()) do
		local cfg = base:GetConfig()
		local color = cfg.Color
		cfg.Color = { x = color.x, y = color.y, z = color.z }
		cfg.Ent = base:EntIndex()
		cfg.Points = math.floor(base:GetPoints())
		cfg.Units = base:GetUnitCount()
		cfg.CapNow = base.GetCapNow and base:GetCapNow() or base:GetMaxUnits()
		cfg.ZonesHeld = base:GetZonesHeld()
		cfg.Stats = base.PBState.Stats
		cfg.LastError = base.PBState.LastError and NC.Humanize(base.PBState.LastError) or nil
		cfg.AutoDiff = base.PBState.AutoDiff ~= false
		cfg.DiffNote = base.PBState.DiffNote
		bases[#bases + 1] = cfg
	end
	Section("Bases", bases)

	local zoneRows = {}
	for _, zone in ipairs(PB.Zones.All()) do
		local owner = zone:GetOwnerBase()
		zoneRows[#zoneRows + 1] = { Ent = zone:EntIndex(), Name = zone:GetZoneName(), Radius = zone:GetRadius(), Manual = zone:GetManual(),
			Owner = IsValid(owner) and owner:GetFactionName() or "Neutral", Progress = zone:GetProgress() }
	end
	table.SortByMember(zoneRows, "Name", true)
	Section("Zones", zoneRows)
	if PB.Campaign then Section("Campaign", PB.Campaign.View(PB.Campaign.Load())) end

	if now - Shared.Vehicles >= 2 or not Shared.Sec.Vehicles then
		Shared.Vehicles = now
		local vehicleRows = {}
		for id, entry in pairs(V.Library) do
			local profile = entry.Profile or {}
			vehicleRows[#vehicleRows + 1] = {
				ID = id, Name = entry.Name, Role = entry.Role, Type = V.Role(entry), AcfType = entry.RawType, Mobility = entry.Mobility,
				Pack = entry.PackName, Author = entry.Author, Bundled = entry.Bundled, Description = entry.Description, EnlistedBy = entry.EnlistedBy, Kills = entry.Kills, Losses = entry.Losses,
				Enabled = entry.Enabled, Price = V.Price(entry), Cost = profile.Cost or entry.MetaCost, Profiled = profile.Cost ~= nil,
				Mass = profile.Mass or (entry.WeightT and entry.WeightT * 1000), Caliber = profile.Caliber, PW = profile.PW, Crew = profile.Crew,
				CostOverride = entry.CostOverride, Error = (entry.Error or entry.Unsupported) and NC.Humanize(entry.Error or entry.Unsupported) or nil,
			}
		end
		table.SortByMember(vehicleRows, "Name", true)
		Section("Vehicles", vehicleRows)
	end
end

local Subs = {}   -- [player] = { Until, Sent = { section = crc } }

local function SendRaw(ply, json)
	local data = util.Compress(json)
	if not data or #data > 60000 then return end
	net.Start(PB.Net.State)
	net.WriteString("state")
	net.WriteUInt(#data, 32)
	net.WriteData(data, #data)
	net.Send(ply)
end

local function SendTable(ply, kind, tbl)
	local data = util.Compress(util.TableToJSON(tbl))
	if not data or #data > 60000 then return end
	net.Start(PB.Net.State)
	net.WriteString(kind)
	net.WriteUInt(#data, 32)
	net.WriteData(data, #data)
	net.Send(ply)
end

--- Sends the sections that changed since this player's last update (everything the first time).
local function SendState(ply)
	local sub = Subs[ply]
	if not sub then sub = { Sent = {}, Until = CurTime() + 5 } Subs[ply] = sub end
	BuildShared(CurTime())

	local edit = PB.CanEdit(ply)
	local mineJson = util.TableToJSON({ CanEdit = edit, MyFaction = ply.PB_FactionID or "", Problems = PB.War.Problems(edit) })
	local mineCrc = util.CRC(mineJson)

	local parts = {}
	for name, s in pairs(Shared.Sec) do
		if sub.Sent[name] ~= s.Crc then
			sub.Sent[name] = s.Crc
			parts[#parts + 1] = '"' .. name .. '":' .. s.Json
		end
	end
	if sub.Sent.Mine ~= mineCrc then
		sub.Sent.Mine = mineCrc
		parts[#parts + 1] = '"Mine":' .. mineJson
	end
	if #parts > 0 then SendRaw(ply, "{" .. table.concat(parts, ",") .. "}") end
end

timer.Create("PB_MenuSnapshots", 1, 0, function()
	if not PB.CV.Enabled:GetBool() then return end
	local now = CurTime()
	for ply, sub in pairs(Subs) do
		if not IsValid(ply) or now > sub.Until then Subs[ply] = nil
		else SendState(ply) end
	end
end)

-- Commands ---------------------------------------------------------------------------------------

local function FindBase(args) return NC.Str(args.id, 40) and PB.FindBaseByID(args.id) or nil end
local function LibEntry(args)
	local id = NC.Str(args.id, 200)
	return id and V.Library[id] or nil
end

local function InfantryKind(kind) return PB.Infantry and PB.Infantry.Kinds[kind] ~= nil end

local Commands = {}

Commands.sub = function(ply, args)
	if args.on == true then
		local subscription = Subs[ply]
		if subscription then subscription.Until = CurTime() + 5 else SendState(ply) end
	else
		Subs[ply] = nil
	end
end

Commands.base_spawn = function(ply)
	if #PB.ActiveBases() >= NC.MaxBases then return Reply(ply, "That is the most armies this map can hold (" .. NC.MaxBases .. ").", true) end
	local pos, aimTrace = AimPos(ply)
	if not aimTrace.Hit then return Reply(ply, "There is no ground in front of you. Face open ground and try again.", true) end
	local note
	local moved, near = FreeSpot(pos)
	if moved then pos, aimTrace, note = moved.HitPos, moved, "The spot was inside " .. near:GetFactionName() .. "'s safe zone, so the base went just outside it. " end
	if not moved and near then return Reply(ply, "That is inside " .. near:GetFactionName() .. "'s safe zone and there is no flat ground just outside it. Try another spot.", true) end
	local base = ents.Create("pb_base")
	if not IsValid(base) then return Reply(ply, "The server could not create a base (entity limit?).", true) end
	base:SetPos(pos + aimTrace.HitNormal * 2)
	base:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	base:Spawn()
	base:Activate()
	Reply(ply, (note or "") .. "Placed " .. base:GetFactionName() .. ".")
end

Commands.base_update = function(_, args)
	local base = FindBase(args)
	local config = base and NC.CleanConfig(args.cfg, InfantryKind)
	if not config then return end
	if config.Color then config.Color = Vector(config.Color.x, config.Color.y, config.Color.z) end
	base:ApplyConfig(config)
	PB.Commander.Replan(base)
end

Commands.base_remove = function(_, args)
	local base = FindBase(args)
	if base then base:Remove() end
end

Commands.base_clear_units = function(_, args)
	local base = FindBase(args)
	if base then for _, u in ipairs(Units.ForBase(base)) do u:Despawn(0) end end
end

Commands.base_goto = function(ply, args)
	local base = FindBase(args)
	if base and ply:Alive() then ply:SetPos(base:GetPos() + base:GetForward() * 160 + Vector(0, 0, 16)) end
end

Commands.base_join = function(ply, args)
	local base
	if args.id == "auto" then base = PB.War.WeakestBase() else base = FindBase(args) end
	if args.id ~= "" and not base then return Reply(ply, "That side no longer exists.", true) end
	ply.PB_FactionID = base and base:GetPersistID() or nil
	Reply(ply, base and ("You now fight for " .. base:GetFactionName() .. ". Its units will not shoot you.") or "You left your side.")
end

Commands.war_start = function(ply, args)
	PB.War.Start(ply, { sides = NC.Int(args.sides, 2, 4, 2), add = args.add == true, battle = args.battle == true })
end

Commands.war_end = function(ply) PB.War.End(ply) end

Commands.fix = function(ply, args) PB.War.RunFix(ply, NC.Str(args.id, 32)) end

Commands.veh_reseed = function(ply)
	V.SeedBundled()
	Reply(ply, "Reloaded ACF's bundled public vehicles.")
end

Commands.veh_files = function(ply)
	SendTable(ply, "files", V.ListFiles())
end

Commands.veh_add = function(ply, args)
	local path = NC.DupePath(args.path, V.SEARCH_ROOTS)
	if not path then return Reply(ply, "That is not a dupe file PB can use. Pick one from the list.", true) end
	local role = NC.Str(args.role, 12)
	if role and role ~= "auto" and not PB.Types[role] then role = nil end
	local ok, err = V.Add(path, NC.Str(args.name, 48), role)
	if not ok then return Reply(ply, "Could not add it. " .. NC.Humanize(err), true) end
	local decoded, decodeErr = V.Decode(path)
	if not decoded then V.Library[path].Error = decodeErr Reply(ply, "Added, but " .. NC.Humanize(decodeErr), true)
	else Reply(ply, "Added " .. V.Library[path].Name .. ". Use Test Spawn to profile it.") end
end

Commands.veh_update = function(_, args)
	local entry = LibEntry(args)
	if not entry then return end
	local name = NC.Str(args.name, 48)
	if name and name ~= "" then entry.Name = name entry.CustomName = name end
	if type(args.role) == "string" and (args.role == "auto" or PB.Types[args.role]) then entry.Role = args.role end
	if type(args.enabled) == "boolean" then entry.Enabled = args.enabled end
	local cost = NC.Int(args.cost, 0, 5000)
	if cost then entry.CostOverride = cost end
	if args.clearError == true then entry.Error = nil V.Cache[entry.ID] = nil end
	V.Save()
end

Commands.veh_remove = function(_, args)
	local id = NC.Str(args.id, 200)
	if id and V.Library[id] then V.Remove(id) end
end

-- Test spawn: paste in front of the admin, profile it after it settles, then remove it.
Commands.veh_test = function(ply, args)
	local entry = LibEntry(args)
	if not entry then return end
	local pos, aimTrace = AimPos(ply)
	if not aimTrace.Hit then return Reply(ply, "Face open ground for the test spawn.", true) end
	local items, controllers, err = V.Spawn(entry, pos, ply:EyeAngles().y)
	if not items then return Reply(ply, "The test vehicle could not be built. " .. NC.Humanize(err), true) end
	Reply(ply, "Test spawned " .. entry.Name .. "; measuring in 3 s, removing in 20 s.")
	timer.Simple(3, function()
		local ctrl
		for _, controller in ipairs(controllers) do if IsValid(controller) and IsValid(PB.ACFLink(controller, "Baseplate")) then ctrl = controller break end end
		if not ctrl then
			entry.Error = "AIO controller has no baseplate linked"
			if IsValid(ply) then Reply(ply, entry.Name .. ": " .. NC.Humanize(entry.Error), true) end
			return
		end
		local profile = V.Profile(entry, ctrl)
		if IsValid(ply) and profile then
			Reply(ply, string.format("%s: cost %.0f, %.1f t, %dmm, %.1f kW/t, %d crew -> %s (price %d)",
				entry.Name, profile.Cost, profile.Mass / 1000, profile.Caliber, profile.PW, profile.Crew, V.Role(entry), V.Price(entry)))
		end
	end)
	timer.Simple(20, function() V.RemoveEnts(items) end)
end

Commands.zone_add = function(ply, args)
	if #PB.Zones.All() >= 40 then return Reply(ply, "There are already 40 zones, which is plenty. Remove one first.", true) end
	local pos, aimTrace = AimPos(ply)
	if not aimTrace.Hit then return Reply(ply, "Face open ground to place a zone.", true) end
	local name = NC.Str(args.name, 24)
	PB.Zones.Create(pos, name ~= "" and name or nil, NC.Num(args.radius, 150, 4000), true)
	hook.Run("PB_ZonesChanged")
end

local function FindZone(args)
	local entIndex = NC.EntIndex(args.ent)
	local zone = entIndex and Entity(entIndex)
	if IsValid(zone) and zone.PB_IsZone then return zone end
end

Commands.zone_remove = function(_, args)
	local zone = FindZone(args)
	if zone then zone:Remove() hook.Run("PB_ZonesChanged") end
end

Commands.zone_update = function(_, args)
	local zone = FindZone(args)
	if not zone then return end
	local radius = NC.Num(args.radius, 150, 4000)
	if radius then zone:SetRadius(radius) end
	if type(args.manual) == "boolean" then zone:SetManual(args.manual) end
	hook.Run("PB_ZonesChanged")
end

Commands.zone_regen = function(ply)
	local ok, err = PB.Zones.AutoGenerate()
	Reply(ply, ok and "Creating capture zones..." or ("Zones cannot be made yet. " .. NC.Humanize(err)), not ok)
end

Commands.zone_clear_auto = function()
	PB.Zones.ClearAuto()
	hook.Run("PB_ZonesChanged")
end

Commands.nav_rebuild = function(ply)
	PB.Nav.Build(true)
	Reply(ply, "Rebuilding the driving map...")
end

Commands.cvar = function(ply, args)
	local name = NC.Str(args.name, 40)
	local convar = name and PB.Convars[name]
	if not convar then return end
	if not PB.Allowed(ply, NC.CvarTier(name)) then return Reply(ply, "Only admins can change that setting.", true) end
	local val = NC.CvarValue(name, convar, args.value)
	if val == nil then return Reply(ply, "That value is not allowed for this setting.", true) end
	RunConsoleCommand("pb_" .. name, val)
end

Commands.save = function(ply)
	if PB.Persist.Save() == false then return Reply(ply, "The saved PB layout is still loading; it is saved right after.") end
	Reply(ply, "Saved PB layout for " .. game.GetMap())
end

local CmdGate = NC.NewGate(12, 30)
local Warned = {}

net.Receive(PB.Net.Cmd, function(len, ply)
	if not IsValid(ply) or len > NC.MaxCmdBits or len < 32 then return end
	local cmd = net.ReadString()
	local spec = #cmd <= 24 and NC.CmdSpec[cmd]
	local handler = spec and Commands[cmd]
	if not handler then return end

	local ok, reason = CmdGate:Allow(ply, cmd, spec.Cost, spec.Cool, CurTime())
	if not ok then
		if reason == "rate" and CurTime() - (Warned[ply] or 0) > 5 then
			Warned[ply] = CurTime()
			Reply(ply, "Slow down: too many clicks at once.", true)
		end
		return
	end
	if not spec.Public and not PB.Allowed(ply, spec.Tier or "edit") then return Reply(ply, "Only admins can change that. You can still join a side from the menu.", true) end

	local size = net.ReadUInt(16)
	if size == 0 or size > NC.MaxCmdBytes or size * 8 > len then return end
	local json = util.Decompress(net.ReadData(size), NC.MaxJsonBytes)
	if not json or #json > NC.MaxJsonBytes then return end
	local args = util.JSONToTable(json)
	if type(args) ~= "table" or not NC.Bounded(args, 4, 400, 512) then return end

	local done, err = pcall(handler, ply, args)
	if not done then
		ErrorNoHaltWithStack("[PB] command " .. cmd .. ": " .. tostring(err) .. "\n")
		Reply(ply, "That did not work. The server console has the details.", true)
	end
	if not spec.Public and IsValid(ply) then SendState(ply) end
end)

hook.Add("PlayerDisconnected", "PB_Net", function(ply) Subs[ply] = nil CmdGate:Forget(ply) Warned[ply] = nil end)

-- HUD markers ------------------------------------------------------------------------------------

PB.TypeIndex = {}
for typeIdx, typeName in ipairs(PB.TypeOrder) do PB.TypeIndex[typeName] = typeIdx end

local MAX_VEH, MAX_SQUAD, MAX_WORDS, WORD_BITS = 96, 24, 63, 6 -- every verb + zone pair is a word: big maps need dozens
-- Ent: the entity a marker follows on the client while it is in the client's PVS (baseplate, a squad's first soldier;
-- 0 none); X, Y, Z: where it is, for a client that cannot see the entity.
local Mk = { N = 0, X = {}, Y = {}, Z = {}, Ent = {}, Base = {}, Role = {}, Health = {}, Eng = {}, Word = {}, Count = {}, Tac = {}, Vet = {}, Spot = {} }
local Words, WordIdx = {}, {}
local BaseIdx = {}

local function Word(text)
	local existing = WordIdx[text]
	if existing then return existing end
	if #Words >= MAX_WORDS then return 0 end
	Words[#Words + 1] = text
	WordIdx[text] = #Words
	return #Words
end

local function Quantize(value) return math.Clamp(math.floor(value + 0.5), -32768, 32767) end

local function Income(base) return PB.BaseIncome(base) end -- the formula the commander pays with (sv_intel.lua)

local function Collect()
	table.Empty(Words) table.Empty(WordIdx)
	local now = CurTime()
	local n = 0
	for _, u in ipairs(Units.All()) do
		if n >= MAX_VEH then break end
		local baseIndex = u.Alive and u.Activated and u.Pos and IsValid(u.Base) and BaseIdx[u.Base]
		if baseIndex then
			n = n + 1
			local baseplate = u.Baseplate
			local pos = IsValid(baseplate) and baseplate:GetPos() or u.Pos
			Mk.X[n], Mk.Y[n], Mk.Z[n], Mk.Base[n] = Quantize(pos.x), Quantize(pos.y), Quantize(pos.z), baseIndex
			Mk.Ent[n] = IsValid(baseplate) and baseplate:EntIndex() or 0
			Mk.Role[n] = PB.TypeIndex[u.Role] or 0
			Mk.Health[n] = math.Clamp(math.floor(u.Health * 15), 0, 15)
			Mk.Eng[n] = u.Target ~= nil and u.Target.Visible == true
			local order = u.Order
			Mk.Word[n] = Word(NC.OrderText(order and order.Type, order and IsValid(order.Zone) and order.Zone:GetZoneName() or nil))
			Mk.Count[n] = 0
			Mk.Vet[n] = u.VetLevel or 0 -- veteran crews (Unit:FollowBase)
			Mk.Spot[n] = (u.SpotUntil or 0) > now -- spotted by a player (sv_escort.lua pb_spot)
			Mk.Tac[n] = u.Tactic and u:Tactic(now) or 0
		end
	end
	if PB.Infantry then
		local squadCount = 0
		for _, sq in ipairs(PB.Infantry.All()) do
			if squadCount >= MAX_SQUAD then break end
			local baseIndex = sq.Pos and IsValid(sq.Base) and BaseIdx[sq.Base]
			if baseIndex then
				squadCount = squadCount + 1
				n = n + 1
				local lead
				for _, member in ipairs(sq.Members) do if IsValid(member) then lead = member break end end
				local pos = lead and lead:GetPos() or sq.Pos
				Mk.X[n], Mk.Y[n], Mk.Z[n], Mk.Base[n] = Quantize(pos.x), Quantize(pos.y), Quantize(pos.z), baseIndex
				Mk.Ent[n] = lead and lead:EntIndex() or 0
				Mk.Role[n], Mk.Health[n], Mk.Eng[n] = 0, 15, false
				local order = sq.Order
				Mk.Word[n] = Word(sq.Captive and "Prisoners" or sq.Bailed and "Crew going home" or (sq.BrokenUntil or 0) > now and "Broken"
					or NC.OrderText(order and order.Type, order and IsValid(order.Zone) and order.Zone:GetZoneName() or nil))
				Mk.Count[n] = math.Clamp(#sq.Members, 0, 15)
				Mk.Vet[n], Mk.Spot[n] = sq.Vet or 0, false -- veteran squads (sv_infantry_ride.lua Inf.CreditKill)
				Mk.Tac[n] = sq.Riding and PB.TacticIdx["mounted"] or 0
			end
		end
	end
	Mk.N = n
end


-- Hold until change (PLAN.md): each player is sent the picture only when it differs from the last one they got.
-- The signature is the message's values with positions at MK_GRAIN u (a parked vehicle's physics jitter is no change;
-- a marker on a unit the client can see follows the entity anyway).
local MK_GRAIN = 16
local LastSig = setmetatable({}, { __mode = "k" })
local SigBuf, Recipients = {}, {}
local SigN = 0
-- Every value the units message writes goes through here too, in the same order (the writer below): a field added to
-- the message needs a Put here, or the change never reaches the client (net_smoke checks each marker field).
local function Put(item) SigN = SigN + 1 SigBuf[SigN] = item end
local function Signature(bases, markerCount, tac)
	SigN = 0
	for _, base in ipairs(bases) do
		local stats = base.PBState.Stats
		Put(base:EntIndex()) Put(stats.Kills or 0) Put(stats.Lost or 0) Put(math.floor(Income(base) * 60)) Put(tostring(base.PBState.Plan))
	end
	Put("|")
	if markerCount > 0 then for _, word in ipairs(Words) do Put(word) end end
	Put(tac and "|t" or "|")
	for index = 1, markerCount do
		Put(Mk.Base[index]) Put(math.floor(Mk.X[index] / MK_GRAIN)) Put(math.floor(Mk.Y[index] / MK_GRAIN)) Put(math.floor(Mk.Z[index] / MK_GRAIN))
		Put(Mk.Ent[index]) Put(Mk.Health[index]) Put(Mk.Role[index]) Put(Mk.Eng[index] and 1 or 0) Put(Mk.Word[index]) Put(Mk.Count[index]) Put(Mk.Vet[index])
		Put(Mk.Spot[index] and 1 or 0) Put(tac and Mk.Tac[index] or 0)
	end
	return table.concat(SigBuf, ",", 1, SigN)
end

timer.Create("PB_HudUnits", 0.5, 0, function()
	if not PB.CV.Enabled:GetBool() then return end
	-- One message per distinct view, built once and sent to every player who has it: 1 no markers, 2 markers,
	-- 3 markers and tactic words (the war map shows both).
	local groups, any = {}, false
	for _, ply in ipairs(player.GetHumans()) do
		local warMapOpen = ply:GetInfoNum("pb_warmap_open", 0) ~= 0
		if warMapOpen or ply:GetInfoNum("pb_hud", 1) ~= 0 then
			local viewKind = (warMapOpen or ply:GetInfoNum("pb_hud_units", 0) ~= 0) and ((warMapOpen or ply:GetInfoNum("pb_hud_tactics", 0) ~= 0) and 3 or 2) or 1
			local group = groups[viewKind] or {}
			groups[viewKind], any = group, true
			group[#group + 1] = ply
		end
	end
	if not any then return end

	local bases = PB.ActiveBases()
	table.Empty(BaseIdx)
	local sentBases = {}
	for index = 1, math.min(#bases, NC.MaxBases) do BaseIdx[bases[index]] = index - 1 sentBases[index] = bases[index] end
	Collect()

	for viewKind = 1, 3 do
		local group = groups[viewKind]
		local markerCount = group and viewKind > 1 and Mk.N or 0 -- markers only for players who show them
		local tac = markerCount > 0 and viewKind == 3 -- tactic words only for players who asked for them
		local sig = group and Signature(sentBases, markerCount, tac)
		table.Empty(Recipients)
		if group then
			for _, ply in ipairs(group) do
				if LastSig[ply] ~= sig then LastSig[ply], Recipients[#Recipients + 1] = sig, ply end
			end
		end
		if Recipients[1] then
			net.Start(PB.Net.Units)
			net.WriteUInt(#sentBases, 4)
			for _, base in ipairs(sentBases) do
				local stats = base.PBState.Stats
				net.WriteUInt(base:EntIndex(), MAX_EDICT_BITS)
				net.WriteUInt(math.Clamp(stats.Kills or 0, 0, 4095), 12)
				net.WriteUInt(math.Clamp(stats.Lost or 0, 0, 4095), 12)
				net.WriteUInt(math.Clamp(math.floor(Income(base) * 60), 0, 4095), 12)
				net.WriteString(type(base.PBState.Plan) == "string" and string.sub(base.PBState.Plan, 1, 16) or "")
			end
			local wordCount = markerCount > 0 and #Words or 0 -- the words only name markers' orders
			net.WriteUInt(wordCount, WORD_BITS)
			for index = 1, wordCount do net.WriteString(string.sub(Words[index], 1, 40)) end
			net.WriteUInt(markerCount, 7)
			net.WriteBool(tac)
			for index = 1, markerCount do
				net.WriteUInt(Mk.Base[index], 3)
				net.WriteInt(Mk.X[index], 16) net.WriteInt(Mk.Y[index], 16) net.WriteInt(Mk.Z[index], 16)
				net.WriteUInt(Mk.Ent[index], MAX_EDICT_BITS)
				net.WriteUInt(Mk.Health[index], 4)
				net.WriteUInt(Mk.Role[index], 3)
				net.WriteBool(Mk.Eng[index])
				net.WriteUInt(Mk.Word[index], WORD_BITS)
				net.WriteUInt(Mk.Count[index], 4)
				net.WriteUInt(Mk.Vet[index], 2)
				net.WriteBool(Mk.Spot[index])
				if tac then net.WriteUInt(Mk.Tac[index], 5) end
			end
			net.WriteUInt(0, 4) -- hunt list, retired: a faction hunting a player gives no warning (cl_hud still reads the count)
			net.Send(Recipients)
		end
	end
end)

-- Kill feed ----------------------------------------------------------------------------------------

local Feed = {}
-- kinds: victim 0 soldier / 1 vehicle / 2 player; killer 0 unknown / 1 soldier / 2 vehicle / 3 player

local function Actor(ent)
	if not IsValid(ent) then return 0, 0, 0 end
	if ent.PB_Unit then
		local base = ent.PB_Unit.Base
		return 2, IsValid(base) and base:EntIndex() or 0, PB.TypeIndex[ent.PB_Unit.Role] or 0
	end
	if ent.PB_Squad then
		local base = ent.PB_Squad.Base
		return 1, IsValid(base) and base:EntIndex() or 0, 0
	end
	if ent:IsPlayer() then return 3, 0, 0, ent:Nick() end
	return 0, 0, 0
end

local function Record(victimKind, victimBase, victimRole, victimName, killerKind, killerBase, killerRole, killerName)
	NC.FeedAdd(Feed, { VK = victimKind, VB = victimBase, VR = victimRole, VN = victimName, KK = killerKind, KB = killerBase, KR = killerRole, KN = killerName, N = 1 }, 16)
end

hook.Add("PB_UnitDied", "PB_Feed", function(u, killer)
	if not IsValid(u.Base) then return end
	local killerKind, killerBase, killerRole = 0, 0, 0
	if killer and IsValid(killer.Base) then killerKind, killerBase, killerRole = 2, killer.Base:EntIndex(), PB.TypeIndex[killer.Role] or 0 end
	Record(1, u.Base:EntIndex(), PB.TypeIndex[u.Role] or 0, "", killerKind, killerBase, killerRole, "")
end)

hook.Remove("OnNPCKilled", "PB_Feed")
hook.Add("PB_NPCKilled", "PB_Feed", function(npc, attacker, inflictor)
	local sq = npc.PB_Squad
	if not (sq and IsValid(sq.Base)) then return end
	local killerKind, killerBase, killerRole, killerName = Actor(attacker)
	if killerKind == 0 then killerKind, killerBase, killerRole, killerName = Actor(inflictor) end
	Record(0, sq.Base:EntIndex(), 0, "", killerKind, killerBase, killerRole, killerName or "")
end)

hook.Add("PlayerDeath", "PB_Feed", function(victim, inflictor, attacker)
	local killerKind, killerBase, killerRole = Actor(attacker)
	if killerKind == 0 then killerKind, killerBase, killerRole = Actor(inflictor) end
	if killerKind == 1 or killerKind == 2 then Record(2, 0, 0, victim:Nick(), killerKind, killerBase, killerRole, "") end
end)

timer.Create("PB_HudFeed", 0.5, 0, function()
	if not PB.CV.Enabled:GetBool() then return end
	if #Feed == 0 then return end
	local recipients = {}
	for _, ply in ipairs(player.GetHumans()) do
		if ply:GetInfoNum("pb_hud", 1) ~= 0 and ply:GetInfoNum("pb_hud_feed", 0) ~= 0 then recipients[#recipients + 1] = ply end
	end
	if #recipients > 0 then
		net.Start(PB.Net.Feed)
		net.WriteUInt(#Feed, 5)
		for _, feedEntry in ipairs(Feed) do
			net.WriteUInt(feedEntry.VK, 2) net.WriteUInt(feedEntry.VB, MAX_EDICT_BITS) net.WriteUInt(feedEntry.VR, 3)
			net.WriteUInt(feedEntry.KK, 2) net.WriteUInt(feedEntry.KB, MAX_EDICT_BITS) net.WriteUInt(feedEntry.KR, 3)
			net.WriteUInt(feedEntry.N, 5)
			net.WriteString(string.sub(feedEntry.VN or "", 1, 24))
			net.WriteString(string.sub(feedEntry.KN or "", 1, 24))
		end
		net.Send(recipients)
	end
	table.Empty(Feed)
end)
