-- Where infantry rides on a vehicle (sv_infantry_board.lua). First the vehicle's own seats (prisoner pods, the seat any
-- player puts on a build), then deck seats on a bare hull (tank riders). A seat is { At, Yaw, Inside, Pod, Door, Face }
-- in the baseplate's frame: Door is where a soldier stands to get on (x, y; the rear for a seat under a roof, the side
-- for one outside), Face the hull there. Generated APCs and IFVs carry their troop seats in the dupe (Seats.AddTroops).

TW.Infantry = TW.Infantry or {}
TW.Seats = TW.Seats or {}
local Inf, Seats = TW.Infantry, TW.Seats

-- Deck seats (Inf.DeckRows): rows looked at along the hull (shares of its length), each rider DECK_SIDE of the
-- half-width out from the centre line; a row is deck when both its seats are flat (normal z over DECK_FLAT) and no more
-- than DECK_STEP above the lowest flat row (higher is a turret roof).
Inf.DECK_SHARES, Inf.DECK_SIDE, Inf.DECK_FLAT, Inf.DECK_STEP = { 0.1, 0.23, 0.36, 0.49, 0.62, 0.75, 0.88 }, 0.7, 0.85, 24
Seats.DOOR_GAP, Seats.MAX, Seats.PODS_MAX, Seats.SEARCH = 40, 12, 16, 200
Seats.POD_MODEL, Seats.POD_NAME = "models/nova/airboat_seat.mdl", "Seat_Airboat"
Seats.POD_SCRIPT = "scripts/vehicles/prisoner_pod.txt"

local function NotMan(ent) return not ent.TW_Squad end
local function Trace(from, to, filter)
	return util and util.TraceLine and util.TraceLine({ start = from, endpos = to, filter = filter or NotMan })
end
local function RootOf(ent)
	for _ = 1, 8 do
		local parent = ent.GetParent and ent:GetParent()
		if not IsValid(parent) then break end
		ent = parent
	end
	return ent
end

--- The deck rows riders may sit on, best first: Rows ({ X, Z, Flat }) that are flat and level with the lowest flat row
--- (not a turret roof, not a sloped glacis), the ones farthest from the gun at GunX first. Rows ahead of the gun are under
--- its barrel and only used when none behind it will do. Pure.
function Inf.DeckRows(rows, gunX)
	local low
	for _, row in ipairs(rows) do
		if row.Flat and (not low or row.Z < low) then low = row.Z end
	end
	local deck, behind = {}, {}
	for _, row in ipairs(rows) do
		if row.Flat and row.Z <= low + Inf.DECK_STEP then
			deck[#deck + 1] = row
			if row.X <= gunX then behind[#behind + 1] = row end
		end
	end
	if behind[1] then deck = behind end
	table.sort(deck, function(a, b) return math.abs(a.X - gunX) > math.abs(b.X - gunX) end)
	return deck
end

-- Where a rider at local X, Y of Baseplate would sit: the hull's top there and whether it is flat.
local function DeckHit(baseplate, x, y)
	local top = baseplate:OBBMaxs().z + 2
	local trace = Trace(baseplate:LocalToWorld(Vector(x, y, top + 300)), baseplate:LocalToWorld(Vector(x, y, top - 60)))
	if not (trace and trace.Hit and IsValid(trace.Entity)) then return top, true end -- over the plate, no hull found: its top
	return baseplate:WorldToLocal(trace.HitPos).z + 2, trace.HitNormal:Dot(baseplate:GetUp()) > Inf.DECK_FLAT
end

--- The hull's face from outside in the direction DirX, DirY (unit, along one axis) at X, Y: local x, y on the face. The
--- baseplate is narrower than the hull round it, so the face is traced; with nothing hit it is the baseplate's edge.
function Seats.Face(baseplate, x, y, dirX, dirY)
	local mins, maxs = baseplate:OBBMins(), baseplate:OBBMaxs()
	local edgeX = dirX > 0 and maxs.x or dirX < 0 and mins.x or x
	local edgeY = dirY > 0 and maxs.y or dirY < 0 and mins.y or y
	local outX, outY = edgeX, edgeY
	for _, z in ipairs({ mins.z, maxs.z + 12, maxs.z + 36 }) do -- tracks and skirts stick out below or above the plate
		local trace = Trace(baseplate:LocalToWorld(Vector(edgeX + dirX * Seats.SEARCH, edgeY + dirY * Seats.SEARCH, z)),
			baseplate:LocalToWorld(Vector(x, y, z)), function(ent) return NotMan(ent) and RootOf(ent) == baseplate end)
		if trace and trace.Hit and trace.HitPos then
			local hit = baseplate:WorldToLocal(trace.HitPos)
			if dirX ~= 0 and (hit.x - outX) * dirX > 0 then outX = hit.x end
			if dirY ~= 0 and (hit.y - outY) * dirY > 0 then outY = hit.y end
		end
	end
	return outX, outY
end

local function Doored(baseplate, seat, index)
	local mins, maxs = baseplate:OBBMins(), baseplate:OBBMaxs()
	local dirX, dirY = 0, seat.At.y >= (mins.y + maxs.y) / 2 and 1 or -1
	local x, y = seat.At.x, (mins.y + maxs.y) / 2
	if seat.Inside then dirX, dirY, x, y = -1, 0, (mins.x + maxs.x) / 2, y + (index % 2 == 0 and 18 or -18) end
	local faceX, faceY = Seats.Face(baseplate, x, y, dirX, dirY)
	seat.Face = Vector(faceX, faceY, 0)
	seat.Door = Vector(faceX + dirX * Seats.DOOR_GAP, faceY + dirY * Seats.DOOR_GAP, 0)
	return seat
end

--- The vehicle's own seats that nobody sits in: prisoner pods parented (at any depth) under Baseplate.
function Seats.Pods(baseplate)
	local found, queue, seen = {}, { baseplate }, 0
	while queue[1] and seen < 400 and #found < Seats.PODS_MAX do
		local ent = table.remove(queue)
		seen = seen + 1
		if ent ~= baseplate and ent.GetClass and ent:GetClass() == "prop_vehicle_prisoner_pod"
			and not (ent.GetDriver and IsValid(ent:GetDriver())) then found[#found + 1] = ent end
		for _, child in pairs(ent.GetChildren and ent:GetChildren() or {}) do -- the engine's list need not start at 1
			if IsValid(child) then queue[#queue + 1] = child end
		end
	end
	return found
end

local function PodSeat(baseplate, pod)
	local at = baseplate:WorldToLocal(pod:GetPos())
	-- a pod's sitter faces 90 degrees left of the pod
	local yaw = baseplate:WorldToLocalAngles(pod:GetAngles()).y + 90
	local trace = Trace(baseplate:LocalToWorld(Vector(at.x, at.y, at.z + 30)), baseplate:LocalToWorld(Vector(at.x, at.y, at.z + 170)),
		function(ent) return NotMan(ent) and ent ~= pod and RootOf(ent) == baseplate end)
	return { At = Vector(at.x, at.y, at.z + 4), Yaw = yaw, Pod = pod, Inside = trace and trace.Hit or false }
end

local function DeckSeats(unit)
	local baseplate = unit.Baseplate
	local mins, maxs = baseplate:OBBMins(), baseplate:OBBMaxs()
	local mid, half = (mins.y + maxs.y) / 2, (maxs.y - mins.y) / 2 * Inf.DECK_SIDE
	local rows = {}
	for _, share in ipairs(Inf.DECK_SHARES) do
		local x = mins.x + (maxs.x - mins.x) * share
		local zLeft, flatLeft = DeckHit(baseplate, x, mid + half)
		local zRight, flatRight = DeckHit(baseplate, x, mid - half)
		rows[#rows + 1] = { X = x, Z = math.max(zLeft, zRight), Flat = flatLeft and flatRight }
	end
	local gun = unit.Gun1
	local gunX = IsValid(gun) and baseplate:WorldToLocal(gun:GetPos()).x or (mins.x + maxs.x) / 2
	local seats = {}
	for _, row in ipairs(Inf.DeckRows(rows, gunX)) do
		seats[#seats + 1] = { At = Vector(row.X, mid + half, row.Z), Yaw = 90 }
		seats[#seats + 1] = { At = Vector(row.X, mid - half, row.Z), Yaw = -90 }
	end
	return seats
end

--- Unit's seats, best first: its own, then (when it has none under a roof) its deck. Worked out once per hull.
function Seats.Of(unit)
	local baseplate = unit.Baseplate
	if unit.TW_Seats and unit.TW_SeatsOf == baseplate then return unit.TW_Seats end
	local seats, inside = {}, false
	for _, pod in ipairs(Seats.Pods(baseplate)) do
		local seat = PodSeat(baseplate, pod)
		inside = inside or seat.Inside
		seats[#seats + 1] = seat
	end
	if not inside then -- a troop carrier keeps its people under armour
		for _, seat in ipairs(DeckSeats(unit)) do seats[#seats + 1] = seat end
	end
	while #seats > Seats.MAX do seats[#seats] = nil end
	for i, seat in ipairs(seats) do Doored(baseplate, seat, i) end
	unit.TW_Seats, unit.TW_SeatsOf = seats, baseplate
	return seats
end

--- Adds a seat entity for every troop place of the layout's troop compartment (sv_layout.lua part "troops": two rows
--- back to back, facing out) to Dupe, parented to its baseplate (entity 1). The dupe's frame is x right, y forward.
function Seats.AddTroops(dupe, parts, count)
	local box
	for _, part in ipairs(parts or {}) do if part.name == "troops" then box = part end end
	if not box or not count or count < 1 then return dupe end
	local rows = math.ceil(count / 2)
	local depth, middle = (box.max.z - box.min.z) / rows, (box.min.x + box.max.x) / 2
	local out = (box.max.x - box.min.x) / 4
	for i = 0, math.min(count, Seats.MAX) - 1 do
		local side = i % 2 == 0 and -1 or 1
		local at = TW.Slabs.ToDupe({ x = middle + side * out, y = box.min.y, z = box.min.z + (math.floor(i / 2) + 0.5) * depth })
		local pos = Vector(at.x, at.y, at.z)
		dupe.Entities[#dupe.Entities + 1] = {
			Class = "prop_vehicle_prisoner_pod", Model = Seats.POD_MODEL, VehicleName = Seats.POD_NAME,
			VehicleTable = { KeyValues = { vehiclescript = Seats.POD_SCRIPT, limitview = "0" } },
			Pos = pos, Angle = Angle(0, -90 * side, 0),
			PhysicsObjects = { [0] = { Pos = pos, Angle = Angle(0, -90 * side, 0) } },
			BuildDupeInfo = { DupeParentID = 1 },
		}
	end
	return dupe
end

-- No player takes a seat a soldier sits in.
if hook and hook.Add then
	hook.Add("CanPlayerEnterVehicle", "TW_SeatTaken", function(_, pod)
		if IsValid(pod.TW_Sitter) and pod.TW_Sitter.TW_Ride then return false end
	end)
end
