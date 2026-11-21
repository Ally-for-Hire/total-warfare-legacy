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

local function Safe(fn, ...)
	local ok, a, b = pcall(fn, ...)
	if ok then return a, b end
end
Dbg.Safe = Safe

function Dbg.BaseName(b)
	if type(b) == "string" then return b end
	return IsValid(b) and Safe(b.GetFactionName, b) or nil
end

--- Kind (D.Kinds), U unit table|nil, Base entity|name|nil (defaults to U.Base), Msg text, Data small table|nil.
function Dbg.Log(kind, u, base, message, data)
	if not Dbg.On then return end
	Dbg.Ring:Push(CurTime(), kind, u and u.Id, Dbg.BaseName(base or (u and u.Base)), message, data)
	Dbg.Stats.Events = Dbg.Stats.Events + 1
end
local Log = Dbg.Log

local function XY(p) return p and { math.floor(p.x), math.floor(p.y), math.floor(p.z) } end
Dbg.XY = XY

-- Dumps --------------------------------------------------------------------------------------------------------------

local Serial = 0

local function Snapshot(reason, unitId)
	local meta = { map = game.GetMap(), reason = reason, time = os.date("%Y-%m-%d %H:%M:%S"), curtime = CurTime(), t0 = Dbg.T0 or 0,
		version = PB.Version, events_total = Dbg.Ring.Seq, ring = Dbg.Ring.Size, unit = unitId }
	local zones, bases = {}, {}
	for _, z in ipairs(Safe(PB.Zones.All) or {}) do
		local owner = Safe(z.GetOwnerBase, z)
		zones[#zones + 1] = { name = Safe(z.GetZoneName, z), pos = XY(z:GetPos()), r = Safe(z.GetRadius, z), owner = Dbg.BaseName(owner) }
	end
	for _, b in ipairs(Safe(PB.ActiveBases) or {}) do
		local c = Safe(b.GetFactionColor, b)
		bases[#bases + 1] = { name = Dbg.BaseName(b), pos = XY(b:GetPos()), col = c and { math.floor(c.x * 255), math.floor(c.y * 255), math.floor(c.z * 255) }, points = Safe(b.GetPoints, b),
			stats = b.PBState and b.PBState.Stats, last_error = b.PBState and b.PBState.LastError }
	end
	local tracks = {}
	for id, t in pairs(Dbg.Tracks) do
		if not unitId or id == unitId then tracks[tostring(id)] = { base = t.Base, role = t.Role, name = t.Name, dead = t.Dead, pts = t.Pts } end
	end
	return { meta = meta, zones = zones, bases = bases, tracks = tracks, perf = Dbg.Perf(),
		adapt = PB.Commander and PB.Commander.Buy and Safe(PB.Commander.Buy.Export, PB.Commander.Buy) }
end

local function Write(name, payload, yield)
	local rows = {}
	local f = payload.filter
	payload.filter = nil
	local n = 0
	Dbg.Ring:Each(function(s)
		if not f or s.U == f then
			n = n + 1
			rows[n] = D.EventRow(s)
			if yield and n % 256 == 0 then yield() end
		end
	end)
	if f then for i = 1, #rows - UNIT_EVENTS do table.remove(rows, 1) end end
	payload.events = rows
	local json = D.ToJSON(payload, yield)
	file.CreateDir(DIR)
	file.Write(name, json)
	Dbg.Stats.Dumps, Dbg.Stats.LastDump = Dbg.Stats.Dumps + 1, "data/" .. name
	return name
end

--- Writes a dump. Reason: short word. UnitId limits events/tracks to one unit. Sync forces an immediate write
--- (console request or shutdown); otherwise it runs as a PB.Sched job. Returns the data/ path (sync) or the queued path.
function Dbg.Dump(reason, unitId, sync)
	reason = tostring(reason or "manual"):gsub("[^%w_]", ""):sub(1, 24)
	Serial = Serial + 1
	local name = reason == "live" and string.format("%s/%s_live.json", DIR, game.GetMap())
		or string.format("%s/%s_%s_%s%s_%d.json", DIR, game.GetMap(), os.date("%Y%m%d_%H%M%S"), reason, unitId and ("_u" .. unitId) or "", Serial)
	local payload = Safe(Snapshot, reason, unitId) or { meta = { map = game.GetMap(), reason = reason, snapshot_failed = true } }
	payload.filter = unitId
	local function Run(yield)
		local ok, err = pcall(Write, name, payload, yield)
		if not ok then MsgN("[PB-debug] dump " .. name .. " failed: " .. tostring(err)) end
	end
	if sync or not PB.CV.Enabled:GetBool() then Run() else PB.Sched.Job("debug_dump_" .. Serial, function() Run(PB.Sched.Yield) end) end
	return "data/" .. name
end

local function PruneDir()
	local files = file.Find(DIR .. "/*.json", "DATA", "datedesc") or {}
	for i = MAX_FILES + 1, #files do file.Delete(DIR .. "/" .. files[i]) end
end

-- Observer hooks (event-rate; one boolean test when off) ------------------------------------------------------------

local function Track(u)
	local t = Dbg.Tracks[u.Id]
	if not t then
		t = { Base = Dbg.BaseName(u.Base), Role = u.Role, Name = u.Entry and u.Entry.Name, Pts = {} }
		Dbg.Tracks[u.Id] = t
	end
	return t
end

local function AddPoint(u, now)
	local p = u.Pos
	if not p then return end
	local pts = Track(u).Pts
	local n = #pts
	pts[n + 1], pts[n + 2], pts[n + 3] = math.floor(p.x), math.floor(p.y), math.floor((now - (Dbg.T0 or 0)) * 10) / 10
	if n + 3 >= TRACK_CAP * 3 then -- decimate: keep every other point, so long lives stay bounded but complete
		local out = {}
		for i = 1, #pts, 6 do out[#out + 1], out[#out + 2], out[#out + 3] = pts[i], pts[i + 1], pts[i + 2] end
		Dbg.Tracks[u.Id].Pts = out
	end
end

local function PruneTracks()
	local dead = {}
	for id, t in pairs(Dbg.Tracks) do if t.Dead then dead[#dead + 1] = id end end
	table.sort(dead)
	for i = 1, #dead - TRACK_KEEP do Dbg.Tracks[dead[i]] = nil end
end

local function DeathCause(u)
	if u.Errors and u.Errors >= 5 then return "Lua errors in its AI (5 in a row)" end
	if u.Stalled then return "liveness watchdog (never got anywhere)" end
	if not IsValid(u.Baseplate) or not IsValid(u.Ctrl) then
		if u.LastDmg and CurTime() - (u.LastDmg.At or 0) < 10 then return "destroyed by " .. tostring(u.LastDmg.Class) .. " (baseplate or controller gone)" end
		return "baseplate or controller removed (cleanup, admin, or crushed)"
	end
	if u.LastDmg then return string.format("killed by %s (dmg type %s, %.0f)", tostring(u.LastDmg.Class), tostring(u.LastDmg.Type), u.LastDmg.Amount or 0) end
	return "unknown (no damage recorded)"
end

hook.Add("PB_UnitReady", "PB_Debug", function(u)
	if not Dbg.On or not u then return end
	local name = u.Entry and u.Entry.Name or "?"
	local p = XY(u.Pos)
	Log("spawn", u, nil, string.format("%s %s ready at %s", tostring(u.Role), name, p and table.concat(p, " ") or "?"), { pos = p, price = u.Price })
	local buy = PB.Commander and PB.Commander.Buy
	if u.BuyCtx and buy and buy.Stats then
		local w = {}
		for key, e in pairs(buy.Stats[u.BuyCtx] or {}) do w[tostring(key)] = { e.Win and math.floor(e.Win * 100) / 100, e.Lose and math.floor(e.Lose * 100) / 100 } end
		local est = Safe(buy.Estimate, buy, u.BuyCtx, u.Entry and u.Entry.ID, 0.5)
		Log("purchase", u, nil, string.format("bought %s for %s (%s, adapt estimate %.2f)", name, tostring(u.Price), u.BuyCtx, est or -1), { ctx = u.BuyCtx, est = est, weights = w })
	end
	Track(u)
end)

hook.Add("PB_UnitDied", "PB_Debug", function(u, killer)
	if not Dbg.On or not u then return end
	local cause = DeathCause(u)
	Log("death", u, nil, string.format("died after %.0f s: %s%s", CurTime() - (u.Spawned or CurTime()), cause, killer and (" (killer unit " .. tostring(killer.Id) .. ")") or ""),
		{ pos = XY(u.Pos), killer = killer and killer.Id, health = u.Health, engine_dmg = u.EngineDmg, kills = u.Kills })
	Track(u).Dead = true
	PruneTracks()
	if Dbg.Stats.DeathDumps < MAX_DEATH_DUMPS then
		Dbg.Stats.DeathDumps = Dbg.Stats.DeathDumps + 1
		Dbg.Dump("death", u.Id)
	end
end)

hook.Add("PB_UnitRecycled", "PB_Debug", function(u)
	if not Dbg.On or not u then return end
	if u.Stalled then Log("stall", u, nil, "liveness watchdog: wanted to move but went nowhere; recycling", { pos = XY(u.Pos) }) end
	Log("recycle", u, nil, string.format("recycled at %.0f%% health (%s)", (u.Health or 0) * 100, u.Stalled and "stalled" or (u.Order and u.Order.Type or "no order")), { pos = XY(u.Pos) })
	Track(u).Dead = true
end)

hook.Add("PB_ZoneCaptured", "PB_Debug", function(z, base)
	if Dbg.On then Log("capture", nil, base, "captured " .. tostring(IsValid(z) and Safe(z.GetZoneName, z)), { pos = IsValid(z) and XY(z:GetPos()) }) end
end)
hook.Add("PB_ZoneLost", "PB_Debug", function(z, owner)
	if Dbg.On then Log("lost", nil, owner, "lost " .. tostring(IsValid(z) and Safe(z.GetZoneName, z)), { pos = IsValid(z) and XY(z:GetPos()) }) end
end)
hook.Add("PB_SquadSpawned", "PB_Debug", function(s)
	if Dbg.On and s then Log("squad", nil, s.Base, string.format("squad %s (%s) spawned, %d men", tostring(s.Id), tostring(s.Kind), s.Members and #s.Members or 0)) end
end)
hook.Add("PB_SquadWiped", "PB_Debug", function(s)
	if Dbg.On and s then Log("squad", nil, s.Base, "squad " .. tostring(s.Id) .. " wiped") end
end)
hook.Add("PB_ATLaunched", "PB_Debug", function(npc, u)
	if Dbg.On then Log("missile", u, IsValid(npc) and npc.PB_Base, "AT missile launched at unit " .. tostring(u and u.Id), { from = IsValid(npc) and XY(npc:GetPos()) }) end
end)
hook.Add("PB_ATDetonated", "PB_Debug", function(m, pos)
	if Dbg.On then Log("missile", m and m.Target, m and m.Squad and m.Squad.Base, "AT missile detonated", { pos = XY(pos) }) end
end)
hook.Add("PB_NavReady", "PB_Debug", function(source, count)
	if Dbg.On then Log("note", nil, nil, string.format("nav ready: %s, %s nodes", tostring(source), tostring(count))) end
end)

-- Lua errors: PB's own -> error event + black-box dump (rate-limited); others -> fault event (deduplicated).
local function IsPB(text)
	text = string.lower(tostring(text or ""))
	return text:find("lua/pb/", 1, true) or text:find("pb_npc_bases", 1, true) or text:find("[pb]", 1, true)
end
local Faults, LastErrorDump = {}, -1e9

hook.Add("OnLuaError", "PB_Debug", function(err, _, stack, name)
	if not Dbg.On then return end
	local text = tostring(err)
	local top = type(stack) == "table" and type(stack[1]) == "table" and (stack[1].File or stack[1].short_src) or nil
	if IsPB(top or text) or IsPB(name) then
		Log("error", nil, nil, text:sub(1, 240), { addon = name, file = top })
		local now = SysTime()
		if now - LastErrorDump > 20 and Dbg.Stats.ErrorDumps < MAX_ERROR_DUMPS then
			LastErrorDump = now
			Dbg.Stats.ErrorDumps = Dbg.Stats.ErrorDumps + 1
			MsgN("[PB-debug] PB error recorded; black-box dump -> " .. Dbg.Dump("error"))
		end
	else
		local key = text:sub(1, 100)
		if not Faults[key] then
			Faults[key] = 0
			Log("fault", nil, nil, "outside addon: " .. text:sub(1, 200), { addon = name })
		end
		Faults[key] = Faults[key] + 1
	end
end)

-- Poller: diffs unit state for order / path / target / stuck changes and samples tracks (debug mode only) ------------

local Cursor, NextPlan, PlanSig, NextTrack = 1, 0, {}, 0

local function OrderText(o)
	if not o then return "none" end
	local z = IsValid(o.Zone) and Safe(o.Zone.GetZoneName, o.Zone)
	return tostring(o.Type) .. (z and (" " .. z) or "")
end

local function PathLen(p)
	local l = 0
	for i = 2, #p do l = l + p[i]:Distance(p[i - 1]) end
	return l
end

local function TargetText(t)
	if not t then return "none" end
	if t.Unit then return "unit " .. tostring(t.Unit.Id) end
	if IsValid(t.Ply) then return "player " .. t.Ply:Nick() end
	if IsValid(t.Npc) then return "npc " .. t.Npc:GetClass() end
	if t.Con then return "contraption" end
	return "?"
end

local function PollUnit(u, now, sample)
	local w = Dbg.Watch[u]
	if not w then w = {} Dbg.Watch[u] = w end
	local o = u.Order
	if o ~= w.Order or (o and o.Type ~= w.OType) then
		w.Order, w.OType = o, o and o.Type
		Log("order", u, nil, "order -> " .. OrderText(o) .. (o and o.Pos and u.Pos and string.format(" (%.0f u away)", o.Pos:Distance(u.Pos)) or ""), o and { goal = XY(o.Pos) })
	end
	if u.Path ~= w.Path and u.Path then
		w.Path = u.Path
		local n = #u.Path
		Log("path", u, nil, n <= 1 and "no graph route: driving straight at the goal" or string.format("route: %d waypoints, %.0f u", n, PathLen(u.Path)))
	end
	if u.Target ~= w.Target then
		w.Target = u.Target
		if u.Target then Log("target", u, nil, "target -> " .. TargetText(u.Target)) end
	end
	local sc = u.StuckCount or 0
	if sc > (w.Stuck or 0) then Log("stall", u, nil, string.format("stuck (attempt %d), recovering", sc), { pos = XY(u.Pos) }) end
	w.Stuck = sc
	if sample then AddPoint(u, now) end
end

local function PlanText(base, items)
	local count, keys = {}, {}
	for _, u in ipairs(items) do
		if u.Alive and u.Base == base then
			local k = OrderText(u.Order)
			if not count[k] then count[k] = 0 keys[#keys + 1] = k end
			count[k] = count[k] + 1
		end
	end
	table.sort(keys)
	for i, k in ipairs(keys) do keys[i] = k .. " x" .. count[k] end
	return table.concat(keys, ", ")
end

local function Poll(now)
	local t0 = SysTime()
	local items = PB.Units and PB.Units.List or {}
	local sample = now >= NextTrack
	if sample then NextTrack = now + 2 end
	for _ = 1, #items do
		if Cursor > #items then Cursor = 1 end
		local u = items[Cursor]
		Cursor = Cursor + 1
		if u and u.Activated then PollUnit(u, now, sample) end
		if not PB.Sched.HasBudget() then break end
	end
	if now >= NextPlan then
		NextPlan = now + 2
		for _, b in ipairs(Safe(PB.ActiveBases) or {}) do
			local sig = PlanText(b, items)
			if sig ~= PlanSig[b] then
				PlanSig[b] = sig
				Log("plan", nil, b, "plan: " .. (sig == "" and "no units" or sig))
			end
			local s = b.PBState
			if s and s.LastError ~= nil and s.LastError ~= (Dbg.Watch[b] or {}).Err then Log("spawn", nil, b, "spawn failed: " .. tostring(s.LastError)) end
			Dbg.Watch[b] = { Err = s and s.LastError }
		end
	end
	Dbg.Stats.CostMs = Dbg.Stats.CostMs + ((SysTime() - t0) * 1000 - Dbg.Stats.CostMs) * 0.05
end

-- Invariants (every 5 s in debug mode): plain snapshot -> D.CheckInvariants -> event + one console line ----------------

local Reported = {}

local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 if n > 100000 then break end end return n end

function Dbg.BuildCtx(now)
	local ctx = { Now = now, Units = {}, Bases = {}, SlowTasks = {}, Sizes = {} }
	for _, u in ipairs(PB.Units and PB.Units.List or {}) do
		local valid = 0
		for _, e in ipairs(u.Ents or {}) do if IsValid(e) then valid = valid + 1 end end
		ctx.Units[#ctx.Units + 1] = { Id = u.Id, Alive = u.Alive and u.Activated, Ents = u.Ents and #u.Ents or 0, ValidEnts = valid,
			Order = u.Order and u.Order.Type, HasPath = u.Path ~= nil and not u.PathPending, PathPending = u.PathPending }
	end
	for _, b in ipairs(Safe(PB.ActiveBases) or {}) do ctx.Bases[#ctx.Bases + 1] = { Name = Dbg.BaseName(b), Points = Safe(b.GetPoints, b) } end
	local live, orphans = {}, 0
	for _, s in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do live[s] = true end
	for _, e in ipairs(ents.FindByClass("npc_*")) do
		if e.PB_Squad ~= nil and not live[e.PB_Squad] then orphans = orphans + 1 end
	end
	ctx.Orphans = orphans
	for _, s in ipairs(PB.Sched.Stats.Slow or {}) do
		if now - (s.At or 0) < 60 then
			local name = (s.JobMs or 0) > (s.TaskMs or 0) and ("job " .. tostring(s.Job)) or ("task " .. tostring(s.Task))
			if (s.UnitsMs or 0) > math.max(s.JobMs or 0, s.TaskMs or 0) then name = "unit pump" end
			ctx.SlowTasks[name] = (ctx.SlowTasks[name] or 0) + 1
		end
	end
	local nav, v, inf = PB.Nav or {}, PB.Vehicles or {}, PB.Infantry or {}
	local sz = ctx.Sizes
	sz["PB.Units.List"] = PB.Units and #PB.Units.List or 0
	sz["PB.Nav.Queue"] = nav.Queue and #nav.Queue or 0
	sz["PB.Nav.PathCache"] = Count(nav.PathCache)
	sz["PB.Sched.Jobs"] = #PB.Sched.Jobs
	sz["PB.Sched.Tasks"] = Count(PB.Sched.Tasks)
	sz["PB.Vehicles.Queue"] = v.Queue and #v.Queue or 0
	sz["PB.Infantry.Squads"] = inf.Squads and #inf.Squads or 0
	sz["PB.Infantry.Missiles"] = inf.Missiles and #inf.Missiles or 0
	sz["PB.Debug.Tracks"] = Count(Dbg.Tracks)
	return ctx
end

local function CheckInvariants(now)
	local t0 = SysTime()
	local ctx = Safe(Dbg.BuildCtx, now)
	if not ctx then return end
	for _, f in ipairs(D.CheckInvariants(ctx, Dbg.State)) do
		if now - (Reported[f.Key] or -1e9) > 60 then
			Reported[f.Key] = now
			Dbg.Stats.Findings = Dbg.Stats.Findings + 1
			Log("invariant", f.Unit and { Id = f.Unit } or nil, nil, f.Msg .. " -- suspected: " .. f.Cause)
			MsgN("[PB-debug] INVARIANT " .. f.Msg .. " -- suspected cause: " .. f.Cause)
		end
	end
	Dbg.Stats.CheckMs = (SysTime() - t0) * 1000
end

-- Perf snapshot (also used by pb_debug_perf) ----------------------------------------------------------------------------

function Dbg.Perf()
	local s = PB.Sched.Stats
	local tasks = {}
	for name, t in pairs(PB.Sched.Tasks) do tasks[#tasks + 1] = name .. "@" .. tostring(t.Interval) end
	table.sort(tasks)
	local jobs = {}
	for _, j in ipairs(PB.Sched.Jobs) do jobs[#jobs + 1] = j.Name end
	return { avg_ms = s.AvgMs, peak_ms = s.PeakMs, p50 = PB.Sched.Percentile(0.5), p99 = PB.Sched.Percentile(0.99), ticks = s.Ticks,
		budget_ms = PB.CV.BudgetMs:GetFloat(), tasks = tasks, jobs = jobs, slow = s.Slow, paste = PB.Vehicles and PB.Vehicles.PasteStats,
		recorder_ms = Dbg.Stats.CostMs, invariant_ms = Dbg.Stats.CheckMs, lua_kb = math.floor(collectgarbage("count")) }
end

-- On / off --------------------------------------------------------------------------------------------------------------

function Dbg.Apply()
	local on = CVRecord:GetBool() or (PB.CV.Debug and PB.CV.Debug:GetBool()) or false
	if on == Dbg.On then return end
	Dbg.On = on
	local tasks = PB.Sched.Tasks
	if on then
		Dbg.T0 = Dbg.T0 or CurTime()
		PB.Sched.Every("debug_poll", 0.5, Poll)
		PB.Sched.Every("debug_invariants", 5, CheckInvariants)
		PB.Sched.Every("debug_autosave", 30, function() Dbg.Dump("live") end) -- <map>_live.json: a killed server still leaves a recent dump
		Safe(PruneDir)
		Log("note", nil, nil, "flight recorder on (" .. game.GetMap() .. ")")
		MsgN("[PB-debug] flight recorder ON: pb_debug_status, pb_debug_events, pb_debug_dump (dev/docs/DEBUGGING.md)")
	else
		tasks.debug_poll, tasks.debug_invariants, tasks.debug_autosave = nil, nil, nil
		MsgN("[PB-debug] flight recorder OFF (events kept until map change; pb_debug_dump still works)")
	end
end

cvars.AddChangeCallback("pb_debug_record", function() Dbg.Apply() end, "PB_Debug")
cvars.AddChangeCallback("pb_debug_draw", function() Dbg.Apply() end, "PB_Debug")
-- data/pb_bases/debug/autostart.txt turns recording on from boot (dedicated servers, dev/tools/debugrun.py test runs).
timer.Simple(0, function()
	if file.Exists(DIR .. "/autostart.txt", "DATA") and not CVRecord:GetBool() then RunConsoleCommand("pb_debug_record", "1") end
	Dbg.Apply()
end)
hook.Add("ShutDown", "PB_Debug", function() if Dbg.On then Safe(Dbg.Dump, "shutdown", nil, true) end end)
