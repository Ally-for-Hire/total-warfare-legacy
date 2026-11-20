-- War placement (sv_war.lua): only real open sky counts as outdoors. A trace that hits nothing has left the world (the
-- void under the map), which put every base under gm_desertdriving_2017 (owner, 2026-11-19).
return function(Check, Root)
	local Saved = { util = util, CS = CONTENTS_SOLID, CW = CONTENTS_WATER, NC = PB.NetCheck, Every = PB.Sched.Every }
	CONTENTS_SOLID, CONTENTS_WATER = 1, 32
	PB.NetCheck = PB.NetCheck or {}
	local Sky, Contents = { Hit = true, HitSky = true, StartSolid = false }, 0
	util = setmetatable({
		TraceLine = function(T) for K, V in pairs(Sky) do T.output[K] = V end return T.output end,
		PointContents = function() return Contents end,
	}, { __index = Saved.util })
	dofile(Root .. "lua/pb/sv_war.lua")
	local Out = PB.WarOutdoors
	local P = Vector(0, 0, 0)
	Check(Out(P) == true, "war: ground under a skybox hit is outdoors")
	Sky = { Hit = false, HitSky = false, StartSolid = false }
	Check(Out(P) == false, "war: a trace that hits nothing (left the world, under the map) is not outdoors")
	Sky = { Hit = true, HitSky = true, StartSolid = true }
	Check(Out(P) == false, "war: a point inside solid is not outdoors")
	Sky, Contents = { Hit = true, HitSky = true, StartSolid = false }, 1
	Check(Out(P) == false, "war: solid contents at the point are not outdoors")
	Contents = 32
	Check(Out(P) == false, "war: water is not outdoors ground")
	util, CONTENTS_SOLID, CONTENTS_WATER = Saved.util, Saved.CS, Saved.CW
end
