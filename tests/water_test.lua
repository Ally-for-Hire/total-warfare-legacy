-- Units.Wet: point contents 24 u above the ground at (X, Y); water is not solid, so hull traces never report it.
return function(Check)
	local Units = PB.Units
	local SavedPC, SavedCW, SavedGA = util.PointContents, CONTENTS_WATER, Units.GroundAt
	CONTENTS_WATER = 32
	local LastZ
	util.PointContents = function(P) LastZ = P.z return P.x > 100 and 32 or 0 end
	Units.GroundAt = function(X, Y, Z) return 10 end
	Units.WetReset()
	Check("wet: dry land is dry", Units.Wet(50, 0, 0) == false)
	Check("wet: water past the shore is wet", Units.Wet(150, 0, 0) == true)
	Check("wet: sampled 24 u above the ground", LastZ == 34)
	local Calls = 0
	local PC = util.PointContents
	util.PointContents = function(P) Calls = Calls + 1 return PC(P) end
	Units.Wet(160, 10, 0)
	Check("wet: same cell answers from the cache", Calls == 0)
	Units.WetReset()
	Units.GroundAt = function() return nil end
	Units.Wet(150, 0, 5)
	Check("wet: no ground found falls back to the given height", LastZ == 29)
	Units.WetReset()
	local SavedHW = PB.Nav and PB.Nav.HasWater
	if PB.Nav then
		PB.Nav.HasWater = false
		Check("wet: a navmesh with no water skips the check", Units.Wet(150, 0, 0) == false)
		PB.Nav.HasWater = SavedHW
	end
	util.PointContents = nil
	Check("wet: no point contents means dry", Units.Wet(150, 0, 0) == false)
	util.PointContents, CONTENTS_WATER, Units.GroundAt = SavedPC, SavedCW, SavedGA

	-- Water escape: the nearest dry nav node goes first, the rest of the route follows (on a copy), the repath is held.
	local SavedNav = PB.Nav
	local Wet = false
	PB.Nav = { Ready = true, Pos = { Vector(0, 500, 0) }, Water = {}, Nearest = function() return 1, 250000 end }
	local Route = { Vector(1, 0, 0), Vector(2, 0, 0), Vector(3, 0, 0) }
	local U = setmetatable({ Pos = Vector(0, 0, 0), Path = Route, PathIdx = 2, RepathAt = 5 }, Units.Meta)
	Check("escape: dry node first", U:DryFirst() == true and U.Path[1].y == 500 and U.Path[1].z == 8)
	Check("escape: then the rest of the route", #U.Path == 3 and U.Path[2].x == 2 and U.Path[3].x == 3 and U.PathIdx == 1)
	Check("escape: shared route untouched, repath held", #Route == 3 and Route[1].x == 1 and U.RepathAt == nil)
	PB.Nav.Water[1] = true
	local V = setmetatable({ Pos = Vector(0, 0, 0), Path = Route, PathIdx = 1 }, Units.Meta)
	Check("escape: a wet nearest node is no way out", V:DryFirst() == false and V.Path == Route)
	local W2 = setmetatable({ Pos = Vector(0, 0, 0), Path = Route, PathIdx = 1, LastDry = Vector(-300, 40, 5) }, Units.Meta)
	Check("escape: back to where it last stood dry first", W2:DryFirst() == true and W2.Path[1].x == -300 and W2.Path[1].z == 13)
	PB.Nav.Water[1] = nil
	local Q = Units.DryNear(Vector(0, 0, 0))
	Check("dry near: the nearest dry node, lifted 8 u", Q and Q.y == 500 and Q.z == 8)
	PB.Nav.Water[1] = true
	Check("dry near: none when that node is wet", Units.DryNear(Vector(0, 0, 0)) == nil)
	PB.Nav.Water[1] = nil
	local SPC, SCW, SGA = util.PointContents, CONTENTS_WATER, Units.GroundAt
	CONTENTS_WATER = 32
	util.PointContents = function(P) return P.y > 100 and 32 or 0 end -- the node itself is in water (a wet beach node)
	Units.WetReset()
	local Traced = 0
	Units.GroundAt = function() Traced = Traced + 1 return 0 end
	Check("dry near: none when the node point is wet", Units.DryNear(Vector(0, 0, 0)) == nil)
	Traced = 0
	Units.WetReset()
	Units.Wet(0, 900, 0, true)
	Check("wet: a known ground height costs no ground trace", Traced == 0)
	util.PointContents, CONTENTS_WATER, Units.GroundAt = SPC, SCW, SGA
	Units.WetReset()
	PB.Nav = SavedNav
	Units.WetReset()
end
