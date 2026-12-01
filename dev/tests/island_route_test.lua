-- Island starts (STATE 239): live ws42 emp_insurrection_rc4, a vehicle in a wet basin got a one-point "ok" route
-- straight at a goal 17000 u away: its nearest node sat on a small island of the grid, the goal's piece was over 900 u
-- off, so Solve took the island node nearest the goal, which was the start node itself. Nav.Ends joins the goal's piece
-- at its node nearest the vehicle when the start's island does not reach the goal and that node is near.
return function(check, root)
	local nav = TW.Nav
	check(type(nav.Ends) == "function", "island route: Nav.Ends exists")
	if type(nav.Ends) ~= "function" then return end
	local keep = { nav.Ready, nav.Pos, nav.Comp, nav.Hash, nav.Count }
	nav.Ready, nav.Hash, nav.Count = true, {}, 4
	nav.Pos = { Vector(0, 0, 0), Vector(5000, 0, 0), Vector(-2000, 0, 0), Vector(-2000, 400, 0) }
	nav.Comp = { 1, 1, 2, 2 }
	local s, g = nav.Ends(Vector(-2000, 50, 0), Vector(5000, 10, 0))
	check(s == 1 and g == 2, "island route: a start on an island joins the goal's piece (" .. tostring(s) .. "," .. tostring(g) .. ")")
	s, g = nav.Ends(Vector(-2000, 50, 0), Vector(-2000, 380, 0))
	check(s == 3 and g == 4, "island route: a goal on the start's own island stays on it")
	s, g = nav.Ends(Vector(10, 0, 0), Vector(5000, 10, 0))
	check(s == 1 and g == 2, "island route: a start beside the goal's piece uses it")
	-- ws43: a base whose own piece is large but misses the goal joined the goal's piece 19800 u away, a straight drive
	-- across the map. Past ISLAND_JOIN the start keeps its own piece.
	nav.Pos[3], nav.Pos[4] = Vector(-9000, 0, 0), Vector(-9000, 400, 0)
	s, g = nav.Ends(Vector(-9000, 50, 0), Vector(5000, 10, 0))
	check(s == 3 and g ~= nil and nav.Comp[g] == 2, "island route: a far piece is not joined across the map")
	nav.Ready, nav.Pos, nav.Comp, nav.Hash, nav.Count = keep[1], keep[2], keep[3], keep[4], keep[5]
	-- A lane route of one cell (start and goal share it) smoothed to no waypoint at all: the goal went to out[0].
	local vn = TW.VNav
	check(vn and type(vn.Smooth) == "function", "island route: TW.VNav.Smooth is loaded")
	if vn and vn.Smooth then
		local to = Vector(5, 5, 5)
		local out = vn.Smooth({ 1 }, 1, to)
		check(#out == 1 and out[1] == to, "island route: a one-cell lane is the goal itself")
	end
end
