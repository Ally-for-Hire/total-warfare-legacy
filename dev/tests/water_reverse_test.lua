-- Backing out of water (STATE 236): live ws33 gm_construct, two vehicles got wet at a flooded ramp's top and slid ~500 u
-- deeper over three stall rungs: the escape waypoint (LastDry) was behind them, and a car (no neutral steer) turns with
-- W held, a forward U-turn down the ramp. Unit:ReverseOut backs straight out instead.
return function(check, root)
	local units = PB.Units
	local m = units and units.Meta
	check(m and type(m.ReverseOut) == "function", "water reverse: Unit:ReverseOut exists")
	if not (m and m.ReverseOut) then return end
	local u = setmetatable({ InWater = true }, m)
	check(u:ReverseOut(170, 300) == true, "water reverse: wet, the way out right behind and near: back out")
	check(u:ReverseOut(-120, 600) == true, "water reverse: behind to the other side too")
	check(u:ReverseOut(60, 300) == false, "water reverse: a way out ahead drives forward")
	check(u:ReverseOut(170, 2000) == false, "water reverse: a far way out turns around")
	u.NoReverse = true
	check(u:ReverseOut(170, 300) == false, "water reverse: a vehicle that cannot reverse does not")
	check(setmetatable({}, m):ReverseOut(170, 300) == false, "water reverse: a dry vehicle does not")
	-- Repeated escapes prepended the same way-out point each time (ws37 fuel: one point 4 times at the head of the path).
	local w = setmetatable({ Pos = Vector(0, 0, 0), LastDry = Vector(10, 0, 0), Path = { Vector(500, 0, 0) }, PathIdx = 1 }, m)
	w:DryFirst() w:DryFirst() w:DryFirst()
	check(#w.Path == 2, "water reverse: repeated escapes keep one way-out point")
	local f = io.open(root .. "lua/pb/sv_unit_drive.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("self:ReverseOut(", 1, true) ~= nil, "water reverse: the driver uses it")
end
