-- Reverse on past the edge (STATE 245): live ws60 emp_insurrection_rc4, a WTV-12 got wet 17 times at one bank: it backed
-- out until it read dry at the waterline, then turned forward and the car's turning arc took it back in. ReverseOut holds
-- for REVERSE_OUT_HOLD seconds after the unit was last wet.
return function(check, root)
	local m = PB.Units and PB.Units.Meta
	if not (m and m.ReverseOut) then check(false, "reverse hold: Unit:ReverseOut exists") return end
	local now = CurTime()
	local function U(inWater, wetAt) return setmetatable({ InWater = inWater, WetAt = wetAt }, m) end
	check(U(true, now):ReverseOut(150, 500) == true, "reverse hold: a wet unit backs out")
	check(U(false, now - 1):ReverseOut(150, 500) == true, "reverse hold: just out of the water it keeps backing")
	check(U(false, now - 10):ReverseOut(150, 500) == false, "reverse hold: long dry it drives forward")
	check(U(false, nil):ReverseOut(150, 500) == false, "reverse hold: never wet drives forward")
	local f = io.open(root .. "lua/pb/sv_unit.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("if wl > 0 then self.WetAt = now end", 1, true) ~= nil, "reverse hold: the water check stamps WetAt")
end
