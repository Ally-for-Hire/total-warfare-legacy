-- Faction data: a faction is a table, not code. It names what it fields (Roster: provider + entry + role), how it looks
-- and sounds, and its doctrine. Shipped factions use only our own soldier engine with Half-Life 2 looks (owner decision,
-- dev/docs/TOTAL_WARFARE.md); a player-built or file-loaded faction may name any provider's entries. The war engine reads
-- factions through TW.FactionData only.
--   { Id, Name, Look (infantry kind, sh_config TW.InfantryKinds), Color, Voice, Doctrine, Roster = { { Provider, Entry, Role } },
--     Troops (optional: the faction's own infantry, a base kind with fields replaced; sv_infantry.lua Inf.DeriveKind),
--     Requires (optional: a provider name; while it is not installed no new base takes the faction),
--     Works (optional: the style its generated vehicles are built in, sv_foundry.lua; false: none),
--     StartSupply (optional: supply a new base of it starts with; else its doctrine's, sh_doctrine.lua D.StartOf),
--     Aliases (optional: names it was known by, so bases saved under them keep it) }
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
	local faction = { Id = def.Id, Name = def.Name, Look = def.Look, Color = def.Color, Voice = def.Voice, Doctrine = def.Doctrine or "standard", Roster = roster, Optional = def.Optional, Requires = def.Requires,
		Aliases = type(def.Aliases) == "table" and def.Aliases or nil, Troops = type(def.Troops) == "table" and def.Troops or nil, Works = (type(def.Works) == "table" or def.Works == false) and def.Works or nil }
	if tonumber(def.StartSupply) then faction.StartSupply = math.Clamp(math.floor(tonumber(def.StartSupply)), 0, 500) end -- sh_doctrine.lua D.StartOf
	if type(def.Build) == "string" and #def.Build <= 16 then faction.Build = def.Build end -- its building style (sv_kits.lua), else its Look
	if def.Vehicles == false then faction.Vehicles = false end -- fields no vehicles at all (sv_commander.lua Roster)
	if F.ById[def.Id] then
		for i, old in ipairs(F.List) do if old.Id == def.Id then F.List[i] = faction end end
	else
		F.List[#F.List + 1] = faction
	end
	F.ById[def.Id] = faction
	return faction
end

function F.Get(id) return F.ById[id] end

--- The faction with this display name (a base is named after its faction; a second base of one faction carries a number,
--- "Combine 2"), or one it was known by (Aliases), or nil.
function F.ByName(name)
	if type(name) ~= "string" then return nil end
	local plain = name:gsub(" %d+$", "")
	for _, faction in ipairs(F.List) do
		if faction.Name == name or faction.Name == plain then return faction end
		for _, alias in ipairs(faction.Aliases or {}) do if alias == name or alias == plain then return faction end end
	end
end

--- A base's faction, or nil.
function F.OfBase(base)
	return base and base.GetFactionName and F.ByName(base:GetFactionName()) or nil
end

--- The colour a base's soldiers are tinted: none for a faction in its own uniforms (a Look), else the base's colour.
function F.Tint(base)
	local faction = F.OfBase(base)
	if faction and faction.Look then return nil end
	return base.GetColorObj and base:GetColorObj() or nil
end

-- tw_factions: the ids new bases take, in order, comma separated ("zombies,antlions"). Empty = the shipped order.
local Order = TW.CV and TW.CV.Factions -- the setting is in sh_config.lua; nil where it is not loaded

--- True when the faction can be fielded: the provider it requires (if any) is installed.
function F.Ready(faction)
	if not faction.Requires then return true end
	local providers = TW.Providers
	return providers ~= nil and providers.Available(faction.Requires)
end

--- The first ready faction (from tw_factions, then the shipped order) whose name no base in `bases` carries, or nil.
--- F.Next gives a faction for a new base even when every one is taken (a second base of it is numbered).
function F.Unused(bases)
	local taken = {}
	for _, base in ipairs(bases) do taken[base:GetFactionName()] = true end
	local chosen = Order and Order:GetString() or ""
	for id in chosen:gmatch("[^,%s]+") do
		local faction = F.ById[id]
		if faction and faction.Color and not taken[faction.Name] and F.Ready(faction) then return faction end
	end
	for _, faction in ipairs(F.List) do
		if faction.Color and not taken[faction.Name] and not faction.Optional and F.Ready(faction) then return faction end
	end
end

--- A faction for a new base: an unused one, else the shipped order again (the Index-th ready, non-optional faction) and the
--- name the base takes ("Combine 2"). Returns faction, name; nil when no faction is ready.
function F.Next(bases)
	local free = F.Unused(bases)
	if free then return free, free.Name end
	local ready = {}
	for _, faction in ipairs(F.List) do if faction.Color and not faction.Optional and F.Ready(faction) then ready[#ready + 1] = faction end end
	if #ready == 0 then return nil end
	local taken = {}
	for _, base in ipairs(bases) do taken[base:GetFactionName()] = true end
	local faction = ready[#bases % #ready + 1]
	for n = 2, 99 do
		local name = faction.Name .. " " .. n
		if not taken[name] then return faction, name end
	end
end

--- The faction a player chose (by Id) for a new base, and the base's name: its own name, numbered when a base already
--- carries it. Nil for an unknown faction or one whose provider is missing.
function F.Pick(bases, id)
	local faction = type(id) == "string" and F.ById[id]
	if not (faction and F.Ready(faction)) then return nil end
	local taken = {}
	for _, base in ipairs(bases) do taken[base:GetFactionName()] = true end
	if not taken[faction.Name] then return faction, faction.Name end
	for n = 2, 99 do
		local name = faction.Name .. " " .. n
		if not taken[name] then return faction, name end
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
F.Register({ Id = "combine", Name = "Combine", Aliases = { "Combine Overwatch" }, Look = "combine", Color = Rgb(60, 140, 255), Voice = "overwatch", Doctrine = "standard",
	Roster = { { Provider = "soldier", Entry = "combine", Role = "line" } } })
F.Register({ Id = "resistance", Name = "Rebels", Aliases = { "Resistance" }, Look = "rebels", Color = Rgb(255, 150, 40), Voice = "radio", Doctrine = "guerrilla",
	Roster = { { Provider = "soldier", Entry = "rebels", Role = "line" } } })
F.Register({ Id = "civil_protection", Name = "Civil Protection", Look = "police", Color = Rgb(120, 160, 190), Voice = "dispatch", Doctrine = "fortress",
	Roster = { { Provider = "soldier", Entry = "police", Role = "line" } } })

-- Creatures, fielded by our own soldier engine as archetypes (sh_arch.lua), with no vehicles. Optional: a new base takes them only when
-- tw_factions names them.
F.Register({ Id = "zombies", Name = "Zombie Horde", Color = Rgb(120, 150, 70), Voice = "horde", Doctrine = "swarm", Optional = true, Vehicles = false,
	Look = "zombies", Roster = { { Provider = "soldier", Entry = "zombies", Role = "line" } } })
F.Register({ Id = "antlions", Name = "Antlion Hive", Color = Rgb(200, 170, 60), Voice = "hive", Doctrine = "swarm", Optional = true, Vehicles = false,
	Look = "antlions", Roster = { { Provider = "soldier", Entry = "antlions", Role = "line" } } })
