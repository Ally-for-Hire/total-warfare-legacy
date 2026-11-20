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
function Sched.TaskFailed(Name, Task, Err, Now)
	if Now - (Task.ErrSince or -math.huge) > TRIP_WINDOW then Task.ErrSince, Task.Errs = Now, 0 end
	Task.Errs = (Task.Errs or 0) + 1
	Task.LastErr = tostring(Err)
	if Task.Errs < TRIP_ERRS then
		ErrorNoHaltWithStack("[PB] task " .. Name .. ": " .. Task.LastErr .. "\n")
		return
	end
	Task.Backoff = math.min((Task.Backoff or TRIP_FIRST / 2) * 2, TRIP_MAX)
	Task.OffUntil, Task.Errs, Task.ErrSince = Now + Task.Backoff, 0, nil
	Sched.Trips = (Sched.Trips or 0) + 1
	ErrorNoHalt(string.format("[PB] task %s failed %d times in %d s; off for %d s, then retried (last error: %s)\n",
		Name, TRIP_ERRS, TRIP_WINDOW, Task.Backoff, Task.LastErr))
end

--- Tasks switched off by the breaker right now: { { Name, Left, Err } }.
function Sched.Tripped(Now)
	local Out = {}
	for Name, Task in pairs(Sched.Tasks) do
		if Task.OffUntil and Now < Task.OffUntil then Out[#Out + 1] = { Name = Name, Left = Task.OffUntil - Now, Err = Task.LastErr } end
	end
	return Out
end

function Sched.HasBudget()
	return SysTime() - TickStart < TickBudget
end

--- This tick's budget in seconds (pb_budget_ms, scaled by the load governor).
function Sched.Budget() return TickBudget end

function Sched.Elapsed()
	return SysTime() - TickStart
end

--- Registers (or replaces) a periodic task. Interval in seconds.
function Sched.Every(Name, Interval, Fn)
	Sched.Tasks[Name] = { Interval = Interval, Next = CurTime() + math.Rand(0, Interval), Fn = Fn }
end

--- Starts a coroutine job. Inside it, call PB.Sched.Yield() often; it only yields when over budget.
function Sched.Job(Name, Fn)
	for I = #Sched.Jobs, 1, -1 do
		if Sched.Jobs[I].Name == Name then table.remove(Sched.Jobs, I) end
	end
	Sched.Jobs[#Sched.Jobs + 1] = { Name = Name, Co = coroutine.create(Fn) }
end

function Sched.JobRunning(Name)
	for _, Job in ipairs(Sched.Jobs) do
		if Job.Name == Name then return true end
	end
	return false
end

function Sched.Yield()
	if coroutine.running() and not Sched.HasBudget() then coroutine.yield() end
end

-- Named spans: measure a block inside a tick; a slow tick's record lists every span that ran in it.
local Spans = {}

--- Starts a span; call the returned function to end it. Use around coarse blocks (once per second or rarer).
function Sched.Span(Name)
	local T0 = SysTime()
	return function() Spans[Name] = (Spans[Name] or 0) + (SysTime() - T0) * 1000 end
end

-- Idle GC: LuaJIT collects in steps paid by whoever allocates, so a busy tick (a paste) can pay 20-25 MB of sweep at
-- once (docs/PARALLELISM.md 6). PB spends the budget it did not use, capped at GcMs, on small steps so a cycle finishes
-- in quiet ticks. It helps only once the heap has grown GcPause times past the lowest heap seen since the last cycle
-- (the collector's own pause, read once and restored at once): starting cycles earlier would add atomic phases, which
-- LuaJIT cannot split (30-100 ms each at this heap size, run perf3-b). A cycle the collector finishes by itself drops
-- the heap, which lowers the floor and stops PB helping. GC parameters are left as found; GcMs = 0 turns it off.
-- Default OFF: A/B soak (2x2 runs, 10 min flatgrass war) had fewer >100 ms seconds without it (40-57 vs 71-75) and
-- lower PB cost (0.78-0.88 vs 1.05-1.12 ms/tick); with it the worst single tick was lower (148 vs 260-335 ms).
local NativePause = collectgarbage("setpause", 200)
collectgarbage("setpause", NativePause)
Sched.GcMs, Sched.GcPause = 0, (tonumber(NativePause) or 200) / 100
local GcLow = math.huge

local function GcIdle(Stats)
	local Left = math.min(TickBudget - (SysTime() - TickStart), Sched.GcMs / 1000)
	if Left <= 0 then return end
	local Kb = collectgarbage("count")
	if Kb < GcLow then GcLow = Kb end
	if Kb < GcLow * Sched.GcPause then return end
	local G0 = SysTime()
	local Stop = G0 + Left
	repeat
		local S0, K0 = SysTime(), collectgarbage("count")
		local Finished = collectgarbage("step", 0) -- true: this step finished a cycle
		local D = (SysTime() - S0) * 1000
		if D > 5 then -- one step that long is unsplittable; the heap change says which phase (none: mark/atomic)
			Stats.GcLong, Stats.GcLongMaxMs = (Stats.GcLong or 0) + 1, math.max(Stats.GcLongMaxMs or 0, D)
			local L = Stats.GcLongLast or {}
			Stats.GcLongLast = L
			L[(Stats.GcLong - 1) % 8 + 1] = { Ms = math.floor(D), FreedKb = math.floor(K0 - collectgarbage("count")) }
		end
		if Finished then
			GcLow = collectgarbage("count")
			Stats.GcCycles = (Stats.GcCycles or 0) + 1
			break
		end
	until SysTime() >= Stop
	Stats.GcMs = (Stats.GcMs or 0) + (SysTime() - G0) * 1000
end

-- Units hook in here (set by sv_unit.lua).
Sched.UnitPump = Sched.UnitPump or function() end

local function RunTick()
	TickStart  = SysTime()
	local Gc0 = collectgarbage("count") -- a slow tick whose heap dropped ran a GC step (not PB work)
	if next(Spans) ~= nil then Spans = {} end -- a new table only after a span ran: slow-tick records keep the old one
	-- The load governor (sv_governor.lua) shrinks PB's own share of a tick while the server lags: work is spread over
	-- more ticks instead of competing for a tick the server does not have. Never below 0.25 ms.
	local Gov = PB.Gov
	TickBudget = math.max(PB.CV.BudgetMs:GetFloat() * (Gov and Gov.Scale or 1), math.min(PB.CV.BudgetMs:GetFloat(), 0.25)) / 1000

	if not PB.CV.Enabled:GetBool() then return end

	local Now = CurTime()

	local HeavyTask, HeavyMs = nil, 0
	for Name, Task in pairs(Sched.Tasks) do
		if Now >= Task.Next and Now >= (Task.OffUntil or 0) then
			Task.Next = Now + Task.Interval
			local T0 = SysTime()
			local Ok, Err = pcall(Task.Fn, Now)
			if Ok then
				if Task.OffUntil then Task.OffUntil, Task.Backoff = nil, nil end -- retried and ran: the breaker resets
			else
				Sched.TaskFailed(Name, Task, Err, Now)
			end
			local D = (SysTime() - T0) * 1000
			if D > HeavyMs then HeavyTask, HeavyMs = Name, D end
		end
	end

	-- Units get the bulk of the budget; jobs use what is left (always at least one resume).
	local U0 = SysTime()
	Sched.UnitPump(Now)
	local UnitsMs = (SysTime() - U0) * 1000

	local Job, JobMs = Sched.Jobs[1], 0
	if Job then
		local J0 = SysTime()
		local Ok, Err = coroutine.resume(Job.Co)
		JobMs = (SysTime() - J0) * 1000
		if not Ok then ErrorNoHaltWithStack("[PB] job " .. Job.Name .. ": " .. tostring(Err) .. "\n") end
		if coroutine.status(Job.Co) == "dead" then table.remove(Sched.Jobs, 1) end
	end

	local Stats = Sched.Stats
	if Sched.GcMs > 0 then GcIdle(Stats) end
	local Ms = (SysTime() - TickStart) * 1000
	Stats.Ticks = Stats.Ticks + 1
	Stats.AvgMs = Stats.AvgMs + (Ms - Stats.AvgMs) * 0.02
	Stats.PeakMs = math.max(Stats.PeakMs * 0.999, Ms)
	if Ms > SLOW_MS then
		local Slow = Stats.Slow or {}
		Stats.Slow = Slow
		Slow[#Slow + 1] = { At = Now, Ms = Ms, Task = HeavyTask, TaskMs = HeavyMs, UnitsMs = UnitsMs, Job = Job and Job.Name, JobMs = JobMs, Spans = Spans, GcFreedKb = math.floor(Gc0 - collectgarbage("count")) }
		if #Slow > 20 then table.remove(Slow, 1) end
		local First = Stats.SlowFirst or {} -- the first ones too: start-up hitches would otherwise scroll out of Slow
		Stats.SlowFirst = First
		if #First < 12 then First[#First + 1] = Slow[#Slow] end
	end
	-- Ring buffer of recent tick costs for percentile reporting (pb_status, self-tests).
	local Ring = Stats.Ring
	if not Ring then Ring = {} Stats.Ring = Ring end
	local Slot = (Stats.Ticks - 1) % 512 + 1 -- first tick writes slot 1: no hole for #Ring
	Ring[Slot] = Ms
end

-- System pause (failure ladder, top rung). Tasks, jobs and units each have their own guard; an error that still escapes
-- the tick is counted (Sched.TickEscapes). PAUSE_ERRS of them within PAUSE_WINDOW s pause the whole of PB for a backoff
-- (PAUSE_FIRST s, doubling to PAUSE_MAX), with the reason broadcast; it resumes by itself. Nothing is removed: vehicles
-- and soldiers stand where they are until the tick runs again. Never a permanent shutdown.
local PAUSE_ERRS, PAUSE_WINDOW, PAUSE_FIRST, PAUSE_MAX = 5, 60, 60, 600
Sched.TickEscapes = Sched.TickEscapes or 0
function Sched.TickFailed(Err, Now)
	Sched.TickEscapes = Sched.TickEscapes + 1
	Sched.LastTickErr = tostring(Err)
	if Now - (Sched.EscSince or -math.huge) > PAUSE_WINDOW then Sched.EscSince, Sched.EscN = Now, 0 end
	Sched.EscN = (Sched.EscN or 0) + 1
	if Sched.EscN < PAUSE_ERRS then
		ErrorNoHaltWithStack("[PB] tick: " .. Sched.LastTickErr .. "\n")
		return
	end
	Sched.PauseLen = math.min((Sched.PauseLen or PAUSE_FIRST / 2) * 2, PAUSE_MAX)
	Sched.PausedUntil, Sched.EscN, Sched.EscSince = Now + Sched.PauseLen, 0, nil
	local Msg = string.format("PB paused itself for %d s after repeated errors; it resumes by itself. (%s)", Sched.PauseLen, Sched.LastTickErr)
	ErrorNoHalt("[PB] " .. Msg .. "\n")
	if PB.Notify then pcall(PB.Notify, Msg, Color and Color(255, 120, 80) or nil, true) end
end

function Sched.Paused(Now) return Now < (Sched.PausedUntil or 0) end

local function GuardedTick()
	local Now = CurTime()
	if Sched.PausedUntil then
		if Now < Sched.PausedUntil then return end
		Sched.PausedUntil = nil
		if PB.Notify then pcall(PB.Notify, "PB resumed.", Color and Color(120, 220, 120) or nil, true) end
	end
	local Ok, Err = pcall(RunTick)
	if Ok then
		if Sched.PauseLen and Now - (Sched.EscSince or -math.huge) > PAUSE_WINDOW then Sched.PauseLen = nil end -- a calm minute: backoff resets
	else
		Sched.TickFailed(Err, Now)
	end
end
Sched.GuardedTick = GuardedTick

hook.Add("Tick", "PB_Scheduler", GuardedTick)

--- Percentile (0-1) of the last 512 tick costs in ms.
function Sched.Percentile(Q)
	local Ring = Sched.Stats.Ring
	if not Ring or #Ring == 0 then return 0 end
	local Copy = {}
	for I = 1, #Ring do Copy[I] = Ring[I] end
	table.sort(Copy)
	return Copy[math.max(1, math.ceil(#Copy * Q))]
end

concommand.Add("pb_status", function(Ply)
	if IsValid(Ply) and not PB.CanEdit(Ply) then return end
	local S = Sched.Stats
	local Msg = string.format("[PB] avg %.3f ms/tick, p99 %.3f ms, peak %.3f ms, jobs %d, units %d, nav %s (%d nodes)",
		S.AvgMs, Sched.Percentile(0.99), S.PeakMs, #Sched.Jobs, PB.Units and PB.Units.Count() or 0,
		PB.Nav and PB.Nav.Source or "?", PB.Nav and PB.Nav.Count or 0)
	if IsValid(Ply) then Ply:PrintMessage(HUD_PRINTCONSOLE, Msg) else print(Msg) end
end, nil, "Print PB's tick cost, jobs, units and navigation state.")
