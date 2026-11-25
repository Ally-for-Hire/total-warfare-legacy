-- Time-budgeted cooperative scheduler.
-- Everything PB does per tick goes through here so total cost stays under pb_budget_ms:
--   * periodic tasks (fixed interval, cheap bookkeeping)
--   * coroutine jobs (long work like nav graph builds) that yield when the budget runs out
--   * a round-robin unit queue drained by sv_unit.lua via PB.Sched.HasBudget()

local SysTime = SysTime
local CurTime = CurTime

PB.Sched = PB.Sched or {}
local Sched = PB.Sched

Sched.Tasks = Sched.Tasks or {}   -- name -> { Interval, Next, Fn }
Sched.Jobs  = Sched.Jobs or {}    -- ordered list of { Name, Co }
Sched.Stats = Sched.Stats or { AvgMs = 0, PeakMs = 0, Ticks = 0 }

local TickStart, TickBudget = 0, 0.002
local SLOW_MS = 30 -- a tick over this is recorded with a breakdown of what ran (Stats.Slow, last 20)

-- Task breaker (failure ladder, first rung: degrade one feature). A task that errors TRIP_ERRS times within TRIP_WINDOW
-- s is switched off for a backoff (TRIP_FIRST s, doubling to TRIP_MAX) and retried by itself; one log line per trip,
-- not a stack per run; the PB Menu problem list names it while it is off (Sched.Tripped).
local TRIP_ERRS, TRIP_WINDOW, TRIP_FIRST, TRIP_MAX = 5, 60, 30, 600
function Sched.TaskFailed(name, task, err, now)
	if now - (task.ErrSince or -math.huge) > TRIP_WINDOW then task.ErrSince, task.Errs = now, 0 end
	task.Errs = (task.Errs or 0) + 1
	task.LastErr = tostring(err)
	if task.Errs < TRIP_ERRS then
		ErrorNoHaltWithStack("[PB] task " .. name .. ": " .. task.LastErr .. "\n")
		return
	end
	task.Backoff = math.min((task.Backoff or TRIP_FIRST / 2) * 2, TRIP_MAX)
	task.OffUntil, task.Errs, task.ErrSince = now + task.Backoff, 0, nil
	Sched.Trips = (Sched.Trips or 0) + 1
	ErrorNoHalt(string.format("[PB] task %s failed %d times in %d s; off for %d s, then retried (last error: %s)\n",
		name, TRIP_ERRS, TRIP_WINDOW, task.Backoff, task.LastErr))
end

--- Tasks switched off by the breaker right now: { { Name, Left, Err } }.
function Sched.Tripped(now)
	local out = {}
	for name, task in pairs(Sched.Tasks) do
		if task.OffUntil and now < task.OffUntil then out[#out + 1] = { Name = name, Left = task.OffUntil - now, Err = task.LastErr } end
	end
	return out
end

function Sched.HasBudget()
	return SysTime() - TickStart < TickBudget
end

--- This tick's budget in seconds (pb_budget_ms, scaled by the load governor).
function Sched.Budget() return TickBudget end

--- Registers (or replaces) a periodic task. Interval in seconds.
function Sched.Every(name, interval, fn)
	Sched.Tasks[name] = { Interval = interval, Next = CurTime() + math.Rand(0, interval), Fn = fn }
end

--- Starts a coroutine job. Inside it, call PB.Sched.Yield() often; it only yields when over budget.
function Sched.Job(name, fn)
	for i = #Sched.Jobs, 1, -1 do
		if Sched.Jobs[i].Name == name then table.remove(Sched.Jobs, i) end
	end
	Sched.Jobs[#Sched.Jobs + 1] = { Name = name, Co = coroutine.create(fn) }
end

function Sched.JobRunning(name)
	for _, job in ipairs(Sched.Jobs) do
		if job.Name == name then return true end
	end
	return false
end

function Sched.Yield()
	if coroutine.running() and not Sched.HasBudget() then coroutine.yield() end
end

-- Named spans: measure a block inside a tick; a slow tick's record lists every span that ran in it.
local Spans = {}

--- Starts a span; call the returned function to end it. Use around coarse blocks (once per second or rarer).
function Sched.Span(name)
	local t0 = SysTime()
	return function() Spans[name] = (Spans[name] or 0) + (SysTime() - t0) * 1000 end
end

-- Idle GC: LuaJIT collects in steps paid by whoever allocates, so a busy tick (a paste) can pay 20-25 MB of sweep at
-- once (dev/docs/PARALLELISM.md 6). PB spends the budget it did not use, capped at GcMs, on small steps so a cycle finishes
-- in quiet ticks. It helps only once the heap has grown GcPause times past the lowest heap seen since the last cycle
-- (the collector's default pause): starting cycles earlier would add atomic phases, which
-- LuaJIT cannot split (30-100 ms each at this heap size, run perf3-b). A cycle the collector finishes by itself drops
-- the heap, which lowers the floor and stops PB helping. GC parameters are left as found; GcMs = 0 turns it off.
-- Default OFF: A/B soak (2x2 runs, 10 min flatgrass war) had fewer >100 ms seconds without it (40-57 vs 71-75) and
-- lower PB cost (0.78-0.88 vs 1.05-1.12 ms/tick); with it the worst single tick was lower (148 vs 260-335 ms).
Sched.GcMs, Sched.GcPause = 0, 2 -- 2: LuaJIT's default pause (200 %); PB reads and sets no collector parameter
local GcLow = math.huge

local function GcIdle(stats)
	local left = math.min(TickBudget - (SysTime() - TickStart), Sched.GcMs / 1000)
	if left <= 0 then return end
	local kb = collectgarbage("count")
	if kb < GcLow then GcLow = kb end
	if kb < GcLow * Sched.GcPause then return end
	local gcStart = SysTime()
	local stop = gcStart + left
	repeat
		local stepStart, heapBefore = SysTime(), collectgarbage("count")
		local finished = collectgarbage("step", 0) -- true: this step finished a cycle
		local stepMs = (SysTime() - stepStart) * 1000
		if stepMs > 5 then -- one step that long is unsplittable; the heap change says which phase (none: mark/atomic)
			stats.GcLong, stats.GcLongMaxMs = (stats.GcLong or 0) + 1, math.max(stats.GcLongMaxMs or 0, stepMs)
			local longSamples = stats.GcLongLast or {}
			stats.GcLongLast = longSamples
			longSamples[(stats.GcLong - 1) % 8 + 1] = { Ms = math.floor(stepMs), FreedKb = math.floor(heapBefore - collectgarbage("count")) }
		end
		if finished then
			GcLow = collectgarbage("count")
			stats.GcCycles = (stats.GcCycles or 0) + 1
			break
		end
	until SysTime() >= stop
	stats.GcMs = (stats.GcMs or 0) + (SysTime() - gcStart) * 1000
end

-- Units hook in here (set by sv_unit.lua).
Sched.UnitPump = Sched.UnitPump or function() end

local function RunTick()
	TickStart  = SysTime()
	local gc0 = collectgarbage("count") -- a slow tick whose heap dropped ran a GC step (not PB work)
	if next(Spans) ~= nil then Spans = {} end -- a new table only after a span ran: slow-tick records keep the old one
	-- The load governor (sv_governor.lua) shrinks PB's own share of a tick while the server lags: work is spread over
	-- more ticks instead of competing for a tick the server does not have. Never below 0.25 ms.
	local gov = PB.Gov
	TickBudget = math.max(PB.CV.BudgetMs:GetFloat() * (gov and gov.Scale or 1), math.min(PB.CV.BudgetMs:GetFloat(), 0.25)) / 1000

	if not PB.CV.Enabled:GetBool() then return end

	local now = CurTime()
	-- Running ms per task, the unit pump and each job (Stats.Spent): pb_avg split by system, one add per thing that ran.
	local stats = Sched.Stats
	local spent = stats.Spent
	if not spent then spent = {} stats.Spent = spent end

	local heavyTask, heavyMs = nil, 0
	for name, task in pairs(Sched.Tasks) do
		if now >= task.Next and now >= (task.OffUntil or 0) then
			task.Next = now + task.Interval
			local taskStart = SysTime()
			local ok, err = pcall(task.Fn, now)
			if ok then
				if task.OffUntil then task.OffUntil, task.Backoff = nil, nil end -- retried and ran: the breaker resets
			else
				Sched.TaskFailed(name, task, err, now)
			end
			local taskMs = (SysTime() - taskStart) * 1000
			spent[name] = (spent[name] or 0) + taskMs
			if taskMs > heavyMs then heavyTask, heavyMs = name, taskMs end
		end
	end

	-- Units get the bulk of the budget; jobs use what is left (always at least one resume).
	local u0 = SysTime()
	Sched.UnitPump(now)
	local unitsMs = (SysTime() - u0) * 1000
	spent.units = (spent.units or 0) + unitsMs

	local job, jobMs = Sched.Jobs[1], 0
	if job then
		local j0 = SysTime()
		local ok, err = coroutine.resume(job.Co)
		jobMs = (SysTime() - j0) * 1000
		local key = job.SpentKey
		if not key then key = "job:" .. tostring(job.Name) job.SpentKey = key end
		spent[key] = (spent[key] or 0) + jobMs
		if not ok then ErrorNoHaltWithStack("[PB] job " .. job.Name .. ": " .. tostring(err) .. "\n") end
		if coroutine.status(job.Co) == "dead" then table.remove(Sched.Jobs, 1) end
	end

	if Sched.GcMs > 0 then GcIdle(stats) end
	local ms = (SysTime() - TickStart) * 1000
	stats.Ticks = stats.Ticks + 1
	stats.AvgMs = stats.AvgMs + (ms - stats.AvgMs) * 0.02
	stats.PeakMs = math.max(stats.PeakMs * 0.999, ms)
	if ms > SLOW_MS then
		local slow = stats.Slow or {}
		stats.Slow = slow
		slow[#slow + 1] = { At = now, Ms = ms, Task = heavyTask, TaskMs = heavyMs, UnitsMs = unitsMs, Job = job and job.Name, JobMs = jobMs, Spans = Spans, GcFreedKb = math.floor(gc0 - collectgarbage("count")) }
		if #slow > 20 then table.remove(slow, 1) end
		local first = stats.SlowFirst or {} -- the first ones too: start-up hitches would otherwise scroll out of Slow
		stats.SlowFirst = first
		if #first < 12 then first[#first + 1] = slow[#slow] end
	end
	-- Ring buffer of recent tick costs for percentile reporting (pb_status, self-tests).
	local ring = stats.Ring
	if not ring then ring = {} stats.Ring = ring end
	local slot = (stats.Ticks - 1) % 512 + 1 -- first tick writes slot 1: no hole for #Ring
	ring[slot] = ms
end

-- System pause (failure ladder, top rung). Tasks, jobs and units each have their own guard; an error that still escapes
-- the tick is counted (Sched.TickEscapes). PAUSE_ERRS of them within PAUSE_WINDOW s pause the whole of PB for a backoff
-- (PAUSE_FIRST s, doubling to PAUSE_MAX), with the reason broadcast; it resumes by itself. Nothing is removed: vehicles
-- and soldiers stand where they are until the tick runs again. Never a permanent shutdown.
local PAUSE_ERRS, PAUSE_WINDOW, PAUSE_FIRST, PAUSE_MAX = 5, 60, 60, 600
Sched.TickEscapes = Sched.TickEscapes or 0
function Sched.TickFailed(err, now)
	Sched.TickEscapes = Sched.TickEscapes + 1
	Sched.LastTickErr = tostring(err)
	if now - (Sched.EscSince or -math.huge) > PAUSE_WINDOW then Sched.EscSince, Sched.EscN = now, 0 end
	Sched.EscN = (Sched.EscN or 0) + 1
	if Sched.EscN < PAUSE_ERRS then
		ErrorNoHaltWithStack("[PB] tick: " .. Sched.LastTickErr .. "\n")
		return
	end
	Sched.PauseLen = math.min((Sched.PauseLen or PAUSE_FIRST / 2) * 2, PAUSE_MAX)
	Sched.PausedUntil, Sched.EscN, Sched.EscSince = now + Sched.PauseLen, 0, nil
	local message = string.format("PB paused itself for %d s after repeated errors; it resumes by itself. (%s)", Sched.PauseLen, Sched.LastTickErr)
	ErrorNoHalt("[PB] " .. message .. "\n")
	if PB.Notify then pcall(PB.Notify, message, Color and Color(255, 120, 80) or nil, true) end
end

function Sched.Paused(now) return now < (Sched.PausedUntil or 0) end

local function GuardedTick()
	local now = CurTime()
	if Sched.PausedUntil then
		if now < Sched.PausedUntil then return end
		Sched.PausedUntil = nil
		if PB.Notify then pcall(PB.Notify, "PB resumed.", Color and Color(120, 220, 120) or nil, true) end
	end
	local ok, err = pcall(RunTick)
	if ok then
		if Sched.PauseLen and now - (Sched.EscSince or -math.huge) > PAUSE_WINDOW then Sched.PauseLen = nil end -- a calm minute: backoff resets
	else
		Sched.TickFailed(err, now)
	end
end
Sched.GuardedTick = GuardedTick

hook.Add("Tick", "PB_Scheduler", GuardedTick)

--- Percentile (0-1) of the last 512 tick costs in ms.
function Sched.Percentile(q)
	local ring = Sched.Stats.Ring
	if not ring or #ring == 0 then return 0 end
	local copy = {}
	for i = 1, #ring do copy[i] = ring[i] end
	table.sort(copy)
	return copy[math.max(1, math.ceil(#copy * q))]
end

concommand.Add("pb_status", function(ply)
	if not PB.Allowed(ply, "info") then return end
	local stats = Sched.Stats
	local message = string.format("[PB] avg %.3f ms/tick, p99 %.3f ms, peak %.3f ms, jobs %d, units %d, nav %s (%d nodes)",
		stats.AvgMs, Sched.Percentile(0.99), stats.PeakMs, #Sched.Jobs, PB.Units and PB.Units.Count() or 0,
		PB.Nav and PB.Nav.Source or "?", PB.Nav and PB.Nav.Count or 0)
	if PB.Battle and PB.Gov.Mass then message = message .. string.format(", event battle x%g", PB.Gov.Mass()) end
	if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, message) else print(message) end
end, nil, "Print PB's tick cost, jobs, units and navigation state.")
