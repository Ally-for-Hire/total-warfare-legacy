-- Battlefield memory (sh_memory.lua, sv_memory.lua, sv_acf_memory.lua): deterministic place names, capped chronicle,
-- hulks and scars, a persistence decoder that distrusts its file, a snapshot that survives the wire, and the hooks that
-- feed it. Engine calls are mocked just far enough; every mock is put back at the end.
return function(check, root)
	local saved = { Color = Color, cvars = cvars, net = net, file = file, util = util, ents = ents, game = game, timerSimple = timer.Simple,
		Count = table.Count, Notify = TW.Notify, Regions = TW.Regions, Campaign = TW.Campaign, Hulks = rawget(TW.CV, "MemoryHulks"), Memory = rawget(TW.CV, "Memory") }
	-- The feature under test is on here whatever the shipped default (tw_memory 0, tw_memory_hulks 0).
	local function On(v) return { GetFloat = function() return v end, GetInt = function() return v end, GetBool = function() return v ~= 0 end } end
	TW.CV.Memory, TW.CV.MemoryHulks = On(1), On(10)
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	cvars = { AddChangeCallback = function() end }
	net = nil
	table.Count = table.Count or function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	dofile(root .. "lua/tw/sh_memory.lua")
	local mValue = TW.Memory

	-- Names ------------------------------------------------------------------------------------------------------
	local rec = mValue.NewRegion("C2", 100, 200)
	for _ = 1, 2 do mValue.Bump(rec, "cookoff", "Rebels") end
	check(not mValue.Name(rec, "gm_test", {}) and rec.N == nil, "memory: a region below the heat threshold stays unnamed")
	mValue.Bump(rec, "cookoff", "Rebels")
	local used = {}
	check(mValue.Name(rec, "gm_test", used) and rec.N and rec.N.Kind == "cookoff", "memory: enough heat names the region after its dominant history")
	local first = mValue.PlaceText(rec.N)
	local again = mValue.NewRegion("C2", 100, 200)
	for _ = 1, 3 do mValue.Bump(again, "cookoff", "Rebels") end
	mValue.Name(again, "gm_test", {})
	check(first and mValue.PlaceText(again.N) == first and again.N.Idx == rec.N.Idx, "memory: the same map and region always get the same name")
	local other = mValue.NewRegion("D4", 0, 0)
	for _ = 1, 3 do mValue.Bump(other, "cookoff", "Rebels") end
	mValue.Name(other, "gm_test", used)
	check(other.N and other.N.Idx ~= rec.N.Idx and mValue.PlaceText(other.N) ~= first, "memory: two places of one history never share a name")
	local last = mValue.NewRegion("A1", 0, 0)
	for _ = 1, 9 do mValue.Bump(last, "post", "Rebels") end
	local sided = false
	for idx = 1, 40 do local probe = mValue.NewRegion("R" .. idx, 0, 0) probe.H.post, probe.S.Rebels = 9, 9 mValue.Name(probe, "m", {}) sided = sided or (probe.N and probe.N.Side == "Rebels" and mValue.PlaceText(probe.N):find("Rebels", 1, true) ~= nil) end
	check(sided, "memory: some names carry the side whose history made them")
	check(mValue.Dominant(last) == "post" and mValue.TopSide(last) == "Rebels" and mValue.Dominant(mValue.NewRegion("X", 0, 0)) == nil, "memory: dominant kind and top side")
	local cut = mValue.Text(string.rep("\195\169", 40), 48)
	check(#cut <= 48 and #cut % 2 == 0 and not cut:find("[%c|]"), "memory: text is cut on a character boundary")
	check(mValue.Text("a|b\nc") == "abc" and mValue.Text(42) == "" and mValue.Text({}) == "", "memory: text drops separators, control characters and non-strings")

	-- Captions and lines -----------------------------------------------------------------------------------------
	local caption = mValue.Caption({ Kind = "cookoff", Day = 3, Side = "Combine", Unit = "MBT|X", Foe = "Rebels infantry", Gun = "" })
	local back = mValue.ParseCaption(caption)
	check(back and back.Kind == "cookoff" and back.Day == 3 and back.Unit == "MBTX" and back.Foe == "Rebels infantry", "memory: a hulk caption reads back")
	local title, detail = mValue.CaptionLines(caption)
	check(title == "COMBINE MBTX  -  DAY 3" and detail == "cooked off, killed by Rebels infantry", "memory: caption lines (" .. tostring(title) .. " / " .. tostring(detail) .. ")")
	check(mValue.ParseCaption("wreck|1|a|b|c") == nil and mValue.ParseCaption("tank|1|a|b|c|d") == nil and mValue.ParseCaption("wreck|x|a|b|c|d") == nil and mValue.ParseCaption(5) == nil,
		"memory: a malformed caption is refused")
	local line = mValue.Line({ Kind = "wreck", Day = 1, Region = "C2", Side = "Combine", Unit = "MBT", Foe = "Rebels MBT" }, function(r) return r == "C2" and "Powder Flats" or nil end)
	check(line == "Combine MBT was knocked out at Powder Flats by Rebels MBT.", "memory: a chronicle line names the place (" .. line .. ")")
	local every = true
	for _, kind in ipairs(mValue.Kinds) do every = every and mValue.Line({ Kind = kind, Day = 2, Region = "", Side = "A", Unit = kind == "event" and "crows" or "U", Foe = "F" }) ~= "" end
	check(every, "memory: every kind has a line")
	check(mValue.Line({ Kind = "event", Day = 2, Region = "", Side = "", Unit = "dragons", Foe = "" }) == "", "memory: an unknown happening has no line")
	local silent = {}
	for id in pairs(mValue.Events) do if mValue.Line({ Kind = "event", Day = 2, Region = "", Side = "", Unit = id, Foe = "" }) == "" then silent[#silent + 1] = id end end
	check(#silent == 0, "memory: every happening the chronicle keeps has a line (" .. table.concat(silent, ", ") .. ")")
	local injected = mValue.Clean({ Chronicle = { { Kind = "event", Unit = "dragons", X = 0, Y = 0, Z = 0 }, { Kind = "event", Unit = "crows", X = 0, Y = 0, Z = 0 } } })
	check(injected and #injected.Chronicle == 1 and injected.Chronicle[1].Unit == "crows", "memory: a save cannot inject an unknown happening")

	-- Hostile saved data -----------------------------------------------------------------------------------------
	local nan, inf = 0 / 0, math.huge
	check(mValue.Clean("x") == nil and mValue.Clean(nil) == nil and mValue.Clean(12) == nil, "memory: a save that is not a table is refused")
	local huge = { Chronicle = {}, Regions = {}, Hulks = {}, Scars = {} }
	for i = 1, 600 do -- more than every cap (scars: 512)
		huge.Chronicle[i] = { Kind = "wreck", Day = 1e12, X = i, Y = 0, Z = 0, Region = string.rep("R", 500), Side = string.rep("S", 500), Unit = {}, Foe = 5 }
		huge.Regions[i] = { R = "R" .. i, X = 0, Y = 0, H = { wreck = 1e12 }, S = {} }
		huge.Hulks[i] = { M = "models/props_c17/oildrum001.mdl", X = i, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" }
		huge.Scars[i] = { x = i, y = 0, z = 0 }
	end
	local clean = mValue.Clean(huge)
	check(#clean.Chronicle == mValue.MAX_CHRON and #clean.Regions == mValue.MAX_REGIONS and #clean.Hulks == mValue.MAX_HULKS and #clean.Scars == mValue.MAX_SCARS, "memory: counts are clamped")
	local entry = clean.Chronicle[1]
	check(#entry.Region <= 16 and #entry.Side <= 32 and entry.Unit == "" and entry.Foe == "" and entry.Day <= 9999 and clean.Regions[1].H.wreck <= 9999, "memory: strings and numbers are bounded and typed")
	local bad = mValue.Clean({ Chronicle = { { Kind = "bogus", X = 0, Y = 0, Z = 0 }, { Kind = "wreck", X = nan, Y = 0, Z = 0 }, { Kind = "wreck", X = 1e9, Y = 0, Z = 0 },
			{ Kind = "wreck", X = inf, Y = 0, Z = 0 }, "text", 7 },
		Regions = { { R = "", X = 0, Y = 0 }, { R = "A1", X = nan, Y = 0 }, { R = "A1", X = 1, Y = 1, N = { Kind = "wreck", Idx = 99 } }, { R = "A1", X = 2, Y = 2 }, { R = "B1", X = 1, Y = 1, N = { Kind = "nope", Idx = 1 } } },
		Hulks = { { M = "../etc/passwd.mdl", X = 0, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" }, { M = "models/../x.mdl", X = 0, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" },
			{ M = 5, X = 0, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" }, { M = "models/x.txt", X = 0, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" },
			{ M = "models/x.mdl", X = nan, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" }, { M = "models/x.mdl", X = 0, Y = 0, Z = 0, C = "junk" },
			{ M = "models/" .. string.rep("a", 200) .. ".mdl", X = 0, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" } },
		Scars = { { x = 1e9, y = 0, z = 0 }, { x = "a", y = 0, z = 0 }, { x = nan, y = 0, z = 0 }, 4 } })
	check(#bad.Chronicle == 0 and #bad.Hulks == 0 and #bad.Scars == 0, "memory: a record with a bad kind, position, model, caption or type is dropped")
	check(#bad.Regions == 2 and bad.Regions[1].R == "A1" and bad.Regions[1].N == nil and bad.Regions[2].N == nil, "memory: regions need a name and a position, dedupe, and a naming must be one of ours")
	check(mValue.Clean({}) ~= nil and #mValue.Clean({}).Chronicle == 0, "memory: an empty save is a valid, empty memory")
	local standIn = { M = "models/hunter/misc/sphere1x1.mdl", X = 1, Y = 0, Z = 0, C = "wreck|1|a|b|c|d" }
	check(#mValue.Clean({ Version = 1, Hulks = { standIn } }).Hulks == 0 and #mValue.Clean({ Version = mValue.VERSION, Hulks = { standIn } }).Hulks == 1,
		"memory: the stock stand-in hulks of a version 1 save are dropped, those of the current version kept")

	-- Snapshot over a fake wire ------------------------------------------------------------------------------------
	local wire = {}
	local fake = {}
	for _, name in ipairs({ "UInt", "Int", "String" }) do
		fake["Write" .. name] = function(v) wire[#wire + 1] = v end
		fake["Read" .. name] = function() return table.remove(wire, 1) end
	end
	local state = { Chronicle = {}, Regions = { C2 = rec } }
	for i = 1, 30 do state.Chronicle[i] = { Kind = mValue.Kinds[(i % #mValue.Kinds) + 1], Day = i, Region = "C2", Side = "Combine", Unit = "crows", Foe = "x" } end
	local snap = mValue.Snapshot(state)
	check(#snap.Lines == mValue.SEND_LINES and snap.Lines[#snap.Lines].Day == 30 and #snap.Places == 1, "memory: a snapshot holds the newest lines and the named places")
	mValue.WriteSnapshot(fake, snap)
	local got = mValue.ReadSnapshot(fake)
	check(got and #got.Lines == #snap.Lines and got.Lines[1].Day == snap.Lines[1].Day and got.Lines[5].Kind == snap.Lines[5].Kind and got.Places[1].R == "C2"
		and got.Places[1].Kind == "cookoff" and got.Places[1].Idx == rec.N.Idx and got.Places[1].X == 100 and #wire == 0, "memory: a snapshot survives the wire (" .. #wire .. " left)")
	wire = { 9 }
	check(mValue.ReadSnapshot(fake) == nil, "memory: a snapshot of another version is refused")
	wire = { mValue.NET_VERSION, 120 }
	check(mValue.ReadSnapshot(fake) == nil, "memory: a snapshot with an impossible count is refused")

	-- Server side, engine mocked -----------------------------------------------------------------------------------
	local store, files, decals, notes, removed = nil, {}, 0, {}, 0
	file = { Exists = function() return false end, CreateDir = function() end, Delete = function(p) files[p] = nil end, Rename = function() end,
		Write = function(p, text) files[p] = text end, Read = function(p) return files[p] end }
	game = { GetMap = function() return "gm_test" end, SinglePlayer = function() return false end }
	util = setmetatable({ TableToJSON = function(t) store = t return "{json}" end, JSONToTable = function() return store end, IsValidModel = function(m) return m ~= "models/missing.mdl" end,
		TraceLine = function(t) return { Hit = true, HitPos = Vector(t.start.x, t.start.y, 0), HitNormal = Vector(0, 0, 1) } end, Decal = function() decals = decals + 1 end,
		PointContents = function() return 0 end }, { __index = saved.util })
	local capCV = { GetInt = function() return 10 end }
	TW.CV.MemoryHulks = capCV
	TW.Notify = function(text) notes[#notes + 1] = text end
	local fakeRegion = { GetName = function() return "C2" end, GetPos = function() return Vector(500, 600, 0) end, IsValid = function() return true end }
	TW.Regions = { At = function() return fakeRegion end }
	TW.Campaign = { Roster = { Day = 2 } }
	local ents0 = ents
	local made = {}
	ents = { Create = function()
		local e = { Valid = true }
		function e:SetModel(m) self.Model = m end
		function e:SetPos(p) self.Pos = p end
		function e:SetAngles(a) self.Ang = a end
		function e:Spawn() end
		function e:GetPhysicsObject() return { EnableMotion = function() end } end
		function e:SetColor() end
		function e:SetNW2String(k, v) self.NW = v end
		function e:BoundingRadius() return 50 end
		function e:GetPos() return self.Pos end
		function e:Remove() self.Valid = false removed = removed + 1 end
		made[#made + 1] = e
		return e
	end, FindByClass = ents0 and ents0.FindByClass or function() return {} end }
	CurTime = CurTime or function() return 0 end
	dofile(root .. "lua/tw/sv_memory.lua")
	TW.Memory.PROPS = true -- these tests drive the hulk, mark and ruin code, which TW no longer uses live
	mValue.Loaded = true
	local o = Vector(0, 0, 0)

	for i = 1, 100 do mValue.Record("wreck", Vector(i, 0, 0), { Side = "Combine", Unit = "MBT" }) end
	local oldestKept = false
	for _, e in ipairs(mValue.Chronicle) do if e.Kind == "wreck" and e.X == 1 then oldestKept = true end end
	check(#mValue.Chronicle == mValue.MAX_CHRON and not oldestKept and mValue.Chronicle[#mValue.Chronicle].X == 100, "memory: the chronicle ring holds its cap and drops the oldest")
	check(mValue.Regions.C2 and mValue.Regions.C2.N and #notes >= 1 and notes[1]:find("C2", 1, true), "memory: wrecks heat a region until it is named, and the naming is announced (" .. tostring(notes[1]) .. ")")
	check(#notes == 1, "memory: the naming is announced once (" .. #notes .. ")")
	for i = 1, 15 do check(mValue.Hulk("models/props_c17/oildrum001.mdl", Vector(i * 10, 0, 0), Angle(0, i, 0), { Kind = "wreck", Day = 2, Side = "A", Unit = "U" }) ~= nil, "memory: a hulk is laid " .. i) end
	check(#mValue.Hulks == 10 and removed == 5 and not made[1].Valid and made[15].Valid, "memory: past the cap the oldest hulks are removed (" .. #mValue.Hulks .. " left, " .. removed .. " removed)")
	check(mValue.Hulk("models/missing.mdl", o, Angle(0, 0, 0), {}) == nil, "memory: an unknown model leaves no hulk")
	capCV.GetInt = function() return 0 end
	check(mValue.Hulk("models/props_c17/oildrum001.mdl", o, Angle(0, 0, 0), {}) == nil, "memory: tw_memory_hulks 0 leaves none")
	capCV.GetInt = function() return 10 end
	for i = 1, mValue.MAX_SCARS + 12 do mValue.Scar(Vector(i, i, 5)) end
	-- Level 6: a scar is kept and drawn by the clients (cl_memory.lua), never an engine decal (the engine drops the oldest).
	check(#mValue.Scars == mValue.MAX_SCARS and decals == 0, "memory: scorch marks are capped and kept, not laid as decals (" .. #mValue.Scars .. ", " .. decals .. " decals)")
	check(mValue.Scar(Vector(0 / 0, 0, 0)) == nil and #mValue.Scars == mValue.MAX_SCARS, "memory: a scar at a bad position is ignored")

	-- Files: save, wipe, load -------------------------------------------------------------------------------------
	local counts = { #mValue.Chronicle, #mValue.Hulks, #mValue.Scars, table.Count(mValue.Regions) }
	check(mValue.Save() == true and files["tw_bases/maps/gm_test_memory.json"] == "{json}", "memory: a save writes the map's file")
	mValue.Hulks, mValue.Chronicle, mValue.Regions, mValue.Scars = {}, {}, {}, {}
	mValue.Load()
	check(#mValue.Chronicle == counts[1] and #mValue.Hulks == counts[2] and #mValue.Scars == counts[3] and table.Count(mValue.Regions) == counts[4] and mValue.Regions.C2.N ~= nil, "memory: a load restores the chronicle, names, hulks and scars")
	local good = store
	store = { Chronicle = "nonsense" }
	files["tw_bases/maps/gm_test_memory.json"] = "{json}"
	mValue.Load()
	check(#mValue.Chronicle == 0 and #mValue.Hulks == 0 and #mValue.Scars == 0, "memory: a save whose sections have the wrong shape loads as an empty memory")
	store = good

	-- Hooks -----------------------------------------------------------------------------------------------------
	local function Fire(name, ...) return hook.GetTable()[name].TW_Memory(...) end -- only this feature's hook, not every listener
	mValue.Chronicle, mValue.Regions, mValue.Held = {}, {}, {}
	local function LastOf(kind)
		for i = #mValue.Chronicle, 1, -1 do if mValue.Chronicle[i].Kind == kind then return mValue.Chronicle[i] end end
	end
	local base = { Valid = true, GetFactionName = function() return "Rebels" end }
	Fire("TW_RegionTaken", fakeRegion, base)
	check(#mValue.Chronicle == 0, "memory: the first claim of a region is not history")
	Fire("TW_RegionTaken", fakeRegion, base)
	check(#mValue.Chronicle == 1 and mValue.Chronicle[1].Kind == "region" and mValue.Chronicle[1].Side == "Rebels", "memory: a region that changes hands is recorded")
	Fire("TW_PostFell", { Pos = Vector(1, 2, 3), Owner = { Valid = true, GetFactionName = function() return "Combine" end } }, base)
	check(LastOf("post") and LastOf("post").Foe == "Combine" and LastOf("post").Side == "Rebels", "memory: an overrun post is recorded with who lost it")
	Fire("TW_AssaultEnded", base, fakeRegion, true)
	Fire("TW_AssaultEnded", base, fakeRegion, false)
	check(LastOf("assault") and LastOf("repulse"), "memory: assaults taken and broken off are told apart")
	local stands = 0
	for _, entry in ipairs(mValue.Chronicle) do if entry.Kind == "stand" then stands = stands + 1 end end
	Fire("TW_SquadWiped", { Base = base, LastPos = Vector(5, 6, 7), LastDied = false })
	Fire("TW_SquadWiped", { Base = base })
	Fire("TW_SquadWiped", { Base = base, LastPos = Vector(5, 6, 7), LastDied = true, LastOrder = "capture" })
	local after = 0
	for _, entry in ipairs(mValue.Chronicle) do if entry.Kind == "stand" then after = after + 1 end end
	check(after == stands, "memory: a squad removed, or cut down on the move, is no last stand")
	Fire("TW_SquadWiped", { Base = base, LastPos = Vector(5, 6, 7), LastDied = true, LastOrder = "garrison" })
	check(LastOf("stand") and LastOf("stand").Side == "Rebels" and mValue.Line(LastOf("stand")) ~= "", "memory: a garrison killed to the last man is a last stand")
	local function Breaches() local n = 0 for _, e in ipairs(mValue.Chronicle) do if e.Kind == "event" and e.Unit == "breach" then n = n + 1 end end return n end
	local soldier = { Valid = true, TW_Squad = { Base = base } }
	mValue.Breached = {}
	Fire("TW_Breach", soldier, Vector(9, 9, 9))
	Fire("TW_Breach", soldier, Vector(10, 9, 9))
	check(Breaches() == 1 and LastOf("event").Side == "Rebels" and mValue.Line(LastOf("event")) ~= "", "memory: a breach is told once per region while its gap runs")
	Fire("TW_DayEnded", "Rebels")
	local day = LastOf("day")
	check(day and day.Day == 2 and day.Side == "Rebels", "memory: a day won is recorded")

	-- The vehicle provider's events ---------------------------------------------------------------------------------
	dofile(root .. "lua/tw/sv_acf_memory.lua")
	local part = { Valid = true, GetClass = function() return "prop_physics" end, IsPlayer = function() return false end, GetNoDraw = function() return false end, GetColor = function() return { r = 255, g = 255, b = 255, a = 255 } end, GetModel = function() return "models/hunter/plates/plate4x8.mdl" end,
		OBBMins = function() return Vector(-10, -10, -1) end, OBBMaxs = function() return Vector(10, 10, 1) end, GetPos = function() return Vector(7, 8, 9) end,
		GetAngles = function() return Angle(1, 2, 3) end }
	local unit = { Entry = { Name = "Challenger" }, Base = base, Ents = { part }, DeathWhy = "health", Pos = Vector(7, 8, 9), Alive = false }
	local crate = { Valid = true, TW_Unit = unit, GetPos = function() return Vector(5, 5, 5) end }
	mValue.Clear()
	check(#mValue.Chronicle == 0 and #mValue.Hulks == 0 and next(mValue.Regions) == nil, "memory: clearing wipes the chronicle, the names and the hulks")
	local oldOne, ownWreck = { Valid = true, Remove = function(self) self.Valid = false end }, { Valid = true, Remove = function(self) self.Valid = false end }
	mValue.Hulks = { { Ent = oldOne, Rec = { M = "models/hunter/misc/sphere1x1.mdl" } }, { Ent = ownWreck, Vehicle = true } }
	check(mValue.DropStandIns() == 1 and not oldOne.Valid and ownWreck.Valid and #mValue.Hulks == 1 and mValue.Hulks[1].Vehicle,
		"memory: a stock stand-in hulk standing from an old save goes; a vehicle's own wreck stays")
	mValue.Hulks = {}
	local result = Fire("ACF_PreExplodeAmmo", crate)
	check(result == nil, "memory: the crate hook returns nothing, so the vehicle mod decides alone")
	check(#mValue.Chronicle == 1 and mValue.Chronicle[1].Kind == "cookoff" and mValue.Chronicle[1].Unit == "Challenger" and unit.TW_CookedOff, "memory: a cooked-off crate of a TW vehicle is recorded")
	Fire("ACF_PreExplodeAmmo", crate)
	Fire("ACF_PreExplodeAmmo", { Valid = true, GetPos = function() return o end })
	check(#mValue.Chronicle == 1, "memory: a crate counts once, and a crate that is not a TW vehicle's counts never")
	local timers = timer.Simple
	timer.Simple = function(_, fn) fn() end
	local before = #mValue.Chronicle
	Fire("TW_UnitDied", unit, { Entry = { Name = "Abrams" }, Base = { Valid = true, GetFactionName = function() return "Combine" end } })
	local wreck = mValue.Chronicle[#mValue.Chronicle]
	check(#mValue.Chronicle == before + 1 and wreck.Kind == "wreck" and wreck.Foe == "Combine Abrams" and wreck.Gun == "", "memory: a destroyed vehicle is told with its killer")
	unit.Inserted, unit.DeathWhy = nil, "removed"
	before = #mValue.Chronicle
	Fire("TW_UnitDied", unit, nil)
	check(#mValue.Chronicle == before, "memory: housekeeping removals are not history")
	timer.Simple = timers

	for _, name in ipairs({ "TW_RegionLost", "TW_RegionTaken", "TW_PostFell", "TW_AssaultEnded", "TW_SquadWiped", "TW_Breach", "TW_DayEnded", "ShutDown", "PlayerInitialSpawn", "InitPostEntity",
		"PostCleanupMap", "ACF_PreExplodeAmmo", "TW_UnitDied" }) do hook.Remove(name, "TW_Memory") end
	for _, name in ipairs({ "TW_MemorySave", "TW_MemoryPublish" }) do timer.Remove(name) end
	Color, cvars, net, file, util, ents, game, timer.Simple = saved.Color, saved.cvars, saved.net, saved.file, saved.util, saved.ents, saved.game, saved.timerSimple
	table.Count, TW.Notify, TW.Regions, TW.Campaign = saved.Count, saved.Notify, saved.Regions, saved.Campaign
	TW.CV.MemoryHulks, TW.CV.Memory = saved.Hulks, saved.Memory
end
