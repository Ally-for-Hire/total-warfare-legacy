-- An order whose goal is in water goes to the nearest dry ground instead (ws84 gm_construct: hold/stage spots spread from
-- a point by the lake landed in it; 13 vehicles drove in and their crews drowned 17-32 s after spawn). Amphibious
-- vehicles keep the wet goal.
return function(check, root)
	local units, meta = TW.Units, TW.Units.Meta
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
	-- A goal on the shore (dry at its point, water within a hull of it: ws85 WPV-12 overshot a hold spot 140 u from the
	-- water into it) moves away from the water, toward the dry side.
	local sh = U(false)
	sh:SetOrder({ Type = "hold", Pos = Vector(50, 30, 0) })
	check(sh.Order.Pos.x >= 250 and sh.Order.Pos.y == 30, "water goal: a shore goal moves inland (" .. tostring(sh.Order.Pos.x) .. ")")
	units.Wet, units.DryNear = savedWet, savedDry
end
