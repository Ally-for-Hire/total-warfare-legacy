-- Vehicle lifts: map platforms (vertical func_door / func_movelinear big enough for a hull) join lane floors that no
-- ramp does (gm_genesis: the only way into the deep caves). A vehicle waits short of the shaft, calls the platform with
-- its button, drives on, presses it again, rides and drives off. Buttons are pressed as a player presses them (a locked
-- button stays locked); nothing is moved or teleported. Which button works which platform is read from the map file.

TW.Lifts = TW.Lifts or {}
local Lifts = TW.Lifts
Lifts.RideWp = Lifts.RideWp or setmetatable({}, { __mode = "k" }) -- waypoint -> { Lift, From, To, Board }

local math_abs, math_min, math_max = math.abs, math.min, math.max
local MIN_SIDE, MIN_TRAVEL = 280, 200 -- a platform a hull stands on, moving further than a step
local DOCK_OUT, DOCK_MIN, DOCK_MAX = 320, 140, 560 -- u outside the platform's edge where a vehicle waits
local AT_LEVEL = 40 -- u: the platform counts as standing at a level
local PRESS_EVERY, GIVE_UP, FAILED_FOR = 6, 90, 180
Lifts.Stats = Lifts.Stats or { Presses = 0, GiveUps = 0, Rides = 0, Log = {} }

--- Keeps the last events at the lifts (for the live probes).
local function Note(what, lift, unit, now)
	local log = Lifts.Stats.Log
	log[#log + 1] = { T = math.floor(now), What = what, Lift = IsValid(lift.Ent) and lift.Ent.GetName and lift.Ent:GetName() or nil,
		Unit = unit and unit.Id, At = unit and { math.floor(unit.Pos.x), math.floor(unit.Pos.y), math.floor(unit.Pos.z) },
		Top = IsValid(lift.Ent) and math.floor(lift.Ent:GetPos().z + lift.TopOff) or nil }
	if #log > 40 then table.remove(log, 1) end
end

-- Which buttons work which movers ---------------------------------------------------------------------

--- From a map's entity text: [button brush model "*N"] = { [mover targetname] = true }, for outputs that move it.
function Lifts.Buttons(text)
	local out = {}
	for block in string.gmatch(text or "", "{(.-)\n}") do
		if string.find(block, '"classname" "func_button"', 1, true) then
			local model = string.match(block, '"model" "(%*%d+)"')
			for value in string.gmatch(block, '"On%a+" "([^"]*)"') do
				local target, input = string.match(value, "^([^,\27]*)[,\27]([^,\27]*)")
				input = input and string.lower(input)
				if model and target ~= "" and (input == "toggle" or input == "open" or input == "close") then
					out[model] = out[model] or {}
					out[model][string.lower(target)] = true
				end
			end
		end
	end
	return out
end

local MAX_ENT_LUMP = 8 * 1024 * 1024
local function U32(s) local a, b, c, d = string.byte(s, 1, 4) return a + b * 256 + c * 65536 + d * 16777216 end
--- The map's entity lump as text (read once per map: never in a frame path).
local function EntityText()
	local f = file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
	if not f then return nil end
	f:Seek(8)
	local ofs, len = f:ReadULong(), f:ReadULong()
	local data
	if ofs and len and len > 0 and len <= MAX_ENT_LUMP then
		f:Seek(ofs)
		data = f:Read(len)
	end
	f:Close()
	if data and string.sub(data, 1, 4) == "LZMA" then -- "LZMA", size, packed size, 5 property bytes, data
		local size = U32(string.sub(data, 5, 8))
		data = size <= MAX_ENT_LUMP and util.Decompress(string.sub(data, 13, 17) .. string.sub(data, 5, 8) .. "\0\0\0\0" .. string.sub(data, 18)) or nil
	end
	return data
end
Lifts.EntityText = EntityText -- sv_ways_ladders.lua reads the ladders from it

-- The platforms ---------------------------------------------------------------------------------------

local function Platform(ent)
	local p1, p2 = ent:GetInternalVariable("m_vecPosition1"), ent:GetInternalVariable("m_vecPosition2")
	if not (isvector(p1) and isvector(p2)) then return nil end
	if math_abs(p1.x - p2.x) > 8 or math_abs(p1.y - p2.y) > 8 or math_abs(p1.z - p2.z) < MIN_TRAVEL then return nil end
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	local halfX, halfY = (maxs.x - mins.x) / 2, (maxs.y - mins.y) / 2
	if halfX * 2 < MIN_SIDE or halfY * 2 < MIN_SIDE then return nil end
	local pos = ent:GetPos()
	return { Ent = ent, X = pos.x + (mins.x + maxs.x) / 2, Y = pos.y + (mins.y + maxs.y) / 2, HalfX = halfX, HalfY = halfY,
		TopOff = maxs.z, Low = math_min(p1.z, p2.z) + maxs.z, High = math_max(p1.z, p2.z) + maxs.z, Buttons = {}, Blocked = {} }
end

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
--- Sides with a solid fitting riding on the platform across their middle (a handrail): no way on or off there.
function Lifts.BlockedSides(lift, all)
	for _, child in ipairs(all) do
		if IsValid(child) and child:GetParent() == lift.Ent and child:IsSolid() and child:GetClass() ~= "func_button" then
			local lo, hi = child:WorldSpaceAABB()
			for i, side in ipairs(SIDES) do
				local alongX = side[1] ~= 0
				local edge = alongX and lift.X + side[1] * lift.HalfX or lift.Y + side[2] * lift.HalfY
				local a0, a1 = alongX and lo.x or lo.y, alongX and hi.x or hi.y
				local b0, b1, mid = alongX and lo.y or lo.x, alongX and hi.y or hi.x, alongX and lift.Y or lift.X
				if a0 < edge + 24 and a1 > edge - 96 and b0 < mid + 96 and b1 > mid - 96 then lift.Blocked[i] = true end
			end
		end
	end
end

--- The map's lifts that have a button, found once.
function Lifts.All()
	if Lifts.List then return Lifts.List end
	local list, byName = {}, {}
	for _, class in ipairs({ "func_door", "func_movelinear" }) do
		for _, ent in ipairs(ents.FindByClass(class)) do
			local lift = Platform(ent)
			local name = lift and string.lower(ent:GetName() or "")
			if lift and name ~= "" then
				Lifts.BlockedSides(lift, ents.GetAll())
				list[#list + 1], byName[name] = lift, lift
			end
		end
	end
	if #list > 0 then
		local wired = Lifts.Buttons(EntityText())
		for _, button in ipairs(ents.FindByClass("func_button")) do
			for name in pairs(wired[button:GetModel() or ""] or {}) do
				local lift = byName[name]
				if lift then lift.Buttons[#lift.Buttons + 1] = button end
			end
		end
		for i = #list, 1, -1 do if #list[i].Buttons == 0 then table.remove(list, i) end end
	end
	Lifts.List = list
	return list
end

local function Forget() Lifts.List, Lifts.Cache = nil, nil end
hook.Add("PostCleanupMap", "TW_Lifts", Forget)
hook.Add("InitPostEntity", "TW_Lifts", Forget)

-- Links into the lanes ----------------------------------------------------------------------------------

local TraceOut = {}
local TraceData = { output = TraceOut, mask = MASK_SOLID }
local TA, TB, Mins, Maxs = Vector(), Vector(), Vector(), Vector()

--- The waiting node on each open side of Lift at height Level: { Node, Cls, Side }.
local function Docks(vn, lift, level)
	local docks = {}
	for i, side in ipairs(SIDES) do
		if not lift.Blocked[i] then
			local half = side[1] ~= 0 and lift.HalfX or lift.HalfY
			local best, bestOff
			for _, shift in ipairs({ 0, -160, 160, -320, 320 }) do
				for out = DOCK_MIN, DOCK_MAX, vn.Step / 2 do
					local x = lift.X + side[1] * (half + out) + math_abs(side[2]) * shift
					local y = lift.Y + side[2] * (half + out) + math_abs(side[1]) * shift
					local node = vn.NodeAt(x, y, level + 32)
					local off = node and math_abs(out - DOCK_OUT) + math_abs(shift)
					if node and math_abs(vn.Z[node] - level) < 80 and (not bestOff or off < bestOff) then best, bestOff = node, off end
				end
			end
			if best then
				local cls = string.byte(vn.Cl, best) or 0
				local room = math_min(lift.HalfX, lift.HalfY)
				while cls > 0 and vn.RADII[cls] >= room do cls = cls - 1 end
				-- Level ground from the node to the platform's edge, clear of walls for that hull.
				local nx, ny = lift.X + side[1] * (half - 16), lift.Y + side[2] * (half - 16)
				local cx, cy = vn.Center(best)
				while cls > 0 do
					TA:SetUnpacked(cx, cy, level + 40)
					TB:SetUnpacked(nx, ny, level + 40)
					Mins:SetUnpacked(-vn.RADII[cls], -vn.RADII[cls], 0)
					Maxs:SetUnpacked(vn.RADII[cls], vn.RADII[cls], 48)
					TraceData.start, TraceData.endpos, TraceData.mins, TraceData.maxs = TA, TB, Mins, Maxs
					TraceData.filter = function(e) return e ~= lift.Ent and e:GetParent() ~= lift.Ent and (e:GetClass() == "prop_dynamic" or string.sub(e:GetClass(), 1, 5) == "func_") end
					util.TraceHull(TraceData)
					if not TraceOut.Hit then break end
					cls = cls - 1
				end
				if cls > 0 then docks[#docks + 1] = { Node = best, Cls = cls, Side = i } end
			end
		end
	end
	return docks
end

--- [lane node] = { { To = node, Cls = class, Cost = lane cost, Lift, From = z, Level = z }, ... } for the lattice as it is
--- now (rebuilt with it).
function Lifts.Portals()
	local vn = TW.VNav
	if not vn or not vn.Ready then return nil end
	local cache = Lifts.Cache
	if cache and cache.Gen == vn.Gen and cache.List == Lifts.List then return cache.Portals end
	local portals, links = {}, 0
	for _, lift in ipairs(Lifts.All()) do
		if IsValid(lift.Ent) then
			local low, high = Docks(vn, lift, lift.Low), Docks(vn, lift, lift.High)
			lift.Exits = {}
			for level, docks in pairs({ [lift.Low] = low, [lift.High] = high }) do
				local exits = {}
				for i, dock in ipairs(docks) do
					local x, y = vn.Center(dock.Node)
					exits[i] = Vector(x, y, vn.Z[dock.Node] + 8)
				end
				lift.Exits[level] = exits
			end
			local cost = (lift.High - lift.Low) * 2 + 2000 -- the wait weighs like driving
			for _, a in ipairs(low) do
				for _, b in ipairs(high) do
					local cls = math_min(a.Cls, b.Cls)
					portals[a.Node], portals[b.Node] = portals[a.Node] or {}, portals[b.Node] or {}
					table.insert(portals[a.Node], { To = b.Node, Cls = cls, Cost = cost, Lift = lift, From = lift.Low, Level = lift.High })
					table.insert(portals[b.Node], { To = a.Node, Cls = cls, Cost = cost, Lift = lift, From = lift.High, Level = lift.Low })
					links = links + 1
				end
			end
		end
	end
	Lifts.Cache = { Gen = vn.Gen, List = Lifts.List, Portals = portals, Links = links }
	return portals
end

--- Adds the boarding and ride waypoints of Portal to the route Out.
function Lifts.Route(out, portal)
	local lift = portal.Lift
	local board, ride = Vector(lift.X, lift.Y, portal.From + 8), Vector(lift.X, lift.Y, portal.Level + 8)
	Lifts.RideWp[board] = { Lift = lift, From = portal.From, To = portal.Level, Board = true }
	Lifts.RideWp[ride] = { Lift = lift, From = portal.From, To = portal.Level }
	out[#out + 1] = board
	out[#out + 1] = ride
end

-- Riding ------------------------------------------------------------------------------------------------

local function Top(lift) return lift.Ent:GetPos().z + lift.TopOff end

--- Presses one of the lift's buttons that is not locked, at most every PRESS_EVERY s.
local function Press(lift, unit, now)
	if now < (lift.PressedAt or -99) + PRESS_EVERY then return end
	for _, button in ipairs(lift.Buttons) do
		if IsValid(button) and not button:GetInternalVariable("m_bLocked") then
			lift.PressedAt = now
			button:Fire("Press")
			Lifts.Stats.Presses = Lifts.Stats.Presses + 1
			Note("press", lift, unit, now)
			return
		end
	end
end

--- A route asked from a platform: "ride" (between floors, or bound for the other one: stay on), the waiting spot to
--- drive off to first (the lift's checked exit nearest the goal), or nil when Pos is on no lift.
function Lifts.Leaving(pos, goal)
	for _, lift in ipairs(Lifts.List or {}) do
		if IsValid(lift.Ent) and math_abs(pos.x - lift.X) < lift.HalfX and math_abs(pos.y - lift.Y) < lift.HalfY then
			local top = Top(lift)
			if math_abs(pos.z - top) < 220 then
				local here = (math_abs(top - lift.Low) < AT_LEVEL and lift.Low) or (math_abs(top - lift.High) < AT_LEVEL and lift.High)
				if not here then return "ride" end
				local there = here == lift.Low and lift.High or lift.Low
				if math_abs(goal.z - there) < math_abs(goal.z - here) then return "ride" end
				local best, near
				for _, exit in ipairs(lift.Exits and lift.Exits[here] or {}) do
					local dx, dy = goal.x - exit.x, goal.y - exit.y
					if not near or dx * dx + dy * dy < near then best, near = exit, dx * dx + dy * dy end
				end
				return best
			end
		end
	end
end

local BOARD_KMH, BOARD_FROM = 10, 1600
--- The speed cap (km/h) on the way aboard: Dist u short of a boarding or ride waypoint; nil elsewhere.
function Lifts.Cap(wp, dist)
	return Lifts.RideWp[wp] and dist < BOARD_FROM and BOARD_KMH or nil
end

local NEAR, SUNK = 260, 8
--- A built vehicle's wheels collide with the world only (sv_chassis.lua), so they pass through a platform until the
--- hull rests on the deck and they spin with no grip. Coming up to a lift they collide like any prop (never with their
--- own plate), and go back once it is clear. Called every drive tick: a few comparisons away from lifts.
function Lifts.Wheels(unit)
	local pos, at = unit.Pos, nil
	for _, lift in ipairs(Lifts.List or {}) do
		if math_abs(pos.x - lift.X) < lift.HalfX + NEAR and math_abs(pos.y - lift.Y) < lift.HalfY + NEAR
			and pos.z > lift.Low - 200 and pos.z < lift.High + 200 and IsValid(lift.Ent) then at = lift break end
	end
	if (at ~= nil) == (unit.LiftWheels ~= nil) then return end
	if not at then
		for _, wheel in ipairs(unit.LiftWheels) do if IsValid(wheel) then wheel:SetCollisionGroup(COLLISION_GROUP_WORLD) end end
		unit.LiftWheels = nil
		return
	end
	local changed, top = {}, Top(at)
	for wheel in pairs(unit.T and unit.T.Wheels or {}) do
		if IsValid(wheel) and wheel:GetCollisionGroup() == COLLISION_GROUP_WORLD then
			local w = wheel:GetPos()
			-- turned solid while inside the platform it would be flung out of it
			if not (math_abs(w.x - at.X) < at.HalfX and math_abs(w.y - at.Y) < at.HalfY and math_abs(w.z - top) < SUNK) then
				constraint.NoCollide(wheel, unit.Baseplate, 0, 0)
				wheel:SetCollisionGroup(COLLISION_GROUP_NONE)
				changed[#changed + 1] = wheel
			end
		end
	end
	unit.LiftWheels = changed
end

--- Called from Unit:Drive with the current waypoint: true when the vehicle must stand still for a lift.
function Lifts.Hold(unit, wp, now)
	local ride = Lifts.RideWp[wp]
	if not ride then unit.LiftSince = nil return false end
	local lift, pos = ride.Lift, unit.Pos
	if not IsValid(lift.Ent) then unit.LiftSince = nil return false end
	local inX, inY = lift.HalfX - math_abs(pos.x - lift.X), lift.HalfY - math_abs(pos.y - lift.Y)
	local top = Top(lift)
	if ride.Board then
		-- Drive on only while the platform stands here (or we are already on it); else call it from outside the shaft.
		if math_abs(top - ride.From) < AT_LEVEL or (inX > 0 and inY > 0) then unit.LiftSince = nil return false end
		Press(lift, unit, now)
	else
		if math_abs(pos.z - ride.To) < 220 and math_abs(top - ride.To) < AT_LEVEL then -- arrived
			if unit.LiftSince then
				unit.LiftSince = nil
				Lifts.Stats.Rides = Lifts.Stats.Rides + 1
				Note("arrived", lift, unit, now)
			end
			return false
		end
		local room = math_min((unit.Footprint or 150) * 0.5, math_min(lift.HalfX, lift.HalfY) - 32)
		if math_abs(top - ride.From) < AT_LEVEL and (inX < room or inY < room) then unit.LiftSince = nil return false end -- further on
		if math_abs(top - ride.From) < AT_LEVEL and unit.Vel:Length() < 40 then Press(lift, unit, now) end
		-- Left behind (the platform went without us): call it back.
		if math_abs(top - ride.To) < AT_LEVEL and math_abs(pos.z - ride.From) < 220 then Press(lift, unit, now) end
	end
	unit.LiftSince = unit.LiftSince or now
	unit.GoalBestT = now -- waiting for a lift is not a stall
	if now - unit.LiftSince > GIVE_UP then
		-- The search skips a failed lift (sv_vnav.lua): the links stay, so nothing built from them is built again.
		lift.FailedUntil, unit.LiftSince = now + FAILED_FOR, nil
		Lifts.Stats.GiveUps = Lifts.Stats.GiveUps + 1
		Note("gave up", lift, unit, now)
		unit:Repath()
	end
	return true
end
