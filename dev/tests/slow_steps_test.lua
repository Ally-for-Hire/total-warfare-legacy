-- The slow step is a list of named sub-steps (review P1-1, owner STATE 153): each one that can end the vehicle's turn
-- (it died, was recycled, or was carried by a rescue) returns true, and Unit:Slow stops there. A dead vehicle used to
-- rely on every exit being written as "return self:Die(...)" inside one 300-line function.
return function(check, root)
	local meta = PB.Units.Meta
	local names = { "SlowHealth", "SlowRefresh", "SlowRetreat", "SlowStuck", "SlowReach", "SlowWatchdog", "SlowProbe", "SlowCalm" }
	local missing = {}
	for _, n in ipairs(names) do if type(meta[n]) ~= "function" then missing[#missing + 1] = n end end
	check(#missing == 0, "slow steps: every sub-step exists (missing: " .. table.concat(missing, ",") .. ")")
	if #missing > 0 then return end
	local died, sensed
	local u = setmetatable({ Ctrl = NULL, Baseplate = NULL }, { __index = meta })
	u.Die = function(_, why) died = why end
	u.Sense = function() sensed = true end
	check(u:SlowHealth(1) == true and died == "removed", "slow steps: a removed controller ends the turn as a death")
	died, sensed = nil, nil
	u:Slow(1)
	check(died == "removed" and not sensed, "slow steps: Slow stops after the step that removed the unit")
	local src = io.open(root .. "lua/pb/sv_unit.lua"):read("*a")
	local body = src:match("function Unit:Slow%(now%)(.-)\nend\n")
	local lines = 0
	for _ in (body or ""):gmatch("\n") do lines = lines + 1 end
	check(body and lines < 30, "slow steps: Unit:Slow reads as a list of steps (" .. lines .. " lines)")
	-- The worst slow step names its sub-step (ws79: Slow 96 ms on a recycled SPG, with nothing saying where).
	local units = PB.Units
	local busy = setmetatable({ Activated = true, Alive = true, NextSlow = 0, NextFast = math.huge, NextDrive = math.huge, Entry = { Name = "busy" } }, { __index = meta })
	for _, n in ipairs({ "SlowHealth", "SlowRefresh", "Sense", "SlowRetreat", "SlowStuck", "SlowWatchdog", "SlowProbe", "Overwatching", "Classify", "RestartEngines", "RecycleIfNoDrive", "SlowCalm" }) do
		busy[n] = function() return false end
	end
	busy.SlowReach = function() local t0 = os.clock() while os.clock() - t0 < 0.03 do end end
	local savedList, savedSlow = units.List, units.Worst.Slow
	units.List, units.Worst.Slow = { busy }, 0
	PB.Sched.UnitPump(1)
	check(units.Worst.SlowStep == "reach" and (units.Worst.SlowStepMs or 0) >= 25, "slow steps: the worst slow step names its sub-step (" .. tostring(units.Worst.SlowStep) .. " " .. tostring(units.Worst.SlowStepMs) .. ")")
	units.List, units.Worst.Slow = savedList, savedSlow
end
