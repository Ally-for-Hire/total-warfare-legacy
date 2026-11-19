-- Pure-Lua reader for AdvDupe2 revision-5 dupe files. Format: docs/PASTE.md section 1.
--
-- Replaces AdvDupe2.Decode for PB: AD2 writes the decompressed bytes to data/ad2temp.txt and reads them back one
-- byte at a time through globals (158-773 ms per bundled dupe, task P3); LZMA itself is 1-7 ms. This reader works
-- directly on the string. It never throws: every failure is returned as nil, message. Everything in a dupe file is
-- hostile, so size, depth and value counts are capped.

PB = PB or {}
PB.Codec = PB.Codec or {}
local Codec = PB.Codec

Codec.MaxSize = 32e6   -- decompressed bytes (the cap AD2 uses)
Codec.MaxDepth = 64
Codec.MaxValues = 4e6  -- values read from one dupe

local byte, sub, find = string.byte, string.sub, string.find
local ldexp, huge = math.ldexp, math.huge
local END = {} -- tag 246: nil, and the terminator of tables and arrays

--- Little-endian IEEE double from 8 bytes at I.
local function Double(S, I)
	local B1, B2, B3, B4, B5, B6, B7, B8 = byte(S, I, I + 7)
	local Sign = B8 >= 128 and -1 or 1
	local Exp = (B8 % 128) * 16 + (B7 - B7 % 16) / 16
	local Mant = (B7 % 16) * 281474976710656 + B6 * 1099511627776 + B5 * 4294967296 + B4 * 16777216 + B3 * 65536 + B2 * 256 + B1
	if Exp == 0 then return Sign * ldexp(Mant, -1074) end
	if Exp == 2047 then return Mant == 0 and Sign * huge or 0 / 0 end
	return Sign * ldexp(Mant + 4503599627370496, Exp - 1075)
end

--- Reads one value from the decompressed body. Returns value, or nil and a message.
function Codec.Read(Body)
	if type(Body) ~= "string" then return nil, "data is not a string" end
	local Len, Pos, Tables, NT, Values = #Body, 1, {}, 0, 0
	local MaxDepth, MaxValues = Codec.MaxDepth, Codec.MaxValues

	local function Need(N)
		if Pos + N - 1 > Len then error("unexpected end of data at byte " .. Pos, 0) end
	end

	local Read
	function Read(Depth)
		Need(1)
		local Tag = byte(Body, Pos)
		Pos = Pos + 1
		Values = Values + 1
		if Values > MaxValues then error("too many values", 0) end

		if Tag == 0 then return "" end
		if Tag <= 245 then
			Need(Tag)
			local S = sub(Body, Pos, Pos + Tag - 1)
			Pos = Pos + Tag
			return S
		end
		if Tag == 246 then return END end
		if Tag == 251 then
			Need(8)
			local V = Double(Body, Pos)
			Pos = Pos + 8
			return V
		end
		if Tag == 253 then return true end
		if Tag == 252 then return false end
		if Tag == 255 or Tag == 254 then
			if Depth >= MaxDepth then error("nesting too deep", 0) end
			local T = {}
			NT = NT + 1
			Tables[NT] = T -- tables are numbered by the order they start; tag 247 refers back to them
			if Tag == 254 then
				local N = 0
				while true do
					local V = Read(Depth + 1)
					if V == END then break end
					N = N + 1
					T[N] = V
				end
			else
				while true do
					local K = Read(Depth + 1)
					if K == END then break end
					if K ~= K then error("NaN table key", 0) end
					local V = Read(Depth + 1)
					if V ~= END then T[K] = V end
				end
			end
			return T
		end
		if Tag == 250 or Tag == 249 then
			Need(24)
			local A, B, C = Double(Body, Pos), Double(Body, Pos + 8), Double(Body, Pos + 16)
			Pos = Pos + 24
			if Tag == 250 then return Vector(A, B, C) end
			return Angle(A, B, C)
		end
		if Tag == 248 then
			Need(4)
			local B1, B2, B3, B4 = byte(Body, Pos, Pos + 3)
			local N = B1 + B2 * 256 + B3 * 65536 + B4 * 16777216
			Pos = Pos + 4
			Need(N)
			local S = sub(Body, Pos, Pos + N - 1)
			Pos = Pos + N
			return S
		end
		if Tag == 247 then
			Need(2)
			local B1, B2 = byte(Body, Pos, Pos + 1)
			Pos = Pos + 2
			local I = B1 + B2 * 256
			if I >= 32768 then I = I - 65536 end
			local T = Tables[I]
			if not T then error("bad table reference " .. I, 0) end
			return T
		end
		error("no deserializer for tag " .. Tag, 0)
	end

	local Ok, Val = pcall(Read, 1)
	if not Ok then return nil, tostring(Val) end
	if Val == END then return nil, "no data" end
	if Pos ~= Len + 1 then return nil, (Len + 1 - Pos) .. " trailing bytes" end
	return Val
end

--- Splits a dupe file: returns the info table and the decompressed body, or nil and a message.
function Codec.Parse(Raw)
	if type(Raw) ~= "string" or #Raw < 8 then return nil, "file too short" end
	if sub(Raw, 1, 4) ~= "AD2F" then return nil, "not an AdvDupe2 file" end
	local Rev = byte(Raw, 5)
	if Rev ~= 5 then return nil, "unsupported AdvDupe2 revision " .. Rev .. " (only 5 is read)" end
	local Cut = find(Raw, "\2", 7, true)
	if not Cut then return nil, "malformed info block" end
	local Info = {}
	for K, V in string.gmatch(sub(Raw, 7, Cut - 1), "(.-)\1(.-)\1") do Info[K] = V end
	if Info.check ~= "\r\n\t\n" then return nil, "info block corrupted (newline conversion?)" end
	local Body = util.Decompress(sub(Raw, Cut + 2), Codec.MaxSize)
	if not Body then return nil, "decompress failed" end
	return Info, Body
end

--- Whole file to dupe table: returns dupe, info, or nil and a message.
function Codec.Decode(Raw)
	local Info, Body = Codec.Parse(Raw)
	if not Info then return nil, Body end
	local Dupe, Err = Codec.Read(Body)
	if not Dupe then return nil, Err end
	if type(Dupe) ~= "table" or type(Dupe.Entities) ~= "table" or type(Dupe.HeadEnt) ~= "table" then
		return nil, "not a dupe (no Entities or HeadEnt)"
	end
	return Dupe, Info
end
