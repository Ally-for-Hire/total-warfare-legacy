-- The lane search's avoid circles (lua/tw/sv_vnav.lua). Live (marsh profile): scoring every circle at every step, reading
-- each centre's x and y from a Vector, was the largest Lua cost in slow ticks.
return function(check, root)
	local make = TW.VNav and TW.VNav.AvoidScorer
	check(make ~= nil, "vnav avoid: the search scores through a scorer")
	if not make then return end
	local seed = 7
	local function Rand(lo, hi) seed = (seed * 1103515245 + 12345) % 2147483648 return lo + (hi - lo) * (seed / 2147483648) end
	local reads, circles, plain = 0, {}, {}
	for i = 1, 60 do
		local x, y, r, w = Rand(-8000, 8000), Rand(-8000, 8000), Rand(50, 1900), Rand(1, 25)
		local centre = setmetatable({}, { __index = function(_, k) reads = reads + 1 return k == "x" and x or k == "y" and y or nil end })
		circles[i], plain[i] = { centre, r * r, w }, { x, y, r * r, w }
	end
	local score, built = make(circles), reads
	local same = true
	for _ = 1, 4000 do
		local x, y = Rand(-9000, 9000), Rand(-9000, 9000)
		local want = 0
		for _, c in ipairs(plain) do
			local d2 = (x - c[1]) ^ 2 + (y - c[2]) ^ 2
			if d2 < c[3] then want = want + c[4] * (1 - d2 / c[3]) end
		end
		if math.abs(score(x, y) - want) > 1e-9 then same = false break end
	end
	check(same, "vnav avoid: the same penalty as testing every circle, within rounding")
	check(built == 120 and reads == built, "vnav avoid: each centre is read once per search, not at every step")
end
