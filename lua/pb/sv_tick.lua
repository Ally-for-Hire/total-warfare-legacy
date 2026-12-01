-- The server tick, seen from PB: long work as coroutine jobs, the tick time the menu shows, and pb_status.
--
-- Everything else PB does runs on plain GMod timers and hooks, each in the file it belongs to.

local SysTime = SysTime

-- Jobs: long work (navigation builds, path solves, warm-ups) runs as a coroutine resumed once a tick by its own Tick
-- hook, which removes itself when the work ends. Inside, PB.Yield() pauses it once it has run JOB_MS in this tick.
-- PB.Resume starts that budget for any other coroutine PB resumes once a tick (the paster).
PB.JOB_MS = 2
PB.Jobs = PB.Jobs or {}
local SliceStart = 0

--- Resumes Co with its PB.Yield() budget starting now; returns what coroutine.resume returns.
function PB.Resume(co, ...)
	SliceStart = SysTime()
	return coroutine.resume(co, ...)
end

function PB.Job(name, fn)
	local co = coroutine.create(fn)
	local hookName = "PB_Job_" .. name
	PB.Jobs[name] = co
	hook.Add("Tick", hookName, function()
		if not PB.CV.Enabled:GetBool() then return end
		local ok, err = PB.Resume(co)
		if not ok then ErrorNoHaltWithStack("[PB] job " .. name .. ": " .. tostring(err) .. "\n") end
		if coroutine.status(co) == "dead" then
			hook.Remove("Tick", hookName)
			if PB.Jobs[name] == co then PB.Jobs[name] = nil end
		end
	end)
end

function PB.JobRunning(name) return PB.Jobs[name] ~= nil end

function PB.Yield()
	if coroutine.running() and (SysTime() - SliceStart) * 1000 > PB.JOB_MS then coroutine.yield() end
end

-- Tick time: the gap between server ticks (the whole server, PB included), averaged and its peak, for the menu.
PB.TickTime = PB.TickTime or { AvgMs = 0, PeakMs = 0 }
local TickTime, LastTick = PB.TickTime, nil
hook.Add("Tick", "PB_TickTime", function()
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

concommand.Add("pb_status", function(ply)
	if not PB.Allowed(ply, "info") then return end
	local jobs = {}
	for name in pairs(PB.Jobs) do jobs[#jobs + 1] = name end
	local message = string.format("[PB] server tick avg %.1f ms, peak %.1f ms, jobs %s, units %d, nav %s (%d nodes)",
		TickTime.AvgMs, TickTime.PeakMs, #jobs > 0 and table.concat(jobs, " ") or "none", PB.Units and PB.Units.Count() or 0,
		PB.Nav and PB.Nav.Source or "?", PB.Nav and PB.Nav.Count or 0)
	if PB.Battle and PB.Gov.Mass then message = message .. string.format(", event battle x%g", PB.Gov.Mass()) end
	if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, message) else print(message) end
end, nil, "Print the server's tick time, PB's running jobs, units and navigation state.")
