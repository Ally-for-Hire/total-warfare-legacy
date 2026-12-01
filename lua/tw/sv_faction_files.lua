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
	file.Write(path, util.TableToJSON({ Id = Safe(faction.Id), Name = faction.Name, Look = faction.Look, Voice = faction.Voice, Doctrine = faction.Doctrine, Troops = faction.Troops,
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
	return F.Register({ Id = Safe(data.Id), Name = type(data.Name) == "string" and data.Name:sub(1, 40) or nil, Look = data.Look, Voice = data.Voice,
		Doctrine = data.Doctrine, Roster = data.Roster, Troops = data.Troops, Color = col and Color(Byte(col.r), Byte(col.g), Byte(col.b)) or nil })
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
	local id, name, look = Safe(args[1]), tostring(args[2] or ""):gsub("_", " "), args[3]
	if id == "" or not look then print("[TW] usage: tw_faction_make <id> <name_with_underscores> <look> [doctrine] [r g b]") return end
	local roster = { { Provider = "soldier", Entry = look, Role = "line" } }
	local color = args[5] and Color(Byte(args[5]), Byte(args[6]), Byte(args[7])) or Color(200, 200, 200)
	local faction, why = F.Register({ Id = id, Name = name ~= "" and name:sub(1, 40) or id, Look = look, Doctrine = args[4] or "standard", Color = color, Roster = roster })
	if not faction then print("[TW] faction not made: " .. tostring(why)) return end
	F.Save(id)
	print("[TW] faction " .. id .. " made and saved: " .. faction.Name .. " (" .. look .. ", " .. faction.Doctrine .. ")")
end
--- Adds the row (Provider, Entry) to Faction's roster, or removes it when it is there, and re-registers the faction.
--- Returns the new faction and "added" or "removed", or nil and why. The caller saves.
function F.ToggleRow(faction, provider, entry, role)
	local def = {}
	for key, value in pairs(faction) do def[key] = value end
	def.Roster = {}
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

--- Adds a roster row from plain words: `tw_faction_add <id> <provider> <entry> [role]`, e.g. a vehicle
--- provider and one of its packs (the provider's Roster op). Re-registers and saves the faction; its other fields are kept.
local function AddFromWords(ply, _, args)
	if IsValid(ply) and not TW.Allowed(ply, "edit") then return end
	local faction = F.Get(Safe(args[1]))
	if not (faction and args[2] and args[3]) then print("[TW] usage: tw_faction_add <id> <provider> <entry> [role]") return end
	if #faction.Roster >= F.MAX_ROSTER then print("[TW] faction " .. faction.Id .. " roster is full") return end
	local def = {}
	for key, value in pairs(faction) do def[key] = value end
	def.Roster = {}
	for i, row in ipairs(faction.Roster) do def.Roster[i] = row end
	def.Roster[#def.Roster + 1] = { Provider = tostring(args[2]), Entry = tostring(args[3]), Role = args[4] }
	local made, why = F.Register(def)
	if not made then print("[TW] row not added: " .. tostring(why)) return end
	F.Save(made.Id)
	print(string.format("[TW] faction %s: added %s %s (%d rows)", made.Id, args[2], args[3], #made.Roster))
end
concommand.Add("tw_faction_add", AddFromWords, nil, "Add a roster row to a faction: tw_faction_add <id> <provider> <entry> [role]")
concommand.Add("tw_faction_list", function()
	for _, faction in ipairs(F.List) do print(string.format("[TW] faction %s: %s (%s, %s)", faction.Id, faction.Name, tostring(faction.Look), tostring(faction.Doctrine))) end
end, nil, "List the registered factions.")

if file and file.Find then F.LoadAll() end
