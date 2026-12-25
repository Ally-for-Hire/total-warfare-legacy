-- The server tick, seen from TW: long work as coroutine jobs, the tick time the menu shows, and tw_status.
--
-- Everything else TW does runs on plain GMod timers and hooks, each in the file it belongs to.

local SysTime = SysTime

-- Jobs: long work (navigation builds, path solves, warm-ups) runs as coroutines that share one budget: a single Tick
-- hook resumes them in turn until together they have run JOB_MS this tick, starting each tick after the job that ran
-- last so none starves. The first job in a tick always runs, so work always moves. Inside, TW.Yield() pauses a job once
-- the tick's budget is spent. TW.Resume gives any other coroutine TW resumes once a tick (the paster) its own budget.
TW.JOB_MS = 2
TW.JOB_SLOW_MS = 50 -- a single job slice this long is a hitch: kept in TW.JobSlow (newest JOB_SLOW_KEEP) and printed
TW.JOB_SLOW_KEEP = 16
TW.JobSlow = TW.JobSlow or {}
TW.Jobs = TW.Jobs or {}
TW.JobOrder = TW.JobOrder or {}
local SliceStart, Turn = 0, 0

for name in pairs(TW.Jobs) do hook.Remove("Tick", "TW_Job_" .. name) end -- hooks left by an older version of this file

--- Resumes Co with its TW.Yield() budget starting now; returns what coroutine.resume returns.
function TW.Resume(co, ...)
	SliceStart = SysTime()
	return coroutine.resume(co, ...)
end

--- Starts Fn as the job Name, replacing a running job of that name.
function TW.Job(name, fn)
	if not TW.Jobs[name] then TW.JobOrder[#TW.JobOrder + 1] = name end
	TW.Jobs[name] = coroutine.create(fn)
end

function TW.JobRunning(name) return TW.Jobs[name] ~= nil end

-- What the running job is doing, set by the job (TW.JobNote("precache " .. model)): a slow slice names its step.
local Note
function TW.JobNote(text) Note = text end

function TW.Yield()
	if coroutine.running() and (SysTime() - SliceStart) * 1000 > TW.JOB_MS then coroutine.yield() end
end

-- Most of a cold model's first load is reading its files. That part can happen in the background; only the load itself has
-- to fit between two ticks. So a job reads the files first and the load finds them in the system's file cache.
local MODEL_FILES, FETCH_S = { ".mdl", ".phy", ".vvd", ".dx90.vtx", ".ani" }, 2
local NoFetch
local function Fetch(model)
	if NoFetch or not file.AsyncRead then return end
	local left, stop, stem = 0, SysTime() + FETCH_S, model:gsub("%.mdl$", "")
	for _, ext in ipairs(MODEL_FILES) do
		if file.AsyncRead(stem .. ext, "GAME", function() left = left - 1 end) == 0 then left = left + 1 end -- 0: queued
	end
	while left > 0 and SysTime() < stop do coroutine.yield() end
	NoFetch = left > 0 -- an answer that never comes: load as they are from now on
end

--- Inside a job: loads Model unless something has. A load cannot be split, so the job then waits for the next tick.
local Known = {}
function TW.Precache(model)
	if Known[model] then return end
	if util.IsModelLoaded and util.IsModelLoaded(model) then Known[model] = true return end -- asked first: IsValidModel itself loads the model
	TW.JobNote("precache " .. model)
	Fetch(model)
	TW.JobNote("precache " .. model)
	if util.IsValidModel(model) then util.PrecacheModel(model) end
	Known[model] = true -- only now: a job replaced while it was still reading must leave the model to the next one
	coroutine.yield()
end

--- One tick of jobs: each at most once, in turn, until the shared budget is spent; finished jobs are dropped.
function TW.StepJobs()
	local order, jobs = TW.JobOrder, TW.Jobs
	local count = #order
	if count == 0 then return end
	SliceStart = SysTime()
	for k = 1, count do
		if k > 1 and (SysTime() - SliceStart) * 1000 >= TW.JOB_MS then break end
		Turn = Turn % count + 1
		local name = order[Turn]
		local co = jobs[name]
		if co and coroutine.status(co) == "suspended" then
			local t0 = SysTime()
			Note = nil
			local ok, err = coroutine.resume(co)
			if not ok then
				ErrorNoHaltWithStack("[TW] job " .. name .. ": " .. tostring(err) .. "\n")
				if TW.Task and TW.Task.JobFailed then TW.Task.JobFailed(name, err) end
			end
			local ms = (SysTime() - t0) * 1000
			if ms >= TW.JOB_SLOW_MS then
				local slow = TW.JobSlow
				slow[#slow + 1] = { Job = name, Ms = math.floor(ms), At = math.floor(CurTime()), Note = Note }
				if #slow > TW.JOB_SLOW_KEEP then table.remove(slow, 1) end
				TW.Print(string.format("[TW] job %s: one slice took %d ms (a step that does not yield)%s", name, ms,
					Note and ", last step: " .. Note or ""))
			end
		end
	end
	for i = count, 1, -1 do
		local name = order[i]
		local co = jobs[name]
		if not co or coroutine.status(co) == "dead" then
			jobs[name] = nil
			table.remove(order, i)
			if Turn >= i then Turn = Turn - 1 end
		end
	end
end

-- The budget over time: a step that cannot yield (a heavy part, a mesh) runs long, so the ticks after it sit out until the
-- average is back to JOB_MS. The debt is capped, so one freeze delays work by about a second and never for good.
TW.DEBT_MAX_MS = 150
function TW.Paced(fn)
	local debt = 0
	return function()
		if debt >= TW.JOB_MS then debt = debt - TW.JOB_MS return end
		local t0 = SysTime()
		fn()
		debt = math.min(math.max((SysTime() - t0) * 1000 - TW.JOB_MS, 0), TW.DEBT_MAX_MS, 75 * TW.JOB_MS)
	end
end

hook.Add("Tick", "TW_Jobs", TW.Paced(function()
	if TW.CV.Enabled:GetBool() then TW.StepJobs() end
end))

-- A listen server runs inside the host's frame, so job time slows slow frames further: the budget shrinks with the
-- host's frame time (tw_frame_ms, sent by cl_know.lua). A dedicated server has no such host and keeps it whole.
TW.JOB_FULL_MS, TW.FRAME_OK_MS = 2, 16
function TW.JobBudgetFor(frameMs)
	if not frameMs or not (frameMs > TW.FRAME_OK_MS) then return TW.JOB_FULL_MS end
	return math.max(TW.JOB_FULL_MS * TW.FRAME_OK_MS / frameMs, TW.JOB_FULL_MS / 5)
end
if timer and player then
	timer.Create("TW_JobBudget", 1, 0, function()
		local frameMs
		for _, ply in ipairs(player.GetHumans()) do
			if ply.IsListenServerHost and ply:IsListenServerHost() then frameMs = ply:GetInfoNum("tw_frame_ms", 0) end
		end
		-- faster than 1x the budget stays whole: a tick must do the same work at every war speed, and tw_speed (sv_speed.lua)
		-- answers slow frames by lowering the speed instead
		TW.JOB_MS = game.GetTimeScale() > 1 and TW.JOB_FULL_MS or TW.JobBudgetFor(frameMs)
	end)
end

-- Tick time: the gap between server ticks (the whole server, TW included), averaged and its peak, for the menu.
TW.TickTime = TW.TickTime or { AvgMs = 0, PeakMs = 0 }
local TickTime, LastTick = TW.TickTime, nil
hook.Add("Tick", "TW_TickTime", function()
	local now = SysTime()
	if LastTick then
		local ms = (now - LastTick) * 1000
		if ms < 1000 then -- a map load or a paused game is not a tick
			TickTime.AvgMs = TickTime.AvgMs + (ms - TickTime.AvgMs) * 0.02
			TickTime.PeakMs = math.max(TickTime.PeakMs * 0.999, ms)
		end
	end
	LastTick = now
end)

concommand.Add("tw_status", function(ply)
	if not TW.Allowed(ply, "info") then return end
	local jobs = {}
	for name in pairs(TW.Jobs) do jobs[#jobs + 1] = name end
	local message = string.format("[TW] server tick avg %.1f ms, peak %.1f ms, jobs %s, units %d, nav %s (%d nodes)",
		TickTime.AvgMs, TickTime.PeakMs, #jobs > 0 and table.concat(jobs, " ") or "none", TW.Units and TW.Units.Count() or 0,
		TW.Nav and TW.Nav.Source or "?", TW.Nav and TW.Nav.Count or 0)
	if TW.Battle and TW.Gov.Mass then message = message .. string.format(", event battle x%g", TW.Gov.Mass()) end
	local ways = TW.Ways and TW.Ways.Stats
	if ways and TW.Ways.Ready then
		message = message .. string.format(", ways %d floors: %d routed, %d arrived, %d climbs, %d ladders, %d gaps, %d stuck",
			TW.Ways.Count or 0, ways.Routed, ways.Arrived, ways.Climbs, ways.Ladders, ways.Gaps, ways.Stuck)
	end
	if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, message) else print(message) end
end, nil, "Dev: print the server's tick time, TW's running jobs, units and navigation state.")
