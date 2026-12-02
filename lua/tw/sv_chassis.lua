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
-- Turret motors (ACF electric: size 0.5 to 6, 8 to 48 teeth) sit this close to their drive, well inside ACF's reach of
-- ring radius * 1.2 + 12 and ring height * 1.5 + 12; the gyro (stabiliser) comes with a matured design.
local MOTOR_OFFSET = 6
local RING_MOTOR_TEETH, GUN_MOTOR_TEETH = 32, 40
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
	{ id = "Sitting_Medium", model = "models/acf/core/c_seated_m.mdl", head = 41, eyeY = -13, eyeZ = 25, back = 18.2, front = 18.2 },
	{ id = "Sitting_Small", model = "models/acf/core/c_seated_s.mdl", head = 29, eyeY = -18, eyeZ = 17, back = 25.2, front = 24.4 },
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
			crew[#crew + 1] = { role = role, pos = TW.Slabs.ToDupe(seat), inTurret = inTurret, seated = seated }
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

--- The main gun of a class at a tier and its ammunition: { weapon, caliber, round, model, pos, crate = { pos, along,
--- across, high, autoload, onGun }, loader } in the dupe's frame. The gun sits on the trunnion with its muzzle where
--- the drawn barrel ends. The crate fills the layout's bustle rack or carousel with rounds lying across the hull, along
--- rounds of length inches wide (a full round, or shorter where the rack is narrower), across rounds deep and high
--- rounds tall; a belt-fed gun's box rides the gun's mount, behind and above it, as ACF wants, and so
--- does a weapon station's. A carousel's crate (its rounds along the gun) is fed by an autoloader on the bore behind the breech (loader). Nil for a class with
--- no gun.
function Chassis.Armament(parts, shape, class, tier)
	local gun = GUNS[class]
	if not gun then return nil end
	local toDupe = TW.Slabs.ToDupe
	local caliber = gun.calibers[(tier or 0) + 1] or gun.calibers[#gun.calibers]
	local pivot = TW.Style.GunPivot(shape)
	local muzzleZ = shape.T.zf + BARREL_START + shape.barrel
	-- the muzzle at the drawn barrel's end, but never with the gun ahead of BREECH_IN behind the turret front: its breech
	-- stays inside with the crew, whose line to it (ACF crew_breech_los) would otherwise cross the front armour. The muzzle
	-- may then sit inside the drawn barrel, which is only drawn.
	local gunAt = { x = pivot.x, y = pivot.y, z = min(muzzleZ - gun.muzzle * caliber / gun.base, shape.T.zf - BREECH_IN) }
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
		local cassette = rack.name == "carousel"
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
		crate = { pos = toDupe({ x = 0, y = boxFloor + count * roundWidth / 2, z = pivot.z - BOX_SIZE }), along = along,
			across = count, high = count, length = min(fullLength, BOX_LENGTH / along), onGun = true }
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
	return { weapon = gun.weapon, caliber = caliber, round = gun.round, model = gun.model, pos = toDupe(gunAt), crate = crate, hullCrate = hullCrate,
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
	local drive = Chassis.Drivetrain(parts, shape, Chassis.Engine(class, tier))
	local rear, front, firstRoad, lastRoad = gear.sprocketZ, gear.idlerZ, gear.roadZ[1], gear.roadZ[#gear.roadZ]
	local wheels = {}
	for _, side in ipairs({ 1, -1 }) do
		for _, z in ipairs({ lastRoad, firstRoad }) do
			wheels[#wheels + 1] = { pos = toDupe({ x = side * gear.trackX, y = GROUND + WHEEL_RADIUS, z = z }), radius = WHEEL_RADIUS,
				mass = WHEEL_MASS }
		end
	end

	-- The track's origin is its parent (the baseplate) and its frame its own angles (the baseplate's): x forward,
	-- y left, z up. Wheels hang from systemOffsetZ and reach down suspensionZ to the ground.
	local track = {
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
		whnBodygroup = SprocketBodygroups(drive and drive.forward),
	}

	-- The turret drives (ACF acf_turret): a horizontal ring on the hull roof at the turret's centre, as wide as the ring,
	-- carrying the turret; a vertical trunnion at the gun's pivot carrying the gun.
	-- Each drive has its motor beside it; one dual gyro steadies both.
	local turret, pivot = shape.T, TW.Style.GunPivot(shape)
	local armament = Chassis.Armament(parts, shape, class, tier)
	-- the elevation motor beside the gun's body (ACF disables one that overlaps the gun), a smaller motor where the body
	-- leaves little of ACF's reach along the trunnion's axis, under the gun where even ACF's smallest does not fit (across
	-- that axis ACF allows far more); MOTOR_HALF and MOTOR_HEIGHT: the motor model's radius and half length
	local gun = GUNS[class]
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
	local trunnion = {
		pos = toDupe(pivot),
		depression = min(DEPRESSION_LEAST, math.max(ELEVATION_MIN, BreechDepression(shape, armament), plates and TW.Kit.Depression(shape, plates) or ELEVATION_MIN)),
		size = trunnionSize,
		motor = { pos = toDupe(motorAt), size = motorSize,
			teeth = GUN_MOTOR_TEETH },
	}
	local gyro = (tier or GYRO_TIER) >= GYRO_TIER and { pos = toDupe({ x = -MOTOR_OFFSET, y = shape.TurY + 4, z = turret.zc }) } or nil
	return { plate = plate, wheels = wheels, track = track, ring = ring, trunnion = trunnion, gyro = gyro, crew = Chassis.Crew(parts, shape),
		drive = drive, armament = armament }
end

-- Game only from here: Vectors, Angles and the template's file.

local NORTH = Angle and Angle(0, 90, 0) -- the baseplate's local x is the vehicle's forward
local SOUTH = Angle and Angle(0, -90, 0) -- facing the vehicle's rear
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
		EntityMods = { ACF_ArmorMesh = { Materials = { PLATE_MATERIAL } } },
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

-- The running gear in the livery's gear paint (sv_look.lua): the template's wheels, per-wheel overrides and arms are brown.
local function Paint(data, gear)
	local c, material = gear.colour, gear.material
	local colour = string.format("%d %d %d 255", c.r, c.g, c.b)
	data.wheelColor, data.suspensionColor, data.rollerColor, data.suspensionMaterial = colour, colour, colour, material
	data.wheelMaterial, data.rollerMaterial = { material, "", "", "", "" }, { material, "", "", "", "" }
	for i in ipairs(data.whnColor or {}) do data.whnColor[i] = colour end
	for i in ipairs(data.whnMaterial or {}) do data.whnMaterial[i] = { material, "", "", "", "" } end
end

local function Track(fit, platePos, gear)
	local template = ReadTrackTemplate()
	if not template then return nil end
	local ent = table.Copy(template)
	local data = ent.EntityMods.tanktracktool.data
	for field, value in pairs(fit) do data[field] = value end
	Paint(data, gear)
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
		EntityMods = { colour = Invisible() },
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
		EntityMods = { colour = Invisible() },
		BuildDupeInfo = { DupeParentID = parentId },
	}
end

local function Motor(motor, parentId)
	return Component("acf_turret_motor", "models/acf/core/t_drive_e.mdl", motor.pos, NORTH,
		{ Motor = { Type = "ACF.Turrets.Motor.Electric", Data = {} }, CompSize = motor.size, Teeth = motor.teeth }, parentId)
end

-- A gunner seated in the hull aims the turret through a Remote Turret Controller (ACF acf_turret_controller): a screen
-- in front of the gunner (within ACF's 60 degree view cone, in sight, sharing the gunner's parent), linked to the gunner.
-- Without it ACF grants a hull gunner the turret ring but not the gun's elevation drive (turret_aim_control).
local SCREEN_AHEAD, SCREEN_UP = 20, 28 -- above and ahead of the eye (54 degrees up, inside ACF's 60), over the crew's heads
local function RemoteScreen(member, crewId)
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
		PhysicsObjects = Physics(Vec(member.pos), Angle(0, 0, 0)),
		ACF_UserData = {
			CrewTypeID = member.role, CrewModelID = (member.seated or Chassis.SEATED[1]).id, CrewPoseID = "", CrewPriority = 1,
			ReplaceOthers = true, ReplaceSelf = true, ReplacedOnlyLower = false, UseAnimation = false,
			CrewPlayerModel = "models/player/dod_german.mdl", CrewPlayerModelBodygroups = "", CrewPlayerModelSkin = 0,
			Targets = targets,
		},
		EntityMods = { colour = Invisible() },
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
	entities[#entities + 1] = Component("acf_gearbox", "models/engines/transaxial_s.mdl", drive.gearbox.pos, facing, {
		Gearbox = { Type = "ACF.Gearboxes.CVT-T", Data = {} }, GearboxScale = drive.gearbox.scale, GearboxRealisticRatio = true, GearAmount = 2,
		Gears = { 0.01, -REVERSE_RATIO }, Reverse = -REVERSE_RATIO, ShiftPoints = {}, FinalDrive = drive.forward and -finalDrive or finalDrive,
		MinRPM = math.floor(minRPM), MaxRPM = math.floor(maxRPM), DualClutch = true, Wheels = wheelIds }, 1)
	local gearboxId = #entities
	entities[#entities + 1] = Component("acf_engine", engine.model, drive.engine.pos, facing,
		{ Engine = { Type = engine.type, Data = {} }, Gearboxes = { gearboxId } }, 1)
	for _, tank in ipairs(drive.fuel) do
		entities[#entities + 1] = Component("acf_fueltank", "models/acf/core/s_fuel.mdl", tank.pos, NORTH, {
			Shape = { Type = "ACF.ContainerShapes.Box", Data = {} }, FuelType = { Type = "ACF.FuelTypes." .. engine.fuel, Data = {} },
			FuelSizeX = tank.length, FuelSizeY = tank.width, FuelSizeZ = tank.height, FuelPriority = 1 }, 1)
	end
	return gearboxId
end

local ACROSS = Angle and Angle(0, 0, 0) -- a crate's local x (along its rounds) across the hull

-- The main gun and its crate, appended to entities: the gun on the trunnion, the crate on the ring (or the trunnion, a
-- belt box), the gun linked to it.
-- Returns the gun's dupe id.
local function AddArmament(entities, armament, ringId, trunnionId)
	local weapon = { Type = armament.weapon, Data = { Caliber = armament.caliber } }
	entities[#entities + 1] = Component("acf_gun", armament.model, armament.pos, NORTH, { Weapon = weapon, BreechIndex = 1 }, trunnionId)
	local gunId = #entities
	local function AddCrate(crate, parentId)
		-- a full charge in a round as long as the crate allows; ACF's defaults are the shortest round with no propellant
		local round = { Type = armament.round, Data = { RoundLength = crate.length * CM_PER_INCH, PropellantScale = 1 } }
		entities[#entities + 1] = Component("acf_ammo", "models/holograms/hq_rcube_thin.mdl", crate.pos, (crate.alongHull or crate.autoload) and NORTH or ACROSS, {
			Weapon = weapon, AmmoType = round, Rounds = { round }, RoundCounts = { crate.rounds or crate.along * crate.across * crate.high }, AmmoStage = crate.stage or 1,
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

--- The whole vehicle as a dupe table: { Entities, Constraints }. The baseplate is entity 1 and carries the turret ring,
--- which carries the gun's trunnion, both drives' motors, the gyro, the gun's crate and the turret crew; the trunnion
--- carries the main gun; the AIO controller links the baseplate, gearbox, drives and gun (ACF links them all by dupe index after the paste). Armour props (Slabs.PropSpecs) and the look's meshes (Look.Parts) are parented to
--- what moves them: hull parts to the baseplate, turret parts to the ring, the gun to the trunnion. Without the track
--- template (a server without ACF's public dupes) it has no track. paints (Look.Paints) colour the look and the running
--- gear; Look.PAINTS when nil. marks (Marks.Find) go on the look entities of their parts.
function Chassis.Dupe(spec, armourSpecs, lookParts, paints, marks)
	paints = paints or TW.Look.PAINTS
	local entities, constraints, wheelIds = { Baseplate(spec.plate) }, {}, {}
	for _, wheel in ipairs(spec.wheels) do
		entities[#entities + 1] = Wheel(wheel)
		constraints[#constraints + 1] = Axis(#entities)
		wheelIds[#wheelIds + 1] = #entities
	end
	local gearboxId = spec.drive and AddDrivetrain(entities, spec.drive, wheelIds)
	entities[#entities + 1] = Track(spec.track, spec.plate.pos, paints.gear)
	entities[#entities + 1] = TurretDrive(spec.ring, "Horizontal", -180, 180, 1)
	local ringId = #entities
	entities[#entities + 1] = TurretDrive(spec.trunnion, "Vertical", spec.trunnion.depression, ELEVATION_MAX, ringId)
	local trunnionId = #entities
	entities[#entities + 1] = Motor(spec.ring.motor, ringId)
	entities[ringId].ACF_UserData.Motor = #entities
	entities[#entities + 1] = Motor(spec.trunnion.motor, ringId)
	entities[trunnionId].ACF_UserData.Motor = #entities
	if spec.gyro then
		entities[#entities + 1] = Component("acf_turret_gyro", "models/acf/core/t_gyro.mdl", spec.gyro.pos, NORTH,
			{ Gyro = { Type = "ACF.Turrets.Gyro.Dual", Data = {} } }, ringId)
		entities[ringId].ACF_UserData.Gyro, entities[trunnionId].ACF_UserData.Gyro = #entities, #entities
	end
	-- the main gun on the trunnion, its crate on the ring (turning with the turret), linked
	local gunId = spec.armament and AddArmament(entities, spec.armament, ringId, trunnionId)
	-- The AIO controller TW drives (its ActionStates): ACF's default tuning, linked to the baseplate, the gearbox it shifts
	-- and both turret drives, inside the hull above the baseplate.
	local controllerPos = { x = spec.plate.pos.x, y = spec.plate.pos.y, z = spec.plate.pos.z + 6 }
	entities[#entities + 1] = Component("acf_controller", "models/hunter/plates/plate025x025.mdl", controllerPos, NORTH, { AIOUseDefaults = true, Baseplate = 1, Gearbox = gearboxId, Turrets = { ringId, trunnionId }, Guns = gunId and { gunId } or nil }, 1)
	-- the crew: turret crew ride the ring, the gunner works it, the loader loads the gun
	local works = { Gunner = { ringId }, Loader = gunId and { gunId } or nil }
	for _, member in ipairs(spec.crew or {}) do
		entities[#entities + 1] = Crew(member, member.inTurret and ringId or 1, works[member.role])
		if member.role == "Gunner" and not member.inTurret then entities[#entities + 1] = RemoteScreen(member, #entities) end
	end
	local carrier = { hull = 1, turret = ringId, gun = trunnionId }
	for _, armour in ipairs(armourSpecs) do entities[#entities + 1] = TW.Slabs.DupeEntity(armour, carrier[armour.part]) end
	for _, part in ipairs(lookParts or {}) do entities[#entities + 1] = TW.Look.DupeEntity(part, carrier[part.part], paints, marks) end
	return { Entities = entities, Constraints = constraints }
end
