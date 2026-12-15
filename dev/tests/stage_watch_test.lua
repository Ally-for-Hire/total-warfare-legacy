-- Action follows what is watched (sv_stage_watch.lua). Owner: the war should build where the player or camera looks,
-- with nothing spawned or turned round in view, and no adaptive difficulty: each commander judges the fight on merit,
-- from what its side has seen, and spends its own limited men and supply.
return function(check, root)
	local keep = { TW = TW, Vector = Vector, IsValid = IsValid, CurTime = CurTime, timer = timer, util = util, player = player }
	local meta = {}
	local function V(x, y, z) return setmetatable({ x = x, y = y, z = z }, meta) end
	meta.__index = meta
	meta.__add = function(a, b) return V(a.x + b.x, a.y + b.y, a.z + b.z) end
	meta.__sub = function(a, b) return V(a.x - b.x, a.y - b.y, a.z - b.z) end
	meta.__mul = function(a, n) return V(a.x * n, a.y * n, a.z * n) end
	function meta:DistToSqr(o) return (self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2 end
	local clock, seenX, human = 100, nil, V(-9000, 0, 0)
	Vector, IsValid, CurTime = V, function(e) return e ~= nil and not e.gone end, function() return clock end
	timer = { Create = function() end }
	local red, blue, green = { Name = "red" }, { Name = "blue" }, { Name = "green" }
	local squads, orders, strikes, units, intel, bases
	local function Man(p) local m = { pos = p } function m:GetPos() return self.pos end function m:GetEnemy() return self.enemy end return m end
	local function Squad(base, x, n, role)
		local s = { Base = base, Members = {}, Role = role }
		for i = 1, n do s.Members[i] = Man(V(x + i * 10, 0, 0)) end
		squads[#squads + 1] = s
		return s
	end
	local function Unit(base, x, role, price)
		local u = { Base = base, Pos = V(x, 0, 0), Alive = true, Activated = true, Role = role, Price = price }
		function u:SetOrder(o) self.Order = o end
		units[#units + 1] = u
		return u
	end
	local cam = { Eyes = {} }
	TW = {
		Cam = cam,
		CV = { SquadSize = { GetInt = function() return 4 end } },
		Drama = { On = function() return true end,
			Seen = function(p) return seenX ~= nil and math.abs(p.x - seenX) < 100 end,
			HumanDist2 = function(p) return human:DistToSqr(p) end },
		Stage = { Level = function() return true end, Node = function(p) return p end,
			Free = function(s, now) return (s.StageUntil or 0) <= now and #s.Members > 0 end,
			Order = function(scene, role, kind, pos)
				for _, s in ipairs(role.Squads) do s.Order, s.StageUntil = { Type = kind, Pos = pos }, scene.Until orders[#orders + 1] = s end
			end },
		General = { Cfg = { DefendRatio = 1.5, FallbackRatio = 0.9 } },
		Intel = { For = function(b) return { Threats = function() return intel[b] or {} end } end },
		Infantry = { Price = function() return 40 end,
			ForBase = function(b) local out = {} for _, s in ipairs(squads) do if s.Base == b then out[#out + 1] = s end end return out end },
		Units = { All = function() return units end },
		Strike = { Decide = function(base, strike)
			if strike.Value * 0.25 < 120 then return {} end
			strikes[#strikes + 1] = { base, strike }
			return { he = 2 }
		end },
		ActiveBases = function() return bases end,
		BasesHostile = function(a, b) return a ~= b and not ((a == red and b == green) or (a == green and b == red)) end,
	}
	player = { GetHumans = function() return {} end }
	dofile(root .. "lua/tw/sv_stage_watch.lua")
	local w = TW.Attention
	local function Fresh()
		squads, orders, strikes, units, intel, bases = {}, {}, {}, {}, {}, { red, blue }
		w.Focus, w.Wave, w.At, w.Sent, w.Rolling, w.Rested, w.GunsAt, w.MeetAt, seenX, human = nil, nil, nil, {}, {}, {}, {}, math.huge, nil, V(-9000, 0, 0)
		cam.Eyes = { V(0, 0, 0) }
	end
	local function Run(secs) for _ = 1, secs do clock = clock + 1 w.Think(clock) end end
	local function Knows(base, cost, cls, x) intel[base] = intel[base] or {} table.insert(intel[base], { Cost = cost, Cls = cls or "inf", Pos = { x = x or 300, y = 0, z = 0 } }) end
	local function Sent(s) return s.Order ~= nil and s.Order.Type == "assault" end

	-- A squad of 4 is worth 40.
	Fresh() cam.Eyes = {} Squad(red, 3000, 4) Knows(red, 40)
	Run(10)
	check(#orders == 0, "watch: nobody looking, nothing is ordered")
	Fresh() Squad(red, 200, 4) local blind = Squad(red, 3000, 4)
	Run(30)
	check(not Sent(blind), "watch: a commander that has seen no enemy there sends nobody")
	Fresh() local a, b, c = Squad(red, 3000, 4), Squad(red, 3500, 4), Squad(red, 4000, 4)
	Knows(red, 50)
	Run(4)
	check(#orders == 0, "watch: a glance moves nobody")
	Run(4)
	check(Sent(a) and Sent(b) and not Sent(c), "watch: enough to win goes together (1.5x what it knows), no more")
	check(math.abs(b.Order.Pos.y) > 300 and a.Order.Pos.y == 0, "watch: the second comes in from the side")
	Fresh() local lost = Squad(red, 3000, 4) Knows(red, 500)
	Run(60)
	check(not Sent(lost), "watch: men are not fed to a fight they cannot win")
	Fresh() Squad(red, 200, 4) local spare = Squad(red, 3000, 4) Knows(red, 20)
	Run(60)
	check(not Sent(spare), "watch: a fight already won gets no more")
	Fresh()
	local post, shoot, errand, view, far = Squad(red, 2500, 4), Squad(red, 2600, 4), Squad(red, 2700, 4), Squad(red, 2850, 4), Squad(red, 30000, 4)
	local free = Squad(red, 5000, 4)
	post.Garrison, errand.Errand, seenX = {}, math.huge, 2880
	shoot.Members[1].enemy = {}
	Knows(red, 30)
	Run(8)
	check(Sent(free) and not (Sent(post) or Sent(shoot) or Sent(errand) or Sent(view) or Sent(far)),
		"watch: never a garrison, a squad in a fight, on an errand, in view or out of reach")
	Fresh() local rifle, team = Squad(red, 2500, 4), Squad(red, 5000, 4, "at") Knows(red, 25, "armor")
	Run(8)
	check(Sent(team) and not Sent(rifle), "watch: anti-tank teams go against armour")
	Fresh() local few = Squad(red, 3000, 4) local tank, gun = Unit(red, 5000, "MBT", 200), Unit(red, 4000, "SPG", 200)
	Knows(red, 100)
	Run(8)
	check(Sent(few) and tank.Errand == "watch" and tank.Order.Type == "attack" and gun.Order == nil, "watch: a vehicle goes when riflemen are not enough, never the artillery")
	intel = {}
	Run(w.ROLL_S)
	check(tank.Errand == nil and tank.Order == nil, "watch: and goes back to its commander")

	Fresh() local r, bl, idle = Squad(red, 3000, 4), Squad(blue, -3000, 4), Squad(green, 2500, 4)
	bases = { green, red, blue }
	Knows(red, 25) Knows(blue, 25)
	Run(8 + w.EVERY_S)
	check(Sent(r) and Sent(bl) and not Sent(idle), "watch: every commander that knows of the fight gets a turn, whoever is ahead")

	Fresh() Squad(red, 1500, 4) Knows(red, 100)
	Run(30)
	check(#strikes == 0, "watch: a handful of riflemen is not worth a barrage")
	Fresh() Squad(red, 1500, 4) Knows(red, 600, "armor", 100)
	Run(8)
	check(#strikes == 1 and strikes[1][2].Value == 600 and strikes[1][2].X == 100, "watch: a rich target gets the side's own barrage rule")
	Fresh() Squad(red, 1500, 4) Knows(red, 600, "armor", 100) human = V(300, 0, 0)
	Run(120)
	check(#strikes == 0, "watch: no shells are ever called near a player")
	Fresh() for i = 1, 6 do Squad(red, 2500 + i * 300, 4) end Knows(red, 150)
	Run(120)
	local busy = 0
	for _, s in ipairs(squads) do if (w.Sent[s] or 0) > clock then busy = busy + 1 end end
	check(busy <= w.SQUADS and #orders <= 6, "watch: only a few squads a side at once")

	-- The camera is the centre of gravity: every side rates ground near it higher, and judgement ripples outward.
	Fresh()
	local zones = {}
	local function Zone(x) local z = { x = x } function z:GetPos() return V(self.x, 0, 0) end zones[#zones + 1] = z return z end
	TW.Regions = { All = function() return zones end }
	Run(10)
	local near, mid, away = w.Weight(V(0, 0, 0)), w.Weight(V(5000, 0, 0)), w.Weight(V(60000, 0, 0))
	check(near > mid and mid > away and away >= 1 and near <= 2.01, "ripple: ground near the camera counts for more, nowhere counts for less")
	cam.Eyes = {} Run(2)
	check(w.Weight(V(0, 0, 0)) == 1, "ripple: nobody watching, no pull")

	Fresh() zones = {}
	Zone(4000) Zone(9000)
	local first, later = Squad(red, 6500, 4), Squad(red, 12000, 4)
	Knows(red, 25, "inf", 4000) Knows(red, 25, "inf", 9000)
	Run(10)
	check(not Sent(first), "ripple: the wave has not reached the next place yet")
	Run(15)
	check(Sent(first) and first.Order.Pos.x == 4000 and not Sent(later), "ripple: reached, its commander joins the fight there")
	Run(25)
	check(Sent(later), "ripple: and the wave rolls on to the farther one")


	-- A quiet map: nobody within 4000 u of an enemy anywhere. The two nearest hostile spare squads march on each other.
	Fresh() cam.Eyes = {} w.MeetAt = nil
	local r1, r2, b1 = Squad(red, 0, 4), Squad(red, 9000, 4), Squad(blue, 20000, 4)
	Run(2)
	check(Sent(r2) and Sent(b1) and not Sent(r1), "meet: the two nearest hostile squads march to meet, no one else")
	-- Sent to where the other stood, two squads swapped places by different ways and never met.
	check(r2.Order.Pos.x == 14510 and b1.Order.Pos.x == 14510, "meet: both are sent to one place between them")
	Fresh() cam.Eyes = {} w.MeetAt = nil
	local m1, m2 = Squad(red, 0, 4), Squad(blue, 9000, 4)
	TW.Stage.Node = function() return nil end
	Run(2)
	check(m1.Order.Pos.x == m2.Members[1].pos.x and m2.Order.Pos.x == m1.Members[1].pos.x, "meet: with no way to a middle place, each goes to the other")
	TW.Stage.Node = function(p) return p end
	Fresh() cam.Eyes = {} w.MeetAt = nil
	local near1, near2, far1 = Squad(red, 0, 4), Squad(blue, 3000, 4), Squad(red, 15000, 4)
	Run(2)
	check(#orders == 0, "meet: a fight already within 4000 u means nobody is marched")
	Fresh() cam.Eyes = {} w.MeetAt = nil
	local sa, sb = Squad(red, 0, 4), Squad(blue, 9000, 4)
	sb.Garrison = {}
	local sc = Squad(blue, 12000, 4)
	Run(2)
	check(Sent(sa) and Sent(sc) and not Sent(sb), "meet: a garrison is never marched, the next hostile squad is")
	Fresh() cam.Eyes = {} w.MeetAt = nil
	local va, vb = Squad(red, 0, 4), Squad(blue, 9000, 4)
	seenX = 9000
	Run(2)
	check(#orders == 0, "meet: a squad in view is never ordered")
	Fresh() cam.Eyes = {} w.MeetAt = nil
	bases = { red, blue, green }
	local ra, rb = Squad(red, 0, 4), Squad(green, 9000, 4)
	Run(2)
	check(#orders == 0, "meet: allies do not march on each other")
	Fresh() cam.Eyes = {} w.MeetAt = nil
	local pa, pb = Squad(red, 0, 4), Squad(blue, 9000, 4)
	Run(2)
	local first = #orders
	pa.StageUntil, pb.StageUntil, pa.Order, pb.Order, w.Sent = nil, nil, nil, nil, {}
	Run(10)
	check(first == 2 and #orders == 2, "meet: a look is taken every 40 s, not every second")
	Fresh() cam.Eyes = {} w.MeetAt = nil
	local qa, qb = Squad(red, 0, 4), Squad(blue, 9000, 4)
	local d = D
	TW.Drama.On = function() return false end
	Run(5)
	TW.Drama.On = function() return true end
	check(#orders == 0, "meet: with the drama off nobody is marched")
	TW, Vector, IsValid, CurTime, timer, util, player = keep.TW, keep.Vector, keep.IsValid, keep.CurTime, keep.timer, keep.util, keep.player
end
