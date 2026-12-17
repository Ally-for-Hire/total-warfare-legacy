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
	TW.CV.Infantry = { GetBool = function() return true end }
	-- Army first holds back only what a waiting squad could be bought with (sv_quota.lua Q.Free, Inf.Owed): a war with
	-- steady losses stays short, and points its army cannot use now still buy posts, forts, guns and strikes.
	local rules, bases, maxNPCs, size = TW.Rules, TW.ActiveBases, TW.CV.MaxNPCs, TW.CV.SquadSize
	TW.Quota, TW.Rules = nil, nil
	dofile(root .. "lua/tw/sv_quota.lua")
	local q = TW.Quota
	local cap = 40
	TW.CV.MaxNPCs = { GetInt = function() return cap end }
	TW.CV.SquadSize = { GetInt = function() return 4 end }
	local purse = 100
	local side = { TWState = {}, GetPoints = function() return purse end, SetPoints = function(_, v) purse = v end }
	TW.ActiveBases = function() return { side } end
	local function Field(n)
		inf.Squads = {}
		for i = 1, n do inf.Squads[i] = { Base = side, Role = "rifle", Members = { {}, {}, {}, {} } } end
	end
	Field(1)
	local owed, ready = inf.Owed(side)
	check(owed == 16 and ready == true and q.Free(side) == 0, "standing army: a squad it can field now comes before posts and forts (" .. tostring(q.Free(side)) .. ")")
	local squads = inf.ForBase(side)
	inf.Produce(side, squads, CurTime())
	check(#squads == 2 and purse == 84, "standing army: and that squad is bought")
	purse, side.TWState = 100, { VehicleReserve = 50 }
	check(q.Free(side) == 0, "standing army: a squad it can field now still comes first while a vehicle is held")
	cap = 4
	check(select(2, inf.Owed(side)) == false and q.Free(side) == 100 - 50 - 16,
		"standing army: with no room under the soldier cap, the purse past what is held and one squad's price is free (" .. q.Free(side) .. ")")
	cap, side.TWState = 40, { NextSquad = CurTime() + 5 }
	check(q.Free(side) == 84, "standing army: so is it while the next squad waits out the time between squads")
	purse, side.TWState = 10, {}
	check(q.Free(side) <= 0, "standing army: a purse short of the squad's price buys nothing else")
	purse = 100
	Field(3)
	check(inf.Owed(side) == 0 and q.Free(side) == 100, "standing army: a whole one keeps nothing back")
	-- A post is an investment (sv_expand.lua): judged by whether paying for it brings what is held sooner, not by the
	-- purse past what is held.
	local income, upkeep, baseIncome, baseUpkeep = 0.5, 0.5, TW.BaseIncome, TW.BaseUpkeep
	TW.BaseIncome, TW.BaseUpkeep = function() return income end, function() return upkeep end
	purse, side.TWState = 30, { VehicleReserve = 100 }
	check(q.Free(side) == -70 and q.Free(side, 20, 0.25) == 30,
		"standing army: a side saving 100 on a purse of 30 with nothing left after upkeep buys a post that makes the wait finite (" .. q.Free(side, 20, 0.25) .. ")")
	income, upkeep = 2, 0
	check(q.Free(side, 20, 0.25) == -70, "standing army: on an income the post would only slow, it keeps saving (" .. q.Free(side, 20, 0.25) .. ")")
	side.TWState = {}
	check(q.Free(side, 20, 0.25) == 30, "standing army: with nothing held, the purse past its squads buys the post as before")
	purse, income, upkeep, side.TWState = 30, 0.5, 0.5, { SavingFor = 100 }
	Field(1)
	check(q.Free(side, 20, 0.25) == 0, "standing army: a squad it can field now still comes before the post")
	-- Fort cover comes before the vehicle reserve (sv_fort.lua F.Want: under threat a side digs in before it saves).
	purse, cap, side.TWState = 60, 4, { VehicleReserve = 87 }
	local cover = q.ForCover and q.ForCover(side)
	check(cover == 60 - 16 and q.Free(side) == 60 - 87 - 16,
		"standing army: fort cover is paid from the purse past the waiting squad, not past the vehicle reserve (" .. tostring(cover) .. ")")
	side.TWState = { VehicleReserve = 87, RivalHold = 30, WorksFund = 10 }
	cover = q.ForCover and q.ForCover(side)
	check(cover == 60 - 16 - 30 - 10, "standing army: the Rival's hold and the works' share stay kept from fort cover (" .. tostring(cover) .. ")")
	purse, cap, side.TWState = 120, 40, { VehicleReserve = 87 }
	cover = q.ForCover and q.ForCover(side)
	check(cover == 0, "standing army: a squad it can field now still comes before fort cover (" .. tostring(cover) .. ")")
	TW.BaseIncome, TW.BaseUpkeep = baseIncome, baseUpkeep
	TW.Rules, TW.ActiveBases, TW.CV.MaxNPCs, TW.CV.SquadSize = rules, bases, maxNPCs, size
	inf.Squads = {}
	TW.Quota, TW.Gov, TW.CV.SquadsPerBase, TW.Expand, TW.CV.Infantry, TW.Infantry = quota, gov, per, expand, on, saved
end
