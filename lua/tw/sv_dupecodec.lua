-- Credit: AdvDupe2 (https://github.com/wiremod/advdupe2), Copyright the AdvDupe2 authors, licensed under the Apache License, Version 2.0
-- (text: lua/tw/licenses.lua, or http://www.apache.org/licenses/LICENSE-2.0). This file is TW's code written following
-- AdvDupe2's decoder and file format, and is treated as derived from it in part; it was changed for TW as described below.
-- Pure-Lua reader for AdvDupe2 revision-5 dupe files. Format: dev/docs/PASTE.md section 1.
--
-- Replaces AdvDupe2.Decode for TW: AD2 writes the decompressed bytes to data/ad2temp.txt and reads them back one
-- byte at a time through globals (158-773 ms per bundled dupe, task P3); LZMA itself is 1-7 ms. This reader works
-- directly on the string. It never throws: every failure is returned as nil, message. Everything in a dupe file is
-- hostile, so size, depth and value counts are capped.

TW = TW or {}
TW.Codec = TW.Codec or {}
local Codec = TW.Codec

Codec.MaxSize = 32e6   -- decompressed bytes (the cap AD2 uses)
Codec.MaxDepth = 64
Codec.MaxValues = 4e6  -- values read from one dupe, and values it expands to when shared tables are followed

local byte, sub, find = string.byte, string.sub, string.find
local ldexp, huge = math.ldexp, math.huge
local END = {} -- tag 246: nil, and the terminator of tables and arrays

--- Little-endian IEEE double from 8 bytes at I.
local function Double(str, i)
	local b1, b2, b3, b4, b5, b6, b7, b8 = byte(str, i, i + 7)
	local sign = b8 >= 128 and -1 or 1
	local exp = (b8 % 128) * 16 + (b7 - b7 % 16) / 16
	local mant = (b7 % 16) * 281474976710656 + b6 * 1099511627776 + b5 * 4294967296 + b4 * 16777216 + b3 * 65536 + b2 * 256 + b1
	if exp == 0 then return sign * ldexp(mant, -1074) end
	if exp == 2047 then return mant == 0 and sign * huge or 0 / 0 end
	return sign * ldexp(mant + 4503599627370496, exp - 1075)
end

--- Reads one value from the decompressed body. Returns value, or nil and a message.
function Codec.Read(body)
	if type(body) ~= "string" then return nil, "data is not a string" end
	local len, pos, tables, tableCount, values = #body, 1, {}, 0, 0
	local maxDepth, maxValues = Codec.MaxDepth, Codec.MaxValues
	-- size[tbl]: how many values a finished table of this dupe holds with every table inside it followed. A dupe is
	-- measured as it expands, not as it is stored: a back-reference (tag 247) to a finished table costs that table's
	-- whole size again, so a few bytes naming one table ten times per level cannot describe 10^8 values. Anything
	-- without a size weighs 1: a string, a number, a Vector, and a table still being read. That last one is a cycle,
	-- which real dupes have (every ACF part's _contraption.CostObj.Contraption points back at its contraption); it is
	-- one pointer, not an expansion, and whoever walks a dupe must already expect it.
	local size = {}
	local function Weigh(v) return size[v] or 1 end

	local function Need(n)
		if pos + n - 1 > len then error("unexpected end of data at byte " .. pos, 0) end
	end

	local read
	function read(depth)
		Need(1)
		local tag = byte(body, pos)
		pos = pos + 1
		values = values + 1
		if values > maxValues then error("too many values", 0) end
		if values % 1024 == 0 and TW.Yield then TW.Yield() end -- in a job, a big dupe is read over several ticks

		if tag == 0 then return "" end
		if tag <= 245 then
			Need(tag)
			local str = sub(body, pos, pos + tag - 1)
			pos = pos + tag
			return str
		end
		if tag == 246 then return END end
		if tag == 251 then
			Need(8)
			local v = Double(body, pos)
			pos = pos + 8
			return v
		end
		if tag == 253 then return true end
		if tag == 252 then return false end
		if tag == 255 or tag == 254 then
			if depth >= maxDepth then error("nesting too deep", 0) end
			local tbl = {}
			tableCount = tableCount + 1
			tables[tableCount] = tbl -- tables are numbered by the order they start; tag 247 refers back to them
			local total = 1
			if tag == 254 then
				local n = 0
				while true do
					local v = read(depth + 1)
					if v == END then break end
					n = n + 1
					tbl[n] = v
					total = total + Weigh(v)
				end
			else
				while true do
					local k = read(depth + 1)
					if k == END then break end
					if k ~= k then error("NaN table key", 0) end
					local v = read(depth + 1)
					if v ~= END then tbl[k] = v end
					total = total + Weigh(k) + Weigh(v)
				end
			end
			if total > maxValues then error("dupe expands to too many values", 0) end
			size[tbl] = total
			return tbl
		end
		if tag == 250 or tag == 249 then
			Need(24)
			local x, y, z = Double(body, pos), Double(body, pos + 8), Double(body, pos + 16)
			pos = pos + 24
			if tag == 250 then return Vector(x, y, z) end
			return Angle(x, y, z)
		end
		if tag == 248 then
			Need(4)
			local b1, b2, b3, b4 = byte(body, pos, pos + 3)
			local n = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
			pos = pos + 4
			Need(n)
			local str = sub(body, pos, pos + n - 1)
			pos = pos + n
			return str
		end
		if tag == 247 then
			Need(2)
			local b1, b2 = byte(body, pos, pos + 1)
			pos = pos + 2
			local i = b1 + b2 * 256
			if i >= 32768 then i = i - 65536 end
			local tbl = tables[i]
			if not tbl then error("bad table reference " .. i, 0) end
			return tbl
		end
		error("no deserializer for tag " .. tag, 0)
	end

	local ok, val = pcall(read, 1)
	if not ok then return nil, tostring(val) end
	if val == END then return nil, "no data" end
	if pos ~= len + 1 then return nil, (len + 1 - pos) .. " trailing bytes" end
	return val
end

--- Splits a dupe file: returns the info table and the decompressed body, or nil and a message.
function Codec.Parse(raw)
	if type(raw) ~= "string" or #raw < 8 then return nil, "file too short" end
	if sub(raw, 1, 4) ~= "AD2F" then return nil, "not an AdvDupe2 file" end
	local rev = byte(raw, 5)
	if rev ~= 5 then return nil, "unsupported AdvDupe2 revision " .. rev .. " (only 5 is read)" end
	local cut = find(raw, "\2", 7, true)
	if not cut then return nil, "malformed info block" end
	local info = {}
	for k, v in string.gmatch(sub(raw, 7, cut - 1), "(.-)\1(.-)\1") do info[k] = v end
	if info.check ~= "\r\n\t\n" then return nil, "info block corrupted (newline conversion?)" end
	local body = util.Decompress(sub(raw, cut + 2), Codec.MaxSize)
	if not body then return nil, "decompress failed" end
	return info, body
end

--- Whole file to dupe table: returns dupe, info, or nil and a message.
function Codec.Decode(raw)
	local info, body = Codec.Parse(raw)
	if not info then return nil, body end
	local dupe, err = Codec.Read(body)
	if not dupe then return nil, err end
	if type(dupe) ~= "table" or type(dupe.Entities) ~= "table" or type(dupe.HeadEnt) ~= "table" then
		return nil, "not a dupe (no Entities or HeadEnt)"
	end
	return dupe, info
end
