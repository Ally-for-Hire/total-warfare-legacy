-- Owner: "Start war" replaces "Start a war here": the two bases stand equidistant from the map's centre, on an axis the
-- war picks itself (aim ignored), varied from war to war. NC.WarAxis scores the axes through the centre by how close
-- real ground lies to both ends and how equal their distances from the centre are, then picks among the near-best.
return function(check)
	local nc = TW.NetCheck
	local function Band(x0, x1, y0, y1, step)
		local c = {}
		for x = x0, x1, step do for y = y0, y1, step do c[#c + 1] = { x = x, y = y } end end
		return c
	end
	check(type(nc.WarAxis) == "function", "war axis: NC.WarAxis exists")
	if type(nc.WarAxis) ~= "function" then return end
	local function Ends(yaw, cx, cy, half)
		local a = math.rad(yaw)
		return { x = cx + math.cos(a) * half, y = cy + math.sin(a) * half }, { x = cx - math.cos(a) * half, y = cy - math.sin(a) * half }
	end
	local function Near(cands, p)
		local best = math.huge
		for _, c in ipairs(cands) do best = math.min(best, (c.x - p.x) ^ 2 + (c.y - p.y) ^ 2) end
		return math.sqrt(best)
	end
	-- A long east-west map: the armies go to its two ends, whatever the random pick.
	local strip = Band(-10000, 10000, -800, 800, 400)
	for r = 1, 4 do
		local yaw = nc.WarAxis(strip, 0, 0, 7500, function(n) return math.min(r, n) end)
		local a, b = Ends(yaw, 0, 0, 7500)
		check(Near(strip, a) < 1200 and Near(strip, b) < 1200, "war axis: both ends on the ground of a long map (pick " .. r .. ", yaw " .. tostring(yaw) .. ")")
	end
	-- An L-shaped map: no axis where one end hangs over empty space.
	local l = Band(-8000, 8000, -8000, -6000, 500)
	for _, c in ipairs(Band(-8000, -6000, -6000, 8000, 500)) do l[#l + 1] = c end
	local cx, cy = nc.WarCenter(l)
	for r = 1, 3 do
		local yaw = nc.WarAxis(l, cx, cy, 6000, function(n) return math.min(r, n) end)
		local a, b = Ends(yaw, cx, cy, 6000)
		-- The box centre is off the ground; the diagonal across the corner is the one axis with both ends equally near it.
		check(yaw == 135 and Near(l, a) < 2000 and math.abs(Near(l, a) - Near(l, b)) < 50, "war axis: an L-shaped map gets the axis with ground equally near both ends (yaw " .. tostring(yaw) .. ")")
	end
	-- An open square map: several good axes, and the war does not always pick the same one.
	local sq = Band(-8000, 8000, -8000, 8000, 800)
	local seen, n = {}, 0
	for r = 1, 6 do
		local yaw = nc.WarAxis(sq, 0, 0, 6000, function(k) return (r - 1) % k + 1 end)
		if not seen[yaw] then seen[yaw], n = true, n + 1 end
	end
	check(n >= 3, "war axis: an open map varies the axis from war to war (" .. n .. " different)")
end
