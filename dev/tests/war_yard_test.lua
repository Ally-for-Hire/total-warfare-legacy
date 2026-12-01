-- War placement yard (STATE 228): a base needs dry ground around it, not only under it. Live (gm_construct, seed 19006)
-- a base on the lake rim lost 15 of its vehicles to the water within 1000 u of home. NC.YardOk samples two rings: any
-- water fails, a drop past NC.YARD_DROP on the inner ring fails (a cliff edge), walls are neutral, hills further out pass.
return function(check, root)
	local nc = TW.NetCheck
	check(type(nc.YardOk) == "function", "yard: NC.YardOk exists")
	if type(nc.YardOk) ~= "function" then return end
	local function Flat() return 0, false end
	check(nc.YardOk(0, 0, 0, Flat) == true, "yard: flat dry ground passes")
	check(nc.YardOk(0, 0, 0, function(x) if x > 300 then return -800, true end return 0, false end) == false,
		"yard: water beside the base fails")
	check(nc.YardOk(0, 0, 0, function(x) if x > 600 then return -100, true end return 0, false end) == false,
		"yard: water on the outer ring fails")
	check(nc.YardOk(0, 0, 0, function(x, y) if y > 300 and y < 400 then return nil, false end return 0, false end) == false,
		"yard: a cliff edge on the inner ring fails")
	check(nc.YardOk(0, 0, 0, function(x) if x > 300 and x < 400 then return 0 - nc.YARD_DROP - 1, false end return 0, false end) == false,
		"yard: a drop past YARD_DROP on the inner ring fails")
	check(nc.YardOk(0, 0, 0, function(x) if x > 600 then return -400, false end return 0, false end) == true,
		"yard: a hillside on the outer ring passes")
	check(nc.YardOk(0, 0, 0, function(x) if x < -300 then return 0, false, true end return 0, false end) == true,
		"yard: a wall is neutral")
	local f = io.open(root .. "lua/tw/sv_war_place.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("NC.YardOk", 1, true) ~= nil, "yard: war placement uses NC.YardOk")
	-- Ground (STATE 230): emp_blackmountain's grid (normal z > 0.75) had no node at 0.9, so no base was placed at all.
	check(type(nc.GroundWhy) == "function" and type(nc.GROUND_NZ) == "table", "ground: NC.GroundWhy and NC.GROUND_NZ exist")
	if type(nc.GroundWhy) ~= "function" then return end
	check(nc.GroundWhy(true, false, false, 1, false, false, 0.9) == nil, "ground: flat, dry, clear ground passes")
	check(nc.GroundWhy(false, false, false, 1, false, false, 0.9) == "miss", "ground: no hit is a miss")
	check(nc.GroundWhy(true, true, false, 1, false, false, 0.9) == "miss", "ground: sky is a miss")
	check(nc.GroundWhy(true, false, false, 0.85, false, false, 0.9) == "steep", "ground: 0.85 is steep at 0.9")
	check(nc.GroundWhy(true, false, false, 0.85, false, false, 0.8) == nil, "ground: 0.85 passes at 0.8")
	check(nc.GroundWhy(true, false, false, 1, true, false, 0.8) == "wet", "ground: water is wet")
	check(nc.GroundWhy(true, false, false, 1, false, true, 0.8) == "hull", "ground: a blocked footprint is hull")
	check(nc.GROUND_NZ[1] == 0.9 and nc.GROUND_NZ[#nc.GROUND_NZ] >= 0.8, "ground: the slope ladder ends no steeper than 0.8")
	-- The clearance hull sat 4 u over the hit point: on any slope its corners started inside the ground (live:
	-- emp_blackmountain, 640 of 640 footprints "world, starts solid").
	check(type(nc.HullLift) == "function", "ground: NC.HullLift exists")
	if type(nc.HullLift) == "function" then
		check(math.abs(nc.HullLift(1, 70) - 4) < 0.01, "ground: flat ground keeps the 4 u lift")
		local l = nc.HullLift(0.9, 70)
		check(l > 4 + 70 * math.sqrt(2) * math.sqrt(1 - 0.81) / 0.9 - 0.01, "ground: a 0.9 slope lifts the hull over its corner")
		check(nc.HullLift(0.8, 70) > l, "ground: steeper lifts more")
	end
	check(s:find("NC.HullLift", 1, true) ~= nil, "ground: war placement lifts the hull by the slope")
	check(s:find("NC.GroundWhy", 1, true) ~= nil and s:find("GROUND_NZ", 1, true) ~= nil, "ground: war placement uses the slope ladder")
end
