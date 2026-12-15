-- Units.Wet: point contents TW.FORD_DEPTH above the ground at (X, Y) (water shallower is a ford); water is not solid, so hull traces never report it.
return function(check, root)
	local units = TW.Units
	local savedPC, savedCW, savedGA = util.PointContents, CONTENTS_WATER, units.GroundAt
	CONTENTS_WATER = 32
	local lastZ
	util.PointContents = function(p) lastZ = p.z return p.x > 100 and 32 or 0 end
	units.GroundAt = function(x, y, z) return 10 end
	units.WetReset()
	check("wet: dry land is dry", units.Wet(50, 0, 0) == false)
	check("wet: water past the shore is wet", units.Wet(150, 0, 0) == true)
	check("wet: sampled a ford's depth (TW.FORD_DEPTH) above the ground", lastZ == 10 + TW.FORD_DEPTH)
	local calls = 0
	local pc = util.PointContents
	util.PointContents = function(p) calls = calls + 1 return pc(p) end
	units.Wet(160, 10, 0)
	check("wet: same cell answers from the cache", calls == 0)
	units.WetReset()
	units.GroundAt = function() return nil end
	units.Wet(150, 0, 5)
	check("wet: no ground found falls back to the given height", lastZ == 5 + TW.FORD_DEPTH)
	units.WetReset()
	local savedHW = TW.Nav and TW.Nav.HasWater
	if TW.Nav then
		TW.Nav.HasWater = false
		check("wet: a navmesh with no water skips the check", units.Wet(150, 0, 0) == false)
		TW.Nav.HasWater = savedHW
	end
	util.PointContents = nil
	check("wet: no point contents means dry", units.Wet(150, 0, 0) == false)
	util.PointContents, CONTENTS_WATER, units.GroundAt = savedPC, savedCW, savedGA

	-- Water escape: the nearest dry nav node goes first, the rest of the route follows (on a copy), the repath is held.
	local savedNav = TW.Nav
	local wet = false
	TW.Nav = { Ready = true, Pos = { Vector(0, 500, 0) }, Water = {}, Nearest = function() return 1, 250000 end }
	local route = { Vector(1, 0, 0), Vector(2, 0, 0), Vector(3, 0, 0) }
	local u = setmetatable({ Pos = Vector(0, 0, 0), Path = route, PathIdx = 2, RepathAt = 5 }, units.Meta)
	check("escape: dry node first", u:DryFirst() == true and u.Path[1].y == 500 and u.Path[1].z == 8)
	check("escape: then the rest of the route", #u.Path == 3 and u.Path[2].x == 2 and u.Path[3].x == 3 and u.PathIdx == 1)
	check("escape: shared route untouched, repath held", #route == 3 and route[1].x == 1 and u.RepathAt == nil)
	TW.Nav.Water[1] = true
	local v = setmetatable({ Pos = Vector(0, 0, 0), Path = route, PathIdx = 1 }, units.Meta)
	check("escape: a wet nearest node is no way out", v:DryFirst() == false and v.Path == route)
	local w2 = setmetatable({ Pos = Vector(0, 0, 0), Path = route, PathIdx = 1, LastDry = Vector(-300, 40, 5) }, units.Meta)
	check("escape: back to where it last stood dry first", w2:DryFirst() == true and w2.Path[1].x == -300 and w2.Path[1].z == 13)
	TW.Nav.Water[1] = nil
	local q = units.DryNear(Vector(0, 0, 0))
	check("dry near: the nearest dry node, lifted 8 u", q and q.y == 500 and q.z == 8)
	TW.Nav.Water[1] = true
	check("dry near: none when that node is wet", units.DryNear(Vector(0, 0, 0)) == nil)
	TW.Nav.Water[1] = nil
	local spc, scw, sga = util.PointContents, CONTENTS_WATER, units.GroundAt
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
	util.PointContents, CONTENTS_WATER, units.GroundAt = spc, scw, sga
	units.WetReset()
	TW.Nav = savedNav
	units.WetReset()

	-- Probe direction (STATE 228): live, fighting vehicles rolled or backed into gm_construct's lake while the probe only
	-- looked where the nose points. The probe follows the motion; a coasting vehicle heading into water brakes.
	check("probe dir: Unit:ProbeDir exists", type(units.Meta.ProbeDir) == "function")
	if type(units.Meta.ProbeDir) ~= "function" then return end
	local fwdV = Vector(1, 0, 0)
	local plate = { GetForward = function() return Vector(fwdV.x, fwdV.y, fwdV.z) end }
	local m = setmetatable({ Vel = Vector(0, 300, 0), Baseplate = plate, CmdThr = 1 }, units.Meta)
	local out = Vector()
	local d = m:ProbeDir(out)
	check("probe dir: follows the velocity once moving", d == out and math.abs(d.y - 1) < 1e-6 and math.abs(d.x) < 1e-6)
	m.Vel = Vector(10, 0, 0)
	d = m:ProbeDir(out)
	check("probe dir: the nose when nearly still", math.abs(d.x - 1) < 1e-6)
	m.CmdThr = -1
	d = m:ProbeDir(out)
	check("probe dir: backwards while reversing", math.abs(d.x + 1) < 1e-6)
	check("probe dir: a coasting check exists", type(units.Meta.WaterCoast) == "function")
	local spc2, scw2, sga2 = util.PointContents, CONTENTS_WATER, units.GroundAt
	CONTENTS_WATER = 32
	util.PointContents = function(p) return p.y > 200 and 32 or 0 end
	units.GroundAt = function() return 0 end
	units.WetReset()
	local c = setmetatable({ Pos = Vector(0, 0, 0), Vel = Vector(0, 250, 0), Baseplate = plate, CmdThr = 0, WantsMove = false }, units.Meta)
	c:WaterCoast(10)
	check("coast: rolling toward water brakes", (c.WaterBrakeUntil or 0) > 10)
	local e = setmetatable({ Pos = Vector(0, 0, 0), Vel = Vector(0, -250, 0), Baseplate = plate, CmdThr = 0, WantsMove = false }, units.Meta)
	e:WaterCoast(10)
	check("coast: rolling away from water does not", e.WaterBrakeUntil == nil)
	local am = setmetatable({ Pos = Vector(0, 0, 0), Vel = Vector(0, 250, 0), Baseplate = plate, Amphibious = true }, units.Meta)
	am:WaterCoast(10)
	check("coast: an amphibious vehicle does not", am.WaterBrakeUntil == nil)
	util.PointContents, CONTENTS_WATER, units.GroundAt = spc2, scw2, sga2
	units.WetReset()
	-- Shore nodes (STATE 228): a dry node with water within Nav.SHORE_R costs wide vehicles more, so routes keep off
	-- lake edges when there is another way.
	check("shore: Nav.Shore exists", type(TW.Nav.Shore) == "function")
	if type(TW.Nav.Shore) == "function" then
		local spc3, scw3 = util.PointContents, CONTENTS_WATER
		CONTENTS_WATER = 32
		util.PointContents = function(p) return p.x > 50 and 32 or 0 end
		check("shore: water beside the node", TW.Nav.Shore(Vector(0, 0, 0)) == true)
		check("shore: dry all round", TW.Nav.Shore(Vector(-500, 0, 0)) == false)
		util.PointContents = function(p) return (p.x > 50 and p.z < -30) and 32 or 0 end
		check("shore: water below the node's height on a sloping shore", TW.Nav.Shore(Vector(0, 0, 0)) == true)
		-- HasWater means the map has water near the graph, not that a node is wet: on gm_construct no navmesh node is
		-- in the lake, HasWater was false, and Units.Wet answered dry everywhere (vehicles drove in unwarned).
		check("water near: Nav.WaterNear exists", type(TW.Nav.WaterNear) == "function")
		if type(TW.Nav.WaterNear) == "function" then
			util.PointContents = function(p) return p.x > 400 and 32 or 0 end
			check("water near: a lake 450 u off a node is near at 512", TW.Nav.WaterNear(Vector(0, 0, 0), 512) == true)
			check("water near: not at 128", TW.Nav.WaterNear(Vector(0, 0, 0), 128) == false)
		end
		util.PointContents, CONTENTS_WATER = spc3, scw3
	end
	local nf = io.open((root or "") .. "lua/tw/sv_nav.lua", "rb")
	if nf then
		local ns = nf:read("*a") nf:close()
		check("shore: A* charges shore nodes", ns:find("nShore", 1, true) ~= nil)
		check("shore: centring never moves a waypoint onto water", ns:find("Nav.ShiftOk(out[i], out[i] + side * shift, half)", 1, true) ~= nil)
	end
	local f = io.open((root or "") .. "lua/tw/sv_unit_drive.lua", "rb")
	if f then
		local src = f:read("*a") f:close()
		check("coast: Drive brakes while WaterBrakeUntil holds", src:find("WaterBrakeUntil", 1, true) ~= nil)
	end
	local uf = io.open((root or "") .. "lua/tw/sv_unit.lua", "rb")
	if uf then
		local us = uf:read("*a") uf:close()
		-- Live (gm_construct pond): a vehicle in water skipped 5 waypoints in place; the cut's start was never sampled.
		check("shortcut: none while in water", us:find("if p and self.PathIdx < #p and not self.InWater then", 1, true) ~= nil)
		check("shortcut: water sampled along the whole leg", us:find("not Units.LegWet(self.Pos, nx)", 1, true) ~= nil)
	end
end
