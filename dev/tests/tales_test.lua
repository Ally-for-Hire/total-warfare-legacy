-- Stories (sv_folk.lua, sv_tales.lua): soldiers get names, buddies and records, and what the war reports becomes a camera
-- moment. The aim is stories to watch. Nothing spawns, moves or draws; tw_drama 0 tells nothing.
return function(check, root)
	local keep = { TW = TW, CurTime = CurTime, IsValid = IsValid, hook = hook, Vector = Vector }
	local clock, drama, moments = 100, true, {}
	CurTime = function() return clock end
	IsValid = function(e) return e ~= nil and e.Valid ~= false end
	local hooks = {}
	hook = { Add = function(ev, name, fn) hooks[ev .. "|" .. name] = fn end }
	local function Man(x, squad, class)
		local m = { x = x, hp = 100, Valid = true, TW_Squad = squad }
		function m:Health() return self.hp end
		function m:GetPos() return { x = self.x, DistToSqr = function(a, b) return (a.x - b.x) ^ 2 end } end
		function m:GetClass() return class or "tw_soldier" end
		function m:EntIndex() return self.x end
		return m
	end
	local function Squad(n)
		local s = { Id = 7, Members = {}, Base = { name = "red" } }
		for i = 1, n do s.Members[i] = Man(i * 10, s) end
		return s
	end
	local camValue
	TW = { Drama = { On = function() return drama end },
		Cam = { KIND = { Fight = 3 }, SideOf = function(b) return b.name, "color" end,
			Moment = function(kind, key, score, pos, title, sub, color, ent, life) moments[#moments + 1] = { kind, key, score, title, sub, life } end },
		Infantry = { All = function() return {} end } }
	camValue = TW.Cam
	dofile(root .. "lua/tw/sv_folk.lua")
	dofile(root .. "lua/tw/sv_tales.lua")
	local f, t = TW.Folk, TW.Tales
	local kill = hooks["TW_NPCKilled|TW_Tales"]
	local credit = hooks["TW_NPCKilled|TW_Folk"]

	-- Names are generated, repeatable from the same dice and varied across them.
	local function Dice(seed) return function(a, b) seed = (seed * 1103515245 + 12345) % 2147483648 return b and a + seed % (b - a + 1) or 1 + seed % a end end
	check(f.Name(Dice(5)) == f.Name(Dice(5)), "folk: the same dice make the same name")
	local seen, ok = {}, true
	for s = 1, 40 do local n = f.Name(Dice(s)) seen[n] = true ok = ok and #n >= 3 and n:match("^%u%l+$") ~= nil end
	local distinct = 0 for _ in pairs(seen) do distinct = distinct + 1 end
	check(ok and distinct >= 25, "folk: names read as names and mostly differ")

	-- A record, with the nearest squadmate as the buddy.
	local sq = Squad(5)
	local a = sq.Members[1]
	local rec = f.Of(a)
	check(rec.Name and rec.Buddy == sq.Members[2] and f.Of(a) == rec, "folk: a soldier has one record, and his nearest squadmate is his buddy")
	sq.Members[2].hp = 0
	check(f.Of(a).Buddy == nil, "folk: a buddy who dies is no longer his buddy")
	credit(nil, a)
	credit(nil, a)
	check(f.Of(a).Kills == 2, "folk: kills are counted for the soldier who made them")
	credit(nil, Man(1, nil, "prop_physics"))
	check(f.Of(a).Kills == 2, "folk: only soldiers are credited")

	-- Last man standing.
	local fresh = Squad(5)
	for i = 1, 3 do fresh.Members[i].hp = 0 kill(fresh.Members[i]) end
	check(#moments == 0, "tales: two left is not yet a tale")
	fresh.Members[4].hp = 0 kill(fresh.Members[4])
	check(#moments == 1 and moments[1][4] == "Last man standing" and moments[1][5] == f.Of(fresh.Members[5]).Name, "tales: the last of a squad of five is a tale, with his name")
	check(moments[1][3] == t.SCORE.last and moments[1][6] == t.LIFE.last and moments[1][1] == 3, "tales: filed for the camera with its score and life")
	fresh.Members[5].hp = 0 kill(fresh.Members[5])
	check(#moments == 1, "tales: and told once")
	clock = clock + 100
	local small = Squad(3)
	small.Members[1].hp = 0 kill(small.Members[1]) small.Members[2].hp = 0 kill(small.Members[2])
	check(#moments == 1, "tales: a squad that never had four men has no last man")
	check(t.LastMan(1, 4, nil, 1) and not t.LastMan(2, 4, nil, 1) and not t.LastMan(1, 3, nil, 1) and not t.LastMan(1, 4, true, 1), "tales: the rule itself")
	check(not t.LastMan(1, 4, nil, 0) and not t.LastMan(1, 4, nil, nil), "tales: a last man who lost no buddy is not a tale")


	-- Rescue.
	local pair = Squad(2)
	local helper, downed = pair.Members[1], pair.Members[2]
	hooks["TW_Rescued|TW_Tales"](downed, helper)
	check(#moments == 2 and moments[2][4] == "Pulled to safety" and moments[2][5] == f.Of(helper).Name .. " and " .. f.Of(downed).Name, "tales: a rescue names both men")
	check(f.Of(helper).Saves == 1 and f.Of(downed).Downed == 1, "tales: and goes in both records")
	hooks["TW_Rescued|TW_Tales"](downed, helper)
	check(#moments == 2, "tales: two rescues in a few seconds are one tale")
	clock = clock + t.GAP_S + 1
	hooks["TW_Rescued|TW_Tales"](downed, helper)
	check(#moments == 3, "tales: and the next one after a while is told")
	hooks["TW_Rescued|TW_Tales"](nil, helper)
	check(#moments == 3, "tales: a rescue with a man gone is ignored")

	-- Off switch and no camera.
	drama = false
	clock = clock + 100
	local off = Squad(5)
	for i = 1, 4 do off.Members[i].hp = 0 kill(off.Members[i]) end
	check(#moments == 3, "tales: with the drama off nothing is told")
	drama = true
	TW.Cam = nil
	clock = clock + 100
	local blind = Squad(5)
	blind.Id = 8
	for i = 1, 4 do blind.Members[i].hp = 0 kill(blind.Members[i]) end
	check(#moments == 3, "tales: with no camera nothing breaks")

	TW.Cam = camValue
	drama = true
	-- Grief: the man whose buddy falls keeps the loss, and a squad's bonds exist before the first of them is cut.
	local pairSq = Squad(4)
	pairSq.Members[1].hp = 0 f.Grieve(pairSq.Members[1], 50)
	local m2 = pairSq.Members[2]
	check(m2.TW_Folk and m2.TW_Folk.Lost == 1 and m2.TW_Folk.GriefAt == 50 and m2.TW_Folk.Buddy == nil, "folk: a man whose buddy falls keeps the loss")
	check(pairSq.Members[4].TW_Folk and pairSq.Members[4].TW_Folk.Lost == nil, "folk: and a man whose buddy lives does not")
	f.Grieve(pairSq.Members[1], 60)
	check(m2.TW_Folk.Lost == 1, "folk: a loss is counted once")

	-- Last-man tales are rare: the next one is 90 s away, though other kinds wait only GAP_S.
	clock = clock + 100
	local before = #moments
	local one = Squad(5) one.Id = 21
	for i = 1, 4 do one.Members[i].hp = 0 kill(one.Members[i]) end
	check(#moments == before + 1, "tales: a last man who lost his buddy is told")
	clock = clock + t.GAP_S + 5
	local two = Squad(5) two.Id = 22
	for i = 1, 4 do two.Members[i].hp = 0 kill(two.Members[i]) end
	check(#moments == before + 1, "tales: and the next last man within 90 s is not")
	clock = clock + 100
	local three = Squad(5) three.Id = 23
	for i = 1, 4 do three.Members[i].hp = 0 kill(three.Members[i]) end
	check(#moments == before + 2, "tales: but one after a long while is")

	TW, CurTime, IsValid, hook, Vector = keep.TW, keep.CurTime, keep.IsValid, keep.hook, keep.Vector
end
