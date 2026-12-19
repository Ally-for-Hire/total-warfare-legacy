-- Liveness watchdog (Unit:NoProgress): a vehicle driving its route is never "stuck", even when the route first leads
-- away from the goal (out of a walled spawn, round a block); a wedged one still times out, and a repath is no progress.
return function(check, root)
	local meta = TW.Units.Meta
	local function P(x, y) return Vector(x, y, 0) end
	local path = { P(0, -2000), P(2000, -2000), P(4000, -2000), P(6000, -2000), P(8000, 0) }
	local u = setmetatable({ WantsMove = true, Order = { Pos = P(0, 3000) }, Pos = P(0, 0), Path = path, PathIdx = 1 }, { __index = meta })
	local now, stuck = 0, false
	-- 100 s driving away from the goal along the route: a waypoint every 20 s, never closer in a straight line.
	for t = 1, 100 do
		now = t
		u.Pos = P(t * 80, -2000)
		u.PathIdx = math.min(#path, 1 + math.floor(t / 20))
		stuck = stuck or u:NoProgress(now)
	end
	check(not stuck, "stuck watchdog: a vehicle following a route that leads away from its goal is not stuck")

	-- Straight at its goal on a one-waypoint route, slowly (100 u/s, up a hill), checked every slow step (0.5 s): each step
	-- is only 50 u closer than the last, but it is 300 u closer than at its last progress every 3 s. Not stuck.
	local c = setmetatable({ WantsMove = true, Order = { Pos = P(0, 9000) }, Pos = P(0, 0), Path = { P(0, 9000) }, PathIdx = 1 }, { __index = meta })
	local slow = false
	for k = 1, 160 do
		c.Pos = P(0, k * 50)
		slow = slow or c:NoProgress(k * 0.5)
	end
	check(not slow and c.EverMoved, "stuck watchdog: a slow vehicle driving straight at its goal is not stuck")

	-- A detour on a one-waypoint route: 3000 u away from the goal at 300 u/s, then back toward it at 70 u/s (crawling, 5 km/h).
	-- Farther than its best for ~70 s but driving all the time: not stuck.
	local d = setmetatable({ WantsMove = true, Order = { Pos = P(0, 2000) }, Pos = P(0, 0), Path = { P(0, 2000) }, PathIdx = 1 }, { __index = meta })
	local det = false
	for k = 1, 240 do
		local t = k * 0.5
		d.Pos = t <= 10 and P(0, -300 * t) or P(0, -3000 + 70 * (t - 10))
		det = det or d:NoProgress(t)
	end
	check(not det, "stuck watchdog: a vehicle driving a detour and back toward its goal is not stuck")

	-- Wandering: circling 1000 u wide, never closer to the goal, no waypoint reached. Moving, but going nowhere: times out.
	local w2 = setmetatable({ WantsMove = true, Order = { Pos = P(0, 9000) }, Pos = P(0, 0), Path = { P(0, 9000) }, PathIdx = 1 }, { __index = meta })
	at = nil
	for k = 1, 600 do
		local t = k * 0.5
		w2.Pos = P(500 * math.sin(t * 0.2), -500 + 500 * math.cos(t * 0.2))
		if not at and w2:NoProgress(t) then at = t end
	end
	check(at ~= nil and at <= 190, "stuck watchdog: a vehicle circling without getting closer still times out (at " .. tostring(at) .. " s)")

	-- Trapped in a pit (ws82 fuel: Ur Inal, 10 minutes in a bowl 1000 u wide): every reach tool brings a new route whose
	-- waypoints it reaches inside the pit, and orders that flip capture/defend reset its best distance. It never leaves
	-- 1200 u of one spot while its goal is 9000 u off: it times out all the same.
	local pit = setmetatable({ WantsMove = true, Order = { Pos = P(0, 9000) }, Pos = P(0, 0), Path = { P(0, 0) }, PathIdx = 1, EverMoved = true }, { __index = meta })
	local pitAt
	for k = 1, 1200 do
		local t = k * 0.5
		pit.Pos = P(500 * math.sin(t * 0.3), 500 * math.cos(t * 0.3))
		if k % 30 == 0 then pit.Path, pit.PathIdx = { P(0, 0), P(300, 300), P(-300, 300), P(0, 9000) }, 1 end
		if k % 6 == 0 and pit.PathIdx < 3 then pit.PathIdx = pit.PathIdx + 1 end
		if k % 120 == 0 then pit.GoalBest = nil end
		if not pitAt and pit:NoProgress(t) then pitAt = t end
	end
	check(pitAt ~= nil and pitAt <= 260 and pit.NoProgWhy == "trap", "stuck watchdog: a vehicle trapped in a pit with fresh routes and orders times out (at " .. tostring(pitAt) .. " s)")
	-- Holding at its zone is parked on purpose, however long: never trapped.
	local hold = setmetatable({ WantsMove = false, Order = { Pos = P(0, 9000) }, Pos = P(0, 0), Path = { P(0, 0) }, PathIdx = 1, EverMoved = true }, { __index = meta })
	local held = false
	for k = 1, 1200 do hold.Pos = P(200 * math.sin(k * 0.1), 0) held = held or hold:NoProgress(k * 0.5) end
	check(not held, "stuck watchdog: a vehicle holding still for 10 minutes is not trapped")

	-- Wedged: same spot, same waypoint; the route is replaced every 10 s (repaths) and that is not progress.
	local w = setmetatable({ WantsMove = true, Order = { Pos = P(0, 3000) }, Pos = P(0, 0), Path = path, PathIdx = 2 }, { __index = meta })
	local at
	for t = 1, 120 do
		if t % 10 == 0 then w.Path, w.PathIdx = { P(0, -2000), P(2000, -2000) }, 1 end
		if not at and w:NoProgress(t) then at = t end
	end
	check(at ~= nil and at <= 35, "stuck watchdog: a vehicle that never moves still times out despite repaths (at " .. tostring(at) .. " s)")

	-- Wedged after driving once: every new route starts at its feet, so it "reaches" waypoint 1 seconds after each repath
	-- (a failed reach tool repaths every 18-55 s) while it rocks in place within 150 u. Reaching that waypoint is no progress.
	local r = setmetatable({ WantsMove = true, Order = { Pos = P(0, 3000) }, Pos = P(0, 0), Path = path, PathIdx = 1, EverMoved = true }, { __index = meta })
	at = nil
	for t = 1, 200 do
		local k = t % 25
		if k == 0 then r.Path, r.PathIdx = { P(0, 0), P(0, 2000) }, 1 elseif k == 3 then r.PathIdx = 2 end
		r.Pos = P(150 * math.sin(t * 0.3), 0)
		if not at and r:NoProgress(t) then at = t end
	end
	check(at ~= nil and at <= 70, "stuck watchdog: a wedged vehicle reaching each new route's first waypoint still times out (at " .. tostring(at) .. " s)")

	-- Recycled for no progress: a type that drove and then wedged twice on this map is not bought here again (TW.Units.Struck).
	local v = TW.Units
	local entry = { Name = "wedger", ID = "wedger" }
	local function Wedge(moved)
		local x = setmetatable({ Id = 9, Entry = entry, EverMoved = moved, StuckTotal = 5, Why = "stuck_driving" }, { __index = meta })
		x.NoProgress = function() return true end
		x.Rescue = function() return false end
		x.ReportRoute, x.ReportSpot, x.Recycle = function() end, function() end, function() end
		return x:SlowWatchdog(100)
	end
	check(Wedge(true) == true and not v.Struck(entry), "stuck watchdog: one wedge is bad luck, the type is still bought")
	Wedge(true)
	check(v.Struck(entry), "stuck watchdog: a type wedged twice on this map is not bought again")
	check(not v.Struck({ Name = "fine" }) and v.Struck({ NeverMoved = 2 }), "stuck watchdog: never moved twice is struck too")

	-- nodrive names its cause in the stall log: ACF refuses to start an engine it has disabled (legality), and says why.
	local gb = {}
	local eng = { Active = false, Disabled = { Reason = "Bad parent chain" } }
	local function DU(t) return setmetatable({ T = t }, { __index = meta }) end
	check(DU({ Gearbox = gb, Wheels = { 1 }, Engines = { [eng] = true } }):DriveWhy() == "engines disabled: Bad parent chain", "nodrive: a disabled engine and ACF's reason")
	eng.Disabled = nil
	check(DU({ Gearbox = gb, Wheels = { 1 }, Engines = { [eng] = true } }):DriveWhy() == "engines off; fuel tanks 0, fuel 0, on 0, linked 0", "nodrive: an engine that is off")
	local tank = { GetClass = function() return "acf_fueltank" end, Amount = 0, Active = true }
	local fu = DU({ Gearbox = gb, Wheels = { 1 }, Engines = { [eng] = true } }) fu.Ents = { tank }
	check(fu:DriveWhy() == "engines off; fuel tanks 1, fuel 0, on 1, linked 0", "nodrive: an engine that is off reports its fuel (ACF stops an engine with no usable tank)")
	-- ACF burns only from tanks linked to the engine (sharing its parent): the line counts the usable ones.
	eng.FuelTanks = { [tank] = true } tank.Amount = 5
	check(fu:DriveWhy() == "engines off; fuel tanks 1, fuel 5, on 1, linked 1", "nodrive: usable tanks linked to the engine (" .. fu:DriveWhy() .. ")")
	-- ACF keeps parts shot to zero health in place, destroyed: a destroyed tank feeds nothing (a mobility kill).
	tank.ACF = { Health = 0 }
	check(fu:DriveWhy() == "engines off; fuel tanks 1, fuel 5, on 1, linked 0, destroyed 1", "nodrive: a shot-up tank is named (" .. fu:DriveWhy() .. ")")
	eng.FuelTanks, tank.Amount, tank.ACF = nil, 0, nil
	check(DU({ Wheels = { 1 }, Engines = {} }):DriveWhy() == "no gearbox link", "nodrive: no gearbox link")
	check(DU({ Gearbox = gb, Engines = {} }):DriveWhy() == "no wheels", "nodrive: no wheels")
	-- ACF lists links its clocks broke (stretched or bent too far) on the source for 60 s: the line names them.
	local wheel = { GetClass = function() return "prop_physics" end }
	local box = { GetClass = function() return "acf_gearbox" end, ACF_BrokenLinks = { [wheel] = { Reason = "Excessive distance", Stamp = CurTime() - 4 } } }
	local bw = DU({ Gearbox = gb, Engines = {} }) bw.Ents = { box }
	check(bw:DriveWhy() == "no wheels; broken links: acf_gearbox->prop_physics Excessive distance 4 s ago", "nodrive: links ACF broke are named (" .. bw:DriveWhy() .. ")")

	-- Engines merely off (fuel fine, not disabled): the unit switches them on again, at most every 2 s.
	local on = 0
	local ru = DU({ Gearbox = gb, Wheels = { 1 }, Engines = { [eng] = true } })
	ru.Why, ru.SetEngines = "nodrive", function(_, b) if b then on = on + 1 end end
	ru:RestartEngines(10) ru:RestartEngines(11) ru:RestartEngines(12.5)
	check(on == 2, "nodrive: engines that are merely off are switched on again, every 2 s at most (" .. on .. ")")
	eng.Disabled = { Reason = "x" } ru:RestartEngines(30)
	eng.Disabled = nil
	check(on == 2, "nodrive: never for an engine ACF disabled")
	-- An engine with no usable linked tank is re-registered with ACF's fuel groups first (it pairs with tanks on its parent).
	local savedACF, joined = ACF, nil
	ACF = { Mobility = { Fuel = { Join = function(x) joined = x end } } }
	ru:RestartEngines(40)
	ACF = savedACF
	check(joined == eng and on == 3, "nodrive: an engine without a usable linked tank re-joins ACF's fuel group, then starts")
	-- Futile restarts are skipped: still no usable linked tank where ACF requires fuel, or a destroyed engine.
	ACF = { RequireFuel = true, Mobility = { Fuel = { Join = function() end } } }
	ru:RestartEngines(50)
	ACF = savedACF
	eng.ACF = { Health = 0 }
	ru:RestartEngines(60)
	check(on == 3, "nodrive: no restart for a starved engine or a destroyed one (" .. on .. ")")
	check(ru:DriveWhy() == "engines destroyed", "nodrive: a destroyed engine is named (" .. ru:DriveWhy() .. ")")
	eng.ACF = nil

	-- Flip clock: a vehicle righted by a nudge that rolls straight back over (a slope it cannot hold) keeps counting; the
	-- clock clears only after 8 s upright, so it is given up after 16 s flipped in all, not 16 s per roll (live: 74 s).
	local up, died = -0.6, nil
	local fv = setmetatable({ FlipTime = 0, Baseplate = { GetUp = function() return { z = up } end } }, { __index = meta })
	local seen, lifts = false, 0
	fv.Unobserved, fv.Right, fv.Die = function() return not seen end, function() lifts = lifts + 1 return false end, function(_, w) died = w end
	local function run(t0, t1, z) up = z for i = t0 * 2, t1 * 2 - 1 do if not died then fv:FlipStep(i / 2) end end end
	run(0, 10, -0.6) run(10, 14, 1) run(14, 21, -0.6)
	check(died == "flipped", "flip: rolling back over after a short righting keeps the clock (" .. tostring(died) .. ", " .. fv.FlipTime .. ")")
	died, fv.FlipTime, fv.FlipUnseen = nil, 0, 0
	run(0, 10, -0.6) run(10, 19, 1) run(19, 29, -0.6)
	check(died == nil, "flip: 8 s upright starts a new clock (" .. fv.FlipTime .. ")")
	-- Watched (STATE 243): live ws55 (--inject flip), 9 of 10 lifts were skipped as seen by a player yet spent the lift
	-- budget, and the 16 s clock ran on, so a vehicle flipped in view died before any unseen moment to right it.
	died, fv.FlipTime, fv.FlipUnseen, fv.Nudges, fv.NextNudge, seen, lifts = nil, 0, 0, 0, nil, true, 0
	run(100, 140, -0.6)
	check(died == nil and lifts == 0, "flip: watched, no lift and no give-up at 40 s (" .. tostring(died) .. ")")
	seen = false
	run(140, 152, -0.6)
	check(lifts >= 2, "flip: unseen again, the lifts it did not spend come (" .. lifts .. ")")
	died, fv.FlipTime, fv.FlipUnseen, fv.Nudges, fv.NextNudge, seen = nil, 0, 0, 0, nil, true
	run(200, 262, -0.6)
	check(died == "flipped", "flip: watched flipped for over a minute is given up (" .. tostring(died) .. ")")
	-- Hopeless: once every route tool has failed here and the random retries keep failing at a low chance, the unit gives
	-- up (rescued or recycled) instead of wiggling until the 240 s trap rule.
	local hp = setmetatable({ WantsMove = true, Order = { Pos = P(0, 9000) }, Pos = P(0, 0), Path = { P(0, 9000) }, PathIdx = 1 }, { __index = meta })
	hp:Despair({ Random = true, Chance = 0.05 }) hp:Despair({ Random = false, Chance = 0.05 })
	check((hp.Hopeless or 0) == 0, "hopeless: a tool not yet tried resets the count")
	for _ = 1, meta.HOPE_TRIES - 1 do hp:Despair({ Random = true, Chance = 0.05 }) end
	check(not hp:NoProgress(1), "hopeless: a few low-chance failures are not enough")
	hp:Despair({ Random = true, Chance = 0.06 })
	check(hp:NoProgress(2) == true and hp.NoProgWhy == "hopeless", "hopeless: repeated low-chance random failures give the unit up")
	hp:Despair({ Random = true, Chance = 0.5 })
	check(hp.Hopeless == 0, "hopeless: a retry with a real chance starts over")
	-- Righting: a one-impulse flank lift cannot roll a hull off its roof; unseen, the whole contraption is turned back
	-- onto its wheels instead.
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/tw/sv_unit.lua"):find("self:Right(now)", 1, true) and Src("lua/tw/sv_unit_rescue.lua"):find("function Unit:Right", 1, true)
		and Src("lua/tw/sv_unit_rescue.lua"):find("LocalToWorld(", 1, true), "flip: an unseen flipped vehicle is turned back onto its wheels whole")
	check(not Src("lua/tw/sv_unit_stall.lua"):find("Nudge(upright)", 1, true), "flip: the flank lift that never righted anything is gone")

	-- stuck_driving (drivetrain fine, nothing ahead, not moving) logs the drive state: gear, engine rpm and throttle,
	-- gearbox brakes, and wheels the controller latched (welded to the plate as a parking lock).
	local w1, w2, w3, w4 = {}, {}, {}, {}
	local sgb = { Gear = 1, LBrake = 0, RBrake = 0 }
	local se = { FlyRPM = 1500, Throttle = 0.8, Active = true }
	local sd = DU({ Gearbox = sgb, Engines = { [se] = true }, Wheels = { [w1] = true, [w2] = true, [w3] = true, [w4] = true },
		ControllerWelds = { [w1] = {}, [w2] = {} } })
	check(sd:DriveState() == "gear 1, rpm 1500, throttle 0.80, brakes 0/0, latched 2/4", "stuck_driving: drive state (" .. sd:DriveState() .. ")")

	-- An overwatch halt (parked on purpose to cover a friend) is no progress: a vehicle stuck in place while bounding
	-- used to refresh its own liveness every halt, so overwatch never lapsed and the watchdog never ran (live: 59 s).
	local ow = setmetatable({ WantsMove = true, Order = { Pos = P(0, 5000) }, Pos = P(0, 0), Path = path, PathIdx = 1 }, { __index = meta })
	ow:NoProgress(0)
	for t = 1, 20 do ow.Overwatch, ow.WantsMove = t % 18 < 9, t % 18 >= 9 ow:NoProgress(t) end
	check(ow.ProgT == 0, "overwatch: halts to cover do not count as progress for a vehicle that has not moved (" .. tostring(ow.ProgT) .. ")")

	-- A new order for (nearly) the same spot keeps the liveness clocks and the ladder: one re-ordered every ~20 s to the
	-- spot it is wedged short of was never given up on (live: 95 s, ladder back to rung 1 each time).
	local ro = setmetatable({ Order = { Type = "hold", Pos = P(0, 3000) }, Pos = P(0, 0), GoalBest = 2000, GoalBestT = 5, StuckCount = 3,
		LadderLoops = 1, RouteTried = {} }, { __index = meta })
	ro.Repath = function() end
	ro:SetOrder({ Type = "hold", Pos = P(120, 3000), Task = "reserve" })
	check(ro.GoalBest == 2000 and ro.StuckCount == 3 and ro.LadderLoops == 1, "order: the same spot again keeps the watchdog's clocks and the ladder")
	ro:SetOrder({ Type = "capture", Pos = P(4000, 0) })
	check(ro.GoalBest == nil and ro.StuckCount == 0, "order: a new spot starts them afresh")

	-- A wedge steers this vehicle's own next routes away from the blocked heading: the learned cell is map-wide and
	-- centred on the cell, so a repath from inside it kept choosing the way it had just failed. After a stall the route
	-- search sees a flat, heavy circle just ahead of the nose that does not hold the hull itself, and it lapses once the
	-- vehicle has driven clear (Unit:SlowReach).
	do
		local units = TW.Units
		local saved = { AB = TW.ActiveBases, BH = TW.BasesHostile, CA = units.ChokeAvoid, MB = TW.Nav.MarkBad, List = units.List, VN = TW.VNav,
			Choke = units.Choke, Key = units.ChokeKey, Ctx = units.ChokeCtx, Build = units.BuildingAvoid, Scen = units.SceneryAvoid }
		TW.ActiveBases, TW.BasesHostile, units.ChokeAvoid = function() return {} end, function() return false end, function() end
		units.BuildingAvoid, units.SceneryAvoid = function() end, function() end
		TW.Nav.MarkBad, units.List, TW.VNav = function() end, {}, nil
		units.Choke, units.ChokeKey, units.ChokeCtx = { Report = function() end }, function() return 1 end, function() return "c" end
		units.StallWhy, units.StallLogs, units.StallLogT0 = units.StallWhy or {}, 1000, 0
		local phys = { IsValid = function() return true end, GetMass = function() return 1000 end, Wake = function() end, ApplyForceCenter = function() end }
		local plate = { GetPhysicsObject = function() return phys end, WaterLevel = function() return 0 end, GetUp = function() return Vector(0, 0, 1) end,
			GetForward = function() return Vector(1, 0, 0) end }
		local function Away(a, b) return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 end -- squared flat distance
		local wu = setmetatable({ Baseplate = plate, Pos = Vector(100, 50, 0), Vel = Vector(0, 0, 0), Footprint = 300, Diff = {}, Id = 7, Amphibious = true,
			StuckCount = 0, StuckTotal = 0, RouteTried = {}, DriveNoted = true, HaltUntil = 0, YieldUntil = 0, RecoverUntil = 0, WantsMove = true, LastYaw = 0 }, { __index = meta })
		wu.Classify = function(self) self.Why = "blocked_world" end
		wu.ReportRoute, wu.ReportSpot, wu.Unobserved, wu.Nudge = function() end, function() end, function() return false end, function() end
		check(#units.Avoidances(wu) == 0, "wedge memory: a vehicle that has not stalled routes with no wedge circle")
		wu:Unstick(10)
		local circles = units.Avoidances(wu)
		local c = circles[1]
		check(#circles == 1 and c[4] == true and c[3] >= 20, "wedge memory: one flat, heavy circle after a stall (" .. #circles .. ")")
		if c then
			local ahead = c[1].x - wu.Pos.x
			check(ahead > 0 and math.abs(c[1].y - wu.Pos.y) < 1 and Away(c[1], wu.Pos) > c[2], "wedge memory: the circle lies ahead of the nose and does not hold the hull")
			check(Away(Vector(wu.Pos.x + 400, wu.Pos.y, 0), c[1]) > c[2] and Away(Vector(wu.Pos.x, wu.Pos.y + 200, 0), c[1]) > c[2],
				"wedge memory: the way past it stays open")
		end
		wu:Unstick(20)
		wu.RecoverUntil = 0
		check(#units.Avoidances(wu) == 2, "wedge memory: each stall adds its own circle (" .. #units.Avoidances(wu) .. ")")
		local blocked = setmetatable({ Baseplate = plate, Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Footprint = 300, Diff = {}, Id = 8, Amphibious = true,
			StuckCount = 0, StuckTotal = 0, RouteTried = {}, DriveNoted = true, HaltUntil = 0, YieldUntil = 0, RecoverUntil = 0, LastYaw = 0 }, { __index = meta })
		blocked.Classify = function(self) self.Why = "blocked_unit" end
		blocked.ReportRoute, blocked.ReportSpot, blocked.Unobserved, blocked.Nudge = wu.ReportRoute, wu.ReportSpot, wu.Unobserved, wu.Nudge
		blocked:Unstick(10)
		check(#units.Avoidances(blocked) == 0, "wedge memory: a stall against another unit is no wedge in the ground")
		-- Driven clear (700 u from where the ladder began): forgotten.
		wu.Pos = Vector(1200, 50, 0)
		wu.Reach, wu.SpawnEscape = nil, function() end
		wu:SlowReach(30)
		check(#units.Avoidances(wu) == 0, "wedge memory: forgotten once the vehicle has driven clear")
		TW.ActiveBases, TW.BasesHostile, units.ChokeAvoid = saved.AB, saved.BH, saved.CA
		TW.Nav.MarkBad, units.List, TW.VNav = saved.MB, saved.List, saved.VN
		units.Choke, units.ChokeKey, units.ChokeCtx, units.BuildingAvoid, units.SceneryAvoid = saved.Choke, saved.Key, saved.Ctx, saved.Build, saved.Scen
	end
end
