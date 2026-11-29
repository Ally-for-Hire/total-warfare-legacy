-- Load governor (sv_governor.lua): AIMD on the server's tick health; caps scale, nothing on the field is removed.
return function(check, root)
	dofile(root .. "lua/pb/sv_governor.lua")
	local g = PB.Gov
	local function W(ticks, slow, mean, unf) return { Ticks = ticks, Slow = slow, SumMs = ticks * mean, Interval = 15.15, Unfocused = unf } end
	local s, why = g.Decide(1, W(1300, 4, 15.2))
	check(s == 1 and why == "healthy", "governor: a few long ticks (GC, a paste) are not overload")
	s, why = g.Decide(1, W(1000, 200, 19))
	check(s == 0.75 and why == "overloaded", "governor: sustained slow ticks shrink the war (x0.75)")
	s = g.Decide(1, W(1300, 20, 17.5))
	check(s == 0.75, "governor: a mean tick 10 % over the interval is overload too")
	s = 1
	for _ = 1, 20 do s = g.Decide(s, W(1000, 300, 22)) end
	check(s == g.FLOOR, "governor: never below the floor")
	for _ = 1, 3 do s = g.Decide(s, W(1300, 2, 15.1)) end
	check(math.abs(s - 0.625) < 1e-9, "governor: recovers additively (+0.125 a healthy window)")
	s, why = g.Decide(0.5, W(1300, 1300, 15.1, true))
	check(s == 0.625 and why == "healthy", "governor: an unfocused window's long gaps are not overload while the server keeps up (it recovers)")
	s, why = g.Decide(0.5, W(1000, 500, 30, true))
	check(s == 0.375 and why == "overloaded", "governor: an unfocused server that falls behind real time still shrinks the war")
	check(g.LagMs(false) == 50,
		"governor: a listen server's frame-batched tick gaps (0 / 30 ms) are not slow; only a felt hitch (50 ms) is")
	-- A dedicated Windows srcds batches ticks too: at a 15.1 ms mean about 15% of gaps run ~30 ms and almost none past
	-- 50 ms, so a 20 ms mark would cut a healthy war to the floor.
	check(g.LagMs(true) == 50, "governor: a dedicated server's batched tick gaps (~30 ms) are not slow either")
	local savedCV = PB.CV
	PB.CV = { MaxUnits = { GetInt = function() return 4 end }, MaxNPCs = { GetInt = function() return 12 end },
		SquadSize = { GetInt = function() return 3 end }, SpawnInterval = { GetFloat = function() return 20 end } }
	g.Scale = 0.25
	check(g.MaxUnits() == 1 and g.MaxNPCs() == 3 and g.SpawnInterval() == 80, "governor: caps at the floor keep one vehicle and one squad, buy 4x slower")
	g.Scale = 1
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 12 and g.SpawnInterval() == 20, "governor: healthy, the configured caps")
	PB.CV.MaxUnits = { GetInt = function() return 0 end }
	check(g.MaxUnits() == 0, "governor: pb_max_units 0 means no vehicles (the floor of 1 is for scaled caps only)")
	-- Map size (PB.MapScale, PB.MapVehicles; measured once navigation is ready): the caps follow it, pb_map_scale 0
	-- turns that off, and the lag scale still applies on top.
	local auto = true
	PB.CV.MaxUnits, PB.CV.MapScale = { GetInt = function() return 4 end }, { GetBool = function() return auto end }
	PB.CV.SquadsPerBase = { GetInt = function() return 2 end }
	local savedScale, savedVeh = PB.MapScale, PB.MapVehicles
	PB.MapScale, PB.MapVehicles = 3, true
	-- pb_max_units is the most vehicles there will ever be: a big map's size shows in its soldiers,
	-- squads and zones, never in more vehicles than were set.
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 36 and g.SquadsPerBase() == 6, "governor: a big map fields a big war in infantry, vehicles as set (" .. g.MaxUnits() .. ")")
	PB.CV.MaxUnits = { GetInt = function() return 2 end }
	check(g.MaxUnits() == 2, "governor: a cap of 2 on a big map is 2")
	PB.CV.MaxUnits = { GetInt = function() return 10 end }
	check(g.MaxUnits() == 10, "governor: a high cap is used as set")
	PB.CV.MaxUnits = { GetInt = function() return 4 end }
	g.Scale = 0.5
	check(g.MaxUnits() == 2, "governor: a lagging server still shrinks a big map's war")
	g.Scale = 1
	PB.MapScale = 0.25
	check(g.MaxUnits() == 2 and g.SquadsPerBase() == 1 and g.MaxNPCs() == 3, "governor: a small map fields a small war: one vehicle a side, one squad a base")
	PB.MapVehicles = false
	check(g.MaxUnits() == 0 and g.SquadsPerBase() == 1, "governor: a map too small to drive on fields infantry only")
	auto = false
	check(g.MaxUnits() == 4 and g.SquadsPerBase() == 2 and g.MaxNPCs() == 12, "governor: pb_map_scale 0 uses the caps exactly as set")
	-- An event battle (PB.Battle, pb_war_start battle): both armies in mass, fielded quickly. pb_battle_mass times the
	-- vehicles, soldiers and squads, the gap between vehicle spawns divided by it; the lag scale still applies.
	PB.CV.BattleMass = { GetFloat = function() return 3 end }
	PB.CV.SpawnInterval = { GetFloat = function() return 20 end }
	check(g.Mass() == 1 and math.abs(g.SpawnInterval() - 20) < 1e-6, "battle: an ordinary war is not massed")
	PB.Battle = true
	check(g.Mass() == 3 and g.MaxUnits() == 4 and g.MaxNPCs() == 36 and g.SquadsPerBase() == 6 and math.abs(g.SpawnInterval() - 20 / 3) < 1e-6,
		"battle: three times the soldiers and squads, the vehicles as set, fielded three times as fast (" .. g.MaxUnits() .. ")")
	auto, PB.MapScale, PB.MapVehicles = true, 3, true
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 36 and g.SquadsPerBase() == 6, "battle: never more than the biggest map already fields (" .. g.MaxNPCs() .. ")")
	PB.MapScale = 0.5
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 18, "battle: a small map's battle is its size times the mass, vehicles never over the cap (" .. g.MaxUnits() .. ", " .. g.MaxNPCs() .. ")")
	PB.MapScale = 3
	g.Scale = 0.5
	check(g.MaxUnits() == 2, "battle: a lagging server still shrinks a battle")
	g.Scale = 1
	PB.MapVehicles = false
	check(g.MaxUnits() == 0, "battle: a map too small to drive on stays infantry only")
	PB.Battle, auto = nil, false
	PB.MapScale, PB.MapVehicles = savedScale, savedVeh
	PB.CV = savedCV
	-- The scheduler's per-tick budget follows the scale (sv_scheduler.lua RunTick computes it before anything runs).
	local savedBudget, savedEnabled = PB.CV.BudgetMs, PB.CV.Enabled
	PB.CV.BudgetMs, PB.CV.Enabled = { GetFloat = function() return 2 end }, { GetBool = function() return false end }
	g.Scale = 0.5
	hook.Run("Tick")
	check(math.abs(PB.Sched.Budget() - 0.001) < 1e-9, "governor: half scale halves PB's per-tick budget (2 -> 1 ms)")
	g.Scale = 0.01
	hook.Run("Tick")
	check(math.abs(PB.Sched.Budget() - 0.00025) < 1e-9, "governor: PB's budget never drops below 0.25 ms")
	g.Scale = 1
	PB.CV.BudgetMs, PB.CV.Enabled = savedBudget, savedEnabled
	-- Window focus: only the listen-server host's tabbed-out window excuses slow ticks (their frames carry the server's
	-- ticks). A remote player's client setting must not switch a lag signal off, and dedicated-server clients send none.
	local function Ply(host, focus) return { IsListenServerHost = function() return host end, GetInfoNum = function() return focus end } end
	check(g.HostUnfocused({ Ply(false, 0), Ply(false, 0) }) == false, "governor: a remote player claiming an unfocused window changes nothing")
	check(g.HostUnfocused({ Ply(false, 1), Ply(true, 0) }) == true and g.HostUnfocused({ Ply(true, 1) }) == false, "governor: the listen host's focus is the one that counts")
	local h = io.open(root .. "lua/pb/cl_hud.lua", "rb") local s = h:read("*a") h:close()
	check(s:find("if not game.IsDedicated() then", 1, true) ~= nil, "governor: clients of a dedicated server report no window focus")
end
