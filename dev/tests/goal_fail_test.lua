-- Ground the side paid for is judged by what it cost, for every objective and hunt: a vehicle recycled short of its
-- goal leaves "stuck" weight there (the next one would wedge too), and losses leave the side's loss weight
-- (TW.Field). An objective on such ground is worth less than the same objective elsewhere; another side's losses
-- change nothing, and nothing is timed out by hand.
return function(check, root)
	local f, units = TW.Field, TW.Units
	f.Reset()
	check(units.GoalFails == nil and units.GoalFailedNear == nil, "goal fail: no separate failed-goal list")
	local g = TW.General.New({ Name = "goal-fail", LossCh = "loss:1" })
	check(g.FailWeight == nil and g.Cfg.FailPenalty == nil, "goal fail: no separate failed-objective memory")
	g.Now = 100
	local w = { Home = { x = 0, y = 0, z = 0 }, Income = 5 }
	local function U(x) return (g:Utility({ Pos = { x = x, y = 0, z = 0 }, Enemy = 200, Owner = 0, Value = 1 }, 800, w, 1)) end
	local clean = U(4000)
	check(math.abs(U(-4000) - clean) < 1e-9, "goal fail: two identical objectives are worth the same")
	units.GoalFailed(Vector(-4000, 0, 0))
	check(U(-4000) < clean, "goal fail: where a vehicle was recycled short of its goal is worth less")
	f.Reset()
	f.Deposit("loss:2", -4000, 0, 6, 500, 100)
	check(math.abs(U(-4000) - clean) < 1e-9, "goal fail: another side's losses change nothing")
	f.Deposit("loss:1", -4000, 0, 6, 500, 100)
	check(U(-4000) < clean, "goal fail: ground that cost the side troops is worth less")
	f.Reset()
end
