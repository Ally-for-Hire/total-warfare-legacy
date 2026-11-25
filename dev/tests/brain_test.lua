-- PB brains (lua/pb/sv_brain.lua): predict -> attempt -> record per owner, purely probabilistic, random fallback.
return function(check, root)
	dofile(root .. "lua/pb/sv_brain.lua")
	local brain = PB.Brain
	local b = brain.New("t", { a = { Prior = 0.9, Min = 5, Max = 100 }, b = { Prior = 0.1, Min = 5, Max = 100 } })
	check(b:Chance("go", "a") == 0.9, "brain: an untried tool predicts its prior")
	local picks = 0
	for _ = 1, 200 do if b:Pick("go") == "a" then picks = picks + 1 end end
	check(picks > 170, "brain: the likelier tool is drawn far more often (" .. picks .. "/200)")
	local key, rand = b:Pick("go", { a = true })
	check(key == "b" and not rand, "brain: an excluded tool is not drawn")
	local seen = {}
	for _ = 1, 50 do local k, r = b:Pick("go", { a = true, b = true }) seen[k] = true check(r == true, "brain: all tools failed -> random draw") end
	check(seen.a and seen.b, "brain: the random fallback draws every tool")

	-- Attempts: done, stalled (no gain), expired (deadline), paused clocks.
	local left, done = 100, false
	local probe = { Progress = function() return left end, Done = function() return done end, Gain = 5, Stall = 10, Expected = 10 }
	local t = b:Begin("go", probe, 0)
	check(t.Deadline == 25, "brain: deadline is 2.5x the expected time (" .. t.Deadline .. ")")
	check(t:Step(5) == "running", "brain: in progress")
	check(t:Step(11) == "stalled", "brain: no gain for the stall window -> stalled")
	local r = b.Rec.go[t.Key]
	check(r.Tries == 1 and r.Wins == 0 and b:Chance("go", t.Key) < (t.Key == "a" and 0.9 or 0.1), "brain: a failure lowers this owner's chance")
	left = 100
	local t2 = b:Begin("go", probe, 100)
	for s = 101, 124 do left = left - 6 t2:Step(s) end
	check(t2:Step(126) == "expired", "brain: steady progress still ends at the deadline")
	-- A new basis (a vehicle's new route) rebases the best: progress along a longer new route counts, the clock runs on.
	local basis = 1
	local bp = { Progress = function() return left end, Done = function() return false end, Basis = function() return basis end, Gain = 5, Stall = 10, Expected = 100 }
	left = 100
	local tb = b:Begin("go", bp, 300)
	basis, left = 2, 400
	check(tb:Step(305) == "running" and tb.Best == 400 and tb.BestT == 300, "brain: a new basis rebases the best, not the clock")
	left = 390
	check(tb:Step(312) == "running" and tb.BestT == 312, "brain: gain along the new basis counts")
	check(tb:Step(323) == "stalled", "brain: and a rebased attempt still stalls without gain")
	local t3 = b:Begin("go", probe, 200)
	t3:Hold(50)
	check(t3:Step(240) == "running", "brain: held clocks do not stall or expire while the owner is busy")
	done = true
	check(t3:Step(241) == "done" and b.Rec.go[t3.Key].Wins == 1, "brain: success is recorded")
	check(b:Expected("go", t3.Key) == 41, "brain: expected time comes from the owner's own successes")
	local other = brain.New("u", { a = { Prior = 0.9 } })
	check(other:Chance("go", "a") == 0.9, "brain: records are per owner (nothing shared)")
	check(#brain.Log > 0 and brain.Log[1].Result == "done", "brain: results are logged for debugging")
	-- Shared per vehicle type, specific places fall back to the kind's record.
	local v1 = brain.New("veh:T", { lane = { Prior = 0.5 }, direct = { Prior = 0.5 } })
	local v2 = brain.New("veh:T", { lane = { Prior = 0.5 }, direct = { Prior = 0.5 } })
	local tt = v1:Begin("reach:1:1:2:2", { Progress = function() return 1 end, Done = function() return true end }, 0, { direct = true })
	tt:Step(5)
	check(v2:Chance("reach:1:1:2:2", "lane") > 0.5, "brain: a second vehicle of the same type starts from the first one's success")
	check(v2:Chance("reach:9:9:9:9", "lane") > 0.5, "brain: an unseen place uses the type's overall record")
	check(brain.New("veh:U", { lane = { Prior = 0.5 } }):Chance("reach:1:1:2:2", "lane") == 0.5, "brain: another vehicle type has its own record")

	-- One estimate for every learner (review P1-8): a brain and an Adapt selector with the same evidence agree exactly.
	local adapt = PB.Adapt
	check(adapt.Beta and adapt.Beta(1, 2, 0.5, 2) == 0.5 and adapt.Beta(0, 0, 0.9, 2) == 0.9, "brain: the shared estimate is Beta(wins + strength * prior)")
	local same = brain.New("eq:test", { k = { Prior = 0.7 } })
	local rec = { Tries = 5, Wins = 3, Secs = 30 }
	same.Rec.go = { k = rec }
	local sel = adapt.New({ Name = "eq", Decay = 1 }) -- raw counts, as a brain keeps them
	for i = 1, 3 do sel:Report("go", "k", 1, "w" .. i) end -- one source each (a source is capped)
	for i = 1, 2 do sel:Report("go", "k", 0, "l" .. i) end
	check(math.abs(same:Chance("go", "k") - sel:Estimate("go", "k", 0.7)) < 1e-9, "brain: and matches Adapt's estimate for the same evidence")
	check(adapt.Weight(0.5, 3) == 0.125 and adapt.Weight(0, 3) == 0.02 ^ 3, "brain: one draw weight, chance^3 with a floor")

	-- What the map taught about a place (Units.Route: per goal area and hull size, every vehicle type) is the starting
	-- point of a brain that has not tried it yet (review P1-8: the route learner was recorded but barely consulted).
	local fresh = brain.New("pri:test", { a = { Prior = 0.5 }, b = { Prior = 0.5 } })
	check(fresh:Chance("go", "a", { a = 0.95 }) == 0.95, "brain: a per-call prior replaces the tool's own")
	local savedRandom = math.random
	math.random = function(n) return n and 1 or 0.99 end
	local picks = 0
	for _ = 1, 3 do if fresh:Pick("go", nil, { a = 0.05, b = 0.95 }) == "b" then picks = picks + 1 end end
	math.random = savedRandom
	check(picks == 3, "brain: and steers the draw")

	local units = PB.Units
	local seen
	local u = setmetatable({ Pos = Vector(0, 0, 0), Order = { Pos = Vector(5000, 0, 0) }, Footprint = 150,
		Brain = { Begin = function(_, _, _, _, _, priors) seen = priors return { Key = "lane" } end } }, { __index = units.Meta })
	local ctx = u:RouteContext(u.Order.Pos)
	for i = 1, 6 do units.Route:Report(ctx, "alt", 1, "t" .. i) units.Route:Report(ctx, "lane", 0, "f" .. i) end
	u:BeginReach(10)
	check(seen and seen.alt > units.MOVE_TOOLS.alt.Prior and seen.lane < units.MOVE_TOOLS.lane.Prior,
		"brain: a vehicle's reach attempt starts from what routes to that area did before")
	units.Route.Stats[ctx] = nil
end
