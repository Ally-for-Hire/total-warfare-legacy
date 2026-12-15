-- Road ribbons (lua/tw/sh_ribbon.lua, dev/docs/CLIENT.md section 1): the client turns a settlement's road points into
-- flat quads. Every point is hostile: a bad one is dropped and the road breaks there, so no quad bridges the gap.
return function(check, root)
	dofile(root .. "lua/tw/sh_ribbon.lua")
	local r = TW.Ribbon
	local mins, maxs = { x = -1000, y = -1000, z = -1000 }, { x = 1000, y = 1000, z = 1000 }

	-- A straight road of three points: two quads, width 64 across, lifted 2 u.
	local road = { { x = 0, y = 0, z = 0, Break = true }, { x = 100, y = 0, z = 0 }, { x = 200, y = 0, z = 10 } }
	local quads = r.Quads(r.Points(road, mins, maxs, 512), 64, 2)
	check(#quads == 2, "ribbon: one quad per segment (" .. #quads .. ")")
	local q = quads[1]
	local ys, zs = {}, {}
	for _, c in ipairs(q) do ys[#ys + 1], zs[#zs + 1] = c.y, c.z end
	table.sort(ys)
	check(#q == 4 and ys[1] == -32 and ys[4] == 32, "ribbon: a quad is the road's width across (" .. table.concat(ys, ",") .. ")")
	check(zs[1] == 2 and zs[2] == 2, "ribbon: lifted above the points (" .. table.concat(zs, ",") .. ")")
	check(quads[2][3].z == 12 or quads[2][2].z == 12, "ribbon: a corner follows its own point's height")

	-- A break starts a new road: no quad from the end of one to the start of the next.
	local two = { { x = 0, y = 0, z = 0, Break = true }, { x = 100, y = 0, z = 0 },
		{ x = 500, y = 500, z = 0, Break = true }, { x = 500, y = 600, z = 0 } }
	check(#r.Quads(r.Points(two, mins, maxs, 512), 64, 2) == 2, "ribbon: no quad across a break")

	-- Hostile points are dropped and break the road: not a table, NaN, infinite, a string, out of the map.
	local bad = { { x = 0, y = 0, z = 0, Break = true }, { x = 100, y = 0, z = 0 }, "x", { x = 0 / 0, y = 0, z = 0 },
		{ x = math.huge, y = 0, z = 0 }, { x = "1", y = 0, z = 0 }, { x = 5000, y = 0, z = 0 },
		{ x = 300, y = 0, z = 0 }, { x = 400, y = 0, z = 0 } }
	local pts = r.Points(bad, mins, maxs, 512)
	check(#pts == 4, "ribbon: hostile points are dropped (" .. #pts .. " kept)")
	check(pts[3].Break == true, "ribbon: the road breaks where a point was dropped")
	check(#r.Quads(pts, 64, 2) == 2, "ribbon: no quad bridges a dropped point")

	-- Not a list, a repeated point, and the cap.
	check(#r.Points(nil, mins, maxs, 512) == 0 and #r.Points("roads", mins, maxs, 512) == 0, "ribbon: no list, no points")
	local same = { { x = 0, y = 0, z = 0, Break = true }, { x = 0, y = 0, z = 0 }, { x = 50, y = 0, z = 0 } }
	check(#r.Quads(r.Points(same, mins, maxs, 512), 64, 2) == 1, "ribbon: a zero-length segment gives no quad")
	local long = {}
	for i = 1, 600 do long[i] = { x = i, y = 0, z = 0 } end
	check(#r.Points(long, mins, maxs, 512) == 512, "ribbon: at most Max points read")
	local first = r.Points({ { x = 1, y = 1, z = 1 }, { x = 2, y = 2, z = 2 } }, mins, maxs, 512)
	check(first[1].Break == true, "ribbon: the first point always starts a road")
end
