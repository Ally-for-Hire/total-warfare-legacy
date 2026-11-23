-- Owner: vehicles get stuck staring at walls, wheeled ones above all (some cannot reverse). Three holes:
-- 1. Stuck time reset on any single sample above 2 km/h or 8 deg/s, so a vehicle grinding its nose on a wall (the
--    physics jitters it back and forth) never reached the 2.5 s of a stuck event: now it is net progress over the
--    window (40 u of travel or 20 degrees of turn) that resets it.
-- 2. Turning to fight or angling in a hold sets WantsMove false (not a stall), but a vehicle that cannot turn on the
--    spot turns with the throttle on: pressed into a wall, it pushed there for ever. Throttle without progress is a stall.
-- 3. A vehicle marked NoReverse arced forward into the wall on every rung. It retries reverse on every second rung
--    (the mark can be wrong: a wedged tail looks the same), and against a wall it gets a short roll back.
return function(check)
	local units, meta = PB.Units, PB.Units.Meta
	local KMH = 0.09144
	local function U(fields)
		local phys = { IsValid = function() return true end, GetAngleVelocity = function(p) return Vector(0, 0, p.Z or 0) end,
			GetMass = function() return 1000 end, Wake = function() end }
		phys.ApplyForceCenter = function(_, f) phys.Pushed = f end
		local bp = { GetPhysicsObject = function() return phys end, WaterLevel = function() return 0 end,
			GetForward = function() return Vector(1, 0, 0) end, GetUp = function() return Vector(0, 0, 1) end, GetPos = function() return Vector(0, 0, 0) end }
		local u = setmetatable({ Baseplate = bp, Phys = phys, Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), WantsMove = true, RecoverUntil = 0,
			StuckTime = 0, StuckCount = 0, StuckTotal = 0, YieldTotal = 0, Amphibious = true, LastYaw = 0, Unsticks = 0 }, { __index = meta })
		u.Unstick = function(self) self.Unsticks = self.Unsticks + 1 end
		for k, v in pairs(fields or {}) do u[k] = v end
		return u
	end
	local function Run(u, seconds, step)
		local now = 0
		for i = 1, seconds / 0.5 do now = i * 0.5 step(u, i) u:SlowStuck(now) end
	end

	-- 1. Nose on the wall, jittering: every other sample shows 3 km/h and the plate rocks 8 u.
	local a = U()
	Run(a, 6, function(u, i) local on = i % 2 == 1 u.Vel = Vector(on and 3 / KMH or 0, 0, 0) u.Pos = Vector(on and 8 or 0, 0, 0) end)
	check(a.Unsticks >= 1, "wall stare: a vehicle jittering against a wall is stuck (" .. a.Unsticks .. " events in 6 s)")
	-- A real stop-go crawl (25 u per moving sample) and a slow turn on the spot are progress.
	local b = U()
	Run(b, 10, function(u, i) local on = i % 2 == 1 u.Vel = Vector(on and 4 / KMH or 0, 0, 0) if on then u.Pos = u.Pos + Vector(25, 0, 0) end end)
	check(b.Unsticks == 0, "wall stare: a stop-go crawl is progress, not a stall")
	local c = U()
	Run(c, 10, function(u, i) u.Phys.Z = 15 u.LastYaw = i * 7.5 end)
	check(c.Unsticks == 0, "wall stare: turning on the spot is progress")
	local c2 = U()
	Run(c2, 6, function(u, i) u.Phys.Z = 12 u.LastYaw = (i % 2) * 6 end)
	check(c2.Unsticks >= 1, "wall stare: a yaw that only rocks a few degrees is no turn")

	-- 2. Turning to fight with the throttle on (no neutral steer), pressed into a wall: a stall although WantsMove is off.
	local d = U({ WantsMove = false, CmdThr = 1 })
	Run(d, 6, function() end)
	check(d.Unsticks >= 1, "wall stare: throttle pressed without progress is a stall even when stopped on purpose")
	local e = U({ WantsMove = false, CmdThr = 0 })
	Run(e, 6, function() end)
	check(e.Unsticks == 0, "wall stare: a vehicle parked on purpose with no throttle is not stuck")

	-- 3. The ladder for a vehicle marked NoReverse.
	local savedMark, savedList, savedVNav, savedChoke, savedKey, savedCtx = PB.Nav.MarkBad, units.List, PB.VNav, units.Choke, units.ChokeKey, units.ChokeCtx
	PB.Nav.MarkBad, units.List, PB.VNav = function() end, {}, nil
	units.Choke, units.ChokeKey, units.ChokeCtx = { Report = function() end }, function() return 1 end, function() return "c" end
	units.StallWhy, units.StallLogs, units.StallLogT0 = units.StallWhy or {}, 1000, 0
	local function L(fields)
		local u = U(fields)
		u.Unstick = nil
		u.Classify = function(self) self.Why = self.ForceWhy or "blocked_world" end
		u.ReportRoute, u.ReportSpot, u.Unobserved, u.Nudge = function() end, function() end, function() return false end, function() end
		u.RouteTried, u.DriveNoted, u.HaltUntil, u.YieldUntil, u.Id, u.Footprint = {}, true, 0, 0, 7, 150
		return u
	end
	local f = L({ NoReverse = true })
	local back = {}
	for n = 1, 4 do f:Unstick(n * 10) back[n] = f.RecoverBack end
	check(back[1] == false and back[2] == true and back[4] == true, "wall stare: a NoReverse vehicle still tries reverse on every second rung")
	check(f.Phys.Pushed ~= nil and f.Phys.Pushed.x < 0, "wall stare: a NoReverse vehicle against a wall gets a roll back")
	local g = L({})
	g:Unstick(10)
	check(g.RecoverBack == true and g.Phys.Pushed == nil, "wall stare: a vehicle that reverses backs off on its own")
	local h = L({ NoReverse = true, ForceWhy = "blocked_unit" })
	for n = 1, 3 do h:Unstick(n * 10) end
	check(h.Phys.Pushed == nil, "wall stare: no roll back into a unit (only against the world)")
	-- A stall is evidence the hull wedged in that cell whatever Classify named it: a vehicle hung on a lip or its belly
	-- reads "moving" (throttle, a crawl, no wall in the probe) and still teaches the choke map. A unit or water is no wedge.
	local marks = {}
	units.Choke = { Report = function(_, _, _, outcome) marks[#marks + 1] = outcome end }
	for _, why in ipairs({ "moving", "stuck_driving", "blocked_world" }) do
		marks = {}
		L({ ForceWhy = why }):Unstick(10)
		check(#marks == 1 and marks[1] == 0, "wall stare: a " .. why .. " stall marks its cell as a wedge for this width")
	end
	marks = {}
	L({ ForceWhy = "blocked_unit" }):Unstick(10)
	L({}):Unstick(10, "water")
	check(#marks == 0, "wall stare: a stall against a unit or in water marks no wedge")
	PB.Nav.MarkBad, units.List, PB.VNav = savedMark, savedList, savedVNav
	units.Choke, units.ChokeKey, units.ChokeCtx = savedChoke, savedKey, savedCtx
end
