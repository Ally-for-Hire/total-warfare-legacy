-- Who the general orders where (sv_general.lua G:Order): artillery is never sent to take ground, and a vehicle going
-- to be rearmed or repaired is left to get there.
return function(check, root)
	local g = TW.General.New({ Name = "orders_t" })
	g.Rear = Vector(-9000, 0, 0)
	local zone = { Id = 1, Ent = {}, Pos = Vector(1000, 0, 0), Radius = 600 }
	local function Sent(unit, kind)
		local out = {}
		g:Order(out, unit, kind, zone, zone.Pos, 0, "pressure")
		return out[1]
	end
	for i, kind in ipairs({ "capture", "attack" }) do
		local got = Sent({ Id = i, Class = "SPG", Pos = Vector(900, 0, 0) }, kind)
		check(got and got.Type == "hold" and math.abs(got.X - (zone.Pos.x - g.Cfg.SupportD)) <= 300, "orders: artillery told to " .. kind .. " holds back on the home side instead")
	end
	local tank = Sent({ Id = 3, Class = "MBT", Pos = Vector(900, 0, 0) }, "capture")
	check(tank and tank.Type == "capture", "orders: a tank still takes ground")
	check(Sent({ Id = 4, Class = "MBT", Pos = Vector(900, 0, 0), Order = { Type = "retreat" } }, "capture") == nil, "orders: a vehicle pulling back to rearm is not ordered elsewhere")
end
