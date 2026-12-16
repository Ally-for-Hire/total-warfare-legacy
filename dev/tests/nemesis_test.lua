-- Commanders (sh_nemesis.lua): ranks from renown, a fall wounds or kills (likelier the more scarred), the warlord keeps
-- the seat until clearly outgrown, temperament moves doctrine and orders, grudges and saves stay bounded.
return function(check, root)
	local saved = TW.Nemesis
	TW.Nemesis = nil
	dofile(root .. "lua/tw/sh_nemesis.lua")
	local n = TW.Nemesis
	local function Fixed(v) return function() return v end end

	check(n.School({ Look = "rebels" }) == "resistance" and n.School({ Id = "blufor" }) == "army" and n.School({ Look = "combine" }) == "combine"
		and n.School({ Id = "antlions" }) == "brood", "nemesis: each faction draws its own kind of people")
	for _, school in ipairs({ "combine", "resistance", "brood", "army" }) do
		local o = n.NewOfficer("a", school, Fixed(0.99), 0)
		check(o.Name ~= "" and o.Origin ~= "" and n.Temper[o.Nature] ~= nil and n.Title(o) ~= "", "nemesis: a new " .. school .. " officer is a whole person")
		for _, kind in ipairs({ "arrive", "rival", "player", "returned", "rise" }) do check(n.Line(o, kind, "Ally", Fixed(0)) ~= "", "nemesis: " .. school .. " can say " .. kind) end
	end

	local o = n.NewOfficer("n1", "army", Fixed(0), 0)
	check(n.Rank(o) == 1 and n.Deed(o, "slew") == 2 and n.RankName(o) == "Lieutenant", "nemesis: slaying an officer promotes a sergeant")
	for _ = 1, 3 do n.Deed(o, "wreck") end
	check(o.Wrecks == 3 and o.Epithet == "the Wreckmaker", "nemesis: three wrecks earn a name")

	local v = n.NewOfficer("n2", "resistance", Fixed(0), 0)
	local fate, scar = n.Fate(v, "water", Fixed(0.9))
	check(fate == "wounded" and scar and #v.Scars == 1 and v.Epithet == "Eightfingers", "nemesis: cut down in water, carried off with a water scar and its name")
	check(n.Fate(v, "bullet", Fixed(0.2)) == "dead", "nemesis: a scarred officer dies on a roll a fresh one survives")
	check(n.Fate(n.NewOfficer("n3", "army", Fixed(0), 0), "bullet", Fixed(0.2)) == "wounded", "nemesis: the same roll wounds a fresh officer")
	for _ = 1, 12 do n.Fate(v, "blast", Fixed(0.99)) end
	check(#v.Scars == n.MAX_SCARS, "nemesis: scars are bounded")

	local a, b = n.NewOfficer("a", "army", Fixed(0), 90), n.NewOfficer("b", "army", Fixed(0), 100)
	check(n.Chief({ a, b }, "a") == a, "nemesis: a slightly stronger rival does not unseat the warlord")
	b.Strength = 200
	local chief, usurped = n.Chief({ a, b }, "a")
	check(chief == b and usurped, "nemesis: a far stronger rival takes the seat")
	local heir, taken = n.Chief({ a, b }, "gone")
	check(heir == b and not taken, "nemesis: an empty seat goes to the strongest")

	local profile = { PushShare = 0.25, PushLead = 0.65, CounterFor = 90, MainEvery = 3, Posts = 4, FortCells = 6, FortPerCell = 4, PostReserve = 80 }
	local mason, butcher = n.Doctrine(profile, "mason"), n.Doctrine(profile, "butcher")
	check(mason.FortCells == 10 and butcher.PushShare < 0.25 and butcher.MainEvery == 2 and profile.FortCells == 6,
		"nemesis: a mason digs more, a butcher pushes sooner, the faction's own profile is untouched")
	local bare = n.Doctrine({ PushShare = 0.15, Posts = 0, FortCells = 0, FortPerCell = 0, PostReserve = 0, MainEvery = 1, PushLead = 0.5, CounterFor = 60 }, "mason")
	check(bare.FortCells == 0 and bare.Posts == 0, "nemesis: a side that never digs does not start")
	local settler = { PushShare = 1, FortCells = 0 }
	local foes = { { Name = "Near", Dist = 100 }, { Name = "Far", Dist = 900 } }
	check(n.PickTarget({ Grudges = { Far = 4 } }, foes).Name == "Far", "nemesis: a warlord marches on the side they hate, however far")
	check(n.PickTarget({ Grudges = {} }, foes).Name == "Near", "nemesis: with no grudge the warlord takes the nearest")
	local signs = n.Emblems and n.Emblems({ { Name = "OPFOR", School = "combine" }, { Name = "Combine", School = "combine" } }) or {}
	check(signs.Combine == "combine" and signs.OPFOR and signs.OPFOR ~= "combine", "nemesis: two sides of one school never fly the same emblem")
	local own = n.Emblems and n.Emblems({ { Name = "Reds", School = "army" }, { Name = "Cell", School = "resistance" }, { Name = "Blues", School = "army" } }) or {}
	check(own.Cell == "resistance" and own.Blues == "army" and own.Reds == "combine", "nemesis: a side keeps its school's sign unless an enemy already flies it")
	check(n.Doctrine(settler, "butcher") == settler, "nemesis: a settlement stays peaceful")
	check(n.Doctrine(profile, "butcher", true).PushShare == 1, "nemesis: a headless side launches nothing")
	check(n.Orders("butcher", false, 0).AssaultRatio == 1.2 and n.Orders("mason", false, 0).AssaultRatio == 2, "nemesis: temperament sets the odds attacked at")
	check(n.Orders("mason", false, 3).AssaultRatio < 2 and n.Orders("mason", true, 3).AssaultRatio > 2, "nemesis: a grudge makes a warlord reckless, a fallen one makes the side wait")

	for i = 1, 20 do n.Grudge(o, "side" .. i, 1) end
	n.Grudge(o, "player:Ally", 3)
	local count = 0
	for _ in pairs(o.Grudges) do count = count + 1 end
	check(count <= n.MAX_GRUDGES and o.Grudges["player:Ally"] == 3, "nemesis: grudges are bounded and the hot ones stay")

	local story = {}
	for i = 1, 100 do story[i] = "line " .. i end
	local clean = n.Clean({ Next = 7, Sides = { Rebels = { Chief = "n1", Officers = { o, v, a, b, a, a, "junk" }, Story = story, Fallen = { 1, "x" } }, [3] = {} } })
	local side = clean.Sides.Rebels
	check(clean.Next == 7 and #side.Officers == n.OFFICERS and #side.Story == n.MAX_STORY and side.Story[#side.Story] == "line 100" and #side.Fallen == 1,
		"nemesis: a save file is bounded at the door and keeps the newest story")
	check(next(n.Clean("junk").Sides) == nil, "nemesis: a broken save starts clean")
	
	-- Gear on a body: it sits just behind the deepest part of that model's torso, and a body it cannot sit on wears none.
	check(n.Fit and n.Fit(0.95, { 3, 6.5, 4 }) == 6.5 + n.GEAR_GAP, "nemesis: gear clears the deepest point of the back")
	check(n.Fit and n.Fit(0.3, { 5 }) == nil, "nemesis: a hunched or fallen body wears no gear")
	check(n.Fit and n.Fit(0.95, {}) == nil and n.Fit(0.95, { 40 }) == nil, "nemesis: no torso to measure, or one that is not a man's, wears none")

	-- The server half against a small stand-in world: officers take the field, fall, are remembered, and the warlord's
	-- temperament sits over the side's doctrine and general.
	local names = { "util", "file", "net", "timer", "hook", "concommand", "cvars", "CreateConVar", "player", "IsValid", "CurTime", "MAX_EDICT_BITS", "Color", "FCVAR_ARCHIVE" }
	local keep = {}
	for _, k in ipairs(names) do keep[k] = rawget(_G, k) end
	local keepCount, keepTW = table.Count, { Doctrine = TW.Doctrine, ActiveBases = TW.ActiveBases, Infantry = TW.Infantry, BasesHostile = TW.BasesHostile, TWOwner = TW.TWOwner, Net = TW.Net, CV = TW.CV }
	local hooks, written, now = {}, {}, 100
	local function Nothing() end
	table.Count = function(t) local c = 0 for _ in pairs(t) do c = c + 1 end return c end
	util = { AddNetworkString = Nothing, JSONToTable = function() return nil end, TableToJSON = function() return "{}" end, Compress = function(s2) return s2 end, CRC = function() return "7" end }
	file = { Read = function() return nil end, Write = function(path) written[path] = true end, CreateDir = Nothing }
	net = { Receive = Nothing, Start = Nothing, WriteUInt = Nothing, WriteString = Nothing, WriteData = Nothing, Broadcast = Nothing, Send = Nothing }
	timer = { Create = Nothing }
	hook = { Add = function(event, _, fn) hooks[event] = fn end }
	concommand, cvars, player = { Add = Nothing }, { AddChangeCallback = Nothing }, { GetHumans = function() return {} end }
	CreateConVar = function() return { GetBool = function() return true end } end
	IsValid = function(e) return type(e) == "table" and e.Gone ~= true end
	CurTime = function() return now end
	MAX_EDICT_BITS, Color, FCVAR_ARCHIVE = 13, function() return {} end, 128
	local function Base(name)
		return { GetPos = function() return { Distance = function() return 100 end } end, GetFactionName = function() return name end, EntIndex = function() return 1 end, GetColorObj = function() return { r = 1, g = 2, b = 3 } end,
			TWState = { General = { Cfg = setmetatable({}, { __index = { AssaultRatio = 1.5 } }) } } }
	end
	local function Soldier(base)
		local s2 = { TW_Base = base, Hp = 100 }
		function s2:GetMaxHealth() return self.Hp end
		function s2:SetMaxHealth(h) self.Hp = h end
		s2.SetHealth, s2.SetNW2String, s2.SetSkin = Nothing, Nothing, Nothing
		function s2:SkinCount() return 1 end
		function s2:GetPos() return { DistToSqr = function() return 1e12 end } end
		function s2:IsPlayer() return false end
		function s2:EntIndex() return 2 end
		return s2
	end
	local red, blue = Base("Rebels"), Base("Combine")
	local squads = {}
	local function Squad(base)
		local man = Soldier(base)
		local squad = { Id = #squads + 1, Base = base, Members = { man }, Officer = man }
		man.TW_Squad = squad
		squads[#squads + 1] = squad
		return squad, man
	end
	local profile = { PushShare = 0.25, FortCells = 6, FortPerCell = 4, Posts = 4, PostReserve = 80, MainEvery = 3, PushLead = 0.65, CounterFor = 90 }
	TW.Doctrine = nil
	dofile(root .. "lua/tw/sh_doctrine.lua")
	local plain = TW.Doctrine.Of(red) -- the real D.Of, before any commander
	TW.ActiveBases = function() return { red, blue } end
	TW.Infantry = { Squads = squads }
	TW.BasesHostile = function(x, y) return x ~= y end
	TW.TWOwner = function(e) return e.TW_Base end
	TW.Net, TW.CV = { Say = "tw_say" }, { Enabled = { GetBool = function() return true end } }
	TW.Nemesis = nil
	dofile(root .. "lua/tw/sh_nemesis.lua")
	dofile(root .. "lua/tw/sv_nemesis.lua")
	dofile(root .. "lua/tw/sv_nemesis_tactics.lua")
	dofile(root .. "lua/tw/sv_nemesis_net.lua")
	local m = TW.Nemesis
	local _, redMan = Squad(red)
	local _, blueMan = Squad(blue)
	m.Think()
	local redSide, blueSide = m.State.Sides.Rebels, m.State.Sides.Combine
	check(redSide and #redSide.Officers == m.OFFICERS and redSide.Chief ~= "" and blueSide and blueSide.Chief ~= "", "nemesis: each active side gets a roster and a warlord")
	check(redMan.TW_Nem and blueMan.TW_Nem and redMan.Hp > 100, "nemesis: an officer takes the head of a squad and is harder to kill")
	check(TW.Doctrine.Of(red) ~= plain and rawget(red.TWState.General, "NemKeys") ~= nil and #red.TWState.General.NemKeys > 0, "nemesis: the warlord's temperament reaches doctrine and general")
	-- A profiler wrapping D.Of while the commanders reload must not make D.Of call itself.
	local shaped, inner = TW.Doctrine.Of(red), TW.Doctrine.Of
	TW.Doctrine.Of = function(side) return inner(side) end
	dofile(root .. "lua/tw/sv_nemesis_tactics.lua")
	m.Think()
	local ok, again = pcall(TW.Doctrine.Of, red)
	check(ok and again.PushShare == shaped.PushShare and again.Posts == shaped.Posts, "nemesis: a wrapper over D.Of survives a reload, temperament laid on once")
	TW.Doctrine.Of = inner
	check(m.Objective(red) == nil, "nemesis: no offensive in the first moments")
	now = 100 + m.PUSH_FIRST + 1
	m.Think()
	check(m.Objective(red) == blue and red.TWState.General.WarAim ~= nil, "nemesis: the warlord declares an offensive and the general leans toward it")
	now = now + m.PUSH_FOR + 1
	m.Think()
	check(m.Objective(red) == nil and red.TWState.General.WarAim == nil, "nemesis: an offensive ends and the army rests")
	now = 100
	local victim, killer = m.Find(redMan.TW_Nem), m.Find(blueMan.TW_Nem)
	local before = killer.Strength
	math.randomseed(1)
	hooks.TW_NPCKilled(redMan, blueMan)
	check(killer.Strength > before and killer.Trophies[1] == victim.Name and killer.Rival == victim.Id and victim.Grudges.Combine, "nemesis: cutting down an officer is remembered by both")
	check(redMan.TW_Nem == nil and m.Field[victim.Id] == nil and (victim.Falls == 1), "nemesis: the fallen officer leaves the field")
	m.Save()
	check(written["tw_bases/nemesis.json"], "nemesis: the roster is saved")
	check(#m.Snapshot().Sides == 2, "nemesis: both sides are in what clients see")

	for _, k in ipairs(names) do rawset(_G, k, keep[k]) end
	table.Count = keepCount
	for k, v2 in pairs(keepTW) do TW[k] = v2 end
	TW.Nemesis = saved
end
