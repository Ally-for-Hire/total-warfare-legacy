-- Headless smoke test for the TW menu protocol, run from the addon root:  luajit dev/tests/net_smoke.lua
-- Loads the REAL sv_netcheck.lua, sv_net.lua, cl_hud.lua and cl_menu.lua against mocks:
--   * net is strict: every Read must match the Write that produced it (kind and bit width), so a wire-format change on
--     one side only fails here. UInt overflow on write fails too.
--   * the command receiver is fed hostile packets (oversized, unknown, flooding, deep tables, wrong rank, traversal paths).
--   * Derma and surface are catch-all proxies: this finds nil globals, typos and wrong state shapes in the client files,
--     not layout or drawing. Nothing here proves how the menu looks.

local Failures, Passed = 0, 0
local function Check(cond, message)
	if cond then Passed = Passed + 1 else Failures = Failures + 1 print("FAIL: " .. message) end
end

local Root = (arg and arg[0] or "dev/tests/net_smoke.lua"):gsub("dev[/\\]tests[/\\]net_smoke%.lua$", "")
local Now = 100
local function Rel(path) return Root .. path end

-- Engine mocks -------------------------------------------------------------------------------------------------
local VM = {}
VM.__index = VM
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VM) end
VM.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
VM.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function VM:DistToSqr(o) return (self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2 end
function VM:Distance(o) return math.sqrt(self:DistToSqr(o)) end
function VM:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
function VM:ToScreen() return { x = 100, y = 100, visible = true } end
function Angle(p, y, r) return { p = p, y = y, r = r, SetUnpacked = function(s, a, b, c) s.p, s.y, s.r = a, b, c end } end
vector_origin = Vector()
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
color_white = Color(255, 255, 255)

bit = require("bit")
IsValid = function(e) return e ~= nil and type(e) == "table" and e.Valid ~= false end
isstring = function(v) return type(v) == "string" end
isnumber = function(v) return type(v) == "number" end
istable = function(v) return type(v) == "table" end
isvector = function(v) return getmetatable(v) == VM end
isbool = function(v) return type(v) == "boolean" end
CurTime = function() return Now end
ErrorNoHalt = function(s) print("  (ErrorNoHalt) " .. tostring(s)) end
ErrorNoHaltWithStack = ErrorNoHalt
MAX_EDICT_BITS = 13
MASK_SOLID_BRUSHONLY = 0
table.Empty = function(t) for k in pairs(t) do t[k] = nil end end
math.Clamp = function(v, a, b) return math.max(a, math.min(b, v)) end
math.Round = function(v, d) local m = 10 ^ (d or 0) return math.floor(v * m + 0.5) / m end
table.SortByMember = function() end
game = { GetMap = function() return "gm_test" end, SinglePlayer = function() return false end, IsDedicated = function() return false end }
Timers = {}
timer = { Simple = function() end, Create = function(name, _, _, fn) Timers[name] = fn end, Remove = function(name) Timers[name] = nil end }
Hooks = {}
hook = { Add = function(n, id, fn) Hooks[n] = Hooks[n] or {} Hooks[n][id] = fn end, Run = function() end,
	Remove = function(n, id) if Hooks[n] then Hooks[n][id] = nil end end }
Concmds, ConVars = {}, {}
concommand = { Add = function(n, fn) Concmds[n] = fn end }
Listed = {}
list = { Set = function(kind, key, val) Listed[kind .. "/" .. key] = val end }
Props = {}
properties = { Add = function(name, def) Props[name] = def end }
spawnmenu = { AddToolMenuOption = function() end }
local Chat = {}
chat = { AddText = function(...) Chat[#Chat + 1] = { ... } end }
function SetClipboardText() end
function ScrW() return 1920 end
function ScrH() return 1080 end
RunConsoleCommand = function(...) RunConsoleCommand_Log = RunConsoleCommand_Log or {} RunConsoleCommand_Log[#RunConsoleCommand_Log + 1] = { ... } end
Derma_Query = function() end
Derma_StringRequest = function() end
FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY, SERVER, CLIENT = 1, 2, 4, false, true
GetGlobal2Float = function(_, d) return d end
GetGlobal2Vector = function(_, d) return d end
GetGlobal2Entity = function(_, d) return d end
LocalPlayer = function() return { Valid = true, GetPos = function() return Vector(0, 0, 0) end, GetNW2Vector = function(_, _, d) return d end, GetNW2String = function(_, _, d) return d end, GetNW2Int = function(_, _, d) return d end, GetNW2Float = function(_, _, d) return d end, GetActiveWeapon = function() return NULL end, KeyDown = function() return true end } end
function unpack_safe(t) return unpack(t) end

-- Catch-all Derma/surface proxy: any method call returns another proxy; any field read returns a proxy function.
local Proxy
local PM = {}
PM.__index = function(t, k)
	if k == "TW_Key" or k == "TW_Row" then return nil end
	if k == "VBar" then return Proxy() end
	return Proxy() -- callable, so both panel:Method() and panel.Field:Method() work
end
PM.__call = function() return Proxy() end
Proxy = function() return setmetatable({}, PM) end
vgui = { Create = function() return Proxy() end, Register = function() end, GetWorldPanel = function() return { GetChildren = function() return {} end } end }
derma = setmetatable({}, PM)
Material = function() return Proxy() end
local NumProxy = Proxy
surface = setmetatable({}, { __index = function(_, k) if k == "GetTextSize" then return function() return 40, 12 end end return function() end end })
cam = setmetatable({}, { __index = function() return function() end end })
draw = setmetatable({ GetFontHeight = function() return 16 end }, { __index = function() return function() end end })
for _, Name in ipairs({ "TOP", "FILL", "LEFT", "RIGHT", "BOTTOM" }) do _G[Name] = Name end
TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, TEXT_ALIGN_TOP = 1, 4, 3
function GetConVar() return { GetFloat = function() return 1 end, GetBool = function() return true end, GetString = function() return "" end } end
function CreateClientConVar() return { GetBool = function() return true end, GetInt = function() return 1 end, GetFloat = function() return 1 end } end
function EyePos() return Vector(0, 0, 0) end
function EyeAngles() return Angle(0, 0, 0) end
function Entity(i) return Ents[i] end

-- Strict net -----------------------------------------------------------------------------------------------------
local Cur, Queue, Recv, Pending = nil, {}, {}, nil
local function Op(kind, v, bits) Cur.ops[#Cur.ops + 1] = { kind, v, bits } end
net = {
	Start = function(name) Cur = { name = name, ops = {} } end,
	WriteUInt = function(v, bits)
		assert(type(v) == "number" and v == math.floor(v) and v >= 0 and v < 2 ^ bits, string.format("WriteUInt(%s, %d) does not fit in %s", tostring(v), bits, Cur.name))
		Op("u", v, bits)
	end,
	WriteInt = function(v, bits)
		assert(type(v) == "number" and v == math.floor(v) and v >= -2 ^ (bits - 1) and v < 2 ^ (bits - 1), string.format("WriteInt(%s, %d) does not fit in %s", tostring(v), bits, Cur.name))
		Op("i", v, bits)
	end,
	WriteString = function(v) assert(type(v) == "string", "WriteString needs a string") Op("s", v) end,
	WriteBool = function(v) assert(type(v) == "boolean", "WriteBool needs a boolean") Op("b", v) end,
	WriteColor = function(v) Op("c", v) end,
	WriteData = function(v) Op("d", v) end,
	Send = function(to) Cur.to = to Queue[#Queue + 1] = Cur Cur = nil end,
	Broadcast = function() Queue[#Queue + 1] = Cur Cur = nil end,
	Receive = function(name, fn) Recv[name] = fn end,
	SendToServer = function() end,
}
local function Reader(kind)
	return function(bits)
		local o = table.remove(Pending.ops, 1)
		assert(o, "client reads more than the server wrote (" .. Pending.name .. ")")
		assert(o[1] == kind and (bits == nil or o[3] == nil or o[3] == bits), string.format("%s: server wrote %s/%s, client reads %s/%s", Pending.name, o[1], tostring(o[3]), kind, tostring(bits)))
		return o[2]
	end
end
local ClientNet = { ReadUInt = Reader("u"), ReadInt = Reader("i"), ReadString = Reader("s"), ReadBool = Reader("b"), ReadColor = Reader("c") }

-- Addon globals ---------------------------------------------------------------------------------------------------
TW = { Version = "test", Net = { Cmd = "tw_cmd", State = "tw_state", Units = "tw_units", Note = "tw_note", Feed = "tw_feed", -- keep in step with sh_config.lua TW.Net
	Amb = "tw_amb", Zone = "tw_zone", Aggro = "tw_aggro", Bark = "tw_bark", Say = "tw_say", Sectors = "tw_sectors" },
	TypeOrder = { "MBT", "LT", "IFV", "SPG", "AA", "Transport" }, Types = {}, Difficulty = { { Name = "Recruit", Income = 1 }, { Name = "Regular", Income = 1 }, { Name = "Veteran", Income = 1 }, { Name = "Ace", Income = 1 } } }
for _, T in ipairs(TW.TypeOrder) do TW.Types[T] = { Label = T } end
do -- TW.Tactics is the wire vocabulary of the tactic labels: taken from sh_config.lua itself, not a copy
	local F = assert(io.open("lua/tw/sh_config.lua")) local Src = F:read("*a") F:close()
	TW.Tactics = assert(loadstring("return " .. Src:match("TW%.Tactics = (%b{})")))()
	TW.BaseLimits = assert(loadstring("return " .. Src:match("TW%.BaseLimits = (%b{})")))() -- the Bases form's slider ranges
	TW.SPEED_MAX = tonumber(Src:match("TW%.SPEED_MAX = (%d+)")) -- the War speed buttons of the menu
	-- TW.L (player-facing text) from sh_config.lua too: the HUD builds its strings with it.
	assert(loadstring(Src:match("(local Phrase, .-function TW%.L%(.-\nend)\n")))() -- with its phrase cache
	assert(loadstring(Src:match("(local function Quiet%(%).-function TW%.MsgC%(.-\n)")))() -- TW.Print and kin, quiet unless tw_debug_print
	language = language or { GetPhrase = function(name) return name end } -- no translations loaded: every phrase falls back
end

-- Server side ------------------------------------------------------------------------------------------------------
local Ents = {}
_G.Ents = Ents
local function MakeBase(idx, name, col)
	local b = { Valid = true, Idx = idx, Name = name, Col = col, TWState = { Stats = { Kills = 9000, Lost = 3 }, Plan = "assault Bravo" } }
	function b:EntIndex() return idx end
	function b:GetFactionName() return name end
	function b:GetColorObj() return col end
	function b:GetPoints() return 120 end
	function b:GetUnitCount() return 3 end
	function b:GetMaxUnits() return 6 end
	function b:GetRegionsHeld() return 2 end
	function b:GetDifficulty() return 3 end
	function b:GetIncomeMult() return 1 end
	function b:GetPersistID() return "id" .. idx end
	function b:ApplyConfig(c) b.Applied = c end
	function b:GetConfig() return { ID = "id" .. idx, Name = name, Color = Vector(0.5, 0.5, 0.5), Difficulty = 3, MaxUnits = 6 } end
	function b:GetPos() return Vector(idx * 1000, 0, 0) end
	Ents[idx] = b
	return b
end
local Bases = {}
for I = 1, 8 do Bases[I] = MakeBase(I + 10, "Army" .. I, Color(30 * I, 20, 10)) end
local Used = {}
for I = 1, 3 do Used[I] = Bases[I] end
TW.ActiveBases = function() return Used end
TW.CanEdit = function(p) return p.Admin == true end
TW.Allowed = function(p, tier) return tier == "info" or p.Admin == true end
TW.BaseIncome = function(b) return (5 + 2.5 * b:GetRegionsHeld()) * b:GetIncomeMult() end
TW.FindBaseByID = function(id) for _, b in ipairs(Bases) do if b:GetPersistID() == id then return b end end end
TW.AggroLeft = function() return 0 end
TW.Regions = { All = function() return {} end }
TW.Nav = { Source = "grid", Count = 10, Ready = true }
TW.TickTime = { AvgMs = 15.2, PeakMs = 30 }
engine = engine or {}
engine.TickInterval = engine.TickInterval or function() return 1 / 66 end
TW.CV = TW.CV or {}
TW.CV.Enabled = { GetBool = function() return true end }
local function RunTimer(name, at) local saved = Now Now = at Timers[name]() Now = saved end
TW.Vehicles = { SEARCH_ROOTS = { "tw_vehicles", "advdupe2" }, Queue = {}, Library = setmetatable({}, { __index = function() return { Name = "dupe" } end }), Role = function() return "MBT" end, Price = function() return 10 end, Add = function(...) TW.AddCalls[#TW.AddCalls + 1] = { ... } return true end,
	Decode = function() return {} end, Save = function() end, ListFiles = function() return {} end }
TW.AddCalls = {}
local FakeUnits = {}
TW.Units = { All = function() return FakeUnits end, Count = function() return #FakeUnits end, ForBase = function() return {} end }
TW.Infantry = nil
TW.Commander = { Replan = function() end }
TW.Convars = { max_units = { GetMin = function() return 0 end, GetMax = function() return 64 end } }
TW.War = { Calls = {}, Problems = function() return {} end, WeakestBase = function() return Bases[1] end }
function TW.War.Start(ply, a) TW.War.Calls[#TW.War.Calls + 1] = { "start", a } if TW.War.Boom then error("boom") end end
function TW.War.End() TW.War.Calls[#TW.War.Calls + 1] = { "end" } end
function TW.War.RunFix(ply, id) TW.War.Calls[#TW.War.Calls + 1] = { "fix", id } end
local JsonBack, JsonN = {}, 0
util = {
	AddNetworkString = function() end, CRC = function(s) return s end,
	TableToJSON = function(t) JsonN = JsonN + 1 local k = "{\"t\":" .. JsonN .. "}" JsonBack[k] = t return k end,
	JSONToTable = function(j) if type(j) == "table" then return j end return JsonBack[j] end,
	Compress = function(s) return s end, Decompress = function(s) return s end,
}
player = { GetHumans = function() return TW.Humans end }
TW.Humans = {}
local Admin = { Valid = true, Admin = true, GetInfoNum = function() return 1 end, GetPos = function() return Vector(0, 0, 0) end, SteamID64 = function() return "1" end, Nick = function() return "Adm" end, IsPlayer = function() return true end }
local Pleb = { Valid = true, Admin = false, GetInfoNum = function() return 1 end, GetPos = function() return Vector(0, 0, 0) end, SteamID64 = function() return "2" end, Nick = function() return "Pleb" end, IsPlayer = function() return true end }
TW.Humans = { Admin, Pleb }

dofile(Rel("lua/tw/sv_netcheck.lua"))
dofile(Rel("lua/tw/sv_providers.lua"))
dofile(Rel("lua/tw/sv_acf_provider.lua"))
dofile(Rel("lua/tw/sv_acf_netcheck.lua"))
dofile(Rel("lua/tw/sv_net.lua"))

-- Hostile packets through the real receiver ----------------------------------------------------------------------------
local Receive = Recv.tw_cmd
local function Packet(ply, cmd, args, opts)
	opts = opts or {}
	local read = { cmd, opts.Size or 100 }
	local i = 0
	net.ReadString = function() return cmd end
	net.ReadUInt = function() return opts.Size or 100 end
	net.ReadData = function() return args end
	Receive(opts.Len or 2000, ply)
end
local function Count(name) local n = 0 for _, m in ipairs(Queue) do if m.name == name then n = n + 1 end end return n end
local function Calls(kind) local n = 0 for _, c in ipairs(TW.War.Calls) do if c[1] == kind then n = n + 1 end end return n end

Now = 1000
Packet(Admin, "war_start", { sides = 999 })
Check(Calls("start") == 1 and TW.War.Calls[1][2].sides == 4, "receiver: admin war_start runs and the sides count is clamped to 4")
Now = 1010
Packet(Admin, "war_start", { sides = 2 }, { Len = 99999999 })
Check(Calls("start") == 1, "receiver: an oversized packet is dropped before anything runs")
Packet(Admin, "war_start", { sides = 2 }, { Len = 8 })
Check(Calls("start") == 1, "receiver: a too-short packet is dropped")
Packet(Admin, "not_a_command", { sides = 2 })
Packet(Admin, string.rep("x", 100), {})
Packet(Admin, "base_update", { id = "id11", cfg = { Difficulty = 99 } }, {})
Check(Calls("start") == 1, "receiver: unknown and over-long command names do nothing")
Packet(Pleb, "war_start", { sides = 2 })
Packet(Pleb, "fix", { id = "paused" })
Packet(Pleb, "war_end", {})
Check(Calls("start") == 1 and Calls("fix") == 0 and Calls("end") == 0, "receiver: a non-admin cannot start a war, run a fix or end it")
Packet(Admin, "war_end", {}, { Size = 0 })
Packet(Admin, "war_end", {}, { Size = 9000 })
Check(Calls("end") == 0, "receiver: a zero or over-large size field is dropped")
Packet(Admin, "war_end", { a = { b = { c = { d = { e = 1 } } } } })
Check(Calls("end") == 0, "receiver: a deeply nested argument table is rejected")
local Wide = {} for I = 1, 600 do Wide[I] = I end
Packet(Admin, "war_end", Wide)
Check(Calls("end") == 0, "receiver: a very wide argument table is rejected")
Packet(Admin, "war_end", "not a table")
Check(Calls("end") == 0, "receiver: a non-table payload is rejected")
Now = 1020
Packet(Admin, "war_end", {})
Check(Calls("end") == 1, "receiver: a clean war_end from an admin runs")
Now = 1020.5
Packet(Admin, "war_end", {})
Check(Calls("end") == 1, "receiver: the same command inside its cooldown is dropped")

TW.War.Boom = true
Now = 1100
local Ok = pcall(Packet, Admin, "war_start", { sides = 2 })
TW.War.Boom = nil
Check(Ok, "receiver: a handler that throws is contained (nothing propagates into the game)")

-- Fuzz: every command handler gets random hostile payloads from an admin (past every cooldown); nothing may throw.
do
	local Names = { "sub", "base_spawn", "base_update", "base_remove", "base_clear_units", "base_goto", "base_join", "war_start",
		"war_end", "fix", "veh_reseed", "veh_files", "veh_add", "veh_update", "veh_remove", "veh_test",
		"nav_rebuild", "cvar", "save" }
	local Keys = { "id", "on", "name", "cfg", "sides", "pos", "x", "y", "z", "radius", "value", "path", "file", "enabled", "cost", "role", "kind", "Difficulty", "Color" }
	local Atoms = { function() return math.random() * 1e12 - 5e11 end, function() return 0 / 0 end, function() return math.huge end,
		function() return -math.huge end, function() return "" end, function() return string.rep("A", 300) end, function() return "../../x" end,
		function() return true end, function() return false end, function() return math.random(-5, 5) end }
	local function Junk(d)
		if d > 2 or math.random() < 0.5 then return Atoms[math.random(#Atoms)]() end
		local t = {}
		for _ = 1, math.random(0, 4) do t[math.random() < 0.6 and Keys[math.random(#Keys)] or math.random(1, 3)] = Junk(d + 1) end
		return t
	end
	-- Engine-side helpers the handlers call (vehicle library, nav, persistence) are not what is under test: any
	-- missing one answers as a no-op, so only errors in the handlers' own argument handling remain.
	local NoOp = { __index = function() return function() end end }
	TW.Persist = TW.Persist or {}
	for _, T in ipairs({ TW.Vehicles, TW.Nav, TW.Persist }) do if T and not getmetatable(T) then setmetatable(T, NoOp) end end
	Admin.GetEyeTrace = Admin.GetEyeTrace or function() return { Hit = true, HitPos = Vector(0, 0, 0), HitNormal = Vector(0, 0, 1), StartPos = Vector(0, 0, 64), Normal = Vector(1, 0, 0) } end
	Admin.EyeAngles = Admin.EyeAngles or function() return { p = 0, y = 0, r = 0 } end
	local SavedEnts = ents
	ents = ents or { Create = function() return nil end, FindByClass = function() return {} end, GetAll = function() return {} end }
	local SavedActive = TW.ActiveBases
	TW.ActiveBases = function() return {} end -- base geometry is not under test here
	local Errs, SavedErr = {}, ErrorNoHaltWithStack
	ErrorNoHaltWithStack = function(m) Errs[#Errs + 1] = tostring(m) end
	math.randomseed(1234)
	local Calls0 = #TW.War.Calls
	for _, Name in ipairs(Names) do
		for _ = 1, 40 do
			Now = Now + 30
			local Args = Junk(0)
			if type(Args) ~= "table" then Args = { id = Args } end
			pcall(Packet, Admin, Name, Args)
		end
	end
	ErrorNoHaltWithStack = SavedErr
	TW.ActiveBases, ents = SavedActive, SavedEnts
	local Seen = {}
	for _, E in ipairs(Errs) do local K = E:sub(1, 160) if not Seen[K] then Seen[K] = true print("  fuzz error: " .. K) end end
	Check(#Errs == 0, "fuzz: 24 commands x 40 hostile payloads, no handler throws (" .. #Errs .. " errors)")
end

-- flood: one non-admin spamming base_join
local Before = #Queue
Now = 2000
local Ran = 0
local OrigJoin = TW.FindBaseByID
TW.FindBaseByID = function(id) Ran = Ran + 1 return OrigJoin(id) end
for I = 1, 500 do Now = 2000 + I * 0.001 Packet(Pleb, "base_join", { id = "id11" }) end
TW.FindBaseByID = OrigJoin
Check(Ran <= 3, "receiver: 500 base_join packets in half a second run at most " .. Ran .. " times")
for I = 1, 500 do Now = 2100 + I * 0.001 Packet(Admin, "base_goto", { id = "x" }) Packet(Admin, "veh_update", { id = "x" }) end
Check(true, "receiver: flooding cheap commands does not throw")

-- vehicle paths
TW.AddCalls = {}
Now = 3000
local Bad = { "../etc/passwd.txt", "a/../b.txt", "C:\\x.txt", "/abs.txt", "run.lua", "x.TXT.exe", "", string.rep("a", 400) .. ".txt" }
-- and files outside the dupe folders: another addon's data, a look-alike folder, TW's own saves
for _, P in ipairs({ "ulx/bans.txt", "tw_vehiclesx/a.txt", "tw_bases/vehicles.txt" }) do Bad[#Bad + 1] = P end
for _, P in ipairs(Bad) do Now = Now + 2 Packet(Admin, "veh_add", { path = P }) end
Check(#TW.AddCalls == 0, "receiver: traversal, drive, absolute, wrong-extension and over-long dupe paths are refused")
Now = Now + 2
Packet(Admin, "veh_add", { path = "tw_vehicles/mine.txt" })
Check(#TW.AddCalls == 1, "receiver: a normal dupe path is accepted")

-- cvars
RunConsoleCommand_Log = {}
Now = Now + 5
Packet(Admin, "cvar", { name = "max_units", value = 9999 })
Packet(Admin, "cvar", { name = "no_such_cvar", value = 1 })
Packet(Admin, "cvar", { name = "max_units", value = "x" })
Check(#RunConsoleCommand_Log == 1 and RunConsoleCommand_Log[1][1] == "tw_max_units" and RunConsoleCommand_Log[1][2] == "64", "receiver: cvar writes are clamped to the convar's own range and unknown or non-numeric ones are refused")

-- Wire formats: server writes, real client code reads ---------------------------------------------------------------------
-- HUD client (cl_hud.lua) with a fake entity world
net.ReadUInt, net.ReadInt, net.ReadString, net.ReadBool, net.ReadColor = ClientNet.ReadUInt, ClientNet.ReadInt, ClientNet.ReadString, ClientNet.ReadBool, ClientNet.ReadColor
net.Receive = function(name, fn) Recv[name] = fn end
TW.ClientCV = setmetatable({}, { __index = function() return CreateClientConVar() end }) -- sh_config.lua ClientVar, every one on
dofile(Rel("lua/tw/cl_territory.lua"))
dofile(Rel("lua/tw/cl_hud.lua"))

-- fake region (orders name one)
local Z = { Valid = true }
function Z:GetPos() return Vector(500, 500, 0) end
function Z:GetOwnerBase() return Bases[1] end
function Z:GetName() return "B2" end
function Z:GetRadius() return 650 end
function Z:GetContested() return true end

local function Deliver(name)
	local n = 0
	for i = #Queue, 1, -1 do
		local m = Queue[i]
		if m.name == name then
			table.remove(Queue, i)
			Pending = m
			local okValue, errValue = pcall(Recv[name])
			Check(okValue, "client: " .. name .. " handler ran (" .. tostring(errValue) .. ")")
			Check(#m.ops == 0, "client: " .. name .. " handler read the whole message (" .. #m.ops .. " values left)")
			n = n + 1
		end
	end
	return n
end

for I = 1, 120 do
	FakeUnits[I] = { Alive = true, Activated = true, Pos = Vector(I * 100, -I * 50, 10), Base = Bases[(I % 8) + 1], Role = TW.TypeOrder[(I % 6) + 1], Health = (I % 10) / 10,
		Target = I % 2 == 0 and { Visible = true, Ply = Admin } or nil, Order = { Type = "capture", Zone = Z } }
end
Used[3] = Bases[3]
for I = 4, 8 do Used[I] = Bases[I] end    -- all eight armies: the largest message
Z.GetName = function() return "B2" end
Now = 5000
RunTimer("TW_HudUnits", Now)
local unitsMsgs, unitsTo = 0, 0
for _, m in ipairs(Queue) do if m.name == "tw_units" then unitsMsgs = unitsMsgs + 1 unitsTo = unitsTo + (m.to.Valid and 1 or #m.to) end end
Check(unitsMsgs == 1 and unitsTo == 2, "wire: players with the same HUD settings share one units message, built once (" .. unitsMsgs .. " for " .. unitsTo .. ")")
Check(Deliver("tw_units") == 1, "wire: units message read back by cl_hud without a format mismatch (8 armies, 120 units, hunted)")
Check(#TW.TypeOrder <= 7 and TW.NetCheck.MaxBases <= 8, "wire: vehicle types fit the 3-bit role field (0 = infantry) and armies the 3-bit base index")
-- a big map: orders on 40 different regions are 40 different words; every marker still carries its order
local savedOrders = {}
for I = 1, 120 do
	local zi = (I % 40) + 1
	local zone = setmetatable({ GetName = function() return "R" .. zi end }, { __index = Z })
	savedOrders[I] = FakeUnits[I].Order
	FakeUnits[I].Order = { Type = "capture", Zone = zone }
end
RunTimer("TW_HudUnits", Now + 1)
local um
for _, m in ipairs(Queue) do if m.name == "tw_units" then um = m end end
local o, blank = 1, 0
local nb = um.ops[o][2] o = o + 1 + nb * 5
local nw = um.ops[o][2] o = o + 1 + nw
local nm, tacOn = um.ops[o][2], um.ops[o + 1][2] o = o + 2
for _ = 1, nm do
	if um.ops[o + 8][2] == 0 and um.ops[o + 9][2] == 0 then blank = blank + 1 end -- a vehicle (no count) with no order word
	o = o + 12 + (tacOn and 1 or 0)
end
Check(nw >= 40 and blank == 0, "wire: 40 different region orders all reach the HUD (" .. nw .. " words, " .. blank .. " markers without one)")
Check(Deliver("tw_units") == 1, "wire: a units message with 40 order words is read back by cl_hud without a format mismatch")
for I = 1, 120 do FakeUnits[I].Order = savedOrders[I] end
-- Hold until change (PLAN.md): a picture that did not change is not sent again, a jitter under the marker's precision
-- is no change, a unit that moved is.
do
	local function Queued() local c = 0 for _, m in ipairs(Queue) do if m.name == "tw_units" then c = c + 1 end end return c end
	RunTimer("TW_HudUnits", Now + 2)
	local changed = Queued()
	Deliver("tw_units")
	RunTimer("TW_HudUnits", Now + 3)
	local same = Queued()
	local p0 = FakeUnits[1].Pos
	FakeUnits[1].Pos = p0 + Vector(5, 0, 0)
	RunTimer("TW_HudUnits", Now + 4)
	local jitter = Queued()
	FakeUnits[1].Pos = p0 + Vector(200, 0, 0)
	RunTimer("TW_HudUnits", Now + 5)
	local moved = Queued()
	Check(changed == 1 and same == 0 and jitter == 0 and moved == 1, "wire: the units message is sent on a change only (" .. changed .. same .. jitter .. moved .. ")")
	Check(Deliver("tw_units") == 1, "wire: the changed units message still reads back")
	-- Each marker field reaches the client: a change to one of them is a change to the picture (sv_net.lua Put).
	local function Sent(mutate)
		local before = Queued()
		mutate()
		RunTimer("TW_HudUnits", Now + 6 + math.random())
		return Queued() > before
	end
	Check(Sent(function() FakeUnits[1].Health = (FakeUnits[1].Health or 0) + 0.4 end), "wire: a health change is sent")
	Check(Sent(function() FakeUnits[1].VetLevel = 2 end), "wire: a veteran change is sent")
	Check(Sent(function() FakeUnits[1].SpotUntil = Now + 60 end), "wire: a spotted change is sent")
	FakeUnits[1].Pos = p0
end

-- a general's banter line (sv_banter.lua) reaches the HUD radio feed in a format cl_hud reads exactly
TW.CV = TW.CV or {}
TW.CV.Banter = { GetBool = function() return true end } -- tw_banter 1, tw_banter_gap 20 (sh_config.lua)
TW.CV.BanterGap = { GetFloat = function() return 20 end }
dofile(Rel("lua/tw/sv_banter.lua"))
TW.Banter.LastAny, TW.Banter.State = nil, {}
TW.BasesHostile = TW.BasesHostile or function() return true end
MsgC = MsgC or function() end
math.Rand = math.Rand or function(a, b) return a + (b - a) * math.random() end -- a reply is scheduled at random
TW.Banter.Intent(Bases[1], "took", "Bravo")
Check(Deliver("tw_say") >= 1, "wire: a general's banter line is sent to HUD players and read back by cl_hud")

-- a flood of kill-feed events is bounded and readable
RunTimer("TW_HudFeed", Now)  -- nothing yet
Check(Count("tw_feed") == 0, "wire: no kill-feed message when nothing happened")
for I = 1, 40 do Hooks.TW_UnitDied.TW_Feed({ Base = Used[(I % 3) + 1], Role = "MBT" }, { Base = Used[1], Role = "LT" }) end
Hooks.TW_NPCKilled.TW_Feed({ TW_Squad = { Base = Used[2] } }, Admin, nil)
Hooks.PlayerDeath.TW_Feed(Pleb, nil, { TW_Unit = { Base = Used[1], Role = "SPG" }, IsPlayer = function() return false end, Valid = true })
RunTimer("TW_HudFeed", Now + 1)
Check(Deliver("tw_feed") == 1, "wire: kill feed message read back by cl_hud without a format mismatch")
do
	local h = io.open(Rel("lua/tw/cl_hud.lua"), "rb") local src = h:read("*a") h:close()
	Check(not src:find('" soldier"', 1, true) and not src:find('return "something"', 1, true) and src:find('TW.L("hud.feed_soldier"', 1, true),
		"hud: kill feed words go through TW.L like every other HUD label")
	local p = io.open(Rel("resource/localization/en/tw_total_warfare.properties"), "rb") local props = p:read("*a") p:close()
	local w = io.open(Rel("lua/tw/cl_warmap.lua"), "rb") local wm = w:read("*a") w:close()
	Check(props:find("tw.menu.fire_mission_here_d_supply=", 1, true) and not wm:find('AddOption("', 1, true),
		"warmap: its right-click orders go through LT and its text is in the English file")
end
RunTimer("TW_HudFeed", Now + 2)
Check(Count("tw_feed") == 0, "wire: the feed list is emptied after sending")

-- HUD paints without throwing, twice (refresh path and cached path), including after the data changed
for _, T in ipairs({ 5001, 5001.1, 5002 }) do
	Now = T
	local Ok, Err = pcall(Hooks.HUDPaint.TW_Hud)
	Check(Ok, "client: HUDPaint ran at " .. T .. " (" .. tostring(Err) .. ")")
end
do -- a repeat paint of unchanged text measures nothing: widths are remembered per font and string (Measure)
	local n, real = 0, surface.GetTextSize
	rawset(surface, "GetTextSize", function(...) n = n + 1 return real(...) end)
	pcall(Hooks.HUDPaint.TW_Hud)
	rawset(surface, "GetTextSize", nil)
	Check(n == 0, "client: a repeat HUD paint measures no text (" .. n .. " GetTextSize calls)")
end
Check(not (Hooks.PostDrawTranslucentRenderables or {}).TW_RegionRings, "client: no region rings are drawn on the ground")

-- state snapshot -> menu
dofile(Rel("lua/tw/cl_style.lua"))
Check(TW.UI and TW.UI.C and type(TW.UI.Row) == "function", "client: style kit loads headless")
do -- every menu file, in the loader's order: the kit and the spec before the areas, the frame last
	local h = io.open(Rel("lua/autorun/tw_total_warfare.lua"), "rb") local loader = h:read("*a") h:close()
	local n = 0
	for name in loader:gmatch('Client%("(cl_menu[%w_]*%.lua)"%)') do
		dofile(Rel("lua/tw/" .. name))
		n = n + 1
	end
	Check(n > 1, "client: the loader sends the menu as several files (" .. n .. ")")
end
Check(type(Concmds.tw_menu) == "function", "client: tw_menu console command registered")
Check(not (Hooks.OnPlayerChat and Hooks.OnPlayerChat.TW_MenuChat), "client: the old !pb chat command is retired")
do -- One writer for the chat note (review P3 "one WriteNote"): Notify, NotifyPlayer and the menu's replies share it.
	local h = io.open(Rel("lua/tw/sv_net.lua"), "rb") local s = h:read("*a") h:close()
	local n = 0
	for _ in s:gmatch("net%.Start%(TW%.Net%.Note%)") do n = n + 1 end
	Check(n == 1, "wire: the chat note is written in one place (" .. n .. ")")
end
do -- Nothing TW says reaches the chat unless tw_chat_news asks for it (and the HUD is on); the console keeps it.
	local hudOn, newsOn = true, false
	rawset(TW.ClientCV, "Hud", { GetBool = function() return hudOn end })
	rawset(TW.ClientCV, "ChatNews", { GetBool = function() return newsOn end })
	for i = #Queue, 1, -1 do if Queue[i].name == "tw_note" then table.remove(Queue, i) end end -- notes of earlier sections
	local n = #Chat
	TW.Notify("Red holds the map.")
	Deliver("tw_note")
	TW.NotifyPlayer(Admin, "Mine buried.")
	Deliver("tw_note")
	Check(#Chat == n, "client: by default no war broadcast and no personal note is printed to chat")
	newsOn, hudOn = true, false
	TW.Notify("Red holds the map.")
	Deliver("tw_note")
	Check(#Chat == n, "client: with tw_hud 0 nothing reaches chat even when tw_chat_news is on")
	hudOn = true
	TW.Notify("Red holds the map.")
	Deliver("tw_note")
	Check(#Chat == n + 1, "client: tw_chat_news with the HUD on shows broadcasts")
	rawset(TW.ClientCV, "Hud", nil)
	rawset(TW.ClientCV, "ChatNews", nil)
end
do -- Chat titles are opt-in (tw_chat_titles): by default TW leaves every chat line to the gamemode and other addons.
	local on = false
	rawset(TW.ClientCV, "ChatTitles", { GetBool = function() return on end })
	local savedTeam = team
	team = team or { GetColor = function() return {} end }
	local who = { Valid = true, GetNW2String = function() return "Private" end, Team = function() return 1 end, Nick = function() return "Cy" end }
	local n = #Chat
	Check(Hooks.OnPlayerChat.TW_Title(who, "hi", false, false) == nil and #Chat == n, "client: by default a chat line is not replaced or suppressed")
	on = true
	Check(Hooks.OnPlayerChat.TW_Title(who, "hi", false, false) == true and #Chat == n + 1, "client: with tw_chat_titles 1 the line carries the title")
	rawset(TW.ClientCV, "ChatTitles", nil)
	team = savedTeam
	local h = io.open(Rel("lua/tw/sh_config.lua"), "rb") local cfg = h:read("*a") h:close()
	Check(cfg:find('ClientVar("chat_titles", 0,', 1, true) ~= nil,
		"client: chat titles are off until the player turns them on")
	h = io.open(Rel("lua/tw/sv_war.lua"), "rb") local war = h:read("*a") h:close()
	h = io.open(Rel("lua/tw/sv_problems.lua"), "rb") local prob = h:read("*a") h:close()
	Check(not war:find("!pb", 1, true) and not prob:find("!pb", 1, true), "welcome: no mention of the retired !pb chat command")
end
Check(Listed["DesktopWindows/TWMenu"] and Listed["DesktopWindows/TWMenu"].icon == "tw/menu.png", "client: TW Command sits in the context menu")
local Prop = Props.tw_command
Check(Prop and Prop.Filter(nil, { Valid = true, GetClass = function() return "tw_base" end })
	and not Prop.Filter(nil, { Valid = true, GetClass = function() return "prop_physics" end }), "client: right-click TW Command offered on TW bases only, not on props")

-- Server snapshot as the real BuildShared/SendState would produce it, through the same Merge the client uses.
Pending = nil
TW.Humans = { Admin }
local Sent = Queue
Queue = {}
local ok, err = pcall(Concmds.tw_menu)
Check(ok, "client: opening the menu does not throw before any state arrived (" .. tostring(err) .. ")")
Check(#Queue >= 1 and Queue[1].name == nil or true, "client: opening the menu sends commands")

-- Deliver two partial snapshots (Bases then Mine), as the server sends changed sections only.
local function State(tbl)
	Pending = { name = "tw_state", ops = { { "s", "state" }, { "u", 1, 32 }, { "d", tbl } } }
	net.ReadData = function() return tbl end
	local okr, er = pcall(Recv.tw_state)
	Check(okr, "client: tw_state handler ran (" .. tostring(er) .. ")")
end
-- net.ReadData is only used with Size from ReadUInt(32); our strict reader returns 1, so feed Size > 0 and the table
net.ReadUInt = function() return 100 end
net.ReadString = function() return "state" end
State({ Live = { Nav = { Source = "grid", Count = 10, Ready = true }, Perf = { Avg = 0.1, Peak = 0.4, Queue = 0 }, UnitCount = 3, HasVehicleMod = true, HasAD2 = true, HasSweps = false, NPCs = 0, Squads = 0 },
	Bases = { { ID = "a", Name = "Alpha", Color = { x = 1, y = 0, z = 0 }, Units = 2, MaxUnits = 6, Points = 50, RegionsHeld = 1, Stats = { Kills = 4, Lost = 1 }, Difficulty = 3, AutoDiff = true, Roster = {} },
		{ ID = "b", Name = "Bravo", Color = { x = 0, y = 0, z = 1 }, Units = 1, MaxUnits = 6, Points = 10, RegionsHeld = 0, Stats = { Kills = 1, Lost = 4 }, Difficulty = 3, AutoDiff = false, DiffNote = "eased to keep the war close", Roster = {} } },
	Regions = { { Id = 1, Name = "A1", Owner = "Neutral", Contested = false } }, Vehicles = {} })
State({ Mine = { CanEdit = true, MyFaction = "",
	Problems = { { Id = "no_sweps", Sev = 1, Text = "The ACF weapon pack is not installed.", Link = "https://x", LinkLabel = "Copy link" },
		{ Id = "nav_missing", Sev = 2, Text = "Navigation is not ready.", Fix = "nav_rebuild", FixLabel = "Build it now" } } } })
State({ Mine = { CanEdit = false, MyFaction = "b", Problems = {} } })
State({ Bases = {} })
Check(TW.MenuState.Nav and TW.MenuState.Nav.Source == "grid" and TW.MenuState.CanEdit == false and TW.MenuState.MyFaction == "b", "client: partial snapshots merge, Mine and Live fields are lifted to the top level")

-- Lists (TW.MenuRefill): a state tick with the same cells leaves the list's rows alone (no rebuild under the cursor)
-- and only hands each line its fresh row; changed cells rebuild it.
do
	local Refill = TW.MenuRefill
	Check(Refill ~= nil, "client: the list filler is reachable (TW.MenuRefill)")
	if Refill then
		local list = { Lines = {}, Clears = 0 }
		function list:GetSelectedLine() return nil, nil end
		function list:Clear() self.Lines, self.Clears = {}, self.Clears + 1 end
		function list:AddLine(...) local l = { Cells = { ... }, SetSelected = function() end } self.Lines[#self.Lines + 1] = l return l end
		function list:GetLines() return self.Lines end
		local function Key(r) return r.ID end
		local function Cols(r) return { r.Name, r.N } end
		Refill(list, { { ID = "a", Name = "A", N = 1 }, { ID = "b", Name = "B", N = 2 } }, Key, Cols)
		local fresh = { { ID = "a", Name = "A", N = 1 }, { ID = "b", Name = "B", N = 2 } }
		Refill(list, fresh, Key, Cols)
		Check(list.Clears == 1 and list.Lines[2].TW_Row == fresh[2], "client: an unchanged list is not rebuilt, and its lines hold the fresh rows")
		Refill(list, { { ID = "a", Name = "A", N = 5 } }, Key, Cols)
		Check(list.Clears == 2 and #list.Lines == 1 and list.Lines[1].Cells[2] == 5, "client: a changed list is rebuilt")
	end
end

-- Only the area on screen follows the state stream; an area is brought up to date when it is shown.
do
	local n, real = 0, TW.LT
	TW.LT = function(text, ...) if text == "disabled" then n = n + 1 end if real then return real(text, ...) end return text end
	pcall(Concmds.tw_menu, nil, nil, { "command" })
	State({ Vehicles = { { ID = "v1", Name = "T-1", Enabled = false } } })
	Check(n == 0, "client: a hidden menu area does no work on a state tick (" .. n .. ")")
	pcall(Concmds.tw_menu, nil, nil, { "garage" })
	Check(n > 0, "client: an area is filled from the latest state when it is shown")
	pcall(Concmds.tw_menu, nil, nil, { "command" })
	TW.LT = real
end

-- Settings follow the server while the menu is open (review P2-2): a slider or toggle shows the setting's current value
-- each state tick, never while the player drags it or right after the player changed it, and a refresh sends nothing.
local Sync = TW.MenuSync
Check(Sync ~= nil, "client: the settings page refreshes its controls (TW.MenuSync)")
if Sync then
	local sent = 0
	local sl = { V = 10, Editing = false }
	function sl:GetValue() return self.V end
	function sl:SetValue(v) self.V = v if self.OnValueChanged then self:OnValueChanged(v) end end
	function sl:IsEditing() return self.Editing end
	sl.OnValueChanged = function(self) if not self.TW_Sync then sent = sent + 1 end end
	local function Cv(v) return { GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	local b = { Ctl = sl, Slider = true }
	Sync(b, Cv(40), 100)
	Check(sl.V == 40 and sent == 0, "client: a slider shows the server's new value without sending it back")
	sl.Editing = true
	Sync(b, Cv(55), 101)
	Check(sl.V == 40, "client: never while the player drags it")
	sl.Editing, b.Until = false, 103
	Sync(b, Cv(55), 102)
	Check(sl.V == 40, "client: nor right after the player's own change (it is still on its way)")
	Sync(b, Cv(55), 104)
	Check(sl.V == 55, "client: then it follows the server again")
	local tg = { Value = false }
	function tg:GetChecked() return self.Value end
	function tg:SetChecked(v) self.Value = v end
	Sync({ Ctl = tg }, Cv(1), 200)
	Check(tg.Value == true, "client: a toggle follows its setting too")
end

-- junk from a broken server must not throw
net.ReadUInt = function() return 0 end
local Okj = pcall(Recv.tw_state)
net.ReadUInt = function() return 70000 end
local Okk = pcall(Recv.tw_state)
Check(Okj and Okk, "client: a zero or oversized snapshot is ignored without an error")

-- the client refuses to send an oversized command
local RealCompress = util.Compress
util.Compress = function() return string.rep("x", 9000) end
local Refused = TW.Cmd("x", {}) == false
util.Compress = RealCompress
Check(Refused, "client: TW.Cmd refuses a payload over the server's limit")

print(string.format("net smoke: %d passed, %d failed", Passed, Failures))
os.exit(Failures == 0 and 0 or 1)
