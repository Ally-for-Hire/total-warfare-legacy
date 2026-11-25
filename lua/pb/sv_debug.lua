-- PB flight recorder (server). Off by default and near-free when off: the observer hooks return on one boolean and
-- the poller / invariant / autosave tasks are not registered at all. On with pb_debug_record 1 (pb_debug_draw only draws).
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

local CVRecord = PB.CV.DebugRecord

local function Safe(fn, ...)
	local ok, first, second = pcall(fn, ...)
	if ok then return first, second end
end
Dbg.Safe = Safe

function Dbg.BaseName(base)
	if type(base) == "string" then return base end
	return IsValid(base) and Safe(base.GetFactionName, base) or nil
end

--- Kind (D.Kinds), U unit table|nil, Base entity|name|nil (defaults to U.Base), Msg text, Data small table|nil.
function Dbg.Log(kind, u, base, message, data)
	if not Dbg.On then return end
	Dbg.Ring:Push(CurTime(), kind, u and u.Id, Dbg.BaseName(base or (u and u.Base)), message, data)
	Dbg.Stats.Events = Dbg.Stats.Events + 1
end
local Log = Dbg.Log

local function XY(pos) return pos and { math.floor(pos.x), math.floor(pos.y), math.floor(pos.z) } end
Dbg.XY = XY

-- Dumps --------------------------------------------------------------------------------------------------------------

local Serial = 0

local function Snapshot(reason, unitId)
	local meta = { map = game.GetMap(), reason = reason, time = os.date("%Y-%m-%d %H:%M:%S"), curtime = CurTime(), t0 = Dbg.T0 or 0,
		version = PB.Version, events_total = Dbg.Ring.Seq, ring = Dbg.Ring.Size, unit = unitId }
	local zones, bases = {}, {}
	for _, zone in ipairs(Safe(PB.Zones.All) or {}) do
		local owner = Safe(zone.GetOwnerBase, zone)
		zones[#zones + 1] = { name = Safe(zone.GetZoneName, zone), pos = XY(zone:GetPos()), r = Safe(zone.GetRadius, zone), owner = Dbg.BaseName(owner) }
	end
	for _, base in ipairs(Safe(PB.ActiveBases) or {}) do
		local color = Safe(base.GetFactionColor, base)
		bases[#bases + 1] = { name = Dbg.BaseName(base), pos = XY(base:GetPos()), col = color and { math.floor(color.x * 255), math.floor(color.y * 255), math.floor(color.z * 255) }, points = Safe(base.GetPoints, base),
			stats = base.PBState and base.PBState.Stats, last_error = base.PBState and base.PBState.LastError }
	end
	local tracks = {}
	for id, track in pairs(Dbg.Tracks) do
		if not unitId or id == unitId then tracks[tostring(id)] = { base = track.Base, role = track.Role, name = track.Name, dead = track.Dead, pts = track.Pts } end
	end
	return { meta = meta, zones = zones, bases = bases, tracks = tracks, perf = Dbg.Perf(),
		adapt = PB.Commander and PB.Commander.Buy and Safe(PB.Commander.Buy.Export, PB.Commander.Buy) }
end

local function Write(name, payload, yield)
	local rows = {}
	local filter = payload.filter
	payload.filter = nil
	local count = 0
	Dbg.Ring:Each(function(ringEntry)
		if not filter or ringEntry.U == filter then
			count = count + 1
			rows[count] = D.EventRow(ringEntry)
			if yield and count % 256 == 0 then yield() end
		end
	end)
	if filter then for i = 1, #rows - UNIT_EVENTS do table.remove(rows, 1) end end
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

local function Track(unit)
	local track = Dbg.Tracks[unit.Id]
	if not track then
		track = { Base = Dbg.BaseName(unit.Base), Role = unit.Role, Name = unit.Entry and unit.Entry.Name, Pts = {} }
		Dbg.Tracks[unit.Id] = track
	end
	return track
end

local function AddPoint(unit, now)
	local pos = unit.Pos
	if not pos then return end
	local pts = Track(unit).Pts
	local count = #pts
	pts[count + 1], pts[count + 2], pts[count + 3] = math.floor(pos.x), math.floor(pos.y), math.floor((now - (Dbg.T0 or 0)) * 10) / 10
	if count + 3 >= TRACK_CAP * 3 then -- decimate: keep every other point, so long lives stay bounded but complete
		local out = {}
		for i = 1, #pts, 6 do out[#out + 1], out[#out + 2], out[#out + 3] = pts[i], pts[i + 1], pts[i + 2] end
		Dbg.Tracks[unit.Id].Pts = out
	end
end

local function PruneTracks()
	local dead = {}
	for id, track in pairs(Dbg.Tracks) do if track.Dead then dead[#dead + 1] = id end end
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

hook.Add("PB_UnitReady", "PB_Debug", function(unit)
	if not Dbg.On or not unit then return end
	local name = unit.Entry and unit.Entry.Name or "?"
	local pos = XY(unit.Pos)
	Log("spawn", unit, nil, string.format("%s %s ready at %s", tostring(unit.Role), name, pos and table.concat(pos, " ") or "?"), { pos = pos, price = unit.Price })
	local buy = PB.Commander and PB.Commander.Buy
	if unit.BuyCtx and buy and buy.Stats then
		local weights = {}
		for key, entry in pairs(buy.Stats[unit.BuyCtx] or {}) do weights[tostring(key)] = { entry.Win and math.floor(entry.Win * 100) / 100, entry.Lose and math.floor(entry.Lose * 100) / 100 } end
		local est = Safe(buy.Estimate, buy, unit.BuyCtx, unit.Entry and unit.Entry.ID, 0.5)
		Log("purchase", unit, nil, string.format("bought %s for %s (%s, adapt estimate %.2f)", name, tostring(unit.Price), unit.BuyCtx, est or -1), { ctx = unit.BuyCtx, est = est, weights = weights })
	end
	Track(unit)
end)

hook.Add("PB_UnitDied", "PB_Debug", function(unit, killer)
	if not Dbg.On or not unit then return end
	local cause = DeathCause(unit)
	Log("death", unit, nil, string.format("died after %.0f s: %s%s", CurTime() - (unit.Spawned or CurTime()), cause, killer and (" (killer unit " .. tostring(killer.Id) .. ")") or ""),
		{ pos = XY(unit.Pos), killer = killer and killer.Id, health = unit.Health, engine_dmg = unit.EngineDmg, kills = unit.Kills })
	Track(unit).Dead = true
	PruneTracks()
	if Dbg.Stats.DeathDumps < MAX_DEATH_DUMPS then
		Dbg.Stats.DeathDumps = Dbg.Stats.DeathDumps + 1
		Dbg.Dump("death", unit.Id)
	end
end)

hook.Add("PB_UnitRecycled", "PB_Debug", function(unit)
	if not Dbg.On or not unit then return end
	if unit.Stalled then Log("stall", unit, nil, "liveness watchdog: wanted to move but went nowhere; recycling", { pos = XY(unit.Pos) }) end
	Log("recycle", unit, nil, string.format("recycled at %.0f%% health (%s)", (unit.Health or 0) * 100, unit.Stalled and "stalled" or (unit.Order and unit.Order.Type or "no order")), { pos = XY(unit.Pos) })
	Track(unit).Dead = true
end)

hook.Add("PB_ZoneCaptured", "PB_Debug", function(zone, base)
	if Dbg.On then Log("capture", nil, base, "captured " .. tostring(IsValid(zone) and Safe(zone.GetZoneName, zone)), { pos = IsValid(zone) and XY(zone:GetPos()) }) end
end)
hook.Add("PB_ZoneLost", "PB_Debug", function(zone, owner)
	if Dbg.On then Log("lost", nil, owner, "lost " .. tostring(IsValid(zone) and Safe(zone.GetZoneName, zone)), { pos = IsValid(zone) and XY(zone:GetPos()) }) end
end)
hook.Add("PB_SquadSpawned", "PB_Debug", function(squad)
	if Dbg.On and squad then Log("squad", nil, squad.Base, string.format("squad %s (%s) spawned, %d men", tostring(squad.Id), tostring(squad.Kind), squad.Members and #squad.Members or 0)) end
end)
hook.Add("PB_SquadWiped", "PB_Debug", function(squad)
	if Dbg.On and squad then Log("squad", nil, squad.Base, "squad " .. tostring(squad.Id) .. " wiped") end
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

local function OrderText(order)
	if not order then return "none" end
	local zoneName = IsValid(order.Zone) and Safe(order.Zone.GetZoneName, order.Zone)
	return tostring(order.Type) .. (zoneName and (" " .. zoneName) or "")
end

local function PathLen(path)
	local len = 0
	for i = 2, #path do len = len + path[i]:Distance(path[i - 1]) end
	return len
end

local function TargetText(target)
	if not target then return "none" end
	if target.Unit then return "unit " .. tostring(target.Unit.Id) end
	if IsValid(target.Ply) then return "player " .. target.Ply:Nick() end
	if IsValid(target.Npc) then return "npc " .. target.Npc:GetClass() end
	if target.Con then return "contraption" end
	return "?"
end

local function PollUnit(unit, now, sample)
	local watch = Dbg.Watch[unit]
	if not watch then watch = {} Dbg.Watch[unit] = watch end
	local order = unit.Order
	if order ~= watch.Order or (order and order.Type ~= watch.OType) then
		watch.Order, watch.OType = order, order and order.Type
		Log("order", unit, nil, "order -> " .. OrderText(order) .. (order and order.Pos and unit.Pos and string.format(" (%.0f u away)", order.Pos:Distance(unit.Pos)) or ""), order and { goal = XY(order.Pos) })
	end
	if unit.Path ~= watch.Path and unit.Path then
		watch.Path = unit.Path
		local waypoints = #unit.Path
		Log("path", unit, nil, waypoints <= 1 and "no graph route: driving straight at the goal" or string.format("route: %d waypoints, %.0f u", waypoints, PathLen(unit.Path)))
	end
	if unit.Target ~= watch.Target then
		watch.Target = unit.Target
		if unit.Target then Log("target", unit, nil, "target -> " .. TargetText(unit.Target)) end
	end
	local stuckCount = unit.StuckCount or 0
	if stuckCount > (watch.Stuck or 0) then Log("stall", unit, nil, string.format("stuck (attempt %d), recovering", stuckCount), { pos = XY(unit.Pos) }) end
	watch.Stuck = stuckCount
	if sample then AddPoint(unit, now) end
end

local function PlanText(base, items)
	local count, keys = {}, {}
	for _, unit in ipairs(items) do
		if unit.Alive and unit.Base == base then
			local key = OrderText(unit.Order)
			if not count[key] then count[key] = 0 keys[#keys + 1] = key end
			count[key] = count[key] + 1
		end
	end
	table.sort(keys)
	for i, key in ipairs(keys) do keys[i] = key .. " x" .. count[key] end
	return table.concat(keys, ", ")
end

local function Poll(now)
	local t0 = SysTime()
	local items = PB.Units and PB.Units.List or {}
	local sample = now >= NextTrack
	if sample then NextTrack = now + 2 end
	for _ = 1, #items do
		if Cursor > #items then Cursor = 1 end
		local unit = items[Cursor]
		Cursor = Cursor + 1
		if unit and unit.Activated then PollUnit(unit, now, sample) end
		if not PB.Sched.HasBudget() then break end
	end
	if now >= NextPlan then
		NextPlan = now + 2
		for _, base in ipairs(Safe(PB.ActiveBases) or {}) do
			local sig = PlanText(base, items)
			if sig ~= PlanSig[base] then
				PlanSig[base] = sig
				Log("plan", nil, base, "plan: " .. (sig == "" and "no units" or sig))
			end
			local state = base.PBState
			if state and state.LastError ~= nil and state.LastError ~= (Dbg.Watch[base] or {}).Err then Log("spawn", nil, base, "spawn failed: " .. tostring(state.LastError)) end
			Dbg.Watch[base] = { Err = state and state.LastError }
		end
	end
	Dbg.Stats.CostMs = Dbg.Stats.CostMs + ((SysTime() - t0) * 1000 - Dbg.Stats.CostMs) * 0.05
end

-- Invariants (every 5 s in debug mode): plain snapshot -> D.CheckInvariants -> event + one console line ----------------

local Reported = {}

local function Count(tbl) local total = 0 for _ in pairs(tbl or {}) do total = total + 1 if total > 100000 then break end end return total end

function Dbg.BuildCtx(now)
	local ctx = { Now = now, Units = {}, Bases = {}, SlowTasks = {}, Sizes = {} }
	for _, unit in ipairs(PB.Units and PB.Units.List or {}) do
		local valid = 0
		for _, ent in ipairs(unit.Ents or {}) do if IsValid(ent) then valid = valid + 1 end end
		ctx.Units[#ctx.Units + 1] = { Id = unit.Id, Alive = unit.Alive and unit.Activated, Ents = unit.Ents and #unit.Ents or 0, ValidEnts = valid,
			Order = unit.Order and unit.Order.Type, HasPath = unit.Path ~= nil and not unit.PathPending, PathPending = unit.PathPending }
	end
	for _, base in ipairs(Safe(PB.ActiveBases) or {}) do ctx.Bases[#ctx.Bases + 1] = { Name = Dbg.BaseName(base), Points = Safe(base.GetPoints, base) } end
	local live, orphans = {}, 0
	for _, squad in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do live[squad] = true end
	for _, ent in ipairs(ents.FindByClass("npc_*")) do
		if ent.PB_Squad ~= nil and not live[ent.PB_Squad] then orphans = orphans + 1 end
	end
	ctx.Orphans = orphans
	for _, slow in ipairs(PB.Sched.Stats.Slow or {}) do
		if now - (slow.At or 0) < 60 then
			local name = (slow.JobMs or 0) > (slow.TaskMs or 0) and ("job " .. tostring(slow.Job)) or ("task " .. tostring(slow.Task))
			if (slow.UnitsMs or 0) > math.max(slow.JobMs or 0, slow.TaskMs or 0) then name = "unit pump" end
			ctx.SlowTasks[name] = (ctx.SlowTasks[name] or 0) + 1
		end
	end
	local nav, vehicles, infantry = PB.Nav or {}, PB.Vehicles or {}, PB.Infantry or {}
	local sizes = ctx.Sizes
	sizes["PB.Units.List"] = PB.Units and #PB.Units.List or 0
	sizes["PB.Nav.Queue"] = nav.Queue and #nav.Queue or 0
	sizes["PB.Sched.Jobs"] = #PB.Sched.Jobs
	sizes["PB.Sched.Tasks"] = Count(PB.Sched.Tasks)
	sizes["PB.Vehicles.Queue"] = vehicles.Queue and #vehicles.Queue or 0
	sizes["PB.Infantry.Squads"] = infantry.Squads and #infantry.Squads or 0
	sizes["PB.Infantry.Missiles"] = infantry.Missiles and #infantry.Missiles or 0
	sizes["PB.Debug.Tracks"] = Count(Dbg.Tracks)
	return ctx
end

local function CheckInvariants(now)
	local t0 = SysTime()
	local ctx = Safe(Dbg.BuildCtx, now)
	if not ctx then return end
	for _, finding in ipairs(D.CheckInvariants(ctx, Dbg.State)) do
		if now - (Reported[finding.Key] or -1e9) > 60 then
			Reported[finding.Key] = now
			Dbg.Stats.Findings = Dbg.Stats.Findings + 1
			Log("invariant", finding.Unit and { Id = finding.Unit } or nil, nil, finding.Msg .. " -- suspected: " .. finding.Cause)
			MsgN("[PB-debug] INVARIANT " .. finding.Msg .. " -- suspected cause: " .. finding.Cause)
		end
	end
	Dbg.Stats.CheckMs = (SysTime() - t0) * 1000
end

-- Perf snapshot (also used by pb_debug_perf) ----------------------------------------------------------------------------

function Dbg.Perf()
	local stats = PB.Sched.Stats
	local tasks = {}
	for name, task in pairs(PB.Sched.Tasks) do tasks[#tasks + 1] = name .. "@" .. tostring(task.Interval) end
	table.sort(tasks)
	local jobs = {}
	for _, job in ipairs(PB.Sched.Jobs) do jobs[#jobs + 1] = job.Name end
	return { avg_ms = stats.AvgMs, peak_ms = stats.PeakMs, p50 = PB.Sched.Percentile(0.5), p99 = PB.Sched.Percentile(0.99), ticks = stats.Ticks,
		budget_ms = PB.CV.BudgetMs:GetFloat(), tasks = tasks, jobs = jobs, slow = stats.Slow, paste = PB.Vehicles and PB.Vehicles.PasteStats,
		recorder_ms = Dbg.Stats.CostMs, invariant_ms = Dbg.Stats.CheckMs, lua_kb = math.floor(collectgarbage("count")) }
end

-- On / off --------------------------------------------------------------------------------------------------------------

function Dbg.Apply()
	local on = CVRecord:GetBool()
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
-- data/pb_bases/debug/autostart.txt turns recording on from boot (dedicated servers, dev/tools/debugrun.py test runs).
timer.Simple(0, function()
	if file.Exists(DIR .. "/autostart.txt", "DATA") and not CVRecord:GetBool() then RunConsoleCommand("pb_debug_record", "1") end
	Dbg.Apply()
end)
hook.Add("ShutDown", "PB_Debug", function() if Dbg.On then Safe(Dbg.Dump, "shutdown", nil, true) end end)
