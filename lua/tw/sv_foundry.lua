-- The foundry (TOTAL_WARFARE.md strokes D and F): every faction with a style fields vehicles the procedural generator
-- (VEHICLE_GEN.md: sv_style ... sv_chassis) designs in that style, not public dupes. A style names the design schools it
-- blends, the bias it gives them (Style.DOCTRINES: protection, mobility, firepower), the research tier its vehicles are
-- built at, its classes and its livery. Each class becomes one vehicle-library entry (ID "gen:<faction>/<class>",
-- Pack "works_<faction>") carrying a recipe (entry.Generated: class, seed, tier, livery, schools, doctrine) instead of
-- a file: V.Decode builds the dupe from it the first time it is needed (Foundry.Dupe), so nothing is written to disk and
-- the designs are the same every map (seeds from the faction id). The faction's roster gains an acf row naming its pack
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

--- A seed from a faction id and a class index: the same design every map.
function Foundry.Seed(id, index)
	local hash = 0
	for i = 1, #id do hash = (hash * 31 + id:byte(i)) % 100000 end
	return hash + index * 7919
end

--- The library entries for a faction's style: { [id] = entry }.
function Foundry.Entries(faction, style)
	local out = {}
	for index, class in ipairs(style.Classes or {}) do
		local id = "gen:" .. faction.Id .. "/" .. class
		out[id] = { ID = id, Name = string.format("%s %s", faction.Name, Foundry.LABELS[class] or class), Pack = "works_" .. faction.Id,
			PackName = faction.Name .. " works", Author = "TW foundry", Type = Foundry.TYPES[class] or "MBT", Mobility = "Tracked", Enabled = true, Role = "auto",
			Generated = { Class = class, Seed = Foundry.Seed(faction.Id, index), Tier = style.Tier or 2, Livery = style.Livery or "woodland",
				Schools = style.Schools, Bias = style.Bias, Form = style.Form } }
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
	local count = 0
	for _, faction in ipairs(factions.List) do
		local style = Foundry.StyleOf(faction)
		if style then
			for id, entry in pairs(Foundry.Entries(faction, style)) do library[id], count = entry, count + 1 end
			Foundry.Arm(faction)
		end
	end
	print(string.format("[TW] foundry: %d generated vehicles in the library", count))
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
	return design, recipe.Seed
end

--- The dupe of a recipe (entry.Generated), as the generator's show probe builds it, standing on its wheels when pasted
--- at the ground (HeadEnt.Z). Returns the dupe, or nil and why.
function Foundry.Dupe(recipe)
	local style, layout, plates, slabs, chassis, look, kit, marks = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Chassis, TW.Look, TW.Kit, TW.Marks
	if not (style and layout and plates and slabs and chassis and look and kit) then return nil, "the generator is not loaded" end
	local started = SysTime and SysTime() or 0
	local ok, dupe = pcall(function()
		local design = Foundry.Design(recipe)
		local shape = style.Shape(design, recipe.Tier)
		local bodies = plates.Mesh(shape)
		look.PaintPlates(bodies, shape, recipe.Tier, recipe.Seed)
		local built = chassis.Dupe(chassis.Spec(shape, design.wheels, recipe.Tier, layout.Parts(design, shape), design.class, bodies),
			slabs.PropSpecs(slabs.Pack(slabs.Build(bodies))), look.Parts(bodies, (kit.Bodies(design, shape, recipe.Tier, bodies))),
			look.Paints(recipe.Livery, recipe.Tier), marks and marks.Find(shape, recipe.Tier, bodies, recipe.Livery, recipe.Seed))
		built.HeadEnt = { Index = 1, Z = -chassis.GROUND }
		return built
	end)
	if not ok then return nil, tostring(dupe) end
	print(string.format("[TW] foundry: built %s seed %d tier %d (%d parts) in %.0f ms", recipe.Class, recipe.Seed, recipe.Tier,
		table.Count(dupe.Entities), ((SysTime and SysTime() or 0) - started) * 1000))
	return dupe
end
