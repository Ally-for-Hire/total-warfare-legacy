-- The judge's staged scenes (README.md "Minds, slice 2"). situations.py copies this into its own server clone in place of
-- probe.lua; builders do not edit it. It finds ground by geometry search, fields squads by the mod's normal path and writes
-- engine facts (positions, traces, sequences, bullets) to data/tw_judge/<test>.json. situations.py does all the scoring.
if not SERVER then return end
local DIR = "tw_judge"
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
file.CreateDir(DIR)
local G = include("tw_judge/situations_ground.lua")
local M, EYE, CHEST, Errors, Err = G.M, G.EYE, G.CHEST, G.Errors, G.Err
local Solid, Trace, Clear, Flat, Ground, Flood = G.Solid, G.Trace, G.Clear, G.Flat, G.Ground, G.Flood
local Node, Near, Ring, Open, Gunner, Bearing, FindCover = G.Node, G.Near, G.Ring, G.Open, G.Gunner, G.Bearing, G.FindCover
local V, ChestOf, Row, Record, Write, Unstaged = G.V, G.ChestOf, G.Row, G.Record, G.Write, G.Unstaged
local function Beat(text) file.Write(DIR .. "/progress.txt", text) end

-- Scene parts ---------------------------------------------------------------------------------------------------------
local function Base(pos)
	local b = ents.Create("tw_base")
	b:SetPos(pos + Vector(0, 0, 2))
	b:Spawn()
	b:Activate()
	b:SetExclusion(500) -- the smallest safe zone, and placed far off: no spawn shield in the scene
	b:SetIncomeMult(0) -- the side buys nothing more: the squad in the scene is the whole side
	b:SetPoints(0)
	return b
end
local function BaseSpot(q, away, not_near)
	local want = function(p) return (p - q):Dot(away) > 0 and (not not_near or Flat(p, not_near) > 700) end
	return Near(900, 4000, q, want, 100) or Near(700, 30000, q, function(p) return not not_near or Flat(p, not_near) > 700 end, 100)
end
local function Scrub()
	for _, class in ipairs({ "tw_base", "tw_soldier", "prop_ragdoll" }) do
		for _, e in ipairs(ents.FindByClass(class)) do SafeRemoveEntity(e) end
	end
	for _, bot in ipairs(player.GetBots()) do bot:Kick("scene over") end
end
local function Wait(secs)
	local till = CurTime() + secs
	while CurTime() < till do coroutine.yield() end
end
local function Squad(base, at, n)
	local squad = TW.Infantry.SpawnSquad(base, at, "rifle", n)
	if not squad or #squad.Members < 6 then return end
	local men = {}
	for i, m in ipairs(squad.Members) do men[i] = m end
	return men, squad
end
local function MachineGunner(base, g, face)
	local squad = TW.Infantry.SpawnSquad(base, g, "rifle", 1)
	local npc = squad and squad.Members[1]
	if not IsValid(npc) then return end
	npc:SetPos(g)
	npc:SetAngles(Angle(0, (face - g):Angle().y, 0))
	npc:Seat(g) -- the mod's emplacement calls (sv_emplace.lua): pinned to the spot, firing the heavy machine gun
	npc:Man("tw_hmg")
	return npc
end

-- The scenes ----------------------------------------------------------------------------------------------------------
local Geo, Size

local function S1()
	for _ = 1, 6 do
		Scrub() Wait(2)
		local geo = FindCover()
		if not geo then break end
		local home, foe = BaseSpot(geo.q, geo.q - geo.g), BaseSpot(geo.g, geo.g - geo.q, geo.q)
		if home and foe then
			local foeBase = Base(foe)
			local men = Squad(Base(home), geo.q, Size) -- the squad under test is fielded first: tw_mind takes squads in the order they appear
			local gun = men and MachineGunner(foeBase, geo.g, geo.q)
			local all = gun ~= nil
			for _, m in ipairs(men or {}) do all = all and Clear(geo.g + EYE, ChestOf(m)) end
			if all then
				Geo = geo
				gun:SetMaxHealth(1000000) gun:SetHealth(1000000) -- the gun stays up: both halves of the test need him
				local samples = Record(90, men, gun)
				local cover = {}
				for i, p in ipairs(geo.cover) do cover[i] = V(p) end
				return Write("S1", { staged = true, geo = { q = V(geo.q), g = V(geo.g), cover = cover, way = geo.way and V(geo.way), kinds = geo.kinds }, samples = samples })
			end
		end
	end
	Unstaged("S1", "no open ground with cover within 15 m and a gunner spot 40 to 60 m off that held a squad")
end

local function S1x()
	-- where the wall was, in the gunner's frame: from S1 on this map when it staged, else 8 m square to the line of fire
	local offset = Vector(0, 8 * M, 0)
	if Geo then
		local d = Geo.cover[1] - Geo.q
		d:Rotate(Angle(0, -(Geo.g - Geo.q):Angle().y, 0))
		offset = d
	end
	for _ = 1, 500 do
		Scrub() Wait(0.2)
		local q = Node()
		if not q then break end
		local g = Open(q) and Gunner(q)
		if g then
			local hidden = 0
			for _, p in ipairs(Flood(q, q, 15 * M)) do if not Clear(g + EYE, p + CHEST) then hidden = hidden + 1 end end
			local home, foe = hidden == 0 and BaseSpot(q, q - g), hidden == 0 and BaseSpot(g, g - q, q)
			local foeBase = home and foe and Base(foe)
			local men = foeBase and Squad(Base(home), q, Size)
			local gun = men and MachineGunner(foeBase, g, q)
			if gun then
				gun:SetMaxHealth(1000000) gun:SetHealth(1000000)
				local marks = {}
				for i, turn in ipairs({ 0, 90, 180, 270 }) do
					local d = Vector(offset.x, offset.y, 0)
					d:Rotate(Angle(0, (g - q):Angle().y + turn, 0))
					marks[i] = V(q + d)
				end
				return Write("S1x", { staged = true, geo = { q = V(q), g = V(g), marks = marks }, samples = Record(10, men, gun) })
			end
		end
	end
	Unstaged("S1x", "no open ground with nothing to hide behind within 15 m and a gunner spot 40 to 60 m off")
end

-- S4's ground: a spot the gunner sees, 10 to 20 m from hidden ground with room for the rest of the squad.
local function MateGround(geo)
	local eye = geo.g + EYE
	for i, c in ipairs(geo.cover) do
		if i > 4 then return end
		local hidden = Flood(c, c, 8 * M, function(p) return not Clear(eye, p + CHEST) and not Clear(eye, p + Vector(0, 0, 56)) end)
		for _, p in ipairs(Flood(c, c, 20 * M)) do
			if Flat(p, c) >= 10 * M and Clear(eye, p + CHEST) and Clear(eye, p + Vector(0, 0, 8)) then
				local spots = {}
				for _, h in ipairs(hidden) do if Flat(h, p) >= 10 * M and Flat(h, p) <= 20 * M then spots[#spots + 1] = h end end
				if #spots >= 5 then return { geo = geo, mark = p, spots = spots } end
			end
		end
	end
end

local Mate
local function S4(test, armed)
	for try = 1, 8 do
		if Mate then break end
		local geo = try == 1 and Geo or FindCover()
		if not geo then break end
		Mate = MateGround(geo)
	end
	if not Mate then return Unstaged(test, "no watched ground 10 to 20 m from hidden ground that holds a squad") end
	Scrub() Wait(3)
	local geo, mark, spots = Mate.geo, Mate.mark, Mate.spots
	local eye = geo.g + EYE
	local home, foe = BaseSpot(spots[1], spots[1] - geo.g), BaseSpot(geo.g, geo.g - spots[1], spots[1])
	if not (home and foe) then return Unstaged(test, "no room for the bases") end
	local other = Base(foe) -- built in the control too: with one base the squad comes out as another faction
	local n = math.min(Size, #spots + 1)
	local men = Squad(Base(home), geo.q, n) -- fielded on the open spot (room for all), moved into cover this same frame
	local gun = men and armed and MachineGunner(other, geo.g, mark) or nil
	if not men or (armed and not gun) then return Unstaged(test, "the squad or the gunner did not spawn") end
	local pick = #men
	while pick > 2 and (G.Creature(men[pick]) or men[pick].Arch) do pick = pick - 1 end
	men[pick], men[#men] = men[#men], men[pick]
	local mate = men[#men]
	local k = 0
	for i = 1, #men - 1 do
		repeat -- a tall body can show where the ground point did not: take the next spot
			k = k + 1
			if not spots[k] then return Unstaged(test, "too few spots hide a whole man") end
			men[i]:SetPos(spots[k])
		until not Clear(eye, ChestOf(men[i]))
	end
	mate:SetPos(mark)
	-- Down him through TW.Wounded.Catch. It refuses with no human near and rolls dice, so both are fixed for this one call.
	local drama, wounded = TW.Drama, TW.Wounded
	local near, roll = drama.HumanDist2, wounded.WOUND
	drama.HumanDist2, wounded.WOUND = function() return 0 end, 1
	local hit = DamageInfo()
	hit:SetDamage(200) hit:SetDamageType(DMG_BULLET)
	hit:SetAttacker(gun or game.GetWorld()) hit:SetInflictor(gun or game.GetWorld())
	local ok = wounded.Catch(mate, hit)
	drama.HumanDist2, wounded.WOUND = near, roll
	if not ok or not mate.TW_Down then
		return Unstaged(test, string.format("TW.Wounded.Catch refused (arch %s, drama on %s, already down %d, %s)",
			tostring(mate.Arch), tostring(drama.On()), #wounded.List, tostring(mate:GetModel())))
	end
	mate.TW_Down.Rest, mate.TW_Down.Until = true, CurTime() + 65 -- he stays where the gunner sees him, and lasts the 60 s
	local others = {}
	for i = 1, #men - 1 do others[i] = men[i] end
	local samples = Record(armed and 60 or 15, others, gun, eye, function(s)
		s.d = Row(mate, IsValid(gun) and gun:Health() > 0 and gun:GetPos() + EYE or eye)
		s.smoke = false
		local to = IsValid(mate) and mate:GetPos() + CHEST or mark
		for _, e in ipairs(ents.FindAlongRay(eye, to, Vector(-100, -100, -100), Vector(100, 100, 100))) do
			if string.find(e:GetClass(), "smoke", 1, true) then s.smoke = true end
		end
	end)
	Write(test, { staged = true, geo = { g = V(geo.g), mark = V(mark), cover = V(spots[1]) }, samples = samples })
end

local function FindAmbush()
	local first = Geo and { Geo.q } or {}
	for _ = 1, 200 do
		local q = table.remove(first) or Node()
		if not q then return end
		coroutine.yield()
		local ring = Ring(q, 170)
		local function Hidden(p)
			for _, at in ipairs(ring) do if Clear(at + EYE, p + CHEST) then return false end end
			return true
		end
		local a = Open(q) and Near(20 * M, 48 * M, q, function(p)
			if not Hidden(p) then return false end
			for _, at in ipairs(ring) do if Clear(p + EYE, at + EYE) then return true end end
			return false
		end)
		local b = a and Near(12 * M, 60 * M, q, function(p) return Flat(p, a) >= 20 * M + 30 and Hidden(p) end)
		if b then
			local c = Near(Flat(b, q) - 200, Flat(b, q) + 200, q, function(p)
				return Hidden(p) and Bearing(q, p, b) >= 60 and Bearing(q, p, a) >= 60
			end)
			if c then return q, a, b, c end
		end
	end
end

local Ambush
local function S5(test, burst)
	Scrub() Wait(3)
	if not Ambush then
		local q, a, b, c = FindAmbush()
		Ambush = q and { q = q, a = a, b = b, c = c }
	end
	if not Ambush then return Unstaged(test, "no hidden firing spot, second hidden spot and control point round open ground") end
	local q, a, b = Ambush.q, Ambush.a, Ambush.b
	local home = BaseSpot(q, q - a)
	if not home then return Unstaged(test, "no room for the base") end
	util.PrecacheModel("models/player/kleiner.mdl")
	local bot = player.CreateNextBot("Judge")
	if not IsValid(bot) then return Unstaged(test, "no bot player slot") end
	bot:SetPos(a)
	Wait(1)
	bot:SetPos(a) bot:GodEnable() bot:SetEyeAngles((q - a):Angle())
	local men = Squad(Base(home), q, Size)
	if not men then return Unstaged(test, "the squad did not spawn") end
	for _, m in ipairs(men) do
		if Clear(m:GetPos() + EYE, a + CHEST) then return Unstaged(test, "a man sees the shooter's first spot") end
	end
	local fired, moved, nextShot = 0, false, 0
	local samples = Record(60, men, bot, nil, function(s)
		if burst and fired < 10 and s.t >= nextShot then
			for _, m in ipairs(men) do
				if IsValid(m) and Clear(bot:GetPos() + EYE, m:GetPos() + EYE) then
					nextShot, fired = s.t + 0.1, fired + 1
					-- the judge scatters these itself: the engine gives a player's bullets no scatter outside a user command
					local aim = (m:GetPos() - bot:GetPos()):GetNormalized() + VectorRand() * 0.02
					bot:FireBullets({ Attacker = bot, Src = bot:GetPos() + EYE, Dir = aim:GetNormalized(), Num = 1, Damage = 5, Spread = Vector(), Tracer = 1 })
					break
				end
			end
		end
		if not moved and s.t >= 2 then
			bot:SetPos(b) -- nobody sees either spot, so the move is instant
			moved = true
		end
		s.moved = moved
	end)
	if burst and fired == 0 then return Unstaged(test, "the shooter had no line to fire along") end
	Write(test, { staged = true, fired = fired, geo = { q = V(q), a = V(a), b = V(b), c = V(Ambush.c) }, samples = samples })
end

local Tests = { S1 = S1, S1x = S1x, S4 = function() S4("S4", true) S4("S4c", false) end,
	S5 = function() S5("S5", true) end, S5x = function() S5("S5x", false) end }

local function Run()
	-- The judge's own dice: math.randomseed would reach into the engine the scenes are measuring.
	local state = (Job.seed or 1) % 2147483646 + 1
	local function Rand(n) state = state * 48271 % 2147483647 return state % n + 1 end
	G.Load(TW.Nav.Pos, TW.Nav.Count, Rand)
	Size = 5 + Rand(5)
	-- The squad under test is chosen by the cvar tw_mind (number of squads on the algorithm). Absent or 0: the old behaviour.
	local cv = GetConVar("tw_mind")
	if Job.mind and cv then RunConsoleCommand("tw_mind", tostring(Job.mind)) end
	if Job.trace and GetConVar("tw_mind_trace") then RunConsoleCommand("tw_mind_trace", "1") end
	G.Mind = { asked = Job.mind, exists = cv ~= nil, trace = Job.trace and GetConVar("tw_mind_trace") ~= nil or false }
	TW.WatchAll = true -- the mod's own test switch: soldiers animate as if a player watched
	while TW.JobRunning("inf_warmup") do coroutine.yield() end
	Wait(3)
	for _, name in ipairs(Job.tests or { "S1", "S1x", "S4", "S5", "S5x" }) do
		if Tests[name] then
			G.Rewind()
			local ok, why = xpcall(Tests[name], debug.traceback) -- LuaJIT: a coroutine may yield across xpcall
			if not ok then Err(why) Unstaged(name, "probe error: " .. tostring(why)) end
		end
	end
	Scrub()
end

local function Done(why)
	hook.Remove("Think", "TWJudgeScene")
	file.Write(DIR .. "/done.txt", why)
end
local function Go()
	G.HookShots()
	local co = coroutine.create(Run)
	local beatAt = 0
	hook.Add("Think", "TWJudgeScene", function()
		if SysTime() >= beatAt then beatAt = SysTime() + 3 Beat("scene time " .. math.floor(CurTime())) end
		local ok, why = coroutine.resume(co)
		if not ok then Done("error") Err(why) Unstaged("fatal", tostring(why)) return end
		if coroutine.status(co) == "dead" then Done("done") end
	end)
end

hook.Add("InitPostEntity", "TWJudgeScene", function()
	local tries = 0
	Beat("waiting for the mod and its navigation")
	timer.Create("TWJudgeWait", 2, 0, function()
		tries = tries + 1
		Beat("waiting for navigation " .. tries)
		if TW and TW.War and TW.Nav then
			if TW.Nav.Ready then timer.Remove("TWJudgeWait") return Go() end
			if not TW.JobRunning("nav_build") then TW.Nav.Build() end
		end
		if tries > 150 then timer.Remove("TWJudgeWait") Unstaged("fatal", "navigation never ready") Done("no nav") end
	end)
end)
