-- Far-fight simulation (sv_farfight.lua): markers advance at their real speed, resolve fights from measured strength, and
-- become real again near a player. The invariants that keep it honest: stronger wins, nobody is created or healed, travel
-- takes the time it takes.
return function(check, root)
	local saved = { Legion = TW.Legion, FF = TW.FarFight, Providers = TW.Providers, BH = TW.BasesHostile, IsValid = IsValid, Vector = Vector,
		player = player, hook = hook, timer = timer }
	IsValid = function(e) return e ~= nil and e.Valid ~= false end
	Vector = function(x, y, z) return { x = x, y = y, z = z } end
	hook = hook or { Add = function() end }
	timer = nil
	local humans = {}
	player = { GetHumans = function() return humans end }
	TW.FarFight, TW.Legion = nil, { Units = {}, Of = function(base) TW.Legion.Units[base] = TW.Legion.Units[base] or {} return TW.Legion.Units[base] end }
	TW.Providers = nil
	dofile(root .. "lua/tw/sv_providers.lua")
	TW.BasesHostile = function(a, b) return a ~= b end
	dofile(root .. "lua/tw/sv_farfight.lua")
	local ff = TW.FarFight

	-- square law: the stronger side wins and the weaker is wiped out
	local function Force(n, hp) local out = {} for i = 1, n do out[i] = { Hp = hp } end return out end
	local strong, weak = Force(6, 100), Force(2, 100)
	local lostStrong, lostWeak = ff.Resolve(strong, weak, 60)
	check(lostWeak == 2 and lostStrong < 6, "farfight: six against two: the two die, the six lose fewer than all (" .. lostStrong .. ")")
	local a, b = Force(3, 100), Force(3, 100)
	local la, lb = ff.Resolve(a, b, 60)
	check(la == lb, "farfight: equal forces lose equally")
	local total = 0
	for _, m in ipairs(strong) do total = total + math.max(m.Hp, 0) end
	check(total <= 600, "farfight: nobody is healed or created: surviving health never exceeds what went in")
	local x, y = Force(1, 100), Force(1, 100)
	ff.Resolve(x, y, 3)
	check(x[1].Hp < 100 and x[1].Hp > 0 and math.abs(x[1].Hp - y[1].Hp) < 1e-9, "farfight: a short fight wounds both sides in step; time, not a coin, decides")
	check(select(1, ff.Resolve(Force(1, 100), {}, 10)) == 0, "farfight: nobody to fight, no losses")
	local function LightHealthAfter(weight)
		local one, three = Force(1, 100), Force(3, 100)
		one[1].Weight = weight
		ff.Resolve(one, three, 3)
		local sum = 0 for _, m in ipairs(three) do sum = sum + m.Hp end return sum
	end
	check(LightHealthAfter(3) < LightHealthAfter(1), "farfight: a unit worth more (the ledger's measured weight) hurts the enemy more in the same time")

	-- travel: real speed along a detoured route
	local marker = { Pos = Vector(0, 0, 0), Speed = 135 }
	ff.Advance(marker, Vector(10000, 0, 0), 10)
	check(math.abs(marker.Pos.x - 135 / ff.DETOUR * 10) < 1e-6, "farfight: a marker covers exactly speed / detour times the seconds, no more")
	ff.Advance(marker, Vector(marker.Pos.x + 5, 0, 0), 10)
	check(math.abs(marker.Pos.x - (135 / ff.DETOUR * 10 + 5)) < 1e-6, "farfight: it stops at the goal, never overshoots")

	-- travel on the navigation graph: full speed along the waypoints, distance left at a corner carried on, no overshoot
	local walker = { Pos = Vector(0, 0, 0), Speed = 100, Hp = 50, Route = { Vector(300, 0, 0), Vector(300, 400, 0) }, RouteAt = 1 }
	ff.Advance(walker, Vector(300, 400, 0), 4)
	check(math.abs(walker.Pos.x - 300) < 1e-6 and math.abs(walker.Pos.y - 100) < 1e-6 and walker.RouteAt == 2,
		"farfight: a routed marker turns the corner and carries the distance left (400 u: 300 east, 100 north)")
	ff.Advance(walker, Vector(300, 400, 0), 10)
	check(math.abs(walker.Pos.y - 400) < 1e-6 and walker.Route == nil, "farfight: it stops at the route's end and drops the route")
	local savedNav, asks = TW.Nav, {}
	TW.Nav = { Ready = false, Request = function(requester, from, to, _, callback) asks[#asks + 1] = callback end }
	local planner = { Pos = Vector(0, 0, 0), Speed = 100, Hp = 50 }
	check(ff.Plan(planner, Vector(5000, 0, 0)) == false and planner.RouteGoal == nil, "farfight: no route is asked before the graph is built")
	TW.Nav.Ready = true
	check(ff.Plan(planner, Vector(5000, 0, 0)) == true and #asks == 1, "farfight: a marker asks for its route once the graph is built")
	check(ff.Plan(planner, Vector(5100, 0, 0)) == false and #asks == 1, "farfight: a goal that barely moved is the same goal (held, not asked again)")
	asks[1]({ Vector(2500, 0, 0), Vector(5000, 0, 0) })
	check(planner.Route and planner.RouteAt == 1, "farfight: the answer becomes the marker's route")
	check(ff.Plan(planner, Vector(0, 5000, 0)) == true and planner.Route == nil and #asks == 2, "farfight: a new goal drops the old route and asks again")
	asks[1]({ Vector(1, 1, 0) })
	check(planner.Route == nil, "farfight: a late answer for the old goal is ignored")
	TW.Nav = savedNav

	-- freeze, advance, fight, thaw
	local baseA, baseB = { Valid = true, TWState = {} }, { Valid = true, TWState = {} }
	local function Unit(pos, hp)
		return { Valid = true, Pos = pos, GetPos = function(self) return self.Pos end, Health = function() return hp end, GetMaxHealth = function() return 100 end,
			Remove = function(self) self.Valid = false end, TW_Provider = "spawnmenu", TW_Entry = "npc_zed" }
	end
	local far = Unit(Vector(20000, 0, 0), 80)
	TW.Legion.Units[baseA] = { far }
	ff.Step(2, function() return nil end)
	check(far.Valid == false and ff.Count(baseA) == 1 and #TW.Legion.Units[baseA] == 0 and ff.Markers[baseA][1].Hp == 80, "farfight: a legion unit far from every player becomes a marker with its health")
	local near = Unit(Vector(100, 0, 0), 50)
	humans[1] = { Valid = true, GetPos = function() return Vector(0, 0, 0) end }
	TW.Legion.Units[baseB] = { near }
	ff.Step(2, function() return nil end)
	check(near.Valid ~= false and ff.Count(baseB) == 0, "farfight: a unit near a player stays real")

	local spawned = {}
	TW.Providers.Register("spawnmenu", { Spawn = function(entry, pos) local u = { Valid = true, Entry = entry, Pos = pos, GetPos = function(self) return self.Pos end, Health = function() return 80 end, GetMaxHealth = function() return 100 end, Remove = function(self) self.Valid = false end, SetHealth = function(self, h) self.Hp = h end } spawned[#spawned + 1] = u return u end })
	ff.Markers[baseA][1].Pos = Vector(200, 0, 0)
	ff.Step(2, function() return nil end)
	check(ff.Count(baseA) == 0 and spawned[1] and spawned[1].Hp == 80 and spawned[1].TW_Base == baseA, "farfight: a marker near a player is made real again at its health")

	-- the entity budget: past tw_legion_real the units farthest from players become markers even when they are near enough
	local cvSaved = TW.CV
	TW.CV = { LegionReal = { GetInt = function() return 2 end } }
	humans[1] = { Valid = true, GetPos = function() return Vector(0, 0, 0) end }
	TW.Legion.Units = {}
	ff.Markers = {}
	local ring = {}
	for i = 1, 4 do ring[i] = Unit(Vector(i * 500, 0, 0), 60) end
	TW.Legion.Units[baseA] = { ring[1], ring[2], ring[3], ring[4] }
	ff.Step(2, function() return nil end)
	check(#TW.Legion.Units[baseA] == 2 and ring[1].Valid ~= false and ring[2].Valid ~= false and ring[3].Valid == false and ring[4].Valid == false and ff.Count(baseA) == 2,
		"farfight: with a budget of two real units the two nearest a player stay real and the two farthest are markers")
	TW.CV = cvSaved

	-- two hostile marker groups meeting far away fight and lose units
	humans[1] = nil
	TW.Legion.Units = {}
	ff.Markers = { [baseA] = {}, [baseB] = {} }
	for i = 1, 4 do ff.Markers[baseA][i] = { Base = baseA, Pos = Vector(9000, i, 0), Hp = 100, Speed = 100 } end
	ff.Markers[baseB][1] = { Base = baseB, Pos = Vector(9100, 0, 0), Hp = 100, Speed = 100 }
	for _ = 1, 30 do ff.Step(2, function() return nil end) end
	local hpA = 0
	for _, m in ipairs(ff.Markers[baseA]) do hpA = hpA + m.Hp end
	check(ff.Count(baseB) == 0 and ff.Count(baseA) >= 1 and hpA < 400 and hpA > 0, "farfight: four against one far from anyone: the one dies, the four are worn down")

	TW.Legion, TW.FarFight, TW.Providers, TW.BasesHostile, IsValid, Vector, player, hook, timer = saved.Legion, saved.FF, saved.Providers, saved.BH, saved.IsValid, saved.Vector, saved.player, saved.hook, saved.timer
end
