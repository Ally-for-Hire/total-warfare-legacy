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

	local function read(path) local f = io.open(root .. path, "r") local s = f:read("*a") f:close() return s end
	local soldier = read("lua/entities/tw_soldier.lua")
	check(soldier:find("if self.TW_Seat then self.TWGoalPos = self.TW_Seat end", 1, true) ~= nil and soldier:find("WEAPONS.tw_hmg", 1, true) ~= nil,
		"emplace: a seated gunner's every order sends him back to his gun, which has its own weapon")
	check(read("lua/tw/sv_expand.lua"):find("TW.Emplace.PostGone(post)", 1, true) ~= nil and read("lua/tw/sv_strike.lua"):find("TW.Emplace.Wreck(pos)", 1, true) ~= nil,
		"emplace: a fallen post takes its emplacements, a blast wrecks the ones it hits")
	check(read("lua/autorun/tw_total_warfare.lua"):find('Server("sv_emplace.lua")', 1, true) ~= nil, "emplace: the loader loads it")
	TW.Emplace = saved or TW.Emplace
end
