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

	local function read(path) local f = io.open(root .. path, "r") local s = f:read("*a") f:close() return s end
	check(read("lua/tw/sv_intel.lua"):find("TW.Expand.Income(base)", 1, true) == nil, "supply: posts no longer pay their side directly; their stock walks home")
	check(read("lua/tw/sv_emplace.lua"):find("not member.TW_Cargo", 1, true) ~= nil, "supply: a runner is never taken as an emplacement gunner")
	check(read("lua/autorun/tw_total_warfare.lua"):find('Server("sv_supply.lua")', 1, true) ~= nil, "supply: the loader loads it")
	TW.Supply = saved or TW.Supply
end
