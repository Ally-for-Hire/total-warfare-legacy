-- Platoon routes (sv_unit_route.lua Unit:Repath / Units.RouteMate): a vehicle's first route on a new order copies a
-- platoon-mate's (same side and objective, starting near it, at least as wide), ending at its own slot; any later route
-- (after a stall or a wall) is planned for itself. A narrower mate's route is never borrowed.
return function(check, root)
	local uValue = TW.Units
	local savedList, savedRoute = uValue.List, TW.Route
	local asked = 0
	TW.Route = { Request = function() asked = asked + 1 end, Cancel = function() end }
	local zone = {}
	local mate = { Alive = true, Base = "a", Pos = Vector(100, 0, 0), Footprint = 200, Order = { Type = "capture", Zone = zone },
		Path = { Vector(0, 0, 0), Vector(2000, 0, 0), Vector(4000, 500, 0), Vector(6000, 0, 0) }, PathIdx = 1, PathPending = false }
	uValue.List = { mate }
	local function New(fp)
		return setmetatable({ Id = 7, Alive = true, Base = "a", Pos = Vector(-300, 200, 0), Footprint = fp, Amphibious = true,
			RouteTried = {}, StuckCount = 0, StuckTotal = 0, Diff = {} }, uValue.Meta)
	end
	local u = New(150)
	local goal = Vector(6200, 300, 0)
	u:SetOrder({ Type = "capture", Zone = zone, Pos = goal })
	check(asked == 0 and u.PathWhy == "shared" and u.Path[#u.Path] == goal and u.Path[1] == mate.Path[1],
		"platoon: the first route on an order follows a nearby mate's road to its own slot")
	check(u.Path ~= mate.Path and mate.Path[#mate.Path].x == 6000, "platoon: the mate's route is copied, never changed")
	u:Repath()
	check(asked == 1, "platoon: a second route on the same order is planned for itself")
	local wide = New(260)
	wide:SetOrder({ Type = "capture", Zone = zone, Pos = goal })
	check(asked == 2 and wide.PathWhy ~= "shared", "platoon: a narrower mate's road is not borrowed")
	local far = New(150)
	far.Pos = Vector(-5000, 0, 0)
	far:SetOrder({ Type = "capture", Zone = zone, Pos = goal })
	-- Hold until change: the same order again (within 16 u) changes nothing: no repath and no reset of the stuck
	-- counters; a different kind of order, or the same one forced, still repaths.
	local repaths, orig = 0, uValue.Meta.Repath
	local held = New(150)
	held:SetOrder({ Type = "capture", Zone = zone, Pos = goal })
	held.Repath = function(s, ...) repaths = repaths + 1 return orig(s, ...) end
	held.StuckCount = 3
	held:SetOrder({ Type = "capture", Zone = zone, Pos = goal + Vector(5, 0, 0) })
	check(repaths == 0 and held.StuckCount == 3, "order: an identical order changes nothing (repaths " .. repaths .. ")")
	held:SetOrder({ Type = "attack", Zone = zone, Pos = goal })
	check(repaths == 1 and held.StuckCount == 3, "order: a different kind of order repaths; the same spot keeps the stuck counters")
	held:SetOrder({ Type = "attack", Zone = zone, Pos = goal }, true)
	check(repaths == 2, "order: a forced identical order repaths")
	check(asked == 3, "platoon: a mate far from the start is not followed")
	-- A crate runner (sv_drop.lua, u.Errand: generals leave it alone) that pulls back hurt or dry drops the errand, so its
	-- side sends another and its general takes it back once it is rearmed; the runner's own drive keeps the errand.
	local runner = New(150)
	runner.Errand = true
	runner:SetOrder({ Type = "attack", Pos = goal })
	check(runner.Errand == true, "errand: the crate run's own order keeps the errand")
	runner:SetOrder({ Type = "retreat", Pos = Vector(0, 0, 0) })
	check(runner.Errand == nil, "errand: a retreat ends the crate run")
	uValue.List, TW.Route = savedList, savedRoute
end
