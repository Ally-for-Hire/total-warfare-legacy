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
	Units.WetReset()
end
