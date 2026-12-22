-- An escort that falls ESCORT_LEASH behind its vehicle lets go and takes a spare job (the general's zone or hunt): on a
-- large map a walking squad never catches a driving vehicle. It does not take that vehicle back while it is still out
-- of the leash, but any vehicle in reach (or that one, come back) at once: no rest clock.
return function(check, root)
	local inf = TW.Infantry
	check(inf.ESCORT_LEASH, "escort leash: Inf.ESCORT_LEASH exists")
	if not inf.ESCORT_LEASH then return end
	local savedHunt, savedSpare, savedCV = inf.Hunt, inf.AssignSpare, TW.CV
	local function Num(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	TW.CV = setmetatable({ ATRange = Num(3000) }, { __index = savedCV })
	inf.Hunt = function() return false end
	local spare = 0
	inf.AssignSpare = function() spare = spare + 1 end
	local base = { GetPos = function() return Vector(0, 0, 0) end }
	local far = { Alive = true, Pos = Vector(inf.ESCORT_LEASH + 500, 0, 0), Activated = true }
	local s = { Pos = Vector(0, 0, 0) }
	inf.Attach(s, far)
	inf.AssignEscorts(base, { s }, {}, nil, 100)
	check(s.Escort == nil and far.Squad == nil and spare == 1, "escort leash: a squad left far behind lets its vehicle go and takes a spare job")
	far.Pos = Vector(inf.ESCORT_LEASH + 200, 0, 0)
	inf.AssignEscorts(base, { s }, { far }, nil, 101)
	check(s.Escort == nil, "escort leash: the vehicle it lost is not taken back while still out of the leash")
	local near = { Alive = true, Pos = Vector(300, 0, 0), Activated = true }
	inf.AssignEscorts(base, { s }, { near }, nil, 102)
	check(s.Escort == near, "escort leash: a vehicle in reach is escorted at once")
	inf.Attach(s, nil)
	far.Pos = Vector(1500, 0, 0)
	inf.AssignEscorts(base, { s }, { far }, nil, 103)
	check(s.Escort == far, "escort leash: the lost vehicle, come back within the leash, can be escorted again")
	check(inf.ESCORT_REST == nil, "escort leash: no rest clock")
	local close = { Alive = true, Pos = Vector(1000, 0, 0), Activated = true }
	local t = { Pos = Vector(0, 0, 0) }
	inf.Attach(t, close)
	inf.AssignEscorts(base, { t }, {}, nil, 100)
	check(t.Escort == close, "escort leash: a squad keeping up stays on")
	-- A squad sent to meet the enemy (sv_stage_watch.lua) is not taken back to a vehicle on the way.
	local m = { Pos = Vector(0, 0, 0), StageUntil = 200 }
	inf.AssignEscorts(base, { m }, { close }, nil, 100)
	check(m.Escort == nil, "escort leash: a squad on the director's march is left to march")
	-- Carriers first: a squad walks a little further to a Transport or IFV it can ride (sv_infantry_ride.lua).
	local tank = { Alive = true, Activated = true, Role = "MBT", Pos = Vector(1000, 0, 0) }
	local apc = { Alive = true, Activated = true, Role = "Transport", Pos = Vector(1800, 0, 0) }
	local c = { Pos = Vector(0, 0, 0) }
	inf.AssignEscorts(base, { c }, { tank, apc }, nil, 200)
	check(c.Escort == apc, "carriers: a squad picks a nearby carrier over a closer tank")
	inf.Attach(c, nil)
	apc.Pos = Vector(3000, 0, 0)
	inf.AssignEscorts(base, { c }, { tank, apc }, nil, 201)
	check(c.Escort == tank, "carriers: but not one far beyond the tank")
	inf.Attach(c, nil)
	-- When every squad escorts a parked vehicle, the forts' dig jobs must still be taken. An escort
	-- whose vehicle is parked digs (Inf.Dig) and keeps digging while the job stands; a moving vehicle keeps its escort.
	check(inf.Parked and inf.Dig, "escort dig: Inf.Parked and Inf.Dig exist")
	if not TW.FortWhy then dofile(root .. "lua/tw/sv_fort_why.lua") end
	check(TW.FortWhy.PickHold, "escort dig: the fort rules are loaded")
	if inf.Parked and inf.Dig and TW.FortWhy and TW.FortWhy.PickHold then
		local savedFort = TW.Fort
		local side = { IsValid = function() return true end }
		local site = {}
		local job = { Site = site, Owner = side, Pos = Vector(1200, 0, 0), Until = 999, Done = true }
		TW.Fort = { DIG_REACH = 2000, Digs = { [site] = job } }
		TW.Fort.DigList = function() local out = {} for _, j in pairs(TW.Fort.Digs) do if not j.Manned then out[#out + 1] = j end end return out end
		local parked = { Alive = true, Activated = true, Pos = Vector(200, 0, 0), Vel = Vector(0, 0, 0) }
		local d = { Pos = Vector(0, 0, 0), Base = side }
		inf.Attach(d, parked)
		inf.AssignEscorts(base, { d }, {}, nil, 300)
		check(d.Escort == nil and d.Order and d.Order.Type == "dig" and d.Order.Dig == job, "escort dig: an escort of a parked vehicle takes the dig job in reach")
		job.Manned = true
		inf.AssignEscorts(base, { d }, { parked }, nil, 301)
		check(d.Escort == nil and d.Order.Dig == job, "escort dig: it keeps digging while the job stands, manned or not")
		TW.Fort.Digs[site] = nil
		inf.AssignEscorts(base, { d }, { parked }, nil, 302)
		check(d.Escort == parked, "escort dig: the job done, it goes back to its vehicle")
		TW.Fort.Digs[site] = { Site = site, Owner = side, Pos = Vector(1200, 0, 0), Until = 999, Done = true } -- a new job (sv_fort.lua Dig)
		parked.Vel = Vector(300, 0, 0)
		inf.AssignEscorts(base, { d }, {}, nil, 303)
		check(d.Escort == parked, "escort dig: an escort of a moving vehicle stays on it")
		parked.Vel, parked.Order = Vector(0, 0, 0), { Type = "attack", Pos = Vector(5000, 0, 0) }
		check(not inf.Parked(parked), "escort dig: a vehicle short of its order's place is not parked")
		-- A squad holding a place (a forward post's garrison, a fort's hold) digs the works within DIG_NEAR of it, then goes
		-- back; one held off the stage (Stage) does not: nobody sees it.
		check(inf.DIG_NEAR and inf.DIG_NEAR < TW.Fort.DIG_REACH, "hold dig: DIG_NEAR is shorter than an idle squad's reach")
		local near = { Site = {}, Owner = side, Pos = Vector(900, 0, 0), Until = 999, Done = true }
		TW.Fort.Digs = { [near.Site] = near }
		local g = { Pos = Vector(0, 0, 0), Base = side, Order = { Type = "garrison", Pos = Vector(0, 0, 0) } }
		inf.AssignEscorts(base, { g }, {}, nil, 400)
		check(g.Order.Type == "dig" and g.Order.Dig == near, "hold dig: a garrison digs the works close by")
		g.Order = { Type = "garrison", Pos = Vector(0, 0, 0) }
		near.Pos = Vector(inf.DIG_NEAR + 300, 0, 0)
		inf.AssignEscorts(base, { g }, {}, nil, 401)
		check(g.Order.Type == "garrison", "hold dig: but leaves its post for nothing further off")
		near.Pos = Vector(900, 0, 0)
		g.Order = { Type = "garrison", Pos = Vector(inf.DIG_NEAR + 100, 0, 0) }
		inf.AssignEscorts(base, { g }, {}, nil, 402)
		check(g.Order.Type == "garrison", "hold dig: a garrison still on its way to its post walks past the works")
		g.Order = { Type = "garrison", Pos = Vector(inf.DIG_NEAR - 100, 0, 0) }
		inf.AssignEscorts(base, { g }, {}, nil, 402)
		check(g.Order.Type == "dig", "hold dig: and digs once it is there")
		g.Order = { Type = "defend", Pos = Vector(0, 0, 0), Stage = true }
		inf.AssignEscorts(base, { g }, {}, nil, 402)
		check(g.Order.Type == "defend", "hold dig: a squad held off the stage does not dig")
		inf.Attach(d, nil)
		TW.Fort = savedFort
	end
	inf.Hunt, inf.AssignSpare, TW.CV = savedHunt, savedSpare, savedCV
end
