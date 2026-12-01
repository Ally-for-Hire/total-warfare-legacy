-- Emplacements (sv_emplace.lua): what a post builds next, who mans it, where a mortar fires, and the wiring that pins a
-- gunner, takes a fallen post's emplacements with it and lets a blast wreck them.
return function(check, root)
	local saved = TW.Emplace
	TW.Emplace = nil
	dofile(root .. "lua/tw/sv_emplace.lua")
	local em = TW.Emplace

	local nextKind = em.Next
	local fortress = { "mg", "mortar", "mg" }
	check(nextKind(fortress, {}, 3, 6, 1000) == nil, "emplace: nothing is built before the post's cover is complete")
	check(nextKind(fortress, {}, 6, 6, 1000) == "mg" and nextKind(fortress, { mg = 1 }, 6, 6, 1000) == "mortar"
		and nextKind(fortress, { mg = 1, mortar = 1 }, 6, 6, 1000) == "mg" and nextKind(fortress, { mg = 2, mortar = 1 }, 6, 6, 1000) == nil,
		"emplace: a post builds its doctrine's list in order, repeats included, and stops when it is complete")
	check(nextKind(fortress, { mg = 1 }, 6, 6, em.KINDS.mortar.Cost - 1) == nil, "emplace: a side that cannot pay for the next one waits (no skipping ahead)")
	check(nextKind({}, {}, 6, 6, 1000) == nil and nextKind(nil, {}, 6, 6, 1000) == nil, "emplace: a doctrine with no emplacements builds none")

	local function man(fields)
		local m = { Man = function() end, Health = function(self) return self.HP or 50 end }
		for k, v in pairs(fields or {}) do m[k] = v end
		return m
	end
	local creature, launcher, dead, busy, rifle = man({ Arch = {} }), man({ TW_AT = true }), man({ HP = 0 }), man(), man()
	check(em.PickGunner({ creature, launcher, dead, busy, rifle }, { [busy] = true }) == rifle,
		"emplace: the gunner is a living rifleman not already on a gun (no creature, no anti-armour soldier)")
	check(em.PickGunner({ creature, launcher }, {}) == nil and em.PickGunner(nil, {}) == nil, "emplace: no rifleman, no gunner")

	local pit = { x = 0, y = 0, z = 0 }
	local close, near, far, beyond = { x = 300, y = 0, z = 0 }, { x = 1500, y = 0, z = 0 }, { x = 4000, y = 0, z = 0 }, { x = 9000, y = 0, z = 0 }
	local target, dist = em.MortarTarget(pit, { close, far, near, beyond }, {})
	check(target == near and math.abs(dist - 1500) < 1e-6, "emplace: a mortar shells the nearest spotted enemy inside its range band")
	check(em.MortarTarget(pit, { near, far }, { { x = 1600, y = 100, z = 0 } }) == far, "emplace: never a shell where a friend stands near the target")
	check(em.MortarTarget(pit, { close, beyond }, {}) == nil, "emplace: nothing inside the minimum range or past the maximum")
	check(em.Scatter(100) == em.SCATTER_MIN and em.Scatter(5000) > em.Scatter(1000), "emplace: a shell scatters more the farther it flies")

	local real = true
	for _, name in ipairs(TW.Doctrine.List) do
		for _, kind in ipairs(TW.Doctrine.Profiles[name].Nests or { "missing" }) do if not em.KINDS[kind] then real = false end end
	end
	check(real and #TW.Doctrine.Profiles.swarm.Nests == 0 and #TW.Doctrine.Profiles.fortress.Nests > #TW.Doctrine.Profiles.standard.Nests,
		"emplace: every doctrine lists real emplacements; a swarm builds none, a fortress the most")

	-- a vehicle-library emplacement: a free vehicle slot, one per side, a price the side can pay
	local gun, cheap = { Name = "gun", P = 400 }, { Name = "cheap", P = 100 }
	local function price(entry) return entry.P end
	check(em.DupePick({ gun, cheap }, 1, 4, 0, 500, price) == gun and em.DupePick({ gun, cheap }, 1, 4, 0, 200, price) == cheap,
		"emplace: the first installed gun emplacement the side can pay for")
	check(em.DupePick({ gun }, 4, 4, 0, 900, price) == nil and em.DupePick({ gun }, 1, 4, em.DUPES_PER_SIDE, 900, price) == nil and em.DupePick({}, 0, 4, 0, 900, price) == nil,
		"emplace: none while the map's vehicle slots are full, the side has its share, or none is installed")
	-- a faction's own emplacements: roster rows with role "static"
	local library = { mine = { Name = "my gun" }, tank = { Name = "a tank" } }
	local faction = { Roster = { { Provider = "x", Entry = "tank", Role = "armor" }, { Provider = "x", Entry = "mine", Role = "static" },
		{ Provider = "x", Entry = "gone", Role = "static" } } }
	local own = em.FactionDupes(faction, library)
	check(#own == 1 and own[1] == library.mine and #em.FactionDupes(nil, library) == 0,
		"emplace: a faction's static roster rows name its emplacements (only ones in the library)")
	local guerrilla = { "mortar" }
	check(#em.NestsFor(guerrilla, own) == 2 and em.NestsFor(guerrilla, own)[2] == "dupe" and #guerrilla == 1 and em.NestsFor(guerrilla, {}) == guerrilla
		and #em.NestsFor({ "mg", "dupe" }, own) == 2, "emplace: a faction that names its own emplacement builds one whatever its doctrine lists")
	if TW.Packs and TW.Packs.PartsStatic then
		local static = TW.Packs.PartsStatic
		check(static({ { Class = "acf_gun" }, { Class = "acf_baseplate" } }) and not static({ { Class = "acf_gun" }, { Class = "acf_engine" } })
			and static({ { Class = "acf_gun" }, { Class = "prop_physics", Model = "models/sprops/wheel_a.mdl" } }),
			"emplace: a dupe with no engine is an emplacement, wheels or not (a gun carriage); one with an engine is not")
	end
	local function read(path) local f = io.open(root .. path, "r") local s = f:read("*a") f:close() return s end
	local soldier = read("lua/entities/tw_soldier.lua")
	check(soldier:find("if self.TW_Seat then self.TWGoalPos = self.TW_Seat end", 1, true) ~= nil and soldier:find("WEAPONS.tw_hmg", 1, true) ~= nil,
		"emplace: a seated gunner's every order sends him back to his gun, which has its own weapon")
	local unit, spawn = read("lua/tw/sv_unit.lua"), read("lua/tw/sv_unit_spawn.lua")
	check(unit:find("if self.Static then return end", 1, true) ~= nil and unit:find("if self.Static then self:SlowCalm(now) return end", 1, true) ~= nil
		and spawn:find("if not self.Static then self.TestUntil", 1, true) ~= nil and read("lua/tw/sv_vehicles.lua"):find("req.At or req.Base:GetPos()", 1, true) ~= nil,
		"emplace: a static unit never drives, drive-tests or gets recycled for standing still, and is pasted where its post asks")
	check(read("lua/tw/sv_expand.lua"):find("TW.Emplace.PostGone(post)", 1, true) ~= nil and read("lua/tw/sv_strike.lua"):find("TW.Emplace.Wreck(pos)", 1, true) ~= nil,
		"emplace: a fallen post takes its emplacements, a blast wrecks the ones it hits")
	check(read("lua/autorun/tw_total_warfare.lua"):find('Server("sv_emplace.lua")', 1, true) ~= nil, "emplace: the loader loads it")
	check(read("lua/tw/sv_providers.lua"):find('row.Role ~= "static"', 1, true) ~= nil, "emplace: a static roster row is never bought to drive")
	TW.Emplace = saved or TW.Emplace
end
