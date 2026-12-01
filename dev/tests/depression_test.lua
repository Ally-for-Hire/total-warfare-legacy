-- Out of depression (sv_unit_tactics.lua Unit:DepressionCheck): a gun laid on its target in bearing but stopped above it
-- backs the vehicle straight away from it, far enough for the angle it needs, once the barrel has stopped dipping.
return function(check)
	local units = TW.Units
	local level = Vector(1, 0, 0)
	local below = Vector(math.cos(math.rad(-12)), 0, math.sin(math.rad(-12)))
	local short, barrel = units.DepressionShort(level, below)
	check(short and math.abs(short - 12) < 0.01 and math.abs(barrel) < 0.01, "depression: the aim 12 degrees under a level barrel reads 12 short")
	check(units.DepressionShort(level, Vector(0, 1, -0.2)) == nil, "depression: a gun not yet turned to the target is not judged")
	-- A target 100 u below the muzzle, 300 u away, a gun that dips 5 degrees: it needs about 1143 u, so it backs off the most
	check(units.BackOffDist(100, 300, -5) == 900, "depression: far below, it backs off the most it will in one move")
	local need = units.BackOffDist(30, 300, -5) -- 343 u needed, from 300
	check(need >= 150 and need < 200, "depression: a little below, a short move back (" .. need .. ")")

	local order
	local unit = setmetatable({ Pos = Vector(0, 0, 0), Order = { Type = "attack" },
		Gun1 = { GetForward = function() return level end, IsValid = function() return true end },
		ClearAt = function(_, x, y, z) return 0 end, SetOrder = function(_, o) order = o end }, { __index = units.Meta })
	local aim, muzzle = Vector(300, 0, -40), Vector(0, 0, 50) -- 90 u under the muzzle, 300 away: about 17 degrees down
	unit:DepressionCheck(0, aim, muzzle)
	check(order == nil, "depression: the first look starts the watch, no move yet")
	unit:DepressionCheck(1, aim, muzzle)
	check(order == nil, "depression: it waits for the gun to stop dipping")
	unit:DepressionCheck(2.5, aim, muzzle)
	check(order and order.Pos.x < -100 and math.abs(order.Pos.y) < 1 and order.Type == "attack",
		"depression: then it backs straight away from the target and keeps its order")
	check(order.BackOff == true, "depression: the move is a back-off, so the drive reverses to it")
	if units.Meta.ReverseFacing then
		local backing = setmetatable({ Order = { BackOff = true }, Fwd = Vector(1, 0, 0) }, { __index = units.Meta })
		check(backing:ReverseFacing(180, 400) and not backing:ReverseFacing(0, 400), "depression: it backs to a spot behind its nose, gun to the front")
	end
	order = nil
	unit.Order = { Type = "retreat" }
	unit:DepressionCheck(20, aim, muzzle) unit:DepressionCheck(23, aim, muzzle)
	check(order == nil, "depression: never while retreating")
end
