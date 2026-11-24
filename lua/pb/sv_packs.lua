-- Reader for ACF's bundled public dupe packs (ACF-3 data_static/acf_public_dupes).
-- Each pack folder has a pack.txt of SQL INSERT statements (schema in schema.txt):
--   PackData(packid, packname, author, contact)
--   DupeData(path, name, cost, weight, type, mobility, packid, description)
-- ACF's own browser runs these through sql.Query on the client. PB parses them in plain Lua
-- instead, so the server never touches its sql database and the parser is unit-testable.

PB.Packs = PB.Packs or {}
local Packs = PB.Packs
-- The classes that are code chips (E2, Starfall): the one place they are named. The paster builds them last
-- (sv_paste.lua) and the chip stripper removes them (sv_chips.lua).
Packs.CHIPS = { gmod_wire_expression2 = true, starfall_processor = true }

Packs.Root = "data_static/acf_public_dupes"

local function SkipSpace(s, i)
	while true do
		local c = s:sub(i, i)
		if c == "" then return i end
		if c:match("%s") then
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
	local c = s:sub(i, i)
	if c == "'" then
		local parts, j = {}, i + 1
		while true do
			local q = s:find("'", j, true)
			if not q then return nil, #s + 1 end
			parts[#parts + 1] = s:sub(j, q - 1)
			if s:sub(q + 1, q + 1) == "'" then
				parts[#parts + 1] = "'"
				j = q + 2
			else
				return table.concat(parts), q + 1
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
		local a, b, tbl, cols = s:find("[Ii][Nn][Ss][Ee][Rr][Tt]%s+[Ii][Nn][Tt][Oo]%s+([%w_]+)%s*(%b())", pos)
		if not a then break end
		local names = {}
		for col in cols:sub(2, -2):gmatch("[%w_]+") do names[#names + 1] = col:lower() end

		local i = SkipSpace(s, b + 1)
		local v = s:match("^[Vv][Aa][Ll][Uu][Ee][Ss]", i)
		if not v then pos = b + 1 else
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
					local c = s:sub(i, i)
					i = i + 1
					if c ~= "," then break end -- ")" or malformed
				end
				rows[#rows + 1] = row
				i = SkipSpace(s, i)
				local c = s:sub(i, i)
				if c == "," then i = i + 1 else break end
			end
			pos = i
		end
	end
	return out
end

--- Lists bundled vehicles: { {ID, File, Pack, PackName, Author, Name, Type, RawType, Mobility, Cost, WeightT, Description}, ... }
function Packs.Scan(readFile, findDirs)
	local items = {}
	for _, dir in ipairs(findDirs(Packs.Root)) do
		local text = readFile(Packs.Root .. "/" .. dir .. "/pack.txt")
		if text then
			local parsed = Packs.ParseSQL(text)
			local packRow = (parsed.PackData or {})[1] or {}
			for _, r in ipairs(parsed.DupeData or {}) do
				if isstring(r.path) and not r.path:find("..", 1, true) then
					local weight = tonumber(r.weight) or 0
					-- Packs disagree on units: some list tonnes, others kilograms.
					if weight > 500 then weight = weight / 1000 end
					items[#items + 1] = {
						ID = "acf:" .. dir .. "/" .. r.path,
						File = Packs.Root .. "/" .. dir .. "/" .. r.path .. ".txt",
						Pack = dir, PackName = packRow.packname or dir, Author = packRow.author,
						Name = r.name or r.path, RawType = r.type, Type = PB.NormalizeType(r.type),
						Mobility = r.mobility, Cost = tonumber(r.cost), WeightT = weight,
						Description = r.description,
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
		local c, m = ent.Class, ent.Model
		if c == "primitive_airfoil" then air = air + 1
		elseif isstring(c) and c:find("^sent_tanktracks") then tracks = tracks + 1
		elseif isstring(m) then
			m = m:lower()
			if m:find("wheel", 1, true) and not m:find("flywheel", 1, true) then wheels = wheels + 1 end -- not gearbox flywheels
		end
	end
	if tracks > 0 then return "Tracked" end
	if air > 0 and wheels < 2 then return "Air" end
	if wheels >= 2 then return "Wheeled" end
	return nil
end

-- The vehicle library file (data/pb_bases/vehicles.json, sv_vehicles.lua V.Load) is untrusted like every save: a hand
-- edit, another tool or a crash mid-write. Every entry is used by code that expects a table of plain fields, and its
-- File and Root say what PB reads. Packs.CleanLibrary keeps an entry only when it is a table under a string id whose
-- file is a .txt inside ACF's packs (Root GAME, data_static/) or one of Roots in the data folder (no "..", drive or
-- absolute path), and keeps of it only strings, finite numbers and booleans, plus one level of tables of those (the
-- profile). Pure (tested).
local LIB_MAX, LIB_ID_MAX, LIB_FIELDS, LIB_KEY_MAX, LIB_STR_MAX, LIB_PATH_MAX = 2000, 200, 64, 32, 2048, 260
local BAD_PATH = "[:" .. string.char(92) .. "]"
local function Plain(v)
	local t = type(v)
	if t == "number" then return v == v and v > -math.huge and v < math.huge end
	return t == "boolean" or (t == "string" and #v <= LIB_STR_MAX)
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
	for _, r in ipairs(roots) do if path:sub(1, #r + 1) == r .. "/" then return true end end
	return false
end
function Packs.CleanLibrary(tbl, roots)
	local out, n = {}, 0
	if type(tbl) ~= "table" then return out end
	for id, e in pairs(tbl) do
		if n >= LIB_MAX then break end
		if type(id) == "string" and #id > 0 and #id <= LIB_ID_MAX and type(e) == "table" and LibFile(e.File, e.Root, roots) then
			local c = Fields(e, true)
			c.ID, c.File, c.Root = id, e.File, e.Root
			out[id], n = c, n + 1
		end
	end
	return out
end
