-- Nobody fights under the map (sv_world.lua Inf.WorldCheck): a soldier outside the world goes back to the last spot it
-- stood inside it; one with no such spot is removed; a soldier in the world records where it is.
return function(check, root)
	dofile(root .. "lua/pb/sv_world.lua")
	local inf = PB.Infantry
	local savedUtil = util
	util = setmetatable({ IsInWorld = function(p) return p.z > -1000 end }, { __index = savedUtil }) -- the void is below -1000
	local function Soldier(z)
		local s = { P = Vector(0, 0, z), Removed = false }
		s.IsValid = function() return not s.Removed end
		s.GetPos = function() return s.P end
		s.SetPos = function(_, p) s.P = p end
		s.Remove = function() s.Removed = true end
		s.SetVelocity = function() end
		return s
	end
	local ok, lost, fresh = Soldier(100), Soldier(100), Soldier(-5000)
	inf.WorldCheck({ { Members = { ok, lost, fresh } } })
	check(ok.PB_LastGood and ok.PB_LastGood.z == 100, "world: a soldier inside the map records where it stands")
	lost.P = Vector(0, 0, -5000) -- fell through
	inf.WorldCheck({ { Members = { ok, lost } } })
	check(lost.P.z == 100 and not lost.Removed, "world: a soldier under the map is put back where it last stood inside it")
	check(fresh.Removed, "world: one that was never inside the map is removed")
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
	util.TraceLine = savedTrace
	-- A ghost (no physics, nobody near) whose straight leg cuts a building corner is not lost: Settle places it for real.
	local recycled = 0
	local function U(ghost) return { Alive = true, Activated = true, Pos = Vector(0, 0, -5000), Ghost = ghost, Id = 1, Recycle = function() recycled = recycled + 1 end } end
	local ghost, real = U(true), U(false)
	for _ = 1, 2 do inf.WorldCheckUnits({ ghost, real }) end
	check(recycled == 1, "world: a ghost outside the world is left to Settle; a real vehicle there is recycled")
	util = savedUtil
end
