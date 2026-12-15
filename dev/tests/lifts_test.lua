-- Vehicle lifts (sv_lifts.lua): button wiring read from map text, a route through a lift between two lane floors, and
-- the wait / press / ride order at the platform.
return function(check, root)
	if not TW.VNav or not TW.VNav.Search then dofile(root .. "lua/tw/sv_vnav.lua") end
	if not TW.Lifts or not TW.Lifts.Hold then dofile(root .. "lua/tw/sv_lifts.lua") end
	if not TW.VNav.Guide then dofile(root .. "lua/tw/sv_vnav_coarse.lua") end
	local vn, lifts = TW.VNav, TW.Lifts

	local wired = lifts.Buttons('{\n"classname" "func_button"\n"model" "*70"\n"OnPressed" "Lift_A,Toggle,,3,-1"\n"OnPressed" "lamp,ShowSprite,,0,-1"\n}\n'
		.. '{\n"classname" "func_button"\n"model" "*71"\n"OnPressed" "lift_b\27Open\27\0270\27-1"\n}\n{\n"classname" "func_door"\n"model" "*1"\n"OnClose" "x,Open,,0,-1"\n}\n')
	check(wired["*70"] and wired["*70"].lift_a and not wired["*70"].lamp and wired["*71"] and wired["*71"].lift_b and not wired["*1"],
		"lifts: buttons wired to movers are read from the map's entity text, both separators")

	local saved = {}
	for _, k in ipairs({ "Step", "X0", "Y0", "W", "H", "Start", "Z", "Cl", "E", "L", "Col", "N", "Off", "Built", "Layout", "Ready", "RoomyCache", "Gen", "Trust" }) do saved[k] = vn[k] end
	local savedList, savedCache = lifts.List, lifts.Cache
	-- Six columns in a row: nodes 1-3 at z 0, nodes 4-6 at z -2000, no lane between 3 and 4.
	local e, l = {}, {}
	for i = 1, 6 do
		for d = 1, 8 do
			local to = d == 1 and i + 1 or (d == 5 and i - 1)
			local linked = to and to >= 1 and to <= 6 and (i <= 3) == (to <= 3)
			e[#e + 1], l[#l + 1] = string.char(linked and 4 or 0), string.char(linked and 1 or 0)
		end
	end
	vn.FromArrays({ Step = 160, X0 = 0, Y0 = 0, W = 6, H = 1, Start = { 1, 2, 3, 4, 5, 6, 7 }, Z = { 0, 0, 0, -2000, -2000, -2000 },
		Cl = string.rep(string.char(4), 6), E = table.concat(e), L = table.concat(l), Built = 1 })
	vn.Trust = {}
	local platform = { z = 0 }
	local ent = { IsValid = function() return true end, GetPos = function() return Vector(560, 80, platform.z) end }
	local lift = { Ent = ent, X = 560, Y = 80, HalfX = 400, HalfY = 400, TopOff = 0, Low = -2000, High = 0, Buttons = {} }
	local pressed = 0
	lift.Buttons[1] = { IsValid = function() return true end, GetInternalVariable = function() return false end, Fire = function() pressed = pressed + 1 end }
	lifts.List = { lift }
	local port = { To = 4, Cls = 3, Cost = 6000, Lift = lift, From = 0, Level = -2000 }
	-- Regions worked out before the lifts were linked must not outlive them (live: every order across was moved home).
	lifts.Cache = { Gen = vn.Gen, List = lifts.List, Portals = {} }
	vn.Regions(2)
	for _ = 1, 20 do TW.StepJobs() end
	lifts.Cache = { Gen = vn.Gen, List = lifts.List, Portals = { [3] = { port } } }
	vn.Regions(2)
	for _ = 1, 20 do TW.StepJobs() end
	local regions = vn.Regions(2)
	check(regions and regions[1] == regions[6], "lifts: regions are worked out again when the lift links change")

	vn.Coarse(2)
	vn.Coarse(4)
	for _ = 1, 20 do TW.StepJobs() end
	local near, far = vn.Guide(6, 2), vn.Guide(6, 4)
	check(near and near(1) < math.huge and near(1) > near(4), "lifts: the block guide leads through the lift to the other floor")
	check(far and far(1) == math.huge, "lifts: the block guide knows at once when no lane leads there for that width")
	local cells = vn.Search(1, 6, 2)
	check(cells and #cells == 6 and cells[4] == 4, "lifts: the lane search crosses between floors by the lift")
	check(not vn.Search(1, 6, 4), "lifts: a hull too wide for the lift gets no route through it")
	local path = cells and vn.Smooth(cells, 2) or {}
	local board, ride
	for i, wp in ipairs(path) do
		local r = lifts.RideWp[wp]
		if r and r.Board then board = i elseif r then ride = i end
	end
	check(board and ride == board + 1 and ride < #path, "lifts: the route boards, rides and drives off (" .. tostring(board) .. "," .. tostring(ride) .. "," .. #path .. ")")

	if board and ride then
		-- With grip on the deck a vehicle at road speed ran over the platform and off the far side (live).
		check(lifts.Cap(path[board], 1200) == 10 and lifts.Cap(path[ride], 300) == 10, "lifts: it comes aboard at a crawl")
		check(not lifts.Cap(path[board], 3000) and not lifts.Cap(path[#path], 100), "lifts: elsewhere the road speed stands")
		local unit = { Footprint = 150, Pos = Vector(0, 80, 8), Vel = Vector(0, 0, 0), Repath = function() end }
		platform.z = -2000
		check(lifts.Hold(unit, path[board], 100) and pressed == 1, "lifts: with the platform below, the vehicle waits short of the shaft and calls it")
		platform.z = 0
		check(not lifts.Hold(unit, path[board], 110), "lifts: with the platform here, it drives on")
		unit.Pos = Vector(560, 80, 8)
		check(lifts.Hold(unit, path[ride], 120) and pressed == 2, "lifts: stopped on the platform, it presses and holds still")
		platform.z = -900
		check(lifts.Hold(unit, path[ride], 130) and pressed == 2, "lifts: while the platform moves it holds and does not press again")
		platform.z, unit.Pos = -2000, Vector(560, 80, -1992)
		check(not lifts.Hold(unit, path[ride], 150), "lifts: arrived, it drives off")
		-- A new route asked while on the platform (live: re-planned on arrival, driven across a control console).
		lift.Exits = { [0] = { Vector(-400, 80, 0), Vector(1500, 80, 0) } }
		platform.z = 0
		local off = lifts.Leaving(Vector(560, 80, 8), Vector(3000, 80, 0))
		check(off and off ~= "ride" and off.x == 1500, "lifts: on the platform at the goal's floor, it leaves by the exit toward the goal")
		check(lifts.Leaving(Vector(560, 80, 8), Vector(3000, 80, -2000)) == "ride", "lifts: bound for the other floor, it stays on")
		platform.z = -900
		check(lifts.Leaving(Vector(560, 80, -892), Vector(3000, 80, 0)) == "ride", "lifts: between floors the route is left alone")
		check(lifts.Leaving(Vector(5000, 80, 8), Vector(3000, 80, 0)) == nil, "lifts: off the platform there is nothing to leave")
		platform.z = -2000
		platform.z, unit.Pos, unit.LiftSince = -900, Vector(0, 80, 8), nil
		local repathed
		unit.Repath = function() repathed = true end
		lifts.Hold(unit, path[board], 200)
		lifts.Hold(unit, path[board], 300)
		check(repathed and lift.FailedUntil, "lifts: a lift that never comes is given up and the route planned again")
		-- The links stay (removing them rebuilt regions and moved every order home); only the search leaves them alone.
		check(lifts.Portals()[3] and not vn.Search(1, 6, 2), "lifts: a given-up lift keeps its links and is not routed through")
		lift.FailedUntil = nil
	end
	-- Wheels that touch the world only sink through a platform (gm_genesis): near a lift they collide, away they go back.
	local world, none, realConstraint = COLLISION_GROUP_WORLD, COLLISION_GROUP_NONE, constraint
	COLLISION_GROUP_WORLD, COLLISION_GROUP_NONE = 20, 0
	local paired, plate = 0, {}
	constraint = { NoCollide = function(_, other) if other == plate then paired = paired + 1 end end }
	local function WheelAt(x, z)
		local wheel = { Group = 20, IsValid = function() return true end, GetPos = function() return Vector(x, 80, z) end }
		wheel.GetCollisionGroup = function() return wheel.Group end
		wheel.SetCollisionGroup = function(_, g) wheel.Group = g end
		return wheel
	end
	local held = lifts.List
	lifts.List = { { Ent = ent, X = 560, Y = 80, HalfX = 400, HalfY = 400, TopOff = 0, Low = -2000, High = 0 } }
	platform.z = 0
	local wheel, sunk = WheelAt(80, 20), WheelAt(400, -2)
	local car = { Pos = Vector(80, 80, 30), Baseplate = plate, T = { Wheels = { [wheel] = true, [sunk] = true } } }
	lifts.Wheels(car)
	check(wheel.Group == 0 and paired == 1, "lifts: coming onto a platform the wheels collide, and not with their own plate")
	check(sunk.Group == 20, "lifts: a wheel already inside the platform is left alone")
	car.Pos = Vector(-900, 80, 30)
	lifts.Wheels(car)
	check(wheel.Group == 20 and car.LiftWheels == nil, "lifts: off the lift the wheels go back")
	lifts.List, constraint, COLLISION_GROUP_WORLD, COLLISION_GROUP_NONE = held, realConstraint, world, none
	-- The line-of-sight shortcut sees over a platform's low handrail and skipped the lift's own waypoints (live).
	local f = io.open(root .. "lua/tw/sv_unit.lua", "rb") local source = f:read("*a") f:close()
	check(source:find("local p = not self.LiftWheels and self.Path", 1, true) ~= nil, "lifts: no route shortcuts at a lift")
	-- Skipping the dock from further out aimed it at the platform's centre past a corner block (live: circled for 150 s).
	check(source:find("not (TW.Lifts and TW.Lifts.RideWp[nx])", 1, true) ~= nil, "lifts: the waypoint before a lift is never skipped")
	-- A platform's GetChildren can be empty while the fittings name it as parent (gm_genesis): they are found by parent.
	local rail = { IsValid = function() return true end, IsSolid = function() return true end, GetClass = function() return "prop_dynamic" end,
		WorldSpaceAABB = function() return Vector(380, -40, 0), Vector(396, 40, 40) end }
	local fitted = { X = 0, Y = 0, HalfX = 400, HalfY = 400, Blocked = {}, Ent = {} }
	rail.GetParent = function() return fitted.Ent end
	lifts.BlockedSides(fitted, { rail })
	check(fitted.Blocked[1] and not fitted.Blocked[2] and not fitted.Blocked[3], "lifts: a handrail on a platform closes that side")
	-- A shortcut leg may not cross a wreck the search went round (live: a straightened leg ran an IFV into one for 2 min).
	local dx, dy, e2, l2, starts = { 1, 1, 0, -1, -1, -1, 0, 1 }, { 0, 1, 1, 1, 0, -1, -1, -1 }, {}, {}, {}
	for i = 0, 5 do
		local x, y = i % 3, math.floor(i / 3)
		starts[i + 1] = i + 1
		for d = 1, 8 do
			local nx, ny = x + dx[d], y + dy[d]
			local on = nx >= 0 and nx < 3 and ny >= 0 and ny < 2
			e2[#e2 + 1], l2[#l2 + 1] = string.char(on and 4 or 0), string.char(on and 1 or 0)
		end
	end
	starts[7] = 7
	vn.FromArrays({ Step = 160, X0 = 0, Y0 = 0, W = 3, H = 2, Start = starts, Z = { 0, 0, 0, 0, 0, 0 }, Cl = string.rep(string.char(4), 6),
		E = table.concat(e2), L = table.concat(l2), Built = 2 })
	lifts.List, lifts.Cache = {}, nil -- this lattice has no lifts
	local open = vn.Smooth({ 1, 5, 3 }, 2)
	check(#open == 1, "smooth: open ground is one straight leg (" .. #open .. ")")
	local x2, y2 = vn.Center(2)
	local round = vn.Smooth({ 1, 5, 3 }, 2, nil, { { Vector(x2, y2, 0), 100 * 100, 6, true } })
	check(#round == 2, "smooth: no shortcut through a wreck (" .. #round .. ")")
	local soft = vn.Smooth({ 1, 5, 3 }, 2, nil, { { Vector(x2, y2, 0), 100 * 100, 6 } })
	check(#soft == 1, "smooth: a dangerous area (not solid) does not break legs up")
	local queue, ready = vn.Queue, vn.Ready
	vn.Queue, vn.Ready = {}, true
	local a, b = {}, {}
	vn.Request(a, 1, 2, nil, nil, { Need = 2 })
	vn.Request(b, 1, 2, nil, nil, { Need = 2 })
	vn.Request(a, 3, 4, nil, nil, { Need = 2 })
	check(#vn.Queue == 2 and vn.Queue[1].Requester == a and vn.Queue[1].From == 3, "lane queue: a newer ask keeps its place in line")
	local held, running = TW.Nav, TW.JobRunning
	TW.Nav = nil -- earlier tests leave stand-ins here
	dofile(root .. "lua/tw/sv_nav.lua")
	local nav = TW.Nav
	TW.JobRunning = function() return true end
	local squad, tank, other = {}, {}, {}
	nav.Request(squad, 1, 2)
	nav.Request(tank, 1, 2, nil, nil, { Width = 100 })
	nav.Request(other, 1, 2, nil, nil, { Width = 100 })
	nav.Request(squad, 3, 4)
	check(#nav.Queue == 3 and nav.Queue[1].Requester == tank and nav.Queue[2].Requester == other and nav.Queue[3].From == 3,
		"nav queue: vehicles go ahead of squads, a newer ask keeps its place")
	TW.Nav, TW.JobRunning = held, running
	vn.Queue, TW.Jobs.vnav_solve = queue, nil
	for i = #TW.JobOrder, 1, -1 do if TW.JobOrder[i] == "vnav_solve" then table.remove(TW.JobOrder, i) end end
	for k, v in pairs(saved) do vn[k] = v end
	lifts.List, lifts.Cache = savedList, savedCache
end
