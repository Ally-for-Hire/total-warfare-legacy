-- Live play reports for the owner's own game (dev/tools/live.py, dev/docs/LIVE.md). With tw_live 1 the server writes
-- data/tw_live/report.json every REPORT_EVERY s: Lua errors (TW and other addons), tick health, units and their
-- trouble, team kills, paste and prop-protection counters, and why each human's own seats can or cannot be entered.
-- `tw_live_report` writes one now; `tw_live_report seats` also asks every CanPlayerEnterVehicle hook by name which
-- one refuses the player's own seats (explicit only: some hooks show the player a warning when asked).

TW = TW or {}
TW.Live = TW.Live or {}
local Live = TW.Live
Live.Errors = Live.Errors or {}
local LiveCvar = CreateConVar("tw_live", "0", FCVAR_ARCHIVE, "1 = write data/tw_live/report.json every 10 s for dev/tools/live.py.", 0, 1)
local REPORT_EVERY, MAX_ERRORS, MAX_SEATS = 10, 40, 8 -- 10 s windows: a 60 s mean hid the bursts a player feels
local SysTime, max, floor = SysTime, math.max, math.floor

local function Reset() Live.Ticks, Live.TickSum, Live.TickMax, Live.Over50, Live.Over100, Live.TeamKills, Live.Since = 0, 0, 0, 0, 0, 0, CurTime() end
if not Live.Since then Reset() end

-- Server frame health between reports (wall time between ticks: what the player feels as lag).
local LastTickAt
hook.Add("Tick", "TW_LiveTick", function()
	if not LiveCvar:GetBool() then LastTickAt = nil return end
	local now = SysTime()
	if LastTickAt then
		local ms = (now - LastTickAt) * 1000
		Live.Ticks, Live.TickSum, Live.TickMax = Live.Ticks + 1, Live.TickSum + ms, max(Live.TickMax, ms)
		if ms > 50 then Live.Over50 = Live.Over50 + 1 end
		if ms > 100 then Live.Over100 = Live.Over100 + 1 end
	end
	LastTickAt = now
end)

-- Lua errors, deduplicated by their first line; TW's own are flagged.
hook.Add("OnLuaError", "TW_Live", function(err, realm, stack, name)
	if not LiveCvar:GetBool() then return end
	local text = tostring(err)
	local key = text:sub(1, 140)
	local entry = Live.Errors[key]
	if not entry then
		if table.Count(Live.Errors) >= MAX_ERRORS then return end
		local topFile = type(stack) == "table" and type(stack[1]) == "table" and (stack[1].File or stack[1].short_src) or ""
		local lowerText = string.lower(text .. " " .. tostring(topFile) .. " " .. tostring(name))
		entry = { Text = text:sub(1, 300), Addon = tostring(name or ""), Realm = tostring(realm or ""), N = 0, TW = lowerText:find("pb_npc_bases", 1, true) ~= nil or lowerText:find("lua/tw/", 1, true) ~= nil, First = floor(CurTime()) }
		Live.Errors[key] = entry
	end
	entry.N, entry.Last = entry.N + 1, floor(CurTime())
end)

-- Team kills: a soldier or vehicle killed by its own side.
local function SideOf(ent)
	if not IsValid(ent) then return end
	if ent.TW_Squad then return ent.TW_Squad.Base end
	if ent.TW_Unit then return ent.TW_Unit.Base end
	if ent.TW_ATM then return ent.TW_ATM.Squad and ent.TW_ATM.Squad.Base end
end
hook.Remove("OnNPCKilled", "TW_LiveTK")
-- The last few team kills with who did it (report.json TeamKillLog), so a burst names its cause.
Live.TKLog = Live.TKLog or {}
local TK_LOG = 12
local function LogTK(row)
	table.insert(Live.TKLog, 1, row)
	Live.TKLog[TK_LOG + 1] = nil
end
local function Who(ent)
	if not IsValid(ent) then return "none" end
	return ent:GetClass() .. (ent.TWArch and ("/" .. tostring(ent.TWArch)) or ent.TWWeapon and ("/" .. tostring(ent.TWWeapon)) or "")
end
-- A vehicle part that killed: which unit, which of its guns, and whether the victim stood short of the gun's aim point
-- (in the line of fire) or past it (an overshoot).
local function GunNote(inf, victim)
	local unit = IsValid(inf) and inf.TW_Unit
	if not unit then return end
	local role = inf == unit.Gun1 and "main" or inf == unit.Gun2 and "mg" or inf == unit.Gun3 and "missile" or "part"
	local note = { Gun = tostring(unit.Name) .. " " .. role .. " " .. tostring(inf.Caliber or "?") }
	if unit.AimPoint then
		local from = inf:GetPos()
		local toAim, toVictim = from:Distance(unit.AimPoint), from:Distance(victim:GetPos())
		note.Beyond = toVictim > toAim + 100
		note.FromAim = floor(victim:GetPos():Distance(unit.AimPoint))
	end
	return note
end
hook.Add("TW_NPCKilled", "TW_LiveTK", function(npc, attacker, inflictor)
	if not (LiveCvar:GetBool() and npc.TW_Squad) then return end
	local side = SideOf(attacker) or SideOf(inflictor)
	if side and not TW.BasesHostile(side, npc.TW_Squad.Base) then
		Live.TeamKills = Live.TeamKills + 1
		local from = IsValid(attacker) and attacker or IsValid(inflictor) and inflictor or nil
		local row = { T = floor(CurTime()), Victim = Who(npc), VictimSide = npc.TW_Squad.Base:GetFactionName(), Attacker = Who(attacker),
			Inflictor = Who(inflictor), AttackerSide = IsValid(side) and side:GetFactionName() or "?", SameBase = side == npc.TW_Squad.Base,
			Dist = from and floor(from:GetPos():Distance(npc:GetPos())) or -1 }
		if attacker == npc then row.Attacker = "self" end -- the engine credits a victim with damage that named no attacker
		local note = GunNote(inflictor, npc)
		if note then row.Gun, row.Beyond, row.FromAim = note.Gun, note.Beyond, note.FromAim end
		LogTK(row)
	end
end)
-- Damage a TW soldier is credited with dealing itself (the "self" team-kill rows): type, amount, where, whether it rode.
-- The last SELF_HIT_KEEP go into the report (SelfHits).
Live.SelfHits = Live.SelfHits or {}
local SELF_HIT_KEEP = 12
hook.Add("EntityTakeDamage", "TW_LiveSelfHit", function(target, dmg)
	if not (LiveCvar:GetBool() and target.TW_Squad and dmg:GetAttacker() == target) then return end
	local at = dmg:GetDamagePosition()
	table.insert(Live.SelfHits, 1, { T = floor(CurTime()), Type = dmg:GetDamageType(), Amount = floor(dmg:GetDamage()), Health = target:Health(),
		Inflictor = Who(dmg:GetInflictor()), Riding = target.TW_Ride and true or false, Parent = Who(target:GetParent()),
		FromSelf = at and floor(at:Distance(target:GetPos())) or -1, Weapon = target.TWWeapon })
	Live.SelfHits[SELF_HIT_KEEP + 1] = nil
end)
hook.Add("TW_UnitDied", "TW_LiveTK", function(unit, killer)
	if LiveCvar:GetBool() and killer and killer ~= unit and not TW.BasesHostile(killer.Base, unit.Base) then
		Live.TeamKills = Live.TeamKills + 1
		LogTK({ T = floor(CurTime()), Victim = "unit " .. tostring(unit.Name), VictimSide = IsValid(unit.Base) and unit.Base:GetFactionName() or "?",
			Attacker = "unit " .. tostring(killer.Name), AttackerSide = IsValid(killer.Base) and killer.Base:GetFactionName() or "?", SameBase = killer.Base == unit.Base })
	end
end)

--- Why a player's own seat would refuse them, without asking hooks (no side effects): ACF crew and legality state.
local function SeatState(ply, seat)
	local state = { Class = seat:GetClass(), Model = seat:GetModel(), TW = seat.TW_Unit ~= nil }
	local contraption = seat.CFW_GetContraption and seat:CFW_GetContraption()
	if contraption then
		state.AllCrewKilled = contraption.ACF_AllCrewKilled or false
		local crews, unlinked = 0, 0
		for ent in pairs(contraption.ents or {}) do
			if IsValid(ent) and ent:GetClass() == "acf_crew" then
				crews = crews + 1
				if not next(ent.Targets or {}) then unlinked = unlinked + 1 end
			end
		end
		state.Crews, state.UnlinkedCrews = crews, unlinked
	end
	state.SeatRestricted = seat:GetTable().ACF_Restricted or false
	if seat.ACF then state.LegalSeat = seat.ACF.LegalSeat end
	return state
end

--- Asks each CanPlayerEnterVehicle hook on its own which one refuses (explicit command only: hooks may notify).
local function AskHooks(ply, seat)
	local out = {}
	for name, fn in pairs(hook.GetTable().CanPlayerEnterVehicle or {}) do
		local ok, verdict = pcall(fn, ply, seat, 0)
		if not ok then out[tostring(name)] = "error: " .. tostring(verdict):sub(1, 120)
		elseif verdict == false then out[tostring(name)] = "REFUSES" end
	end
	local ok, gmVerdict = pcall(function() return GAMEMODE.CanPlayerEnterVehicle and GAMEMODE:CanPlayerEnterVehicle(ply, seat, 0) end)
	out["(gamemode)"] = ok and tostring(gmVerdict) or "error"
	return out
end

function Live.Build(withHooks)
	local tickTime = TW.TickTime or {}
	local function PatchState() -- patch registry: entry name -> true while our replacement is in its slot, else why not
		local states = {}
		for _, patchName in ipairs(TW.Patches and TW.Patches.Order or {}) do
			states[patchName] = TW.Patches.Installed(patchName) or TW.Patches.ByName[patchName].Why or false
		end
		return states
	end
	local report = {
		Map = game.GetMap(), Time = floor(CurTime()), Window = floor(CurTime() - Live.Since),
		Tick = { N = Live.Ticks, AvgMs = Live.Ticks > 0 and Live.TickSum / Live.Ticks or 0, MaxMs = Live.TickMax, Over50 = Live.Over50, Over100 = Live.Over100 },
		TW = { TickAvgMs = tickTime.AvgMs, TickPeakMs = tickTime.PeakMs, HeapKB = floor(collectgarbage("count")), },
		TeamKills = Live.TeamKills, TeamKillLog = Live.TKLog, SelfHits = Live.SelfHits, Errors = {}, Units = {}, Players = {},
		Counters = {
			Recycled = TW.Units and TW.Units.Recycled or 0, GaveUp = TW.Units and TW.Units.GaveUp or 0,
			TurnChanges = TW.Units and TW.Units.TurnChanges or 0, ThrottleChanges = TW.Units and TW.Units.ThrottleChanges or 0, WallReplans = TW.Units and TW.Units.WallReplans or 0, Rearmed = TW.Units and TW.Units.Rearmed or 0, RearmedForward = TW.Units and TW.Units.RearmedForward or 0, Resupplied = TW.Resupply and TW.Resupply.Served or 0,
			Tales = TW.Tales and TW.Tales.Count or {}, Meets = TW.Attention and TW.Attention.Meets or 0,
			Caps = { Gov = TW.Gov and { Scale = TW.Gov.Scale, WarScale = TW.Gov.WarScale and TW.Gov.WarScale(), Max = TW.Gov.MaxNPCs and TW.Gov.MaxNPCs(), Squads = TW.Gov.SquadsPerBase and TW.Gov.SquadsPerBase() } or nil,
				Rules = TW.Rules and TW.Rules.Now and { Cap = TW.Rules.Now.Cap, Ceiling = TW.Rules.Now.Ceiling, Budget = TW.Rules.Now.Budget } or nil,
				NPCCap = TW.Infantry and TW.Infantry.NPCCap and TW.Infantry.NPCCap() or nil,
				Warmup = TW.JobRunning and TW.JobRunning("inf_warmup") or false, NPCCount = TW.Infantry and TW.Infantry.NPCCount and TW.Infantry.NPCCount() or nil,
				Bases = (function() local out = {} for _, b in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do local st = b.TWState or {}
					out[#out + 1] = { Name = b:GetFactionName(), Points = b:GetPoints(), NextSquad = st.NextSquad, Now = CurTime(), Backoff = st.BackoffUntil, RifleCap = TW.Infantry.RifleCap(b), Squads = #TW.Infantry.ForBase(b) } end return out end)() },
			Flow = TW.Flow and { Phase = TW.Flow.Phase, Pull = TW.Flow.Strength, Changes = TW.Flow.Changes, Nudges = TW.Flow.Nudges } or nil,
			BanterSaid = TW.Banter and TW.Banter.Said or 0, SeatSkipped = TW.ACFGuards and TW.ACFGuards.SeatSkipped or 0, SeatGuard = TW.ACFGuards and ACF and ACF.GenerateLuaSeat == TW.ACFGuards.SeatGuarded or false,
			Stalls = TW.Units and TW.Units.StallWhy or {}, Deaths = TW.Units and TW.Units.DeathWhy or {}, WaterEscapes = TW.Units and TW.Units.WaterEscapes or 0, Drowned = TW.Units and TW.Units.Drowned or 0,
			NavStrictMiss = TW.Nav and TW.Nav.Stats and TW.Nav.Stats.StrictMiss or 0,
			OffGraphMoved = TW.Infantry and TW.Infantry.OffGraphMoved or 0, Unvoided = TW.Infantry and TW.Infantry.Unvoided or 0, UnvoidLog = TW.Infantry and TW.Infantry.UnvoidLog or nil,
			Patches = PatchState(),
			PPRejected = TW.ACFGuards and TW.ACFGuards.CPPISwallowed or 0, PPWorld = TW.ACFGuards and TW.ACFGuards.CPPIWorld or 0,
			NPCs = TW.Infantry and TW.Infantry.NPCCount and TW.Infantry.NPCCount() or 0,
			InfantryEngine = TW.CV.InfantryEngine and TW.CV.InfantryEngine:GetInt() or 0, Soldiers = #ents.FindByClass("tw_soldier"),
			SoldiersFaked = (function() local count = 0 for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do if soldier.WalkD then count = count + 1 end end return count end)(),
			SoldiersUnseen = (function() local count = 0 for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do if soldier.TW_Far then count = count + 1 end end return count end)(),
			-- Soak gate (PLAN Phase 7): whole-server entity and hook counts and TW's own task count stay flat over hours.
			Anim = TW.LiveAnim and TW.LiveAnim.Last or nil, -- broken animation a human could see (sv_live_anim.lua)
			Ents = #ents.GetAll(), TWJobs = table.Count(TW.Jobs or {}),
			Hooks = (function() local count = 0 for _, hookTable in pairs(hook.GetTable()) do count = count + table.Count(hookTable) end return count end)(),
		},
		Paste = TW.Vehicles and TW.Vehicles.PasteStats and { Count = TW.Vehicles.PasteStats.Count, MaxMs = TW.Vehicles.PasteStats.MaxMs, Fallbacks = TW.Vehicles.PasteStats.Fallbacks,
			Last = TW.Paste and TW.Paste.Last, Worst = TW.Paste and TW.Paste.Stats, Spikes = TW.Paste and TW.Paste.Spikes } or nil,
	}
	report.GiveUps = TW.Units and TW.Units.GiveUps or {}
	report.Recycles = TW.Units and TW.Units.Recycles or {}
	report.Rescue = TW.Units and { Rescued = TW.Units.Rescued or 0, Righted = TW.Units.Righted or 0, Relocations = TW.Units.Relocations or 0 } or nil
	report.Brain = TW.Brain and { Stats = TW.Brain.Stats, Last = { unpack(TW.Brain.Log or {}, 1, 10) } } or nil
	report.Nav = { Source = TW.Nav.Source, Nodes = TW.Nav.Count, Stats = TW.Nav.Stats, Lanes = TW.VNav and TW.VNav.Ready or false, LaneStats = TW.VNav and TW.VNav.Stats }
	-- The war at a glance, for following a whole match from the report: each side's zones, supply, vehicles and
	-- soldiers, plus the round clock (sv_campaign.lua RoundTick: who holds the map and for how long).
	local war = { Sides = {}, Zones = 0, Neutral = 0 }
	local sideOf = {}
	for _, base in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		local side = { Name = base:GetFactionName(), Supply = floor(base:GetPoints()), Zones = 0, Vehicles = 0, Soldiers = 0 }
		sideOf[base] = side
		war.Sides[#war.Sides + 1] = side
	end
	for _, zone in ipairs(TW.Regions and TW.Regions.All() or {}) do
		war.Zones = war.Zones + 1
		local side = sideOf[zone:GetOwnerBase()]
		if side then side.Zones = side.Zones + 1 else war.Neutral = war.Neutral + 1 end
	end
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		local side = unit.Alive and sideOf[unit.Base]
		if side then side.Vehicles = side.Vehicles + 1 end
	end
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		local side = soldier.TW_Squad and sideOf[soldier.TW_Squad.Base]
		if side then side.Soldiers = side.Soldiers + 1 end
	end
	local round = TW.Campaign and TW.Campaign.Round or {}
	war.Round = { Holder = IsValid(round.Dom) and round.Dom:GetFactionName() or nil, HoldS = round.Hold and floor(round.Hold) or 0,
		Over = round.Over == true, Day = TW.Campaign and TW.Campaign.Roster and TW.Campaign.Roster.Day or nil }
	report.War = war
	local settings = {} -- every TW server setting that differs from its default, as the server runs it now
	for name, convar in pairs(TW.Convars) do
		local info = TW.CVInfo[name]
		if info and convar:GetString() ~= tostring(info.Default) and tonumber(convar:GetString()) ~= tonumber(info.Default) then settings[name] = convar:GetString() end
	end
	report.Settings = settings
	for _, errEntry in pairs(Live.Errors) do report.Errors[#report.Errors + 1] = errEntry end
	table.sort(report.Errors, function(first, second) return first.N > second.N end)
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		if unit.Alive then
			report.Units[#report.Units + 1] = { Name = unit.Entry and unit.Entry.Name, Base = IsValid(unit.Base) and unit.Base:GetFactionName() or "?", Why = unit.Why,
				Stuck = unit.StuckTotal, FF = unit.FFHeld, Hold = unit.InHold or false, Casemate = unit.Casemate }
		end
	end
	report.Focused = true
	for _, ply in ipairs(player.GetHumans()) do if ply:GetInfoNum("tw_live_focus", 1) == 0 then report.Focused = false end end
	for _, ply in ipairs(player.GetHumans()) do
		local humanInfo = { Name = ply:Nick(), InVehicle = ply:InVehicle(), Seats = {} }
		for _, ent in ipairs(ents.GetAll()) do
			if #humanInfo.Seats >= MAX_SEATS then break end
			if ent:IsVehicle() and ent.CPPIGetOwner and ent:CPPIGetOwner() == ply then
				local seatState = SeatState(ply, ent)
				if withHooks then seatState.Hooks = AskHooks(ply, ent) end
				humanInfo.Seats[#humanInfo.Seats + 1] = seatState
			end
		end
		-- Why the sides do or do not count this player as an enemy (TW.PlayerHostileTo's gates, in order)
		local side = TW.PlayerBase(ply)
		humanInfo.Alive, humanInfo.Ignored, humanInfo.Side = ply:Alive(), TW.IgnoresPlayer(ply), IsValid(side) and side:GetFactionName() or nil
		local ignoreCV = GetConVar("ai_ignoreplayers")
		humanInfo.IgnoredBy = humanInfo.Ignored and ((ignoreCV and ignoreCV:GetBool()) and "ai_ignoreplayers"
			or ply:GetObserverMode() ~= OBS_MODE_NONE and "observer"
			or ply:IsFlagSet(FL_NOTARGET) and "notarget" or "tw_player_friend") or nil
		humanInfo.Hunt = TW.CV.HuntPlayers and TW.CV.HuntPlayers:GetBool() or false
		humanInfo.Hostile = {} -- seconds each side stays hostile to this player
		for _, base in ipairs(TW.ActiveBases()) do
			local left = TW.AggroLeft(ply, base)
			if left > 0 or TW.PlayerHostileTo(ply, base) then humanInfo.Hostile[base:GetFactionName()] = math.ceil(left) end
		end
		local veh = ply:InVehicle() and ply:GetVehicle()
		if IsValid(veh) and veh.CFW_GetContraption then -- hits count against the player only from guns in the seat's contraption
			local ok, con = pcall(veh.CFW_GetContraption, veh)
			local guns = 0
			if ok and con and con.ents then for ent in pairs(con.ents) do if IsValid(ent) and ent:GetClass() == "acf_gun" then guns = guns + 1 end end end
			humanInfo.SeatHasGuns = guns
		end
		report.Players[#report.Players + 1] = humanInfo
	end
	return report
end

function Live.Write(withHooks)
	file.CreateDir("tw_live")
	file.Write("tw_live/report.json", util.TableToJSON(Live.Build(withHooks), true))
	Reset()
end

timer.Create("TW_LiveReport", REPORT_EVERY, 0, function() if LiveCvar:GetBool() then Live.Write(false) end end)

--- Every seat and crew entity with its prop-protection owner (who owns what decides links, armour and entry).
local function Owners()
	local out = {}
	for _, ent in ipairs(ents.GetAll()) do
		if ent:IsVehicle() or ent:GetClass() == "acf_crew" then
			local owner = ent.CPPIGetOwner and ent:CPPIGetOwner()
			local nadmodProp = NADMOD and NADMOD.Props and NADMOD.Props[ent:EntIndex()]
			out[#out + 1] = { Ent = tostring(ent), Owner = tostring(owner), Nadmod = nadmodProp and tostring(nadmodProp.Name) or "none", TW = ent.TW_Unit ~= nil,
				Links = ent:GetClass() == "acf_crew" and table.Count(ent.Targets or {}) or nil, Spawner = tostring(ent.TW_LiveSpawner) }
			if #out >= 60 then break end
		end
	end
	return out
end

-- Lag profile: times every per-tick hook of every addon by name for Seconds, plus an entity census (by class, and
-- awake physics objects: what the physics solver is actually simulating) and the engine's own server frame time.
local PROF_EVENTS = { "Think", "Tick", "PlayerTick", "SetupMove", "Move", "FinishMove", "PlayerPostThink", "ShouldCollide",
	"EntityTakeDamage", "OnEntityCreated", "PlayerThink", "PhysicsCollide", "Tick" }
local function FrameMs() if engine.ServerFrameTime then local avgSec, stdSec = engine.ServerFrameTime() return avgSec * 1000, (stdSec or 0) * 1000 end return -1, -1 end
--- Puts wrapped hooks back: only those still in the hook table (an owner that removed its hook meanwhile, such as a
--- removed entity's per-entity hook, keeps it removed; putting it back left a hook calling a dead entity every tick).
local function RestoreHooks(saved)
	local all = hook.GetTable()
	for _, savedHook in ipairs(saved) do
		local event = all[savedHook[1]]
		local now = event and event[savedHook[2]]
		if now ~= nil and (savedHook[4] == nil or now == savedHook[4]) then hook.Add(savedHook[1], savedHook[2], savedHook[3]) end
	end
end

--- Notes for every hook in Saved the function the table holds now (the wrapper just added): RestoreHooks puts the
--- original back only over that wrapper. A hook named after an entity index (ACF crews' GForceCalculation<index>) can
--- be removed with its entity and added again by a new entity that took the index; the old function put back over it
--- called a removed crew every tick.
local function MarkWrappers(saved)
	local all = hook.GetTable()
	for _, savedHook in ipairs(saved) do
		if savedHook[4] == nil then
			local event = all[savedHook[1]]
			savedHook[4] = event and event[savedHook[2]]
		end
	end
end
function Live.Profile(seconds, done)
	RestoreHooks(Live.ProfSaved or {}) -- a run that died left its wrappers
	local saved, cost, calls = {}, {}, {}
	Live.ProfSaved = saved
	local seen = {}
	for _, eventName in ipairs(PROF_EVENTS) do
		if not seen[eventName] then
			seen[eventName] = true
			for name, fn in pairs(table.Copy(hook.GetTable()[eventName] or {})) do
				-- Only hooks named by a string: a hook keyed by an object (an entity) is called with that object as self,
				-- and re-adding a wrapper under such a key broke ACF crew live (every crew Think errored until a map
				-- reload, with DLib's hook library). Object-keyed hooks are left alone and not profiled.
				if isfunction(fn) and isstring(name) and name ~= "TW_LiveTick" then
					local key = eventName .. " / " .. tostring(name)
					saved[#saved + 1] = { eventName, name, fn }
					hook.Add(eventName, name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local callStart = SysTime()
						local a, b, c, d, e, f = fn(...)
						cost[key], calls[key] = (cost[key] or 0) + (SysTime() - callStart), (calls[key] or 0) + 1
						return a, b, c, d, e, f
					end)
				end
			end
		end
	end
	MarkWrappers(saved)
	local frameMsBefore = FrameMs()
	local windowStart, ticks = SysTime(), 0
	hook.Add("Tick", "TW_LiveProfTicks", function() ticks = ticks + 1 end)
	timer.Simple(seconds, function()
		RestoreHooks(saved)
		Live.ProfSaved = nil
		hook.Remove("Tick", "TW_LiveProfTicks")
		local wall = SysTime() - windowStart
		local hooks = {}
		for hookKey, totalSec in pairs(cost) do hooks[#hooks + 1] = { Hook = hookKey, MsPerSec = totalSec * 1000 / seconds, Calls = calls[hookKey] } end
		table.sort(hooks, function(first, second) return first.MsPerSec > second.MsPerSec end)
		local hookSum = 0
		for _, hookRow in ipairs(hooks) do hookSum = hookSum + hookRow.MsPerSec end
		while #hooks > 25 do table.remove(hooks) end
		local classes, awake, awakeBy, total = {}, 0, {}, 0
		for _, ent in ipairs(ents.GetAll()) do
			total = total + 1
			local className = ent:GetClass()
			classes[className] = (classes[className] or 0) + 1
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) and phys:IsMotionEnabled() and not phys:IsAsleep() then
				awake = awake + 1
				awakeBy[className] = (awakeBy[className] or 0) + 1
			end
		end
		local function Top(counts, limit)
			local sortedRows = {}
			for countKey, countValue in pairs(counts) do sortedRows[#sortedRows + 1] = { countKey, countValue } end
			table.sort(sortedRows, function(first, second) return first[2] > second[2] end)
			while #sortedRows > limit do table.remove(sortedRows) end
			return sortedRows
		end
		local frameMsAfter, frameStdAfter = FrameMs()
		done({ Seconds = seconds, Hooks = hooks, Entities = total, Classes = Top(classes, 20), Awake = awake, AwakeBy = Top(awakeBy, 15),
			ServerFrameMs = frameMsAfter, ServerFrameStdMs = frameStdAfter, ServerFrameMsBefore = frameMsBefore, TicksPerSec = ticks / wall, TickRate = 1 / engine.TickInterval(),
			HooksMsPerSec = hookSum,
			NPCs = #ents.FindByClass("npc_*"), Ragdolls = #ents.FindByClass("prop_ragdoll") })
	end)
end

-- Who spawned what (sandbox's own record, independent of prop protection).
hook.Add("PlayerSpawnedVehicle", "TW_LiveSpawner", function(ply, vehicle) vehicle.TW_LiveSpawner = ply end)

-- Probes (tw_live_report <name> [args]): each writes its own data/tw_live/<name>.json or console lines. Read-only unless
-- its note says otherwise.
local Probes = {}
Live.Probes = Probes

Probes.prof = function(ply, args)
	MsgN("[TW-live] profiling 5 s ...")
	Live.Profile(5, function(profile)
		file.CreateDir("tw_live")
		file.Write("tw_live/prof.json", util.TableToJSON(profile, true))
		MsgN("[TW-live] profile written: data/tw_live/prof.json")
	end)
end

-- slowticks [seconds]: what the slow ticks spent their time on. For the window (default 60 s) every string-named hook
-- of PROF_EVENTS is timed per tick; each tick over SLOW_TICK_MS keeps its length, the hooks' total in it and its five
-- costliest hooks, plus TW job slices that ran long in the window (TW.JobSlow). A slow tick whose hooks add up to little
-- spent its time outside Lua hooks (entity thinks, NextBots, physics, the engine). -> data/tw_live/slowticks.json
local SLOW_TICK_MS = 100
-- unstale: removes per-entity Tick hooks ACF crews add (GForceCalculation<index>) whose entity is gone or no longer
-- a crew; a hook put back for a removed crew errors every tick. -> data/tw_live/unstale.json
-- Client checks through SendLua, for a client whose console cannot be read: `clcheck` includes cl_live.lua again in
-- pcall and says whether that failed and whether its commands exist (tw_live/clcheck.json); `clprof` runs the client
-- profiler in pcall (tw_live/clrun.json, then tw_live/cl_prof.json after 5 s). Fixed snippets: SendLua caps a chunk
-- at 254 bytes.
local CL_CHECK = [[local a,b=pcall(include,"tw/dev/cl_live.lua") local t=concommand.GetTable() file.Write("tw_live/clcheck.json",util.TableToJSON({Include=a,Err=tostring(b),Fps=t.tw_live_cl_fps~=nil,Prof=t.tw_live_cl_prof~=nil}))]]
local CL_PROF = [[local f=concommand.GetTable().tw_live_cl_prof local a,b=pcall(f or error,"no tw_live_cl_prof") file.Write("tw_live/clrun.json",util.TableToJSON({Ok=a,Err=tostring(b)}))]]
Probes.clcheck = function() for _, human in ipairs(player.GetHumans()) do human:SendLua(CL_CHECK) end end
-- `clclassab`: the client's hide-by-class frame A/B over the classes that fill a war scene (tw_live/cl_classab.json).
local CL_CLASSAB = [[local f=concommand.GetTable().tw_live_cl_classab f(nil,nil,{"1","tw_soldier","primitive_shape","prop_physics","sent_prop2mesh","base_anim","acf_gun","env_sprite","prop_dynamic"})]]
Probes.clclassab = function() for _, human in ipairs(player.GetHumans()) do human:SendLua(CL_CLASSAB) end end
Probes.clprof = function() for _, human in ipairs(player.GetHumans()) do human:SendLua(CL_PROF) end end
-- `cltracks`: each track entity as the client has it: [index, data arrived, suspension mode, draw mode set, dormant] (tw_live/cltt.txt).
local CL_TRACKS = [[local t={}for _,e in ipairs(ents.FindByClass("sent_tanktracks_auto"))do local v=(e.netvar or{}).values t[#t+1]={e:EntIndex(),v~=nil,v and v.suspensionType,e.tanktracktool_mode~=nil,e:IsDormant()}end file.Write("tw_live/cltt.txt",util.TableToJSON(t))]]
Probes.cltracks = function() for _, human in ipairs(player.GetHumans()) do human:SendLua(CL_TRACKS) end end
-- `clbase`: each tw_base as the client has it: [index, class has MakeCrates, props made, stand up, build style] (tw_live/clbase.txt).
local CL_BASE = [[local t={}for _,e in ipairs(ents.FindByClass("tw_base"))do t[#t+1]={e:EntIndex(),e.MakeCrates~=nil,#(e.TW_Crates or{}),e.TW_Stand==true,e:GetNW2String("TW_Build")}end file.Write("tw_live/clbase.txt",util.TableToJSON(t))]]
Probes.clbase = function() for _, human in ipairs(player.GetHumans()) do human:SendLua(CL_BASE) end end

Probes.unstale = function()
	local removed, rebound = {}, {}
	for name in pairs(table.Copy(hook.GetTable().Tick or {})) do
		local index = isstring(name) and tonumber(name:match("^GForceCalculation(%d+)$"))
		if index then
			local ent = Entity(index)
			if IsValid(ent) and ent:GetClass() == "acf_crew" then
				-- The crew that holds the index now, bound the way ACF binds it (an older crew's function may sit there).
				hook.Add("Tick", name, function() ent:EnforceGForces() end)
				rebound[#rebound + 1] = name
			else
				hook.Remove("Tick", name)
				removed[#removed + 1] = name
			end
		end
	end
	file.Write("tw_live/unstale.json", util.TableToJSON({ Removed = removed, Rebound = rebound }, true))
end

Probes.slowticks = function(_, args)
	local seconds = math.Clamp(tonumber(args and args[2]) or 60, 5, 600)
	RestoreHooks(Live.SlowSaved or {})
	local saved, tickCost, slow = {}, {}, {}
	Live.SlowSaved = saved
	local jobSlowBefore = #(TW.JobSlow or {})
	local seen = {}
	for _, eventName in ipairs(PROF_EVENTS) do
		if not seen[eventName] then
			seen[eventName] = true
			for name, fn in pairs(table.Copy(hook.GetTable()[eventName] or {})) do
				if isfunction(fn) and isstring(name) and name ~= "TW_LiveSlowTicks" then -- object-keyed hooks stay as they are (see Live.Profile)
					local key = eventName .. " / " .. name
					saved[#saved + 1] = { eventName, name, fn }
					hook.Add(eventName, name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local callStart = SysTime()
						local a, b, c, d, e, f = fn(...)
						tickCost[key] = (tickCost[key] or 0) + (SysTime() - callStart)
						return a, b, c, d, e, f
					end)
				end
			end
		end
	end
	MarkWrappers(saved)
	-- Entity methods too (each live entity carries its own copy; see entthink): NextBot behaviour, thinks.
	local entSaved = {}
	for _, ent in ipairs(ents.GetAll()) do
		local entTable = ent:GetTable()
		if entTable then
			local className = ent:GetClass()
			for _, methodName in ipairs({ "Think", "BehaveUpdate", "BodyUpdate" }) do
				local fn = entTable[methodName]
				if isfunction(fn) then
					local key = "ent " .. className .. ":" .. methodName
					entSaved[#entSaved + 1] = { entTable, methodName, rawget(entTable, methodName) }
					entTable[methodName] = function(...)
						local callStart = SysTime()
						local a, b, c = fn(...)
						tickCost[key] = (tickCost[key] or 0) + (SysTime() - callStart)
						return a, b, c
					end
				end
			end
		end
	end
	local lastAt, ticks, started = SysTime(), 0, SysTime()
	hook.Add("Tick", "TW_LiveSlowTicks", function()
		local now = SysTime()
		local ms = (now - lastAt) * 1000
		lastAt, ticks = now, ticks + 1
		if ms > SLOW_TICK_MS and ms < 20000 then
			local rows, sum = {}, 0
			for key, sec in pairs(tickCost) do rows[#rows + 1] = { key, sec * 1000 } sum = sum + sec * 1000 end
			table.sort(rows, function(a, b) return a[2] > b[2] end)
			local top = {}
			for i = 1, math.min(5, #rows) do top[i] = rows[i][1] .. " " .. math.floor(rows[i][2]) .. " ms" end
			slow[#slow + 1] = { At = math.floor(CurTime()), Ms = math.floor(ms), HooksMs = math.floor(sum), Top = top,
				Units = TW.Units and #TW.Units.List or 0, Soldiers = #ents.FindByClass("tw_soldier"), Paste = TW.Paste and TW.Paste.Active and true or false, Ents = #ents.GetAll() }
			if #slow > 200 then table.remove(slow, 1) end
		end
		for key in pairs(tickCost) do tickCost[key] = nil end
	end)
	timer.Simple(seconds, function()
		RestoreHooks(saved)
		for _, savedEntry in ipairs(entSaved) do savedEntry[1][savedEntry[2]] = savedEntry[3] end
		Live.SlowSaved = nil
		hook.Remove("Tick", "TW_LiveSlowTicks")
		local jobs = {}
		for i = jobSlowBefore + 1, #(TW.JobSlow or {}) do jobs[#jobs + 1] = TW.JobSlow[i] end
		file.Write("tw_live/slowticks.json", util.TableToJSON({ Seconds = seconds, Ticks = ticks, Wall = math.floor((SysTime() - started) * 10) / 10,
			Slow = slow, JobSlow = jobs, JobSlowAll = TW.JobSlow }, true))
	end)
	file.Write("tw_live/slowticks.json", util.TableToJSON({ Running = true, Seconds = seconds }, true))
end

-- libadd <data path> [name]: puts a dupe file under data/advdupe2 or data/tw_vehicles into the vehicle library (what the
-- menu's add does), e.g. a dupe written offline by dev/tools/ad2_encode.py; then `tw_trial <name> ...` fields it.
Probes.libadd = function(ply, args)
	local ok, err = TW.Vehicles.Add(tostring(args[2] or ""), args[3])
	MsgN("[TW-live] libadd: " .. tostring(args[2]) .. " -> " .. (ok and "added" or tostring(err)))
end

-- libremove <library id>: takes a test entry out of the library again (bundled ones are only switched off) and republishes
-- the arsenal, whose designs of a chassis that is gone are no longer offered.
Probes.libremove = function(ply, args)
	local id = tostring(args[2] or "")
	local known = TW.Vehicles.Library[id] ~= nil
	if known then TW.Vehicles.Remove(id) TW.Vehicles.PublishDesigns() end
	MsgN("[TW-live] libremove: " .. id .. " -> " .. (known and "removed" or "not in the library"))
end

-- livery: every live vehicle, its side and how many visual-mesh controllers its livery tinted (sv_unit_render.lua).
Probes.livery = function()
	for _, unit in ipairs(TW.Units.List) do
		if unit.Alive then
			local base = unit.Base
			MsgN(string.format("[TW-live] livery: %s (%s) tinted %s", tostring(unit.Entry and unit.Entry.Name), IsValid(base) and base:GetFactionName() or "?", tostring(unit.Livery)))
		end
	end
end

Probes.expand = function()
	-- Drives the living war's real paths once (sv_expand.lua, sv_events.lua): side A builds a post on a cell it holds,
	-- side B takes that cell, the post falls, A counter-attacks; reports what each step left in the world.
	local sides, sectors, expand, events = TW.ActiveBases(), TW.Sectors, TW.Expand, TW.Events
	if #sides < 2 or not (sectors and sectors.N > 0 and expand and events) then MsgN("[TW-live] expand: needs a war with two sides") return end
	local a, b = sides[1], sides[2]
	local cell
	for i = 1, sectors.N do if sectors.Owner[i] == a then cell = i break end end
	if not cell then MsgN("[TW-live] expand: side A holds no cell") return end
	local before = a:GetPoints()
	a:SetPoints(before + expand.POST_COST)
	expand.Build(a, cell)
	local post = expand.Posts[#expand.Posts]
	MsgN(string.format("[TW-live] expand: %d sites; post built %s, cache %s, income %.1f/s, garrisoned %s", #expand.Sites, tostring(post ~= nil),
		tostring(post and IsValid(post.Cache)), expand.Income(a), "pending"))
	local keeper
	for _, squad in ipairs(TW.Infantry.Squads) do
		if squad.Base == a and expand.GarrisonFor(squad) == post then keeper = squad break end
	end
	MsgN("[TW-live] expand: garrison " .. (keeper and ("squad " .. keeper.Id) or "none"))
	sectors.Owner[cell] = b
	expand.Think()
	local event = events.Live[a]
	local standing = false
	for _, other in ipairs(expand.Posts) do if other == post then standing = true end end
	local owners = {}
	for _, other in ipairs(expand.Posts) do owners[#owners + 1] = other.Owner == a and "A" or "B" end
	MsgN(string.format("[TW-live] expand: after B takes the cell: A's post standing %s, posts now %d (%s), A's event %s", tostring(standing),
		#expand.Posts, table.concat(owners, ","), event and event.Kind or "none"))
	local sent = 0
	for _, squad in ipairs(TW.Infantry.Squads) do
		if squad.Base == a then
			TW.Infantry.AssignSpare(squad, nil, nil, {})
			if squad.Order and squad.Order.Type == "counter" then sent = sent + 1 end
		end
	end
	MsgN("[TW-live] expand: A's spare squads sent to counter-attack: " .. sent)
end

--- Films Name (data/tw_shots/<name>.jpg) on the first human's client: noclip and god mode at Eye, looking at At.
--- Eye is pulled in along the line from At until the player's whole body is in open air: a player put inside the
--- map's solid sees nothing and is sent no entities (on gm_bigcity the fixed offsets landed in city blocks).
local EYE_HULL_MIN, EYE_HULL_MAX = Vector(-16, -16, -64), Vector(16, 16, 8)
local function Film(at, eye, name)
	local ply = player.GetHumans()[1]
	if not IsValid(ply) then return false end
	local tr = util.TraceHull({ start = at, endpos = eye, mins = EYE_HULL_MIN, maxs = EYE_HULL_MAX, mask = MASK_PLAYERSOLID_BRUSHONLY })
	if not tr.StartSolid then eye = tr.HitPos end
	if not ply:Alive() then ply:Spawn() end
	ply:GodEnable()
	ply:SetMoveType(MOVETYPE_NOCLIP)
	ply:SetPos(eye - Vector(0, 0, 64))
	ply:SetEyeAngles((at - eye):Angle())
	timer.Simple(0.6, function()
		if not IsValid(ply) then return end
		ply:SendLua([[hook.Add("PostRender","tw_shot",function() hook.Remove("PostRender","tw_shot") file.CreateDir("tw_shots") ]]
			.. [[file.Write("tw_shots/]] .. name .. [[.jpg",render.Capture({format="jpeg",x=0,y=0,w=ScrW(),h=ScrH(),quality=90})) end)]])
	end)
	return true
end
Live.Film = Film

Probes.emplace = function()
	-- Drives the emplacement paths once (sv_emplace.lua): a side whose doctrine builds them gets a post on a cell it holds,
	-- its emplacements are built at once (the cover wait skipped), the garrison mans them, one mortar shell is fired at the
	-- nearest enemy soldier, then the post falls; reports what each step left in the world.
	local expand, em, sectors = TW.Expand, TW.Emplace, TW.Sectors
	if not (expand and em and sectors and sectors.N > 0) then MsgN("[TW-live] emplace: needs a war") return end
	local side
	for _, base in ipairs(TW.ActiveBases()) do -- a side that builds a machine-gun nest first, else any that builds one
		local nests = TW.Doctrine.Of(base).Nests
		if #nests > 0 and (not side or nests[1] == "mg") then side = base end
	end
	if not side then MsgN("[TW-live] emplace: no side builds emplacements") return end
	local cell
	local best = math.huge -- the held frontier cell nearest one of its squads: a post builds only with a work crew at it
	for _, squad in ipairs(TW.Infantry.Squads) do
		if squad.Base == side and squad.Pos then
			for i = 1, sectors.N do
				local dist = sectors.Owner[i] == side and sectors.OutwardYaw(i, side) and sectors.Spot[i]:Distance(squad.Pos)
				if dist and dist < best then cell, best = i, dist end
			end
		end
	end
	if not cell then MsgN("[TW-live] emplace: the side holds no frontier cell") return end
	side:SetPoints(side:GetPoints() + 1000)
	expand.Build(side, cell)
	local post = expand.Posts[#expand.Posts]
	for _, squad in ipairs(TW.Infantry.Squads) do if squad.Base == side and expand.GarrisonFor(squad) == post then break end end
	local perPost = expand.PER_POST
	expand.PER_POST = 0
	for _ = 1, #TW.Doctrine.Of(side).Nests do em.BuildPass() end
	expand.PER_POST = perPost
	local kinds = {}
	for _, rec in ipairs(em.List) do if rec.Post == post then kinds[#kinds + 1] = rec.Kind .. "=" .. (IsValid(rec.Ent) and rec.Ent:GetModel() or "none") end end
	if #kinds == 0 and post then -- why not: the doctrine's list, the work crew, the next kind, the facing
		local crew = em.CrewAt(post, TW.Fort, expand)
		local nests = TW.Doctrine.Of(side).Nests
		MsgN(string.format("[TW-live] emplace: none built: nests %s, crew %s, next %s, yaw %s, points %d", table.concat(nests, ","),
			tostring(crew and crew.Id), tostring(em.Next(nests, {}, 0, 0, side:GetPoints())), tostring(sectors.OutwardYaw(post.Cell, side)), side:GetPoints()))
	end
	MsgN(string.format("[TW-live] emplace: %s (%s) built %d: %s; garrison %s", side:GetFactionName(), TW.Doctrine.Of(side).Label:match("^%a+"),
		#kinds, table.concat(kinds, " "), post and post.Keeper and ("squad " .. post.Keeper.Id) or "none"))
	local booms, boom = 0, TW.Boom
	TW.Boom = function(...) booms = booms + 1 return boom(...) end
	timer.Simple(12, function()
		local lines = {}
		for _, rec in ipairs(em.List) do
			if rec.Post == post then
				local gunner = rec.Gunner
				lines[#lines + 1] = string.format("%s gunner %s at %.0f u, manned weapon %s", rec.Kind, IsValid(gunner) and "yes" or "no",
					IsValid(gunner) and gunner:GetPos():Distance(rec.Seat) or -1, IsValid(gunner) and gunner.TW_Manned and "yes" or "no")
				local mount = IsValid(rec.Ent) and rec.Ent.TW_Mount
				if IsValid(mount) then -- the gun's lowest point against its mount's top, and the mount's foot against the ground (H8)
					local gunLow = select(1, rec.Ent:WorldSpaceAABB()).z
					local mountLow, mountHigh = mount:WorldSpaceAABB()
					local ground = TW.Units.GroundAt(mount:GetPos().x, mount:GetPos().y, mount:GetPos().z) or mountLow.z
					MsgN(string.format("[TW-ledger] H8 %s %s on %s: gun %.1f over its mount, mount foot %.1f over the ground", rec.Kind,
						rec.Ent:GetModel(), mount:GetModel(), gunLow - mountHigh.z, mountLow.z - ground))
				else
					MsgN("[TW-ledger] H8 " .. rec.Kind .. " has no mount")
				end
				if rec.Kind == "mg" and IsValid(rec.Ent) then
					local at = rec.Ent:GetPos()
					Film(at, at + rec.Ent:GetRight() * 150 - rec.Ent:GetForward() * 60 + Vector(0, 0, 50), "h8_nest")
				end
				if rec.Kind == "mortar" and IsValid(gunner) then
					local best, bestDist
					for _, squad in ipairs(TW.Infantry.Squads) do
						if TW.BasesHostile(squad.Base, side) then
							for _, member in ipairs(squad.Members or {}) do
								local dist = IsValid(member) and member:GetPos():Distance(rec.Ent:GetPos())
								if dist and (not bestDist or dist < bestDist) then best, bestDist = member:GetPos(), dist end
							end
						end
					end
					if best then -- toward that enemy, inside the mortar's range
						local from = rec.Ent:GetPos()
						local reach = math.min(bestDist, 2500)
						local aim = from + (best - from):GetNormalized() * reach
						em.Shell(rec, gunner, aim, reach, CurTime())
						lines[#lines + 1] = string.format("shell fired %.0f u toward an enemy %.0f u away", reach, bestDist)
					end
				end
			end
		end
		MsgN("[TW-live] emplace: after 12 s: " .. table.concat(lines, "; "))
		timer.Simple(10, function()
			local later = {}
			for _, rec in ipairs(em.List) do
				local gunner = rec.Post == post and rec.Gunner
				if IsValid(gunner) then
					later[#later + 1] = string.format("%s %.0f u (goal %s, seat %s, manned %s, weapon %s)", rec.Kind, gunner:GetPos():Distance(rec.Seat),
						tostring(gunner.Goal ~= nil), tostring(gunner.TW_Seat ~= nil), tostring(gunner.TW_Manned == true), tostring(gunner.Wep and gunner.Wep.Look or "own"))
				end
			end
			MsgN("[TW-live] emplace: after 22 s: " .. table.concat(later, "; "))
			timer.Simple(4, function()
				TW.Boom = boom
				local index
				for i, other in ipairs(expand.Posts) do if other == post then index = i end end
				if index then expand.Fall(index, nil) end
				local left = 0
				for _, rec in ipairs(em.List) do if rec.Post == post then left = left + 1 end end
				MsgN(string.format("[TW-live] emplace: shells landed %d; post gone, its emplacements left %d", booms, left))
			end)
		end)
	end)
end

Probes.supply = function()
	-- Drives a supply run once (sv_supply.lua): a post near a rifle side's HQ is given a full stock, a garrison rifleman
	-- carries it home; then a second run's runner is killed by an enemy soldier and that side plunders half.
	local expand, sup, sectors = TW.Expand, TW.Supply, TW.Sectors
	if not (expand and sup and sectors and sectors.N > 0) then MsgN("[TW-live] supply: needs a war") return end
	local side, enemy
	for _, base in ipairs(TW.ActiveBases()) do
		local kind = TW.Infantry.Kinds[TW.Infantry.KindOf and TW.Infantry.KindOf(base) or ""]
		if not side and not (kind and kind.Swarm) then side = base else enemy = enemy or base end
	end
	if not (side and enemy) then MsgN("[TW-live] supply: needs a rifle side and an enemy") return end
	local home, cell, best = side:GetPos(), nil, math.huge
	for i = 1, sectors.N do
		local dist = sectors.Owner[i] == side and sectors.Spot[i]:Distance(home)
		if dist and dist > 1500 and dist < best then cell, best = i, dist end
	end
	if not cell then MsgN("[TW-live] supply: no held cell away from the HQ") return end
	side:SetPoints(side:GetPoints() + expand.POST_COST)
	expand.Build(side, cell)
	local post = expand.Posts[#expand.Posts]
	for _, squad in ipairs(TW.Infantry.Squads) do if squad.Base == side and expand.GarrisonFor(squad) == post then break end end
	post.Stock = sup.RUN_AT
	sup.Think(0)
	local run = sup.Runs[#sup.Runs]
	local runner = run and run.Post == post and run.Runner
	MsgN(string.format("[TW-live] supply: %s post %.0f u from its HQ, garrison %s, runner %s carrying %s, crate %s", side:GetFactionName(), best,
		post.Keeper and ("squad " .. post.Keeper.Id) or "none", tostring(IsValid(runner)), run and tostring(run.Cargo) or "-", tostring(run and IsValid(run.Crate))))
	local delivered, lost = sup.Stats.Delivered, sup.Stats.Lost
	timer.Simple(25, function()
		local still = false
		for _, other in ipairs(sup.Runs) do if other == run then still = true end end
		MsgN(string.format("[TW-live] supply: after 25 s: run going %s, runner %.0f u from HQ, delivered %d (lost %d)", tostring(still),
			IsValid(runner) and runner:GetPos():Distance(home) or -1, sup.Stats.Delivered - delivered, sup.Stats.Lost - lost))
		local killer
		for _, squad in ipairs(TW.Infantry.Squads) do
			for _, member in ipairs(squad.Base == enemy and squad.Members or {}) do if IsValid(member) then killer = killer or member end end
		end
		for _, other in ipairs(sup.Runs) do if other.Post == post then return end end
		post.Stock = sup.RUN_AT
		sup.Think(0)
		local second = sup.Runs[#sup.Runs]
		if not (second and second.Post == post and killer) then MsgN("[TW-live] supply: no second run or no enemy soldier") return end
		local enemyBefore = enemy:GetPoints()
		sup.Killed(second.Runner, killer)
		local gone = true
		for _, other in ipairs(sup.Runs) do if other == second then gone = false end end
		MsgN(string.format("[TW-live] supply: second runner cut: run ended %s, %s plundered %+.0f of %d", tostring(gone), enemy:GetFactionName(),
			enemy:GetPoints() - enemyBefore, second.Cargo))
	end)
end

Probes.ambush = function()
	-- Drives the ambush path once (sv_supply.lua, sv_infantry.lua Inf.Guerrilla): side A sends a supply run, a soldier of
	-- side B sees the runner, B's raid squads plan; reports which took an ambush on that route and how close it gets.
	local expand, sup, sectors = TW.Expand, TW.Supply, TW.Sectors
	local sides = TW.ActiveBases()
	if not (expand and sup and sectors and sectors.N > 0 and #sides >= 2) then MsgN("[TW-live] ambush: needs a war with two sides") return end
	local a, b = sides[1], sides[2]
	local home, cell, best = a:GetPos(), nil, math.huge
	for i = 1, sectors.N do
		local dist = sectors.Owner[i] == a and sectors.Spot[i]:Distance(home)
		if dist and dist > 1500 and dist < best then cell, best = i, dist end
	end
	if not cell then MsgN("[TW-live] ambush: A holds no cell away from its HQ") return end
	a:SetPoints(a:GetPoints() + expand.POST_COST)
	expand.Build(a, cell)
	local post = expand.Posts[#expand.Posts]
	for _, squad in ipairs(TW.Infantry.Squads) do if squad.Base == a and expand.GarrisonFor(squad) == post then break end end
	post.Stock = sup.RUN_AT
	sup.Think(0)
	local run = sup.Runs[#sup.Runs]
	if not (run and run.Post == post) then MsgN("[TW-live] ambush: no run started") return end
	local spotter
	for _, squad in ipairs(TW.Infantry.Squads) do
		for _, member in ipairs(squad.Base == b and squad.Members or {}) do if IsValid(member) and not spotter then spotter = member end end
	end
	if not spotter then MsgN("[TW-live] ambush: B has no soldier") return end
	spotter.Enemy = run.Runner
	sup.Think(0)
	local known = post.SeenBy and post.SeenBy[b] ~= nil
	local ambusher
	for _, squad in ipairs(TW.Infantry.Squads) do
		if squad.Base == b and squad.Role ~= "at" and not ambusher then
			squad.Guerrilla = "raid"
			TW.Infantry.Guerrilla(squad, {})
			if squad.Order and squad.Order.Type == "ambush" then ambusher = squad end
		end
	end
	local spot = ambusher and ambusher.Order.Pos
	MsgN(string.format("[TW-live] ambush: %s saw %s's runner: route known %s; ambush squad %s at %.0f u from its spot", b:GetFactionName(), a:GetFactionName(),
		tostring(known), ambusher and tostring(ambusher.Id) or "none", ambusher and ambusher.Pos and ambusher.Pos:Distance(spot) or -1))
	if not ambusher then return end
	timer.Simple(20, function()
		MsgN(string.format("[TW-live] ambush: after 20 s: order %s, squad %.0f u from its spot", ambusher.Order and ambusher.Order.Type or "none",
			ambusher.Pos and ambusher.Pos:Distance(spot) or -1))
	end)
end

Probes.works = function(_, args)
	-- Each styled faction's generated vehicle of one class (args[2], default tank) pasted in a row by the spawn, and the
	-- first player's view moved to a front three-quarter view and captured to the client's data/tw_shots/works_<class>.jpg.
	-- `tw_live_report works clean` removes them.
	local foundry = TW.Foundry
	local reshoot = args[2] == "shot"
	if reshoot then
		local ply = player.GetHumans()[1]
		if IsValid(ply) then ply:SendLua([[hook.Add("PostRender","tw_shot",function() hook.Remove("PostRender","tw_shot") file.CreateDir("tw_shots") file.Write("tw_shots/works_again.jpg",render.Capture({format="jpeg",x=0,y=0,w=ScrW(),h=ScrH(),quality=92})) end)]]) end
		return
	end
	for _, e in ipairs(foundry.ProbeEnts or {}) do SafeRemoveEntity(e) end
	foundry.ProbeEnts = {}
	if args[2] == "clean" then return end
	local class = args[2] or "tank"
	local spawn = ents.FindByClass("info_player_start")[1]
	local base = (IsValid(spawn) and spawn:GetPos() or vector_origin) + Vector(600, 0, 60)
	local row, i = {}, 0
	for _, faction in ipairs(TW.FactionData.List) do
		local style = foundry.StyleOf(faction)
		local entry = style and foundry.Entries(faction, style)["gen:" .. faction.Id .. "/" .. class]
		local dupe = entry and foundry.Dupe(entry.Generated)
		if dupe then
			local from = base + Vector(0, (i - 1) * 320, 0)
			i = i + 1
			local hit = util.TraceLine({ start = from, endpos = from - Vector(0, 0, 4000), mask = MASK_SOLID_BRUSHONLY })
			local made = hit.Hit and TW.Paste.Run(dupe, hit.HitPos + Vector(0, 0, dupe.HeadEnt.Z), Angle(0, 180, 0))
			for _, e in ipairs(made or {}) do foundry.ProbeEnts[#foundry.ProbeEnts + 1] = e end
			row[#row + 1] = string.format("%s %s", faction.Name, made and ("pasted " .. #made) or "failed")
		end
	end
	MsgN("[TW-live] works: " .. class .. ": " .. table.concat(row, "; "))
	local ply = player.GetHumans()[1]
	if not IsValid(ply) or i == 0 then return end
	local centre = base + Vector(0, (i - 1) * 160 - 160, -10)
	local eye = centre + Vector(-520, -360, 150)
	ply:SetMoveType(MOVETYPE_NOCLIP)
	ply:DrawViewModel(false)
	ply:SetPos(eye - Vector(0, 0, 64))
	ply:SetEyeAngles((centre - eye):Angle())
	timer.Simple(3, function()
		if not IsValid(ply) then return end
		ply:SendLua(string.format([[hook.Add("PostRender","tw_shot",function() hook.Remove("PostRender","tw_shot") file.CreateDir("tw_shots") file.Write("tw_shots/works_%s.jpg",render.Capture({format="jpeg",x=0,y=0,w=ScrW(),h=ScrH(),quality=92})) end)]], class))
		MsgN("[TW-live] works: captured works_" .. class)
	end)
end

-- Why a requirement is unmet, short: bent shafts (angle, from > to), idle aimers' reasons, and its plain values.
local function AuditDetail(data)
	if type(data) ~= "table" then return "" end
	local bits = {}
	for _, link in ipairs(data.Links or {}) do
		bits[#bits + 1] = link.Angle .. "deg " .. (IsValid(link.From) and link.From:GetClass() or "?") .. ">" .. (IsValid(link.To) and link.To:GetClass() or "?")
	end
	for _, idle in ipairs(data.Crews or {}) do bits[#bits + 1] = tostring(idle.Reason) end
	if IsValid(data.Blocker) then
		local blocker = data.Blocker
		bits[#bits + 1] = "blocked by " .. blocker:GetClass() .. " " .. (blocker.TW_Part and ("part " .. tostring(blocker.TW_Part)) or tostring(blocker:GetModel()))
	end
	for key, value in SortedPairs(data) do
		if type(value) ~= "table" and not isentity(value) then bits[#bits + 1] = key .. "=" .. tostring(value) end
	end
	return #bits > 0 and " (" .. table.concat(bits, "; ") .. ")" or ""
end

-- Whether two entities' bounding boxes intersect (separating axis test on the two oriented boxes, shrunk by inset), and
-- how deep along the shallowest axis. ACF's overlap check samples inside the parts' meshes, which lie inside these boxes.
local AUDIT_INSET = 0.5
local function BoxesOverlap(a, b)
	local function Box(e)
		local mins, maxs = e:OBBMins(), e:OBBMaxs()
		local half = (maxs - mins) / 2 - Vector(AUDIT_INSET, AUDIT_INSET, AUDIT_INSET)
		local ang = e:GetAngles()
		return e:LocalToWorld((mins + maxs) / 2), { ang:Forward(), -ang:Right(), ang:Up() }, { half.x, half.y, half.z }
	end
	local ca, ua, ha = Box(a)
	local cb, ub, hb = Box(b)
	if ha[1] <= 0 or ha[2] <= 0 or ha[3] <= 0 or hb[1] <= 0 or hb[2] <= 0 or hb[3] <= 0 then return false end
	local d = cb - ca
	local axes = { ua[1], ua[2], ua[3], ub[1], ub[2], ub[3] }
	for i = 1, 3 do for j = 1, 3 do local c = ua[i]:Cross(ub[j]) if c:LengthSqr() > 1e-6 then axes[#axes + 1] = c:GetNormalized() end end end
	local shallowest = math.huge
	for _, axis in ipairs(axes) do
		local ra = ha[1] * math.abs(ua[1]:Dot(axis)) + ha[2] * math.abs(ua[2]:Dot(axis)) + ha[3] * math.abs(ua[3]:Dot(axis))
		local rb = hb[1] * math.abs(ub[1]:Dot(axis)) + hb[2] * math.abs(ub[2]:Dot(axis)) + hb[3] * math.abs(ub[3]:Dot(axis))
		local gap = math.abs(d:Dot(axis)) - ra - rb
		if gap >= 0 then return false end
		shallowest = math.min(shallowest, -gap)
	end
	return true, shallowest
end
local AUDIT_SOLID = { acf_crew = true, acf_gun = true, acf_ammo = true, acf_autoloader = true, acf_turret_motor = true, acf_turret_gyro = true,
	acf_engine = true, acf_gearbox = true, acf_fueltank = true, acf_turret_controller = true }

Probes.audit = function()
	-- Every styled faction's generated vehicles of every class pasted in a grid by the spawn, then after AUDIT_WAIT s ACF's
	-- own verdict on each entity, as on a player's build: its build hints (ent.ACF_Hints), unmet requirements
	-- (ent.ACF_UnmetRequirements) and disable reason. One line per vehicle, a tally per id, then the vehicles are removed.
	local foundry, AUDIT_WAIT = TW.Foundry, 50 -- ACF samples overlaps a few parts per 0.1 s across every contraption
	for _, e in ipairs(foundry.AuditEnts or {}) do SafeRemoveEntity(e) end
	foundry.AuditEnts = {}
	local spawn = ents.FindByClass("info_player_start")[1]
	local origin = (IsValid(spawn) and spawn:GetPos() or vector_origin) + Vector(900, -1200, 60)
	local built, i = {}, 0
	for _, faction in ipairs(TW.FactionData.List) do
		local style = foundry.StyleOf(faction)
		for _, entry in SortedPairs(style and foundry.Entries(faction, style) or {}) do
			local dupe = foundry.Dupe(entry.Generated)
			local from = origin + Vector((i % 5) * 450, math.floor(i / 5) * 450, 0)
			i = i + 1
			local hit = util.TraceLine({ start = from + Vector(0, 0, 2000), endpos = from - Vector(0, 0, 4000), mask = MASK_SOLID_BRUSHONLY })
			local made = dupe and hit.Hit and TW.Paste.Run(dupe, hit.HitPos + Vector(0, 0, dupe.HeadEnt.Z), Angle(0, 0, 0))
			for _, e in ipairs(made or {}) do foundry.AuditEnts[#foundry.AuditEnts + 1] = e end
			built[#built + 1] = { Name = entry.ID, Made = made or {} }
		end
	end
	MsgN(string.format("[TW-live] audit: pasted %d generated vehicles, reading ACF in %d s", #built, AUDIT_WAIT))
	timer.Simple(AUDIT_WAIT, function()
		local tally = {}
		for _, vehicle in ipairs(built) do
			local found = {}
			for _, e in ipairs(vehicle.Made) do
				if IsValid(e) then
					local cls = e:GetClass()
					for id in pairs(e.ACF_Hints or {}) do found[#found + 1] = cls .. ":hint:" .. id end
					for id, data in pairs(e.ACF_UnmetRequirements or {}) do found[#found + 1] = cls .. ":needs:" .. id .. AuditDetail(data) end
					local off = e.Disabled
					local overlap = e.ACF_Violations and e.ACF_Violations.overlap
					local blocker = overlap and overlap.Data and overlap.Data.Blocker
					local by = IsValid(blocker) and string.format(" by %s at %s", blocker:GetClass(), tostring(e:WorldToLocal(blocker:GetPos()))) or ""
					if off then found[#found + 1] = cls .. ":disabled:" .. (istable(off) and tostring(off.Reason) .. " - " .. tostring(off.Message) or tostring(off)) .. by end
					if cls == "acf_turret_controller" and e.ACF_Hints and e.ACF_Hints.turret_controller_no_crew and e.Link then
						local near, best = nil, math.huge -- why ACF would not link it to the nearest crew member
						for _, other in ipairs(vehicle.Made) do
							if IsValid(other) and other:GetClass() == "acf_crew" and other:GetPos():Distance(e:GetPos()) < best then near, best = other, other:GetPos():Distance(e:GetPos()) end
						end
						if near then
							local ok, linked, reason = pcall(e.Link, e, near)
							found[#found + 1] = "screen link to " .. tostring(near.CrewTypeID) .. " " .. math.Round(best) .. " u: " .. tostring(ok and (linked and "ok" or reason) or linked)
						end
					end
				end
			end
			local solid = {}
			for _, e in ipairs(vehicle.Made) do if IsValid(e) and AUDIT_SOLID[e:GetClass()] then solid[#solid + 1] = e end end
			for i = 1, #solid do
				for j = i + 1, #solid do
					local hit, depth = BoxesOverlap(solid[i], solid[j])
					if hit then found[#found + 1] = string.format("boxes %s x %s %.1f", solid[i]:GetClass(), solid[j]:GetClass(), depth) end
				end
			end
			for _, f in ipairs(found) do tally[f] = (tally[f] or 0) + 1 end
			local plate, total = vehicle.Made[1], 0
			for _, e in ipairs(vehicle.Made) do local phys = IsValid(e) and e:GetPhysicsObject() if IsValid(phys) then total = total + phys:GetMass() end end
			local plateMass = IsValid(plate) and IsValid(plate:GetPhysicsObject()) and plate:GetPhysicsObject():GetMass() or 0
			MsgN(string.format("[TW-live] audit: %s (%d ents, plate %d kg, %.1f t): %s", vehicle.Name, #vehicle.Made, plateMass, total / 1000,
				#found > 0 and table.concat(found, ", ") or "clean"))
		end
		local lines = {}
		for f, n in SortedPairs(tally) do lines[#lines + 1] = f .. " x" .. n end
		MsgN("[TW-live] audit: totals: " .. (#lines > 0 and table.concat(lines, "; ") or "every vehicle clean"))
		for _, e in ipairs(foundry.AuditEnts) do SafeRemoveEntity(e) end
		foundry.AuditEnts = {}
	end)
end

Probes.clans = function()
	-- The ACF clans (sv_acf_clans.lua) in a war: each side's doctrine read from its arsenal, how many library vehicles its
	-- pack rows match (and drivable), and one soldier's model, activity and sequence (a player model must animate).
	for _, base in ipairs(TW.ActiveBases()) do
		local faction = TW.FactionData.ByName(base:GetFactionName())
		local ids, count, drivable = faction and TW.Providers.Roster(faction), 0, 0
		for id in pairs(ids or {}) do
			count = count + 1
			local entry = TW.Vehicles.Library[id]
			if entry and not entry.Unsupported then drivable = drivable + 1 end
		end
		local soldier
		for _, squad in ipairs(TW.Infantry.Squads) do
			if squad.Base == base then for _, member in ipairs(squad.Members) do if IsValid(member) and not member.Arch then soldier = soldier or member end end end
		end
		MsgN(string.format("[TW-live] clans: %s doctrine %s, vehicles %d (drivable %d), units %d; soldier %s act %s seq %s rate %.2f", base:GetFactionName(),
			tostring(faction and TW.Doctrine.NameOf(faction)), count, drivable, #TW.Units.ForBase(base),
			IsValid(soldier) and soldier:GetModel() or "none", IsValid(soldier) and tostring(soldier:GetActivity()) or "-",
			IsValid(soldier) and soldier:GetSequenceName(soldier:GetSequence()) or "-", IsValid(soldier) and soldier:GetPlaybackRate() or 0))
		local fielded = {}
		for _, unit in ipairs(TW.Units.ForBase(base)) do
			fielded[#fielded + 1] = string.format("%s (%s, %.0f km/h)", tostring(unit.Entry and unit.Entry.Name), unit.Alive and "alive" or "dead",
				IsValid(unit.Baseplate) and unit.Baseplate:GetVelocity():Length() * 0.06858 or 0)
		end
		for _, queued in ipairs(TW.Vehicles.Queue) do if queued.Base == base then fielded[#fielded + 1] = "queued " .. tostring(queued.Entry.Name) end end
		MsgN("[TW-live] clans: " .. base:GetFactionName() .. " fields: " .. (#fielded > 0 and table.concat(fielded, "; ") or "nothing yet"))
	end
end

Probes.p2m = function()
	-- H15 floating looks in the running war: every 11 s for 55 s, each sent_prop2mesh against the unit whose parts hold
	-- it: loose if it has no parent, its unit is dead or gone, or it is over 800 u from its unit's baseplate. Counts, and
	-- up to four loose ones with their parent, owner, age and height over the ground.
	local function Scan(tick)
		local owner = {}
		for _, unit in ipairs(TW.Units.List) do for _, e in ipairs(unit.Ents or {}) do if IsValid(e) then owner[e] = unit end end end
		local total, loose, shown = 0, 0, {}
		for _, e in ipairs(ents.FindByClass("sent_prop2mesh")) do
			total = total + 1
			local unit, parent = owner[e], e:GetParent()
			local far = unit and IsValid(unit.Baseplate) and e:GetPos():Distance(unit.Baseplate:GetPos()) > 800
			local why = not IsValid(parent) and "no parent" or not unit and "no unit" or not unit.Alive and "unit dead " .. tostring(unit.DeathWhy)
				or far and "far from its hull" or nil
			if why then
				loose = loose + 1
				if #shown < 4 then
					local ground = util.TraceLine({ start = e:GetPos(), endpos = e:GetPos() - Vector(0, 0, 4000), mask = MASK_SOLID_BRUSHONLY })
					shown[#shown + 1] = string.format("%s (part %s, parent %s, unit %s, %d u over ground, created %.0f s ago)", why, tostring(e.TW_Part),
						IsValid(parent) and parent:GetClass() or "none", unit and tostring(unit.Entry and unit.Entry.Name) or "-",
						math.floor(e:GetPos().z - ground.HitPos.z), CurTime() - (e:GetCreationTime() or 0))
				end
			end
		end
		MsgN(string.format("[TW-live] p2m t%d: %d looks, %d loose%s", tick, total, loose, #shown > 0 and ": " .. table.concat(shown, "; ") or ""))
	end
	for i = 0, 5 do timer.Simple(i * 11, function() Scan(i * 11) end) end
end

Probes.wreck = function()
	-- A generated vehicle killed the way ACF kills a dead part (ACF.HEKill on its baseplate): films it before and 2 s
	-- after, and lists what is left near it: each entity's class, model, and whether it still has its parent (H15
	-- floating looks, H17 error models in the debris).
	local unit
	for _, candidate in ipairs(TW.Units.List) do
		if candidate.Alive and IsValid(candidate.Baseplate) and not candidate.Inserted then unit = candidate break end
	end
	if not unit or not ACF or not ACF.HEKill then MsgN("[TW-wreck] needs a live vehicle and ACF") return end
	local plate = unit.Baseplate
	local center = plate:WorldSpaceCenter()
	local eye = center + Vector(260, 260, 160)
	local near = {}
	for _, ent in ipairs(ents.FindInSphere(center, 400)) do near[ent] = true end
	Film(center, eye, "wreck_before")
	timer.Simple(1.5, function()
		if not IsValid(plate) then MsgN("[TW-wreck] the vehicle went before the kill") return end
		MsgN("[TW-wreck] killing " .. tostring(unit.Entry and unit.Entry.Name) .. " at " .. tostring(center))
		ACF.HEKill(plate, Vector(0, 0, 1), 20000, center)
		timer.Simple(2, function()
			local counts, floating, errors = {}, 0, 0
			for _, ent in ipairs(ents.FindInSphere(center, 600)) do
				local class, model = ent:GetClass(), ent:GetModel() or ""
				if near[ent] and not ent:IsPlayer() and class ~= "tw_soldier" then
					local key = class .. " " .. model
					counts[key] = (counts[key] or 0) + 1
					if (class == "sent_prop2mesh" or class == "starfall_prop") and not IsValid(ent:GetParent()) then floating = floating + 1 end
					if model:find("error", 1, true) then errors = errors + 1 end
				end
			end
			for key, n in SortedPairs(counts) do MsgN(string.format("[TW-wreck]   %d x %s", n, key)) end
			MsgN(string.format("[TW-ledger] H15/H17 after the kill: %d looks or plates with no parent, %d error models", floating, errors))
			Film(center, eye, "wreck_after")
		end)
	end)
end

Probes.platekill = function()
	-- One armour plate of a live generated vehicle shot through the way ACF kills a part (ACF.APKill), filmed as it
	-- falls: the debris should be the plate's own shape (cl_plate_debris.lua), never the error model (H17).
	local plate
	for _, unit in ipairs(TW.Units.List) do
		if unit.Alive and not unit.Inserted then
			for _, ent in ipairs(unit.Ents or {}) do
				if IsValid(ent) and ent:GetClass() == "starfall_prop" and ent:BoundingRadius() > 40 then plate = ent break end
			end
		end
		if plate then break end
	end
	if not plate or not ACF or not ACF.APKill then MsgN("[TW-wreck] platekill: needs a live generated vehicle and ACF") return end
	local center = plate:WorldSpaceCenter()
	MsgN(string.format("[TW-wreck] platekill: %s model %s radius %.0f at %s", plate:GetClass(), plate:GetModel() or "?", plate:BoundingRadius(), tostring(center)))
	local eye = center + Vector(170, 170, 110)
	Film(center, eye, "plate_before")
	timer.Simple(1.2, function()
		if not IsValid(plate) then return end
		ACF.APKill(plate, Vector(0, 0, 1), 300)
		timer.Simple(0.35, function() Film(center, eye, "plate_debris") end)
	end)
end

Probes.depress = function()
	-- The first human (god mode, on foot) set down 120 u in front of a live vehicle with a gun, under the angle most guns
	-- reach that close: the vehicle should back straight off until it can shoot (H14). If after 3 s it is not aiming at
	-- the human, the check is driven with an aim point that far below along the gun's own bearing (the same wiring: the
	-- measured limit, the clear spot behind, the order). Reported after 5.5 s and filmed from the side.
	local ply = player.GetHumans()[1]
	local unit
	for _, candidate in ipairs(TW.Units.List) do
		if candidate.Alive and candidate.Activated and IsValid(candidate.Gun1) and not candidate.Inserted and candidate.Fwd then unit = candidate break end
	end
	if not (IsValid(ply) and unit) then MsgN("[TW-depress] needs a human and a live vehicle with a gun") return end
	if not ply:Alive() then ply:Spawn() end
	ply:GodEnable()
	ply:SetMoveType(MOVETYPE_WALK)
	local fwd = Vector(unit.Fwd.x, unit.Fwd.y, 0)
	fwd:Normalize()
	local spot = unit.Pos + fwd * 120
	spot.z = (TW.Units.GroundAt(spot.x, spot.y, unit.Pos.z) or unit.Pos.z) + 2
	ply:SetPos(spot)
	local start, backOffs = Vector(unit.Pos.x, unit.Pos.y, unit.Pos.z), TW.Units.BackOffs or 0
	MsgN(string.format("[TW-depress] %s: the human set 120 u in front, %.0f u below its muzzle", tostring(unit.Entry and unit.Entry.Name),
		unit:Muzzle().z - spot.z - 40))
	local forced = false
	timer.Simple(3, function()
		if not unit.Alive or (unit.Target and unit.Target.Ply == ply) then return end
		forced = true
		local gunFwd = unit.Gun1:GetForward()
		local flat = Vector(gunFwd.x, gunFwd.y, 0):GetNormalized()
		local muzzle = unit:Muzzle()
		local aim = muzzle + flat * 120 + Vector(0, 0, -80)
		local now = CurTime()
		unit:DepressionCheck(now - 3, aim, muzzle)
		local ok, why = unit:DepressionCheck(now, aim, muzzle)
		MsgN(string.format("[TW-depress] check driven along the gun: %s %s (no reverse %s)", tostring(ok), tostring(why), tostring(unit.NoReverse)))
	end)
	timer.Simple(5.5, function()
		if not unit.Alive then MsgN("[TW-depress] the vehicle died") return end
		local barrel = IsValid(unit.Gun1) and math.deg(math.asin(unit.Gun1:GetForward().z)) or 0
		local order = unit.Order
		MsgN(string.format("[TW-ledger] H14 after 5.5 s (%s): %d back-off orders, moved %.0f u, nose %s, barrel %.1f deg, order %s",
			forced and "check driven along the gun" or "aiming at the human", (TW.Units.BackOffs or 0) - backOffs, start:Distance(unit.Pos),
			unit.Fwd:Dot(fwd) > 0.7 and "still toward the target" or "turned away", barrel,
			tostring(order and order.Type) .. (order and order.Relocated and " (moved back)" or "")))
		local side = fwd:Cross(Vector(0, 0, 1))
		Film(unit.Pos + fwd * 60, unit.Pos + fwd * 60 + side * 1000 + Vector(0, 0, 350), "h14_backoff")
	end)
end

Probes.menushot = function()
	-- E8: every TW Command area opened on the first human's client and captured (menu_<area>.jpg, in DrawOverlay: after
	-- the menus are drawn, PostRender is before them), to check no hostile setting or indicator is left.
	local ply = player.GetHumans()[1]
	if not IsValid(ply) then MsgN("[TW-menu] needs a human") return end
	local areas = { "command", "forces", "factions", "garage", "battlefield", "world", "settings", "systems" }
	for i, area in ipairs(areas) do
		timer.Simple(i * 2.5, function()
			if not IsValid(ply) then return end
			ply:ConCommand("tw_menu " .. area)
			timer.Simple(1.2, function()
				if not IsValid(ply) then return end
				ply:SendLua([[hook.Add("DrawOverlay","tw_shot",function() hook.Remove("DrawOverlay","tw_shot") file.CreateDir("tw_shots") ]]
					.. [[file.Write("tw_shots/menu_]] .. area .. [[.jpg",render.Capture({format="jpeg",x=0,y=0,w=ScrW(),h=ScrH(),quality=70})) end)]])
				MsgN("[TW-menu] captured " .. area)
			end)
		end)
	end
	timer.Simple(#areas * 2.5 + 2.5, function() if IsValid(ply) then ply:SendLua("if IsValid(TW_MenuFrame) then TW_MenuFrame:Close() end") ply:ConCommand("tw_menu") end end)
end

-- Ammo, misses and crew (`tw_live_report ammo [seconds]`, default 120): every live vehicle sampled each 2 s; per vehicle the
-- main gun's rounds left, whether it reads out of ammo and is withdrawing, its longest miss streak, how often it laid
-- the gun again after misses and how many targets it gave up; each vehicle death in the window logs its living and
-- dead crew and how many bail. Written to data/tw_live/ammo.json when the window ends.
local AMMO_EVERY = 2
local function MainRounds(unit)
	local gun = unit.Gun1
	if not IsValid(gun) or not TW.ACFEach then return nil end
	local rounds, seen = 0, 0
	TW.ACFEach(gun, "Crates", function(crate) rounds, seen = rounds + (tonumber(crate.Amount) or 0), seen + 1 end)
	return seen > 0 and rounds or nil
end
Probes.ammo = function(_, args)
	local span = math.Clamp(tonumber(args and args[2]) or 120, 10, 900)
	local rows, deaths, started = {}, {}, CurTime()
	local function Sample()
		local now = CurTime()
		for _, unit in ipairs(TW.Units.List) do
			if unit.Alive then
				local key = tostring(unit.Name) .. "#" .. tostring(unit.Id)
				local row = rows[key]
				if not row then
					row = { Name = tostring(unit.Name), Side = IsValid(unit.Base) and unit.Base:GetFactionName() or "?", MaxMisses = 0, Relays = 0,
						GaveUp = 0, OutSamples = 0, OutWithdrawing = 0, Samples = 0, FirstRounds = MainRounds(unit) }
					rows[key] = row
				end
				row.Samples = row.Samples + 1
				row.Rounds, row.Gun = MainRounds(unit), IsValid(unit.Gun1) and unit.Gun1.State or "none"
				row.MaxMisses = math.max(row.MaxMisses, unit.Misses or 0)
				if (unit.RelayUntil or 0) > now and unit.RelayUntil ~= row.LastRelay then row.Relays, row.LastRelay = row.Relays + 1, unit.RelayUntil end
				local skipped = 0
				for _, untilAt in pairs(unit.MissSkip or {}) do if untilAt > now then skipped = skipped + 1 end end
				row.GaveUp = math.max(row.GaveUp, skipped)
				if unit.OutOfAmmo and unit:OutOfAmmo() then
					row.OutSamples = row.OutSamples + 1
					if unit.Order and unit.Order.Type == "retreat" or unit.Retreating then row.OutWithdrawing = row.OutWithdrawing + 1 end
				end
				row.Order = unit.Order and unit.Order.Type or nil
			end
		end
	end
	hook.Add("TW_UnitDied", "TW_LiveAmmo", function(unit)
		local alive, dead = 0, 0
		for _, ent in ipairs(unit.Ents or {}) do
			if IsValid(ent) and ent:GetClass() == "acf_crew" then if ent.IsAlive == false then dead = dead + 1 else alive = alive + 1 end end
		end
		deaths[#deaths + 1] = { T = math.floor(CurTime() - started), Name = tostring(unit.Name), CrewAlive = alive, CrewDead = dead,
			Bails = TW.Infantry and TW.Infantry.CrewLeft and TW.Infantry.CrewLeft(unit.Ents) or -1, Inserted = unit.Inserted or false }
	end)
	timer.Create("TW_LiveAmmo", AMMO_EVERY, math.floor(span / AMMO_EVERY), function()
		Sample()
		if CurTime() - started < span - AMMO_EVERY then return end
		hook.Remove("TW_UnitDied", "TW_LiveAmmo")
		local list = {}
		for _, row in pairs(rows) do row.LastRelay = nil list[#list + 1] = row end
		table.sort(list, function(a, b) return a.Name < b.Name end)
		file.Write("tw_live/ammo.json", util.TableToJSON({ Span = span, Map = game.GetMap(), Units = list, Deaths = deaths }, true))
	end)
	file.Write("tw_live/ammo.json", util.TableToJSON({ Running = true, Span = span }, true))
end

Probes.unitshots = function()
	-- H13 / H27: every live vehicle (up to 6) filmed close from its front-left, where a mantlet or gun pod standing off
	-- the turret shows (unit_<n>.jpg); each one's design and side printed.
	local n = 0
	for _, unit in ipairs(TW.Units.List) do
		local plate = unit.Baseplate
		if unit.Alive and IsValid(plate) and n < 6 then
			n = n + 1
			local index, base = n, unit.Base
			MsgN(string.format("[TW-units] unit_%d: %s (%s)", index, tostring(unit.Entry and unit.Entry.Name), IsValid(base) and base:GetFactionName() or "?"))
			timer.Simple((index - 1) * 3, function()
				if not IsValid(plate) then return end
				local at = plate:WorldSpaceCenter() + Vector(0, 0, 50)
				Film(at, at + plate:GetForward() * 300 - plate:GetRight() * 230 + Vector(0, 0, 110), "unit_" .. index)
			end)
		end
	end
	if n == 0 then MsgN("[TW-units] no live vehicles") end
end

Probes.rideshot = function(_, args)
	-- H16: the first vehicle with riders, filmed from its side and above; each rider's spot on the hull printed
	-- (local to the baseplate: ahead, left, up) and what is under his feet.
	local tag = args[2] or "h16_ride"
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		local unit = soldier.TW_Ride
		if unit and IsValid(unit.Baseplate) then
			local plate = unit.Baseplate
			for _, rider in ipairs(ents.FindByClass("tw_soldier")) do
				if rider.TW_Ride == unit then
					local l = plate:WorldToLocal(rider:GetPos())
					local tr = util.TraceLine({ start = rider:GetPos() + Vector(0, 0, 10), endpos = rider:GetPos() - Vector(0, 0, 40), filter = rider })
					MsgN(string.format("[TW-ride] rider at %.0f %.0f %.0f on %s", l.x, l.y, l.z, IsValid(tr.Entity) and (tr.Entity:GetClass() .. " " .. tostring(tr.Entity.TW_Part or "")) or (tr.HitWorld and "world" or "air")))
				end
			end
			local mins, maxs = plate:OBBMins(), plate:OBBMaxs()
			MsgN(string.format("[TW-ride] hull %s plate box %.0f x %.0f", unit.Kind or "?", maxs.x - mins.x, maxs.y - mins.y))
			local at = unit.Pos + Vector(0, 0, 60)
			Film(at, at + plate:GetRight() * 320 + Vector(0, 0, 160), tag)
			return
		end
	end
	MsgN("[TW-ride] no riders right now")
end

Probes.settle = function()
	-- H23: a walking soldier and (if any) a rider turned like a physgun turns them; 1 s later (nothing else levels them),
	-- then through the real PhysgunDrop hook: upright, the rider back on his seat facing as he boarded.
	local walker, rider
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		if soldier.TW_Ride then rider = rider or soldier else walker = walker or soldier end
	end
	local function Show(tag, ent)
		if not IsValid(ent) then return end
		local a, l = ent:GetAngles(), ent:GetLocalAngles()
		MsgN(string.format("[TW-settle] %s %s ang %.0f %.0f %.0f local %.0f %.0f %.0f", tag, ent.TW_Ride and "rider" or "walker", a.p, a.y, a.r, l.p, l.y, l.r))
	end
	local ply = player.GetHumans()[1] or NULL
	for _, ent in ipairs({ walker, rider }) do
		if IsValid(ent) then
			ent:SetAngles(ent:GetAngles() + Angle(60, 90, -45))
			Show("held", ent)
		end
	end
	if not rider then MsgN("[TW-settle] no rider right now") end
	timer.Simple(1, function()
		for _, ent in ipairs({ walker, rider }) do
			if IsValid(ent) then
				Show("1 s later", ent)
				hook.Run("PhysgunDrop", ply, ent)
				Show("dropped", ent)
				if ent.TW_RideAt then MsgN(string.format("[TW-settle] seat %.0f from where he boarded, yaw wanted %.0f", ent:GetLocalPos():Distance(ent.TW_RideAt), ent.TW_RideYaw or -1)) end
			end
		end
	end)
end

Probes.playerbait = function()
	-- H24 / H21: the first human, seated in a pod on open ground ~2500 u in front of a live vehicle whose side he has
	-- provoked (TW.Provoke, as killing three of its units would), no god mode: his health, the damage he takes (by whom)
	-- and whether he dies, over 55 s. Run `gunnery live` with it for the shots fired at him.
	local ply = player.GetHumans()[1]
	if not IsValid(ply) then MsgN("[TW-bait] needs a human") return end
	local unit
	for _, u in ipairs(TW.Units.List) do if u.Alive and u.Activated and IsValid(u.Baseplate) and IsValid(u.Base) then unit = u break end end
	if not unit then MsgN("[TW-bait] no live vehicle") return end
	if not ply:Alive() then ply:Spawn() end
	ply:GodDisable()
	ply:SetHealth(100)
	for _ = 1, 3 do TW.Provoke(ply, unit.Base, true) end
	local plate = unit.Baseplate
	local at
	for _, turn in ipairs({ 0, 30, -30, 60, -60, 90, -90 }) do
		local dir = plate:GetForward()
		dir:Rotate(Angle(0, turn, 0))
		local x, y = unit.Pos.x + dir.x * 2500, unit.Pos.y + dir.y * 2500
		local z = TW.Units.GroundAt(x, y, unit.Pos.z)
		if z and util.IsInWorld(Vector(x, y, z + 40)) then
			local sight = util.TraceLine({ start = unit.Pos + Vector(0, 0, 80), endpos = Vector(x, y, z + 50), mask = MASK_SOLID_BRUSHONLY })
			if not sight.Hit then at = Vector(x, y, z) break end
		end
	end
	if not at then MsgN("[TW-bait] no open ground in sight of the vehicle") return end
	local pod = ents.Create("prop_vehicle_prisoner_pod")
	pod:SetModel("models/nova/airboat_seat.mdl")
	pod:SetKeyValue("vehiclescript", "scripts/vehicles/prisoner_pod.txt")
	pod:SetPos(at + Vector(0, 0, 4))
	pod:Spawn()
	ply:SetMoveType(MOVETYPE_WALK)
	ply:EnterVehicle(pod)
	MsgN(string.format("[TW-bait] seated %d u from %s (%s), provoked %d s", math.floor(at:Distance(unit.Pos)), tostring(unit.Entry and unit.Entry.Name), unit.Base:GetFactionName(), math.floor(TW.AggroLeft(ply, unit.Base))))
	local taken, died = {}, 0
	hook.Add("EntityTakeDamage", "TW_Bait", function(ent, info)
		if ent ~= ply then return end
		local attacker = info:GetAttacker()
		local who = IsValid(attacker) and (attacker.TW_Unit and "vehicle" or attacker:GetClass()) or "?"
		taken[who] = (taken[who] or 0) + info:GetDamage()
	end)
	hook.Add("PlayerDeath", "TW_Bait", function(victim) if victim == ply then died = died + 1 end end)
	for i = 1, 5 do
		timer.Simple(i * 11, function()
			if not IsValid(ply) then return end
			local parts = {}
			for who, dmg in pairs(taken) do parts[#parts + 1] = who .. " " .. math.floor(dmg) end
			MsgN(string.format("[TW-bait] t%d hp %d alive %s deaths %d damage {%s} target of %s", i * 11, ply:Health(), tostring(ply:Alive()), died, table.concat(parts, ", "), tostring(unit.Target and unit.Target.Ply == ply)))
			if i == 5 then
				hook.Remove("EntityTakeDamage", "TW_Bait")
				hook.Remove("PlayerDeath", "TW_Bait")
				if IsValid(pod) then pod:Remove() end
				ply:GodEnable()
			end
		end)
	end
end

Probes.seatview = function()
	-- The first human seated in a pod where they stand: after 3 s (two sight scans), the soldiers 2500-5000 u away that
	-- animate and those frozen (TW_Far), then the human is set back on foot (H20: no animations seen from a vehicle).
	local ply = player.GetHumans()[1]
	if not IsValid(ply) then MsgN("[TW-seat] needs a human") return end
	if not ply:Alive() then ply:Spawn() end
	ply:SetMoveType(MOVETYPE_WALK)
	local pod = ents.Create("prop_vehicle_prisoner_pod")
	if not IsValid(pod) then return end
	pod:SetModel("models/nova/airboat_seat.mdl")
	pod:SetKeyValue("vehiclescript", "scripts/vehicles/prisoner_pod.txt")
	local at = ply:GetPos()
	local soldiers = ents.FindByClass("tw_soldier")
	if #soldiers > 0 then -- 3500 u from a soldier, on open ground the world allows
		local from = soldiers[math.random(#soldiers)]:GetPos()
		for _ = 1, 12 do
			local angle = math.random() * 6.2832
			local x, y = from.x + math.cos(angle) * 3500, from.y + math.sin(angle) * 3500
			local z = TW.Units.GroundAt(x, y, from.z)
			if z and util.IsInWorld(Vector(x, y, z + 40)) then at = Vector(x, y, z) break end
		end
	end
	local ground = TW.Units.GroundAt(at.x, at.y, at.z) or at.z
	ply:SetPos(Vector(at.x, at.y, ground + 4))
	pod:SetPos(Vector(at.x, at.y, ground + 4))
	pod:Spawn()
	ply:EnterVehicle(pod)
	timer.Simple(3, function()
		local bands = { { 2500, 5000, 0, 0 }, { 5000, 8000, 0, 0 } } -- { from, to, animated, frozen }
		local eye = IsValid(ply) and ply:EyePos()
		for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
			local dist = eye and soldier:GetPos():Distance(eye)
			for _, band in ipairs(bands) do
				if dist and dist > band[1] and dist < band[2] then
					if soldier.TW_Far then band[4] = band[4] + 1 else band[3] = band[3] + 1 end
				end
			end
		end
		MsgN(string.format("[TW-ledger] H20 seated: 2500-5000 u: %d animated, %d frozen; 5000-8000 u: %d animated, %d frozen (in vehicle %s)",
			bands[1][3], bands[1][4], bands[2][3], bands[2][4], tostring(IsValid(ply) and ply:InVehicle())))
		if IsValid(ply) then ply:ExitVehicle() end
		if IsValid(pod) then pod:Remove() end
	end)
end

Probes.sam = function()
	-- Drives the SAM site once (sv_emplace.lua kind aa): a side that builds emplacements is told it has seen a hostile
	-- aircraft, gets a post on its held cell nearest its HQ (where its squads stand, the work crew), builds at once (the
	-- cover wait skipped); once its gunner is seated, the site launches at a stand-in aircraft (a frozen prop in the air).
	local expand, em, sectors, inf = TW.Expand, TW.Emplace, TW.Sectors, TW.Infantry
	if not (expand and em and sectors and sectors.N > 0) then MsgN("[TW-live] sam: needs a war") return end
	local side
	for _, base in ipairs(TW.ActiveBases()) do if #TW.Doctrine.Of(base).Nests > 0 then side = base end end
	if not side then MsgN("[TW-live] sam: no side builds emplacements") return end
	local cell, home, best = nil, side:GetPos(), math.huge
	for i = 1, sectors.N do
		local dist = sectors.Owner[i] == side and sectors.OutwardYaw(i, side) and sectors.Spot[i]:Distance(home)
		if dist and dist < best then cell, best = i, dist end
	end
	if not cell then MsgN("[TW-live] sam: no held frontier cell") return end
	side:SetPoints(side:GetPoints() + 1000)
	em.AirSeen[side] = CurTime()
	expand.Build(side, cell)
	local post = expand.Posts[#expand.Posts]
	local perPost = expand.PER_POST
	expand.PER_POST = 0
	em.BuildPass()
	expand.PER_POST = perPost
	local rec
	for _, other in ipairs(em.List) do if other.Post == post and other.Kind == "aa" then rec = other end end
	local crew = TW.Fort.Crew(inf.Squads, side, post.Pos, expand.POST_R + 300, TW.BasesHostile)
	MsgN(string.format("[TW-live] sam: %s post %.0f u from HQ, crew %s, SAM site %s (%s)", side:GetFactionName(), best, crew and ("squad " .. crew.Id) or "none",
		rec and "built" or "not built", rec and IsValid(rec.Ent) and rec.Ent:GetModel() or "-"))
	if not rec then return end
	timer.Simple(14, function()
		local gunner = rec.Gunner
		if not (IsValid(gunner) and IsValid(rec.Ent)) then MsgN("[TW-live] sam: after 14 s no gunner") return end
		local at = rec.Ent:GetPos() + Vector(1800, 0, 1400)
		local plane = ents.Create("prop_physics")
		plane:SetModel("models/props_c17/oildrum001.mdl")
		plane:SetPos(at)
		plane:Spawn()
		local ph = plane:GetPhysicsObject()
		if IsValid(ph) then ph:EnableMotion(false) end
		local fake = { Key = plane, Ent = plane, Value = 300, P = plane:WorldSpaceCenter() }
		local targets, hostile = inf.ATTargets, inf.ATHostile
		inf.ATTargets = function() return { fake } end
		inf.ATHostile = function(squad, t) if t == fake then return true end return hostile(squad, t) end
		local booms = 0
		hook.Add("TW_ATDetonated", "TW_LiveSam", function(missile) if missile.Target == fake then booms = booms + 1 end end)
		local points, live = side:GetPoints(), #inf.Missiles
		rec.NextFire = 0
		em.Launch(rec, gunner, CurTime())
		MsgN(string.format("[TW-live] sam: gunner %.0f u from seat, manned %s; launched %d, paid %d", gunner:GetPos():Distance(rec.Seat),
			tostring(gunner.TW_Manned == true), #inf.Missiles - live, points - side:GetPoints()))
		inf.ATTargets, inf.ATHostile = targets, hostile
		timer.Simple(8, function()
			hook.Remove("TW_ATDetonated", "TW_LiveSam")
			MsgN(string.format("[TW-live] sam: after 8 s the missile detonated %d, stand-in %s", booms, IsValid(plane) and "still there" or "gone"))
			if IsValid(plane) then plane:Remove() end
		end)
	end)
end

Probes.gunpost = function()
	-- Drives the vehicle-library emplacement once (sv_emplace.lua kind dupe): a side whose doctrine lists one gets a post
	-- near its HQ and builds its whole list at once (the cover wait skipped); reports the pasted gun after 30 s.
	local expand, em, sectors = TW.Expand, TW.Emplace, TW.Sectors
	if not (expand and em and sectors and sectors.N > 0) then MsgN("[TW-live] gunpost: needs a war") return end
	local side
	for _, base in ipairs(TW.ActiveBases()) do -- a side naming its own emplacement first (roster role static)
		if #em.OwnDupes(base) > 0 then side = base end
	end
	for _, base in ipairs(TW.ActiveBases()) do
		for _, kind in ipairs(TW.Doctrine.Of(base).Nests) do if kind == "dupe" and not side then side = base end end
	end
	if not side then MsgN("[TW-live] gunpost: no side builds a gun emplacement") return end
	local choices = #em.OwnDupes(side) > 0 and em.OwnDupes(side) or TW.Vehicles.Emplacements()
	local names = {}
	for _, entry in ipairs(choices) do names[#names + 1] = tostring(entry.Name) end
	local home, cell, best = side:GetPos(), nil, math.huge
	for i = 1, sectors.N do
		local dist = sectors.Owner[i] == side and sectors.OutwardYaw(i, side) and sectors.Spot[i]:Distance(home)
		if dist and dist < best then cell, best = i, dist end
	end
	if not cell then MsgN("[TW-live] gunpost: no held frontier cell") return end
	side:SetPoints(side:GetPoints() + 3000)
	expand.Build(side, cell)
	local post = expand.Posts[#expand.Posts]
	local perPost = expand.PER_POST
	expand.PER_POST = 0
	for _ = 1, #TW.Doctrine.Of(side).Nests + 1 do em.BuildPass() end
	expand.PER_POST = perPost
	local rec
	for _, other in ipairs(em.List) do if other.Post.Owner == side and other.Kind == "dupe" then rec = other end end -- one per side: at any of its posts
	MsgN(string.format("[TW-live] gunpost: %s, installed emplacements: %s; units %d of %d, queue %d; dupe record %s (%s)", side:GetFactionName(),
		table.concat(names, ", "), TW.Units.Count(), TW.Gov.MaxUnits(), #TW.Vehicles.Queue, tostring(rec ~= nil), rec and tostring(rec.Entry.Name) or "-"))
	if not rec then return end
	timer.Simple(30, function()
		local unit = rec.Unit
		MsgN(string.format("[TW-live] gunpost: after 30 s: unit %s, static %s, activated %s, alive %s, %.0f u from its post, moved %.0f u, target %s, failed %s",
			unit and tostring(unit.Id) or "none", tostring(unit and unit.Static), tostring(unit and unit.Activated), tostring(unit and unit.Alive),
			unit and unit.Pos and unit.Pos:Distance(rec.Post.Pos) or -1, unit and unit.Pos and unit.SpawnPos and unit.Pos:Distance(unit.SpawnPos) or -1,
			tostring(unit and unit.Target and (unit.Target.Unit and "vehicle" or "yes") or "none"), tostring(rec.Failed == true)))
	end)
end

Probes.depot = function()
	-- Forward depots (sv_resupply.lua): a stocked post away from its HQ is a depot of its side, not of the enemy, not
	-- once out of stock, and serving spends its stock.
	local expand, r, sectors = TW.Expand, TW.Resupply, TW.Sectors
	local sides = TW.ActiveBases()
	if not (expand and r and sectors and sectors.N > 0 and #sides >= 2) then MsgN("[TW-live] depot: needs a war with two sides") return end
	local a, b = sides[1], sides[2]
	local radius = TW.CV.ResupplyRadius:GetFloat()
	local cell
	for i = 1, sectors.N do
		if not cell and sectors.Owner[i] == a and sectors.Spot[i]:Distance(a:GetPos()) > radius * 2 then cell = i end
	end
	if not cell then MsgN("[TW-live] depot: A holds no cell away from its HQ") return end
	a:SetPoints(a:GetPoints() + expand.POST_COST)
	expand.Build(a, cell)
	local post = expand.Posts[#expand.Posts]
	post.Stock = 100
	local function hostileTo(side) return function(base) return base ~= side and TW.BasesHostile(side, base) end end
	local at = post.Pos + Vector(40, 0, 20)
	local own, ownDepot = r.DepotFor(at, hostileTo(a), radius * radius)
	local enemy = r.DepotFor(at, hostileTo(b), radius * radius)
	local stock = post.Stock
	r.Charge(ownDepot)
	local charged = stock - post.Stock
	post.Stock = 0
	local dry = r.DepotFor(at, hostileTo(a), radius * radius)
	MsgN(string.format("[TW-live] depot: GMod IsValid %s, contested %s; at the post A gets %s (%s), B gets %s; one vehicle spends %d; dry post serves %s",
		tostring(IsValid(post)), tostring(post:GetContested()), own == a and "its own side" or tostring(own), ownDepot == post and "the post" or "not the post",
		tostring(enemy), charged, tostring(dry ~= nil)))
end

Probes.watch = function(ply)
	-- The spectator view on the first human: start, follow the next fight, report what the camera holds and whether
	-- sides still count them hostile, then put them back (sv_watch.lua).
	local host = IsValid(ply) and ply or player.GetHumans()[1]
	if not (IsValid(host) and TW.Watch) then MsgN("[TW-live] watch: no player") return end
	local before = host:GetPos()
	TW.Watch.Next(host)
	local target = host:GetObserverTarget()
	MsgN(string.format("[TW-live] watch: mode %d, following %s, ignored %s", host:GetObserverMode(), IsValid(target) and target:GetClass() or "nothing", tostring(TW.IgnoresPlayer(host))))
	TW.Watch.Stop(host)
	MsgN(string.format("[TW-live] watch: stopped, mode %d, back within %.0f u, alive %s", host:GetObserverMode(), host:GetPos():Distance(before), tostring(host:Alive())))
end

Probes.pastetest = function(ply, args)
	-- Pastes a crewed library tank as the host player through AdvDupe2 (the path a player's own paste takes) and
	-- measures what the owner sees broken: crew links, gun-ammo links, convex armour, entity data. "bare" switches
	-- TW's global CPPI wrapper off for that paste, so the two runs say whether TW is involved.
	local host = IsValid(ply) and ply or player.GetHumans()[1]
	if not (IsValid(host) and AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Paste) then MsgN("[TW-live] pastetest: no player or AdvDupe2") return end
	local pick
	if args[2] == "file" then -- a player's own dupe file under data/: pastetest file advdupe2/<path>.txt
		local relPath = table.concat(args, " ", 3)
		pick = { Name = relPath, File = relPath, Root = "DATA" }
	end
	for _, libEntry in pairs(TW.Vehicles.Library or {}) do if not pick and libEntry.Name == "T-85M" then pick = libEntry end end
	for _, libEntry in pairs(TW.Vehicles.Library or {}) do if not pick and libEntry.Role == "MBT" then pick = libEntry end end
	local raw = pick and file.Read(pick.File or pick.ID, pick.Root or "DATA")
	local dupe = raw and TW.Codec.Decode(raw)
	if not dupe then MsgN("[TW-live] pastetest: no dupe") return end
	local bare = args[2] == "bare"
	local entityMeta, guards = FindMetaTable("Entity"), TW.ACFGuards
	local wrapped = bare and guards and guards.CPPIOriginal and entityMeta.CPPISetOwner == guards.CPPIGuarded
	if wrapped then entityMeta.CPPISetOwner = guards.CPPIOriginal end
	local where = host:GetPos() + host:GetForward() * 700 + Vector(0, 0, 80)
	local ok, created = pcall(AdvDupe2.duplicator.Paste, host, dupe.Entities, dupe.Constraints or {}, where, Angle(0, host:EyeAngles().y, 0), nil, true)
	if wrapped then entityMeta.CPPISetOwner = guards.CPPIGuarded end
	if not ok then MsgN("[TW-live] pastetest: paste error " .. tostring(created)) return end
	timer.Simple(3, function()
		local report = { Dupe = pick.Name, Bare = bare, Ents = 0, Crews = 0, CrewsUnlinked = 0, Guns = 0, GunsNoAmmo = 0, Convexes = 0,
			DefaultConvexes = 0, NoEntityMods = 0, NotOwned = 0, ArmorMeshMods = 0 }
		for _, ent in pairs(created or {}) do
			if IsValid(ent) then
				report.Ents = report.Ents + 1
				local className = ent:GetClass()
				if className == "acf_crew" then report.Crews = report.Crews + 1 if not next(ent.Targets or {}) then report.CrewsUnlinked = report.CrewsUnlinked + 1 end end
				if className == "acf_gun" then report.Guns = report.Guns + 1 if not next(ent.Crates or {}) then report.GunsNoAmmo = report.GunsNoAmmo + 1 end end
				local volMesh = ent.ACF_Volumetric_Mesh
				for _, convex in ipairs(volMesh and volMesh.Convexes or {}) do
					report.Convexes = report.Convexes + 1
					if convex.Material == nil or convex.Material == "Default" then report.DefaultConvexes = report.DefaultConvexes + 1 end
				end
				if not ent.EntityMods or not next(ent.EntityMods) then report.NoEntityMods = report.NoEntityMods + 1 end
				if ent.EntityMods and ent.EntityMods.ACF_ArmorMesh then report.ArmorMeshMods = report.ArmorMeshMods + 1 end
				if ent.CPPIGetOwner and ent:CPPIGetOwner() ~= host then report.NotOwned = report.NotOwned + 1 end
			end
		end
		file.CreateDir("tw_live")
		file.Write("tw_live/pastetest" .. (bare and "_bare" or "") .. ".json", util.TableToJSON(report, true))
		MsgN("[TW-live] pastetest written")
		-- Dupe entities that did not come out, with the factory's reason (ACF returns nil + why instead of throwing).
		report.Missing = {}
		for idx, dupeEnt in pairs(dupe.Entities) do
			if not IsValid(created and created[idx]) and #report.Missing < 15 then
				local why = "?"
				local entClass = duplicator.FindEntityClass(dupeEnt.Class)
				if entClass and entClass.Func then
					local ctorArgs = {}
					for i, key in ipairs(entClass.Args or {}) do
						if key == "Pos" or key == "pos" then ctorArgs[i] = where elseif key == "Angle" or key == "Ang" or key == "ang" then ctorArgs[i] = Angle()
						elseif key == "Data" then ctorArgs[i] = dupeEnt else ctorArgs[i] = dupeEnt[key] end
					end
					local spawnOk, spawned, spawnWhy = pcall(entClass.Func, host, unpack(ctorArgs, 1, #(entClass.Args or {})))
					why = spawnOk and (IsValid(spawned) and "spawns fine on its own" or tostring(spawnWhy)) or ("error: " .. tostring(spawned))
					if spawnOk and IsValid(spawned) then spawned:Remove() end
				else why = "no duplicator class" end
				report.Missing[#report.Missing + 1] = { Index = idx, Class = dupeEnt.Class, Why = why:sub(1, 200) }
			end
		end
		-- Links the dupe asks for that did not take: ask Link() itself why (engine -> gearboxes, gun -> crates).
		report.LinkRefusals = {}
		for idx, dupeEnt in pairs(dupe.Entities) do
			local ent, userData = created and created[idx], dupeEnt.ACF_UserData
			if IsValid(ent) and type(userData) == "table" and ent.Link and #report.LinkRefusals < 12 then
				for _, field in ipairs({ "Gearboxes", "Crates", "FuelTanks", "Engines" }) do
					for _, tIdx in ipairs(type(userData[field]) == "table" and userData[field] or {}) do
						local target = created[tIdx]
						if not IsValid(target) then
							report.LinkRefusals[#report.LinkRefusals + 1] = { From = dupeEnt.Class, Field = field, Target = tIdx, Why = "target was not created" }
						else
							local linkOk, linkResult, linkMessage = pcall(ent.Link, ent, target)
							if not (linkOk and linkResult) then
								report.LinkRefusals[#report.LinkRefusals + 1] = { From = dupeEnt.Class, To = target:GetClass(), Field = field, Why = linkOk and tostring(linkMessage) or ("error: " .. tostring(linkResult)) }
							end
						end
					end
				end
			end
		end
		-- ACF's own verdict on the direct paste, to compare with the tool paste (pastes.json)
		for _, ent in pairs(created or {}) do
			if IsValid(ent) and ent:GetClass() == "acf_baseplate" and ACF and ACF.RunAllBaseplateAutotests then
				local autoOk, autoResults, autoFaults = pcall(ACF.RunAllBaseplateAutotests, ent)
				report.AutotestFaults, report.AutotestFailed = autoOk and autoFaults or -1, {}
				for _, test in ipairs(autoOk and autoResults or {}) do if not test.OK then report.AutotestFailed[test.Test.ID] = istable(test.Results) and #test.Results or 1 end end
			end
		end
		file.Write("tw_live/pastetest" .. (bare and "_bare" or "") .. ".json", util.TableToJSON(report, true))
		timer.Simple(30, function() for _, ent in pairs(created or {}) do if IsValid(ent) then ent:Remove() end end end)
	end)
end

Probes.design = function(ply, args)
	-- A chassis design on paste (ARSENAL.md A5/A7): pastes (TW's paster) T-85M and a design of it (Front x1.6) side by side and reports
	-- one front plate of each: its primitive size, its live volumetric mesh (convexes, Default ones) and its mass.
	local host = IsValid(ply) and ply or player.GetHumans()[1]
	if not (IsValid(host) and TW.Paste and TW.Arsenal) then MsgN("[TW-live] design: no player, paster or arsenal") return end
	local pick
	local want = string.gsub(args[2] or "T-85M", "_", " ") -- '_' for a space: the live channel sends plain tokens
	for _, libEntry in pairs(TW.Vehicles.Library or {}) do if libEntry.Name == want and not libEntry.Designed then pick = libEntry end end
	local chassis = pick and TW.Vehicles.Decode(pick)
	if not chassis then MsgN("[TW-live] design: no chassis") return end
	local factor = tonumber(args[3]) or 1.6
	-- args[4]: the kinetic share (A6), else stages untouched; args[5]: a front material (A5), e.g. NERA
	local design = TW.Arsenal.Design(chassis, { Front = factor, Ammo = tonumber(args[4]), Mat = args[5] and { Front = args[5] } or nil })
	local front
	for _, plate in ipairs(TW.Arsenal.Plates(chassis.Dupe)) do if plate.External and plate.Facing == "Front" then front = plate break end end
	if not front or design.Fallback then MsgN("[TW-live] design: no front plate or fallback " .. tostring(design.Fallback)) return end
	local yaw = Angle(0, host:EyeAngles().y, 0)
	local base = host:GetPos() + host:GetForward() * 900 + Vector(0, 0, 80)
	local made = {}
	for i, which in ipairs({ { "chassis", chassis.Dupe }, { "design", design.Dupe } }) do
		local list, err, job = TW.Paste.Run(which[2], base + host:GetRight() * (i * 500 - 750), yaw)
		if not list then MsgN("[TW-live] design: paste error " .. tostring(err)) return end
		made[which[1]] = job.Created
	end
	timer.Simple(4, function()
		for name, created in pairs(made) do
			local ent = created and created[front.Id]
			if IsValid(ent) then
				local mesh, convexes, default, material = ent.ACF_Volumetric_Mesh, 0, 0, "?"
				for _, convex in ipairs(mesh and mesh.Convexes or {}) do
					convexes = convexes + 1
					material = tostring(convex.Material)
					if convex.Material == nil or convex.Material == "Default" then default = default + 1 end
				end
				local size = ent.GetPrimSIZE and ent:GetPrimSIZE()
				local phys = ent:GetPhysicsObject()
				local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
				MsgN(string.format("[TW-live] design %s: front plate size %s, obb %.1f x %.1f x %.1f, convexes %d (%d Default, last %s), mass %.1f", name,
					tostring(size), maxs.x - mins.x, maxs.y - mins.y, maxs.z - mins.z, convexes, default, material, IsValid(phys) and phys:GetMass() or -1))
			else
				MsgN("[TW-live] design " .. name .. ": front plate did not paste")
			end
			local stages = {}
			for _, other in pairs(created or {}) do
				if IsValid(other) and other:GetClass() == "acf_ammo" then
					local typeName = istable(other.AmmoType) and other.AmmoType.ID or tostring(other.AmmoType)
					stages[#stages + 1] = tostring(typeName):match("([%w_]+)$") .. "@" .. tostring(other.AmmoStage)
				end
			end
			table.sort(stages)
			MsgN("[TW-live] design " .. name .. ": crates " .. (#stages > 0 and table.concat(stages, " ") or "none"))
			for _, other in pairs(created or {}) do if IsValid(other) then SafeRemoveEntityDelayed(other, 20) end end
		end
	end)
end

Probes.armor = function(ply, args)
	-- Volumetric armour audit: convexes left on the "Default" material are effectively unarmoured. "Lost" counts
	-- entities whose saved materials (ACF_ArmorMesh) name armour but whose live convexes are all Default: a restore
	-- that failed, as opposed to a dupe that never had armour data.
	local out = {}
	local function Audit(key, ent)
		local volMesh = ent.ACF_Volumetric_Mesh
		if not volMesh then return end
		local stats = out[key] or { Ents = 0, Convexes = 0, Default = 0, NoData = 0, Lost = 0 }
		out[key] = stats
		stats.Ents = stats.Ents + 1
		local defCount = 0
		for _, convex in ipairs(volMesh.Convexes or {}) do
			stats.Convexes = stats.Convexes + 1
			if convex.Material == nil or convex.Material == "Default" then stats.Default, defCount = stats.Default + 1, defCount + 1 end
		end
		local savedMesh = ent.EntityMods and ent.EntityMods.ACF_ArmorMesh
		if not savedMesh and not (ent.EntityMods and ent.EntityMods.ACF_Armor) then stats.NoData = stats.NoData + 1 end
		if savedMesh and savedMesh.Materials and defCount == #(volMesh.Convexes or {}) and defCount > 0 then
			for _, mat in pairs(savedMesh.Materials) do if mat ~= "Default" then stats.Lost = stats.Lost + 1 break end end
		end
	end
	for _, ent in ipairs(ents.GetAll()) do
		if ent.TW_Unit then Audit("tw", ent)
		else
			local owner = ent.CPPIGetOwner and ent:CPPIGetOwner()
			if IsValid(owner) and owner:IsPlayer() then Audit("player " .. owner:Nick(), ent) end
		end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/armor.json", util.TableToJSON(out, true))
	MsgN("[TW-live] armour audit written: data/tw_live/armor.json")
end

Probes.alloc = function(ply, args)
	-- Garbage per hook: every per-tick hook of every addon, KB allocated per second (a GC step inside a call can
	-- make one call negative; only growth is summed). Plus the whole heap's growth rate over the window.
	local saved, kbByHook, calls, seen = {}, {}, {}, {}
	local events = { "Think", "Tick", "PlayerTick", "SetupMove", "Move", "FinishMove", "PlayerPostThink", "ShouldCollide",
		"EntityTakeDamage", "OnEntityCreated", "PhysicsCollide", "PlayerThink", "ACF_OnDamageEntity", "EntityRemoved", "ACF_OnTick" }
	for _, eventName in ipairs(events) do
		if not seen[eventName] then
			seen[eventName] = true
			for name, fn in pairs(table.Copy(hook.GetTable()[eventName] or {})) do
				if isfunction(fn) and isstring(name) then -- object-keyed hooks are left alone (see the prof probe)
					local key = eventName .. " / " .. tostring(name)
					saved[#saved + 1] = { eventName, name, fn }
					hook.Add(eventName, name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local heapBefore = collectgarbage("count")
						local a, b, c, d, e, f = fn(...)
						local heapDelta = collectgarbage("count") - heapBefore
						if heapDelta > 0 then kbByHook[key] = (kbByHook[key] or 0) + heapDelta end
						calls[key] = (calls[key] or 0) + 1
						return a, b, c, d, e, f
					end)
				end
			end
		end
	end
	MarkWrappers(saved)
	local windowStart, heapStart, grown, heapLast = SysTime(), collectgarbage("count"), 0, collectgarbage("count")
	hook.Add("Tick", "TW_LiveAllocHeap", function()
		local heapNow = collectgarbage("count")
		if heapNow > heapLast then grown = grown + (heapNow - heapLast) end
		heapLast = heapNow
	end)
	timer.Simple(10, function()
		RestoreHooks(saved)
		hook.Remove("Tick", "TW_LiveAllocHeap")
		local wall = SysTime() - windowStart
		local out = {}
		for hookKey, totalKb in pairs(kbByHook) do out[#out + 1] = { Hook = hookKey, KBps = totalKb / wall, Calls = calls[hookKey] } end
		table.sort(out, function(first, second) return first.KBps > second.KBps end)
		while #out > 30 do table.remove(out) end
		local sum = 0
		for _, row in ipairs(out) do sum = sum + row.KBps end
		file.CreateDir("tw_live")
		file.Write("tw_live/alloc.json", util.TableToJSON({ HeapGrowthKBps = grown / wall, HooksKBps = sum, Top = out }, true))
		MsgN("[TW-live] alloc profile written")
	end)
end

Probes.gc = function(ply, args)
	-- GC probe: do Vector/Angle userdata carry finalizers, what one full collect costs, and a hitch A/B of the
	-- collector's step multiplier (default for W s, then 400 for W s; restored after). -> data/tw_live/gc.json
	local windowSec = tonumber(args[2]) or 90
	local function HasGC(metaName) local meta = FindMetaTable(metaName) return meta and meta.__gc ~= nil or false end
	local out = { VectorGC = HasGC("Vector"), AngleGC = HasGC("Angle"), EntityGC = HasGC("Entity"), HeapBeforeMB = math.floor(collectgarbage("count") / 1024) }
	local collectStart = SysTime()
	collectgarbage("collect")
	out.FullCollectMs = math.floor((SysTime() - collectStart) * 1000)
	out.HeapAfterMB = math.floor(collectgarbage("count") / 1024)
	local prevStepMul = collectgarbage("setstepmul", 200) collectgarbage("setstepmul", prevStepMul)
	out.StepMulDefault = prevStepMul
	local phase, lastStamp, abResults = 1, nil, { { Mul = prevStepMul, Over = 0, Worst = 0, Ticks = 0 }, { Mul = 400, Over = 0, Worst = 0, Ticks = 0 } }
	hook.Add("Tick", "TW_LiveGC", function()
		local now = SysTime()
		if lastStamp then
			local bucket, ms = abResults[phase], (now - lastStamp) * 1000
			bucket.Ticks = bucket.Ticks + 1
			if ms > 100 then bucket.Over = bucket.Over + 1 end
			if ms > bucket.Worst then bucket.Worst = math.floor(ms) end
		end
		lastStamp = now
	end)
	MsgN("[TW-live] gc probe: full collect " .. out.FullCollectMs .. " ms; A/B running " .. (windowSec * 2) .. " s")
	timer.Simple(windowSec, function()
		phase = 2
		collectgarbage("setstepmul", 400)
		timer.Simple(windowSec, function()
			hook.Remove("Tick", "TW_LiveGC")
			collectgarbage("setstepmul", prevStepMul)
			out.AB = abResults
			file.CreateDir("tw_live")
			file.Write("tw_live/gc.json", util.TableToJSON(out, true))
			MsgN("[TW-live] gc probe written")
		end)
	end)
end

Probes.gcspy = function(ply, args)
	-- Who calls collectgarbage (anything but "count"/no-op reads), how long it takes, and whether the slow ticks
	-- contained such a call or a heap drop. Wraps the global for W s (default 120). -> data/tw_live/gcspy.json
	local windowSec = tonumber(args[2]) or 120
	if TW.Patches.Installed("live_gcspy") then MsgN("[TW-live] gcspy already running") return end
	local orig = collectgarbage
	local calls, inTick, slow, lastStamp, lastHeap = {}, false, {}, nil, orig("count")
	local function Spy(opt, ...)
		if opt == "count" then return orig(opt, ...) end
		local callStart = SysTime()
		local a, b = orig(opt, ...)
		local ms = (SysTime() - callStart) * 1000
		local info = debug.getinfo(2, "Sl")
		local callKey = tostring(opt) .. " @ " .. (info and (info.short_src .. ":" .. (info.currentline or 0)) or "?")
		local callStats = calls[callKey] or { N = 0, Ms = 0, Worst = 0 }
		calls[callKey] = callStats
		callStats.N, callStats.Ms = callStats.N + 1, callStats.Ms + ms
		if ms > callStats.Worst then callStats.Worst = math.floor(ms) end
		inTick = inTick or ms > 20 and callKey
		return a, b
	end
	TW.Patches.Register({ Name = "live_gcspy", Get = function() return collectgarbage end,
		Set = function(replacement) collectgarbage = replacement end, Make = function() return Spy end })
	TW.Patches.Install("live_gcspy")
	hook.Add("Tick", "TW_LiveGCSpy", function()
		local now, heap = SysTime(), orig("count")
		if lastStamp and (now - lastStamp) > 0.1 then
			slow[#slow + 1] = { Ms = math.floor((now - lastStamp) * 1000), HeapMB = math.floor(heap / 1024), DropMB = math.floor((lastHeap - heap) / 1024), Call = inTick or nil }
		end
		lastStamp, lastHeap, inTick = now, heap, false
	end)
	MsgN("[TW-live] gcspy running " .. windowSec .. " s")
	timer.Simple(windowSec, function()
		hook.Remove("Tick", "TW_LiveGCSpy")
		TW.Patches.Restore("live_gcspy")
		local out = {}
		for callKey, callStats in pairs(calls) do out[#out + 1] = { Where = callKey, N = callStats.N, TotalMs = math.floor(callStats.Ms), Worst = callStats.Worst } end
		table.sort(out, function(first, second) return first.TotalMs > second.TotalMs end)
		file.CreateDir("tw_live")
		file.Write("tw_live/gcspy.json", util.TableToJSON({ Calls = out, Slow = slow }, true))
		MsgN("[TW-live] gcspy written")
	end)
end

Probes.baseplates = function(ply, args)
	-- Selection diagnosis (read only): every ACF baseplate with its solidity and the seat pods on it, and what each
	-- human's crosshair hits first and behind that. -> data/tw_live/baseplates.json
	local function Info(ent)
		if not IsValid(ent) then return nil end
		local owner = ent.CPPIGetOwner and ent:CPPIGetOwner()
		local phys = ent:GetPhysicsObject()
		return { Class = ent:GetClass(), Idx = ent:EntIndex(), Model = ent:GetModel(), TW = ent.TW_Unit ~= nil, War = TW.IsWarEntity and TW.IsWarEntity(ent),
			Owner = IsValid(owner) and (owner.Nick and owner:Nick() or owner:GetClass()) or tostring(owner), NotSolid = ent:IsSolid() == false,
			Solid = ent:GetSolid(), SolidFlags = ent:GetSolidFlags(), Group = ent:GetCollisionGroup(), NoDraw = ent:GetNoDraw(),
			Parent = IsValid(ent:GetParent()) and ent:GetParent():EntIndex() or nil, Frozen = IsValid(phys) and not phys:IsMotionEnabled() or nil,
			InvisTrace = ent.ACF_InvisibleToTrace, SolidMod = ent.SolidMod }
	end
	local out = { Plates = {}, Humans = {} }
	local pods = ents.FindByClass("prop_vehicle_prisoner_pod")
	for _, baseplate in ipairs(ents.FindByClass("acf_baseplate")) do
		local plateInfo = Info(baseplate)
		local seat = baseplate.ACF_GetUserVar and baseplate:ACF_GetUserVar("Seat")
		plateInfo.Seat = IsValid(seat) and seat:EntIndex() or tostring(seat)
		local phys = baseplate:GetPhysicsObject()
		local center = baseplate:WorldSpaceCenter()
		plateInfo.Size = baseplate.GetSize and tostring(baseplate:GetSize()) or nil
		plateInfo.OBB = tostring(baseplate:OBBMins()) .. " .. " .. tostring(baseplate:OBBMaxs())
		if IsValid(phys) then local aabbMin, aabbMax = phys:GetAABB() plateInfo.PhysAABB = tostring(aabbMin) .. " .. " .. tostring(aabbMax) plateInfo.PhysPos = tostring(phys:GetPos() - baseplate:GetPos()) end
		plateInfo.Custom = baseplate:GetSolidFlags()
		plateInfo.Rays = {}
		for _, dir in ipairs({ Vector(0, 0, 1), Vector(0, 0, -1), Vector(1, 0, 0), Vector(0, 1, 0) }) do
			local trace = util.TraceLine({ start = center + dir * 300, endpos = center - dir * 300, filter = function(candidate) return candidate == baseplate end }) -- the plate alone
			plateInfo.Rays[#plateInfo.Rays + 1] = (trace.Entity == baseplate and "plate") or (IsValid(trace.Entity) and trace.Entity:GetClass() .. "#" .. trace.Entity:EntIndex()) or (trace.HitWorld and "world") or "miss"
		end
		plateInfo.Pods = {}
		for _, pod in ipairs(pods) do
			if pod:GetParent() == baseplate or pod:GetPos():DistToSqr(baseplate:GetPos()) < 4 then plateInfo.Pods[#plateInfo.Pods + 1] = Info(pod) end
		end
		out.Plates[#out.Plates + 1] = plateInfo
	end
	-- Every scalable ACF entity: its size, the box ACF's own mesh for that scale spans, and its real physics box.
	local function Box(meshes)
		local lowest, highest = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
		for _, mesh in ipairs(meshes or {}) do
			for _, vertex in ipairs(mesh) do
				local point = isvector(vertex) and vertex or vertex.pos
				if point then lowest.x, lowest.y, lowest.z = math.min(lowest.x, point.x), math.min(lowest.y, point.y), math.min(lowest.z, point.z) highest.x, highest.y, highest.z = math.max(highest.x, point.x), math.max(highest.y, point.y), math.max(highest.z, point.z) end
			end
		end
		return lowest.x < math.huge and (tostring(lowest) .. " .. " .. tostring(highest)) or nil
	end
	out.Scalables = {}
	for _, ent in ipairs(ents.GetAll()) do
		if ent.IsScalable and ent.ScaleData and #out.Scalables < 40 then
			local scaleData, phys = ent.ScaleData, ent:GetPhysicsObject()
			local scalableRow = { Class = ent:GetClass(), Idx = ent:EntIndex(), Size = tostring(ent:GetSize()), Scale = tostring(ent:GetScale()), Path = scaleData.Path, Type = scaleData.Type }
			local meshOk, mesh = pcall(function() return scaleData:GetMesh(ent:GetScale()) end)
			scalableRow.Expected = meshOk and Box(mesh) or ("error " .. tostring(mesh))
			if IsValid(phys) then
				local aabbMin, aabbMax = phys:GetAABB()
				scalableRow.Phys = tostring(aabbMin) .. " .. " .. tostring(aabbMax)
				local convexes = phys.GetMeshConvexes and phys:GetMeshConvexes()
				scalableRow.Convexes = convexes and #convexes
				scalableRow.Real = convexes and Box(convexes)
				if convexes and ent:GetClass() == "acf_baseplate" then
					scalableRow.Each = {}
					for i, convex in ipairs(convexes) do scalableRow.Each[i] = #convex .. " verts " .. tostring(Box({ convex })) end
					scalableRow.Mass = phys:GetMass()
				end
			end
			scalableRow.MassCenterOverride = ent.ACF_MassCenterOverride and tostring(ent.ACF_MassCenterOverride) or nil
			scalableRow.Mods = {}
			for modName in pairs(ent.EntityMods or {}) do scalableRow.Mods[#scalableRow.Mods + 1] = tostring(modName) end
			scalableRow.Clips = ent.ClipData and #ent.ClipData or (ent.physclips and #ent.physclips) or nil
			scalableRow.Created = ent:GetCreationTime()
			scalableRow.Volumetric = ent.ACF_VolumetricMesh ~= nil or (ent.ACF and ent.ACF.VolumetricMesh ~= nil) or nil
			out.Scalables[#out.Scalables + 1] = scalableRow
		end
	end
	for _, ply in ipairs(player.GetHumans()) do
		local eyeTrace = ply:GetEyeTrace()
		local human = { Admin = ply:IsAdmin(), First = Info(eyeTrace.Entity), HitWorld = eyeTrace.HitWorld, Behind = {} }
		local filter = { ply }
		for _ = 1, 4 do
			local sightTrace = util.TraceLine({ start = ply:EyePos(), endpos = ply:EyePos() + ply:GetAimVector() * 32768, filter = filter })
			if not IsValid(sightTrace.Entity) then break end
			human.Behind[#human.Behind + 1] = Info(sightTrace.Entity)
			filter[#filter + 1] = sightTrace.Entity
		end
		if IsValid(eyeTrace.Entity) then
			human.CanTool = hook.Run("CanTool", ply, eyeTrace, "weld")
			human.CanPhysgun = hook.Run("PhysgunPickup", ply, eyeTrace.Entity)
		end
		out.Humans[#out.Humans + 1] = human
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/baseplates.json", util.TableToJSON(out, true))
	MsgN("[TW-live] baseplate diagnosis written")
end

Probes.war = function(ply, args)
	-- War placement diagnosis: bases and each human's aim point with their sky trace, contents, outdoors verdict and
	-- nearest nav node / piece; per nav piece: nodes, nodes under real sky, height range. -> data/tw_live/war.json
	local nav = TW.Nav
	local function SkyAt(atPos)
		local trace = util.TraceLine({ start = atPos + Vector(0, 0, 40), endpos = atPos + Vector(0, 0, 32768), mask = MASK_SOLID_BRUSHONLY })
		return { Hit = trace.Hit, HitSky = trace.HitSky, StartSolid = trace.StartSolid, HitZ = math.floor(trace.HitPos.z), Tex = trace.HitTexture,
			Contents = util.PointContents(atPos + Vector(0, 0, 24)), Outdoors = TW.Nav.Outdoors and TW.Nav.Outdoors(atPos) or "n/a" }
	end
	local function NavAt(atPos)
		local nearest = nav and nav.Ready and nav.Nearest(atPos)
		if not nearest then return nil end
		return { Comp = nav.Comp[nearest], Dry = nav.DryComp and nav.DryComp[nearest], NodeZ = math.floor(nav.Pos[nearest].z), Dist = math.floor(nav.Pos[nearest]:Distance(atPos)) }
	end
	local function Where(atPos) return { X = math.floor(atPos.x), Y = math.floor(atPos.y), Z = math.floor(atPos.z), Sky = SkyAt(atPos), Nav = NavAt(atPos) } end
	local out = { Map = game.GetMap(), NavSource = nav and nav.Source, NavCount = nav and nav.Count, Bases = {}, Humans = {}, Comps = {} }
	for _, base in ipairs(TW.ActiveBases()) do
		local baseRow = Where(base:GetPos())
		baseRow.Name = base:GetFactionName()
		out.Bases[#out.Bases + 1] = baseRow
	end
	for _, ply in ipairs(player.GetHumans()) do
		local eyeTrace = ply:GetEyeTrace()
		out.Humans[#out.Humans + 1] = { Feet = Where(ply:GetPos()), Aim = eyeTrace and eyeTrace.Hit and Where(eyeTrace.HitPos) or nil, AimSky = eyeTrace and eyeTrace.HitSky }
	end
	if nav and nav.Ready then
		local comps, stride = {}, math.max(1, math.floor(nav.Count / 3000))
		for nodeIndex = 1, nav.Count, stride do
			local comp = nav.Comp[nodeIndex]
			if comp then
				local compStats = comps[comp]
				if not compStats then compStats = { Comp = comp, N = 0, Sky = 0, MinZ = math.huge, MaxZ = -math.huge } comps[comp] = compStats end
				local nodePos = nav.Pos[nodeIndex]
				compStats.N, compStats.MinZ, compStats.MaxZ = compStats.N + 1, math.min(compStats.MinZ, math.floor(nodePos.z)), math.max(compStats.MaxZ, math.floor(nodePos.z))
				if TW.Nav.Outdoors and TW.Nav.Outdoors(nodePos) then compStats.Sky = compStats.Sky + 1 end
			end
		end
		for _, compStats in pairs(comps) do out.Comps[#out.Comps + 1] = compStats end
		table.sort(out.Comps, function(first, second) return first.N > second.N end)
		while #out.Comps > 12 do table.remove(out.Comps) end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/war.json", util.TableToJSON(out, true))
	MsgN("[TW-live] war diagnosis written")
end

Probes.calib = function(ply, args)
	-- Engine call costs in this game (dev/docs/BENCH.md): microseconds and KB of garbage per call for the calls TW makes,
	-- on a live TW vehicle when there is one (else any prop), plus the repeatable AIO controller calls. The bench
	-- (dev/tools/bench/tw_bench.lua --calib) turns its call counts into milliseconds with these. One burst of ~30-80 ms.
	local iterations = tonumber(args[2]) or 2000
	local unit
	for _, candidate in ipairs(TW.Units and TW.Units.All() or {}) do if candidate.Alive and candidate.Activated and IsValid(candidate.Baseplate) then unit = candidate break end end
	local target = unit and unit.Baseplate
	if not IsValid(target) then for _, candidate in ipairs(ents.FindByClass("prop_physics")) do target = candidate break end end
	if not IsValid(target) then MsgN("[TW-live] calib: no TW vehicle or prop to measure on") return end
	local phys = target:GetPhysicsObject()
	local origin = target:GetPos()
	local lineTrace = { start = origin + Vector(0, 0, 60), endpos = origin + Vector(600, 0, 60), mask = MASK_SOLID, output = {} }
	local hullTrace = { start = origin + Vector(0, 0, 60), endpos = origin + Vector(600, 0, 60), mins = Vector(-60, -60, 0), maxs = Vector(60, 60, 60), mask = MASK_SOLID, output = {} }
	local offset = Vector(10, 0, 0)
	local cases = {
		{ "GetPos", function() return target:GetPos() end },
		{ "GetVelocity", function() return target:GetVelocity() end },
		{ "GetAngles", function() return target:GetAngles() end },
		{ "GetForward", function() return target:GetForward() end },
		{ "LocalToWorld", function() return target:LocalToWorld(offset) end },
		{ "GetClass", function() return target:GetClass() end },
		{ "GetPhysicsObject", function() return target:GetPhysicsObject() end },
		{ "Phys.GetMass", function() return phys:GetMass() end },
		{ "Phys.IsMotionEnabled", function() return phys:IsMotionEnabled() end },
		{ "util.TraceLine", function() return util.TraceLine(lineTrace) end },
		{ "util.TraceHull", function() return util.TraceHull(hullTrace) end },
		{ "util.PointContents", function() return util.PointContents(origin) end },
		{ "Vector", function() return Vector(1, 2, 3) end },
		{ "Angle", function() return Angle(1, 2, 3) end },
		{ "player.GetAll", function() return player.GetAll() end },
	}
	if unit and IsValid(unit.Ctrl) and unit.T then
		local ctrl, unitState = unit.Ctrl, unit.T
		cases[#cases + 1] = { "ProcessTurrets", function() return ctrl:ProcessTurrets(unitState, unitState.HitPos or origin) end, 40 }
		cases[#cases + 1] = { "ProcessDrivetrain", function() return ctrl:ProcessDrivetrain(unitState) end, 40 }
	end
	local out = { On = unit and "TW vehicle" or "prop", N = iterations, Costs = {} }
	local empty = function() end
	local loopStart = SysTime()
	for _ = 1, iterations do empty() end
	local loopOverhead = (SysTime() - loopStart) / iterations
	for _, caseDef in ipairs(cases) do
		local name, fn, reps = caseDef[1], caseDef[2], caseDef[3] or iterations
		collectgarbage("stop") -- restarted on every path: a throwing case must not leave the server's GC off
		local heapStart, timeStart = collectgarbage("count"), SysTime()
		local ok, err = pcall(function() for _ = 1, reps do fn() end end)
		local elapsed, grownKb = SysTime() - timeStart, collectgarbage("count") - heapStart
		collectgarbage("restart")
		out.Costs[name] = ok and { Us = math.max(elapsed / reps - loopOverhead, 0) * 1e6, KB = grownKb / reps } or { Error = tostring(err):sub(1, 200) }
	end
	-- The bench reads this as a Lua table (no JSON parser there).
	local lines = { "return {" }
	for name, costRow in pairs(out.Costs) do lines[#lines + 1] = string.format("[%q] = { Us = %.4f, KB = %.5f },", name, costRow.Us, costRow.KB) end
	lines[#lines + 1] = "}"
	file.CreateDir("tw_live")
	file.Write("tw_live/calib.txt", table.concat(lines, "\n"))
	file.Write("tw_live/calib.json", util.TableToJSON(out, true))
	MsgN("[TW-live] calib written (" .. out.On .. ")")
end

-- soldierdmg: on the soldier nearest a human, which EntityTakeDamage hooks block 1 point of world damage (asked by
-- name), whether a real 1-point hit lowers its health, and what a shot from the human's eyes at its chest hits.
Probes.soldierdmg = function(ply, args)
	local host = player.GetHumans()[1]
	local best, bestDistSq
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		local distSq = IsValid(host) and soldier:GetPos():DistToSqr(host:GetPos()) or 0
		if not bestDistSq or distSq < bestDistSq then best, bestDistSq = soldier, distSq end
	end
	local out = { Soldier = IsValid(best) and tostring(best) or nil, Dist = bestDistSq and math.floor(math.sqrt(bestDistSq)) or nil, Blocks = {} }
	if IsValid(best) then
		local function Dmg()
			local damageInfo = DamageInfo()
			damageInfo:SetDamage(1) damageInfo:SetDamageType(DMG_BULLET) damageInfo:SetAttacker(game.GetWorld()) damageInfo:SetInflictor(game.GetWorld())
			damageInfo:SetDamagePosition(best:WorldSpaceCenter())
			return damageInfo
		end
		for name, fn in pairs(hook.GetTable().EntityTakeDamage or {}) do
			local ok, verdict = pcall(fn, best, Dmg())
			if not ok or verdict ~= nil then out.Blocks[#out.Blocks + 1] = tostring(name) .. " -> " .. tostring(ok and verdict or "error") end
		end
		out.HealthBefore = best:Health()
		best:TakeDamageInfo(Dmg())
		out.HealthAfter = IsValid(best) and best:Health() or "removed"
		out.Squad = best.TW_Squad ~= nil
		out.InOwnSafe = best.TW_Squad and TW.InSafeZone(best.TW_Squad.Base, best:GetPos()) or false
		out.Solid, out.Group, out.Far = best:GetSolid(), best:GetCollisionGroup(), best.TW_Far
		if IsValid(host) then
			local shotTrace = util.TraceLine({ start = host:EyePos(), endpos = best:WorldSpaceCenter(), filter = host, mask = MASK_SHOT })
			out.Shot = { Hit = tostring(shotTrace.Entity), HitGroup = shotTrace.HitGroup, Fraction = shotTrace.Fraction }
			local hullTrace = util.TraceHull({ start = host:EyePos(), endpos = best:WorldSpaceCenter(), filter = host, mask = MASK_SHOT_HULL,
				mins = Vector(-2, -2, -2), maxs = Vector(2, 2, 2) })
			out.HullShot = tostring(hullTrace.Entity)
		end
		-- A shot from 150 u beside it at chest height: what a trace hits, and whether a real engine bullet lowers health.
		local chest = best:GetPos() + Vector(0, 0, 45)
		local from = chest + best:GetRight() * 150
		local nearTrace = util.TraceLine({ start = from, endpos = chest, mask = MASK_SHOT })
		out.NearShot = { Hit = tostring(nearTrace.Entity), HitGroup = nearTrace.HitGroup, Fraction = nearTrace.Fraction }
		local gun = ents.Create("prop_physics")
		gun:SetModel("models/hunter/blocks/cube025x025x025.mdl")
		gun:SetPos(from) gun:Spawn() gun:SetNoDraw(true) gun:SetNotSolid(true)
		local healthBefore = best:Health()
		gun:FireBullets({ Src = from, Dir = (chest - from):GetNormalized(), Num = 1, Damage = 5, Spread = Vector(0, 0, 0),
			Attacker = game.GetWorld(), IgnoreEntity = gun, Tracer = 0 })
		gun:Remove()
		out.BulletHealth = { Before = healthBefore, After = IsValid(best) and best:Health() or "removed" }
		-- ACF damages only entities with a physics object (ACF.Check): report it, and ACF's own answer.
		out.Phys = IsValid(best:GetPhysicsObject())
		out.ACFCheck = ACF and ACF.Check and tostring(ACF.Check(best)) or "no ACF"
		if args[2] == "shadow" and not out.Phys then
			best:PhysicsInitShadow(false, false)
			out.ShadowPhys = IsValid(best:GetPhysicsObject())
			out.ShadowACFCheck = ACF and ACF.Check and tostring(ACF.Check(best, true)) or "no ACF"
			out.ShadowSoldier = tostring(best)
		end
		if args[2] == "shadow" then -- soldiers spawned before tw_soldier gave itself a shadow
			out.Shadowed = 0
			for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
				if not IsValid(soldier:GetPhysicsObject()) then soldier:PhysicsInitShadow(false, false) out.Shadowed = out.Shadowed + 1 end
			end
		end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/soldierdmg.json", util.TableToJSON(out, true))
	MsgN("[TW-live] soldierdmg written")
end

-- entthink: what scripted entities cost per game second in their own per-tick methods (entity Think, NextBot
-- behaviour and body update), which hook profiles cannot see. Each live entity's methods are wrapped with a timer for
-- 5 s and then restored to exactly what its table held (nil where the method was inherited).
Probes.entthink = function(ply, args)
	-- GMod copies a class's methods into each entity's own table at spawn, so each live entity is wrapped.
	local methods = { "Think", "BehaveUpdate", "BodyUpdate", "PhysicsSimulate", "PhysicsUpdate" }
	local stats, saved = {}, {}
	local wallStart, tickStart = SysTime(), engine.TickCount()
	for _, ent in ipairs(ents.GetAll()) do
		local entTable = ent:GetTable()
		if entTable then
			local className = ent:GetClass()
			for _, methodName in ipairs(methods) do
				local fn = entTable[methodName]
				if isfunction(fn) then
					local key = className .. ":" .. methodName
					local stat = stats[key]
					if not stat then stat = { Class = className, Method = methodName, N = 0, Calls = 0, Sec = 0 } stats[key] = stat end
					stat.N = stat.N + 1
					saved[#saved + 1] = { entTable, methodName, rawget(entTable, methodName) }
					entTable[methodName] = function(...)
						local callStart = SysTime()
						local a, b, c = fn(...)
						stat.Sec, stat.Calls = stat.Sec + SysTime() - callStart, stat.Calls + 1
						return a, b, c
					end
				end
			end
		end
	end
	timer.Simple(5, function()
		for _, savedEntry in ipairs(saved) do savedEntry[1][savedEntry[2]] = savedEntry[3] end
		local wall, rows, total = SysTime() - wallStart, {}, 0
		local ticks = engine.TickCount() - tickStart
		local simSec = ticks * engine.TickInterval() -- game seconds: a paused game runs no ticks
		for _, stat in pairs(stats) do
			if stat.Calls > 0 then
				local ms = stat.Sec / simSec * 1000
				total = total + ms
				rows[#rows + 1] = { Class = stat.Class, Method = stat.Method, Ents = stat.N, MsPerSimSec = ms, CallsPerSimSec = stat.Calls / simSec }
			end
		end
		table.sort(rows, function(first, second) return first.MsPerSimSec > second.MsPerSimSec end)
		file.CreateDir("tw_live")
		file.Write("tw_live/entthink.json", util.TableToJSON({ WallSeconds = wall, Ticks = ticks, TotalMsPerSimSec = total, Rows = rows }, true))
		MsgN("[TW-live] entthink written")
	end)
end

-- botcost: microseconds per call of each step of a soldier's movement tick, on one live soldier with a goal
-- (200 calls each, in one tick; its goal and speed are left as they were).
Probes.botcost = function(ply, args)
	local bot
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do if soldier.Goal then bot = soldier break end end
	bot = bot or ents.FindByClass("tw_soldier")[1]
	local out = {}
	if IsValid(bot) then
		local goal, loco, callCount = bot.Goal or bot:GetPos() + bot:GetForward() * 500, bot.loco, 200
		local function TimeCall(name, fn)
			local startTime = SysTime()
			for _ = 1, callCount do fn() end
			out[name] = (SysTime() - startTime) / callCount * 1e6
		end
		TimeCall("GetPos+DistToSqr", function() return bot:GetPos():DistToSqr(goal) end)
		TimeCall("CurTime", function() return CurTime() end)
		TimeCall("loco:Approach", function() loco:Approach(goal, 1) end)
		TimeCall("loco:FaceTowards", function() loco:FaceTowards(goal) end)
		TimeCall("loco:IsStuck", function() return loco:IsStuck() end)
		local path = bot.TWPath
		if path and path:IsValid() then
			TimeCall("path:Update", function() path:Update(bot) end)
			TimeCall("path:GetCurrentGoal", function() return path:GetCurrentGoal() end)
			TimeCall("path:GetCursorPosition", function() return path:GetCursorPosition() end)
		end
		TimeCall("coroutine.resume(empty)", function() local thread = coroutine.create(function() coroutine.yield() end) coroutine.resume(thread) end)
		callCount = 50
		TimeCall("BehaveUpdate (one resume)", function() bot:BehaveUpdate(engine.TickInterval()) end)
		local origHandleStuck = bot.HandleStuck
		local stuckCalls = 0
		bot.HandleStuck = function(me) stuckCalls = stuckCalls + 1 return origHandleStuck(me) end
		TimeCall("BehaveUpdate, stuck counted", function() bot:BehaveUpdate(engine.TickInterval()) end)
		bot.HandleStuck = origHandleStuck
		out.HandleStuckPer50 = stuckCalls
		local stuck, moving, speedSum, speedMin = 0, 0, 0, math.huge
		for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
			if soldier.loco:IsStuck() then stuck = stuck + 1 end
			if soldier.Goal then
				moving = moving + 1
				local speed = soldier.loco:GetVelocity():Length2D()
				speedSum, speedMin = speedSum + speed, math.min(speedMin, speed)
			end
		end
		out.StuckNow, out.WithGoal = stuck, moving
		if moving > 0 then out.GoalSpeedAvg, out.GoalSpeedMin = speedSum / moving, speedMin end
		out.HasGoal, out.Bots = bot.Goal ~= nil, #ents.FindByClass("tw_soldier")
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/botcost.json", util.TableToJSON(out, true))
	MsgN("[TW-live] botcost written")
end

-- acfdmg: one ACF hit (ACF.Damage.dealDamage, a 20 mm-ish round at the chest) on a soldier outside its own safe
-- zone, twice: as TW infantry (scaled by tw_soldier_vehicle_damage) and with its squad hidden (ACF's own damage). Its
-- health is raised for the test and restored.
Probes.acfdmg = function(ply, args)
	local out = { Mult = TW.CV.SoldierVehicleDamage:GetFloat(), ATRange = TW.CV.ATRange:GetFloat() }
	local dValue = ACF and ACF.Damage
	local best
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		local squad = soldier.TW_Squad
		if squad and not TW.InSafeZone(squad.Base, soldier:GetPos()) then best = soldier break end
	end
	if not (dValue and dValue.dealDamage and dValue.Objects) then out.Error = "no ACF damage API"
	elseif not IsValid(best) then out.Error = "no soldier outside its safe zone"
	else
		local healthBefore, squad = best:Health(), best.TW_Squad
		local function Hit()
			best:SetHealth(10000)
			local hit = best:WorldSpaceCenter()
			local acfInfo = dValue.Objects.DamageInfo(game.GetWorld(), game.GetWorld(), DMG_BULLET, hit + best:GetRight() * 200, hit, 0)
			local damageResult = dValue.Objects.DamageResult(math.pi, 40, 1, 0, 1, 1)
			local hitOk, hitErr = pcall(dValue.dealDamage, best, damageResult, acfInfo)
			return hitOk and 10000 - best:Health() or tostring(hitErr)
		end
		out.Scaled = Hit()
		best.TW_Squad = nil
		out.Unscaled = Hit()
		best.TW_Squad = squad
		if isnumber(out.Scaled) and isnumber(out.Unscaled) and out.Unscaled > 0 then out.Ratio = out.Scaled / out.Unscaled end
		-- The infantry missile warheads (sv_infantry_missile.lua) as ACF built them.
		out.Warheads = {}
		for name, kind in pairs(TW.Infantry.ATKinds or {}) do
			if kind.Tried then out.Tried = kind.Tried end
			local warhead = TW.Infantry.ATWarheadOf(kind)
			out.Warheads[name] = warhead and string.format("%s %.0f mm from %s%s", tostring(warhead.Type or warhead.AmmoType), warhead.Caliber * 10, tostring(kind.From),
				kind.Pen and string.format(", pen %.0f mm", kind.Pen) or "") or "plain blast"
		end
		-- A non-lethal blast with a huge push: the soldier's speed 0.3 s later (was launched before).
		best:SetHealth(10000)
		local blastInfo = DamageInfo()
		blastInfo:SetDamage(10) blastInfo:SetDamageType(DMG_BLAST) blastInfo:SetAttacker(game.GetWorld()) blastInfo:SetInflictor(game.GetWorld())
		blastInfo:SetDamageForce(Vector(0, 0, 1e6)) blastInfo:SetDamagePosition(best:GetPos())
		best:TakeDamageInfo(blastInfo)
		local victim = best
		timer.Simple(0.3, function()
			out.SpeedAfterBlast = IsValid(victim) and math.floor(victim:GetVelocity():Length()) or "removed"
			if IsValid(victim) then victim:SetHealth(healthBefore) end
			file.Write("tw_live/acfdmg.json", util.TableToJSON(out, true))
		end)
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/acfdmg.json", util.TableToJSON(out, true))
	MsgN("[TW-live] acfdmg written")
end

-- vehdmg (P7, P8): can a player's own ACF hurt the war? With the first human as attacker, against a live TW vehicle's
-- crew member and hull part and an infantry soldier: each target's owner (CPPI), ACF's damage permission mode and its
-- default for unowned entities, what the ACF_PreDamageEntity hooks answer, and the health one ACF hit takes off.
Probes.vehdmg = function()
	local dValue, perms, ply = ACF and ACF.Damage, ACF and ACF.Permissions, player.GetHumans()[1] or player.GetBots()[1]
	local out = { Mode = perms and perms.Modes and tostring(table.KeyFromValue(perms.Modes, perms.DamagePermission)), Default = perms and tostring(perms.DefaultCanDamage),
		SafeZones = ACF and tostring(ACF.EnableSafezones), Attacker = IsValid(ply) and (ply:IsBot() and "bot" or "human") or "none", Targets = {} }
	local targets = {}
	for _, unit in ipairs(TW.Units.List) do
		if unit.Alive and unit.Activated and not unit.InSafe and #targets < 2 then
			for _, e in ipairs(unit.Ents or {}) do
				if IsValid(e) and e:GetClass() == "acf_crew" then targets[#targets + 1] = { e, "crew of " .. tostring(unit.Entry and unit.Entry.Name) } break end
			end
			if IsValid(unit.Baseplate) then targets[#targets + 1] = { unit.Baseplate, "baseplate of " .. tostring(unit.Entry and unit.Entry.Name) } end
		end
	end
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		local squad = soldier.TW_Squad
		if squad and soldier:Health() > 0 and not TW.InSafeZone(squad.Base, soldier:GetPos()) then targets[#targets + 1] = { soldier, "soldier" } break end
	end
	if not (dValue and dValue.dealDamage and dValue.Objects) then out.Error = "no ACF damage API" end
	for _, t in ipairs(targets) do
		local ent, name = t[1], t[2]
		local owner = ent.CPPIGetOwner and ent:CPPIGetOwner()
		local row = { Target = name, Class = ent:GetClass(), Owner = IsValid(owner) and owner:GetClass() or tostring(owner) }
		if not out.Error and IsValid(ply) then
			local hit = ent:WorldSpaceCenter()
			local info = dValue.Objects.DamageInfo(ply, ply, DMG_BULLET, hit + Vector(0, 0, 200), hit, 0)
			row.Hook = tostring(hook.Run("ACF_PreDamageEntity", ent, nil, info))
			local before = ent.ACF and ent.ACF.Health or ent:Health()
			local result = dValue.Objects.DamageResult(math.pi, 40, 1, 0, 1, 1)
			local ok, err = pcall(dValue.dealDamage, ent, result, info)
			local after = IsValid(ent) and (ent.ACF and ent.ACF.Health or ent:Health()) or 0
			row.Took = ok and math.Round(before - after, 1) or tostring(err)
			row.Before = math.Round(before, 1)
		end
		out.Targets[#out.Targets + 1] = row
		MsgN(string.format("[TW-live] vehdmg: %s (%s) owner %s hook %s took %s of %s", name, row.Class, row.Owner, tostring(row.Hook), tostring(row.Took), tostring(row.Before)))
	end
	MsgN(string.format("[TW-live] vehdmg: attacker %s, ACF mode %s, unowned default %s, safezones %s, %d targets%s", out.Attacker, tostring(out.Mode), tostring(out.Default),
		tostring(out.SafeZones), #targets, out.Error and (" error " .. out.Error) or ""))
	for _, bot in ipairs(player.GetBots()) do bot:Kick("vehdmg done") end
end

-- feedcount (P2, one kill notice per death): for 40 s, each TW soldier's TW_NPCKilled calls (TW's feed listens to it)
-- and the game's OnNPCKilled calls (its own feed); a soldier heard twice would show two notices.
Probes.feedcount = function()
	local tw, game, order = {}, {}, {}
	hook.Add("TW_NPCKilled", "TW_FeedCount", function(npc)
		if not tw[npc] then order[#order + 1] = npc end
		tw[npc] = (tw[npc] or 0) + 1
	end)
	hook.Add("OnNPCKilled", "TW_FeedCount", function(npc)
		if npc.TW_Squad or (IsValid(npc) and npc:GetClass() == "tw_soldier") then game[npc] = (game[npc] or 0) + 1 end
	end)
	timer.Simple(40, function()
		hook.Remove("TW_NPCKilled", "TW_FeedCount")
		hook.Remove("OnNPCKilled", "TW_FeedCount")
		local twTwice, gameAny = 0, 0
		for _, npc in ipairs(order) do if tw[npc] > 1 then twTwice = twTwice + 1 end end
		for _, n in pairs(game) do gameAny = gameAny + n end
		MsgN(string.format("[TW-live] feedcount: %d soldier deaths, %d heard twice by TW's feed, %d reached the game's kill feed", #order, twTwice, gameAny))
	end)
end

-- deadwalk (P8): soldiers that are out of health but still in the world. Every 2 s for 30 s, each tw_soldier at or
-- under 0 health: how long it has been so, whether it is still in its squad and still moving; a killed soldier is
-- removed 0.2 s after OnKilled, so one seen twice did not die.
Probes.deadwalk = function()
	local since, worst, seen = {}, 0, 0
	for i = 0, 15 do
		timer.Simple(i * 2, function()
			local now, lines = CurTime(), {}
			for _, s in ipairs(ents.FindByClass("tw_soldier")) do
				if s:Health() <= 0 then
					seen = seen + 1
					since[s] = since[s] or now
					local age = now - since[s]
					worst = math.max(worst, age)
					if #lines < 3 then
						lines[#lines + 1] = string.format("hp %d for %.0f s, squad %s, speed %d", s:Health(), age, tostring(s.TW_Squad ~= nil), math.floor(s:GetVelocity():Length()))
					end
				end
			end
			if #lines > 0 or i == 15 then
				MsgN(string.format("[TW-live] deadwalk t%d: %s%s", i * 2, #lines > 0 and table.concat(lines, "; ") or "none at 0 hp",
					i == 15 and string.format(" | total sightings %d, longest %.0f s", seen, worst) or ""))
			end
		end)
	end
end

-- banter: whether the general banter is loaded, lines said, and per base its general's decision counts and whether
-- its intent callback is hooked up (sv_banter.lua).
Probes.banter = function(ply, args)
	local out = { Loaded = TW.Banter ~= nil, Said = TW.Banter and TW.Banter.Said or 0, Generals = {} }
	for _, base in ipairs(TW.ActiveBases()) do
		local general = base.TWState and base.TWState.General
		local stats = general and general.Stats or {}
		out.Generals[#out.Generals + 1] = { Base = base:GetFactionName(), General = general ~= nil, Hooked = general ~= nil and rawget(general, "Intent") ~= nil and general.IntentBase == base,
			Assaults = stats.Assaults, Switches = stats.Switches, Abandons = stats.Abandons, Fallbacks = stats.Fallbacks, Thinks = stats.Thinks,
			Target = general and general.Main and general.Main.Target and tostring(general.Main.Target) or nil, State = general and general.Main and general.Main.State or nil }
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/banter.json", util.TableToJSON(out, true))
	MsgN("[TW-live] banter written")
end

-- dmgcheck: why a player cannot hurt TW vehicles. Per unit: safe-zone state and distance; for one ACF part each,
-- every ACF_PreDamageEntity hook is called with a stand-in damage info whose attacker is the host (read-only; ACF's
-- permission hook only reads), and the ones that refuse are listed with their source.
Probes.dmgcheck = function(ply, args)
	local host = player.GetHumans()[1]
	local fake = { GetAttacker = function() return host end, GetInflictor = function() return host end, GetType = function() return 0 end }
	local out = { Host = IsValid(host) and host:Nick() or "none", SafeZoneOn = TW.CV.SafeZone:GetBool(), ACFCheck = ACF and ACF.Check ~= nil, Units = {} }
	local hooks = hook.GetTable().ACF_PreDamageEntity or {}
	for id, unit in ipairs(TW.Units.List or {}) do
		if #out.Units >= 12 then break end
		local row = { Id = id, InSafe = unit.InSafe, Base = IsValid(unit.Base) and unit.Base:GetFactionName() or "?", Refused = {} }
		if IsValid(unit.Base) and unit.Pos then row.DistToBase, row.Exclusion = math.floor(unit.Base:GetPos():Distance(unit.Pos)), unit.Base:GetExclusion() end
		local part
		for _, ent in ipairs(unit.Ents or {}) do if IsValid(ent) and ent.ACF then part = ent break end end
		part = part or (IsValid(unit.Baseplate) and unit.Baseplate) or nil
		if IsValid(part) then
			row.Part = part:GetClass()
			row.Owner = tostring(part.CPPIGetOwner and part:CPPIGetOwner() or "?")
			row.HasVehicleMod = part.ACF ~= nil
			if ACF and ACF.Check then row.ACFCheck = tostring(ACF.Check(part)) end
			for name, fn in pairs(hooks) do
				local hookOk, hookRes = pcall(fn, part, nil, fake)
				if not hookOk or hookRes == false then
					local info = debug.getinfo(fn, "S")
					row.Refused[#row.Refused + 1] = tostring(name) .. " -> " .. (hookOk and "false" or ("error: " .. tostring(hookRes):sub(1, 80))) .. " (" .. info.short_src .. ":" .. info.linedefined .. ")"
				end
			end
		end
		out.Units[#out.Units + 1] = row
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/dmgcheck.json", util.TableToJSON(out, true))
end

-- bases: each base entity's faction, collision group and solid type (bases collide with nothing: tw_base/init.lua).
Probes.bases = function(ply, args)
	local out = {}
	for _, base in ipairs(ents.FindByClass("tw_base")) do
		local bp = base:GetPos()
		local near = TW.Nav and TW.Nav.Ready and TW.Nav.Nearest(bp)
		local np = near and TW.Nav.Pos[near]
		out[#out + 1] = { Faction = base:GetFactionName(), CollisionGroup = base:GetCollisionGroup(), Solid = base:GetSolid(), WorldGroup = COLLISION_GROUP_WORLD,
			Pos = { math.floor(bp.x), math.floor(bp.y), math.floor(bp.z) }, NavNearest = np and { math.floor(np.x), math.floor(np.y), math.floor(np.z) } or nil }
	end
	local nav = TW.Nav
	if nav and nav.Pos and nav.Count then
		local lo, hi, zs = { 1e9, 1e9, 1e9 }, { -1e9, -1e9, -1e9 }, {}
		for i = 1, nav.Count do
			local p = nav.Pos[i]
			if p then
				lo = { math.min(lo[1], p.x), math.min(lo[2], p.y), math.min(lo[3], p.z) }
				hi = { math.max(hi[1], p.x), math.max(hi[2], p.y), math.max(hi[3], p.z) }
				local band = math.floor(p.z / 500) * 500
				zs[band] = (zs[band] or 0) + 1
			end
		end
		local bands = {}
		for z, n in pairs(zs) do bands[#bands + 1] = tostring(z) .. ":" .. n end
		out[#out + 1] = { Nav = { Source = nav.Source, Count = nav.Count, Min = lo, Max = hi, ZBands = bands } }
	end
	local zones = {}
	for _, zone in ipairs(TW.Regions and TW.Regions.All() or {}) do local zp = zone:GetPos() zones[#zones + 1] = { math.floor(zp.x), math.floor(zp.y), math.floor(zp.z) } end
	local wmin, wmax = game.GetWorld():GetModelBounds()
	local spawns = {}
	for _, cls in ipairs({ "info_player_start", "info_player_deathmatch", "info_player_combine", "info_player_rebel", "info_player_terrorist", "info_player_counterterrorist", "sky_camera" }) do
		for _, e in ipairs(ents.FindByClass(cls)) do local sp = e:GetPos() spawns[#spawns + 1] = { cls, math.floor(sp.x), math.floor(sp.y), math.floor(sp.z) } end
	end
	out[#out + 1] = { Spawns = spawns, Map = game.GetMap() }
	out[#out + 1] = { Zones = zones, WorldMin = wmin and { wmin.x, wmin.y, wmin.z }, WorldMax = wmax and { wmax.x, wmax.y, wmax.z }, MapScale = TW.MapScale }
	file.CreateDir("tw_live")
	file.Write("tw_live/bases.json", util.TableToJSON(out, true))
end

-- sectors: the territory cells (sv_sectors.lua): size, count, each side's cells and the cells being taken.
Probes.sectors = function()
	local sectors = TW.Sectors
	if not sectors then file.Write("tw_live/sectors.json", "{\"Loaded\":false}") return end
	local out = { N = sectors.N, Size = sectors.Size, Worth = sectors.Total, Sides = {}, Taking = 0, ByValue = {} }
	for i = 1, sectors.N do local v = tostring(sectors.Value[i]) out.ByValue[v] = (out.ByValue[v] or 0) + 1 end
	out.Orders, out.Gen = {}, sectors.Gen
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		local name = IsValid(squad.Base) and squad.Base:GetFactionName() or "?"
		local kind = squad.Escort and "escort" or squad.Order and squad.Order.Type or "none"
		local side = out.Orders[name] or {}
		side[kind] = (side[kind] or 0) + 1
		out.Orders[name] = side
	end
	local reserve = {}
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		local task = unit.Order and unit.Order.Task or unit.Order and unit.Order.Type or "none"
		reserve[task] = (reserve[task] or 0) + 1
	end
	out.VehicleTasks = reserve
	for _, base in ipairs(TW.ActiveBases()) do out.Sides[base:GetFactionName()] = sectors.Held(base) end
	for i = 1, sectors.N do if sectors.Taker[i] then out.Taking = out.Taking + 1 end end
	file.CreateDir("tw_live")
	file.Write("tw_live/sectors.json", util.TableToJSON(out, true))
end

-- grid: what the map-start grid (whole world, top down, 3D skybox skipped) finds on a 9 x 9 sample of columns.
Probes.grid = function()
	local nav = TW.Nav
	local wmin, wmax = nav.WorldBox()
	nav.SkyBox = nav.FindSkyBox()
	local out = { Sky = nav.SkyBox, Cols = {} }
	for i = 0, 8 do
		for j = 0, 8 do
			local x, y = wmin.x + (wmax.x - wmin.x) * (i + 0.5) / 9, wmin.y + (wmax.y - wmin.y) * (j + 0.5) / 9
			local g, why = nav.GridGround(x, y, wmax.z - 1, wmin.z + 1)
			out.Cols[#out.Cols + 1] = { math.floor(x), math.floor(y), g and math.floor(g.z) or why }
		end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/grid.json", util.TableToJSON(out, true))
end

-- squads: each squad's order and escort, and per soldier where it is, how far its goal and leg are and its speed.
Probes.squads = function(ply, args)
	local out = {}
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		local squadRow = { Role = squad.Role, Kind = tostring(squad.Kind), Base = IsValid(squad.Base) and squad.Base:GetFactionName() or "?", Escort = squad.Escort and squad.Escort.Id or nil,
			OrderDist = squad.Order and squad.Pos and math.floor(squad.Pos:Distance(squad.Order.Pos)) or nil, Reach = squad.Reach and squad.Reach.Key or nil,
			Path = squad.Path and #squad.Path or nil, Members = {}, Type = squad.Order and squad.Order.Type, Fort = squad.Order and squad.Order.Fort and squad.Order.Fort.Pos and tostring(squad.Order.Fort.Pos) or nil,
			To = squad.Order and tostring(squad.Order.Pos), BaseAt = IsValid(squad.Base) and tostring(squad.Base:GetPos()) or nil }
		for _, member in ipairs(squad.Members or {}) do
			if IsValid(member) then
				local memberPos = member:GetPos()
				squadRow.Members[#squadRow.Members + 1] = { Id = member:EntIndex(), Phys = IsValid(member:GetPhysicsObject()), X = math.floor(memberPos.x), Y = math.floor(memberPos.y), Z = math.floor(memberPos.z),
					Ground = (function() local tr = util.TraceLine({ start = memberPos + Vector(0, 0, 8000), endpos = memberPos - Vector(0, 0, 8000), mask = MASK_SOLID_BRUSHONLY }) return tr.Hit and math.floor(tr.HitPos.z) or nil end)(),
					InWorld = util.IsInWorld(memberPos + Vector(0, 0, 40)), Under = TW.Infantry.UnderTerrain and TW.Infantry.UnderTerrain(memberPos.x, memberPos.y, memberPos.z + 16) or false,
					LastGoodZ = member.TW_LastGood and math.floor(member.TW_LastGood.z) or nil,
					UpTr = (function() local p0 = memberPos + Vector(0, 0, 16) local up = util.TraceLine({ start = p0, endpos = p0 + Vector(0, 0, 8000), mask = MASK_SOLID_BRUSHONLY })
						local top = up.Hit and up.HitPos.z - 2 or p0.z + 8000
						local down = util.TraceLine({ start = Vector(p0.x, p0.y, top), endpos = p0, mask = MASK_SOLID_BRUSHONLY })
						return { UpHit = up.Hit, UpZ = math.floor(up.HitPos.z), UpDisp = up.DispFlags, UpTex = up.HitTexture, UpStartSolid = up.StartSolid,
							DownHit = down.Hit, DownZ = math.floor(down.HitPos.z), DownDisp = down.DispFlags, DownTex = down.HitTexture, DownStartSolid = down.StartSolid, DownAllSolid = down.AllSolid } end)(), Speed = math.floor(member:GetVelocity():Length2D()),
					Goal = member.Goal and math.floor(memberPos:Distance(member.Goal)) or nil, Leg = member.TW_Leg and math.floor(memberPos:Distance(member.TW_Leg)) or nil,
					Enemy = IsValid(member.Enemy) and member.Enemy:GetClass() or nil, AT = member.TW_AT or nil, ATAmmo = member.TW_ATAmmo,
					Fake = member.WalkD ~= nil, Unseen = member.TW_Far or false,
					Way = (function()
						local st = member.TW_Way
						local rest = member.TW_WayRest and member.TW_WayRest - CurTime() or 0
						if not st then return { Rest = rest > 0 and math.floor(rest) or nil } end
						local step = st.Steps and st.Steps[st.I]
						return { I = st.I, N = st.Steps and #st.Steps or nil, Pending = st.Pending or nil, Climb = st.Climb ~= nil or nil, Fails = st.Fails,
							Kind = step and step.kind or nil, StepXY = step and math.floor(math.sqrt((step.x - memberPos.x) ^ 2 + (step.y - memberPos.y) ^ 2)) or nil,
							StepDz = step and math.floor(step.z - memberPos.z) or nil, Stuck = member.loco and member.loco:IsStuck() or nil }
					end)() }
			end
		end
		out[#out + 1] = squadRow
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/squads.json", util.TableToJSON({ Legged = TW.Infantry and TW.Infantry.Legged and TW.Infantry.Legged() or false,
		NavmeshLoaded = navmesh.IsLoaded(), NavAreas = navmesh.GetNavAreaCount(), Squads = out }, true))
	MsgN("[TW-live] squads written")
end

Probes.ways = function(ply, args) -- Ways counters since map start, and the graph's links by kind -> data/tw_live/ways.json
	local w = TW.Ways or {}
	local kinds, names = {}, { "walk", "drop", "mantle", "gap", "ladder" }
	for _, links in ipairs(w.Adj or {}) do
		for i = 2, #links, 2 do local k = names[links[i]] or "?" kinds[k] = (kinds[k] or 0) + 1 end
	end
	local flatMantles = 0 -- mantle links between floors within a step of each other: a climb over something on level ground
	for n, links in ipairs(w.Adj or {}) do
		local p = w.Pos[n]
		for i = 1, #links, 2 do
			local q = w.Pos[links[i]]
			if links[i + 1] == w.MANTLE and q and math.abs(q.z - p.z) <= (w.STEP or 20) then flatMantles = flatMantles + 1 end
		end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/ways.json", util.TableToJSON({ Stats = w.Stats, Links = kinds, FlatMantles = flatMantles, Spacing = w.Spacing, Floors = w.Pos and #w.Pos or 0 }, true))
	MsgN("[TW-live] ways written")
end

Probes.anims = function(ply, args)
	-- Soldier weapon holding: per soldier the model, weapon, chosen activities and the sequences they map to, and the
	-- visual weapon's attachment; per model which weapon activities it has at all. -> data/tw_live/anims.json
	local acts = { "ACT_IDLE", "ACT_RUN", "ACT_WALK", "ACT_IDLE_SMG1", "ACT_IDLE_RIFLE", "ACT_IDLE_AR2", "ACT_IDLE_PISTOL", "ACT_IDLE_RPG",
		"ACT_IDLE_SHOTGUN_RELAXED", "ACT_IDLE_SHOTGUN_AGITATED", "ACT_IDLE_SMG1_RELAXED", "ACT_IDLE_ANGRY", "ACT_IDLE_ANGRY_SMG1",
		"ACT_IDLE_ANGRY_AR2", "ACT_IDLE_ANGRY_PISTOL", "ACT_IDLE_ANGRY_RPG", "ACT_IDLE_ANGRY_SHOTGUN", "ACT_RUN_RIFLE", "ACT_RUN_AIM_RIFLE",
		"ACT_RUN_AR2", "ACT_RUN_AIM_AR2", "ACT_RUN_PISTOL", "ACT_RUN_AIM_PISTOL", "ACT_RUN_RPG", "ACT_RUN_AIM_SHOTGUN", "ACT_RUN_RIFLE_RELAXED",
		"ACT_WALK_RIFLE", "ACT_WALK_AIM_RIFLE", "ACT_WALK_AR2", "ACT_WALK_AIM_AR2", "ACT_WALK_PISTOL", "ACT_WALK_AIM_PISTOL", "ACT_WALK_RPG",
		"ACT_WALK_AIM_SHOTGUN", "ACT_WALK_RIFLE_RELAXED", "ACT_GESTURE_RANGE_ATTACK_SMG1", "ACT_GESTURE_RANGE_ATTACK_AR2",
		"ACT_GESTURE_RANGE_ATTACK_PISTOL", "ACT_GESTURE_RANGE_ATTACK_SHOTGUN", "ACT_RANGE_ATTACK_SMG1", "ACT_RANGE_ATTACK_AR2" }
	local models, soldiers = {}, {}
	local function SeqOf(npc, activity) local seqIndex = activity and npc:SelectWeightedSequence(activity) or -1 return seqIndex >= 0 and npc:GetSequenceName(seqIndex) or false end
	TW.Infantry.EachMember(function(member)
		local model = member:GetModel()
		if not models[model] then
			local seqByAct = {}
			for _, actName in ipairs(acts) do seqByAct[actName] = SeqOf(member, _G[actName]) end
			models[model] = seqByAct
		end
		local animSet = member.AnimSet or {}
		local chosen = {}
		for role, activity in pairs(animSet) do
			local seqIndex = activity and member:SelectWeightedSequence(activity) or -1
			chosen[role] = { Act = util.GetActivityNameByID and util.GetActivityNameByID(activity) or activity, Seq = SeqOf(member, activity),
				Ground = seqIndex >= 0 and math.floor(member:GetSequenceGroundSpeed(seqIndex)) or nil }
		end
		soldiers[#soldiers + 1] = { Id = member:EntIndex(), Model = model, Weapon = member.WeaponClass, Seq = member:GetSequenceName(member:GetSequence()), Chosen = chosen,
			WepModel = member:GetNW2String("TWWep", ""), OldProp = IsValid(member.WeaponEnt), RunSpeed = member.RunSpeed, WalkSpeed = member.WalkSpeed, Hops = member.TW_Hops or 0, Stucks = member.TW_Stucks or 0, Shuffles = member.TW_Shuffles or 0, Nudged = member.TW_Nudged or 0,
			Rate = member:GetPlaybackRate() } -- the weapon is drawn client-side
	end)
	file.CreateDir("tw_live")
	file.Write("tw_live/anims.json", util.TableToJSON({ Models = models, Soldiers = soldiers }, true))
	MsgN("[TW-live] anims written")
end

Probes.animhealth = function(ply, args) -- every infantry member judged, seen or not -> data/tw_live/animhealth.json
	file.CreateDir("tw_live")
	file.Write("tw_live/animhealth.json", util.TableToJSON(TW.LiveAnim.Census(true), true))
	MsgN("[TW-live] animhealth written")
end

Probes.hitches = function(ply, args)
	file.CreateDir("tw_live")
	file.Write("tw_live/hitches.json", util.TableToJSON(Live.Hitches, true))
	MsgN("[TW-live] hitches written")
end

Probes.trim = function(ply, args) -- render trim for every live TW vehicle now (new ones get it when ready)
	local trimmed = 0
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do trimmed = trimmed + (TW.Units.Trim and TW.Units.Trim(unit) or 0) end
	MsgN("[TW-live] trimmed " .. trimmed .. " hidden parts")
end

Probes.renderab = function(ply, args)
	-- Render A/B: 5 s windows of client frame times and server ticks with everything drawn, with TW vehicles hidden,
	-- and with TW vehicles and soldiers hidden; then everything is drawn again. -> data/tw_live/renderab.json
	local humans = player.GetHumans()
	local function Hide(kind, hide)
		for _, ent in ipairs(ents.GetAll()) do
			if (kind == "veh" and ent.TW_Unit) or (kind == "inf" and (ent.TW_Squad or (IsValid(ent:GetParent()) and ent:GetParent().TW_Squad))) then
				if hide then if not ent:GetNoDraw() then ent.TW_LiveHidden = true ent:SetNoDraw(true) end
				elseif ent.TW_LiveHidden then ent.TW_LiveHidden = nil ent:SetNoDraw(false) end
			end
		end
	end
	local ticks, lastStamp, currentWindow = {}, SysTime(), nil
	hook.Add("Tick", "TW_LiveRenderAB", function()
		local now = SysTime()
		if currentWindow then local samples = ticks[currentWindow] or {} ticks[currentWindow] = samples samples[#samples + 1] = now - lastStamp end
		lastStamp = now
	end)
	local function Window(tag, after)
		currentWindow = tag
		for _, human in ipairs(humans) do human:ConCommand("tw_live_cl_fps " .. tag) end
		timer.Simple(5.5, after)
	end
	local function TickStats(tag)
		local samples, sum, maximum = ticks[tag] or {}, 0, 0
		for _, delta in ipairs(samples) do sum, maximum = sum + delta, math.max(maximum, delta) end
		return { Ticks = #samples, PerSec = sum > 0 and #samples / sum or 0, WorstMs = maximum * 1000 }
	end
	Window("all", function()
		Hide("veh", true)
		Window("noveh", function()
			Hide("inf", true)
			Window("nopb", function()
				currentWindow = nil
				hook.Remove("Tick", "TW_LiveRenderAB")
				Hide("veh", false) Hide("inf", false)
				timer.Simple(1, function()
					local out = { Server = { all = TickStats("all"), noveh = TickStats("noveh"), nopb = TickStats("nopb") }, Client = {} }
					for _, tag in ipairs({ "all", "noveh", "nopb" }) do
						out.Client[tag] = util.JSONToTable(file.Read("tw_live/fps_" .. tag .. ".json", "DATA") or "") or {}
					end
					file.Write("tw_live/renderab.json", util.TableToJSON(out, true))
					MsgN("[TW-live] render A/B written")
				end)
			end)
		end)
	end)
end

-- gunnery: how well vehicles shoot. Stages a vehicle duel (args: two library ids, default two styled factions' battle
-- tanks, GUNNERY_EACH a side) GUNNERY_GAP u apart by the map spawn, then for GUNNERY_WAIT s logs every TW vehicle shot
-- (ACF_PreFireWeapon): range, target and own speed, how far the gun's line passes the led point (Lead: gate slop and
-- turret lag) and the crew's aim point (Aim), and whether that shell damaged another contraption (ACF_OnDamageEntity).
-- -> data/tw_live/gunnery.json and a summary line; the arena is cleared at the end.
Probes.gunnery = function(_, args)
	local GUNNERY_WAIT, GUNNERY_GAP, GUNNERY_EACH, GUNNERY_READY = 50, 3000, 2, 150
	-- `gunnery live`: no arena, the running war's shots for 55 s, hits by target kind and by whether the target moved.
	local live = args[2] == "live"
	if live then GUNNERY_WAIT = 55 end
	local idA, idB = live and "war" or args[2] or "gen:combine/tank", live and "war" or args[3] or "gen:resistance/tank"
	local spawn = ents.FindByClass("info_player_start")[1]
	local from = (IsValid(spawn) and spawn:GetPos() or vector_origin) + Vector(1500, 0, 0)
	local ground = util.TraceLine({ start = from + Vector(0, 0, 2000), endpos = from - Vector(0, 0, 4000), mask = MASK_SOLID_BRUSHONLY })
	if not live then
		local ok, why = TW.Arena.Start("acf:" .. idA, GUNNERY_EACH, "acf:" .. idB, GUNNERY_EACH, GUNNERY_GAP, true, ground.HitPos)
		if not ok then MsgN("[TW-live] gunnery: arena not started: " .. tostring(why)) return end
	end
	local shots, lastShot = {}, {}
	local function UnitOfGun(gun)
		for _, unit in ipairs(TW.Units.All()) do
			if unit.Alive and (unit.Gun1 == gun or unit.Gun2 == gun) then return unit, unit.Gun1 == gun and 1 or 2 end
		end
	end
	local function Miss(gun, point) -- distance from point to the gun's line
		if not point then return -1 end
		local rel = point - gun:GetPos()
		local along = rel:Dot(gun:GetForward())
		return math.floor(math.sqrt(math.max(rel:LengthSqr() - along * along, 0)))
	end
	local function Begin()
		hook.Add("ACF_PreFireWeapon", "TW_Gunnery", function(gun)
			local unit, slot = UnitOfGun(gun)
			local tgt = unit and unit.Target
			if not (tgt and unit.AimPoint) then return end
			local off = unit.AimOffset or vector_origin
			local lead = unit.AimPoint - off
			local tgtVel = tgt.Unit and tgt.Unit.Vel or vector_origin
			local row = { Unit = unit.Id, Gun = slot, Class = gun.Class, Cal = gun.Caliber, Range = math.floor(gun:GetPos():Distance(unit.AimPoint)),
				TgtSpeed = math.floor(tgtVel:Length()), OwnSpeed = math.floor((unit.Vel or vector_origin):Length()), Lead = Miss(gun, lead),
				Aim = Miss(gun, unit.AimPoint), Off = math.floor(off:Length()), Settle = math.Round(CurTime() - (tgt.Acquired or CurTime()), 1), Hit = false,
				Kind = tgt.Ply and "player" or tgt.Unit and "vehicle" or tgt.Npc and "infantry" or tgt.Con and "contraption" or "other" }
			if tgt.Ply and IsValid(tgt.Ply) then row.TgtSpeed = math.floor(((tgt.Ply:InVehicle() and IsValid(tgt.Ply:GetVehicle()) and tgt.Ply:GetVehicle() or tgt.Ply):GetVelocity()):Length()) end
			shots[#shots + 1] = row
			lastShot[gun] = row
		end)
		hook.Add("ACF_OnDamageEntity", "TW_Gunnery", function(ent, _, dmgInfo)
			local gun = dmgInfo and dmgInfo.GetInflictor and dmgInfo:GetInflictor()
			local row = IsValid(gun) and lastShot[gun]
			if row and not row.Hit and ent.CFW_GetContraption and ent:CFW_GetContraption() ~= gun:CFW_GetContraption() then row.Hit = true end
		end)
		local states = {} -- every 10 s, each arena vehicle: why it is or is not shooting
		timer.Create("TW_GunneryStates", 10, GUNNERY_WAIT / 10, function()
			for _, unit in ipairs(TW.Units.All()) do
				local tgt, gun = unit.Target, unit.Gun1
				local ammo = {}
				for crate in pairs(IsValid(gun) and gun.ACF_LiveData and gun.ACF_LiveData.Crates or {}) do
					if IsValid(crate) then ammo[#ammo + 1] = tostring(crate.Ammo) .. (crate.Disabled and ("(" .. tostring(crate.Disabled.Reason or crate.Disabled) .. ")") or "") end
				end
				local loader = IsValid(gun) and IsValid(gun.Autoloader) and gun.Autoloader
				local flags = {}
				for id in pairs(IsValid(gun) and gun.ACF_Hints or {}) do flags[#flags + 1] = "hint:" .. id end
				for id, data in pairs(IsValid(gun) and gun.ACF_UnmetRequirements or {}) do flags[#flags + 1] = "needs:" .. id .. AuditDetail(data) end
				for id, data in pairs(loader and loader.ACF_UnmetRequirements or {}) do flags[#flags + 1] = "loader needs:" .. id .. AuditDetail(data) end
				states[#states + 1] = string.format("t%d unit %s %s act %s tgt %s vis %s aimvalid %s gun %s %s ammo %s loader %s [%s] fwd-miss %s speed %d",
					math.floor(CurTime()), tostring(unit.Id), tostring(unit.Entry and unit.Entry.ID), tostring(unit.Activated), tostring(tgt ~= nil),
					tostring(tgt and tgt.Visible), tostring(unit.AimValid), IsValid(gun) and gun.Class or "none", IsValid(gun) and tostring(gun.State) or "-",
					table.concat(ammo, "+"), loader and (loader.Disabled and tostring(loader.Disabled.Reason or loader.Disabled) or "ok") or "none", table.concat(flags, " "),
					IsValid(gun) and unit.AimPoint and Miss(gun, unit.AimPoint) or "-", math.floor((unit.Vel or vector_origin):Length()))
			end
		end)
		MsgN("[TW-live] gunnery: " .. idA .. " vs " .. idB .. ", logging " .. GUNNERY_WAIT .. " s")
		timer.Simple(GUNNERY_WAIT, function()
			hook.Remove("ACF_PreFireWeapon", "TW_Gunnery")
			hook.Remove("ACF_OnDamageEntity", "TW_Gunnery")
			local hits, leadSum, aimSum = 0, 0, 0
			for _, row in ipairs(shots) do
				if row.Hit then hits = hits + 1 end
				leadSum, aimSum = leadSum + row.Lead, aimSum + row.Aim
			end
			local n = math.max(#shots, 1)
			file.CreateDir("tw_live")
			file.Write("tw_live/gunnery.json", util.TableToJSON({ A = idA, B = idB, Shots = shots, States = states }, true))
			for _, line in ipairs(states) do MsgN("[TW-live] gunnery " .. line) end
			MsgN(string.format("[TW-live] gunnery: %d shots, %d hit, mean miss of the led point %d u, of the aim point %d u", #shots, hits, leadSum / n, aimSum / n))
			local bands = {} -- "<kind> still|moving" -> { shots, hits, range sum }
			for _, row in ipairs(shots) do
				local key = (row.Kind or "?") .. (row.TgtSpeed > 100 and " moving" or " still")
				local band = bands[key] or { 0, 0, 0 }
				band[1], band[2], band[3] = band[1] + 1, band[2] + (row.Hit and 1 or 0), band[3] + row.Range
				bands[key] = band
			end
			for key, band in SortedPairs(bands) do
				MsgN(string.format("[TW-live] gunnery %s: %d shots, %d hit, mean range %d u", key, band[1], band[2], band[3] / band[1]))
			end
			if not live then TW.Arena.Clear() end
		end)
	end
	-- Generated vehicles take a while to build and paste: log only once every arena vehicle is up (GUNNERY_READY s at most).
	local waited = 0
	timer.Create("TW_GunneryReady", 2, 0, function()
		waited = waited + 2
		local active = 0
		for _, unit in ipairs(TW.Units.All()) do if unit.Alive and unit.Activated then active = active + 1 end end
		if live or active >= GUNNERY_EACH * 2 or waited >= GUNNERY_READY then
			timer.Remove("TW_GunneryReady")
			MsgN("[TW-live] gunnery: " .. active .. " vehicles active after " .. waited .. " s")
			Begin()
		end
	end)
end

-- ledger: the owner's bug ledger (dev/docs/BUG_LEDGER.md) checked in a real war, one line per row a server can measure:
-- "[TW-ledger] <row> PASS|FAIL <numbers>". Starts a two-side war with a bot host when none runs, waits LEDGER_WAIT s, checks,
-- then ends the war and counts what it left behind (H25). Visual rows (looks, animation) need the client and are not here.
-- -> data/tw_live/ledger.json
Probes.ledger = function()
	local restoreMinPlayers, existing
	local LEDGER_WAIT, buriedValue = 55, 10
	local lines, out = {}, {}
	local function Row(id, ok, detail)
		local line = string.format("[TW-ledger] %s %s %s", id, ok and "PASS" or "FAIL", detail)
		lines[#lines + 1] = line
		out[id] = { Pass = ok, Detail = detail }
		MsgN(line)
	end
	-- Under the ground: a point just over the origin is inside solid world or outside it. (World over the point is no
	-- test: on a map with roofs, gm_construct, every soldier indoors was "buried".)
	local function Buried(pos)
		local probe = pos + Vector(0, 0, buriedValue)
		local trace = util.TraceLine({ start = probe, endpos = probe - Vector(0, 0, 1), mask = MASK_SOLID_BRUSHONLY })
		return trace.StartSolid or not util.IsInWorld(probe)
	end
	local function Check()
		local bases = TW.ActiveBases()
		-- H7 / E5: props, soldiers and vehicles under the ground
		local buried, total, examples = 0, 0, {}
		local function Look(ent, what)
			if not IsValid(ent) then return end
			total = total + 1
			if Buried(ent:GetPos()) then
				buried = buried + 1
				if #examples < 4 then examples[#examples + 1] = what .. "@" .. tostring(math.floor(ent:GetPos().z)) end
			end
		end
		local now = CurTime()
		for _, ent in ipairs(ents.GetAll()) do -- a piece still rising out of the ground (sv_fort.lua Rise) is not buried
			if ent:GetNW2Bool("TW_Fort", false) and (ent.TW_RiseEnd or 0) <= now then Look(ent, "fort " .. tostring(ent:GetModel())) end
		end
		for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do Look(soldier, "soldier") end
		for _, unit in ipairs(TW.Units.All()) do if unit.Alive then Look(unit.Baseplate, "vehicle") end end
		Row("H7/E5", total > 0 and buried == 0, string.format("%d of %d forts, soldiers and vehicles under the ground %s", buried, total, table.concat(examples, " ")))
		-- E7: resource sites ("zones") under the map: a site must see the sky (gm_genesis has a whole walkable layer under
		-- its ground, open and so not "buried", where the zones once went)
		local roofed, siteCount, roofedAt = 0, 0, {}
		for _, cell in ipairs(TW.Expand and TW.Expand.Sites or {}) do
			local spot = TW.Sectors.Spot[cell]
			if spot then
				siteCount = siteCount + 1
				local trace = util.TraceLine({ start = spot + Vector(0, 0, 60), endpos = spot + Vector(0, 0, 32000), mask = MASK_SOLID_BRUSHONLY })
				if trace.Hit and not trace.HitSky then
					roofed = roofed + 1
					if #roofedAt < 4 then roofedAt[#roofedAt + 1] = tostring(math.floor(spot.z)) end
				end
			end
		end
		Row("E7", siteCount > 0 and roofed == 0, string.format("%d of %d resource sites without sky above (z %s)", roofed, siteCount, table.concat(roofedAt, ", ")))
		-- H28: plain faction names, a force label, soldiers of a uniformed faction untinted
		local names, tinted, soldiers = {}, 0, 0
		for _, base in ipairs(bases) do names[#names + 1] = base:GetFactionName() .. " [" .. base:GetNW2String("TW_Force", "") .. "]" end
		for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
			local squad = soldier.TW_Squad
			local faction = squad and TW.FactionData.OfBase(squad.Base)
			if faction and faction.Look then
				soldiers = soldiers + 1
				local color = soldier:GetColor()
				if color.r ~= 255 or color.g ~= 255 or color.b ~= 255 then tinted = tinted + 1 end
			end
		end
		local plain = #bases > 0
		for _, base in ipairs(bases) do
			local faction = TW.FactionData.ByName(base:GetFactionName())
			local plainName = (base:GetFactionName():gsub(" %d+$", ""))
			if not faction or faction.Name ~= plainName or base:GetNW2String("TW_Force", "") == "" then plain = false end
		end
		Row("H28", plain and tinted == 0, string.format("bases %s; %d of %d uniformed soldiers tinted", table.concat(names, ", "), tinted, soldiers))
		-- H29: every vehicle from its own faction's roster
		local foreign, vehicles, strays = 0, 0, {}
		for _, unit in ipairs(TW.Units.All()) do
			local faction = unit.Alive and TW.FactionData.OfBase(unit.Base)
			local ids = faction and TW.Providers.Roster(faction)
			if ids and unit.Entry then
				vehicles = vehicles + 1
				if not (ids[unit.Entry.ID] or ids["acf:" .. tostring(unit.Entry.ID)]) then
					foreign = foreign + 1
					strays[#strays + 1] = unit.Base:GetFactionName() .. ":" .. tostring(unit.Entry.ID)
				end
			end
		end
		if vehicles == 0 then -- say why nothing was bought (sv_commander.lua Produce keeps the reason)
			for _, base in ipairs(bases) do
				local s = base.TWState or {}
				strays[#strays + 1] = string.format("| %s: %d points, pending %s, why %s, last error %s", base:GetFactionName(), base:GetPoints(),
					tostring(s.Pending), tostring(s.ProduceWhy), tostring(s.LastError))
			end
		end
		Row("H29", vehicles > 0 and foreign == 0, string.format("%d of %d vehicles outside their faction's roster %s", foreign, vehicles, table.concat(strays, " ")))
		-- E2: never more vehicles than the cap, each side within its share
		local quota = TW.Quota
		local used, cap, over = quota.Used(), quota.GlobalCap(), {}
		for _, base in ipairs(bases) do
			local own = base:GetUnitCount()
			if own > quota.CapNow(base) then over[#over + 1] = base:GetFactionName() .. " " .. own .. "/" .. quota.CapNow(base) end
		end
		Row("E2", used <= cap and #over == 0, string.format("%d vehicles live or queued, cap %d (tw_max_units %d); over share: %s", used, cap,
			TW.CV.MaxUnits:GetInt(), #over > 0 and table.concat(over, ", ") or "none"))
		-- H4 (server half): every soldier is given a weapon model to hold (drawn by the client)
		-- A gunner on an emplacement works the nest's gun and a creature fights with its body: both hold nothing by design.
		local unarmed, count, manning, creatures = 0, 0, 0, 0
		for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
			count = count + 1
			if soldier.TW_Manned then manning = manning + 1
			elseif soldier.Arch then creatures = creatures + 1
			elseif soldier:GetNW2String("TWWep", "") == "" then unarmed = unarmed + 1 end
		end
		Row("H4", count > 0 and unarmed == 0, string.format("%d of %d soldiers with no weapon model (%d manning a gun, %d creatures not counted; "
			.. "server side only: the hands need a client capture)", unarmed, count, manning, creatures))
		-- H22: generated vehicles' baseplates at most 1060 kg
		local heavy, plates = {}, 0
		for _, unit in ipairs(TW.Units.All()) do
			local phys = unit.Alive and unit.Entry and unit.Entry.Generated and IsValid(unit.Baseplate) and unit.Baseplate:GetPhysicsObject()
			if IsValid(phys) then
				plates = plates + 1
				if phys:GetMass() > 1060 then heavy[#heavy + 1] = tostring(unit.Entry.ID) .. " " .. math.floor(phys:GetMass()) end
			end
		end
		Row("H22", plates > 0 and #heavy == 0, string.format("%d generated baseplates, over 1060 kg: %s", plates, #heavy > 0 and table.concat(heavy, ", ") or "none"))
		-- H5: resource sites shared between the sides (each side nearest to at least a third of them)
		local sectors, nearest = TW.Sectors, {}
		for _, cell in ipairs(TW.Expand and TW.Expand.Sites or {}) do
			local spot, best, bestDist = sectors.Spot[cell], nil, math.huge
			for _, base in ipairs(bases) do
				local dist = spot and spot:Distance(base:GetPos()) or math.huge
				if dist < bestDist then best, bestDist = base, dist end
			end
			if best then nearest[best:GetFactionName()] = (nearest[best:GetFactionName()] or 0) + 1 end
		end
		local counts, fair, sites = {}, #bases >= 2, #(TW.Expand and TW.Expand.Sites or {})
		for _, base in ipairs(bases) do
			local n = nearest[base:GetFactionName()] or 0
			counts[#counts + 1] = base:GetFactionName() .. " " .. n
			if n < sites / (#bases * 1.5) then fair = false end
		end
		Row("H5", sites > 0 and fair, string.format("%d resource sites, nearest each side: %s", sites, table.concat(counts, ", ")))
		-- H26: fortifications are joined walls: in each site with two or more pieces, every piece touches another one
		local fort, loose, joinedPieces, walls = TW.Fort, 0, 0, 0
		for _, list in pairs(fort.Pieces) do
			local standing = {}
			for _, ent in ipairs(list) do if IsValid(ent) and not ent.TW_Wrecked then standing[#standing + 1] = ent end end
			if #standing >= 2 then
				walls = walls + 1
				for i, ent in ipairs(standing) do
					local reach = fort.ModelSpan(ent:GetModel()) * 1.05
					local touches = false
					for j, other in ipairs(standing) do
						local a, b = ent:GetPos(), other:GetPos()
						if i ~= j and (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= reach * reach then touches = true break end
					end
					if touches then joinedPieces = joinedPieces + 1 else loose = loose + 1 end
				end
			end
		end
		Row("H26", walls > 0 and loose == 0, string.format("%d walls: %d pieces joined, %d loose (geometry and look need a client capture)", walls, joinedPieces, loose))
		-- H25: end the war, then count what it left
		local forts = 0
		for _, ent in ipairs(ents.GetAll()) do if ent:GetNW2Bool("TW_Fort", false) then forts = forts + 1 end end
		TW.War.End(nil, false)
		timer.Simple(3, function()
			local left, soldiersLeft = 0, #ents.FindByClass("tw_soldier")
			for _, ent in ipairs(ents.GetAll()) do if ent:GetNW2Bool("TW_Fort", false) then left = left + 1 end end
			if existing then
				MsgN(string.format("[TW-ledger] H25 SKIP the map's bases are hand-placed and kept when a war ends (%d fortifications)", left))
			else Row("H25", left == 0 and soldiersLeft == 0, string.format("%d fortifications before the war ended, %d left after; %d soldiers left", forts, left, soldiersLeft)) end
			file.CreateDir("tw_live")
			file.Write("tw_live/ledger.json", util.TableToJSON({ Map = game.GetMap(), Rows = out, Lines = lines }, true))
			if restoreMinPlayers then RunConsoleCommand("tw_min_players", restoreMinPlayers) end
			MsgN("[TW-ledger] done")
		end)
	end
	-- Bases buy vehicles only with tw_min_players humans on (sv_commander.lua); the probe's host is a bot, no human, so it
	-- lowers it to 0 and puts it back when done.
	restoreMinPlayers = TW.CV.MinPlayers:GetString()
	RunConsoleCommand("tw_min_players", "0")
	if #TW.ActiveBases() >= 2 then -- a map with saved bases: check those (they are kept when a war ends: no H25)
		existing = true
		MsgN("[TW-ledger] " .. #TW.ActiveBases() .. " bases already on the map, checking in " .. LEDGER_WAIT .. " s")
		timer.Simple(LEDGER_WAIT, Check)
		return
	end
	RunConsoleCommand("bot")
	timer.Simple(2, function()
		local host = player.GetBots()[1]
		if not IsValid(host) then MsgN("[TW-ledger] no bot to start the war") return end
		TW.War.Start(host, { sides = 2 })
		MsgN("[TW-ledger] war started, checking in " .. LEDGER_WAIT .. " s")
		timer.Simple(LEDGER_WAIT, Check)
	end)
end

Probes.stuck = function()
	-- H6: soldiers sent somewhere (a goal over 150 away, no enemy) that moved under 24 u in 8 s, and what stops them:
	-- the lowest height (of 8, 20, 32 ... 80 over the feet) at which a trace 40 u ahead along their facing is still blocked,
	-- and the first height that is clear. -> "[TW-stuck]" lines and a count.
	local first = {}
	for _, s in ipairs(ents.FindByClass("tw_soldier")) do
		if s.Goal and not IsValid(s.Enemy) and not s.TW_Ride then first[s] = { Pos = s:GetPos(), Gap = s:GetPos():Distance(s.Goal), Stucks = s.TW_Stucks or 0 } end
	end
	timer.Simple(8, function()
		local moving, stuck = 0, 0
		for s, was in pairs(first) do
			if IsValid(s) and s.Goal and not IsValid(s.Enemy) and s:GetPos():Distance(s.Goal) > 150 then
				moving = moving + 1
				local pos = s:GetPos()
				local stucks = (s.TW_Stucks or 0) - was.Stucks
				if was.Gap - pos:Distance(s.Goal) < 50 or stucks >= 2 then -- no headway toward its goal, or stuck again and again
					stuck = stuck + 1
					local ahead = s:GetForward()
					local blocked, clear = {}, nil
					for h = 8, 80, 12 do
						local tr = util.TraceLine({ start = pos + Vector(0, 0, h), endpos = pos + Vector(0, 0, h) + ahead * 40, filter = s, mask = MASK_SOLID })
						if tr.Hit then blocked[#blocked + 1] = h elseif not clear and #blocked > 0 then clear = h end
					end
					MsgN(string.format("[TW-stuck] %s (stuck %dx) at %s goal %.0f away (dz %.0f) blocked at %s clear at %s nav %s", s.TWKind or s:GetModel(), stucks,
						tostring(pos), pos:Distance(s.Goal), s.Goal.z - pos.z, table.concat(blocked, ","), tostring(clear), tostring(navmesh.GetNavArea(pos, 40) ~= nil)))
				end
			end
		end
		MsgN(string.format("[TW-stuck] %d of %d soldiers on the move made no headway in 8 s", stuck, moving))
		local worst, worstStucks = nil, 1 -- the most often stuck one, filmed from behind and above by the first human
		for s, was in pairs(first) do
			if IsValid(s) and (s.TW_Stucks or 0) - was.Stucks > worstStucks then worst, worstStucks = s, (s.TW_Stucks or 0) - was.Stucks end
		end
		local ply = player.GetHumans()[1]
		if IsValid(worst) and IsValid(ply) then
			if not ply:Alive() then ply:Spawn() end
			ply:GodEnable()
			ply:SetMoveType(MOVETYPE_NOCLIP)
			local at = worst:GetPos() + Vector(0, 0, 40)
			local eye = at - worst:GetForward() * 220 + Vector(0, 0, 120)
			ply:SetPos(eye - Vector(0, 0, 64))
			ply:SetEyeAngles((at - eye):Angle())
			timer.Simple(0.6, function()
				if not IsValid(ply) then return end
				ply:SendLua([[hook.Add("PostRender","tw_shot",function() hook.Remove("PostRender","tw_shot") file.CreateDir("tw_shots") ]]
					.. [[file.Write("tw_shots/stuck.jpg",render.Capture({format="jpeg",x=0,y=0,w=ScrW(),h=ScrH(),quality=90})) end)]])
				MsgN("[TW-stuck] filmed the soldier stuck " .. worstStucks .. "x at " .. tostring(worst:GetPos()))
			end)
		end
	end)
end

Probes.fortlight = function()
	-- The client's light at each standing fortification piece (origin and 30 over it), and whether the origin is in solid:
	-- a piece drawn black lights from a point under the ground. -> client console "[TW-light]".
	local ply = player.GetHumans()[1]
	if not IsValid(ply) then MsgN("[TW-light] no human player") return end
	local list = {}
	for _, ent in ipairs(ents.GetAll()) do
		if ent.TW_Fort and IsValid(ent) then
			local pos = ent:GetPos()
			local solid = util.TraceLine({ start = pos + Vector(0, 0, 1), endpos = pos, mask = MASK_SOLID_BRUSHONLY }).StartSolid
			list[#list + 1] = string.format("{%d,%.1f,%.1f,%.1f,%s}", ent:EntIndex(), pos.x, pos.y, pos.z, tostring(solid))
			MsgN(string.format("[TW-light] server piece %d slot %s at %s origin in solid %s", ent:EntIndex(), tostring(ent.TW_Slot), tostring(pos), tostring(solid)))
		end
	end
	ply:SendLua("for _,p in ipairs({" .. table.concat(list, ",") .. "}) do local v=Vector(p[2],p[3],p[4]) local e=Entity(p[1]) "
		.. "print('[TW-light]',p[1],'origin',render.GetLightColor(v),'up30',render.GetLightColor(v+Vector(0,0,30)),'ent',IsValid(e) and render.GetLightColor(e:GetPos()) or '-') end")
end

Probes.ledgershots = function()
	-- Client captures for the bug ledger rows a server cannot judge: the first human is moved (noclip) to look at the
	-- longest standing wall from behind and above (H26, H1), at a rifleman's hands from close (H4), then back where he was
	-- for the HUD (E2). Each frame -> the client's data/tw_shots/ledger_<name>.jpg. About 12 s.
	local ply = player.GetHumans()[1]
	if not IsValid(ply) then MsgN("[TW-shots] no human player") return end
	if not ply:Alive() then ply:Spawn() end -- a dead player sees the battle cam (cl_ambience.lua), not his own view
	local hadGod = ply:HasGodMode()
	ply:GodEnable()
	for _, kind in ipairs({ "combine", "rebels" }) do -- each cover model's measured length and turn (F.ModelSpan)
		for _, model in ipairs(TW.Infantry.Kinds[kind] and TW.Infantry.Kinds[kind].Cover or {}) do
			local length, turn = TW.Fort.ModelSpan(model)
			MsgN(string.format("[TW-shots] span %s %s length %.0f turn %d", kind, model, length, turn))
		end
	end
	local home, homeAng, homeMove = ply:GetPos(), ply:EyeAngles(), ply:GetMoveType()
	local function Shot(name)
		ply:SendLua(string.format([[hook.Add("PostRender","tw_shot",function() hook.Remove("PostRender","tw_shot") file.CreateDir("tw_shots") ]]
			.. [[file.Write("tw_shots/ledger_%s.jpg",render.Capture({format="jpeg",x=0,y=0,w=ScrW(),h=ScrH(),quality=90})) end)]], name))
		MsgN("[TW-shots] " .. name)
	end
	local function Look(from, at)
		ply:SetMoveType(MOVETYPE_NOCLIP)
		ply:SetPos(from - Vector(0, 0, 64)) -- eye height over the feet
		ply:SetEyeAngles((at - from):Angle())
	end
	local wall
	for _, list in pairs(TW.Fort.Pieces) do
		local standing = {}
		for _, ent in ipairs(list) do if IsValid(ent) and not ent.TW_Wrecked then standing[#standing + 1] = ent end end
		if not wall or #standing > #wall then wall = standing end
	end
	local soldier
	for _, s in ipairs(ents.FindByClass("tw_soldier")) do
		if not s.Arch and not s.TW_Manned and s:GetNW2String("TWWep", "") ~= "" then soldier = s break end
	end
	local steps = {}
	if wall and #wall > 0 then
		local mid = Vector(0, 0, 0)
		for _, ent in ipairs(wall) do mid = mid + ent:GetPos() end
		mid = mid / #wall
		local site = wall[1].TW_Fort
		local inside = site and (isvector(site.Pos) and site.Pos or (IsValid(site) and site:GetPos()) or (site.Cell and TW.Sectors.Spot[site.Cell])) or mid
		local toInside = inside - mid
		local back = Vector(toInside.x, toInside.y, 0):GetNormalized()
		steps[#steps + 1] = function() Look(mid + back * 420 + Vector(0, 0, 260), mid) end
		steps[#steps + 1] = function() Shot("wall_behind") end
		steps[#steps + 1] = function() Look(mid - back * 500 + Vector(0, 0, 120), mid) end
		steps[#steps + 1] = function() Shot("wall_front") end
		MsgN(string.format("[TW-shots] wall of %d pieces at %s", #wall, tostring(mid)))
		for _, ent in ipairs(ents.FindInSphere(mid, 260)) do -- what stands at the wall (a stray prop shows in the shots)
			if ent:GetClass() ~= "tw_soldier" and not ent:IsPlayer() and ent:GetModel() then
				MsgN(string.format("[TW-shots] near %s %s %s fort=%s slot=%s color=%s mat=%s", ent:GetClass(), ent:GetModel(), tostring(ent:GetPos()),
					tostring(ent.TW_Fort ~= nil), tostring(ent.TW_Slot), tostring(ent:GetColor()), ent:GetMaterial()))
			end
		end
	else MsgN("[TW-shots] no wall standing") end
	if IsValid(soldier) then
		steps[#steps + 1] = function()
			if not IsValid(soldier) then return end
			local eye = soldier:GetPos() + Vector(0, 0, 50)
			Look(eye + soldier:GetForward() * 70 + soldier:GetRight() * 30 + Vector(0, 0, 10), eye - Vector(0, 0, 8))
			timer.Simple(0.25, function() Shot("hands") end) -- before he walks out of frame
		end
	else MsgN("[TW-shots] no rifleman") end
	steps[#steps + 1] = function()
		ply:SetPos(home) ply:SetEyeAngles(homeAng) ply:SetMoveType(homeMove)
		if not hadGod then ply:GodDisable() end
	end
	steps[#steps + 1] = function() Shot("hud") end
	for i, step in ipairs(steps) do timer.Simple(i * 1.2, function() if IsValid(ply) then step() end end) end
	timer.Simple(#steps * 1.2 + 1, function() MsgN("[TW-shots] done") end)
end

Probes.infab = function(ply, args)
	-- A/B of TW soldiers' whole cost (their Lua and the engine's NextBot work, which only runs from their think): 5 s of
	-- client frames as they are, 5 s with every soldier's Think and BehaveUpdate skipped, then restored.
	-- -> data/tw_live/infab.json
	local soldierClass = scripted_ents.GetStored("tw_soldier")
	local classTable = soldierClass and soldierClass.t
	if not classTable then MsgN("[TW-live] infab: no tw_soldier class") return end
	local think, behave = classTable.Think, classTable.BehaveUpdate
	local function Fps(tag) for _, ply in ipairs(player.GetHumans()) do ply:ConCommand("tw_live_cl_fps " .. tag) end end
	Fps("inf_live")
	timer.Simple(5.5, function()
		classTable.Think = function(me) me:NextThink(CurTime() + 0.5) return true end
		classTable.BehaveUpdate = function() end
		Fps("inf_paused")
		timer.Simple(5.5, function()
			if classTable.Think ~= think then classTable.Think = think end
			if classTable.BehaveUpdate ~= behave then classTable.BehaveUpdate = behave end
			for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do soldier:NextThink(CurTime()) end
			timer.Simple(1, function()
				local function ReadFps(tag) return util.JSONToTable(file.Read("tw_live/fps_" .. tag .. ".json", "DATA") or "") or {} end
				file.Write("tw_live/infab.json", util.TableToJSON({ Soldiers = #ents.FindByClass("tw_soldier"),
					ClientLive = ReadFps("inf_live"), ClientPaused = ReadFps("inf_paused") }, true))
				MsgN("[TW-live] soldier A/B written")
			end)
		end)
	end)
end

Probes.physab = function(ply, args)
	-- A/B of TW vehicles' physics cost: 5 s of client frames and server ticks as they are, 5 s with every TW part
	-- frozen, then restored. The client windows matter on a listen server, where ticks keep up and frames pay.
	-- -> data/tw_live/physab.json
	local parts = {}
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		for _, ent in ipairs(unit.Ents or {}) do
			local phys = IsValid(ent) and ent:GetPhysicsObject()
			if IsValid(phys) and phys:IsMotionEnabled() then parts[#parts + 1] = phys end
		end
	end
	local windows = { {}, {} }
	local phase, lastStamp = 1, SysTime()
	hook.Add("Tick", "TW_LivePhysAB", function()
		local now = SysTime()
		local window = windows[phase]
		if window then window[#window + 1] = (now - lastStamp) * 1000 end
		lastStamp = now
	end)
	local function Stats(samples)
		local sum, maximum, over = 0, 0, 0
		for _, ms in ipairs(samples) do sum, maximum = sum + ms, math.max(maximum, ms) if ms > 50 then over = over + 1 end end
		return { Ticks = #samples, AvgMs = #samples > 0 and sum / #samples or 0, MaxMs = maximum, Over50 = over }
	end
	local function Fps(tag) for _, ply in ipairs(player.GetHumans()) do ply:ConCommand("tw_live_cl_fps " .. tag) end end
	Fps("phys_live")
	timer.Simple(5.5, function()
		phase = 2
		for _, phys in ipairs(parts) do if IsValid(phys) then phys:EnableMotion(false) end end
		Fps("phys_frozen")
		timer.Simple(5.5, function()
			phase = 3
			hook.Remove("Tick", "TW_LivePhysAB")
			for _, phys in ipairs(parts) do if IsValid(phys) then phys:EnableMotion(true) phys:Wake() end end
			timer.Simple(1, function()
				local function ReadFps(tag) return util.JSONToTable(file.Read("tw_live/fps_" .. tag .. ".json", "DATA") or "") or {} end
				file.CreateDir("tw_live")
				file.Write("tw_live/physab.json", util.TableToJSON({ Parts = #parts, Live = Stats(windows[1]), Frozen = Stats(windows[2]),
					ClientLive = ReadFps("phys_live"), ClientFrozen = ReadFps("phys_frozen") }, true))
				MsgN("[TW-live] physics A/B written")
			end)
		end)
	end)
end

Probes.physunit = function(ply, args)
	-- Which TW vehicle's physics costs the frames: a 4 s baseline, then each unit (up to 6) frozen alone for 4 s, then
	-- restored; client FPS (tw_live_cl_fps) and server tick cost per window, with the unit's state.
	-- -> data/tw_live/physunit.json
	local units = {}
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		local parts, classes = {}, {}
		for _, ent in ipairs(unit.Ents or {}) do
			local phys = IsValid(ent) and ent:GetPhysicsObject()
			if IsValid(phys) and phys:IsMotionEnabled() then parts[#parts + 1] = phys classes[ent:GetClass()] = (classes[ent:GetClass()] or 0) + 1 end
		end
		if #parts > 0 and #units < 6 then
			units[#units + 1] = { U = unit, Parts = parts, Info = { Id = unit.Id, Name = unit.Entry and unit.Entry.Name, Why = tostring(unit.Why),
				Kmh = unit.Vel and math.floor(unit.Vel:Length() * 0.09144) or -1, Stuck = unit.StuckTotal, Moving = parts and #parts, Classes = classes,
				Wheeled = unit.Wheeled, NoReverse = unit.NoReverse } }
		end
	end
	local rows, currentRow, lastStamp = {}, nil, SysTime()
	hook.Add("Tick", "TW_LivePhysUnit", function()
		local now = SysTime()
		if currentRow then currentRow.Ticks, currentRow.Sum = currentRow.Ticks + 1, currentRow.Sum + (now - lastStamp) * 1000 end
		lastStamp = now
	end)
	local function Window(index, tag, done)
		currentRow = { Tag = tag, Ticks = 0, Sum = 0 }
		rows[index] = currentRow
		for _, human in ipairs(player.GetHumans()) do human:ConCommand("tw_live_cl_fps " .. tag) end
		timer.Simple(4.5, done)
	end
	local function Step(unitIndex)
		if unitIndex > #units then
			hook.Remove("Tick", "TW_LivePhysUnit")
			timer.Simple(1, function()
				local out = {}
				for i, row in ipairs(rows) do
					local fpsData = util.JSONToTable(file.Read("tw_live/fps_" .. row.Tag .. ".json", "DATA") or "") or {}
					out[i] = { Tag = row.Tag, TickMs = row.Ticks > 0 and row.Sum / row.Ticks or 0, FPS = fpsData.FPS, FrameMs = fpsData.AvgMs, Focused = fpsData.Focused,
						Unit = i > 1 and units[i - 1].Info or nil }
				end
				file.CreateDir("tw_live")
				file.Write("tw_live/physunit.json", util.TableToJSON(out, true))
				MsgN("[TW-live] per-unit physics A/B written")
			end)
			return
		end
		local unit = units[unitIndex]
		for _, phys in ipairs(unit.Parts) do if IsValid(phys) then phys:EnableMotion(false) end end
		Window(unitIndex + 1, "pu" .. unitIndex, function()
			for _, phys in ipairs(unit.Parts) do if IsValid(phys) then phys:EnableMotion(true) phys:Wake() end end
			Step(unitIndex + 1)
		end)
	end
	Window(1, "pu0", function() Step(1) end)
end

Probes.addons = function(ply, args)
	-- Every Workshop addon the game knows (title, id, mounted, tags, models, size): read only -> data/tw_live/addons.json
	local out = {}
	for _, addon in ipairs(engine.GetAddons and engine.GetAddons() or {}) do
		out[#out + 1] = { Title = addon.title, Wsid = tostring(addon.wsid), Mounted = addon.mounted, Downloaded = addon.downloaded, Tags = addon.tags,
			Models = addon.models, Size = addon.size, File = addon.file }
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/addons.json", util.TableToJSON(out, true))
	MsgN("[TW-live] addons written: " .. #out)
end

Probes.autotest = function(ply, args)
	-- ACF's own autotester on every baseplate: which tests fail, with their first messages.
	local out = {}
	for _, baseplate in ipairs(ents.FindByClass("acf_baseplate")) do
		if ACF and ACF.RunAllBaseplateAutotests then
			local ok, results, faults = pcall(ACF.RunAllBaseplateAutotests, baseplate)
			local owner = baseplate.CPPIGetOwner and baseplate:CPPIGetOwner()
			local report = { Index = baseplate:EntIndex(), Owner = IsValid(owner) and owner:IsPlayer() and owner:Nick() or tostring(owner), TW = baseplate.TW_Unit ~= nil,
				Faults = ok and faults or -1, Failed = {} }
			if ok then
				for _, test in ipairs(results) do
					if not test.OK then
						local msgs = {}
						if istable(test.Results) then
							for i = 1, math.min(#test.Results, 3) do
								local fault = test.Results[i]
								msgs[#msgs + 1] = (IsValid(fault.Ent) and fault.Ent:GetClass() .. "#" .. fault.Ent:EntIndex() .. ": " or "") .. tostring(fault.Msg)
							end
						else msgs[1] = tostring(test.Results) end
						report.Failed[test.Test.ID] = { N = istable(test.Results) and #test.Results or 1, First = msgs }
					end
				end
			else report.Error = tostring(results) end
			out[#out + 1] = report
		end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/autotest.json", util.TableToJSON(out, true))
	MsgN("[TW-live] autotest written")
end

Probes.ents = function(ply, args)
	-- Everything spawned after map load (not map entities), grouped by prop-protection owner and TW tag.
	local groups = {}
	for _, ent in ipairs(ents.GetAll()) do
		if ent:MapCreationID() == -1 and not ent:IsWeapon() and not ent:IsPlayer() then
			local owner = ent.CPPIGetOwner and ent:CPPIGetOwner()
			local key = (IsValid(owner) and owner:IsPlayer() and ("player " .. owner:Nick()) or tostring(owner)) .. (ent.TW_Unit and " [TW unit]" or (ent.TW_Squad and " [TW soldier]" or ""))
			local group = groups[key] or { N = 0, Seats = 0, Crews = 0, Baseplates = 0, Controllers = 0, Classes = {} }
			groups[key] = group
			group.N = group.N + 1
			local className = ent:GetClass()
			if ent:IsVehicle() then group.Seats = group.Seats + 1 end
			if className == "acf_crew" then group.Crews = group.Crews + 1 end
			if className == "acf_baseplate" then group.Baseplates = group.Baseplates + 1 end
			if className == "acf_controller" then group.Controllers = group.Controllers + 1 end
			group.Classes[className] = (group.Classes[className] or 0) + 1
		end
	end
	for _, group in pairs(groups) do
		local classList = {}
		for className, count in pairs(group.Classes) do classList[#classList + 1] = className .. "=" .. count end
		table.sort(classList)
		group.Classes = table.concat(classList, " ", 1, math.min(#classList, 12))
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/ents.json", util.TableToJSON(groups, true))
end

Probes.clinfo = function(ply, args) -- what the clients report back (userinfo convars), to check the client command path
	local out = {}
	for _, human in ipairs(player.GetHumans()) do out[human:Nick()] = { tw_hud_units = human:GetInfoNum("tw_hud_units", -1), tw_hud = human:GetInfoNum("tw_hud", -1) } end
	file.CreateDir("tw_live")
	file.Write("tw_live/clinfo.json", util.TableToJSON(out, true))
end

Probes.owners = function(ply, args)
	file.CreateDir("tw_live")
	file.Write("tw_live/owners.json", util.TableToJSON(Owners(), true))
	MsgN("[TW-live] owners written: data/tw_live/owners.json")
end

-- Probes that keep sampling after the call, and for how long unless the command says (seconds).
local PROBE_SECONDS = { slowticks = 60, ammo = 120, gc = 90, gcspy = 120 }
local function Announce(name, args, ok, err)
	local task = TW.Task
	if not (task and task.Start) then return end
	local id, seconds = "probe:" .. name, ok and PROBE_SECONDS[name] and (tonumber(args[2]) or PROBE_SECONDS[name])
	task.Start(id, "Measuring: " .. name, { Eta = seconds or nil })
	if seconds then timer.Simple(seconds, function() TW.Task.End(id, true) end) else task.End(id, ok, not ok and err or nil) end
end

concommand.Add("tw_live_report", function(ply, _, args)
	if not TW.Allowed(ply, "debug") then return end
	local probe = Probes[args[1] or ""]
	if probe then
		-- A probe that fails says so in a file: the console is not always readable from outside the game.
		local ok, err = pcall(probe, ply, args)
		file.Write("tw_live/probe_error.json", util.TableToJSON({ Probe = args[1], T = math.floor(CurTime()), Ok = ok, Err = not ok and tostring(err) or nil }, true))
		Announce(args[1], args, ok, err)
		return
	end
	Live.Write(args[1] == "seats")
	MsgN("[TW-live] report written: data/tw_live/report.json" .. (args[1] == "seats" and " (with seat hooks)" or ""))
end, nil, "Live testing: write data/tw_live/report.json, or a probe: seats, prof, alloc, hitches, gc, gcspy, calib, war, ... (dev/docs/LIVE.md).")

-- The file command channel (data/tw_live/cmd.txt) is sv_live_cmd.lua.

-- Player paste watch (owner: "my AdvDupe2 tank comes out unlinked / cannot be entered"): when a player's AdvDupe2 paste
-- finishes, record its size and run ACF's autotester 3 s later; any player part removed within 2 minutes of spawning is
-- logged with whoever called Remove(). Results go into data/tw_live/pastes.json (newest first).
Live.Pastes = Live.Pastes or {}
local function SavePastes()
	file.CreateDir("tw_live")
	file.Write("tw_live/pastes.json", util.TableToJSON(Live.Pastes, true))
end
hook.Add("AdvDupe_FinishPasting", "TW_LivePasteWatch", function(data)
	if not LiveCvar:GetBool() then return end
	local info = data and data[1]
	local ply = info and info.Player
	local created = info and info.CreatedEntities
	if not (IsValid(ply) and type(created) == "table") then return end
	local record = { Player = ply:Nick(), At = math.floor(CurTime()), Parts = 0, Baseplates = {}, Removed = {} }
	for _, ent in pairs(created) do
		if IsValid(ent) then
			record.Parts = record.Parts + 1
			ent.TW_LivePaste, ent.TW_LiveBorn = record, CurTime()
			if ent:GetClass() == "acf_baseplate" then record.Baseplates[#record.Baseplates + 1] = ent end
		end
	end
	table.insert(Live.Pastes, 1, record)
	Live.Pastes[6] = nil
	timer.Simple(3, function()
		record.Autotest = {}
		for _, baseplate in ipairs(record.Baseplates) do
			if IsValid(baseplate) and ACF and ACF.RunAllBaseplateAutotests then
				local ok, results, faults = pcall(ACF.RunAllBaseplateAutotests, baseplate)
				local summary = { Faults = ok and faults or -1, Failed = {} }
				for _, test in ipairs(ok and results or {}) do
					if not test.OK then
						local first = istable(test.Results) and test.Results[1]
						summary.Failed[test.Test.ID] = { N = istable(test.Results) and #test.Results or 1,
							First = first and ((IsValid(first.Ent) and first.Ent:GetClass() .. ": " or "") .. tostring(first.Msg)) or tostring(test.Results) }
					end
				end
				record.Autotest[#record.Autotest + 1] = summary
			end
		end
		for i, baseplate in ipairs(record.Baseplates) do record.Baseplates[i] = IsValid(baseplate) and baseplate:EntIndex() or -1 end
		SavePastes()
	end)
end)
-- Who removed a watched player part: Entity:Remove is wrapped only while tw_live is 1 (a patch registry entry,
-- installed and taken off by the convar).
TW.Patches.Register({ Name = "live_remove",
	Get = function() return FindMetaTable("Entity").Remove end,
	Set = function(replacement) FindMetaTable("Entity").Remove = replacement end,
	Make = function(orig)
		return function(me, ...)
			local record = me.TW_LivePaste
			if record and CurTime() - (me.TW_LiveBorn or 0) < 120 and #record.Removed < 10 then
				record.Removed[#record.Removed + 1] = { Class = me:GetClass(), After = math.floor(CurTime() - me.TW_LiveBorn),
					By = (debug.traceback("", 2) or ""):gsub("\n", " <"):sub(1, 400) }
				SavePastes()
			end
			return orig(me, ...)
		end
	end })
do -- a server still running the wrapper from before the registry: its original comes back first
	local entityMeta = FindMetaTable("Entity")
	if entityMeta.TWLiveOrigRemove and entityMeta.Remove == entityMeta.TWLiveRemoveWrapper then entityMeta.Remove = entityMeta.TWLiveOrigRemove end
	entityMeta.TWLiveOrigRemove, entityMeta.TWLiveRemoveWrapper = nil, nil
end
local function RemoveWatch(enabled)
	if enabled then TW.Patches.Install("live_remove") else TW.Patches.Restore("live_remove") end
end
Live.RemoveWatch = RemoveWatch
RemoveWatch(LiveCvar:GetBool())
cvars.AddChangeCallback("tw_live", function(_, _, newValue) RemoveWatch(newValue ~= "0") end, "TW_LiveRemoveWatch")

-- Hitch catcher: in singleplayer a slow server tick freezes the client frame. Every tick counts what happened in it
-- (entities created and removed, ACF damage events, TW paste active, TW scheduler ms); a tick over HITCH_MS is kept
-- (last 40) with those counts and its gap from the previous tick. `tw_live_report hitches` writes them.
local HITCH_MS = 100
Live.Hitches = Live.Hitches or {}
local HitchCreated, HitchRemoved, HitchAcfDamage = 0, 0, 0
hook.Add("OnEntityCreated", "TW_LiveHitchC", function() HitchCreated = HitchCreated + 1 end)
hook.Add("EntityRemoved", "TW_LiveHitchR", function() HitchRemoved = HitchRemoved + 1 end)
hook.Add("ACF_OnDamageEntity", "TW_LiveHitchD", function() HitchAcfDamage = HitchAcfDamage + 1 end)
local HitchLastAt, HitchLastHeap
hook.Add("Tick", "TW_LiveHitch", function()
	if not LiveCvar:GetBool() then HitchLastAt = nil return end -- off: one convar read a tick, nothing else
	local now, heap = SysTime(), collectgarbage("count")
	local ms = HitchLastAt and (now - HitchLastAt) * 1000 or 0
	local heapDrop = HitchLastHeap and HitchLastHeap - heap or 0 -- a big drop inside one slow tick is the garbage collector's pause
	HitchLastAt, HitchLastHeap = now, heap
	if ms > HITCH_MS and ms < 20000 then
		table.insert(Live.Hitches, 1, { Ms = math.floor(ms), At = math.floor(CurTime()), Created = HitchCreated, Removed = HitchRemoved, AcfDamage = HitchAcfDamage,
			Paste = TW.Paste and TW.Paste.Active and true or false, Units = TW.Units and #TW.Units.List or 0, Ents = #ents.GetAll(), HeapMB = math.floor(heap / 1024), HeapDropMB = math.floor(heapDrop / 1024) })
		Live.Hitches[41] = nil
	end
	HitchCreated, HitchRemoved, HitchAcfDamage = 0, 0, 0
end)

Probes.features = function() include("tw/dev/smoke_features.lua") end
Probes.buy = function() include("tw/dev/smoke_buy.lua") end
Probes.lib = function() include("tw/dev/use_testbeds.lua") end
Probes.vehiclebait = function() include("tw/dev/probe_vehiclebait.lua") end -- a player in his own ACF tank against the war (H24, H21)
Probes.veh = function() include("tw/dev/smoke_veh.lua") end
Probes.chassis = function(_, args) TW.ChassisProbe = TW.ChassisProbe or {} TW.ChassisProbe.Clean = args[2] == "clean" TW.ChassisProbe.Shot = args[2] == "shot" and (tonumber(args[3]) or 1) or nil TW.ChassisProbe.Drive = args[2] == "drive" TW.ChassisProbe.Fire = args[2] == "fire" TW.ChassisProbe.PickArgs = args[2] == "show" and { args[3], args[4], args[5] } or nil include((args[2] == "show" or args[2] == "shot" or args[2] == "drive" or args[2] == "fire") and "tw/dev/probe_chassis_show.lua" or "tw/dev/probe_chassis.lua") end -- a generated vehicle pasted and checked (G8)
Probes.tb23 = function() include("tw/dev/only_tb23.lua") end
Probes.streets = function() include("tw/dev/probe_streets.lua") end
Probes.forts = function() include("tw/dev/probe_forts.lua") end -- why each side fortifies or not (sv_fort_why.lua) -- the map's street widths and corners for the realism audit (REALISM.md)
Probes.groundgap = function() include("tw/dev/probe_groundgap.lua") end
Probes.ford = function() include("tw/dev/probe_ford.lua") end
Probes.engines = function() include("tw/dev/probe_engines.lua") end
-- `tw_live_report restyle`: the version 2 tanks built again (Foundry.Prebuild's job) with the dress as it is now; once the
-- job is done, the generated tanks' cached builds are dropped so the next paste of each uses the new one.
Probes.restyle = function()
	if not (TW.Foundry and TW.Vehicles) or TW.JobRunning("foundry_v2") then return end
	TW.Foundry.Prebuild(TW.Vehicles.Library)
	timer.Create("TW_LiveRestyle", 2, 60, function()
		if TW.JobRunning("foundry_v2") then return end
		timer.Remove("TW_LiveRestyle")
		local dropped = 0
		for id, entry in pairs(TW.Vehicles.Library) do
			if istable(entry) and entry.Generated and entry.Generated.Class == "tank" and TW.Vehicles.Cache[id] then TW.Vehicles.Cache[id], dropped = nil, dropped + 1 end
		end
		MsgN("[TW-live] restyle: v2 tanks rebuilt, " .. dropped .. " cached builds dropped")
	end)
end
Probes.vguns = function() include("tw/dev/probe_vguns.lua") end -- each vehicle: roster entry, ACF guns, visual meshes
Probes.vdress = function() include("tw/dev/probe_vdress.lua") end -- why a generated vehicle is or is not dressed
Probes.vstuck = function() include("tw/dev/probe_vstuck.lua") end -- each ordered vehicle: route, water, floors, deck overhead, headway
Probes.clengines = function() for _, human in ipairs(player.GetHumans()) do human:SendLua("local t={} for _,e in ipairs(ents.FindByClass('acf_engine')) do local p=e:GetParent() t[#t+1]=tostring(e:GetPos())..'/'..tostring(p:IsValid() and p:GetPos())..'/'..tostring(e.Sound~=nil) end file.Write('tw_live/eng_cl.txt',table.concat(t,'|'))") end end -- each engine the client knows: its position and its parent's -- each vehicle's engine on the server and the client (engine sound) -- a river's depth and decks across the map (navigation) -- how high each vehicle's plate, wheels and lowest armour ride over the ground

-- doctrine (stroke B, sh_doctrine.lua): each side's live doctrine, mood and the general's force pick; then one side's
-- mood is pushed past the shift threshold and D.Think runs, so the switch, its announcement and the general's new
-- doctrine show in the log; then the mood is evened out and the side must return to its own doctrine.
Probes.doctrine = function()
	local D = TW.Doctrine
	D.Think()
	local sides, pick = TW.ActiveBases(), nil
	for _, side in ipairs(sides) do
		local memo, general = D.Live[side], side.TWState and side.TWState.General
		MsgN(string.format("[TW-live] doctrine: %s fights %s (mood %.2f, stance %s), general %s, force want %s", side:GetFactionName(),
			memo and memo.Name or "?", memo and memo.Mood or 0, tostring(memo and memo.Stance), general and general.Doctrine or "-", general and tostring(general.Want) or "-"))
		if memo and memo.Name ~= "swarm" and not pick then pick = side end
	end
	if not pick then MsgN("[TW-live] doctrine: FAIL no side with a reading that can adapt") return end
	local memo, general = D.Live[pick], pick.TWState and pick.TWState.General
	local home = memo.Name
	memo.Mood = home == "fortress" and 0.95 or -0.95
	D.Think()
	local switched = memo.Name
	local switchedGeneral = general and general.Doctrine or "-"
	local generalOk = not general or general.Doctrine == (D.Named(switched).General or general.HomeDoctrine)
	memo.Mood, memo.Stance = 0, nil
	D.Think()
	local returned = memo.Name
	MsgN(string.format("[TW-live] doctrine: %s %s: %s -> %s (general %s) -> %s", (switched ~= home and generalOk and returned == home) and "PASS" or "FAIL",
		pick:GetFactionName(), home, switched, switchedGeneral, returned))
end
