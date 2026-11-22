-- Territory (STATE 202 slice 3): a zone whose nearest other zone we hold is the front and is worth FrontierBonus more,
-- so the general grows a connected front instead of grabbing isolated deep zones (sim A/B, dev/docs/GENERAL.md).
return function(check, root)
	local gen = PB.General
	check(gen.Cfg.Frontier == true and gen.Cfg.FrontierBonus > 0, "frontier: on by default")
	check(gen.Cfg.ZoneWorth == 300 and gen.Cfg.LocalFrac == 0.45, "general: zone worth 300, local defence up to 45 % (sim A/B 96 seeds; GENERAL.md)")
	check(gen.Cfg.ReserveFrac == 0.15, "reserve: 15 % held back (sim A/B 96 seeds: 0.25 traded kills away, none traded zones; GENERAL.md)")
	local function zn(id, x, y, owner) return { Id = id, Name = "f" .. id, Pos = { x = x, y = y, z = 0 }, Radius = 700, Owner = owner, Enemy = 0, Contact = 0, Value = 1, MArmy = 1 } end
	local zones = { zn(1, 4000, 0, 1), zn(2, 9000, 0, 0), zn(3, 9000, 12000, 0), zn(4, 20000, 12000, -1) }
	local g = gen.New({ Name = "front" })
	g:Think({ Now = 1, Home = { x = 0, y = 0, z = 0 }, Zones = zones, Units = {}, Threats = {}, Roles = { "MBT" } })
	check(zones[2].Front == true and not zones[3].Front and not zones[4].Front and not zones[1].Front,
		"frontier: only an unheld zone whose nearest zone is ours is the front")
	local w = { Home = { x = 0, y = 0, z = 0 }, Income = 5 }
	local a = zn(9, 9000, 0, 0)
	local plain = g:Utility(a, 600, w, 1)
	a.Front = true
	check(g:Utility(a, 600, w, 1) > plain, "frontier: a front zone is worth more")
end
