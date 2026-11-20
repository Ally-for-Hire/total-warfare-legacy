-- Bounded target choice (sv_unit.lua Unit:Sense): checking candidates in descending pre-score and stopping once no later
-- one could win picks the same target as scoring all of the six nearest, with fewer line-of-sight traces.
-- Randomized: 300 trials of 2-9 enemy vehicles at random distances, powers and visibility.
return function(Check, Root)
	local Saved = { Grid = PB.Grid, Hostile = PB.BasesHostile, CV = PB.CV, Amb = PB.Amb, Inf = PB.Infantry }
	local Slots, Visible = {}, {}
	local Grid = { Kind = {}, Ref = {}, Aux = {}, X = {}, Y = {}, Z = {} }
	function Grid.Build() end
	function Grid.MaxRange() return 9000 end
	function Grid.Near(_, _, _, Out) for I = 1, #Slots do Out[I] = I end return #Slots end
	PB.Grid, PB.Amb, PB.Infantry = Grid, nil, nil
	PB.BasesHostile = function(A, B) return A ~= B end
	PB.CV = setmetatable({ EngageRange = { GetFloat = function() return 9000 end }, SafeZone = { GetBool = function() return false end } }, { __index = Saved.CV })
	local Traces = 0
	TestTrace = function(T, O)
		Traces = Traces + 1
		local Vis = Visible[T.endpos.x]
		O.Hit, O.HitWorld, O.Entity, O.StartSolid = not Vis, not Vis, nil, false
		O.Fraction = Vis and 1 or 0.3
		return O
	end
	math.randomseed(11)
	local Agree, Trials, Full, Used = 0, 300, 0, 0
	for _ = 1, Trials do
		for I = #Slots, 1, -1 do Slots[I] = nil end
		for K in pairs(Visible) do Visible[K] = nil end
		local N = math.random(2, 9)
		local Cs = {}
		for I = 1, N do
			local D = math.random(500, 8500)
			local O = { Alive = true, Activated = true, Base = "enemy", Power = 0.2 + math.random() * 1.8, KeyParts = {}, Pos = Vector(D + I * 1e-3, 0, 0) }
			Visible[O.Pos.x] = math.random() < 0.5
			Slots[I], Grid.Kind[I], Grid.Ref[I] = O, 1, O
			Cs[I] = { O = O, D = O.Pos.x * O.Pos.x }
		end
		-- Reference: score the six nearest exactly as Sense does, take the best.
		table.sort(Cs, function(A, B) return A.D < B.D end)
		local Best, BestS = nil, 0
		for I = 1, math.min(#Cs, 6) do
			local C = Cs[I]
			local S = (0.5 + C.O.Power) / (1 + math.sqrt(C.D) / 2500) * (Visible[C.O.Pos.x] and 3 or 0.25)
			if S > BestS then Best, BestS = C.O, S end
		end
		Full = Full + math.min(#Cs, 6)
		local U = setmetatable({ Alive = true, Pos = Vector(0, 0, 0), Base = "us", T = { Filter = {} }, Diff = { Weakspot = false }, Ents = {} }, PB.Units.Meta)
		Traces = 0
		U:Sense(100)
		Used = Used + Traces
		if U.Target and U.Target.Unit == Best then Agree = Agree + 1 end
	end
	Check(Agree == Trials, "sense bound: same target as scoring every candidate (" .. Agree .. "/" .. Trials .. ")")
	Check(Used < Full, string.format("sense bound: fewer line-of-sight traces (%d instead of %d)", Used, Full))
	TestTrace = nil
	PB.Grid, PB.BasesHostile, PB.CV, PB.Amb, PB.Infantry = Saved.Grid, Saved.Hostile, Saved.CV, Saved.Amb, Saved.Inf
end
