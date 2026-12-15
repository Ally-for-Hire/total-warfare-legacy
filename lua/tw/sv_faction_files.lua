-- Faction files: data/tw_bases/factions/<id>.json. A faction is shareable data (sh_factions.lua); this saves one and loads
-- every file at start. Files are untrusted input: size and roster length are capped, ids are reduced to [a-z0-9_], colours
-- are clamped, and a malformed file is refused with its reason and skipped. A file may replace a shipped faction of the same id.
TW = TW or {}
local F = TW.FactionData
F.DIR = "tw_bases/factions"
F.MAX_BYTES, F.MAX_ROSTER = 65536, 64

local function Safe(id) return (tostring(id or ""):lower():gsub("[^a-z0-9_]", "")) end
local function Byte(v) return math.Clamp(math.floor(tonumber(v) or 0), 0, 255) end

--- The path a faction's file has, or nil when its id has no usable characters.
function F.Path(id)
	local safe = Safe(id)
	if safe == "" then return nil end
	return F.DIR .. "/" .. safe .. ".json"
end

--- Writes a registered faction's file. Returns true, or false and why.
function F.Save(id)
	local faction, path = F.Get(id), F.Path(id)
	if not faction or not path then return false, "no such faction" end
	file.CreateDir("tw_bases")
	file.CreateDir(F.DIR)
	local col = faction.Color or { r = 255, g = 255, b = 255 }
	file.Write(path, util.TableToJSON({ Id = Safe(faction.Id), Name = faction.Name, Look = faction.Look, Voice = faction.Voice, Doctrine = faction.Doctrine, Troops = faction.Troops, Works = faction.Works, StartSupply = faction.StartSupply,
		Color = { r = col.r, g = col.g, b = col.b }, Roster = faction.Roster }))
	return true
end

--- Reads a file's text into a faction and registers it. Returns the faction, or nil and why.
function F.LoadText(text)
	if type(text) ~= "string" or #text > F.MAX_BYTES then return nil, "file too large or empty" end
	local data = util.JSONToTable(text)
	if type(data) ~= "table" then return nil, "not a faction file" end
	if type(data.Roster) == "table" and #data.Roster > F.MAX_ROSTER then return nil, "roster too long" end
	local col = type(data.Color) == "table" and data.Color or nil
	local name = type(data.Name) == "string" and data.Name:sub(1, 40) or nil
	-- a file saved from a shipped faction under a name it has since dropped (Aliases: "Resistance" for Rebels) takes its
	-- name now, and keeps the aliases so bases saved under the old name still find it
	local shipped = F.Get(Safe(data.Id))
	local aliases = shipped and shipped.Aliases
	for _, alias in ipairs(aliases or {}) do if alias == name then name = shipped.Name end end
	return F.Register({ Id = Safe(data.Id), Name = name, Aliases = aliases, Look = data.Look, Voice = data.Voice,
		Doctrine = data.Doctrine, Roster = data.Roster, Troops = data.Troops, Works = data.Works, StartSupply = data.StartSupply, Color = col and Color(Byte(col.r), Byte(col.g), Byte(col.b)) or nil })
end

--- Loads every faction file. Returns how many were loaded.
function F.LoadAll()
	local count = 0
	for _, name in ipairs((file.Find(F.DIR .. "/*.json", "DATA"))) do
		local faction, why = F.LoadText(file.Read(F.DIR .. "/" .. name, "DATA"))
		if faction then count = count + 1 else print("[TW] faction file " .. name .. " refused: " .. tostring(why)) end
	end
	return count
end

--- Makes a faction from plain words: `tw_faction_make <id> <name_with_underscores> <look> [doctrine] [r g b]`. The look is an infantry kind
--- (combine, rebels, police, zombies, antlions), so a faction is those soldiers or creatures with the chosen doctrine and colour. Vehicle rows
--- are added by editing the faction file (EXTENDING.md). The file is saved, and tw_factions <id> fields it.
local function MakeFromWords(ply, _, args)
	if IsValid(ply) and not TW.Allowed(ply, "edit") then return end
	if not args[3] then TW.Print("[TW] usage: tw_faction_make <id> <name_with_underscores> <look> [doctrine] [r g b]") return end
	local color = args[5] and Color(Byte(args[5]), Byte(args[6]), Byte(args[7])) or nil
	local faction, why = F.Make(args[1], (tostring(args[2] or ""):gsub("_", " ")), args[3], args[4], color)
	if not faction then TW.Print("[TW] faction not made: " .. tostring(why)) return end
	TW.Print("[TW] faction " .. faction.Id .. " made and saved: " .. faction.Name .. " (" .. faction.Look .. ", " .. faction.Doctrine .. ")")
end
-- A faction's definition to change and register again: its fields, and a roster list of its own.
local function Copy(faction)
	local def = {}
	for key, value in pairs(faction) do def[key] = value end
	def.Roster = {}
	return def
end

--- Adds the row (Provider, Entry) to Faction's roster, or removes it when it is there, and re-registers the faction.
--- Returns the new faction and "added" or "removed", or nil and why. The caller saves.
function F.ToggleRow(faction, provider, entry, role)
	local def = Copy(faction)
	local removed = false
	for _, row in ipairs(faction.Roster) do
		if row.Provider == provider and row.Entry == entry then removed = true else def.Roster[#def.Roster + 1] = row end
	end
	if not removed then
		if #def.Roster >= F.MAX_ROSTER then return nil, "its roster is full" end
		def.Roster[#def.Roster + 1] = { Provider = provider, Entry = entry, Role = role }
	end
	local made, why = F.Register(def)
	if not made then return nil, why end
	return made, removed and "removed" or "added"
end

concommand.Add("tw_faction_make", MakeFromWords, nil, "Make a faction: tw_faction_make <id> <name_with_underscores> <look> [doctrine] [r g b]")

--- Whether Faction's roster has the row (Provider, Entry).
function F.HasRow(faction, provider, entry)
	for _, row in ipairs(faction.Roster) do if row.Provider == provider and row.Entry == entry then return true end end
	return false
end

--- Faction with one field changed from words: name (underscores for spaces), look, doctrine, or color (r g b).
--- Returns the re-registered faction, or nil and why. The caller saves.
F.SETTABLE = { name = true, look = true, doctrine = true, color = true }

-- Whether Id is one of the infantry looks (sh_config TW.InfantryKinds); any id when the list is not loaded.
local function IsLook(id)
	if not TW.InfantryKinds then return true end
	for _, kind in ipairs(TW.InfantryKinds) do if kind.Id == id then return true end end
	return false
end

--- A new faction of Look's soldiers or creatures (one line row), saved. Refuses an id already in use, so a shipped or
--- shared faction is never overwritten by accident. Returns the faction, or nil and why.
function F.Make(id, name, look, doctrine, color)
	id, look, doctrine = Safe(id), tostring(look or ""), doctrine or "standard"
	if id == "" then return nil, "give an id (letters, digits, _)" end
	if F.Get(id) then return nil, "there is already a faction " .. id end
	if not IsLook(look) then return nil, "no infantry look " .. look end
	if not TW.Doctrine.Valid(doctrine) then return nil, "the doctrines are " .. table.concat(TW.Doctrine.List, ", ") .. ", " .. TW.Doctrine.ARSENAL end
	name = tostring(name or ""):sub(1, 40)
	local faction, why = F.Register({ Id = id, Name = name ~= "" and name or id, Look = look, Doctrine = doctrine, Color = color or Color(200, 200, 200),
		Roster = { { Provider = "soldier", Entry = look, Role = "line" } } })
	if faction then F.Save(id) end
	return faction, why
end

--- Faction with the row (Provider, Entry) added and saved: the provider must be registered and the row new.
--- Returns the faction, or nil and why.
function F.AddRow(faction, provider, entry, role)
	if TW.Providers and not TW.Providers.Get(provider) then return nil, "no provider " .. provider .. " (there are: " .. F.ProviderNames() .. ")" end
	if F.HasRow(faction, provider, entry) then return nil, faction.Name .. " already fields " .. entry end
	local made, result = F.ToggleRow(faction, provider, entry, role)
	if made then F.Save(made.Id) end
	return made, made and nil or result
end
function F.SetField(faction, field, words)
	if not F.SETTABLE[field] then return nil, "the fields are name, look, doctrine and color" end
	local def = Copy(faction)
	for i, row in ipairs(faction.Roster) do def.Roster[i] = row end
	local first = tostring(words[1] or "")
	if first == "" then return nil, "give a value" end
	if field == "name" then def.Name = first:gsub("_", " "):sub(1, 40)
	elseif field == "look" then
		if not IsLook(first) then return nil, "no infantry look " .. first end
		def.Look = first
	elseif field == "doctrine" then
		if not TW.Doctrine.Valid(first) then return nil, "the doctrines are " .. table.concat(TW.Doctrine.List, ", ") .. ", " .. TW.Doctrine.ARSENAL end
		def.Doctrine = first
	else def.Color = Color(Byte(words[1]), Byte(words[2]), Byte(words[3])) end
	return F.Register(def)
end

--- The registered provider names, for a message.
function F.ProviderNames()
	local names = {}
	for name in pairs(TW.Providers and TW.Providers.ByName or {}) do names[#names + 1] = name end
	table.sort(names)
	return table.concat(names, ", ")
end

--- Adds a roster row from plain words: `tw_faction_add <id> <provider> <entry> [role]`, e.g. a vehicle provider and one
--- of its packs, a spawn-menu NPC class, or a soldier kind. Re-registers and saves the faction; its other fields are kept.
local function AddFromWords(ply, _, args)
	if IsValid(ply) and not TW.Allowed(ply, "edit") then return end
	local faction, provider, entry = F.Get(Safe(args[1])), tostring(args[2] or ""), tostring(args[3] or "")
	if not faction or provider == "" or entry == "" then TW.Print("[TW] usage: tw_faction_add <id> <provider> <entry> [role]") return end
	local made, why = F.AddRow(faction, provider, entry, args[4])
	if not made then TW.Print("[TW] row not added: " .. tostring(why)) return end
	TW.Print(string.format("[TW] faction %s: added %s %s (%d rows)", made.Id, provider, entry, #made.Roster))
end
concommand.Add("tw_faction_add", AddFromWords, nil, "Dev: add a roster row to a faction: tw_faction_add <id> <provider> <entry> [role]")

concommand.Add("tw_faction_remove", function(ply, _, args)
	if IsValid(ply) and not TW.Allowed(ply, "edit") then return end
	local faction, provider, entry = F.Get(Safe(args[1])), tostring(args[2] or ""), tostring(args[3] or "")
	if not (faction and F.HasRow(faction, provider, entry)) then TW.Print("[TW] usage: tw_faction_remove <id> <provider> <entry> (a row tw_faction_show lists)") return end
	local made, result = F.ToggleRow(faction, provider, entry)
	if not made then TW.Print("[TW] row not removed: " .. tostring(result)) return end
	F.Save(made.Id)
	TW.Print(string.format("[TW] faction %s: removed %s %s (%d rows)", made.Id, provider, entry, #made.Roster))
end, nil, "Dev: take a roster row out of a faction: tw_faction_remove <id> <provider> <entry>")

concommand.Add("tw_faction_set", function(ply, _, args)
	if IsValid(ply) and not TW.Allowed(ply, "edit") then return end
	local faction = F.Get(Safe(args[1]))
	if not faction then TW.Print("[TW] usage: tw_faction_set <id> <name|look|doctrine|color> <value> (color: r g b)") return end
	local made, why = F.SetField(faction, tostring(args[2] or ""), { args[3], args[4], args[5] })
	if not made then TW.Print("[TW] not changed: " .. tostring(why)) return end
	F.Save(made.Id)
	TW.Print(string.format("[TW] faction %s: %s (%s, %s)", made.Id, made.Name, tostring(made.Look), tostring(made.Doctrine)))
end, nil, "Dev: change a faction: tw_faction_set <id> <name|look|doctrine|color> <value> (name with underscores; color r g b)")

concommand.Add("tw_faction_show", function(_, _, args)
	local faction = F.Get(Safe(args[1]))
	if not faction then TW.Print("[TW] usage: tw_faction_show <id> (tw_faction_list names them)") return end
	TW.Print(string.format("[TW] faction %s: %s (%s, %s), %d rows", faction.Id, faction.Name, tostring(faction.Look), tostring(faction.Doctrine), #faction.Roster))
	for _, row in ipairs(faction.Roster) do
		local provider = TW.Providers and TW.Providers.Get(row.Provider)
		local matches = provider and provider.Roster and provider.Roster({ row })
		local found = matches and (" -> " .. #matches .. " entr" .. (#matches == 1 and "y" or "ies")) or ""
		TW.Print(string.format("[TW]   %s %s (%s)%s", row.Provider, row.Entry, tostring(row.Role), found))
	end
end, nil, "Dev: show a faction's roster: tw_faction_show <id>")
concommand.Add("tw_faction_list", function()
	for _, faction in ipairs(F.List) do TW.Print(string.format("[TW] faction %s: %s (%s, %s)", faction.Id, faction.Name, tostring(faction.Look), tostring(faction.Doctrine))) end
end, nil, "Dev: list the registered factions.")

if file and file.Find then F.LoadAll() end
