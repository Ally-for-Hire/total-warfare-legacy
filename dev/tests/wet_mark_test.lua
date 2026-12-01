-- Wet spots remembered (STATE 245): live ws58 emp_insurrection_rc4, 11 of 19 water entries were one vehicle at one shore
-- node, each route planned again through it. A dry vehicle getting wet stamps Nav.MarkBad there, so every graph route
-- avoids that shore for a while (the penalty stacks per entry and fades over BAD_TTL).
return function(check, root)
	local f = io.open(root .. "lua/tw/sv_unit.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("if wl > 0 and not self.InWater then self:WaterLog() TW.Nav.MarkBad(self.Pos, WET_MARK, WET_MARK_R) end", 1, true) ~= nil,
		"wet mark: getting wet marks the spot bad")
	check(s:find("local WET_MARK, WET_MARK_R = 6, 300", 1, true) ~= nil, "wet mark: weight and radius named")
end
