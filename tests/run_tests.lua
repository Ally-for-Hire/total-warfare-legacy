-- Headless tests for PB's pure logic (pathfinding, capture simulation) under plain LuaJIT.
-- Run from the addon root:  luajit tests/run_tests.lua
-- GMod APIs are mocked just far enough to load sv_scheduler.lua, sv_nav.lua and sv_zones.lua.

local Failures, Passed = 0, 0
local function Check(Cond, Msg)
	if Cond then Passed = Passed + 1 else Failures = Failures + 1 print("FAIL: " .. Msg) end
end

-- Minimal Vector / Angle ------------------------------------------------------------------------
local VMeta = {}
VMeta.__index = VMeta
function Vector(X, Y, Z) return setmetatable({ x = X or 0, y = Y or 0, z = Z or 0 }, VMeta) end
VMeta.__add = function(A, B) return Vector(A.x + B.x, A.y + B.y, A.z + B.z) end
VMeta.__sub = function(A, B) return Vector(A.x - B.x, A.y - B.y, A.z - B.z) end
VMeta.__mul = function(A, B)
	if type(A) == "number" then A, B = B, A end
	if type(B) == "number" then return Vector(A.x * B, A.y * B, A.z * B) end
	return Vector(A.x * B.x, A.y * B.y, A.z * B.z)
end
VMeta.__div = function(A, B) return Vector(A.x / B, A.y / B, A.z / B) end
VMeta.__eq = function(A, B) return A.x == B.x and A.y == B.y and A.z == B.z end
function VMeta:Length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
function VMeta:DistToSqr(O) return (self.x - O.x) ^ 2 + (self.y - O.y) ^ 2 + (self.z - O.z) ^ 2 end
function VMeta:Distance(O) return math.sqrt(self:DistToSqr(O)) end
function VMeta:Dot(O) return self.x * O.x + self.y * O.y + self.z * O.z end
function VMeta:Add(O) self.x, self.y, self.z = self.x + O.x, self.y + O.y, self.z + O.z end
function VMeta:Div(N) self.x, self.y, self.z = self.x / N, self.y / N, self.z / N end
vector_origin = Vector()

-- Mocked GMod environment -----------------------------------------------------------------------
local Hooks, Now = {}, 0
hook = {
	Add = function(Name, Id, Fn) Hooks[Name] = Hooks[Name] or {} Hooks[Name][Id] = Fn end,
	Run = function(Name, ...) for _, Fn in pairs(Hooks[Name] or {}) do local R = Fn(...) if R ~= nil then return R end end end,
}
timer = { Simple = function() end, Create = function() end, Remove = function() end }
concommand = { Add = function() end }
CurTime = function() return Now end
SysTime = os.clock
IsValid = function(E) return E ~= nil and E ~= NULL and (type(E) ~= "table" or E.Valid ~= false) end
NULL = setmetatable({ Valid = false }, {})
ErrorNoHalt = print
ErrorNoHaltWithStack = print
navmesh = nil
file = { Exists = function() return false end }
game = { GetMap = function() return "test" end }
util = {}
bit = require("bit")
player = { GetAll = function() return {} end }
math.Rand = function(A, B) return A + (B - A) * math.random() end
math.Clamp = function(V, A, B) return math.max(A, math.min(B, V)) end
table.Empty = function(T) for K in pairs(T) do T[K] = nil end end
MASK_SOLID_BRUSHONLY, MASK_PLAYERSOLID_BRUSHONLY, CONTENTS_WATER = 0, 0, 0

local function CV(V) return { GetFloat = function() return V end, GetInt = function() return V end, GetBool = function() return V ~= 0 end } end
PB = { CV = { Enabled = CV(1), BudgetMs = CV(50), CaptureTime = CV(10), ZoneCount = CV(0), ZoneRadius = CV(500) } }
PB.ActiveBases = function() return {} end

local Root = (arg and arg[0] or "tests/run_tests.lua"):gsub("tests[/\\]run_tests%.lua$", "")
dofile(Root .. "lua/pb/sv_scheduler.lua")
dofile(Root .. "lua/pb/sv_nav.lua")
dofile(Root .. "lua/pb/sv_zones.lua")

-- Bundled ACF public dupe packs -----------------------------------------------------------------
isstring = function(V) return type(V) == "string" end
isnumber = function(V) return type(V) == "number" end
istable = function(V) return type(V) == "table" end
do -- load the real type table from sh_config.lua with just enough mocks
	local SavedPB = PB
	FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY, SERVER = 1, 2, 4, false
	CreateConVar = function() return CV(0) end
	PB = {}
	dofile(Root .. "lua/pb/sh_config.lua")
	SavedPB.Types, SavedPB.TypeOrder, SavedPB.NormalizeType, SavedPB.TypeTraits = PB.Types, PB.TypeOrder, PB.NormalizeType, PB.TypeTraits
	PB = SavedPB
end
dofile(Root .. "lua/pb/sv_packs.lua")

local Parsed = PB.Packs.ParseSQL([[
-- comment with 'quote'
INSERT INTO PackData (packid, packname, author, contact) VALUES ('p1', 'Pack One', 'Len', '');
INSERT INTO DupeData (path, name, cost, weight, type, mobility, packid, description) VALUES
('a', 'Tank A', 12.5, 24273.29, 'Light Tank', 'Tracked', 'p1', 'it''s fast, (really)'),
('b', 'Heli', 7, 1.85, 'Fighter', 'Aircraft', 'p1', NULL);
]])
Check(Parsed.PackData and Parsed.PackData[1].author == "Len", "pack row parsed")
local A, B = Parsed.DupeData and Parsed.DupeData[1], Parsed.DupeData and Parsed.DupeData[2]
Check(A and A.description == "it's fast, (really)" and A.cost == 12.5, "escaped quotes, commas and parens inside strings")
Check(B and B.description == nil and B.mobility == "Aircraft", "NULL and second tuple parsed")
Check(PB.NormalizeType("Light Tank") == "LT" and PB.NormalizeType("LT") == "LT" and PB.NormalizeType("Fighter") == nil, "ACF type spellings normalize")

-- Against the real ACF-3 checkout when present (path override: PB_ACF_ROOT env var).
local AcfRoot = os.getenv("PB_ACF_ROOT") or "C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/ACF-3/"
local function ReadReal(Path) local F = io.open(AcfRoot .. Path, "rb") if not F then return end local T = F:read("*a") F:close() return T end
if ReadReal("data_static/acf_public_dupes/schema.txt") then
	local Dirs = {}
	local P = io.popen('dir /b /ad "' .. (AcfRoot .. "data_static/acf_public_dupes"):gsub("/", "\\") .. '" 2>nul')
	for L in P:lines() do Dirs[#Dirs + 1] = L end
	P:close()
	local List = PB.Packs.Scan(ReadReal, function() return Dirs end)
	local Ground, Air, Untyped, Missing = 0, 0, 0, 0
	for _, E in ipairs(List) do
		if E.Mobility == "Aircraft" or E.Mobility == "Other" then Air = Air + 1 -- not ground vehicles (PB lists them disabled)
		elseif E.Type then Ground = Ground + 1 else Untyped = Untyped + 1 print("  untyped: " .. E.File) end
		if not ReadReal(E.File) then Missing = Missing + 1 print("  missing file " .. E.File) end
		Check(E.WeightT < 500, E.Name .. " weight normalized to tonnes (" .. E.WeightT .. ")")
	end
	print(string.format("  real ACF packs: %d dupes, %d typed ground, %d aircraft or other, %d untyped", #List, Ground, Air, Untyped))
	Check(#List >= 10 and Missing == 0, "every bundled pack row points at an existing dupe file")
	Check(Untyped == 0, "every bundled ground dupe has a known ACF type")
else
	print("  (ACF-3 checkout not found; skipped real-pack checks)")
end

local function Tick() Now = Now + 0.015 Hooks.Tick.PB_Scheduler() end

-- Build a 20x20 grid graph with a wall at x = 10 except a gap at y = 18 ---------------------------
local Nav = PB.Nav
local Pos, Adj, Comp, Hash = {}, {}, {}, {}
local function Id(X, Y) return X * 20 + Y + 1 end
for X = 0, 19 do
	for Y = 0, 19 do
		Pos[Id(X, Y)], Adj[Id(X, Y)], Comp[Id(X, Y)] = Vector(X * 400, Y * 400, 0), {}, 1
	end
end
local function Blocked(X) return X == 10 end
for X = 0, 19 do
	for Y = 0, 19 do
		if not (Blocked(X) and Y ~= 18) then
			for _, D in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
				local NX, NY = X + D[1], Y + D[2]
				if NX >= 0 and NX < 20 and NY >= 0 and NY < 20 and not (Blocked(NX) and NY ~= 18) then
					table.insert(Adj[Id(X, Y)], Id(NX, NY))
				end
			end
		end
	end
end
for N = 1, 400 do
	local K = math.floor(Pos[N].x / 512) * 65536 + math.floor(Pos[N].y / 512)
	Hash[K] = Hash[K] or {}
	table.insert(Hash[K], N)
end
Nav.Pos, Nav.Adj, Nav.Comp, Nav.Hash, Nav.Count, Nav.Ready, Nav.PathCache = Pos, Adj, Comp, Hash, 400, true, {}

-- Nearest
Check(Nav.Nearest(Vector(810, 790, 0)) == Id(2, 2), "Nearest picks the closest grid node")
Check(Nav.Nearest(Vector(-5000, -5000, 0)) == Id(0, 0), "Nearest falls back to brute force far outside the hash")

-- Path around the wall
local Result
Nav.Request({}, Vector(0, 0, 0), Vector(7600, 0, 0), nil, function(P) Result = P end)
for _ = 1, 5 do Tick() end
Check(Result ~= nil, "A* returns a path")
if Result then
	local Len, Prev = 0, Vector(0, 0, 0)
	local CrossedAt
	for _, P in ipairs(Result) do
		Len = Len + Prev:Distance(P)
		-- where does this segment cross the wall line x = 4000?
		if (Prev.x - 4000) * (P.x - 4000) <= 0 and Prev.x ~= P.x then
			local T = (4000 - Prev.x) / (P.x - Prev.x)
			CrossedAt = Prev.y + (P.y - Prev.y) * T
		end
		Prev = P
	end
	Check(CrossedAt and math.abs(CrossedAt - 7200) < 1, "path crosses the wall only through the gap (" .. tostring(CrossedAt) .. ")")
	Check(math.abs(Len - (7600 + 2 * 7200)) < 1, "path is shortest (got " .. Len .. ")")
end

-- Avoidance penalty steers a straight route away from a danger point
local Straight, Avoided
Nav.PathCache = {}
for X = 0, 19 do -- remove the wall for this test
	for Y = 0, 19 do
		local L = {}
		for _, D in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
			local NX, NY = X + D[1], Y + D[2]
			if NX >= 0 and NX < 20 and NY >= 0 and NY < 20 then L[#L + 1] = Id(NX, NY) end
		end
		Adj[Id(X, Y)] = L
	end
end
Nav.Request({}, Vector(0, 4000, 0), Vector(7600, 4000, 0), nil, function(P) Straight = P end)
Nav.Request({ 2 }, Vector(0, 4000, 0), Vector(7600, 4000, 0), { { Vector(3800, 4000, 0), 1500 * 1500, 10 } }, function(P) Avoided = P end)
for _ = 1, 5 do Tick() end
local function SegDist(A, B, C)
	local AB, AC = B - A, C - A
	local L = AB:Dot(AB)
	local T = L > 0 and math.Clamp(AC:Dot(AB) / L, 0, 1) or 0
	return (A + AB * T):Distance(C)
end
local function MinDistTo(Path, C)
	local M, Prev = math.huge, Vector(0, 4000, 0)
	for _, P in ipairs(Path or {}) do M = math.min(M, SegDist(Prev, P, C)) Prev = P end
	return M
end
Check(Straight and MinDistTo(Straight, Vector(3800, 4000, 0)) < 500, "unpenalized path goes straight through")
Check(Straight and #Straight <= 4, "Simplify collapses a straight run to ~2500u legs (" .. (Straight and #Straight or 0) .. " waypoints)")
Check(Avoided and MinDistTo(Avoided, Vector(3800, 4000, 0)) >= 1500, "penalized path flanks around the danger radius")

-- Capture simulation ----------------------------------------------------------------------------
local function MockBase(Alliance)
	return { Alliance = Alliance, Held = 0, GetAlliance = function(S) return S.Alliance end, SetZonesHeld = function(S, N) S.Held = N end,
		GetFactionName = function() return "B" end }
end
local BaseA, BaseB, BaseC = MockBase(0), MockBase(0), MockBase(0)
PB.ActiveBases = function() return { BaseA, BaseB, BaseC } end
PB.BasesHostile = function(A, B) if A == B then return false end return A.Alliance == 0 or A.Alliance ~= B.Alliance end
PB.PlayerBase = function() end

local function MockZone(P)
	local Z = { P = P, R = 500, Prog = 0, Owner = NULL, Cap = NULL, Cont = false, Manual = true }
	function Z:GetPos() return self.P end
	function Z:GetRadius() return self.R end
	function Z:GetProgress() return self.Prog end
	function Z:SetProgress(V) self.Prog = V end
	function Z:GetOwnerBase() return self.Owner end
	function Z:SetOwnerBase(B) self.Owner = B end
	function Z:GetCapBase() return self.Cap end
	function Z:SetCapBase(B) self.Cap = B end
	function Z:SetContested(V) self.Cont = V end
	function Z:GetManual() return true end
	function Z:GetZoneName() return "Z" end
	return Z
end
local Zone = MockZone(Vector(0, 0, 0))
PB.Zones.Set[Zone] = true

local UnitsList = {}
PB.Units = { All = function() return UnitsList end }
local Captured
hook.Add("PB_ZoneCaptured", "test", function(Z, B) Captured = B end)

local function Run(Seconds)
	for _ = 1, Seconds do
		Now = Now + 1
		PB.Sched.Tasks.zones_capture.Next = 0
		PB.Sched.Tasks.zones_capture.Fn(Now)
	end
end

UnitsList[1] = { Alive = true, Pos = Vector(100, 0, 0), Base = BaseA }
Run(11)
Check(Zone.Owner == BaseA and Captured == BaseA, "one vehicle captures a neutral zone in capture_time")
Check(BaseA.Held == 1, "zone count reported to the owner base")

UnitsList[2] = { Alive = true, Pos = Vector(-100, 0, 0), Base = BaseB }
local Before = Zone.Prog
Run(3)
Check(Zone.Cont and Zone.Prog == Before and Zone.Owner == BaseA, "two hostile sides contest: progress frozen")

UnitsList[1].Alive = false
Run(11)
Check(Zone.Owner == NULL or Zone.Owner == BaseB, "enemy neutralizes the hold first")
Run(11)
Check(Zone.Owner == BaseB, "then captures it")

-- Allies do not contest each other.
BaseA.Alliance, BaseB.Alliance = 3, 3
UnitsList[1].Alive = true
Run(2)
Check(not Zone.Cont and Zone.Owner == BaseB, "allied bases share a zone without contesting")

-- Exclusion radius: auto generation never places zones inside a base's safe radius.
PB.Zones.Set = {}
local Placed = {}
PB.Zones.Create = function(P) Placed[#Placed + 1] = P end
PB.CV.ZoneCount = CV(5)
local function PosBase(P) local B = MockBase(0) B.GetPos = function() return P end B.GetExclusion = function() return 2500 end return B end
local B1, B2 = PosBase(Vector(0, 0, 0)), PosBase(Vector(7600, 7600, 0))
PB.ActiveBases = function() return { B1, B2 } end
PB.Zones.AutoGenerate()
for _ = 1, 200 do Tick() if not PB.Sched.JobRunning("zones_gen") then break end end
Check(#Placed >= 3, "auto generation places zones (" .. #Placed .. ")")
local Clear = true
for _, P in ipairs(Placed) do
	if P:Distance(B1:GetPos()) < 2500 + 500 or P:Distance(B2:GetPos()) < 2500 + 500 then Clear = false end
end
Check(Clear, "no auto zone inside a base exclusion radius (+ zone radius)")

-- Percentile must work from the very first tick (a hole in the ring made table.sort fail on nil,
-- which killed the probe's sampler timer; found in run t01) ----------------------------------------
PB.Sched.Stats = { AvgMs = 0, PeakMs = 0, Ticks = 0 }
for N = 1, 600 do
	Tick()
	if N == 1 or N == 2 or N == 511 or N == 513 or N == 600 then
		local Ok, P = pcall(PB.Sched.Percentile, 0.99)
		Check(Ok and type(P) == "number", "Percentile returns a number after tick " .. N .. " (" .. tostring(P) .. ")")
	end
end

-- A unit whose baseplate or controller was removed mid-run must die cleanly, not throw "NULL entity"
-- (found by fail-fast in swarm runs sw2-gm_construct and sw2-gm_flatgrass, sv_unit.lua Fast) -----------
dofile(Root .. "lua/pb/sv_unit.lua")
local LiveBase = { GetPos = function() return Vector() end, GetVelocity = function() return Vector() end }
for _, Case in ipairs({ { "baseplate", NULL, {} }, { "controller", LiveBase, NULL } }) do
	local Died = 0
	local Ghost = { Baseplate = Case[2], Ctrl = Case[3], Die = function() Died = Died + 1 end }
	local Ok, Err = pcall(PB.Units.Meta.Fast, Ghost, 0)
	Check(Ok and Died == 1, "Unit:Fast with a removed " .. Case[1] .. " dies cleanly (" .. tostring(Err) .. ")")
end

-- A slow tick must name what made it slow (task 1.3: hitches were unattributed) -------------------------
PB.Sched.Stats = { AvgMs = 0, PeakMs = 0, Ticks = 0 }
PB.Sched.Every("slow_test_task", 1, function() local T0 = os.clock() while os.clock() - T0 < 0.06 do end end)
PB.Sched.Tasks.slow_test_task.Next = 0
Tick()
local Slow = PB.Sched.Stats.Slow
local Entry = Slow and Slow[#Slow]
Check(Entry and Entry.Task == "slow_test_task" and Entry.TaskMs >= 50 and Entry.Ms >= 50,
	"slow tick names its heaviest task (" .. tostring(Entry and Entry.Task) .. ")")
PB.Sched.Tasks.slow_test_task = nil
PB.Sched.Stats.Slow = nil
Tick()
Check(PB.Sched.Stats.Slow == nil, "a fast tick adds no slow entry")

-- Named spans inside a tick appear in the slow-tick record (task 1.8: which part of a task is slow?) ------
PB.Sched.Stats = { AvgMs = 0, PeakMs = 0, Ticks = 0 }
PB.Sched.Every("span_test_task", 1, function()
	local Done = PB.Sched.Span("phase_a")
	local T0 = os.clock() while os.clock() - T0 < 0.04 do end
	Done()
	Done = PB.Sched.Span("phase_b")
	Done()
end)
PB.Sched.Tasks.span_test_task.Next = 0
Tick()
local SpanEntry = PB.Sched.Stats.Slow and PB.Sched.Stats.Slow[#PB.Sched.Stats.Slow]
Check(SpanEntry and SpanEntry.Spans and SpanEntry.Spans.phase_a and SpanEntry.Spans.phase_a >= 35 and SpanEntry.Spans.phase_b ~= nil,
	"slow tick lists named spans with their ms")
PB.Sched.Tasks.span_test_task = nil
PB.Sched.Stats.Slow = nil

-- Pure-Lua AdvDupe2 v5 decoder against the Python oracle (task P4) -----------------------------------------
Angle = Angle or function(P, Y, R) return { p = P, y = Y, r = R } end
local function ReadFile(Path)
	local F = io.open(Path, "rb")
	if not F then return nil end
	local S = F:read("*a")
	F:close()
	return S
end

local IndexText = ReadFile(Root .. "tests/fixtures/index.txt")
if not IndexText then
	print("SKIPPED decoder fixtures: run  python tests/gen_fixtures.py")
else
	dofile(Root .. "lua/pb/sv_dupecodec.lua")
	local Codec = PB.Codec
	local JUNK = { OnDieFunctions = true, ImprovedWeight = true, SolidMod = true, ClassData = true }
	local function Skip(K) return type(K) == "table" or (type(K) == "string" and (K:sub(1, 1) == "_" or JUNK[K] or false)) end
	local function Same(A, B, Path)
		if type(A) ~= type(B) then return false, Path .. ": " .. type(A) .. " vs " .. type(B) end
		if type(A) ~= "table" then
			if A ~= B then return false, Path .. ": " .. tostring(A) .. " vs " .. tostring(B) end
			return true
		end
		for K, V in pairs(B) do
			if not Skip(K) then
				local Ok, Why = Same(A[K], V, Path .. "/" .. tostring(K))
				if not Ok then return false, Why end
			end
		end
		for K in pairs(A) do
			if not Skip(K) and B[K] == nil then return false, Path .. "/" .. tostring(K) .. ": extra key" end
		end
		return true
	end

	local Count = 0
	for Name in IndexText:gmatch("[^\r\n]+") do
		Count = Count + 1
		local Body = ReadFile(Root .. "tests/fixtures/" .. Name .. ".body.bin")
		local Dupe, Err = Codec.Read(Body)
		Check(Dupe ~= nil, Name .. " decodes (" .. tostring(Err) .. ")")
		if Dupe then
			local Oracle = loadfile(Root .. "tests/fixtures/" .. Name .. ".oracle.txt")()
			local Ok, Why = Same(Dupe, Oracle, "dupe")
			Check(Ok, Name .. " matches the Python oracle (" .. tostring(Why) .. ")")
		end
	end
	Check(Count >= 16, "every bundled dupe has fixtures (" .. Count .. ")")

	-- Errors are returned, never thrown, and never accepted as data.
	local Body = ReadFile(Root .. "tests/fixtures/" .. IndexText:match("[^\r\n]+") .. ".body.bin")
	for Label, Bad in pairs({ truncated = Body:sub(1, 100), empty = "", ["bad back-reference"] = "\255\247\9\0\246", ["trailing bytes"] = "\0\0" }) do
		local Ok, Val, Err = pcall(Codec.Read, Bad)
		Check(Ok and Val == nil and type(Err) == "string", "decoder rejects " .. Label .. " without throwing")
	end

	-- Container: magic, revision, info block, payload handed to util.Decompress with a size cap.
	local Raw = ReadFile(Root .. "tests/fixtures/" .. IndexText:match("[^\r\n]+") .. ".raw.bin")
	local Asked
	util.Decompress = function(Payload, Max) Asked = Max return Body end
	local Info, Got = Codec.Parse(Raw)
	Check(Info ~= nil and Got == Body and Asked == Codec.MaxSize and Info.check == "\r\n\t\n", "container parses and requests a capped decompress")
	local NoMagic = Codec.Parse("XXXX" .. Raw:sub(5))
	Check(NoMagic == nil, "container with wrong magic is rejected")
	local Rev4 = Codec.Parse(Raw:sub(1, 4) .. "\4" .. Raw:sub(6))
	Check(Rev4 == nil, "container with an unsupported revision is rejected")
end

-- A vehicle starting on a tiny disconnected island still gets a real route (found on gm_bigcity: 72 components) ---
do
	local Island = 401
	Pos[Island], Adj[Island], Comp[Island] = Vector(-60, -60, 0), {}, 2
	local K = math.floor(-60 / 512) * 65536 + math.floor(-60 / 512)
	Hash[K] = Hash[K] or {}
	table.insert(Hash[K], Island)
	Nav.Count = 401
	Nav.PathCache = {}
	local Got
	Nav.Request({}, Vector(-60, -60, 0), Vector(7600, 0, 0), nil, function(P) Got = P end)
	for _ = 1, 5 do Tick() end
	Check(Got ~= nil and #Got >= 2, "path from a one-node island routes through the goal's component (" .. tostring(Got and #Got) .. " waypoints)")
	table.remove(Hash[K])
	Pos[Island], Adj[Island], Comp[Island] = nil, nil, nil
	Nav.Count, Nav.PathCache = 400, {}
end

-- Adaptive choice (R2): finds the best option, recovers when it fails, resists a flooding reporter -------------
dofile(Root .. "lua/pb/sv_adapt.lua")
do
	local Seed = 12345
	local function Rand() Seed = (Seed * 1103515245 + 12345) % 2147483648 return Seed / 2147483648 end
	local Chance = { good = 0.8, mid = 0.5, bad = 0.2 }
	local Opts = { { Key = "good", Prior = 0.5 }, { Key = "mid", Prior = 0.5 }, { Key = "bad", Prior = 0.5 } }

	local S = PB.Adapt.New({ Rand = Rand })
	local function Run(Sel, N, Src)
		local Picks = {}
		for I = 1, N do
			local K = Sel:Choose("c", Opts)
			Picks[K] = (Picks[K] or 0) + 1
			Sel:Report("c", K, Rand() < Chance[K] and 1 or 0, Src and (Src .. (I % 20)) or "u" .. (I % 20))
		end
		return Picks
	end
	Run(S, 200)
	local P = Run(S, 300)
	Check((P.good or 0) > 150, "adaptive: favours the best option after learning (" .. (P.good or 0) .. "/300)")
	Check((P.bad or 0) > 0 and (P.mid or 0) > 0, "adaptive: still explores the others (floor)")

	Chance.good = 0 -- the favourite starts failing every time
	local Q = Run(S, 250)
	local R2 = Run(S, 150)
	Check((R2.mid or 0) > (R2.good or 0), "adaptive: recovers when the best option fails (mid " .. (R2.mid or 0) .. " vs good " .. (R2.good or 0) .. ")")

	-- A single source flooding fake successes for a bad option cannot make it the favourite.
	local T = PB.Adapt.New({ Rand = Rand })
	Chance.good = 0.8
	Run(T, 300)
	local Counted = 0
	for _ = 1, 500 do if T:Report("c", "bad", 1, "attacker") then Counted = Counted + 1 end end
	Check(Counted <= 5, "adaptive: one source's flood is capped (" .. Counted .. " of 500 counted)")
	local Pk = Run(T, 300)
	Check((Pk.good or 0) > (Pk.bad or 0) * 2, "adaptive: flooded option does not take over (good " .. (Pk.good or 0) .. " vs bad " .. (Pk.bad or 0) .. ")")

	-- Hostile inputs and persistence
	Check(S:Report("c", "good", 0 / 0, "x") == false and S:Report(nil, "good", 1) == false, "adaptive: NaN outcome and nil context are ignored")
	Check(S:Choose("c", {}) == nil and S:Choose("c", { { Key = "only" } }) == "only", "adaptive: empty and single option lists")
	local U = PB.Adapt.New({ Rand = Rand })
	Check(U:Import(S:Export()) and math.abs(U:Estimate("c", "mid", 0.5) - S:Estimate("c", "mid", 0.5)) < 0.01, "adaptive: export then import keeps the estimates")
	Check(U:Import({ c = { good = { 1e308 * 10, 0 }, evil = "x" }, [5] = {} }) == true and U:Estimate("c", "good", 0.5) <= 1, "adaptive: import rejects non-finite and mistyped data")
	local Small = PB.Adapt.New({ MaxContexts = 3 })
	for I = 1, 10 do Small:Report("ctx" .. I, "k", 1, "s") end
	Check(Small.Count == 3, "adaptive: context count is bounded (" .. Small.Count .. ")")
end

-- Infantry anti-armour / anti-air aim (F1): intercept lead, top-attack waypoints, lone-big-unit focus -----------------
dofile(Root .. "lua/pb/sv_infantry_aim.lua")
do
	local Aim = PB.ATAim
	local S = 1900
	local From = Vector(0, 0, 0)
	local P, T = Aim.LeadPoint(From, Vector(3800, 0, 0), Vector(0, 0, 0), S, 5)
	Check(math.abs(T - 2) < 1e-6 and P.x == 3800, "aim: a still target is met at range / speed")
	-- Crossing ground vehicle (15 m/s) and a fast helicopter climbing away: the missile reaches the lead point in time T.
	for _, Case in ipairs({ { Vector(2500, 1000, 0), Vector(0, 600, 0), "crossing tank" }, { Vector(3000, -500, 900), Vector(-300, 1200, 200), "fast helicopter" } }) do
		local L, TT = Aim.LeadPoint(From, Case[1], Case[2], S, 10)
		local Fly = math.sqrt(L.x ^ 2 + L.y ^ 2 + L.z ^ 2) / S
		local Where = Case[1] + Case[2] * TT
		Check(math.abs(Fly - TT) < 1e-3 and Where:Distance(L) < 1, "aim: lead meets the " .. Case[3] .. " (fly " .. string.format("%.3f", Fly) .. " s vs " .. string.format("%.3f", TT) .. " s)")
	end
	Check(Aim.Intercept(1000, 0, 0, 2500, 0, 0, S) == nil, "aim: a target outrunning the missile has no intercept")
	local Fallback = Aim.LeadPoint(From, Vector(1000, 0, 0), Vector(2500, 0, 0), S, 3)
	Check(Fallback.x == 1000, "aim: no intercept falls back to the target itself")
	-- Simulated pursuit at the 10 Hz guidance step: the missile closes on a crossing jet-speed target.
	local M, Tg, Vt = Vector(0, 0, 0), Vector(3000, 0, 800), Vector(0, 900, 0)
	local Best = math.huge
	for _ = 1, 40 do
		local L = Aim.LeadPoint(M, Tg, Vt, S, 4)
		local D = L - M
		local Len = D:Length()
		M = M + D * (S * 0.1 / Len)
		Tg = Tg + Vt * 0.1
		Best = math.min(Best, M:Distance(Tg))
	end
	Check(Best < 300, "aim: 10 Hz lead pursuit passes inside the proximity fuse of a crossing aircraft (" .. math.floor(Best) .. " u)")

	local W = Aim.Waypoint(Vector(0, 0, 0), Vector(3000, 0, 0), "top")
	Check(W.z >= 250 and W.x == 3000, "aim: top attack climbs above a far target")
	local W2 = Aim.Waypoint(Vector(2500, 0, 400), Vector(3000, 0, 0), "top")
	Check(W2.z == 0, "aim: top attack dives once close")
	Check(Aim.Waypoint(Vector(0, 0, 0), Vector(3000, 0, 0), "direct").z == 0, "aim: direct profile flies straight at the target")

	local R = 3200
	local LoneMBT = Aim.Score({ Value = 400, Dist = 2000, Range = R, Escorts = 0, Need = 2 })
	local EscMBT = Aim.Score({ Value = 400, Dist = 2000, Range = R, Escorts = 3, Need = 2 })
	local LoneLT = Aim.Score({ Value = 150, Dist = 1500, Range = R, Escorts = 0, Need = 1 })
	Check(LoneMBT > EscMBT and LoneMBT > LoneLT, "aim: a lone big unit is the first choice (lone MBT " .. math.floor(LoneMBT) .. ", escorted " .. math.floor(EscMBT) .. ", lone LT " .. math.floor(LoneLT) .. ")")
	local Focus = Aim.Score({ Value = 400, Dist = 2000, Range = R, Escorts = 0, Incoming = 1, Need = 2 })
	local Over = Aim.Score({ Value = 400, Dist = 2000, Range = R, Escorts = 0, Incoming = 2, Need = 2 })
	Check(Focus > LoneMBT and Over < LoneLT, "aim: squads focus a target until its need is met, then switch")
	Check(Aim.Score({ Value = 400, Dist = 3300, Range = R }) == 0, "aim: out of launch range scores zero")
end

-- Infantry AT targets: players' contraptions (seated vehicle, owned big ACF builds), never PB's own pastes ------------
do
	PB.Infantry = PB.Infantry or {}
	dofile(Root .. "lua/pb/sv_infantry_targets.lua")
	local Inf = PB.Infantry
	local function Ent(Con, Owner, Parent) local E = { Con = Con } function E:GetParent() return Parent end function E:CFW_GetContraption() return self.Con end function E:CPPIGetOwner() return Owner end return E end
	local Ply = { Valid = true } function Ply:Alive() return true end function Ply:IsPlayer() return true end
	local Heli = { totalMass = 6000, ents = {}, entsbyclass = { acf_engine = {} } }
	local Root = Ent(Heli, Ply)
	local Seat = Ent(Heli, Ply, Root)
	Heli.ents[Root] = true
	function Ply:InVehicle() return true end
	function Ply:GetVehicle() return Seat end
	local Tank = { totalMass = 40000, ents = {}, entsbyclass = { acf_gun = {} } }
	Tank.ents[Ent(Tank, Ply)] = true
	local Junk = { totalMass = 500, ents = {}, entsbyclass = { acf_gun = {} } }
	Junk.ents[Ent(Junk, Ply)] = true
	local PBCon = { totalMass = 50000, ents = {}, entsbyclass = { acf_gun = {} } }
	local PBE = Ent(PBCon, Ply) PBE.PB_Unit = {}
	PBCon.ents[PBE] = true
	CFW = { Contraptions = { [Heli] = true, [Tank] = true, [Junk] = true, [PBCon] = true } }
	local OldAll = player.GetAll
	player.GetAll = function() return { Ply } end
	local L = Inf.PlayerTargets(100)
	local By = {}
	for _, T in ipairs(L) do By[T.Con] = T end
	Check(#L == 2 and By[Heli] and By[Tank], "targets: the seated aircraft and the owned tank are targets; props and PB pastes are not (" .. #L .. ")")
	Check(By[Heli] and By[Heli].Ent == Root and By[Heli].Value > By[Tank].Value * 0 and By[Tank].Role == "MBT", "targets: aims at the root entity; heavy builds count as armour")
	Check(By[Heli] and By[Heli].Value == math.Clamp(6000 / 100, 40, 500) * 1.5, "targets: a manned contraption is worth more")
	Check(Inf.PlayerTargets(101) == L, "targets: rescans at most every 2 s")
	CFW, player.GetAll = nil, OldAll
end

-- Hunting: a spare squad goes for the lone hostile vehicle and stops at standoff range ----------------------------------
do
	local Inf = PB.Infantry
	local OldCV = PB.CV
	PB.CV = setmetatable({ ATRange = { GetFloat = function() return 3200 end } }, { __index = OldCV })
	local Friend, Foe = {}, {}
	local Lone = { Key = 1, P = Vector(2500, 0, 0), Escorts = 0, Value = 400, Side = Foe }
	local Escorted = { Key = 2, P = Vector(1500, 0, 0), Escorts = 3, Value = 400, Side = Foe }
	local Own = { Key = 3, P = Vector(800, 0, 0), Escorts = 0, Value = 500, Side = Friend }
	local Far = { Key = 4, P = Vector(9000, 0, 0), Escorts = 0, Value = 900, Side = Foe }
	Inf.ATTargets = function() return { Escorted, Own, Far, Lone } end
	Inf.ATHostile = function(_, T) return T.Side == Foe end
	local Orders = 0
	Inf.SetOrder = function(S, O) S.Order = O Orders = Orders + 1 end
	local Sq = { Pos = Vector(0, 0, 0) }
	Check(Inf.Hunt(Sq, 0, 3000) and Sq.Order.Target == Lone, "hunt: picks the lone hostile vehicle over an escorted one, a friendly or one out of reach")
	Check(Sq.Order and math.abs(Sq.Order.Pos:Distance(Lone.P) - 1600) < 1, "hunt: stands off at half the launch range (" .. (Sq.Order and math.floor(Sq.Order.Pos:Distance(Lone.P)) or -1) .. " u)")
	Inf.Hunt(Sq, 1, 3000)
	Check(Orders == 1, "hunt: an unchanged hunt does not reissue the order")
	Inf.ATTargets = function() return { Escorted, Own } end
	Check(not Inf.Hunt({ Pos = Vector(0, 0, 0) }, 2, 3000), "hunt: nothing lone and hostile in reach means no hunt")
	PB.CV, Inf.ATTargets, Inf.ATHostile, Inf.SetOrder = OldCV, nil, nil, nil
end

print(string.format("%d passed, %d failed", Passed, Failures))
os.exit(Failures == 0 and 0 or 1)
