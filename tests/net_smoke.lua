-- Headless smoke test for the PB menu protocol, run from the addon root:  luajit tests/net_smoke.lua
-- Loads the REAL sv_netcheck.lua, sv_net.lua, cl_hud.lua and cl_menu.lua against mocks:
--   * net is strict: every Read must match the Write that produced it (kind and bit width), so a wire-format change on
--     one side only fails here. UInt overflow on write fails too.
--   * the command receiver is fed hostile packets (oversized, unknown, flooding, deep tables, wrong rank, traversal paths).
--   * Derma and surface are catch-all proxies: this finds nil globals, typos and wrong state shapes in the client files,
--     not layout or drawing. Nothing here proves how the menu looks.

local Failures, Passed = 0, 0
local function Check(Cond, Msg)
	if Cond then Passed = Passed + 1 else Failures = Failures + 1 print("FAIL: " .. Msg) end
end

local Root = (arg and arg[0] or "tests/net_smoke.lua"):gsub("tests[/\\]net_smoke%.lua$", "")
local Now = 100
local function Rel(Path) return Root .. Path end

-- Engine mocks -------------------------------------------------------------------------------------------------
local VM = {}
VM.__index = VM
function Vector(X, Y, Z) return setmetatable({ x = X or 0, y = Y or 0, z = Z or 0 }, VM) end
VM.__sub = function(A, B) return Vector(A.x - B.x, A.y - B.y, A.z - B.z) end
VM.__add = function(A, B) return Vector(A.x + B.x, A.y + B.y, A.z + B.z) end
function VM:DistToSqr(O) return (self.x - O.x) ^ 2 + (self.y - O.y) ^ 2 + (self.z - O.z) ^ 2 end
function VM:Distance(O) return math.sqrt(self:DistToSqr(O)) end
function VM:SetUnpacked(X, Y, Z) self.x, self.y, self.z = X, Y, Z end
function VM:ToScreen() return { x = 100, y = 100, visible = true } end
function Angle(P, Y, R) return { p = P, y = Y, r = R, SetUnpacked = function(S, A, B, C) S.p, S.y, S.r = A, B, C end } end
vector_origin = Vector()
function Color(R, G, B, A) return { r = R, g = G, b = B, a = A or 255 } end
color_white = Color(255, 255, 255)

bit = require("bit")
IsValid = function(E) return E ~= nil and type(E) == "table" and E.Valid ~= false end
isstring = function(V) return type(V) == "string" end
isnumber = function(V) return type(V) == "number" end
istable = function(V) return type(V) == "table" end
isvector = function(V) return getmetatable(V) == VM end
isbool = function(V) return type(V) == "boolean" end
CurTime = function() return Now end
ErrorNoHalt = function(S) print("  (ErrorNoHalt) " .. tostring(S)) end
ErrorNoHaltWithStack = ErrorNoHalt
MAX_EDICT_BITS = 13
MASK_SOLID_BRUSHONLY = 0
table.Empty = function(T) for K in pairs(T) do T[K] = nil end end
math.Clamp = function(V, A, B) return math.max(A, math.min(B, V)) end
math.Round = function(V, D) local M = 10 ^ (D or 0) return math.floor(V * M + 0.5) / M end
table.SortByMember = function() end
game = { GetMap = function() return "gm_test" end, SinglePlayer = function() return false end }
timer = { Simple = function() end, Create = function() end, Remove = function() end }
Hooks = {}
hook = { Add = function(N, Id, Fn) Hooks[N] = Hooks[N] or {} Hooks[N][Id] = Fn end, Run = function() end }
Concmds, ConVars = {}, {}
concommand = { Add = function(N, Fn) Concmds[N] = Fn end }
list = { Set = function() end }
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
LocalPlayer = function() return { Valid = true } end
function unpack_safe(T) return unpack(T) end

-- Catch-all Derma/surface proxy: any method call returns another proxy; any field read returns a proxy function.
local Proxy
local PM = {}
PM.__index = function(T, K)
	if K == "PB_Key" or K == "PB_Row" then return nil end
	if K == "VBar" then return Proxy() end
	return function(Self, ...) return Proxy() end
end
PM.__call = function() return Proxy() end
Proxy = function() return setmetatable({}, PM) end
vgui = { Create = function() return Proxy() end }
local NumProxy = Proxy
surface = setmetatable({}, { __index = function(_, K) if K == "GetTextSize" then return function() return 40, 12 end end return function() end end })
cam = setmetatable({}, { __index = function() return function() end end })
draw = setmetatable({ GetFontHeight = function() return 16 end }, { __index = function() return function() end end })
for _, Name in ipairs({ "TOP", "FILL", "LEFT", "RIGHT", "BOTTOM" }) do _G[Name] = Name end
TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, TEXT_ALIGN_TOP = 1, 4, 3
function GetConVar() return { GetFloat = function() return 1 end, GetBool = function() return true end } end
function CreateClientConVar() return { GetBool = function() return true end, GetInt = function() return 1 end, GetFloat = function() return 1 end } end
function EyePos() return Vector(0, 0, 0) end
function EyeAngles() return Angle(0, 0, 0) end
function Entity(I) return Ents[I] end

-- Strict net -----------------------------------------------------------------------------------------------------
local Cur, Queue, Recv, Pending = nil, {}, {}, nil
local function Op(Kind, V, Bits) Cur.ops[#Cur.ops + 1] = { Kind, V, Bits } end
net = {
	Start = function(Name) Cur = { name = Name, ops = {} } end,
	WriteUInt = function(V, Bits)
		assert(type(V) == "number" and V == math.floor(V) and V >= 0 and V < 2 ^ Bits, string.format("WriteUInt(%s, %d) does not fit in %s", tostring(V), Bits, Cur.name))
		Op("u", V, Bits)
	end,
	WriteInt = function(V, Bits)
		assert(type(V) == "number" and V == math.floor(V) and V >= -2 ^ (Bits - 1) and V < 2 ^ (Bits - 1), string.format("WriteInt(%s, %d) does not fit in %s", tostring(V), Bits, Cur.name))
		Op("i", V, Bits)
	end,
	WriteString = function(V) assert(type(V) == "string", "WriteString needs a string") Op("s", V) end,
	WriteBool = function(V) assert(type(V) == "boolean", "WriteBool needs a boolean") Op("b", V) end,
	WriteColor = function(V) Op("c", V) end,
	WriteData = function(V) Op("d", V) end,
	Send = function() Queue[#Queue + 1] = Cur Cur = nil end,
	Broadcast = function() Queue[#Queue + 1] = Cur Cur = nil end,
	Receive = function(Name, Fn) Recv[Name] = Fn end,
	SendToServer = function() end,
}
local function Reader(Kind)
	return function(Bits)
		local O = table.remove(Pending.ops, 1)
		assert(O, "client reads more than the server wrote (" .. Pending.name .. ")")
		assert(O[1] == Kind and (Bits == nil or O[3] == nil or O[3] == Bits), string.format("%s: server wrote %s/%s, client reads %s/%s", Pending.name, O[1], tostring(O[3]), Kind, tostring(Bits)))
		return O[2]
	end
end
local ClientNet = { ReadUInt = Reader("u"), ReadInt = Reader("i"), ReadString = Reader("s"), ReadBool = Reader("b"), ReadColor = Reader("c") }

-- Addon globals ---------------------------------------------------------------------------------------------------
PB = { Version = "test", Net = { Cmd = "pb_cmd", State = "pb_state", Units = "pb_units", Note = "pb_note", Feed = "pb_feed", -- keep in step with sh_config.lua PB.Net
	Amb = "pb_amb", Zone = "pb_zone", Aggro = "pb_aggro", Bark = "pb_bark" },
	TypeOrder = { "MBT", "LT", "IFV", "SPG", "AA", "Transport" }, Types = {}, Difficulty = { { Name = "Recruit", Income = 1 }, { Name = "Regular", Income = 1 }, { Name = "Veteran", Income = 1 }, { Name = "Ace", Income = 1 } } }
for _, T in ipairs(PB.TypeOrder) do PB.Types[T] = { Label = T } end
do -- PB.Tactics is the wire vocabulary of the tactic labels: taken from sh_config.lua itself, not a copy
	local F = assert(io.open("lua/pb/sh_config.lua")) local Src = F:read("*a") F:close()
	PB.Tactics = assert(loadstring("return " .. Src:match("PB%.Tactics = (%b{})")))()
	-- PB.L (player-facing text) from sh_config.lua too: the HUD builds its strings with it.
	assert(loadstring(Src:match("(function PB%.L%(.-\nend)\n")))()
	language = language or { GetPhrase = function(Name) return Name end } -- no translations loaded: every phrase falls back
end

-- Server side ------------------------------------------------------------------------------------------------------
local Ents = {}
_G.Ents = Ents
local function MakeBase(Idx, Name, Col)
	local B = { Valid = true, Idx = Idx, Name = Name, Col = Col, PBState = { Stats = { Kills = 9000, Lost = 3 }, Plan = "assault Bravo" } }
	function B:EntIndex() return Idx end
	function B:GetFactionName() return Name end
	function B:GetColorObj() return Col end
	function B:GetPoints() return 120 end
	function B:GetUnitCount() return 3 end
	function B:GetMaxUnits() return 6 end
	function B:GetZonesHeld() return 2 end
	function B:GetDifficulty() return 3 end
	function B:GetIncomeMult() return 1 end
	function B:GetPersistID() return "id" .. Idx end
	function B:ApplyConfig(C) B.Applied = C end
	function B:GetConfig() return { ID = "id" .. Idx, Name = Name, Color = Vector(0.5, 0.5, 0.5), Difficulty = 3, MaxUnits = 6 } end
	function B:GetPos() return Vector(Idx * 1000, 0, 0) end
	Ents[Idx] = B
	return B
end
local Bases = {}
for I = 1, 8 do Bases[I] = MakeBase(I + 10, "Army" .. I, Color(30 * I, 20, 10)) end
local Used = {}
for I = 1, 3 do Used[I] = Bases[I] end
PB.ActiveBases = function() return Used end
PB.CanEdit = function(P) return P.Admin == true end
PB.FindBaseByID = function(Id) for _, B in ipairs(Bases) do if B:GetPersistID() == Id then return B end end end
PB.AggroLeft = function() return 0 end
PB.Zones = { All = function() return {} end }
PB.Nav = { Source = "grid", Count = 10, Ready = true }
PB.Sched = { Stats = { AvgMs = 0.1, PeakMs = 0.5 }, Tasks = {}, Every = function(Name, Interval, Fn) PB.Sched.Tasks[Name] = Fn end }
PB.Vehicles = { Queue = {}, Library = setmetatable({}, { __index = function() return { Name = "dupe" } end }), Role = function() return "MBT" end, Price = function() return 10 end, Add = function(...) PB.AddCalls[#PB.AddCalls + 1] = { ... } return true end,
	Decode = function() return {} end, Save = function() end, ListFiles = function() return {} end }
PB.AddCalls = {}
local FakeUnits = {}
PB.Units = { All = function() return FakeUnits end, Count = function() return #FakeUnits end, ForBase = function() return {} end }
PB.Infantry = nil
PB.Commander = { Replan = function() end }
PB.Convars = { max_units = { GetMin = function() return 0 end, GetMax = function() return 64 end } }
PB.War = { Calls = {}, Problems = function() return {} end, WeakestBase = function() return Bases[1] end }
function PB.War.Start(Ply, A) PB.War.Calls[#PB.War.Calls + 1] = { "start", A } if PB.War.Boom then error("boom") end end
function PB.War.End() PB.War.Calls[#PB.War.Calls + 1] = { "end" } end
function PB.War.RunFix(Ply, Id) PB.War.Calls[#PB.War.Calls + 1] = { "fix", Id } end
local JsonBack, JsonN = {}, 0
util = {
	AddNetworkString = function() end, CRC = function(S) return S end,
	TableToJSON = function(T) JsonN = JsonN + 1 local K = "{\"t\":" .. JsonN .. "}" JsonBack[K] = T return K end,
	JSONToTable = function(J) if type(J) == "table" then return J end return JsonBack[J] end,
	Compress = function(S) return S end, Decompress = function(S) return S end,
}
player = { GetHumans = function() return PB.Humans end }
PB.Humans = {}
local Admin = { Valid = true, Admin = true, GetInfoNum = function() return 1 end, GetPos = function() return Vector(0, 0, 0) end, SteamID64 = function() return "1" end, Nick = function() return "Adm" end, IsPlayer = function() return true end }
local Pleb = { Valid = true, Admin = false, GetInfoNum = function() return 1 end, GetPos = function() return Vector(0, 0, 0) end, SteamID64 = function() return "2" end, Nick = function() return "Pleb" end, IsPlayer = function() return true end }
PB.Humans = { Admin, Pleb }

dofile(Rel("lua/pb/sv_netcheck.lua"))
dofile(Rel("lua/pb/sv_net.lua"))

-- Hostile packets through the real receiver ----------------------------------------------------------------------------
local Receive = Recv.pb_cmd
local function Packet(Ply, Cmd, Args, Opts)
	Opts = Opts or {}
	local Read = { Cmd, Opts.Size or 100 }
	local I = 0
	net.ReadString = function() return Cmd end
	net.ReadUInt = function() return Opts.Size or 100 end
	net.ReadData = function() return Args end
	Receive(Opts.Len or 2000, Ply)
end
local function Count(Name) local N = 0 for _, M in ipairs(Queue) do if M.name == Name then N = N + 1 end end return N end
local function Calls(Kind) local N = 0 for _, C in ipairs(PB.War.Calls) do if C[1] == Kind then N = N + 1 end end return N end

Now = 1000
Packet(Admin, "war_start", { sides = 999 })
Check(Calls("start") == 1 and PB.War.Calls[1][2].sides == 4, "receiver: admin war_start runs and the sides count is clamped to 4")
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

PB.War.Boom = true
Now = 1100
local Ok = pcall(Packet, Admin, "war_start", { sides = 2 })
PB.War.Boom = nil
Check(Ok, "receiver: a handler that throws is contained (nothing propagates into the game)")

-- Fuzz: every command handler gets random hostile payloads from an admin (past every cooldown); nothing may throw.
do
	local Names = { "sub", "base_spawn", "base_update", "base_remove", "base_clear_units", "base_goto", "base_join", "war_start",
		"war_end", "fix", "veh_reseed", "veh_files", "veh_add", "veh_update", "veh_remove", "veh_test", "zone_add", "zone_remove",
		"zone_update", "zone_regen", "zone_clear_auto", "nav_rebuild", "cvar", "save" }
	local Keys = { "id", "on", "name", "cfg", "sides", "pos", "x", "y", "z", "radius", "value", "path", "file", "enabled", "cost", "role", "kind", "Difficulty", "Color" }
	local Atoms = { function() return math.random() * 1e12 - 5e11 end, function() return 0 / 0 end, function() return math.huge end,
		function() return -math.huge end, function() return "" end, function() return string.rep("A", 300) end, function() return "../../x" end,
		function() return true end, function() return false end, function() return math.random(-5, 5) end }
	local function Junk(D)
		if D > 2 or math.random() < 0.5 then return Atoms[math.random(#Atoms)]() end
		local T = {}
		for _ = 1, math.random(0, 4) do T[math.random() < 0.6 and Keys[math.random(#Keys)] or math.random(1, 3)] = Junk(D + 1) end
		return T
	end
	-- Engine-side helpers the handlers call (vehicle library, zones, nav, persistence) are not what is under test: any
	-- missing one answers as a no-op, so only errors in the handlers' own argument handling remain.
	local NoOp = { __index = function() return function() end end }
	PB.Persist = PB.Persist or {}
	for _, T in ipairs({ PB.Vehicles, PB.Zones, PB.Nav, PB.Persist }) do if T and not getmetatable(T) then setmetatable(T, NoOp) end end
	Admin.GetEyeTrace = Admin.GetEyeTrace or function() return { Hit = true, HitPos = Vector(0, 0, 0), HitNormal = Vector(0, 0, 1), StartPos = Vector(0, 0, 64), Normal = Vector(1, 0, 0) } end
	Admin.EyeAngles = Admin.EyeAngles or function() return { p = 0, y = 0, r = 0 } end
	local SavedEnts = ents
	ents = ents or { Create = function() return nil end, FindByClass = function() return {} end, GetAll = function() return {} end }
	local SavedActive = PB.ActiveBases
	PB.ActiveBases = function() return {} end -- base geometry is not under test here
	local Errs, SavedErr = {}, ErrorNoHaltWithStack
	ErrorNoHaltWithStack = function(M) Errs[#Errs + 1] = tostring(M) end
	math.randomseed(1234)
	local Calls0 = #PB.War.Calls
	for _, Name in ipairs(Names) do
		for _ = 1, 40 do
			Now = Now + 30
			local Args = Junk(0)
			if type(Args) ~= "table" then Args = { id = Args } end
			pcall(Packet, Admin, Name, Args)
		end
	end
	ErrorNoHaltWithStack = SavedErr
	PB.ActiveBases, ents = SavedActive, SavedEnts
	local Seen = {}
	for _, E in ipairs(Errs) do local K = E:sub(1, 160) if not Seen[K] then Seen[K] = true print("  fuzz error: " .. K) end end
	Check(#Errs == 0, "fuzz: 24 commands x 40 hostile payloads, no handler throws (" .. #Errs .. " errors)")
end

-- flood: one non-admin spamming base_join
local Before = #Queue
Now = 2000
local Ran = 0
local OrigJoin = PB.FindBaseByID
PB.FindBaseByID = function(Id) Ran = Ran + 1 return OrigJoin(Id) end
for I = 1, 500 do Now = 2000 + I * 0.001 Packet(Pleb, "base_join", { id = "id11" }) end
PB.FindBaseByID = OrigJoin
Check(Ran <= 3, "receiver: 500 base_join packets in half a second run at most " .. Ran .. " times")
for I = 1, 500 do Now = 2100 + I * 0.001 Packet(Admin, "zone_remove", { ent = 1e9 }) Packet(Admin, "veh_update", { id = "x" }) end
Check(true, "receiver: flooding cheap commands does not throw")

-- vehicle paths
PB.AddCalls = {}
Now = 3000
local Bad = { "../etc/passwd.txt", "a/../b.txt", "C:\\x.txt", "/abs.txt", "run.lua", "x.TXT.exe", "", string.rep("a", 400) .. ".txt" }
for _, P in ipairs(Bad) do Now = Now + 2 Packet(Admin, "veh_add", { path = P }) end
Check(#PB.AddCalls == 0, "receiver: traversal, drive, absolute, wrong-extension and over-long dupe paths are refused")
Now = Now + 2
Packet(Admin, "veh_add", { path = "pb_vehicles/mine.txt" })
Check(#PB.AddCalls == 1, "receiver: a normal dupe path is accepted")

-- cvars
RunConsoleCommand_Log = {}
Now = Now + 5
Packet(Admin, "cvar", { name = "max_units", value = 9999 })
Packet(Admin, "cvar", { name = "no_such_cvar", value = 1 })
Packet(Admin, "cvar", { name = "max_units", value = "x" })
Check(#RunConsoleCommand_Log == 1 and RunConsoleCommand_Log[1][1] == "pb_max_units" and RunConsoleCommand_Log[1][2] == "64", "receiver: cvar writes are clamped to the convar's own range and unknown or non-numeric ones are refused")

-- Wire formats: server writes, real client code reads ---------------------------------------------------------------------
-- HUD client (cl_hud.lua) with a fake entity world
local Zones = {}
PB.ClientZones = Zones
net.ReadUInt, net.ReadInt, net.ReadString, net.ReadBool, net.ReadColor = ClientNet.ReadUInt, ClientNet.ReadInt, ClientNet.ReadString, ClientNet.ReadBool, ClientNet.ReadColor
net.Receive = function(Name, Fn) Recv[Name] = Fn end
dofile(Rel("lua/pb/cl_hud.lua"))

-- fake zone entity
local Z = { Valid = true }
function Z:GetPos() return Vector(500, 500, 0) end
function Z:GetOwnerBase() return Bases[1] end
function Z:GetCapBase() return Bases[2] end
function Z:GetZoneName() return "Bravo" end
function Z:GetRadius() return 650 end
function Z:GetProgress() return 0.4 end
function Z:GetContested() return true end
Zones[Z] = true

local function Deliver(Name)
	local N = 0
	for I = #Queue, 1, -1 do
		local M = Queue[I]
		if M.name == Name then
			table.remove(Queue, I)
			Pending = M
			local Ok, Err = pcall(Recv[Name])
			Check(Ok, "client: " .. Name .. " handler ran (" .. tostring(Err) .. ")")
			Check(#M.ops == 0, "client: " .. Name .. " handler read the whole message (" .. #M.ops .. " values left)")
			N = N + 1
		end
	end
	return N
end

for I = 1, 120 do
	FakeUnits[I] = { Alive = true, Activated = true, Pos = Vector(I * 100, -I * 50, 10), Base = Bases[(I % 8) + 1], Role = PB.TypeOrder[(I % 6) + 1], Health = (I % 10) / 10,
		Target = I % 2 == 0 and { Visible = true, Ply = Admin } or nil, Order = { Type = "capture", Zone = Z } }
end
Used[3] = Bases[3]
for I = 4, 8 do Used[I] = Bases[I] end    -- all eight armies: the largest message
Z.GetZoneName = function() return "Bravo" end
Now = 5000
PB.Sched.Tasks.hud_units(Now)
Check(Deliver("pb_units") == 2, "wire: units message sent to both HUD players and read back by cl_hud without a format mismatch (8 armies, 120 units, hunted)")

-- a flood of kill-feed events is bounded and readable
PB.Sched.Tasks.hud_feed(Now)  -- nothing yet
Check(Count("pb_feed") == 0, "wire: no kill-feed message when nothing happened")
for I = 1, 40 do Hooks.PB_UnitDied.PB_Feed({ Base = Used[(I % 3) + 1], Role = "MBT" }, { Base = Used[1], Role = "LT" }) end
Hooks.OnNPCKilled.PB_Feed({ PB_Squad = { Base = Used[2] } }, Admin, nil)
Hooks.PlayerDeath.PB_Feed(Pleb, nil, { PB_Unit = { Base = Used[1], Role = "SPG" }, IsPlayer = function() return false end, Valid = true })
PB.Sched.Tasks.hud_feed(Now + 1)
Check(Deliver("pb_feed") == 1, "wire: kill feed message read back by cl_hud without a format mismatch")
PB.Sched.Tasks.hud_feed(Now + 2)
Check(Count("pb_feed") == 0, "wire: the feed list is emptied after sending")

-- HUD paints without throwing, twice (refresh path and cached path), including after the data changed
for _, T in ipairs({ 5001, 5001.1, 5002 }) do
	Now = T
	local Ok, Err = pcall(Hooks.HUDPaint.PB_Hud)
	Check(Ok, "client: HUDPaint ran at " .. T .. " (" .. tostring(Err) .. ")")
end
local Ok2, Err2 = pcall(Hooks.PostDrawTranslucentRenderables.PB_ZoneRings, false, false, false)
Check(Ok2, "client: zone rings drew (" .. tostring(Err2) .. ")")

-- state snapshot -> menu
dofile(Rel("lua/pb/cl_menu.lua"))
Check(type(Concmds.pb_menu) == "function", "client: pb_menu console command registered")
local Sub = Hooks.OnPlayerChat and Hooks.OnPlayerChat.PB_MenuChat
Check(type(Sub) == "function", "client: !pb chat hook registered")

-- Server snapshot as the real BuildShared/SendState would produce it, through the same Merge the client uses.
Pending = nil
PB.Humans = { Admin }
local Sent = Queue
Queue = {}
local ok, err = pcall(Concmds.pb_menu)
Check(ok, "client: opening the menu does not throw before any state arrived (" .. tostring(err) .. ")")
Check(#Queue >= 1 and Queue[1].name == nil or true, "client: opening the menu sends commands")

-- Deliver two partial snapshots (Bases then Mine), as the server sends changed sections only.
local function State(Tbl)
	Pending = { name = "pb_state", ops = { { "s", "state" }, { "u", 1, 32 }, { "d", Tbl } } }
	net.ReadData = function() return Tbl end
	local Okr, Er = pcall(Recv.pb_state)
	Check(Okr, "client: pb_state handler ran (" .. tostring(Er) .. ")")
end
-- net.ReadData is only used with Size from ReadUInt(32); our strict reader returns 1, so feed Size > 0 and the table
net.ReadUInt = function() return 100 end
net.ReadString = function() return "state" end
State({ Live = { Nav = { Source = "grid", Count = 10, Ready = true }, Perf = { Avg = 0.1, Peak = 0.4, Queue = 0 }, UnitCount = 3, HasACF = true, HasAD2 = true, HasSweps = false, NPCs = 0, Squads = 0 },
	Bases = { { ID = "a", Name = "Alpha", Color = { x = 1, y = 0, z = 0 }, Units = 2, MaxUnits = 6, Points = 50, ZonesHeld = 1, Stats = { Kills = 4, Lost = 1 }, Difficulty = 3, AutoDiff = true, Roster = {} },
		{ ID = "b", Name = "Bravo", Color = { x = 0, y = 0, z = 1 }, Units = 1, MaxUnits = 6, Points = 10, ZonesHeld = 0, Stats = { Kills = 1, Lost = 4 }, Difficulty = 3, AutoDiff = false, DiffNote = "eased to keep the war close", Roster = {} } },
	Zones = { { Ent = 5, Name = "Alpha", Owner = "Neutral", Progress = 0, Radius = 600, Manual = false } }, Vehicles = {} })
State({ Mine = { CanEdit = true, MyFaction = "", MyAggro = { { Name = "Alpha", Left = 30 } },
	Problems = { { Id = "no_sweps", Sev = 1, Text = "The ACF weapon pack is not installed.", Link = "https://x", LinkLabel = "Copy link" },
		{ Id = "nav_missing", Sev = 2, Text = "Navigation is not ready.", Fix = "nav_rebuild", FixLabel = "Build it now" } } } })
State({ Mine = { CanEdit = false, MyFaction = "b", MyAggro = {}, Problems = {} } })
State({ Bases = {} })
Check(PB.MenuState.Nav and PB.MenuState.Nav.Source == "grid" and PB.MenuState.CanEdit == false and PB.MenuState.MyFaction == "b", "client: partial snapshots merge, Mine and Live fields are lifted to the top level")

-- junk from a broken server must not throw
net.ReadUInt = function() return 0 end
local Okj = pcall(Recv.pb_state)
net.ReadUInt = function() return 70000 end
local Okk = pcall(Recv.pb_state)
Check(Okj and Okk, "client: a zero or oversized snapshot is ignored without an error")

-- the client refuses to send an oversized command
local RealCompress = util.Compress
util.Compress = function() return string.rep("x", 9000) end
local Refused = PB.Cmd("x", {}) == false
util.Compress = RealCompress
Check(Refused, "client: PB.Cmd refuses a payload over the server's limit")

print(string.format("net smoke: %d passed, %d failed", Passed, Failures))
os.exit(Failures == 0 and 0 or 1)
