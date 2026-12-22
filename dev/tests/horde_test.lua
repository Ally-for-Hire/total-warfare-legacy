-- The horde (sv_infantry_horde.lua): creatures that are shot from beyond their sight charge the shooter, the pack and its
-- neighbours follow, they come in on several lanes, hide on the way when under fire and spread round the prey.
return function(check, root)
	local saved = { Infantry = TW.Infantry, Horde = TW.Horde, Hostile = TW.BasesHostile, Nav = TW.Nav, Strike = TW.Strike, Trace = util.TraceLine }
	TW.Infantry, TW.Horde, TW.Nav, TW.Strike = { Squads = {} }, nil, nil, nil
	TW.BasesHostile = function(a, b) return a ~= b end
	util.TraceLine = function(t) t.output.Hit = false end -- open ground: nothing hit
	dofile(root .. "lua/tw/sv_infantry_horde.lua")
	local h, inf = TW.Horde, TW.Infantry

	local function Body(index, x, y)
		local n = { Valid = true, P = Vector(x, y or 0, 0), Index = index, HP = 90, Arch = { Attack = "melee" } }
		n.IsValid = function() return true end
		n.EntIndex = function(s) return s.Index end
		n.GetPos = function(s) return s.P end
		n.Health = function(s) return s.HP end
		n.IsPlayer = function() return false end
		n.GetEnemy = function(s) return s.Enemy end
		n.SetLastPosition = function(s, p) s.TWGoalPos = p end
		n.SetSchedule = function(s) s.Goal = s.TWGoalPos end
		return n
	end
	local horde, army = { "horde" }, { "army" }
	local function Squad(base, x, members)
		local s = { Base = base, Swarm = true, Pos = Vector(x, 0, 0), Members = members, NextThink = 100 }
		for _, m in ipairs(members) do m.TW_Squad, m.TW_Base = s, base end
		inf.Squads[#inf.Squads + 1] = s
		return s
	end
	local pack = Squad(horde, 0, { Body(1, 0), Body(2, 40), Body(3, 80), Body(4, 120), Body(5, 160) })
	local near = Squad(horde, 1000, { Body(6, 1000) })
	local far = Squad(horde, 9000, { Body(7, 9000) })
	local rifle = Body(20, 5000) -- 5000 u off: past a zombie's 2400 u view
	rifle.TW_Squad, rifle.TW_Base = { Base = army }, army

	check(h.Think(pack, pack.Members, 10) == false, "horde: with no prey the squad keeps its order")
	h.Hurt(pack.Members[1], rifle, 10)
	check(pack.Prey == rifle and pack.NextThink == 10, "horde: shot from beyond its sight, the pack takes the shooter as prey at once")
	check(near.Prey == rifle and far.Prey == nil, "horde: the side's creature squads nearby hear of it, far ones do not")
	check(h.Think(pack, pack.Members, 10.1) == true, "horde: a squad with prey is run by the horde")
	local moved, left, right = 0, 0, 0
	for _, m in ipairs(pack.Members) do
		if m.Goal and m.Goal.x > m.P.x + 500 then moved = moved + 1 end
		if m.Goal and m.Goal.y > 200 then left = left + 1 end
		if m.Goal and m.Goal.y < -200 then right = right + 1 end
	end
	check(moved == 5, "horde: every member runs toward the shooter, none stands (got " .. moved .. ")")
	check(left > 0 and right > 0, "horde: they come at it from both sides")
	local friend = Body(21, 100)
	friend.TW_Squad, friend.TW_Base = { Base = horde }, horde
	far.Prey = nil
	h.Hurt(far.Members[1], friend, 10)
	check(far.Prey == nil, "horde: a hit from its own side is no prey")
	h.Think(pack, pack.Members, 10 + h.REMEMBER + 1)
	check(pack.Prey == nil, "horde: prey nobody has seen or felt for a while is forgotten")

	-- With nothing to hunt a pack on a round scatters, and gathers on the first prey one of them meets.
	do
		local sectors, squads = TW.Sectors, inf.Squads
		local spots, seen = { Vector(8000, 0, 0), Vector(0, 8000, 0), Vector(-8000, 0, 0), Vector(0, -8000, 0) }, {}
		TW.Sectors = { N = 4, Gen = 1, Spot = spots, Eyes = function(side) return side end,
			LookedAt = function(i) return seen[i] or -math.huge end, Look = function(i, _, at) seen[i] = at end,
			PickQuiet = function(_, _, _, _, taken)
				local used = {}
				for _, i in ipairs(taken) do used[i] = true end
				for i = 1, 4 do if not used[i] then return i end end
			end }
		inf.ROUND_S, inf.Squads = 180, {}
		inf.QuietWay = function(_, base, from, claimed, now, taken)
			local cell = TW.Sectors.PickQuiet(base, from, claimed, now, taken)
			return cell, cell and spots[cell]
		end
		local loose = Squad(horde, 0, { Body(31, 0), Body(32, 40), Body(33, 80), Body(34, 120) })
		loose.Order = { Type = "sweep", Round = 50, Pos = Vector(0, 0, 0) }
		check(h.Think(loose, loose.Members, 50) == true, "prowl: a pack on a round is run by the horde")
		local goals, n = {}, 0
		for _, m in ipairs(loose.Members) do if m.Goal and not goals[m.Goal.x .. " " .. m.Goal.y] then goals[m.Goal.x .. " " .. m.Goal.y] = true n = n + 1 end end
		check(n == 4, "prowl: each creature goes its own way (" .. n .. " of 4)")
		local first = loose.Members[1]
		local before = first.TW_Prowl
		h.Think(loose, loose.Members, 52)
		check(first.TW_Prowl == before, "prowl: and keeps to it")
		seen[before.Cell] = 53
		h.Think(loose, loose.Members, 54)
		check(first.TW_Prowl ~= before, "prowl: ground somebody has seen is left for other ground")
		local man = Body(40, 1500)
		man.TW_Squad, man.TW_Base = { Base = army }, army
		loose.Members[4].P = Vector(0, 9000, 0)
		first.Enemy = nil
		h.Mark(loose, man, 60)
		h.Think(loose, loose.Members, 60)
		check(loose.Members[2].Goal.x > 40 and math.abs(loose.Members[2].Goal.y) < 1000, "prowl: prey met, those near come running")
		check(loose.Members[4].Goal:Distance(man.P) > 4000, "prowl: one far off prowls on")
		loose.Order = nil
		check(h.Prowl(loose, loose.Members, 90) == false, "prowl: off its round the pack stays together")
		TW.Sectors, inf.Squads = sectors, squads
	end

	local to = Vector(2000, 0, 0)
	local close = h.Point(Vector(1700, 0, 0), to, 1)
	check(close:Distance(to) < 60 and math.abs(close.y) > 25, "horde: close in they spread round the prey, within reach")
	check(h.Point(Vector(1900, 0, 0), to, 1) == to, "horde: at arm's length they go straight for it")

	-- Concealment: a wall hides everything south of y = -100 from the prey.
	util.TraceLine = function(t)
		local out = t.output
		if t.start.x == t.endpos.x and t.start.y == t.endpos.y then
			out.Hit, out.StartSolid, out.HitNormal, out.HitPos = true, false, Vector(0, 0, 1), Vector(t.start.x, t.start.y, 0)
		else
			out.Hit = t.endpos.y < -100
		end
	end
	local runner = Body(1, 0)
	runner.TW_UnderFire = 20
	local hop = h.Approach(runner, runner.P, Vector(3000, 0, 0), 20)
	check(hop.y < -100 and hop.x > 150, "horde: under fire they advance to a spot the shooter cannot see")
	local calm = Body(1, 0)
	local plain = h.Approach(calm, calm.P, Vector(3000, 0, 0), 20)
	check(plain.x == 1500, "horde: not under fire they just close in on their lane")

	-- Waves (sv_infantry_horde_wave.lua): the concealment world above is still in place.
	dofile(root .. "lua/tw/sv_infantry_horde_wave.lua")
	local savedField = TW.Field
	TW.Field = nil
	inf.Squads = {}
	local wave = Squad(horde, 0, { Body(1, 0), Body(2, 40), Body(3, 80) })
	local prey = Vector(3000, 0, 0)
	local first = h.Approach(wave.Members[1], wave.Members[1].P, prey, 100)
	local second = h.Approach(wave.Members[2], wave.Members[2].P, prey, 100.4)
	check(wave.Pack.Phase == "mass" and first.y < -100 and second == first, "wave: far off, the pack gathers at one spot the prey cannot see")
	for _, m in ipairs(wave.Members) do m.P = first end
	h.Approach(wave.Members[1], first, prey, 101)
	check(wave.Pack.Phase == "go", "wave: gathered, it goes in")
	local via = wave.Members[2].TW_Via or h.Approach(wave.Members[2], first, prey, 101.4)
	check(h.Approach(wave.Members[2], Vector(first.x + 100, first.y, 0), prey, 102) == via, "wave: it holds one flank point instead of drifting")
	check(h.Approach(wave.Members[2], Vector(2300, 0, 0), prey, 104) == prey, "wave: near the prey it goes straight in")
	wave.Pack = nil
	h.Approach(wave.Members[3], Vector(0, 0, 0), prey, 120)
	for _, m in ipairs(wave.Members) do m.P = Vector(0, 0, 0) end
	h.Approach(wave.Members[3], Vector(0, 0, 0), prey, 120 + h.MASS_S + 0.1)
	check(wave.Pack.Phase == "go", "wave: it never waits long")
	local one, other = Body(30, 3000), Body(31, 2900)
	one.TW_Squad, one.TW_Base, other.TW_Squad, other.TW_Base = { Base = army }, army, { Base = army }, army
	h.Mark(wave, one, 200)
	h.Mark(wave, other, 200.5)
	check(wave.Prey == one, "wave: a second shooter no nearer does not turn the pack")
	local lone = Body(40, 1800, 900)
	local group = { Body(41, 1500), Body(42, 1550), lone }
	for _, m in ipairs(group) do m.TW_Squad = { Base = army, Members = group } end
	wave.Prey, wave.PreyPos = group[1], group[1].P
	h.Straggler(wave)
	check(wave.Prey == lone, "wave: the charge picks the one standing alone")
	TW.Field = { At = function(_, _, y) return y > 0 and 3 or 0 end }
	wave.Base = { Valid = true, IsValid = function() return true end, EntIndex = function() return 9 end }
	check(h.Flank(wave, Vector(0, 0, 0), Vector(3000, 0, 0), 1, 0).y < 0, "wave: a flank where its own just died is swapped for the other")
	TW.Field = savedField
	inf.Squads = {}

	-- Bodies (sv_infantry_horde_move.lua): when a swing lands, the jump's arc, climbing out, and noticing it is stuck.
	dofile(root .. "lua/tw/sv_infantry_horde_move.lua")
	local caster = { SelectWeightedSequence = function() return 3 end, SequenceDuration = function() return 1.5 end }
	check(math.abs(h.Windup(caster, { HitFrac = 0.52 }, 1) - 0.78) < 1e-6, "horde: a vortigaunt's zap leaves when its hands do, 0.78 s in")
	check(h.Windup(caster, { HitAt = 0.83 }, 1) == 0.83 and h.Windup(caster, {}, 1) == 0, "horde: a swing lands at its hit frame; none given, at once")
	local vel = h.Arc(Vector(0, 0, 0), Vector(400, 0, 100), 0.8, 600)
	check(math.abs(vel.x * 0.8 - 400) < 1e-6 and math.abs(vel.z * 0.8 - 300 * 0.64 - 100) < 1e-6, "horde: a leap's arc ends on its target")
	-- A model can answer a sequence question with nothing (the leap threw in a real war).
	local savedLine, savedAct, savedJump = util.TraceLine, ACT_RANGE_ATTACK1, ACT_JUMP
	ACT_RANGE_ATTACK1, ACT_JUMP = 1, 2
	util.TraceLine = function(t) t.output.Hit = false end
	local none = Body(1, 0)
	none.Arch = { Leap = { Range = 900, Min = 10, Speed = 500, Gap = 2 } }
	none.SelectWeightedSequence, none.RestartGesture = function() end, function() end
	none.loco = { IsOnGround = function() return true end, Jump = function() end, SetVelocity = function() end }
	check(pcall(h.TryLeap, none, Vector(0, 0, 0), Vector(400, 0, 0), 50) and none.TW_Leaps == 1, "horde: a leap with no attack sequence still jumps")
	util.TraceLine, ACT_RANGE_ATTACK1, ACT_JUMP = savedLine, savedAct, savedJump

	-- A pit: a wall 200 u high on the side x > 0, floor at z = 0, its top at z = 200.
	util.TraceLine = function(t)
		local out = t.output
		out.StartSolid, out.Entity, out.HitNormal, out.HitPos = false, nil, Vector(0, 0, 1), t.endpos
		if t.start.x == t.endpos.x and t.start.y == t.endpos.y then
			local floor = t.start.x > 30 and 200 or 0
			out.Hit = t.endpos.z <= floor and t.start.z >= floor
			out.HitPos = Vector(t.start.x, t.start.y, floor)
		else
			out.Hit = t.endpos.x > 30 and t.endpos.z < 200
		end
	end
	local function Climber(reach, mates)
		local c = Body(1, 0)
		c.Arch, c.TW_Squad = { Climb = reach }, { Members = { c } }
		for i = 1, mates or 0 do c.TW_Squad.Members[i + 1] = Body(i + 1, 10 * i) end
		c.SelectWeightedSequence = function() return -1 end
		return c
	end
	local top = Vector(600, 0, 200)
	local fast = Climber(450)
	check(h.TryClimb(fast, fast.P, top, 30) == true and fast.TW_Scale.To.z == 200, "horde: a climber claws out of a pit")
	check(h.TryClimb(Climber(150), Vector(0, 0, 0), top, 30) == false, "horde: alone, a shambler cannot top a 200 u wall")
	check(h.TryClimb(Climber(150, 3), Vector(0, 0, 0), top, 30) == true, "horde: bunched at the wall, they climb over one another")
	local stuck, said = Body(1, 0), 0
	for t = 0, 8, 0.25 do if h.Stalled(stuck, Vector(900, 0, 0), 900, t) then said = said + 1 end end
	check(said == 2, "horde: no headway for a few seconds is a stall, again if it goes on (got " .. said .. ")")
	local walker, never = Body(1, 0), true
	for i = 0, 32 do never = never and not h.Stalled(walker, Vector(9000, 0, 0), 9000 - i * 40, i * 0.25) end
	check(never, "horde: one making headway is never stalled")

	local jam, mate = Body(1, 0), Body(2, 30)
	jam.TW_Base, jam.Arch = horde, {}
	jam.WaterLevel = function() return 0 end
	jam.SetSolidMask = function(s, mask) s.Mask = mask end
	inf.Squads[#inf.Squads + 1] = { Base = horde, Members = { jam, mate } }
	jam.TW_Head = { Tries = 1 }
	check(h.Escape(jam, jam.P, Vector(900, 0, 0), 40) == "squeeze" and jam.Mask ~= nil, "horde: jammed against its own pack, it squeezes through")
	local mole = Body(3, 5000)
	mole.TW_Base, mole.Arch, mole.TW_Head = horde, { Burrow = {} }, { Tries = 2 }
	mole.WaterLevel = function() return 0 end
	mole.Burrow = function(s, at) s.Dug = at end
	check(h.Escape(mole, mole.P, Vector(9000, 0, 0), 40) == "burrow" and mole.Dug.x == 5600, "horde: a stuck antlion goes under, a short way on")

	-- Vaulting (sv_infantry_vault.lua): a thin fence 60 u high across x = 30..36 on flat ground.
	dofile(root .. "lua/tw/sv_infantry_vault.lua")
	local savedHull, wallH = util.TraceHull, 60
	local function World(t)
		local out = t.output
		out.Entity, out.StartSolid, out.HitNormal = nil, false, Vector(0, 0, 1)
		if t.start.x == t.endpos.x and t.start.y == t.endpos.y then
			out.Hit = t.endpos.z <= 0 and t.start.z >= 0
			out.HitPos, out.Fraction = Vector(t.start.x, t.start.y, 0), 1
		else
			out.Hit = t.start.x < 30 and t.endpos.x > 30 and t.start.z < wallH
			out.Fraction = out.Hit and (30 - t.start.x) / (t.endpos.x - t.start.x) or 1
		end
	end
	util.TraceLine, util.TraceHull = World, World
	local land, over = h.VaultPlan(Body(1, 0), Vector(0, 0, 0), Vector(900, 0, 0), h.VAULT_MAX)
	check(land and land.x > 36 and land.z == 0 and over > 60, "vault: a man gets over a waist-high fence and lands past it")
	wallH = 200
	check(h.VaultPlan(Body(1, 0), Vector(0, 0, 0), Vector(900, 0, 0), h.VAULT_MAX) == nil, "vault: a tall fence is not vaulted")
	check(h.VaultPlan(Body(1, 0), Vector(0, 0, 0), Vector(-900, 0, 0), h.VAULT_MAX) == nil, "vault: open ground needs no vault")
	wallH = 60
	-- A soldier who lands on another's head hops off (men stood and ran on each other's shoulders).
	local below = { TW_Squad = {}, GetPos = function() return Vector(0, 0, 0) end }
	local atop, shove, hopped = Body(4, 0), nil, 0
	atop.P = Vector(10, 0, 72)
	atop.GetGroundEntity = function() return below end
	atop.loco = { Jump = function() hopped = hopped + 1 end, SetVelocity = function(_, v) shove = v end, GetVelocity = function() return Vector(0, 0, 0) end }
	h.Soldier(atop, 40)
	check(hopped == 1 and shove and shove.x > 0, "horde: a man standing on another hops off, away from him")
	atop.GetGroundEntity, hopped = function() return nil end, 0
	h.Soldier(atop, 41)
	check(hopped == 0, "horde: on the ground he stays put")
	local man = Body(1, 0)
	man.Arch, man.Goal = nil, Vector(900, 0, 0)
	man.SelectWeightedSequence = function() return -1 end
	for i = 0, 2 do h.Soldier(man, 50 + i * 0.5) end
	check(man.TW_Scale ~= nil and man.TW_Vaults == 1, "vault: a soldier standing against a fence goes over it within a second or so")
	local fighter = Body(2, 0)
	fighter.Arch, fighter.Goal, fighter.Enemy = nil, Vector(900, 0, 0), rifle
	for i = 0, 4 do h.Soldier(fighter, 60 + i * 0.5) end
	check(fighter.TW_Scale == nil, "vault: a soldier in a fight does not climb out over his cover")
	man.TW_Scale = nil
	check(h.Vault(man, Vector(0, 0, 0), man.Goal, 52) == false, "vault: not to and fro over one wall")
	util.TraceHull = savedHull
	local flung = Body(3, 0)
	local speed = Vector(400, 0, 2200)
	flung.loco = { GetVelocity = function() return speed end, SetVelocity = function(_, v) speed = v end }
	h.Calm(flung, 70)
	check(speed.z == 0 and speed.x == 100, "horde: nobody is flung into the sky")
	speed = Vector(0, 0, 260)
	h.Calm(flung, 71)
	check(speed.z == 260, "horde: an ordinary hop is left alone")
	speed = Vector(-4000, 150000, 0)
	h.Calm(flung, 72)
	check(speed.x == 0 and speed.y == 0, "horde: a shove no legs could make is stopped dead")
	speed = Vector(290, 200, 0)
	h.Calm(flung, 73)
	check(speed.x == 290 and speed.y == 200, "horde: a flat-out run is left alone")

	util.TraceLine, TW.Infantry, TW.Horde, TW.BasesHostile, TW.Nav, TW.Strike = saved.Trace, saved.Infantry, saved.Horde, saved.Hostile, saved.Nav, saved.Strike
end
