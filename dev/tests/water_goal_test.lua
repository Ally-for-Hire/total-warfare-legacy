-- An order whose goal is in water goes to the nearest dry ground instead (ws84 gm_construct: hold/stage spots spread from
-- a point by the lake landed in it; 13 vehicles drove in and their crews drowned 17-32 s after spawn). Amphibious
-- vehicles keep the wet goal.
return function(check, root)
	local units, meta = PB.Units, PB.Units.Meta
	local savedWet, savedDry = units.Wet, units.DryNear
	units.Wet = function(x, y, z) return x < 0 end
	units.DryNear = function(p) return Vector(100, p.y, p.z) end
	local function U(amph)
		local u = setmetatable({ Amphibious = amph, Pos = Vector(500, 0, 0) }, { __index = meta })
		u.Repath, u.BeginReach = function() end, function() end
		return u
	end
	local u = U(false)
	u:SetOrder({ Type = "hold", Pos = Vector(-500, 30, -463) })
	check(u.Order.Pos.x == 100 and u.Order.Pos.y == 30, "water goal: a wet hold spot moves to dry ground (" .. tostring(u.Order.Pos.x) .. ")")
	local a = U(true)
	a:SetOrder({ Type = "hold", Pos = Vector(-500, 30, -463) })
	check(a.Order.Pos.x == -500, "water goal: an amphibious vehicle keeps it")
	local d = U(false)
	d:SetOrder({ Type = "hold", Pos = Vector(700, 30, 0) })
	check(d.Order.Pos.x == 700, "water goal: a dry goal is untouched")
	units.Wet, units.DryNear = savedWet, savedDry
end
