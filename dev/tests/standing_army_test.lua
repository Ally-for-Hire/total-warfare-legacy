-- The standing army (tw_squads_per_base) comes before saving and building (judge, gm_marsh: one side held its bank for a
-- vehicle, the other's went to houses; two squads a side and no shot in ten minutes).
return function(check, root)
	local saved = TW.Infantry
	TW.Infantry = {}
	dofile(root .. "lua/tw/sv_infantry.lua")
	local inf = TW.Infantry
	local quota, gov, per, expand, on = TW.Quota, TW.Gov, TW.CV.SquadsPerBase, TW.Expand, TW.CV.Infantry
	TW.Gov, TW.Expand = nil, nil
	TW.CV.SquadsPerBase = { GetInt = function() return 3 end }
	TW.CV.Infantry = { GetBool = function() return true end }
	TW.Quota = { Held = function() return 100 end }
	inf.KindFor = function() return "k" end
	inf.Kinds = { k = { Swarm = true } }
	inf.SpawnSquad = function(base) return { Base = base, Role = "rifle" } end
	local function Buys(have, points, reserve, hunter)
		local base = { TWState = { VehicleReserve = reserve, RivalHold = hunter }, GetPoints = function() return points end,
			SetPoints = function(_, v) points = v end }
		local squads = {}
		for i = 1, have do squads[i] = { Base = base, Role = "rifle" } end
		inf.Produce(base, squads, 1000)
		return #squads > have, base
	end
	check(Buys(1, 40), "standing army: a side short of squads buys one while it saves or builds")
	check(not Buys(1, 40, 100), "standing army: its first vehicle still comes before the second squad")
	check(not Buys(3, 110), "standing army: a whole one leaves the held money alone")
	check(not Buys(1, 40, nil, 168), "standing army: replacements leave a hunter's savings alone (sv_rival.lua)")
	check(Buys(0, 40, nil, 168), "standing army: a side with no squad left still buys one while it saves for a hunter")
	check(Buys(2, 20), "standing army: a short one is bought at its price, not at twice it")
	check(not Buys(3, 20), "standing army: an extra war squad still asks twice its price")
	TW.Quota.Held = function() return 0 end
	check(not Buys(3, 20), "standing army: with nothing held, an extra squad still asks twice its price")
	TW.Quota.Held = function() return 100 end
	local _, base = Buys(0, 0)
	inf.Squads = { { Base = base, Role = "rifle" }, { Base = base, Role = "rifle" }, { Base = base, Work = true }, { Base = base, Captive = true } }
	check(inf.Short(base) == true, "standing army: work crews and prisoners fill none of it")
	inf.Squads[3] = { Base = base, Role = "rifle" }
	check(inf.Short(base) == false, "standing army: three squads make it whole")
	TW.CV.Infantry = { GetBool = function() return false end }
	check(inf.Short(base) == false, "standing army: nothing is owed to it with infantry off")
	TW.Quota, TW.Gov, TW.CV.SquadsPerBase, TW.Expand, TW.CV.Infantry, TW.Infantry = quota, gov, per, expand, on, saved
end
