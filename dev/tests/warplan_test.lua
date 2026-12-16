-- War plans (sv_warplan.lua): allies attack one target together from different sides, near squads leave later so all
-- arrive at once, and the next attack follows the last, learning which way worked.
return function(check, root, module)
	local saved = { TW = TW, create = timer.Create, valid = IsValid }
	timer.Create = function() end
	TW = { CV = {} }
	dofile(root .. "lua/tw/sv_adapt.lua")
	dofile(module or root .. "lua/tw/sv_warplan.lua")
	local w = TW.Warplan

	local function C(key, x, value, guard, wanted) return { Key = key, X = x, Y = 0, Value = value, Guard = guard, Wanted = wanted } end
	local cands = { C("near", 2000, 1, 0), C("far", 20000, 1, 0), C("held", 2000, 1, 40) }
	local first, second = w.Targets(cands, 0, 0, 20)
	check(first.Key == "near" and second.Key ~= "near", "war plan: the near, weakly held place is hit first")
	check(w.Targets(cands, 0, 0, 20, "near").Key ~= "near", "war plan: the place that just beat us is not tried again at once")
	check(w.Targets({ { Key = "one ally", X = 1000, Y = 0, Value = 1, Guard = 0, Reach = 0.5 }, { Key = "both", X = 4000, Y = 0, Value = 1, Guard = 0, Reach = 1 } }, 0, 0, 20).Key == "both",
		"war plan: a place both allies can walk to beats a nearer one only one can")
	check(w.Lag(5000, 5000) == 0 and w.Lag(1000, 5000) > 15 and w.Lag(0, 1e6) == w.MAX_LAG, "war plan: near squads leave later, but never wait long")
	local ax, ay = w.Jump(0, 0, 5000, 0, -65)
	local bx, by = w.Jump(0, 0, 5000, 0, 65)
	check(ax > 0 and bx > 0 and ay * by < 0, "war plan: two wings come in from two sides")
	local plan = { Men = 20, Until = 100 }
	check(w.Over(plan, false, 20, 0) == "won" and w.Over(plan, true, 7, 0) == "broke" and w.Over(plan, true, 20, 100) == "late" and not w.Over(plan, true, 20, 0), "war plan: it ends when taken, broken or out of time")
	check(w.Outcome("won", true, 0.2) == 1 and w.Outcome("late", true, 1) > w.Outcome("broke", false, 0.3), "war plan: taking the target teaches most")
	check(w.Commit("split", true) == 1 and w.Commit("split", false) < 1, "war plan: creatures hold nothing back")

	-- The game: two allied hordes against one gun side.
	IsValid = function(o) return o ~= nil and o ~= false end
	local function Base(name, x, alliance, look)
		local at = Vector(x, 0, 0)
		return { Name = name, Alliance = alliance, Look = look, TWState = { General = {} }, GetPos = function() return at end,
			GetFactionName = function() return name end, GetPersistID = function() return name end, GetBaseActive = function() return true end,
			GetFactionColor = function() return { ToColor = function() end } end, GetUnitCount = function() return 0 end }
	end
	local a, b, foe = Base("a", 0, 1, "zombies"), Base("b", 9000, 1, "zombies"), Base("foe", 4000, 0)
	local function Squad(base, x, y) local m = { 1, 2, 3, 4, 5 } return { Base = base, Pos = Vector(x, y, 0), Members = m } end
	local squads = { Squad(a, 0, 100), Squad(b, 9000, 100), Squad(foe, 4000, 3000) }
	TW.ActiveBases = function() return { a, b, foe } end
	TW.SideKey = function(base) return base.Alliance ~= 0 and "a" .. base.Alliance or base.Name end
	TW.BasesHostile = function(x, y) return x ~= y and (x.Alliance == 0 or x.Alliance ~= y.Alliance) end
	TW.FactionData = { OfBase = function(base) return { Look = base.Look } end }
	TW.Infantry = { Squads = squads, ForBase = function(base)
		local out = {} for _, s in ipairs(squads) do if s.Base == base then out[#out + 1] = s end end return out end }
	-- A side plans on what it has seen, never on what is there.
	local known = {}
	TW.Intel = { For = function(base) return { Threats = function() return known[base] or {} end } end }
	check(w.Known({ a, b }, 100)[1] == nil, "war plan: enemies nobody on the side has seen do not exist to it")
	known[a] = { { Key = "s1", Cls = "inf", Cost = 45, Pos = { x = 4000, y = 0 } } }
	known[b] = { { Key = "s1", Cls = "inf", Cost = 45, Pos = { x = 4000, y = 0 } }, { Key = 7, Cls = "heavy", Cost = 900, Pos = { x = 4100, y = 0 } } }
	local seen = w.Known({ a, b }, 100)
	check(#seen == 2, "war plan: allies pool what they have seen, each enemy once")
	check(w.GuardAt(seen, 4000, 0) > 0 and w.GuardAt(seen, 20000, 0) == 0, "war plan: a place is as well held as what was seen there")
	check(w.Armoured(seen) and not w.Armoured(w.Known({ a }, 100)), "war plan: it expects armour once it has seen armour")
	known = {}
	w.Think(100)
	local joint = w.Plans.a1
	check(joint and joint.Target.Base == foe and #joint.Sides == 2, "war plan: allied bases share one plan on one enemy")
	check(a.TWState.General.PactAim and b.TWState.General.PactAim, "war plan: their vehicles' generals lean the same way")
	if joint then
		joint.Style, joint.Start, joint.Far = "pincer", 100, 5000
		local pa, ka = w.Directive(a, squads[1], 200)
		local pb = w.Directive(b, squads[2], 200)
		check(pa and pb and ka == "offensive" and pa.x < 4000 and pb.x > 4000, "war plan: each ally comes in on its own side")
		squads[1].Pos = Vector(pa.x, pa.y, 0)
		check(w.Directive(a, squads[1], 201).x == 4000, "war plan: having come round, it goes in")
		check(w.Directive(a, { Pos = Vector(3900, 0, 0), Members = { 1 } }, 100) == nil, "war plan: a squad already close waits for the far ones")
		local savedHook = hook.Add
		hook.Add = function() end
		dofile((module and module:gsub("sv_warplan", "sv_events")) or root .. "lua/tw/sv_events.lua")
		hook.Add = savedHook
		local savedNow = CurTime
		CurTime = function() return 200 end
		TW.Events.Live[a] = nil
		check(select(2, TW.Events.Directive(a, squads[1])) == "offensive", "war plan: a free squad follows the attack")
		TW.Events.Live[a] = { Kind = "last_stand", Pos = Vector(1, 2, 3) }
		check(select(2, TW.Events.Directive(a, squads[1])) == "last_stand", "war plan: a side fighting for its home does that first")
		TW.Events.Live[a], CurTime = nil, savedNow
		w.Think(joint.Until + 1)
		check(not w.Plans.a1 and w.Memo.a1.Failed == foe and w.Memo.a1.RestUntil <= joint.Until + 1 + w.REST_MELEE and not a.TWState.General.PactAim,
			"war plan: a spent attack ends, and a horde rests only briefly")
		w.Think(w.Memo.a1.RestUntil + 1)
		check(w.Plans.a1 ~= nil, "war plan: then the next one starts")
		-- One ally's base stands on ground the path map joins to nothing (live: gm_marsh): the pact still attacks.
		TW.Infantry.Walkable = function(from) return from.x > 100 end
		w.Plans.a1, w.Memo.a1.RestUntil = nil, 0
		w.Think(1000)
		check(w.Plans.a1 ~= nil, "war plan: reachable by any of the alliance is reachable")
		check(w.Directive(b, squads[2], 1100) ~= nil and w.Directive(a, Squad(a, 0, 0), 1100) == nil, "war plan: only a squad that can walk there is sent")
		TW.Infantry.Walkable = nil
		-- Ground is what wins: only a rush marches past land nobody holds.
		local free = { GetOwnerBase = function() return nil end, GetPos = function() return Vector(0, 600, 0) end }
		TW.Regions = { All = function() return { free } end }
		local live = w.Plans.a1
		local walker = Squad(a, 0, 100)
		live.Style, live.Start, live.Far = "mass", 1100, 0
		check(w.Directive(a, walker, 1200) == nil, "war plan: free ground nearer than the target is taken first")
		live.Style = "rush"
		check(w.Directive(a, walker, 1200) ~= nil, "war plan: a rush goes straight past it")
		live.Style = "mass"
		free.GetOwnerBase = function() return a end
		check(w.Directive(a, walker, 1200) ~= nil, "war plan: ground already held keeps nobody")
		TW.Regions = nil
	end
	local base = w.Outcome("late", true, 1)
	check(w.Outcome("late", true, 1, 0.1) > base and w.Outcome("late", true, 1, -0.1) < base and w.Outcome("won", true, 1, -0.5) < 1 and w.Outcome("broke", false, 0, 5) <= 1,
		"war plan: what an attack teaches counts the ground won or lost meanwhile")
	w.Plans, w.Memo.a1 = {}, {}
	a.TW_Previous, b.TW_Previous = true, true
	w.Think(5000)
	check(w.Plans.a1 == nil, "war plan: the ladder's previous-AI side plays without it")
	TW, timer.Create, IsValid = saved.TW, saved.create, saved.valid
end
