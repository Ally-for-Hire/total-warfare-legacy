-- Reader for ACF's bundled public dupe packs (ACF-3 data_static/acf_public_dupes).
-- Each pack folder has an index: pack.json, { name, author, dupes = { { path, name, type, mobility, description,
-- measured = { cost, weight } } } }, or in older ACF a pack.txt of SQL INSERT statements (schema in schema.txt):
--   PackData(packid, packname, author, contact)
--   DupeData(path, name, cost, weight, type, mobility, packid, description)
-- TW parses the SQL in plain Lua, so the server never touches its sql database and the parser is unit-testable.

TW.Packs = TW.Packs or {}
local Packs = TW.Packs
-- The classes that are code chips (E2, Starfall): the one place they are named. The paster builds them last
-- (sv_paste.lua) and the chip stripper removes them (sv_chips.lua).
Packs.CHIPS = { gmod_wire_expression2 = true, starfall_processor = true }

Packs.Root = "data_static/acf_public_dupes"

local function SkipSpace(s, i)
	while true do
		local ch = s:sub(i, i)
		if ch == "" then return i end
		if ch:match("%s") then
			i = i + 1
		elseif s:sub(i, i + 1) == "--" then
			local nl = s:find("\n", i, true)
			if not nl then return #s + 1 end
			i = nl + 1
		else
			return i
		end
	end
end

-- Reads one SQL value starting at I: 'string' (with '' escapes), number, or NULL.
local function ReadValue(s, i)
	i = SkipSpace(s, i)
	local ch = s:sub(i, i)
	if ch == "'" then
		local parts, j = {}, i + 1
		while true do
			local quote = s:find("'", j, true)
			if not quote then return nil, #s + 1 end
			parts[#parts + 1] = s:sub(j, quote - 1)
			if s:sub(quote + 1, quote + 1) == "'" then
				parts[#parts + 1] = "'"
				j = quote + 2
			else
				return table.concat(parts), quote + 1
			end
		end
	end
	local tok, j = s:match("^([^,%)%s]+)()", i)
	if not tok then return nil, i end
	if tok:upper() == "NULL" then return nil, j end
	return tonumber(tok) or tok, j
end

--- Parses every INSERT in a pack.txt. Returns { [table] = { rowTable, ... } }.
function Packs.ParseSQL(s)
	local out = {}
	local pos = 1
	while true do
		local matchStart, matchEnd, tbl, cols = s:find("[Ii][Nn][Ss][Ee][Rr][Tt]%s+[Ii][Nn][Tt][Oo]%s+([%w_]+)%s*(%b())", pos)
		if not matchStart then break end
		local names = {}
		for col in cols:sub(2, -2):gmatch("[%w_]+") do names[#names + 1] = col:lower() end

		local i = SkipSpace(s, matchEnd + 1)
		local valuesKw = s:match("^[Vv][Aa][Ll][Uu][Ee][Ss]", i)
		if not valuesKw then pos = matchEnd + 1 else
			i = i + 6
			local rows = out[tbl] or {}
			out[tbl] = rows
			while true do
				i = SkipSpace(s, i)
				if s:sub(i, i) ~= "(" then break end
				i = i + 1
				local row, col = {}, 1
				while true do
					local val
					val, i = ReadValue(s, i)
					if names[col] then row[names[col]] = val end
					col = col + 1
					i = SkipSpace(s, i)
					local ch = s:sub(i, i)
					i = i + 1
					if ch ~= "," then break end -- ")" or malformed
				end
				rows[#rows + 1] = row
				i = SkipSpace(s, i)
				local ch = s:sub(i, i)
				if ch == "," then i = i + 1 else break end
			end
			pos = i
		end
	end
	return out
end

--- The pack row and the dupe rows of the pack in folder Dir, from pack.json or else pack.txt; nil when it has neither.
function Packs.Index(readFile, dir)
	local text = readFile(dir .. "/pack.json")
	local pack = text and util.JSONToTable(text)
	if istable(pack) and istable(pack.dupes) then
		local rows = {}
		for _, dupe in ipairs(pack.dupes) do
			local measured = istable(dupe) and istable(dupe.measured) and dupe.measured or {}
			if istable(dupe) then
				rows[#rows + 1] = { path = dupe.path, name = dupe.name, type = dupe.type, mobility = dupe.mobility,
					description = dupe.description, cost = measured.cost, weight = measured.weight }
			end
		end
		return { packname = pack.name, author = pack.author }, rows
	end
	text = readFile(dir .. "/pack.txt")
	if not text then return end
	local parsed = Packs.ParseSQL(text)
	return (parsed.PackData or {})[1] or {}, parsed.DupeData or {}
end

--- Lists bundled vehicles: { {ID, File, Pack, PackName, Author, Name, Type, RawType, Mobility, Cost, WeightT, Description}, ... }
function Packs.Scan(readFile, findDirs)
	local items = {}
	for _, dir in ipairs(findDirs(Packs.Root)) do
		local packRow, rows = Packs.Index(readFile, Packs.Root .. "/" .. dir)
		if packRow then
			for _, row in ipairs(rows) do
				if isstring(row.path) and not row.path:find("..", 1, true) then
					local weight = tonumber(row.weight) or 0
					-- Packs disagree on units: some list tonnes, others kilograms.
					if weight > 500 then weight = weight / 1000 end
					items[#items + 1] = {
						ID = "acf:" .. dir .. "/" .. row.path,
						File = Packs.Root .. "/" .. dir .. "/" .. row.path .. ".txt",
						Pack = dir, PackName = packRow.packname or dir, Author = packRow.author,
						Name = row.name or row.path, RawType = row.type, Type = TW.NormalizeType(row.type),
						Mobility = row.mobility, Cost = tonumber(row.cost), WeightT = weight,
						Description = row.description,
					}
				end
			end
		end
	end
	return items
end

--- Mobility read from the dupe's own parts, because pack metadata can be wrong (the Bandidi helicopter is listed as a
--- Tracked MBT): "Air" when it carries rotor/wing airfoils and no tracks or wheels, "Tracked" with track entities,
--- "Wheeled" with wheel models, nil when the parts do not say. Pure: only reads the decoded entity table.
function Packs.PartsMobility(entities)
	local air, tracks, wheels = 0, 0, 0
	for _, ent in pairs(entities or {}) do
		local class, model = ent.Class, ent.Model
		if class == "primitive_airfoil" then air = air + 1
		elseif isstring(class) and class:find("^sent_tanktracks") then tracks = tracks + 1
		elseif isstring(model) then
			model = model:lower()
			if model:find("wheel", 1, true) and not model:find("flywheel", 1, true) then wheels = wheels + 1 end -- not gearbox flywheels
		end
	end
	if tracks > 0 then return "Tracked" end
	if air > 0 and wheels < 2 then return "Air" end
	if wheels >= 2 then return "Wheeled" end
	return nil
end

--- True when a dupe has no engine: nothing can move it, whatever wheels it carries (a gun carriage), so it is an
--- emplacement. A boat or a vehicle has one.
function Packs.PartsStatic(entities)
	for _, ent in pairs(entities or {}) do
		local class = type(ent) == "table" and ent.Class
		if isstring(class) and class:find("engine", 1, true) then return false end
	end
	return true
end

-- The vehicle library file (data/tw_bases/vehicles.json, sv_vehicles.lua V.Load) is untrusted like every save: a hand
-- edit, another tool or a crash mid-write. Every entry is used by code that expects a table of plain fields, and its
-- File and Root say what TW reads. Packs.CleanLibrary keeps an entry only when it is a table under a string id whose
-- file is a .txt inside ACF's packs (Root GAME, data_static/) or one of Roots in the data folder (no "..", drive or
-- absolute path), and keeps of it only strings, finite numbers and booleans, plus one level of tables of those (the
-- profile). Pure (tested).
local LIB_MAX, LIB_ID_MAX, LIB_FIELDS, LIB_KEY_MAX, LIB_STR_MAX, LIB_PATH_MAX = 2000, 200, 64, 32, 2048, 260
local BAD_PATH = "[:" .. string.char(92) .. "]"
local function Plain(v)
	local kind = type(v)
	if kind == "number" then return v == v and v > -math.huge and v < math.huge end
	return kind == "boolean" or (kind == "string" and #v <= LIB_STR_MAX)
end
local function Fields(src, deep)
	local out, n = {}, 0
	for k, v in pairs(src) do
		if n >= LIB_FIELDS then break end
		if type(k) == "string" and #k <= LIB_KEY_MAX then
			if Plain(v) then out[k], n = v, n + 1
			elseif deep and type(v) == "table" then out[k], n = Fields(v, false), n + 1 end
		end
	end
	return out
end
local function LibFile(path, root, roots)
	if type(path) ~= "string" or #path > LIB_PATH_MAX or path:find("..", 1, true) or path:find(BAD_PATH) or path:sub(1, 1) == "/"
		or path:sub(-4):lower() ~= ".txt" then return false end
	if root == "GAME" then return path:sub(1, 12) == "data_static/" end
	if root ~= "DATA" then return false end
	for _, allowedRoot in ipairs(roots) do if path:sub(1, #allowedRoot + 1) == allowedRoot .. "/" then return true end end
	return false
end
function Packs.CleanLibrary(tbl, roots)
	local out, n = {}, 0
	if type(tbl) ~= "table" then return out end
	for id, entry in pairs(tbl) do
		if n >= LIB_MAX then break end
		if type(id) == "string" and #id > 0 and #id <= LIB_ID_MAX and type(entry) == "table" and LibFile(entry.File, entry.Root, roots) then
			local clean = Fields(entry, true)
			clean.ID, clean.File, clean.Root = id, entry.File, entry.Root
			out[id], n = clean, n + 1
		end
	end
	return out
end
