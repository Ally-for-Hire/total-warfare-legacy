-- A commander that decides to save for a better vehicle keeps the money from its other spenders (sv_commander.lua
-- Produce, Q.Held): squads cost less than a vehicle and come round far faster than income, so an unprotected bank never
-- reaches the price.
return function(check, root)
	local saved = { V = TW.Vehicles, U = TW.Units, Q = TW.Quota, Cmd = TW.Commander, A = TW.Adapt, D = TW.Doctrine, N = TW.Nav,
		CV = TW.CV, Inc = TW.BaseIncome, Up = TW.BaseUpkeep, Gov = TW.Gov, Humans = player.GetHumans, Every = timer.Create }
	local cheap = { ID = "cheap", Name = "Cheap", Enabled = true, Price = 100, Power = 1 }
	local better = { ID = "better", Name = "Better", Enabled = true, Price = 300, Power = 9 }
	TW.Vehicles = { Library = { cheap = cheap, better = better }, Queue = {}, Role = function() return "IFV" end,
		Price = function(e) return e.Price end, Power = function(e) return e.Power end, Immobile = function() return false end }
	TW.Units = { ForBase = function() return {} end, Struck = function() return false end }
	TW.Doctrine = { Of = function() end, MixOf = function() return 1 end }
	TW.Adapt = { New = function() return {} end, PersistSelector = function() end }
	TW.Nav = { Ready = true }
	TW.CV = { Enabled = { GetBool = function() return true end }, MinPlayers = { GetInt = function() return 1 end },
		MaxUnits = { GetInt = function() return 6 end }, SupplyCap = { GetFloat = function() return 500 end } }
	TW.BaseIncome, TW.BaseUpkeep, TW.Gov = function() return 0.5 end, nil, nil
	player.GetHumans = function() return { {} } end
	timer.Create = function() end
	TW.Quota, TW.Commander = nil, nil
	dofile(root .. "lua/tw/sv_quota.lua")
	dofile(root .. "lua/tw/sv_commander.lua")
	local cmd, q = TW.Commander, TW.Quota
	q.AtCap = function() return false end
	local base = { TWState = { Roster = {} }, GetPoints = function() return 250 end } -- Better is 100 s of income away
	local s = { Pending = 0 }
	check(cmd.Produce ~= nil, "saving: the purchase step can be driven")
	if cmd.Produce then
		-- Live gm_marsh judge run: each side's share was 2 vehicles and saving asked for 2 already fielded, so it never ran.
		for _, live in ipairs({ 0, 1 }) do
			s.ProduceWhy, base.TWState.SavingFor = nil, nil
			cmd.Produce(base, s, nil, live, 0)
			check(s.ProduceWhy == "saving for Better", "saving: a side fielding " .. live .. " waits for a much better vehicle in reach")
		end
		check(q.Held(base) == 300, "saving: what it saves for is held from squads, forts and the colony")
		base.TWState.VehicleReserve = 400
		check(q.Held(base) == 400, "saving: the larger of the two holds stands")
		base.TWState.WorksFund = 30
		local army = TW.Infantry
		TW.Infantry = { Short = function() return false end }
		check(q.Held(base) == 430 and q.Free({ TWState = base.TWState, GetPoints = function() return 500 end }) == 70, "saving: the works' half is held too, and spenders see only what is free")
		TW.Infantry = { Owed = function() return 16, true end }
		check(q.Free({ TWState = {}, GetPoints = function() return 500 end }) == 0, "saving: a side whose short standing army can field a squad now has nothing free for posts, forts or guns")
		TW.Infantry = { Owed = function() return 16, false end }
		check(q.Free({ TWState = {}, GetPoints = function() return 500 end }) == 484, "saving: while that squad cannot be fielded yet, only its price is kept from them")
		TW.Infantry = army
		base.TWState.VehicleReserve, base.TWState.WorksFund = nil, nil
		-- Judge, gm_excess: a purchase made while a build waited wrote the army's part back as the whole bank.
		local bank, queued = 250, nil
		better.Price = 100000 -- out of reach: nothing to save for, so this pass buys
		TW.Vehicles.Enqueue = function(req) queued = req end
		cmd.Buy = { Choose = function() return "cheap" end }
		local buyer = { TWState = { Roster = {}, WorksFund = 40 }, GetPoints = function() return bank end,
			SetPoints = function(_, v) bank = v end, GetAngles = function() return { y = 0 } end }
		cmd.Produce(buyer, { Pending = 0, Stats = {} }, nil, 0, 0)
		check(queued ~= nil and bank == 150, "saving: a purchase takes its price and leaves the works' share in the bank (" .. bank .. ")")
		better.Price = 300
		q.AtCap = function() return true end
		cmd.Produce(base, s, nil, 2, 0)
		check(q.Held(base) == 0, "saving: a side that may no longer buy holds nothing")
	end
	check(q.Worth and q.Worth(3, 100) > q.Worth(1, 0), "saving: three times the vehicle is worth a 100 s wait")
	check(q.Worth and q.Worth(3, 200) < q.Worth(1, 0), "saving: but not a 200 s one, buying now is worth more")
	check(q.Worth and q.Worth(9, 300) == 0, "saving: nothing past the horizon is worth waiting for")
	TW.Vehicles, TW.Units, TW.Quota, TW.Commander, TW.Adapt, TW.Doctrine, TW.Nav = saved.V, saved.U, saved.Q, saved.Cmd, saved.A, saved.D, saved.N
	TW.CV, TW.BaseIncome, TW.BaseUpkeep, TW.Gov, player.GetHumans, timer.Create = saved.CV, saved.Inc, saved.Up, saved.Gov, saved.Humans, saved.Every
end
