-- Reader for ACF's bundled public dupe packs (ACF-3 data_static/acf_public_dupes).
-- Each pack folder has a pack.txt of SQL INSERT statements (schema in schema.txt):
--   PackData(packid, packname, author, contact)
--   DupeData(path, name, cost, weight, type, mobility, packid, description)
-- ACF's own browser runs these through sql.Query on the client. PB parses them in plain Lua
-- instead, so the server never touches its sql database and the parser is unit-testable.

PB.Packs = PB.Packs or {}
local Packs = PB.Packs

Packs.Root = "data_static/acf_public_dupes"

local function SkipSpace(S, I)
	while true do
		local C = S:sub(I, I)
		if C == "" then return I end
		if C:match("%s") then
			I = I + 1
		elseif S:sub(I, I + 1) == "--" then
			local NL = S:find("\n", I, true)
			if not NL then return #S + 1 end
			I = NL + 1
		else
			return I
		end
	end
end

-- Reads one SQL value starting at I: 'string' (with '' escapes), number, or NULL.
local function ReadValue(S, I)
	I = SkipSpace(S, I)
	local C = S:sub(I, I)
	if C == "'" then
		local Parts, J = {}, I + 1
		while true do
			local Q = S:find("'", J, true)
			if not Q then return nil, #S + 1 end
			Parts[#Parts + 1] = S:sub(J, Q - 1)
			if S:sub(Q + 1, Q + 1) == "'" then
				Parts[#Parts + 1] = "'"
				J = Q + 2
			else
				return table.concat(Parts), Q + 1
			end
		end
	end
	local Tok, J = S:match("^([^,%)%s]+)()", I)
	if not Tok then return nil, I end
	if Tok:upper() == "NULL" then return nil, J end
	return tonumber(Tok) or Tok, J
end

--- Parses every INSERT in a pack.txt. Returns { [table] = { rowTable, ... } }.
function Packs.ParseSQL(S)
	local Out = {}
	local Pos = 1
	while true do
		local A, B, Tbl, Cols = S:find("[Ii][Nn][Ss][Ee][Rr][Tt]%s+[Ii][Nn][Tt][Oo]%s+([%w_]+)%s*(%b())", Pos)
		if not A then break end
		local Names = {}
		for Col in Cols:sub(2, -2):gmatch("[%w_]+") do Names[#Names + 1] = Col:lower() end

		local I = SkipSpace(S, B + 1)
		local V = S:match("^[Vv][Aa][Ll][Uu][Ee][Ss]", I)
		if not V then Pos = B + 1 else
			I = I + 6
			local Rows = Out[Tbl] or {}
			Out[Tbl] = Rows
			while true do
				I = SkipSpace(S, I)
				if S:sub(I, I) ~= "(" then break end
				I = I + 1
				local Row, Col = {}, 1
				while true do
					local Val
					Val, I = ReadValue(S, I)
					if Names[Col] then Row[Names[Col]] = Val end
					Col = Col + 1
					I = SkipSpace(S, I)
					local C = S:sub(I, I)
					I = I + 1
					if C ~= "," then break end -- ")" or malformed
				end
				Rows[#Rows + 1] = Row
				I = SkipSpace(S, I)
				local C = S:sub(I, I)
				if C == "," then I = I + 1 else break end
			end
			Pos = I
		end
	end
	return Out
end

--- Lists bundled vehicles: { {ID, File, Pack, PackName, Author, Name, Type, RawType, Mobility, Cost, WeightT, Description}, ... }
function Packs.Scan(ReadFile, FindDirs)
	local List = {}
	for _, Dir in ipairs(FindDirs(Packs.Root)) do
		local Text = ReadFile(Packs.Root .. "/" .. Dir .. "/pack.txt")
		if Text then
			local Parsed = Packs.ParseSQL(Text)
			local PackRow = (Parsed.PackData or {})[1] or {}
			for _, R in ipairs(Parsed.DupeData or {}) do
				if isstring(R.path) and not R.path:find("..", 1, true) then
					local Weight = tonumber(R.weight) or 0
					-- Packs disagree on units: some list tonnes, others kilograms.
					if Weight > 500 then Weight = Weight / 1000 end
					List[#List + 1] = {
						ID = "acf:" .. Dir .. "/" .. R.path,
						File = Packs.Root .. "/" .. Dir .. "/" .. R.path .. ".txt",
						Pack = Dir, PackName = PackRow.packname or Dir, Author = PackRow.author,
						Name = R.name or R.path, RawType = R.type, Type = PB.NormalizeType(R.type),
						Mobility = R.mobility, Cost = tonumber(R.cost), WeightT = Weight,
						Description = R.description,
					}
				end
			end
		end
	end
	return List
end

--- Mobility read from the dupe's own parts, because pack metadata can be wrong (the Bandidi helicopter is listed as a
--- Tracked MBT): "Air" when it carries rotor/wing airfoils and no tracks or wheels, "Tracked" with track entities,
--- "Wheeled" with wheel models, nil when the parts do not say. Pure: only reads the decoded entity table.
function Packs.PartsMobility(Entities)
	local Air, Tracks, Wheels = 0, 0, 0
	for _, Ent in pairs(Entities or {}) do
		local C, M = Ent.Class, Ent.Model
		if C == "primitive_airfoil" then Air = Air + 1
		elseif isstring(C) and C:find("^sent_tanktracks") then Tracks = Tracks + 1
		elseif isstring(M) then
			M = M:lower()
			if M:find("wheel", 1, true) and not M:find("flywheel", 1, true) then Wheels = Wheels + 1 end -- not gearbox flywheels
		end
	end
	if Tracks > 0 then return "Tracked" end
	if Air > 0 and Wheels < 2 then return "Air" end
	if Wheels >= 2 then return "Wheeled" end
	return nil
end
