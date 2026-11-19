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

-- General and intel (R6, docs/GENERAL.md): behaviour on hand-built worlds, then two generals in a toy war ---------
dofile(Root .. "lua/pb/sv_intel.lua")
dofile(Root .. "lua/pb/sv_general.lua")
do
	local Gen, Intel = PB.General, PB.Intel
	local Seed = 777
	local function Rand() Seed = (Seed * 1103515245 + 12345) % 2147483648 return Seed / 2147483648 end
	Gen.Counter = PB.Adapt.New({ Decay = 0.97, Rand = Rand })
	local function Pt(X, Y) return { x = X, y = Y, z = 0 } end
	local function Zn(Id, X, Y, Owner, Enemy, Cls)
		Enemy = Enemy or 0
		return { Id = Id, Name = "z" .. Id, Pos = Pt(X, Y), Radius = 600, Owner = Owner, Value = 1, Contact = Enemy, Enemy = Enemy, EnemyCls = Enemy > 0 and { [Cls or "armor"] = Enemy } or {} }
	end
	local function Army(N, Cost, Class, X, Y)
		local Out = {}
		for I = 1, N do Out[I] = { Id = I, Cost = Cost, Class = Class, Pos = Pt(X + (I % 4) * 40, Y + (I % 3) * 40) } end
		return Out
	end
	local function World(Now, Zones, Units, Threats, Roles)
		return { Now = Now, Home = Pt(0, 0), Zones = Zones, Units = Units, Threats = Threats or {}, Roles = Roles or { "LT", "IFV", "MBT", "AA", "SPG" }, Income = 15 }
	end
	local function Tasks(R)
		local T = {}
		for _, O in ipairs(R.Orders) do T[O.Task] = (T[O.Task] or 0) + 1 end
		return T
	end

	-- Masses before assaulting: two tanks do not attack a zone held by 400; six do, together, keeping a reserve.
	local G = Gen.New()
	local function Z1(E) return { Zn(1, 4000, 0, 1), Zn(2, 12000, 0, -1, E or 400) } end
	local Few = Army(2, 150, "MBT", 3100, 0)
	local R
	for K = 1, 5 do R = G:Think(World(K * 4, Z1(), Few)) end
	Check(G.Stats.Assaults == 0 and R.Plan == "build-up" and R.Target and R.Target.Id == 2, "general: too weak to assault, it builds up (" .. tostring(R.Plan) .. ")")
	local More = Army(6, 150, "MBT", 3100, 0)
	R = G:Think(World(24, Z1(), More))
	local T = Tasks(R)
	Check(G.Stats.Assaults == 1 and G.Stats.MinLaunchRatio >= Gen.Cfg.AssaultRatio, "general: assaults once massed, ratio " .. string.format("%.2f", G.Stats.MinLaunchRatio))
	Check((T.assault or 0) >= 2 and (T.reserve or 0) >= 1, "general: the wave attacks together while a reserve stays back (assault " .. (T.assault or 0) .. ", reserve " .. (T.reserve or 0) .. ")")
	R = G:Think(World(28, Z1(2000), More))
	Check(G.Stats.Fallbacks == 1 and G.Main.State == "stage", "general: a wave facing a much bigger force falls back to regroup")

	-- Picks the weak spot; keeps a reserve.
	G = Gen.New()
	R = G:Think(World(4, { Zn(1, 4000, 0, 1), Zn(2, 12000, 3000, -1, 600), Zn(3, 12000, -3000, -1, 100) }, Army(8, 150, "MBT", 3100, 0)))
	Check(R.Target and R.Target.Id == 3, "general: chooses the weakly held zone (" .. tostring(R.Target and R.Target.Id) .. ")")
	Check(G.Reserve.Cost >= 0.25 * 1200 and G.Reserve.Cost <= 1.5 * 0.25 * 1200, "general: keeps a quarter of the army in reserve (" .. G.Reserve.Cost .. ")")

	-- A small threat is answered locally; a hopeless one is let go and no unit is fed into it.
	G = Gen.New()
	R = G:Think(World(4, { Zn(1, 4000, 0, 1, 100, "light"), Zn(3, 4000, 8000, 1, 5000, "heavy"), Zn(4, 14000, 0, -1, 200) }, Army(8, 150, "IFV", 3500, 0)))
	local DefendsZ1, IntoZ3 = false, false
	for _, O in ipairs(R.Orders) do
		if O.Task == "defend" and O.Zone and O.Zone.Id == 1 then DefendsZ1 = true end
		if O.Zone and O.Zone.Id == 3 then IntoZ3 = true end
	end
	Check(DefendsZ1, "general: a small threat to a held zone gets a local defence")
	Check(not IntoZ3 and G.Stats.Abandons == 1, "general: a zone it cannot hold is let go, no unit sent there")

	-- Omniscient about players: a lone big player tank is hunted by massed cheaper units.
	G = Gen.New()
	local Ply = { Key = "p1", Cls = "heavy", Cost = 1500, Pos = Pt(8000, 0), Age = 0, Player = true }
	R = G:Think(World(4, { Zn(1, 4000, 0, 1), Zn(2, 20000, 0, 0) }, Army(30, 150, "MBT", 3100, 0), { Ply }))
	Check(R.Target and R.Target.Id == "hp1" and G.Stats.Assaults == 1, "general: hunts the lone player tank with mass (" .. tostring(R.Target and R.Target.Id) .. ")")

	-- A counter that keeps losing is replaced: air threat -> AA first; after AA keeps dying to it, IFV is bought more.
	G = Gen.New()
	local Air = { Key = "p2", Cls = "air", Cost = 1500, Pos = Pt(9000, 0), Age = 0, Player = true }
	local Roles = { "AA", "IFV", "MBT" }
	local function Wants(N)
		local C = {}
		for K = 1, N do
			local Q = G:Think(World(K * 4, { Zn(1, 4000, 0, 1) }, Army(2, 100, "LT", 3100, 0), { Air }, Roles))
			C[Q.Want] = (C[Q.Want] or 0) + 1
			R = Q
		end
		return C
	end
	local Before = Wants(60)
	Check((Before.AA or 0) > 30 and R.WantCls == "air" and R.Plan == "counter", "general: answers a player aircraft with AA (AA " .. (Before.AA or 0) .. "/60, plan " .. tostring(R.Plan) .. ")")
	for K = 1, 80 do Gen.Learn(nil, 1500, "air", "AA", 150, "light", "victim" .. K) end
	local After = Wants(60)
	Check((After.IFV or 0) > (After.AA or 0), "general: switches composition when AA keeps losing (IFV " .. (After.IFV or 0) .. " vs AA " .. (After.AA or 0) .. ")")
	Gen.Counter = PB.Adapt.New({ Decay = 0.97, Rand = Rand })

	-- Intel: unseen contacts fade and are forgotten, seen-again players do not, looking at an empty spot clears it.
	local I = Intel.New()
	I:See("a", "armor", 200, Pt(0, 0), 0)
	I:See("p", "air", 900, Pt(50000, 0), 0, true)
	I:See("p", "air", 900, Pt(50000, 0), 60, true)
	local Th = {}
	for _, X in ipairs(I:Threats(60)) do Th[X.Key] = X.Cost end
	Check(math.abs(Th.a - 100) < 1 and Th.p == 900, "intel: unseen contact halves per half-life, re-seen player stays exact")
	I:Sweep(70, { Pt(100, 100) })
	Check(I.Mem.a == nil and I.Mem.p ~= nil, "intel: looking at where a contact was, and not seeing it, forgets it")
	local Zs = { Zn(9, 0, 0, 0) }
	Intel.ZoneEstimates(Zs, { { Cls = "light", Cost = 100, Pos = Pt(500, 0) }, { Cls = "armor", Cost = 300, Pos = Pt(4000, 0) }, { Cls = "air", Cost = 999, Pos = Pt(30000, 0) } })
	Check(Zs[1].Contact == 100 and Zs[1].Enemy > 100 and Zs[1].Enemy < 400 and not Zs[1].EnemyCls.air, "intel: contact on the zone, nearby army weighted in, far one ignored (" .. string.format("%.0f", Zs[1].Enemy) .. ")")

	-- Two generals in a toy war (tests/general_sim.lua): they mass, keep reserves, do not thrash.
	local Sim = dofile(Root .. "tests/general_sim.lua")
	math.randomseed(3)
	local W = Sim.New()
	local UnitMin = { 0, 0 }
	local Ok, Err = pcall(function()
		for _ = 1, 1200 do
			Sim.Step(W)
			for _, U in ipairs(W.Units) do UnitMin[U.Side] = UnitMin[U.Side] + 1 / 60 end
		end
	end)
	Check(Ok, "general sim: 20 minutes without an error " .. tostring(Err))
	for S = 1, 2 do
		local St = W.Sides[S].Gen.Stats
		local Opm = St.Orders / math.max(UnitMin[S], 1)
		Check(St.Assaults >= 5 and St.MinLaunchRatio >= Gen.Cfg.AssaultRatio, "general sim: side " .. S .. " assaults only when massed (" .. St.Assaults .. " assaults, min ratio " .. string.format("%.2f", St.MinLaunchRatio) .. ")")
		Check(St.ResHeld >= 0.8 * St.ResSamples, "general sim: side " .. S .. " keeps its reserve (" .. St.ResHeld .. "/" .. St.ResSamples .. ")")
		Check(St.Switches <= 12 and Opm <= 4, "general sim: side " .. S .. " does not thrash (" .. St.Switches .. " switches, " .. string.format("%.1f", Opm) .. " orders per unit-minute)")
	end
	Check(W.Deaths > 5, "general sim: the generals do fight (" .. W.Deaths .. " deaths)")
	print(string.format("  general sim (20 min): exchange ratio side1 %.2f side2 %.2f, zones %d/%d", Sim.Ratio(W, 1), Sim.Ratio(W, 2), Sim.Held(W, 1), Sim.Held(W, 2)))
	math.randomseed(3)
	local N = Sim.New({ Naive = 2 })
	Sim.Run(N, 1200)
	print(string.format("  general sim vs naive rusher: exchange ratio %.2f, zones %d vs %d (informational, see docs/GENERAL.md)", Sim.Ratio(N, 1), Sim.Held(N, 1), Sim.Held(N, 2)))

	-- Cost: one think over 20 zones, 60 units, 40 threats.
	G = Gen.New()
	local Zb, Th2 = {}, {}
	for K = 1, 20 do Zb[K] = Zn(K, K * 1500, (K % 4) * 2000, K < 7 and 1 or K > 14 and -1 or 0) end
	for K = 1, 40 do Th2[K] = { Key = K, Cls = Gen.Classes[K % 6 + 1], Cost = 150, Pos = Pt(15000 + (K % 8) * 1000, (K % 5) * 1000), Age = 1 } end
	local Big = Army(60, 200, "IFV", 2000, 0)
	local T0 = os.clock()
	for K = 1, 50 do Intel.ZoneEstimates(Zb, Th2) G:Think(World(K * 4, Zb, Big, Th2)) end
	local Ms = (os.clock() - T0) / 50 * 1000
	Check(Ms < 5, string.format("general: one think (20 zones, 60 units, 40 threats) costs %.2f ms", Ms))
	print(string.format("  general think: %.2f ms (20 zones, 60 units, 40 threats)", Ms))
end

print(string.format("%d passed, %d failed", Passed, Failures))
os.exit(Failures == 0 and 0 or 1)
