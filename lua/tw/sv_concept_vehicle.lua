-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Concept vehicle: a solved concept (sv_concept.lua) as a working ACF vehicle. The concept's own boxes say where the
-- powerpack, crew, gun and ready rounds are, its own shells are the armour (their real plate thickness) and the look;
-- the war's chassis builder (sv_chassis.lua) turns that into engine, gearbox, turret drives, ammunition and crew.
-- Built today: tracked vehicles with a crewed turret, a human loader and a cannon.
-- TW.Concept.Chassis(mission, seed, over, opts) -> built { concept, shape, parts, spec } | nil, why   (pure)
-- TW.Concept.Dupe(built, recipe) -> dupe                                                              (game)
TW = TW or {}
local Concept = TW.Concept or {}
TW.Concept = Concept

local floor, huge, max, min = math.floor, math.huge, math.max, math.min

-- The war's engines, smallest first, with the block each needs: gearbox, shaft, engine, and fuel either side.
local PACKS = {
	{ engine = "v12", hp = 580, x = 48, y = 38, z = 74, kg = 1700 },
	{ engine = "bigV8", hp = 930, x = 62, y = 46, z = 92, kg = 3000 },
	{ engine = "bigV12", hp = 1215, x = 62, y = 46, z = 108, kg = 3800 },
}
Concept.PACKS = PACKS
Concept.BUILDABLE = { mbt = true, light_tank = true, tank_destroyer = true }
local BASKET_DROP = 18 -- a turret crewman's seat below the turret floor
local ENGINE_SHARE = 0.75 -- of the power the mission asks, at least, from the engine chosen
local TRIES = 10
local DIP_LEAST = 2 -- degrees a designed gun must dip clear of its own hull on every bearing

-- Everything of a built concept that does not turn with the gun: what the barrel can meet.
local function HullBodies(built, seed)
	local armour, drawn = Concept.Bodies(built, seed)
	local hull = {}
	for _, body in ipairs(armour) do
		if body.name == "hull" then hull[#hull + 1] = body end
	end
	for _, body in ipairs(drawn) do
		if body.part == "hull" then hull[#hull + 1] = { name = "hull", faces = body.faces } end
	end
	return hull
end

local function Pack(mission, tonnes)
	for _, pack in ipairs(PACKS) do
		if pack.hp >= mission.power * tonnes * ENGINE_SHARE then return pack end
	end
	return PACKS[#PACKS]
end

local function Shift(box, dy, dz)
	return { min = { x = box.min.x, y = box.min.y + dy, z = box.min.z + dz }, max = { x = box.max.x, y = box.max.y + dy, z = box.max.z + dz } }
end

local function Record(concept, name, turret)
	for _, record in ipairs(concept.placed) do
		if (record.item.role or record.item.name) == name and (record.turret or false) == turret then return record end
	end
end

-- The chassis builder's description of the shape: heights and half widths along the hull and the turret, in its frame.
local function Shape(concept, dy, dz, ready)
	local hullInner, turretInner, turretOuter, half, z0, z1 = nil, nil, nil, 0, huge, -huge
	for _, shell in ipairs(concept.shells) do
		if shell.name == "turret" then turretInner, turretOuter = shell.inner, shell.outer
		else
			if shell.name == "hull" then hullInner = shell.inner end
			for _, s in ipairs(shell.outer.stations) do half, z0, z1 = max(half, s.half), min(z0, s.z), max(z1, s.z) end
		end
	end
	if not (hullInner and turretInner) then return nil, "no hull or turret" end
	local hull, tur, low, high = {}, {}, huge, -huge
	for _, s in ipairs(hullInner.stations) do
		hull[#hull + 1] = { s.z + dz, s.yb + dy, s.yt + dy, s.half, s.half }
		low, high = min(low, s.yb + dy), max(high, s.yt + dy)
	end
	local deck, top, rear, front = huge, -huge, huge, -huge
	for _, s in ipairs(turretInner.stations) do
		tur[#tur + 1] = { s.z + dz, s.half, s.half, s.yb + dy, s.yt + dy }
		deck, top, rear, front = min(deck, s.yb + dy), max(top, s.yt + dy), min(rear, s.z + dz), max(front, s.z + dz)
	end
	local basket, gun = Record(concept, "basket", false), Record(concept, "gun", true)
	if not (basket and gun) then return nil, "no turret ring or gun" end
	local ringZ = (basket.box.min.z + basket.box.max.z) / 2 + dz
	local gunX, gunY = (gun.box.min.x + gun.box.max.x) / 2, (gun.box.min.y + gun.box.max.y) / 2 + dy
	local m = concept.mission
	local cannon = {}
	for k, v in pairs(TW.Chassis.GUNS.tank) do cannon[k] = v end
	local calibre = floor(m.gun.caliber)
	cannon.calibers, cannon.threat = { calibre, calibre, calibre, calibre }, m.gun.threat
	return { hull = hull, tur = tur, z0 = z0 + dz, z1 = z1 + dz, lowW = half, W = huge, Hy = high, guard = low, TurY = deck,
		T = { zc = ringZ, zf = front, h = top - deck, rw = basket.item.ring / 2 },
		mant = max(8, ready and 2 * (gun.box.max.x - gun.box.min.x) or 16), pivot = { x = gunX, y = gunY, z = front + 3 },
		barrel = concept.gun.barrel, gun = cannon, bigWheels = false }
end

local CREW = { Driver = "driver", Gunner = "gunner", Commander = "commander", Loader = "loader" }

-- The concept's hull magazine as a crate beside the ready rack: rounds along the longer way of its box.
local function Magazine(concept, armament, dy, dz)
	local record = Record(concept, "magazine", false)
	if not record then return nil end
	local box = Shift(record.box, dy, dz)
	local size = { x = box.max.x - box.min.x, y = box.max.y - box.min.y, z = box.max.z - box.min.z }
	local gun = TW.Chassis.GUNS.tank
	local wide = armament.caliber / 25.4 * gun.case * 1.02
	local alongHull = size.z >= size.x
	local run, across = alongHull and size.z or size.x, alongHull and size.x or size.z
	local length = min(armament.roundLength, run)
	local count = { along = max(1, floor(run / length)), across = min(12, floor(across / wide)), high = min(12, floor(size.y / wide)) }
	if count.across < 1 or count.high < 1 or length < armament.roundLength * 0.6 then return nil end
	return { pos = TW.Slabs.ToDupe({ x = (box.min.x + box.max.x) / 2, y = (box.min.y + box.max.y) / 2, z = (box.min.z + box.max.z) / 2 }),
		along = count.along, across = count.across, high = count.high, length = length, alongHull = alongHull,
		rounds = count.along * count.across * count.high }
end

-- The named boxes the builder reads (sv_layout.lua's names).
local function Boxes(concept, shape, dy, dz)
	local parts = {}
	local function Add(name, box, inTurret) parts[#parts + 1] = { name = name, min = box.min, max = box.max, inTurret = inTurret } end
	local engine = Record(concept, "engine1", false)
	engine = engine and Shift(engine.box, dy, dz)
	for _, record in ipairs(concept.placed) do
		local name = record.item.role or record.item.name
		local box = Shift(record.box, dy, dz)
		if CREW[name] then
			if record.turret then
				-- legs hang into the basket, but never into the engine bay
				local drop = shape.TurY - BASKET_DROP
				if engine and box.min.x < engine.max.x and box.max.x > engine.min.x and box.min.z < engine.max.z and box.max.z > engine.min.z then
					drop = max(drop, engine.max.y + 1)
				end
				box.min.y = min(box.min.y, drop)
			end
			Add(CREW[name], box, record.turret == true)
		elseif name == "engine1" then Add("powerpack", box)
		elseif name == "ready" then Add("ammo", box, true) end
	end
	return parts
end

--- A buildable concept of a mission and its chassis spec. Pure. The concept is drawn again (another seed) when it does
--- not give the builder what it needs.
function Concept.Chassis(name, seed, over, opts)
	if not Concept.BUILDABLE[name] then return nil, "no working build for " .. tostring(name) end
	local mission, chassis = TW.Mission.LIST[name], TW.Chassis
	local want = { mount = "turret", loader = "human", drive = "tracks" }
	for k, v in pairs(over or {}) do want[k] = v end
	local pack = Pack({ power = (mission.power[1] + mission.power[2]) / 2 }, mission.tonnes)
	want.pack = { x = pack.x, y = pack.y, z = pack.z, kg = pack.kg }
	local why
	for try = 0, TRIES - 1 do
		local concept
		concept, why = Concept.Design(name, seed + try * 104729, want, opts)
		if concept then
			local dy, dz = chassis.GROUND - concept.support.ground, -concept.support.z
			local shape
			shape, why = Shape(concept, dy, dz, Record(concept, "ready", true))
			if shape then
				shape.engine = chassis.ENGINES[pack.engine]
				local parts = Boxes(concept, shape, dy, dz)
				local tier = opts and opts.tier or 3
				local spec = chassis.Spec(shape, max(5, min(7, concept.support.count or 6)), tier, parts, "tank")
				if spec.drive and spec.armament then
					spec.armament.hullCrate = Magazine(concept, spec.armament, dy, dz)
					local built = { concept = concept, shape = shape, parts = parts, spec = spec, dy = dy, dz = dz }
					-- a gun that would have to pass through its own hull to aim: another arrangement
					if opts and opts.yield then opts.yield() end
					local hull = HullBodies(built, seed)
					if opts and opts.yield then opts.yield() end
					local dip = TW.Kit.Depression(shape, hull)
					if dip <= -DIP_LEAST then
						spec.trunnion.depression = math.max(spec.trunnion.depression, dip)
						return built
					end
					why = "the gun cannot dip clear of its own hull all round"
				else
					why = "no drivetrain or no gun"
				end
			end
		end
	end
	return nil, why
end

-- Concept paint names as the livery's (sv_look.lua).
local PAINT = { paint = "paint", turret = "paint", hatch = "roof", gun = "dark", rubber = "rubber", wheel = "gear", metal = "steel",
	glass = "glass", light = "light", red = "tail", wood = "wood", canvas = "canvas", dark = "dark", blade = "steel" }

local function Camo(face, seed)
	local c = face.corners[1]
	local x = math.sin(floor(c.x / 30) * 12.9898 + floor(c.y / 30) * 78.233 + floor(c.z / 30) * 37.719 + seed * 0.618) * 43758.5453
	local share = x - floor(x)
	return share < 0.22 and "camo2" or share < 0.4 and "camo3" or "paint"
end

-- A body moved into the builder's frame, every face with an outward normal.
local function Moved(body, dy, dz, name)
	local mid, n = { x = 0, y = 0, z = 0 }, 0
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do mid.x, mid.y, mid.z, n = mid.x + p.x, mid.y + p.y, mid.z + p.z, n + 1 end
	end
	local faces = {}
	for i, face in ipairs(body.faces) do
		local corners, c, normal = {}, face.corners, face.normal
		if not normal then
			local x, y, z = 0, 0, 0
			for k, p in ipairs(c) do
				local q = c[k % #c + 1]
				x, y, z = x + (p.y - q.y) * (p.z + q.z), y + (p.z - q.z) * (p.x + q.x), z + (p.x - q.x) * (p.y + q.y)
			end
			if x * (c[1].x - mid.x / n) + y * (c[1].y - mid.y / n) + z * (c[1].z - mid.z / n) < 0 then x, y, z = -x, -y, -z end
			local len = max(1e-9, math.sqrt(x * x + y * y + z * z))
			normal = { x = x / len, y = y / len, z = z / len }
		end
		for j, p in ipairs(c) do corners[j] = { x = p.x, y = p.y + dy, z = p.z + dz } end
		faces[i] = { corners = corners, normal = normal, need = face.need, area = face.area, role = face.role or "side" }
	end
	return { name = name or body.name, faces = faces }
end

--- The armour (the concept's shells) and the drawn bodies (everything but the running gear the track draws), each
--- drawn body with the part it moves with: the hull, the turret or the gun.
function Concept.Bodies(built, seed)
	local concept, shape, dy, dz = built.concept, built.shape, built.dy, built.dz
	local armour, drawn, running, shells = {}, {}, {}, {}
	for _, shell in ipairs(concept.shells) do
		armour[#armour + 1] = Moved(shell.outer, dy, dz, shell.name)
		shells[shell.outer] = shell.name
	end
	for _, body in ipairs(concept.support.bodies) do running[body] = true end
	local turretHalf = 0
	for _, s in ipairs(shape.tur) do turretHalf = max(turretHalf, s[2]) end
	local turretX = shape.pivot.x
	for _, body in ipairs(concept.bodies) do
		if not running[body] then
			local moved = Moved(body, dy, dz)
			local x, y, z, n = 0, 0, 0, 0
			for _, face in ipairs(moved.faces) do
				for _, p in ipairs(face.corners) do x, y, z, n = x + p.x, y + p.y, z + p.z, n + 1 end
			end
			x, y, z = x / n, y / n, z / n
			local part = shells[body] == "turret" and "turret" or body.name == "barrel" and "gun" or "hull"
			if part == "hull" and not shells[body] and y > shape.TurY and math.abs(x - turretX) < turretHalf + 8
				and z > shape.tur[1][1] - 24 and z < shape.tur[#shape.tur][1] + 8 then part = "turret" end
			for _, face in ipairs(moved.faces) do
				local paint = PAINT[body.paint or "paint"] or "paint"
				face.paint = paint == "paint" and Camo(face, seed) or paint
			end
			moved.part = part
			drawn[#drawn + 1] = moved
		end
	end
	return armour, drawn
end

--- The dupe of a built concept (game only: it makes Vectors). recipe = { Livery, Tier, Seed }.
function Concept.Dupe(built, recipe)
	local slabs, chassis = TW.Slabs, TW.Chassis
	local yield = TW.Yield or function() end
	-- one step a slice, each named, so a slow slice says which step to split
	local function Step(name)
		yield()
		if TW.JobNote then TW.JobNote("concept " .. name) end
	end
	Step("bodies")
	local armour = Concept.Bodies(built, recipe.Seed or 1)
	Step("slabs")
	local solid = slabs.Build(armour)
	Step("pack")
	local packed = slabs.Pack(solid)
	Step("armour props")
	local plates = slabs.PropSpecs(packed)
	Step("dupe")
	local dupe = chassis.Dupe(built.spec, plates)
	Step("decode")
	dupe.HeadEnt = { Index = 1, Z = -chassis.GROUND }
	return dupe
end
