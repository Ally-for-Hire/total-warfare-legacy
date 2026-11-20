-- Load governor (sv_governor.lua): AIMD on the server's tick health; caps scale, nothing on the field is removed.
return function(Check, Root)
	dofile(Root .. "lua/pb/sv_governor.lua")
	local G = PB.Gov
	local function W(Ticks, Slow, Mean, Unf) return { Ticks = Ticks, Slow = Slow, SumMs = Ticks * Mean, Interval = 15.15, Unfocused = Unf } end
	local S, Why = G.Decide(1, W(1300, 4, 15.2))
	Check(S == 1 and Why == "healthy", "governor: a few long ticks (GC, a paste) are not overload")
	S, Why = G.Decide(1, W(1000, 200, 19))
	Check(S == 0.75 and Why == "overloaded", "governor: sustained slow ticks shrink the war (x0.75)")
	S = G.Decide(1, W(1300, 20, 17.5))
	Check(S == 0.75, "governor: a mean tick 10 % over the interval is overload too")
	S = 1
	for _ = 1, 20 do S = G.Decide(S, W(1000, 300, 22)) end
	Check(S == G.FLOOR, "governor: never below the floor")
	for _ = 1, 3 do S = G.Decide(S, W(1300, 2, 15.1)) end
	Check(math.abs(S - 0.625) < 1e-9, "governor: recovers additively (+0.125 a healthy window)")
	S, Why = G.Decide(0.5, W(1300, 1300, 15.1, true))
	Check(S == 0.625 and Why == "healthy", "governor: an unfocused window's long gaps are not overload while the server keeps up (it recovers)")
	S, Why = G.Decide(0.5, W(1000, 500, 30, true))
	Check(S == 0.375 and Why == "overloaded", "governor: an unfocused server that falls behind real time still shrinks the war")
	Check(G.LagMs(true) == 20 and G.LagMs(false) == 50,
		"governor: a listen server's frame-batched tick gaps (0 / 30 ms) are not slow; only a felt hitch (50 ms) is")
	local SavedCV = PB.CV
	PB.CV = { MaxUnits = { GetInt = function() return 4 end }, MaxNPCs = { GetInt = function() return 12 end },
		SquadSize = { GetInt = function() return 3 end }, SpawnInterval = { GetFloat = function() return 20 end } }
	G.Scale = 0.25
	Check(G.MaxUnits() == 1 and G.MaxNPCs() == 3 and G.SpawnInterval() == 80, "governor: caps at the floor keep one vehicle and one squad, buy 4x slower")
	G.Scale = 1
	Check(G.MaxUnits() == 4 and G.MaxNPCs() == 12 and G.SpawnInterval() == 20, "governor: healthy, the configured caps")
	PB.CV = SavedCV
	-- The scheduler's per-tick budget follows the scale (sv_scheduler.lua RunTick computes it before anything runs).
	local SavedBudget, SavedEnabled = PB.CV.BudgetMs, PB.CV.Enabled
	PB.CV.BudgetMs, PB.CV.Enabled = { GetFloat = function() return 2 end }, { GetBool = function() return false end }
	G.Scale = 0.5
	hook.Run("Tick")
	Check(math.abs(PB.Sched.Budget() - 0.001) < 1e-9, "governor: half scale halves PB's per-tick budget (2 -> 1 ms)")
	G.Scale = 0.01
	hook.Run("Tick")
	Check(math.abs(PB.Sched.Budget() - 0.00025) < 1e-9, "governor: PB's budget never drops below 0.25 ms")
	G.Scale = 1
	PB.CV.BudgetMs, PB.CV.Enabled = SavedBudget, SavedEnabled
end
