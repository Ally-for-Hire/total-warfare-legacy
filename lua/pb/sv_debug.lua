-- PB flight recorder (server). Off by default and near-free when off: the observer hooks return on one boolean and
-- the poller / invariant / autosave tasks are not registered at all. On with pb_debug_record 1 (or pb_debug 1).
-- Records a fixed-size ring of structured events, per-unit position tracks, and writes black-box dumps to
-- data/pb_bases/debug/<map>_<time>_<reason>.json on PB errors, on unit death (that unit's events) and on demand.
-- Every read of another PB file goes through Safe(): fields may be renamed by later merges; this file never throws.

local D = PB.DebugLog
PB.Debug = PB.Debug or {}
local Dbg = PB.Debug

local RING_SIZE, TRACK_CAP, TRACK_KEEP, UNIT_EVENTS = 2048, 120, 48, 40
local MAX_ERROR_DUMPS, MAX_DEATH_DUMPS, MAX_FILES = 20, 60, 300
local DIR = "pb_bases/debug"

Dbg.Ring = Dbg.Ring or D.NewRing(RING_SIZE)
Dbg.Tracks = Dbg.Tracks or {}                          -- [unit id] = { Base, Role, Name, Dead, Pts = { x, y, t, ... } }
Dbg.Watch = Dbg.Watch or setmetatable({}, { __mode = "k" }) -- [unit] = last seen state, for change detection
Dbg.State = Dbg.State or {}                            -- invariant history (D.CheckInvariants)
Dbg.Stats = Dbg.Stats or { Events = 0, Dumps = 0, ErrorDumps = 0, DeathDumps = 0, Findings = 0, CostMs = 0, LastDump = nil }
Dbg.On = Dbg.On or false

local CVRecord = CreateConVar("pb_debug_record", "0", FCVAR_ARCHIVE, "1 = PB flight recorder, invariant checks and black-box dumps (see pb_debug_status).", 0, 1)

local function Safe(Fn, ...)
	local Ok, A, B = pcall(Fn, ...)
	if Ok then return A, B end
end
Dbg.Safe = Safe

function Dbg.BaseName(B)
	if type(B) == "string" then return B end
	return IsValid(B) and Safe(B.GetFactionName, B) or nil
end

--- Kind (D.Kinds), U unit table|nil, Base entity|name|nil (defaults to U.Base), Msg text, Data small table|nil.
function Dbg.Log(Kind, U, Base, Msg, Data)
	if not Dbg.On then return end
	Dbg.Ring:Push(CurTime(), Kind, U and U.Id, Dbg.BaseName(Base or (U and U.Base)), Msg, Data)
	Dbg.Stats.Events = Dbg.Stats.Events + 1
end
local Log = Dbg.Log

local function XY(P) return P and { math.floor(P.x), math.floor(P.y), math.floor(P.z) } end
Dbg.XY = XY

-- Dumps --------------------------------------------------------------------------------------------------------------

local Serial = 0

local function Snapshot(Reason, UnitId)
	local Meta = { map = game.GetMap(), reason = Reason, time = os.date("%Y-%m-%d %H:%M:%S"), curtime = CurTime(), t0 = Dbg.T0 or 0,
		version = PB.Version, events_total = Dbg.Ring.Seq, ring = Dbg.Ring.Size, unit = UnitId }
	local Zones, Bases = {}, {}
	for _, Z in ipairs(Safe(PB.Zones.All) or {}) do
		local Owner = Safe(Z.GetOwnerBase, Z)
		Zones[#Zones + 1] = { name = Safe(Z.GetZoneName, Z), pos = XY(Z:GetPos()), r = Safe(Z.GetRadius, Z), owner = Dbg.BaseName(Owner) }
	end
	for _, B in ipairs(Safe(PB.ActiveBases) or {}) do
		local C = Safe(B.GetFactionColor, B)
		Bases[#Bases + 1] = { name = Dbg.BaseName(B), pos = XY(B:GetPos()), col = C and { math.floor(C.x * 255), math.floor(C.y * 255), math.floor(C.z * 255) }, points = Safe(B.GetPoints, B),
			stats = B.PBState and B.PBState.Stats, last_error = B.PBState and B.PBState.LastError }
	end
	local Tracks = {}
	for Id, T in pairs(Dbg.Tracks) do
		if not UnitId or Id == UnitId then Tracks[tostring(Id)] = { base = T.Base, role = T.Role, name = T.Name, dead = T.Dead, pts = T.Pts } end
	end
	return { meta = Meta, zones = Zones, bases = Bases, tracks = Tracks, perf = Dbg.Perf(),
		adapt = PB.Commander and PB.Commander.Buy and Safe(PB.Commander.Buy.Export, PB.Commander.Buy) }
end

local function Write(Name, Payload, Yield)
	local Rows = {}
	local F = Payload.filter
	Payload.filter = nil
	local N = 0
	Dbg.Ring:Each(function(S)
		if not F or S.U == F then
			N = N + 1
			Rows[N] = D.EventRow(S)
			if Yield and N % 256 == 0 then Yield() end
		end
	end)
	if F then for I = 1, #Rows - UNIT_EVENTS do table.remove(Rows, 1) end end
	Payload.events = Rows
	local Json = D.ToJSON(Payload, Yield)
	file.CreateDir(DIR)
	file.Write(Name, Json)
	Dbg.Stats.Dumps, Dbg.Stats.LastDump = Dbg.Stats.Dumps + 1, "data/" .. Name
	return Name
end

--- Writes a dump. Reason: short word. UnitId limits events/tracks to one unit. Sync forces an immediate write
--- (console request or shutdown); otherwise it runs as a PB.Sched job. Returns the data/ path (sync) or the queued path.
function Dbg.Dump(Reason, UnitId, Sync)
	Reason = tostring(Reason or "manual"):gsub("[^%w_]", ""):sub(1, 24)
	Serial = Serial + 1
	local Name = Reason == "live" and string.format("%s/%s_live.json", DIR, game.GetMap())
		or string.format("%s/%s_%s_%s%s_%d.json", DIR, game.GetMap(), os.date("%Y%m%d_%H%M%S"), Reason, UnitId and ("_u" .. UnitId) or "", Serial)
	local Payload = Safe(Snapshot, Reason, UnitId) or { meta = { map = game.GetMap(), reason = Reason, snapshot_failed = true } }
	Payload.filter = UnitId
	local function Run(Yield)
		local Ok, Err = pcall(Write, Name, Payload, Yield)
		if not Ok then MsgN("[PB-debug] dump " .. Name .. " failed: " .. tostring(Err)) end
	end
	if Sync or not PB.CV.Enabled:GetBool() then Run() else PB.Sched.Job("debug_dump_" .. Serial, function() Run(PB.Sched.Yield) end) end
	return "data/" .. Name
end

local function PruneDir()
	local Files = file.Find(DIR .. "/*.json", "DATA", "datedesc") or {}
	for I = MAX_FILES + 1, #Files do file.Delete(DIR .. "/" .. Files[I]) end
end

-- Observer hooks (event-rate; one boolean test when off) ------------------------------------------------------------

local function Track(U)
	local T = Dbg.Tracks[U.Id]
	if not T then
		T = { Base = Dbg.BaseName(U.Base), Role = U.Role, Name = U.Entry and U.Entry.Name, Pts = {} }
		Dbg.Tracks[U.Id] = T
	end
	return T
end

local function AddPoint(U, Now)
	local P = U.Pos
	if not P then return end
	local Pts = Track(U).Pts
	local N = #Pts
	Pts[N + 1], Pts[N + 2], Pts[N + 3] = math.floor(P.x), math.floor(P.y), math.floor((Now - (Dbg.T0 or 0)) * 10) / 10
	if N + 3 >= TRACK_CAP * 3 then -- decimate: keep every other point, so long lives stay bounded but complete
		local Out = {}
		for I = 1, #Pts, 6 do Out[#Out + 1], Out[#Out + 2], Out[#Out + 3] = Pts[I], Pts[I + 1], Pts[I + 2] end
		Dbg.Tracks[U.Id].Pts = Out
	end
end

local function PruneTracks()
	local Dead = {}
	for Id, T in pairs(Dbg.Tracks) do if T.Dead then Dead[#Dead + 1] = Id end end
	table.sort(Dead)
	for I = 1, #Dead - TRACK_KEEP do Dbg.Tracks[Dead[I]] = nil end
end

local function DeathCause(U)
	if U.Errors and U.Errors >= 5 then return "Lua errors in its AI (5 in a row)" end
	if U.Stalled then return "liveness watchdog (never got anywhere)" end
	if not IsValid(U.Baseplate) or not IsValid(U.Ctrl) then
		if U.LastDmg and CurTime() - (U.LastDmg.At or 0) < 10 then return "destroyed by " .. tostring(U.LastDmg.Class) .. " (baseplate or controller gone)" end
		return "baseplate or controller removed (cleanup, admin, or crushed)"
	end
	if U.LastDmg then return string.format("killed by %s (dmg type %s, %.0f)", tostring(U.LastDmg.Class), tostring(U.LastDmg.Type), U.LastDmg.Amount or 0) end
	return "unknown (no damage recorded)"
end

hook.Add("PB_UnitReady", "PB_Debug", function(U)
	if not Dbg.On or not U then return end
	local Name = U.Entry and U.Entry.Name or "?"
	local P = XY(U.Pos)
	Log("spawn", U, nil, string.format("%s %s ready at %s", tostring(U.Role), Name, P and table.concat(P, " ") or "?"), { pos = P, price = U.Price })
	local Buy = PB.Commander and PB.Commander.Buy
	if U.BuyCtx and Buy and Buy.Stats then
		local W = {}
		for Key, E in pairs(Buy.Stats[U.BuyCtx] or {}) do W[tostring(Key)] = { E.Win and math.floor(E.Win * 100) / 100, E.Lose and math.floor(E.Lose * 100) / 100 } end
		local Est = Safe(Buy.Estimate, Buy, U.BuyCtx, U.Entry and U.Entry.ID, 0.5)
		Log("purchase", U, nil, string.format("bought %s for %s (%s, adapt estimate %.2f)", Name, tostring(U.Price), U.BuyCtx, Est or -1), { ctx = U.BuyCtx, est = Est, weights = W })
	end
	Track(U)
end)

hook.Add("PB_UnitDied", "PB_Debug", function(U, Killer)
	if not Dbg.On or not U then return end
	local Cause = DeathCause(U)
	Log("death", U, nil, string.format("died after %.0f s: %s%s", CurTime() - (U.Spawned or CurTime()), Cause, Killer and (" (killer unit " .. tostring(Killer.Id) .. ")") or ""),
		{ pos = XY(U.Pos), killer = Killer and Killer.Id, health = U.Health, engine_dmg = U.EngineDmg, kills = U.Kills })
	Track(U).Dead = true
	PruneTracks()
	if Dbg.Stats.DeathDumps < MAX_DEATH_DUMPS then
		Dbg.Stats.DeathDumps = Dbg.Stats.DeathDumps + 1
		Dbg.Dump("death", U.Id)
	end
end)

hook.Add("PB_UnitRecycled", "PB_Debug", function(U)
	if not Dbg.On or not U then return end
	if U.Stalled then Log("stall", U, nil, "liveness watchdog: wanted to move but went nowhere; recycling", { pos = XY(U.Pos) }) end
	Log("recycle", U, nil, string.format("recycled at %.0f%% health (%s)", (U.Health or 0) * 100, U.Stalled and "stalled" or (U.Order and U.Order.Type or "no order")), { pos = XY(U.Pos) })
	Track(U).Dead = true
end)

hook.Add("PB_ZoneCaptured", "PB_Debug", function(Z, Base)
	if Dbg.On then Log("capture", nil, Base, "captured " .. tostring(IsValid(Z) and Safe(Z.GetZoneName, Z)), { pos = IsValid(Z) and XY(Z:GetPos()) }) end
end)
hook.Add("PB_ZoneLost", "PB_Debug", function(Z, Owner)
	if Dbg.On then Log("lost", nil, Owner, "lost " .. tostring(IsValid(Z) and Safe(Z.GetZoneName, Z)), { pos = IsValid(Z) and XY(Z:GetPos()) }) end
end)
hook.Add("PB_SquadSpawned", "PB_Debug", function(S)
	if Dbg.On and S then Log("squad", nil, S.Base, string.format("squad %s (%s) spawned, %d men", tostring(S.Id), tostring(S.Kind), S.Members and #S.Members or 0)) end
end)
hook.Add("PB_SquadWiped", "PB_Debug", function(S)
	if Dbg.On and S then Log("squad", nil, S.Base, "squad " .. tostring(S.Id) .. " wiped") end
end)
hook.Add("PB_ATLaunched", "PB_Debug", function(NPC, U)
	if Dbg.On then Log("missile", U, IsValid(NPC) and NPC.PB_Base, "AT missile launched at unit " .. tostring(U and U.Id), { from = IsValid(NPC) and XY(NPC:GetPos()) }) end
end)
hook.Add("PB_ATDetonated", "PB_Debug", function(M, Pos)
	if Dbg.On then Log("missile", M and M.Target, M and M.Squad and M.Squad.Base, "AT missile detonated", { pos = XY(Pos) }) end
end)
hook.Add("PB_NavReady", "PB_Debug", function(Source, Count)
	if Dbg.On then Log("note", nil, nil, string.format("nav ready: %s, %s nodes", tostring(Source), tostring(Count))) end
end)

-- Lua errors: PB's own -> error event + black-box dump (rate-limited); others -> fault event (deduplicated).
local function IsPB(Text)
	Text = string.lower(tostring(Text or ""))
	return Text:find("lua/pb/", 1, true) or Text:find("pb_npc_bases", 1, true) or Text:find("[pb]", 1, true)
end
local Faults, LastErrorDump = {}, -1e9

hook.Add("OnLuaError", "PB_Debug", function(Err, _, Stack, Name)
	if not Dbg.On then return end
	local Text = tostring(Err)
	local Top = type(Stack) == "table" and type(Stack[1]) == "table" and (Stack[1].File or Stack[1].short_src) or nil
	if IsPB(Top or Text) or IsPB(Name) then
		Log("error", nil, nil, Text:sub(1, 240), { addon = Name, file = Top })
		local Now = SysTime()
		if Now - LastErrorDump > 20 and Dbg.Stats.ErrorDumps < MAX_ERROR_DUMPS then
			LastErrorDump = Now
			Dbg.Stats.ErrorDumps = Dbg.Stats.ErrorDumps + 1
			MsgN("[PB-debug] PB error recorded; black-box dump -> " .. Dbg.Dump("error"))
		end
	else
		local Key = Text:sub(1, 100)
		if not Faults[Key] then
			Faults[Key] = 0
			Log("fault", nil, nil, "outside addon: " .. Text:sub(1, 200), { addon = Name })
		end
		Faults[Key] = Faults[Key] + 1
	end
end)

-- Poller: diffs unit state for order / path / target / stuck changes and samples tracks (debug mode only) ------------

local Cursor, NextPlan, PlanSig, NextTrack = 1, 0, {}, 0

local function OrderText(O)
	if not O then return "none" end
	local Z = IsValid(O.Zone) and Safe(O.Zone.GetZoneName, O.Zone)
	return tostring(O.Type) .. (Z and (" " .. Z) or "")
end

local function PathLen(P)
	local L = 0
	for I = 2, #P do L = L + P[I]:Distance(P[I - 1]) end
	return L
end

local function TargetText(T)
	if not T then return "none" end
	if T.Unit then return "unit " .. tostring(T.Unit.Id) end
	if IsValid(T.Ply) then return "player " .. T.Ply:Nick() end
	if IsValid(T.Npc) then return "npc " .. T.Npc:GetClass() end
	return "?"
end

local function PollUnit(U, Now, Sample)
	local W = Dbg.Watch[U]
	if not W then W = {} Dbg.Watch[U] = W end
	local O = U.Order
	if O ~= W.Order or (O and O.Type ~= W.OType) then
		W.Order, W.OType = O, O and O.Type
		Log("order", U, nil, "order -> " .. OrderText(O) .. (O and O.Pos and U.Pos and string.format(" (%.0f u away)", O.Pos:Distance(U.Pos)) or ""), O and { goal = XY(O.Pos) })
	end
	if U.Path ~= W.Path and U.Path then
		W.Path = U.Path
		local N = #U.Path
		Log("path", U, nil, N <= 1 and "no graph route: driving straight at the goal" or string.format("route: %d waypoints, %.0f u", N, PathLen(U.Path)))
	end
	if U.Target ~= W.Target then
		W.Target = U.Target
		if U.Target then Log("target", U, nil, "target -> " .. TargetText(U.Target)) end
	end
	local SC = U.StuckCount or 0
	if SC > (W.Stuck or 0) then Log("stall", U, nil, string.format("stuck (attempt %d), recovering", SC), { pos = XY(U.Pos) }) end
	W.Stuck = SC
	if Sample then AddPoint(U, Now) end
end

local function PlanText(Base, List)
	local Count, Keys = {}, {}
	for _, U in ipairs(List) do
		if U.Alive and U.Base == Base then
			local K = OrderText(U.Order)
			if not Count[K] then Count[K] = 0 Keys[#Keys + 1] = K end
			Count[K] = Count[K] + 1
		end
	end
	table.sort(Keys)
	for I, K in ipairs(Keys) do Keys[I] = K .. " x" .. Count[K] end
	return table.concat(Keys, ", ")
end

local function Poll(Now)
	local T0 = SysTime()
	local List = PB.Units and PB.Units.List or {}
	local Sample = Now >= NextTrack
	if Sample then NextTrack = Now + 2 end
	for _ = 1, #List do
		if Cursor > #List then Cursor = 1 end
		local U = List[Cursor]
		Cursor = Cursor + 1
		if U and U.Activated then PollUnit(U, Now, Sample) end
		if not PB.Sched.HasBudget() then break end
	end
	if Now >= NextPlan then
		NextPlan = Now + 2
		for _, B in ipairs(Safe(PB.ActiveBases) or {}) do
			local Sig = PlanText(B, List)
			if Sig ~= PlanSig[B] then
				PlanSig[B] = Sig
				Log("plan", nil, B, "plan: " .. (Sig == "" and "no units" or Sig))
			end
			local S = B.PBState
			if S and S.LastError ~= nil and S.LastError ~= (Dbg.Watch[B] or {}).Err then Log("spawn", nil, B, "spawn failed: " .. tostring(S.LastError)) end
			Dbg.Watch[B] = { Err = S and S.LastError }
		end
	end
	Dbg.Stats.CostMs = Dbg.Stats.CostMs + ((SysTime() - T0) * 1000 - Dbg.Stats.CostMs) * 0.05
end

-- Invariants (every 5 s in debug mode): plain snapshot -> D.CheckInvariants -> event + one console line ----------------

local Reported = {}

local function Count(T) local N = 0 for _ in pairs(T or {}) do N = N + 1 if N > 100000 then break end end return N end

function Dbg.BuildCtx(Now)
	local Ctx = { Now = Now, Units = {}, Bases = {}, SlowTasks = {}, Sizes = {} }
	for _, U in ipairs(PB.Units and PB.Units.List or {}) do
		local Valid = 0
		for _, E in ipairs(U.Ents or {}) do if IsValid(E) then Valid = Valid + 1 end end
		Ctx.Units[#Ctx.Units + 1] = { Id = U.Id, Alive = U.Alive and U.Activated, Ents = U.Ents and #U.Ents or 0, ValidEnts = Valid,
			Order = U.Order and U.Order.Type, HasPath = U.Path ~= nil and not U.PathPending, PathPending = U.PathPending }
	end
	for _, B in ipairs(Safe(PB.ActiveBases) or {}) do Ctx.Bases[#Ctx.Bases + 1] = { Name = Dbg.BaseName(B), Points = Safe(B.GetPoints, B) } end
	local Live, Orphans = {}, 0
	for _, S in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do Live[S] = true end
	for _, E in ipairs(ents.FindByClass("npc_*")) do
		if E.PB_Squad ~= nil and not Live[E.PB_Squad] then Orphans = Orphans + 1 end
	end
	Ctx.Orphans = Orphans
	for _, S in ipairs(PB.Sched.Stats.Slow or {}) do
		if Now - (S.At or 0) < 60 then
			local Name = (S.JobMs or 0) > (S.TaskMs or 0) and ("job " .. tostring(S.Job)) or ("task " .. tostring(S.Task))
			if (S.UnitsMs or 0) > math.max(S.JobMs or 0, S.TaskMs or 0) then Name = "unit pump" end
			Ctx.SlowTasks[Name] = (Ctx.SlowTasks[Name] or 0) + 1
		end
	end
	local Nav, V, Inf = PB.Nav or {}, PB.Vehicles or {}, PB.Infantry or {}
	local Sz = Ctx.Sizes
	Sz["PB.Units.List"] = PB.Units and #PB.Units.List or 0
	Sz["PB.Nav.Queue"] = Nav.Queue and #Nav.Queue or 0
	Sz["PB.Nav.PathCache"] = Count(Nav.PathCache)
	Sz["PB.Sched.Jobs"] = #PB.Sched.Jobs
	Sz["PB.Sched.Tasks"] = Count(PB.Sched.Tasks)
	Sz["PB.Vehicles.Queue"] = V.Queue and #V.Queue or 0
	Sz["PB.Infantry.Squads"] = Inf.Squads and #Inf.Squads or 0
	Sz["PB.Infantry.Missiles"] = Inf.Missiles and #Inf.Missiles or 0
	Sz["PB.Debug.Tracks"] = Count(Dbg.Tracks)
	return Ctx
end

local function CheckInvariants(Now)
	local T0 = SysTime()
	local Ctx = Safe(Dbg.BuildCtx, Now)
	if not Ctx then return end
	for _, F in ipairs(D.CheckInvariants(Ctx, Dbg.State)) do
		if Now - (Reported[F.Key] or -1e9) > 60 then
			Reported[F.Key] = Now
			Dbg.Stats.Findings = Dbg.Stats.Findings + 1
			Log("invariant", F.Unit and { Id = F.Unit } or nil, nil, F.Msg .. " -- suspected: " .. F.Cause)
			MsgN("[PB-debug] INVARIANT " .. F.Msg .. " -- suspected cause: " .. F.Cause)
		end
	end
	Dbg.Stats.CheckMs = (SysTime() - T0) * 1000
end

-- Perf snapshot (also used by pb_debug_perf) ----------------------------------------------------------------------------

function Dbg.Perf()
	local S = PB.Sched.Stats
	local Tasks = {}
	for Name, T in pairs(PB.Sched.Tasks) do Tasks[#Tasks + 1] = Name .. "@" .. tostring(T.Interval) end
	table.sort(Tasks)
	local Jobs = {}
	for _, J in ipairs(PB.Sched.Jobs) do Jobs[#Jobs + 1] = J.Name end
	return { avg_ms = S.AvgMs, peak_ms = S.PeakMs, p50 = PB.Sched.Percentile(0.5), p99 = PB.Sched.Percentile(0.99), ticks = S.Ticks,
		budget_ms = PB.CV.BudgetMs:GetFloat(), tasks = Tasks, jobs = Jobs, slow = S.Slow, paste = PB.Vehicles and PB.Vehicles.PasteStats,
		recorder_ms = Dbg.Stats.CostMs, invariant_ms = Dbg.Stats.CheckMs, lua_kb = math.floor(collectgarbage("count")) }
end

-- On / off --------------------------------------------------------------------------------------------------------------

function Dbg.Apply()
	local On = CVRecord:GetBool() or (PB.CV.Debug and PB.CV.Debug:GetBool()) or false
	if On == Dbg.On then return end
	Dbg.On = On
	local Tasks = PB.Sched.Tasks
	if On then
		Dbg.T0 = Dbg.T0 or CurTime()
		PB.Sched.Every("debug_poll", 0.5, Poll)
		PB.Sched.Every("debug_invariants", 5, CheckInvariants)
		PB.Sched.Every("debug_autosave", 30, function() Dbg.Dump("live") end) -- <map>_live.json: a killed server still leaves a recent dump
		Safe(PruneDir)
		Log("note", nil, nil, "flight recorder on (" .. game.GetMap() .. ")")
		MsgN("[PB-debug] flight recorder ON: pb_debug_status, pb_debug_events, pb_debug_dump (docs/DEBUGGING.md)")
	else
		Tasks.debug_poll, Tasks.debug_invariants, Tasks.debug_autosave = nil, nil, nil
		MsgN("[PB-debug] flight recorder OFF (events kept until map change; pb_debug_dump still works)")
	end
end

cvars.AddChangeCallback("pb_debug_record", function() Dbg.Apply() end, "PB_Debug")
cvars.AddChangeCallback("pb_debug_draw", function() Dbg.Apply() end, "PB_Debug")
-- data/pb_bases/debug/autostart.txt turns recording on from boot (dedicated servers, tools/debugrun.py test runs).
timer.Simple(0, function()
	if file.Exists(DIR .. "/autostart.txt", "DATA") and not CVRecord:GetBool() then RunConsoleCommand("pb_debug_record", "1") end
	Dbg.Apply()
end)
hook.Add("ShutDown", "PB_Debug", function() if Dbg.On then Safe(Dbg.Dump, "shutdown", nil, true) end end)
