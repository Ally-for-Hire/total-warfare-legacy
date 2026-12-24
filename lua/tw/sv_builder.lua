-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- The builder: a purpose in, a vehicle that works out. Parts are placed (sv_builder_pack.lua), wrapped in armour
-- (sv_builder_shell.lua) and weighed; the weight picks the engine and the track; round again until the engine holds.
-- The dupe is written by the chassis's ACF writer (Chassis.Dupe) and Slabs' armour props: the wire format, not the shape.
-- It is the foundry's first maker (Foundry.Maker, sv_foundry.lua) while tw_builder is 1.
TW = TW or {}
local B = TW.Builder or {}
TW.Builder = B

local max, min = math.max, math.min
local DEPRESSION, TRACK_MIN, TRACK_MAX, STEER_MAX = 8, 10, 30, 1.8 -- STEER_MAX: track length over tread, for skid steering
local WHEEL_INSET, ROAD_RADIUS, IDLER_Y, ROLLER_RADIUS, BELLY_MIN = 12, 16, -55, 7.5, 20
-- ACF's electric motor at size 1 (half its footprint, half its height) and half the gyro's footprint
local MOTOR_HALF, MOTOR_HEIGHT, GYRO_HALF, CLEARANCE = 4.42, 7.69, 6, 0 -- CLEARANCE: none, the turret sits on the roof; any slot is a line into the crew

-- Everything that is not armour or the baseplate (kg): catalogue parts and the estimates marked.
local function Fittings(need, hull)
	local gun, engine = need.gun, hull.pack.engine
	local crew = #need.spec.crew * 80
	local rounds = need.spec.rounds * gun.width * gun.width * gun.length * 0.016387 * 4 -- est: 4 kg per litre of round
	return engine.mass + 150 * hull.pack.scale ^ 3 + gun.mass + crew + rounds + 160 + 4 * 100 + 600 -- fuel, wheels, drives (est)
end

local function Weigh(need, engine, side, mm)
	local hull = B.Hull(need, engine, side)
	local belly = TW.Chassis.GROUND + max(BELLY_MIN, WHEEL_INSET * math.tan(math.rad(need.slope)) + 4)
	local floor = belly + mm.belly / B.MM
	local deck = floor + hull.height -- the roof's inner face
	local top = deck + mm.roof / B.MM
	local shell = { slabs = {}, mass = 0 }
	local outer, outerHalf = B.Armoured(shell, { part = "hull", points = B.Corners(hull.parts, floor, floor), half = hull.inner / 2, mm = mm,
		thick = { z0 = hull.bay.z0, z1 = hull.frontEngine and hull.bay.z1 + 36 or math.huge } }) -- the roof is whole: the turret crew's legs pass through it, which only ACF's own parts would mind
	local z0, z1 = math.huge, -math.huge
	for _, p in ipairs(outer) do z0, z1 = min(z0, p.z), max(z1, p.z) end
	-- the pivot high enough over the deck that the barrel clears the nose at the depression asked
	local bore = need.gun.caliber / B.MM
	local turretParts, pivot = B.Turret(need, side, hull.drop, 0)
	local reach = max(1, z1 - pivot.z)
	local drop = deck - hull.drop - top -- the turret's seats, measured from the roof's top
	local height = max(need.gun.below + 3, min(26, math.tan(math.rad(DEPRESSION)) * reach + bore + 1))
	local turretCoax
	turretParts, pivot, turretCoax = B.Turret(need, side, -drop, height)
	local turretHalf = 0
	for _, p in ipairs(turretParts) do turretHalf = max(turretHalf, math.abs(p.x0), math.abs(p.x1)) end
	local points = B.Corners(turretParts, top, top + CLEARANCE)
	for _, p in ipairs(turretParts) do -- a head above its seat, and the breech rising as the gun dips
		if p.name == "gun" then
			points[#points + 1] = { z = p.z0, y = top + p.y1 + (pivot.z - p.z0) * math.sin(math.rad(DEPRESSION)) }
		end
	end
	local turretOuter, turretWide = B.Armoured(shell, { part = "turret", points = points, half = turretHalf + 0.5, mm = mm, open = true,
		thick = { z0 = -math.huge, z1 = math.huge } })
	local turretTop = top
	for _, p in ipairs(turretOuter) do turretTop = max(turretTop, p.y) end
	local length, width = z1 - z0, hull.inner
	local plate = TW.Chassis.PlateThickness(length, width)
	local mass = shell.mass + Fittings(need, hull) + plate * length * width * 0.016387 * 2.7
	return { need = need, mm = mm, hull = hull, shell = shell, mass = mass, belly = belly, floor = floor, deck = deck, top = top,
		z0 = z0, z1 = z1, outerHalf = outerHalf, plate = plate, pivot = { x = 0, y = top + pivot.y, z = pivot.z },
		coax = turretCoax and { x = turretCoax.x, y = top + turretCoax.y, z = turretCoax.z }, turret = turretParts,
		turretHalf = turretWide, turretHeight = turretTop - top, reach = reach }
end

--- The vehicle for need with these plates: the engine is picked from the weight, round again until it holds.
local function Engined(need, side, mm)
	local engine = B.Engine(B.Power(need.budget * 700, need.slope, need.kmh))
	local design
	for _ = 1, 4 do
		design = Weigh(need, engine, side, mm)
		local next = B.Engine(B.Power(design.mass, need.slope, need.kmh))
		if next == engine then break end
		engine = next
	end
	return design
end

-- How much of the way to the top is tried, largest first.
local STEPS = { 1, 2 / 3, 1 / 3 }

--- Spare budget buys toward what the role meets one tier up (never past its threat table): the gun first, then the armour.
--- A step is taken only when the whole design still fits the budget, so nothing asked for is traded away.
local function Spend(design, need, side)
	local list = TW.Rounds.THREATS[need.role]
	local top, limit = list[min(need.tier + 2, #list)], need.budget * 1000
	for _, step in ipairs(STEPS) do
		if top <= need.kill then break end
		local gun = need.gun
		need.gun = B.Gun(need.role, need.kill + (top - need.kill) * step)
		local better = need.gun.caliber > gun.caliber and Engined(need, side, design.mm)
		if better and better.mass <= limit then
			design = better
			break
		end
		need.gun = gun
	end
	for _, step in ipairs(STEPS) do
		if top <= need.threat then break end
		local better = Engined(need, side, B.Armour(need.threat + (top - need.threat) * step))
		if better.mass <= limit then return better end
	end
	return design
end

--- The design for a purpose: armour from the threat, the engine from the weight. Over budget, the armour gives up its
--- margin but never the threat: the front must stop what it was asked to. Under budget, the spare is spent (Spend).
--- Returns the design (design.over: the tonnes past the budget), or nil and why.
function B.Design(purpose)
	local need, why = B.Need(purpose)
	if not need then return nil, why end
	local side = need.seed % 2 == 0 and 1 or -1
	local threat = need.threat
	local design
	for _ = 1, 3 do
		design = Engined(need, side, B.Armour(threat))
		local over = design.mass - need.budget * 1000
		if over <= 0 or design.shell.mass <= over then break end
		local least = need.threat / B.MARGIN * 1.005
		if threat <= least then break end
		threat = max(least, threat * (design.shell.mass - over) / design.shell.mass) -- plate mass goes as its thickness
	end
	if design.mass <= need.budget * 1000 then design = Spend(design, need, side) end
	local over = design.mass / 1000 - need.budget
	design.over = over > 0.05 and over or nil
	design.side = side
	return design
end

-- The track's tanktracktool fields and the four physics wheels, from the hull's length and the weight.
local function RunningGear(design)
	local ground, radius = TW.Chassis.GROUND, TW.Chassis.WHEEL_RADIUS
	local rear, front = design.z0 + WHEEL_INSET, design.z1 - WHEEL_INSET
	local contact = (front - rear) * 0.0254
	local width = design.mass * 9.81 / (2 * contact * design.need.kpa * 1000) / 0.0254
	width = max(TRACK_MIN, min(TRACK_MAX, width))
	local trackX = max(design.outerHalf + 1 + width / 2, (front - rear) / STEER_MAX / 2)
	return { rear = rear, front = front, width = width, trackX = trackX, ground = ground, radius = radius,
		count = max(3, math.floor((front - rear) / (2 * ROAD_RADIUS + 3)) + 1) }
end

local function Track(gear, middle, plateY, forward)
	local groups = {}
	for i = 1, 18 do groups[i] = "" end
	groups[forward and 1 or 2] = "001" -- the sprocket's teeth, at the powerpack's end
	local road = min(ROAD_RADIUS, (gear.front - gear.rear) / (gear.count + 1) / 2 - 1)
	return { wheelCount = gear.count + 2, wheelRadius = road, suspensionX = gear.front - gear.rear, suspensionY = 2 * gear.trackX,
		suspensionZ = IDLER_Y - gear.ground, systemOffsetX = (gear.front + gear.rear) / 2 - middle, systemOffsetY = 0,
		systemOffsetZ = IDLER_Y - plateY, trackWidth = gear.width, rollerCount = max(2, min(4, gear.count - 3)),
		rollerRadius = ROLLER_RADIUS, rollerOffsetZ = road - ROLLER_RADIUS, whnBodygroup = groups }
end

local function Crate(d, at, crate, mount)
	return { pos = d(at), facing = "front", mount = mount, shape = "Box", x = crate.along, y = crate.across, z = crate.high,
		rounds = crate.rounds, roundLength = crate.length, stage = 1 }
end

--- The design as the chassis writer's spec (the dupe's frame). Pure.
function B.Spec(design)
	local d = TW.Slabs.ToDupe
	local need, hull, gun = design.need, design.hull, design.need.gun
	local gear = RunningGear(design)
	local middle, length = (design.z0 + design.z1) / 2, design.z1 - design.z0
	local plateY = design.belly - design.plate / 2
	local wheels = {}
	for _, side in ipairs({ 1, -1 }) do
		for _, z in ipairs({ gear.front, gear.rear }) do
			wheels[#wheels + 1] = { pos = d({ x = side * gear.trackX, y = gear.ground + gear.radius, z = z }), radius = gear.radius, mass = 100 }
		end
	end
	local drive = B.Drive(hull)
	local function Up(p) return d({ x = p.x, y = p.y + design.floor, z = p.z }) end
	local engine = hull.pack.engine
	local fuel = {}
	for i, tank in ipairs(drive.fuel) do
		fuel[i] = { pos = Up(tank), length = tank.length, width = tank.width, height = tank.height }
	end
	local crew, crates = {}, {}
	local seated = {}
	for _, s in ipairs(TW.Chassis.SEATED) do seated[s.id] = s end
	local function Sit(p, lift, inTurret)
		if p.role then
			crew[#crew + 1] = { role = p.role, pos = d({ x = p.seat.x, y = p.seat.y + lift, z = p.seat.z }), inTurret = inTurret,
				seated = seated[p.id] }
		end
	end
	for _, p in ipairs(hull.parts) do
		Sit(p, design.floor, false)
		if p.crate then crates[#crates + 1] = Crate(d, { x = (p.x0 + p.x1) / 2, y = design.floor + (p.y0 + p.y1) / 2, z = (p.z0 + p.z1) / 2 }, p.crate, "hull") end
	end
	for _, p in ipairs(design.turret) do
		Sit(p, design.top, true)
		if p.crate then crates[#crates + 1] = Crate(d, { x = (p.x0 + p.x1) / 2, y = design.top + (p.y0 + p.y1) / 2, z = (p.z0 + p.z1) / 2 }, p.crate, "turret") end
	end
	local pivot = design.pivot
	local coax
	if design.coax then
		local pick = TW.Rounds.Pick("Machinegun", 7.62, 8)
		local at = design.coax
		coax = { weapon = "ACF.Guns.Machinegun", caliber = 7.62, model = B.Entry(TW.Toolkit.guns, "Machinegun").model, round = pick.type, pick = pick,
			pos = d(at), crate = { pos = d({ x = at.x, y = at.y + 5, z = at.z - 12 }), along = 5, across = 15, high = 4, length = 2.6 } } -- 300 rounds
	end
	-- the turret drives: the ring as wide as the crew it carries, the trunnion at the gun's pivot, a motor each
	local ringSize = max(48, 2 * hull.turretCrewHalf)
	local scale = max(0.5, min(1.5, gun.caliber / 90))
	-- as big as the weight asks, and no taller than the room under the gun (the motor's centre sits 10 below the ring)
	local under = pivot.y - gun.below - 1 - (design.top - 10)
	local ringScale = max(0.5, min(3, design.mass / 14000, under / MOTOR_HEIGHT))
	local trunnionSize = max(8, min(24, gun.caliber / 6))
	local depression = min(10, math.deg(math.atan(max(0, pivot.y - design.top - gun.caliber / B.MM) / design.reach)))
	-- the crew sit either side, so the drives stand in one line down the middle, each clear of the one ahead:
	-- elevation motor under the gun, traverse motor behind it (within ACF's 11 units of the ring), then the gyro
	local traverseZ = pivot.z - MOTOR_HALF * (scale + ringScale) - 1
	local gyroZ = traverseZ - MOTOR_HALF * ringScale - GYRO_HALF - 1
	return {
		plate = { pos = d({ x = 0, y = plateY, z = middle }), length = length, width = hull.inner, thickness = design.plate },
		wheels = wheels, track = Track(gear, middle, plateY, drive.forward), gear = gear,
		ring = { pos = d({ x = 0, y = design.top, z = 0 }), size = ringSize,
			motor = { pos = d({ x = 0, y = design.top - 10, z = traverseZ }), size = ringScale, teeth = 32 } },
		trunnion = { pos = d(pivot), size = trunnionSize, depression = -math.floor(depression),
			motor = { pos = d({ x = pivot.x, y = pivot.y - gun.below - MOTOR_HEIGHT * scale - 1, z = pivot.z }), size = scale, teeth = 40 } },
		gyro = need.tier >= 2 and { pos = d({ x = 0, y = design.top - 14, z = gyroZ }) } or nil,
		crew = crew,
		drive = { forward = drive.forward,
			engine = { pos = Up(drive.engine), kind = { type = "ACF.Engines." .. engine.id, model = engine.model, torque = engine.torque,
				idle = engine.idle, limit = engine.redline, fuel = engine.fuel[1] } },
			gearbox = { pos = Up(drive.gearbox), scale = drive.scale }, fuel = fuel },
		armament = { weapon = gun.weapon, caliber = gun.caliber, model = gun.model, pos = d(pivot), pick = gun.pick,
			round = gun.pick and gun.pick.type or "ACF.Ammunition.AP", full = gun.length, crates = crates, coax = coax },
	}
end

local ROLE_OF = { tank = "tank", ifv = "ifv", apc = "apc" }

--- Whether the builder makes this class (the foundry's other classes stay with the old generator).
function B.Handles(recipe) return ROLE_OF[recipe.Class] ~= nil end

--- The dupe of a foundry recipe, or nil and why. A recipe's Threat is the armour its gun must get through (sv_rival.lua);
--- its Missile adds a launcher.
function B.Dupe(recipe)
	local yield = TW.Yield or function() end
	-- a missile carrier's Threat is for the missile: its gun is sized for its own class
	local kill = not recipe.Missile and recipe.Threat or nil
	local missile = recipe.Missile and TW.Chassis.MISSILES[recipe.Missile]
	local design, why = B.Design({ role = ROLE_OF[recipe.Class], tier = recipe.Tier, seed = recipe.Seed, kill = kill, missile = missile })
	if not design then return nil, why end
	yield()
	local spec = B.Spec(design)
	local armour = TW.Slabs.PropSpecs(TW.Slabs.Pack(design.shell.slabs))
	yield()
	local built = TW.Chassis.Dupe(spec, armour, missile and { missile = missile,
		shape = { TurY = design.top, T = { rw = design.turretHalf, h = design.turretHeight, zc = 0 } } })
	built.HeadEnt = { Index = 1, Z = -TW.Chassis.GROUND }
	-- the chassis writer hangs the missiles' crate beside the turret: it goes into the box the turret keeps for it
	for _, p in ipairs(design.turret) do
		if p.name == "missiles" then
			local at = TW.Slabs.ToDupe({ x = 0, y = design.top + (p.y0 + p.y1) / 2, z = (p.z0 + p.z1) / 2 })
			for _, e in pairs(built.Entities) do
				if e.Class == "acf_ammo" and e.ACF_UserData.Weapon.Type == missile.id then e.PhysicsObjects[0].Pos = Vector(at.x, at.y, at.z) end
			end
		end
	end
	local hull = design.hull
	if TW.Seats and design.need.spec.troops > 0 then
		local boxes = {}
		for _, p in ipairs(hull.parts) do
			if p.name == "troops" then
				boxes[1] = { name = "troops", min = { x = p.x0, y = design.floor, z = p.z0 }, max = { x = p.x1, y = design.floor + p.y1, z = p.z1 } }
			end
		end
		TW.Seats.AddTroops(built, boxes, design.need.spec.troops)
	end
	return built, nil, design
end

local ON = TW.CV and TW.CV.Builder
if TW.Foundry and TW.Foundry.Maker then
	TW.Foundry.Maker({ Name = "builder", Order = 10, Make = B.Dupe,
		Handles = function(recipe) return ON ~= nil and ON:GetBool() and B.Handles(recipe) end })
end
if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_builder", function()
		local library = TW.Vehicles and TW.Vehicles.Library
		if library then TW.Foundry.Forget(library) end
	end, "TW_FoundryBuilder")
end

return B
