-- War placement yard (STATE 228): a base needs dry ground around it, not only under it. Live (gm_construct, seed 19006)
-- a base on the lake rim lost 15 of its vehicles to the water within 1000 u of home. NC.YardOk samples two rings: any
-- water fails, a drop past NC.YARD_DROP on the inner ring fails (a cliff edge), walls are neutral, hills further out pass.
return function(check, root)
	local nc = PB.NetCheck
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
	local f = io.open(root .. "lua/pb/sv_war_place.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("NC.YardOk", 1, true) ~= nil, "yard: war placement uses NC.YardOk")
end
