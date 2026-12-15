-- Pieces (sv_infantry_pieces.lua): a short, level, clear gap in the navmesh is walked over; walls, cliffs and wide gaps
-- are not.
return function(check, root)
	local saved = { bridged = TW.Infantry and TW.Infantry.Bridged, trace = util.TraceLine }
	TW.Infantry = TW.Infantry or {}
	util.TraceLine = function(t) t.output.Hit = t.start.y > 500 and t.endpos.y > 500 end -- a wall in the row y > 500
	dofile(root .. "lua/tw/sv_infantry_pieces.lua")
	local inf = TW.Infantry
	local nav = { Count = 9, Comp = { 1, 2, 3, 4, 5, 6, 7, 8, 9 }, Pos = {
		Vector(0, 0, 0), Vector(300, 0, 0), Vector(600, 0, 20), Vector(1500, 0, 0), -- 1-3 a chain; 4 too far
		Vector(0, 200, 300), -- a cliff
		Vector(0, 900, 0), Vector(200, 900, 0), -- either side of a wall
		Vector(-5000, -5000, 0), Vector(-5200, -5000, 0) } }
	check(inf.Bridged(nav, 1, 3), "pieces: a chain of short gaps joins")
	check(not inf.Bridged(nav, 1, 4), "pieces: a wide gap keeps them apart")
	check(not inf.Bridged(nav, 1, 5), "pieces: a cliff keeps them apart")
	check(not inf.Bridged(nav, 6, 7), "pieces: a wall keeps them apart")
	check(inf.Bridged(nav, 8, 9), "pieces: west of the map's middle joins too")
	check(not inf.Bridged({ Comp = { 1, 2 } }, 1, 2), "pieces: a graph with no positions is taken as it is")
	TW.Infantry.Bridged, util.TraceLine = saved.bridged, saved.trace
end
