-- TW.Designer.Counter: the cheapest design that meets a need, or the best a budget buys (lua/tw/sv_counter.lua).
return function(check, root)
	TW = TW or {}
	local savedD, savedDr, savedTK = TW.Designer, TW.AcfDriver, TW.Toolkit
	TW.Designer = nil
	if not TW.Toolkit then dofile(root .. "lua/tw/sv_toolkit.lua") end
	dofile(root .. "lua/tw/sv_acf_driver.lua")
	dofile(root .. "lua/tw/sv_counter.lua")
	local dValue = TW.Designer
	local hull = { front = 6, shell = 100, mass = 30, points = 150 }
	local need = { pen = 300, heat = 500, mobility = 15 }

	local bare = dValue.Counter({ need = { pen = 80, mobility = 15 }, budget = 1000, hull = hull })
	check(bare and bare.meets and bare.armourPoints == 0 and bare.mass == hull.mass, "counter: a need the hull already meets adds nothing")

	local d = dValue.Counter({ need = need, budget = 2000, hull = hull })
	check(d and d.meets and d.pen >= need.pen, "counter: a rich budget meets the need")
	check(d.cost > bare.cost and d.mass > hull.mass, "counter: more armour costs more and weighs more")

	local cheap = dValue.Counter({ need = need, budget = d.cost - 20, hull = hull })
	check(cheap and not cheap.meets and cheap.cost <= d.cost - 20 + 1e-6 and cheap.pen < need.pen, "counter: a short budget buys less armour and reports the shortfall")
	check(cheap.shortfall.pen > 0 and cheap.shortfall.pen < need.pen - hull.shell + 1, "counter: the shortfall is in RHA millimetres")

	local broke = dValue.Counter({ need = need, budget = 50, hull = hull })
	check(broke and not broke.meets and broke.shortfall.budget > 0, "counter: a budget under the bare hull reports it")

	local cheapest = dValue.Counter({ need = { pen = 300, mobility = 15 }, budget = 2000, hull = hull })
	local heat = dValue.Counter({ need = need, budget = 2000, hull = hull })
	check(heat.cost >= cheapest.cost, "counter: also stopping shaped charges never costs less")

	local score = dValue.Score(d, { pen = 250 })
	check(score.holds and score.margin >= 1, "counter: Score says the design holds against a weaker threat")
	check(not dValue.Score(cheap, { pen = 300 }).holds, "counter: Score says the short design does not hold")

	local nope, why = dValue.Counter({ need = need })
	check(nope == nil and type(why) == "string", "counter: missing inputs return nil and a reason")
	TW.Designer, TW.AcfDriver, TW.Toolkit = savedD, savedDr, savedTK
end
