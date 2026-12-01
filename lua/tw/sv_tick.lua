-- The server tick, seen from TW: long work as coroutine jobs, the tick time the menu shows, and tw_status.
--
-- Everything else TW does runs on plain GMod timers and hooks, each in the file it belongs to.

local SysTime = SysTime

-- Jobs: long work (navigation builds, path solves, warm-ups) runs as a coroutine resumed once a tick by its own Tick
-- hook, which removes itself when the work ends. Inside, TW.Yield() pauses it once it has run JOB_MS in this tick.
-- TW.Resume starts that budget for any other coroutine TW resumes once a tick (the paster).
TW.JOB_MS = 2
TW.Jobs = TW.Jobs or {}
local SliceStart = 0

--- Resumes Co with its TW.Yield() budget starting now; returns what coroutine.resume returns.
function TW.Resume(co, ...)
	SliceStart = SysTime()
	return coroutine.resume(co, ...)
end

function TW.Job(name, fn)
	local co = coroutine.create(fn)
	local hookName = "TW_Job_" .. name
	TW.Jobs[name] = co
	hook.Add("Tick", hookName, function()
		if not TW.CV.Enabled:GetBool() then return end
		local ok, err = TW.Resume(co)
		if not ok then ErrorNoHaltWithStack("[TW] job " .. name .. ": " .. tostring(err) .. "\n") end
		if coroutine.status(co) == "dead" then
			hook.Remove("Tick", hookName)
			if TW.Jobs[name] == co then TW.Jobs[name] = nil end
		end
	end)
end

function TW.JobRunning(name) return TW.Jobs[name] ~= nil end

function TW.Yield()
	if coroutine.running() and (SysTime() - SliceStart) * 1000 > TW.JOB_MS then coroutine.yield() end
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
	if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, message) else print(message) end
end, nil, "Print the server's tick time, TW's running jobs, units and navigation state.")
