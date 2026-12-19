-- Emplacements (sv_emplace.lua): what a post builds next, who mans it, where a mortar fires, and the wiring that pins a
-- gunner, takes a fallen post's emplacements with it and lets a blast wreck them.
return function(check, root)
	local saved = TW.Emplace
	TW.Emplace = nil
	dofile(root .. "lua/tw/sv_emplace.lua")
	local em = TW.Emplace

	-- Guns sit on a mount on the ground, never float: every prop kind's layout stands its weapon on a part
	-- (sv_emplace_parts.lua), and a tilted gun rests on it
	local savedParts = TW.EmplaceParts
	dofile(root .. "lua/tw/sv_emplace_parts.lua")
	local mounted = true
	for kind, def in pairs(em.KINDS) do
		if not def.Dupe then
			local weapon
			for _, part in ipairs(TW.EmplaceParts.Layout(kind, "rebels", 1, function() return true end)) do
				if part.Weapon then weapon = part end
			end
			if not (weapon and weapon.On) then mounted = false end
		end
	end
	TW.EmplaceParts = savedParts
	check(mounted, "emplace: every gun kind has a mount to sit on")
	local level = em.Bottom(Vector(-16, -7, -6), Vector(35, 4, 8), 0)
	check(math.abs(level - 6) < 1e-6, "emplace: a level gun's origin sits its lowest point above the mount")
	local tube = em.Bottom(Vector(-5, -5, -30), Vector(5, 5, 30), -60)
	check(tube > 15 and tube < 20, "emplace: a tube tilted up rests on its lower end (" .. tube .. ")")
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
	check(em.PickGunner({ man({ TW_Seat = {} }), rifle }, {}) == rifle, "emplace: a seated member (a colony worker) is never taken for a gun")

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
	-- SAM sites: built first once a side has seen hostile aircraft, never by a horde; fire at the nearest hostile aircraft
	check(em.NestsFor({ "mg" }, {}, true)[1] == "aa" and #em.NestsFor({ "mg" }, {}, true) == 2 and #em.NestsFor({}, {}, true) == 0
		and #em.NestsFor({ "aa", "mg" }, {}, true) == 2 and #em.NestsFor({ "mg" }, {}, false) == 1,
		"emplace: a side that has seen hostile aircraft builds a SAM site first (once); a horde none; no aircraft, no SAM")
	em.AirSeen.side = 100
	check(em.AirThreat("side", 100 + em.AIR_MEMORY - 1) and not em.AirThreat("side", 100 + em.AIR_MEMORY + 1) and not em.AirThreat("other", 100),
		"emplace: an aircraft sighting is remembered AIR_MEMORY s")
	em.AirSeen.side = nil
	local site = { x = 0, y = 0, z = 0 }
	local heli, friendHeli, tank, farJet, nearJet = { P = { x = 3000, y = 0, z = 1500 }, H = true, A = true }, { P = { x = 500, y = 0, z = 900 }, A = true },
		{ P = { x = 200, y = 0, z = 0 }, H = true }, { P = { x = em.AA_RANGE + 100, y = 0, z = 0 }, H = true, A = true }, { P = { x = 2000, y = 0, z = 800 }, H = true, A = true }
	local function hostile(t) return t.H end
	local function air(p) for _, t in ipairs({ heli, friendHeli, farJet, nearJet }) do if t.P == p then return true end end return false end
	check(em.AATarget(site, { heli, friendHeli, tank, farJet, nearJet }, hostile, air) == nearJet and em.AATarget(site, { tank, friendHeli, farJet }, hostile, air) == nil,
		"emplace: a SAM site fires at the nearest hostile aircraft in range (no friend, no ground vehicle, none out of range)")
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
	check(read("lua/tw/sv_expand.lua"):find("TW.Emplace.PostGone(post)", 1, true) ~= nil and read("lua/tw/sv_strike.lua"):find("TW.Works.Wreck(pos)", 1, true) ~= nil and TW.Emplace.Wreck == nil,
		"emplace: a fallen post takes its emplacements, a blast wrecks the ones it hits")
	local src = read("lua/tw/sv_emplace.lua")
	check(src:find("if #nests > 0 and Em.CrewAt(post, fort, expand) then", 1, true) ~= nil and src:find("fort.Crew(inf.Squads", 1, true) ~= nil,
		"emplace: engineers: a post builds or rebuilds an emplacement only while a work crew of its side stands at it")
	check(read("lua/autorun/tw_total_warfare.lua"):find('Server("sv_emplace.lua")', 1, true) ~= nil, "emplace: the loader loads it")
	check(read("lua/tw/sv_providers.lua"):find('row.Role ~= "static"', 1, true) ~= nil, "emplace: a static roster row is never bought to drive")
	-- A pasted emplacement (sv_emplace.lua) is frozen in every part once it settles: it never drives.
	local frozenParts = 0
	local function Part() return { IsValid = function() return true end, GetPhysicsObject = function()
		return { IsValid = function() return true end, EnableMotion = function(_, on) if on == false then frozenParts = frozenParts + 1 end end } end } end
	check(TW.Emplace.Freeze({ Part(), Part(), Part() }) == 3 and frozenParts == 3, "emplace: a pasted emplacement is frozen in every part")
	local em = io.open(root .. "lua/tw/sv_emplace.lua", "rb") local emSrc = em:read("*a") em:close()
	check(emSrc:find("Em.Freeze(items)", 1, true) ~= nil, "emplace: a pasted emplacement freezes once it has settled")
	-- a nest is a work (sv_works.lua): its mount shares its flag, a blast reaches it through the registry, a fallen post retires it
	local works, em2 = TW.Works, TW.Emplace
	check(works.Kinds.nest and works.Kinds.nest.Radius == em2.WRECK_R, "emplace: a nest is a work a blast wrecks within WRECK_R")
	local function Gun(x) local g = { Valid = true } g.GetPos = function() return Vector(x, 0, 0) end g.SetNW2Bool = function() end g.Remove = function() g.Valid = false end return g end
	local savedList, whys = em2.List, {}
	hook.Add("TW_WorkLost", "emplace_test", function(_, why) whys[#whys + 1] = why end)
	local hitGun, farGun = Gun(20), Gun(5000)
	em2.List = { { Ent = hitGun }, { Ent = farGun } }
	works.Add("nest", hitGun, {}, nil)
	works.Add("nest", farGun, {}, nil)
	works.Wreck(Vector(0, 0, 0))
	check(not hitGun.Valid and #em2.List == 1 and em2.List[1].Ent == farGun and whys[#whys] == "wrecked", "emplace: a blast through the works destroys the nest it reaches, not the rest")
	local post = {}
	em2.List[1].Post = post
	em2.PostGone(post)
	check(not farGun.Valid and #em2.List == 0 and works.ByEnt[farGun] == nil and whys[#whys] == "retired", "emplace: a fallen post's nests leave the works as retired")
	hook.Remove("TW_WorkLost", "emplace_test")
	-- every part of a nest is the nest's: no shot breaks a crate out from under its gun (a blast wrecks the whole nest
	-- through the works), and a part removed takes the nest down
	check(TW.Emplace.Shield({ TW_Nest = {} }) == true and TW.Emplace.Shield({}) == nil
		and emSrc:find("ent.TW_Nest = rec", 1, true) ~= nil, "emplace: a nest's parts take no damage and each one belongs to the nest")
	em2.List = savedList
	check(emSrc:find('Works.Add("nest", rec.Ent, post', 1, true) and not emSrc:find('SetNW2Bool("TW_Fort"', 1, true) and emSrc:find('Tell("nest_built"', 1, true)
		and not emSrc:find("TW.Notify(", 1, true), "emplace: a nest registers as a work and is told through the voice")
	-- When a post builds (BuildPass): once its wall is as complete as the ground lets it be (a wall is as long as its open
	-- ground, never less than WALL_MIN pieces), toward the nearest enemy when no cell round it is lost.
	do
		if not TW.Fort then
			dofile(root .. "lua/tw/sv_strike.lua")
			dofile(root .. "lua/tw/sv_fort.lua")
		end
		local keep = { TW.Expand, TW.Sectors, TW.Doctrine, TW.Quota, TW.Infantry, TW.BasesHostile, TW.ActiveBases, TW.EmplaceParts, TW.Units, TW.Works, util }
		local owner = { Valid = true, GetPoints = function() return 500 end, SetPoints = function() end, GetFactionName = function() return "x" end }
		local enemy = { Valid = true, GetPos = function() return Vector(4000, 2000, 0) end }
		local post = { Owner = owner, Cell = 5, Pos = Vector(1000, 2000, 0) }
		local squad = { Base = owner, Pos = Vector(1000, 2000, 0), Members = { {} } }
		local outward, layouts, probes = 0, {}, {}
		TW.Expand = { Posts = { post }, POST_R = 500, PER_POST = 6 }
		TW.Sectors = { OutwardYaw = function() return outward end }
		TW.Doctrine = { Of = function() return { Nests = { "mg" } } end }
		TW.Quota = { Free = function() return 500 end }
		TW.Infantry = { Squads = { squad }, Kinds = {} }
		TW.BasesHostile = function(a, b) return a ~= b end
		TW.ActiveBases = function() return { owner, enemy } end
		TW.EmplaceParts = { Layout = function(kind) layouts[#layouts + 1] = kind return { { Role = "gun", Stage = 1 } } end }
		TW.Units = { GroundAt = function(x, y) probes[#probes + 1] = { x, y } return nil end, Wet = function() return false end }
		util = util or {}
		util.IsValidModel = util.IsValidModel or function() return true end
		local fort = TW.Fort
		local function run(plan, standing)
			layouts, probes = {}, {}
			fort.Plans[post] = plan and { Pieces = plan } or nil
			local list = {}
			for i = 1, standing do list[i] = { Valid = true } end
			fort.Pieces[post] = list
			TW.Emplace.BuildPass()
		end
		run({ {}, {}, {} }, 3)
		check(layouts[1] == "mg", "emplace: a post whose wall is as long as its ground allows (3 of 3) builds its nest, not only at 6 pieces")
		check(post.NestWhy == nil, "emplace: a post that starts a nest has nothing to explain")
		run({ {}, {}, {}, {}, {}, {}, {}, {} }, 3)
		check(#layouts == 0, "emplace: opposite: a wall with more ground to cover (3 of 6) is not complete, no nest yet")
		check(post.NestWhy == "cover 3 of 6", "emplace: a post that waits on its wall says how far the wall is (" .. tostring(post.NestWhy) .. ")")
		run({ {}, {}, {}, {}, {}, {}, {}, {} }, 6)
		check(layouts[1] == "mg", "emplace: a full wall builds the nest")
		run(nil, 0)
		check(#layouts == 0, "emplace: a post whose cover was never planned builds no nest")
		outward = nil
		run({ {}, {} }, 2)
		check(layouts[1] == "mg" and probes[1] and math.abs(probes[1][1] - (1000 + TW.Emplace.KINDS.mg.Out)) < 1e-6 and math.abs(probes[1][2] - 2000) < 1e-6,
			"emplace: a post with no lost cell round it faces the nearest enemy base, as its cover does")
		outward = 90
		run({ {}, {} }, 2)
		check(probes[1] and math.abs(probes[1][1] - 1000) < 1e-3 and math.abs(probes[1][2] - (2000 + TW.Emplace.KINDS.mg.Out)) < 1e-6,
			"emplace: opposite: a lost cell round the post decides the facing")
		TW.Infantry.Squads = {}
		run({ {}, {} }, 2)
		check(#layouts == 0 and post.NestWhy == "no work crew at the post", "emplace: no work crew at the post, no nest, and it says so")
		TW.Infantry.Squads = { squad }
		TW.Doctrine = { Of = function() return { Nests = {} } end }
		run({ {}, {} }, 2)
		check(#layouts == 0 and post.NestWhy == "its doctrine builds no emplacements", "emplace: a doctrine with no emplacements builds none, and says so")
		TW.Expand, TW.Sectors, TW.Doctrine, TW.Quota, TW.Infantry, TW.BasesHostile, TW.ActiveBases, TW.EmplaceParts, TW.Units, TW.Works, util = unpack(keep, 1, 11)
		fort.Plans[post], fort.Pieces[post] = nil, nil
	end
	-- A model with no cached answer is not loaded inside the build's tick: util.IsValidModel loads a cold model (1-5 s on
	-- a dedicated server; one emplacement pass took 1.4 s on gm_flatgrass). It counts as absent for that pass and a job
	-- asks the engine; the next pass uses the answer.
	do
		local realUtil, realJob, fortWas = util, TW.Job, TW.Fort
		local asked, job = 0, nil
		util = setmetatable({ IsValidModel = function() asked = asked + 1 return true end }, { __index = realUtil })
		TW.Job = function(_, fn) job = fn end
		TW.Fort = { Valid = {} }
		TW.Fort.Installed = function(m) local v = util.IsValidModel(m) TW.Fort.Valid[m] = v return v end
		local first = TW.Emplace.Known("models/x/cold.mdl")
		local askedNow = asked
		if job then job() end
		local second = TW.Emplace.Known("models/x/cold.mdl")
		util, TW.Job, TW.Fort = realUtil, realJob, fortWas
		check(first == false and askedNow == 0 and job ~= nil, "emplace: a model with no answer yet is not loaded in the build's tick (asked " .. askedNow .. ")")
		check(second == true and asked == 1, "emplace: the job's answer is used on the next pass (asked " .. asked .. ")")
	end
	TW.Emplace = saved or TW.Emplace
end
