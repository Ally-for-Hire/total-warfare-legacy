-- Bounded target choice (sv_unit_sense.lua Unit:Sense): checking candidates in descending pre-score and stopping once no later
-- one could win picks the same target as scoring the six best pre-scored, with fewer line-of-sight traces.
-- Randomized: 300 trials of 2-9 enemy vehicles at random distances, powers and visibility.
return function(check, root)
	local saved = { Grid = PB.Grid, Hostile = PB.BasesHostile, CV = PB.CV, Amb = PB.Amb, Inf = PB.Infantry }
	local slots, visible = {}, {}
	local grid = { Kind = {}, Ref = {}, Aux = {}, X = {}, Y = {}, Z = {} }
	function grid.Build() end
	function grid.MaxRange() return 9000 end
	function grid.Near(_, _, _, out) for i = 1, #slots do out[i] = i end return #slots end
	PB.Grid, PB.Amb, PB.Infantry = grid, nil, nil
	PB.BasesHostile = function(a, b) return a ~= b end
	PB.CV = setmetatable({ EngageRange = { GetFloat = function() return 9000 end }, SafeZone = { GetBool = function() return false end } }, { __index = saved.CV })
	local traces = 0
	TestTrace = function(t, o)
		traces = traces + 1
		local vis = visible[t.endpos.x]
		o.Hit, o.HitWorld, o.Entity, o.StartSolid = not vis, not vis, nil, false
		o.Fraction = vis and 1 or 0.3
		return o
	end
	math.randomseed(11)
	local agree, trials, full, used = 0, 300, 0, 0
	for _ = 1, trials do
		for i = #slots, 1, -1 do slots[i] = nil end
		for k in pairs(visible) do visible[k] = nil end
		local n = math.random(2, 9)
		local cs = {}
		for i = 1, n do
			local d = math.random(500, 8500)
			local o = { Alive = true, Activated = true, Base = "enemy", Power = 0.2 + math.random() * 1.8, KeyParts = {}, Pos = Vector(d + i * 1e-3, 0, 0) }
			visible[o.Pos.x] = math.random() < 0.5
			slots[i], grid.Kind[i], grid.Ref[i] = o, 1, o
			cs[i] = { O = o, D = o.Pos.x * o.Pos.x }
		end
		-- Reference: pre-score every candidate as Sense does, look at the six best, take the best one in sight.
		for _, c in ipairs(cs) do c.Pre = (0.5 + c.O.Power) / (1 + math.sqrt(c.D) / 2500) end
		table.sort(cs, function(a, b) return a.Pre > b.Pre end)
		local best, bestS = nil, 0
		for i = 1, math.min(#cs, 6) do
			local c = cs[i]
			local s = c.Pre * (visible[c.O.Pos.x] and 3 or 0) -- unseen: never a new target (sight_test)
			if s > bestS then best, bestS = c.O, s end
		end
		full = full + math.min(#cs, 6)
		local u = setmetatable({ Alive = true, Pos = Vector(0, 0, 0), Base = "us", T = { Filter = {} }, Diff = { Weakspot = false }, Ents = {} }, PB.Units.Meta)
		traces = 0
		u:Sense(100)
		used = used + traces
		if (u.Target and u.Target.Unit) == best then agree = agree + 1 end -- nil both when none is in sight
	end
	check(agree == trials, "sense bound: same target as scoring every candidate (" .. agree .. "/" .. trials .. ")")
	check(used < full, string.format("sense bound: fewer line-of-sight traces (%d instead of %d)", used, full))
	TestTrace = nil
	PB.Grid, PB.BasesHostile, PB.CV, PB.Amb, PB.Infantry = saved.Grid, saved.Hostile, saved.CV, saved.Amb, saved.Inf
end
