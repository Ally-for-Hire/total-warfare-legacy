-- The infantry army (sv_army.lua): in a war without vehicles the general commands the squads. He scouts an objective
-- before rushing it, strikes a weak one, refuses a strong one, and a swarm never turns back.
return function(check, root)
	local had = TW.Army
	dofile(root .. "lua/tw/sv_army.lua")
	local army = TW.Army

	local raid = {}
	for n = 1, 8 do raid[#raid + 1] = army.IsRaider(n, 0.25) and "r" or "m" end
	check(table.concat(raid) == "mmmrmmmr", "army: a quarter of the squads raid, spread evenly (" .. table.concat(raid) .. ")")
	check(not army.IsRaider(1, 0) and not army.IsRaider(7, 0), "army: a swarm keeps no raiders")

	local function Squad(more)
		local s = { Guerrilla = "main", Members = { 1, 2 }, Pos = Vector(0, 0, 0) }
		for k, v in pairs(more or {}) do s[k] = v end
		return s
	end
	check(army.Free(Squad(), 10), "army: an idle rifle squad is the general's")
	for name, more in pairs({ raider = { Guerrilla = "raid" }, ["anti-tank team"] = { Role = "at" }, escort = { Escort = {} },
		["post keeper"] = { Garrison = {} }, ["building keeper"] = { Order = { Place = {} } }, broken = { BrokenUntil = 20 },
		prisoner = { Captive = true }, ["wiped out"] = { Members = {} } }) do
		check(not army.Free(Squad(more), 10), "army: the general does not march a " .. name)
	end

	local providers, gov = TW.Providers, TW.Gov
	local acf = true
	TW.Providers = { List = { { Name = "builder", Vehicles = true } }, Available = function() return acf end }
	TW.Gov = { MaxUnits = function() return 4 end }
	check(not army.Commands(0), "army: with vehicles to be had, the squads are left as they were")
	acf = false
	check(TW.Quota.NoVehicles(), "army: without ACF no vehicle may be had, so no side saves for one")
	check(army.Commands(0), "army: without ACF the general takes his squads")
	check(not army.Commands(2), "army: not while he fields a vehicle")
	acf, TW.Gov.MaxUnits = true, function() return 0 end
	check(army.Commands(0), "army: with no vehicle allowed the general takes his squads")
	TW.Providers, TW.Gov = providers, gov

	check(army.Sees(Vector(0, 0, 0), { Vector(2000, 0, 0) }, 4500) and not army.Sees(Vector(0, 0, 0), { Vector(3000, 0, 0) }, 4500),
		"army: a place counts as looked at from well inside sight only")

	-- A side of four squads, its own post on the way, one enemy region far off.
	local function War(cfg)
		local g = TW.General.New({ Name = "army_t", Cfg = cfg })
		local units = {}
		for i = 1, 4 do units[i] = { Id = "s" .. i, Cost = 100, Class = "INF", Pos = Vector(0, 0, 0), Ref = { Id = i } } end
		local far = { Id = 2, Name = "far", Pos = Vector(8000, 0, 0), Radius = 600, Owner = -1, Value = 1 }
		local zones = { { Id = 1, Name = "near", Pos = Vector(2000, 0, 0), Radius = 600, Owner = 1, Value = 1 }, far }
		local function Think(now, threats)
			TW.Intel.ZoneEstimates(zones, threats or {})
			return g:Think({ Now = now, Home = Vector(0, 0, 0), Zones = zones, Units = units, Threats = threats or {}, Roles = { "INF" },
				Income = 10, Supply = 3000, Foes = {}, FoeR = {}, ScoutClass = "INF" })
		end
		local function Gather() for _, u in ipairs(units) do u.Pos = Vector(g.Main.Rally.x, g.Main.Rally.y, 0) end end
		return g, Think, far, Gather, units
	end

	local g, think, far, gather = War()
	far.Unlooked = true
	local first = think(1)
	local scout
	for _, order in ipairs(first.Orders) do if order.Task == "scout" then scout = order end end
	check(scout and scout.Unit.Id == "s1" and scout.X < 8000 - 1500, "army: one squad goes ahead to look, short of the objective")
	gather()
	think(5)
	check(g.Stats.Assaults == 0 and g.Main.Blind, "army: a gathered army does not rush a place it has not looked at")
	far.Unlooked = nil
	think(9)
	check(g.Stats.Assaults == 1 and g.Main.State == "go", "army: looked at and found weak, the army strikes")

	local strong = {}
	for i = 1, 6 do strong[i] = { Key = "e" .. i, Cls = "inf", Cost = 100, Pos = Vector(8000, 100 * i, 0), Age = 0, Toll = 0 } end
	local g2, think2, far2, gather2 = War()
	far2.Unlooked = true
	think2(1)
	think2(3, strong)
	far2.Unlooked = nil
	if g2.Main.Rally then gather2() end
	for now = 5, 400, 20 do think2(now, strong) end
	check(g2.Stats.Assaults == 0, "army: four squads do not attack six (assaults " .. g2.Stats.Assaults .. ")")

	-- Two of the four fall in the attack: an ordinary side falls back, a swarm presses on.
	for _, swarm in ipairs({ false, true }) do
		local g3, _, far3, gather3, units3 = War()
		local function Fight(now, threats)
			TW.Intel.ZoneEstimates({ far3 }, threats)
			return g3:Think({ Now = now, Home = Vector(0, 0, 0), Zones = { far3 }, Units = units3, Threats = threats, Roles = { "INF" },
				Income = 10, Supply = 3000, Foes = {}, FoeR = {}, ScoutClass = "INF", Relentless = swarm or nil })
		end
		Fight(1, {})
		gather3()
		Fight(5, {})
		local went = g3.Main.State == "go"
		for i = #units3, 3, -1 do units3[i] = nil end
		Fight(9, { strong[1], strong[2], strong[3] })
		check(went and g3.Stats.Fallbacks == (swarm and 0 or 1), "army: " .. (swarm and "a swarm never turns back" or "a beaten wave falls back") .. " (fallbacks " .. g3.Stats.Fallbacks .. ")")
	end
	TW.Army = had or army
end
