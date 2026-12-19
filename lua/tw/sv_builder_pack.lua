-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- The builder, step 2: where every part goes, so that it cannot collide. The generator's frame: x right, y up, z forward;
-- here y = 0 is the hull's inner floor and z = 0 the turret ring's middle. The hull is three bays along z: front, the
-- turret's basket, rear. A part is a box { name, x0, x1, y0, y1, z0, z1 }. Random choices (which side the driver and
-- the gunner sit) are between equal answers only. Pure Lua.
TW = TW or {}
local B = TW.Builder or {}
TW.Builder = B

local max, min = math.max, math.min

-- ACF's seated crew (Chassis.SEATED): the full model where the job needs it (ACF ergonomics), the medium one elsewhere.
local SEAT_HALF = 12.4
local SEATS = { Driver = "SittingMedium", Commander = "SittingMedium", Gunner = "Sitting", Loader = "Sitting" }
local SIZE = { Sitting = { back = 27.5, front = 10.8, height = 52.5 }, SittingMedium = { back = 18.2, front = 18.2, height = 46.5 } }
local FUEL_WIDTH, FUEL_HEIGHT, FUEL_LENGTH = 6, 24, 40
local GEARBOX_ROOM, GEARBOX_INPUT, SHAFT = 14, 8, 4 -- at the gearbox's scale 1 (Chassis.Drivetrain's measures)
local TROOP_ROW, TROOP_HEIGHT, BAY_MIN = 24, 46, 50

-- ACF's ActualLength and ActualWidth for each missile the chassis carries, in units
local MISSILE_BODY = { ["ACF.Missiles.AntiTankGuided.AGM-114"] = { length = 64, width = 10 } }
B.MISSILE_BODY = MISSILE_BODY

local function Box(name, x, y, z, halfX, height, back, front)
	return { name = name, x0 = x - halfX, x1 = x + halfX, y0 = y, y1 = y + height, z0 = z - back, z1 = z + front }
end
B.Box = Box

local function Seat(list, role, x, y, z)
	local id = SEATS[role]
	local size = SIZE[id]
	local box = Box(role, x, y, z, SEAT_HALF, size.height, size.back, size.front)
	box.role, box.seat, box.id = role, { x = x, y = y, z = z }, id
	list[#list + 1] = box
	return box
end

-- The powerpack's measures from the catalogue engine: its length (gearbox at the hull's end, then the shaft, then the
-- engine), its width with a fuel tank either side, its height.
local function Powerpack(engine)
	local scale = TW.Chassis.GearboxScale({ torque = engine.torque })
	local output = -engine.shaft.pos[1]
	local toEngine = GEARBOX_ROOM * scale / 2 + GEARBOX_INPUT * scale + SHAFT + output
	return { scale = scale, toEngine = toEngine, length = toEngine + engine.lo_in[1] + engine.size_in[1] + 1,
		width = engine.size_in[2] + 2 * (FUEL_WIDTH + 1), height = max(engine.size_in[3], FUEL_HEIGHT), engine = engine }
end

-- A crate of rounds lying along the hull, all of them, inside width x height: across, high, as many rows long as they
-- need, and its size.
local function Crate(gun, rounds, width, height)
	local across = max(1, min(12, math.floor(width / gun.width)))
	local high = max(1, min(12, math.floor(height / gun.width), math.ceil(rounds / across)))
	local along = max(1, math.ceil(rounds / (across * high)))
	return { along = along, across = across, high = high, rounds = rounds, length = gun.length, depth = gun.length * along,
		width = across * gun.width, height = high * gun.width }
end

--- The turret's parts, y from the deck (the hull roof's top): crew, the gun's pivot, the coax, a bustle for the rounds
--- of a gun whose rounds are small. drop: how far the turret crew's seats hang below the deck, through the open ring.
function B.Turret(need, side, drop, pivotHeight)
	local gun = need.gun
	local off = gun.side + SEAT_HALF + 1
	local parts = {}
	local gunner = Seat(parts, "Gunner", -side * off, -drop, 0)
	local front = gunner.z1
	for _, role in ipairs(need.spec.crew) do
		if role == "Loader" then front = max(front, Seat(parts, role, side * off, -drop, 0).z1) end
		if role == "Commander" then
			if need.role == "tank" then
				Seat(parts, role, -side * off, -drop, gunner.z0 - SIZE[SEATS[role]].front - 1)
			else
				Seat(parts, role, side * off, -drop, 0)
			end
		end
	end
	local pivot = { x = 0, y = pivotHeight, z = front + 2 }
	-- behind the pivot: the gun's body, and half a round's length clear behind the breech to load it (ACF)
	local behind = gun.breech and gun.breech + gun.length / 2 + 2 or gun.back
	parts[#parts + 1] = { name = "gun", x0 = -gun.side - 1, x1 = gun.side + 1, y0 = 0, y1 = pivot.y + gun.above, z0 = pivot.z - behind,
		z1 = pivot.z + 3 }
	local coax
	if need.spec.coax then
		coax = { x = 0, y = pivot.y + gun.above + 3, z = pivot.z - 4 }
		parts[#parts + 1] = Box("coax", 0, coax.y - 2, coax.z, 4, 9, 14, 6)
	end
	local rear = 0
	for _, p in ipairs(parts) do rear = min(rear, p.z0) end
	local crate
	if need.role ~= "tank" then -- small rounds ride the turret, behind everyone
		crate = Crate(gun, need.spec.rounds, 2 * off, 12)
		local box = Box("ammo", 0, 4, rear - 1 - crate.depth / 2, crate.width / 2, crate.height, crate.depth / 2, crate.depth / 2)
		box.crate = crate
		parts[#parts + 1] = box
	end
	if need.missile then -- the stowed missiles lie side by side behind everything, inside the armour
		-- ACF sizes a missile crate by the missile's whole body, far longer than its round's propellant and warhead
		local body = MISSILE_BODY[need.missile.id]
		local long, wide = body.length + 2, body.width * need.missile.stowed + 2
		local back = 0
		for _, p in ipairs(parts) do back = min(back, p.z0) end
		parts[#parts + 1] = Box("missiles", 0, 1, back - 1 - long / 2, wide / 2, body.width + 1, long / 2, long / 2)
	end
	-- the ring's axis (z = 0) under the middle of the crew, so the circle they sweep is as small as it can be
	local back, fore = 0, 0
	for _, p in ipairs(parts) do
		if p.role then back, fore = min(back, p.z0), max(fore, p.z1) end
	end
	local shift = -(back + fore) / 2
	for _, p in ipairs(parts) do
		p.z0, p.z1 = p.z0 + shift, p.z1 + shift
		if p.seat then p.seat.z = p.seat.z + shift end
	end
	pivot.z = pivot.z + shift
	if coax then coax.z = coax.z + shift end
	return parts, pivot, coax
end

--- Every part of the hull, y from the floor: { parts, inner = hull width, height, frontEngine, bay = { z0, z1 } (the turret's
--- basket), pack = the powerpack, drop }. engine: a catalogue entry.
function B.Hull(need, engine, side)
	local pack = Powerpack(engine)
	local troops = need.spec.troops
	local frontEngine = troops > 0 -- the men leave by the rear, away from the threat
	local height = max(SIZE.SittingMedium.height + 2, pack.height + 1, troops > 0 and TROOP_HEIGHT or 0)
	local drop = min(30, height - 2)
	local turret, pivot = B.Turret(need, side, drop, 0)
	-- The crew hang through the ring and swing with it: nothing in the hull may stand inside the circle their farthest
	-- corner sweeps (ACF switches off parts that meet).
	local crewHalf, sweep = 0, 0
	for _, p in ipairs(turret) do
		if p.role then
			local x, z = max(math.abs(p.x0), math.abs(p.x1)), max(math.abs(p.z0), math.abs(p.z1))
			crewHalf, sweep = max(crewHalf, x), max(sweep, math.sqrt(x * x + z * z) + 1)
		end
	end
	local bay1 = max(sweep, pivot.z + 8) -- ahead: also clear of the elevation motor under the gun's pivot
	local bay0 = -sweep
	local driver = SIZE[SEATS.Driver]
	local width = max(2 * crewHalf + 2, pack.width, BAY_MIN, frontEngine and pack.width + 2 * SEAT_HALF + 3 or 0)
	local parts = {}
	local driverX = side * (width / 2 - SEAT_HALF - 1)
	local driverZ = bay1 + driver.back
	Seat(parts, "Driver", driverX, 1, driverZ)
	-- the driver's legs reach forward lower than the head: the hull's front may slope down to them
	local seat = parts[#parts]
	seat.z1 = seat.seat.z
	parts[#parts + 1] = Box("legs", driverX, seat.y0, driverZ, SEAT_HALF, driver.height / 2, 0, driver.front)
	local front = driverZ + driver.front
	local packBox
	if frontEngine then
		local x = -side * (width - pack.width) / 2
		front = max(front, bay1 + pack.length)
		packBox = Box("powerpack", x, 0, front - pack.length, pack.width / 2, pack.height, 0, pack.length)
		parts[#parts + 1] = packBox
		local rows = math.ceil(troops / 2)
		parts[#parts + 1] = Box("troops", 0, 0, bay0, width / 2, TROOP_HEIGHT, rows * TROOP_ROW, 0)
	else
		local room = width - 2 * SEAT_HALF - 4
		local crate = Crate(need.gun, need.spec.rounds, room, height - 4)
		local ammo = Box("ammo", -side * (width / 2 - 1 - crate.width / 2), 1, bay1 + crate.depth / 2, crate.width / 2, crate.height,
			crate.depth / 2, crate.depth / 2)
		ammo.crate = crate
		parts[#parts + 1] = ammo
		front = max(front, ammo.z1)
		packBox = Box("powerpack", 0, 0, bay0, pack.width / 2, pack.height, pack.length, 0)
		parts[#parts + 1] = packBox
	end
	parts[#parts + 1] = { name = "basket", x0 = -crewHalf, x1 = crewHalf, y0 = 0, y1 = height, z0 = bay0, z1 = bay1 }
	pack.box = packBox
	return { parts = parts, inner = width, height = height, frontEngine = frontEngine, bay = { z0 = bay0, z1 = bay1, half = crewHalf },
		pack = pack, drop = drop, turretCrewHalf = crewHalf }
end

--- The powerpack's engine, gearbox and fuel places (generator frame, y from the floor).
function B.Drive(hull)
	local pack, engine = hull.pack, hull.pack.engine
	local box, atFront = pack.box, hull.frontEngine
	local x = (box.x0 + box.x1) / 2
	local endZ, inward = atFront and box.z1 or box.z0, atFront and -1 or 1
	local gearboxZ = endZ + inward * GEARBOX_ROOM * pack.scale / 2
	local engineZ = endZ + inward * pack.toEngine
	local length = min(FUEL_LENGTH, box.z1 - box.z0)
	local fuel = {}
	for _, s in ipairs({ -1, 1 }) do
		fuel[#fuel + 1] = { x = x + s * (pack.width / 2 - FUEL_WIDTH / 2), y = FUEL_HEIGHT / 2, z = engineZ,
			length = length, width = FUEL_WIDTH, height = FUEL_HEIGHT }
	end
	return { forward = atFront, engine = { x = x, y = -engine.lo_in[3], z = engineZ }, gearbox = { x = x, y = 6, z = gearboxZ },
		scale = pack.scale, fuel = fuel }
end

return B
