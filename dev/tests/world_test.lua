-- Nobody fights under the map (sv_world.lua Inf.WorldCheck): a soldier outside the world goes back to the last spot it
-- stood inside it; one with no such spot is removed; a soldier in the world records where it is.
return function(check, root)
	dofile(root .. "lua/tw/sv_world.lua")
	local savedFind = ents.FindByClass
	ents.FindByClass = function() return {} end -- no sky camera in this test's map
	local inf = TW.Infantry
	local savedUtil = util
	util = setmetatable({ IsInWorld = function(p) return p.z > -1000 end }, { __index = savedUtil }) -- the void is below -1000
	local function Soldier(z)
		local s = { P = Vector(0, 0, z), Removed = false }
		s.IsValid = function() return not s.Removed end
		s.GetPos = function() return s.P end
		s.GetVelocity = function() return { LengthSqr = function() return 0 end } end
		s.GetParent, s.EntIndex = function() end, function() return 1 end
		s.SetPos = function(_, p) s.P = p end
		s.Remove = function() s.Removed = true end
		s.SetVelocity = function() end
		return s
	end
	local ok, lost, fresh = Soldier(100), Soldier(100), Soldier(-5000)
	inf.WorldCheck({ { Members = { ok, lost, fresh } } })
	check(ok.TW_LastGood and ok.TW_LastGood.z == 100, "world: a soldier inside the map records where it stands")
	lost.P = Vector(0, 0, -5000) -- fell through
	inf.WorldCheck({ { Members = { ok, lost } } })
	check(lost.P.z == 100 and not lost.Removed, "world: a soldier under the map is put back where it last stood inside it")
	check(fresh.Removed, "world: one that was never inside the map is removed")
	local seenWas, watched = TW.HumanSees, Soldier(-5000)
	TW.HumanSees = function() return true end
	inf.WorldCheck({ { Members = { watched } } })
	check(not watched.Removed, "world: nobody is removed while a player or the battle cam can see him")
	TW.HumanSees = seenWas
	check(inf.SafeNudge ~= nil, "world: the stuck nudge has a checked version")
	-- Under terrain: IsInWorld says yes there, a displacement over the point says no. Terrain at z 0 over x > 500.
	local savedTrace = savedUtil.TraceLine
	util.TraceLine = function(t)
		local a, b = t.start, t.endpos
		if a.x > 500 and b.z < a.z and a.z > 0 and b.z < 0 then return { Hit = true, HitPos = Vector(a.x, a.y, 0), DispFlags = 1 } end
		return { Hit = false }
	end
	check(inf.UnderTerrain(600, 0, -100) and not inf.UnderTerrain(600, 0, 50) and not inf.UnderTerrain(0, 0, -100),
		"world: a point under a displacement is under the terrain; one on it or beside it is not")
	local buried = Soldier(100)
	inf.WorldCheck({ { Members = { buried } } })
	buried.P = Vector(600, 0, -200)
	inf.WorldCheck({ { Members = { buried } } })
	check(buried.P.z == 100, "world: a soldier under the terrain (IsInWorld true there) goes back where it last stood")
	-- Set back onto the spot he already stands on, he is wedged (live gm_genesis: in a barricade): a walkable node frees him.
	local wedged = Soldier(100)
	inf.WorldCheck({ { Members = { wedged } } })
	wedged.P = Vector(600, 0, -200)
	wedged.TW_LastGood = Vector(600, 0, -200)
	local navWas = TW.Nav
	TW.Nav = { Ready = true, Pos = { Vector(400, 0, 20) }, Nearest = function() return 1, 0 end }
	inf.WorldCheck({ { Members = { wedged } } })
	TW.Nav = navWas
	check(wedged.P.x == 400, "world: a soldier wedged where he would be set back goes to a walkable node instead")
	-- Sunk in the ground (a floor at z 0): lifted onto it; a rider is left where his vehicle has him.
	util.TraceLine = function(t)
		local a, b = t.start, t.endpos
		if a.z > 0 and b.z < 0 then return { Hit = true, HitWorld = true, HitPos = Vector(a.x, a.y, 0), HitNormal = Vector(0, 0, 1) } end
		return { Hit = false }
	end
	local sunk, rider = Soldier(-12), Soldier(-12)
	rider.TW_Ride, rider.TW_LastGood = {}, Vector(0, 0, 500)
	inf.WorldCheck({ { Members = { sunk, rider } } })
	check(sunk.P.z == 1 and sunk.TW_LastGood.z == 1, "world: a soldier sunk in the ground is lifted onto it")
	check(rider.P.z == -12, "world: a rider is not moved by the guard")
	-- No room straight above (something over x 0): clear ground beside him, and only while nobody watches.
	local savedHull, savedSees = util.TraceHull, TW.HumanSees
	util.TraceHull = function(t) return { Hit = math.abs(t.start.x) < 20 and math.abs(t.start.y) < 20 } end
	local wedgedLow = Soldier(-12)
	TW.HumanSees = function() return true end
	inf.WorldCheck({ { Members = { wedgedLow } } })
	check(wedgedLow.P.x == 0 and wedgedLow.P.y == 0 and wedgedLow.P.z == -12, "world: a wedged soldier someone watches is not moved")
	TW.HumanSees = function() return false end
	inf.WorldCheck({ { Members = { wedgedLow } } })
	check(wedgedLow.P.x ^ 2 + wedgedLow.P.y ^ 2 > 30 * 30 and wedgedLow.P.z > 0, "world: a wedged soldier nobody watches goes to clear ground beside him")
	-- Walled in all round: the nearest walkable node, if near.
	util.TraceHull = function(t) return { Hit = t.start.x ~= 250 } end
	local boxed, navWasHere = Soldier(-12), TW.Nav
	TW.Nav = { Ready = true, Pos = { Vector(250, 0, 20) }, Nearest = function() return 1, 250 * 250 end }
	inf.WorldCheck({ { Members = { boxed } } })
	TW.Nav = navWasHere
	check(boxed.P.x == 250, 'world: a soldier walled in all round goes to the walkable node near by')
	util.TraceHull, TW.HumanSees = savedHull, savedSees
	util.TraceLine = savedTrace
	-- The 3D skybox (gm_genesis's navmesh covers it): a man up there is drawn as a giant on every horizon.
	local savedNav = TW.Nav
	local pads = { Vector(0, 0, 100) }
	TW.Nav = { Ready = true, Pos = pads, Comp = { 1 }, Nearest = function(p) return 1, (pads[1].z - p.z) ^ 2 end,
		InSkyRoom = function(_, _, z) return z > 12288 end }
	local savedValid = IsValid
	local up = Soldier(13312)
	up.GetVelocity = function() return { LengthSqr = function() return 230 * 230 end } end -- walking, as they were
	inf.WorldCheck({ { Members = { up }, Base = { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 100) end } } })
	check(up.P.z < 200, "world: a soldier in the 3D skybox is brought down at once, walking or not")
	-- Two levels with no way between: men left on the upper one with orders below run forever; they are brought home.
	local level = { Vector(0, 0, 100), Vector(0, 0, 6000) }
	TW.Nav = { Ready = true, Pos = level, Comp = { 1, 2 }, Nearest = function(p, comp)
		local i = comp or (p.z > 3000 and 2 or 1)
		return i, (level[i].z - p.z) ^ 2
	end }
	local home = { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 100) end }
	local squad = { Base = home, Order = { Type = "last_stand", Pos = Vector(0, 0, 100) }, Members = {} }
	check(inf.Stranded(TW.Nav, Vector(0, 0, 6000), squad), "world: a man on a level he cannot walk down from is stranded")
	check(not inf.Stranded(TW.Nav, Vector(0, 0, 100), squad), "world: a man on his headquarters' level is not")
	squad.Order.Pos = Vector(0, 0, 6000)
	check(not inf.Stranded(TW.Nav, Vector(0, 0, 6000), squad), "world: one ordered to the level he is on stays there")
	squad.Order.Pos, squad.StageUntil = Vector(0, 0, 100), CurTime() + 60
	check(not inf.Stranded(TW.Nav, Vector(0, 0, 6000), squad), "world: a squad in a running scene is left to the scene")
	-- A man held at a post (a gunner at his gun, a man working a piece: ENT:Seat) was sent there and stands still on
	-- purpose: off his base's piece of the graph or not, he is not fetched home. The opposite: a man standing there with
	-- no post is.
	local posted, idle = Soldier(6000), Soldier(6000)
	posted.TW_Seat = Vector(0, 0, 6000)
	local held = { Base = home, Members = { posted, idle } }
	local keepWatched, keepSees = TW.SoldierWatched, TW.HumanSees
	TW.SoldierWatched, TW.HumanSees = nil, nil -- nobody about
	for _ = 1, 6 do inf.WorldCheck({ held }) end
	TW.SoldierWatched, TW.HumanSees = keepWatched, keepSees
	check(posted.P.z == 6000, "world: a man held at his post off the base's graph stays at it")
	check(idle.P.z < 200, "world: opposite: a man standing there with no post is brought home")
	TW.Nav = savedNav
	local recycled = 0
	local function U(z) return { Alive = true, Activated = true, Pos = Vector(0, 0, z), Id = 1, Recycle = function() recycled = recycled + 1 end } end
	local lostUnit, fine = U(-5000), U(100)
	inf.WorldCheckUnits({ lostUnit, fine })
	check(recycled == 0, "world: one failed check is not enough (a hull clipping into terrain for a moment)")
	inf.WorldCheckUnits({ lostUnit, fine })
	check(recycled == 1, "world: a vehicle outside the world for two checks is recycled; one inside is not")
	local seen, men = {}, {}
	for i = 1, 50 do
		men[i] = Soldier(100)
		men[i].EntIndex = function() return i + 100 end
		local get = men[i].GetPos
		men[i].GetPos = function() seen[i] = (seen[i] or 0) + 1 return get() end
	end
	local most = 0
	for slice = 0, (inf.CHECK_SLICES or 1) - 1 do
		local before = 0
		for _, n in pairs(seen) do before = before + n end
		inf.WorldCheck({ { Members = men } }, slice)
		local after = 0
		for _, n in pairs(seen) do after = after + n end
		most = math.max(most, after - before)
	end
	local once = true
	for i = 1, 50 do if not seen[i] or not men[i].TW_LastGood then once = false end end
	check(once, "world: over one round of slices every soldier is checked")
	check(most <= 15, "world: one tick checks only the soldiers whose turn it is (" .. most .. ")")
	util, ents.FindByClass = savedUtil, savedFind
end
