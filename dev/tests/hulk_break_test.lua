-- Wreck hulks (sv_memory.lua, sv_acf_memory.lua, sv_unit_route.lua): hit points from mass and their clamps, damage that
-- accumulates to one break, removals that count as a break only when nothing of this mod's own caused them, and the
-- route avoidance. Engine calls are mocked just far enough; every mock is put back at the end.
return function(check, root)
	local saved = { Color = Color, cvars = cvars, net = net, file = file, util = util, ents = ents, game = game, EffectData = EffectData,
		Count = table.Count, Regions = TW.Regions, Campaign = TW.Campaign, Hulks = rawget(TW.CV, "MemoryHulks"), Enabled = rawget(TW.CV, "Memory"),
		M = TW.Memory, timerSimple = timer.Simple }
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	cvars = { AddChangeCallback = function() end }
	net = nil
	table.Count = table.Count or function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	TW.Memory = nil
	dofile(root .. "lua/tw/sh_memory.lua")
	local mValue = TW.Memory

	local decals, effects, removedCount, files = 0, 0, 0, {}
	file = { Exists = function() return false end, CreateDir = function() end, Delete = function() end, Rename = function() end,
		Write = function(p, text) files[p] = text end, Read = function(p) return files[p] end }
	game = { GetMap = function() return "gm_test" end, SinglePlayer = function() return false end }
	util = setmetatable({ TableToJSON = function() return "{json}" end, JSONToTable = function() return {} end, IsValidModel = function() return true end,
		TraceLine = function(t) return { Hit = true, HitPos = Vector(t.start.x, t.start.y, 0), HitNormal = Vector(0, 0, 1) } end,
		Decal = function() decals = decals + 1 end, Effect = function() effects = effects + 1 end }, { __index = saved.util })
	EffectData = function() return { SetOrigin = function() end } end
	local capCV = { GetInt = function() return 10 end }
	TW.CV.MemoryHulks = capCV
	TW.CV.Memory = { GetBool = function() return true end }
	TW.Regions = { At = function() return nil end }
	TW.Campaign = { Roster = { Day = 2 } }
	local mass = 4000
	local ents0 = ents
	ents = { Create = function()
		local e = { Valid = true }
		function e:SetModel(m) self.Model = m end
		function e:SetPos(p) self.Pos = p end
		function e:SetAngles(a) self.Ang = a end
		function e:Spawn() end
		function e:GetPhysicsObject() return { EnableMotion = function() end, GetMass = function() return mass end } end
		function e:SetColor() end
		function e:SetNW2String() end
		function e:BoundingRadius() return 50 end
		function e:GetPos() return self.Pos end
		function e:Remove() self.Valid = false removedCount = removedCount + 1 end
		return e
	end, FindByClass = ents0 and ents0.FindByClass or function() return {} end }
	player = player or { GetAll = function() return {} end }
	CurTime = CurTime or function() return 0 end
	dofile(root .. "lua/tw/sv_memory.lua")
	mValue.Loaded = true
	mValue.Hulks, mValue.Chronicle, mValue.Scars, mValue.Suspended = {}, {}, {}, false
	local function Fire(name, ...) return hook.GetTable()[name].TW_Memory(...) end
	local function Lay(x) return mValue.Hulk("models/props_c17/oildrum001.mdl", Vector(x, 0, 0), Angle(0, 0, 0), { Kind = "wreck", Day = 1, Side = "A", Unit = "U" }) end
	local function Broken()
		local n = 0
		for _, e in ipairs(mValue.Chronicle) do if e.Kind == "event" and e.Unit == "hulk_broken" then n = n + 1 end end
		return n
	end

	-- Hit points from mass ---------------------------------------------------------------------------------------
	local lightest, heaviest = mValue.HulkHP(0), mValue.HulkHP(1e9)
	check(lightest > 0 and heaviest > lightest, "hulk: hit points are clamped between a positive floor and a higher ceiling")
	check(mValue.HulkHP(-50) == lightest and mValue.HulkHP(0 / 0) == lightest and mValue.HulkHP(nil) == lightest and mValue.HulkHP("9000") == lightest and mValue.HulkHP({}) == lightest,
		"hulk: a mass that is not a sound number counts as the lightest")
	check(mValue.HulkHP(math.huge) == heaviest and mValue.HulkHP(-math.huge) == lightest, "hulk: an infinite mass stays inside the clamp")
	local prev, rising = 0, true
	for kg = 0, 20000, 250 do
		local hp = mValue.HulkHP(kg)
		rising = rising and hp >= prev and hp >= lightest and hp <= heaviest
		prev = hp
	end
	check(rising and mValue.HulkHP(4000) > lightest and mValue.HulkHP(4000) < heaviest, "hulk: hit points grow with mass inside the clamp")

	local hulk = Lay(100)
	check(hulk and hulk.TW_HulkMaxHP == mValue.HulkHP(mass) and hulk.TW_HulkHP == hulk.TW_HulkMaxHP, "hulk: a laid hulk carries its hit points from its mass")

	-- Damage accumulates to one break ------------------------------------------------------------------------------
	local max = hulk.TW_HulkMaxHP
	check(mValue.DamageHulk(hulk, max * 0.4, nil) == false and hulk.TW_HulkHP == max - max * 0.4 and hulk.Valid and #mValue.Hulks == 1, "hulk: a hit takes hit points off and does not break it")
	for _, bad in ipairs({ 0, -10, 0 / 0, "5", {}, true }) do mValue.DamageHulk(hulk, bad, nil) end
	check(hulk.TW_HulkHP == max - max * 0.4, "hulk: damage that is zero, negative, NaN or not a number does nothing")
	check(mValue.DamageHulk(hulk, max * 0.4, nil) == false and hulk.Valid, "hulk: damage accumulates across hits")
	local decalsBefore, effectsBefore = decals, effects
	Fire("EntityTakeDamage", hulk, { GetDamage = function() return max * 0.3 end, GetAttacker = function() return nil end })
	check(not hulk.Valid and hulk.TW_HulkBroken and #mValue.Hulks == 0 and removedCount == 1, "hulk: damage past zero breaks it and takes it out of the list")
	-- the scar is a kept place each client draws, not an engine decal (owner, level 6: FOUNDATIONS "Level 6 finished")
	check(Broken() == 1 and effects == effectsBefore + 1 and decals == decalsBefore and #mValue.Scars == 1 and mValue.IsDirty, "hulk: a break leaves one chronicle line, one blast, one kept scar (no engine decal) and marks memory dirty")
	local entry = mValue.Chronicle[#mValue.Chronicle]
	check(entry.Kind == "event" and entry.Unit == "hulk_broken" and entry.Side == "", "hulk: the chronicle entry is the hulk_broken event")
	check(mValue.DamageHulk(hulk, 99999, nil) == false, "hulk: a broken hulk takes no more damage")
	Fire("EntityRemoved", hulk)
	Fire("EntityTakeDamage", hulk, { GetDamage = function() return 99999 end, GetAttacker = function() return nil end })
	check(Broken() == 1 and effects == effectsBefore + 1, "hulk: its own removal after the break does not count it twice")

	local crushed = Lay(200)
	check(mValue.DamageHulk(crushed, math.huge, nil) == true and Broken() == 2, "hulk: an infinite hit still breaks it exactly once")
	local bystander = { Valid = true, GetDamage = nil }
	check(Fire("EntityTakeDamage", bystander, { GetDamage = function() error("must not be read") end }) == nil, "hulk: damage to anything else is ignored")

	-- Removed by something else -------------------------------------------------------------------------------------
	capCV.GetInt = function() return 1 end
	local first, second = Lay(300), Lay(400)
	check(#mValue.Hulks == 1 and not first.Valid and first.TW_HulkQuiet and second.Valid, "hulk: past the cap the oldest is trimmed")
	local broken = Broken()
	Fire("EntityRemoved", first)
	check(Broken() == broken and not first.TW_HulkBroken, "hulk: a hulk removed by trimming does not count as broken")
	capCV.GetInt = function() return 10 end
	mValue.Suspended = true
	local third = Lay(500)
	Fire("EntityRemoved", third)
	check(Broken() == broken and not third.TW_HulkBroken, "hulk: removals during a cleanup or shutdown do not count as broken")
	mValue.Suspended = false
	Fire("EntityRemoved", second)
	check(Broken() == broken + 1 and second.TW_HulkBroken and #mValue.Hulks == 1, "hulk: a hulk removed by anything else counts as broken")
	Fire("EntityRemoved", second)
	check(Broken() == broken + 1, "hulk: a removal counts once")
	Fire("EntityRemoved", { Valid = true })
	check(Broken() == broken + 1, "hulk: the removal of anything else is ignored")
	mValue.Clear()
	check(Broken() == 0 and #mValue.Hulks == 0, "hulk: clearing the memory removes hulks without breaking them")
	capCV.GetInt = function() return 10 end

	-- Route avoidance ----------------------------------------------------------------------------------------------
	mValue.Hulks = {}
	local near, far = Lay(1000), Lay(9000)
	local gone = Lay(2000)
	gone.Valid = false
	local avoid = {}
	local added = mValue.HulkAvoid(Vector(0, 0, 0), 200, avoid)
	local r = 50 + 200 * 0.6
	check(added == 1 and #avoid == 1 and avoid[1][1].x == 1000 and avoid[1][2] == r * r and avoid[1][3] > 0 and avoid[1][4] == true,
		"hulk avoid: one flat circle per standing hulk near the start, wide enough for the hull; far and removed hulks add none")
	added = mValue.HulkAvoid(Vector(9000, 0, 0), 100, avoid)
	check(added == 1 and #avoid == 2 and avoid[2][1].x == 9000 and avoid[2][2] == (50 + 60) ^ 2, "hulk avoid: appends to the caller's table and keeps what it held")
	mValue.Hulks = {}
	for i = 1, 25 do Lay(i * 10) end
	avoid = {}
	added = mValue.HulkAvoid(Vector(0, 0, 0), 150, avoid)
	check(added == #avoid and added > 0 and added < 25, "hulk avoid: at most a few hulks, so a route solve stays cheap (" .. added .. ")")
	check(mValue.HulkAvoid(Vector(0, 0, 0), 150, {}) == added and mValue.HulkAvoid(Vector(1e6, 1e6, 0), 150, {}) == 0, "hulk avoid: the same query gives the same answer, and distant hulks add nothing")

	-- ACF damage ----------------------------------------------------------------------------------------------------
	dofile(root .. "lua/tw/sv_acf_memory.lua")
	DMG_BLAST = DMG_BLAST or 64
	local victim = Lay(0)
	local startHp = victim.TW_HulkHP
	local function Shell(damage, kind) return { Compute = function() return { Damage = damage } end }, { GetType = function() return kind end, GetAttacker = function() return nil end } end
	local result, info = Shell(100, 1)
	local back = Fire("ACF_OnDamageEntity", victim, result, info)
	check(back == nil and victim.TW_HulkHP == startHp - 100, "hulk acf: the damage ACF computes is taken off, and the listener returns nothing")
	result, info = Shell(100, DMG_BLAST)
	Fire("ACF_OnDamageEntity", victim, result, info)
	check(victim.TW_HulkHP == startHp - 110, "hulk acf: a blast reaches a solid part at a tenth of its damage (" .. tostring(startHp - victim.TW_HulkHP) .. ")")
	Fire("ACF_OnDamageEntity", { Valid = true }, Shell(1e9, 1))
	Fire("ACF_OnDamageEntity", victim, nil, nil)
	check(victim.Valid and victim.TW_HulkHP == startHp - 110, "hulk acf: other entities and a missing result are ignored")
	local before = Broken()
	result, info = Shell(1e9, 1)
	Fire("ACF_OnDamageEntity", victim, result, info)
	Fire("ACF_OnDamageEntity", victim, result, info)
	check(not victim.Valid and Broken() == before + 1, "hulk acf: ACF damage breaks a hulk exactly once")

	-- The hulk's model: the largest part that is a real drawn model, never a generated plate's placeholder.
	local function Part(class, model, size, isPlayer, alpha)
		return { Valid = true, IsPlayer = function() return isPlayer or false end, GetNoDraw = function() return false end,
			GetClass = function() return class end, GetModel = function() return model end,
			GetColor = function() return { r = 255, g = 255, b = 255, a = alpha or 255 } end,
			OBBMaxs = function() return Vector(size, size, size) end, OBBMins = function() return Vector(0, 0, 0) end }
	end
	local hull = Part("prop_physics", "models/hull.mdl", 100)
	local plate = Part("starfall_prop", "models/error.mdl", 900)
	local errorProp = Part("prop_physics", "models/Error.mdl", 800)
	local rider = Part("player", "models/player.mdl", 950, true)
	local wheel = Part("prop_physics", "models/hunter/misc/sphere1x1.mdl", 700, false, 0) -- a chassis wheel, hidden by alpha
	check(mValue.HulkPart({ plate, errorProp, hull, rider }) == hull, "hulk part: plates, error models and players are passed over for the real hull")
	check(mValue.HulkPart({ wheel, hull }) == hull, "hulk part: a part drawn fully transparent (a hidden wheel) is never the hulk")
	check(mValue.HulkPart({ plate, errorProp }) == nil and mValue.HulkPart(nil) == nil, "hulk part: no real part, no hulk")

	-- Sight: a hulk across the line blocks it (the anti-armour sight passes through props, not through hulks).
	util.IntersectRayWithOBB = function(start, delta, origin, _, mins, maxs) -- axis-aligned slab test, angles ignored
		local t0, t1 = 0, 1
		for _, axis in ipairs({ "x", "y", "z" }) do
			local lo, hi, s, d = origin[axis] + mins[axis], origin[axis] + maxs[axis], start[axis], delta[axis]
			if d == 0 then
				if s < lo or s > hi then return nil end
			else
				local a, b = (lo - s) / d, (hi - s) / d
				if a > b then a, b = b, a end
				t0, t1 = math.max(t0, a), math.min(t1, b)
				if t0 > t1 then return nil end
			end
		end
		return start + delta * t0, nil, t0
	end
	local function Wreck(x, y)
		return { Ent = { Valid = true, WorldSpaceCenter = function() return Vector(x, y, 40) end, BoundingRadius = function() return 80 end,
			GetPos = function() return Vector(x, y, 0) end, GetAngles = function() return Angle and Angle(0, 0, 0) or {} end,
			OBBMins = function() return Vector(-60, -40, 0) end, OBBMaxs = function() return Vector(60, 40, 80) end } }
	end
	mValue.Hulks = {}
	check(mValue.HulkBlocks(Vector(0, 0, 40), Vector(1000, 0, 40)) == false, "hulk sight: no hulks, nothing blocks")
	mValue.Hulks = { Wreck(500, 300), Wreck(500, 0) }
	check(mValue.HulkBlocks(Vector(0, 0, 40), Vector(1000, 0, 40)) == true, "hulk sight: a hulk across the line blocks it")
	check(mValue.HulkBlocks(Vector(0, 0, 40), Vector(300, 0, 40)) == false, "hulk sight: one beyond the target does not")
	check(mValue.HulkBlocks(Vector(0, 0, 200), Vector(1000, 0, 200)) == false, "hulk sight: a line passing over it is clear")
	mValue.Hulks = {}

	for _, name in ipairs({ "TW_RegionLost", "TW_RegionTaken", "TW_PostFell", "TW_AssaultEnded", "TW_SquadWiped", "TW_Breach", "TW_DayEnded", "ShutDown", "PlayerInitialSpawn", "InitPostEntity",
		"PostCleanupMap", "PreCleanupMap", "EntityTakeDamage", "EntityRemoved", "ACF_PreExplodeAmmo", "ACF_OnDamageEntity", "TW_UnitDied" }) do hook.Remove(name, "TW_Memory") end
	for _, name in ipairs({ "TW_MemorySave", "TW_MemoryPublish" }) do timer.Remove(name) end
	Color, cvars, net, file, util, ents, game, EffectData = saved.Color, saved.cvars, saved.net, saved.file, saved.util, saved.ents, saved.game, saved.EffectData
	table.Count, TW.Regions, TW.Campaign = saved.Count, saved.Regions, saved.Campaign
	TW.CV.MemoryHulks, TW.CV.Memory = saved.Hulks, saved.Enabled
	TW.Memory = saved.M
end
