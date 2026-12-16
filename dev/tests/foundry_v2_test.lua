-- Version 2 tank dupes, headless (contract section 6). 100 tank recipes go through Foundry.DupeV2: every school the foundry
-- names, tiers 0-3. The first output line is "foundry v2: built B of N, refused R"; each refusal follows it. Each built dupe
-- is checked for the structure a paste needs, and against its packed design (rebuilt from the same seed, because DupeV2
-- does not return it): crew roles, the hull gunner's screen, the gearbox's wheels, the gun's crates, catalogue ids, every
-- ACF entity's position and every armour slab's thickness. Each design rule is first shown to fail on a deliberately broken
-- copy of a real dupe, so a rule that can never fail is caught. Headless there is no track template, so the track is
-- absent and the live check covers it.
-- The GMod functions the build needs (util.CRC, util.Compress, util.TableToJSON, file.Read, table.Count) are stubbed for
-- this test only, then restored.
local SCHOOL_NAMES = { "slab", "heavy", "desert", "dome", "cast", "unmanned", "front", "arrow" }
local RECIPE_COUNT = 100
local MAX_ENTITIES = 80
local MAX_PARENTLESS = 11 -- the baseplate and four wheels; every armour prop is parented
local MAX_CONVEXES = 10 -- one armour prop's convexes (Slabs.MAX_CONVEXES)
local WHEELS = 4
local POSITION_TOLERANCE = 1e-6
local GROUND_TOLERANCE = 1e-6
local THICKNESS_TOLERANCE = 1e-6
local RULES = { "under 80 entities", "at most 11 unparented entities", "four unparented wheels", "armour props within 10 convexes",
	"one each of engine, gearbox, gun, baseplate and controller", "fuel and ammo present", "every parent names an entity",
	"lowest wheel on the ground" }
local DESIGN_RULES = { "one crew entity per crew part, with its role", "a turret controller exactly when a gunner rides the hull",
	"the gearbox drives the four wheels", "the gun's crates are the stage 1 crates", "every ACF type id names a catalogue entry",
	"every ACF entity at its design origin", "every armour slab as thick as its face's need",
	"every crate's round takes the widest case" }
-- Type ids by class: the field of ACF_UserData that holds { Type = prefix .. id }, and the catalogue list the id must name.
-- The baseplate, the AIO controller and the remote turret controller have no catalogue family (TW.Toolkit lists none).
local TYPED = {
	acf_engine = { field = "Engine", prefix = "ACF.Engines.", list = function(kit) return kit.engines end },
	acf_gearbox = { field = "Gearbox", prefix = "ACF.Gearboxes.", list = function(kit) return kit.gearboxes end },
	acf_gun = { field = "Weapon", prefix = "ACF.Guns.", list = function(kit) return kit.guns end },
	acf_turret = { field = "Turret", prefix = "ACF.Turrets.Drive.", list = function(kit) return kit.turret.drives end },
	acf_turret_motor = { field = "Motor", prefix = "ACF.Turrets.Motor.", list = function(kit) return kit.turret.motors end },
	acf_turret_gyro = { field = "Gyro", prefix = "ACF.Turrets.Gyro.", list = function(kit) return kit.turret.gyros end },
	acf_fueltank = { field = "FuelType", prefix = "ACF.FuelTypes.", list = function(kit) return kit.fuel end },
}
local UNTYPED = { acf_baseplate = true, acf_controller = true, acf_turret_controller = true, acf_ammo = true, acf_crew = true, acf_autoloader = true }

local function ShowValue(value)
	if type(value) == "number" then return string.format("%.9f", value) end
	if type(value) ~= "table" then return tostring(value) end
	local parts = {}
	for key, inner in pairs(value) do parts[#parts + 1] = tostring(key) .. "=" .. ShowValue(inner) end
	table.sort(parts)
	return "{" .. table.concat(parts, ",") .. "}"
end

local function Median(values)
	local copy = {}
	for index, value in ipairs(values) do copy[index] = value end
	table.sort(copy)
	return copy[math.floor((#copy + 1) / 2)]
end

-- A deep copy that keeps metatables (Vectors), for breaking a dupe without touching the real one.
local function DeepCopy(value)
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, inner in pairs(value) do copy[key] = DeepCopy(inner) end
	return setmetatable(copy, getmetatable(value))
end

local function ParentOf(ent)
	return ent.BuildDupeInfo and ent.BuildDupeInfo.DupeParentID
end

local function PosOf(ent)
	local physics = ent.PhysicsObjects and ent.PhysicsObjects[0]
	return physics and physics.Pos
end

local function Near(a, b, tolerance)
	return a and b and math.abs(a.x - b.x) <= tolerance and math.abs(a.y - b.y) <= tolerance and math.abs(a.z - b.z) <= tolerance
end

local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

-- The ids in list, sorted, as one string, so two id lists compare as sets.
local function SetKey(list)
	local copy = {}
	for index, id in ipairs(list or {}) do copy[index] = id end
	table.sort(copy)
	return table.concat(copy, ",")
end

local function HasId(list, id)
	for _, entry in ipairs(list or {}) do if entry.id == id then return true end end
	return false
end

-- The faults of one built dupe: { rule, text } for each rule it breaks (none when it is sound).
local function StructureFaults(dupe)
	local faults, ents = {}, dupe.Entities
	local classes, parentless, wheels, lowest = {}, 0, 0, math.huge
	for index, ent in ipairs(ents) do
		classes[ent.Class] = (classes[ent.Class] or 0) + 1
		local parent = ParentOf(ent)
		if parent == nil then
			parentless = parentless + 1
			if ent.Class == "prop_physics" then
				wheels = wheels + 1
				local pos = PosOf(ent)
				if pos then lowest = math.min(lowest, pos.z) end
			end
		elseif type(parent) ~= "number" or parent < 1 or parent > #ents or parent ~= math.floor(parent) then
			faults[#faults + 1] = { rule = "every parent names an entity", text = "entity " .. index .. " (" .. tostring(ent.Class) .. ") names " .. tostring(parent) }
		end
		local colour = ent.EntityMods and ent.EntityMods.colour
		if ent.Class == "acf_baseplate" and not (colour and colour.Color and colour.Color.a == 0) then
			faults[#faults + 1] = { rule = "the baseplate is not drawn", text = "the baseplate shows as a grey grid slab under the hull" }
		end
		if ent.Class == "starfall_prop" and #(ent.sfmeshdata or {}) > MAX_CONVEXES then
			faults[#faults + 1] = { rule = "armour props within 10 convexes", text = "armour prop " .. index .. " has " .. #ent.sfmeshdata .. " convexes" }
		end
	end
	if #ents >= MAX_ENTITIES then faults[#faults + 1] = { rule = "under 80 entities", text = #ents .. " entities" } end
	if parentless > MAX_PARENTLESS then faults[#faults + 1] = { rule = "at most 11 unparented entities", text = parentless .. " unparented" } end
	if wheels ~= WHEELS then faults[#faults + 1] = { rule = "four unparented wheels", text = wheels .. " unparented wheels" } end
	for _, class in ipairs({ "acf_engine", "acf_gearbox", "acf_gun", "acf_baseplate", "acf_controller" }) do
		if classes[class] ~= 1 then
			faults[#faults + 1] = { rule = "one each of engine, gearbox, gun, baseplate and controller", text = (classes[class] or 0) .. " " .. class }
		end
	end
	for _, class in ipairs({ "acf_fueltank", "acf_ammo" }) do
		if not classes[class] then faults[#faults + 1] = { rule = "fuel and ammo present", text = "no " .. class } end
	end
	local groundCentre = TW.Chassis.GROUND + TW.Chassis.WHEEL_RADIUS
	if math.abs(lowest - groundCentre) > GROUND_TOLERANCE then
		faults[#faults + 1] = { rule = "lowest wheel on the ground", text = "lowest wheel centre " .. tostring(lowest) .. ", want " .. tostring(groundCentre) }
	end
	return faults
end

-- A recipe's packed design, as Foundry.DupeV2 makes it.
local function DesignOf(recipe)
	local choice = TW.Designer.Choose(TW.Foundry.Brief(recipe))
	return choice and TW.Pack.Design(choice, { seed = recipe.Seed })
end

-- The design's slabs as Foundry.DupeV2 builds them: both shells and its armour plates and bays moved into the generator's frame, then Slabs.Build. Each
-- slab's outer corners are its face's corners table, so faceOf[slab.outer] is the face it came from.
local function SlabsOf(design)
	local move = TW.Chassis.FromPack(design).move
	local bodies, faceOf = {}, {}
	local items = { { design.hull.shell, "hull" }, { design.turret.shell, "turret" } }
	for _, body in ipairs(design.trackArmour or {}) do items[#items + 1] = { body, body.name } end -- plates over the running gear
	for _, body in ipairs(design.bayArmour or {}) do items[#items + 1] = { body, body.name } end -- closed bays inside the hull
	for _, item in ipairs(items) do
		local faces = {}
		for i, face in ipairs(item[1].faces) do
			local copy, corners = {}, {}
			for key, value in pairs(face) do copy[key] = value end
			for j, corner in ipairs(face.corners) do corners[j] = move(corner) end
			copy.corners = corners
			faces[i], faceOf[corners] = copy, face
		end
		bodies[#bodies + 1] = { name = item[2], faces = faces }
	end
	-- in the props' order: Slabs.Pack keeps one open prop a part, so later hull bodies join the hull's prop after the turret's slabs
	local ordered = {}
	for _, prop in ipairs(TW.Slabs.Pack(TW.Slabs.Build(bodies))) do
		for _, slab in ipairs(prop.slabs) do ordered[#ordered + 1] = slab end
	end
	return ordered, faceOf
end

-- The faults of one built dupe against its packed design: { rule, text } for each design rule it breaks. depth: the largest
-- difference between a slab's geometric depth (its inner points below its outer plane) and its face's need, measured only.
local function DesignFaults(dupe, design)
	local faults, ents, kit = {}, dupe.Entities, TW.Toolkit
	local function Fault(rule, text) faults[#faults + 1] = { rule = rule, text = text } end
	local move = TW.Chassis.FromPack(design).move
	local function At(p) return TW.Slabs.ToDupe(move(p)) end
	local byName, turret = design.byName, design.turret
	local partsOf = { fuel = {}, ammo = {}, crew = {} }
	local ringMotor, trunnionMotor
	for _, part in ipairs(design.parts) do
		if partsOf[part.kind] then table.insert(partsOf[part.kind], part) end
		if part.kind == "motor" and part.acf.drives == "ring" then ringMotor = part end
		if part.kind == "motor" and part.acf.drives == "trunnion" then trunnionMotor = part end
	end

	local idsOf, ringId, trunnionId, gunId, gearboxId = {}, nil, nil, nil, nil
	for index, ent in ipairs(ents) do
		idsOf[ent.Class] = idsOf[ent.Class] or {}
		table.insert(idsOf[ent.Class], index)
		local data = ent.ACF_UserData or {}
		if ent.Class == "acf_turret" and data.Turret and data.Turret.Type == "ACF.Turrets.Drive.Horizontal" then ringId = index end
		if ent.Class == "acf_turret" and data.Turret and data.Turret.Type == "ACF.Turrets.Drive.Vertical" then trunnionId = index end
		if ent.Class == "acf_gun" then gunId = index end
		if ent.Class == "acf_gearbox" then gearboxId = index end
	end

	-- crew: the dupe's crew entities, in order, are the design's crew parts with their roles
	local crewIds = idsOf.acf_crew or {}
	if #crewIds ~= #partsOf.crew then Fault(DESIGN_RULES[1], #crewIds .. " crew entities for " .. #partsOf.crew .. " crew parts") end
	for n, part in ipairs(partsOf.crew) do
		local ent = ents[crewIds[n] or 0]
		local role = ent and ent.ACF_UserData and ent.ACF_UserData.CrewTypeID
		if role ~= part.role then Fault(DESIGN_RULES[1], "crew part " .. n .. " is a " .. tostring(part.role) .. ", its entity a " .. tostring(role)) end
	end

	-- the remote turret controller: one, linked to the gunner, exactly when the gunner rides the hull
	local hullGunners = 0
	for _, part in ipairs(partsOf.crew) do
		if part.role == "Gunner" and part.mount ~= "turret" then hullGunners = hullGunners + 1 end
	end
	local screens = idsOf.acf_turret_controller or {}
	if #screens ~= hullGunners then
		Fault(DESIGN_RULES[2], #screens .. " turret controllers for " .. hullGunners .. " hull gunners")
	end
	for _, id in ipairs(screens) do
		local crew = ents[ents[id].ACF_UserData.Crew or 0]
		if not (crew and crew.Class == "acf_crew" and crew.ACF_UserData.CrewTypeID == "Gunner" and ParentOf(crew) == 1) then
			Fault(DESIGN_RULES[2], "turret controller " .. id .. " is not linked to a hull gunner")
		end
	end

	-- the gearbox's wheels: the four unparented wheels
	local wheelIds = {}
	for _, id in ipairs(idsOf.prop_physics or {}) do
		if ParentOf(ents[id]) == nil then wheelIds[#wheelIds + 1] = id end
	end
	local driven = gearboxId and ents[gearboxId].ACF_UserData.Wheels
	if #wheelIds ~= WHEELS or SetKey(driven) ~= SetKey(wheelIds) then
		Fault(DESIGN_RULES[3], "gearbox wheels {" .. SetKey(driven) .. "}, unparented wheels {" .. SetKey(wheelIds) .. "}")
	end

	-- the gun's crates: the stage 1 crates and only those, each crate at its design part's stage
	local ammoIds, stageOne = idsOf.acf_ammo or {}, {}
	for n, id in ipairs(ammoIds) do
		local stage = ents[id].ACF_UserData.AmmoStage
		if stage == 1 then stageOne[#stageOne + 1] = id end
		local part = partsOf.ammo[n]
		if part and stage ~= (part.acf.stage or 1) then Fault(DESIGN_RULES[4], "crate " .. id .. " is stage " .. tostring(stage) .. ", its part " .. tostring(part.acf.stage)) end
	end
	local linked = gunId and ents[gunId].ACF_UserData.Crates
	if SetKey(linked) ~= SetKey(stageOne) then
		Fault(DESIGN_RULES[4], "gun crates {" .. SetKey(linked) .. "}, stage 1 crates {" .. SetKey(stageOne) .. "}")
	end
	-- the packer sizes a crate for the class's widest case; ACF builds that case only at NeckingScale 1 (a missing or
	-- negative scale derives the case from CaseScale, absent here, so 1: no necking)
	for _, id in ipairs(ammoIds) do
		local data = ents[id].ACF_UserData
		local rounds = { data.AmmoType }
		for _, round in ipairs(data.Rounds or {}) do rounds[#rounds + 1] = round end
		for _, round in ipairs(rounds) do
			local scale = round.Data and round.Data.NeckingScale
			if scale ~= 1 then Fault(DESIGN_RULES[8], "crate " .. id .. " has NeckingScale " .. tostring(scale)) end
		end
	end

	-- catalogue ids: every typed ACF entity, the crew's type and model, the ammo's weapon, the autoloader's model, the armour
	for index, ent in ipairs(ents) do
		local data, typed = ent.ACF_UserData or {}, TYPED[ent.Class]
		if typed then
			local value = data[typed.field] and data[typed.field].Type
			local id = type(value) == "string" and value:sub(1, #typed.prefix) == typed.prefix and value:sub(#typed.prefix + 1)
			if not (id and HasId(typed.list(kit), id)) then Fault(DESIGN_RULES[5], ent.Class .. " " .. index .. " names " .. tostring(value)) end
		elseif ent.Class:sub(1, 4) == "acf_" and not UNTYPED[ent.Class] then
			Fault(DESIGN_RULES[5], "entity " .. index .. " is " .. ent.Class .. ", a class the test does not know")
		end
		if ent.Class == "acf_crew" and not (HasId(kit.crew, data.CrewTypeID) and HasId(kit.crew_models, data.CrewModelID)) then
			Fault(DESIGN_RULES[5], "crew " .. index .. " is " .. tostring(data.CrewTypeID) .. " / " .. tostring(data.CrewModelID))
		end
		if ent.Class == "acf_ammo" then
			local weapon = data.Weapon and data.Weapon.Type
			local id = type(weapon) == "string" and weapon:match("^ACF%.Guns%.(.+)$")
			if not (id and HasId(kit.guns, id)) then Fault(DESIGN_RULES[5], "crate " .. index .. " names " .. tostring(weapon)) end
		end
		if ent.Class == "acf_autoloader" and ent.Model ~= kit.turret.autoloader.model then
			Fault(DESIGN_RULES[5], "autoloader " .. index .. " is " .. tostring(ent.Model))
		end
		if ent.Class == "starfall_prop" then
			for _, material in ipairs(ent.EntityMods.ACF_ArmorMesh.Materials) do
				if not HasId(kit.armor, material) then Fault(DESIGN_RULES[5], "armour prop " .. index .. " is " .. tostring(material)) end
			end
		end
	end

	-- positions: every ACF entity at its design part's origin (the drives at the ring's and trunnion's), through FromPack
	-- and ToDupe. The baseplate and the AIO controller are placed from the hull, not from a part, and are left out.
	local nth, motorOf = {}, {}
	if ringId then motorOf[ents[ringId].ACF_UserData.Motor or 0] = ringMotor end
	if trunnionId then motorOf[ents[trunnionId].ACF_UserData.Motor or 0] = trunnionMotor end
	local single = { acf_engine = "engine", acf_gearbox = "gearbox", acf_gun = "gun", acf_turret_gyro = "gyro", acf_turret_controller = "screen",
		acf_autoloader = "autoloader" }
	local listed = { acf_fueltank = "fuel", acf_ammo = "ammo", acf_crew = "crew" }
	for index, ent in ipairs(ents) do
		local class, want = ent.Class, nil
		if single[class] then
			want = byName[single[class]] and At(byName[single[class]].origin)
		elseif listed[class] then
			nth[class] = (nth[class] or 0) + 1
			local part = partsOf[listed[class]][nth[class]]
			want = part and At(part.origin)
		elseif class == "acf_turret_motor" then
			want = motorOf[index] and At(motorOf[index].origin)
		elseif index == ringId then
			want = At(turret.ring.pos)
		elseif index == trunnionId then
			want = At(turret.trunnion.pos)
		end
		local placed = class:sub(1, 4) == "acf_" and class ~= "acf_baseplate" and class ~= "acf_controller"
		if placed and not Near(PosOf(ent), want, POSITION_TOLERANCE) then
			Fault(DESIGN_RULES[6], class .. " " .. index .. (want and " is off its design origin" or " has no design part"))
		end
	end
	for class, kind in pairs(listed) do
		if (nth[class] or 0) ~= #partsOf[kind] then Fault(DESIGN_RULES[6], (nth[class] or 0) .. " " .. class .. " for " .. #partsOf[kind] .. " " .. kind .. " parts") end
	end

	-- armour: the dupe's convexes, in order, are the design's slabs, and each slab is as thick as its face's need
	local slabs, faceOf = SlabsOf(design)
	local convexes = {}
	for _, ent in ipairs(ents) do
		if ent.Class == "starfall_prop" then
			local origin = PosOf(ent)
			for _, convex in ipairs(ent.sfmeshdata) do convexes[#convexes + 1] = { origin = origin, points = convex } end
		end
	end
	if #convexes ~= #slabs then Fault(DESIGN_RULES[7], #convexes .. " armour convexes for " .. #slabs .. " slabs") end
	local depth = 0
	for i, slab in ipairs(slabs) do
		local face = faceOf[slab.outer]
		local need = face and face.need
		if type(need) ~= "number" then
			Fault(DESIGN_RULES[7], "slab " .. i .. " has no face need")
		else
			if math.abs(slab.thickness - need) > THICKNESS_TOLERANCE then
				Fault(DESIGN_RULES[7], string.format("slab %d is %.6f thick, its face needs %.6f", i, slab.thickness, need))
			end
			local outer = Dot(slab.normal, slab.outer[1])
			for _, p in ipairs(slab.inner) do depth = math.max(depth, math.abs(outer - Dot(slab.normal, p) - need)) end
		end
		local convex = convexes[i]
		local same = convex and #convex.points == #slab.points
		for j, point in ipairs(slab.points) do
			if not same then break end
			local p, placed = convex.points[j], TW.Slabs.ToDupe(point)
			same = Near({ x = convex.origin.x + p.x, y = convex.origin.y + p.y, z = convex.origin.z + p.z }, placed, THICKNESS_TOLERANCE)
		end
		if not same then Fault(DESIGN_RULES[7], "armour convex " .. i .. " is not its slab") end
	end
	return faults, depth
end

-- Whether rule is among faults; prints the first fault it finds for that rule.
local function Breaks(faults, rule)
	for _, fault in ipairs(faults) do
		if fault.rule == rule then
			print("  broken copy fails \"" .. rule .. "\": " .. fault.text)
			return true
		end
	end
	return false
end

-- Each design rule must fail on a copy of a real dupe broken the way the rule guards against.
local function SelfTest(check, dupe, design)
	local function First(ents, class)
		for index, ent in ipairs(ents) do if ent.Class == class then return index, ent end end
	end
	local breakers = {
		function(copy) local _, crew = First(copy.Entities, "acf_crew") crew.ACF_UserData.CrewTypeID = crew.ACF_UserData.CrewTypeID == "Driver" and "Loader" or "Driver" end,
		function(copy)
			copy.Entities[#copy.Entities + 1] = { Class = "acf_turret_controller", ACF_UserData = { Crew = 0 }, BuildDupeInfo = { DupeParentID = 1 },
				PhysicsObjects = { [0] = { Pos = Vector(0, 0, 0) } } }
		end,
		function(copy) local _, gearbox = First(copy.Entities, "acf_gearbox") table.remove(gearbox.ACF_UserData.Wheels) end,
		function(copy) local _, gun = First(copy.Entities, "acf_gun") gun.ACF_UserData.Crates = {} end,
		function(copy) local _, engine = First(copy.Entities, "acf_engine") engine.ACF_UserData.Engine.Type = "ACF.Engines.NoSuchEngine" end,
		function(copy) local _, engine = First(copy.Entities, "acf_engine") engine.PhysicsObjects[0].Pos = Vector(PosOf(engine).x + 0.01, PosOf(engine).y, PosOf(engine).z) end,
	}
	for index, breaker in ipairs(breakers) do
		local copy = DeepCopy(dupe)
		breaker(copy)
		check(Breaks(DesignFaults(copy, design), DESIGN_RULES[index]), "foundry v2: a broken dupe fails \"" .. DESIGN_RULES[index] .. "\"")
	end
	-- armour thinner than its need: the same dupe against a design whose first hull face needs more
	local face = design.hull.shell.faces[1]
	local need = face.need
	face.need = (need or 0) + 0.01
	check(Breaks(DesignFaults(dupe, design), DESIGN_RULES[7]), "foundry v2: a broken dupe fails \"" .. DESIGN_RULES[7] .. "\"")
	face.need = need
	local necked = DeepCopy(dupe)
	local _, crate = First(necked.Entities, "acf_ammo")
	crate.ACF_UserData.AmmoType = { Type = crate.ACF_UserData.AmmoType.Type, Data = { RoundLength = 1, PropellantScale = 1 } }
	check(Breaks(DesignFaults(necked, design), DESIGN_RULES[8]), "foundry v2: a broken dupe fails \"" .. DESIGN_RULES[8] .. "\"")
	check(#DesignFaults(dupe, design) == 0, "foundry v2: the unbroken dupe passes every design rule")
end

return function(check, root)
	-- the generator's modules this test needs, each loaded unless an earlier test already did (pack_test.lua runs later)
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer", "sv_pack" }) do
		local module = name:gsub("^sv_", "")
		module = module:sub(1, 1):upper() .. module:sub(2)
		if not TW[module] or (module == "Toolkit" and not TW.Toolkit.engines) then dofile(root .. "lua/tw/" .. name .. ".lua") end
	end
	local foundry = TW and TW.Foundry
	if not (foundry and foundry.DupeV2 and TW.Designer and TW.Pack and TW.Chassis and TW.Slabs and TW.Toolkit) then
		print("foundry v2: built 0 of 0, refused 0")
		check(false, "foundry v2: the version 2 build is loaded")
		return
	end

	util = util or {}
	file = file or {}
	local saved = { CRC = util.CRC, Compress = util.Compress, TableToJSON = util.TableToJSON, Read = file.Read, Count = table.Count }
	table.Count = table.Count or function(tbl)
		local count = 0
		for _ in pairs(tbl) do count = count + 1 end
		return count
	end
	util.CRC = function(text) return tostring(#text) end
	util.Compress = function(text) return text end
	util.TableToJSON = function(tbl) return ShowValue(tbl) end
	file.Read = function() return nil end

	local recipes = {}
	for index = 1, RECIPE_COUNT do
		recipes[index] = { Class = "tank", Seed = 5000 + index * 37, Tier = (index - 1) % 4,
			Schools = { SCHOOL_NAMES[(index - 1) % #SCHOOL_NAMES + 1] }, Livery = "woodland" }
	end
	local built, refusals = {}, {}
	for _, recipe in ipairs(recipes) do
		local dupe, why = foundry.DupeV2(recipe)
		if dupe then
			built[#built + 1] = { recipe = recipe, dupe = dupe }
		else
			refusals[#refusals + 1] = string.format("seed %d tier %d school %s: %s", recipe.Seed, recipe.Tier, recipe.Schools[1], tostring(why))
		end
	end
	print(string.format("foundry v2: built %d of %d, refused %d", #built, #recipes, #refusals))
	for _, line in ipairs(refusals) do print("  refused: " .. line) end

	check(#recipes >= RECIPE_COUNT, "foundry v2: at least 100 recipes are tried")
	check(#built >= 90, "foundry v2: at least 90 of the recipes build (" .. #built .. ")")

	local ruleFails, ruleFirst, sizes, convexTotals, physical, masses, depth = {}, {}, {}, {}, {}, {}, 0
	local function Count(rule, seed, text)
		ruleFails[rule] = (ruleFails[rule] or 0) + 1
		if not ruleFirst[rule] then ruleFirst[rule] = "seed " .. seed .. ": " .. text end
	end
	for index, item in ipairs(built) do
		for _, fault in ipairs(StructureFaults(item.dupe)) do Count(fault.rule, item.recipe.Seed, fault.text) end
		local design = DesignOf(item.recipe)
		if not design then
			for _, rule in ipairs(DESIGN_RULES) do Count(rule, item.recipe.Seed, "the design did not rebuild") end
		else
			if index == 1 then SelfTest(check, item.dupe, design) end
			local faults, worst = DesignFaults(item.dupe, design)
			for _, fault in ipairs(faults) do Count(fault.rule, item.recipe.Seed, fault.text) end
			depth = math.max(depth, worst)
			masses[#masses + 1] = design.mass and design.mass.total or 0
		end
		sizes[#sizes + 1] = #item.dupe.Entities
		local convexes, unparented = 0, 0
		for _, ent in ipairs(item.dupe.Entities) do
			if ent.Class == "starfall_prop" then convexes = convexes + #ent.sfmeshdata end
			if ParentOf(ent) == nil then unparented = unparented + 1 end
		end
		convexTotals[#convexTotals + 1], physical[#physical + 1] = convexes, unparented
	end
	for _, rule in ipairs(RULES) do
		check((ruleFails[rule] or 0) == 0, "foundry v2: " .. rule .. " fails for " .. (ruleFails[rule] or 0) .. " built dupes; first: " .. tostring(ruleFirst[rule]))
	end
	for _, rule in ipairs(DESIGN_RULES) do
		check((ruleFails[rule] or 0) == 0, "foundry v2: " .. rule .. " fails for " .. (ruleFails[rule] or 0) .. " built dupes; first: " .. tostring(ruleFirst[rule]))
	end

	if #built > 0 then
		local again = foundry.DupeV2(built[1].recipe)
		check(again ~= nil and ShowValue(again.Entities) == ShowValue(built[1].dupe.Entities), "foundry v2: the same recipe gives the same dupe")
	end
	-- Dressed (the war's prebuild): the same machine, only its look differs. Every armour and ACF part of the undressed
	-- dupe is there, in the same place; the visual meshes may differ. A few recipes keep the test quick.
	for _, name in ipairs({ "sv_dress", "sv_dress_skin", "sv_dress_form", "sv_dress_wear" }) do
		local loaded = { sv_dress = TW.Dress, sv_dress_skin = TW.Dress and TW.Dress.Panels, sv_dress_form = TW.Dress and TW.Dress.Form,
			sv_dress_wear = TW.Dress and TW.Dress.Wear }
		if not loaded[name] then dofile(root .. "lua/tw/" .. name .. ".lua") end
	end
	local dressedOk, dressedTried, savedPrint = 0, 0, print
	for index = 1, math.min(6, #built) do
		local item = built[index]
		print = function() end
		local dressed = foundry.DupeV2(item.recipe, { dress = true })
		print = savedPrint
		dressedTried = dressedTried + 1
		local function Machine(dupe)
			local out = {}
			for _, ent in ipairs(dupe.Entities) do
				local phys = ent.PhysicsObjects and ent.PhysicsObjects[0] or {}
				if ent.Class ~= "sent_prop2mesh" then out[#out + 1] = ent.Class .. ShowValue(phys.Pos) .. ShowValue(phys.Angle) end
			end
			table.sort(out)
			return table.concat(out, ";")
		end
		if dressed and Machine(dressed) == Machine(item.dupe) then dressedOk = dressedOk + 1 end
	end
	check(dressedTried > 0 and dressedOk == dressedTried, "foundry v2: a dressed tank is the same machine as the plain one (" .. dressedOk .. " of " .. dressedTried .. ")")

	local savedCV = TW.CV
	TW.CV = setmetatable({ VehicleGen = { GetInt = function() return 2 end } }, { __index = savedCV })
	local ifv = foundry.Dupe({ Class = "ifv", Seed = 2101, Tier = 0, Schools = { "slab" }, Livery = "woodland" })
	local tank = foundry.Dupe(recipes[1])
	-- a recipe's Version overrides the setting: the version 2 branch says so when it has nothing prebuilt
	local said, savedPrint = {}, print
	local function Asked(recipe)
		said = {}
		local savedLoud = rawget(TW.CV, "DebugPrint")
		TW.CV.DebugPrint = { GetBool = function() return true end }
		print = function(line) said[#said + 1] = tostring(line) end
		local dupe = foundry.Dupe(recipe)
		print, TW.CV.DebugPrint = savedPrint, savedLoud
		for _, line in ipairs(said) do if line:find("v2 not built yet", 1, true) then return true, dupe end end
		return false, dupe
	end
	local function WithVersion(version)
		local copy = {}
		for key, value in pairs(recipes[1]) do copy[key] = value end
		copy.Version = version
		return copy
	end
	local askedAtTwo, pinnedOne = Asked(WithVersion(1))
	TW.CV = setmetatable({ VehicleGen = { GetInt = function() return 1 end } }, { __index = savedCV })
	local askedAtOne, pinnedTwo = Asked(WithVersion(2))
	TW.CV = savedCV
	check(not askedAtTwo and pinnedOne ~= nil, "foundry v2: a recipe at Version 1 builds version 1 with the setting at 2")
	check(askedAtOne and pinnedTwo ~= nil, "foundry v2: a recipe at Version 2 asks for version 2 with the setting at 1")
	util.CRC, util.Compress, util.TableToJSON, file.Read, table.Count = saved.CRC, saved.Compress, saved.TableToJSON, saved.Read, saved.Count
	check(ifv ~= nil, "foundry v2: with the setting at 2, an ifv still builds through version 1")
	check(tank ~= nil, "foundry v2: with the setting at 2, a tank not built ahead still builds through version 1")

	local frontBrief = foundry.Brief({ Schools = { "front" }, Tier = 3, Seed = 9 })
	check(frontBrief.school == "frontengine" and frontBrief.level == 2 and frontBrief.seed == 9,
		"foundry v2: a front school at tier 3 briefs frontengine at level 2")
	local bareBrief = foundry.Brief({ Schools = {}, Tier = 1, Seed = 9 })
	check(bareBrief.school == "protected" and bareBrief.level == 0, "foundry v2: no known school briefs protected, and tier 1 is level 0")
	local known = true
	for _, name in ipairs(SCHOOL_NAMES) do
		local brief = foundry.Brief({ Schools = { name }, Tier = 2, Seed = 1 })
		if not TW.Designer.SCHOOLS[brief.school] then known = false end
	end
	check(known, "foundry v2: every school the foundry names briefs a designer school")

	if #sizes > 0 then
		print(string.format("foundry v2: entities min %d, median %d, max %d", math.min(unpack(sizes)), Median(sizes), math.max(unpack(sizes))))
		print(string.format("foundry v2: unparented (physical) entities min %d, median %d, max %d", math.min(unpack(physical)), Median(physical),
			math.max(unpack(physical))))
		print(string.format("foundry v2: convexes in armour min %d, median %d, max %d", math.min(unpack(convexTotals)), Median(convexTotals),
			math.max(unpack(convexTotals))))
		print(string.format("foundry v2: largest slab depth off its need %.6f (the mitred corners' least-squares solve)", depth))
	end
	if #masses > 0 then
		print(string.format("foundry v2: design mass over %d designs min %.0f, median %.0f, max %.0f", #masses,
			math.min(unpack(masses)), Median(masses), math.max(unpack(masses))))
	end
end
