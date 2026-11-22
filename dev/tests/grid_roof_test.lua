-- Grid nav on a map with no player spawns (STATE 230): emp_blackmountain's grid started its down-traces at z 2500,
-- above the map in the solid void, and every trace stopped on the world shell's outer top face at z 2304; 3721 nodes
-- sat on the roof and no war base fit (CONTENTS_SOLID just above every one). Nav.GridGround steps through such a roof
-- and keeps tracing down to the real ground.
return function(check, root)
	local nav = PB.Nav
	check(type(nav.GridGround) == "function", "grid roof: Nav.GridGround exists")
	if type(nav.GridGround) ~= "function" then return end
	local spc, scs, scw = util.PointContents, CONTENTS_SOLID, CONTENTS_WATER
	CONTENTS_SOLID, CONTENTS_WATER = 1, 32
	-- World: void above z 2320, a roof brush 2304..2320, open sky down to the ground at z 0.
	util.PointContents = function(p) return (p.z > 2304) and 1 or 0 end
	local function World(t)
		local o, sz = t.output, t.start.z
		o.StartSolid, o.HitSky, o.Hit = false, false, true
		o.HitNormal = Vector(0, 0, 1)
		if sz > 2320 then o.HitPos = Vector(t.start.x, t.start.y, 2320)
		elseif sz > 2304 then o.StartSolid, o.HitPos = true, Vector(t.start.x, t.start.y, sz)
		else o.HitPos = Vector(t.start.x, t.start.y, 0) end
	end
	local p = nav.GridGround(10, 20, 2500, -4000, World)
	check(p ~= nil and math.abs(p.z) < 1, "grid roof: a trace from the void reaches the ground under the roof")
	util.PointContents = function() return 0 end
	local q = nav.GridGround(10, 20, 2000, -4000, World)
	check(q ~= nil and math.abs(q.z) < 1, "grid roof: an ordinary trace is unchanged")
	local steep = function(t) local o = t.output o.StartSolid, o.HitSky, o.Hit = false, false, true o.HitPos, o.HitNormal = Vector(0, 0, 0), Vector(0.7, 0, 0.7) end
	check(nav.GridGround(0, 0, 100, -100, steep) == nil, "grid roof: steep ground is still no node")
	util.PointContents = function(p) return 32 end
	check(nav.GridGround(10, 20, 2000, -4000, World) == nil, "grid roof: water is still no node")
	util.PointContents = function() return 1 end
	check(nav.GridGround(10, 20, 2500, -4000, World) == nil, "grid roof: solid all the way down gives no node")
	util.PointContents, CONTENTS_SOLID, CONTENTS_WATER = spc, scs, scw
	local f = io.open(root .. "lua/pb/sv_nav.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("Nav.GridGround(x, y, top, bottom)", 1, true) ~= nil, "grid roof: the grid build uses Nav.GridGround")
end
