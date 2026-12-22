-- The engine for dev/tools/bench/war.lua (dev/docs/BENCH.md): mock.lua plus what a whole war asks for. Entities that live
-- and die, soldiers whose body (loco) walks the map's own floors, sight lines against the map's own ground, bullets that
-- hit, files read from disk and written to memory. Unknown entity methods raise an error and are counted, never ignored.
-- Not modelled: foliage and props in a sight line, vehicles (no ACF), animation, clients.
local M, Opt = ...
local Def, V, A, EM = M.Def, M.V, M.A, M.EntMethods
local floor, sqrt, abs, min, max, huge = math.floor, math.sqrt, math.abs, math.min, math.max, math.huge
local function Nop() end
function IsValid(e) return type(e) == "table" and e ~= NULL and e.Valid ~= false end

-- Time ------------------------------------------------------------------------------------------------------------------
-- The clock TW budgets its jobs by moves with the war plus a sliver a reading, so a run is the same on any machine.
local Spent = 0
function SysTime() Spent = Spent + 2e-6 return M.Now + Spent end
engine.TickInterval, engine.TickCount = function() return Opt.dt end, function() return floor(M.Now / Opt.dt) end
engine.GetAddons, engine.GetGames = function() return {} end, function() return {} end
FrameTime, UnPredictedCurTime, engine.ActiveGamemode = function() return Opt.dt end, CurTime, function() return "sandbox" end

-- Errors: kept by text with a count, reported at the end.
M.Errors = {}
local function Err(e) e = tostring(e) M.Errors[e] = (M.Errors[e] or 0) + 1 end
M.Err = Err
local function Trap(e) return tostring(e) .. (Opt.trace and "\n" .. debug.traceback("", 2) or "") end
local function Safe(fn, ...)
	local n, args = select("#", ...), { ... }
	local ok, r = xpcall(function() return fn(unpack(args, 1, n)) end, Trap)
	if not ok then Err(r) return nil end
	return r
end
M.Safe = Safe
ErrorNoHalt = function(...) local t = { ... } for i = 1, #t do t[i] = tostring(t[i]) end Err("reported: " .. table.concat(t, " ")) end
ErrorNoHaltWithStack, Error = ErrorNoHalt, function(...) error(table.concat({ ... }, " "), 2) end
print = Opt.verbose and function(...) io.stderr:write(table.concat({ ... }, " "), "\n") end or Nop
MsgN, Msg, MsgC = print, Nop, Nop

-- Timers and hooks, with counts and errors as the game has them.
M.Repeat, M.Timers = {}, {}
timer.Create = function(name, delay, reps, fn) M.Repeat[name] = { Delay = delay, Next = M.Now + delay, Reps = reps or 0, Fn = fn } end
timer.Adjust = function(name, delay, reps, fn) local t = M.Repeat[name] if t then t.Delay, t.Next, t.Fn = delay, M.Now + delay, fn or t.Fn end end
timer.Stop, timer.Start, timer.Pause, timer.UnPause = timer.Remove, Nop, Nop, Nop
timer.TimeLeft = function(name) local t = M.Repeat[name] return t and t.Next - M.Now end
hook.Run = function(ev, ...)
	for _, fn in pairs(M.Hooks[ev] or {}) do
		local r, r2 = fn(...)
		if r ~= nil then return r, r2 end
	end
end
hook.Call = function(ev, _, ...) return hook.Run(ev, ...) end

-- Small library -----------------------------------------------------------------------------------------------------------
local VM, AM = getmetatable(vector_origin), getmetatable(angle_zero)
function isvector(x) return getmetatable(x) == VM end
function isangle(x) return getmetatable(x) == AM end
function isbool(x) return type(x) == "boolean" end
function isentity(x) return getmetatable(x) == M.EntMeta or type(x) == "table" and x.IsEnt == true end
IsEntity = isentity
VM.__tostring = function(v) return v.x .. " " .. v.y .. " " .. v.z end
VM.__lt, VM.__le = nil, nil
function VM:IsEqualTol(o, t) return abs(self.x - o.x) <= t and abs(self.y - o.y) <= t and abs(self.z - o.z) <= t end
function VM:WithinAABox(a, b) return self.x >= min(a.x, b.x) and self.x <= max(a.x, b.x) and self.y >= min(a.y, b.y) and self.y <= max(a.y, b.y) and self.z >= min(a.z, b.z) and self.z <= max(a.z, b.z) end
function VM:Distance2D(o) return sqrt((self.x - o.x) ^ 2 + (self.y - o.y) ^ 2) end
function VM:Distance2DSqr(o) return (self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 end
VM.Distance2DSqr, VM.DotProduct, VM.GetNormal = VM.Distance2DSqr, VM.Dot, VM.GetNormalized
function VM:Negate() self.x, self.y, self.z = -self.x, -self.y, -self.z end
function VM:ToColor() return Color(self.x * 255, self.y * 255, self.z * 255) end
function AM:Normalize() self.p, self.y, self.r = math.NormalizeAngle(self.p), math.NormalizeAngle(self.y), math.NormalizeAngle(self.r) end
function AM:RotateAroundAxis(_, d) self.y = self.y + d end
AngleRand = function() return A(0, math.random() * 360 - 180, 0) end
IsColor = function(c) return type(c) == "table" and c.r ~= nil and c.g ~= nil end
ColorAlpha = function(c, a) return Color(c.r, c.g, c.b, a) end
HSVToColor = function(h, s, v)
	local function f(n) local k = (n + h / 60) % 6 return (v - v * s * max(0, min(k, 4 - k, 1))) * 255 end
	return Color(f(5), f(3), f(1))
end
ColorToHSV = function(c) local hi, lo = max(c.r, c.g, c.b), min(c.r, c.g, c.b) return 0, hi > 0 and (hi - lo) / hi or 0, hi / 255 end
math.ApproachAngle = function(c, t, i) local d = math.NormalizeAngle(t - c) return c + max(-abs(i), min(abs(i), d)) end
math.Approach = function(c, t, i) i = abs(i) return c < t and min(c + i, t) or max(c - i, t) end
LerpAngle = function(t, a, b) return A(Lerp(t, a.p, b.p), a.y + math.NormalizeAngle(b.y - a.y) * t, Lerp(t, a.r, b.r)) end
math.AngleDifference = function(a, b) return math.NormalizeAngle(a - b) end
math.Truncate = function(x, d) local f = 10 ^ (d or 0) return (x < 0 and math.ceil or floor)(x * f) / f end
math.Distance = function(a, b, c, d) return sqrt((c - a) ^ 2 + (d - b) ^ 2) end
math.EaseInOut = function(x) return x end
math.log10 = math.log10 or function(x) return math.log(x) / math.log(10) end
table.Copy = function(t, seen)
	if t == nil then return nil end
	seen = seen or {}
	local o = {}
	seen[t] = o
	setmetatable(o, getmetatable(t))
	for k, x in pairs(t) do o[k] = type(x) == "table" and not isentity(x) and (seen[x] or table.Copy(x, seen)) or x end
	return o
end
table.HasValue = function(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
table.KeyFromValue = function(t, v) for k, x in pairs(t) do if x == v then return k end end end
table.RemoveByValue = function(t, v) for i = 1, #t do if t[i] == v then table.remove(t, i) return i end end return false end
table.Add = function(a, b) for _, x in pairs(b or {}) do a[#a + 1] = x end return a end
table.Merge = function(a, b) for k, x in pairs(b) do if type(x) == "table" and type(a[k]) == "table" then table.Merge(a[k], x) else a[k] = x end end return a end
table.IsEmpty = function(t) return next(t) == nil end
table.GetKeys = function(t) local o = {} for k in pairs(t) do o[#o + 1] = k end return o end
table.Random = function(t) local ks = table.GetKeys(t) local k = ks[math.random(#ks)] return t[k], k end
table.Shuffle = function(t) for i = #t, 2, -1 do local j = math.random(i) t[i], t[j] = t[j], t[i] end return t end
table.Reverse = function(t) local o = {} for i = #t, 1, -1 do o[#o + 1] = t[i] end return o end
table.SortByMember = function(t, k, asc) table.sort(t, function(a, b) if asc then return a[k] < b[k] end return a[k] > b[k] end) end
function SortedPairs(t, desc)
	local ks, i = table.GetKeys(t), 0
	table.sort(ks, function(a, b) if type(a) ~= type(b) then a, b = tostring(a), tostring(b) end if desc then return a > b end return a < b end)
	return function() i = i + 1 if ks[i] ~= nil then return ks[i], t[ks[i]] end end
end
string.Trim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
string.StartWith = function(s, p) return s:sub(1, #p) == p end
string.StartsWith, string.EndsWith = string.StartWith, function(s, e) return e == "" or s:sub(-#e) == e end
string.Explode = function(sep, s, pat) local o, at = {}, 1 while true do local a, b = s:find(sep, at, not pat) if not a or sep == "" then break end o[#o + 1] = s:sub(at, a - 1) at = b + 1 end o[#o + 1] = s:sub(at) return o end
string.Split = function(s, sep) return string.Explode(sep, s) end
string.Replace = function(s, a, b) return table.concat(string.Explode(a, s), b) end
string.Implode = function(sep, t) return table.concat(t, sep) end
string.StripExtension = function(s) return (s:gsub("%.[^./\\]*$", "")) end
string.GetFileFromFilename = function(s) return s:match("([^/\\]*)$") end
string.Comma = tostring
string.NiceTime = tostring
getmetatable("").__index = function(s, k) return string[k] or (type(k) == "number" and s:sub(k, k)) or nil end

-- JSON as util.TableToJSON / util.JSONToTable: number-like keys come back as numbers.
local ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function Quote(s) return '"' .. s:gsub('[%c"\\]', function(c) return ESC[c] or string.format("\\u%04x", c:byte()) end) .. '"' end
local function Enc(x)
	local t = type(x)
	if t == "string" then return Quote(x) end
	if t == "number" then return x == x and abs(x) < huge and (x % 1 == 0 and string.format("%d", x) or string.format("%.14g", x)) or "null" end
	if t ~= "table" then return tostring(x) end
	if isvector(x) then return Quote("[" .. x.x .. " " .. x.y .. " " .. x.z .. "]") end
	if isentity(x) then return "null" end
	local out, n = {}, 0
	for _ in pairs(x) do n = n + 1 end
	if n == #x then for i = 1, n do out[i] = Enc(x[i]) end return "[" .. table.concat(out, ",") .. "]" end
	for k, v in pairs(x) do if type(v) ~= "function" then out[#out + 1] = Quote(tostring(k)) .. ":" .. Enc(v) end end
	return "{" .. table.concat(out, ",") .. "}"
end
local UN = { n = "\n", r = "\r", t = "\t", b = "\b", f = "\f" }
local function Dec(s)
	local at = 1
	local Value
	local function Skip() at = s:find("[^%s]", at) or #s + 1 end
	local function Str()
		local parts = {}
		at = at + 1
		while true do
			local b = s:find('["\\]', at)
			if not b then error("json string") end
			parts[#parts + 1] = s:sub(at, b - 1)
			if s:sub(b, b) == '"' then at = b + 1 break end
			local c = s:sub(b + 1, b + 1)
			if c == "u" then local n = tonumber(s:sub(b + 2, b + 5), 16) parts[#parts + 1] = n < 128 and string.char(n) or "?" at = b + 6
			else parts[#parts + 1] = UN[c] or c at = b + 2 end
		end
		return table.concat(parts)
	end
	function Value()
		Skip()
		local c = s:sub(at, at)
		if c == "{" then
			local o = {}
			at = at + 1
			Skip()
			if s:sub(at, at) == "}" then at = at + 1 return o end
			while true do
				Skip()
				local k = Str()
				Skip()
				at = at + 1 -- the colon
				o[tonumber(k) or k] = Value()
				Skip()
				local d = s:sub(at, at)
				at = at + 1
				if d == "}" then return o elseif d ~= "," then error("json object") end
			end
		elseif c == "[" then
			local o = {}
			at = at + 1
			Skip()
			if s:sub(at, at) == "]" then at = at + 1 return o end
			while true do
				o[#o + 1] = Value()
				Skip()
				local d = s:sub(at, at)
				at = at + 1
				if d == "]" then return o elseif d ~= "," then error("json array") end
			end
		elseif c == '"' then
			local r = Str()
			local x, y, z = r:match("^%[([%-%d%.e]+) ([%-%d%.e]+) ([%-%d%.e]+)%]$")
			return x and V(tonumber(x), tonumber(y), tonumber(z)) or r
		end
		local w = s:match("^[%w%+%-%.]+", at)
		if not w then error("json value") end
		at = at + #w
		if w == "true" then return true elseif w == "false" then return false elseif w == "null" then return nil end
		return tonumber(w)
	end
	return Value()
end
util.TableToJSON = Enc
util.JSONToTable = function(s) local ok, r = pcall(Dec, s or "") return ok and type(r) == "table" and r or nil end
util.CRC = function(s) local h = 5381 s = tostring(s) for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end return string.format("%d", h) end
util.Compress, util.Decompress, util.Base64Encode, util.Base64Decode = function(s) return s end, function(s) return s end, function(s) return s end, function(s) return s end
util.IsModelLoaded, util.GetModelInfo, util.PrecacheSound, util.Effect, util.Decal, util.ScreenShake = function() return true end, function() return nil end, Nop, Nop, Nop, Nop
util.IsInWorld = function(p) return M.Map.Inside(p) end
util.GetSurfaceData, util.TraceEntity = function() return nil end, function(t) return util.TraceLine(t) end
util.SharedRandom = function(_, a, b) return a + (b - a) * math.random() end
sound = { Play = Nop, GetProperties = function() return nil end, EmitHint = Nop, Add = Nop }
file = {}
local Disk = {} -- what the war writes stays here
local function Real(path, where)
	if where == "DATA" and path == "tw_bases/ways/" .. Opt.map .. ".txt" then return Opt.ways end
	return (where == "DATA" and Opt.game .. "data/" or where == "LUA" and Opt.root .. "lua/" or Opt.game) .. path
end
local function Slurp(path, where)
	if where == nil or where == false then where = "DATA" end
	if where == "DATA" and Disk[path] ~= nil then return Disk[path] or nil end
	if where == "DATA" and not Opt.reads[path] then return nil end -- only what the driver names: a run starts from a known state
	local f = io.open(Real(path, where), "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end
file.Read, file.Exists, file.IsDir = Slurp, function(p, w) return p:match("%.mdl$") ~= nil or Slurp(p, w) ~= nil end, function() return true end
file.Write, file.Append = function(p, s) Disk[p] = s return true end, function(p, s) Disk[p] = (Slurp(p, "DATA") or "") .. s end
file.Delete, file.CreateDir, file.Time, file.Find = function(p) Disk[p] = false end, Nop, function() return 0 end, function() return {}, {} end
file.Rename = function(a, b) Disk[b], Disk[a] = Slurp(a, "DATA"), false return true end
file.Size = function(p, w)
	if p:match("%.bsp$") then return Opt.stamp end
	local s = Slurp(p, w)
	return s and #s or -1
end
local FM = {}
FM.__index = FM
ffi = require("ffi")
local function Num(ct, n) return function(f) local s = f.S:sub(f.At + 1, f.At + n) if #s < n then return nil end f.At = f.At + n return tonumber(ffi.cast(ct .. "*", ffi.cast("const char*", s))[0]) end end
FM.ReadLong, FM.ReadULong, FM.ReadShort, FM.ReadUShort, FM.ReadByte, FM.ReadFloat = Num("int32_t", 4), Num("uint32_t", 4), Num("int16_t", 2), Num("uint16_t", 2), Num("uint8_t", 1), Num("float", 4)
function FM:Read(n) local s = self.S:sub(self.At + 1, self.At + (n or #self.S)) self.At = self.At + #s return s end
function FM:Size() return #self.S end
function FM:Tell() return self.At end
function FM:Seek(n) self.At = n end
function FM:Skip(n) self.At = self.At + n end
function FM:EndOfFile() return self.At >= #self.S end
FM.Close, FM.Flush, FM.Write = Nop, Nop, Nop
-- The map file is read in place: it is hundreds of megabytes.
local BM = setmetatable({}, { __index = FM })
BM.__index = BM
function BM:Take(n) local s = self.H:read(n) or "" self.At = self.At + #s return s end
for name, kind in pairs({ ReadLong = { "int32_t", 4 }, ReadULong = { "uint32_t", 4 }, ReadShort = { "int16_t", 2 }, ReadUShort = { "uint16_t", 2 }, ReadByte = { "uint8_t", 1 }, ReadFloat = { "float", 4 } }) do
	BM[name] = function(f) local s = f:Take(kind[2]) return #s == kind[2] and tonumber(ffi.cast(kind[1] .. "*", ffi.cast("const char*", s))[0]) or nil end
end
BM.Read, BM.Size = function(f, n) return f:Take(n or f.N) end, function(f) return f.N end
function BM:Seek(n) self.At = n self.H:seek("set", n) end
function BM:Skip(n) self:Seek(self.At + n) end
function BM:EndOfFile() return self.At >= self.N end
function BM:Close() self.H:close() end
file.Open = function(p, mode, w)
	if p:match("%.bsp$") and Opt.bsp then local h = io.open(Opt.bsp, "rb") return h and setmetatable({ H = h, At = 0, N = h:seek("end") }, BM) or nil end
	 if not mode:find("r") then return nil end
	local s = Slurp(p, w)
	return s and setmetatable({ S = s, At = 0 }, FM) or nil
end

setmetatable(net, { __index = function() return Nop end }) -- nobody is listening
concommand.GetTable, concommand.Run = function() return {} end, Nop
game.GetMap, game.SinglePlayer, game.IsDedicated, game.MaxPlayers = function() return Opt.map end, function() return false end, function() return false end, function() return 8 end
game.SetTimeScale, game.GetAmmoID, game.GetAmmoPlayerDamage, game.ConsoleCommand, game.AddAmmoType = Nop, function() return 1 end, function() return 0 end, Nop, Nop
RunConsoleCommand = function(name, v) if v and M.CVars[name] then M.CVars[name].V = v end end
navmesh = setmetatable({ IsLoaded = function() return false end, GetAllNavAreas = function() return {} end, GetNavAreaCount = function() return 0 end }, { __index = function() return Nop end })
scripted_ents = { Get = function(c) return M.Classes[c] end, GetStored = function(c) return M.Classes[c] and { t = M.Classes[c] } end, GetMember = function(c, k) return M.Classes[c] and M.Classes[c][k] end, Alias = Nop, Register = function(t, c) M.Classes[c] = t end, GetList = function() return {} end }
weapons = { Get = Nop, GetStored = Nop, GetList = function() return {} end, Register = Nop }
list = { Get = function() return {} end, Set = Nop, Add = Nop, GetForEdit = function() return {} end }
duplicator = setmetatable({ ConstraintType = {}, EntityModifiers = {}, BoneModifiers = {}, EntityClasses = {} }, { __index = function() return Nop end })
constraint = setmetatable({ GetAllConstrainedEntities = function(e) return { [e] = e } end, HasConstraints = function() return false end, GetTable = function() return {} end }, { __index = function() return Nop end })
for _, lib in ipairs({ "undo", "cleanup", "properties", "gamemode", "numpad", "resource", "physenv", "team", "language", "umsg", "sql", "construct", "saverestore", "game_event" }) do
	_G[lib] = _G[lib] or setmetatable({}, { __index = function() return Nop end })
end
physenv.GetGravity = function() return V(0, 0, -600) end
include, AddCSLuaFile = function(p) return assert(loadfile(Opt.root .. "lua/" .. (M.Dir and io.open(Opt.root .. "lua/" .. M.Dir .. p) and M.Dir or "") .. p))() end, Nop
IncludeCS, PrecacheParticleSystem, ParticleEffect, SafeRemoveEntity = include, Nop, Nop, function(e) if IsValid(e) then e:Remove() end end
SafeRemoveEntityDelayed = function(e, d) timer.Simple(d, function() SafeRemoveEntity(e) end) end
PrintMessage, DEFINE_BASECLASS, ProtectedCall = Nop, Nop, function(f, ...) return pcall(f, ...) end
Entity = function(i) return M.ByIndex[i] or NULL end
Player = function() return NULL end
CompileString = function(s, n) return loadstring(s, n) end
EffectData = function() return setmetatable({}, { __index = function() return Nop end }) end
RecipientFilter = EffectData
-- Engine constants TW names: any number does, as long as each is its own.
local Const = 100000
setmetatable(_G, { __index = function(_, k)
	if type(k) == "string" and (k:match("^ACT_") or k:match("^SCHED_") or k:match("^CLASS_") or k:match("^NPC_") or k:match("^WEAPON_PROFICIENCY_") or k:match("^RENDER") or k:match("^SURF_")
		or k:match("^MOVETYPE_") or k:match("^COLLISION_GROUP_") or k:match("^SOLID_") or k:match("^CHAN_") or k:match("^OBS_MODE_") or k:match("^MAT_") or k:match("^SIMPLE_USE") or k:match("^TRANSMIT_") or k:match("^HITGROUP_")
		or k:match("^GESTURE_") or k:match("^BLOOD_") or k:match("^FL_") or k:match("^EF_") or k:match("^CAP_") or k:match("^HUD_") or k:match("^HULL_") or k:match("^IN_") or k:match("^BOX_") or k:match("^SND_") or k:match("^TYPE_")) then
		Const = Const + 1
		rawset(_G, k, Const)
		return Const
	end
end })
local Bit = 1
for _, k in ipairs({ "DMG_CRUSH", "DMG_BULLET", "DMG_SLASH", "DMG_BURN", "DMG_VEHICLE", "DMG_FALL", "DMG_BLAST", "DMG_CLUB", "DMG_SHOCK", "DMG_SONIC", "DMG_ENERGYBEAM", "DMG_PREVENT_PHYSICS_FORCE",
	"DMG_NEVERGIB", "DMG_ALWAYSGIB", "DMG_DROWN", "DMG_PARALYZE", "DMG_NERVEGAS", "DMG_POISON", "DMG_RADIATION", "DMG_DROWNRECOVER", "DMG_ACID", "DMG_SLOWBURN", "DMG_REMOVENORAGDOLL", "DMG_PHYSGUN",
	"DMG_PLASMA", "DMG_AIRBOAT", "DMG_DISSOLVE", "DMG_BLAST_SURFACE", "DMG_DIRECT", "DMG_BUCKSHOT", "DMG_SNIPER" }) do rawset(_G, k, Bit) Bit = Bit * 2 end
DMG_GENERIC, CONTENTS_SOLID, CONTENTS_LADDER, CONTENTS_EMPTY = 0, 1, 0x20000000, 0
MASK_NPCSOLID, MASK_NPCSOLID_BRUSHONLY, MASK_WATER, MASK_OPAQUE, MASK_VISIBLE, MASK_BLOCKLOS_AND_NPCS = 33701899, 147467, 16432, 16513, 24705, 33570881
MASK_NPCWORLDSTATIC, FL_NOTARGET = 131083, 128

-- The map: the soldiers' own floors (the ways file) over the ground read from the map file (war_map.py). -----------------
local Map = { Cols = {}, S = 112 }
M.Map = Map
do
	local text = assert(io.open(Opt.floors or Opt.ways, "rb"), "no ways file for the map"):read("*a")
	local head = text:match("^[^\n]+")
	Opt.stamp = tonumber(head:match("^TWWAYS %d+ (%d+)"))
	Map.S = tonumber(head:match("^TWWAYS %d+ %d+ (%d+)"))
	for x, y, z in text:gmatch("\n(%-?%d+) (%-?%d+) (%-?%d+)") do
		x, y, z = tonumber(x), tonumber(y), tonumber(z)
		local k = floor(x / Map.S + 0.5) * 65536 + floor(y / Map.S + 0.5)
		local c = Map.Cols[k]
		if not c then c = {} Map.Cols[k] = c end
		c[#c + 1] = { x, y, z }
	end
	local g = assert(io.open(Opt.ground, "r"), "no ground file: prepare the map with dev/tools/bench/war_map.py")
	local w, h, cell, x0, y0 = g:read("*n", "*n", "*n", "*n", "*n")
	Map.W, Map.H, Map.C, Map.X, Map.Y, Map.Z, Map.Wet = w, h, cell, x0 + cell / 2, y0 + cell / 2, {}, {}
	g:read("*l")
	for i = 1, w * h do
		local z, wet = g:read("*l"):match("(%S+) (%d)")
		Map.Z[i], Map.Wet[i] = tonumber(z) or false, wet == "1"
	end
	g:close()
end
--- Height of the ground (or the water) seen from the sky, and whether it is water; nil outside.
local function Top(x, y)
	local fx, fy = (x - Map.X) / Map.C, (y - Map.Y) / Map.C
	local ix, iy = floor(fx), floor(fy)
	if ix < 0 or iy < 0 or ix >= Map.W - 1 or iy >= Map.H - 1 then return nil end
	fx, fy = fx - ix, fy - iy
	local i, Z = iy * Map.W + ix + 1, Map.Z
	local a, b, c, d = Z[i], Z[i + 1], Z[i + Map.W], Z[i + Map.W + 1]
	if not (a and b and c and d) then return nil end
	return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy, Map.Wet[i + (fx > 0.5 and 1 or 0) + (fy > 0.5 and Map.W or 0)]
end
--- The floor a body at (x, y, z) stands on: the nearest walkable node, else the navmesh, within a step's reach; nil for a
--- wall, a cliff or off the map.
local Spot = {}
local function Floor(x, y, z, reach)
	local S, Cols = Map.S, Map.Cols
	local gx, gy = floor(x / S + 0.5), floor(y / S + 0.5)
	local best, bestD
	for cx = gx - 1, gx + 1 do
		for cy = gy - 1, gy + 1 do
			local c = Cols[cx * 65536 + cy]
			if c then
				for i = 1, #c do
					local n = c[i]
					local dx, dy, dz = n[1] - x, n[2] - y, abs(n[3] - z)
					local d = dx * dx + dy * dy
					if dz <= reach and d <= 104 * 104 and (not best or d < bestD) then best, bestD = n[3], d end
				end
			end
		end
	end
	if best or not Map.Area then return best end
	Spot.x, Spot.y, Spot.z = x, y, z + reach - 18
	local a = Map.Area(Spot, reach * 2 - 18)
	return a and a:GetZ(Spot) or nil
end
Map.Top, Map.Floor = Top, Floor
function Map.Inside(p) local t = Top(p.x, p.y) return t ~= nil and (p.z >= t - 24 or Floor(p.x, p.y, p.z, 90) ~= nil) end
--- The highest floor at or under z.
local function Under(x, y, z)
	local t, wet = Top(x, y)
	if t and wet then t = Floor(x, y, t - 40, 60) or t - 60 end -- the bed, not the surface
	if t and z >= t - 2 then return t end
	local f = Floor(x, y, z, 72)
	return f and f <= z + 2 and f or nil
end
local function Trace(t)
	local o = type(t.output) == "table" and t.output or {}
	local s, e = t.start, t.endpos
	local sx, sy, sz, dx, dy, dz = s.x, s.y, s.z, e.x - s.x, e.y - s.y, e.z - s.z
	local flat = sqrt(dx * dx + dy * dy)
	local frac, sky, solid = 1, false, false
	if flat < 8 then
		if dz < 0 then
			local g = Under(sx, sy, sz)
			if g and g >= e.z then frac = max(0, (sz - g) / -dz) elseif not g then solid = true frac = 0 end
		elseif dz > 0 then
			local g = Top(sx, sy)
			if g and sz >= g - 24 then if e.z > 3000 then sky, frac = true, (3000 - sz) / dz end elseif g and e.z > g then frac = max(0, (g - 16 - sz) / dz) end
		end
	else
		local step = 72 / flat
		local under = (Top(sx, sy) or sz) > sz + 40 -- it starts below a roof: only what rises past that roof counts as a wall
		for f = step, 1 - step * 0.7, step do
			local g, wet = Top(sx + dx * f, sy + dy * f)
			if not g or not under and not wet and g - 12 > sz + dz * f then frac = max(0, f - step * 0.5) break end
		end
	end
	frac = min(frac, 1)
	o.Hit, o.HitWorld, o.HitSky, o.StartSolid, o.AllSolid, o.Fraction, o.FractionLeftSolid, o.Entity = frac < 1, frac < 1, sky, solid, solid, frac, 0, frac < 1 and M.World or NULL
	o.StartPos, o.HitPos = s, V(sx + dx * frac, sy + dy * frac, sz + dz * frac)
	o.Normal = flat + abs(dz) > 0 and V(dx, dy, dz):GetNormalized() or V()
	o.HitNormal = frac < 1 and (flat < 8 and V(0, 0, dz < 0 and 1 or -1) or -o.Normal) or V()
	o.HitNonWorld, o.MatType, o.HitTexture, o.SurfaceProps, o.HitGroup, o.PhysicsBone, o.HitBox, o.Contents = false, 68, "ground", 0, 0, 0, 0, frac < 1 and 1 or 0
	return o
end
util.TraceLine = Trace
-- A body swept along the ground also stops where the soldiers' floors stop (a rock, a trunk, a wall: the ways file was
-- built with real sweeps, so a hole in it is something solid).
util.TraceHull = function(t)
	local o = Trace(t)
	local s, e = t.start, t.endpos
	local dx, dy, dz = e.x - s.x, e.y - s.y, e.z - s.z
	local flat = sqrt(dx * dx + dy * dy)
	if flat < 8 or not Floor(s.x, s.y, s.z, 90) then return o end
	for d = 24, flat, 24 do
		local f = d / flat
		if f >= o.Fraction then break end
		if not Floor(s.x + dx * f, s.y + dy * f, s.z + dz * f, 90) then
			o.Hit, o.HitWorld, o.Fraction, o.Entity = true, true, max(0, f - 24 / flat), M.World
			o.HitPos, o.HitNormal = V(s.x + dx * o.Fraction, s.y + dy * o.Fraction, s.z + dz * o.Fraction), V(-dx / flat, -dy / flat, 0)
			break
		end
	end
	return o
end
util.PointContents = function(p)
	local t, wet = Top(p.x, p.y)
	if not t then return CONTENTS_SOLID end
	if wet and p.z < t then return CONTENTS_WATER end
	if p.z < t - 24 and not Floor(p.x, p.y, p.z, 90) then return CONTENTS_SOLID end
	return 0
end

-- The map's navmesh (.nav, version 16), as navmesh.* gives it.
if Opt.nav then
	local h = assert(io.open(Opt.nav, "rb"))
	local f = setmetatable({ S = h:read("*a"), At = 0 }, FM)
	h:close()
	assert(f:ReadULong() == 0xFEEDFACE and f:ReadULong() == 16, "not a version 16 navmesh")
	f:Skip(9) -- sub-version, map size, analysed
	for _ = 1, f:ReadUShort() do f:Skip(f:ReadUShort()) end
	f:Skip(1)
	local AM2 = {}
	AM2.__index = AM2
	local All, By, Grid = {}, {}, {}
	for i = 1, f:ReadULong() do
		local a = setmetatable({ ID = f:ReadULong(), Flags = f:ReadULong(), To = {}, Vis = {} }, AM2)
		a.x0, a.y0, a.z0, a.x1, a.y1, a.z1, a.zne, a.zsw = f:ReadFloat(), f:ReadFloat(), f:ReadFloat(), f:ReadFloat(), f:ReadFloat(), f:ReadFloat(), f:ReadFloat(), f:ReadFloat()
		for _ = 1, 4 do for _ = 1, f:ReadULong() do a.To[#a.To + 1] = f:ReadULong() end end
		f:Skip(f:ReadByte() * 17) -- hiding spots
		for _ = 1, f:ReadULong() do f:Skip(10) f:Skip(f:ReadByte() * 5) end -- encounters
		f:Skip(2)
		for _ = 1, 2 do f:Skip(f:ReadULong() * 4) end -- ladders
		f:Skip(24) -- occupy times, light
		for _ = 1, f:ReadULong() do a.Vis[#a.Vis + 1] = f:ReadULong() f:Skip(1) end
		f:Skip(4)
		All[i], By[a.ID] = a, a
		for cx = floor(min(a.x0, a.x1) / 512), floor(max(a.x0, a.x1) / 512) do
			for cy = floor(min(a.y0, a.y1) / 512), floor(max(a.y0, a.y1) / 512) do
				local k = cx * 65536 + cy
				Grid[k] = Grid[k] or {}
				table.insert(Grid[k], a)
			end
		end
	end
	local function List(ids) local o = {} for _, id in ipairs(ids) do if By[id] then o[#o + 1] = By[id] end end return o end
	function AM2:GetID() return self.ID end
	function AM2:IsValid() return true end
	function AM2:GetCenter() return V((self.x0 + self.x1) / 2, (self.y0 + self.y1) / 2, (self.z0 + self.z1 + self.zne + self.zsw) / 4) end
	function AM2:GetSizeX() return abs(self.x1 - self.x0) end
	function AM2:GetSizeY() return abs(self.y1 - self.y0) end
	function AM2:GetAdjacentAreas() return List(self.To) end
	function AM2:GetVisibleAreas() return List(self.Vis) end
	function AM2:HasAttributes(b) return bit.band(self.Flags, b) ~= 0 end
	function AM2:GetAttributes() return self.Flags end
	function AM2:GetZ(p)
		local u, v = max(0, min(1, (p.x - self.x0) / max(self.x1 - self.x0, 1e-3))), max(0, min(1, (p.y - self.y0) / max(self.y1 - self.y0, 1e-3)))
		return (self.z0 * (1 - u) + self.zne * u) * (1 - v) + (self.zsw * (1 - u) + self.z1 * u) * v
	end
	function AM2:GetClosestPointOnArea(p) local o = V(max(self.x0, min(self.x1, p.x)), max(self.y0, min(self.y1, p.y)), 0) o.z = self:GetZ(o) return o end
	function AM2:GetRandomPoint() return self:GetClosestPointOnArea(V(self.x0 + math.random() * (self.x1 - self.x0), self.y0 + math.random() * (self.y1 - self.y0), 0)) end
	function AM2:GetCorner(i) return i == 0 and V(self.x0, self.y0, self.z0) or i == 1 and V(self.x1, self.y0, self.zne) or i == 2 and V(self.x1, self.y1, self.z1) or V(self.x0, self.y1, self.zsw) end
	function AM2:Contains(p) return p.x >= self.x0 and p.x <= self.x1 and p.y >= self.y0 and p.y <= self.y1 end
	function AM2:IsUnderwater() local c = self:GetCenter() local t, wet = Top(c.x, c.y) return wet == true and c.z < t - 1 end
	function AM2:IsBlocked() return false end
	local function Near(p, reach)
		local best, bestD
		local r = math.ceil(reach / 512)
		local gx, gy = floor(p.x / 512), floor(p.y / 512)
		for cx = gx - r, gx + r do for cy = gy - r, gy + r do for _, a in ipairs(Grid[cx * 65536 + cy] or {}) do
			local d = a:GetClosestPointOnArea(p):DistToSqr(p)
			if d <= reach * reach and (not best or d < bestD) then best, bestD = a, d end
		end end end
		return best
	end
	navmesh.IsLoaded, navmesh.GetAllNavAreas, navmesh.GetNavAreaCount = function() return true end, function() return All end, function() return #All end
	navmesh.GetNearestNavArea = function(p, _, reach) return Near(p, min(reach or 10000, 2000)) end
	navmesh.GetNavArea = function(p, below) -- the area under the point
		local best
		for _, a in ipairs(Grid[floor(p.x / 512) * 65536 + floor(p.y / 512)] or {}) do
			if a:Contains(p) then local z = a:GetZ(p) if z <= p.z + 18 and z >= p.z - below and (not best or z > best:GetZ(p)) then best = a end end
		end
		return best
	end
	Map.Area = navmesh.GetNavArea
	--- The engine's path follower over the navmesh: the areas' crossings, nearest reachable area when the goal cannot be reached.
	local PF = {}
	PF.__index = PF
	function Path() return setmetatable({ Pts = nil, Tol = 25, Ahead = 0 }, PF) end
	function PF:SetGoalTolerance(x) self.Tol = x end
	function PF:SetMinLookAheadDistance(x) self.Ahead = x end
	function PF:IsValid() return self.Pts ~= nil end
	function PF:Invalidate() self.Pts = nil end
	function PF:GetLength() return self.Pts and self.D[#self.D] or 0 end
	function PF:GetEnd() return self.Pts and self.Pts[#self.Pts] or V() end
	function PF:GetCursorPosition() return self.Cur or 0 end
	function PF:Compute(me, goal)
		self.Pts, self.Cur = nil, 0
		local from = me:GetPos()
		local a, b = Near(from, 300), Near(goal, 500)
		if not a or not b then return false end
		local G, Prev, Open, Shut = { [a] = 0 }, {}, { { 0, a } }, {}
		local best, bestH = a, huge
		local gx, gy = goal.x, goal.y
		while #Open > 0 do
			local n = Open[1][2] -- a binary heap by cost
			local last = table.remove(Open)
			if #Open > 0 then
				local i = 1
				while true do
					local c = i * 2
					if c > #Open then break end
					if c < #Open and Open[c + 1][1] < Open[c][1] then c = c + 1 end
					if Open[c][1] >= last[1] then break end
					Open[i], i = Open[c], c
				end
				Open[i] = last
			end
			if n == b then best = b break end
			if not Shut[n] then
				Shut[n] = true
				local nx, ny = (n.x0 + n.x1) / 2, (n.y0 + n.y1) / 2
				local h = (nx - gx) ^ 2 + (ny - gy) ^ 2
				if h < bestH then best, bestH = n, h end
				for i = 1, #n.To do
					local o = By[n.To[i]]
					if o and not Shut[o] then
						local ox, oy = (o.x0 + o.x1) / 2, (o.y0 + o.y1) / 2
						local g = G[n] + sqrt((ox - nx) ^ 2 + (oy - ny) ^ 2)
						if g < (G[o] or huge) then
							G[o], Prev[o] = g, n
							local at, item = #Open + 1, { g + sqrt((ox - gx) ^ 2 + (oy - gy) ^ 2), o }
							while at > 1 and Open[floor(at / 2)][1] > item[1] do Open[at], at = Open[floor(at / 2)], floor(at / 2) end
							Open[at] = item
						end
					end
				end
			end
		end
		local chain, n = {}, best
		while n do table.insert(chain, 1, n) n = Prev[n] end
		local pts = { from }
		for i = 2, #chain do -- through the middle of the shared edge
			local p, q = chain[i - 1], chain[i]
			local x = (max(min(p.x0, p.x1), min(q.x0, q.x1)) + min(max(p.x0, p.x1), max(q.x0, q.x1))) / 2
			local y = (max(min(p.y0, p.y1), min(q.y0, q.y1)) + min(max(p.y0, p.y1), max(q.y0, q.y1))) / 2
			pts[#pts + 1] = q:GetClosestPointOnArea(V(x, y, 0))
		end
		pts[#pts + 1] = best == b and goal or best:GetCenter()
		local d = { 0 }
		for i = 2, #pts do d[i] = d[i - 1] + pts[i - 1]:Distance(pts[i]) end
		self.Pts, self.D = pts, d
		return best == b
	end
	function PF:GetPositionOnPath(at)
		local pts, d = self.Pts, self.D
		if not pts then return V() end
		for i = 2, #pts do if d[i] >= at then return LerpVector(max(0, (at - d[i - 1])) / max(d[i] - d[i - 1], 1e-3), pts[i - 1], pts[i]) end end
		return Vector(pts[#pts])
	end
	function PF:Update(me)
		local pts, d = self.Pts, self.D
		if not pts then return end
		local best, bestD = self.Cur, huge
		for i = 2, #pts do
			if d[i] >= self.Cur - 50 and d[i - 1] <= self.Cur + 400 then
				local a, b = pts[i - 1], pts[i]
				local ex, ey = b.x - a.x, b.y - a.y
				local t = max(0, min(1, ((me.px - a.x) * ex + (me.py - a.y) * ey) / max(ex * ex + ey * ey, 1e-3)))
				local q = (a.x + ex * t - me.px) ^ 2 + (a.y + ey * t - me.py) ^ 2
				if q < bestD then best, bestD = d[i - 1] + (d[i] - d[i - 1]) * t, q end
			end
		end
		self.Cur = best
		local last = pts[#pts]
		if (last.x - me.px) ^ 2 + (last.y - me.py) ^ 2 < self.Tol ^ 2 then self.Pts = nil return end
		local to = self:GetPositionOnPath(best + max(self.Ahead, 60))
		me.loco:Approach(to, 1)
		me.loco:FaceTowards(to)
	end
	navmesh.GetNavAreaByID = function(id) return By[id] end
	navmesh.Find = function(p, r) local o = {} for _, a in ipairs(All) do if a:GetCenter():Distance(p) <= r then o[#o + 1] = a end end return o end
end

-- Entities that live and die -----------------------------------------------------------------------------------------------
M.Classes, M.All, M.ByIndex = {}, {}, {}
local NextIndex = 10
local Cleanup = {}
local MetaOf = {}
local function Meta(class)
	local m = MetaOf[class]
	if not m then
		local C = M.Classes[class] or {}
		m = { __index = function(_, k) local f = C[k] if f ~= nil then return f end return EM[k] end, __tostring = function(e) return "[" .. e.Index .. "][" .. class .. "]" end }
		MetaOf[class] = m
	end
	return m
end
local function Make(class, f)
	local e = f or {}
	NextIndex = NextIndex + 1
	e.Class, e.Valid, e.Index, e.IsEnt = class, true, NextIndex, true
	e.px, e.py, e.pz, e.yaw = e.px or 0, e.py or 0, e.pz or 0, e.yaw or 0
	setmetatable(e, Meta(class))
	M.All[#M.All + 1], M.ByIndex[NextIndex] = e, e
	return e
end
M.Make = Make
M.World = Make("worldspawn")
M.World.IsWorld = function() return true end
game.GetWorld = function() return M.World end
ents.Create = function(class)
	local e = Make(class)
	e.Phys = class ~= "tw_soldier" and M.Phys(e, 100) or nil
	if class == "tw_soldier" then e.loco = M.Loco(e) M.Bots[#M.Bots + 1] = e end
	if e.SetupDataTables then e:SetupDataTables() end
	hook.Run("OnEntityCreated", e)
	return e
end
ents.GetAll = function() local o = {} for _, e in ipairs(M.All) do if e.Valid then o[#o + 1] = e end end return o end
ents.Iterator = function() return ipairs(ents.GetAll()) end
ents.FindByClass = function(c)
	local o, pat = {}, c:find("*", 1, true) and "^" .. c:gsub("%*", ".*") .. "$"
	for _, e in ipairs(M.All) do if e.Valid and (e.Class == c or pat and e.Class:match(pat)) then o[#o + 1] = e end end
	return o
end
ents.FindInSphere = function(p, r) local o = {} for _, e in ipairs(M.All) do if e.Valid and e ~= M.World and (e.px - p.x) ^ 2 + (e.py - p.y) ^ 2 + (e.pz - p.z) ^ 2 <= r * r then o[#o + 1] = e end end return o end
ents.FindInBox = function(a, b) local o = {} for _, e in ipairs(M.All) do if e.Valid and e ~= M.World and e.px >= a.x and e.px <= b.x and e.py >= a.y and e.py <= b.y and e.pz >= a.z and e.pz <= b.z then o[#o + 1] = e end end return o end
ents.GetEdictCount, ents.GetCount, ents.GetByIndex = function() return #M.All end, function() return #M.All end, Entity
player.GetBySteamID64, player.GetCount, player.Iterator = function() return false end, function() return #M.Humans end, function() return ipairs(M.Humans) end

local function Net(e, kind, name)
	local zero = kind == "String" and "" or kind == "Bool" and false or kind == "Entity" and NULL or 0
	e["Get" .. name] = function(s) local x = rawget(s, "DT_" .. name) if x == nil then if kind == "Vector" then return V() elseif kind == "Angle" then return A() end return zero end return x end
	e["Set" .. name] = function(s, x) local cb = s.DTCall and s.DTCall[name] local old = s["Get" .. name](s) if kind == "Vector" then x = V(x.x, x.y, x.z) end rawset(s, "DT_" .. name, x) if cb then cb(s, name, old, x) end end
end
function EM.NetworkVar(e, kind, slot, name) Net(e, kind, type(slot) == "string" and slot or name) end
function EM.NetworkVarNotify(e, name, cb) e.DTCall = e.DTCall or {} e.DTCall[name] = cb end
for _, pre in ipairs({ "NW2", "NW" }) do
	for _, kind in ipairs({ "String", "Bool", "Int", "Float", "Entity", "Vector" }) do
		EM["Set" .. pre .. kind] = function(e, k, x) e.NWs = e.NWs or {} e.NWs[k] = x end
		EM["Get" .. pre .. kind] = function(e, k, d) local x = e.NWs and e.NWs[k] if x == nil then return d end return x end
	end
end
local Keep = { Model = "", Skin = 0, Material = "", Owner = false, MoveType = 0, CollisionGroup = 0, Solid = 6, MaxHealth = 100, ModelScale = 1, PlaybackRate = 1, Cycle = 0, Name = "", RenderMode = 0, Gravity = 1, MoveParent = false, KeyValues = false, SolidFlags = 0, Creator = false }
for k, d in pairs(Keep) do
	EM["Set" .. k] = function(e, x) rawset(e, "K_" .. k, x) end
	EM["Get" .. k] = function(e) local x = rawget(e, "K_" .. k) if x == nil then x = d or NULL end return x end
end
EM.GetModel = function(e) return rawget(e, "K_Model") or "models/error.mdl" end
EM.SetParent = function(e, p) e.Parent = IsValid(p) and p or nil end
EM.GetChildren = function(e) local o = {} for _, c in ipairs(M.All) do if c.Valid and c.Parent == e then o[#o + 1] = c end end return o end
EM.IsWorld, EM.IsWeapon, EM.IsVehicle, EM.IsRagdoll, EM.IsNPC, EM.IsPlayerHolding, EM.CreatedByMap, EM.IsOnFire, EM.IsDormant, EM.IsSolid = function(e) return e == M.World end, function() return false end, function() return false end,
	function() return false end, function() return false end, function() return false end, function() return false end, function() return false end, function() return false end, function(e) return e.NotSolid ~= true end
EM.IsNextBot = function(e) return e.loco ~= nil end
EM.IsValid = function(e) return e.Valid end
EM.IsPlayer = function(e) return e.Player == true end
EM.Spawn = function(e) if not e.Spawned then e.Spawned = true if e.Initialize then e:Initialize() end end end
EM.Activate = Nop
EM.Remove = function(e) if not e.Gone then e.Gone = true Cleanup[#Cleanup + 1] = e end end
EM.IsMarkedForDeletion = function(e) return e.Gone == true end
EM.CallOnRemove = function(e, id, fn, ...) e.OnGone = e.OnGone or {} e.OnGone[id] = { fn, { ... } } end
EM.RemoveCallOnRemove = function(e, id) if e.OnGone then e.OnGone[id] = nil end end
EM.DeleteOnRemove = function(e, c) e.Kids = e.Kids or {} e.Kids[#e.Kids + 1] = c end
EM.SetPos = function(e, p) e.px, e.py, e.pz = p.x, p.y, p.z end
EM.SetAngles = function(e, a) e.yaw, e.pitch, e.roll = a.y, a.p, a.r end
EM.EyeAngles, EM.SetEyeAngles = EM.GetAngles, EM.SetAngles
EM.GetShootPos = EM.EyePos
EM.GetEyeTrace = function(e) local s = e:EyePos() return Trace({ start = s, endpos = s + e:GetForward() * 8000, filter = e }) end
EM.GetVelocity = function(e) local l = e.loco if l then return V(l.vx, l.vy, l.vz) end return V() end
EM.SetVelocity, EM.SetLocalVelocity = function(e, v) if e.loco then e.loco:SetVelocity(v) end end, Nop
EM.IsOnGround, EM.OnGround = function(e) return not e.loco or not e.loco.air end, function(e) return not e.loco or not e.loco.air end
EM.OBBMins, EM.OBBMaxs, EM.OBBCenter = function(e) return e.BMin or V(-16, -16, 0) end, function(e) return e.BMax or V(16, 16, 72) end, function() return V(0, 0, 36) end
EM.GetCollisionBounds, EM.GetModelBounds, EM.GetRenderBounds = function(e) return e:OBBMins(), e:OBBMaxs() end, function(e) return e:OBBMins(), e:OBBMaxs() end, function(e) return e:OBBMins(), e:OBBMaxs() end
EM.SetCollisionBounds = function(e, a, b) e.BMin, e.BMax = a, b end
EM.WorldSpaceAABB = function(e) local p = e:GetPos() return p + e:OBBMins(), p + e:OBBMaxs() end
EM.WorldSpaceCenter = function(e) local a, b = e:OBBMins(), e:OBBMaxs() return V(e.px, e.py, e.pz + (a.z + b.z) / 2) end
EM.GetColor = function(e) return e.Col or Color(255, 255, 255) end
EM.SetColor = function(e, c) e.Col = c end
EM.SetNotSolid = function(e, b) e.NotSolid = b end
EM.Health, EM.SetHealth = function(e) return rawget(e, "HP") or 0 end, function(e, h) e.HP = h end
EM.Alive = function(e) return (rawget(e, "HP") or 100) > 0 end
EM.TestPVS, EM.Visible = function() return true end, function() return true end
EM.SequenceDuration, EM.GetSequenceName, EM.GetSequenceActivity, EM.GetSequenceCount = function() return 1 end, function() return "idle" end, function() return 0 end, function() return 1 end
EM.LookupBone, EM.LookupAttachment, EM.GetAttachment, EM.GetBonePosition, EM.GetBoneCount = Nop, function() return 0 end, Nop, Nop, function() return 0 end
EM.GetPhysicsObjectCount, EM.GetPhysicsObjectNum = function() return 1 end, function(e) return e.Phys or NULL end
EM.PhysicsInit, EM.PhysicsInitSphere, EM.PhysicsInitBox, EM.PhysicsInitStatic = function() return true end, function() return true end, function() return true end, function() return true end
EM.GetInternalVariable, EM.SetSaveValue, EM.SetKeyValue, EM.Fire, EM.Input = Nop, Nop, Nop, Nop, Nop
for _, k in ipairs({ "SetSequence", "ResetSequence", "ResetSequenceInfo", "RemoveGesture", "AddGesture", "SetUseType", "SetTrigger", "EnableCustomCollisions", "SetSolidMask", "SetBodygroup", "SetLocalPos", "SetLocalAngles", "AddEffects",
	"RemoveEffects", "AddEFlags", "AddFlags", "RemoveFlags", "AddSolidFlags", "PhysWake", "Extinguish", "Ignite", "StopSound", "SetBloodColor", "SetUnFreezable", "SetLagCompensated", "SetTransmitWithParent", "SetNetworkOrigin",
	"SetRenderFX", "RemoveAllGestures", "SetPersistent0", "ChatPrint", "PrintMessage", "ConCommand", "SendLua", "ScreenFade", "SetSubMaterial", "SetAnimation", "InvalidateBoneCache", "SetLayerWeight", "SetElasticity", "SetFriction",
	"AddCallback", "SetFOV", "SetVehicleClass", "SetRenderBounds", "SetSurroundingBounds", "SetSurroundingBoundsType", "UseTriggerBounds", "MuzzleFlash", "SetPreventTransmit", "SetAutomaticFrameAdvance" }) do EM[k] = Nop end
EM.WorldToLocalAngles, EM.LocalToWorldAngles = function(e, a) return A(a.p, a.y - e.yaw, a.r) end, function(e, a) return A(a.p, a.y + e.yaw, a.r) end
EM.WorldToLocalVector, EM.NearestPoint = function(_, v) return v end, function(e) return e:WorldSpaceCenter() end
EM.GetLocalPos, EM.GetLocalAngles = function(e) local p = e.Parent return p and V(e.px - p.px, e.py - p.py, e.pz - p.pz) or e:GetPos() end, function(e) return A(0, e.yaw - (e.Parent and e.Parent.yaw or 0), 0) end
do -- physics bodies: they hold what they are told and do not fall
	local PM = getmetatable(M.Phys(M.World or {}, 1)).__index
	for _, k in ipairs({ "EnableGravity", "EnableCollisions", "EnableDrag", "SetMass", "SetVelocity", "AddVelocity", "AddAngleVelocity", "SetAngleVelocity", "SetPos", "SetAngles", "Sleep", "SetMaterial", "SetDamping", "SetDragCoefficient", "SetInertia", "ClearGameFlag", "AddGameFlag", "SetContents", "SetBuoyancyRatio" }) do PM[k] = PM[k] or Nop end
	PM.GetPos, PM.GetAngles, PM.IsAsleep, PM.IsGravityEnabled, PM.GetEntity, PM.IsMoveable, PM.IsValid = function(p) return p.Owner:GetPos() end, function(p) return p.Owner:GetAngles() end, function() return true end, function() return true end, function(p) return p.Owner end, function() return true end, function() return true end
	PM.GetVolume, PM.GetMassCenter, PM.GetMaterial, PM.GetInertia = function() return 1000 end, function() return V() end, function() return "metal" end, function() return V(1, 1, 1) end
end
-- the watching player
EM.GetObserverMode, EM.UserID, EM.SteamID, EM.SteamID64, EM.IsBot, EM.IsAdmin, EM.IsSuperAdmin, EM.IsListenServerHost, EM.AccountID = function() return OBS_MODE_NONE end, function() return 1 end, function() return "STEAM_0:0:0" end,
	function() return "0" end, function() return false end, function() return true end, function() return true end, function() return true end, function() return 0 end
EM.GetActiveWeapon, EM.GetWeapons, EM.GetInfo, EM.KeyDown, EM.Crouching, EM.GetEyeTraceNoCursor, EM.Team, EM.GetViewEntity, EM.Armor, EM.IsTyping, EM.GetFOV, EM.IsFlagSet, EM.HasGodMode, EM.Ping = function() return NULL end, function() return {} end, function() return "" end,
	function() return false end, function() return false end, EM.GetEyeTrace, function() return 1 end, function(e) return e end, function() return 0 end, function() return false end, function() return 90 end, function() return false end, function() return false end, function() return 10 end

-- Hits ---------------------------------------------------------------------------------------------------------------------
local DM = {}
DM.__index = DM
function DamageInfo() return setmetatable({ Damage = 0, DamageType = 0 }, DM) end
for _, k in ipairs({ "Damage", "Attacker", "Inflictor", "DamageType", "DamageForce", "DamagePosition", "ReportedPosition", "AmmoType", "MaxDamage", "BaseDamage" }) do
	DM["Set" .. k] = function(d, x) d[k] = x end
	DM["Get" .. k] = function(d) local x = d[k] if x == nil then return (k:match("Position") or k == "DamageForce") and V() or (k:match("or$") and NULL or 0) end return x end
end
function DM:ScaleDamage(x) self.Damage = self.Damage * x end
function DM:AddDamage(x) self.Damage = self.Damage + x end
function DM:IsDamageType(t) return bit.band(self.DamageType, t) ~= 0 end
function DM:IsBulletDamage() return self:IsDamageType(DMG_BULLET) end
function DM:IsExplosionDamage() return self:IsDamageType(DMG_BLAST) end
function DM:IsFallDamage() return self:IsDamageType(DMG_FALL) end
M.Deaths, M.Shots, M.HitsN = 0, 0, 0
EM.TakeDamageInfo = function(e, d)
	if not e.Valid or e.Gone or e.TW_Dead then return end
	if hook.Run("EntityTakeDamage", e, d) == true then return end
	if e.OnTakeDamage then e:OnTakeDamage(d) end
	if e.loco then
		local hp = e:Health()
		if hp <= 0 or d.Damage <= 0 then return end
		e.HP = hp - d.Damage
		if e.HP <= 0 then M.Deaths = M.Deaths + 1 e:OnKilled(d) end
	end
	hook.Run("PostEntityTakeDamage", e, d, true)
end
EM.TakeDamage = function(e, n, by, with) local d = DamageInfo() d:SetDamage(n) d:SetAttacker(by or NULL) d:SetInflictor(with or by or NULL) e:TakeDamageInfo(d) end
util.BlastDamageInfo = function(d, at, r)
	local full = d:GetDamage()
	for _, e in ipairs(ents.FindInSphere(at, r)) do
		local c = e:WorldSpaceCenter()
		if not Trace({ start = at + V(0, 0, 8), endpos = c }).Hit then
			local one = DamageInfo()
			for k, x in pairs(d) do one[k] = x end
			one.Damage, one.DamageType, one.DamagePosition = full * max(0, 1 - at:Distance(c) / r * 0.5), bit.bor(d.DamageType, DMG_BLAST), at
			e:TakeDamageInfo(one)
		end
	end
end
util.BlastDamage = function(with, by, at, r, n) local d = DamageInfo() d:SetDamage(n) d:SetAttacker(by) d:SetInflictor(with) util.BlastDamageInfo(d, at, r) end
--- Bullets: each pellet leaves inside the spread, stops at the ground, and hits the first body its line passes through.
EM.FireBullets = function(e, b)
	if hook.Run("EntityFireBullets", e, b) == false then return end
	M.Shots = M.Shots + 1
	local yaw, pitch = math.atan2(b.Dir.y, b.Dir.x), math.asin(max(-1, min(1, b.Dir.z)))
	for _ = 1, b.Num or 1 do
		local sx, sy = (math.random() + math.random() - 1) * (b.Spread and b.Spread.x or 0), (math.random() + math.random() - 1) * (b.Spread and b.Spread.y or 0)
		local cy, cp = yaw + sx, pitch + sy
		local dx, dy, dz = math.cos(cp) * math.cos(cy), math.cos(cp) * math.sin(cy), math.sin(cp)
		local hit, at = nil, b.Distance or 56756
		for _, t in ipairs(M.Bots) do
			if t ~= e and t.Valid and not t.Gone and not t.TW_Dead and not t.NotSolid then
				local rx, ry = t.px - b.Src.x, t.py - b.Src.y
				local along = rx * dx + ry * dy
				if along > 0 and along < at and abs(rx * dy - ry * dx) < 13 then
					local z = b.Src.z + dz * along
					if z > t.pz and z < t.pz + (t.BMax and t.BMax.z or 72) then hit, at = t, along end
				end
			end
		end
		if hit and not Trace({ start = b.Src, endpos = b.Src + V(dx, dy, dz) * at }).Hit then
			M.HitsN = M.HitsN + 1
			local d = DamageInfo()
			d.Damage, d.DamageType, d.Attacker, d.Inflictor, d.DamagePosition, d.DamageForce = b.Damage or 0, DMG_BULLET, b.Attacker or e, e, hit:WorldSpaceCenter(), V(dx, dy, dz)
			hit:TakeDamageInfo(d)
		end
	end
end

-- The walking body ---------------------------------------------------------------------------------------------------------
M.Bots = {}
local LM = {}
LM.__index = LM
function M.Loco(e) return setmetatable({ e = e, vx = 0, vy = 0, vz = 0, want = 0, acc = 400, dec = 400, jump = 58, step = 18, g = 600, still = 0, turn = 250 }, LM) end
function LM:Approach(p) self.tx, self.ty = p.x, p.y end
function LM:FaceTowards(p)
	local e = self.e
	local to = math.deg(math.atan2(p.y - e.py, p.x - e.px))
	e.yaw = math.NormalizeAngle(math.ApproachAngle(e.yaw, to, self.turn * Opt.dt))
end
function LM:SetDesiredSpeed(s) self.want = s end
function LM:GetDesiredSpeed() return self.want end
function LM:SetAcceleration(x) self.acc = x end
function LM:SetDeceleration(x) self.dec = x end
function LM:SetJumpHeight(x) self.jump = x end
function LM:SetStepHeight(x) self.step = x end
function LM:GetStepHeight() return self.step end
function LM:SetGravity(x) self.g = x end
function LM:GetGravity() return self.g end
function LM:GetMaxYawRate() return self.turn end
function LM:SetMaxYawRate(x) self.turn = x end
function LM:GetGroundNormal() return V(0, 0, 1) end
function LM:GetVelocity() return V(self.vx, self.vy, self.vz) end
function LM:SetVelocity(v) self.vx, self.vy, self.vz = v.x, v.y, v.z if v.z > 40 then self.air = true end end
function LM:IsOnGround() return not self.air end
function LM:IsStuck() return self.still > 1 end
function LM:ClearStuck() self.still = 0 end
LM.SetDeathDropHeight, LM.SetAvoidAllowed, LM.SetJumpGapsAllowed, LM.SetClimbAllowed = Nop, Nop, Nop, Nop
function LM:Jump() self.air, self.vz = true, sqrt(2 * self.g * self.jump) end
function LM:JumpAcrossGap(p)
	local e, t = self.e, 0.7
	self.air, self.vx, self.vy, self.vz = true, (p.x - e.px) / t, (p.y - e.py) / t, (p.z - e.pz) / t + self.g * t / 2
end
function LM:Step(dt)
	local e = self.e
	if e.Parent then return end
	if self.air then
		local x, y, z = e.px + self.vx * dt, e.py + self.vy * dt, e.pz + self.vz * dt
		self.vz = self.vz - self.g * dt
		local t = Top(x, y)
		if not t or t > z + 24 and not Floor(x, y, z, 60) then x, y, self.vx, self.vy = e.px, e.py, 0, 0 end -- into a wall
		local g = self.vz <= 0 and Floor(x, y, z, 48)
		if g and z <= g + 4 then e.px, e.py, e.pz, self.air, self.vz = x, y, g, nil, 0 return end
		if z < -20000 or self.vz < -900 then x, y, z, self.air, self.vz = e.sx or x, e.sy or y, e.sz or z, nil, 0 end -- fell off the map: back to the last footing
		e.px, e.py, e.pz = x, y, z
		return
	end
	local vx, vy = 0, 0
	local pushing = self.tx ~= nil and self.want > 0
	if pushing then
		local dx, dy = self.tx - e.px, self.ty - e.py
		local d = sqrt(dx * dx + dy * dy)
		if d > 1 then local s = min(self.want, d / dt) vx, vy = dx / d * s, dy / d * s else pushing = false end
	end
	self.tx = nil
	local ax, ay = vx - self.vx, vy - self.vy
	local a, lim = sqrt(ax * ax + ay * ay), (pushing and self.acc or self.dec) * dt
	if a > lim then ax, ay = ax / a * lim, ay / a * lim end
	self.vx, self.vy = self.vx + ax, self.vy + ay
	if self.vx == 0 and self.vy == 0 then if not pushing then self.still = 0 end return end
	local moved
	for try = 1, 3 do -- straight, or sliding along what is in the way
		local x, y = e.px + (try ~= 3 and self.vx or 0) * dt, e.py + (try ~= 2 and self.vy or 0) * dt
		local g = Floor(x, y, e.pz, 64)
		if g then moved = (x - e.px) ^ 2 + (y - e.py) ^ 2 > (self.want * dt * 0.2) ^ 2 e.px, e.py, e.pz = x, y, g e.sx, e.sy, e.sz = x, y, g break end
		if try == 3 then self.vx, self.vy = 0, 0 end
	end
	if pushing and not moved then self.still = self.still + dt else self.still = 0 end
end

-- A tick ---------------------------------------------------------------------------------------------------------------------
local function Bury()
	for i = 1, #Cleanup do
		local e = Cleanup[i]
		if e.Valid then
			for _, c in pairs(e.OnGone or {}) do Safe(c[1], e, unpack(c[2])) end
			if e.OnRemove then Safe(e.OnRemove, e) end
			Safe(hook.Run, "EntityRemoved", e)
			for _, c in ipairs(e.Kids or {}) do if IsValid(c) then c:Remove() end end
			e.Valid = false
			M.ByIndex[e.Index] = nil
		end
	end
	Cleanup = {}
	for _, l in ipairs({ M.All, M.Bots }) do for i = #l, 1, -1 do if not l[i].Valid then table.remove(l, i) end end end
end
function M.Tick()
	local now, dt = M.Now + Opt.dt, Opt.dt
	M.Now = now
	local due = {}
	for name, t in pairs(M.Repeat) do if now >= t.Next then due[#due + 1] = name end end
	table.sort(due)
	for _, name in ipairs(due) do
		local t = M.Repeat[name]
		if t then
			t.Next = max(t.Next + t.Delay, now)
			if t.Reps > 0 then t.Reps = t.Reps - 1 if t.Reps == 0 then M.Repeat[name] = nil end end
			Safe(t.Fn)
		end
	end
	local once = M.Timers
	if #once > 0 then
		M.Timers = {}
		for _, t in ipairs(once) do if now >= t.At then Safe(t.Fn) else M.Timers[#M.Timers + 1] = t end end
	end
	for _, ev in ipairs({ "Tick", "Think" }) do
		local ids = {}
		for id in pairs(M.Hooks[ev] or {}) do ids[#ids + 1] = id end
		table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
		for _, id in ipairs(ids) do local fn = M.Hooks[ev][id] if fn then Safe(fn) end end
	end
	for i = 1, #M.Bots do
		local e = M.Bots[i]
		if e.Valid and not e.Gone and e.Spawned and now >= (rawget(e, "NextThinkAt") or 0) then
			Safe(e.BehaveUpdate, e, dt)
			e.loco:Step(dt)
			if e.Valid and not e.Gone then Safe(e.Think, e) end
		end
	end
	for _, e in ipairs(M.All) do
		if e.Think and not e.loco and e.Valid and now >= (rawget(e, "NextThinkAt") or 0) then e.NextThinkAt = now Safe(e.Think, e) end
	end
	if #Cleanup > 0 then Bury() end
end
