-- The flow's phase (sv_flow.lua): read only, from plans, assaults and rests. The aim is a buildup to big battles,
-- made of real forces, with the camera told which part of the rhythm the war is in.
return function(check, root)
	local keep = { TW = TW, timer = timer, IsValid = IsValid, CurTime = CurTime }
	local clock = 100
	IsValid, CurTime = function(e) return e ~= nil and not e.gone end, function() return clock end
	local made
	timer = { Create = function(name, every, n, fn) made = { name, every, fn } end }
	local plans, active, memo = {}, {}, {}
	TW = { Warplan = { Plans = plans, Memo = memo }, Assault = { Active = active } }
	dofile(root .. "lua/tw/sv_flow.lua")
	local f = TW.Flow
	local function Pos(x) return { x = x } end
	local function Region(x) return { GetPos = function() return Pos(x) end } end

	local p, at = f.Read({}, {}, {}, 100)
	check(p == "skirmish" and at == nil, "flow: a war with no plan, no assault and no rest is skirmishing")
	p, at = f.Read({ a = { Target = { Pos = Pos(5) } } }, {}, {}, 100)
	check(p == "buildup" and at.x == 5, "flow: a plan whose squads are on their way is the buildup, centred on its target")
	p, at = f.Read({ a = { Target = { Pos = Pos(5) }, Reached = true } }, {}, {}, 100)
	check(p == "strike" and at.x == 5, "flow: a plan whose squads reached its target is the strike")
	p, at = f.Read({}, { [{}] = { Target = Region(9) } }, {}, 100)
	check(p == "strike" and at.x == 9, "flow: a live assault is the strike, centred on its region")
	p, at = f.Read({ a = { Target = { Pos = Pos(5) } } }, { [{}] = { Target = Region(9) } }, {}, 100)
	check(p == "strike" and at.x == 9, "flow: a strike outranks a buildup")
	p = f.Read({}, { [{}] = { Target = { gone = true } } }, {}, 100)
	check(p == "skirmish", "flow: an assault on a region that is gone is not a strike")
	p, at = f.Read({}, {}, { a = { RestUntil = 150 } }, 100)
	check(p == "lull" and at == nil, "flow: a rest after a plan is the lull")
	p = f.Read({}, {}, { a = { RestUntil = 90 } }, 100)
	check(p == "skirmish", "flow: and once the rest is over it is skirmishing again")
	p = f.Read({ a = { Target = { Pos = Pos(5) } } }, {}, { a = { RestUntil = 150 } }, 100)
	check(p == "buildup", "flow: a buildup outranks a lull")
	p = f.Read(nil, nil, nil, 100)
	check(p == "skirmish", "flow: missing tables read as skirmish")

	-- The publisher follows the war and keeps a short history.
	check(made and made[1] == "TW_Flow" and made[2] == f.EVERY_S, "flow: one timer, every few seconds")
	made[3]()
	check(f.Phase == "skirmish" and #f.Changes == 0, "flow: no change, nothing recorded")
	plans.a = { Target = { Pos = Pos(5) } }
	clock = 110 made[3]()
	check(f.Phase == "buildup" and f.Since == 110 and f.At.x == 5 and #f.Changes == 1, "flow: a change is published with when and where")
	plans.a.Reached = true
	clock = 120 made[3]()
	check(f.Phase == "strike" and f.Since == 120 and #f.Changes == 2, "flow: and the next")
	clock = 125 made[3]()
	check(f.Since == 120 and #f.Changes == 2, "flow: the same phase again changes nothing")
	for i = 1, 30 do
		plans.a = (i % 2 == 0) and { Target = { Pos = Pos(5) } } or nil
		clock = 200 + i made[3]()
	end
	check(#f.Changes <= 20, "flow: the history is bounded")
	plans.a = { Target = { Pos = Pos(5) }, Reached = true }
	clock = 290 made[3]()
	check(f.Phase == "strike" and f.Strength > 0 and f.Strength <= 1, "flow: a strike that is under way pulls, and the publisher keeps the strength")
	plans.a = nil
	clock = 300 made[3]()
	check(f.Phase == "skirmish" and f.At == nil and f.Strength == 0, "flow: back to skirmish, with no place and no pull")
	check(f.LastStrike == 300, "flow: the end of a strike is remembered, so the pull rests after the climax")
	TW.Attention = { At = {} }
	plans.a = { Target = { Pos = Pos(5) } }
	clock = 310 made[3]()
	check(f.Phase == "buildup" and f.Strength < 0.1, "flow: a buildup right after a climax barely pulls")
	clock = 310 + f.CALM_S made[3]()
	check(f.Strength > 0.3 and f.Strength < 0.4, "flow: and pulls again (faded by then) once the war has had its calm, watched")
	TW.Attention = nil
	plans.a = nil
	made[3]()

	-- How hard the flow pulls: readiness, not a clock.
	check(f.Pull("skirmish", Pos(1), 0, -1e9, true, 10) == 0 and f.Pull("lull", Pos(1), 0, -1e9, true, 10) == 0, "flow: no pull in skirmish or the lull")
	check(f.Pull("buildup", nil, 0, -1e9, true, 10) == 0, "flow: no pull with no place to build to")
	local fresh = f.Pull("buildup", Pos(1), 100, -1e9, true, 100)
	check(fresh == 1, "flow: a fresh buildup that is watched pulls with full strength")
	check(f.Pull("buildup", Pos(1), 100, -1e9, true, 190) == 0.5, "flow: and fades out over FADE_S")
	check(f.Pull("buildup", Pos(1), 100, -1e9, true, 100 + f.FADE_S + 50) == 0, "flow: to nothing, never a lasting push")
	check(f.Pull("buildup", Pos(1), 100, -1e9, false, 100) == 0.5, "flow: half as hard when nobody is watching")
	check(f.Pull("buildup", Pos(1), 100, 100, true, 100) == 0 and f.Pull("buildup", Pos(1), 100, 100, true, 100 + f.CALM_S / 2) == 0.5 * (1 - (f.CALM_S / 2) / f.FADE_S),
		"flow: just after a strike it does not pull, and comes back over CALM_S")

	-- The bias the commanders read: small, bounded, the same for every side, 1 when nothing is going on.
	local v = function(x) return { x = x, y = 0, z = 0 } end
	f.At, f.Strength = nil, 0
	check(f.Bias(v(100)) == 1 and f.Bias(nil) == 1, "flow: with no place to build to the bias is 1")
	f.At = v(0)
	check(f.Bias(v(0)) == 1, "flow: and with no pull it is 1 even on the place")
	f.Strength = 1
	local near, mid, far = f.Bias(v(0)), f.Bias(v(6000)), f.Bias(v(60000))
	check(near == 1 + f.BIAS and near > mid and mid > far and far > 1, "flow: the bias is biggest on the place and falls away with distance")
	check(near <= 1.25 and f.Bias(v(1e9)) >= 1, "flow: and never more than 25% nor below 1")
	check(f.Bias(v(500)) == f.Bias(v(-500)), "flow: it does not care which side asks (a place, not a side)")
	f.Strength = 0.4
	check(math.abs(f.Bias(v(0)) - (1 + f.BIAS * 0.4)) < 1e-9, "flow: a weaker pull is a smaller bias")
	-- Every use is noted for dev, once per caller per few seconds, in a bounded log.
	f.Nudges, f.Used = {}, {}
	clock = 1000
	f.Bias(v(0), "general") f.Bias(v(0), "general") f.Bias(v(0), "hunt")
	check(#f.Nudges == 2 and f.Used.general == 2 and f.Nudges[1].Who == "general", "flow: each caller's nudges are logged, one entry per few seconds")
	clock = 1000 + f.LOG_GAP_S
	f.Bias(v(0), "general")
	check(#f.Nudges == 3, "flow: and again after the gap")
	for i = 1, 100 do clock = clock + 10 f.Bias(v(0), "x" .. i) end
	check(#f.Nudges <= f.LOG_MAX, "flow: the log is bounded")
	f.At, f.Strength = nil, 0

	TW, timer, IsValid, CurTime = keep.TW, keep.timer, keep.IsValid, keep.CurTime
end
