-- Corner cuts over water (STATE 234): live ws31 gm_construct (same seed as ws28), most water entries drove straight at
-- the next waypoint 300-900 u away: Simplify dropped a corner when the hull fit a -> c, and water is not solid, so the
-- cut leg crossed the lake shore. Nav.LegDry samples the leg; Simplify keeps the corner when it is not dry.
return function(check, root)
	local nav = PB.Nav
	check(type(nav.LegDry) == "function", "path water: Nav.LegDry exists")
	if type(nav.LegDry) ~= "function" then return end
	local spc, scw, hw = util.PointContents, CONTENTS_WATER, nav.HasWater
	CONTENTS_WATER, nav.HasWater = 32, true
	util.PointContents = function(p) return (p.x > 400 and p.x < 500) and 32 or 0 end
	check(nav.LegDry(Vector(0, 0, 0), Vector(1000, 0, 0)) == false, "path water: a leg across a 100 u strip of water is wet")
	check(nav.LegDry(Vector(0, 0, 0), Vector(300, 0, 0)) == true, "path water: a leg short of it is dry")
	check(nav.LegDry(Vector(0, 100, 0), Vector(0, 2000, 0)) == true, "path water: a leg beside it is dry")
	-- ws44: a cut out of a wet basin passed over its water (the straight line runs above the dip): sample the ground.
	local stl = util.TraceLine
	util.TraceLine = function(t)
		local o = t.output or {}
		o.Hit, o.StartSolid, o.HitPos = true, false, Vector(t.start.x, t.start.y, (t.start.x > 400 and t.start.x < 500) and -150 or 0)
		return o
	end
	util.PointContents = function(p) return (p.x > 400 and p.x < 500 and p.z < -100) and 32 or 0 end
	check(nav.LegDry(Vector(0, 0, 0), Vector(1000, 0, 0)) == false, "path water: water in a dip under the leg is wet")
	util.TraceLine = stl
	nav.HasWater = false
	check(nav.LegDry(Vector(0, 0, 0), Vector(1000, 0, 0)) == true, "path water: a dry map skips the samples")
	util.PointContents, CONTENTS_WATER, nav.HasWater = spc, scw, hw
	local f = io.open(root .. "lua/pb/sv_nav.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("not Nav.LegDry(a, c)", 1, true) ~= nil, "path water: Simplify keeps a corner whose cut is wet")
end
