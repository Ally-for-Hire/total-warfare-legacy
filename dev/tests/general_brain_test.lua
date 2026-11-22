-- The general as a brain: choosing an objective starts an attempt "take:<zone>" whose tool is the force it commits new
-- resources to (its purchase want). The assault's end resolves it: taken at a fair price = done; failed = failed with
-- the cause that cost the most there (the killer class: inf, at, light, armor, heavy, arty, air; "held" when nothing
-- of ours died); taken at a ruinous price = failed "costly". Against a problem the remedies for its cause come first.
return function(check, root)
	local gen = PB.General
	check(gen.Remedies and gen.New({}).StartTry and gen.New({}).NoteLoss, "general brain: remedies, G:StartTry and G:NoteLoss exist")
	if not (gen.Remedies and gen.New({}).StartTry) then return end
	local roles = { "INF", "LT", "IFV", "MBT", "SPG" }
	local g = gen.New({ Name = "brain_t" })
	g.Now = 100
	g:StartTry("Z1", roles)
	check(g.Try and g.Try.Outcome == "take:Z1", "general brain: an objective starts an attempt on it")
	local key = g.Try.Key
	local ok = false
	for _, r in ipairs(roles) do if r == key then ok = true end end
	check(ok, "general brain: the tool is a force the side can field (" .. tostring(key) .. ")")
	g:NoteLoss("inf", 90) g:NoteLoss("armor", 40) g:NoteLoss("inf", 60)
	local main = { Target = "Z1" }
	g:EndAssault(main, false)
	check(g.Try == nil and g.Brain:Problem("take:Z1") == "inf", "general brain: a failed assault names the cause that cost the most (" .. tostring(g.Brain:Problem("take:Z1")) .. ")")
	local n, rem = 0, gen.Remedies.inf
	for _ = 1, 300 do
		g:StartTry("Z1", roles)
		if rem[g.Try.Key] then n = n + 1 end
		g.Try:Abort() g.Try = nil
	end
	check(n > 200, "general brain: against infantry the remedies come first (" .. n .. "/300)")
	-- Taken, but losing far more than it killed: a costly win teaches like a failure.
	g:StartTry("Z2", roles)
	g.Stats.KilledCost, g.Stats.LostCost = 0, 0
	main = { Target = "Z2", K0 = 0, L0 = 0 }
	g.Stats.KilledCost, g.Stats.LostCost = 50, 400
	g:EndAssault(main, true)
	check(g.Brain:Problem("take:Z2") == "costly", "general brain: a ruinous capture fails as costly")
	g:StartTry("Z3", roles)
	main = { Target = "Z3" }
	g:EndAssault(main, false)
	check(g.Brain:Problem("take:Z3") == "held", "general brain: a failure with nothing lost is the enemy holding")
	g:StartTry("Z4", roles)
	main = { Target = "Z4", K0 = 400, L0 = 400 }
	g.Stats.KilledCost, g.Stats.LostCost = 600, 450
	g:EndAssault(main, true)
	check(g.Brain:Problem("take:Z4") == nil and g.Brain.Rec["take:Z4"] ~= nil, "general brain: a fair capture is a success")
	local think = io.open(root .. "lua/pb/sv_general_think.lua"):read("*a")
	check(think:find("StartTry(", 1, true) and think:find("self.Try", 1, true), "general brain: objectives start attempts and the purchase follows the attempt's force")
	local intel = io.open(root .. "lua/pb/sv_intel.lua"):read("*a")
	check(intel:find("NoteLoss", 1, true) ~= nil, "general brain: the books tell the general what killed its units")
end
