-- What a side believes about an enemy it sensed (lua/tw/sv_belief.lua): chance per cell, spread at his speed, cut by what
-- is looked at and found empty, and the value of knowing. Pure, headless: a corridor of cells 1..N (cell k touches k-1, k+1).
return function(check, root)
	local saved = { TW = TW }
	TW = {}
	dofile(root .. "lua/tw/sv_belief.lua")
	local bValue = TW.Belief
	local function Near(n) return function(c) local out = {} if c > 1 then out[#out + 1] = c - 1 end if c < n then out[#out + 1] = c + 1 end return out end end
	local near = Near(60)
	local function Reach(bel) local far = 0 for c in pairs(bel.P) do far = math.max(far, c) end return far end
	local function Close(a, b) return math.abs(a - b) < 1e-9 end

	-- Sensed: all the mass on one cell. Mass is kept by the spread.
	local bel = bValue.New(10)
	check(Close(bValue.Mass(bel), 1) and bel.P[10] == 1, "belief: an enemy sensed on a cell has all the mass there")
	for _ = 1, 5 do bValue.Spread(bel, near) end
	check(Close(bValue.Mass(bel), 1), "belief: spreading moves mass, it does not make or lose it (budget not reached)")

	-- Spread at his speed: one hop for each cell's length walked, no more, in both directions, and the likeliest cell stays put.
	local walk = bValue.New(30)
	for hops = 1, 8 do
		bValue.Spread(walk, near)
		local far = 0
		for c in pairs(walk.P) do far = math.max(far, math.abs(c - 30)) end
		if far ~= hops then check(false, "belief: the doubt reaches exactly one cell further for each hop (hop " .. hops .. " reached " .. far .. ")") end
	end
	check(Reach(walk) == 38, "belief: after eight hops the doubt reaches eight cells and no more")
	local mode, most = nil, 0
	for c, p in pairs(walk.P) do if p > most then mode, most = c, p end end
	check(mode == 30, "belief: the likeliest cell is still where he was sensed (the spread is a bell, not a wave)")

	-- Seen empty: what is left in a looked-at cell is P * (1 - detect). Nothing outside the looked-at cells moves.
	local look = bValue.New(10)
	for _ = 1, 3 do bValue.Spread(look, near) end
	local before = {}
	for c, p in pairs(look.P) do before[c] = p end
	local sees = { [9] = 0.5, [10] = 1, [11] = 0.25 } -- chance one look from the spot at cell 5 finds him in a cell
	bValue.Look(look, { 5 }, function(spot, c) return sees[c] or 0 end)
	check(look.P[10] == nil, "belief: a cell a looker certainly finds him in, and does not, is empty")
	check(Close(look.P[9], before[9] * 0.5) and Close(look.P[11], before[11] * 0.75), "belief: a cell seen at chance d keeps P * (1 - d)")
	check(Close(look.P[8], before[8]) and Close(look.P[12], before[12]), "belief: a cell nobody looks at keeps its mass")
	local two = bValue.New(10)
	bValue.Look(two, { 1, 2 }, function() return 0.5 end)
	check(Close(two.P[10], 0.25), "belief: two looks that each miss multiply (0.5 * 0.5)")
	-- take the fact away: a looker who cannot see (detect 0) changes nothing
	local blind = bValue.New(10)
	for _ = 1, 3 do bValue.Spread(blind, near) end
	local mass = bValue.Mass(blind)
	for _ = 1, 50 do bValue.Look(blind, { 1 }, function() return 0 end) end
	check(Close(bValue.Mass(blind), mass), "belief: with nothing seen, looking all day clears nothing (no clock forgets him)")

	-- Cleared ground stays clear while the doubt spreads over it from outside only through touching cells: the part of the
	-- corridor swept empty is refilled from the edge, one hop for each cell's walk, so a search leaves him less ground.
	local sweep = bValue.New(20)
	for _ = 1, 6 do bValue.Spread(sweep, near) end
	local seeAll = function(spot, c) return math.abs(c - spot) <= 4 and 1 or 0 end
	bValue.Look(sweep, { 20 }, seeAll) -- the squad stands on cell 20 and sees four cells either way
	local left = bValue.Mass(sweep)
	check(left > 0 and left < 0.1, "belief: a squad that sees where he can be leaves almost no mass (" .. string.format("%.4f", left) .. ")")
	check(Reach(sweep) <= 26 and sweep.P[20] == nil, "belief: what is left is what lies past the edge of sight")

	-- Neither forgotten at once nor tracked for ever: a heard shot, nobody looks, the mass stays whole for as long as the
	-- budget holds it and shrinks only as the doubt outgrows the cells kept.
	local heard = bValue.New(30)
	local masses = {}
	for step = 1, 60 do
		bValue.Spread(heard, Near(120))
		if step == 1 or step == 5 or step == 60 then masses[#masses + 1] = bValue.Mass(heard) end
	end
	print(string.format("     mass after 1, 5 and 60 hops with nobody looking: %.3f %.3f %.3f (cells kept %d)", masses[1], masses[2], masses[3], bValue.CELLS))
	check(masses[1] > 0.999 and masses[2] > 0.99, "belief: a shot heard is not forgotten at once")
	check(masses[3] < masses[2], "belief: the doubt thins as it spreads past the cells kept")
	local count = 0
	for _ in pairs(heard.P) do count = count + 1 end
	check(count <= bValue.CELLS, "belief: the cells kept are bounded")

	-- Top: the likeliest places carry the whole mass.
	local top = bValue.Top(walk, 3)
	local n, sum = 0, 0
	for _, p in pairs(top) do n, sum = n + 1, sum + p end
	check(n == 3 and Close(sum, bValue.Mass(walk)) and top[30] ~= nil, "belief: the likeliest three cells carry the belief's whole mass")

	-- Knowing = sum P * detect * stake, less what a mate's spot already finds.
	local k = bValue.New(10)
	for _ = 1, 2 do bValue.Spread(k, near) end
	local d = function(spot, c) return math.abs(c - spot) <= 3 and 0.5 or 0 end
	local near10, far40 = bValue.Knowing(k, 10, {}, d, 100), bValue.Knowing(k, 40, {}, d, 100)
	local expect = 0
	for c, p in pairs(k.P) do expect = expect + p * d(10, c) * 100 end
	check(Close(near10, expect) and near10 > 0 and far40 == 0, "belief: knowing is the sum of chance * detect * stake (nothing from a spot that sees none of it)")
	check(bValue.Knowing(k, 10, { 10 }, d, 100) < near10 * 0.6, "belief: what a mate's spot already finds is not found twice")
	check(bValue.Knowing(k, 10, {}, function() return 0 end, 100) == 0, "belief: with nothing detectable there is nothing to find out")
	local wide = bValue.New(10)
	for _ = 1, 6 do bValue.Spread(wide, near) end
	check(bValue.Knowing(bValue.New(10), 10, {}, d, 100) > bValue.Knowing(wide, 10, {}, d, 100), "belief: a doubt spread wide is worth less to look into than one that surely holds him")
	check(bValue.Knowing(k, 10, {}, d, function(c) return c == 10 and 1000 or 0 end) > 0, "belief: the stake may differ by cell")
	local range = bValue.Detect
	check(range(0, 1000) == 1 and range(1000, 1000) == 0 and range(500, 1000) == 0.5 and range(2000, 1000) == 0 and range(10, nil) == 0,
		"belief: detect falls from 1 at his feet to 0 at the edge of sight, 0 with no sight")

	TW = saved.TW
end
