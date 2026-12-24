-- TW Menu protocol (server side): command handling, menu snapshots, HUD markers, kill feed, notices.
-- Every client command goes through TW.NetCheck (size, rate, cooldown, whitelist, clamps) before it touches the game.
-- Menu traffic is JSON + compressed and sent only for sections that changed; HUD markers are a compact bit-packed
-- message at 1 Hz to players who have the HUD enabled; the kill feed is merged and flushed at 2 Hz.

local V, Units = TW.Vehicles, TW.Units
local NC = TW.NetCheck

--- The chat note every TW message to a player is (cl_hud.lua prints it). Broadcast marks the war's news: a client with
--- the TW HUD off does not print those, so a player who opted out is not sent them; lines for one player always show.
local function StartNote(text, col, broadcast)
	net.Start(TW.Net.Note)
	net.WriteString(string.sub(text, 1, 400))
	net.WriteColor(col or color_white, false)
	net.WriteBool(broadcast)
end

--- A chat line for everyone, or for every editor (AdminOnly).
function TW.Notify(text, col, adminOnly)
	StartNote(text, col, not adminOnly)
	if adminOnly then
		local to = {}
		for _, p in ipairs(player.GetHumans()) do if TW.CanEdit(p) then to[#to + 1] = p end end
		net.Send(to)
	else
		net.Broadcast()
	end
end

function TW.NotifyPlayer(ply, text, col)
	if not IsValid(ply) then return end
	StartNote(text, col, false)
	net.Send(ply)
end

--- The menu's answer to the player who clicked: green, or red when Bad.
local REPLY_OK, REPLY_BAD = Color(130, 230, 140), Color(255, 110, 90)
local function Reply(ply, text, bad) TW.NotifyPlayer(ply, text, bad and REPLY_BAD or REPLY_OK) end
TW.Reply = Reply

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
	for _, base in ipairs(TW.ActiveBases()) do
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
	local nav, tickTime = TW.Nav, TW.TickTime
	local infantry = TW.Infantry
	Section("Live", {
		Nav = { Source = nav.Source, Count = nav.Count, Ready = nav.Ready },
		Layer = TW.Sectors and TW.Sectors.LayerInfo and TW.Sectors.LayerInfo() or nil, -- the territory's layer (sv_sectors.lua)
		Perf = { Avg = tickTime.AvgMs, Peak = tickTime.PeakMs, Queue = #V.Queue }, -- the server's tick time (sv_tick.lua)
		UnitCount = Units.Count(), HasAD2 = AdvDupe2 ~= nil, HasVehicleMod = TW.Providers.Merge("Facts", {}).HasVehicleMod,
		HasSweps = infantry and infantry.HasSweps() or false, SwepsUnused = infantry and infantry.UseBots and infantry.UseBots() or false, NPCs = infantry and infantry.NPCCount() or 0, Squads = infantry and #infantry.All() or 0,
	})

	local bases = {}
	for _, base in ipairs(TW.ActiveBases()) do
		local cfg = base:GetConfig()
		local color = cfg.Color
		cfg.Color = { x = color.x, y = color.y, z = color.z }
		cfg.Ent = base:EntIndex()
		cfg.Points = math.floor(base:GetPoints())
		cfg.Units = base:GetUnitCount()
		cfg.CapNow = base.GetCapNow and base:GetCapNow() or base:GetMaxUnits()
		cfg.RegionsHeld = base:GetRegionsHeld()
		cfg.Hold = TW.Siege and math.floor(TW.Siege.Hold(base) + 0.5) or nil -- a war base's hold, 0 falls (sv_siege.lua)
		cfg.Fallen = base.TW_FallAt ~= nil or nil
		cfg.Hidden = TW.Camp and TW.Camp.Hidden(base) or nil -- the menu names a hidden camp, never where it is (sv_camp.lua)
		cfg.Escalation = base.TW_Escalate and base.TW_Escalate.Level or nil
		cfg.Stats = base.TWState.Stats
		cfg.LastError = base.TWState.LastError and NC.Humanize(base.TWState.LastError) or nil
		local general = base.TWState.General
		cfg.Arsenal = general and TW.Arsenal and TW.Arsenal.Summary and TW.Arsenal.Summary(TW.Arsenal.Book, general.Doctrine) or nil
		bases[#bases + 1] = cfg
	end
	Section("Bases", bases)

	local regionRows = {}
	for _, region in ipairs(TW.Regions and TW.Regions.All() or {}) do
		local owner = region:GetOwnerBase()
		regionRows[#regionRows + 1] = { Id = region.Id, Name = region:GetName(), Contested = region:GetContested(),
			Owner = IsValid(owner) and owner:GetFactionName() or "Neutral" }
	end
	Section("Regions", regionRows)

	if now - Shared.Vehicles >= 2 or not Shared.Sec.Vehicles then
		Shared.Vehicles = now
		local vehicleRows = {}
		for id, entry in pairs(V.Library) do
			if not entry.Designed then -- designs: generals' edits of a listed chassis (sv_arsenal.lua)
				local profile = entry.Profile or {}
				vehicleRows[#vehicleRows + 1] = {
					ID = id, Name = entry.Name, Role = entry.Role, Type = V.Role(entry), RawType = entry.RawType, Mobility = entry.Mobility,
					Pack = entry.PackName, Author = entry.Author, Bundled = entry.Bundled, Description = entry.Description, EnlistedBy = entry.EnlistedBy, Kills = entry.Kills, Losses = entry.Losses,
					Enabled = entry.Enabled, Price = V.Price(entry), Cost = profile.Cost or entry.MetaCost, Profiled = profile.Cost ~= nil,
					Mass = profile.Mass or (entry.WeightT and entry.WeightT * 1000), Caliber = profile.Caliber, PW = profile.PW, Crew = profile.Crew,
					CostOverride = entry.CostOverride, Error = (entry.Error or entry.Unsupported) and NC.Humanize(entry.Error or entry.Unsupported) or nil,
				}
			end
		end
		-- Which factions field each vehicle (their roster rows name it), and the faction list the menu offers.
		local factionRows, fieldedBy = {}, {}
		for _, faction in ipairs(TW.FactionData and TW.FactionData.List or {}) do
			local col = faction.Color or { r = 200, g = 200, b = 200 }
			local rows = {}
			for i, row in ipairs(faction.Roster) do rows[i] = { Provider = row.Provider, Entry = row.Entry, Role = row.Role } end
			factionRows[#factionRows + 1] = { Id = faction.Id, Name = faction.Name, Look = faction.Look, Doctrine = faction.Doctrine,
				Color = { r = col.r, g = col.g, b = col.b }, Roster = rows, Ready = TW.FactionData.Ready(faction) == true, Requires = faction.Requires }
			local ids = TW.Providers and TW.Providers.Roster(faction) or {}
			for id in pairs(ids) do fieldedBy[id] = fieldedBy[id] and (fieldedBy[id] .. ", " .. faction.Name) or faction.Name end
		end
		for _, vehicleRow in ipairs(vehicleRows) do vehicleRow.Factions = fieldedBy[vehicleRow.ID] end
		table.SortByMember(vehicleRows, "Name", true)
		Section("Vehicles", vehicleRows)
		Section("Factions", factionRows)
	end
end

local Subs = {}   -- [player] = { Until, Sent = { section = crc } }

local function SendRaw(ply, json)
	local data = util.Compress(json)
	if not data or #data > 60000 then return end
	net.Start(TW.Net.State)
	net.WriteString("state")
	net.WriteUInt(#data, 32)
	net.WriteData(data, #data)
	net.Send(ply)
end

local function SendTable(ply, kind, tbl)
	local data = util.Compress(util.TableToJSON(tbl))
	if not data or #data > 60000 then return end
	net.Start(TW.Net.State)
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

	local edit = TW.CanEdit(ply)
	local mineJson = util.TableToJSON({ CanEdit = edit, MyFaction = ply.TW_FactionID or "", Problems = TW.War.Problems(edit) })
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

timer.Create("TW_MenuSnapshots", 1, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local now = CurTime()
	for ply, sub in pairs(Subs) do
		if not IsValid(ply) or now > sub.Until then Subs[ply] = nil
		else SendState(ply) end
	end
end)

-- Commands ---------------------------------------------------------------------------------------

local function FindBase(args) return NC.Str(args.id, 40) and TW.FindBaseByID(args.id) or nil end

local Commands = {}

Commands.sub = function(ply, args)
	if args.on == true then
		local subscription = Subs[ply]
		if subscription then subscription.Until = CurTime() + 5 else SendState(ply) end
	else
		Subs[ply] = nil
	end
end

Commands.base_goto = function(ply, args)
	local base = FindBase(args)
	if not (base and ply:Alive()) then return end
	if TW.Camp and not TW.Camp.Known(base, TW.PlayerBase(ply)) then return Reply(ply, "Nobody knows where that camp is yet. Find it.", true) end
	ply:SetPos(base:GetPos() + base:GetForward() * 160 + Vector(0, 0, 16))
end

Commands.base_join = function(ply, args)
	local base
	if args.id == "auto" then base = TW.War.WeakestBase() else base = FindBase(args) end
	if args.id ~= "" and not base then return Reply(ply, "That side no longer exists.", true) end
	ply.TW_FactionID = base and base:GetPersistID() or nil
	Reply(ply, base and ("You now fight for " .. base:GetFactionName() .. ". Its units will not shoot you.") or "You left your side.")
end

Commands.war_end = function(ply) TW.War.End(ply) end

Commands.preset = function(ply, args) TW.Presets.Start(ply, NC.Str(args.id, 24)) end

Commands.fix = function(ply, args) TW.War.RunFix(ply, NC.Str(args.id, 32)) end

Commands.nav_rebuild = function(ply)
	TW.Nav.Build(true)
	Reply(ply, "Rebuilding the driving map...")
end

--- Which ground the territory lies on: mode "here" pins it to the height the player stands at, anything else returns it to
--- the surface. The cells are laid again a second later (sv_sectors.lua), so held ground restarts.
Commands.layer = function(ply, args)
	if args.mode == "here" then
		local z = math.Clamp(math.floor(ply:GetPos().z), -65536, 65536)
		RunConsoleCommand("tw_territory_layer_z", tostring(z))
		RunConsoleCommand("tw_territory_layer", "1")
		Reply(ply, "The territory is being laid again on the ground at your height (" .. z .. ").")
	else
		RunConsoleCommand("tw_territory_layer", "0")
		Reply(ply, "The territory is being laid again on the surface.")
	end
end

Commands.cvar = function(ply, args)
	local name = NC.Str(args.name, 40)
	local convar = name and TW.Convars[name]
	if not convar then return end
	if not TW.Allowed(ply, NC.CvarTier(name)) then return Reply(ply, "Only admins can change that setting.", true) end
	local val = NC.CvarValue(name, convar, args.value)
	if val == nil then return Reply(ply, "That value is not allowed for this setting.", true) end
	RunConsoleCommand("tw_" .. name, val)
end

Commands.save = function(ply)
	if TW.Persist.Save() == false then return Reply(ply, "The saved TW layout is still loading; it is saved right after.") end
	Reply(ply, "Saved TW layout for " .. game.GetMap())
end

local CmdGate = NC.NewGate(12, 30)
local Warned = {}

net.Receive(TW.Net.Cmd, function(len, ply)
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
	if not spec.Public and not TW.Allowed(ply, spec.Tier or "edit") then return Reply(ply, "Only admins can change that. You can still join a side from the menu.", true) end

	local size = net.ReadUInt(16)
	if size == 0 or size > NC.MaxCmdBytes or size * 8 > len then return end
	local json = util.Decompress(net.ReadData(size), NC.MaxJsonBytes)
	if not json or #json > NC.MaxJsonBytes then return end
	local args = util.JSONToTable(json)
	if type(args) ~= "table" or not NC.Bounded(args, 4, 400, 512) then return end

	local done, err = pcall(handler, ply, args)
	if not done then
		ErrorNoHaltWithStack("[TW] command " .. cmd .. ": " .. tostring(err) .. "\n")
		Reply(ply, "That did not work. The server console has the details.", true)
	end
	if not spec.Public and IsValid(ply) then SendState(ply) end
end)

hook.Add("PlayerDisconnected", "TW_Net", function(ply) Subs[ply] = nil CmdGate:Forget(ply) Warned[ply] = nil end)

-- Vehicle types by number (the wire and the archives name a type by it).
TW.TypeIndex = {}
for typeIdx, typeName in ipairs(TW.TypeOrder) do TW.TypeIndex[typeName] = typeIdx end

-- Kill feed names ------------------------------------------------------------------------------------

-- A reload drops the screen HUD's streams an earlier copy of this file ran.
timer.Remove("TW_HudUnits")
timer.Remove("TW_HudFeed")
for _, event in ipairs({ "TW_UnitDied", "TW_NPCKilled", "PlayerDeath" }) do hook.Remove(event, "TW_Feed") end

-- The game's own kill feed names a killer by its class (a gun part shows as "#<class>"): a TW vehicle or soldier that kills a map NPC is named
-- instead ("Combine flak tank", "Rebels infantry"). Only the name lookup is wrapped, once; every other entity keeps the
-- gamemode's answer, and no kill hook is stopped.
function TW.FeedName(ent)
	if not IsValid(ent) then return nil end
	local memory = TW.Memory
	local function With(base, name) return memory and memory.WithSide and memory.WithSide(base:GetFactionName(), name) or (base:GetFactionName() .. " " .. name) end
	local unit = ent.TW_Unit
	if unit and IsValid(unit.Base) then return With(unit.Base, unit.Entry and unit.Entry.Name or TW.L("feed.vehicle", "vehicle")) end
	local squad = ent.TW_Squad or (ent.TW_ATM and ent.TW_ATM.Squad)
	if squad and IsValid(squad.Base) then return With(squad.Base, TW.L("memory.foe_infantry", "infantry")) end
end
local function WrapFeedNames()
	local gm = GAMEMODE
	if not (gm and gm.GetDeathNoticeEntityName) or gm.TW_FeedWrapped then return end
	local original = gm.GetDeathNoticeEntityName
	gm.TW_FeedWrapped = true
	gm.GetDeathNoticeEntityName = function(self, ent)
		local name = TW.FeedName(ent)
		if name then return name end
		return original(self, ent)
	end
end
hook.Add("PostGamemodeLoaded", "TW_FeedNames", WrapFeedNames)
WrapFeedNames() -- a Lua refresh, after the gamemode loaded
