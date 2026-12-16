-- Supply runs (sv_supply.lua): posts stock goods, a rifleman carries them home, and a killer plunders a share.
return function(check, root)
	local saved = TW.Supply
	TW.Supply = nil
	dofile(root .. "lua/tw/sv_supply.lua")
	local sup = TW.Supply

	check(sup.Accrue(nil, 1.5, 10) == 15 and sup.Accrue(sup.STOCK_MAX - 1, 1.5, 10) == sup.STOCK_MAX, "supply: a post stocks at its rate up to the cap")

	local function man(fields)
		local m = { Seat = function() end, Health = function(self) return self.HP or 50 end }
		for k, v in pairs(fields or {}) do m[k] = v end
		return m
	end
	local gunner, creature, launcher, runner, rifle = man({ TW_Seat = {} }), man({ Arch = {} }), man({ TW_AT = true }), man({ TW_Cargo = {} }), man()
	check(sup.PickRunner({ gunner, creature, launcher, runner, rifle }) == rifle, "supply: the runner is a free rifleman (no gunner, creature, anti-armour soldier or runner)")
	check(sup.PickRunner({ rifle }) == nil and sup.PickRunner({ rifle, man({ HP = 0 }) }) == nil and sup.PickRunner(nil) == nil,
		"supply: the last living man of a garrison stays at the post")

	check(sup.Home({ x = 100, y = 100 }, { x = 0, y = 0 }) and not sup.Home({ x = 1000, y = 0 }, { x = 0, y = 0 }), "supply: delivered only once he reaches his HQ")

	local red = { Valid = true }
	check(sup.KillerSide({ TW_Base = red }) == red and sup.KillerSide(nil) == nil, "supply: a runner's killer is known by his side")

	-- ambushes: a route a side has seen is known for a while; its raiders wait partway along it
	local x, y = sup.AmbushSpot({ x = 0, y = 0 }, { x = 1000, y = 0 })
	check(math.abs(x - 1000 * sup.AMBUSH_FRAC) < 1e-6 and y == 0, "supply: the ambush waits partway from the post toward its HQ")
	local blue, green = { Valid = true }, { Valid = true }
	local home = { x = 10000, y = 0 }
	local redHQ = { Valid = true, GetPos = function() return home end }
	local function hostile(a, b) return a ~= b end
	local near = { Owner = redHQ, Pos = { x = 0, y = 0, z = 0 }, SeenBy = { [blue] = 100 } }
	local far = { Owner = redHQ, Pos = { x = 0, y = 9000, z = 0 }, SeenBy = { [blue] = 100 } }
	local unseen = { Owner = redHQ, Pos = { x = 0, y = 100, z = 0 } }
	local posts = { far, unseen, near }
	local pick = sup.PickAmbush(blue, { x = 4000, y = 0 }, posts, {}, 150, hostile)
	check(pick == near, "supply: a raider takes the nearest route his side has seen, never an unseen one")
	check(sup.PickAmbush(blue, { x = 4000, y = 0 }, posts, { [near] = true }, 150, hostile) == far, "supply: one squad per route")
	check(sup.PickAmbush(blue, { x = 4000, y = 0 }, posts, {}, 100 + sup.ROUTE_MEMORY + 1, hostile) == nil, "supply: a route seen too long ago is forgotten")
	check(sup.PickAmbush(green, { x = 4000, y = 0 }, posts, {}, 150, hostile) == nil, "supply: only the side that saw the runner knows the route")
	check(sup.AmbushHolds(blue, near, posts, 150) and not sup.AmbushHolds(blue, near, { far }, 150) and not sup.AmbushHolds(green, near, posts, 150),
		"supply: an ambush holds while the post stands and the route is remembered")
	-- The scale (BUILD_PLAN W2, AAS 25 to 50 a minute): four built-up posts paid 324 a minute on top of the ground's.
	do
		local e, x, income, cv = TW.Expand, TW.Extract, TW.BaseIncome, TW.CV.BaseIncome
		TW.Expand = nil
		dofile(root .. "lua/tw/sv_expand.lua")
		TW.Extract = { Rate = function() return 1.35 end }
		TW.BaseIncome = function() return 37.5 / 60 end
		TW.CV.BaseIncome = { GetFloat = function() return 25 end }
		local side = { Valid = true, P = 0, GetPoints = function(self) return self.P end, SetPoints = function(self, v) self.P = v end }
		for i = 1, 4 do TW.Expand.Posts[i] = { Owner = side, Pos = { x = i, y = 0, z = 0 }, Stock = 0, Keeper = { Members = { man({ Arch = {}, Valid = true }) } } } end
		sup.Think(60)
		check(math.abs(side.P - 12.5) < 0.01, "supply: posts fill only what the ground leaves of 50 a minute (" .. side.P .. ")")
		for i = 4, 1, -1 do TW.Expand.Posts[i] = nil end
		TW.Expand, TW.Extract, TW.BaseIncome, TW.CV.BaseIncome = e, x, income, cv
	end
	local function read(path) local f = io.open(root .. path, "r") local s = f:read("*a") f:close() return s end
	check(read("lua/tw/sv_intel.lua"):find("TW.Expand.Income(base)", 1, true) == nil, "supply: posts no longer pay their side directly; their stock walks home")
	check(read("lua/tw/sv_emplace.lua"):find("not member.TW_Cargo", 1, true) ~= nil, "supply: a runner is never taken as an emplacement gunner")
	check(read("lua/tw/sv_infantry.lua"):find("supply.PickAmbush(base, squad.Pos, expand.Posts, claimed, now, TW.BasesHostile)", 1, true) ~= nil,
		"supply: raid squads ambush known supply routes before raiding frontier cells")
	check(read("lua/autorun/tw_total_warfare.lua"):find('Server("sv_supply.lua")', 1, true) ~= nil, "supply: the loader loads it")
	TW.Supply = saved or TW.Supply
end
