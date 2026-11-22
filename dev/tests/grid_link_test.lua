-- Grid links over rolling ground (STATE 240): the grid linked two nodes only when one straight hull trace 40 u above
-- both cleared, so a bump of more than ~40 u between nodes 420 u apart cut a drivable link (emp_alpinerush_b3: 2737
-- nodes in 1168 pieces, insurrection 2707 in 257). Nav.GridLink tries the ground at the midpoint as a bend.
return function(check)
	local nav = PB.Nav
	check(type(nav.GridLink) == "function", "grid link: Nav.GridLink exists")
	if type(nav.GridLink) ~= "function" then return end
	local a, b = Vector(0, 0, 0), Vector(420, 0, 0)
	local crest = function(p, q) return not ((p.x == 0 and q.x == 420) or (p.x == 420 and q.x == 0)) end -- the straight line hits
	local hill = function(x, y) return Vector(x, y, 50) end
	check(nav.GridLink(a, b, 420, function() return true end, hill) == true, "grid link: a clear straight link stays")
	-- ws57 emp_blackmountain: two never-hit losses fell 300-600 u off mountain roads; a clear trace 40 u above both nodes
	-- said nothing about the ground between them (a gorge is air).
	check(nav.GridLink(a, b, 420, function() return true end, function(x, y) return Vector(x, y, -600) end) == false, "grid link: a gorge between nodes is no link")
	check(nav.GridLink(a, b, 420, function() return true end, function() return nil, "miss" end) == false, "grid link: no ground between nodes is no link")
	check(nav.GridLink(a, b, 420, function() return true end, function() return nil, "wet" end) == true, "grid link: water between nodes is left to the wet links")
	check(nav.GridLink(a, b, 420, crest, hill) == true, "grid link: a crest between the nodes links through its top")
	check(nav.GridLink(a, b, 420, function() return false end, hill) == false, "grid link: a wall stays a wall")
	check(nav.GridLink(a, b, 420, crest, function() return nil, "miss" end) == false, "grid link: no ground at the bend, no link")
	check(nav.GridLink(a, b, 420, crest, function(x, y) return Vector(x, y, 300) end) == false, "grid link: a bend too high is a cliff")
	-- ws46: a 29 degree grade each side let light vehicles over ridges they flipped on (2 never-hit flips).
	check(nav.GridLink(a, b, 420, crest, function(x, y) return Vector(x, y, 90) end) == false, "grid link: a sharp ridge is no bend")
	check(nav.GridLink(a, Vector(420, 0, 240), 420, function() return true end, hill) == false, "grid link: too steep between nodes")
	-- ws48 emp_alpinerush_b3: 1437 links cut as "bend" were mostly even slopes (each half rises half the link): the cap is
	-- on how far the bend leaves the straight line, not on each half's rise.
	local up = Vector(420, 0, 200)
	local slope = function(p, q) return not ((p.x == 0 and q.x == 420) or (p.x == 420 and q.x == 0)) end
	check(nav.GridLink(a, up, 420, slope, function(x, y) return Vector(x, y, 96) end) == true, "grid link: an even slope bends at its middle")
	check(nav.GridLink(a, up, 420, slope, function(x, y) return Vector(x, y, 196) end) == false, "grid link: a half steeper than a link is refused")
end
