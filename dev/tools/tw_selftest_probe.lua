-- TW headless self-test probe. Deployed by dev/tools/selftest.py into the dedicated server's
-- lua/autorun/server/ for one run, then removed. Reads data/tw_selftest/job.txt (JSON), spawns
-- two hostile bases far apart on the nav graph, lets them fight, samples state once a second,
-- and writes data/tw_selftest/result.txt + done.txt.
if not SERVER then return end

local DIR = "tw_selftest"
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
local Seed = tonumber(Job.seed) or os.time() % 100000 -- recorded in result.json: rerun with --seed to repeat a run
math.randomseed(Seed)
local Duration = Job.duration or 240
local Rows, Notes, Errors, Bench, NPCBench = {}, {}, {}, {}, {}
local C = { shots = 0, rack_shots = 0, hits = 0, kills = 0, caps = 0, lost = 0, recycled = 0, ready = 0 }
local Start, Done

local function Log(Fmt, ...) local S = string.format(Fmt, ...) print("[TWTEST] " .. S) Notes[#Notes + 1] = S end

-- Fail fast: the first fatal condition opens a short grace window (to catch cascading errors), then the run ends
-- with reason "early: <why>". job.keep_going = true records the same fatals but runs the full duration.
local Fatal, FatalAt
local Grace = Job.grace or 6
local function MarkFatal(Why)
	if Fatal then return end
	Fatal, FatalAt = Why, SysTime()
	Log("FATAL: %s%s", Why, Job.keep_going and " (keep_going: continuing)" or "")
end

local function IsPBText(Text)
	Text = string.lower(Text)
	return string.find(Text, "pb_npc_bases", 1, true) or string.find(Text, "Total Warfare", 1, true) or string.find(Text, "total_warfare", 1, true) or string.find(Text, "[tw]", 1, true) or string.find(Text, "lua/tw/", 1, true)
end

-- Fatal only when TW's own code threw: the innermost non-C frame decides. Errors raised inside another addon
-- (even when TW called it) are counted as OUTSIDE and logged once; they are findings, not run-enders.
local Outside = {}
local function Origin(Err, Stack)
	local File = string.match(tostring(Err), "^([^:]+%.lua):")
	if File then return File end
	if type(Stack) == "table" then
		for _, F in ipairs(Stack) do
			local Src = type(F) == "table" and (F.File or F.short_src or F.source) or nil
			if Src and not string.find(Src, "[C]", 1, true) then return Src end
		end
	end
end

hook.Add("OnLuaError", "TWTest", function(Err, Realm, Stack, Name)
	if #Errors < 200 then Errors[#Errors + 1] = tostring(Err) end
	local File = Origin(Err, Stack)
	if File and IsPBText(File) then
		MarkFatal("TW Lua error: " .. tostring(Err))
	elseif IsPBText(tostring(Err)) or IsPBText(tostring(Name)) then
		MarkFatal("TW Lua error: " .. tostring(Err))
	else
		local Key = string.sub(tostring(Err), 1, 120)
		if not Outside[Key] then Log("OUTSIDE error (not fatal): %s", Key) end
		Outside[Key] = (Outside[Key] or 0) + 1
	end
end)

-- Errors TW reports itself (scheduler pcalls use ErrorNoHaltWithStack and never reach OnLuaError).
for _, Fn in ipairs({ "ErrorNoHalt", "ErrorNoHaltWithStack" }) do
	local Orig = _G[Fn]
	_G[Fn] = function(...)
		local Parts = {}
		for I = 1, select("#", ...) do Parts[I] = tostring((select(I, ...))) end
		local Text = table.concat(Parts)
		if IsPBText(Text) then
			if #Errors < 200 then Errors[#Errors + 1] = Text end
			MarkFatal("TW error: " .. string.sub(Text, 1, 160))
		end
		return Orig(...)
	end
end

local function WrapFire(Class, Key)
	local Stored = scripted_ents.GetStored(Class)
	if not Stored or not Stored.t.Shoot or Stored.t.TWTestWrapped then return end
	local Orig = Stored.t.Shoot
	Stored.t.TWTestWrapped = true
	Stored.t.Shoot = function(Self, ...)
		local U = Self.TW_Unit
		if U then
			C[Key] = C[Key] + 1
			local T = U.Target
			local K = Key .. (not T and "_notarget" or T.Unit and "_at_vehicle" or T.Npc and "_at_infantry" or T.Ply and "_at_player" or "_at_other")
			C[K] = (C[K] or 0) + 1
		end
		return Orig(Self, ...)
	end
end

hook.Add("TW_UnitReady", "TWTest", function(U) C.ready = C.ready + 1 Log("ready %s (%s) base=%s", U.Entry.Name, U.Role, U.Base:GetFactionName()) end)
-- ACF's autotester on every TW vehicle 5 s after it is ready: which faults TW's paste leaves (links, fuel, crew, armour).
hook.Add("TW_UnitReady", "TWTest_Autotest", function(U)
	timer.Simple(5, function()
		if not (U.Alive and IsValid(U.Baseplate) and ACF and ACF.RunAllBaseplateAutotests) then return end
		local Ok, Results, Faults = pcall(ACF.RunAllBaseplateAutotests, U.Baseplate)
		if not Ok then Log("autotest %s: error %s", U.Entry.Name, tostring(Results)) return end
		local Parts = {}
		for _, T in ipairs(Results) do
			if not T.OK then
				local N = istable(T.Results) and #T.Results or 1
				Parts[#Parts + 1] = T.Test.ID .. "=" .. N
				C["autotest_" .. T.Test.ID] = (C["autotest_" .. T.Test.ID] or 0) + N
			end
		end
		Log("autotest %s: %d faults [%s]", U.Entry.Name, Faults or 0, table.concat(Parts, " "))
	end)
end)
hook.Add("TW_ATLaunched", "TWTest", function(NPC, _, Prof)
	C.at_launched = (C.at_launched or 0) + 1 local K = Prof == "swep" and "at_launch_swep" or "at_launch_guided" C[K] = (C[K] or 0) + 1
	local W = Prof == "swep" and IsValid(NPC) and NPC.TW_SwepM and NPC.TW_SwepM.Launcher -- which pack launcher (combat-3)
	if W then C["at_launch_" .. W] = (C["at_launch_" .. W] or 0) + 1 end
end)
hook.Add("TW_ATDetonated", "TWTest", function(M, _, Why)
	C.at_detonated = (C.at_detonated or 0) + 1 local K = "at_end_" .. tostring(Why or "?") C[K] = (C[K] or 0) + 1
	local U = M and M.Target and M.Target.Unit -- a target inside its own base safe zone takes no ACF damage (sv_factions)
	if U and U.InSafe then C.at_end_insafe = (C.at_end_insafe or 0) + 1 end
end)
hook.Add("TW_ATEnded", "TWTest", function(_, Why) local K = "at_end_" .. tostring(Why or "?") C[K] = (C[K] or 0) + 1 end)
hook.Add("TW_ATDamage", "TWTest", function(_, Kind, Amount) local K = "at_dmg_" .. Kind C[K] = (C[K] or 0) + math.floor(Amount or 0) C["at_hits_" .. Kind] = (C["at_hits_" .. Kind] or 0) + 1 end)
hook.Add("TW_ATKill", "TWTest", function(U, Kind) C["at_kills_" .. Kind] = (C["at_kills_" .. Kind] or 0) + 1 Log("infantry %s killed %s (%s)", Kind, U.Entry.Name, U.Role) end)
-- Who calls Remove() on a live unit's baseplate (EntityRemoved runs at end of tick, after the caller is gone).
do
	local EMeta = FindMetaTable("Entity")
	local Orig = EMeta.TWTestOrigRemove or EMeta.Remove
	EMeta.TWTestOrigRemove = Orig
	EMeta.Remove = function(Self, ...)
		local U = Self.TW_Unit
		if U and U.Alive and Self == U.Baseplate and (C.remove_callers or 0) < 8 then
			C.remove_callers = (C.remove_callers or 0) + 1
			Log("Remove() called on %s baseplate by%s", U.Entry and U.Entry.Name or "?", (debug.traceback("", 2) or ""):gsub("\n", " <"):sub(1, 900))
		end
		return Orig(Self, ...)
	end
end
hook.Add("EntityRemoved", "TWTest_Removed", function(Ent)
	local U = Ent.TW_Unit
	if not U or not U.Alive then return end
	local R = U.RemovedLog or {}
	U.RemovedLog = R
	R[Ent:GetClass()] = (R[Ent:GetClass()] or 0) + 1
	local P = Ent:GetPos()
	U.RemovedAt = U.RemovedAt or string.format("t+%.1fs z=%d", CurTime() - (U.Spawned or CurTime()), P.z)
	-- Whole vehicles vanished with no damage in one map basin: name who removed the baseplate and which brushes are there.
	if Ent == U.Baseplate and (C.removal_traces or 0) < 6 then
		C.removal_traces = (C.removal_traces or 0) + 1
		local Near = {}
		for _, E in ipairs(ents.FindInSphere(P, 400)) do
			local Cl = E:GetClass()
			if Cl:find("trigger", 1, true) or Cl:find("func_", 1, true) or Cl:find("point_", 1, true) then Near[Cl] = (Near[Cl] or 0) + 1 end
		end
		local Parts = {}
		for Cl, N in pairs(Near) do Parts[#Parts + 1] = Cl .. "x" .. N end
		Log("baseplate removed: %s at %d,%d,%d water=%d brushes=[%s] by%s", U.Entry.Name, P.x, P.y, P.z, Ent:WaterLevel(),
			table.concat(Parts, " "), (debug.traceback("", 2) or ""):gsub("\n", " <"))
	end
end)
-- Infantry team kills: the attacker (a soldier, or a part of a vehicle) is on the dead soldier's side. TW_NPCKilled, not
-- OnNPCKilled: TW's own listener there returns a value (no kill feed for soldiers), which ends the hook call.
hook.Add("TW_NPCKilled", "TWTest_TeamKill", function(NPC, Att, Inf)
	local Sq = NPC.TW_Squad
	if not Sq then return end
	local function SideOf(E)
		if not IsValid(E) then return end
		if E.TW_Squad then return E.TW_Squad.Base end
		if E.TW_Unit then return E.TW_Unit.Base end
		if E.TW_ATM then return E.TW_ATM.Squad and E.TW_ATM.Squad.Base end
	end
	local S = SideOf(Att) or SideOf(Inf)
	if S and not TW.BasesHostile(S, Sq.Base) then
		C.team_kills_inf = (C.team_kills_inf or 0) + 1
		local Key = "tk_" .. (IsValid(Att) and Att:GetClass() or "none") .. "_" .. (IsValid(Inf) and Inf:GetClass() or "none")
		C[Key] = (C[Key] or 0) + 1
	end
	-- Soldiers lost to the other side (an infantry-only war fires no ACF gun: this is its sign of a fight).
	C.inf_lost = (C.inf_lost or 0) + 1
	if S and TW.BasesHostile(S, Sq.Base) then C.inf_lost_enemy = (C.inf_lost_enemy or 0) + 1 end
end)
hook.Add("TW_UnitDied", "TWTest", function(U, K)
	-- kills_all: vehicle kills plus deaths whose last damage came from infantry rockets/missiles (credited to no unit).
	local LD = U.LastDmg
	local Cls = LD and (LD.Class or LD.Inflictor) or ""
	if K or tostring(Cls):find("missile", 1, true) or tostring(Cls):find("rpg", 1, true) then C.kills_all = (C.kills_all or 0) + 1 end
	local InfKill = tostring(Cls):find("missile", 1, true) or tostring(Cls):find("rpg", 1, true)
	if K then C.kills = C.kills + 1 elseif InfKill then C.inf_kills = (C.inf_kills or 0) + 1 else C.unexplained_deaths = (C.unexplained_deaths or 0) + 1 end local D = U.LastDmg
	if K and K ~= U and not TW.BasesHostile(K.Base, U.Base) then C.team_kills = (C.team_kills or 0) + 1 Log("TEAM KILL %s killed ally %s", K.Entry.Name, U.Entry.Name) end
	local P = U.Pos
	Log("died %s killer=%s why=%s age=%.1f hp=%.2f pos=%s last_damage=%s", U.Entry.Name, K and K.Entry.Name or "?", tostring(U.DeathWhy), CurTime() - (U.Spawned or CurTime()), U.Health or -1,
		P and string.format("%d,%d,%d", P.x, P.y, P.z) or "?", D and string.format("type=%d class=%s amount=%.0f ago=%.1f", D.Type, D.Class, D.Amount, CurTime() - D.At) or "none")
	do
		local Now, Valid, Phys0 = 0, 0, 0
		for _, E in ipairs(U.Ents or {}) do
			if IsValid(E) then
				Valid = Valid + 1
				local Ph = E:GetPhysicsObject()
				if IsValid(Ph) then Now = Now + Ph:GetMass() else Phys0 = Phys0 + 1 end
			end
		end
		local Con = IsValid(U.Ctrl) and U.Ctrl.CFW_GetContraption and U.Ctrl:CFW_GetContraption()
		Log("  mass: initial=%.0f now=%.0f ents_valid=%d/%d no_phys=%d crew_all_killed=%s", U.InitialMass or -1, Now, Valid, #(U.Ents or {}), Phys0, tostring(Con and Con.ACF_AllCrewKilled))
	end
	Log("  engine damage by type (DMG_CRUSH=1 BULLET=2 FALL=32 BLAST=64): %s; entities removed while alive: %s first at %s", util.TableToJSON(U.EngineDmg or {}), util.TableToJSON(U.RemovedLog or {}), tostring(U.RemovedAt)) end)
hook.Add("TW_UnitRecycled", "TWTest", function(U) C.recycled = C.recycled + 1 Log("recycled %s hp=%.2f", U.Entry.Name, U.Health) end)
-- Regions changing hands (sv_regions.lua); the counters keep their old names (caps, lost) for analyze.py and map_report.py.
hook.Add("TW_RegionTaken", "TWTest", function(Z, B) C.caps = C.caps + 1 Log("took %s: %s", Z:GetName(), B:GetFactionName()) end)
hook.Add("TW_RegionLost", "TWTest", function(Z) C.lost = C.lost + 1 end)
hook.Add("ACF_OnDamageEntity", "TWTest", function(Ent, _, Dmg)
	local Inf = Dmg and Dmg.GetInflictor and Dmg:GetInflictor()
	if Ent.TW_Unit and IsValid(Inf) and Inf.TW_Unit and Inf.TW_Unit ~= Ent.TW_Unit then
		C.hits = C.hits + 1
		if C.hits == 1 then Log("first contact: %s hit %s at t=%.0f s", Inf.TW_Unit.Entry.Name, Ent.TW_Unit.Entry.Name, CurTime() - (Start or CurTime())) end
	end
end)

-- Wall-clock tick interval: > 15.2 ms at 66 tick means the server is lagging.
local LastTick, TickMax, TickSum, TickN = nil, 0, 0, 0
hook.Add("Tick", "TWTest_TickTime", function()
	local Now = SysTime()
	if LastTick then
		local Dt = (Now - LastTick) * 1000
		TickMax, TickSum, TickN = math.max(TickMax, Dt), TickSum + Dt, TickN + 1
	end
	LastTick = Now
end)

-- Leak counters, sampled every second. GMod has no timer-count API, so pending timer.Simple calls are
-- counted by a probe-only wrapper and TW's static timer names are asked with timer.Exists.
local SimplePending = 0
local OrigSimple = timer.Simple
timer.Simple = function(Delay, Fn)
	SimplePending = SimplePending + 1
	return OrigSimple(Delay, function() SimplePending = SimplePending - 1 return Fn() end)
end
local TWTimers = { "TW_PatchWatch", "TW_PersistSave" }

local function LeakCounters()
	local Named, Hooks, Units, Squads = 0, 0, 0, 0
	for _, N in ipairs(TWTimers) do if timer.Exists(N) then Named = Named + 1 end end
	for _, Fns in pairs(hook.GetTable()) do
		for Name in pairs(Fns) do if type(Name) == "string" and string.sub(Name, 1, 3) == "TW_" then Hooks = Hooks + 1 end end
	end
	for _, E in ipairs(ents.GetAll()) do
		if E.TW_Unit then Units = Units + 1 end
		if E.TW_Squad then Squads = Squads + 1 end
	end
	return { gc_kb = math.Round(collectgarbage("count")), tm_simple = SimplePending, tm_named = Named, tw_hooks = Hooks, ents_unit = Units, ents_squad = Squads }
end

-- What each base's commander last handed its squads (idle-squad diagnosis): the focus region name, "none" or the class.
local PlanFocus = setmetatable({}, { __mode = "k" })
timer.Simple(1, function()
	local Inf = TW.Infantry
	if not (Inf and Inf.Plan) or Inf.PlanWrapped then return end
	local Orig = Inf.Plan
	Inf.PlanWrapped = true
	Inf.Plan = function(Base, Units, Focus, ...)
		PlanFocus[Base] = not IsValid(Focus) and "none" or (Focus.GetName and Focus:GetName() or tostring(Focus))
		return Orig(Base, Units, Focus, ...)
	end
end)
local function Sample()
	local T = CurTime() - Start
	local Units = {}
	for _, U in ipairs(TW.Units.All()) do
		Units[#Units + 1] = {
			id = U.Id, name = U.Entry.Name, type = U.Role, base = IsValid(U.Base) and U.Base:GetFactionName() or "?",
			act = U.Activated, pos = U.Pos and { math.Round(U.Pos.x), math.Round(U.Pos.y), math.Round(U.Pos.z) } or nil,
			kmh = U.Vel and math.Round(U.Vel:Length() * 0.09144, 1) or 0, hp = math.Round(U.Health, 2),
			tgt = U.Target ~= nil, vis = U.Target and U.Target.Visible or false, order = U.Order and U.Order.Type or "none",
			path = U.Path and #U.Path or 0, idx = U.PathIdx, stuck = U.StuckCount, hold = U.InHold or false,
			safe = U.InSafe or false, err = U.Errors,
			why = U.Why, wm = U.WantsMove or false, st = U.StuckTotal, rt = U.RouteKey, pf = U.PathFallback or false, fp = U.Footprint and math.Round(U.Footprint) or nil,
			-- Drive state, for "drove the wrong way" questions: heading, commands, steering error, the waypoint, reflexes.
			yaw = U.Fwd and math.Round(math.deg(math.atan2(U.Fwd.y, U.Fwd.x))) or nil, thr = U.CmdThr, turn = U.CmdTurn,
			derr = U.DriveErr and math.Round(U.DriveErr) or nil, rec = (U.RecoverUntil or 0) > CurTime() or nil,
			avoid = (U.AvoidUntil or 0) > CurTime() and U.AvoidBias or nil,
			wp = U.Path and U.Path[U.PathIdx or 1] and { math.Round(U.Path[U.PathIdx or 1].x), math.Round(U.Path[U.PathIdx or 1].y) } or nil,
		}
	end
	local Zones = {} -- the regions (row key "zones" kept for the analyzers): name, holder, its share, contested
	for _, Z in ipairs(TW.Regions and TW.Regions.All() or {}) do
		local O = Z:GetOwnerBase()
		Zones[#Zones + 1] = { n = Z:GetName(), o = IsValid(O) and O:GetFactionName() or "", p = IsValid(O) and math.Round(Z:Share(O), 2) or 0, c = Z:GetContested() }
	end
	local Bases = {}
	for _, B in ipairs(TW.ActiveBases()) do
		Bases[#Bases + 1] = { n = B:GetFactionName(), pts = math.floor(B:GetPoints()), units = B:GetUnitCount(), zones = B:GetRegionsHeld(), err = B.TWState.LastError }
	end
	-- Nearest hostile TW soldier to a squad's first live member (u, rounded): whether squads ever meet.
	local function FoeD(S)
		local me
		for _, N in ipairs(S.Members) do if IsValid(N) then me = N:GetPos() break end end
		if not me then return nil end
		local best
		for _, O in ipairs(TW.Infantry.All()) do
			if O ~= S and TW.BasesHostile(S.Base, O.Base) then
				for _, N in ipairs(O.Members) do
					if IsValid(N) then local d = me:Distance(N:GetPos()) if not best or d < best then best = d end end
				end
			end
		end
		return best and math.Round(best) or nil
	end
	local Squads = {}
	for _, S in ipairs(TW.Infantry and TW.Infantry.All() or {}) do
		local Alive, Gap, Engaged = 0, 0, 0
		local Who
		for _, N in ipairs(S.Members) do
			if IsValid(N) then
				Alive = Alive + 1
				-- The first living member: where it is, whether it stands in something, what it is doing, where it was told to go.
				if not Who then
					local P = N:GetPos()
					local Tr = util.TraceHull({ start = P + Vector(0, 0, 4), endpos = P + Vector(0, 0, 4), mins = Vector(-13, -13, 0), maxs = Vector(13, 13, 60), mask = MASK_NPCSOLID, filter = N })
					Who = string.format("%s %d,%d,%d %s%s sched %s goal %s leg %s", N:GetClass(), P.x, P.y, P.z, N:IsOnGround() and "ground" or "air",
						Tr.StartSolid and (" IN " .. tostring(Tr.Entity)) or "", tostring(N.GetCurrentSchedule and N:GetCurrentSchedule() or "?"),
						N.TW_Goal and string.format("%d,%d,%d", N.TW_Goal.x, N.TW_Goal.y, N.TW_Goal.z) or "none",
						N.TW_Leg and string.format("%d,%d,%d", N.TW_Leg.x, N.TW_Leg.y, N.TW_Leg.z) or "none")
				end
				if S.Escort and S.Escort.Pos then Gap = math.max(Gap, N:GetPos():Distance(S.Escort.Pos)) end
				if IsValid(N:GetEnemy()) then Engaged = Engaged + 1 end
			end
		end
		Squads[#Squads + 1] = { id = S.Id, base = IsValid(S.Base) and S.Base:GetFactionName() or "?", kind = S.Kind, alive = Alive,
			escort = S.Escort and S.Escort.Entry.Name or nil, gap = math.Round(Gap), engaged = Engaged, order = S.Order and S.Order.Type or nil,
			who = Who, focus = PlanFocus[S.Base] or nil, eply = S.EscortPly ~= nil or nil, role = S.Role, foe_d = FoeD(S) }
	end
	local Aggro = {}
	local Bot = player.GetBots()[1]
	if IsValid(Bot) then
		for _, B in ipairs(TW.ActiveBases()) do Aggro[B:GetFactionName()] = TW.PlayerHostileTo(Bot, B) end
	end
	if not TW.LiveAnim and file.Exists("tw/dev/sv_live_anim.lua", "LUA") then include("tw/dev/sv_live_anim.lua") end
	local Held -- territory (sv_sectors.lua): each side's held worth, and the map's under "total"
	local Sec = TW.Sectors
	if Sec and Sec.N > 0 then
		Held = { total = Sec.Total, cells = Sec.N }
		for _, B in ipairs(TW.ActiveBases()) do Held[B:GetFactionName()] = Sec.Held(B) end
	end
	local TickAvg = TickN > 0 and TickSum / TickN or 0
	local TickPeak = TickMax
	TickMax, TickSum, TickN = 0, 0, 0
	Rows[#Rows + 1] = {
		t = math.Round(T, 1), units = Units, zones = Zones, bases = Bases, squads = Squads, sectors = Held, bot_hostile = Aggro,
		server_tick_avg = TW.TickTime.AvgMs, server_tick_peak = TW.TickTime.PeakMs,
		tick_avg = TickAvg, lua_kb = math.floor(collectgarbage("count")), tick_max = TickPeak, ents = #ents.GetAll(), npcs = TW.Infantry and TW.Infantry.NPCCount() or 0, paste = TW.Vehicles.PasteStats, queue = #TW.Vehicles.Queue,
		nav = TW.Nav.Source, nav_n = TW.Nav.Count, counters = table.Copy(C), leak = LeakCounters(),
		gen = TW.Commander.GeneralStats and TW.Commander.GeneralStats() or nil,
		anim = TW.LiveAnim and TW.LiveAnim.Census(true) or nil, -- every member judged: unseen TW soldiers are frozen by design
	}
end

-- Census: table entries held under each TW subsystem (entities and functions are not followed). Taken early and at the
-- end of a run; growth in one subsystem points at the leak (task P5).
local function Census()
	local Out, Seen = {}, {}
	local function Count(T, Depth)
		if Seen[T] or Depth > 6 then return 0 end
		Seen[T] = true
		local N = 0
		for K, V in pairs(T) do
			N = N + 1
			if type(V) == "table" and not (getmetatable(V) and getmetatable(V).MetaName) then N = N + Count(V, Depth + 1) end
		end
		return N
	end
	local T0 = SysTime()
	for K, V in pairs(TW or {}) do
		if type(V) == "table" then Out[tostring(K)] = Count(V, 1) end
	end
	-- Per-field totals across live units (counted without the shared Seen, so a field is never hidden by another owner).
	for _, U in ipairs(TW.Units and TW.Units.List or {}) do
		for K, V in pairs(U) do
			if type(V) == "table" and not (getmetatable(V) and getmetatable(V).MetaName) then
				local Old = Seen
				Seen = {}
				Out["U." .. tostring(K)] = (Out["U." .. tostring(K)] or 0) + Count(V, 2)
				Seen = Old
			end
		end
	end
	-- Other addons' globals (task P5: name the owner when TW is flat). Depth 4, TW and engine roots skipped.
	local Skip = { TW = true, _G = true, package = true, _R = true, _LOADED = true, debug = true }
	Seen[_G] = true
	for K, V in pairs(_G) do
		if type(K) == "string" and type(V) == "table" and not Skip[K] and not (getmetatable(V) and getmetatable(V).MetaName) then
			local N = Count(V, 3)
			if N >= 200 then Out["G." .. K] = N end
		end
	end
	-- Entity Lua tables by class (task P5: the heap the table census above cannot see), and the registry (callback refs).
	for _, E in ipairs(ents.GetAll()) do
		local Cl, T = E:GetClass(), E.GetTable and E:GetTable()
		Out["N." .. Cl] = (Out["N." .. Cl] or 0) + 1
		if type(T) == "table" then Out["E." .. Cl] = (Out["E." .. Cl] or 0) + Count(T, 4) end
	end
	local R = 0
	for _ in pairs(debug.getregistry()) do R = R + 1 end
	Out["R.registry"] = R
	Out._census_ms = math.floor((SysTime() - T0) * 1000)
	return Out
end

local CensusFirst

-- Duel bench (job.duel = role): one Red squad spawns 1800 u from Blue's first ready vehicle and hunts whichever Blue vehicle
-- is current (Blue's commander may recycle and replace it). Logged: every kill with its cause, and the squad's fate.
local Duel = { Bases = {}, Kills = {} }
hook.Add("TW_UnitReady", "TWTest_Duel", function(U)
	if not Job.duel or U.Base ~= Duel.Bases.Blue or not IsValid(Duel.Bases.Red) then return end
	if Duel.Squad then Duel.Unit, Duel.UT = U, CurTime() return end
	local Dir = Duel.Bases.Red:GetPos() - U.Pos
	Dir.z = 0
	Dir:Normalize()
	local Tr = util.TraceLine({ start = U.Pos + Dir * 1800 + Vector(0, 0, 600), endpos = U.Pos + Dir * 1800 - Vector(0, 0, 2000), mask = MASK_SOLID_BRUSHONLY })
	local Squad = Tr.Hit and TW.Infantry.SpawnSquad(Duel.Bases.Red, Tr.HitPos + Vector(0, 0, 8))
	if not Squad then Log("duel: squad spawn failed (hit=%s)", tostring(Tr.Hit)) return end
	Duel.Unit, Duel.UT, Duel.Squad, Duel.T0, Duel.Size = U, CurTime(), Squad, CurTime(), #Squad.Members
	Log("duel start %s (%s) vs squad of %d at %.0f u", U.Entry.Name, U.Role, #Squad.Members, Tr.HitPos:Distance(U.Pos))
	timer.Create("TWTest_Duel", 2, 0, function()
		if Duel.Unit and Duel.Unit.Alive and Duel.Unit.InSafe then C.duel_insafe_s = (C.duel_insafe_s or 0) + 2 end
		if #Duel.Squad.Members > 0 and Duel.Unit and Duel.Unit.Alive then TW.Infantry.Hunt(Duel.Squad, CurTime(), 8000) end
	end)
end)
hook.Add("TW_UnitDied", "TWTest_Duel", function(U)
	if not (Duel.Squad and U.Base == Duel.Bases.Blue) then return end
	local Con = IsValid(U.Baseplate) and TW.Infantry.ConOf(U.Baseplate)
	local Why = not IsValid(U.Ctrl) and "controller_destroyed" or (Con and Con.ACF_AllCrewKilled) and "crew_killed" or string.format("hp=%.2f", U.Health or -1)
	Duel.Kills[#Duel.Kills + 1] = string.format("%s:%s:%.1fs:%s", U.Entry.Name, tostring(U.InfHit or "other"), CurTime() - (Duel.UT or Duel.T0), Why)
	Log("duel kill %s", Duel.Kills[#Duel.Kills])
end)
hook.Add("TW_SquadWiped", "TWTest_Duel", function(S) if S == Duel.Squad then Duel.Wiped = CurTime() - Duel.T0 Log("duel squad wiped after %.1f s", Duel.Wiped) end end)

local function Finish(Reason)
	Notes[#Notes + 1] = string.format("schedule constants on this server: SCHED_FAIL=%s SCHED_FORCED_GO=%s SCHED_FORCED_GO_RUN=%s",
		tostring(SCHED_FAIL), tostring(SCHED_FORCED_GO), tostring(SCHED_FORCED_GO_RUN))

	for _, B in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		local S = B.TWState
		local G = S and S.General
		local M = G and G.Main
		local N = 0
		for _ in pairs(M and M.Members or {}) do N = N + 1 end
		Notes[#Notes + 1] = string.format("general %s: %s, main state=%s target=%s members=%d, regions held=%d, units=%d",
			B:GetFactionName(), G and "exists" or "NONE", tostring(M and M.State), tostring(M and M.Target), N, B:GetRegionsHeld(), #(TW.Units.ForBase and TW.Units.ForBase(B) or {}))
		local Ok, W = pcall(TW.Intel.World, B, TW.Units.ForBase(B), {})
		if Ok and W then
			local Z1 = W.Zones[1]
			local U = G and Z1 and select(2, pcall(G.Utility, G, Z1, 500, W, Z1.MArmy or 1))
			Notes[#Notes + 1] = string.format("  world: zones=%d threats=%d units=%d; zone1 owner=%s enemy=%s utility=%s", #W.Zones, #(W.Threats or {}), #(W.Units or {}),
				tostring(Z1 and Z1.Owner), tostring(Z1 and Z1.Enemy), tostring(U))
		else Notes[#Notes + 1] = "  world: error " .. tostring(W) end
		-- Each squad: its order, how far it still is from it, and its path progress ("never ordered" against "cannot reach").
		for _, Sq in ipairs(TW.Infantry and TW.Infantry.ForBase and TW.Infantry.ForBase(B) or {}) do
			local O, P = Sq.Order, Sq.Pos
			local Goal = O and O.Pos
			Notes[#Notes + 1] = string.format("  squad %s %s: %d alive at %s, order %s, %s u from it, path %s/%s, home %.0f u",
				tostring(Sq.Id), tostring(Sq.Role), #(Sq.Members or {}), P and string.format("%.0f,%.0f,%.0f", P.x, P.y, P.z) or "?",
				O and tostring(O.Type) or "none", (P and Goal) and string.format("%.0f", P:Distance(Goal)) or "?",
				tostring(Sq.PathI), tostring(Sq.Path and #Sq.Path), P and P:Distance(B:GetPos()) or -1)
			local Wp = Sq.Path and Sq.Path[Sq.PathI or 1]
			if P and Wp then -- what stands between the squad and its next waypoint, for a soldier's hull
				local Tr = util.TraceHull({ start = P + Vector(0, 0, 20), endpos = Wp + Vector(0, 0, 20), mins = Vector(-13, -13, 0), maxs = Vector(13, 13, 52), mask = MASK_NPCSOLID, filter = Sq.Members })
				Notes[#Notes + 1] = string.format("    next waypoint %.0f,%.0f,%.0f (%.0f u): blocked %s by %s at %.0f%%", Wp.x, Wp.y, Wp.z, P:Distance(Wp),
					tostring(Tr.Hit), Tr.HitWorld and "world" or IsValid(Tr.Entity) and Tr.Entity:GetClass() or "-", Tr.Fraction * 100)
			end
			local M1 = Sq.Members and Sq.Members[1]
			if IsValid(M1) then -- the engine's view of the squad's first soldier: where, schedule, last move goal and leg
				local sch = M1.GetCurrentSchedule and M1:GetCurrentSchedule() or -1
				local P1 = M1:GetPos()
				Notes[#Notes + 1] = string.format("    soldier: at %.0f,%.0f,%.0f schedule %s, goal %s, leg %s, next think in %.1f s, stuck clock %s, path index %s, path len %s",
					P1.x, P1.y, P1.z, tostring(sch), M1.TW_Goal and string.format("%.0f,%.0f", M1.TW_Goal.x, M1.TW_Goal.y) or "nil",
					M1.TW_Leg and string.format("%.0f,%.0f", M1.TW_Leg.x, M1.TW_Leg.y) or "nil", (Sq.NextThink or 0) - CurTime(), Sq.Prog and string.format("%.0f s", CurTime() - Sq.Prog.T) or "none", tostring(Sq.PathI), tostring(Sq.Path and #Sq.Path))
			end
		end
	end
	C.muzzle_blocked = 0 -- shots held because the muzzle trace hit the world short of the aim point (living units only)
	for _, U in ipairs(TW.Units and TW.Units.All() or {}) do C.muzzle_blocked = C.muzzle_blocked + (U.MuzzleBlocked or 0) end
	C.ff_held = 0 -- shots held because an ally stood within splash range of the aim point (living units only)
	for _, U in ipairs(TW.Units and TW.Units.All() or {}) do C.ff_held = C.ff_held + (U.FFHeld or 0) end
	local VS = TW.VNav and TW.VNav.Stats or {}
	C.vnav_ready, C.vnav_searches, C.vnav_fallbacks, C.vnav_build_s = TW.VNav and TW.VNav.Ready and 1 or 0, VS.Searches or 0, VS.Fallbacks or 0, VS.BuildS and math.floor(VS.BuildS) or -1
	C.pp_rejected = TW.ACFGuards and TW.ACFGuards.CPPISwallowed or 0 -- owner-less parts a prop protection addon rejected (kept world-owned)
	-- Map size and what the war fielded on it (war size follows map size: sv_war_place.lua War.MeasureMap).
	C.map_extent, C.map_scale, C.map_vehicles = math.floor(TW.MapExtent or -1), TW.MapScale or -1, TW.MapVehicles == false and 0 or 1
	C.cap_units, C.cap_npcs, C.cap_squads = TW.Gov.MaxUnits(), TW.Gov.MaxNPCs(), TW.Gov.SquadsPerBase()
	C.end_bases, C.end_zones, C.end_units = #TW.ActiveBases(), TW.Regions and TW.Regions.N or 0, TW.Units.Count()
	C.end_squads, C.end_npcs = TW.Infantry and #TW.Infantry.All() or 0, TW.Infantry and TW.Infantry.NPCCount() or 0
	C.nav_nodes, C.nav_source = TW.Nav.Count or 0, tostring(TW.Nav.Source)
	local Missing = TW.Paste and TW.Paste.MissingClasses and TW.Paste.MissingClasses() or {}
	if #Missing > 0 then Notes[#Notes + 1] = "missing part classes: " .. table.concat(Missing, ", ") end
	if Job.duel then Log("duel result role=%s comp=%s kills=%d [%s] squad=%s", Job.duel, tostring(Duel.Squad and Duel.Squad.Comp), #Duel.Kills, table.concat(Duel.Kills, " "), not Duel.Squad and "never_spawned" or Duel.Wiped and string.format("wiped@%.0fs", Duel.Wiped) or string.format("%d/%d alive", #Duel.Squad.Members, Duel.Size)) end
	if Done then return end
	Done = true
	Sample()
	local Lib = {}
	for ID, E in pairs(TW.Vehicles.Library) do
		Lib[#Lib + 1] = { id = ID, name = E.Name, type = TW.Vehicles.Role(E), enabled = E.Enabled, err = E.Error, unsup = E.Unsupported, price = TW.Vehicles.Price(E), profile = E.Profile }
	end
	file.Write(DIR .. "/result.txt", util.TableToJSON({ reason = Reason, seed = Seed, census_first = CensusFirst, census_last = Census(), job = Job, rows = Rows, notes = Notes, errors = Errors, counters = C, library = Lib, outside = Outside, start = Start, paste_bench = Bench, npc_bench = NPCBench, part_spikes = TW.Paste and TW.Paste.Spikes, paste_gc = TW.Paste and TW.Paste.Gc, cap = TW.CV.MaxUnits:GetInt(), phys_ab = PhysAB, engine_restarts = TW.Units.EngineRestarts, inf_warm = TW.Infantry and TW.Infantry.WarmStats, veh_warm = TW.Vehicles.WarmStats, veh_warm_done = TW.Vehicles.WarmDoneAt, nav_stats = TW.Nav.Stats, route = TW.Units.Route and TW.Units.Route:Export() or nil, spot = TW.Vehicles.Spot and TW.Vehicles.Spot:Export() or nil, bad_nodes = TW.Nav.BadCount }))
	file.Write(DIR .. "/done.txt", Reason)
	print("[TWTEST] DONE " .. Reason)
end

local BadSince = {}
local LastBeat = 0

-- Called once a second: dead-run detectors, heartbeat for the harness, and the early exit.
local function CheckFatal()
	local T = CurTime() - Start
	local Last = Rows[#Rows]
	for _, B in ipairs(Last and Last.bases or {}) do
		if B.err then
			BadSince[B.n] = BadSince[B.n] or T
			if T - BadSince[B.n] >= (Job.spawn_dead_after or 20) then MarkFatal("base " .. B.n .. " cannot spawn: " .. tostring(B.err)) end
		else
			BadSince[B.n] = nil
		end
	end
	if C.ready == 0 and Job.vehicles ~= false and TW.MapVehicles ~= false and not Job.paste_bench and not Job.npc_bench and not Job.swep_bench and not Job.arena and T >= (Job.ready_by or 90) then MarkFatal("no vehicle ready after " .. math.floor(T) .. " s") end
	if SysTime() - LastBeat >= 5 then
		LastBeat = SysTime()
		file.Write(DIR .. "/progress.txt", string.format("%.0f,%d,%s", T, #(Last and Last.units or {}), Fatal or ""))
	end
	if Fatal and not Job.keep_going and SysTime() - FatalAt >= Grace then Finish("early: " .. Fatal) end
end

local function PickSpots()
	local Nav = TW.Nav
	-- Largest component, then two far-apart nodes in it (bounded by job.max_sep).
	local Size = {}
	for N = 1, Nav.Count do local K = Nav.Comp[N] Size[K] = (Size[K] or 0) + 1 end
	local Best, BestN = nil, 0
	for K, N in pairs(Size) do if N > BestN then Best, BestN = K, N end end
	local Ids = {}
	for N = 1, Nav.Count do if Nav.Comp[N] == Best then Ids[#Ids + 1] = N end end
	local MaxSep = Job.max_sep or 9000
	local function Far(From)
		local B, BD = nil, -1
		for _, N in ipairs(Ids) do
			local D = Nav.Pos[N]:Distance(From)
			if D <= MaxSep and D > BD then B, BD = N, D end
		end
		return Nav.Pos[B], BD
	end
	local A = Nav.Pos[Ids[math.floor(#Ids / 2) + 1]]
	local B = Far(A)
	A = Far(B)
	return A, B, A:Distance(B)
end

hook.Add("TW_SectorsBuilt", "TWTest", function() Log("territory laid: %d cells (t=%.0f)", TW.Sectors.N, CurTime() - (Start or CurTime())) end)
local function Setup()
	if Job.infantry_engine and TW and TW.CV and TW.CV.InfantryEngine then TW.CV.InfantryEngine:SetInt(Job.infantry_engine) Log("infantry engine %d", Job.infantry_engine) end
	if Job.alloc and TW and TW.Debug then
		if not concommand.GetTable().tw_debug_alloc then include("tw/dev/sv_debug_dev.lua") end
		timer.Simple(60, function() RunConsoleCommand("tw_debug_alloc", "60") Log("TW garbage count started") end)
	end
	if Job.watch_all and TW then TW.WatchAll = true Log("every soldier watched") end
	-- Vehicle physics A/B (STATE 217): from 120 s, 10 s windows alternate live / frozen TW vehicle parts (only parts whose
	-- motion was on, and exactly those are thawed); selftest.py --phys-ab samples srcds CPU and lines up the wall marks.
	if Job.phys_ab and TW then
		PhysAB = {}
		local frozen, classes = {}, {}
		local function Set(live)
			local n = 0
			if live then
				for ph in pairs(frozen) do if IsValid(ph) then ph:EnableMotion(true) ph:Wake() n = n + 1 end end
				frozen = {}
			else
				for _, u in ipairs(TW.Units.List) do
					for _, e in ipairs(u.Ents or {}) do
						local ph = IsValid(e) and e:GetPhysicsObject()
						if ph and IsValid(ph) and ph:IsMotionEnabled() then
							ph:EnableMotion(false) frozen[ph] = true n = n + 1
							local c = e:GetClass() classes[c] = (classes[c] or 0) + 1
						end
					end
				end
			end
			return n
		end
		for i = 0, 12 do
			timer.Simple(120 + i * 10, function()
				local live = i % 2 == 0
				local n = Set(live)
				PhysAB[#PhysAB + 1] = { wall = os.time(), live = live, parts = n, units = #TW.Units.List, classes = not live and i == 1 and table.Copy(classes) or nil }
				classes = {}
				Log("phys A/B: %s (%d parts, %d units)", live and "live" or "frozen", n, #TW.Units.List)
			end)
		end
	end
	if Job.paste_sample and TW and TW.Paste then TW.Paste.SampleEvery = 500 Log("paste line sampler on") end
	if not TW or not TW.Nav.Ready then return timer.Simple(1, Setup) end
	WrapFire("acf_gun", "shots")
	WrapFire("acf_rack", "rack_shots")

	if Job.duel then Job.only = { Job.duel } RunConsoleCommand("tw_infantry", "0") end -- duel: only the probe spawns infantry
	-- Restrict the library if the job asks (e.g. a single vehicle type).
	if Job.only then
		for ID, E in pairs(TW.Vehicles.Library) do
			local Keep = false
			for _, Want in ipairs(Job.only) do if string.find(string.lower(E.Name), string.lower(Want), 1, true) or TW.Vehicles.Role(E) == Want then Keep = true end end
			E.Enabled = Keep and not E.Unsupported
		end
	end

	do -- map hazards: damaging triggers that can kill spawned vehicles (see V.FindSpawnSpot)
		local H = {}
		for _, C in ipairs({ "trigger_hurt", "trigger_hurt_ghost", "point_hurt", "func_nobuild" }) do
			for _, E in ipairs(ents.FindByClass(C)) do
				local Mn, Mx = E:WorldSpaceAABB()
				H[#H + 1] = string.format("%s %d,%d,%d..%d,%d,%d", C, Mn.x, Mn.y, Mn.z, Mx.x, Mx.y, Mx.z)
			end
		end
		Notes[#Notes + 1] = "hazards: " .. (#H > 0 and table.concat(H, " | ") or "none")
	end
	local A, B, Sep = PickSpots()
	Log("nav=%s nodes=%d base separation=%.0f", TW.Nav.Source, TW.Nav.Count, Sep)
	if Job.war_start then -- the player-facing path: a (bot) player presses "Start a war here" (TW.War.Start)
		RunConsoleCommand("bot")
		local Tries = 0
		local function Press()
			local Ply = player.GetBots()[1]
			Tries = Tries + 1
			if not IsValid(Ply) then if Tries < 20 then return timer.Simple(0.5, Press) end Log("war_start: no bot player appeared") return end
			Ply:SetPos(A + Vector(0, 0, 16))
			local Made = TW.War.Start(Ply, { sides = 2, battle = Job.battle and true or nil })
			local Info = {}
			for _, Base in ipairs(Made or {}) do Info[#Info + 1] = string.format("%s at %.0f,%.0f,%.0f", Base:GetFactionName(), Base:GetPos().x, Base:GetPos().y, Base:GetPos().z) end
			Log("war_start: %s (%s); %d active bases", Made and "placed" or "FAILED", table.concat(Info, "; "), #TW.ActiveBases())
			C.war_bases = Made and #Made or 0
			-- "Fight for the side that needs help": the bot joins the weakest side; check hostility and enemy intel.
			timer.Simple(20, function()
				if not IsValid(Ply) then return end
				local Mine = TW.War.WeakestBase()
				if not IsValid(Mine) then Log("war_join: no weakest base") return end
				Ply.TW_FactionID = Mine:GetPersistID()
				for _, B in ipairs(TW.ActiveBases()) do
					local Ok, W = pcall(TW.Intel.World, B, TW.Units.ForBase(B), {})
					local Sees = false
					for _, T in ipairs(Ok and W and W.Threats or {}) do if T.Player then Sees = true end end
					Log("war_join: %s %s; hostile=%s; its general sees the player=%s", B:GetFactionName(), B == Mine and "(joined)" or "(enemy)",
						tostring(TW.PlayerHostileTo(Ply, B)), tostring(Sees))
				end
			end)
			-- Owner playtest: "I can't get into my own tank; the crew says it must be linked to something". The bot pastes a
			-- crewed library tank as its own through AdvDupe2 (raw dupe, chips and all), then checks crew links and seats.
			timer.Simple(45, function()
				if not IsValid(Ply) or not (AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Paste) then Log("own_tank: no AdvDupe2") return end
				local Pick
				for _, E in pairs(TW.Vehicles.Library or {}) do
					if not Pick and (E.Name == "T-85M" or E.Name == "LT-85" or E.Role == "MBT") then Pick = E end
				end
				local Raw = Pick and file.Read(Pick.File or Pick.ID, Pick.Root or "DATA")
				local Dupe = Raw and TW.Codec.Decode(Raw)
				if not Dupe then Log("own_tank: no dupe to paste") return end
				local Where = Ply:GetPos() + Ply:GetForward() * 600 + Vector(0, 0, 60)
				local Ok, Created = pcall(AdvDupe2.duplicator.Paste, Ply, Dupe.Entities, Dupe.Constraints or {}, Where, Angle(0, Ply:EyeAngles().y, 0), nil, true)
				if not Ok then Log("own_tank: paste error %s", tostring(Created)) return end
				timer.Simple(3, function()
					if not IsValid(Ply) then return end
					local Crews, Unlinked, Seats, NotMine, TWTagged = 0, 0, {}, 0, 0
					for _, E in pairs(Created or {}) do
						if IsValid(E) then
							if E:GetClass() == "acf_crew" then Crews = Crews + 1 if not next(E.Targets or {}) then Unlinked = Unlinked + 1 end end
							if E:IsVehicle() then Seats[#Seats + 1] = E end
							if E.CPPIGetOwner and E:CPPIGetOwner() ~= Ply then NotMine = NotMine + 1 end
							if E.TW_Unit then TWTagged = TWTagged + 1 end
						end
					end
					local Entered, Verdict = false, nil
					for _, S in ipairs(Seats) do
						if not Entered then
							Verdict = hook.Run("CanPlayerEnterVehicle", Ply, S, 0)
							Ply:EnterVehicle(S)
							Entered = Ply:InVehicle()
						end
					end
					C.own_tank_unlinked, C.own_tank_entered = Unlinked, Entered and 1 or 0
					Log("own_tank: %s crews=%d unlinked=%d seats=%d entered=%s (CanPlayerEnterVehicle=%s) parts not owned by the player=%d tagged as TW=%d",
						tostring(Pick.Name), Crews, Unlinked, #Seats, tostring(Entered), tostring(Verdict), NotMine, TWTagged)
					if Ply:InVehicle() then Ply:ExitVehicle() end
				end)
			end)
			-- Owner playtest: "I can't get into my own vehicles". The bot spawns its own seat the sandbox way and gets in.
			timer.Simple(30, function()
				if not IsValid(Ply) then return end
				local Seat = ents.Create("prop_vehicle_prisoner_pod")
				if not IsValid(Seat) then Log("seat_enter: could not create a seat") return end
				Seat:SetModel("models/nova/airboat_seat.mdl")
				Seat:SetKeyValue("vehiclescript", "scripts/vehicles/prisoner_pod.txt")
				Seat:SetPos(Ply:GetPos() + Ply:GetForward() * 80 + Vector(0, 0, 10))
				Seat:Spawn() Seat:Activate()
				if Seat.CPPISetOwner then Seat:CPPISetOwner(Ply) end
				pcall(gamemode.Call, "PlayerSpawnedVehicle", Ply, Seat)
				local Verdict = hook.Run("CanPlayerEnterVehicle", Ply, Seat, 0)
				Ply:EnterVehicle(Seat)
				timer.Simple(0.5, function()
					if not IsValid(Ply) then return end
					C.seat_ok = Ply:InVehicle() and 1 or 0
					Log("seat_enter: %s (CanPlayerEnterVehicle=%s, owner=%s, prop protection=%s)", Ply:InVehicle() and "ok" or "FAILED",
						tostring(Verdict), tostring(IsValid(Seat) and Seat.CPPIGetOwner and Seat:CPPIGetOwner()), NADMOD and "Nadmod" or (CPPI and CPPI.GetName and CPPI:GetName() or "none"))
					if Ply:InVehicle() then Ply:ExitVehicle() end
				end)
			end)
		end
		Press()
	elseif Job.arena then
		-- Arena (job.arena = "kindA,kindB", arena_n members each, arena_gap u apart): two bases, one squad of each kind sent at the
		-- other, a line a second until one side is gone or the duration ends. Result lines: "arena result ...", counters arena_*.
		local Kinds, Counts = {}, {}
		for I, Part in ipairs(string.Explode(",", Job.arena)) do -- "kind" or "kind:count"
			local K, Cnt = unpack(string.Explode(":", Part))
			Kinds[I], Counts[I] = K, tonumber(Cnt) or Job.arena_n or 6
		end
		local Gap = Job.arena_gap or 900
		local Dir = (B - A) Dir.z = 0 Dir:Normalize()
		local Spots = { A - Dir * (Gap / 2), A + Dir * (Gap / 2) }
		local Bases, Squads = {}, {}
		for I = 1, 2 do
			local Base = ents.Create("tw_base")
			Base:SetPos(Spots[I] + Vector(0, 0, 4))
			Base:SetAngles(Angle(0, (Spots[3 - I] - Spots[I]):Angle().y, 0))
			Base:Spawn()
			Base:Activate()
			Base:ApplyConfig({ Name = Kinds[I], Color = I == 1 and Vector(0.9, 0.2, 0.2) or Vector(0.2, 0.4, 0.95), Difficulty = 3, MaxUnits = 0, Exclusion = 100, Income = 0, Persistent = false, Infantry = Kinds[I] })
			Base:SetPoints(5000)
			Bases[I] = Base
		end
		local Alive = function(I)
			local N2 = 0
			for _, M in ipairs(Squads[I] and Squads[I].Members or {}) do if IsValid(M) and M:Health() > 0 then N2 = N2 + 1 end end
			return N2
		end
		local Done, T0 = false, nil
		timer.Create("TWTest_Arena", 1, 0, function()
			if Done then return end
			for I = 1, 2 do
				if not Squads[I] then Squads[I] = TW.Infantry.SpawnSquad(Bases[I], nil, "rifle", Counts[I]) end
			end
			if not (Squads[1] and Squads[2]) then return end
			if not T0 then
				T0 = CurTime()
				for I = 1, 2 do TW.Infantry.SetOrder(Squads[I], { Type = "attack", Pos = Bases[3 - I]:GetPos() }, CurTime()) end
				for I = 1, 2 do -- which sequence each state of each member resolves to (a creature whose model lacks an activity shows -1)
					local Seen = {}
					for _, M in ipairs(Squads[I].Members) do
						local Key = M:GetModel()
						if IsValid(M) and not Seen[Key] then
							Seen[Key] = true
							local An = M.PickAnims and M:PickAnims() or {}
							local Parts = {}
							for _, St in ipairs({ "idle", "walk", "run", "angry", "fire" }) do
								local Act = An[St]
								local Sq = Act and M:SelectWeightedSequence(Act) or -1
								Parts[#Parts + 1] = St .. "=" .. (Sq >= 0 and M:GetSequenceName(Sq) or "NONE")
							end
							Log("arena anims %s [%s]: %s", Kinds[I], Key, table.concat(Parts, " "))
						end
					end
				end
				Log("arena start: %d %s vs %d %s, %.0f u apart", #Squads[1].Members, Kinds[1], #Squads[2].Members, Kinds[2], Spots[1]:Distance(Spots[2]))
			end
			local A1, A2 = Alive(1), Alive(2)
			C.arena_a, C.arena_b = A1, A2
			local Close = math.huge
			for _, M1 in ipairs(Squads[1].Members) do
				for _, M2 in ipairs(Squads[2].Members) do
					if IsValid(M1) and IsValid(M2) and M1:Health() > 0 and M2:Health() > 0 then Close = math.min(Close, M1:GetPos():Distance(M2:GetPos())) end
				end
			end
			Log("arena t=%.0f %s=%d %s=%d closest=%.0f", CurTime() - T0, Kinds[1], A1, Kinds[2], A2, Close == math.huge and -1 or Close)
			if A1 == 0 or A2 == 0 or CurTime() - T0 >= (Job.arena_time or 40) then
				Done = true
				Log("arena result %s=%d %s=%d after %.0f s", Kinds[1], A1, Kinds[2], A2, CurTime() - T0)
				Finish("duration")
			end
		end)
	elseif not (Job.paste_bench or Job.npc_bench or Job.swep_bench) then
		local Specs = { { A, "Red", Vector(0.9, 0.2, 0.2) }, { B, "Blue", Vector(0.2, 0.4, 0.95) } }
		for _, S in ipairs(Specs) do
			local Base = ents.Create("tw_base")
			Base:SetPos(S[1] + Vector(0, 0, 4))
			Base:SetAngles(Angle(0, (S == Specs[1] and B - A or A - B):Angle().y, 0))
			Base:Spawn()
			Base:Activate()
			Duel.Bases[S[2]] = Base
			Base:ApplyConfig({ Name = S[2], Color = S[3], Difficulty = Job.difficulty or 3, MaxUnits = Job.duel and (S[2] == "Red" and 0 or 1) or Job.units or 3,
				Exclusion = Job.exclusion or math.min(1500, Sep * 0.2), Income = Job.income or 3, Persistent = false })
			Base:SetPoints(Job.points or 1500)
		end
	end
	Start = CurTime()
	timer.Simple(20, function() if TW then CensusFirst = Census() end end)
	TickMax, TickSum, TickN = 0, 0, 0 -- the first sample must not include server boot and warm-up
	if Job.npc_bench then -- cold vs warm NPC spawn cost, with and without a weapon (task 1.8)
		local Plan = {}
		for Kind, Def in pairs(TW.Infantry.Kinds) do
			for _, W in ipairs({ Def.Weapons[1], "" }) do Plan[#Plan + 1] = { Kind, Def, W } end
		end
		table.sort(Plan, function(X, Y) return X[1] .. X[3] < Y[1] .. Y[3] end)
		local N = 0
		timer.Create("TWTest_NPCBench", 1, 0, function()
			N = N + 1
			local P = Plan[N]
			if not P then return end
			local Times, Made = {}, {}
			for I = 1, 4 do
				local NPC = ents.Create(P[2].Class)
				NPC:SetPos(A + Vector(I * 60, 0, 8))
				for K, Val in pairs(P[2].KeyValues or {}) do NPC:SetKeyValue(K, Val) end
				if P[3] ~= "" then NPC:SetKeyValue("additionalequipment", P[3]) end
				local T0 = SysTime()
				NPC:Spawn()
				NPC:Activate()
				Times[I] = math.Round((SysTime() - T0) * 1000, 1)
				Made[#Made + 1] = NPC
			end
			for _, E in ipairs(Made) do E:Remove() end
			NPCBench[#NPCBench + 1] = { kind = P[1], weapon = P[3], ms = Times }
			if N >= #Plan then Finish("duration") end
		end)
	end
	if Job.swep_bench then -- can an NPC hold and fire the ACF SWEPs when TW drives them? (dev/docs/SWEPS.md)
		local Cands = { "weapon_acf_bazooka", "weapon_acf3r_smaw", "weapon_acf_panzerschreck", "weapon_acf_fim92", "weapon_acf_m4a1", "weapon_acf_amr", "weapon_acf_grenadelauncher" }
		local N = 0
		timer.Create("TWTest_SwepBench", 2, 0, function()
			N = N + 1
			local W = Cands[N]
			if not W then return Finish("duration") end
			local R = { weapon = W, registered = weapons.Get(W) ~= nil }
			local NPC = ents.Create("npc_combine_s")
			NPC:SetPos(A + Vector(0, 0, 8))
			NPC:Spawn()
			NPC:Activate()
			if Job.swep_shim then NPC.Nick = function() return "TW Infantry" end NPC.SteamID = function() return "NPC" end NPC.SteamID64 = function() return "0" end NPC.UniqueID = function() return "0" end end -- scripted ACF projectiles call Owner:Nick()
			local Ok, Wep = pcall(NPC.Give, NPC, W)
			R.give_ok, R.gave = Ok, IsValid(Wep) and Wep:GetClass() or tostring(Wep)
			local Held = NPC:GetActiveWeapon()
			R.held = IsValid(Held) and Held:GetClass() or "none"
			if IsValid(Held) and Held:GetClass() == W then
				NPC:SetAngles(Angle(0, 0, 0))
				local Before = #ents.GetAll()
				local Ok2, Err = pcall(Held.PrimaryAttack, Held)
				R.attack_ok, R.attack_err = Ok2, not Ok2 and tostring(Err) or nil
				R.new_ents = #ents.GetAll() - Before
				R.can_primary = Held.CanPrimaryAttack and select(2, pcall(Held.CanPrimaryAttack, Held)) or "n/a"
				R.clip = Held:Clip1()
				R.npc_funcs = { NPCShoot_Primary = Held.NPCShoot_Primary ~= nil, GetNPCBulletSpread = Held.GetNPCBulletSpread ~= nil }
			end
			Notes[#Notes + 1] = "swep_bench " .. util.TableToJSON(R)
			NPCBench[#NPCBench + 1] = R
			NPC:Remove()
		end)
	end
	if Job.paste_bench then -- time decode and paste of every library entry, one every 2 s (task 1.5)
		local Ids = {}
		for ID, E in pairs(TW.Vehicles.Library) do if not E.Unsupported then Ids[#Ids + 1] = ID end end
		table.sort(Ids)
		local N = 0
		timer.Create("TWTest_Bench", 3, 0, function()
			N = N + 1
			local E = TW.Vehicles.Library[Ids[N]]
			if not E then return end
			-- Decode pieces, uncached (warm-up already cached V.Decode): file read, util.Decompress alone, the full AD2 decode,
			-- and loading the pre-decoded Lua form produced by dev/tools/ad2_to_lua.py (task P3).
			local T0 = SysTime()
			local Raw = file.Read(E.File or E.ID, E.Root or "DATA") or ""
			local ReadMs = (SysTime() - T0) * 1000
			T0 = SysTime()
			local Cut = string.find(Raw, "", 1, true)
			local Dec = Cut and util.Decompress(string.sub(Raw, Cut + 2), 32e6) or ""
			local DecompressMs = (SysTime() - T0) * 1000
			T0 = SysTime()
			pcall(AdvDupe2.Decode, Raw)
			local DecodeMs = (SysTime() - T0) * 1000
			T0 = SysTime()
			TW.Codec.Decode(Raw)
			local CodecMs = (SysTime() - T0) * 1000
			T0 = SysTime()
			local Src = file.Read("tw_selftest/pre_" .. (string.gsub(E.ID, "[^%w]", "_")) .. ".txt", "DATA")
			local Fn = Src and CompileString(Src, "pre", false)
			local Pre = type(Fn) == "function" and Fn()
			local PreMs = (SysTime() - T0) * 1000
			T0 = SysTime()
			local List, _, Err = TW.Vehicles.Spawn(E, A + Vector(0, 0, 4), 0, "ad2") -- before: AdvDupe2 in one tick
			local PasteMs = (SysTime() - T0) * 1000
			local Want, Got = {}, {} -- entities per class in the file vs created (task 1.4)
			local Cached = TW.Vehicles.Decode(E)
			for _, En in pairs(Cached and Cached.Dupe.Entities or {}) do Want[En.Class] = (Want[En.Class] or 0) + 1 end
			for _, En in ipairs(List or {}) do Got[En:GetClass()] = (Got[En:GetClass()] or 0) + 1 end
			Bench[#Bench + 1] = { id = Ids[N], name = E.Name, type = TW.Vehicles.Role(E), decode_ms = DecodeMs, codec_ms = CodecMs, read_ms = ReadMs, decompress_ms = DecompressMs, pre_ms = PreMs, pre_ok = istable(Pre), raw_bytes = #Raw, dec_bytes = #Dec, pre_bytes = Src and #Src or 0, paste_ms = PasteMs, ents = List and #List or 0, want = Want, got = Got, err = Err }
			if List then timer.Simple(0.2, function() TW.Vehicles.RemoveEnts(List) end) end -- after ACF next-tick link timers
			local Row = Bench[#Bench]
			timer.Simple(0.3, function() -- after: TW's incremental paster, one slice per tick (task P1)
				local Ok, PErr = TW.Vehicles.SpawnAsync(E, A + Vector(0, 0, 4), 0, function() return true end, function(L, _, Err2, Job)
					local GotPB = {}
					for _, En in ipairs(L or {}) do GotPB[En:GetClass()] = (GotPB[En:GetClass()] or 0) + 1 end
					Row.tw_max_ms, Row.tw_final_ms, Row.tw_wall_ms, Row.tw_ticks = Job and Job.MaxMs, Job and Job.FinalMs, Job and Job.WallMs, Job and Job.Ticks
					Row.tw_ents, Row.tw_err, Row.got_pb = L and #L or 0, Err2, GotPB
					Row.tw_split, Row.tw_worst_ent_ms, Row.tw_worst_ent = Job and Job.Split, Job and Job.WorstEntMs, Job and Job.WorstEntClass
					if L then timer.Simple(0.5, function() TW.Vehicles.RemoveEnts(L) end) end -- after ACF's next-tick link timers
					if N >= #Ids then timer.Simple(0.5, function() Finish("duration") end) end
				end)
				if not Ok then Row.tw_err = PErr if N >= #Ids then Finish("duration") end end
			end)
		end)
	end
	if Job.inject == "nav_inf" then -- dev/docs/HANG.md: a path request to a non-finite goal (a hunt on a flung contact)
		timer.Simple(30, function()
			Log("inject: nav request to an inf goal")
			TW.Nav.Request({}, Vector(0, 0, 0), Vector(math.huge, 0, 0), nil, function(_, Why) Log("inject: nav_inf answered %s", tostring(Why)) end)
		end)
	end
	if Job.inject == "flip" then -- flip recovery (STATE 243): roll one moving vehicle onto its roof every 30 s from t=60 (4 in all)
		local Done = 0
		timer.Create("pbtest_flip", 30, 4, function()
			if CurTime() < 60 then return end
			for _, U in ipairs(TW.Units.All()) do
				local Bp = U.Alive and U.Baseplate
				if IsValid(Bp) and not U.Flipped0 and Bp:GetUp().z > 0.9 then
					U.Flipped0 = true
					-- The whole physical group turns over (wheels are separate bodies constrained to the plate; flipping the plate
					-- alone left them pinning it upside down through every lift, ws63/ws64).
					local Group = {}
					for _, E in ipairs(U.Ents or { Bp }) do
						if IsValid(E) and E ~= Bp and not IsValid(E:GetParent()) then
							Group[#Group + 1] = { E, Bp:WorldToLocal(E:GetPos()), Bp:WorldToLocalAngles(E:GetAngles()) }
						end
					end
					local A = Bp:GetAngles()
					Bp:SetPos(Bp:GetPos() + Vector(0, 0, 60))
					Bp:SetAngles(Angle(A.p, A.y, A.r + 180))
					for _, G in ipairs(Group) do
						G[1]:SetPos(Bp:LocalToWorld(G[2])) G[1]:SetAngles(Bp:LocalToWorldAngles(G[3]))
						local P = G[1]:GetPhysicsObject() if IsValid(P) then P:Wake() end
					end
					local Ph = Bp:GetPhysicsObject() if IsValid(Ph) then Ph:Wake() end
					local Last, Uid = -2, tostring(U.Id)
					timer.Create("pbtest_flipwatch" .. Uid, 1, 60, function() -- what each lift does: up on every change
						if not IsValid(Bp) then timer.Remove("pbtest_flipwatch" .. Uid) return end
						local Z = Bp:GetUp().z
						if math.abs(Z - Last) > 0.05 then Last = Z Log("inject: unit %s up=%.2f (%d physical parts)", Uid, Z, #Group + 1) end
					end)
					Done = Done + 1
					Log("inject: flipped unit %s %s (%d)", tostring(U.Id), U.Entry and U.Entry.Name or "?", Done)
					return
				end
			end
		end)
	end
	if Job.inject == "tw_error" then -- test of the fail-fast path: a TW timer that throws
		timer.Simple(10, function() timer.Create("TW_InjectedFault", 1, 0, function() error("injected test fault") end) end)
	end
	-- Aggro check: the bot "kills" one Red soldier at t=40 -> Red (only) hostile to it for one minute.
	timer.Simple(Job.aggro_at or 40, function()
		local Bot = player.GetBots()[1]
		local Red = TW.ActiveBases()[1]
		if IsValid(Bot) and IsValid(Red) then
			Log("aggro: provoking %s with bot %s", Red:GetFactionName(), Bot:Nick())
			TW.Provoke(Bot, Red, true)
		end
	end)
	timer.Create("TWTest_Sample", 1, 0, function()
		local Ok, Err = pcall(Sample) -- a throwing timer is removed by GMod; end the run instead of going blind
		if not Ok then return Finish("early: probe sampler: " .. tostring(Err)) end
		CheckFatal()
		if CurTime() - Start >= Duration then Finish("duration") end
	end)
end

-- Hang hunt (job.watchdog, dev/docs/HANG.md). Two pieces:
--  * beat.txt every second: entity/physics counts, TW scheduler jobs, the last slow ticks and 40 recorder events, so
--    after a freeze the file shows the server's last second;
--  * a Lua count hook (JIT off, so loops cannot hide in compiled traces): if Lua is still running 5 s after the last
--    Tick started, it writes hang_lua.txt with debug.traceback() and throws to break the loop. No hang_lua.txt after a
--    freeze means the main thread was stuck outside Lua (engine / physics).
local function StartWatchdog()
	if jit and jit.off then jit.off() jit.flush() end
	local TickT0, Reported, Ticked = SysTime(), false, false
	hook.Add("Tick", "TWTest_WatchTick", function() TickT0, Ticked = SysTime(), true end)
	local function Check()
		-- Not before the first Tick: map load spawns entities for longer than 5 s before ticking starts.
		if not Ticked or SysTime() - TickT0 < 5 or Reported then return end
		Reported = true
		local Jobs = {}
		for name in pairs(TW.Jobs or {}) do Jobs[#Jobs + 1] = name end
		file.Write(DIR .. "/hang_lua.txt", string.format("lua busy %.1f s since last Tick; T=%.1f; jobs=%s\n%s\n", SysTime() - TickT0, CurTime() - (Start or 0), table.concat(Jobs, ","), debug.traceback("watchdog", 2)))
		error("TW watchdog: Lua ran 5 s without a Tick (see data/tw_selftest/hang_lua.txt)")
	end
	local function Arm() if debug.gethook() ~= Check then debug.sethook(Check, "", 100000) end end
	Arm()
	timer.Create("TWTest_Beat", 1, 0, function()
		Arm() -- another addon may have replaced it
		Reported = false
		local L = { string.format("T=%.1f sys=%.1f ents=%d", CurTime() - (Start or CurTime()), SysTime(), ents.GetCount()) }
		local Awake, Phys = 0, 0
		for _, E in ipairs(ents.GetAll()) do
			local P = E:GetPhysicsObject()
			if IsValid(P) then Phys = Phys + 1 if P:IsMotionEnabled() and P:IsAsleep() == false then Awake = Awake + 1 end end
		end
		L[#L + 1] = string.format("phys=%d awake=%d", Phys, Awake)
		local Jobs = {}
		for name in pairs(TW.Jobs or {}) do Jobs[#Jobs + 1] = name end
		L[#L + 1] = "jobs=" .. table.concat(Jobs, ",")
		local Us = TW.Units.All()
		for I = 1, #Us do -- close unit pairs: two contraptions overlapping is the physics-stall suspect
			local A = Us[I]
			for J = I + 1, #Us do
				local B = Us[J]
				if A.Pos and B.Pos and A.Pos:DistToSqr(B.Pos) < 400 * 400 then
					L[#L + 1] = string.format("close u%d u%d d=%.0f act=%s/%s at %.0f,%.0f,%.0f", A.Id, B.Id, A.Pos:Distance(B.Pos), tostring(A.Activated), tostring(B.Activated), A.Pos.x, A.Pos.y, A.Pos.z)
				end
			end
		end
		local R = TW.Debug and TW.Debug.Ring
		if R then
			local Ev = {}
			R:Each(function(S) Ev[#Ev + 1] = string.format("ev %.1f %s u=%s %s", S.T or 0, tostring(S.K), tostring(S.U), tostring(S.M)) end)
			for I = math.max(1, #Ev - 39), #Ev do L[#L + 1] = Ev[I] end
		end
		file.Write(DIR .. "/beat.txt", table.concat(L, "\n"))
	end)
end

hook.Add("InitPostEntity", "TWTest", function()
	file.CreateDir(DIR)
	file.Delete(DIR .. "/done.txt")
	RunConsoleCommand("tw_min_players", "0")
	RunConsoleCommand("tw_spawn_interval", tostring(Job.spawn_interval or 3))
	if Job.nav then RunConsoleCommand("tw_nav_source", Job.nav) end
	if Job.debug then RunConsoleCommand("tw_debug_draw", "1") end
	if Job.watchdog then RunConsoleCommand("tw_debug_record", "1") StartWatchdog() end
	for name, value in pairs(Job.cvars or {}) do
		if string.match(name, "^tw_[%w_]+$") then RunConsoleCommand(name, tostring(value)) Log("cvar %s %s", name, tostring(value)) end
	end
	for _, L in ipairs({ "props", "sents", "constraints", "ropes", "wheels", "thrusters", "vehicles" }) do RunConsoleCommand("sbox_max" .. L, "100000") end
	RunConsoleCommand("bot")
	timer.Simple(6, function()
		if Job.nav and Job.nav ~= "auto" then TW.Nav.Build(true) end
		Setup()
	end)
	timer.Simple(Duration + 120, function() Finish("watchdog") end)
end)
