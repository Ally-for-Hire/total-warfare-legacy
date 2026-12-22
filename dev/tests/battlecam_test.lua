-- The battle cam (sh_/sv_/cl_battlecam*.lua): the director's cuts and framing, the news desk's stories, and on screen
-- that any key leaves, a respawn leaves, and the HUD and body are held only while the camera is really drawing.
return function(check, root)
	local function Load(file, env)
		local chunk = assert(loadfile(root .. "lua/tw/" .. file))
		setfenv(chunk, env)
		chunk()
	end
	local function Env(extra)
		local env = setmetatable(extra, { __index = _G })
		env.TW = rawget(env, "TW") or {} -- its own TW: the runner's stays untouched
		return env
	end

	-- Director rules ------------------------------------------------------------------------------------------------
	local rules = Env({})
	Load("sh_battlecam.lua", rules)
	local cam = rules.TW.Cam
	local k = cam.KIND
	local function S(id, kind, score) return { Id = id, Kind = kind, Score = score } end
	local history = { Seen = {}, Count = 0 }
	local tank, men, base = S(1, k.Duel, 90), S(2, k.Fight, 60), S(3, k.Base, 12)
	check(cam.Decide({ base, men, tank }, nil, 0, history, 100) == tank, "director: opens on the best story")
	check(cam.Decide({ tank, men }, tank, 2, history, 100) == nil, "director: no cut before a shot can be read")
	check(cam.Decide({ tank, men }, tank, 8, history, 100) == nil, "director: a big story is held past the settle time")
	check(cam.Decide({ tank, men }, tank, 19, history, 100) == men, "director: a shot that has had its time moves on")
	check(cam.Decide({ men }, tank, 4, history, 100) == men, "director: a story that ended is left for a live fight at once")
	check(cam.Decide({ base }, tank, 4, history, 100) == nil and cam.Decide({ base }, tank, 7, history, 100) == base, "director: with only a quiet picture left it lingers a moment")
	local fall = S(4, k.Wreck, 120)
	check(cam.Decide({ tank, fall }, tank, 4, history, 100) == fall, "director: a vehicle blowing up cuts into the shot")
	history.Seen[4] = 99
	check(cam.Decide({ tank, fall }, tank, 4, history, 100) == nil, "director: the same news does not cut in twice")
	history.Seen = { [2] = 95 }
	check(cam.Worth(men, history, 100) < 30 and cam.Worth(men, history, 200) == 60, "director: what was just shown is worth less, for a while")
	check(cam.Decide({ base }, base, 12, history, 100) == base, "director: with one story it takes a new angle")
	local quiet, guns = S(21, k.Officer, 30), S(22, k.Fight, 70)
	check(cam.Decide({ quiet, guns }, quiet, 4, { Seen = {}, Count = 1 }, 100) == guns, "director: real fighting takes over a quiet shot at once")
	-- Storylines: a drama stays with a developing fight ------------------------------------------------------------
	local function At(id, kind, score, x, title) return { Id = id, Kind = kind, Score = score, Pos = { x = x, y = 0, z = 0 }, Title = title or ("s" .. id) } end
	local drama, seen = { Arcs = {} }, { Seen = {}, Count = 0 }
	local push, near, march = At(41, k.Assault, 55, 0, "Red marches on Blue"), At(42, k.Fight, 60, 800), At(43, k.Move, 20, 1200)
	local far = At(51, k.Fight, 70, 20000)
	cam.Weave(drama, { push, near, march, far }, 100)
	check(#drama.Arcs == 2 and #drama.Arcs[1].Stories == 3, "director: action close together is one storyline, with the march that joins it")
	check(drama.Arcs[1].Name == "Red marches on Blue" and drama.Arcs[1].X > 100 and drama.Arcs[1].X < 700, "director: it is named for the offensive and has a middle")
	-- A name that no longer holds is dropped for what is going on now
	local names, shots, clash = { Arcs = {} }, At(45, k.Fight, 60, 0, "Red opening fire"), At(46, k.Fight, 70, 300, "Red against Blue")
	cam.Weave(names, { shots, clash }, 100)
	local first = names.Arcs[1].Name
	shots.Title = "Red attacking Blue"
	cam.Weave(names, { shots, clash }, 101)
	local second = names.Arcs[1].Name
	cam.Weave(names, { clash }, 102)
	check(first == "Red opening fire" and second == "Red attacking Blue" and names.Arcs[1].Name == "Red against Blue",
		"director: a storyline's name follows its story and passes on when that story ends")
	check(cam.Exposure(1, 1) == 1 and cam.Exposure(0.2, 0.3) == 1 and cam.Exposure(0.1, 0.2) > 1.5 and cam.Exposure(0.1, 0.2) < 2 and cam.Exposure(0, 0) == cam.OPEN
		and cam.Exposure(0.1, 0.5) < 1.3 and cam.Exposure(0.1, 0.9) == 1,
		"director: the lens opens in the dark, up to a limit and never past what a pale sky can take, and never closes in daylight")
	far.Score = 40
	local pick = cam.Next(drama, { push, near, march, far }, nil, 0, seen, 101)
	local main = drama.Main
	check(main == drama.Arcs[1] and pick == near, "director: it opens on the biggest storyline's fighting")
	far.Score = 95
	cam.Next(drama, { push, near, march, far }, pick, 30, seen, 135)
	check(drama.Main == main, "director: a somewhat louder fight elsewhere does not pull it away")
	local wreck = At(44, k.Wreck, 100, 600)
	cam.Next(drama, { push, near, wreck, far }, near, 5, seen, 136)
	cam.Next(drama, { push, near, wreck, far }, near, 5, seen, 137)
	check(main.Losses == 1 and cam.Interest(main) > 100, "director: a storyline keeps its toll, once for each loss, and grows with it")
	local air = At(60001, k.Air, 72, 40000)
	local fresh = { Seen = {}, Count = 0 }
	check(cam.Next(drama, { push, near, air }, near, 19, fresh, 138) ~= air, "director: a passing aircraft does not interrupt a real fight")
	local fall = At(61, k.Fall, 120, 40000)
	check(cam.Next(drama, { push, near, fall }, near, 5, fresh, 139) ~= fall and drama.Flash == "s61" and drama.Main == main,
		"director: a commander's fall is a headline over the fight, not a picture of him")
	local after = cam.Next(drama, { far }, near, 8, fresh, 140)
	check(drama.Main ~= main and after == far, "director: when the guns fall silent it goes straight to the next fight")
	local swamp = { Arcs = {} }
	local small, big = At(71, k.Fight, 45, 0), At(72, k.Duel, 95, 20000)
	cam.Next(swamp, { small }, nil, 0, seen, 200)
	local first = swamp.Main
	cam.Next(swamp, { small, big }, small, 6, seen, 230)
	check(swamp.Main ~= first, "director: something far more interesting does take over")

	local fx, _, _, spread = cam.Focus(0, 0, 0, { X = 600, Y = 0, Spread = 300 })
	check(fx > 200 and fx < 600 and spread >= 210, "director: it aims between its subject and the middle of the action (" .. fx .. ")")
	local dx = cam.Focus(0, 0, 0, nil, 5000, 0, 0)
	check(dx == 600, "director: a duel is framed between the two, never far from the first")

	-- Something is always moving ----------------------------------------------------------------------------------
	local corpse, walkers = At(81, k.Wreck, 105, 0), At(82, k.Move, 20, 30000)
	check(cam.Next({ Arcs = {} }, { At(85, k.Officer, 90, 0), walkers }, nil, 0, { Seen = {}, Count = 0 }, 100) == walkers, "director: it never films one person")
	check(cam.Decide({ corpse, walkers }, corpse, 8, { Seen = { [81] = 90 }, Count = 1 }, 100) == walkers, "director: a death is looked at briefly, not stared at")
	check(cam.Worth(corpse, { Seen = { [81] = 10 }, Count = 1 }, 500) < 20, "director: old news is not shown as news again")
	local dead = At(83, k.Fight, cam.STILL, 0)
	check(cam.Decide({ dead, walkers }, dead, 4, { Seen = {}, Count = 1 }, 100) == walkers, "director: it leaves a still picture for a moving one at once")
	local hushed, was = { Arcs = {} }, At(84, k.Fight, 60, 0)
	cam.Next(hushed, { was }, nil, 0, { Seen = {}, Count = 0 }, 300)
	check(cam.Next(hushed, { walkers }, was, 7, { Seen = {}, Count = 1 }, 302) == walkers, "director: when a fight stops it films whatever still moves")

	-- News desk -----------------------------------------------------------------------------------------------------
	local pvs, hooks, globals = {}, {}, {}
	local sv = Env({
		util = { AddNetworkString = function() end }, net = setmetatable({ Receive = function() end }, { __index = function() return function() end end }),
		hook = { Add = function(event, _, fn) hooks[event] = fn end }, timer = { Remove = function() end, Create = function() end },
		AddOriginToPVS = function(p) pvs[#pvs + 1] = p end, CurTime = function() return 100 end,
		SetGlobalFloat = function(key, value) globals[key] = value end, SetGlobalInt = function(key, value) globals[key] = value end,
	})
	Load("sh_battlecam.lua", sv)
	Load("sv_watch.lua", sv)
	Load("sv_battlecam.lua", sv)
	Load("sv_battlecam_action.lua", sv)
	Load("sv_battlecam_clash.lua", sv)
	local news = sv.TW.Cam
	sv.TW.Brush = { Spot = function(at) if at.x == 0 then return Vector(at.x, at.y, at.z - 10) end end }
	local function Base(name, x)
		return { Valid = true, GetFactionName = function() return name end, GetColorObj = function() return { r = 1, g = 2, b = 3 } end,
			GetPos = function() return Vector(x, 0, 0) end, EntIndex = function() return x + 7 end }
	end
	local red, blue = Base("Red", 1), Base("Blue", 2)
	local index = 100
	local function Unit(owner, x, hit)
		index = index + 1
		local i = index
		return { Alive = true, Base = owner, LastHit = hit, Price = 200, Entry = { Name = owner.GetFactionName() .. " tank" },
			Baseplate = { Valid = true, EntIndex = function() return i end, GetPos = function() return Vector(x, 0, 0) end,
				GetVelocity = function() return { LengthSqr = function() return 0 end } end } }
	end
	local a, b = Unit(red, 0, 99), Unit(blue, 2000, 98)
	a.Target, b.Target = { Unit = b, Visible = true }, { Unit = a, Visible = true }
	sv.TW.Units = { All = function() return { a, b } end }
	sv.TW.ActiveBases = function() return { red, blue } end
	local list, plates = news.Gather(100)
	check(list[1].Kind == k.Duel and #plates == 2, "news: two tanks trading fire are one duel, and top of the bill")
	local kinds = {}
	for _, story in ipairs(list) do kinds[story.Kind] = (kinds[story.Kind] or 0) + 1 end
	check(kinds[k.Duel] == 1 and not kinds[k.Officer] and not kinds[k.Base] and not kinds[k.Fire] and not kinds[k.Move], "news: only the fight is on the list: no officer, no headquarters, no drive-by")
	check(news.Gather(101)[1].Id == list[1].Id, "news: a story keeps its id from one second to the next")
	hooks.TW_UnitDied(a, b)
	list = news.Gather(102)
	local wreck
	for _, story in ipairs(list) do if story.Kind == k.Wreck then wreck = story end end
	check(wreck == nil or wreck.Title == "Red tank destroyed", "news: a unit with no place makes no wreck story")
	a.Pos = Vector(0, 0, 0)
	hooks.TW_UnitDied(a, b)
	wreck = nil
	for _, story in ipairs(news.Gather(102)) do if story.Kind == k.Wreck then wreck = story end end
	check(wreck and wreck.Sub == "Red, by Blue tank", "news: a destroyed vehicle is a story")
	-- A region is a plain table (sv_sectors.lua), not an entity: taking one must not throw inside the sectors' tick.
	local function Soldier(x, y, hp)
		local man = { Valid = true, Hp = hp or 50, X = x, Y = y or 0, Id = 1000 + x + (y or 0) }
		function man:Health() return self.Hp end
		function man:EntIndex() return self.Id end
		function man:GetPos() return Vector(self.X, self.Y, 0) end
		function man:GetVelocity() return { LengthSqr = function() return 150 * 150 end } end
		return man
	end
	sv.TW.Infantry = { Squads = { { Base = red, Members = { Soldier(100) } } } }
	local region = { Valid = true, GetPos = function() return Vector(7, 0, 0) end }
	local ok = pcall(hooks.TW_RegionTaken, region, red)
	local taken
	for _, story in ipairs(news.Gather(102)) do if story.Kind == k.Taken then taken = story end end
	check(ok and taken and taken.Title == "Red takes ground", "news: ground taken is a story, whatever the region is made of")
	news.Moment(k.Assault, "far", 38, Vector(30000, 0, 0), "Red launches an assault", "", nil, nil, 30)
	local far
	for _, story in ipairs(news.Gather(102)) do if story.Kind == k.Assault then far = story end end
	check(far == nil, "news: a moment where nobody is stays off the list: no empty frames")
	news.Events[#news.Events] = nil
	check(wreck and wreck.Cover == 110 and taken and taken.Cover == 0, "news: a story says how high the brush stands over it")
	sv.TW.Infantry = nil
	-- Firefights come from what is really fired, hit and killed.
	local function Fired(base, at) return { Valid = true, TW_Squad = { Base = base }, GetPos = function() return at end } end
	local shooter, victim = Fired(red, Vector(5000, 0, 0)), Fired(blue, Vector(5400, 0, 0))
	local function Fights(now)
		local found = {}
		for _, story in ipairs(news.Gather(now)) do if story.Kind == k.Fight then found[#found + 1] = story end end
		return found
	end
	check(#Fights(200) == 0, "news: no gunfire, no firefight")
	hooks.EntityFireBullets(shooter, { Src = Vector(5000, 0, 0) })
	check(next(news.Spots) == nil, "news: nothing is recorded while nobody watches")
	news.Watchers[shooter] = { Cur = 0, Next = 0 }
	for _ = 1, 6 do hooks.EntityFireBullets(shooter, { Src = Vector(5000, 0, 0) }) end
	local damage = { GetAttacker = function() return shooter end }
	hooks.PostEntityTakeDamage(victim, damage, true)
	hooks.TW_NPCKilled(victim, shooter)
	local fights = Fights(100)
	check(#fights == 1 and fights[1].Title == "Red attacking Blue" and fights[1].Sub == "1 down" and fights[1].Score >= 60,
		"news: gunfire, hits and a death are one fight, named for who did what (" .. tostring(fights[1] and fights[1].Title) .. ")")
	check(fights[1] and fights[1].Pos.x > 5100 and fights[1].Pos.x < 5400, "news: it is filmed at the middle of the action, nearest the fallen")
	check(#Fights(160) == 0, "news: a minute without a shot, the fight is over")
	news.Watchers[shooter] = nil
	-- Live fights: hostile men within reach of each other, and nothing else --------------------------------------------
	news.Spots, news.Events = {}, {}
	sv.TW.Units = { All = function() return {} end }
	sv.TW.BasesHostile = function(one, two) return one ~= two end
	local function Squads(reds, blues) sv.TW.Infantry = { Squads = { { Base = red, Members = reds }, { Base = blue, Members = blues } } } end
	local function Clashes(now)
		local found = {}
		for _, story in ipairs(news.Gather(now)) do if story.Kind == k.Fight or story.Kind == k.Move then found[#found + 1] = story end end
		return found
	end
	local r1, b1, r2, r3 = Soldier(0), Soldier(800), Soldier(40000), Soldier(40300)
	Squads({ r1, r2, r3 }, { b1 })
	local clash = Clashes(300)
	check(#clash == 1 and clash[1].Kind == k.Fight and clash[1].Title == "Red against Blue" and (clash[1].Pos.x == 0 or clash[1].Pos.x == 800),
		"news: two enemies in reach are a fight, filmed on one of its men; friends far apart are not")
	local followed = clash[1] and clash[1].Ent
	local r0 = Soldier(700) -- now the closest pair: the camera still stays with who it was following
	Squads({ r1, r0, r2, r3 }, { b1 })
	local stayed = Clashes(300.5)[1]
	check(stayed and stayed.Ent == followed and stayed.Pos.x == followed:GetPos().x, "news: the camera keeps to the man it follows while he lives")
	check(stayed and stayed.Other and stayed.Other ~= followed, "news: and looks toward his nearest enemy")
	local boss = Soldier(300) -- a named leader in the same fight, and not one of its closest pair
	Squads({ r1, r0, boss, r2, r3 }, { b1 })
	sv.TW.Reason = { Tagged = { [boss] = "tag" } }
	news.Anchors = {}
	check(Clashes(300.6)[1].Ent == boss, "news: of men doing as much, the named one is followed")
	sv.TW.Reason = nil
	-- A man doing nothing is not the show, whatever his rank: the camera goes to whoever is fighting.
	local function Still(man) function man:GetVelocity() return { LengthSqr = function() return 0 end } end return man end
	local idle = Still(Soldier(300, 40))
	local gunner = Still(Soldier(-600, 40))
	gunner.TW_Squad = { Base = red }
	Squads({ idle, gunner }, { Still(Soldier(800, 40)) })
	sv.TW.Reason = { Tagged = { [idle] = "tag" } }
	local fights, driving = news.Clash, Unit(red, 0)
	driving.Baseplate.GetVelocity = function() return { LengthSqr = function() return 90000 end } end
	sv.TW.Units = { All = function() return { driving } end } -- something else moves near: not this man's doing
	news.Anchors, news.Spots, news.Was, news.Acted = {}, {}, {}, {}
	local quiet = Clashes(300.7)[1]
	check(quiet and quiet.Score <= news.STILL, "news: a fight filmed on men who do nothing is not worth staying on (" .. tostring(quiet and quiet.Score) .. ")")
	news.Watchers[gunner] = { Cur = 0, Next = 0 }
	hooks.EntityFireBullets(gunner, { Src = Vector(-600, 40, 0), Attacker = gunner })
	local loud = Clashes(300.8)[1]
	check(loud and loud.Ent == gunner, "news: the man shooting is followed, not the named one standing by")
	check(loud and loud.Score > news.STILL, "news: and his fight counts in full")
	news.Watchers[gunner], news.Spots, news.Acted, news.Anchors, news.Clash = nil, {}, {}, {}, fights
	sv.TW.Units, sv.TW.Reason = { All = function() return {} end }, nil
	Squads({ r1, r2, r3 }, { b1 })
	check(clash[1] and clash[1].Ent and clash[1].Other and clash[1].Score >= 50 and clash[1].Score <= 99, "news: a clash is filmed on its closest pair")
	b1.X = 900
	check(Clashes(301)[1].Id == clash[1].Id, "news: the same clash keeps its id while the men move")
	local r4 = Soldier(-500)
	Squads({ r1, r4, r2, r3 }, { b1 })
	local grown = Clashes(302)
	check(#grown == 1 and grown[1].Id == clash[1].Id and grown[1].Score > clash[1].Score, "news: a bigger fight is still one story, worth more")
	local r5, b5 = Soldier(20000), Soldier(20600)
	Squads({ r1, r4, r5 }, { b1, b5 })
	check(#Clashes(303) == 2, "news: two fights apart are two stories")
	b1.X, b5.X = 5000, 30000
	local closing = Clashes(304)
	check(#closing == 1 and closing[1].Kind == k.Move and closing[1].Title == "Red closing on Blue" and closing[1].Score <= 25 and closing[1].Ent,
		"news: with no fight, the nearest enemies about to meet are filmed, on a man")
	local sat1, sat2, sat3 = Still(Soldier(60000, 0)), Still(Soldier(60000, 50)), Still(Soldier(64000))
	Squads({ sat1, sat2 }, { sat3 })
	Clashes(304.2)
	local lull = Clashes(304.4)
	check(#lull == 1 and lull[1].Title == "All quiet" and lull[1].Sub ~= "" and lull[1].Score <= news.STILL, "news: men who stand still are closing on nobody: it is called a lull")
	local goer = Soldier(50000)
	Squads({ sat1, sat2, goer }, { sat3 })
	local moving = Clashes(304.6)
	check(#moving == 1 and moving[1].Ent == goer and moving[1].Title == "Red closing on Blue", "news: whoever is on his way is filmed, though others stand nearer the enemy")
	goer.X = 49000
	check(Clashes(304.8)[1].Title == "Red on the move", "news: and is not said to close in while he walks away")
	Squads({ r1, r4, r5 }, { b1, b5 })
	b1.Hp, b5.Hp = 0, 0
	check(#Clashes(305) == 0, "news: the dead do not fight, and nothing is filmed when no enemy is left")
	b1.Hp, b5.Hp = 50, 50
	Squads({ r1, r4 }, {})
	check(#Clashes(306) == 0, "news: one side alone is not a fight")
	local crowd = {}
	for i = 1, 300 do crowd[i] = Soldier(i * 10, 90000) end
	Squads(crowd, { Soldier(-3000, 90000) })
	local before = os.clock()
	Clashes(307)
	check(news.Scan.Men == 160 and os.clock() - before < 1, "news: the scan looks at 160 men at most (" .. tostring(news.Scan.Men) .. ")")
	Squads({ r1 }, { Soldier(300) })
	Clashes(308)
	check(news.Scan.Men == 2 and news.Scan.Fights == 1 and globals.TW_CamFights == 1 and type(globals.TW_CamScan) == "number" and news.Scan.Worst >= 0,
		"news: how long the scan took and how many fights it found are kept for the screen")
	-- A shot at a place that has gone quiet is over, though its heat lingers.
	sv.TW.Infantry = nil
	news.Spots = { [1] = { X = 5000, Y = 0, Z = 0, Heat = 30, At = 400, Last = 388, Sides = {} } }
	check(#Clashes(400) == 0, "news: gunfire from twelve seconds ago is not live")
	news.Spots[1].Last = 398
	check(#news.Gather(400) == 1, "news: gunfire just now is")
	news.Spots = {}

	-- A body lying where nothing moves is not worth a camera; the same news with men moving by is.
	local function Score(kind, now)
		for _, story in ipairs(news.Gather(now)) do if story.Kind == kind then return story.Score end end
	end
	sv.TW.Units = { All = function() return {} end }
	news.Spots = {}
	news.Moment(k.Fall, "fall:x", 105, Vector(9000, 0, 0), "Someone has fallen", "Red", nil, nil, 25)
	news.Events[#news.Events].At = 90
	check(Score(k.Fall, 101) == news.STILL, "news: an old body with nothing moving by it drops to the bottom")
	local walker = { Valid = true, Health = function() return 50 end, GetPos = function() return Vector(9200, 0, 0) end,
		GetVelocity = function() return { LengthSqr = function() return 150 * 150 end } end, EntIndex = function() return 900 end }
	sv.TW.Infantry = { Squads = { { Base = red, Members = { walker } } } }
	check(Score(k.Fall, 101) == 105, "news: with men moving by, it is still a story")
	sv.TW.Infantry = nil
	local ply = { Valid = true }
	news.Where = { [5] = Vector(10, 0, 0) }
	news.Watchers[ply] = { Cur = 5, Next = 999 }
	hooks.SetupPlayerVisibility(ply)
	check(#pvs == 1 and pvs[1].x == 10, "news: only places the server chose are opened to a watcher")
	news.Watchers[ply] = { Cur = 60001, Next = 5, Until = 999 }
	news.Tick(101)
	check(#news.Eyes == 1 and news.Eyes[1].x == 10, "news: on an aircraft the server has not seen, its eyes stay on the last fight")
	news.Watchers[ply] = nil

	-- On screen -----------------------------------------------------------------------------------------------------
	local now, alive, down, command2, think, queue = 10, true, {}, nil, nil, {}
	local focus = true
	local screen, receivers = {}, {}
	local vValue = {}
	vValue.__index = { SetUnpacked = function(v, x, y, z) v.x, v.y, v.z = x, y, z end, Set = function(v, o) v.x, v.y, v.z = o.x, o.y, o.z end,
		Angle = function() return { p = 0, y = 0, r = 0 } end }
	local function Vec(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vValue) end
	local function Pop() return table.remove(queue, 1) end
	local me = { Valid = true, Alive = function() return alive end, IsTyping = function() return false end }
	local man = { IsNPC = function() return true end, IsNextBot = function() return false end, IsDormant = function() return false end, Health = function() return 50 end }
	local empty = {}
	local function Crowd(at) return empty[math.floor(at.x / 1000)] and {} or { man } end
	local cl = Env({
		Vector = Vec, Color = function(r, g, bl) return { r = r, g = g, b = bl } end, MASK_SOLID = 1, CONTENTS_WATER = 32, Angle = function(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end,
		RealTime = function() return now end, RealFrameTime = function() return 0.01 end, SysTime = function() return 0 end,
		CurTime = function() return now end, game = { GetTimeScale = function() return 1 end },
		LocalPlayer = function() return me end, Entity = function() return nil end,
		input = { IsButtonDown = function(code) return down[code] == true end, IsKeyDown = function(code) return down[code] == true end },
		KEY_W = 33, KEY_A = 11, KEY_S = 29, KEY_D = 14, KEY_SPACE = 65, KEY_ESCAPE = 70,
		gui = { IsConsoleVisible = function() return false end, IsGameUIVisible = function() return false end },
		system = { HasFocus = function() return focus end }, concommand = { Add = function(_, fn) command2 = fn end },
		net = { Receive = function(name, fn) receivers[name] = fn end, ReadUInt = Pop, ReadVector = Pop, ReadString = Pop },
		util = { TraceHull = function(t) t.output.Fraction, t.output.Hit, t.output.StartSolid = 1, false, false end,
			TraceLine = function(t) t.output.Fraction = 1 end, PointContents = function() return 0 end },
		hook = { Add = function(event, _, fn) screen[event] = fn end, Remove = function() end },
		TW = { ClientCV = { BattleCamDead = { GetBool = function() return true end } } },
		ents = { FindInSphere = function(at) return Crowd(at) end }, GetGlobalFloat = function() return 0.04 end, GetGlobalInt = function() return 2 end,
	})
	Load("sh_battlecam.lua", cl)
	Load("cl_battlecam_fly.lua", cl)
	Load("cl_battlecam.lua", cl)
	Load("cl_battlecam_screen.lua", cl)
	think = screen.Think
	local view = cl.TW.Cam

	-- One drone, flown and never placed --------------------------------------------------------------------------------
	local fly = view.Fly
	local function Drone() return { X = 0, Y = 0, Z = 600, VX = 0, VY = 0, VZ = 0, Yaw = 0, Pitch = 20, Held = 0 } end
	local d, dt, jump, jerk, reached, past = Drone(), 0.02, 0, 0, nil, 0
	for i = 1, 700 do
		local x, y, z, vx = d.X, d.Y, d.Z, d.VX
		fly.Step(d, 20000, 0, 900, dt)
		jump = math.max(jump, math.sqrt((d.X - x) ^ 2 + (d.Y - y) ^ 2 + (d.Z - z) ^ 2))
		jerk = math.max(jerk, math.abs(d.VX - vx))
		past = math.max(past, d.X - 20000)
		if not reached and math.abs(d.X - 20000) < 300 then reached = i * dt end
	end
	check(jump <= 5500 * dt + 1 and jerk <= 6500 * dt, "flight: across the map it never jumps, and speeds up and brakes gradually (" .. jump .. ", " .. jerk .. ")")
	check(reached and reached < 7 and past < 250 and math.abs(d.Z - 900) < 150, "flight: it gets there quickly and settles without flying past (" .. tostring(reached) .. ")")
	d = Drone()
	local high = 0
	local function Wall(from, x, y, z) return math.max(from.X, x) > 1500 and math.min(from.X, x) < 1700 and math.min(from.Z, z) < 1600 end
	for _ = 1, 600 do fly.Step(d, 3000, 0, 600, dt, Wall) high = math.max(high, d.Z) end
	check(high > 1500 and math.abs(d.X - 3000) < 300, "flight: it goes over a wall in its way and carries on (" .. high .. ")")
	d = Drone()
	for _ = 1, 900 do fly.Step(d, 3000, 0, 600, dt, function() return true end) end
	check(math.abs(d.X - 3000) < 300, "flight: walled in, it slips through and does not stick")
	d = Drone()
	local turn = 0
	for _ = 1, 300 do
		local was = d.Yaw
		fly.Aim(d, -2000, 10, 0, dt)
		turn = math.max(turn, math.abs((d.Yaw - was + 180) % 360 - 180))
	end
	check(turn <= 120 * dt + 0.01 and math.abs(math.abs(d.Yaw) - 180) < 3, "flight: the view swings round to the fight, never snaps (" .. turn .. ")")
	local f = { X = 0, Y = 0, Z = 0, Radius = 220, Spread = 0, Reach = 2000 }
	local _, _, low = fly.Station(f, 0, 1, 0)
	local _, _, raised = fly.Station(f, 0, 1, 0.5)
	local nx = fly.Station(f, 0, 0.5, 0)
	local fx = fly.Station(f, 0, 2.2, 0)
	f.Reach, f.Spread = 2000, 3000
	check(raised > low + 150 and nx < 700 and fx > 1800 and fly.Station(f, 0, 2.2, 0) <= 2800, "flight: turning lifts it, the wheel moves it in and out, within what the server shows")

	-- Following: low and close, behind whoever it is on, from a side they can be seen from -----------------------------
	local plain = cl.util.TraceHull
	local function Man(vx) return { X = 0, Y = 0, Z = 36, SX = 0, SY = 0, SZ = 36, Radius = 40, Spread = 0, Reach = 2000, VX = vx or 0, VY = 0 } end
	local function Fresh() return { X = 0, Y = 600, Z = 600, VX = 0, VY = 0, VZ = 0, Yaw = 0, Pitch = 20, Held = 0, Climb = 0, Room = 1,
		Orbit = math.pi / 2, Spin = 1, LookAt = 0, LX = 0, LY = 0, LZ = 36 } end
	local function Film(d, f, seconds) for i = 1, seconds * 20 do fly.Pilot(d, f, nil, {}, i * 0.05, 0.05, 0, 1, 0) end end
	local man, eye = Man(150), Fresh()
	Film(eye, man, 8)
	local out = math.sqrt(eye.X ^ 2 + eye.Y ^ 2)
	check(eye.X < -100 and out < 420 and eye.Z - man.SZ < 200, "follow: it comes down close behind a marching man, so where he goes is ahead ("
		.. math.floor(eye.X) .. ", " .. math.floor(out) .. " out, " .. math.floor(eye.Z - man.SZ) .. " up)")
	cl.util.TraceHull = function(t) -- a wall 100 u to the north: nothing beyond it can see him
		local out, from, to = t.output, t.start, t.endpos
		out.StartSolid = false
		out.Fraction = (to.y > 100 and from.y <= 100) and (100 - from.y) / (to.y - from.y) or 1
		out.Hit = out.Fraction < 1
	end
	man, eye = Man(), Fresh()
	eye.Y = 0
	Film(eye, man, 8)
	check(eye.Y < 100, "follow: a wall on the side it wanted moves it to a side that can see him (" .. math.floor(eye.Y) .. ")")
	cl.util.TraceHull = function(t) -- a low room: nothing rises above 130
		local out, from, to = t.output, t.start, t.endpos
		out.StartSolid = false
		out.Fraction = to.z > 130 and math.max(0, (130 - from.z) / (to.z - from.z)) or 1
		out.Hit = out.Fraction < 1
	end
	man, eye = Man(), Fresh()
	eye.Z = 100
	Film(eye, man, 8)
	check(eye.Z < 140 and math.sqrt(eye.X ^ 2 + eye.Y ^ 2) > 120, "follow: under a low ceiling it stays inside the room, not above it (" .. math.floor(eye.Z) .. ")")
	cl.util.TraceHull = function(t) -- something between the drone and its spot, nothing between the man and the spot
		local out, from = t.output, t.start
		local mine = math.abs(from.x) < 1 and math.abs(from.y) < 1
		out.StartSolid, out.Hit, out.Fraction = false, not mine, mine and 1 or 0.5
	end
	man, eye = Man(), Fresh()
	eye.X, eye.Y, eye.Z = 200, 250, 150
	local climbed = 0
	for i = 1, 60 do fly.Pilot(eye, man, nil, {}, i * 0.05, 0.05, 0, 1, 0) climbed = math.max(climbed, eye.Z) end
	check(climbed < 200, "follow: a corner on a short move does not send it climbing (" .. math.floor(climbed) .. ")")
	cl.util.TraceHull = plain

	-- Leaves stop no trace: a subject nobody could see in the picture is tried from another side, then given up ------------
	man, eye = Man(), Fresh()
	Film(eye, man, 4)
	local shot, blind, gaveUp = {}, eye.Orbit, nil
	check(fly.Judge(shot, eye, nil, 100) == false and fly.Judge(shot, eye, 0.6, 101) == false and not eye.Shuns, "sight: seen, or not to be told, changes nothing")
	check(fly.Judge(shot, eye, 0, 101.5) == false and not eye.Shuns, "sight: a trunk passing by for half a second changes nothing")
	fly.Judge(shot, eye, 0, 102.5)
	check(eye.Shuns and #eye.Shuns == 1, "sight: hidden for a second, that side is shunned")
	fly.Pilot(eye, man, nil, {}, 102.5, 0.05, 0, 1, 0)
	local gap = math.abs((eye.Orbit - blind + math.pi) % (math.pi * 2) - math.pi)
	check(gap > 0.6 or math.abs(eye.Climb) >= 0.6, "sight: it films from another side or height at once (" .. gap .. ", " .. eye.Climb .. ")")
	local held = eye.Orbit
	for i = 1, 40 do fly.Pilot(eye, man, nil, {}, 102.5 + i * 0.05, 0.05, 0, 1, 0) end
	check(math.abs(eye.Orbit - held) < 0.01, "sight: a side that works is kept")
	for i = 1, 40 do
		local t = 102.5 + i * 0.25
		if fly.Judge(shot, eye, 0, t) then gaveUp = t break end
		fly.Pilot(eye, man, nil, {}, t, 0.05, 0, 1, 0)
	end
	check(gaveUp and gaveUp - 101 > 6.9 and gaveUp - 101 < 7.6 and #eye.Shuns >= 3 and #eye.Shuns <= 6, "sight: tried from several sides, then left (" .. tostring(gaveUp) .. ")")
	fly.Pilot(eye, man, nil, {}, 130, 0.05, 0, 1, 0)
	check(#eye.Shuns == 0, "sight: a shunned side is forgiven after a while")

	local function Tick(seconds) now = now + (seconds or 0.25) think() end

	down[33] = true -- held while the cam starts
	command2()
	Tick()
	check(view.Watching(), "on screen: a key already held when it starts does not end it")
	down[33] = nil
	Tick()
	local out, kept = {}, {}
	for code = 1, 113 do
		now = now + 1
		if not view.Watching() then command2() end
		Tick()
		down[code] = true
		Tick()
		if view.Watching() then kept[code] = true else out[#out + 1] = code end
		down[code] = nil
		Tick()
	end
	check(table.concat(out, ",") == "11,14,29,33,65,70", "on screen: only W A S D, Space and Escape leave (" .. table.concat(out, ",") .. ")")
	if not view.Watching() then now = now + 1 command2() end
	focus = false
	down[33] = true
	Tick()
	check(view.Watching() and screen.OnPauseMenuShow() == false and view.Watching(), "on screen: tabbing away keeps the show running, with no pause menu")
	focus, down[33] = true, nil
	Tick()
	check(screen.OnPauseMenuShow() == false and view.Watching(), "on screen: a pause menu nobody pressed Escape for is held back")
	check(screen.PlayerBindPress(me, "+use", true) == nil and view.Watching(), "on screen: other binds neither leave nor get swallowed")
	down[70] = true
	screen.OnPauseMenuShow()
	check(not view.Watching(), "on screen: Escape leaves")
	down[70] = nil

	now = now + 1
	command2()
	check(screen.HUDShouldDraw("CHudHealth") == false, "on screen: the HUD is hidden from the first moment")
	queue = { 1, 7, k.Duel, 90, Vec(0, 0, 0), 0, 0, 0, "Tank vs tank", "Red against Blue", 1, 2, 3, 0 }
	receivers[view.NET_LIST]()
	Tick() Tick(1)
	local frame = screen.CalcView(me, Vec(-4000, 0, 64), { p = 0, y = 0, r = 0 }, 75)
	check(frame and view.Current().Story.Id == 7 and frame.origin.x < -3900, "on screen: the drone takes off from your own eyes")
	check(screen.HUDShouldDraw("CHudHealth") == false and screen.HUDShouldDraw("CHudChat") == nil and screen.PreDrawViewModel() == true,
		"on screen: HUD and weapon hide, chat stays")
	-- The overlay runs with only what the client has: a mistake in it would otherwise show on the owner's screen first.
	local words = {}
	cl.TW.Holo = { LIGHT = { 170, 228, 255 }, Calm = function() return false end,
		Text2D = function(text) words[#words + 1] = text return 100, 20 end }
	cl.ScrW, cl.ScrH = function() return 1920 end, function() return 1080 end
	cl.surface = setmetatable({ GetTextSize = function() return 100, 20 end, GetTextureID = function() return 1 end },
		{ __index = function() return function() end end })
	cl.EyePos, cl.EyeAngles = function() return Vec(0, 0, 500) end, function() return { p = 20, y = 0 } end
	cl.TW.L = function(_, text, ...) return select("#", ...) > 0 and string.format(text, ...) or text end
	local grade
	cl.DrawColorModify = function(g) grade = g end
	cl.GetRenderTarget = function() return {} end
	local pushed = 0
	cl.render = setmetatable({ ReadPixel = function() return 5, 5, 5 end, PushRenderTarget = function() pushed = pushed + 1 end,
		PopRenderTarget = function() pushed = pushed - 1 end }, { __index = function() return function() end end })
	now = now + 0.6
	screen.CalcView(me, nil, nil, 75)
	screen.DrawOverlay()
	screen.RenderScreenspaceEffects()
	check(pushed == 0 and grade and grade["$pp_colour_contrast"] > 1.08 and grade["$pp_colour_contrast"] < 1.2, "on screen: in the dark the picture brightens, gradually")
	check(table.concat(words, "|"):find("Tank vs tank", 1, true) and table.concat(words, "|"):find("ALT", 1, true),
		"on screen: the story's caption and the drone's readout are drawn")
	check(not table.concat(words, "|"):find("SCAN", 1, true), "on screen: the scan timer is not drawn unless debug is on")
	cl.TW.CV = { DebugPrint = { GetBool = function() return true end } }
	for i = #words, 1, -1 do words[i] = nil end
	screen.DrawOverlay()
	check(table.concat(words, "|"):find("SCAN 0.04 MS   2 LIVE", 1, true), "on screen: with debug on, the scan timer and the live fights are shown")
	cl.TW.CV = nil
	view.Current().Ent = { Valid = true, GetNW2String = function() return "Sergeant Moreno\n1 2 3\nmoving on Crow Field\nto take back what they lost" end }
	for i = #words, 1, -1 do words[i] = nil end
	screen.DrawOverlay()
	check(table.concat(words, "|"):find("Sergeant Moreno,  moving on Crow Field|to take back what they lost", 1, true), "on screen: who is followed, what they are doing and why")
	view.Current().Ent = nil
	view.Current().Arc = { Name = "Red marches on Blue", Since = now - 75, Losses = 2, X = 0, Y = 0, Heat = 60, At = now, Spread = 0, Ids = {} }
	for i = #words, 1, -1 do words[i] = nil end
	screen.DrawOverlay()
	check(table.concat(words, "|"):find("Red marches on Blue   1:15   2 lost", 1, true), "on screen: the storyline is named over the shot, with how long and how costly")
	view.Current().Arc = nil
	-- The same file loaded again in the middle of a show keeps it running.
	local asked = view.Asked()
	Load("cl_battlecam.lua", cl)
	check(cl.TW.Cam.Watching() and cl.TW.Cam.Asked() == asked, "on screen: loading the file again keeps the show on")
	think, focus = screen.Think, true
	queue = { 1, 7, k.Duel, 90, Vec(0, 0, 0), 0, 0, 0, "Tank vs tank", "Red against Blue", 1, 2, 3, 0 }
	receivers[view.NET_LIST]()
	Tick() Tick(1)
	screen.CalcView(me, Vec(-4000, 0, 64), { p = 0, y = 0, r = 0 }, 75)
	queue = { 2, 8, k.Fall, 120, Vec(0, 0, 0), 0, 0, 0, "Holm has fallen", "Red", 1, 2, 3, 7, k.Duel, 90, Vec(0, 0, 0), 0, 0, 0, "Tank vs tank", "Red against Blue", 1, 2, 3, 0 }
	receivers[view.NET_LIST]()
	Tick()
	for i = #words, 1, -1 do words[i] = nil end
	screen.DrawOverlay()
	check(table.concat(words, "|"):find("Holm has fallen", 1, true) and view.Current().Story.Id == 7, "on screen: the news runs as a headline while the fight stays on")
	local cleared = 0
	local cmd = { ClearMovement = function() cleared = cleared + 1 end, ClearButtons = function() cleared = cleared + 1 end }
	screen.CreateMove(cmd)
	check(cleared == 2, "on screen: the body holds still under the camera")
	now = now + 3 -- the camera stopped drawing (an error, another addon's view)
	cleared = 0
	screen.CreateMove(cmd)
	check(cleared == 0 and screen.HUDShouldDraw("CHudHealth") == nil, "on screen: a camera that stops gives back HUD and controls by itself")
	local mouse = { SetMouseX = function() end, SetMouseY = function() end }
	now = now - 3
	local biggest = 0
	local function Run(seconds)
		for _ = 1, math.floor(seconds / 0.05) do
			now = now + 0.05
			local was = screen.CalcView(me, nil, nil, 75).origin
			local x, y = was.x, was.y
			local got = screen.CalcView(me, nil, nil, 75).origin
			biggest = math.max(biggest, math.sqrt((got.x - x) ^ 2 + (got.y - y) ^ 2))
		end
		return screen.CalcView(me, nil, nil, 75)
	end
	Run(8)
	queue = { 1, 9, k.Duel, 200, Vec(9000, 0, 0), 0, 0, 0, "Another fight", "Over there", 1, 2, 3, 0 }
	receivers[view.NET_LIST]()
	Tick(8)
	local there = Run(25)
	check(view.Current().Story.Id == 9 and there.origin.x > 6000 and biggest <= 5500 * 0.011, "on screen: it flies to the next fight and never teleports (" .. biggest .. ")")
	local function Off(seconds) -- degrees between where the view points and where the fight is
		local got = Run(seconds)
		local aim = view.Current().Aim
		local bearing = math.deg(math.atan2(aim.y - got.origin.y, aim.x - got.origin.x))
		return math.abs((got.angles.y - bearing + 180) % 360 - 180)
	end
	check(Off(5) < 20, "on screen: left alone it looks at the fight")
	check(screen.InputMouseApply(mouse, math.floor(math.pi / 0.003), 0) == true and view.Watching(), "on screen: the mouse looks around and does not leave")
	local away = Off(8)
	check(away > 155, "on screen: you can look right round and the view stays where you put it (" .. away .. ")")
	check(Off(20) < 30, "on screen: left alone long enough, it drifts back to the fight")
	check(screen.PlayerBindPress(me, "invprev", true) == true and view.User.Zoom < 1, "on screen: the wheel zooms in")
	queue = { 2, 9, k.Fight, 70, Vec(9000, 0, 0), 0, 0, 0, "Empty ground", "", 1, 2, 3, 11, k.Fight, 60, Vec(-5000, 0, 0), 0, 0, 0, "Live fight", "", 1, 2, 3, 0 }
	receivers[view.NET_LIST]()
	empty[9] = true
	Tick(1) Tick(1) Tick(1) Tick(1) Tick(1) -- empty for 2.5 s, then dropped
	check(view.Current().Story.Id == 11, "on screen: a fight with nothing alive near it is dropped for one with men in it (" .. tostring(view.Current().Story.Id) .. ")")
	empty[9] = nil
	Tick(1) Tick(1)
	check(view.Current().Story.Id == 11 or view.Current().Story.Id == 9, "on screen: it stays on a fight that has men")
	queue = { 1, 9, k.Fight, 70, Vec(9000, 0, 0), 0, 0, 0, "Another fight", "Over there", 1, 2, 3, 0 }
	receivers[view.NET_LIST]()
	Tick(25)
	check(screen.PlayerBindPress(me, "+forward", true) == true and not view.Watching(), "on screen: a movement bind leaves and does nothing else")
	screen.CreateMove(cmd)
	check(cleared == 0, "on screen: after leaving nothing touches movement")

	alive = false
	Tick() Tick(3)
	check(view.Watching(), "on screen: a moment after death the show starts")
	for i = #words, 1, -1 do words[i] = nil end
	screen.DrawOverlay()
	check(#words == 0, "on screen: a show nobody asked for writes nothing flat on the screen")
	check(screen.PlayerBindPress(me, "+jump", true) == nil and not view.Watching(), "on screen: dead, Space leaves and may respawn you")
	Tick(3)
	check(not view.Watching(), "on screen: dismissed, it stays away for that death")
	alive = true
	Tick()
	alive = false
	Tick() Tick(3)
	alive = true
	Tick()
	check(not view.Watching(), "on screen: a respawn comes back to your own eyes")
end
