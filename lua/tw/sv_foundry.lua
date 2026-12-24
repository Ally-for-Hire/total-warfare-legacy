-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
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
					Livery = style.Livery or "woodland", Schools = style.Schools, Bias = style.Bias, Form = style.Form } }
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
	for _, maker in ipairs(Foundry.Makers) do if maker.Prepare then maker.Prepare(library) end end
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

--- Drops the vehicle library's cached build of every generated entry Wanted accepts (all without it): the library decodes a
--- generated vehicle once and keeps it, so without this the next spawn would field the build made before.
function Foundry.Forget(library, wanted)
	local cache = TW.Vehicles and TW.Vehicles.Cache
	if not cache then return end
	for id, entry in pairs(library) do
		if istable(entry) and entry.Generated and (not wanted or wanted(entry.Generated)) then cache[id] = nil end
	end
end

--- What can build a recipe, asked in Order until one does. A maker is { Name, Order, Handles(recipe) -> bool (nil: every
--- recipe), Make(recipe) -> dupe | nil, why, Prepare(library) (optional: called when the library is published) }. A maker
--- registered again under its name replaces the old one, so a file that adds one can be reloaded.
Foundry.Makers = Foundry.Makers or {}
function Foundry.Maker(maker)
	local makers = Foundry.Makers
	for i = #makers, 1, -1 do if makers[i].Name == maker.Name then table.remove(makers, i) end end
	makers[#makers + 1] = maker
	table.sort(makers, function(a, b) return a.Order < b.Order end)
end

--- The dupe of a recipe (entry.Generated), standing on its wheels when pasted at the ground (HeadEnt.Z), from the first
--- maker that builds it; or nil and why the last one refused.
function Foundry.Dupe(recipe)
	local refused = "nothing builds " .. tostring(recipe.Class)
	for _, maker in ipairs(Foundry.Makers) do
		if not maker.Handles or maker.Handles(recipe) then
			local started = SysTime and SysTime() or 0
			local ok, dupe, why = pcall(maker.Make, recipe)
			if ok and dupe then
				TW.Print(string.format("[TW] foundry: %s built %s seed %d tier %d (%d parts) in %.0f ms", maker.Name, recipe.Class, recipe.Seed, recipe.Tier,
					#dupe.Entities, ((SysTime and SysTime() or 0) - started) * 1000))
				return dupe
			end
			refused = tostring(ok and why or dupe)
			TW.Print(string.format("[TW] foundry: %s refused %s seed %d: %s", maker.Name, recipe.Class, recipe.Seed, refused))
		end
	end
	return nil, refused
end

-- The styled generator: a design in the faction's schools. It builds every class, so it is asked last.
local function Styled(recipe)
	local style, layout, plates, slabs, chassis = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Chassis
	if not (style and layout and plates and slabs and chassis) then return nil, "the generator is not loaded" end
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
end
Foundry.Maker({ Name = "styled", Order = 100, Make = Styled })

-- A reload of a maker forgets what it built: the next spawn of each is built by this code.
local cache = TW.Vehicles and TW.Vehicles.Cache
for id in pairs(cache or {}) do
	if tostring(id):sub(1, 4) == "gen:" then cache[id] = nil end
end
