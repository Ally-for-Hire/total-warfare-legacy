-- The slow step is a list of named sub-steps (review P1-1, owner STATE 153): each one that can end the vehicle's turn
-- (it died, was recycled, or was carried by a rescue) returns true, and Unit:Slow stops there. A dead vehicle used to
-- rely on every exit being written as "return self:Die(...)" inside one 300-line function.
return function(check, root)
	local meta = TW.Units.Meta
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
	local src = io.open(root .. "lua/tw/sv_unit.lua"):read("*a")
	local body = src:match("function Unit:Slow%(now%)(.-)\nend\n")
	local lines = 0
	for _ in (body or ""):gmatch("\n") do lines = lines + 1 end
	check(body and lines < 30, "slow steps: Unit:Slow reads as a list of steps (" .. lines .. " lines)")
end
