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


-- Net validation, rate limits, placement, diagnosis, auto difficulty (lua/pb/sv_netcheck.lua) -----------------------
do
	dofile(Root .. "lua/pb/sv_netcheck.lua")
	local NC = PB.NetCheck
	local inf, nan = math.huge, 0 / 0

	-- scalars
	Check(NC.Num(nan, 0, 1, 7) == 7 and NC.Num(inf, 0, 1, 7) == 7 and NC.Num("5", 0, 9, 7) == 7 and NC.Num(nil, 0, 1) == nil, "net: Num rejects NaN, inf, strings, nil")
	Check(NC.Num(99, 0, 10) == 10 and NC.Num(-99, 0, 10) == 0, "net: Num clamps")
	Check(NC.Int(2.6, 1, 4) == 3 and NC.Int(100, 1, 4) == 4 and NC.Int({}, 1, 4, 2) == 2, "net: Int rounds, clamps, defaults")
	Check(NC.Str(12, 5) == nil and NC.Str("  hi\0there\n ", 40) == "hithere", "net: Str rejects non-strings, strips control chars and spaces")
	Check(#NC.Str(string.rep("a", 500), 32) == 32, "net: Str truncates")
	local Cut = NC.Str("ab" .. string.rep("\xE2\x82\xAC", 5), 6) -- euro sign is 3 bytes; byte 6 lands mid-character
	Check(Cut == "ab\xE2\x82\xAC", "net: Str never leaves half a UTF-8 character")
	Check(NC.EntIndex(5) == 5 and NC.EntIndex(0) == nil and NC.EntIndex(1.5) == nil and NC.EntIndex(1e9) == nil and NC.EntIndex(nan) == nil and NC.EntIndex("5") == nil, "net: EntIndex bounds")

	-- decoded-table bounds
	local Deep = { a = { b = { c = { d = { e = 1 } } } } }
	Check(NC.Bounded({ a = 1, b = { c = "x" } }, 4, 50, 16) and not NC.Bounded(Deep, 4, 50, 16), "net: Bounded rejects deep tables")
	local Wide = {} for I = 1, 500 do Wide[I] = I end
	Check(not NC.Bounded(Wide, 4, 400, 16) and not NC.Bounded({ s = string.rep("x", 600) }, 4, 400, 512), "net: Bounded rejects wide tables and long strings")
	Check(not NC.Bounded({ f = print }, 4, 50, 16) and not NC.Bounded({ [true] = 1 }, 4, 50, 16) and not NC.Bounded({ n = nan }, 4, 50, 16), "net: Bounded rejects functions, odd keys, NaN")

	-- rate gate: burst, refill, cooldown, per-player isolation, forget
	local G = NC.NewGate(2, 10)
	local Ok1 = G:Allow("p1", "x", 4, nil, 0)
	local Ok2 = G:Allow("p1", "x", 4, nil, 0)
	local Ok3, Why3 = G:Allow("p1", "x", 4, nil, 0)
	Check(Ok1 and Ok2 and not Ok3 and Why3 == "rate", "net: gate runs out of tokens (burst 10, cost 4)")
	Check(G:Allow("p2", "x", 4, nil, 0), "net: another player is not affected by p1's flood")
	Check(G:Allow("p1", "x", 4, nil, 2), "net: tokens refill with time")
	local C = NC.NewGate(100, 100)
	Check(C:Allow("p", "c", 1, 5, 10) and not C:Allow("p", "c", 1, 5, 12) and C:Allow("p", "c", 1, 5, 15.5), "net: per-command cooldown")
	Check(C:Allow("p", "other", 1, 5, 12), "net: cooldown is per command")
	Check(C:Allow("p", "c", 1, 5, 3), "net: a clock that went backwards does not lock a player out")
	C:Forget("p")
	Check(C:Allow("p", "c", 1, 5, 15.6), "net: Forget clears cooldowns")
	local Flood = NC.NewGate(12, 30)
	local Allowed = 0
	for I = 1, 1000 do if Flood:Allow("evil", "base_update", 2, nil, I * 0.001) then Allowed = Allowed + 1 end end
	Check(Allowed <= 15 + 7, "net: 1000 commands in one second are cut to " .. Allowed)

	-- config sanitising
	Check(NC.CleanConfig("x") == nil and NC.CleanConfig(nil) == nil, "net: CleanConfig needs a table")
	local Cfg = NC.CleanConfig({ Name = "  Foo\0  ", Color = { x = 5, y = -1, z = nan }, Difficulty = 99, MaxUnits = -4, Exclusion = 1, Income = inf,
		Alliance = 1e9, Active = "yes", AutoDiff = false, ID = "evil", Infantry = "nope", Roster = { "a", 5, string.rep("z", 300), "b" } }, function(K) return K == "combine" end)
	Check(Cfg.Name == "Foo" and Cfg.Color.x == 1 and Cfg.Color.y == 0 and Cfg.Color.z == 1, "net: CleanConfig name and colour clamped (NaN colour channel falls back)")
	Check(Cfg.Difficulty == 4 and Cfg.MaxUnits == 0 and Cfg.Exclusion == 300 and Cfg.Income == nil and Cfg.Alliance == 99, "net: CleanConfig numbers clamped, inf dropped")
	Check(Cfg.Active == nil and Cfg.AutoDiff == false and Cfg.ID == nil and Cfg.Infantry == nil, "net: CleanConfig drops wrong types, unknown keys and unknown infantry kinds")
	Check(#Cfg.Roster == 2 and Cfg.Roster[1] == "a" and Cfg.Roster[2] == "b", "net: CleanConfig roster keeps only short strings")
	local BigRoster = {} for I = 1, 500 do BigRoster[I] = "v" .. I end
	Check(#NC.CleanConfig({ Roster = BigRoster }).Roster == 64, "net: CleanConfig roster is capped")
	Check(NC.CleanConfig({ Infantry = "combine" }, function(K) return K == "combine" end).Infantry == "combine", "net: CleanConfig accepts a known infantry kind")

	-- convars
	local Fake = { GetMin = function() return 1 end, GetMax = function() return 10 end }
	Check(NC.CvarValue("max_units", Fake, 50) == "10" and NC.CvarValue("max_units", Fake, -3) == "1" and NC.CvarValue("max_units", Fake, true) == "1", "net: CvarValue clamps to the convar's own bounds")
	Check(NC.CvarValue("max_units", Fake, nan) == nil and NC.CvarValue("max_units", Fake, "x") == nil and NC.CvarValue("max_units", Fake, {}) == nil and NC.CvarValue("max_units", nil, 1) == nil, "net: CvarValue rejects junk")
	Check(NC.CvarValue("nav_source", Fake, "grid") == "grid" and NC.CvarValue("nav_source", Fake, "rm -rf") == nil and NC.CvarValue("nav_source", Fake, 3) == nil, "net: string convars are whitelisted")

	-- every command in sv_net.lua has a spec row and the other way round
	local F = io.open(Root .. "lua/pb/sv_net.lua", "rb")
	if F then
		local Src = F:read("*a") F:close()
		local Seen, Missing = {}, {}
		for Name in Src:gmatch("\nCommands%.([%w_]+)%s*=") do
			Seen[Name] = true
			if not NC.CmdSpec[Name] then Missing[#Missing + 1] = Name end
		end
		Check(#Missing == 0, "net: every Commands.* has a CmdSpec row (missing: " .. table.concat(Missing, ",") .. ")")
		local Dead = {}
		for Name in pairs(NC.CmdSpec) do if not Seen[Name] then Dead[#Dead + 1] = Name end end
		Check(#Dead == 0, "net: every CmdSpec row has a handler (dead: " .. table.concat(Dead, ",") .. ")")
		local Bad = {}
		for Name, S in pairs(NC.CmdSpec) do if not (S.Cost and S.Cost > 0 and #Name <= 24) then Bad[#Bad + 1] = Name end end
		Check(#Bad == 0, "net: every command costs tokens and has a short name")
		local Pub = {}
		for Name, S in pairs(NC.CmdSpec) do if S.Public then Pub[#Pub + 1] = Name end end
		table.sort(Pub)
		Check(table.concat(Pub, ",") == "base_join,sub", "net: only base_join and sub are open to every player (" .. table.concat(Pub, ",") .. ")")
	end

	-- placement
	local Pts = NC.WantPoints(0, 0, 90, 2, 1000)
	Check(#Pts == 2 and math.abs(Pts[1].y - 1000) < 1e-6 and math.abs(Pts[2].y + 1000) < 1e-6, "war: two armies are placed on opposite sides")
	Check(NC.WarSeparation(100000) <= 8000 and NC.WarSeparation(4000) <= 3400 and NC.WarSeparation(4000) >= 1500, "war: separation scales with the map and stays bounded")
	Check(NC.ExclusionFor(100000, 2500) == 2500 and NC.ExclusionFor(3000, 2500) == 900 and NC.ExclusionFor(10, 2500) == 600, "war: safe radius shrinks on small maps")
	Check(NC.Extent({}) == 0 and NC.Extent({ { x = 0, y = 0 }, { x = 300, y = 100 } }) == 300, "war: extent of no or two points")

	local Cands, Comps = {}, {}
	for X = 0, 9 do for Y = 0, 9 do Cands[#Cands + 1] = { x = X * 1000, y = Y * 1000 } Comps[#Cands] = (X < 5) and 1 or 2 end end
	local Picked = NC.PickSpots(Cands, { { x = 0, y = 0 }, { x = 9000, y = 9000 } }, { Comp = Comps, MinSep = 1000 })
	Check(#Picked == 2 and Cands[Picked[1]].x < 5000 and Cands[Picked[2]].x < 5000, "war: both armies stay in one connected area (the far corner is on another island)")
	local P2 = NC.PickSpots(Cands, { { x = 0, y = 0 }, { x = 9000, y = 9000 } }, { MinSep = 1000 })
	Check(#P2 == 2 and Cands[P2[2]].x == 9000 and Cands[P2[2]].y == 9000, "war: two armies get the two wanted corners")
	local Valids = 0
	local P3 = NC.PickSpots(Cands, { { x = 0, y = 0 } }, { Valid = function(I) Valids = Valids + 1 return Cands[I].x >= 3000 end, MaxChecks = 5 })
	Check(#P3 == 0 and Valids <= 10, "war: ground checks are bounded (" .. Valids .. " calls)")
	local P4 = NC.PickSpots(Cands, { { x = 0, y = 0 } }, { Existing = { { x = 0, y = 0 } }, MinSep = 1500 })
	Check(#P4 == 1 and (Cands[P4[1]].x ^ 2 + Cands[P4[1]].y ^ 2) >= 1500 ^ 2, "war: a new army keeps its distance from an existing one")
	local P5, R5 = NC.PickSpots({ { x = 0, y = 0 }, { x = 800, y = 0 } }, { { x = 0, y = 0 }, { x = 0, y = 0 } }, { MinSep = 1500 })
	Check(#P5 == 2 and R5 == true, "war: on a tiny map the spacing relaxes instead of failing")
	Check(#NC.PickSpots({}, { { x = 0, y = 0 } }, {}) == 0, "war: no candidates, no crash")

	-- auto difficulty never leaves 2..4, needs two readings, has a cooldown
	local St, Dif = {}, 3
	Dif = NC.AdaptDifficulty(St, Dif, 0.9, 0) Check(Dif == 3, "diff: one strong reading changes nothing")
	Dif = NC.AdaptDifficulty(St, Dif, 0.9, 30) Check(Dif == 2, "diff: two strong readings ease a winner by one")
	Dif = NC.AdaptDifficulty(St, Dif, 0.9, 60) Dif = NC.AdaptDifficulty(St, Dif, 0.9, 90) Check(Dif == 2, "diff: cooldown and the floor hold")
	for T = 120, 600, 30 do Dif = NC.AdaptDifficulty(St, Dif, 0.9, T) end Check(Dif == 2, "diff: never below Regular")
	local S2, D2 = {}, 3
	for T = 0, 3000, 30 do D2 = NC.AdaptDifficulty(S2, D2, -0.9, T) end Check(D2 == 4, "diff: a loser is sharpened up to Ace and no further")
	local S3, D3 = {}, 3
	for T = 0, 600, 30 do D3 = NC.AdaptDifficulty(S3, D3, (math.floor(T / 30) % 2 == 0) and 0.9 or -0.9, T) end Check(D3 == 3, "diff: an alternating signal does not move it")
	Check(NC.Lead(0, 0, 0, 0, 2) == 0 and NC.Lead(50, 0, 5, 5, 2) > 0.35 and NC.Lead(0, 50, 0, 5, 2) < -0.35, "diff: lead is 0 for nothing, positive for a winner, negative for a loser")
	Check(NC.Lead(1e9, 0, 99, 1, 1) <= 1 and NC.Lead(0, 1e9, 0, 1, 1) >= -1, "diff: lead stays within -1..1")

	-- plain-language text
	Check(NC.Humanize(nil) == "" and NC.Humanize("Advanced Duplicator 2 is not installed"):find("Workshop") ~= nil, "text: known errors become instructions")
	Check(NC.Humanize("weird engine thing"):find("Something went wrong") ~= nil and #NC.Humanize(string.rep("x", 900)) < 200, "text: unknown errors are passed through, shortened")
	Check(NC.Humanize({}) ~= nil, "text: a table error does not throw")
	Check(NC.OrderText(nil) == "Idle" and NC.OrderText("capture", "Bravo") == "Capturing Bravo" and NC.OrderText("retreat", "Bravo") == "Retreating", "text: order labels")
	Check(NC.OrderText("zzz weird") ~= "" and #NC.OrderText("x", string.rep("q", 99)) <= 40, "text: unknown orders and long zone names are bounded")

	-- diagnosis: every problem a player can see has a sentence, and a button where a fix exists
	local Healthy = { Enabled = true, HasACF = true, HasPaste = true, HasSweps = true, InfantryOn = true, NavReady = true, NavSource = "navmesh",
		Bases = 2, Zones = 5, ZoneCount = 5, LibraryEnabled = 9, Errors = {} }
	Check(#NC.Diagnose(Healthy) == 0, "problems: a healthy war lists nothing")
	local function Find(Facts, Id)
		for _, P in ipairs(NC.Diagnose(Facts)) do if P.Id == Id then return P end end
	end
	local function With(Key, Val) local T = {} for K, V in pairs(Healthy) do T[K] = V end T[Key] = Val return T end
	local P = Find(With("HasSweps", false), "no_sweps")
	Check(P and P.Link and P.Text:find("HL2 RPG") and not P.Fix, "problems: no SWEP pack says the HL2 RPG fallback is active and offers the link")
	P = Find(With("HasPaste", false), "no_paste")
	Check(P and P.Text:find("Advanced Duplicator 2") and P.Link and P.Sev == 3, "problems: no AdvDupe2 names exactly what is missing")
	P = Find(With("NavReady", false), "nav_missing")
	Check(P and P.Fix == "nav_rebuild" and P.FixLabel, "problems: no navigation offers Build it now")
	Check(Find(With("NavBuilding", true), "nav_building") and not Find(With("NavBuilding", true), "nav_missing"), "problems: while building, say so, not 'missing'")
	P = Find(With("NavSource", "grid"), "nav_grid")
	Check(P and P.Fix == "nav_generate" and P.Sev == 1, "problems: grid navigation is information with a navmesh button")
	Check(Find(With("Bases", 1), "one_base").Fix == "add_enemy" and Find(With("Zones", 0), "no_zones").Fix == "zone_regen", "problems: one army and no zones have fixes")
	Check(Find(With("Enabled", false), "paused").Fix == "resume" and Find(With("LibraryEnabled", 0), "no_vehicles").Fix == "veh_reseed", "problems: paused and empty library have fixes")
	Check(Find(With("HasACF", false), "no_acf").Link ~= nil, "problems: no ACF explains and links")
	local Errs = NC.Diagnose(With("Errors", { { Base = "Red", Text = "no spawn" }, { Base = "B", Text = "x" }, { Base = "C", Text = "y" }, { Base = "D", Text = "z" }, { Base = "E", Text = "w" } }))
	Check(#Errs == 3 and Errs[1].Fix == "retry", "problems: spawn errors are capped at three, each with Try again")
	local Order = NC.Diagnose({ Enabled = false, HasACF = false, Bases = 1, NavReady = true, NavSource = "grid" })
	local Sorted = true
	for I = 2, #Order do if Order[I - 1].Sev < Order[I].Sev then Sorted = false end end
	Check(Sorted and #Order >= 3, "problems: most serious first")
	Check(#NC.Diagnose({}) >= 0, "problems: an empty facts table does not throw")
	for _, Row in ipairs(NC.Diagnose({ Enabled = false, HasACF = true, HasPaste = false, LibraryEnabled = 0, Bases = 1, NavReady = false, Errors = { { Text = "no spawn" } } })) do
		Check(type(Row.Text) == "string" and #Row.Text < 400 and not Row.Text:find("nil") and (not Row.Fix or Row.FixLabel), "problems: " .. Row.Id .. " is one plain sentence" .. (Row.Fix and " with a labelled button" or ""))
	end

	-- kill feed merging
	local Feed = {}
	for _ = 1, 30 do NC.FeedAdd(Feed, { VK = 0, VB = 1, VR = 0, KK = 2, KB = 2, KR = 1, VN = "", KN = "" }, 16) end
	Check(#Feed == 1 and Feed[1].N == 30, "feed: thirty identical kills are one line with a count")
	for _ = 1, 100 do NC.FeedAdd(Feed, { VK = 0, VB = 1, VR = 0, KK = 2, KB = 2, KR = 1, VN = "", KN = "" }, 16) end
	Check(Feed[1].N == 31, "feed: the count is capped at what the wire format holds")
	local Many, Kept = {}, 0
	for I = 1, 100 do if NC.FeedAdd(Many, { VK = 1, VB = I, VR = 0, KK = 0, KB = 0, KR = 0, VN = "", KN = "" }, 16) then Kept = Kept + 1 end end
	Check(#Many == 16 and Kept == 16, "feed: the pending list is bounded")
end

print(string.format("%d passed, %d failed", Passed, Failures))
os.exit(Failures == 0 and 0 or 1)
