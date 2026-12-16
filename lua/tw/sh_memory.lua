-- Battlefield memory, shared half: what is remembered and how it is told. Pure data and text, no engine calls, so the
-- server (sv_memory.lua), the client (cl_memory.lua) and the headless tests all use the same functions.
--
-- Chronicle entry: { Kind, Day, Time, X, Y, Z, Region (grid name), Side, Unit, Foe, Gun } - short strings, bounded.
-- Region record (heat and naming): { R = grid name, X, Y, H = { kind = count }, S = { side = count }, N = { Kind, Idx, Side } }.
-- A region that gathers enough heat gets a permanent name drawn from its dominant history (templates below, chosen by a
-- hash of map and region so the same map always names the same place the same way).
TW.Memory = TW.Memory or {}
local M = TW.Memory

-- Save file layout (2: a hulk is only ever a vehicle's own wreck and never saved, so the stock stand-in hulks of a version 1
-- file are dropped when it is read), snapshot layout.
M.VERSION, M.NET_VERSION, M.WORLD = 2, 3, 65536
M.MAX_CHRON, M.MAX_REGIONS, M.MAX_HULKS, M.MAX_SCARS, M.SEND_LINES = 64, 64, 32, 512, 20 -- scars: drawn by TW (cl_scars.lua)
-- What left a scar (k) and how heavy it was (n, 1..7: deaths in the place, the blast's weight); 0 = a plain scorch.
M.SCAR_KIND = { scorch = 0, blood = 1, crater = 2, burn = 3 }
local function ScarKind(k) return type(k) == "number" and k >= 0 and k <= 3 and k == math.floor(k) and k or 0 end
local function ScarWeight(n) return type(n) == "number" and n == n and math.max(1, math.min(7, math.floor(n))) or 1 end
M.HEAT_NAME = 8 -- weighted heat at which a region is named
M.Kinds = { "wreck", "cookoff", "region", "post", "assault", "repulse", "day", "place", "event", "stand" } -- wire order: 4 bits
-- An "event" entry is a world happening (sv_director.lua); its Unit field names which one.
M.Events = { crows = true, hulk_broken = true, windfall = true, reckoning = true, deserters = true, scavenged = true, convoy = true, ambush = true, storm = true, fog = true, breach = true }
M.HeatKinds = { "wreck", "cookoff", "region", "post", "assault" }
M.Weights = { wreck = 1, cookoff = 3, region = 2, post = 2, assault = 2 }
local KindIdx, HeatIdx = {}, {}
for i, kind in ipairs(M.Kinds) do KindIdx[kind] = i end
for i, kind in ipairs(M.HeatKinds) do HeatIdx[kind] = i end
M.KindIdx, M.HeatIdx = KindIdx, HeatIdx

local MAX_COUNT, MAX_SIDES, TEXT_MAX = 9999, 6, 48

-- Name templates per dominant kind: { function(side) -> text, usesSide }. Every phrase is a TW.L literal.
M.Templates = {
	wreck = {
		{ function() return TW.L("memory.place.wreck1", "Graveyard of Armour") end },
		{ function() return TW.L("memory.place.wreck2", "Scrap Ridge") end },
		{ function() return TW.L("memory.place.wreck3", "The Iron Orchard") end },
		{ function(side) return TW.L("memory.place.wreck4", "%s Boneyard", side) end, true },
	},
	cookoff = {
		{ function() return TW.L("memory.place.cookoff1", "Cook-off Crossing") end },
		{ function() return TW.L("memory.place.cookoff2", "Powder Flats") end },
		{ function() return TW.L("memory.place.cookoff3", "The Long Fuse") end },
		{ function() return TW.L("memory.place.cookoff4", "Bonfire Row") end },
	},
	region = {
		{ function() return TW.L("memory.place.region1", "The Revolving Door") end },
		{ function() return TW.L("memory.place.region2", "Turncoat Hill") end },
		{ function() return TW.L("memory.place.region3", "Many Hands Ridge") end },
		{ function(side) return TW.L("memory.place.region4", "%s Foothold", side) end, true },
	},
	post = {
		{ function() return TW.L("memory.place.post1", "Picket Hollow") end },
		{ function() return TW.L("memory.place.post2", "Forward Folly") end },
		{ function() return TW.L("memory.place.post3", "The Burned Picket") end },
		{ function(side) return TW.L("memory.place.post4", "%s Last Stand", side) end, true },
	},
	assault = {
		{ function() return TW.L("memory.place.assault1", "The Long Ridge") end },
		{ function() return TW.L("memory.place.assault2", "Breakthrough Road") end },
		{ function() return TW.L("memory.place.assault3", "Stormline") end },
		{ function(side) return TW.L("memory.place.assault4", "%s Spearhead", side) end, true },
	},
}

-- Text ---------------------------------------------------------------------------------------------------------------

local function Num(x) return type(x) == "number" and x == x and x > -math.huge and x < math.huge end
local function InWorld(x, y, z) return Num(x) and Num(y) and Num(z) and math.abs(x) < M.WORLD and math.abs(y) < M.WORLD and math.abs(z) < M.WORLD end
local function Count(x) return Num(x) and math.max(0, math.min(MAX_COUNT, math.floor(x))) or 0 end

--- A short plain string: control characters and the caption separator removed, cut to Max bytes without splitting a
--- multi-byte character. Anything not a string is "".
function M.Text(value, max)
	if type(value) ~= "string" then return "" end
	value = value:gsub("[%c|]", "")
	max = max or TEXT_MAX
	if #value <= max then return value end
	value = value:sub(1, max)
	while #value > 0 and value:byte(-1) >= 0x80 do -- a multi-byte character may be cut: drop it whole
		local byte = value:byte(-1)
		value = value:sub(1, -2)
		if byte >= 0xC0 then break end
	end
	return value
end
local Text = M.Text

--- A stable 32-bit hash of a string (no bit library needed).
function M.Hash(text)
	local h = 5381
	for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
	return h
end

-- Heat and names ----------------------------------------------------------------------------------------------------

--- A fresh region record.
function M.NewRegion(name, x, y) return { R = name, X = x, Y = y, H = {}, S = {} } end

--- Counts one event of Kind (and its Side) in a region record.
function M.Bump(rec, kind, side)
	if not HeatIdx[kind] then return end
	rec.H[kind] = math.min((rec.H[kind] or 0) + 1, MAX_COUNT)
	if type(side) ~= "string" or side == "" then return end
	local known = rec.S[side] ~= nil
	local n = 0
	for _ in pairs(rec.S) do n = n + 1 end
	if known or n < MAX_SIDES then rec.S[side] = math.min((rec.S[side] or 0) + 1, MAX_COUNT) end
end

--- A region's weighted heat.
function M.Heat(rec)
	local total = 0
	for kind, weight in pairs(M.Weights) do total = total + (rec.H[kind] or 0) * weight end
	return total
end

--- The kind with the most weighted heat (the first in HeatKinds on a tie), or nil with none.
function M.Dominant(rec)
	local best, bestValue = nil, 0
	for _, kind in ipairs(M.HeatKinds) do
		local value = (rec.H[kind] or 0) * M.Weights[kind]
		if value > bestValue then best, bestValue = kind, value end
	end
	return best
end

--- The side with the most events (alphabetical on a tie), or "".
function M.TopSide(rec)
	local best, bestN = "", 0
	for side, n in pairs(rec.S) do
		if n > bestN or n == bestN and side < best then best, bestN = side, n end
	end
	return best
end

--- The template index for a region's name: a hash of map and region picks the start, then the next template no other
--- place of this kind uses (Used["kind:idx"]); templates that need a side are skipped without one.
function M.Pick(map, region, kind, side, used)
	local list = M.Templates[kind]
	if not list then return nil end
	local usable = {}
	for i, tpl in ipairs(list) do if not tpl[2] or side ~= "" then usable[#usable + 1] = i end end
	if #usable == 0 then return nil end
	local start = M.Hash(tostring(map) .. "|" .. tostring(region) .. "|" .. kind) % #usable
	for step = 0, #usable - 1 do
		local idx = usable[(start + step) % #usable + 1]
		if not (used and used[kind .. ":" .. idx]) then return idx end
	end
	return usable[start + 1]
end

--- Names a region record once its heat passes the threshold; returns true when it was just named.
function M.Name(rec, map, used)
	if rec.N or M.Heat(rec) < M.HEAT_NAME then return false end
	local kind = M.Dominant(rec)
	local side = M.TopSide(rec)
	local idx = kind and M.Pick(map, rec.R, kind, side, used)
	if not idx then return false end
	rec.N = { Kind = kind, Idx = idx, Side = M.Templates[kind][idx][2] and side or "" }
	if used then used[kind .. ":" .. idx] = true end
	return true
end

--- The name text of a naming ({ Kind, Idx, Side }), or nil.
function M.PlaceText(naming)
	local list = type(naming) == "table" and M.Templates[naming.Kind]
	local tpl = list and list[naming.Idx]
	return tpl and tpl[1](naming.Side or "") or nil
end

-- Chronicle ---------------------------------------------------------------------------------------------------------

--- Appends Item to List, dropping the oldest past Cap.
function M.Push(list, item, cap)
	list[#list + 1] = item
	while #list > cap do table.remove(list, 1) end
end

--- One chronicle line in the reader's language. PlaceOf(grid name) -> the region's own name or nil.
function M.Line(entry, placeOf)
	local where = entry.Region ~= "" and (placeOf and placeOf(entry.Region) or entry.Region) or TW.L("memory.where_none", "the field")
	local kind = entry.Kind
	if kind == "wreck" then
		if entry.Foe ~= "" then return TW.L("memory.line.wreck_by", "%s %s was knocked out at %s by %s.", entry.Side, entry.Unit, where, entry.Foe) end
		return TW.L("memory.line.wreck", "%s %s was lost at %s.", entry.Side, entry.Unit, where)
	elseif kind == "cookoff" then return TW.L("memory.line.cookoff", "%s %s cooked off at %s.", entry.Side, entry.Unit, where)
	elseif kind == "region" then return TW.L("memory.line.region", "%s took %s.", entry.Side, where)
	elseif kind == "post" then return TW.L("memory.line.post", "%s overran a %s forward post at %s.", entry.Side, entry.Foe, where)
	elseif kind == "assault" then return TW.L("memory.line.assault", "%s took %s after an assault.", entry.Side, where)
	elseif kind == "repulse" then return TW.L("memory.line.repulse", "%s broke off its assault on %s.", entry.Side, where)
	elseif kind == "stand" then return TW.L("memory.line.stand", "A %s squad fought to the last man at %s.", entry.Side, where)
	elseif kind == "day" then return TW.L("memory.line.day", "Day %d went to %s.", entry.Day, entry.Side)
	elseif kind == "place" then return TW.L("memory.line.place", "%s is now known as %s.", entry.Region, placeOf and placeOf(entry.Region) or entry.Region)
	elseif kind == "event" and entry.Unit == "crows" then return TW.L("memory.line.crows", "Crows came down on the wrecks at %s.", where)
	elseif kind == "event" and entry.Unit == "hulk_broken" then return TW.L("memory.line.hulk_broken", "The old wreck at %s was blown apart.", where)
	elseif kind == "event" and entry.Unit == "windfall" then return TW.L("memory.line.windfall", "Supplies reached %s from no depot anyone could name.", where)
	elseif kind == "event" and entry.Unit == "reckoning" then return TW.L("memory.line.reckoning", "Shells nobody claimed fell on %s.", where)
	elseif kind == "event" and entry.Unit == "deserters" then return TW.L("memory.line.deserters", "A squad was lost from %s, and not to the enemy.", where)
	elseif kind == "event" and entry.Unit == "scavenged" then return TW.L("memory.line.scavenged", "Scavengers stripped the wreck at %s and were gone by dark.", where)
	elseif kind == "event" and entry.Unit == "convoy" then return TW.L("memory.line.convoy", "A supply column got through to %s.", where)
	elseif kind == "event" and entry.Unit == "ambush" then return TW.L("memory.line.ambush", "A supply column was cut down at %s.", where)
	elseif kind == "event" and entry.Unit == "breach" then return TW.L("memory.line.breach", "%s soldiers smashed their way through at %s.", entry.Side, where)
	elseif kind == "event" and entry.Unit == "storm" then return TW.L("memory.line.storm", "A storm broke over %s and the guns fell quiet.", where)
	elseif kind == "event" and entry.Unit == "fog" then return TW.L("memory.line.fog", "Fog rolled in over %s and swallowed the field.", where) end
	return ""
end

--- A sanitized chronicle entry, or nil.
local function CleanEntry(e)
	if type(e) ~= "table" or not KindIdx[e.Kind] or not InWorld(e.X, e.Y, e.Z) then return nil end
	if e.Kind == "event" and not M.Events[e.Unit] then return nil end -- only happenings this version knows
	return { Kind = e.Kind, Day = Count(e.Day), Time = Num(e.Time) and math.floor(e.Time) or 0, X = math.floor(e.X), Y = math.floor(e.Y), Z = math.floor(e.Z),
		Region = Text(e.Region, 16), Side = Text(e.Side, 32), Unit = Text(e.Unit), Foe = Text(e.Foe), Gun = Text(e.Gun) }
end
M.CleanEntry = CleanEntry

-- Hulk captions -----------------------------------------------------------------------------------------------------

--- The caption string a hulk carries: kind|day|side|unit|foe|gun.
function M.Caption(f)
	return table.concat({ f.Kind == "cookoff" and "cookoff" or "wreck", Count(f.Day), Text(f.Side, 32), Text(f.Unit), Text(f.Foe), Text(f.Gun) }, "|")
end

--- A caption's fields, or nil when it is not one.
function M.ParseCaption(text)
	if type(text) ~= "string" or #text > 200 then return nil end
	local parts, from = {}, 1
	while #parts < 7 do
		local at = text:find("|", from, true)
		parts[#parts + 1] = text:sub(from, at and at - 1 or #text)
		if not at then break end
		from = at + 1
	end
	if #parts ~= 6 or (parts[1] ~= "wreck" and parts[1] ~= "cookoff") or not tonumber(parts[2]) then return nil end
	return { Kind = parts[1], Day = Count(tonumber(parts[2])), Side = Text(parts[3], 32), Unit = Text(parts[4]), Foe = Text(parts[5]), Gun = Text(parts[6]) }
end

--- "Side Name", or Name alone when it already starts with the side (generated vehicles carry their faction in their name:
--- "Combine flak tank", never "Combine Combine flak tank").
function M.WithSide(side, name)
	if side == "" then return name end
	if name == "" then return side end
	local lowName, lowSide = string.lower(name), string.lower(side)
	local first = lowSide:match("^(%S+)") or lowSide
	if lowName:sub(1, #lowSide) == lowSide or lowName:sub(1, #first + 1) == first .. " " then return name end
	return side .. " " .. name
end

--- Title and detail lines for a caption string, in the reader's language, or nil.
function M.CaptionLines(text)
	local c = M.ParseCaption(text)
	if not c then return nil end
	local who = string.upper(M.WithSide(c.Side, c.Unit))
	local title = TW.L("memory.hulk.title", "%s  -  DAY %d", who, c.Day)
	local detail
	if c.Kind == "cookoff" then
		detail = c.Foe ~= "" and TW.L("memory.hulk.cookoff_by", "cooked off, killed by %s", c.Foe) or TW.L("memory.hulk.cookoff", "cooked off")
	elseif c.Foe ~= "" and c.Gun ~= "" then detail = TW.L("memory.hulk.wreck_gun", "knocked out by %s (%s)", c.Foe, c.Gun)
	elseif c.Foe ~= "" then detail = TW.L("memory.hulk.wreck_by", "knocked out by %s", c.Foe)
	else detail = TW.L("memory.hulk.wreck", "destroyed") end
	return title, detail
end

-- Markers ------------------------------------------------------------------------------------------------------------
-- A marker is one frozen prop on the ground where a place earned its name: a grave for places named for lost armour,
-- a pole for places named for ground that changed hands. Record: { M = model, X, Y, Z, W = yaw, R = grid name }.
-- At most MARKERS_MAX per map (the oldest goes first), one per region.

M.MARKERS_MAX = 8
-- Stock models, picked per dominant kind of history; a saved marker may only name a model listed here.
M.MarkModels = {
	wreck = { "models/props_c17/gravestone001a.mdl", "models/props_c17/gravestone002a.mdl" },
	cookoff = { "models/props_c17/gravestone003a.mdl", "models/props_c17/gravestone004a.mdl" },
	region = { "models/props_c17/signpole001.mdl" },
	post = { "models/props_c17/signpole001.mdl" },
	assault = { "models/props_c17/signpole001.mdl" },
}
local MarkAllowed = {}
for _, list in pairs(M.MarkModels) do for _, model in ipairs(list) do MarkAllowed[model] = true end end

-- Ruins (sv_memory_ruins.lua): rubble where a work a blast wrecked stood. Record: { M = model, X, Y, Z, W = yaw,
-- K = the work's kind }. At most RUINS_MAX per map, the oldest going first. Stock HL2 debris (paths checked in the game's
-- content); a saved ruin may only name one of these.
M.RUINS_MAX = 12
M.RuinModels = { "models/props_debris/concrete_debris128pile001a.mdl", "models/props_debris/concrete_debris128pile001b.mdl",
	"models/props_debris/concrete_cornerpile01a.mdl" }
M.RuinKinds = { cover = true, nest = true, post = true, structure = true }
local RuinAllowed = {}
for _, model in ipairs(M.RuinModels) do RuinAllowed[model] = true end

--- The rubble model for a ruin at (X, Y): the same spot always gets the same pile.
function M.RuinModel(x, y)
	return M.RuinModels[M.Hash(string.format("%d %d", math.floor(x), math.floor(y))) % #M.RuinModels + 1]
end

--- The marker model for a place of dominant Kind: the same region always gets the same one. Nil for an unknown kind.
function M.MarkModel(kind, region)
	local list = type(kind) == "string" and M.MarkModels[kind]
	if not list then return nil end
	return list[M.Hash(tostring(region)) % #list + 1]
end

-- Saved data (untrusted) --------------------------------------------------------------------------------------------

local MODEL_PATTERN = "^models/[%w_/%.%-]+%.mdl$"
local function Angle1(v) return Num(v) and math.max(-360, math.min(360, v)) or 0 end

local function CleanCounts(map, limit)
	local out, n = {}, 0
	if type(map) ~= "table" then return out end
	for key, value in pairs(map) do
		if n >= limit then break end
		if type(key) == "string" and #key <= 32 and Num(value) then out[key] = Count(value) n = n + 1 end
	end
	return out
end

local function CleanRegion(rec)
	if type(rec) ~= "table" or type(rec.R) ~= "string" or #rec.R == 0 or #rec.R > 16 or not InWorld(rec.X, rec.Y, 0) then return nil end
	local out = M.NewRegion(Text(rec.R, 16), math.floor(rec.X), math.floor(rec.Y))
	for _, kind in ipairs(M.HeatKinds) do out.H[kind] = type(rec.H) == "table" and Count(rec.H[kind]) or 0 end
	out.S = CleanCounts(rec.S, MAX_SIDES)
	local n = rec.N
	if type(n) == "table" and M.Templates[n.Kind] and M.Templates[n.Kind][n.Idx] and (n.Side == nil or type(n.Side) == "string") then
		out.N = { Kind = n.Kind, Idx = n.Idx, Side = Text(n.Side, 32) }
	end
	return out
end

local function CleanHulk(h)
	if type(h) ~= "table" or type(h.M) ~= "string" or #h.M > 128 or not h.M:match(MODEL_PATTERN) or h.M:find("..", 1, true) then return nil end
	if not InWorld(h.X, h.Y, h.Z) then return nil end
	local cap = M.ParseCaption(h.C)
	if not cap then return nil end
	return { M = h.M, X = h.X, Y = h.Y, Z = h.Z, P = Angle1(h.P), W = Angle1(h.W), R = Angle1(h.R), C = M.Caption(cap) }
end

local function CleanRuin(r)
	if type(r) ~= "table" or type(r.M) ~= "string" or not RuinAllowed[r.M] or not M.RuinKinds[r.K] or not InWorld(r.X, r.Y, r.Z) then return nil end
	return { M = r.M, X = r.X, Y = r.Y, Z = r.Z, W = Angle1(r.W), K = r.K }
end

local function CleanMark(m)
	if type(m) ~= "table" or type(m.M) ~= "string" or not MarkAllowed[m.M] or type(m.R) ~= "string" or #m.R == 0 or #m.R > 16 or not InWorld(m.X, m.Y, m.Z) then return nil end
	return { M = m.M, X = m.X, Y = m.Y, Z = m.Z, W = Angle1(m.W), R = Text(m.R, 16) }
end

--- A sane memory from decoded save data (or nil when it is not a table). Each list is capped, every record validated;
--- a bad record is dropped, never repaired into something the engine would receive.
function M.Clean(data)
	if type(data) ~= "table" then return nil end
	local out = { Chronicle = {}, Regions = {}, Hulks = {}, Scars = {}, Marks = {}, Ruins = {} } -- Marks and Ruins are optional in a save
	local function Each(list, cap, fn, into)
		if type(list) ~= "table" then return end
		for i = 1, math.min(#list, cap * 4) do
			if #into >= cap then break end
			local item = fn(list[i])
			if item then into[#into + 1] = item end
		end
	end
	Each(data.Chronicle, M.MAX_CHRON, CleanEntry, out.Chronicle)
	local seen = {}
	Each(data.Regions, M.MAX_REGIONS, function(rec)
		local clean = CleanRegion(rec)
		if not clean or seen[clean.R] then return nil end
		seen[clean.R] = true
		return clean
	end, out.Regions)
	local old = type(data.Version) == "number" and data.Version < 2 -- a file always says; a table without it is a fresh one
	if not old then Each(data.Hulks, M.MAX_HULKS, CleanHulk, out.Hulks) end
	Each(data.Scars, M.MAX_SCARS, function(s)
		return type(s) == "table" and InWorld(s.x, s.y, s.z) and { x = s.x, y = s.y, z = s.z, k = ScarKind(s.k), n = ScarWeight(s.n) } or nil
	end, out.Scars)
	local markSeen = {}
	Each(data.Marks, M.MARKERS_MAX, function(m)
		local clean = CleanMark(m)
		if not clean or markSeen[clean.R] then return nil end
		markSeen[clean.R] = true
		return clean
	end, out.Marks)
	Each(data.Ruins, M.RUINS_MAX, CleanRuin, out.Ruins)
	return out
end

-- Network snapshot --------------------------------------------------------------------------------------------------
-- Version byte, then the named places (region, centre, template kind and index, side), then the newest chronicle entries
-- (kind, day, region, side, unit, foe). Explicit typed fields with counts, never a table.

--- The part of a memory state a client needs: { Places, Lines }.
function M.Snapshot(state)
	local places, lines = {}, {}
	for _, rec in pairs(state.Regions) do
		if rec.N then places[#places + 1] = { R = rec.R, X = rec.X, Y = rec.Y, Kind = rec.N.Kind, Idx = rec.N.Idx, Side = rec.N.Side or "" } end
	end
	table.sort(places, function(a, b) return a.R < b.R end)
	for i = math.max(1, #state.Chronicle - M.SEND_LINES + 1), #state.Chronicle do lines[#lines + 1] = state.Chronicle[i] end
	return { Places = places, Lines = lines, Scars = state.Scars or {} }
end

function M.WriteSnapshot(net, snap)
	net.WriteUInt(M.NET_VERSION, 8)
	net.WriteUInt(#snap.Places, 7)
	for _, p in ipairs(snap.Places) do
		net.WriteString(p.R)
		net.WriteInt(math.floor(p.X), 18) net.WriteInt(math.floor(p.Y), 18)
		net.WriteUInt(HeatIdx[p.Kind] - 1, 3) net.WriteUInt(p.Idx - 1, 4)
		net.WriteString(p.Side)
	end
	net.WriteUInt(#snap.Lines, 5)
	for _, e in ipairs(snap.Lines) do
		net.WriteUInt(KindIdx[e.Kind] - 1, 4) net.WriteUInt(math.min(e.Day, 65535), 16)
		net.WriteString(e.Region) net.WriteString(e.Side) net.WriteString(e.Unit) net.WriteString(e.Foe)
	end
	local scars = snap.Scars or {} -- every kept scar, in whole units: the client draws them (level 6)
	local first = math.max(1, #scars - M.MAX_SCARS + 1)
	net.WriteUInt(#scars - first + 1, 10)
	for i = first, #scars do
		local sc = scars[i]
		net.WriteInt(math.floor(sc.x), 18) net.WriteInt(math.floor(sc.y), 18) net.WriteInt(math.floor(sc.z), 18)
		net.WriteUInt(ScarKind(sc.k), 2) net.WriteUInt(ScarWeight(sc.n) - 1, 3)
	end
end

--- Reads a snapshot written by WriteSnapshot; nil for another version or an impossible count.
function M.ReadSnapshot(net)
	if net.ReadUInt(8) ~= M.NET_VERSION then return nil end
	local places, lines = {}, {}
	local count = net.ReadUInt(7)
	if count > M.MAX_REGIONS then return nil end
	for i = 1, count do
		local p = {}
		p.R = net.ReadString()
		p.X = net.ReadInt(18)
		p.Y = net.ReadInt(18)
		p.Kind = M.HeatKinds[net.ReadUInt(3) + 1]
		p.Idx = net.ReadUInt(4) + 1
		p.Side = net.ReadString()
		if not p.Kind then return nil end
		places[i] = p
	end
	count = net.ReadUInt(5)
	if count > M.SEND_LINES then return nil end
	for i = 1, count do
		local e = {}
		e.Kind = M.Kinds[net.ReadUInt(4) + 1]
		e.Day = net.ReadUInt(16)
		e.Region = net.ReadString()
		e.Side = net.ReadString()
		e.Unit = net.ReadString()
		e.Foe = net.ReadString()
		if not e.Kind then return nil end
		lines[i] = e
	end
	local scars = {}
	count = net.ReadUInt(10)
	if count > M.MAX_SCARS then return nil end
	for i = 1, count do scars[i] = { x = net.ReadInt(18), y = net.ReadInt(18), z = net.ReadInt(18), k = net.ReadUInt(2), n = net.ReadUInt(3) + 1 } end
	return { Places = places, Lines = lines, Scars = scars }
end
