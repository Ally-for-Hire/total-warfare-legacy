-- PB brains (lua/pb/sv_brain.lua): predict -> attempt -> record per owner, purely probabilistic, random fallback.
return function(Check, Root)
	dofile(Root .. "lua/pb/sv_brain.lua")
	local Brain = PB.Brain
	local B = Brain.New("t", { a = { Prior = 0.9, Min = 5, Max = 100 }, b = { Prior = 0.1, Min = 5, Max = 100 } })
	Check(B:Chance("go", "a") == 0.9, "brain: an untried tool predicts its prior")
	local Picks = 0
	for _ = 1, 200 do if B:Pick("go") == "a" then Picks = Picks + 1 end end
	Check(Picks > 170, "brain: the likelier tool is drawn far more often (" .. Picks .. "/200)")
	local Key, Rand = B:Pick("go", { a = true })
	Check(Key == "b" and not Rand, "brain: an excluded tool is not drawn")
	local Seen = {}
	for _ = 1, 50 do local K, R = B:Pick("go", { a = true, b = true }) Seen[K] = true Check(R == true, "brain: all tools failed -> random draw") end
	Check(Seen.a and Seen.b, "brain: the random fallback draws every tool")

	-- Attempts: done, stalled (no gain), expired (deadline), paused clocks.
	local Left, Done = 100, false
	local Probe = { Progress = function() return Left end, Done = function() return Done end, Gain = 5, Stall = 10, Expected = 10 }
	local T = B:Begin("go", Probe, 0)
	Check(T.Deadline == 25, "brain: deadline is 2.5x the expected time (" .. T.Deadline .. ")")
	Check(T:Step(5) == "running", "brain: in progress")
	Check(T:Step(11) == "stalled", "brain: no gain for the stall window -> stalled")
	local R = B.Rec.go[T.Key]
	Check(R.Tries == 1 and R.Wins == 0 and B:Chance("go", T.Key) < (T.Key == "a" and 0.9 or 0.1), "brain: a failure lowers this owner's chance")
	Left = 100
	local T2 = B:Begin("go", Probe, 100)
	for S = 101, 124 do Left = Left - 6 T2:Step(S) end
	Check(T2:Step(126) == "expired", "brain: steady progress still ends at the deadline")
	local T3 = B:Begin("go", Probe, 200)
	T3:Hold(50)
	Check(T3:Step(240) == "running", "brain: held clocks do not stall or expire while the owner is busy")
	Done = true
	Check(T3:Step(241) == "done" and B.Rec.go[T3.Key].Wins == 1, "brain: success is recorded")
	Check(B:Expected("go", T3.Key) == 41, "brain: expected time comes from the owner's own successes")
	local Other = Brain.New("u", { a = { Prior = 0.9 } })
	Check(Other:Chance("go", "a") == 0.9, "brain: records are per owner (nothing shared)")
	Check(#Brain.Log > 0 and Brain.Log[1].Result == "done", "brain: results are logged for debugging")
	-- Shared per vehicle type, specific places fall back to the kind's record.
	local V1 = Brain.New("veh:T", { lane = { Prior = 0.5 }, direct = { Prior = 0.5 } })
	local V2 = Brain.New("veh:T", { lane = { Prior = 0.5 }, direct = { Prior = 0.5 } })
	local TT = V1:Begin("reach:1:1:2:2", { Progress = function() return 1 end, Done = function() return true end }, 0, { direct = true })
	TT:Step(5)
	Check(V2:Chance("reach:1:1:2:2", "lane") > 0.5, "brain: a second vehicle of the same type starts from the first one's success")
	Check(V2:Chance("reach:9:9:9:9", "lane") > 0.5, "brain: an unseen place uses the type's overall record")
	Check(Brain.New("veh:U", { lane = { Prior = 0.5 } }):Chance("reach:1:1:2:2", "lane") == 0.5, "brain: another vehicle type has its own record")
end
