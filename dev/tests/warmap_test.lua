-- War map maths (cl_warmap.lua, TW.WarMap): framing the war, world <-> view, zoom about the cursor, engagement pairs.
return function(check, root)
	dofile(root .. "lua/tw/cl_warmap.lua")
	local wm = TW.WarMap
	local cx, cy, half = wm.Frame({ 0, 1000 }, { 0, 400 }, 2, 0.25, 100)
	check(cx == 500 and cy == 200 and half == 625, "warmap: the frame is square around every point, padded")
	local _, _, h2 = wm.Frame({ 5 }, { 5 }, 1, 0.25, 1500)
	check(h2 == 1500, "warmap: a lone point is framed at the minimum size")
	local x, y = wm.ToView(0, 0, 1000, 500, 1000, 1000)
	check(x == 500 and y == 0, "warmap: north-east corner of the frame is the view's top right")
	local wx, wy = wm.FromView(0, 0, 1000, 500, wm.ToView(0, 0, 1000, 500, 123, -456))
	check(math.abs(wx - 123) < 1e-9 and math.abs(wy + 456) < 1e-9, "warmap: view to world inverts world to view")
	local zx, zy, zh = wm.Zoom(0, 0, 1000, 500, 400, 100, 0.5, 10, 1e6)
	local ax, ay = wm.FromView(0, 0, 1000, 500, 400, 100)
	local bx, by = wm.FromView(zx, zy, zh, 500, 400, 100)
	check(zh == 500 and math.abs(ax - bx) < 1e-9 and math.abs(ay - by) < 1e-9, "warmap: zooming keeps the world point under the cursor")
	local ea, eb = {}, {}
	local n = wm.Engagements({ 0, 100, 5000, 200 }, { 0, 0, 0, 0 }, { 1, 2, 2, 1 }, { true, false, false, true }, 4, 6000, ea, eb)
	check(n == 2 and ea[1] == 1 and eb[1] == 2 and ea[2] == 4 and eb[2] == 2, "warmap: each engaged unit is paired with its nearest enemy")
	local fx = { { X = 0, Y = 0, R = 600, Until = 10, Kind = 1 }, { X = 5, Y = 5, R = 700, Until = 50, Kind = 2 } }
	check(TW.WarMap.Live(fx, 20) == 1 and fx[1].Until == 50, "warmap: strikes show until they end")
	local fh = io.open(root .. "lua/tw/cl_warmap.lua", "rb") local src = fh:read("*a") fh:close()
	local menu = dofile(root .. "dev/tests/menu_source.lua")(root)
	check(src:find("MOUSE_RIGHT", 1, true) and src:find('"tw_strike", "he"', 1, true) and src:find('"tw_strike", "smoke"', 1, true),
		"commander: right-click on the war map buys a barrage or smoke there")
	check(menu:find('"tw_ping", tostring(map.Sel), "ignore"', 1, true) and menu:find('"Push here"', 1, true), "commander: the zone card pushes or writes off a zone")
	fh = io.open(root .. "lua/tw/sv_fort.lua", "rb") local fort = fh:read("*a") fh:close()
	fh = io.open(root .. "lua/tw/sv_works.lua", "rb") local works = fh:read("*a") fh:close() -- the works own the flag
	check(works:find('SetNW2Bool("TW_Fort", on)', 1, true) and src:find('GetNW2Bool("TW_Fort"', 1, true), "war map: fortifications show where they stand")
	check(src:find('"tw_request_escort"', 1, true), "war map: right-click asks for (or dismisses) an infantry escort")
	-- Minefields and wrecks: mines tinted by the side that laid them, wrecks worth salvaging as crosses.
	dofile(root .. "lua/tw/sv_drop.lua")
	local packed = TW.Drop.WreckString({ { Pos = Vector(100.4, -20.6, 5) }, { Pos = Vector(-3000, 7000, 0) } })
	local xs, ys = wm.Wrecks(packed)
	check(#xs == 2 and xs[1] == 100 and ys[1] == -21 and xs[2] == -3000 and ys[2] == 7000, "war map: wreck positions round-trip through one short string")
	check(#wm.Wrecks("") == 0, "war map: no wrecks, nothing drawn")
	check(fort:find('SetNW2Entity("TW_MineBase"', 1, true) and src:find("MINE_MODEL", 1, true), "war map: mines show, tinted by the side that laid them")
end
