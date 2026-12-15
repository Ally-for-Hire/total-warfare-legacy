-- The foundry (TOTAL_WARFARE.md strokes D and F): every faction with a style fields vehicles the procedural generator
-- (VEHICLE_GEN.md: sv_style ... sv_chassis) designs in that style, not public dupes. A style names the design schools it
-- blends, the bias it gives them (Style.DOCTRINES: protection, mobility, firepower), the research tier its vehicles are
-- built at, its classes and its livery. Each class becomes Foundry.MARKS vehicle-library entries (IDs "gen:<faction>/<class>"
-- and "gen:<faction>/<class>/<mark>", Pack "works_<faction>") carrying a recipe (entry.Generated: class, seed, tier, livery,
-- schools, doctrine) instead of a file: V.Decode builds the dupe from it the first time it is needed (Foundry.Dupe), so
-- nothing is written to disk. Seeds come from the faction id, the mark and a salt drawn on every load, so each map load
-- fields new designs. The faction's roster gains an acf row naming its pack
-- (in memory, never saved over a faction file), so its bases buy only their own works.
-- A faction file may set Works = { Schools, Bias, Tier, Classes, Livery, Form (a Style.FORMS key) } to style its own faction; Works = false
-- fields the library as before.
TW = TW or {}
local Foundry = TW.Foundry or {}
TW.Foundry = Foundry

Foundry.STYLES = {
	combine = { Schools = { "unmanned", "arrow" }, Bias = "firepower", Tier = 3, Classes = { "tank", "ifv", "aa", "supply" }, Livery = "overwatch", Form = "alien" },
	civil_protection = { Schools = { "slab", "heavy" }, Bias = "protection", Tier = 2, Classes = { "apc", "ifv", "tank", "spg", "supply" }, Livery = "metro", Form = "bunker" },
	resistance = { Schools = { "dome", "cast" }, Bias = "mobility", Tier = 1, Classes = { "apc", "ifv", "tank", "supply" }, Livery = "scrap", Form = "scrap" },
}
Foundry.TYPES = { tank = "MBT", ifv = "IFV", apc = "Transport", spg = "SPG", aa = "AA", supply = "Logistics" } -- TW.Types per class
Foundry.LABELS = { tank = "battle tank", ifv = "fighting vehicle", apc = "carrier", spg = "howitzer", aa = "flak tank", supply = "supply carrier" }
-- The designer school and level a version 2 build uses. These are defaults awaiting the owner's choice.
local SCHOOL_OF = { slab = "protected", heavy = "protected", desert = "protected", dome = "compact", cast = "compact", unmanned = "unmanned", front = "frontengine", arrow = "frontengine" }
local LEVEL_OF = { [0] = 0, 0, 1, 2 } -- research tier to designer level: tiers 0 and 1 share level 0
-- Version 2 dupes built ahead by a job (Foundry.Prebuild), by recipe key; Foundry.Dupe serves one when the setting is 2.
local V2_BUILT = Foundry.V2Built or {} -- kept on Foundry: a Lua refresh of this file must not drop the built tanks
Foundry.V2Built = V2_BUILT
local V2_WANTED = {} -- keys asked for before they were built: the prebuild takes those first

--- A faction's style: its file's Works, else the shipped one, else nil (it fields the library).
function Foundry.StyleOf(faction)
	if faction.Works == false then return nil end
	if type(faction.Works) == "table" then return faction.Works end
	return Foundry.STYLES[faction.Id]
end

--- A seed from a faction id and a class index (the base design; Foundry.Salt and the mark vary it).
function Foundry.Seed(id, index)
	local hash = 0
	for i = 1, #id do hash = (hash * 31 + id:byte(i)) % 100000 end
	return hash + index * 7919
end

-- Each class is fielded in MARKS designs (Mk I keeps the plain id "gen:<faction>/<class>", later marks add "/<mark>"),
-- each its own library entry, so the buyer chooses between them and learns which works. Foundry.Salt (drawn on every
-- Publish, 0 until then) shifts every seed, so a new map load fields new designs.
Foundry.MARKS = 3
Foundry.Salt = Foundry.Salt or 0
local MARK_NAMES = { "Mk I", "Mk II", "Mk III", "Mk IV", "Mk V" }
local MARK_STEP = 15485863
-- These marks of a faction's tank are designed from requirements (sv_concept.lua), the rest from its style.
local CONCEPT_MARKS = { [2] = "mbt", [3] = "light_tank" }
-- The designed ones stay out of the war until their builds pass a look gate (gun through the turret, turret narrower than
-- the hull, wheels inside the track, a low hull); version 1 stands in for them.
Foundry.DESIGNED = false

--- The library entries for a faction's style: { [id] = entry }.
function Foundry.Entries(faction, style)
	local out = {}
	for index, class in ipairs(style.Classes or {}) do
		local base = Foundry.Seed(faction.Id, index)
		for mark = 1, Foundry.MARKS do
			local id = "gen:" .. faction.Id .. "/" .. class .. (mark > 1 and ("/" .. mark) or "")
			out[id] = { ID = id, Name = string.format("%s %s %s", faction.Name, Foundry.LABELS[class] or class, MARK_NAMES[mark] or ("Mk " .. mark)),
				Pack = "works_" .. faction.Id, PackName = faction.Name .. " works", Author = "TW foundry", Type = Foundry.TYPES[class] or "MBT",
				Mobility = "Tracked", Enabled = true, Role = "auto",
				Generated = { Class = class, Seed = (base + Foundry.Salt + (mark - 1) * MARK_STEP) % 2147483647, Fallback = base, Tier = style.Tier or 2,
					Livery = style.Livery or "woodland", Schools = style.Schools, Bias = style.Bias, Form = style.Form, Concept = class == "tank" and CONCEPT_MARKS[mark] or nil } }
		end
	end
	return out
end

--- The roster row that arms a faction from its works (added once).
function Foundry.Arm(faction)
	local pack = "works_" .. faction.Id
	for _, row in ipairs(faction.Roster) do if row.Provider == "acf" and row.Entry == pack then return false end end
	faction.Roster[#faction.Roster + 1] = { Provider = "acf", Entry = pack, Role = "armor" }
	return true
end

--- Puts every styled faction's works in Library and arms the faction with them. Returns how many entries.
function Foundry.Publish(library)
	local factions = TW.FactionData
	if not (factions and TW.Chassis) then return 0 end
	for id, entry in pairs(library) do if istable(entry) and entry.Generated then library[id] = nil end end
	for key in pairs(V2_BUILT) do V2_BUILT[key] = nil end
	Foundry.Salt = math.random(1, 999983) -- new designs every load (Foundry.Entries)
	local count = 0
	for _, faction in ipairs(factions.List) do
		local style = Foundry.StyleOf(faction)
		if style then
			for id, entry in pairs(Foundry.Entries(faction, style)) do library[id], count = entry, count + 1 end
			Foundry.Arm(faction)
		end
	end
	TW.Print(string.format("[TW] foundry: %d generated vehicles in the library", count))
	local setting = TW.CV and TW.CV.VehicleGen
	if setting and setting:GetInt() == 2 then Foundry.Prebuild(library) end
	return count
end

--- A recipe's design (Style.Vehicle in the faction's schools, bias and form, fitted by Layout.Fit). A form pushes past what
--- real schools build, so a seed whose crew, engine or troops do not fit gives way to the next (up to FIT_TRIES), keeping
--- the design the same every map. Returns the design and the seed used.
local FIT_TRIES = 8
function Foundry.Design(recipe)
	local design
	for try = 0, FIT_TRIES - 1 do
		local seed = recipe.Seed + try * 104729
		local fitted, _, _, misfit = TW.Layout.Fit(TW.Style.Vehicle(seed, { class = recipe.Class, schools = recipe.Schools,
			doctrine = recipe.Bias, form = recipe.Form, tier = recipe.Tier }), 2)
		design = fitted
		if not misfit then return design, seed end
	end
	-- A varied seed that never fits falls back to the class's base design, which the tests prove fits.
	if recipe.Fallback and recipe.Fallback ~= recipe.Seed then
		return Foundry.Design({ Class = recipe.Class, Seed = recipe.Fallback, Tier = recipe.Tier, Schools = recipe.Schools, Bias = recipe.Bias, Form = recipe.Form })
	end
	return design, recipe.Seed
end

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

-- Drops the vehicle library's cached build of every generated entry Wanted accepts: the library decodes a generated
-- vehicle once and keeps it, so without this the next spawn would field the build made before.
local function Uncache(library, wanted)
	local cache = TW.Vehicles and TW.Vehicles.Cache
	if not cache then return end
	for id, entry in pairs(library) do
		if istable(entry) and entry.Generated and wanted(entry.Generated) then cache[id] = nil end
	end
end

--- Builds every tank recipe's version 2 dupe, dressed (TW.Dress: chamfered shell, fittings, raised panels, camouflage),
--- inside a job (TW.Job), so the game never builds one on its main thread. Foundry.Dupe serves each once it is built and
--- falls back to version 1 until then; a tank the dress refuses is built undressed. Prints one line per recipe.
function Foundry.Prebuild(library)
	local recipes = {}
	local new = GetConVar and GetConVar("tw_builder") -- the new builder designs tanks itself: version 2 would go unused
	for _, entry in pairs(new and new:GetBool() and {} or library) do
		if istable(entry) and entry.Generated and entry.Generated.Class == "tank" and not (Foundry.DESIGNED and entry.Generated.Concept) then recipes[#recipes + 1] = entry.Generated end
	end
	table.sort(recipes, function(a, b) return V2Key(a) < V2Key(b) end)
	return TW.Job("foundry_v2", function()
		while recipes[1] do
			local pick = 1
			for i = 1, #recipes do
				if V2_WANTED[V2Key(recipes[i])] then pick = i break end
			end
			local recipe = table.remove(recipes, pick)
			local dupe, why = Foundry.DupeV2(recipe, { dress = true })
			if not dupe then
				TW.Print(string.format("[TW] foundry: v2 dress refused %s seed %d: %s; built undressed", recipe.Class, recipe.Seed, tostring(why)))
				dupe, why = Foundry.DupeV2(recipe)
			end
			if dupe then
				V2_BUILT[V2Key(recipe)] = dupe
				Uncache(library, function(other) return other == recipe end)
				TW.Print(string.format("[TW] foundry: built v2 %s seed %d tier %d", recipe.Class, recipe.Seed, recipe.Tier))
			else
				TW.Print(string.format("[TW] foundry: v2 refused %s seed %d: %s; built v1", recipe.Class, recipe.Seed, tostring(why)))
			end
			coroutine.yield()
		end
	end)
end

-- tw_vehicle_gen changed mid-game: the tanks cached from the other generator are dropped, and at 2 they are built ahead.
if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_vehicle_gen", function(_, _, value)
		local library = TW.Vehicles and TW.Vehicles.Library
		if not library then return end
		Uncache(library, function(recipe) return recipe.Class == "tank" end)
		if tonumber(value) == 2 then Foundry.Prebuild(library) end
	end, "TW_Foundry")
end

-- Bodies of a version 1 shape the dress leaves to the form: the turret's own mantlet and cheeks (the form has cheeks, the
-- kit draws the mantlet). Every other separate body (a cargo box, gun pods, a radar) is drawn as it is.
local V1_FORMED = { hull = true, turret = true, mantlet = true, cheeksR = true, cheeksL = true }

--- The dressed look of a version 1 design (TW.Dress.Wear), as a version 2 tank wears it: the outer form, paint, the kit on
--- the drawn shells, panels and camouflage. A remote weapon station or a radar turret keeps its own shell. Returns looks,
--- paints and the drawn bodies ({ skin, kit }), or nil and why (the caller draws the plain look).
function Foundry.DressV1(recipe, design, shape, bodies, yield)
	if not (TW.Dress and TW.Dress.Wear) and include then include("tw/sv_dress.lua") end
	local dress, chassis, style = TW.Dress, TW.Chassis, TW.Style
	if not (dress and dress.Wear) then return nil, "the dress is not loaded" end
	local hull, turret, extras = nil, nil, {}
	for _, body in ipairs(bodies) do
		if body.name == "hull" then hull = body elseif body.name == "turret" then turret = body
		elseif not V1_FORMED[body.name] then extras[#extras + 1] = body end
	end
	if not (hull and turret) then return nil, "no hull or turret body" end
	local gear = chassis.RunningGear({ z0 = 0, z1 = 200, lowW = shape.lowW or shape.W, W = math.huge, bigWheels = false }, 6)
	local pivot, t = style.GunPivot(shape), shape.T
	local looks, paints, collected = dress.Wear({ hull = hull, turret = turret, seed = recipe.Seed, tier = recipe.Tier,
		class = recipe.Class:lower(), trackOut = gear.trackX + gear.trackWidth / 2, wheelTop = chassis.GROUND + 2 * chassis.WHEEL_RADIUS,
		ringZ = t.zc, ringSize = 2 * t.rw, at = pivot, sign = 1, reach = (shape.barrel or 0) + 4, half = 3,
		paints = TW.Look.Paints(recipe.Livery, recipe.Tier), yield = yield, formTurret = not (design.remote or design.radar),
		extras = extras, base = design, skirtPlates = true, barrel = shape.barrel })
	return looks, paints, collected
end

-- The new builder (sv_builder.lua: a purpose and physics, no styles) behind one setting, off until it wins. Its files
-- load on first use, so with the setting off nothing of it runs.
local BUILDER = CreateConVar and CreateConVar("tw_builder", "0", FCVAR_ARCHIVE, "1 = tanks, IFVs, APCs and the Rival's hunters are designed by the new builder from their purpose. 0 = today's generator. Applies to the vehicles created next.", 0, 1)

local function Builder()
	if not (TW.Builder and TW.Builder.Dupe) and include then
		for _, name in ipairs({ "sv_builder_need", "sv_builder_pack", "sv_builder_shell", "sv_builder" }) do include("tw/" .. name .. ".lua") end
	end
	return TW.Builder
end

--- The new builder's dupe of a recipe, or nil when the setting is off or it leaves the class to the old generator.
local function FromBuilder(recipe)
	if not (BUILDER and BUILDER:GetBool()) then return nil end
	local builder = Builder()
	if not (builder and builder.Handles and builder.Handles(recipe)) then return nil end
	local started = SysTime()
	local ok, dupe, why = pcall(builder.Dupe, recipe)
	if ok and dupe then
		TW.Print(string.format("[TW] foundry: builder built %s seed %d tier %d (%d parts) in %.0f ms", recipe.Class, recipe.Seed, recipe.Tier,
			#dupe.Entities, (SysTime() - started) * 1000))
		return dupe
	end
	TW.Print(string.format("[TW] foundry: builder refused %s seed %d: %s; built by the old generator", recipe.Class, recipe.Seed, tostring(ok and why or dupe)))
end

--- The dupe of a recipe (entry.Generated), as the generator's show probe builds it, standing on its wheels when pasted
--- at the ground (HeadEnt.Z). Returns the dupe, or nil and why. With the setting at 2 a tank serves its prebuilt version 2
--- dupe (Foundry.Prebuild) and otherwise builds version 1: version 2 is never built here, since callers may run on the main
--- thread. A recipe's own Version (1 or 2) overrides the setting, so both versions of one recipe can stand side by side.
function Foundry.Dupe(recipe)
	local new = FromBuilder(recipe)
	if new then return new end
	local concept = TW.Concept
	-- designed from requirements: only inside a job (warm-up, veh_prep); a refusal falls back to version 1
	if Foundry.DESIGNED and recipe.Concept and concept and concept.Chassis and coroutine.running() then
		local ok, dupe = pcall(function()
			local built, why = concept.Chassis(recipe.Concept, recipe.Seed, nil, { yield = TW.Yield, tier = recipe.Tier })
			return built and concept.Dupe(built, recipe) or error(why or "no design", 0)
		end)
		if ok then
			TW.Print(string.format("[TW] foundry: built %s from requirements, seed %d", recipe.Concept, recipe.Seed))
			return dupe
		end
		TW.Print(string.format("[TW] foundry: %s seed %d from requirements refused: %s; built v1", recipe.Concept, recipe.Seed, tostring(dupe)))
	end
	local setting = TW.CV and TW.CV.VehicleGen
	local version = recipe.Version or (setting and setting:GetInt())
	if version == 2 and recipe.Class == "tank" and not recipe.Threat then -- version 2 picks no rounds against a threat yet
		local prebuilt = V2_BUILT[V2Key(recipe)]
		if prebuilt then
			TW.Print(string.format("[TW] foundry: built v2 %s seed %d tier %d (prebuilt)", recipe.Class, recipe.Seed, recipe.Tier))
			return prebuilt
		end
		V2_WANTED[V2Key(recipe)] = true
		TW.Print(string.format("[TW] foundry: v2 not built yet for %s seed %d; built v1", recipe.Class, recipe.Seed))
	end
	local style, layout, plates, slabs, chassis = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Chassis
	if not (style and layout and plates and slabs and chassis) then return nil, "the generator is not loaded" end
	local started = SysTime and SysTime() or 0
	local ok, dupe = pcall(function()
		-- inside a job (the warmup, the spawn queue's veh_prep): each step is a slice of its own; on the main thread no-ops
		local yieldValue = TW.Yield or function() end
		local design = Foundry.Design(recipe)
		yieldValue()
		local shape = style.Shape(design, recipe.Tier)
		if recipe.Threat and chassis.GUNS[design.class] then -- a hunter's rounds are chosen for one armour (sv_rival.lua)
			shape.gun = table.Copy(chassis.GUNS[design.class])
			shape.gun.threat = recipe.Threat
		end
		local bodies = plates.Mesh(shape)
		yieldValue()
		local parts = layout.Parts(design, shape)
		local spec = chassis.Spec(shape, design.wheels, recipe.Tier, parts, design.class, bodies)
		yieldValue()
		local armour = slabs.PropSpecs(slabs.Pack(slabs.Build(bodies)))
		yieldValue()
		local missile = recipe.Missile and chassis.MISSILES[recipe.Missile] -- a tank killer's launcher (sv_rival.lua)
		local built = chassis.Dupe(spec, armour, missile and { missile = missile, shape = shape })
		built.HeadEnt = { Index = 1, Z = -chassis.GROUND }
		if TW.Seats then TW.Seats.AddTroops(built, parts, design.troops) end -- real seats for its infantry
		return built
	end)
	if not ok then return nil, tostring(dupe) end
	TW.Print(string.format("[TW] foundry: built %s seed %d tier %d (%d parts) in %.0f ms", recipe.Class, recipe.Seed, recipe.Tier,
		#dupe.Entities, ((SysTime and SysTime() or 0) - started) * 1000))
	return dupe
end

if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_builder", function()
		local library = TW.Vehicles and TW.Vehicles.Library
		if not library then return end
		Uncache(library, function() return true end)
		local setting = TW.CV and TW.CV.VehicleGen
		if not BUILDER:GetBool() and setting and setting:GetInt() == 2 then Foundry.Prebuild(library) end
	end, "TW_FoundryBuilder")
end

-- A reload of the builder forgets what it built: the next spawn of each is built by this code.
local cache = TW.Vehicles and TW.Vehicles.Cache
for id in pairs(cache or {}) do
	if tostring(id):sub(1, 4) == "gen:" then cache[id] = nil end
end
