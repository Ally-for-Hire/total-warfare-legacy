-- Wet links (STATE 238): live ws40 emp_insurrection_rc4, one unit re-entered the same stream 8 times on a grid link
-- between two dry nodes 420 u apart: water was only known at nodes, and a creek between them is beyond SHORE_R of both.
-- Nav.WetLinks marks dry-to-dry links whose leg crosses water; AStar treats them like a wet node for vehicles.
return function(check, root)
	local nav = PB.Nav
	check(type(nav.WetLinks) == "function", "wet link: Nav.WetLinks exists")
	if type(nav.WetLinks) ~= "function" then return end
	local spc, scw, hw = util.PointContents, CONTENTS_WATER, nav.HasWater
	CONTENTS_WATER, nav.HasWater = 32, true
	util.PointContents = function(p) return (p.x > 150 and p.x < 250) and 32 or 0 end
	local g = { Count = 3, Pos = { Vector(0, 0, 0), Vector(420, 0, 0), Vector(0, 420, 0) }, Adj = { { 2, 3 }, { 1 }, { 1 } } }
	local k = nav.LINK_K
	local wl, n = nav.WetLinks(g, {})
	check(n == 1 and wl[1 * k + 2] and wl[2 * k + 1], "wet link: the link across the creek is wet both ways")
	check(not wl[1 * k + 3], "wet link: the link beside it is dry")
	local _, nw = nav.WetLinks(g, { [2] = true })
	check(nw == 0, "wet link: a link to a wet node is left to the node mark")
	-- A creek in a dip: the straight line between the node floors passes over it; ground there is 150 u lower.
	local stl = util.TraceLine
	util.TraceLine = function(t)
		local o = t.output or {}
		local gz = (t.start.x > 150 and t.start.x < 250) and -150 or 0
		o.Hit, o.StartSolid, o.HitPos = true, false, Vector(t.start.x, t.start.y, gz)
		return o
	end
	util.PointContents = function(p) return (p.x > 150 and p.x < 250 and p.z < -100) and 32 or 0 end
	local _, ndip = nav.WetLinks(g, {})
	check(ndip == 1, "wet link: a creek in a dip under the line is found at its ground")
	util.PointContents = function(p) return (p.x > 150 and p.x < 250 and p.z < -30) and 32 or 0 end
	util.TraceLine = function(t)
		local o = t.output or {}
		o.Hit, o.StartSolid, o.HitPos = true, false, Vector(t.start.x, t.start.y, 0)
		return o
	end
	local _, nbank = nav.WetLinks(g, {})
	check(nbank == 0, "wet link: water under a dry bank is not a wet link")
	util.TraceLine = stl
	nav.HasWater = false
	local _, nd = nav.WetLinks(g, {})
	check(nd == 0, "wet link: a dry map marks none")
	util.PointContents, CONTENTS_WATER, nav.HasWater = spc, scw, hw
	local f = io.open(root .. "lua/pb/sv_nav.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("nWetL[cur * LINK_K + nb]", 1, true) ~= nil, "wet link: AStar costs a wet link like a wet node")
end
