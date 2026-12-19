-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Chassis (VEHICLE_GEN.md G8, step 3b): the physical vehicle around the armour slabs, by the TW chassis standard in
-- dev/docs/ARSENAL.md. A baseplate, four invisible spherical wheels on one Axis each (front and back, both sides), and
-- one tank track that draws the running gear. Chassis.Spec is pure data (dev/tests/run_tests.lua covers it);
-- Chassis.Dupe (game only) turns it and the armour into a dupe table the paster builds.
-- Sizes follow the style prototype's running gear (dev/prototypes/tank_style_generator.html), in the generator's frame,
-- then go to the dupe's frame (Slabs.ToDupe: facing north, ground at z = GROUND, about where the public dupes' wheels
-- touch).
TW = TW or {}
local Chassis = {}
TW.Chassis = Chassis

local min = math.min

local GROUND = -86
local ROLLER_RADIUS, ROLLERS_MIN, ROLLERS_MAX = 7.5, 2, 4 -- return rollers (sent_tanktracks_auto's rollerRadius default)
local TRACK_GAP = 1 -- the track's inner edge outside the lower hull's side, which sits between the tracks
local TRACK_WIDTH = 18
-- The drawn sprocket and idler, tucked inside the belt: the template's are 20 wide, which would stand an inch out past
-- each of the belt's edges, into the hull on one side and the skirts on the other.
local END_WHEEL_WIDTH = 16
local TRACK_HEIGHT = 3 -- the track template's belt: its outer face stands this far past a wheel's radius
local IDLER_Y = -55 -- sprocket and idler height
local SPROCKET_INSET, IDLER_INSET = 9, 15 -- from the hull's rear and front
local ROAD_INSET = 26 -- first and last road wheel, in from the sprocket and idler
local ROAD_WHEEL_MAX = 16.5
local SPROCKET_RADIUS = 10 -- the track template's drawn sprocket and idler (whnRadius 1 and 2)
local BIG_WHEEL = (IDLER_Y + SPROCKET_RADIUS - GROUND) / 2 -- a road wheel whose top meets the idler's: no rollers needed
local BIG_WHEELS_MIN = 5 -- fewer would leave the track unsupported between them
local SPROCKET_BODYGROUP = "001" -- the template's sprocket wheel shows its teeth
local WHEELS_MAX = 18 -- tanktracktool's per-wheel fields
local WHEEL_RADIUS = 24 -- the physics wheels (the public dupes use 24 to 28)
local WHEEL_MASS = 100
local PLATE_THICKNESS = 3
-- The baseplate is aluminium (ACF weighs an armoured entity as its volume times its material's density, kg/L) and no
-- heavier than PLATE_MASS_MAX: thinner than PLATE_THICKNESS when its area would make it heavier, never under PLATE_MIN.
local PLATE_MATERIAL, PLATE_DENSITY, PLATE_MASS_MAX, PLATE_MIN, LITRES_PER_CUBIC_INCH = "Aluminum", 2.7, 1060, 0.5, 0.016387
local RING_MIN, RING_MAX = 2, 512 -- ACF's horizontal turret sizes
local TRUNNION_MIN, TRUNNION_MAX = 4, 48 -- ACF's vertical turret sizes
local ELEVATION_MIN, ELEVATION_MAX = -10, 20 -- degrees
-- the breech behind the trunnion rises as the gun dips: its length half a unit per millimetre of calibre (at least a recoil's worth), the
-- roof armour it must stay under; the gun always dips this far at least
local BREECH_PER_MM, BREECH_MIN, ROOF_ARMOUR, DEPRESSION_LEAST = 0.5, 50, 2, -3
local TRAVERSE_LEAST = 90 -- degrees either side: a ring is never held tighter than this
-- Turret motors (ACF electric: size 0.5 to 6, 8 to 48 teeth) sit this close to their drive, well inside ACF's reach of
-- ring radius * 1.2 + 12 and ring height * 1.5 + 12; the gyro (stabiliser) comes with a matured design.
local MOTOR_OFFSET = 6
local RING_MOTOR_TEETH, GUN_MOTOR_TEETH = 32, 40
local SCREEN_AHEAD, SCREEN_UP = 20, 28 -- above and ahead of the eye (54 degrees up, inside ACF's 60), over the crew's heads
local SCREEN_HALF, GYRO_HALF = { x = 11.2, y = 8.3, z = 7.3 }, { x = 6.2, y = 2.3, z = 6.2 } -- their .mdl half sizes, as placed
local GYRO_TIER = 2
-- ACF crew roles by the layout's seat names (sv_layout.lua); troops are passengers, not crew
local CREW_ROLES = { gunner = "Gunner", commander = "Commander", loader = "Loader", driver = "Driver" }
-- The main gun of each class: the ACF weapon, its calibre (mm) at tiers 0 to 3, the round its crate carries, the
-- weapon's own model, its base calibre and its muzzle's distance ahead of its origin at that calibre (ACF scales the
-- model, and the muzzle with it, by calibre / base; measured in game), its full round's length (cm at the base calibre,
-- ACF's Round.MaxLength), its case's diameter over its calibre (ACF's Round.CaseScale: the case, not the shot, sizes a
-- crate's rounds), whether it is belt fed, and its body's size about the bore from the model's hull (units at the base
-- calibre): side, its half width; below, its depth under the bore; top, its height over it (a belt-fed gun's box sits on it).
local GUNS = {
	tank = { weapon = "ACF.Guns.Cannon", calibers = { 75, 90, 105, 120 }, round = "ACF.Ammunition.AP",
		model = "models/tankgun_new/tankgun_100mm.mdl", base = 100, muzzle = 146.7, roundLength = 95, case = 1.33, breech = 58.9363 / 170, side = 9.0, below = 7.12 },
	ifv = { weapon = "ACF.Guns.Autocannon", calibers = { 20, 25, 30, 35 }, round = "ACF.Ammunition.AP",
		model = "models/autocannon/autocannon_50mm.mdl", base = 50, muzzle = 103.3, roundLength = 55, case = 1.37, side = 8.08, below = 12.08 },
	apc = { weapon = "ACF.Guns.Machinegun", calibers = { 7.62, 7.62, 12.7, 12.7 }, round = "ACF.Ammunition.AP",
		model = "models/machinegun/machinegun_20mm.mdl", base = 20, muzzle = 53.5, roundLength = 22, case = 1.61, belted = true, top = 1.82, side = 3.85, below = 4.89 },
	spg = { weapon = "ACF.Guns.Howitzer", calibers = { 105, 122, 152, 155 }, round = "ACF.Ammunition.HE",
		model = "models/howitzer/howitzer_105mm.mdl", base = 105, muzzle = 84.7, roundLength = 90, case = 1, breech = 47.538 / 203, side = 7.32, below = 11.86 },
	aa = { weapon = "ACF.Guns.RotaryAutocannon", calibers = { 20, 23, 25, 30 }, round = "ACF.Ammunition.AP", -- ACF bars HE from it
		model = "models/rotarycannon/kw/20mmrac.mdl", base = 20, muzzle = 59.3, roundLength = 20, case = 1.37, belted = true, top = 4.92, side = 5.93, below = 4.55 },
}
GUNS.supply = GUNS.apc -- a supply carrier defends itself with the carrier's weapon station
Chassis.GUNS = GUNS
local CASE_ROOM = 1.02 -- a round's width in its crate over its case's diameter (a little clearance)
local CASSETTE_WRAP = 2 -- an autoloader's cassette wraps its rounds round a conveyor: two rows more each way (ACF GetCassetteGrid)
local CRATE_MAX = 12 -- rounds a crate stacks at most across or up
local RACK_CLEARANCE = 2 -- a bustle crate's gap under the roof's armour
local HULL_WALL = 4 -- a hull rack's gap from the hull's outline: its armour and clearance
local TANK_LOAD = 40 -- rounds a tank stows, about a modern MBT's (Abrams 40-42, Leopard 2 42, T-72 45)
local MOTOR_REACH = 11 -- a trunnion motor's side offset at most: ACF allows any drive 12 along its axis
local MOTOR_HALF, MOTOR_HEIGHT = 4.67, 7.69 -- ACF's motor model (t_drive_e) at size 1: its radius and half length
local RING_MOTOR_DROP = 4 -- the traverse motor under the ring, in the hull, clear of the gun's breech above
-- An autoloader (ACF draws it as long as the round, LOADER_MAX cm at most, centred) sits on the bore's line with its
-- front end LOADER_GAP behind the breech, facing the way the gun fires, on the gun's mount
-- (ACF autoloader_breech_alignment: under 10 degrees off, at every elevation). A gun's breech: units behind its origin
-- per mm of calibre (ACF's BreechConfigs, LPos over MeasuredCaliber); a gun without one (the autocannon) has no autoloader.
local LOADER_GAP, LOADER_MAX, LOADER_BORE, CRATE_GAP = 6, 200, 1.5, 3 -- LOADER_BORE: its calibre over the gun's (it takes the case)
local BARREL_START = 7 -- the drawn barrel starts this far ahead of the turret's front (Style.Silhouette)
local BREECH_IN = 4 -- the gun's origin at least this far behind the turret's front (Chassis.Armament)
local BREECH_ROOM_WALL = 6 -- the turret's rear armour, inches, left out of the room behind a breech
local BOX_SIZE = 10 -- a belt-fed gun's ammunition box, inches a side
local SEAT_HALF = 11.6 -- a seated crew model's half width (ACF's c_seated models)
local BOX_LENGTH = 24 -- a gun-mounted box's length along its rounds, inches at most
local CM_PER_INCH = 2.54
-- The drivetrain in the layout's powerpack: one engine into one dual-clutch CVT driving all four wheels, the setup the
-- AIO controller steers (each side's brake and clutch on one gearbox), fuel either side of the engine. ACF links a
-- driveshaft only within 85 degrees of straight, so the engine's output end faces the gearbox's input across a short
-- shaft. Measured in game: the v12m's output is 23 behind its origin (local -x), transaxial_s's input 8 ahead of its
-- origin (local +x), as ACF's driveshaft attachments say (acf/entities/engines). Each engine is ACF's: peak torque (Nm),
-- idle and limit (rpm), its model, its output's offset and its fuel. The 9.2 V12 is the public IFV's (ifv10030).
-- half is the model's half-width (its .mdl hull), which the fuel tanks beside it must clear; a large engine too wide for its
-- powerpack falls back to the 9.2 V12 (ACF switches off an engine that overlaps its fuel).
local ENGINES = {
	petrolV12 = { type = "ACF.Engines.13.0-V12", model = "models/engines/v12m.mdl", output = 23, torque = 884, idle = 700, limit = 4250, fuel = "Petrol", half = 15 },
	v12 = { type = "ACF.Engines.9.2-V12", model = "models/engines/v12m.mdl", output = 23, torque = 1154, idle = 675, limit = 3600, fuel = "Diesel", half = 15 },
	bigV8 = { type = "ACF.Engines.19.0-V8", model = "models/engines/v8l.mdl", output = 26, torque = 3308, idle = 500, limit = 2000, fuel = "Diesel", half = 23 },
	bigV12 = { type = "ACF.Engines.21.0-V12", model = "models/engines/v12l.mdl", output = 34, torque = 4325, idle = 400, limit = 2000, fuel = "Diesel", half = 23 },
}
Chassis.ENGINES = ENGINES
local FUEL_CLEARANCE = 1 -- between the engine and a fuel tank beside it
-- a tank's engine by tier, as the eras went: a petrol V12 (the Tiger's kind), then diesels growing to a modern tank's 20 hp a tonne
local TANK_ENGINES = { [0] = "petrolV12", "v12", "bigV8", "bigV12" }
local GEARBOX_INPUT, SHAFT = 8, 4 -- at the gearbox's scale 1
local GEARBOX_ROOM = 14 -- along the hull, for the gearbox at the powerpack's end, at scale 1
-- the CVT-T's torque rating at scale 1 (ACF: 700 Nm less 5 % a gear, two gears), growing with the cube of its scale
local CVT_RATING, GEARBOX_SCALE_MAX = 700 * 0.95 ^ 2, 3
-- the CVT holds the engine in this share of its idle-to-limit range, around peak power
local BAND_LOW, BAND_HIGH = 0.55, 0.93
local FINAL_DRIVE, FINAL_RPM = 0.1, 3380 -- the public IFV's CVT times its side boxes, at its engine's top of band
-- reverse: a fixed gear at this share of the forward top ratio, slow with the torque to back out of a firing position
-- (a reverse at the top ratio, as the public IFV's, crawls off the line)
local REVERSE_RATIO = 0.3
Chassis.REVERSE_RATIO = REVERSE_RATIO
local FUEL_LENGTH = 40
local FUEL_WIDTH_MAX, FUEL_HEIGHT = 12, 24
local CONTAINER_MIN = 6 -- ACF's smallest fuel tank side
Chassis.GROUND = GROUND
Chassis.WHEEL_RADIUS = WHEEL_RADIUS
Chassis.TRACK_WIDTH, Chassis.END_WHEEL_WIDTH, Chassis.TRACK_HEIGHT = TRACK_WIDTH, END_WHEEL_WIDTH, TRACK_HEIGHT

-- The public dupe the track is copied from (ARSENAL.md: copy the data table, change only the fitted fields).
Chassis.TRACK_TEMPLATE = "data_static/acf_public_dupes/bathroom_pass/to_let_bol.txt"

--- The hull's flat bottom: its height and the z span of the sections that sit on it (the nose and rear slope up from it).
function Chassis.Belly(shape)
	local belly, rear, front = math.huge, nil, nil
	for _, section in ipairs(shape.hull) do belly = min(belly, section[2]) end
	for _, section in ipairs(shape.hull) do
		if section[2] - belly < 1e-6 then
			rear, front = rear and min(rear, section[1]) or section[1], front and math.max(front, section[1]) or section[1]
		end
	end
	return belly, rear, front
end

--- The crew of a layout (Layout.Parts): { { role, pos, inTurret } }, each seated on its seat's floor at the seat's
--- middle, in the dupe's frame; inTurret crew turn with the turret.
-- ACF's seated crew models, tallest first: model id, its model, and the headroom it needs above its seat (its mouth,
-- ACF crew_models.lua MouthOffsetL, plus a head). A crew member takes the tallest that fits under the roof above the
-- seat, so nobody sticks out of a low turret; a cramped seat costs ACF ergonomics (gunner 1, 0.85, 0.65). eyeY, eyeZ:
-- the body point ACF checks sight and facing from (ScanOffsetL; a seated model faces +y); back and front: how far the
-- model reaches behind and ahead of its origin along the hull (its hull, from the .mdl), which a seat must leave clear.
Chassis.SEATED = {
	{ id = "Sitting", model = "models/chairs_playerstart/sitpose.mdl", head = 50, eyeY = -22, eyeZ = 32, back = 27.5, front = 10.8 },
	{ id = "SittingMedium", model = "models/acf/core/c_seated_m.mdl", head = 41, eyeY = -13, eyeZ = 25, back = 18.2, front = 18.2 },
	{ id = "SittingSmall", model = "models/acf/core/c_seated_s.mdl", head = 29, eyeY = -18, eyeZ = 17, back = 25.2, front = 24.4 },
}

--- The seated model for a seat with this much headroom (the smallest when even that does not fit).
function Chassis.SeatedFor(headroom)
	for _, seated in ipairs(Chassis.SEATED) do if headroom >= seated.head then return seated end end
	return Chassis.SEATED[#Chassis.SEATED]
end

--- Where along the hull a seated model sits in its seat: the model reaches further than the seat's box (a tall crewman
--- leans back), so it slides within the gap between the nearest parts behind and ahead of the seat (any part across
--- and up from it), clear of both, or splits the shortfall between them where the gap is too short. Pure.
function Chassis.SeatAlong(part, parts, seated)
	local behind, ahead = -math.huge, math.huge
	local mid = (part.min.z + part.max.z) / 2
	for _, other in ipairs(parts) do
		if other ~= part and other.min.x < part.max.x and other.max.x > part.min.x and other.min.y < part.max.y and other.max.y > part.min.y then
			if other.max.z <= mid then behind = math.max(behind, other.max.z) end
			if other.min.z >= mid then ahead = min(ahead, other.min.z) end
		end
	end
	local at = math.max(mid, behind + seated.back)
	at = min(at, ahead - seated.front)
	if at - seated.back < behind then at = (behind + seated.back + ahead - seated.front) / 2 end
	return at
end

--- The crew from the layout's seats: { role, pos, inTurret, seated } (seated: Chassis.SEATED entry for the roof above;
--- without a shape, the full-size model).
function Chassis.Crew(parts, shape)
	local crew = {}
	for _, part in ipairs(parts or {}) do
		local role = CREW_ROLES[part.name]
		if role then
			local inTurret = part.inTurret == true
			local roof = shape and (inTurret and shape.TurY + shape.T.h or shape.Hy)
			local seated = roof and Chassis.SeatedFor(roof - part.min.y) or Chassis.SEATED[1]
			local seat = { x = (part.min.x + part.max.x) / 2, y = part.min.y, z = Chassis.SeatAlong(part, parts, seated) }
			crew[#crew + 1] = { role = role, pos = TW.Slabs.ToDupe(seat), seat = seat, inTurret = inTurret, seated = seated }
		end
	end
	-- two seats in one column never share it: the one ahead moves up to clear the legs and back of the one behind
	local rearFirst = {}
	for _, member in ipairs(crew) do rearFirst[#rearFirst + 1] = member end
	table.sort(rearFirst, function(a, b) return a.seat.z < b.seat.z end)
	for i, member in ipairs(rearFirst) do
		for j = 1, i - 1 do
			local behind = rearFirst[j]
			local clear = behind.seat.z + behind.seated.front + member.seated.back
			if behind.inTurret == member.inTurret and math.abs(behind.seat.x - member.seat.x) < 2 * 11.6 - 1 and member.seat.z < clear then
				member.seat.z, member.pos = clear, TW.Slabs.ToDupe({ x = member.seat.x, y = member.seat.y, z = clear })
			end
		end
	end
	return crew
end

--- The engine a class has at a tier (an ENGINES entry): a tank's by its era; the lighter classes (25-31 t in game) the 9.2
--- V12 until tier 2 brings the big V8, about 20 hp a tonne as a Bradley's or a Tunguska's.
function Chassis.Engine(class, tier)
	if class == "tank" then return ENGINES[TANK_ENGINES[tier or 1]] end
	return ENGINES[(tier or 1) >= 2 and "bigV8" or "v12"]
end

-- The CVT's scale: the smallest that carries TORQUE_MARGIN times the engine's peak torque (ACF caps what a gearbox passes
-- at its rating: a box sized to the bare peak throttles the engine), in ACF's steps of 0.05.
local TORQUE_MARGIN = 1.3
Chassis.TORQUE_MARGIN, Chassis.CVT_RATING = TORQUE_MARGIN, CVT_RATING
function Chassis.GearboxScale(engine)
	return min(GEARBOX_SCALE_MAX, math.max(1, math.ceil((TORQUE_MARGIN * engine.torque / CVT_RATING) ^ (1 / 3) * 20 + 0.1) / 20))
end
local GearboxScale = Chassis.GearboxScale

--- The drivetrain in a layout's powerpack (Layout.Parts) for an engine (Chassis.Engine, else the IFV's): { forward,
--- engine = { pos, kind }, gearbox = { pos, scale }, fuel = { { pos, length, width, height } } } in the dupe's frame, the
--- gearbox at the powerpack's hull end (the rear end of a rear powerpack, the front end of one in the nose; forward says
--- which). Nil without a powerpack.
function Chassis.Drivetrain(parts, shape, engine)
	engine = engine or ENGINES.v12
	local box
	for _, part in ipairs(parts or {}) do if part.name == "powerpack" then box = part end end
	if not box then return nil end
	local toDupe = TW.Slabs.ToDupe
	local x, floor = (box.min.x + box.max.x) / 2, box.min.y
	local atFront = box.max.z > (shape.z0 + shape.z1) / 2 -- the gearboxes go to the nearer hull end
	local endZ, inward = atFront and box.max.z or box.min.z, atFront and -1 or 1
	local halfWidth = (box.max.x - box.min.x) / 2
	if engine.half + FUEL_CLEARANCE + CONTAINER_MIN > halfWidth then engine = ENGINES.v12 end -- no room for fuel beside it
	local scale = GearboxScale(engine)
	local gearboxZ = endZ + inward * GEARBOX_ROOM * scale / 2
	local engineZ = gearboxZ + inward * (GEARBOX_INPUT * scale + SHAFT + engine.output)
	local fuelWidth = math.max(CONTAINER_MIN, min(FUEL_WIDTH_MAX, halfWidth * 0.4, halfWidth - engine.half - FUEL_CLEARANCE))
	local fuelLength = min(FUEL_LENGTH, box.max.z - box.min.z)
	local fuel = {}
	for _, side in ipairs({ -1, 1 }) do
		fuel[#fuel + 1] = { pos = toDupe({ x = x + side * (halfWidth - fuelWidth / 2), y = floor + FUEL_HEIGHT / 2, z = engineZ }),
			length = fuelLength, width = fuelWidth, height = FUEL_HEIGHT }
	end
	return {
		forward = atFront,
		engine = { pos = toDupe({ x = x, y = floor, z = engineZ }), kind = engine },
		gearbox = { pos = toDupe({ x = x, y = floor + 6, z = gearboxZ }), scale = scale },
		fuel = fuel,
	}
end

-- The height from a bustle rack's floor to under the turret roof's armour, over the rack's length, at this shape's tier.
local function BustleRoom(shape, rack)
	local roof = math.huge
	for _, z in ipairs({ rack.min.z, rack.max.z }) do
		local section = TW.Style.SectionAt(shape.tur, z)
		if section then roof = min(roof, section[5]) end
	end
	for _, section in ipairs(shape.tur) do
		if section[1] > rack.min.z and section[1] < rack.max.z then roof = min(roof, section[5]) end
	end
	return roof - ROOF_ARMOUR - RACK_CLEARANCE - rack.min.y
end

-- The room beside a tank's driver for a hull rack of rounds lying along the hull (as a Leopard 2's beside its driver),
-- length long back from the driver's front: { min, max } in the generator's frame, inside the hull's outline less its
-- armour, clear of every other part; nil where the hull has none.
local function HullRackRoomSide(parts, shape, length, side)
	local driver
	for _, part in ipairs(parts) do
		if part.name == "driver" then driver = part end
	end
	if not driver then return nil end
	-- side 1: x from the driver's right outward; side -1: mirrored, x measured outward to the left
	local inner = side > 0 and driver.max.x or -driver.min.x
	local room = { min = { x = inner + RACK_CLEARANCE, y = driver.min.y, z = driver.max.z - length },
		max = { x = math.huge, y = driver.max.y, z = driver.max.z } }
	for _, z in ipairs({ room.min.z, room.max.z }) do
		local section = TW.Style.SectionAt(shape.hull, z)
		if not section or section[3] - HULL_WALL < room.max.y then return nil end
		for _, y in ipairs({ room.min.y, room.max.y }) do
			local half = TW.Style.HullHalf(section, y, shape.lowW, shape.guard)
			if not half then return nil end
			room.max.x = min(room.max.x, half - HULL_WALL)
		end
	end
	for _, part in ipairs(parts) do
		local partMinX, partMaxX = part.min.x, part.max.x
		if side < 0 then partMinX, partMaxX = -part.max.x, -part.min.x end
		local apart = partMaxX <= room.min.x or partMinX >= room.max.x or part.max.y <= room.min.y or part.min.y >= room.max.y
			or part.max.z <= room.min.z or part.min.z >= room.max.z
		if part ~= driver and not apart then
			-- a part reaching down into the room from above (a turret seat) lowers its top; one at its inner edge (the turret
			-- basket, a hull gunner) moves its inner wall outward past it; anything else fills it
			if part.min.y > room.min.y then room.max.y = part.min.y - RACK_CLEARANCE
			elseif partMaxX + RACK_CLEARANCE < room.max.x and partMinX <= room.min.x then room.min.x = partMaxX + RACK_CLEARANCE
			else return nil end
		end
	end
	return room
end

-- The hull rack's room beside the driver, on whichever side is wider; room.min.x/max.x are outward distances on that
-- side (room.side: 1 right, -1 left), or nil.
local function HullRackRoom(parts, shape, length)
	local best
	for _, side in ipairs({ 1, -1 }) do
		local room = HullRackRoomSide(parts, shape, length, side)
		if room and (not best or room.max.x - room.min.x > best.max.x - best.min.x) then room.side, best = side, room end
	end
	return best
end

-- The round a gun carries: picked by the thickness it must defeat (TW.Rounds), else the class's plain one.
local function RoundFor(weapon, caliber, threat, plain)
	local pick = TW.Rounds and TW.Rounds.Pick(weapon, caliber, threat)
	return pick and pick.type or plain or "ACF.Ammunition.AP", pick
end

local SHORT_ROUND = 0.9
-- An ACF round for a crate: the widest case its class allows (the crate is laid out for it) and the pick's own charge
-- and core.
local function RoundData(armament, length)
	local data = { RoundLength = length * CM_PER_INCH, PropellantScale = 1, NeckingScale = 1 }
	for key, value in pairs(armament.pick and armament.pick.data or {}) do data[key] = value end
	-- a round cut short by a small turret has no room to trade charge for rod: it takes the full charge
	if armament.full and length < armament.full * SHORT_ROUND then data.PropellantScale = 1 end
	return { Type = armament.round, Data = data }
end

-- A gun of HE_OVER mm or more that fires solid shot carries HE_SHARE of every crate as HE (no new part to clip anything): what
-- TW loads when its target is a man (sv_unit_rounds.lua, ACF's "Round Select" input). The main round stays first.
local HE_OVER, HE_SHARE = 20, 0.3
function Chassis.CrateRounds(armament, main, length, total)
	local he = armament.caliber >= HE_OVER and armament.round ~= "ACF.Ammunition.HE" and total >= 3
		and TW.Rounds and TW.Rounds.Pick(armament.weapon, armament.caliber, "blast")
	if not he then return { main }, { total } end
	local n = math.max(1, math.floor(total * HE_SHARE + 0.5))
	return { main, RoundData({ round = he.type, pick = he, full = armament.full }, length) }, { total - n, n }
end

-- A coaxial machine gun beside the main gun, on the same trunnion, with its belt box over it: a real ACF gun the
-- controller fires as its second weapon. Inches in the generator's frame; the box is COAX_ROUNDS lying across the hull.
Chassis.COAX = { caliber = 7.62, classes = { tank = true, ifv = true, spg = true } }
local COAX_ROUNDS = { along = 2, across = 15, high = 10 }
local BREECH_SHARE = 0.3 -- a gun's breech and receiver: this share of its body from the back (what the contain bench reads)
-- A model's body about its origin (its hull, sv_fit_table.lua), at scale 1: lo and hi, { forward, left, up }, each
-- reaching at least the origin.
local function HullBox(model)
	local lo, hi = { 0, 0, 0 }, { 0, 0, 0 }
	for _, hull in ipairs(TW.FitHulls and TW.FitHulls[model] or {}) do
		for p = 1, #hull.points, 3 do
			for k = 1, 3 do lo[k], hi[k] = min(lo[k], hull.points[p + k - 1]), math.max(hi[k], hull.points[p + k - 1]) end
		end
	end
	return lo, hi
end
-- Where the turret's face is at a place across and up: the first inch back from its front where the turret holds it.
local function Face(shape, x, y)
	for z = shape.T.zf, shape.tur[1][1], -1 do
		local sec = TW.Style.SectionAt(shape.tur, z)
		local half = sec and y >= sec[4] and y <= sec[5] and TW.Style.TurretHalf(sec, y)
		if half and half >= math.abs(x) then return z end
	end
	return shape.T.zf
end
-- A box held inside the turret's armour: across every section it spans it stays under the roof and inside the walls
-- (each less ROOF_ARMOUR, the thinnest plate), behind the front plate (BREECH_IN) and ahead of the rear one. Where it was
-- put does not hold it (Inside), it goes back along the turret, and down under the roof by up to HOUSE_DROP, to the first
-- place that does; nil when none does. c: its centre, h: its half extents, inches in the generator's frame.
local HOUSE_DROP = 8
local function Inside(shape, c, h)
	if c.z + h.z > shape.T.zf - BREECH_IN then return false end
	-- every inch along it and every section break within it: the turret is straight between breaks, so its least room
	-- over the box is at one of them
	local from, to = c.z - h.z, c.z + h.z
	local along = { to }
	for at = from, to, 1 do along[#along + 1] = at end
	for _, sec in ipairs(shape.tur) do
		if sec[1] > from and sec[1] < to then along[#along + 1] = sec[1] end
	end
	for _, at in ipairs(along) do
		local sec = TW.Style.SectionAt(shape.tur, at)
		if not sec or c.y + h.y > sec[5] - ROOF_ARMOUR then return false end
		for _, high in ipairs({ c.y - h.y, c.y + h.y }) do
			local half = TW.Style.TurretHalf(sec, math.max(sec[4], min(sec[5], high)))
			if not half or math.abs(c.x) + h.x > half - ROOF_ARMOUR then return false end
		end
	end
	return true
end
local function Housed(shape, c, h)
	for z = c.z, shape.tur[1][1] + h.z + ROOF_ARMOUR, -1 do
		for drop = 0, HOUSE_DROP do
			local at = { x = c.x, y = c.y - drop, z = z }
			if Inside(shape, at, h) then return at end
		end
	end
end
Chassis.Housed = Housed

-- A main gun's breech and receiver inside the turret's armour: the back of its body (BREECH_SHARE of it, never past its
-- origin, as the contain bench reads it), its full height and width. Where its mount leaves that out (under a raked
-- roof, past a narrowing face) the gun goes straight back along its bore, so the trunnion, the drawn barrel and the
-- mantlet stay where they are, to the first place that holds it; its muzzle stays BARREL_START out past the turret front.
-- Only a turret too low for its body anywhere along it lowers the gun as well, by the least that holds (HOUSE_DROP).
local function BreechHoused(shape, gun, caliber, at)
	local lo, hi = HullBox(gun.model)
	local scale = caliber / gun.base
	local length = min(-lo[1], BREECH_SHARE * (hi[1] - lo[1])) * scale
	local behind = -lo[1] * scale - length -- from the breech's front to the origin
	local half = { x = math.max(-lo[2], hi[2]) * scale, y = (hi[3] - lo[3]) * scale / 2, z = length / 2 }
	local lift = (hi[3] + lo[3]) * scale / 2
	for drop = 0, HOUSE_DROP do
		for z = at.z, shape.T.zf + BARREL_START - gun.muzzle * scale, -1 do
			if Inside(shape, { x = at.x, y = at.y - drop + lift, z = z - behind - half.z }, half) then return { x = at.x, y = at.y - drop, z = z } end
		end
	end
	return at
end

local function Coax(class, gun, caliber, gunAt, toDupe, shape)
	if not Chassis.COAX.classes[class] then return nil end
	local mg, bore = GUNS.apc, Chassis.COAX.caliber
	local scale = bore / mg.base
	local length, wide = mg.roundLength * scale / CM_PER_INCH, bore / 25.4 * mg.case * CASE_ROOM
	-- out past the main gun's side by half the belt box and a little, so neither the gun nor its box touches it; on the
	-- side away from the elevation motor
	local x = gunAt.x - (gun.side or 0) * caliber / gun.base - COAX_ROUNDS.along * length / 2 - CRATE_GAP - 0.5
	local high = COAX_ROUNDS.high * wide
	local pick = TW.Rounds and TW.Rounds.Pick(mg.weapon, bore, (TW.Rounds.Threat("apc", 0)))
	-- Its breech inside the armour too. Where it is not, the gun goes back (its muzzle still BARREL_START out past the
	-- front, so ACF's barrel check starts its shots outside the turret: acf_gun BarrelCheck) and down, or in beside the
	-- main gun's body, to the first place that holds it.
	local at = { x = x, y = gunAt.y, z = gunAt.z }
	if shape then
		local rear, ahead = -HullBox(mg.model)[1] * scale, mg.muzzle * scale
		local length = BREECH_SHARE * (rear + ahead)
		local half, lift = { x = mg.side * scale, y = (mg.top + mg.below) * scale / 2, z = length / 2 }, (mg.top - mg.below) * scale / 2
		for _, across in ipairs({ x, gunAt.x - (gun.side or 0) * caliber / gun.base - half.x - CRATE_GAP }) do
			-- the furthest back its origin may go: its muzzle BARREL_START past the turret's face in front of it (a pointed
			-- nose's face beside the centreline lies well behind its tip)
			local least = Face(shape, across, gunAt.y) + BARREL_START - ahead
			local held = Housed(shape, { x = across, y = gunAt.y + lift, z = gunAt.z - rear + length / 2 }, half)
			if held and held.z + rear - length / 2 >= least then
				at = { x = across, y = held.y - lift, z = held.z + rear - length / 2 }
				break
			end
		end
	end
	-- its box lies across the turret (ACROSS): its rounds' length is its width, its rows run back along the turret
	local box = { x = at.x, y = at.y + mg.top * scale + CRATE_GAP + high / 2, z = at.z - COAX_ROUNDS.across * wide / 2 }
	local half = { x = COAX_ROUNDS.along * length / 2, y = high / 2, z = COAX_ROUNDS.across * wide / 2 }
	local housed = shape and Housed(shape, box, half)
	return { weapon = mg.weapon, caliber = bore, model = mg.model, round = pick and pick.type or mg.round, pick = pick,
		pos = toDupe(at),
		crate = { pos = toDupe(housed or box), house = housed and { shape = shape, half = half },
			along = COAX_ROUNDS.along, across = COAX_ROUNDS.across, high = COAX_ROUNDS.high, length = length } }
end

--- The main gun of a class at a tier and its ammunition: { weapon, caliber, round, model, pos, crate = { pos, along,
--- across, high, autoload, onGun }, loader } in the dupe's frame. The gun sits on the trunnion with its muzzle where
--- the drawn barrel ends. The crate fills the layout's bustle rack or carousel with rounds lying across the hull, along
--- rounds of length inches wide (a full round, or shorter where the rack is narrower), across rounds deep and high
--- rounds tall; a belt-fed gun's box rides the gun's mount, behind and above it, as ACF wants, and so
--- does a weapon station's. A carousel's crate (its rounds along the gun) is fed by an autoloader on the bore behind the breech (loader). Nil for a class with
--- no gun.
function Chassis.Armament(parts, shape, class, tier)
	local gun = shape.gun or GUNS[class] -- a solved concept brings its own calibre
	if not gun then return nil end
	local toDupe = TW.Slabs.ToDupe
	local caliber = gun.calibers[(tier or 0) + 1] or gun.calibers[#gun.calibers]
	local pivot = TW.Style.GunPivot(shape)
	local muzzleZ = shape.T.zf + BARREL_START + shape.barrel
	-- the muzzle at the drawn barrel's end, but never with the gun ahead of BREECH_IN behind the turret front: its breech
	-- stays inside with the crew, whose line to it (ACF crew_breech_los) would otherwise cross the front armour. The muzzle
	-- may then sit inside the drawn barrel, which is only drawn.
	local mount = { x = pivot.x, y = pivot.y, z = min(muzzleZ - gun.muzzle * caliber / gun.base, shape.T.zf - BREECH_IN) }
	local gunAt = BreechHoused(shape, gun, caliber, mount)
	local rack
	for _, part in ipairs(parts or {}) do
		if part.name == "ammo" or part.name == "carousel" then rack = part end
	end
	local roundWidth = caliber / 25.4 * gun.case * CASE_ROOM
	local fullLength = gun.roundLength * caliber / gun.base / CM_PER_INCH
	-- ACF loads a round only with half its length clear behind the breech (weapon_breech_room) and disables the gun
	-- otherwise. The layout's ram part makes that room; the round is never longer than twice what the turret's section
	-- at the gun's height really leaves behind the breech, less its rear armour (BREECH_ROOM_WALL)
	local breechRoom
	if gun.breech then
		local breechZ, need = gunAt.z - gun.breech * caliber, fullLength / 2 + BREECH_ROOM_WALL
		breechRoom = 0
		while breechRoom < need do
			local sec = TW.Style.SectionAt(shape.tur, breechZ - breechRoom - 1)
			local half = sec and TW.Style.TurretHalf(sec, gunAt.y)
			if not half or half < math.abs(gunAt.x) + ROOF_ARMOUR then break end
			breechRoom = breechRoom + 1
		end
		fullLength = min(fullLength, 2 * math.max(breechRoom - BREECH_ROOM_WALL, 1))
	end
	local crate
	if rack and not gun.belted then
		local width, height = rack.max.x - rack.min.x, rack.max.y - rack.min.y
		-- a bustle crate ends behind the back of any turret crewman beside it (a seated model reaches past its seat; ACF
		-- disables a crewman inside a crate)
		local front = rack.max.z
		if rack.name == "ammo" then
			height = math.max(height, BustleRoom(shape, rack))
			for _, member in ipairs(Chassis.Crew(parts, shape)) do
				local p = member.pos
				if member.inTurret and p.x + SEAT_HALF > rack.min.x and p.x - SEAT_HALF < rack.max.x then
					front = math.max(rack.min.z + roundWidth, min(front, p.y - member.seated.back - CRATE_GAP))
				end
			end
		end
		local depth = front - rack.min.z
		-- a carousel's crate (ACF's cassette) counts stacks along its rounds, not rounds: one stack
		-- only where there is an autoloader to feed (a gun with a breech): the autocannon's bay was filled as a ring of 40
		local cassette = rack.name == "carousel" and gun.breech ~= nil
		local along = cassette and 1 or math.max(1, math.floor(width / fullLength))
		local wrap = cassette and CASSETTE_WRAP or 0
		crate = {
			pos = toDupe({ x = (rack.min.x + rack.max.x) / 2, y = rack.min.y + height / 2, z = (rack.min.z + front) / 2 }),
			along = along,
			across = math.max(1, min(CRATE_MAX, math.floor(depth / roundWidth) - wrap)),
			high = math.max(1, min(CRATE_MAX, math.floor(height / roundWidth) - wrap)),
			length = min(fullLength, width / along),
			autoload = cassette,
			rackAcross = math.max(1, min(CRATE_MAX, math.floor(depth / roundWidth))), rackHigh = math.max(1, min(CRATE_MAX, math.floor(height / roundWidth))),
		}
	else
		local count = math.max(1, min(CRATE_MAX, math.floor(BOX_SIZE / roundWidth)))
		local along = math.max(1, math.floor(BOX_LENGTH / fullLength))
		-- on top of the gun's body (ACF disables a box that overlaps its gun), clear of the crew's seats
		local boxFloor = gunAt.y + (gun.top or 0) * caliber / gun.base + CRATE_GAP
		-- inside the turret: no taller than the room under the roof's armour, wider instead (as wide as its walls allow)
		local boxZ = pivot.z - BOX_SIZE
		local high = math.max(1, min(count, math.floor((shape.TurY + shape.T.h - ROOF_ARMOUR - boxFloor) / roundWidth)))
		local section = TW.Style.SectionAt(shape.tur, boxZ)
		local half = section and TW.Style.TurretHalf(section, boxFloor + high * roundWidth / 2)
		local wide = half and math.floor(2 * (half - ROOF_ARMOUR) / roundWidth) or count
		local across = math.max(1, min(CRATE_MAX, wide, math.ceil(count * count / high)))
		local boxX, boxY = 0, boxFloor + high * roundWidth / 2
		local roofIn = shape.TurY + shape.T.h - ROOF_ARMOUR
		local placed = not (boxFloor + roundWidth > roofIn)
		if not placed and section then
			-- no row fits over the gun: beside its body, at its height, on a side no turret crewman's seat takes
			local inner = (gun.side or 0) * caliber / gun.base + CRATE_GAP
			local sideHalf = TW.Style.TurretHalf(section, gunAt.y)
			local room = sideHalf and math.floor((sideHalf - ROOF_ARMOUR - inner) / roundWidth) or 0
			local boxLength = along * min(fullLength, BOX_LENGTH / along)
			for _, side in ipairs({ 1, -1 }) do
				local x0, x1 = side > 0 and inner or -inner - room * roundWidth, side > 0 and inner + room * roundWidth or -inner
				local free = room >= 1
				for _, member in ipairs(Chassis.Crew(parts, shape)) do
					local p = member.pos
					if member.inTurret and p.x + SEAT_HALF > x0 and p.x - SEAT_HALF < x1 and math.abs(p.y - boxZ) < boxLength / 2 + SEAT_HALF then free = false end
				end
				if free then
					across = min(CRATE_MAX, room)
					high = math.max(1, min(CRATE_MAX, math.ceil(count * count / across), math.floor(2 * (roofIn - gunAt.y) / roundWidth)))
					boxX, boxY, placed = side * (inner + across * roundWidth / 2), gunAt.y, true
					break
				end
			end
		end
		if not placed then
			-- crew both sides: under the gun, between their seats, down through the ring into the hull (as in a real AA tank)
			local free = BOX_SIZE / 2
			for _, member in ipairs(Chassis.Crew(parts, shape)) do
				if member.inTurret then free = min(free, math.abs(member.pos.x) - SEAT_HALF) end
			end
			local boxTop = gunAt.y - (gun.below or 0) * caliber / gun.base - CRATE_GAP
			across = math.max(1, min(CRATE_MAX, math.floor(2 * free / roundWidth)))
			high = math.max(1, min(CRATE_MAX, math.ceil(count * count / across), math.floor((boxTop - Chassis.Belly(shape) - ROOF_ARMOUR) / roundWidth)))
			boxX, boxY = 0, boxTop - high * roundWidth / 2
		end
		-- the box lies across the turret (ACROSS): its rounds' length is its width, its rows run back along the turret; in a
		-- turret too narrow for its rounds side by side it takes fewer of them abreast
		local house
		for abreast = along, 1, -1 do
			local boxHalf = { x = abreast * min(fullLength, BOX_LENGTH / abreast) / 2, y = high * roundWidth / 2, z = across * roundWidth / 2 }
			local housed = Housed(shape, { x = boxX, y = boxY, z = boxZ }, boxHalf)
			if housed then along, boxY, boxZ, house = abreast, housed.y, housed.z, { shape = shape, half = boxHalf } break end
		end
		crate = { pos = toDupe({ x = boxX, y = boxY, z = boxZ }), house = house, along = along,
			across = across, high = high, length = min(fullLength, BOX_LENGTH / along), onGun = true }
	end
	-- what it holds: a cassette's rounds ring its conveyor (ACF GetCassetteCapacity), a box's fill it; and its half
	-- width across the rounds, the larger way
	local function Fill()
		local wrap = crate.autoload and CASSETTE_WRAP or 0
		crate.rounds = crate.autoload and (crate.across + wrap) * (crate.high + wrap) - crate.across * crate.high or crate.along * crate.across * crate.high
		crate.half = (math.max(crate.across, crate.high) + wrap) * roundWidth / 2
	end
	Fill()
	-- a tank's hull rack beside the driver, full rounds along the hull, making up the turret's rounds to a tank's load
	local hullCrate
	local short = TANK_LOAD - crate.rounds
	local room = class == "tank" and short > 0 and HullRackRoom(parts or {}, shape, fullLength)
	if room then
		local width, height = room.max.x - room.min.x, room.max.y - room.min.y
		local high = min(CRATE_MAX, math.floor(height / roundWidth))
		local across = high > 0 and min(CRATE_MAX, math.floor(width / roundWidth), math.ceil(short / high)) or 0
		if across > 0 then
			hullCrate = { pos = toDupe({ x = room.side * (room.min.x + across * roundWidth / 2), y = room.min.y + high * roundWidth / 2,
				z = (room.min.z + room.max.z) / 2 }), along = 1, across = across, high = high, length = fullLength, alongHull = true }
		end
	end
	local loader, magazine
	if crate.autoload and gun.breech then
		-- the carousel rack keeps the load as a second-stage magazine; ACF restocks the loader's ready cassette from it
		-- (a first-stage crate takes rounds from any second-stage crate of the same round in the vehicle)
		magazine = { pos = crate.pos, along = 1, across = crate.rackAcross, high = crate.rackHigh, length = crate.length, stage = 2 }
		-- the loader on the bore behind the breech, its rounds' crate (rounds along the gun) right over it on the gun's
		-- mount, in the turret's open top: the loader's lines to the breech and up to the crate cross nothing at any elevation
		local loaderZ = gunAt.z - gun.breech * caliber - LOADER_GAP - min(LOADER_MAX / CM_PER_INCH, crate.length) / 2
		local loaderRadius = LOADER_BORE * caliber / 25.4 / 2
		loader = toDupe({ x = gunAt.x, y = gunAt.y, z = loaderZ })
		-- the cassette as big as fits between the loader and the roof's armour, either way across (its larger way may stand
		-- up); under a roof too low for one, beside the loader on the turret's wider side, as big as fits out to the wall
		local roof = shape.TurY + shape.T.h - ROOF_ARMOUR
		local crateFloor = gunAt.y + loaderRadius + CRATE_GAP
		local fit = math.floor((roof - crateFloor) / roundWidth) - CASSETTE_WRAP
		local side
		if fit < 1 then
			local sec = TW.Style.SectionAt(shape.tur, loaderZ)
			local turretHalf = sec and TW.Style.TurretHalf(sec, gunAt.y)
			if turretHalf then
				local outward = turretHalf - ROOF_ARMOUR - math.abs(gunAt.x) - loaderRadius - CRATE_GAP
				local besideFit = math.floor(min(outward, 2 * (roof - gunAt.y)) / roundWidth) - CASSETTE_WRAP
				if besideFit >= 1 then fit, side = besideFit, gunAt.x <= 0 and 1 or -1 end
			end
		end
		crate.across, crate.high = math.max(1, min(crate.across, fit)), math.max(1, min(crate.high, fit))
		Fill()
		if side then
			crate.pos = toDupe({ x = gunAt.x + side * (loaderRadius + CRATE_GAP + crate.half), y = gunAt.y, z = loaderZ })
		else
			crate.pos = toDupe({ x = gunAt.x, y = crateFloor + crate.half, z = loaderZ })
		end
		crate.onGun = true
	end
	local round, pick = RoundFor(gun.weapon, caliber, gun.threat or TW.Rounds and (TW.Rounds.Threat(class, tier)), gun.round)
	return { coax = Coax(class, gun, caliber, mount, toDupe, shape), weapon = gun.weapon, caliber = caliber, round = round, pick = pick, full = fullLength, model = gun.model, pos = toDupe(gunAt), crate = crate, hullCrate = hullCrate,
		loader = loader, magazine = magazine, roundLength = fullLength, breechRoom = breechRoom }
end

-- The track's per-wheel bodygroups: the template's toothed sprocket (bodygroup 001) on the wheel at the powerpack's end.
-- tanktracktool draws wheel 1 at the front and wheel 2 at the rear.
local function SprocketBodygroups(front)
	local groups = {}
	for i = 1, WHEELS_MAX do groups[i] = "" end
	groups[front and 1 or 2] = SPROCKET_BODYGROUP
	return groups
end

--- The running gear a side of a shape, in the generator's frame: the end wheels at the rear (sprocketZ) and the front
--- (idlerZ), both at idlerY, the teeth on the one at the powerpack's end (Spec), roadWheels road wheels between, touching the ground; the track centre at trackX, trackWidth wide.
function Chassis.RunningGear(shape, roadWheels)
	local rear, front = shape.z0 + SPROCKET_INSET, shape.z1 - IDLER_INSET
	local firstRoad, lastRoad = rear + ROAD_INSET, front - ROAD_INSET
	local bigFit = math.floor((lastRoad - firstRoad) / (2 * (BIG_WHEEL + 1.2))) + 1 -- big wheels that fit the run
	local big = shape.bigWheels and bigFit >= BIG_WHEELS_MIN
	if big then roadWheels = min(roadWheels, bigFit) end
	local roadGap = (lastRoad - firstRoad) / (roadWheels - 1)
	local roadZ = {}
	for i = 1, roadWheels do roadZ[i] = firstRoad + (i - 1) * roadGap end
	local room = roadGap / 2 - 1.2
	return { sprocketZ = rear, idlerZ = front, idlerY = IDLER_Y, roadZ = roadZ, roadRadius = big and BIG_WHEEL or min(ROAD_WHEEL_MAX, room),
		rollers = not big, ground = GROUND, trackX = min(shape.lowW + TRACK_GAP, shape.W - TRACK_WIDTH) + TRACK_WIDTH / 2,
		trackWidth = TRACK_WIDTH }
end

--- The chassis of a shape (Style.Shape) with roadWheels a side, in the dupe's frame:
--- { plate = { pos, length, width, thickness }, wheels = { { pos, radius, mass } }, track = { tanktracktool fields },
--- ring = { pos, size, motor = { pos, size, teeth } }, trunnion = { pos, size, motor }, gyro = { pos } or nil,
--- crew = Chassis.Crew(parts, shape), drive = Chassis.Drivetrain(parts, shape) }.
--- The baseplate is the hull's floor: its top is the flat bottom, as long and wide as that bottom. tier (default 2)
--- decides the gyro; parts (Layout.Parts of the shape) seat the crew.
-- How far the gun dips before its breech meets the turret roof: why a low turret depresses its gun less (degrees, negative).
local function BreechDepression(shape, armament)
	if not armament then return ELEVATION_MIN end
	local calibre = armament.caliber
	local headroom = shape.TurY + shape.T.h - ROOF_ARMOUR - TW.Style.GunPivot(shape).y - calibre / 25.4
	local breech = math.max(BREECH_MIN, calibre * BREECH_PER_MM)
	return -math.floor(math.deg(math.asin(math.max(0, min(1, headroom / breech)))) * 2) / 2
end

--- The baseplate's thickness for its area: PLATE_THICKNESS, or thinner to keep an aluminium plate at PLATE_MASS_MAX.
function Chassis.PlateThickness(length, width)
	local mostThick = PLATE_MASS_MAX / (PLATE_DENSITY * LITRES_PER_CUBIC_INCH * length * width)
	return math.max(PLATE_MIN, min(PLATE_THICKNESS, math.floor(mostThick * 100) / 100))
end
Chassis.PLATE_MASS_MAX, Chassis.PLATE_DENSITY, Chassis.LITRES_PER_CUBIC_INCH = PLATE_MASS_MAX, PLATE_DENSITY, LITRES_PER_CUBIC_INCH

-- The track's fields (the track template's tanktracktool data) for a running gear: the track hangs from the plate's underside
-- (plateY) about the hull's middle z. Its origin is its parent (the baseplate) and its frame its own angles (the baseplate's):
-- x forward, y left, z up. Wheels hang from systemOffsetZ and reach down suspensionZ to the ground. forward puts the
-- sprocket's teeth on the wheel at the powerpack's end.
local function TrackFit(gear, middle, plateY, forward)
	local rear, front = gear.sprocketZ, gear.idlerZ
	return {
		wheelCount = #gear.roadZ + 2, -- the sprocket and idler are wheels too
		wheelRadius = gear.roadRadius,
		suspensionX = front - rear,
		suspensionY = 2 * gear.trackX,
		suspensionZ = IDLER_Y - GROUND,
		systemOffsetX = (front + rear) / 2 - middle,
		systemOffsetY = 0,
		systemOffsetZ = IDLER_Y - plateY,
		trackWidth = TRACK_WIDTH,
		-- return rollers under the upper run, their tops level with it: 3 on six road wheels (T-72), 4 on seven (Leopard 2)
		rollerCount = gear.rollers and math.max(ROLLERS_MIN, min(ROLLERS_MAX, #gear.roadZ - 3)) or 0,
		rollerRadius = ROLLER_RADIUS,
		rollerOffsetZ = gear.roadRadius - ROLLER_RADIUS,
		whnBodygroup = SprocketBodygroups(forward),
	}
end

-- Where a small part is clear of the crew, in the design frame (y up, z forward; the turret turns about x = 0, z = axisZ).
-- A part on the other side of the ring from a seat meets it at some bearing when their distances from the axis overlap.
local SEAT_WIDE = 12.4 -- half the widest seated model (sitpose.mdl)
local SEAT_TALL = { Sitting = 52, SittingMedium = 46, SittingSmall = 33 } -- their heights (.mdl)
local function SeatBox(member)
	local at, seated = member.seat, member.seated or Chassis.SEATED[1]
	return { x0 = at.x - SEAT_WIDE, x1 = at.x + SEAT_WIDE, y0 = at.y, y1 = at.y + SEAT_TALL[seated.id], z0 = at.z - seated.back, z1 = at.z + seated.front,
		turret = member.inTurret == true }
end

local function AxisReach(box, axisZ)
	local dx, dz = math.max(box.x0, -box.x1, 0), math.max(box.z0 - axisZ, axisZ - box.z1, 0)
	local farX, farZ = math.max(math.abs(box.x0), math.abs(box.x1)), math.max(math.abs(box.z0 - axisZ), math.abs(box.z1 - axisZ))
	return math.sqrt(dx * dx + dz * dz), math.sqrt(farX * farX + farZ * farZ)
end

local function Meets(a, b, axisZ)
	if min(a.y1, b.y1) - math.max(a.y0, b.y0) <= 1 then return false end
	if a.turret == b.turret then return min(a.x1, b.x1) - math.max(a.x0, b.x0) > 1 and min(a.z1, b.z1) - math.max(a.z0, b.z0) > 1 end
	local nearA, farA = AxisReach(a, axisZ)
	local nearB, farB = AxisReach(b, axisZ)
	return min(farA, farB) - math.max(nearA, nearB) > 1
end

--- The first of the candidate places { x, y, z } where a box of these half sizes meets nothing taken (the first when every
--- one does); the place is then taken.
local function Place(taken, candidates, half, turret, axisZ)
	local chosen, box
	for _, at in ipairs(candidates) do
		local try = { x0 = at.x - half.x, x1 = at.x + half.x, y0 = at.y - half.y, y1 = at.y + half.y, z0 = at.z - half.z, z1 = at.z + half.z, turret = turret }
		local free = true
		for _, other in ipairs(taken) do
			if Meets(try, other, axisZ) then free = false break end
		end
		if free then chosen, box = at, try break end
		if not chosen then chosen, box = at, try end
	end
	taken[#taken + 1] = box
	return chosen
end

--- plates (Plates.Mesh, optional) add the hull's clearance under the barrel to the gun's depression.
function Chassis.Spec(shape, roadWheels, tier, parts, class, plates)
	local toDupe = TW.Slabs.ToDupe
	local belly, flatRear, flatFront = Chassis.Belly(shape)
	if flatFront - flatRear < 1 then flatRear, flatFront = shape.z0, shape.z1 end -- a bottom with no flat run: the whole hull
	local length, width = flatFront - flatRear, 2 * shape.lowW
	local thickness = Chassis.PlateThickness(length, width)
	local plateY, middle = belly - thickness / 2, (flatRear + flatFront) / 2
	local plate = { pos = toDupe({ x = 0, y = plateY, z = middle }), length = length, width = width, thickness = thickness }

	local gear = Chassis.RunningGear(shape, roadWheels)
	local drive = Chassis.Drivetrain(parts, shape, shape.engine or Chassis.Engine(class, tier))
	local rear, front, firstRoad, lastRoad = gear.sprocketZ, gear.idlerZ, gear.roadZ[1], gear.roadZ[#gear.roadZ]
	local wheels = {}
	for _, side in ipairs({ 1, -1 }) do
		for _, z in ipairs({ lastRoad, firstRoad }) do
			wheels[#wheels + 1] = { pos = toDupe({ x = side * gear.trackX, y = GROUND + WHEEL_RADIUS, z = z }), radius = WHEEL_RADIUS,
				mass = WHEEL_MASS }
		end
	end

	local track = TrackFit(gear, middle, plateY, drive and drive.forward)

	-- The turret drives (ACF acf_turret): a horizontal ring on the hull roof at the turret's centre, as wide as the ring,
	-- carrying the turret; a vertical trunnion at the gun's pivot carrying the gun.
	-- Each drive has its motor beside it; one dual gyro steadies both.
	local turret, pivot = shape.T, TW.Style.GunPivot(shape)
	local armament = Chassis.Armament(parts, shape, class, tier)
	-- the elevation motor beside the gun's body (ACF disables one that overlaps the gun), a smaller motor where the body
	-- leaves little of ACF's reach along the trunnion's axis, under the gun where even ACF's smallest does not fit (across
	-- that axis ACF allows far more); MOTOR_HALF and MOTOR_HEIGHT: the motor model's radius and half length
	local gun = shape.gun or GUNS[class]
	local gunSide = armament and gun.side * armament.caliber / gun.base or 0
	local trunnionSize = math.max(TRUNNION_MIN, min(TRUNNION_MAX, shape.mant))
	local motorSize = math.max(0.5, min(1.5, trunnionSize / 12, (MOTOR_REACH - 1 - gunSide) / MOTOR_HALF))
	local besideAt = armament and gunSide + MOTOR_HALF * motorSize + 1 or MOTOR_OFFSET
	local motorAt = besideAt <= MOTOR_REACH and { x = pivot.x + math.max(MOTOR_OFFSET, besideAt), y = pivot.y - 3, z = pivot.z }
		or { x = pivot.x, y = pivot.y - gun.below * armament.caliber / gun.base - MOTOR_HEIGHT * motorSize - 1, z = pivot.z }
	local ringSize = math.max(RING_MIN, min(RING_MAX, 2 * turret.rw))
	local ring = {
		pos = toDupe({ x = 0, y = shape.TurY, z = turret.zc }),
		size = ringSize,
		motor = { pos = toDupe({ x = MOTOR_OFFSET, y = shape.TurY - RING_MOTOR_DROP, z = turret.zc }), size = math.max(0.5, min(2, ringSize / 55)),
			teeth = RING_MOTOR_TEETH },
	}
	-- the barrel never meets the hull: ACF's drive has one limit for every bearing, so the worst bearing sets it, and where
	-- no depression is left all round the ring is held to the bearings that have it
	local clear = ELEVATION_MIN
	if plates then
		clear = TW.Kit.Depression(shape, plates)
		if clear > DEPRESSION_LEAST then
			local arc = TW.Kit.Traverse(shape, plates, -DEPRESSION_LEAST)
			if arc >= TRAVERSE_LEAST then ring.arc, clear = arc, TW.Kit.Depression(shape, plates, arc) end
		end
	end
	local depression = math.max(ELEVATION_MIN, BreechDepression(shape, armament), clear)
	if clear <= DEPRESSION_LEAST then depression = min(DEPRESSION_LEAST, depression) else depression = clear end
	local trunnion = {
		pos = toDupe(pivot),
		depression = depression,
		size = trunnionSize,
		motor = { pos = toDupe(motorAt), size = motorSize,
			teeth = GUN_MOTOR_TEETH },
	}
	local crew = Chassis.Crew(parts, shape)
	local taken, axisZ = {}, turret.zc
	for _, member in ipairs(crew) do taken[#taken + 1] = SeatBox(member) end
	local zc, deck = turret.zc, shape.TurY
	-- the traverse motor: under the ring, on the axis where it sweeps least
	local ringScale = ring.motor.size
	local ringAt = {}
	for _, at in ipairs({ { 0, RING_MOTOR_DROP }, { 0, 8 }, { 0, 12 }, { MOTOR_OFFSET, RING_MOTOR_DROP }, { -MOTOR_OFFSET, RING_MOTOR_DROP } }) do
		ringAt[#ringAt + 1] = { x = at[1], y = deck - at[2], z = zc }
	end
	ringAt = Place(taken, ringAt, { x = MOTOR_HALF * ringScale, y = MOTOR_HEIGHT * ringScale, z = MOTOR_HALF * ringScale }, true, axisZ)
	ring.motor.pos = toDupe(ringAt)
	-- the elevation motor: beside the gun, else lower, else under it
	local under = pivot.y - (armament and gun.below * armament.caliber / gun.base or 0) - MOTOR_HEIGHT * motorSize - 1
	-- every place stays beside the gun's body or under it (ACF disables a motor that overlaps the gun)
	local beside = armament and gunSide + MOTOR_HALF * motorSize or 0
	local gunPlaces = {}
	for _, at in ipairs({ motorAt, { x = -motorAt.x, y = motorAt.y, z = motorAt.z }, { x = motorAt.x, y = motorAt.y - 5, z = motorAt.z },
		{ x = pivot.x, y = under, z = pivot.z }, { x = motorAt.x, y = motorAt.y, z = motorAt.z - 8 }, { x = pivot.x, y = under, z = pivot.z - 8 },
		{ x = motorAt.x, y = motorAt.y + 6, z = motorAt.z }, { x = motorAt.x, y = motorAt.y + 6, z = motorAt.z - 14 }, { x = -motorAt.x, y = motorAt.y + 10, z = motorAt.z - 14 },
		-- a motor under the gun may sit back toward the ring or deeper, off the hull crew's heads
		{ x = pivot.x, y = under, z = pivot.z - 14 }, { x = pivot.x, y = under, z = pivot.z - 20 }, { x = pivot.x, y = under - 6, z = pivot.z - 14 },
		{ x = pivot.x, y = under - 6, z = pivot.z } }) do
		-- and within ACF's reach of the trunnion
		local across = math.sqrt((at.y - pivot.y) ^ 2 + (at.z - pivot.z) ^ 2)
		if (math.abs(at.x - pivot.x) >= beside or at.y <= under + 1e-6) and (at == motorAt or across <= trunnionSize * 0.6 + 12 + motorSize * 7.5) then gunPlaces[#gunPlaces + 1] = at end
	end
	local gunAt = Place(taken, gunPlaces,
		{ x = MOTOR_HALF * motorSize, y = MOTOR_HEIGHT * motorSize, z = MOTOR_HALF * motorSize }, true, axisZ)
	trunnion.motor.pos = toDupe(gunAt)
	-- a hull crewman the gun's motor still swings into takes the low seated model, under its circle
	for i, member in ipairs(crew) do
		if not member.inTurret and Meets(taken[#taken], taken[i], axisZ) then
			member.seated = Chassis.SEATED[#Chassis.SEATED]
			taken[i] = SeatBox(member)
		end
	end
	local gyro
	if (tier or GYRO_TIER) >= GYRO_TIER then
		local below = ringAt.y - MOTOR_HEIGHT * ringScale - GYRO_HALF.y - 0.5
		gyro = { pos = toDupe(Place(taken, { { x = 0, y = below, z = zc }, { x = 0, y = below - 5, z = zc }, { x = -MOTOR_OFFSET, y = deck + 4, z = zc }, { x = 0, y = deck - 24, z = zc },
			{ x = 0, y = deck + 4, z = zc - 14 }, { x = 0, y = below, z = zc - 14 } }, GYRO_HALF, true, axisZ)) }
	end
	-- a hull gunner's screen: above and ahead of the eye, inside ACF's view cone, clear of the other seats
	local screen
	for _, member in ipairs(crew) do
		if member.role == "Gunner" and not member.inTurret then
			local seated = member.seated or Chassis.SEATED[1]
			local places = {}
			for _, at in ipairs({ { SCREEN_AHEAD, SCREEN_UP }, { SCREEN_AHEAD, 34 }, { 26, 34 }, { 26, 40 }, { 16, 26 }, { 32, 40 }, { 40, 44 }, { 30, 36, 18 }, { 30, 36, -18 }, { 48, 52 } }) do
				places[#places + 1] = { x = member.seat.x + (at[3] or 0), y = member.seat.y + seated.eyeZ + at[2], z = member.seat.z + seated.eyeY + at[1] }
			end
			screen = { pos = toDupe(Place(taken, places, SCREEN_HALF, false, axisZ)) }
		end
	end
	return { plate = plate, wheels = wheels, track = track, ring = ring, trunnion = trunnion, gyro = gyro, crew = crew, screen = screen,
		drive = drive, armament = armament }
end

--- The move from a packed design's frame (Pack.Design) to the generator's: dy puts its wheels on the ground at GROUND (the
--- packer placed them), dz centres the vehicle on its running gear, midway between the first and last road wheel. Returns
--- { dy, dz, move = function(p) -> { x, y, z } } with move taking a pack-frame point.
function Chassis.FromPack(design)
	local wheels = design.wheels
	local dy = GROUND + WHEEL_RADIUS - wheels[1].y
	local first, last = wheels[1].z, wheels[1].z
	for _, wheel in ipairs(wheels) do first, last = min(first, wheel.z), math.max(last, wheel.z) end
	local dz = -(first + last) / 2
	return { dy = dy, dz = dz, move = function(p) return { x = p.x, y = p.y + dy, z = p.z + dz } end }
end

-- The lowest, highest corner of a body's faces (pack frame): { x, y, z } each.
local function CornerBounds(body)
	local lo, hi = { x = math.huge, y = math.huge, z = math.huge }, { x = -math.huge, y = -math.huge, z = -math.huge }
	for _, face in ipairs(body.faces) do
		for _, corner in ipairs(face.corners) do
			lo.x, lo.y, lo.z = math.min(lo.x, corner.x), math.min(lo.y, corner.y), math.min(lo.z, corner.z)
			hi.x, hi.y, hi.z = math.max(hi.x, corner.x), math.max(hi.y, corner.y), math.max(hi.z, corner.z)
		end
	end
	return lo, hi
end

-- The largest rectangle (x0, x1, z0, z1, centred on the polygon's middle x) inside a shell's flat bottom face, in the moved
-- frame: the bottom is chamfered (six or eight sides), so the inner box's rectangle would poke out past it. nil with no flat bottom.
local FLOOR_STEPS = 64
local function FloorRect(shell, move)
	local poly = {}
	for _, face in ipairs(shell.faces) do
		if face.normal and face.normal.y < -0.99 then
			for i, corner in ipairs(face.corners) do local m = move(corner) poly[i] = { x = m.x, z = m.z } end
			break
		end
	end
	if #poly < 3 then return nil end
	local xLo, xHi = math.huge, -math.huge
	for _, p in ipairs(poly) do xLo, xHi = math.min(xLo, p.x), math.max(xHi, p.x) end
	local cx = (xLo + xHi) / 2
	-- the polygon's z run along the line x = at (convex: one run), or nil off it
	local function Run(at)
		local lo, hi = math.huge, -math.huge
		for i = 1, #poly do
			local a, b = poly[i], poly[i % #poly + 1]
			if (a.x - at) * (b.x - at) <= 0 then
				if math.abs(b.x - a.x) < 1e-9 then
					lo, hi = math.min(lo, a.z, b.z), math.max(hi, a.z, b.z)
				else
					local z = a.z + (b.z - a.z) * (at - a.x) / (b.x - a.x)
					lo, hi = math.min(lo, z), math.max(hi, z)
				end
			end
		end
		if lo > hi then return nil end
		return lo, hi
	end
	local best
	for step = 1, FLOOR_STEPS do
		local half = (xHi - cx) * step / FLOOR_STEPS
		local loA, hiA = Run(cx - half)
		local loB, hiB = Run(cx + half)
		if loA and loB then
			local lo, hi = math.max(loA, loB), math.min(hiA, hiB)
			if hi > lo and (not best or 2 * half * (hi - lo) > best.area) then
				best = { x0 = cx - half, x1 = cx + half, z0 = lo, z1 = hi, area = 2 * half * (hi - lo) }
			end
		end
	end
	return best
end

-- The catalogue entry with this id, or nil.
local function Entry(list, id)
	for _, entry in ipairs(list or {}) do if entry.id == id then return entry end end
	return nil
end

--- The generator's spec for a packed design (Pack.Design's result), in the dupe frame: the shape Chassis.Spec gives, plus
--- what the builders learn from a packed design: facing on parts, the screen, the trunnion's elevation, the armament's
--- crates and loader. Pure. Returns nil, why when a part the dupe needs is missing, or the gearbox faces across the hull
--- (no final drive sign).
function Chassis.SpecOf(design)
	local byName, hull, turret = design.byName, design.hull, design.turret
	if not (byName and hull and turret and byName.engine and byName.gearbox and byName.gun) then return nil, "the design lacks an engine, a gearbox or a gun" end
	local gearFacing = byName.gearbox.facing
	if gearFacing ~= "front" and gearFacing ~= "rear" then return nil, "the gearbox faces " .. tostring(gearFacing) .. ", not along the hull" end
	local catalogue = TW.Toolkit
	local move = Chassis.FromPack(design).move
	local toDupe = TW.Slabs.ToDupe
	local function Dupe(p) return toDupe(move(p)) end
	local function At(part) return Dupe(part.origin) end

	-- plate: its top at the hull shell's lowest outer point, the largest rectangle inside the shell's flat bottom (the inner box's
	-- when the shell has none); the track hangs from its middle
	local inner = hull.inner
	local floor = FloorRect(hull.shell, move)
	local midZ = floor and (floor.z0 + floor.z1) / 2 or move({ x = 0, y = 0, z = (inner.min.z + inner.max.z) / 2 }).z
	local shellLo, shellHi = CornerBounds(hull.shell)
	local length = floor and floor.z1 - floor.z0 or inner.max.z - inner.min.z
	local width = floor and floor.x1 - floor.x0 or inner.max.x - inner.min.x
	local thickness = Chassis.PlateThickness(length, width)
	local plateY = move(shellLo).y - thickness / 2
	local plateX = floor and (floor.x0 + floor.x1) / 2 or (inner.min.x + inner.max.x) / 2
	local plate = { pos = toDupe({ x = plateX, y = plateY, z = midZ }), length = length, width = width, thickness = thickness }

	local wheels = {}
	for _, wheel in ipairs(design.wheels) do wheels[#wheels + 1] = { pos = Dupe(wheel), radius = WHEEL_RADIUS, mass = WHEEL_MASS } end

	-- track: the running gear of the hull's outer shell (the generator's own stub of it), six road wheels a side
	local lowW = math.max(-shellLo.x, shellHi.x)
	local stub = { z0 = move(shellLo).z, z1 = move(shellHi).z, lowW = lowW, W = lowW + TRACK_GAP + TRACK_WIDTH, bigWheels = false }
	local gear = Chassis.RunningGear(stub, 6)
	local engine, gearbox = byName.engine, byName.gearbox
	local forward = gearbox.box.max.z > (inner.min.z + inner.max.z) / 2
	local track = TrackFit(gear, midZ, plateY, forward)

	-- the turret drives: the ring and the trunnion, each with its motor, the trunnion's elevation from the turret's arc
	local ringMotor, trunnionMotor
	for _, part in ipairs(design.parts) do
		if part.kind == "motor" and part.acf.drives == "ring" then ringMotor = part end
		if part.kind == "motor" and part.acf.drives == "trunnion" then trunnionMotor = part end
	end
	if not (ringMotor and trunnionMotor) then return nil, "the design lacks a ring or a trunnion motor" end
	local function MotorOf(part) return { pos = At(part), size = part.acf.size, teeth = part.acf.teeth, type = part.acf.type, facing = part.facing } end
	local ring = { pos = Dupe(turret.ring.pos), size = turret.ring.size, motor = MotorOf(ringMotor) }
	local trunnion = { pos = Dupe(turret.trunnion.pos), size = turret.trunnion.size, depression = -turret.arc.down, elevation = turret.arc.up,
		motor = MotorOf(trunnionMotor) }
	local gyro = byName.gyro and { pos = At(byName.gyro), facing = byName.gyro.facing } or nil

	-- crew: each crew part with its catalogue model; the screen a hull gunner aims through
	local crew = {}
	for _, part in ipairs(design.parts) do
		if part.kind == "crew" then
			local model = Entry(catalogue.crew_models, part.modelId)
			if not model then return nil, "no catalogue crew model " .. tostring(part.modelId) end
			crew[#crew + 1] = { role = part.role, pos = At(part), inTurret = part.mount == "turret", facing = part.facing,
				seated = { id = model.id, model = model.model } }
		end
	end
	local screen = byName.screen and { pos = At(byName.screen), facing = byName.screen.facing } or nil

	-- drive: the engine (its catalogue entry), the gearbox (its final drive sign follows its facing) and the fuel tanks
	local kind = Entry(catalogue.engines, engine.acf.id)
	if not kind then return nil, "no catalogue engine " .. tostring(engine.acf.id) end
	local drive = {
		forward = forward,
		engine = { pos = At(engine), facing = engine.facing, kind = { type = "ACF.Engines." .. kind.id, model = kind.model, torque = kind.torque,
			idle = kind.idle, limit = kind.redline, fuel = kind.fuel and kind.fuel[1] or "Diesel" } },
		gearbox = { pos = At(gearbox), facing = gearFacing, scale = gearbox.acf.scale },
		fuel = {},
	}
	for _, part in ipairs(design.parts) do
		if part.kind == "fuel" then
			drive.fuel[#drive.fuel + 1] = { pos = At(part), facing = part.facing, x = part.acf.x, y = part.acf.y, z = part.acf.z, fuelType = part.acf.fuelType }
		end
	end

	-- armament: the gun, its round (from its class's weapon), every crate of the packed design, and the autoloader if any
	local gunPart = byName.gun
	local gunEntry = Entry(catalogue.guns, gunPart.acf.id)
	if not gunEntry then return nil, "no catalogue gun " .. tostring(gunPart.acf.id) end
	local weapon = "ACF.Guns." .. gunPart.acf.id
	local need = design.choice and design.choice.need -- a packed tank must get through what its own front stops
	local round, pick = RoundFor(weapon, gunPart.acf.caliber, need and need.ke or TW.Rounds and (TW.Rounds.Threat("tank", 2)))
	local crates = {}
	for _, part in ipairs(design.parts) do
		if part.kind == "ammo" then
			crates[#crates + 1] = { pos = At(part), facing = part.facing, mount = part.mount, shape = part.acf.shape, x = part.acf.x, y = part.acf.y,
				z = part.acf.z, rounds = part.acf.rounds, roundLength = part.acf.roundLength, stage = part.acf.stage }
		end
	end
	local loader
	if byName.autoloader then
		local auto = byName.autoloader
		loader = { pos = At(auto), facing = auto.facing, mount = auto.mount, caliber = auto.acf.caliber, length = auto.acf.length, model = catalogue.turret.autoloader.model }
	end
	local armament = { weapon = weapon, caliber = gunPart.acf.caliber, round = round, pick = pick, model = gunEntry.model, pos = At(gunPart), facing = gunPart.facing,
		crates = crates, loader = loader }

	return { plate = plate, wheels = wheels, track = track, ring = ring, trunnion = trunnion, gyro = gyro, crew = crew, screen = screen,
		drive = drive, armament = armament }
end

-- Game only from here: Vectors, Angles and the template's file.

local NORTH = Angle and Angle(0, 90, 0) -- the baseplate's local x is the vehicle's forward
local SOUTH = Angle and Angle(0, -90, 0) -- facing the vehicle's rear
-- The dupe angle of each facing (where an entity's local +x points), as data. front and rear are today's NORTH and SOUTH; right
-- is today's crew angle (a crewman whose model faces right looks forward).
local FACING_ANGLE = { front = Angle and Angle(0, 90, 0), rear = Angle and Angle(0, -90, 0), left = Angle and Angle(0, 180, 0),
	right = Angle and Angle(0, 0, 0) }
Chassis.FACING_ANGLE = FACING_ANGLE
-- The angle for a facing, or the fallback when the spec gives none (today's builders).
local function Turn(facing, fallback)
	return facing and FACING_ANGLE[facing] or fallback
end
local function Vec(p) return Vector(p.x, p.y, p.z) end
local function Physics(pos, ang) return { [0] = { Pos = pos, Angle = ang } } end
local function Invisible() return { Color = { r = 255, g = 255, b = 255, a = 0 }, RenderMode = 1 } end

local TrackTemplate -- the template's track entity, read once
local function ReadTrackTemplate()
	if TrackTemplate ~= nil then return TrackTemplate or nil end
	TrackTemplate = false
	local raw = file.Read(Chassis.TRACK_TEMPLATE, "GAME")
	local dupe = raw and TW.Codec.Decode(raw)
	for _, ent in pairs(dupe and dupe.Entities or {}) do
		if ent.Class == "sent_tanktracks_auto" then TrackTemplate = ent break end
	end
	return TrackTemplate or nil
end

local function Baseplate(plate)
	return {
		Class = "acf_baseplate",
		Model = "models/holograms/cube.mdl",
		PhysicsObjects = Physics(Vec(plate.pos), NORTH),
		ACF_UserData = {
			BaseplateType = { Type = "ACF.Baseplates.GroundVehicle", Data = {} },
			Length = plate.length, Width = plate.width, Thickness = plate.thickness,
			AlreadyHasSeat = false, DisableAltE = false, NetworkOptimization = true, UnfreezeOnEntry = false,
		},
		-- stock look, like every part a player can see; it carries the side's flag (tw_flag, sh_bare.lua)
		EntityMods = { ACF_ArmorMesh = { Materials = { PLATE_MATERIAL } }, tw_flag = { true } },
		BuildDupeInfo = {},
	}
end

local function Wheel(wheel)
	return {
		Class = "prop_physics",
		Model = "models/hunter/misc/sphere1x1.mdl",
		PhysicsObjects = Physics(Vec(wheel.pos), Angle(0, 0, 0)),
		CollisionGroup = COLLISION_GROUP_WORLD, -- the wheels touch the world only, as in the public dupes
		BoneMods = { [0] = { physprops = { GravityToggle = true, Material = "jeeptire" } } },
		EntityMods = {
			MakeSphericalCollisions = { enabled = true, radius = wheel.radius, noradius = wheel.radius, mass = wheel.mass,
				obbcenter = Vector(0, 0, 0), renderoffset = Vector(0, 0, 0), isrenderoffset = 0 },
			colour = Invisible(),
			mass = { Mass = wheel.mass },
		},
		BuildDupeInfo = {},
	}
end

-- The template's track wears its author's paint: every colour goes back to white, its style and materials stay.
local WHITE_TEXT = "255 255 255 255"
function Chassis.StockTrack(data)
	for field, value in pairs(data) do
		if tostring(field):find("Color$") then
			if istable(value) then for i in pairs(value) do value[i] = WHITE_TEXT end else data[field] = WHITE_TEXT end
		end
	end
	return data
end

local function Track(fit, platePos) -- stock: the template's own wheels and links
	local template = ReadTrackTemplate()
	if not template then return nil end
	local ent = table.Copy(template)
	local data = ent.EntityMods.tanktracktool.data
	for field, value in pairs(fit) do data[field] = value end
	for i = 1, 2 do if data.whnWidth then data.whnWidth[i] = END_WHEEL_WIDTH end end -- wheels 1 and 2 are the sprocket and idler
	Chassis.StockTrack(data)
	ent.EntityMods.tanktracktool.links = {}
	ent.PhysicsObjects = Physics(Vec(platePos), NORTH)
	ent.BuildDupeInfo = { DupeParentID = 1 }
	return ent
end

local function Axis(wheelId)
	return {
		Type = "Axis",
		Entity = { { Index = wheelId, Bone = 0, LPos = Vector(0, 0, 0) }, { Index = 1, Bone = 0, LPos = Vector(0, 0, 0) } },
		LPos1 = Vector(0, 0, 0), LPos2 = Vector(0, 0, 0),
		LocalAxis = Vector(1, 0, 0), -- across the vehicle, in the wheel's frame
		forcelimit = 0, torquelimit = 0, friction = 0, nocollide = 0,
	}
end

-- An ACF turret drive, invisible, as the public dupes write one: Turret-H (ring) or Turret-V (trunnion).
local function TurretDrive(drive, kind, minDeg, maxDeg, parentId)
	return {
		Class = "acf_turret",
		Model = kind == "Horizontal" and "models/acf/core/t_ring.mdl" or "models/acf/core/t_trun.mdl",
		PhysicsObjects = Physics(Vec(drive.pos), NORTH),
		ACF_UserData = {
			Turret = { Type = "ACF.Turrets.Drive." .. kind, Data = {} },
			RingSize = drive.size, MinDeg = minDeg, MaxDeg = maxDeg, MaxSpeed = 0, OnAngle = 15, Stroke = 24,
		},
		EntityMods = {},
		BuildDupeInfo = { DupeParentID = parentId },
	}
end

-- An invisible ACF component (motor, gyro, engine, gearbox, fuel tank) parented to parentId.
local function Component(class, model, pos, ang, userData, parentId)
	return {
		Class = class,
		Model = model,
		PhysicsObjects = Physics(Vec(pos), ang),
		ACF_UserData = userData,
		EntityMods = {},
		BuildDupeInfo = { DupeParentID = parentId },
	}
end

local MOTOR_MODELS = { Electric = "models/acf/core/t_drive_e.mdl", Hydraulic = "models/acf/core/t_drive_h.mdl" }
local function Motor(motor, parentId)
	local kind = motor.type or "Electric"
	return Component("acf_turret_motor", MOTOR_MODELS[kind], motor.pos, Turn(motor.facing, NORTH),
		{ Motor = { Type = "ACF.Turrets.Motor." .. kind, Data = {} }, CompSize = motor.size, Teeth = motor.teeth }, parentId)
end

-- A gunner seated in the hull aims the turret through a Remote Turret Controller (ACF acf_turret_controller): a screen
-- in front of the gunner (within ACF's 60 degree view cone, in sight, sharing the gunner's parent), linked to the gunner.
-- Without it ACF grants a hull gunner the turret ring but not the gun's elevation drive (turret_aim_control).
local function RemoteScreen(member, crewId, screen)
	if screen then -- a packed design's screen: where the design put it
		return Component("acf_turret_controller", "models/props_c17/tv_monitor01.mdl", screen.pos, Turn(screen.facing, Angle(0, -90, 0)),
			{ Controller = { Type = "ACF.Turrets.Controller.Remote", Data = {} }, Crew = crewId }, 1)
	end
	local seated = member.seated or Chassis.SEATED[1]
	local pos = { x = member.pos.x, y = member.pos.y + seated.eyeY + SCREEN_AHEAD, z = member.pos.z + seated.eyeZ + SCREEN_UP }
	return Component("acf_turret_controller", "models/props_c17/tv_monitor01.mdl", pos, Angle(0, -90, 0),
		{ Controller = { Type = "ACF.Turrets.Controller.Remote", Data = {} }, Crew = crewId }, 1)
end

-- A seated ACF crew member, invisible, facing forward as the public dupes seat them. targets: what it works (dupe ids).
local function Crew(member, parentId, targets)
	return {
		Class = "acf_crew",
		Model = (member.seated or Chassis.SEATED[1]).model,
		PhysicsObjects = Physics(Vec(member.pos), Turn(member.facing, Angle(0, 0, 0))),
		ACF_UserData = {
			CrewTypeID = member.role, CrewModelID = (member.seated or Chassis.SEATED[1]).id, CrewPoseID = "", CrewPriority = 1,
			ReplaceOthers = true, ReplaceSelf = true, ReplacedOnlyLower = false, UseAnimation = false,
			CrewPlayerModel = "models/player/dod_german.mdl", CrewPlayerModelBodygroups = "", CrewPlayerModelSkin = 0,
			Targets = targets,
		},
		EntityMods = {},
		BuildDupeInfo = { DupeParentID = parentId },
	}
end

-- The drivetrain's entities, appended to entities: engine -> CVT -> wheels (dupe ids), and the fuel tanks, which the
-- engine finds through their shared parent (the baseplate). Returns the CVT's dupe id. The CVT is the public IFV's (gear 1 forward at the CVT's
-- own ratio, gear 2 reverse at REVERSE_RATIO) with that IFV's overall ratio (its CVT times its side boxes' 0.1) as the final drive.
local function AddDrivetrain(entities, drive, wheelIds)
	local facing = drive.forward and SOUTH or NORTH -- the engine's output end and the gearbox's input toward each other
	-- ACF signs wheel torque by the gearbox's right, so the two facings turn the wheels opposite ways: a gearbox facing
	-- south (a nose powerpack) drives forward on a negative final drive, one facing north on a positive one. The sign
	-- turns every gear, reverse too, as the public IFV's mirrored side boxes (final drives 0.1 and -0.1) do.
	local engine = drive.engine.kind
	local range = engine.limit - engine.idle
	local minRPM, maxRPM = engine.idle + range * BAND_LOW, engine.idle + range * BAND_HIGH
	local finalDrive = FINAL_DRIVE * FINAL_RPM / maxRPM -- the same top speed from any engine's band
	-- the final drive is negative for a gearbox facing the rear; a gearbox given no facing follows drive.forward
	local backward = drive.forward
	if drive.gearbox.facing then backward = drive.gearbox.facing == "rear" end
	entities[#entities + 1] = Component("acf_gearbox", "models/engines/transaxial_s.mdl", drive.gearbox.pos, Turn(drive.gearbox.facing, facing), {
		Gearbox = { Type = "ACF.Gearboxes.CVT-T", Data = {} }, GearboxScale = drive.gearbox.scale, GearboxRealisticRatio = true, GearAmount = 2,
		Gears = { 0.01, -REVERSE_RATIO }, Reverse = -REVERSE_RATIO, ShiftPoints = {}, FinalDrive = backward and -finalDrive or finalDrive,
		MinRPM = math.floor(minRPM), MaxRPM = math.floor(maxRPM), DualClutch = true, Wheels = wheelIds }, 1)
	local gearboxId = #entities
	entities[#entities + 1] = Component("acf_engine", engine.model, drive.engine.pos, Turn(drive.engine.facing, facing),
		{ Engine = { Type = engine.type, Data = {} }, Gearboxes = { gearboxId } }, 1)
	for _, tank in ipairs(drive.fuel) do
		entities[#entities + 1] = Component("acf_fueltank", "models/acf/core/s_fuel.mdl", tank.pos, Turn(tank.facing, NORTH), {
			Shape = { Type = "ACF.ContainerShapes.Box", Data = {} }, FuelType = { Type = "ACF.FuelTypes." .. (tank.fuelType or engine.fuel), Data = {} },
			FuelSizeX = tank.x or tank.length, FuelSizeY = tank.y or tank.width, FuelSizeZ = tank.z or tank.height, FuelPriority = 1 }, 1)
	end
	return gearboxId
end

local ACROSS = Angle and Angle(0, 0, 0) -- a crate's local x (along its rounds) across the hull

-- A packed design's ammunition (armament.crates), appended to entities: one acf_ammo per crate, parented by its mount (hull to
-- entity 1, turret to the ring, gun to the trunnion), with the rounds, shape and stage the design gives. Every stage 1 crate is
-- linked to the gun; stage 2 crates stay unlinked (ACF restocks a first-stage crate from later stages). The autoloader, when the
-- design has one, takes the cassettes on its own mount (ACF links only a crate that shares its parent).
local function AddPackedAmmo(entities, armament, weapon, gunId, ringId, trunnionId)
	local parents = { hull = 1, turret = ringId, gun = trunnionId }
	local linked, cassettes = {}, {}
	for _, crate in ipairs(armament.crates) do
		local round = RoundData(armament, crate.roundLength)
		local rounds, counts = Chassis.CrateRounds(armament, round, crate.roundLength, crate.rounds)
		entities[#entities + 1] = Component("acf_ammo", "models/holograms/hq_rcube_thin.mdl", crate.pos, Turn(crate.facing, ACROSS), {
			Weapon = weapon, AmmoType = round, Rounds = rounds, RoundCounts = counts, AmmoStage = crate.stage or 1,
			Shape = { Type = crate.shape == "Cassette" and "ACF.ContainerShapes.Cassette" or "ACF.ContainerShapes.Box", Data = {} }, HexPacking = false,
			CrateProjectilesX = crate.x, CrateProjectilesY = crate.y, CrateProjectilesZ = crate.z }, parents[crate.mount] or ringId)
		local id = #entities
		if (crate.stage or 1) == 1 then linked[#linked + 1] = id end
		if crate.shape == "Cassette" and armament.loader and crate.mount == armament.loader.mount then cassettes[#cassettes + 1] = id end
	end
	entities[gunId].ACF_UserData.Crates = linked
	if armament.loader then -- the autoloader takes the case, wider than the bore, and the whole round, from its cassettes
		local loader = armament.loader
		entities[#entities + 1] = Component("acf_autoloader", loader.model, loader.pos, Turn(loader.facing, NORTH), {
			AutoloaderCaliber = loader.caliber, AutoloaderLength = loader.length, Gun = gunId, AmmoCrates = cassettes }, parents[loader.mount] or trunnionId)
	end
	return gunId
end

-- The coaxial gun, its belt box and their link, appended to entities on the trunnion. Returns the gun's dupe id.
local function AddCoax(entities, coax, trunnionId)
	local weapon = { Type = coax.weapon, Data = { Caliber = coax.caliber } }
	entities[#entities + 1] = Component("acf_gun", coax.model, coax.pos, NORTH, { Weapon = weapon, BreechIndex = 1 }, trunnionId)
	local gunId, crate = #entities, coax.crate
	local round = RoundData(coax, crate.length)
	entities[#entities + 1] = Component("acf_ammo", "models/holograms/hq_rcube_thin.mdl", crate.pos, ACROSS, {
		Weapon = weapon, AmmoType = round, Rounds = { round }, RoundCounts = { crate.along * crate.across * crate.high }, AmmoStage = 1,
		Shape = { Type = "ACF.ContainerShapes.Box", Data = {} }, HexPacking = false,
		CrateProjectilesX = crate.along, CrateProjectilesY = crate.across, CrateProjectilesZ = crate.high }, trunnionId)
	entities[gunId].ACF_UserData.Crates = { #entities }
	return gunId
end

-- The main gun and its crate, appended to entities: the gun on the trunnion, the crate on the ring (or the trunnion, a
-- belt box), the gun linked to it.
-- Returns the gun's dupe id.
local function AddArmament(entities, armament, ringId, trunnionId)
	local weapon = { Type = armament.weapon, Data = { Caliber = armament.caliber } }
	entities[#entities + 1] = Component("acf_gun", armament.model, armament.pos, Turn(armament.facing, NORTH), { Weapon = weapon, BreechIndex = 1 }, trunnionId)
	local gunId = #entities
	if armament.crates then return AddPackedAmmo(entities, armament, weapon, gunId, ringId, trunnionId) end
	local function AddCrate(crate, parentId)
		-- a round as long as the crate allows; ACF's defaults are the shortest round with no propellant
		local round = RoundData(armament, crate.length)
		local rounds, counts = Chassis.CrateRounds(armament, round, crate.length, crate.rounds or crate.along * crate.across * crate.high)
		entities[#entities + 1] = Component("acf_ammo", "models/holograms/hq_rcube_thin.mdl", crate.pos, (crate.alongHull or crate.autoload) and NORTH or ACROSS, {
			Weapon = weapon, AmmoType = round, Rounds = rounds, RoundCounts = counts, AmmoStage = crate.stage or 1,
			Shape = { Type = crate.autoload and "ACF.ContainerShapes.Cassette" or "ACF.ContainerShapes.Box", Data = {} }, HexPacking = false,
			CrateProjectilesX = crate.along, CrateProjectilesY = crate.across, CrateProjectilesZ = crate.high }, parentId)
		return #entities
	end
	local crate = armament.crate
	local crateId = AddCrate(crate, crate.onGun and trunnionId or ringId)
	entities[gunId].ACF_UserData.Crates = { crateId }
	if armament.hullCrate then -- on the baseplate, entity 1
		table.insert(entities[gunId].ACF_UserData.Crates, AddCrate(armament.hullCrate, 1))
	end
	if armament.magazine then AddCrate(armament.magazine, ringId) end -- not linked: it feeds the ready cassette, not the gun
	if armament.loader then -- the autoloader takes the case, wider than the bore, and the whole round
		entities[#entities + 1] = Component("acf_autoloader", "models/acf/autoloader_tractorbeam.mdl", armament.loader, NORTH, {
			AutoloaderCaliber = math.max(60, min(280, armament.caliber * LOADER_BORE)), AutoloaderLength = math.max(1, min(LOADER_MAX, crate.length * CM_PER_INCH)),
			Gun = gunId, AmmoCrates = { crateId } }, trunnionId)
	end
	return gunId
end

-- A guided missile launcher on the gun's mount (the recipe's Missile, from Chassis.MISSILES): the rack outside the
-- turret's right side, its reload crate in an armoured bin on the left, and the laser computer above the roof, whose dot the missiles
-- home on. Returns the rack's and the computer's dupe ids.
local RACK_OUT, ROOF_CLEAR = 16, 10
-- The reload crate's bin: six thin RHA plates around the crate (half extents in the dupe's frame: across, along, up),
-- so it is never a box of rounds hanging in the open beside the turret.
local BIN_HALF, BIN_WALL = { 22, 34, 7 }, 0.6
local function MissileBin(centre)
	local half, convexes, materials = BIN_HALF, {}, {}
	for axis = 1, 3 do
		for _, side in ipairs({ -1, 1 }) do
			local lo, hi = { -half[1] - BIN_WALL, -half[2] - BIN_WALL, -half[3] - BIN_WALL }, { half[1] + BIN_WALL, half[2] + BIN_WALL, half[3] + BIN_WALL }
			if side > 0 then lo[axis] = half[axis] else hi[axis] = -half[axis] end
			local points = {}
			for _, x in ipairs({ lo[1], hi[1] }) do
				for _, y in ipairs({ lo[2], hi[2] }) do
					for _, z in ipairs({ lo[3], hi[3] }) do points[#points + 1] = { x, y, z } end
				end
			end
			convexes[#convexes + 1], materials[#materials + 1] = points, "RHA"
		end
	end
	return { part = "turret", origin = { x = centre.x, y = centre.y, z = centre.z }, convexes = convexes, materials = materials }
end

local function AddMissiles(entities, missile, shape, trunnionId, ringId)
	local turret = shape.T
	local weapon = { Type = missile.id, Data = { Caliber = missile.caliber, Fuze = { Type = "ACF.Missiles.Fuze.Contact", Data = { ArmingDelay = 0.5 } },
		Guidance = { Type = "ACF.Missiles.Guidance.Laser", Data = {} } } }
	local round = { Type = "ACF.Ammunition.HEAT", Data = { StandoffRatio = missile.standoff, LinerAngleRatio = missile.liner,
		RoundLength = missile.length, PropellantScale = 1 } } -- with no length or propellant the missile drops off its rail
	local function At(x, up) return TW.Slabs.ToDupe({ x = x, y = shape.TurY + up, z = turret.zc }) end
	local side = turret.rw + RACK_OUT
	entities[#entities + 1] = Component("acf_ammo", "models/holograms/hq_rcube_thin.mdl", At(-side, turret.h * 0.5), NORTH, {
		Weapon = weapon, AmmoType = round, Rounds = { round }, RoundCounts = { missile.stowed }, AmmoStage = 1,
		Shape = { Type = "ACF.ContainerShapes.Box", Data = {} }, HexPacking = false,
		CrateProjectilesX = 1, CrateProjectilesY = missile.stowed, CrateProjectilesZ = 1 }, ringId)
	local crateId = #entities
	entities[#entities + 1] = Component("acf_computer", "models/props_lab/monitor01b.mdl", At(0, turret.h + ROOF_CLEAR), NORTH,
		{ Computer = { Type = "ACF.Components.LaserGuidanceComputer", Data = {} } }, trunnionId)
	local computerId = #entities
	entities[#entities + 1] = Component("acf_rack", missile.rackModel, At(side, turret.h * 0.5), NORTH,
		{ Rack = { Type = missile.rack, Data = {} }, BreechIndex = 1, Crates = { crateId }, Computer = computerId }, trunnionId)
	local rackId = #entities
	entities[computerId].ACF_UserData.Weapons = { rackId }
	entities[#entities + 1] = TW.Slabs.DupeEntity(MissileBin(At(-side, turret.h * 0.5)), ringId)
	return rackId, computerId
end
-- ACF's missiles a chassis can carry. Hellfire: the one ground missile whose HEAT passes a modern front.
Chassis.MISSILES = {
	hellfire = { id = "ACF.Missiles.AntiTankGuided.AGM-114", label = "Hellfire", caliber = 180, standoff = 0, liner = 0.4, length = 86, -- cm, ACF's longest Hellfire round: 30 warhead, 56 propellant
		rack = "ACF.Racks.2xAGM-114", rackModel = "models/missiles/agm_114_2xrk.mdl", stowed = 4 },
}

--- The whole vehicle as a dupe table: { Entities, Constraints }. The baseplate is entity 1 and carries the turret ring,
--- which carries the gun's trunnion, both drives' motors, the gyro, the gun's crate and the turret crew; the trunnion
--- carries the main gun; the AIO controller links the baseplate, gearbox, drives and gun (ACF links them all by dupe index after the paste). Armour props (Slabs.PropSpecs) are parented to
--- what moves them: hull parts to the baseplate, turret parts to the ring, the gun to the trunnion. Nothing else is drawn:
--- the armour is the look and the side's flag flies over the baseplate (sh_bare.lua). Without the track template (a server
--- without ACF's public dupes) it has no track. missiles: the rack set a hunter carries (sv_rival.lua), or nil.
function Chassis.Dupe(spec, armourSpecs, missiles)
	local entities, constraints, wheelIds = { Baseplate(spec.plate) }, {}, {}
	for _, wheel in ipairs(spec.wheels) do
		entities[#entities + 1] = Wheel(wheel)
		constraints[#constraints + 1] = Axis(#entities)
		wheelIds[#wheelIds + 1] = #entities
	end
	local gearboxId = spec.drive and AddDrivetrain(entities, spec.drive, wheelIds)
	entities[#entities + 1] = Track(spec.track, spec.plate.pos)
	entities[#entities + 1] = TurretDrive(spec.ring, "Horizontal", -(spec.ring.arc or 180), spec.ring.arc or 180, 1)
	local ringId = #entities
	entities[#entities + 1] = TurretDrive(spec.trunnion, "Vertical", spec.trunnion.depression, spec.trunnion.elevation or ELEVATION_MAX, ringId)
	local trunnionId = #entities
	entities[#entities + 1] = Motor(spec.ring.motor, ringId)
	entities[ringId].ACF_UserData.Motor = #entities
	entities[#entities + 1] = Motor(spec.trunnion.motor, ringId)
	entities[trunnionId].ACF_UserData.Motor = #entities
	if spec.gyro then
		entities[#entities + 1] = Component("acf_turret_gyro", "models/acf/core/t_gyro.mdl", spec.gyro.pos, Turn(spec.gyro.facing, NORTH),
			{ Gyro = { Type = "ACF.Turrets.Gyro.Dual", Data = {} } }, ringId)
		entities[ringId].ACF_UserData.Gyro, entities[trunnionId].ACF_UserData.Gyro = #entities, #entities
	end
	-- the main gun on the trunnion, its crate on the ring (turning with the turret), linked
	local gunId = spec.armament and AddArmament(entities, spec.armament, ringId, trunnionId)
	local coaxId = spec.armament and spec.armament.coax and AddCoax(entities, spec.armament.coax, trunnionId)
	-- The AIO controller TW drives (its ActionStates): ACF's default tuning, linked to the baseplate, the gearbox it shifts
	-- and both turret drives, inside the hull above the baseplate.
	local rackId, computerId
	if missiles then rackId, computerId = AddMissiles(entities, missiles.missile, missiles.shape, trunnionId, ringId) end
	local controllerPos = { x = spec.plate.pos.x, y = spec.plate.pos.y, z = spec.plate.pos.z + 6 }
	entities[#entities + 1] = Component("acf_controller", "models/hunter/plates/plate025x025.mdl", controllerPos, NORTH, { AIOUseDefaults = true, Baseplate = 1, Gearbox = gearboxId, Turrets = { ringId, trunnionId }, Guns = gunId and { gunId, coaxId } or nil,
		Racks = rackId and { rackId } or nil, GuidanceComputer = computerId }, 1)
	-- the crew: turret crew ride the ring, the gunner works it, the loader loads the gun
	local works = { Gunner = { ringId }, Loader = gunId and { gunId } or nil }
	for _, member in ipairs(spec.crew or {}) do
		entities[#entities + 1] = Crew(member, member.inTurret and ringId or 1, works[member.role])
		if member.role == "Gunner" and not member.inTurret then entities[#entities + 1] = RemoteScreen(member, #entities, spec.screen) end
	end
	local carrier = { hull = 1, turret = ringId, gun = trunnionId }
	for _, armour in ipairs(armourSpecs) do entities[#entities + 1] = TW.Slabs.DupeEntity(armour, carrier[armour.part]) end
	local dupe = { Entities = entities, Constraints = constraints }
	-- no part left inside another, which ACF would switch off; a box housed in the turret is only moved to a place still inside
	local held, armament = {}, spec.armament
	local function Hold(id, crate)
		if id and crate and crate.house then held[entities[id].ACF_UserData.Crates[1]] = crate.house end
	end
	if armament and not armament.crates then Hold(gunId, armament.crate) end
	Hold(coaxId, armament and armament.coax and armament.coax.crate)
	if TW.Fit then
		TW.Fit.Settle(dupe, function(id, pos)
			local house = held[id]
			return not house or Inside(house.shape, TW.Slabs.ToDupe(pos), house.half)
		end)
	end
	return dupe
end
