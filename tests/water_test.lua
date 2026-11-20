-- Units.Wet: point contents 24 u above the ground at (X, Y); water is not solid, so hull traces never report it.
return function(check)
	local units = PB.Units
	local savedPC, savedCW, savedGA = util.PointContents, CONTENTS_WATER, units.GroundAt
	CONTENTS_WATER = 32
	local lastZ
	util.PointContents = function(p) lastZ = p.z return p.x > 100 and 32 or 0 end
	units.GroundAt = function(x, y, z) return 10 end
	units.WetReset()
	check("wet: dry land is dry", units.Wet(50, 0, 0) == false)
	check("wet: water past the shore is wet", units.Wet(150, 0, 0) == true)
	check("wet: sampled 24 u above the ground", lastZ == 34)
	local calls = 0
	local PC = util.PointContents
	util.PointContents = function(p) calls = calls + 1 return PC(p) end
	units.Wet(160, 10, 0)
	check("wet: same cell answers from the cache", calls == 0)
	units.WetReset()
	units.GroundAt = function() return nil end
	units.Wet(150, 0, 5)
	check("wet: no ground found falls back to the given height", lastZ == 29)
	units.WetReset()
	local savedHW = PB.Nav and PB.Nav.HasWater
	if PB.Nav then
		PB.Nav.HasWater = false
		check("wet: a navmesh with no water skips the check", units.Wet(150, 0, 0) == false)
		PB.Nav.HasWater = savedHW
	end
	util.PointContents = nil
	check("wet: no point contents means dry", units.Wet(150, 0, 0) == false)
	util.PointContents, CONTENTS_WATER, units.GroundAt = savedPC, savedCW, savedGA

	-- Water escape: the nearest dry nav node goes first, the rest of the route follows (on a copy), the repath is held.
	local savedNav = PB.Nav
	local wet = false
	PB.Nav = { Ready = true, Pos = { Vector(0, 500, 0) }, Water = {}, Nearest = function() return 1, 250000 end }
	local route = { Vector(1, 0, 0), Vector(2, 0, 0), Vector(3, 0, 0) }
	local u = setmetatable({ Pos = Vector(0, 0, 0), Path = route, PathIdx = 2, RepathAt = 5 }, units.Meta)
	check("escape: dry node first", u:DryFirst() == true and u.Path[1].y == 500 and u.Path[1].z == 8)
	check("escape: then the rest of the route", #u.Path == 3 and u.Path[2].x == 2 and u.Path[3].x == 3 and u.PathIdx == 1)
	check("escape: shared route untouched, repath held", #route == 3 and route[1].x == 1 and u.RepathAt == nil)
	PB.Nav.Water[1] = true
	local v = setmetatable({ Pos = Vector(0, 0, 0), Path = route, PathIdx = 1 }, units.Meta)
	check("escape: a wet nearest node is no way out", v:DryFirst() == false and v.Path == route)
	local W2 = setmetatable({ Pos = Vector(0, 0, 0), Path = route, PathIdx = 1, LastDry = Vector(-300, 40, 5) }, units.Meta)
	check("escape: back to where it last stood dry first", W2:DryFirst() == true and W2.Path[1].x == -300 and W2.Path[1].z == 13)
	PB.Nav.Water[1] = nil
	local q = units.DryNear(Vector(0, 0, 0))
	check("dry near: the nearest dry node, lifted 8 u", q and q.y == 500 and q.z == 8)
	PB.Nav.Water[1] = true
	check("dry near: none when that node is wet", units.DryNear(Vector(0, 0, 0)) == nil)
	PB.Nav.Water[1] = nil
	local SPC, SCW, SGA = util.PointContents, CONTENTS_WATER, units.GroundAt
	CONTENTS_WATER = 32
	util.PointContents = function(p) return p.y > 100 and 32 or 0 end -- the node itself is in water (a wet beach node)
	units.WetReset()
	local traced = 0
	units.GroundAt = function() traced = traced + 1 return 0 end
	check("dry near: none when the node point is wet", units.DryNear(Vector(0, 0, 0)) == nil)
	traced = 0
	units.WetReset()
	units.Wet(0, 900, 0, true)
	check("wet: a known ground height costs no ground trace", traced == 0)
	util.PointContents, CONTENTS_WATER, units.GroundAt = SPC, SCW, SGA
	units.WetReset()
	PB.Nav = savedNav
	units.WetReset()
end
