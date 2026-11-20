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
	local T2 = b:Begin("go", probe, 100)
	for s = 101, 124 do left = left - 6 T2:Step(s) end
	check(T2:Step(126) == "expired", "brain: steady progress still ends at the deadline")
	local T3 = b:Begin("go", probe, 200)
	T3:Hold(50)
	check(T3:Step(240) == "running", "brain: held clocks do not stall or expire while the owner is busy")
	done = true
	check(T3:Step(241) == "done" and b.Rec.go[T3.Key].Wins == 1, "brain: success is recorded")
	check(b:Expected("go", T3.Key) == 41, "brain: expected time comes from the owner's own successes")
	local other = brain.New("u", { a = { Prior = 0.9 } })
	check(other:Chance("go", "a") == 0.9, "brain: records are per owner (nothing shared)")
	check(#brain.Log > 0 and brain.Log[1].Result == "done", "brain: results are logged for debugging")
	-- Shared per vehicle type, specific places fall back to the kind's record.
	local V1 = brain.New("veh:T", { lane = { Prior = 0.5 }, direct = { Prior = 0.5 } })
	local V2 = brain.New("veh:T", { lane = { Prior = 0.5 }, direct = { Prior = 0.5 } })
	local TT = V1:Begin("reach:1:1:2:2", { Progress = function() return 1 end, Done = function() return true end }, 0, { direct = true })
	TT:Step(5)
	check(V2:Chance("reach:1:1:2:2", "lane") > 0.5, "brain: a second vehicle of the same type starts from the first one's success")
	check(V2:Chance("reach:9:9:9:9", "lane") > 0.5, "brain: an unseen place uses the type's overall record")
	check(brain.New("veh:U", { lane = { Prior = 0.5 } }):Chance("reach:1:1:2:2", "lane") == 0.5, "brain: another vehicle type has its own record")
end
