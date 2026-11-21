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
	util = savedUtil
end
