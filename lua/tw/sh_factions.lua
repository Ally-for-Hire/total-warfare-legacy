-- Faction data: a faction is a table, not code. It names what it fields (Roster: provider + entry + role), how it looks
-- and sounds, and its doctrine. Shipped factions use only our own soldier engine with Half-Life 2 looks (owner decision,
-- dev/docs/TOTAL_WARFARE.md); a player-built or file-loaded faction may name any provider's entries. The war engine reads
-- factions through TW.FactionData only.
--   { Id, Name, Look (infantry kind, sh_config TW.InfantryKinds), Color, Voice, Doctrine, Roster = { { Provider, Entry, Role } } }
-- Roles: line, assault, heavy, armor, support, scout, air, static (how a general understands an entry).
TW = TW or {}
local F = TW.FactionData or { List = {}, ById = {} }
TW.FactionData = F

F.ROLES = { line = true, assault = true, heavy = true, armor = true, support = true, scout = true, air = true, static = true }

--- Adds or replaces a faction. Returns the faction, or nil and why when it is malformed.
function F.Register(def)
	if type(def) ~= "table" or type(def.Id) ~= "string" or def.Id == "" then return nil, "a faction needs an Id" end
	if type(def.Name) ~= "string" or def.Name == "" then return nil, "faction " .. def.Id .. " needs a Name" end
	local roster = {}
	for i, row in ipairs(def.Roster or {}) do
		if type(row) ~= "table" or type(row.Provider) ~= "string" or type(row.Entry) ~= "string" then return nil, "faction " .. def.Id .. " roster row " .. i .. " needs Provider and Entry" end
		if row.Role ~= nil and not F.ROLES[row.Role] then return nil, "faction " .. def.Id .. " roster row " .. i .. " has an unknown Role" end
		roster[#roster + 1] = { Provider = row.Provider, Entry = row.Entry, Role = row.Role or "line" }
	end
	local faction = { Id = def.Id, Name = def.Name, Look = def.Look, Color = def.Color, Voice = def.Voice, Doctrine = def.Doctrine or "standard", Roster = roster }
	if F.ById[def.Id] then
		for i, old in ipairs(F.List) do if old.Id == def.Id then F.List[i] = faction end end
	else
		F.List[#F.List + 1] = faction
	end
	F.ById[def.Id] = faction
	return faction
end

function F.Get(id) return F.ById[id] end

--- The faction with this display name (a base is named after its faction), or nil.
function F.ByName(name)
	for _, faction in ipairs(F.List) do if faction.Name == name then return faction end end
end

--- The first shipped faction whose name no base in `bases` carries, or nil (a new base becomes that faction).
function F.Unused(bases)
	local taken = {}
	for _, base in ipairs(bases) do taken[base:GetFactionName()] = true end
	for _, faction in ipairs(F.List) do
		if faction.Color and not taken[faction.Name] then return faction end
	end
end

--- A faction's colour as the 0-1 vector a base stores.
function F.ColorVector(faction)
	local col = faction.Color
	return Vector(col.r / 255, col.g / 255, col.b / 255)
end

--- The roster rows a faction can field right now: the provider is installed and (when it lists a catalog) knows the entry.
function F.Available(faction)
	local out = {}
	for _, row in ipairs(faction.Roster) do
		local provider = TW.Providers and TW.Providers.Get(row.Provider)
		if provider and (provider.Available == nil or provider.Available()) and (provider.Has == nil or provider.Has(row.Entry)) then out[#out + 1] = row end
	end
	return out
end

local function Rgb(r, g, b) return Color and Color(r, g, b) or { r = r, g = g, b = b, a = 255 } end

-- Shipped factions: Half-Life 2 sides, fielded by our own infantry engine.
F.Register({ Id = "combine", Name = "Combine Overwatch", Look = "combine", Color = Rgb(60, 140, 255), Voice = "overwatch", Doctrine = "standard",
	Roster = { { Provider = "soldier", Entry = "combine", Role = "line" } } })
F.Register({ Id = "resistance", Name = "Resistance", Look = "rebels", Color = Rgb(255, 150, 40), Voice = "radio", Doctrine = "guerrilla",
	Roster = { { Provider = "soldier", Entry = "rebels", Role = "line" } } })
F.Register({ Id = "civil_protection", Name = "Civil Protection", Look = "police", Color = Rgb(120, 160, 190), Voice = "dispatch", Doctrine = "standard",
	Roster = { { Provider = "soldier", Entry = "police", Role = "line" } } })
