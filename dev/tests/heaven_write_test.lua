-- Heaven writes place value by time (BUILD_PLAN section 6, War lane step 1): the general (sv_general_think.lua) and the
-- war plan (sv_warplan.lua) say where their side wants to be and when, through TW.Place.Write, beside the orders they
-- already give. Nothing here may change a single order, throw when Place or Know is missing, or let rows pile up.
return function(check, root)
	local cellX = function(x) return math.floor(x / 1000) + 100 end
	local know = { CellAt = function(x) return cellX(x) end }
	local saved = { TW = TW, create = timer.Create, valid = IsValid }
	timer.Create = function() end

	----------------------------------------------------------------------------------------------------------------
	-- The general: a side of four squads, its own post, one enemy region far off (as army_test.lua sets it up).
	----------------------------------------------------------------------------------------------------------------
	local hadPlace, hadKnow = TW.Place, TW.Know
	dofile(root .. "lua/tw/sv_place.lua")
	TW.Know = know
	local placeValue, gen = TW.Place, TW.General
	placeValue.Rows = {}
	gen.Wish.Of = {}

	-- Two enemy squads stand on the far zone, so the body must gather at its rally before it goes.
	local guards = {}
	for i = 1, 2 do guards[i] = { Key = "e" .. i, Cls = "inf", Cost = 100, Pos = Vector(8000, 100 * i, 0), Age = 0, Toll = 0 } end
	local function War(name)
		local g = gen.New({ Name = name })
		local units = {}
		for i = 1, 4 do units[i] = { Id = name .. i, Cost = 100, Class = "INF", Pos = Vector(0, 0, 0), Ref = { Id = i } } end
		local far = { Id = 2, Name = "far", Pos = Vector(8000, 0, 0), Radius = 600, Owner = -1, Value = 1 }
		local zones = { { Id = 1, Name = "near", Pos = Vector(2000, 0, 0), Radius = 600, Owner = 1, Value = 1 }, far }
		local function Think(now)
			TW.Intel.ZoneEstimates(zones, guards)
			return g:Think({ Now = now, Home = Vector(0, 0, 0), Zones = zones, Units = units, Threats = guards, Roles = { "INF" },
				Income = 10, Supply = 3000, Foes = {}, FoeR = {}, ScoutClass = "INF" })
		end
		return g, Think, far
	end
	local function Digest(result)
		local out = {}
		for _, o in ipairs(result.Orders) do out[#out + 1] = table.concat({ tostring(o.Unit.Id), o.Type, o.Task or "", math.floor(o.X), math.floor(o.Y) }, ",") end
		table.sort(out)
		return table.concat(out, ";")
	end

	-- The same think with heaven unable to write (no Place, then no Know, then no cell) and able to: the orders are the same.
	local plain
	do
		local place = TW.Place
		TW.Place = nil
		local _, think = War("red")
		plain = Digest(think(1))
		check(plain ~= "", "heaven write: the control think gives orders")
		TW.Place = place
	end
	do
		local know0 = TW.Know
		TW.Know = nil
		local _, think = War("red")
		check(Digest(think(1)) == plain and placeValue.Count("red") == 0, "heaven write: with no TW.Know it throws nothing, writes nothing and orders the same")
		TW.Know = { CellAt = function() return nil end }
		_, think = War("red")
		check(Digest(think(1)) == plain and placeValue.Count("red") == 0, "heaven write: a place with no cell writes nothing and throws nothing")
		TW.Know = { CellAt = function() return "x" end }
		_, think = War("red")
		check(Digest(think(1)) == plain and placeValue.Count("red") == 0, "heaven write: a cell that is no number is refused at the door")
		TW.Know = know0
	end

	local g, think, far = War("red")
	check(Digest(think(1)) == plain, "heaven write: writing place value leaves every old order as it was")
	local cfg = g.Cfg
	local main = g.Main
	local stake = gen.Stake(cfg, far)
	check(stake == cfg.ZoneWorth * far.Value * (far.Front and 1 + cfg.FrontierBonus or 1) * 1.6 and far.Enemy > 0, "heaven write: a place is worth its held worth, weighed by its holder (" .. stake .. ")")
	check(main.State == "stage", "heaven write: a body that has not gathered stages first")
	-- What the enemy on a place costs is the body's own hurt term, not the place's worth: ACF vehicles must not push it to the clamp.
	local plain0, heavy0 = { Value = 1, Owner = -1, Enemy = 0 }, { Value = 1, Owner = -1, Enemy = 1e5 }
	check(gen.Stake(cfg, plain0) == gen.Stake(cfg, heavy0) and gen.Stake(cfg, heavy0) < placeValue.MAX_VALUE,
		"heaven write: a place's worth does not grow with the price of the enemy standing on it (" .. gen.Stake(cfg, heavy0) .. ")")
	local zoneCell, rallyCell = cellX(8000), cellX(main.Rally.x)
	local launch = main.Since + cfg.StageMax
	check(placeValue.Value("red", rallyCell, 1) >= main.Cost and placeValue.Value("red", rallyCell, launch - 0.5) >= main.Cost,
		"heaven write: the rally is worth the body that gathers there while it stages")
	check(placeValue.Value("red", zoneCell, 1) == 0 and placeValue.Value("red", zoneCell, launch) == stake and placeValue.Value("red", zoneCell, launch + cfg.AssaultMax - 1) == stake
		and placeValue.Value("red", zoneCell, launch + cfg.AssaultMax) == 0, "heaven write: the target zone is wanted from the end of staging, for the assault's time")
	local count = placeValue.Count("red")
	for t = 2, 40 do think(t) end
	check(placeValue.Count("red") == count, "heaven write: each think rewrites its rows, so they do not pile up (" .. count .. " then " .. placeValue.Count("red") .. ")")

	-- A launched wave wants the zone now, until its time is out.
	do
		for _, u in pairs(main.Members) do u.Pos = Vector(main.Rally.x, main.Rally.y, 0) end
		think(45)
		think(49)
		local go = main.State == "go"
		check(go and placeValue.Value("red", zoneCell, 50) == gen.Stake(cfg, far) and placeValue.Value("red", zoneCell, main.GoSince + cfg.AssaultMax) == 0
			and placeValue.Value("red", rallyCell, 50) == 0,
			"heaven write: a launched wave wants the zone until its time is out (state " .. tostring(main.State) .. ")")
	end

	-- Another general of the same side keeps its own rows; a side with no general left drops them.
	local g2, think2 = War("red")
	local before = placeValue.Count("red")
	think2(50)
	check(placeValue.Count("red") > before and placeValue.Value("red", zoneCell, 50) >= stake, "heaven write: two generals of one side do not erase each other")

	-- Rows that ended are pruned.
	local _, thinkLate = War("blue")
	thinkLate(1)
	local blueRows = placeValue.Count("blue")
	check(blueRows > 0, "heaven write: a second side writes under its own name")
	gen.Wish.Set("blue", "other", nil, 5000) -- a later write for the side: everything of the first think has ended by then
	check(placeValue.Count("blue") == 0, "heaven write: rows that ended are pruned, so reads stay cheap")
	placeValue.Rows, gen.Wish.Of = {}, {}

	-- Fall back: waiting units a stronger enemy can reach go home, and home is wanted for them.
	do
		local gE = gen.New({ Name = "green" })
		local units = {}
		for i = 1, 8 do units[i] = { Id = "e" .. i, Cost = 100, Class = "INF", Pos = Vector(100 * i, 0, 0), Ref = { Id = i } } end
		local zones = { { Id = 1, Name = "home", Pos = Vector(300, 0, 0), Radius = 600, Owner = 1, Value = 1 } }
		local threats = { { Key = "t1", Cls = "inf", Cost = 6000, Pos = Vector(4000, 0, 0), Age = 10, Toll = 0 } }
		TW.Intel.ZoneEstimates(zones, threats)
		local r = gE:Think({ Now = 1, Home = Vector(0, 0, 0), Zones = zones, Units = units, Threats = threats, Roles = { "INF" }, Income = 10, Supply = 3000,
			Foes = {}, FoeR = {}, ScoutClass = "INF" })
		local home = 0
		for _, o in ipairs(r.Orders) do if o.Task == "evade" then home = home + 1 end end
		check(home > 0 and placeValue.Value("green", cellX(0), 2) > 0, "heaven write: units that fall back home make home worth something (" .. home .. " evade orders)")
	end
	placeValue.Rows, gen.Wish.Of = {}, {}

	----------------------------------------------------------------------------------------------------------------
	-- The war plan: two allied sides, one target (and a second for a split).
	----------------------------------------------------------------------------------------------------------------
	TW = { CV = {}, Place = placeValue, Know = know }
	dofile(root .. "lua/tw/sv_adapt.lua")
	dofile(root .. "lua/tw/sv_general.lua")
	dofile(root .. "lua/tw/sv_warplan.lua")
	local w = TW.Warplan
	IsValid = function(o) return o ~= nil and o ~= false end
	local function Base(name, x, alliance)
		local at = Vector(x, 0, 0)
		return { Name = name, Alliance = alliance, TWState = { General = {} }, GetPos = function() return at end,
			GetFactionName = function() return name end, GetPersistID = function() return name end, GetBaseActive = function() return true end,
			GetFactionColor = function() return { ToColor = function() end } end, GetUnitCount = function() return 0 end }
	end
	local a, b = Base("a", 0, 1), Base("b", 9000, 1)
	local foe, foe2 = Base("foe", 4000, 0), Base("foe2", 6500, 6000)
	local function Squad(base, x, y) return { Base = base, Pos = Vector(x, y, 0), Members = { 1, 2, 3, 4, 5 } } end
	local squads = { Squad(a, 0, 100), Squad(a, 600, 100), Squad(b, 9000, 100) }
	TW.ActiveBases = function() return { a, b, foe, foe2 } end
	TW.SideKey = function(base) return base.Alliance ~= 0 and "a" .. base.Alliance or base.Name end
	TW.BasesHostile = function(x, y) return x ~= y and (x.Alliance == 0 or x.Alliance ~= y.Alliance) end
	TW.FactionData = { OfBase = function() return { Look = "men" } end }
	TW.Infantry = { ForBase = function(base)
		local out = {} for _, s in ipairs(squads) do if s.Base == base then out[#out + 1] = s end end return out end }
	local known = {}
	TW.Intel = { For = function() return { Threats = function() return known end } end }

	w.Pick = nil -- the way of going is drawn at random; the rows do not depend on it, the target count does (a split has two)
	w.Think(100)
	local plan = w.Plans.a1
	check(plan and #plan.Sides == 2, "heaven write: the allies share one plan")
	if plan then
		local cell = cellX(plan.Target.Pos.x)
		local arrive = w.Arrival(plan)
		local want = TW.General.Stake(TW.General.Cfg, { Value = plan.Target.Value, Owner = -1 })
		check(arrive == plan.Start + plan.Far / w.SPEED, "heaven write: the plan's squads are wanted at one arrival time")
		for _, dist in ipairs({ plan.Far, plan.Far * 0.8, plan.Far * 0.5 }) do
			check(math.abs(plan.Start + w.Lag(dist, plan.Far) + dist / w.SPEED - arrive) < 1e-6, "heaven write: a squad " .. math.floor(dist) .. " u out leaves late and arrives with the farthest")
		end
		for _, side in ipairs({ "a", "b" }) do
			check(placeValue.Value(side, cell, arrive) == want and want > 0 and placeValue.Value(side, cell, arrive - 0.01) == 0 and placeValue.Value(side, cell, plan.Until) == 0,
				"heaven write: side " .. side .. " wants the target from the common arrival until the plan ends (" .. placeValue.Value(side, cell, arrive) .. " of " .. want .. ")")
		end
		check(placeValue.Value("foe", cell, arrive) == 0, "heaven write: the defender is not told to want its own attacker's place")
		-- A split wants two places.
		plan.Second = plan.Other
		check(plan.Second ~= nil, "heaven write: a second place exists to want")
		if plan.Second then
			w.Think(101)
			local c2 = cellX(plan.Second.Pos.x)
			check(c2 ~= cell and placeValue.Value("a", c2, arrive) > 0, "heaven write: a split also wants its second target")
		end
		local rows = placeValue.Count("a")
		for t = 102, 130, 4 do w.Think(t) end
		check(placeValue.Count("a") == rows, "heaven write: each look rewrites the plan's rows instead of adding (" .. rows .. " then " .. placeValue.Count("a") .. ")")
		-- A write from another source on the side is not a plan's, and rows past their end are pruned by the plan's own look.
		w.Think(plan.Until + 1)
		check(w.Plans.a1 == nil and placeValue.Count("a") == 0 and placeValue.Count("b") == 0, "heaven write: a plan that ended takes its place value with it")
	end
	-- A far target: the plan lasts long enough for its men to arrive and then do its work, so it still wants the place; and
	-- the price of what guards the target does not push the place to the clamp.
	w.Plans, w.Memo = {}, {}
	squads[1].Pos, squads[2].Pos, squads[3].Pos = Vector(-20000, 100, 0), Vector(-19000, 100, 0), Vector(-19500, 100, 0)
	squads[3].Base = a
	known = { { Key = "t1", Cls = "heavy", Cost = 50000, Pos = { x = 4000, y = 0 } } }
	w.Think(1000)
	local far = w.Plans.a1
	check(far ~= nil and far.Far > 20000, "heaven write: a plan with distant squads exists (far " .. tostring(far and far.Far) .. ")")
	if far then
		local arrive = w.Arrival(far)
		check(far.Until >= arrive + w.STYLES[far.Style].Time, "heaven write: a plan lasts until its men arrive, then as long as its style needs (" .. far.Until - far.Start .. " s for " .. math.floor(far.Far) .. " u)")
		local cell = cellX(far.Target.Pos.x)
		local value = placeValue.Value("a", cell, arrive)
		check(value > 0 and value < placeValue.MAX_VALUE, "heaven write: a far plan writes a row that is not at the clamp (" .. value .. ")")
		w.Think(far.Until + 1)
	end
	known = {}
	-- A plan whose side is gone, and a world with no Know or no Place, never throw.
	w.Plans, w.Memo = {}, {}
	TW.Know = nil
	w.Think(500)
	check(placeValue.Count("a") == 0 and w.Plans.a1 ~= nil, "heaven write: with no Know the plan still runs and writes nothing")
	TW.Place = nil
	w.Think(504)
	check(w.Plans.a1 ~= nil, "heaven write: with no Place the plan still runs")
	TW.Place, TW.Know = placeValue, know
	a.GetFactionName, b.GetFactionName = function() return nil end, function() return "" end
	w.Think(508)
	check(w.Plans.a1 ~= nil, "heaven write: a base with no faction name writes nothing and throws nothing")

	TW, timer.Create, IsValid = saved.TW, saved.create, saved.valid
	TW.Place, TW.Know = hadPlace, hadKnow
end
