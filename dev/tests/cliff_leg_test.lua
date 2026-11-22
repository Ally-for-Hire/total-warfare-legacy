-- The off-graph final leg (STATE 231): live ws17 emp_blackmountain, a hold goal 385 u below its last node 43 u away
-- (a cliff) sent WPV-12 straight down it into a lake. Nav.EndLeg keeps the goal unless the leg from the last node is
-- a cliff (more than CLIFF_DZ of height at a slope steeper than CLIFF_SLOPE); then the path ends on the node.
return function(check, root)
	local nav = PB.Nav
	check(type(nav.EndLeg) == "function", "cliff leg: Nav.EndLeg exists")
	if type(nav.EndLeg) ~= "function" then return end
	local top = Vector(-6720, 9240, -2495)
	local cliff = Vector(-6727, 9283, -2880)
	check(nav.EndLeg(top, cliff) == top, "cliff leg: 385 u down over 43 u ends on the node")
	check(nav.EndLeg(cliff, top) == cliff, "cliff leg: a wall up ends on the node too")
	local hill = Vector(-6720, 9240 + 600, -2495 - 200)
	check(nav.EndLeg(top, hill) == hill, "cliff leg: 200 u over 600 u (a hillside) keeps the goal")
	local step = Vector(-6720, 9240 + 40, -2495 - 60)
	check(nav.EndLeg(top, step) == step, "cliff leg: a 60 u step keeps the goal")
	check(nav.EndLeg(nil, cliff) == cliff, "cliff leg: no node keeps the goal")
	local f = io.open(root .. "lua/pb/sv_nav.lua", "rb") local s = f:read("*a") f:close()
	local _, uses = s:gsub("Nav%.EndLeg%(", "")
	check(uses >= 3, "cliff leg: Simplify and the one-node path both use Nav.EndLeg")
end
