-- One route front door (owner STATE 155, review P1-9; sv_route.lua): PB.Route.Request picks the planner (PB's vehicle
-- lanes for the "lane" tool once built, else the nav graph) and delivers only the requester's latest answer: an older
-- request still queued or being solved in the other planner can no longer overwrite the newer path.
return function(check, root)
	local savedNav, savedVN = PB.Nav.Request, PB.VNav
	local navCalls, vnCalls = {}, {}
	PB.Nav.Request = function(r, f, t, a, cb, o) navCalls[#navCalls + 1] = { cb = cb, o = o } end
	PB.VNav = { Ready = true, Request = function(r, f, t, a, cb, o) vnCalls[#vnCalls + 1] = { cb = cb, o = o } end }
	dofile(root .. "lua/pb/sv_route.lua")
	local rValue = PB.Route
	local u, got = {}, {}
	local function Take(path, why) got[#got + 1] = why end
	rValue.Request(u, "lane", Vector(0, 0, 0), Vector(1, 0, 0), nil, Take, {})
	check(#vnCalls == 1 and #navCalls == 0, "route: the lane tool asks PB's vehicle lanes")
	rValue.Request(u, "std", Vector(0, 0, 0), Vector(1, 0, 0), nil, Take, {})
	check(#navCalls == 1, "route: the other tools ask the nav graph")
	vnCalls[1].cb({}, "lane")
	check(#got == 0, "route: the older lane answer is dropped once a newer request was made")
	navCalls[1].cb({}, "std")
	check(#got == 1 and got[1] == "std", "route: the latest answer is delivered")
	PB.VNav.Ready = false
	rValue.Request(u, "lane", Vector(0, 0, 0), Vector(1, 0, 0), nil, Take, {})
	check(#navCalls == 2, "route: lanes not built yet, the nav graph answers")
	local other = {}
	rValue.Request(other, "std", Vector(0, 0, 0), Vector(1, 0, 0), nil, Take, {})
	navCalls[2].cb({}, "u")
	navCalls[3].cb({}, "other")
	check(#got == 3, "route: requesters do not cancel each other")
	-- pb_vnav applies at once (review P2-1): lanes built, but switched off, the nav graph answers.
	local savedCV = rawget(PB.CV, "VNav")
	PB.VNav.Ready = true
	PB.CV.VNav = { GetBool = function() return false end }
	rValue.Request(u, "lane", Vector(0, 0, 0), Vector(1, 0, 0), nil, Take, {})
	check(#navCalls == 4 and #vnCalls == 1, "route: pb_vnav 0 routes on the nav graph at once, even with lanes built")
	PB.CV.VNav = savedCV
	PB.Nav.Request, PB.VNav = savedNav, savedVN
end
