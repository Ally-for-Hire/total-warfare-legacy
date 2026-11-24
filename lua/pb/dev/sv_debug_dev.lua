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
		local a = { N = 0, KB = 0 }
		acc[name] = a
		set(function(...)
			local k0 = collectgarbage("count")
			local r1, r2, r3 = orig(...) -- results passed on: wrapped methods (AIO, Slow) return values their callers use
			local d = collectgarbage("count") - k0
			a.N = a.N + 1
			if d > 0 then a.KB = a.KB + d end
			return r1, r2, r3
		end)
		restore[#restore + 1] = function() set(orig) end
	end
	for name, task in pairs(sched.Tasks) do Wrap("task " .. name, function() return task.Fn end, function(f) task.Fn = f end) end
	Wrap("unit pump", function() return sched.UnitPump end, function(f) sched.UnitPump = f end)
	-- Vehicle methods (inclusive; shown alongside the pump that calls them).
	local meta = PB.Units and PB.Units.Meta
	if meta then
		for _, m in ipairs({ "Fast", "Slow", "DriveStep", "Drive", "Sense", "UpdateFire", "ComputeAim", "ReadPose", "Classify", "AIO" }) do
			Wrap("unit:" .. m, function() return meta[m] end, function(f) meta[m] = f end)
		end
	end
	Reply(ply, fmt("[PB-debug] counting PB garbage for %d s", secs))
	timer.Simple(secs, function()
		for _, r in ipairs(restore) do r() end
		local l = {}
		for name, a in pairs(acc) do if a.KB > 0 then l[#l + 1] = { name, a.KB / secs, a.N } end end
		table.sort(l, function(x, y) return x[2] > y[2] end)
		local total = 0
		for _, x in ipairs(l) do total = total + x[2] end
		Reply(ply, fmt("[PB-debug] PB garbage %.0f KB/s over %d s:", total, secs))
		for i = 1, math.min(12, #l) do Reply(ply, fmt("  %-28s %8.1f KB/s  (%d calls, %.2f KB/call)", l[i][1], l[i][2], l[i][3], l[i][2] * secs / math.max(l[i][3], 1))) end
	end)
end)

--- PB's retained memory, estimated by one walk of everything reachable from the PB table (tables and strings; not
--- functions, upvalues, userdata or metatables): the 15 largest second-level subtables, and keys that are dead entities
--- (a table keyed by removed entities is the usual leak). Bounded at 3 million nodes; a debug command, not for per-tick use.
function Dbg.MemWalk(root, limit)
	local seen, sizes, dead, nodes, deadBy = {}, {}, 0, 0, {}
	local function Walk(t)
		local stack, top, bytes = { t }, 1, 0
		while top > 0 and nodes < limit do
			local x = stack[top]
			stack[top] = nil
			top = top - 1
			bytes = bytes + 40
			for k, v in pairs(x) do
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
		local d0 = dead
		if type(v1) == "table" and not seen[v1] then
			seen[v1] = true
			for k2, v2 in pairs(v1) do
				if type(v2) == "table" and not seen[v2] then
					seen[v2] = true
					local d2 = dead
					sizes[#sizes + 1] = { tostring(k1) .. "." .. tostring(k2), Walk(v2) }
					if dead > d2 then deadBy[tostring(k1) .. "." .. tostring(k2)] = dead - d2 end
				end
			end
			sizes[#sizes + 1] = { tostring(k1), Walk(v1) }
		end
		if dead > d0 then deadBy[tostring(k1)] = dead - d0 end
	end
	table.sort(sizes, function(a, b) return a[2] > b[2] end)
	local total = 0
	for _, s in ipairs(sizes) do total = total + s[2] end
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
hook.Add("PB_UnitRecycled", "PB_DebugCourse", function(u) u.CourseRecycled = true end)
-- The course order is given when the vehicle is ready (activated, drive self-test started), as the commander does: an
-- order set at creation was lost, and a paused base never re-orders (live: test tanks waited for a route forever).
hook.Add("PB_UnitReady", "PB_DebugCourse", function(u)
	local c = Dbg.Course
	if not c then return end
	for _, r in ipairs(c.Runs) do
		if r.U == u and not r.Ordered then
			r.Ordered, r.T0 = true, CurTime()
			u:SetOrder({ Type = "capture", Zone = c.Zone, Pos = c.Zone:GetPos() })
		end
	end
end)

--- One scoring pass over a course (also the test seam): marks each entry arrived, recycled, killed or timed out; true
--- once every queued vehicle is accounted for.
function Dbg.CourseStep(c, now)
	local open = c.N - c.Failed - #c.Runs
	for _, r in ipairs(c.Runs) do
		local u = r.U
		if not r.Result then
			r.Stalls, r.Water = u.StuckTotal or 0, u.WaterEsc or 0
			if u.Alive and u.Arrived and r.Ordered then r.Result, r.T = "arrived", now - r.T0
			elseif not u.Alive then r.Result, r.T = u.CourseRecycled and "recycled" or "killed", now - r.T0
			elseif now - r.T0 > COURSE_TIMEOUT then r.Result, r.T = "timeout", now - r.T0 end
		end
		if not r.Result then open = open + 1 end
	end
	return open <= 0 or now - c.Start > COURSE_TIMEOUT + 300
end

--- The summary of a finished (or stopped) course, as one table.
function Dbg.CourseSummary(c)
	local out = { Dupe = c.Name, Base = c.BaseName, Zone = c.ZoneName, N = c.N, Failed = c.Failed, Arrived = 0, Stalls = 0, Water = 0,
		Recycled = 0, Killed = 0, Timeout = 0, Times = {}, Learned = c.Learned }
	for _, r in ipairs(c.Runs) do
		out.Stalls, out.Water = out.Stalls + (r.Stalls or 0), out.Water + (r.Water or 0)
		if r.Result == "arrived" then out.Arrived = out.Arrived + 1 out.Times[#out.Times + 1] = math.floor(r.T)
		elseif r.Result == "recycled" then out.Recycled = out.Recycled + 1
		elseif r.Result == "killed" then out.Killed = out.Killed + 1
		else out.Timeout = out.Timeout + 1 end
	end
	table.sort(out.Times)
	out.MedianS = out.Times[math.max(1, math.ceil(#out.Times / 2))]
	return out
end

local function CourseEnd(c, why)
	local s = Dbg.CourseSummary(c)
	s.Ended = why
	if IsValid(c.Base) then c.Base:SetBaseActive(c.WasActive) end
	Dbg.Course = nil
	file.CreateDir("pb_live")
	file.Write("pb_live/course.json", util.TableToJSON(s, true))
	MsgN(fmt("[PB-course] %s x%d to %s (%s): arrived %d (median %s s), stalls %d, water escapes %d, recycled %d, killed %d, timeout %d, spawn failed %d",
		s.Dupe, s.N, s.Zone, why, s.Arrived, tostring(s.MedianS or "-"), s.Stalls, s.Water, s.Recycled, s.Killed, s.Timeout, s.Failed))
end

PB.Sched.Every("debug_course", 1, function(now)
	local c = Dbg.Course
	if c and Dbg.CourseStep(c, now) then CourseEnd(c, "done") end
end)

Command("pb_debug_course", "<base> <zone> <count 1-8> <library id|name words>", function(ply, args)
	if Dbg.Course then Reply(ply, "[PB-debug] a course is running; pb_debug_course_stop ends it") return end
	local b, err = FindBase(args[1])
	if not b then Reply(ply, "[PB-debug] " .. err) return end
	local zone
	for _, z in ipairs(Safe(PB.Zones.All) or {}) do
		if tostring(Safe(z.GetZoneName, z)):lower() == tostring(args[2] or ""):lower() then zone = z end
	end
	if not zone then Reply(ply, "[PB-debug] no zone named '" .. tostring(args[2]) .. "'") return end
	local n = D.ParseNumber(args[3], 1, 8)
	if not n then Reply(ply, "[PB-debug] count must be 1-8") return end
	n = math.floor(n)
	local want = tostring(table.concat(args, " ", 4)):lower()
	local pick
	for id, e in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		if want ~= "" and (tostring(id):lower() == want or tostring(e.Name or ""):lower():find(want, 1, true)) then pick = e break end
	end
	if not pick then Reply(ply, "[PB-debug] no library entry matches '" .. want .. "'") return end
	if #PB.Vehicles.Queue + n > 8 then Reply(ply, "[PB-debug] paste queue too full for " .. n .. "; wait") return end
	local learned = 0
	for _ in pairs(PB.Units.Route and PB.Units.Route.Stats or {}) do learned = learned + 1 end
	local c = { Base = b, BaseName = tostring(Dbg.BaseName(b)), WasActive = Safe(b.GetBaseActive, b), ZoneName = tostring(args[2]), Name = tostring(pick.Name), Zone = zone,
		N = n, Failed = 0, Runs = {}, Start = CurTime(), Learned = { RouteContexts = learned } }
	Dbg.Course = c
	b:SetBaseActive(false)
	for _ = 1, n do
		PB.Vehicles.Enqueue({ Base = b, Entry = pick, Yaw = b:GetAngles().y,
			OnSpawned = function(items, controllers)
				local u = PB.Units.Create(b, pick, items, controllers)
				if u and Dbg.Course == c then c.Runs[#c.Runs + 1] = { U = u, T0 = CurTime() } end -- ordered when ready
			end,
			OnFail = function() if Dbg.Course == c then c.Failed = c.Failed + 1 end end })
	end
	Reply(ply, fmt("[PB-debug] course: %d x '%s' from '%s' to '%s'; base paused until done (timeout %d s); result in data/pb_live/course.json",
		n, c.Name, c.BaseName, c.ZoneName, COURSE_TIMEOUT))
	return true
end, true)

Command("pb_debug_course_stop", "", function(ply)
	if not Dbg.Course then Reply(ply, "[PB-debug] no course is running") return end
	CourseEnd(Dbg.Course, "stopped")
	return true
end, true)

-- Changes the whole server's time scale, so it is a developer tool and lives here, not in the shipped commands.
Command("pb_debug_timescale", "<0.1-4>", function(ply, args)
	local s, err = D.ParseNumber(args[1], 0.1, 4)
	if not s then Reply(ply, "[PB-debug] timescale " .. err) return end
	game.SetTimeScale(s)
	Reply(ply, fmt("[PB-debug] timescale %.2f (pb_debug_timescale 1 to restore)", s))
	return true
end, true)
