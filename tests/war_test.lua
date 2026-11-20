-- War placement (sv_war.lua): only real open sky counts as outdoors. A trace that hits nothing has left the world (the
-- void under the map), which must never count as open sky.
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
	-- An aimed start stays on the aimed piece, even when the map reports no sky anywhere and a bigger piece lies under it.
	Sky, Contents = { Hit = true, HitSky = false, StartSolid = false }, 0
	local SavedNav = PB.Nav
	local Pos, Comp = {}, {}
	for I = 1, 100 do Pos[I], Comp[I] = Vector(I * 100, 0, 0), 1 end      -- surface piece around the aim point
	for I = 101, 600 do Pos[I], Comp[I] = Vector(I * 100, 0, -5000), 2 end -- larger piece under the map
	PB.Nav = { Ready = true, Count = 600, Pos = Pos, Comp = Comp, DryComp = Comp,
		Nearest = function(P) local B, BD for I = 1, 600 do local D = Pos[I]:DistToSqr(P) if not BD or D < BD then B, BD = I, D end end return B end }
	local Cands = PB.WarNavCandidates(Vector(500, 0, 0))
	local Under = 0
	for _, C in ipairs(Cands or {}) do if C.z < -1000 then Under = Under + 1 end end
	Check(Cands and #Cands > 0 and Under == 0, "war: an aimed start uses only the aimed (surface) piece, never a bigger one under the map")
	PB.Nav = SavedNav
	util, CONTENTS_SOLID, CONTENTS_WATER = Saved.util, Saved.CS, Saved.CW
end
