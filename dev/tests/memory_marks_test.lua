-- Battlefield memory, living-world parts (sh_memory.lua, sv_memory.lua, sv_field.lua, sv_nav.lua, sv_vnav.lua): a place that
-- earns its name gets one frozen marker (its model chosen by the dominant history, capped, saved with the map, laid again
-- after a cleanup), and the remembered heat is laid on the field's "old" channel at load so route planners price it.
-- Engine calls are mocked just far enough; every mock is put back at the end.
return function(check, root)
	local saved = { Color = Color, cvars = cvars, net = net, file = file, util = util, ents = ents, game = game, Count = table.Count, Notify = TW.Notify,
		Regions = TW.Regions, Campaign = TW.Campaign, Enabled = rawget(TW.CV, "Memory"), Hulks = rawget(TW.CV, "MemoryHulks"), M = TW.Memory, Debris = COLLISION_GROUP_DEBRIS,
		Safe = TW.InAnySafeZone, player = player, timerSimple = timer.Simple, Water = CONTENTS_WATER, Ch = TW.Field.Ch, EffectData = EffectData }
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	cvars = { AddChangeCallback = function() end }
	net = nil
	COLLISION_GROUP_DEBRIS = 1
	timer.Simple = function(_, fn) fn() end -- the marker is laid a moment after the naming
	table.Count = table.Count or function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	TW.Memory = nil
	dofile(root .. "lua/tw/sh_memory.lua")
	local mValue = TW.Memory
	local field = TW.Field

	-- Models ------------------------------------------------------------------------------------------------------
	local gravesValue = { ["models/props_c17/gravestone001a.mdl"] = true, ["models/props_c17/gravestone002a.mdl"] = true, ["models/props_c17/gravestone003a.mdl"] = true,
		["models/props_c17/gravestone004a.mdl"] = true }
	local pole = "models/props_c17/signpole001.mdl"
	local graves, poles, stable = true, true, true
	for i = 1, 40 do
		local region = "R" .. i
		local wreck, cookoff = mValue.MarkModel("wreck", region), mValue.MarkModel("cookoff", region)
		graves = graves and gravesValue[wreck] == true and gravesValue[cookoff] == true
		stable = stable and wreck == mValue.MarkModel("wreck", region) and cookoff == mValue.MarkModel("cookoff", region)
		for _, kind in ipairs({ "region", "post", "assault" }) do poles = poles and mValue.MarkModel(kind, region) == pole end
	end
	check(graves and poles, "marks: places of lost armour get a gravestone, places of changed hands and forward posts a pole")
	check(stable, "marks: the same region always gets the same model")
	check(mValue.MarkModel("dragons", "A1") == nil and mValue.MarkModel(nil, "A1") == nil and mValue.MarkModel({}, "A1") == nil, "marks: an unknown kind has no model")
	check(mValue.MARKERS_MAX == 8, "marks: at most eight per map")

	-- Hostile saved data ------------------------------------------------------------------------------------------
	local nan = 0 / 0
	local function Mark(over)
		local m = { M = pole, X = 10, Y = 20, Z = 30, W = 90, R = "C2" }
		for k, v in pairs(over or {}) do m[k] = v end
		return m
	end
	local clean = mValue.Clean({ Marks = { Mark() } })
	check(#clean.Marks == 1 and clean.Marks[1].M == pole and clean.Marks[1].X == 10 and clean.Marks[1].W == 90 and clean.Marks[1].R == "C2", "marks: a marker record survives Clean")
	local bad = mValue.Clean({ Marks = { Mark({ M = "models/props_c17/oildrum001.mdl" }), Mark({ M = "../etc/passwd.mdl" }), Mark({ M = 5 }), Mark({ X = nan }),
		Mark({ Y = 1e9 }), Mark({ Z = math.huge }), Mark({ R = "" }), Mark({ R = string.rep("R", 40) }), Mark({ R = 7 }), "text", 7, true }, Chronicle = {}, Regions = {} })
	check(#bad.Marks == 0, "marks: a record with a model of ours missing, a bad position or a bad name is dropped (" .. #bad.Marks .. " kept)")
	local wild = mValue.Clean({ Marks = { Mark({ W = 1e9 }), Mark({ W = nan, R = "C3" }), Mark({ W = "a", R = "C4" }) } })
	check(#wild.Marks == 3 and wild.Marks[1].W <= 360 and wild.Marks[2].W == 0 and wild.Marks[3].W == 0, "marks: a yaw is clamped or zeroed")
	local twice = mValue.Clean({ Marks = { Mark(), Mark({ X = 99 }) } })
	check(#twice.Marks == 1 and twice.Marks[1].X == 10, "marks: one marker per region")
	local many = { Marks = {} }
	for i = 1, 200 do many.Marks[i] = Mark({ R = "R" .. i }) end
	check(#mValue.Clean(many).Marks == mValue.MARKERS_MAX, "marks: a save cannot hold more than the cap")
	local old = mValue.Clean({ Chronicle = { { Kind = "wreck", X = 1, Y = 2, Z = 3 } }, Regions = { { R = "A1", X = 1, Y = 1, H = { wreck = 3 } } }, Hulks = {}, Scars = { { x = 1, y = 2, z = 3 } } })
	check(old and #old.Chronicle == 1 and #old.Regions == 1 and old.Regions[1].H.wreck == 3 and #old.Scars == 1 and type(old.Marks) == "table" and #old.Marks == 0,
		"marks: a save made before markers existed loads unchanged, with no markers")

	-- Server side, engine mocked ------------------------------------------------------------------------------------
	local store, files, removed, made, humans = nil, {}, 0, {}, {}
	file = { Exists = function() return false end, CreateDir = function() end, Delete = function(p) files[p] = nil end, Rename = function() end,
		Write = function(p, text) files[p] = text end, Read = function(p) return files[p] end }
	game = { GetMap = function() return "gm_test" end, SinglePlayer = function() return false end }
	local traceHit = true
	util = setmetatable({ TableToJSON = function(t) store = t return "{json}" end, JSONToTable = function() return store end, IsValidModel = function() return true end,
		TraceLine = function(t) return { Hit = traceHit, HitPos = Vector(t.start.x, t.start.y, 0), HitNormal = Vector(0, 0, 1) } end, Decal = function() end,
		PointContents = function() return 0 end }, { __index = saved.util })
	TW.CV.Memory = { GetBool = function() return true end }
	TW.CV.MemoryHulks = { GetInt = function() return 10 end }
	TW.Notify = function() end
	TW.InAnySafeZone = function() return nil end
	TW.Campaign = { Roster = { Day = 2 } }
	local current = "C2"
	local regionPos = Vector(500, 600, 0)
	TW.Regions = { At = function() return { GetName = function() return current end, GetPos = function() return regionPos end, IsValid = function() return true end } end }
	player = { GetAll = function() return humans end, GetHumans = function() return humans end }
	local ents0 = ents
	ents = { GetAll = function() return {} end, Create = function()
		local e = { Valid = true, Collision = nil, Frozen = false }
		function e:SetModel(m) self.Model = m end
		function e:SetPos(p) self.Pos = p end
		function e:SetAngles(a) self.Ang = a end
		function e:Spawn() end
		function e:GetPhysicsObject() return { EnableMotion = function(_, on) e.Frozen = not on end } end
		function e:SetCollisionGroup(g) self.Collision = g end
		function e:SetColor() end
		function e:SetNW2String(k, v) self.Nw = { k, v } end
		function e:BoundingRadius() return 20 end
		function e:GetPos() return self.Pos end
		function e:Remove() self.Valid = false removed = removed + 1 end
		made[#made + 1] = e
		return e
	end, FindByClass = ents0 and ents0.FindByClass or function() return {} end, FindInSphere = function() return {} end }
	CurTime = CurTime or function() return 0 end
	dofile(root .. "lua/tw/sv_memory.lua")
	TW.Memory.PROPS = true -- these tests drive the hulk, mark and ruin code, which TW no longer uses live
	dofile(root .. "lua/tw/sv_memory_ruins.lua")
	mValue.Loaded = true
	mValue.Chronicle, mValue.Regions, mValue.Hulks, mValue.Scars, mValue.Marks, mValue.Held, mValue.Suspended = {}, {}, {}, {}, {}, {}, false
	mValue.Ruins = {}
	local function Fire(name, ...) return hook.GetTable()[name].TW_Memory(...) end
	local function Heat(name, kind, times)
		current = name
		for _ = 1, times do mValue.Record(kind, regionPos, { Side = "Combine", Unit = "MBT", Foe = "Rebels MBT" }) end
	end

	Heat("C2", "wreck", mValue.HEAT_NAME - 1)
	check(#mValue.Marks == 0 and #made == 0, "marks: an unnamed place gets none")
	Heat("C2", "wreck", 1)
	local mark = mValue.Marks[1]
	check(mValue.Regions.C2.N and #mValue.Marks == 1 and mark.Ent.Valid and made[1] == mark.Ent, "marks: the place that earns its name gets one marker")
	check(mark.Ent.Model == mValue.MarkModel("wreck", "C2") and gravesValue[mark.Ent.Model], "marks: a place named for wrecks gets a gravestone (" .. tostring(mark.Ent.Model) .. ")")
	check(mark.Ent.Frozen and mark.Ent.Collision == COLLISION_GROUP_DEBRIS and mark.Ent.TW_Mark and mark.Ent.PhysgunDisabled and mark.Ent.DoNotDuplicate and mark.Ent.CanTool() == false
		and mark.Ent.Nw[1] == "TW_Mark" and mark.Ent.Nw[2] == "C2", "marks: frozen, debris collision, no physgun or tool, and labelled with its region")
	check(mark.Rec.R == "C2" and mark.Rec.X >= 500 - 200 and mark.Rec.X <= 500 + 200 and mark.Rec.Z == 0, "marks: the marker stands near the region's heart on the traced ground")
	Heat("C2", "wreck", 20)
	check(#mValue.Marks == 1 and #made == 1, "marks: a named place is marked once")
	check(hook.GetTable().EntityTakeDamage.TW_MemoryMark(mark.Ent, {}) == true and hook.GetTable().EntityTakeDamage.TW_MemoryMark({ Valid = true }, {}) == nil, "marks: a marker takes no damage, other things are left alone")

	-- Where it may stand
	local function Name(region, kind) Heat(region, kind, mValue.HEAT_NAME) end
	TW.InAnySafeZone = function() return {} end
	Name("D3", "cookoff")
	check(#mValue.Marks == 1 and mValue.Regions.D3.N, "marks: never inside a base safe zone (the place is still named)")
	TW.InAnySafeZone = function() return nil end
	traceHit = false
	Name("E4", "cookoff")
	check(#mValue.Marks == 1 and mValue.Regions.E4.N, "marks: no ground found, no marker")
	traceHit = true
	local standing = { Valid = true, IsBot = function() return false end, GetPos = function() return Vector(500, 600, 0) end }
	humans = { standing }
	Name("F5", "cookoff")
	local beside = mValue.Marks[2] and mValue.Marks[2].Rec
	check(beside and (beside.X - 500) ^ 2 + (beside.Y - 600) ^ 2 >= 128 * 128, "marks: never on a human player (it stands clear of one at the region's heart)")
	humans = { { Valid = true, IsBot = function() return true end, GetPos = function() return Vector(500, 600, 0) end } }
	Name("G6", "cookoff")
	local atHeart = mValue.Marks[3] and mValue.Marks[3].Rec
	check(atHeart and atHeart.X == 500 and atHeart.Y == 600 and gravesValue[mValue.Marks[3].Ent.Model], "marks: a bot does not block the ground, and a cook-off place gets a gravestone")
	humans = {}
	local wet = util.PointContents
	util.PointContents = function() return 1 end
	CONTENTS_WATER = 1
	Name("H7", "post")
	check(#mValue.Marks == 3, "marks: never in water")
	CONTENTS_WATER = saved.Water
	util.PointContents = wet
	TW.CV.Memory = { GetBool = function() return false end }
	check(mValue.Mark("Z9", regionPos, "post") == nil, "marks: memory switched off, no marker")
	TW.CV.Memory = { GetBool = function() return true end }
	Name("I8", "post")
	check(#mValue.Marks == 4 and mValue.Marks[4].Ent.Model == pole, "marks: a place named for a fallen post gets a pole")

	-- The cap, removal, files
	local firstEnt = mValue.Marks[1].Ent
	local before = removed
	for i = 1, 12 do mValue.Mark("Q" .. i, regionPos, "region") end
	check(#mValue.Marks == mValue.MARKERS_MAX and not firstEnt.Valid and firstEnt.TW_MarkQuiet and removed > before, "marks: past the cap the oldest is removed (" .. #mValue.Marks .. " left)")
	check(mValue.Marks[#mValue.Marks].Rec.R == "Q12", "marks: the newest is kept")
	local count = #mValue.Marks
	local chronicle = #mValue.Chronicle
	Fire("EntityRemoved", firstEnt)
	check(#mValue.Marks == count and #mValue.Chronicle == chronicle, "marks: removing one this file retired is not counted as anything")
	mValue.Suspended = true
	Fire("EntityRemoved", mValue.Marks[1].Ent)
	check(#mValue.Marks == count, "marks: a cleanup or shutdown does not drop them")
	mValue.Suspended = false
	local victim = mValue.Marks[#mValue.Marks]
	victim.Ent:Remove()
	Fire("EntityRemoved", victim.Ent)
	check(#mValue.Marks == count - 1 and #mValue.Chronicle == chronicle, "marks: one a player removes is simply gone, with no chronicle line")

	check(mValue.Save() == true and type(store.Marks) == "table" and #store.Marks == #mValue.Marks and store.Marks[1].R == mValue.Marks[1].Rec.R and store.Marks[1].Ent == nil,
		"marks: a save holds the marker records and no entities")
	local expect, models = #mValue.Marks, {}
	for i, m in ipairs(mValue.Marks) do models[i] = m.Rec.M end
	mValue.Marks, mValue.Regions = {}, {}
	local spawned = #made
	mValue.Load()
	local same = #mValue.Marks == expect
	for i, m in ipairs(mValue.Marks) do same = same and m.Ent and m.Ent.Valid and m.Ent.Model == models[i] and m.Ent.Frozen end
	check(same and #made == spawned + expect, "marks: a load lays the saved markers again")
	local ents1 = {}
	for i, m in ipairs(mValue.Marks) do ents1[i] = m.Ent end
	mValue.Restore()
	local replaced = #mValue.Marks == expect
	for i, m in ipairs(mValue.Marks) do replaced = replaced and m.Ent ~= ents1[i] and not ents1[i].Valid and m.Ent.Valid end
	check(replaced, "marks: a restore after a cleanup replaces them without dropping any")

	store.Marks = nil
	mValue.Load()
	check(#mValue.Marks == 0 and #mValue.Chronicle > 0, "marks: an old save without markers loads unchanged and lays none")
	store = { Chronicle = {}, Regions = {}, Hulks = {}, Scars = {}, Marks = "junk" }
	mValue.Load()
	check(#mValue.Marks == 0, "marks: a save whose marker section has the wrong shape loads without markers")

	mValue.Marks = {}
	mValue.Mark("W1", regionPos, "wreck")
	mValue.Clear()
	check(#mValue.Marks == 0 and not made[#made].Valid and not made[#made].TW_HulkBroken, "marks: wiping the memory removes the markers")

	-- Ruins ---------------------------------------------------------------------------------------------------------
	-- A work a blast wrecks (sv_works.lua: TW_WorkLost "wrecked") leaves stock rubble: capped, saved, laid again.
	local rubble = {}
	for _, model in ipairs(mValue.RuinModels or {}) do rubble[model] = true end
	check(#(mValue.RuinModels or {}) == 3 and rubble["models/props_debris/concrete_debris128pile001a.mdl"] and rubble["models/props_debris/concrete_debris128pile001b.mdl"]
		and rubble["models/props_debris/concrete_cornerpile01a.mdl"], "ruins: the rubble is stock HL2 debris")
	check(mValue.RuinModel and mValue.RuinModel(100, 200) == mValue.RuinModel(100, 200) and rubble[mValue.RuinModel(-5, 7)], "ruins: the same spot always gets the same pile")
	local function Ruin(over)
		local r = { M = "models/props_debris/concrete_cornerpile01a.mdl", X = 10, Y = 20, Z = 30, W = 45, K = "cover" }
		for k, v in pairs(over or {}) do r[k] = v end
		return r
	end
	local cleanRuins = mValue.Clean({ Ruins = { Ruin() } }).Ruins or {}
	check(#cleanRuins == 1 and cleanRuins[1].K == "cover" and cleanRuins[1].W == 45 and cleanRuins[1].Z == 30, "ruins: a ruin record survives Clean")
	local badRuins = mValue.Clean({ Ruins = { Ruin({ M = pole }), Ruin({ M = "../x.mdl" }), Ruin({ X = nan }), Ruin({ Z = 1e9 }), Ruin({ K = "castle" }), Ruin({ K = 3 }), "text", 7 } }).Ruins or {}
	check(#badRuins == 0, "ruins: a record with a model not ours, a bad position or an unknown kind is dropped (" .. #badRuins .. " kept)")
	local manyRuins = { Ruins = {} }
	for i = 1, 100 do manyRuins.Ruins[i] = Ruin({ X = i * 300 }) end
	check(#(mValue.Clean(manyRuins).Ruins or {}) == mValue.RUINS_MAX, "ruins: a save cannot hold more than the cap")
	local fixture = dofile(root .. "dev/tests/saves/memory_v1_bigcity.lua")
	local fromOld = mValue.Clean(fixture)
	local sameOld = fromOld and #fixture.Chronicle > 0 and #fromOld.Chronicle == #fixture.Chronicle and #fromOld.Regions == #fixture.Regions and #fromOld.Marks == #fixture.Marks
		and #fromOld.Scars == #fixture.Scars and #fromOld.Hulks == #fixture.Hulks and type(fromOld.Ruins) == "table" and #fromOld.Ruins == 0
	for i, entry in ipairs(fixture.Chronicle) do
		local got = sameOld and fromOld.Chronicle[i]
		sameOld = got and got.Kind == entry.Kind and got.X == entry.X and got.Y == entry.Y and got.Region == entry.Region and got.Day == entry.Day and got.Unit == entry.Unit
	end
	for i, rec in ipairs(fixture.Regions) do sameOld = sameOld and fromOld.Regions[i].R == rec.R end
	for i, mark in ipairs(fixture.Marks) do sameOld = sameOld and fromOld.Marks[i].R == mark.R and fromOld.Marks[i].M == mark.M end
	check(sameOld, "ruins: a real save from before ruins (gm_bigcity, live) loads unchanged, with no ruins")

	local function WorkAt(x, y, kind, yaw)
		local ent = { Valid = true, Pos = Vector(x, y, 50) }
		function ent:GetPos() return self.Pos end
		function ent:GetAngles() return Angle(0, yaw or 0, 0) end
		return { Kind = kind or "cover", Ent = ent }
	end
	local function Lost(work, why) local fn = hook.GetTable().TW_WorkLost and hook.GetTable().TW_WorkLost.TW_Memory if fn then fn(work, why) end end
	local madeBefore = #made
	Lost(WorkAt(1000, 1000), "retired")
	Lost(WorkAt(1000, 1000), "taken")
	Lost(WorkAt(1000, 1000), "gone")
	Lost(WorkAt(1000, 1000, "mine"), "wrecked")
	check(#mValue.Ruins == 0 and #made == madeBefore, "ruins: only a work a blast wrecked leaves rubble, and a mine leaves none")
	Lost(WorkAt(1000, 1000, "cover", 30), "wrecked")
	local ruin = mValue.Ruins[1]
	check(ruin and ruin.Ent.Valid and rubble[ruin.Ent.Model] and ruin.Ent.Frozen and ruin.Ent.Collision == COLLISION_GROUP_DEBRIS and ruin.Ent.TW_Ruin and ruin.Ent.PhysgunDisabled
		and ruin.Ent.DoNotDuplicate and ruin.Ent.CanTool() == false and ruin.Rec.Z == 0 and ruin.Rec.W == 30 and ruin.Rec.K == "cover",
		"ruins: a wrecked wall leaves frozen rubble on the traced ground that blocks nothing and no physgun or tool moves")
	local ruinDamage = hook.GetTable().EntityTakeDamage.TW_MemoryRuin
	check(ruin and ruinDamage and ruinDamage(ruin.Ent, {}) == true and ruinDamage({ Valid = true }, {}) == nil, "ruins: rubble takes no damage, other things are left alone")
	Lost(WorkAt(1050, 1000), "wrecked")
	check(#mValue.Ruins == 1, "ruins: a wall blown apart leaves one pile, not one per piece")
	Lost(WorkAt(3000, 1000, "nest"), "wrecked")
	Lost(WorkAt(5000, 1000, "post"), "wrecked")
	check(#mValue.Ruins == 3, "ruins: a wrecked nest or post leaves rubble too")
	TW.CV.Memory = { GetBool = function() return false end }
	Lost(WorkAt(7000, 1000), "wrecked")
	check(#mValue.Ruins == 3, "ruins: memory switched off, no rubble")
	TW.CV.Memory = { GetBool = function() return true end }
	local oldestRuin = mValue.Ruins[1] and mValue.Ruins[1].Ent
	for i = 1, (mValue.RUINS_MAX or 0) do Lost(WorkAt(10000 + i * 500, -3000), "wrecked") end
	check(oldestRuin and #mValue.Ruins == mValue.RUINS_MAX and not oldestRuin.Valid and oldestRuin.TW_RuinQuiet, "ruins: past the cap the oldest goes, quietly")
	local takenRuin = mValue.Ruins[#mValue.Ruins]
	takenRuin.Ent:Remove()
	hook.GetTable().EntityRemoved.TW_MemoryRuin(takenRuin.Ent)
	check(#mValue.Ruins == mValue.RUINS_MAX - 1, "ruins: one a player removes is simply gone")
	check(mValue.Save() == true and type(store.Ruins) == "table" and #store.Ruins == #mValue.Ruins and store.Ruins[1].Ent == nil, "ruins: a save holds the ruin records and no entities")
	local ruinCount = #mValue.Ruins
	mValue.Ruins = {}
	mValue.Load()
	check(#mValue.Ruins == ruinCount and mValue.Ruins[1].Ent and mValue.Ruins[1].Ent.Valid and mValue.Ruins[1].Ent.Frozen, "ruins: a load lays the saved rubble again")
	-- Rubble never lies inside a standing fort piece (a pile was laid into the wall beside the piece that fell).
	local fortPiece, near = { Valid = true, TW_Fort = true }, {}
	ents.FindInSphere = function() return near end
	near = { fortPiece }
	local ruinsBefore = #mValue.Ruins
	Lost(WorkAt(20000, 9000), "wrecked")
	check(#mValue.Ruins == ruinsBefore, "ruins: no rubble is laid into a standing fort piece")
	local fallen = WorkAt(22000, 9000)
	fallen.Ent.TW_Fort, near = true, { fallen.Ent }
	Lost(fallen, "wrecked")
	check(#mValue.Ruins == ruinsBefore + 1, "ruins: the piece that fell does not keep its own rubble out")
	near = { fortPiece }
	mValue.RestoreRuins()
	check(#mValue.Ruins == 0, "ruins: a remembered pile where a fort piece now stands is not laid again")
	ents.FindInSphere, near = function() return {} end, {}
	store.Ruins = nil
	mValue.Load()
	check(#mValue.Ruins == 0, "ruins: an old save without ruins loads and lays none")
	Lost(WorkAt(1000, 1000), "wrecked")
	local lastRuin = mValue.Ruins[1] and mValue.Ruins[1].Ent
	mValue.Clear()
	check(lastRuin and #mValue.Ruins == 0 and not lastRuin.Valid, "ruins: wiping the memory removes the rubble")

	-- The field ---------------------------------------------------------------------------------------------------
	field.Reset()
	check(field.HalfOf("old") == 1800 and field.OLD_K == field.LOSS_K / 2 and field.Keep.old == nil, "field: the old channel lasts as long as a trap, costs half a loss, and is not a saved kind")
	mValue.Regions = {}
	local function Region(name, x, y, wreck) local rec = mValue.NewRegion(name, x, y) rec.H.wreck = wreck return rec end
	mValue.Regions.A1 = Region("A1", 5000, 5000, 8)
	mValue.Regions.B1 = Region("B1", -9000, 5000, 32)
	mValue.Regions.C1 = Region("C1", 5000, -9000, 4000)
	mValue.Regions.D1 = Region("D1", 0, 9000, 0)
	local now = CurTime()
	check(mValue.SeedField() == 3, "field: every remembered region with heat is laid, none without")
	local low, high, huge, cold = field.At("old", 5000, 5000, now), field.At("old", -9000, 5000, now), field.At("old", 5000, -9000, now), field.At("old", 0, 9000, now)
	check(low > 0 and high > low and cold == 0, "field: the weight rises with the region's heat (" .. low .. " < " .. high .. ")")
	check(math.abs(low - 8 * mValue.OLD_PER_HEAT) < 1e-9 and math.abs(high - 32 * mValue.OLD_PER_HEAT) < 1e-9, "field: weight is heat times OLD_PER_HEAT")
	check(huge == field.MAX, "field: a very hot region is capped at Field.MAX (" .. huge .. ")")
	check(field.At("old", 5000 + 500, 5000, now) > 0 and field.At("old", 5000 + 20000, 5000, now) == 0, "field: the weight covers about a region and no more")
	check(field.At("old", 5000, 5000, now + 1800) < low * 0.51 and field.At("old", 5000, 5000, now + 1800) > low * 0.49, "field: it halves over 1800 s")
	mValue.SeedField()
	check(field.At("old", 5000, 5000, now) == low, "field: seeding again replaces, never stacks")
	check(field.At("loss:1", 5000, 5000, now) == 0 and field.At("trap", 5000, 5000, now) == 0, "field: no side's loss channel and no trap is touched")
	check(next(field.Export(now)) == nil or field.Export(now).old == nil, "field: the old channel is not saved")
	TW.CV.Memory = { GetBool = function() return false end }
	check(mValue.SeedField() == 0, "field: memory switched off, nothing laid")
	TW.CV.Memory = { GetBool = function() return true end }
	mValue.Regions = { A1 = Region("A1", 5000, 5000, 8) }
	mValue.Marks = {}
	mValue.Suspended = true
	mValue.Restore()
	check(mValue.Suspended == false and field.At("old", 5000, 5000, now) > 0 and field.At("old", -9000, 5000, now) == 0, "field: a restore after a cleanup lays the memory again")
	field.Reset()
	store = { Chronicle = {}, Regions = { { R = "A1", X = 5000, Y = 5000, H = { wreck = 8 }, S = {} } }, Hulks = {}, Scars = {}, Marks = {} }
	files["tw_bases/maps/gm_test_memory.json"] = "{json}"
	mValue.Load()
	check(field.At("old", 5000, 5000, now) > 0, "field: a load lays the saved heat from minute one")

	-- The planners pay for it
	local nav = io.open(root .. "lua/tw/sv_nav.lua"):read("*a")
	local vnav = io.open(root .. "lua/tw/sv_vnav.lua"):read("*a")
	check(nav:find("oldK * fRead(oldC", 1, true) and vnav:find("oldK * fRead(oldC", 1, true) and nav:find("Field.OLD_K", 1, true) and vnav:find("fValue.OLD_K", 1, true),
		"field: both route planners pay for the old channel at OLD_K")
	check(nav:find("loss and TW.Field.Ch[loss]", 1, true) and vnav:find("loss and fValue.Ch[loss]", 1, true), "field: the planners still pay for their side's own losses")
	local fieldSrc = io.open(root .. "lua/tw/sv_field.lua"):read("*a")
	check(fieldSrc:find('"old"', 1, true) and fieldSrc:find("OLD_K", 1, true), "field: the field's header documents the old channel and its price")

	for _, name in ipairs({ "TW_RegionLost", "TW_RegionTaken", "TW_PostFell", "TW_AssaultEnded", "TW_SquadWiped", "TW_Breach", "TW_DayEnded", "ShutDown", "PlayerInitialSpawn", "InitPostEntity",
		"PostCleanupMap", "PreCleanupMap", "EntityTakeDamage", "EntityRemoved", "ACF_PreExplodeAmmo", "ACF_OnDamageEntity", "TW_UnitDied", "TW_WorkLost" }) do hook.Remove(name, "TW_Memory") end
	hook.Remove("EntityTakeDamage", "TW_MemoryMark")
	hook.Remove("EntityTakeDamage", "TW_MemoryRuin")
	hook.Remove("EntityRemoved", "TW_MemoryRuin")
	for _, name in ipairs({ "TW_MemorySave", "TW_MemoryPublish" }) do timer.Remove(name) end
	Color, cvars, net, file, util, ents, game, EffectData = saved.Color, saved.cvars, saved.net, saved.file, saved.util, saved.ents, saved.game, saved.EffectData
	player, COLLISION_GROUP_DEBRIS, CONTENTS_WATER, timer.Simple = saved.player, saved.Debris, saved.Water, saved.timerSimple
	table.Count, TW.Notify, TW.Regions, TW.Campaign, TW.InAnySafeZone = saved.Count, saved.Notify, saved.Regions, saved.Campaign, saved.Safe
	TW.CV.Memory, TW.CV.MemoryHulks = saved.Enabled, saved.Hulks
	TW.Field.Ch = saved.Ch
	TW.Memory = saved.M
end
