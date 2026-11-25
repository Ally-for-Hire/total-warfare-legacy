-- PB developer debug commands (dev only; lua/pb/dev is never shipped): per-task garbage (pb_debug_alloc), PB's retained
-- memory (pb_debug_mem) and the repeatable mobility course (pb_debug_course). Same rules as sv_debug_cmd.lua: server
-- console or superadmins, arguments validated, rate-limited, never throws.
local D, Dbg = PB.DebugLog, PB.Debug
local Safe = Dbg.Safe
local fmt = string.format
local Command, Reply, FindBase = Dbg.Command, Dbg.Reply, Dbg.FindBase

-- Garbage per PB task (on demand): every scheduler task, the unit pump and the paste step are wrapped for N seconds
-- with a heap count before and after each call, then restored. Bytes counted include what a call frees by GC steps it
-- triggers only when the heap shrinks; those negative calls are left out, so the totals are what PB allocated.
Command("pb_debug_alloc", "[seconds]", function(ply, args)
	local secs = math.Clamp(tonumber(args[1]) or 20, 2, 120)
	local sched, acc, restore = PB.Sched, {}, {}
	local function Wrap(name, get, set)
		local orig = get()
		if type(orig) ~= "function" then return end
		local stat = { N = 0, KB = 0 }
		acc[name] = stat
		set(function(...)
			local k0 = collectgarbage("count")
			local r1, r2, r3 = orig(...) -- results passed on: wrapped methods (AIO, Slow) return values their callers use
			local delta = collectgarbage("count") - k0
			stat.N = stat.N + 1
			if delta > 0 then stat.KB = stat.KB + delta end
			return r1, r2, r3
		end)
		restore[#restore + 1] = function() set(orig) end
	end
	for name, task in pairs(sched.Tasks) do Wrap("task " .. name, function() return task.Fn end, function(f) task.Fn = f end) end
	Wrap("unit pump", function() return sched.UnitPump end, function(f) sched.UnitPump = f end)
	-- Vehicle methods (inclusive; shown alongside the pump that calls them).
	local meta = PB.Units and PB.Units.Meta
	if meta then
		for _, methodName in ipairs({ "Fast", "Slow", "DriveStep", "Drive", "Sense", "UpdateFire", "ComputeAim", "ReadPose", "Classify", "AIO" }) do
			Wrap("unit:" .. methodName, function() return meta[methodName] end, function(f) meta[methodName] = f end)
		end
	end
	Reply(ply, fmt("[PB-debug] counting PB garbage for %d s", secs))
	timer.Simple(secs, function()
		for _, undo in ipairs(restore) do undo() end
		local rows = {}
		for name, stat in pairs(acc) do if stat.KB > 0 then rows[#rows + 1] = { name, stat.KB / secs, stat.N } end end
		table.sort(rows, function(x, y) return x[2] > y[2] end)
		local total = 0
		for _, row in ipairs(rows) do total = total + row[2] end
		Reply(ply, fmt("[PB-debug] PB garbage %.0f KB/s over %d s:", total, secs))
		for i = 1, math.min(12, #rows) do Reply(ply, fmt("  %-28s %8.1f KB/s  (%d calls, %.2f KB/call)", rows[i][1], rows[i][2], rows[i][3], rows[i][2] * secs / math.max(rows[i][3], 1))) end
	end)
end)

--- PB's retained memory, estimated by one walk of everything reachable from the PB table (tables and strings; not
--- functions, upvalues, userdata or metatables): the 15 largest second-level subtables, and keys that are dead entities
--- (a table keyed by removed entities is the usual leak). Bounded at 3 million nodes; a debug command, not for per-tick use.
function Dbg.MemWalk(root, limit)
	local seen, sizes, dead, nodes, deadBy = {}, {}, 0, 0, {}
	local function Walk(start)
		local stack, top, bytes = { start }, 1, 0
		while top > 0 and nodes < limit do
			local node = stack[top]
			stack[top] = nil
			top = top - 1
			bytes = bytes + 40
			for k, v in pairs(node) do
				if nodes >= limit then break end
				nodes = nodes + 1
				bytes = bytes + 32
				if type(k) == "string" and not seen[k] then seen[k] = true bytes = bytes + 24 + #k end
				if type(v) == "string" and not seen[v] then seen[v] = true bytes = bytes + 24 + #v end
				if type(k) == "Entity" and not IsValid(k) then dead = dead + 1 end
				if type(k) == "table" and not seen[k] then seen[k] = true top = top + 1 stack[top] = k end
				if type(v) == "table" and not seen[v] then seen[v] = true top = top + 1 stack[top] = v end
			end
		end
		return bytes
	end
	seen[root] = true
	for k1, v1 in pairs(root) do
		local deadBefore = dead
		if type(v1) == "table" and not seen[v1] then
			seen[v1] = true
			for k2, v2 in pairs(v1) do
				if type(v2) == "table" and not seen[v2] then
					seen[v2] = true
					local deadBeforeSub = dead
					sizes[#sizes + 1] = { tostring(k1) .. "." .. tostring(k2), Walk(v2) }
					if dead > deadBeforeSub then deadBy[tostring(k1) .. "." .. tostring(k2)] = dead - deadBeforeSub end
				end
			end
			sizes[#sizes + 1] = { tostring(k1), Walk(v1) }
		end
		if dead > deadBefore then deadBy[tostring(k1)] = dead - deadBefore end
	end
	table.sort(sizes, function(a, b) return a[2] > b[2] end)
	local total = 0
	for _, entry in ipairs(sizes) do total = total + entry[2] end
	return sizes, total, dead, nodes, deadBy
end

Command("pb_debug_mem", "", function(ply)
	local t0 = SysTime()
	local sizes, total, dead, nodes, deadBy = Dbg.MemWalk(PB, 3000000)
	Reply(ply, fmt("[PB-debug] PB holds about %.0f KB (%d nodes walked in %.0f ms, %d dead-entity keys); Lua heap %.0f KB",
		total / 1024, nodes, (SysTime() - t0) * 1000, dead, collectgarbage("count")))
	for i = 1, math.min(15, #sizes) do Reply(ply, fmt("  %-40s %8.0f KB", sizes[i][1], sizes[i][2] / 1024)) end
	for k, n in pairs(deadBy) do Reply(ply, fmt("  dead-entity keys under PB.%s: %d", k, n)) end
	Reply(ply, "  (a table reachable along several paths is counted once, under the first path walked)")
end)

-- Mobility course ---------------------------------------------------------------------------------------------------
-- A repeatable drive test: N copies of one dupe from a paused base to one zone, each scored (arrival time, stalls, water
-- escapes, recycled or killed), summarised and written to data/pb_live/course.json. Same dupe, base and goal every run,
-- so two runs differ by the code (and the learned route and choke memory, which the report lists), not by the vehicle
-- mix a war buys. The base is paused for the run (no purchases or reassignments) and restored after.
local COURSE_TIMEOUT = 600
hook.Add("PB_UnitRecycled", "PB_DebugCourse", function(unit) unit.CourseRecycled = true end)
-- The course order is given when the vehicle is ready (activated, drive self-test started), as the commander does: an
-- order set at creation was lost, and a paused base never re-orders (live: test tanks waited for a route forever).
hook.Add("PB_UnitReady", "PB_DebugCourse", function(unit)
	local course = Dbg.Course
	if not course then return end
	for _, run in ipairs(course.Runs) do
		if run.U == unit and not run.Ordered then
			run.Ordered, run.T0 = true, CurTime()
			unit:SetOrder({ Type = "capture", Zone = course.Zone, Pos = course.Zone:GetPos() })
		end
	end
end)

--- One scoring pass over a course (also the test seam): marks each entry arrived, recycled, killed or timed out; true
--- once every queued vehicle is accounted for.
function Dbg.CourseStep(course, now)
	local open = course.N - course.Failed - #course.Runs
	for _, run in ipairs(course.Runs) do
		local unit = run.U
		if not run.Result then
			run.Stalls, run.Water = unit.StuckTotal or 0, unit.WaterEsc or 0
			if unit.Alive and unit.Arrived and run.Ordered then run.Result, run.T = "arrived", now - run.T0
			elseif not unit.Alive then run.Result, run.T = unit.CourseRecycled and "recycled" or "killed", now - run.T0
			elseif now - run.T0 > COURSE_TIMEOUT then run.Result, run.T = "timeout", now - run.T0 end
		end
		if not run.Result then open = open + 1 end
	end
	return open <= 0 or now - course.Start > COURSE_TIMEOUT + 300
end

--- The summary of a finished (or stopped) course, as one table.
function Dbg.CourseSummary(course)
	local out = { Dupe = course.Name, Base = course.BaseName, Zone = course.ZoneName, N = course.N, Failed = course.Failed, Arrived = 0, Stalls = 0, Water = 0,
		Recycled = 0, Killed = 0, Timeout = 0, Times = {}, Learned = course.Learned }
	for _, run in ipairs(course.Runs) do
		out.Stalls, out.Water = out.Stalls + (run.Stalls or 0), out.Water + (run.Water or 0)
		if run.Result == "arrived" then out.Arrived = out.Arrived + 1 out.Times[#out.Times + 1] = math.floor(run.T)
		elseif run.Result == "recycled" then out.Recycled = out.Recycled + 1
		elseif run.Result == "killed" then out.Killed = out.Killed + 1
		else out.Timeout = out.Timeout + 1 end
	end
	table.sort(out.Times)
	out.MedianS = out.Times[math.max(1, math.ceil(#out.Times / 2))]
	return out
end

local function CourseEnd(course, why)
	local summary = Dbg.CourseSummary(course)
	summary.Ended = why
	if IsValid(course.Base) then course.Base:SetBaseActive(course.WasActive) end
	Dbg.Course = nil
	file.CreateDir("pb_live")
	file.Write("pb_live/course.json", util.TableToJSON(summary, true))
	MsgN(fmt("[PB-course] %s x%d to %s (%s): arrived %d (median %s summary), stalls %d, water escapes %d, recycled %d, killed %d, timeout %d, spawn failed %d",
		summary.Dupe, summary.N, summary.Zone, why, summary.Arrived, tostring(summary.MedianS or "-"), summary.Stalls, summary.Water, summary.Recycled, summary.Killed, summary.Timeout, summary.Failed))
end

PB.Sched.Every("debug_course", 1, function(now)
	local course = Dbg.Course
	if course and Dbg.CourseStep(course, now) then CourseEnd(course, "done") end
end)

Command("pb_debug_course", "<base> <zone> <count 1-8> <library id|name words>", function(ply, args)
	if Dbg.Course then Reply(ply, "[PB-debug] a course is running; pb_debug_course_stop ends it") return end
	local base, err = FindBase(args[1])
	if not base then Reply(ply, "[PB-debug] " .. err) return end
	local zone
	for _, candidate in ipairs(Safe(PB.Zones.All) or {}) do
		if tostring(Safe(candidate.GetZoneName, candidate)):lower() == tostring(args[2] or ""):lower() then zone = candidate end
	end
	if not zone then Reply(ply, "[PB-debug] no zone named '" .. tostring(args[2]) .. "'") return end
	local count = D.ParseNumber(args[3], 1, 8)
	if not count then Reply(ply, "[PB-debug] count must be 1-8") return end
	count = math.floor(count)
	local want = tostring(table.concat(args, " ", 4)):lower()
	local pick
	for id, entry in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		if want ~= "" and (tostring(id):lower() == want or tostring(entry.Name or ""):lower():find(want, 1, true)) then pick = entry break end
	end
	if not pick then Reply(ply, "[PB-debug] no library entry matches '" .. want .. "'") return end
	if #PB.Vehicles.Queue + count > 8 then Reply(ply, "[PB-debug] paste queue too full for " .. count .. "; wait") return end
	local learned = 0
	for _ in pairs(PB.Units.Route and PB.Units.Route.Stats or {}) do learned = learned + 1 end
	local course = { Base = base, BaseName = tostring(Dbg.BaseName(base)), WasActive = Safe(base.GetBaseActive, base), ZoneName = tostring(args[2]), Name = tostring(pick.Name), Zone = zone,
		N = count, Failed = 0, Runs = {}, Start = CurTime(), Learned = { RouteContexts = learned } }
	Dbg.Course = course
	base:SetBaseActive(false)
	for _ = 1, count do
		PB.Vehicles.Enqueue({ Base = base, Entry = pick, Yaw = base:GetAngles().y,
			OnSpawned = function(items, controllers)
				local unit = PB.Units.Create(base, pick, items, controllers)
				if unit and Dbg.Course == course then course.Runs[#course.Runs + 1] = { U = unit, T0 = CurTime() } end -- ordered when ready
			end,
			OnFail = function() if Dbg.Course == course then course.Failed = course.Failed + 1 end end })
	end
	Reply(ply, fmt("[PB-debug] course: %d x '%s' from '%s' to '%s'; base paused until done (timeout %d s); result in data/pb_live/course.json",
		count, course.Name, course.BaseName, course.ZoneName, COURSE_TIMEOUT))
	return true
end, true)

Command("pb_debug_course_stop", "", function(ply)
	if not Dbg.Course then Reply(ply, "[PB-debug] no course is running") return end
	CourseEnd(Dbg.Course, "stopped")
	return true
end, true)

-- Changes the whole server's time scale, so it is a developer tool and lives here, not in the shipped commands.
Command("pb_debug_timescale", "<0.1-4>", function(ply, args)
	local scale, err = D.ParseNumber(args[1], 0.1, 4)
	if not scale then Reply(ply, "[PB-debug] timescale " .. err) return end
	game.SetTimeScale(scale)
	Reply(ply, fmt("[PB-debug] timescale %.2f (pb_debug_timescale 1 to restore)", scale))
	return true
end, true)
