-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- The older "version 2" tank generator, kept for comparison behind the developer tools: each tank is designed as one packed
-- vehicle (sv_designer.lua, sv_pack.lua) in a background job. tw_builder 0 and tw_vehicle_gen 2 field it.
local Foundry = TW.Foundry
local SETTING = CreateConVar and CreateConVar("tw_vehicle_gen", "1", FCVAR_ARCHIVE, "Developer: 2 = tanks from the version 2 generator (with tw_builder 0).", 1, 2)

local Chassis = TW.Chassis
local GROUND, WHEEL_RADIUS, min = Chassis.GROUND, Chassis.WHEEL_RADIUS, math.min
local TRACK_GAP, TRACK_WIDTH, WHEEL_MASS = Chassis.TRACK_GAP, Chassis.TRACK_WIDTH, Chassis.WHEEL_MASS
local RoundFor, TrackFit = Chassis.RoundFor, Chassis.TrackFit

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

-- The designer school and level a version 2 build uses. These are defaults awaiting the owner's choice.
local SCHOOL_OF = { slab = "protected", heavy = "protected", desert = "protected", dome = "compact", cast = "compact", unmanned = "unmanned", front = "frontengine", arrow = "frontengine" }
local LEVEL_OF = { [0] = 0, 0, 1, 2 } -- research tier to designer level: tiers 0 and 1 share level 0

local V2_BUILT, V2_WANTED = {}, {} -- built dupes by key; keys asked for before they were built, which the job takes first
Foundry.V2Built = V2_BUILT

--- The version 2 brief of a recipe: its school (the first of its schools SCHOOL_OF names, else protected), its level (LEVEL_OF
--- by tier) and its seed.
function Foundry.Brief(recipe)
	local school = "protected"
	for _, name in ipairs(recipe.Schools or {}) do
		if SCHOOL_OF[name] then school = SCHOOL_OF[name] break end
	end
	return { school = school, level = LEVEL_OF[recipe.Tier] or 0, seed = recipe.Seed, vary = 1, room = 0 }
end

-- A recipe's key in V2_BUILT: the same recipe always names the same built dupe.
local function V2Key(recipe)
	return table.concat({ recipe.Class, tostring(recipe.Seed), tostring(recipe.Tier), tostring(recipe.Livery) }, ":")
end

--- The version 2 dupe of a tank recipe: Designer.Choose, then Pack.Design (yielding through TW.Yield between arrangements and
--- passes when it runs inside a job) and the packed shells as ACF armour props, which are what is seen. Returns the dupe, or
--- nil and why when the design has a problem that is not a warning, or a part the dupe needs is missing.
function Foundry.DupeV2(recipe)
	local designer, pack, slabs, chassis = TW.Designer, TW.Pack, TW.Slabs, TW.Chassis
	if not (designer and pack and slabs and chassis) then return nil, "version 2 is not loaded" end
	local ok, dupe, why = pcall(function()
		local choice, whyChoice = designer.Choose(Foundry.Brief(recipe))
		if not choice then return nil, whyChoice end
		local design, whyDesign = pack.Design(choice, { seed = recipe.Seed, yield = TW.Yield })
		if not design then return nil, whyDesign end
		for _, problem in ipairs(design.problems or {}) do
			if not problem.warn then return nil, "design problem: " .. tostring(problem.rule) end
		end
		if not (design.hull.shell and design.turret.shell) then return nil, "a shell did not form" end
		local spec, whySpec = chassis.SpecOf(design)
		if not spec then return nil, whySpec end
		local move = chassis.FromPack(design).move
		local function moved(body, name)
			local faces = {}
			for i, face in ipairs(body.faces) do
				local copy, corners = {}, {}
				for key, value in pairs(face) do copy[key] = value end
				for j, corner in ipairs(face.corners) do corners[j] = move(corner) end
				copy.corners = corners
				faces[i] = copy
			end
			return { name = name, faces = faces }
		end
		local hull, turret = moved(design.hull.shell, "hull"), moved(design.turret.shell, "turret")
		if TW.Yield then TW.Yield() end -- inside the prebuild job: every step below is a slice of its own
		-- the armour bodies: the shells, the design's plates over the running gear and its closed bays (the powerpack)
		local armourBodies = { hull, turret }
		for _, body in ipairs(design.trackArmour or {}) do armourBodies[#armourBodies + 1] = moved(body, body.name) end
		for _, body in ipairs(design.bayArmour or {}) do armourBodies[#armourBodies + 1] = moved(body, body.name) end
		local slabList = slabs.Build(armourBodies)
		if TW.Yield then TW.Yield() end
		local armour = slabs.PropSpecs(slabs.Pack(slabList))
		if TW.Yield then TW.Yield() end
		local built = chassis.Dupe(spec, armour)
		built.HeadEnt = { Index = 1, Z = -chassis.GROUND }
		return built
	end)
	if not ok then return nil, tostring(dupe) end
	return dupe, why
end

--- Builds every tank recipe's version 2 dupe inside a job (TW.Job), so the game never builds one on its main thread. The
--- maker serves each once it is built and refuses until then. Prints one line per recipe.
function Foundry.Prebuild(library)
	local recipes = {}
	for _, entry in pairs(library) do
		if istable(entry) and entry.Generated and entry.Generated.Class == "tank" then recipes[#recipes + 1] = entry.Generated end
	end
	table.sort(recipes, function(a, b) return V2Key(a) < V2Key(b) end)
	return TW.Job("foundry_v2", function()
		while recipes[1] do
			local pick = 1
			for i = 1, #recipes do
				if V2_WANTED[V2Key(recipes[i])] then pick = i break end
			end
			local recipe = table.remove(recipes, pick)
			local dupe, why = Foundry.DupeV2(recipe)
			if dupe then
				V2_BUILT[V2Key(recipe)] = dupe
				Foundry.Forget(library, function(other) return other == recipe end)
				TW.Print(string.format("[TW] foundry: built v2 %s seed %d tier %d", recipe.Class, recipe.Seed, recipe.Tier))
			else
				TW.Print(string.format("[TW] foundry: v2 refused %s seed %d: %s", recipe.Class, recipe.Seed, tostring(why)))
			end
			coroutine.yield()
		end
	end)
end

local function On() return SETTING ~= nil and SETTING:GetInt() == 2 end

-- A recipe's own Version (1 or 2) overrides the setting, so both versions of one recipe can stand side by side.
Foundry.Maker({ Name = "v2", Order = 50,
	Handles = function(recipe) -- it picks no rounds against a threat
		return recipe.Class == "tank" and not recipe.Threat and (recipe.Version == 2 or recipe.Version == nil and On())
	end,
	Make = function(recipe)
		local key = V2Key(recipe)
		if V2_BUILT[key] then return V2_BUILT[key] end
		V2_WANTED[key] = true
		return nil, "not built yet"
	end,
	Prepare = function(library)
		for key in pairs(V2_BUILT) do V2_BUILT[key] = nil end
		local builder = TW.CV and TW.CV.Builder
		if On() and not (builder and builder:GetBool()) then Foundry.Prebuild(library) end
	end })

if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_vehicle_gen", function(_, _, value)
		local library = TW.Vehicles and TW.Vehicles.Library
		if not library then return end
		Foundry.Forget(library, function(recipe) return recipe.Class == "tank" end)
		if tonumber(value) == 2 then Foundry.Prebuild(library) end
	end, "TW_Foundry")
end
