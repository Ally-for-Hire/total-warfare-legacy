-- Orders and pathing: Unit methods (Units.Meta, sv_unit.lua) that turn an order into a route: route choice (the
-- "reach" tools and Units.Route priors), path requests through TW.Route, progress and stall reporting. Loaded right after
-- sv_unit.lua.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_min, math_max, math_sqrt = math.min, math.max, math.sqrt
local util_TraceHull = util.TraceHull
local Units = TW.Units
local Unit = Units.Meta
local ROUTE_PRIOR, MODE_INDEX = { std = 0.6, wide = 0.5, alt = 0.35 }, { std = 1, wide = 2, alt = 3 }
local REACH_SPEED, REACH_GAIN, REACH_STALL = 250, 200, 12

--- Order = { Type = "capture"|"defend"|"attack"|"retreat"|"hold", Zone = ent|nil, Pos = Vector }
--- A goal a vehicle was recycled short of (the watchdog) is ground the next vehicle would wedge on too: stuck weight
--- there (TW.Field), which every route and every objective's travel cost already pay for.
local GIVEUP_W, GIVEUP_R = 6, 800
--- A vehicle that drove to Pos and wedged there for good (the watchdog recycled it): the "trap" field, kept per map.
local TRAP_W, TRAP_R = 1, 300
function Units.Trapped(pos) TW.Field.Deposit("trap", pos.x, pos.y, TRAP_W, TRAP_R, CurTime()) end
function Units.GoalFailed(pos) TW.Field.Deposit("stuck", pos.x, pos.y, GIVEUP_W, GIVEUP_R, CurTime()) end

--- A goal a hull can stand on: dry at P and at SHORE_R u around it, else SHORE_STEP u toward the dry side when that spot
--- is all dry too, else the nearest dry nav node (Units.DryNear), else nil. Water answers are cached per cell (Units.Wet).
local SHORE_R, SHORE_STEP = 200, 250
local RING_X, RING_Y = { 1, -1, 0, 0 }, { 0, 0, 1, -1 }
local function AllDry(x, y, z)
	if Units.Wet(x, y, z) then return false end
	for i = 1, 4 do if Units.Wet(x + RING_X[i] * SHORE_R, y + RING_Y[i] * SHORE_R, z) then return false end end
	return true
end
function Units.ShoreSafe(point)
	if AllDry(point.x, point.y, point.z) then return point end
	if not Units.Wet(point.x, point.y, point.z) then
		local dx, dy = 0, 0
		for i = 1, 4 do
			if not Units.Wet(point.x + RING_X[i] * SHORE_R, point.y + RING_Y[i] * SHORE_R, point.z) then dx, dy = dx + RING_X[i], dy + RING_Y[i] end
		end
		local len = math_sqrt(dx * dx + dy * dy)
		if len > 0 then
			local x, y = point.x + dx / len * SHORE_STEP, point.y + dy / len * SHORE_STEP
			if AllDry(x, y, point.z) then return Vector(x, y, point.z) end
		end
	end
	return Units.DryNear and Units.DryNear(point) or nil
end

local SAME_GOAL2 = 300 * 300 -- a new order this close to the old goal is the same destination to the watchdog and the ladder

-- An order is the same as the one held when its kind, objective, task, depot, relocation and goal (within 16 u) match.
local SAME_ORDER2 = 16 * 16
local function SameOrder(a, b)
	if not (a and b and a.Pos and b.Pos) then return a == nil and b == nil end
	return a.Type == b.Type and a.Zone == b.Zone and a.Task == b.Task and a.Depot == b.Depot and a.Relocated == b.Relocated
		and (a.Goal or a.Pos):DistToSqr(b.Goal or b.Pos) < SAME_ORDER2
end

--- force: repath even an identical order (the debug commands). Hold until change (PLAN.md): an identical order wakes
--- nothing, resets nothing and repaths nothing.
function Unit:SetOrder(order, force)
	-- Pulling back (hurt or dry) ends a crate run (sv_drop.lua): its side sends another, its general takes it back rearmed.
	if order and order.Type == "retreat" then self.Errand = nil end
	local prev = self.Order
	-- A repeat of the held order. Goal is the order's goal as given: the shore move below changes Pos, not Goal.
	if not force and SameOrder(prev, order) then return end
	-- A crew backing out of a bad angle (Unit:DepressionCheck) finishes the move before the next order, but a retreat.
	if not force and prev and prev.BackOff and not self.Arrived and CurTime() < (prev.Until or 0)
		and not (order and order.Type == "retreat") then return end
	-- A move of its own for a shot or out of a bad match (Unit:EngageStep) stands its time, but for a retreat or a back-off.
	if not force and prev and prev.Engage and CurTime() < (prev.Until or 0)
		and not (order and (order.Type == "retreat" or order.BackOff)) then return end
	-- A move of the vehicle's own (break contact, back-off, engage: Relocated) remembers the war's order and ends after its
	-- time (Unit:EngageStep). The general sends an order once, so without this it stayed at that spot for good.
	if order and order.Relocated then
		order.Back = order.Back or prev and (prev.Relocated and prev.Back or not prev.Relocated
			and { Type = prev.Type, Zone = prev.Zone, Pos = prev.Goal or prev.Pos, Task = prev.Task, Depot = prev.Depot }) or nil
		order.Until = order.Until or CurTime() + 30
	end
	-- A goal in water or on the shore is moved inland for a vehicle that cannot swim (Units.ShoreSafe).
	local goalPos = order and order.Pos
	if goalPos then order.Goal = goalPos end
	if goalPos and not self.Amphibious and Units.Wet then order.Pos = Units.ShoreSafe(goalPos) or goalPos end
	-- A goal across water no hull of this size can cross (no bridge, too deep to ford): its own bank nearest the goal.
	local vn = TW.VNav
	if order and order.Pos and not self.Amphibious and vn and vn.NearestReachable and self.Pos then
		order.Pos = vn.NearestReachable(self.Pos, order.Pos, vn.NeedClass(self.HalfW or (self.Footprint or 150) * 0.55) or #vn.RADII) or order.Pos
	end
	local same = prev and order and prev.Pos and order.Pos and prev.Pos:DistToSqr(order.Pos) < SAME_GOAL2
	self.Order = order
	self.Arrived = false
	self.InHold = false
	self.HdI, self.HdYaw, self.HdNext, self.HullDownSpot = nil, nil, 0, nil
	if not same then -- the same spot again (a task or tolerance change) keeps them, or re-orders hide a wedged vehicle
		self.StuckCount, self.Hopeless = 0, 0
		self.LadderLoops = 0
		self.GoalBest, self.GoalBestT = nil, CurTime()
	end
	self.RouteTried = {}
	self.MayShare = true -- the first route on an order may follow a platoon-mate's (Units.RouteMate)
	self.RouteReported = true -- an order replaced mid-route says nothing about that route
	if self.Reach then self.Reach:Abort() end
	self.Reach, self.ReachExclude = nil, {}
	if order and order.Pos then self:BeginReach(CurTime()) end
	self:Repath()
end

--- Starts one attempt at reaching the order's goal with a tool drawn from this vehicle's own record (sv_brain.lua).
function Unit:BeginReach(now)
	local goal = self.Order and self.Order.Pos
	if not (goal and self.Brain and self.Pos) then return end
	local me = self
	-- The way left along the route: a route around a block is progress even while the straight line does not shrink.
	local function Left() return TW.NetCheck.RouteLeft(me.Pos, me.Path, me.PathIdx, goal) end
	-- The right tool depends on where from and where to: coarse cells (4096 u), falling back to the type's overall record.
	local outcome = string.format("reach:%d:%d:%d:%d", math.floor(self.Pos.x / 4096), math.floor(self.Pos.y / 4096), math.floor(goal.x / 4096), math.floor(goal.y / 4096))
	-- What routes to this area did for every vehicle of this size (Units.Route) is where this type's brain starts.
	local priors, ctx = self.ReachPriors or {}, self:RouteContext(goal)
	self.ReachPriors = priors
	for key, tool in pairs(Units.MOVE_TOOLS) do priors[key] = Units.Route:Estimate(ctx, key, tool.Prior) end
	self.Reach = self.Brain:Begin(outcome, { Progress = Left, Done = function() return me.Arrived end, Basis = function() return me.Path end, Gain = REACH_GAIN,
		Stall = REACH_STALL, Expected = Left() / REACH_SPEED + 8 }, now, self.ReachExclude, priors)
	self.RouteKey = self.Reach.Key
end

--- Camp buildings (tw_structure) rise after the lanes are baked, like fort walls: a flat avoid circle for each solid one
--- near From and on its floor (the circles carry no height).
function Units.BuildingAvoid(from, footprint, avoid)
	if not (ents and ents.FindByClass) then return end -- the headless route tests have no entity list
	for _, ent in ipairs(ents.FindByClass("tw_structure")) do
		if IsValid(ent) and ent:IsSolid() then
			local pos = ent:WorldSpaceCenter()
			if math.abs(pos.z - from.z) < 400 and (pos.x - from.x) ^ 2 + (pos.y - from.y) ^ 2 < 6000 * 6000 then
				local r = ent:BoundingRadius() + footprint * 0.6
				avoid[#avoid + 1] = { pos, r * r, 60, true }
			end
		end
	end
end

--- Solid props the map itself places (boats, crates, machinery): the lanes are traced against brushes only and drive
--- through them. A flat circle for each one near From. Listed once; props too small to stop a hull, or so long that they
--- are ground to drive on (SCENERY_MIN, SCENERY_MAX half-extents), are left out.
local SCENERY_MIN, SCENERY_MAX = 40, 400
function Units.SceneryAvoid(from, footprint, avoid)
	if not (ents and ents.FindByClass) then return end
	if not Units.Scenery then
		local list = {}
		for _, ent in ipairs(ents.FindByClass("prop_dynamic")) do
			if IsValid(ent) and ent:CreatedByMap() and ent:IsSolid() then
				local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
				local hx, hy = (maxs.x - mins.x) / 2, (maxs.y - mins.y) / 2
				local long = math.max(hx, hy)
				if long >= SCENERY_MIN and long <= SCENERY_MAX and maxs.z - mins.z >= 24 then list[#list + 1] = { ent:WorldSpaceCenter(), (hx + hy) / 2 } end
			end
		end
		Units.Scenery = list
	end
	for _, prop in ipairs(Units.Scenery) do
		local pos = prop[1]
		if math.abs(pos.z - from.z) < 400 and (pos.x - from.x) ^ 2 + (pos.y - from.y) ^ 2 < 6000 * 6000 then
			local r = prop[2] + footprint * 0.5
			avoid[#avoid + 1] = { pos, r * r, 60, true }
		end
	end
end

local WEDGE_W = 25 -- as heavy as a hostile base's exclusion
local function Avoidances(unit)
	local avoid = {}
	for _, base in ipairs(TW.ActiveBases()) do
		if TW.BasesHostile(base, unit.Base) then
			if not TW.Camp or TW.Camp.Known(base, unit.Base) then -- a hidden camp gives itself away by nothing (sv_camp.lua)
				local r = base:GetExclusion() * 1.1
				avoid[#avoid + 1] = { base:GetPos(), r * r, 25 }
			end
		else
			-- A friendly base's console is solid and the nav graph does not know it: routes past it wedged hulls side-on
			-- against it (live, gm_construct: first stalls of 9 vehicles 104-135 u from their own base). Steer wide.
			local r = 160 + (unit.Footprint or 150) * 0.6
			avoid[#avoid + 1] = { base:GetPos(), r * r, 6, true }
		end
	end
	if unit.Diff.Flank and unit.Order and unit.Order.Type ~= "retreat" then
		-- Flanking: approach enemy-held ground away from where enemy armor was last seen.
		for _, other in ipairs(Units.List) do
			if other.Alive and other.Pos and TW.BasesHostile(other.Base, unit.Base) then
				avoid[#avoid + 1] = { other.Pos, 1800 * 1800, unit.Traits.Flank }
			end
			if #avoid > 24 then break end
		end
	end
	-- Where this vehicle's nose stopped since it last drove clear (Unit:Unstick): flat circles half a hull wide, heavy.
	local wedgeR = (unit.Footprint or 150) * 0.5
	for _, spot in ipairs(unit.Wedges or {}) do avoid[#avoid + 1] = { spot, wedgeR * wedgeR, WEDGE_W, true } end
	Units.ChokeAvoid(unit.Footprint, avoid)
	if TW.Fort and TW.Fort.MineAvoid then TW.Fort.MineAvoid(TW.Fort.Known, unit.Base, avoid, CurTime(), TW.BasesHostile) end
	if TW.Fort and TW.Fort.CoverAvoid and unit.Pos then TW.Fort.CoverAvoid(TW.Fort.Pieces or {}, unit.Pos, unit.Footprint or 150, avoid) end
	if TW.Memory and TW.Memory.HulkAvoid and unit.Pos then TW.Memory.HulkAvoid(unit.Pos, unit.Footprint or 150, avoid) end
	if unit.Pos then
		Units.BuildingAvoid(unit.Pos, unit.Footprint or 150, avoid)
		Units.SceneryAvoid(unit.Pos, unit.Footprint or 150, avoid)
	end
	return avoid
end

Units.Avoidances = Avoidances

--- The route learner's context: hull size class and the goal's 1024 u cell.
function Unit:RouteContext(goal)
	return "r:" .. math.floor((self.Footprint or 150) / 60) .. ":" .. math.floor(goal.x / 1024) .. ":" .. math.floor(goal.y / 1024)
end

--- A platoon-mate whose road U may follow to Goal from Start: same side and objective, its own planned route in hand (not
--- a straight try, a stand-in or one still being solved), at least as wide as U, starting within SHARE_FROM of Start
--- and ending within SHARE_GOAL of Goal. Returns the mate and the index of its waypoint nearest Start.
local SHARE_FROM2, SHARE_GOAL2 = 800 * 800, 1500 * 1500
function Units.RouteMate(unit, start, goal)
	local zone = unit.Order and unit.Order.Zone
	if zone == nil then return nil end
	local footprint = unit.Footprint or 150
	for _, other in ipairs(Units.List) do
		local path = other ~= unit and other.Alive and other.Base == unit.Base and other.Order and other.Order.Zone == zone and other.Path
		if path and #path > 1 and not other.PathPending and not other.PathFallback and other.PathWhy ~= "direct" and other.PathWhy ~= "hulldown"
			and (other.Footprint or 150) >= footprint and other.Pos and other.Pos:DistToSqr(start) < SHARE_FROM2 and path[#path]:DistToSqr(goal) < SHARE_GOAL2 then
			local bestIdx, bestDistSqr = 1, math.huge
			for i = math_max(1, (other.PathIdx or 1) - 1), #path - 1 do
				local distSqr = path[i]:DistToSqr(start)
				if distSqr < bestDistSqr then bestIdx, bestDistSqr = i, distSqr end
			end
			return other, bestIdx
		end
	end
end

--- Whether a hull HalfW wide drives straight from Start to Goal with no map wall between (brushes only, from PROBE_LOW
--- to 46 u over each end: a ledge as high as the hull's floor stops it too).
local Straight = { mask = MASK_SOLID_BRUSHONLY }
function Units.StraightClear(start, goal, halfW)
	Straight.start, Straight.endpos = start + Vector(0, 0, 26), goal + Vector(0, 0, 26)
	Straight.mins, Straight.maxs = Vector(-halfW, -halfW, Units.PROBE_LOW - 26), Vector(halfW, halfW, 20)
	return not util.TraceHull(Straight).Hit
end

--- Route choice: the cost mode is picked per (goal area, vehicle size) by what reached the goal before (TW.Adapt), skipping
--- modes already tried on this order. Wide vehicles ask for corridors at least as wide as their hull.
--- New route to the order's goal; From (a dry way-out spot, Unit:DryFirst) plans from there and keeps it first.
function Unit:Repath(from)
	if not self.Order or not self.Pos then return end
	local goal = self.Order.Pos
	-- A goal in water (an order spot on a shore) becomes the nearest dry nav node for a vehicle that cannot swim (live:
	-- hold orders on gm_construct's lakeshore put tracked SPGs in the water, 24 escapes in 25 min). Holding allows 900 u.
	if not self.Amphibious and Units.Wet(goal.x, goal.y, goal.z) then goal = Units.DryNear(goal) or goal end
	-- On a lift: keep the ride, or drive off by the lift's own exit (sv_lifts.lua) and plan from there.
	local off = TW.Lifts and TW.Lifts.Leaving and TW.Lifts.Leaving(self.Pos, goal)
	if off == "ride" then
		if self.Path and TW.Lifts.RideWp[self.Path[self.PathIdx]] then return end
	elseif off then from = from or off end
	local ctx = self:RouteContext(goal)
	local footprint = self.Footprint or 150
	local opts = {}
	for _, k in ipairs(TW.Nav.Modes) do
		if not self.RouteTried[k] then opts[#opts + 1] = { Key = k, Prior = ROUTE_PRIOR[k] or 0.4 } end
	end
	if #opts == 0 then
		self.RouteTried = {} -- everything failed once: start over, the learned estimates still order them
		for _, k in ipairs(TW.Nav.Modes) do opts[#opts + 1] = { Key = k, Prior = ROUTE_PRIOR[k] or 0.4 } end
	end
	local key = self.Reach and self.Reach.Key or Units.Route:Choose(ctx, opts) or "std"
	self.RouteKey, self.RouteCtx, self.RouteReported, self.RouteStuck = key, ctx, false, false
	self.PathPending = true
	local start = from or self.Pos
	-- Another level: only the vehicle lanes know which ramps fit this hull and which lifts go there. A wall close ahead: only
	-- their fine squares find the way round it (the nav graph's areas are wider than a wall).
	local avoid = Avoidances(self)
	self.Walls = avoid -- the drive's waypoint shortcut must not cut through them (Unit:SlowProbe)
	if TW.VNav and TW.VNav.Ready and TW.CV.VNav:GetBool() then
		local ahead = goal - start
		local reach = math.min(1, 900 / math_max(ahead:Length(), 1))
		if off or math.abs(goal.z - start.z) > 400 or TW.VNav.Crosses and TW.VNav.Crosses(start.x, start.y, start.x + ahead.x * reach, start.y + ahead.y * reach, avoid) then
			key, self.RouteKey = "lane", "lane"
		end
	end
	-- A platoon drives one road: the first route on an order follows a mate's, ending at this vehicle's own slot.
	local share = self.MayShare and not from
	self.MayShare = false
	local mate, at = nil, nil
	if share then mate, at = Units.RouteMate(self, start, goal) end
	if mate then
		TW.Route.Cancel(self)
		local shared, matePath = {}, mate.Path
		for i = at, #matePath - 1 do shared[#shared + 1] = matePath[i] end
		shared[#shared + 1] = goal
		self.PathPending, self.PathWhy, self.Path, self.PathFallback, self.PathIdx = false, "shared", shared, false, 1
		return
	end
	-- A straight drive must stay dry (sampled every 200 u at the ground: a line over a dip passes above its water), unless
	-- the vehicle swims; otherwise it is a normal route.
	if key == "direct" and not self.Amphibious then
		local delta = goal - start
		local steps = math_max(1, math.floor(delta:Length() / 200))
		for i = 1, steps do
			local p = start + delta * (i / steps)
			if Units.Wet(p.x, p.y, p.z) then key = "std" self.RouteKey = "std" break end
		end
	end
	-- ... and clear of the map's walls: a straight line across a town ran a vehicle into the buildings between (live
	-- gm_construct: an IFV on a direct route stalled four times on one wall). Props stay with the avoidance.
	if key == "direct" and (not Units.StraightClear(start, goal, self.HalfW or footprint * 0.55) -- the probe passes over a barrier
		or TW.VNav and TW.VNav.Crosses and TW.VNav.Crosses(start.x, start.y, goal.x, goal.y, avoid)) then key = "std" self.RouteKey = "std" end
	if key == "direct" then -- the attempt drives straight at the goal; avoidance and the drive probe cope with obstacles
		TW.Route.Cancel(self) -- a route still being solved must not replace the straight drive
		self.PathPending, self.PathWhy, self.Path, self.PathFallback, self.PathIdx = false, "direct", from and { from, goal } or { goal }, false, 1
		return
	end
	TW.Route.Request(self, key, start, goal, avoid, function(path, why)
		self.PathPending = false
		if not self.Alive then return end
		self.PathWhy = why
		if from and path then -- a copy: paths can be shared
			local p = { from }
			for i = 1, #path do p[i + 1] = path[i] end
			path = p
		end
		self.Path = path or (from and { from, goal } or { goal }) -- no graph route: drive straight and let avoidance cope
		self.PathFallback = path == nil
		self.PathIdx = 1
	end, { Width = footprint * 1.1, Mode = MODE_INDEX[key] or 1, Seed = self.Id + self.StuckTotal, Water = self.Amphibious, Loss = TW.Field.LossOf(self.Base),
		Need = TW.VNav and TW.VNav.NeedClass and TW.VNav.NeedClass(self.HalfW or footprint * 0.55) })
end

--- Tells TW.Adapt how the current route did (0 = failed, 1 = arrived clean). Once per route.
function Unit:ReportRoute(outcome)
	if self.RouteReported or not self.RouteKey then return end
	self.RouteReported = true
	Units.Route:Report(self.RouteCtx, self.RouteKey, outcome, "unit:" .. self.Id)
end

--- Spawn-spot learning: 1 = this spot's vehicle got away (travelled), 0 = it stalled. Once per unit.
function Unit:ReportSpot(outcome)
	if self.SpotDone or not self.SpawnPos then return end
	self.SpotDone = true
	local vehicles = TW.Vehicles
	if vehicles and vehicles.SpotKey and IsValid(self.Base) then vehicles.Spot:Report(vehicles.SpotCtx(self.Base:GetPos()), vehicles.SpotKey(self.SpawnPos), outcome, "unit:" .. self.Id) end
end

local LegOut = {}
local LegData = { output = LegOut, mask = MASK_SOLID_BRUSHONLY }
local LegFrom, LegTo = Vector(), Vector()
local WALL_REPLAN_S, WALL_HOLD_S, LEG_SLACK = 3, 2, 200
--- The obstacle probe hit the world: does the leg to the waypoint itself go through it? Then sidestepping only turns the
--- vehicle back into the wall once the sidestep ends (owner: it rams the wall for a few seconds). A straight try, the
--- stand-in path after a failed search or the old path while a new one is pending is dropped for a planned route at
--- once (a straight reach attempt fails, so the brain learns it here); a planned leg through a wall is marked bad and
--- planned again. The vehicle brakes for WALL_HOLD_S s or until the route arrives. At most once per WALL_REPLAN_S s.
--- True when it re-planned (the caller skips the sidestep).
function Unit:WallAhead(now)
	local wp = self:Waypoint()
	if not wp or now < (self.WallReplanT or -99) + WALL_REPLAN_S or (TW.Lifts and TW.Lifts.RideWp and TW.Lifts.RideWp[wp]) then return false end
	local dx, dy = wp.x - self.Pos.x, wp.y - self.Pos.y
	local len = math_sqrt(dx * dx + dy * dy)
	if len < LEG_SLACK then return false end
	if not self.LegMins then
		local half = math_min((self.Footprint or 150) * 0.4, 100)
		self.LegMins, self.LegMaxs = Vector(-8, -half, 0), Vector(8, half, 50)
	end
	LegFrom:SetUnpacked(self.Pos.x, self.Pos.y, self.Pos.z + Units.PROBE_LOW)
	LegTo:SetUnpacked(wp.x, wp.y, math_max(wp.z, self.Pos.z) + Units.PROBE_LOW)
	LegData.start, LegData.endpos, LegData.filter, LegData.mins, LegData.maxs = LegFrom, LegTo, self.T.Filter, self.LegMins, self.LegMaxs
	util_TraceHull(LegData)
	if not LegOut.Hit or LegOut.Fraction * len > len - LEG_SLACK or (LegOut.HitNormal and LegOut.HitNormal.z >= 0.7) then return false end
	self.WallReplanT, self.WallHoldUntil = now, now + WALL_HOLD_S
	Units.WallReplans = (Units.WallReplans or 0) + 1
	if self.PathWhy == "direct" or self.PathFallback or self.PathPending then
		self.RouteTried.direct = true
		if self.PathWhy == "direct" then self:ReportRoute(0) end
		local reach = self.Reach
		if reach and reach.Key == "direct" and reach.Finish then
			reach:Finish("stalled", now)
			self.ReachExclude[reach.Key] = true
			self:BeginReach(now)
		end
	else
		TW.Nav.MarkBad(LegOut.HitPos, 4)
	end
	self:Repath()
	return true
end

local SPAWN_ESCAPE_S, SPAWN_ESCAPE_R2 = 45, 1500 * 1500
--- Whether this vehicle got away from its spawn spot: 1500 u away is a good spot; SPAWN_ESCAPE_S s of wanting to move
--- while still inside that radius is a bad one, reported then instead of only when the watchdog recycles it, so the
--- next vehicle from this base is not sent to the same walled-in spot (bigcity: generations stuck in one yard).
function Unit:SpawnEscape(now)
	if self.SpotDone or not self.SpawnPos then return end
	if not self.InWater and self.Pos:DistToSqr(self.SpawnPos) > SPAWN_ESCAPE_R2 then self:ReportSpot(1) return end -- a lake is no way out
	local last = self.EscapeT or now
	self.EscapeT = now
	if self.WantsMove then self.EscapeS = (self.EscapeS or 0) + math_min(now - last, 2) end
	if (self.EscapeS or 0) >= SPAWN_ESCAPE_S then self:ReportSpot(0) end
end

function Unit:Waypoint()
	local path = self.Path
	return path and path[self.PathIdx]
end
