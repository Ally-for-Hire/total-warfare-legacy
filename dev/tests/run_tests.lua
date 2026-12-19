-- Headless tests for TW's pure logic (pathfinding, capture simulation) under plain LuaJIT.
-- Run from the addon root:  luajit dev/tests/run_tests.lua
-- GMod APIs are mocked just far enough to load sv_tick.lua and sv_nav.lua.

local Failures, Passed = 0, 0
local function Check(cond, message)
	-- check(name, cond) (avoid, share and water tests) is the same check: a name is not a passing condition.
	if type(cond) == "string" and type(message) ~= "string" then cond, message = message, cond end
	if cond then Passed = Passed + 1 else Failures = Failures + 1 print("FAIL: " .. message) end
end

-- Minimal Vector / Angle ------------------------------------------------------------------------
local VMeta = {}
VMeta.__index = VMeta
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VMeta) end
VMeta.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VMeta.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
VMeta.__mul = function(a, b)
	if type(a) == "number" then a, b = b, a end
	if type(b) == "number" then return Vector(a.x * b, a.y * b, a.z * b) end
	return Vector(a.x * b.x, a.y * b.y, a.z * b.z)
end
VMeta.__div = function(a, b) return Vector(a.x / b, a.y / b, a.z / b) end
VMeta.__eq = function(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
function VMeta:Length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
function VMeta:DistToSqr(o) return (self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2 end
function VMeta:Distance(o) return math.sqrt(self:DistToSqr(o)) end
function VMeta:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function VMeta:Add(o) self.x, self.y, self.z = self.x + o.x, self.y + o.y, self.z + o.z end
function VMeta:Normalize() local l = self:Length() if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
VMeta.Cross = VMeta.Cross or function(a, b) return Vector(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
VMeta.__unm = VMeta.__unm or function(a) return Vector(-a.x, -a.y, -a.z) end
function VMeta:Div(n) self.x, self.y, self.z = self.x / n, self.y / n, self.z / n end
function VMeta:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
vector_origin = Vector()

-- Mocked GMod environment -----------------------------------------------------------------------
local Hooks, Now = {}, 0
hook = {
	Add = function(name, id, fn) Hooks[name] = Hooks[name] or {} Hooks[name][id] = fn end,
	Remove = function(name, id) if Hooks[name] then Hooks[name][id] = nil end end,
	Run = function(name, ...) for _, fn in pairs(Hooks[name] or {}) do local r = fn(...) if r ~= nil then return r end end end,
	GetTable = function() return Hooks end,
}
-- Timers run in Tick() below: repeating ones (timer.Create) when due, then every Tick hook, in name order. timer.Simple
-- stays a no-op. Tests reach a timer's function through TestTimers.<name>.Fn.
local Timers = {}
TestTimers = Timers
timer = {
	Simple = function() end,
	Create = function(name, delay, reps, fn) Timers[name] = { Delay = delay, Next = Now + delay, Reps = reps, Fn = fn } end,
	Remove = function(name) Timers[name] = nil end,
	Exists = function(name) return Timers[name] ~= nil end,
}
concommand = { Add = function() end }
CurTime = function() return Now end
SysTime = os.clock
IsValid = function(e) return e ~= nil and e ~= NULL and (type(e) ~= "table" or e.Valid ~= false) end
NULL = setmetatable({ Valid = false }, {})
-- A scheduled job or task that throws is reported, never silent: an unexpected one fails the run (tests expecting one
-- swap these out).
JobErrors = 0
local JOB_ERRORS = { "[TW] job ", "[TW] timer " }
local function Reported(m)
	print(m)
	m = tostring(m)
	for _, pre in ipairs(JOB_ERRORS) do if m:sub(1, #pre) == pre then JobErrors = JobErrors + 1 end end
end
ErrorNoHalt, ErrorNoHaltWithStack = Reported, Reported
navmesh = nil
file = { Exists = function() return false end }
game = { GetMap = function() return "test" end, SinglePlayer = function() return false end, GetTimeScale = function() return 1 end }
util = {} -- traces see open ground unless a test says otherwise (sv_nav smoothing, sv_unit probes)
local function OpenTrace(t) -- TestWall(T) -> fraction lets one test place a wall; TestTrace(T, O) fills the result itself
	if TestTrace then return TestTrace(t, t.output or {}) end
	local o, f = t.output or {}, TestWall and TestWall(t) or 1
	local s, e = t.start, t.endpos
	if f >= 1 and s.x == e.x and s.y == e.y and s.z >= 0 and e.z < 0 then f = s.z / (s.z - e.z) end -- the floor at z 0
	o.Hit, o.Fraction, o.HitPos = f < 1, f, f < 1 and Vector(s.x + (e.x - s.x) * f, s.y + (e.y - s.y) * f, s.z + (e.z - s.z) * f) or e
	return o
end
util.TraceLine, util.TraceHull = OpenTrace, OpenTrace
bit = require("bit")
math.NormalizeAngle = math.NormalizeAngle or function(a) return (a + 180) % 360 - 180 end
player = { GetAll = function() return {} end, GetHumans = function() return {} end }
math.Rand = function(a, b) return a + (b - a) * math.random() end
math.Clamp = function(v, a, b) return math.max(a, math.min(b, v)) end
table.Empty = function(t) for k in pairs(t) do t[k] = nil end end
MASK_SOLID_BRUSHONLY, MASK_PLAYERSOLID_BRUSHONLY, CONTENTS_WATER, CONTENTS_SOLID = 0, 0, 0, 1
MASK_SOLID, CONTENTS_MONSTER = MASK_SOLID or 33570827, CONTENTS_MONSTER or 33554432

local function CV(v) return { GetFloat = function() return v end, GetInt = function() return v end, GetBool = function() return v ~= 0 end, GetString = function() return tostring(v) end } end
TW = { CV = { Enabled = CV(1) } }
TW.ActiveBases = function() return {} end

local Root = (arg and arg[0] or "dev/tests/run_tests.lua"):gsub("dev[/\\]tests[/\\]run_tests%.lua$", "")
local Feature -- Feature(name): whether an inline feature block runs (core.txt names tests; blocks are opt-in)
do -- Which *_test.lua files run. Default: the core list (dev/tests/core.txt). TW_TEST_ONLY=a,b adds feature tests to it;
	-- TW_TEST_ALL=1 runs every test; TW_TEST_SKIP=a,b leaves tests out (check.py runs the slow ones in their own processes).
	local Run, Skip, All = {}, {}, os.getenv("TW_TEST_ALL") == "1"
	for name in (os.getenv("TW_TEST_SKIP") or ""):gmatch("[^,]+") do Skip[name] = true end
	for name in (os.getenv("TW_TEST_ONLY") or ""):gmatch("[^,]+") do Run[name] = true end
	if not All then
		local fh = assert(io.open(Root .. "dev/tests/core.txt", "rb"), "dev/tests/core.txt is missing")
		for line in fh:lines() do local name = line:match("^([%w_]+_test)%s*$") if name then Run[name] = true end end
		fh:close()
	end
	Feature = function(name) return All or Run[name] == true end
	local Load = dofile
	dofile = function(path, ...)
		local name = type(path) == "string" and path:match("dev/tests/([%w_]+_test)%.lua$")
		if name and (Skip[name] or not (All or Run[name])) then return function() end end
		return Load(path, ...)
	end
	print(All and "tests: all" or "tests: core" .. ((os.getenv("TW_TEST_ONLY") or "") ~= "" and " + " .. os.getenv("TW_TEST_ONLY") or ""))
end
dofile(Root .. "lua/tw/sv_patches.lua") -- the patch registry every guard and swap goes through
dofile(Root .. "lua/tw/sv_providers.lua") -- the provider registry, then the ACF provider
dofile(Root .. "lua/tw/sv_acf_compat.lua") -- ACF link accessors (dev and master formats)
dofile(Root .. "lua/tw/sv_acf_provider.lua")
dofile(Root .. "lua/tw/sv_tick.lua")
dofile(Root .. "lua/tw/sv_adapt.lua")
dofile(Root .. "lua/tw/sv_graph.lua") -- before the nav files, as in autorun
dofile(Root .. "lua/tw/sv_field.lua")
dofile(Root .. "lua/tw/sv_nav.lua")
dofile(Root .. "lua/tw/sv_route.lua")
dofile(Root .. "lua/tw/sv_netcheck.lua")
dofile(Root .. "lua/tw/sv_acf_netcheck.lua")

-- Bundled ACF public dupe packs -----------------------------------------------------------------
isstring = function(v) return type(v) == "string" end
isnumber = function(v) return type(v) == "number" end
istable = function(v) return type(v) == "table" end
do -- load the real type table from sh_config.lua with just enough mocks
	local SavedPB = TW
	FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY, SERVER = 1, 2, 4, false
	CreateConVar = function(_, def) return CV(tonumber(def) or 0) end
	TW = {}
	dofile(Root .. "lua/tw/sh_config.lua")
	dofile(Root .. "lua/tw/sh_doctrine.lua") -- doctrine profiles, as the loader does before the factions
	SavedPB.Types, SavedPB.TypeOrder, SavedPB.NormalizeType, SavedPB.TypeTraits = TW.Types, TW.TypeOrder, TW.NormalizeType, TW.TypeTraits
	SavedPB.Tactics, SavedPB.TacticIdx, SavedPB.L, SavedPB.LSlug, SavedPB.LT = TW.Tactics, TW.TacticIdx, TW.L, TW.LSlug, TW.LT
	SavedPB.DiffOf, SavedPB.Skill = TW.DiffOf, SavedPB.Skill or TW.Skill
	SavedPB.Doctrine = TW.Doctrine
	SavedPB.Print, SavedPB.MsgN, SavedPB.Msg, SavedPB.MsgC = TW.Print, TW.MsgN, TW.Msg, TW.MsgC
	-- A setting a test does not mock reads as its registry default (sh_config.lua), as on a fresh server.
	SavedPB.CVInfo, SavedPB.InfantryKinds, SavedPB.BaseLimits = TW.CVInfo, TW.InfantryKinds, TW.BaseLimits
	setmetatable(SavedPB.CV, { __index = TW.CV })
	-- Permission tiers: tw_menu_admin_only 0 opens edit to everyone but never destructive or debug tools.
	local Allowed = TW.Allowed
	local SavedGame, SavedCAMI, AdminOnly = game, CAMI, 0
	game, CAMI = { SinglePlayer = function() return false end }, nil
	TW.CV.AdminOnly = { GetBool = function() return AdminOnly ~= 0 end }
	local function Ply(admin, super, host) return { Valid = true, IsAdmin = function() return admin end, IsSuperAdmin = function() return super end,
		IsListenServerHost = function() return host end } end
	local Pleb, Admin, Super, Host = Ply(false, false, false), Ply(true, false, false), Ply(true, true, false), Ply(false, false, true)
	Check(Allowed(Pleb, "edit") and not Allowed(Pleb, "destructive") and not Allowed(Pleb, "debug") and Allowed(Pleb, "info"),
		"permissions: with the menu open to all, a player may edit but never despawn, end wars or use debug tools")
	AdminOnly = 1
	Check(not Allowed(Pleb, "edit") and Allowed(Admin, "edit") and Allowed(Admin, "destructive") and not Allowed(Admin, "debug")
		and Allowed(Super, "debug") and Allowed(Host, "destructive") and Allowed(Host, "debug") and Allowed(nil, "debug") and not Allowed(Admin, "bogus"),
		"permissions: admins destroy, superadmins and the listen host debug, the console does anything, unknown tiers are refused")
	game, CAMI = SavedGame, SavedCAMI
	SavedPB.Allowed, SavedPB.CanEdit = TW.Allowed, TW.CanEdit
	TW = SavedPB
end
dofile(Root .. "lua/tw/sv_packs.lua")

local Parsed = TW.Packs.ParseSQL([[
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
Check(TW.NormalizeType("Light Tank") == "LT" and TW.NormalizeType("LT") == "LT" and TW.NormalizeType("Fighter") == nil, "ACF type spellings normalize")

-- Against the real ACF-3 checkout when present (path override: TW_ACF_ROOT env var).
local AcfRoot = os.getenv("TW_ACF_ROOT") or "C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/ACF-3/"
local function ReadReal(path) local f = io.open(AcfRoot .. path, "rb") if not f then return end local t = f:read("*a") f:close() return t end
if ReadReal("data_static/acf_public_dupes/schema.txt") then
	local Dirs = {}
	local P = io.popen('dir /b /ad "' .. (AcfRoot .. "data_static/acf_public_dupes"):gsub("/", "\\") .. '" 2>nul')
	for L in P:lines() do Dirs[#Dirs + 1] = L end
	P:close()
	local List = TW.Packs.Scan(ReadReal, function() return Dirs end)
	local Ground, Air, Untyped, Missing = 0, 0, 0, 0
	for _, E in ipairs(List) do
		if E.Mobility == "Aircraft" or E.Mobility == "Other" then Air = Air + 1 -- not ground vehicles (TW lists them disabled)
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

local function Guarded(name, fn)
	local ok, err = pcall(fn)
	if not ok then ErrorNoHalt("[TW] timer " .. name .. ": " .. tostring(err)) end
end
local function Tick()
	Now = Now + 0.015
	local due = {}
	for name, t in pairs(Timers) do if Now >= t.Next then due[#due + 1] = name end end
	table.sort(due)
	for _, name in ipairs(due) do
		local t = Timers[name]
		if t then
			t.Next = Now + t.Delay
			if t.Reps == 1 then Timers[name] = nil end
			Guarded(name, t.Fn)
		end
	end
	local ids = {}
	for id in pairs(Hooks.Tick or {}) do ids[#ids + 1] = id end
	table.sort(ids)
	for _, id in ipairs(ids) do if Hooks.Tick[id] then Guarded(id, Hooks.Tick[id]) end end
end

-- Build a 20x20 grid graph with a wall at x = 10 except a gap at y = 18 ---------------------------
local Nav = TW.Nav
local Pos, Adj, Comp, Hash = {}, {}, {}, {}
local function Id(x, y) return x * 20 + y + 1 end
for X = 0, 19 do
	for Y = 0, 19 do
		Pos[Id(X, Y)], Adj[Id(X, Y)], Comp[Id(X, Y)] = Vector(X * 400, Y * 400, 0), {}, 1
	end
end
local function Blocked(x) return x == 10 end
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
Nav.Pos, Nav.Adj, Nav.Comp, Nav.Hash, Nav.Count, Nav.Ready = Pos, Adj, Comp, Hash, 400, true

-- Nearest
Check(Nav.Nearest(Vector(810, 790, 0)) == Id(2, 2), "Nearest picks the closest grid node")
Check(Nav.Nearest(Vector(-5000, -5000, 0)) == Id(0, 0), "Nearest falls back to brute force far outside the hash")
-- Server hang (dev/docs/HANG.md): an inf / huge position made the grid walks in Nearest and MarkBad loop forever (inf + 1 == inf).
-- A count hook turns a regression into a failure instead of a frozen test run.
for _, Bad in ipairs({ math.huge, -math.huge, 1e30, 0 / 0 }) do
	local Ok, Err = pcall(function()
		debug.sethook(function() error("endless loop") end, "", 5e6)
		local n = Nav.Nearest(Vector(Bad, 0, 0))
		Nav.MarkBad(Vector(0, Bad, 0), 5)
		debug.sethook()
		return n
	end)
	debug.sethook()
	Check(Ok and Err == nil, "Nearest / MarkBad return at once for a non-finite position " .. tostring(Bad) .. " (" .. tostring(Err) .. ")")
end

-- Path around the wall
local Result
Nav.Request({}, Vector(0, 0, 0), Vector(7600, 0, 0), nil, function(p) Result = p end)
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

-- Hull-aware smoothing (task mobility-2): a wide hull's waypoints move off a wall beside the corridor; the graph is untouched.
TestWall = function(t) -- a wall along x = 3500, 100 u west of the route's long northward leg at x = 3600
	local a, b = t.start.x, t.endpos.x
	if (a - 3500) * (b - 3500) < 0 then return (3500 - a) / (b - a) end
	return 1
end
local Wide
Nav.Request({ 3 }, Vector(0, 0, 0), Vector(7600, 0, 0), nil, function(p) Wide = p end, { Width = 200 })
for _ = 1, 5 do Tick() end
TestWall = nil
local Off, Near = true, 0
for _, P in ipairs(Wide or {}) do
	if P.x > 3500 and P.x < 3700 and P.y > 1000 and P.y < 6000 then Near = Near + 1 Off = Off and P.x > 3600 + 25 end
end
Check(Wide and Near > 0 and Off, "wide-hull waypoints near a wall are moved off it (" .. Near .. " near)")
Check(Pos[Id(0, 18)].y == 7200 and Pos[Id(19, 18)].y == 7200, "smoothing never moves the graph's own nodes")

-- Avoidance penalty steers a straight route away from a danger point
local Straight, Avoided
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
Nav.Request({}, Vector(0, 4000, 0), Vector(7600, 4000, 0), nil, function(p) Straight = p end)
Nav.Request({ 2 }, Vector(0, 4000, 0), Vector(7600, 4000, 0), { { Vector(3800, 4000, 0), 1500 * 1500, 10 } }, function(p) Avoided = p end)
for _ = 1, 5 do Tick() end
local function SegDist(a, b, c)
	local ab, ac = b - a, c - a
	local l = ab:Dot(ab)
	local t = l > 0 and math.Clamp(ac:Dot(ab) / l, 0, 1) or 0
	return (a + ab * t):Distance(c)
end
local function MinDistTo(path, c)
	local m, prev = math.huge, Vector(0, 4000, 0)
	for _, p in ipairs(path or {}) do m = math.min(m, SegDist(prev, p, c)) prev = p end
	return m
end
Check(Straight and MinDistTo(Straight, Vector(3800, 4000, 0)) < 500, "unpenalized path goes straight through")
-- Steep links (task mobility-2: vehicles stalled climbing at bigcity's yard exit): a vehicle-width search goes around a
-- steep bump on its straight line; a walker (no width) keeps the straight line.
for Y = 8, 12 do Pos[Id(10, Y)].z = 300 end
local Walk, Drive
Nav.Request({ 4 }, Vector(0, 4000, 0), Vector(7600, 4000, 0), nil, function(p) Walk = p end)
Nav.Request({ 5 }, Vector(0, 4000, 0), Vector(7600, 4000, 0), nil, function(p) Drive = p end, { Width = 100 })
for _ = 1, 5 do Tick() end
local function TopZ(p) local m = 0 for _, q in ipairs(p or {}) do m = math.max(m, q.z) end return m end
Check(Walk and TopZ(Walk) == 300 and Drive and TopZ(Drive) == 0, "vehicles route around steep links, walkers do not (" .. TopZ(Walk) .. ", " .. TopZ(Drive) .. ")")
for Y = 8, 12 do Pos[Id(10, Y)].z = 0 end
Check(Straight and #Straight <= 4, "Simplify collapses a straight run to ~2500u legs (" .. (Straight and #Straight or 0) .. " waypoints)")
-- Soldiers ask for every node (Raw) and pull the string themselves from where they stand (NC.WaypointPick): a 1000 u
-- leg is straight only from the path's own line, and a squad beside it walked into the wall (ttt_office_nightfire).
local RawPath
Nav.Request({ 6 }, Vector(0, 4000, 0), Vector(7600, 4000, 0), nil, function(p) RawPath = p end, { Raw = true })
for _ = 1, 5 do Tick() end
Check(RawPath and #RawPath >= 18 and RawPath[#RawPath]:Distance(Vector(7600, 4000, 0)) < 1, "a raw foot path keeps every node (" .. (RawPath and #RawPath or 0) .. ")")
-- A soldier's route starts at the nearest node he can walk to (Reach), not the nearest through a wall (office desks
-- and glass: first waypoints 800-900 u off, in the next room).
local Reached
Nav.Request({ 7 }, Vector(0, 4000, 0), Vector(7600, 4000, 0), nil, function(p) Reached = p end, { Raw = true, Reach = function(_, q) return q.x > 100 end })
for _ = 1, 5 do Tick() end
Check(RawPath and RawPath[1].x < 100 and Reached and Reached[1].x > 100, "a foot route starts at a node in reach (" .. (Reached and Reached[1].x or -1) .. ")")
Check(Avoided and MinDistTo(Avoided, Vector(3800, 4000, 0)) >= 1500, "penalized path flanks around the danger radius")

-- Shared mocks for the tests below: bases hostile unless allied, no player sides, no units.
local function MockBase(alliance)
	return { Alliance = alliance, GetAlliance = function(s) return s.Alliance end, GetFactionName = function() return "B" end }
end
TW.BasesHostile = function(a, b) if a == b then return false end return a.Alliance == 0 or a.Alliance ~= b.Alliance end
TW.PlayerBase = function() end
TW.Units = { All = function() return {} end }
local function PosBase(p) local b = MockBase(0) b.GetPos = function() return p end b.GetExclusion = function() return 2500 end return b end
local B1, B2 = PosBase(Vector(0, 0, 0)), PosBase(Vector(7600, 7600, 0))
TW.ActiveBases = function() return { B1, B2 } end

-- A unit whose baseplate or controller was removed mid-run must die cleanly, not throw "NULL entity"
-- (found by fail-fast in swarm runs sw2-gm_construct and sw2-gm_flatgrass, sv_unit.lua Fast) -----------
dofile(Root .. "lua/tw/sv_grid.lua")
dofile(Root .. "lua/tw/sv_carry.lua")
dofile(Root .. "lua/tw/sv_ground.lua")
dofile(Root .. "lua/tw/sv_unit.lua")
dofile(Root .. "lua/tw/sv_unit_spawn.lua")
dofile(Root .. "lua/tw/sv_unit_rescue.lua")
dofile(Root .. "lua/tw/sv_unit_render.lua")
dofile(Root .. "lua/tw/sv_unit_sense.lua")
dofile(Root .. "lua/tw/sv_unit_drive.lua")
dofile(Root .. "lua/tw/sv_unit_route.lua")
dofile(Root .. "lua/tw/sv_unit_tactics.lua")
dofile(Root .. "lua/tw/sv_unit_health.lua")
dofile(Root .. "lua/tw/sv_unit_stall.lua")
local LiveBase = { GetPos = function() return Vector() end, GetVelocity = function() return Vector() end }
for _, Case in ipairs({ { "baseplate", NULL, {} }, { "controller", LiveBase, NULL } }) do
	local Died = 0
	local Ghost = { Baseplate = Case[2], Ctrl = Case[3], Die = function() Died = Died + 1 end }
	local Ok, Err = pcall(TW.Units.Meta.Fast, Ghost, 0)
	Check(Ok and Died == 1, "Unit:Fast with a removed " .. Case[1] .. " dies cleanly (" .. tostring(Err) .. ")")
end

-- A new vehicle must never be unfrozen inside another unit: that stalled VPhysics for good (dev/docs/HANG.md) ------
do
	local function Part(lo, hi, owner) return { TW_Unit = owner, WorldSpaceAABB = function() return lo, hi end } end
	local Other = { Id = 7 }
	local Points, Removed, Activated = 100, 0, false
	local Base = { GetPoints = function() return Points end, SetPoints = function(_, p) Points = p end }
	local Mine = Part(Vector(0, 0, 0), Vector(400, 300, 150))
	local U = setmetatable({ Id = 9, Ents = { Mine }, Base = Base, Price = 40, Entry = { Name = "T" }, Controllers = {}, Spawned = 0 }, TW.Units.Meta)
	local InBox = {}
	local OldEnts, OldRemove, OldMsg = ents, TW.Vehicles and TW.Vehicles.RemoveEnts, MsgN
	ents = { FindInBox = function() return InBox end, FindByClass = function() return {} end }
	TW.Vehicles = TW.Vehicles or {}
	TW.Vehicles.RemoveEnts = function() Removed = Removed + 1 end
	MsgN = function() end
	U.Shutdown = function() end
	local Inside = Part(Vector(100, 100, 20), Vector(200, 200, 90), Other)
	InBox = { Mine, Inside, Inside, Inside }
	Check(U:SpawnIntruder() == Other, "three foreign parts inside a new vehicle's box name the intruder")
	InBox = { Mine, Inside, Inside }
	Check(U:SpawnIntruder() == nil, "two foreign parts (a neighbour touching) do not block activation")
	InBox = { Mine, Mine, Mine }
	Check(U:SpawnIntruder() == nil, "the vehicle's own parts never count")
	InBox = { Mine, Inside, Inside, Inside }
	U:Activate(100)
	Check(U.Activated ~= true and U.ActivateAt == 101 and U.Why == "spawn_blocked" and Removed == 0, "blocked spawn stays frozen and retries in 1 s")
	U:Activate(119)
	Check(Removed == 0, "still waiting before the 20 s limit")
	U:Activate(120)
	Check(Removed == 1 and Points == 140, "after 20 s blocked the vehicle is despawned with a full refund (points " .. Points .. ")")
	ents, MsgN = OldEnts, OldMsg
	TW.Vehicles.RemoveEnts = OldRemove
end

if Feature("dupe") then -- feature block (not core): TW_TEST_ONLY=dupe or TW_TEST_ALL=1 runs it; body left unindented
-- Pure-Lua AdvDupe2 v5 decoder against the Python oracle (task P4) -----------------------------------------
Angle = Angle or function(p, y, r) return { p = p, y = y, r = r } end
local function ReadFile(path)
	local f = io.open(path, "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

local IndexText = ReadFile(Root .. "dev/tests/fixtures/index.txt")
if not IndexText then
	print("SKIPPED decoder fixtures: run  python dev/tests/gen_fixtures.py")
else
	dofile(Root .. "lua/tw/sv_dupecodec.lua")
	local Codec = TW.Codec
	local JUNK = { OnDieFunctions = true, ImprovedWeight = true, SolidMod = true, ClassData = true }
	local function Skip(k) return type(k) == "table" or (type(k) == "string" and (k:sub(1, 1) == "_" or JUNK[k] or false)) end
	local function Same(a, b, path)
		if type(a) ~= type(b) then return false, path .. ": " .. type(a) .. " vs " .. type(b) end
		if type(a) ~= "table" then
			if a ~= b then return false, path .. ": " .. tostring(a) .. " vs " .. tostring(b) end
			return true
		end
		for k, v in pairs(b) do
			if not Skip(k) then
				local ok, why = Same(a[k], v, path .. "/" .. tostring(k))
				if not ok then return false, why end
			end
		end
		for k in pairs(a) do
			if not Skip(k) and b[k] == nil then return false, path .. "/" .. tostring(k) .. ": extra key" end
		end
		return true
	end

	local Count = 0
	for Name in IndexText:gmatch("[^\r\n]+") do
		Count = Count + 1
		local Body = ReadFile(Root .. "dev/tests/fixtures/" .. Name .. ".body.bin")
		local Dupe, Err = Codec.Read(Body)
		Check(Dupe ~= nil, Name .. " decodes (" .. tostring(Err) .. ")")
		if Dupe then
			local Oracle = loadfile(Root .. "dev/tests/fixtures/" .. Name .. ".oracle.txt")()
			local Ok, Why = Same(Dupe, Oracle, "dupe")
			Check(Ok, Name .. " matches the Python oracle (" .. tostring(Why) .. ")")
			-- Classification by parts (task mobility-2): the Bandidi rotorcraft (pack metadata: Tracked MBT) and the Porjee boat
			-- (one airfoil, no wheels or tracks; already unsupported as 'Other') read Air, no ground vehicle does.
			local Mob = TW.Packs.PartsMobility(Dupe.Entities)
			Check((Mob == "Air") == (Name:find("bandidi", 1, true) ~= nil or Name:find("porjee", 1, true) ~= nil), Name .. " classified by its parts as " .. tostring(Mob))
		end
	end
	Check(Count >= 16, "every bundled dupe has fixtures (" .. Count .. ")")

	-- Errors are returned, never thrown, and never accepted as data.
	local Body = ReadFile(Root .. "dev/tests/fixtures/" .. IndexText:match("[^\r\n]+") .. ".body.bin")
	for Label, Bad in pairs({ truncated = Body:sub(1, 100), empty = "", ["bad back-reference"] = "\255\247\9\0\246", ["trailing bytes"] = "\0\0" }) do
		local Ok, Val, Err = pcall(Codec.Read, Bad)
		Check(Ok and Val == nil and type(Err) == "string", "decoder rejects " .. Label .. " without throwing")
	end

	-- Back-references (tag 247): a table may be shared, and may point back at a table it sits in (real dupes do: an ACF
	-- part's _contraption.CostObj.Contraption). The dupe is measured as it expands, not as it is stored: a few bytes can
	-- name the same table ten times per level (100 values read, 10^8 to walk).
	do
		local C = string.char
		local shared = Codec.Read(C(254) .. C(254) .. C(253) .. C(246) .. C(247, 2, 0) .. C(246))
		Check(type(shared) == "table" and shared[1] == shared[2] and shared[1][1] == true, "decoder keeps a table that is shared, not nested in itself")
		local okC, valC, errC = pcall(Codec.Read, C(255) .. C(1) .. "a" .. C(247, 1, 0) .. C(246))
		Check(okC and type(valC) == "table" and valC.a == valC, "decoder reads a table that points back at itself as one pointer (" .. tostring(errC) .. ")")
		local bomb = C(254) .. C(254) .. C(253):rep(10) .. C(246)
		for k = 3, 9 do bomb = bomb .. C(254) .. C(247, k - 1, 0):rep(10) .. C(246) end
		bomb = bomb .. C(246)
		local t0 = os.clock()
		local okB, valB, errB = pcall(Codec.Read, bomb)
		Check(okB and valB == nil and tostring(errB):find("expands", 1, true) ~= nil and os.clock() - t0 < 1,
			"decoder rejects " .. #bomb .. " bytes that expand to 10^8 values (" .. tostring(errB) .. ")")
	end

	-- Container: magic, revision, info block, payload handed to util.Decompress with a size cap.
	local Raw = ReadFile(Root .. "dev/tests/fixtures/" .. IndexText:match("[^\r\n]+") .. ".raw.bin")
	local Asked
	util.Decompress = function(payload, max) Asked = max return Body end
	local Info, Got = Codec.Parse(Raw)
	Check(Info ~= nil and Got == Body and Asked == Codec.MaxSize and Info.check == "\r\n\t\n", "container parses and requests a capped decompress")
	local NoMagic = Codec.Parse("XXXX" .. Raw:sub(5))
	Check(NoMagic == nil, "container with wrong magic is rejected")
	local Rev4 = Codec.Parse(Raw:sub(1, 4) .. "\4" .. Raw:sub(6))
	Check(Rev4 == nil, "container with an unsupported revision is rejected")
end
end -- dupe

-- A vehicle starting on a tiny disconnected island still gets a real route (found on gm_bigcity: 72 components) ---
do
	local Island = 401
	Pos[Island], Adj[Island], Comp[Island] = Vector(-60, -60, 0), {}, 2
	local K = math.floor(-60 / 512) * 65536 + math.floor(-60 / 512)
	Hash[K] = Hash[K] or {}
	table.insert(Hash[K], Island)
	Nav.Count = 401
	local Got
	Nav.Request({}, Vector(-60, -60, 0), Vector(7600, 0, 0), nil, function(p) Got = p end)
	for _ = 1, 5 do Tick() end
	Check(Got ~= nil and #Got >= 2, "path from a one-node island routes through the goal's component (" .. tostring(Got and #Got) .. " waypoints)")
	table.remove(Hash[K])
	Pos[Island], Adj[Island], Comp[Island] = nil, nil, nil
	Nav.Count = 400
end

-- Mobility: wide vehicles keep to wide corridors, a stuck spot is avoided and then forgotten, modes give other routes ---
do
	local function Route(opts, from, to)
		local got
		Nav.Request({}, from, to, nil, function(p) got = p end, opts)
		for _ = 1, 8 do Tick() end
		return got
	end
	local function MinMid(path, pred)
		local m = math.huge
		for i = 1, #path - 1 do m = math.min(m, pred(path[i])) end
		return m
	end
	-- the straight row y = 4000 (Y = 10) is a narrow lane (100 u), everything else is a 600 u road
	Nav.Wid = {}
	for N = 1, 400 do Nav.Wid[N] = 600 end
	for X = 0, 19 do Nav.Wid[Id(X, 10)] = 100 end
	local From, To = Vector(0, 4000, 0), Vector(7600, 4000, 0)
	local Narrow = Route({ Width = 80, Mode = 1 }, From, To)
	local Wide = Route({ Width = 300, Mode = 2 }, From, To)
	Check(Narrow and MinMid(Narrow, function(p) return math.abs(p.y - 4000) end) < 1, "a narrow vehicle takes the short lane")
	Check(Wide and MinMid(Wide, function(p) return math.abs(p.y - 4000) end) > 300, "a wide vehicle leaves the narrow lane for the road")
	Nav.Wid = nil

	-- a spot marked bad is steered around, and forgotten once the memory has faded
	TW.Field.Reset()
	local Bad = Vector(3800, 4000, 0)
	Nav.MarkBad(Bad, 20, 450)
	local Around = Route({ Mode = 1 }, From, To)
	Check(Around and MinDistTo(Around, Bad) >= 400, "a stuck spot is routed around (" .. string.format("%.0f", Around and MinDistTo(Around, Bad) or -1) .. " u)")
	Now = Now + 400
	local Healed = Route({ Mode = 1 }, From, To)
	Check(Healed and MinDistTo(Healed, Bad) < 500, "the stuck-spot penalty fades away")
	TW.Field.Reset()
	-- a side routes around where it lost troops; another side's losses are not its concern
	TW.Field.Deposit("loss:1", Bad.x, Bad.y, 20, 450, Now)
	local Mine = Route({ Mode = 1, Loss = "loss:1" }, From, To)
	local Theirs = Route({ Mode = 1, Loss = "loss:2" }, From, To)
	Check(Mine and MinDistTo(Mine, Bad) >= 400, "a side routes around its own losses")
	Check(Theirs and MinDistTo(Theirs, Bad) < 500, "another side's losses do not bend a route")
	TW.Field.Reset()

	-- mode 3 offers a different route than mode 1 for some seeds
	local Base = Route({ Mode = 1 }, From, To)
	local Differs = false
	for Seed = 1, 6 do
		local Alt = Route({ Mode = 3, Seed = Seed }, From, To)
		if Alt and Base and (#Alt ~= #Base or MinDistTo(Alt, Vector(3800, 4000, 0)) > 150) then Differs = true end
	end
	Check(Differs, "alt mode finds a different route")
	Check(Nav.Stats.Searches >= 7 and Nav.Stats.WorstSliceMs >= 0, "nav stats are counted")
end

-- Adaptive choice (R2): finds the best option, recovers when it fails, resists a flooding reporter -------------
dofile(Root .. "lua/tw/sv_adapt.lua")
do
	local Seed = 12345
	local function Rand() Seed = (Seed * 1103515245 + 12345) % 2147483648 return Seed / 2147483648 end
	local Chance = { good = 0.8, mid = 0.5, bad = 0.2 }
	local Opts = { { Key = "good", Prior = 0.5 }, { Key = "mid", Prior = 0.5 }, { Key = "bad", Prior = 0.5 } }

	local S = TW.Adapt.New({ Rand = Rand })
	local function Run(sel, n, src)
		local picks = {}
		for i = 1, n do
			local k = sel:Choose("c", Opts)
			picks[k] = (picks[k] or 0) + 1
			sel:Report("c", k, Rand() < Chance[k] and 1 or 0, src and (src .. (i % 20)) or "u" .. (i % 20))
		end
		return picks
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
	local T = TW.Adapt.New({ Rand = Rand })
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
	local U = TW.Adapt.New({ Rand = Rand })
	Check(U:Import(S:Export()) and math.abs(U:Estimate("c", "mid", 0.5) - S:Estimate("c", "mid", 0.5)) < 0.01, "adaptive: export then import keeps the estimates")
	Check(U:Import({ c = { good = { 1e308 * 10, 0 }, evil = "x" }, [5] = {} }) == true and U:Estimate("c", "good", 0.5) <= 1, "adaptive: import rejects non-finite and mistyped data")
	local Small = TW.Adapt.New({ MaxContexts = 3 })
	for I = 1, 10 do Small:Report("ctx" .. I, "k", 1, "s") end
	Check(Small.Count == 3, "adaptive: context count is bounded (" .. Small.Count .. ")")
end

-- General and intel (R6, dev/docs/GENERAL.md): behaviour on hand-built worlds, then two generals in a toy war ---------
dofile(Root .. "lua/tw/sv_quota.lua")
dofile(Root .. "lua/tw/sv_intel.lua")
dofile(Root .. "lua/tw/sv_general.lua")
dofile(Root .. "lua/tw/sv_general_think.lua")
dofile(Root .. "dev/tests/general_phases_test.lua")(Check, Root)
dofile(Root .. "dev/tests/doctrine_test.lua")(Check, Root)
dofile(Root .. "dev/tests/teamwork_test.lua")(Check, Root)
dofile(Root .. "dev/tests/frontier_test.lua")(Check, Root)
dofile(Root .. "dev/tests/nav_stale_test.lua")(Check, Root)
dofile(Root .. "dev/tests/smooth_test.lua")(Check, Root)
dofile(Root .. "dev/tests/live_world_test.lua")(Check, Root)
dofile(Root .. "dev/tests/sectors_test.lua")(Check, Root)
dofile(Root .. "dev/tests/regions_test.lua")(Check, Root)
dofile(Root .. "dev/tests/migrate_test.lua")(Check, Root)
dofile(Root .. "dev/tests/warmap_test.lua")(Check, Root)
dofile(Root .. "dev/tests/structure_test.lua")(Check, Root)
dofile(Root .. "dev/tests/contact_test.lua")(Check, Root)
dofile(Root .. "dev/tests/placer_test.lua")(Check, Root)
dofile(Root .. "dev/tests/reading_test.lua")(Check, Root)
dofile(Root .. "dev/tests/kits_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ladder_built_test.lua")(Check, Root)
dofile(Root .. "dev/tests/colony_test.lua")(Check, Root)
dofile(Root .. "dev/tests/platoon_test.lua")(Check, Root)
dofile(Root .. "dev/tests/strike_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ride_test.lua")(Check, Root)
dofile(Root .. "dev/tests/horde_test.lua")(Check, Root)
dofile(Root .. "dev/tests/wounded_test.lua")(Check, Root)
dofile(Root .. "dev/tests/armor_test.lua")(Check, Root)
dofile(Root .. "dev/tests/idle_test.lua")(Check, Root)dofile(Root .. "dev/tests/brush_test.lua")(Check, Root)
dofile(Root .. "dev/tests/support_test.lua")(Check, Root)
dofile(Root .. "dev/tests/snap_test.lua")(Check, Root)
dofile(Root .. "dev/tests/posts_test.lua")(Check, Root)
dofile(Root .. "dev/tests/works_test.lua")(Check, Root)
dofile(Root .. "dev/tests/fort_test.lua")(Check, Root)
dofile(Root .. "dev/tests/haul_test.lua")(Check, Root)
dofile(Root .. "dev/tests/fort_why_test.lua")(Check, Root)
dofile(Root .. "dev/tests/extract_test.lua")(Check, Root)
dofile(Root .. "dev/tests/campaign_test.lua")(Check, Root)
dofile(Root .. "dev/tests/warplan_test.lua")(Check, Root)
dofile(Root .. "dev/tests/newday_test.lua")(Check, Root)
dofile(Root .. "dev/tests/contract_test.lua")(Check, Root)
dofile(Root .. "dev/tests/veteran_test.lua")(Check, Root)
dofile(Root .. "dev/tests/drop_test.lua")(Check, Root)
dofile(Root .. "dev/tests/officer_test.lua")(Check, Root)
Check(TW.General.InFoeBase({ Foes = { Vector(0, 0, 0) }, FoeR = { 2500 } }, Vector(2000, 0, 0)) == true
	and TW.General.InFoeBase({ Foes = { Vector(0, 0, 0) }, FoeR = { 2500 } }, Vector(3000, 0, 0)) == false
	and TW.General.InFoeBase({}, Vector(0, 0, 0)) == false, "general: a hunt target inside an enemy base is recognised (no spawn camping)")
do -- one income formula, the same at every saved difficulty
	local function B(d, m) return { GetDifficulty = function() return d end, GetIncomeMult = function() return m end } end
	local SavedS = TW.Sectors
	TW.Sectors = nil
	local function Near(a, b) return math.abs(a - b) < 1e-6 end -- 25 requisition points a minute (ACF AAS), paid by the second
	Check(Near(TW.BaseIncome(B(2, 1)), 25 / 60) and Near(TW.BaseIncome(B(4, 1)), 25 / 60) and Near(TW.BaseIncome(B(1, 2)), 50 / 60),
		"income: 25 a minute x multiplier before there is territory")
	TW.Sectors = { Total = 100, Share = function() return 0.5 end }
	Check(Near(TW.BaseIncome(B(2, 1)), 37.5 / 60), "income: with territory, 25 + 25 x its share of the map's worth a minute (rigs pay the rest)")
	TW.Sectors = SavedS
end
do
	local Gen, Intel = TW.General, TW.Intel
	local Seed = 777
	local function Rand() Seed = (Seed * 1103515245 + 12345) % 2147483648 return Seed / 2147483648 end
	Gen.Counter = TW.Adapt.New({ Decay = 0.97, Rand = Rand })
	local function Pt(x, y) return { x = x, y = y, z = 0 } end
	local function Zn(id, x, y, owner, enemy, cls)
		enemy = enemy or 0
		return { Id = id, Name = "z" .. id, Pos = Pt(x, y), Radius = 600, Owner = owner, Value = 1, Contact = enemy, Enemy = enemy, EnemyCls = enemy > 0 and { [cls or "armor"] = enemy } or {} }
	end
	local function Army(n, cost, class, x, y)
		local out = {}
		for i = 1, n do out[i] = { Id = i, Cost = cost, Class = class, Pos = Pt(x + (i % 4) * 40, y + (i % 3) * 40) } end
		return out
	end
	local function World(now, zones, units, threats, roles)
		return { Now = now, Home = Pt(0, 0), Zones = zones, Units = units, Threats = threats or {}, Roles = roles or { "LT", "IFV", "MBT", "AA", "SPG" }, Income = 15 }
	end
	local function Tasks(r)
		local t = {}
		for _, o in ipairs(r.Orders) do t[o.Task] = (t[o.Task] or 0) + 1 end
		return t
	end

	-- Masses before assaulting: two tanks do not attack a zone held by 400; six do, together, keeping a reserve.
	local G = Gen.New()
	local function Z1(e) return { Zn(1, 4000, 0, 1), Zn(2, 12000, 0, -1, e or 400) } end
	-- A side with one vehicle at its cap (a small map's share) has nothing to mass with: it goes looking, it does not wait.
	do
		local Lone, Tank = Gen.New(), Army(1, 150, "MBT", 3100, 0)
		local Went
		for K = 1, 40 do
			local W = World(K * 4, Z1(), Tank)
			W.AtCap = true
			local Out = Lone:Think(W)
			for _, O in ipairs(Out.Orders) do if O.Pos then Tank[1].Pos = Pt(O.Pos.x, O.Pos.y) end end
			if Lone.Stats.Assaults > 0 then Went = K * 4 break end
		end
		Check(Went and Went <= 120, "general: a lone vehicle at the cap sets out within 120 s (" .. tostring(Went) .. ")")
	end
	local Few = Army(2, 150, "MBT", 3100, 0)
	local R
	for K = 1, 5 do R = G:Think(World(K * 4, Z1(), Few)) end
	Check(G.Stats.Assaults == 0 and R.Plan == "build-up" and R.Target and R.Target.Id == 2, "general: too weak to assault, it builds up (" .. tostring(R.Plan) .. ")")
	local More = Army(6, 150, "MBT", 3100, 0)
	R = G:Think(World(24, Z1(), More))
	local T = Tasks(R)
	Check(G.Stats.Assaults == 1 and G.Stats.MinLaunchRatio >= Gen.Cfg.AssaultRatios[1] and G.Stats.MinLaunchMargin >= 1, "general: assaults once massed over its learned threshold, ratio " .. string.format("%.2f", G.Stats.MinLaunchRatio))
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
	local Air = { Key = "p2", Cls = "air", Cost = 1500, Pos = Pt(9000, 0), Age = 0, Player = true, Toll = 1500 } -- it has been killing us
	local Roles = { "AA", "IFV", "MBT" }
	local function Wants(n)
		local c = {}
		for k = 1, n do
			local q = G:Think(World(k * 4, { Zn(1, 4000, 0, 1) }, Army(2, 100, "LT", 3100, 0), { Air }, Roles))
			c[q.Want] = (c[q.Want] or 0) + 1
			R = q
		end
		return c
	end
	local Before = Wants(60)
	Check((Before.AA or 0) > 30 and R.WantCls == "air" and R.Plan == "counter", "general: answers a player aircraft with AA (AA " .. (Before.AA or 0) .. "/60, plan " .. tostring(R.Plan) .. ")")
	for K = 1, 80 do Gen.Learn(nil, 1500, "air", "AA", 150, "light", "victim" .. K) end
	local After = Wants(60)
	Check((After.IFV or 0) > (After.AA or 0), "general: switches composition when AA keeps losing (IFV " .. (After.IFV or 0) .. " vs AA " .. (After.AA or 0) .. ")")
	Gen.Counter = TW.Adapt.New({ Decay = 0.97, Rand = Rand })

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

	-- Drivability from driving (sv_unit.lua reports 1 for a vehicle that reached its goal with at most one stall, 0.3 for
	-- one that needed the unstick hop (0.1); the roster drops a dupe whose estimate falls under 0.35 from a 0.6 prior).
	do
		local function Estimate(reports)
			local d = TW.Adapt.New({ Name = "drive test" })
			for i, o in ipairs(reports) do d:Report("drive", "dupe", o, "unit:" .. i) end
			return d:Estimate("drive", "dupe", 0.6)
		end
		local Poor = Estimate({ 1, 0.1, 0.1, 0.1, 0.1, 0.1 }) -- passed its spawn test, then stalled on five vehicles
		local Mostly = Estimate({ 1, 1, 1, 0.1, 1, 1 })       -- one vehicle in six stalled
		Check(Poor < 0.35, string.format("drivability: a dupe that keeps stalling leaves the roster (estimate %.2f)", Poor))
		Check(Mostly > 0.35, string.format("drivability: one stalled vehicle among good drives keeps the dupe (estimate %.2f)", Mostly))
	end

	-- Territory presence: only players who can be fought there count (no noclip, spectator or god-mode holding).
	if not (TW.Sectors and TW.Sectors.Fightable) then dofile(Root .. "lua/tw/sv_sectors.lua") end -- sectors_test loads it in a full run
	do
		MOVETYPE_NOCLIP, OBS_MODE_NONE = MOVETYPE_NOCLIP or 8, OBS_MODE_NONE or 0
		local function P(f) return setmetatable({ Valid = true }, { __index = {
			Alive = function() return f.Alive ~= false end, GetMoveType = function() return f.Noclip and MOVETYPE_NOCLIP or 2 end,
			GetObserverMode = function() return f.Spec and 6 or OBS_MODE_NONE end, HasGodMode = function() return f.God == true end } }) end
		local fightable = TW.Sectors.Fightable
		Check(fightable(P({})), "territory presence: a normal player counts")
		Check(not fightable(P({ Noclip = true })) and not fightable(P({ Spec = true })) and not fightable(P({ God = true }))
			and not fightable(P({ Alive = false })), "territory presence: noclip, spectator, god mode and dead players do not")
	end

	-- Player-facing text (TW.L): a translation is used when the language file has the phrase, English otherwise, and a
	-- translation whose placeholders do not fit falls back to English instead of erroring.
	do
		local SavedLang, SavedClient = language, CLIENT
		CLIENT = true
		local Phrases = { ["tw.hud.zones"] = "Zonen", ["tw.hud.infantry"] = "Infanterie x%d", ["tw.hud.hostile"] = "%d feindlich" }
		language = { GetPhrase = function(n) return Phrases[n] or n end }
		Check(TW.L("hud.zones", "Zones") == "Zonen" and TW.L("hud.infantry", "Infantry x%d", 4) == "Infanterie x4", "text: a translated phrase is used and filled in")
		Check(TW.L("hud.missing", "Hello %s", "you") == "Hello you", "text: no phrase, the English default")
		Check(TW.L("hud.hostile", "%s hostile", "Red") == "Red hostile", "text: a translation with the wrong placeholders falls back to English")
		-- Menu keys come from the English text by the same rule dev/tools/l10n.py uses (the generated file must match).
		Check(TW.LSlug("Add zone where I'm aiming") == "add_zone_where_i_m_aiming" and TW.LSlug("  End the war?  ") == "end_the_war"
			and TW.LSlug("Adjust difficulty by itself to keep the war close (recommended)") == "adjust_difficulty_by_itself_to_keep_the_war_close_recommende",
			"text: menu keys are the English text's slug, the same rule as dev/tools/l10n.py")
		Phrases["tw.menu.leave_s"] = "Verlassen: %s"
		Check(TW.LT("Leave %s", "Red") == "Verlassen: Red", "text: a menu phrase is found by its English wording")
		-- The war map paints its labels every frame: a phrase is looked up once per language, not slugged and fetched each time.
		local SavedGCV, Lang, Asked = GetConVar, "en", 0
		GetConVar = function(n) return n == "gmod_language" and { GetString = function() return Lang end } or nil end
		language = { GetPhrase = function(n) Asked = Asked + 1 return Phrases[n] or n end }
		TW.LT("Fire mission") TW.LT("Fire mission") TW.LT("Fire mission")
		Check(Asked == 1, "text: a menu phrase is looked up once per language (" .. Asked .. " lookups)")
		Asked = 0
		TW.L("hud.card_dist", "%d m away", 5) TW.L("hud.card_dist", "%d m away", 9)
		Check(Asked == 1 and TW.L("hud.card_dist", "%d m away", 7) == "7 m away", "text: a HUD phrase drawn every frame is looked up once per language (" .. Asked .. ")")
		Phrases["tw.menu.fire_mission"], Lang = "Feuerauftrag", "de"
		Check(TW.LT("Fire mission") == "Feuerauftrag" and TW.LT("Leave %s", "Blue") == "Verlassen: Blue", "text: a language change looks phrases up again")
		GetConVar, language = SavedGCV, { GetPhrase = function(n) return Phrases[n] or n end }
		CLIENT = false
		Check(TW.L("hud.zones", "Zones") == "Zones", "text: the server always uses the English default")
		language, CLIENT = SavedLang, SavedClient
	end

	-- Formation slots (Gen.Slot): the wedge's point leads, pairs fall back symmetrically; the line is centred and even.
	do
		local X1, Y1 = Gen.Slot("wedge", 0, 0, 1, 0, 1, 5, 300)
		local X2, Y2 = Gen.Slot("wedge", 0, 0, 1, 0, 2, 5, 300)
		local X3, Y3 = Gen.Slot("wedge", 0, 0, 1, 0, 3, 5, 300)
		local X4 = Gen.Slot("wedge", 0, 0, 1, 0, 4, 5, 300)
		Check(X1 == 0 and Y1 == 0 and X2 == -300 and X3 == -300 and Y2 == -Y3 and math.abs(Y2) == 300 and X4 == -600,
			"formation: wedge point at the front, pairs behind it on both sides, rows widening")
		local LA, LB = Gen.Slot("line", 100, 0, 1, 0, 1, 3, 250), Gen.Slot("line", 100, 0, 1, 0, 3, 3, 250)
		local _, YA = Gen.Slot("line", 100, 0, 1, 0, 1, 3, 250)
		local _, YM = Gen.Slot("line", 100, 0, 1, 0, 2, 3, 250)
		local _, YC = Gen.Slot("line", 100, 0, 1, 0, 3, 3, 250)
		Check(LA == 100 and LB == 100 and YM == 0 and YA == -YC and math.abs(YA) == 250, "formation: line abreast across the direction, centred")
	end

	-- Two generals in a toy war (dev/tests/general_sim.lua): they mass, keep reserves, do not thrash.
	local Sim = dofile(Root .. "dev/tests/general_sim.lua")
	math.randomseed(3)
	local W = Sim.New()
	local UnitMin = { 0, 0 }
	local Ok, Err = pcall(function()
		for _ = 1, 1200 do
			Sim.Step(W)
			for _, u in ipairs(W.Units) do UnitMin[u.Side] = UnitMin[u.Side] + 1 / 60 end
		end
	end)
	Check(Ok, "general sim: 20 minutes without an error " .. tostring(Err))
	for S = 1, 2 do
		local St = W.Sides[S].Gen.Stats
		local Opm = St.Orders / math.max(UnitMin[S], 1)
		Check(St.Assaults >= 5 and St.MinLaunchRatio >= Gen.Cfg.AssaultRatios[1] and (St.MinLaunchMargin or 0) >= 1, "general sim: side " .. S .. " assaults only when massed over its learned threshold (" .. St.Assaults .. " assaults, min ratio " .. string.format("%.2f", St.MinLaunchRatio) .. ", margin " .. string.format("%.2f", St.MinLaunchMargin or 0) .. ")")
		Check((St.AssaultOut or 0) >= 3, "general sim: side " .. S .. " teaches the assault threshold (" .. tostring(St.AssaultOut) .. " outcomes)")
		Check(St.ResHeld >= 0.8 * St.ResSamples, "general sim: side " .. S .. " keeps its reserve (" .. St.ResHeld .. "/" .. St.ResSamples .. ")")
		Check(St.Switches <= 12 and Opm <= 4, "general sim: side " .. S .. " does not thrash (" .. St.Switches .. " switches, " .. string.format("%.1f", Opm) .. " orders per unit-minute)")
	end
	Check(W.Deaths > 5, "general sim: the generals do fight (" .. W.Deaths .. " deaths)")
	Check(W.Sides[1].Gen.Stats.Scouts + W.Sides[2].Gen.Stats.Scouts > 0, "general sim: a light tank scouts the objective while the main body stages (" .. (W.Sides[1].Gen.Stats.Scouts + W.Sides[2].Gen.Stats.Scouts) .. " scout orders)")
	Check(W.Sides[1].Gen.Stats.Supports + W.Sides[2].Gen.Stats.Supports > 0, "general sim: assault waves hold their artillery back in fire support (" .. (W.Sides[1].Gen.Stats.Supports + W.Sides[2].Gen.Stats.Supports) .. " support orders)")
	print(string.format("  general sim (20 min): exchange ratio side1 %.2f side2 %.2f, zones %d/%d", Sim.Ratio(W, 1), Sim.Ratio(W, 2), Sim.Held(W, 1), Sim.Held(W, 2)))
	math.randomseed(3)
	local N = Sim.New({ Naive = 2 })
	Sim.Run(N, 1200)
	print(string.format("  general sim vs naive rusher: exchange ratio %.2f, zones %d vs %d (informational, see dev/docs/GENERAL.md)", Sim.Ratio(N, 1), Sim.Held(N, 1), Sim.Held(N, 2)))
	-- No progress (the live soak's stalemate): both sides capped at 4 units for 20 minutes, where staging can stall for
	-- good. With ForceProgress a side that cannot grow and has not launched for NoProgress s attacks anyway.
	do
		local SavedMax, SavedFP, SavedCounter, SavedAssault = Sim.MaxUnits, Gen.Cfg.ForceProgress, Gen.Counter, Gen.Assault
		local Result = {}
		for _, On in ipairs({ false, true }) do
			Gen.Cfg.ForceProgress = On
			local Forced, Deaths, Assaults = 0, 0, 0
			for Seed = 1, 6 do
				Sim.MaxUnits = 4
				-- both passes start from the same learners: what one pass learned must not decide the other
				Gen.Counter, Gen.Assault = TW.Adapt.New({ Name = "counter", Decay = 0.97 }), TW.Adapt.New({ Name = "assault ratio", Decay = 0.9 })
				math.randomseed(Seed)
				local X = Sim.New()
				Sim.Run(X, 1200)
				for S = 1, 2 do Forced = Forced + (X.Sides[S].Gen.Stats.Forced or 0) Assaults = Assaults + X.Sides[S].Gen.Stats.Assaults end
				Deaths = Deaths + X.Deaths
			end
			Result[On] = { Forced = Forced, Deaths = Deaths, Assaults = Assaults }
		end
		Sim.MaxUnits, Gen.Cfg.ForceProgress, Gen.Counter, Gen.Assault = SavedMax, SavedFP, SavedCounter, SavedAssault
		print(string.format("  capped war (4 units, 6 seeds): no-progress off: %d assaults, %d deaths; on: %d assaults (%d forced), %d deaths",
			Result[false].Assaults, Result[false].Deaths, Result[true].Assaults, Result[true].Forced, Result[true].Deaths))
		Check(Result[false].Forced == 0 and Result[true].Assaults >= Result[false].Assaults, "no progress: forced launches only with the rule on, and never fewer assaults")
	end

	-- A/B of general features (dev/docs/GENERAL.md): TW_GEN_AB=Formations,Scout [TW_GEN_OFF=...] runs each named Cfg flag off and on over
	-- seeds 1-8 (TW_GEN_AB_SEEDS=N for more), every game from fresh learned state (the counter and assault-ratio records are global and would
	-- otherwise carry one game's lessons into the next and confound the comparison).
	local AB = os.getenv("TW_GEN_AB")
	if AB then
		local SavedC, SavedA = Gen.Counter, Gen.Assault
		local Off = {} -- TW_GEN_OFF=Scout holds those flags off for the whole A/B (to measure combinations)
		for F in (os.getenv("TW_GEN_OFF") or ""):gmatch("[%w_]+") do Off[F] = Gen.Cfg[F] Gen.Cfg[F] = false end
		local function Fresh()
			Gen.Counter = TW.Adapt.New({ Name = "counter", Decay = 0.97 })
			Gen.Assault = TW.Adapt.New({ Name = "assault ratio", Decay = 0.9 })
		end
		for Flag in AB:gmatch("[%w_]+") do
			local Saved = Gen.Cfg[Flag]
			for _, On in ipairs({ false, true }) do
				Gen.Cfg[Flag] = On
				local K, L, Zn, D = 0, 0, 0, 0
				for Seed = 1, tonumber(os.getenv("TW_GEN_AB_SEEDS") or 8) do
					Fresh() math.randomseed(Seed)
					local X = Sim.New({ Naive = 2 }) Sim.Run(X, 1200)
					K, L, Zn = K + X.Sides[1].Killed, L + X.Sides[1].Lost, Zn + Sim.Held(X, 1) - Sim.Held(X, 2)
					Fresh() math.randomseed(Seed)
					local Y = Sim.New() Sim.Run(Y, 1200)
					D = D + Y.Deaths
				end
				print(string.format("  A/B %s=%s: vs rusher killed %.0f lost %.0f (exchange %.2f), zone margin %+d; general vs general deaths %d",
					Flag, tostring(On), K, L, K / math.max(L, 1), Zn, D))
			end
			Gen.Cfg[Flag] = Saved
		end
		Gen.Counter, Gen.Assault = SavedC, SavedA
		for F, V in pairs(Off) do Gen.Cfg[F] = V end
	end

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


-- Net validation, rate limits, placement, diagnosis, auto difficulty (lua/tw/sv_netcheck.lua) -----------------------
do
	dofile(Root .. "lua/tw/sv_netcheck.lua")
	dofile(Root .. "lua/tw/sv_acf_netcheck.lua")
	local NC = TW.NetCheck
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
		Alliance = 1e9, Active = "yes", AutoDiff = false, ID = "evil", Infantry = "nope", Roster = { "a", 5, string.rep("z", 300), "b" } }, function(k) return k == "combine" end)
	Check(Cfg.Name == "Foo" and Cfg.Color.x == 1 and Cfg.Color.y == 0 and Cfg.Color.z == 1, "net: CleanConfig name and colour clamped (NaN colour channel falls back)")
	Check(Cfg.Difficulty == 4 and Cfg.MaxUnits == 0 and Cfg.Exclusion == 500 and Cfg.Income == nil and Cfg.Alliance == 99, "net: CleanConfig numbers clamped, inf dropped")
	Check(Cfg.Active == nil and Cfg.AutoDiff == nil and Cfg.ID == nil and Cfg.Infantry == nil, "net: CleanConfig drops wrong types, unknown keys and unknown infantry kinds")
	Check(#Cfg.Roster == 2 and Cfg.Roster[1] == "a" and Cfg.Roster[2] == "b", "net: CleanConfig roster keeps only short strings")
	local BigRoster = {} for I = 1, 500 do BigRoster[I] = "v" .. I end
	Check(#NC.CleanConfig({ Roster = BigRoster }).Roster == 64, "net: CleanConfig roster is capped")
	Check(NC.CleanConfig({ Infantry = "combine" }, function(k) return k == "combine" end).Infantry == "combine", "net: CleanConfig accepts a known infantry kind")
	-- base_supply: an admin's grant moves a side's supply within [0, cap]; junk amounts change nothing
	Check(NC.Grant and NC.Grant(1000, 500, 2500) == 1500 and NC.Grant(2400, 500, 2500) == 2500 and NC.Grant(300, -500, 2500) == 0, "net: Grant adds, takes and stays inside the treasury")
	Check(NC.Grant and NC.Grant(1000, nan, 2500) == 1000 and NC.Grant(1000, inf, 2500) == 1000 and NC.Grant(1000, "9", 2500) == 1000, "net: Grant ignores NaN, inf and strings")
	do -- the base form's sliders and the server clamp read one table, so Apply never silently cuts a saved value
		local L = TW.BaseLimits or {}
		local Hi = NC.CleanConfig({ Alliance = 1e9, Difficulty = 99, MaxUnits = 1e9, Exclusion = 1e9, Income = 1e9 })
		local ok = L.Exclusion ~= nil
		for K, R in pairs(L) do ok = ok and Hi[K] == R[2] end
		local Src = dofile(Root .. "dev/tests/menu_source.lua")(Root)
		Check(ok and Src:find("TW.BaseLimits", 1, true) and not Src:find("Slider(500, 12000)", 1, true),
			"net: base form sliders and CleanConfig share TW.BaseLimits")
	end

	-- convars
	local Fake = { GetMin = function() return 1 end, GetMax = function() return 10 end }
	Check(NC.CvarValue("max_units", Fake, 50) == "10" and NC.CvarValue("max_units", Fake, -3) == "1" and NC.CvarValue("max_units", Fake, true) == "1", "net: CvarValue clamps to the convar's own bounds")
	Check(NC.CvarValue("max_units", Fake, nan) == nil and NC.CvarValue("max_units", Fake, "x") == nil and NC.CvarValue("max_units", Fake, {}) == nil and NC.CvarValue("max_units", nil, 1) == nil, "net: CvarValue rejects junk")
	Check(NC.CvarValue("nav_source", Fake, "grid") == "grid" and NC.CvarValue("nav_source", Fake, "rm -rf") == nil and NC.CvarValue("nav_source", Fake, 3) == nil, "net: string convars are whitelisted")
	Check(NC.CvarValue("factions", Fake, "zombies,antlions") == "zombies,antlions" and NC.CvarValue("factions", Fake, "") == ""
		and NC.CvarValue("factions", Fake, "rebels; quit") == nil and NC.CvarValue("factions", Fake, "a,,b") == nil
		and NC.CvarValue("factions", Fake, string.rep("a", 201)) == nil and NC.CvarValue("factions", Fake, 3) == nil,
		"net: tw_factions takes faction ids, comma separated, and nothing else")

	-- every command in sv_net.lua has a spec row and the other way round
	local F = io.open(Root .. "lua/tw/sv_net.lua", "rb")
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
		Check(NC.CmdSpec.war_end.Tier == "destructive" and NC.CmdSpec.base_remove.Tier == "destructive"
			and NC.CmdSpec.base_update.Tier == nil, "net: removing, despawning and ending the war are destructive-tier commands")
	end

	-- placement
	local Pts = NC.WantPoints(0, 0, 90, 2, 1000)
	Check(#Pts == 2 and math.abs(Pts[1].y - 1000) < 1e-6 and math.abs(Pts[2].y + 1000) < 1e-6, "war: two armies are placed on opposite sides")
	Check(NC.WarSeparation(100000) <= 85000 and NC.WarSeparation(4000) <= 3400 and NC.WarSeparation(4000) >= 1500, "war: separation scales with the map and stays inside it (map-wide, STATE 185)")
	-- Start a battle on a war that is already there (bases restored from a save, or a war begun earlier) turns that
	-- war into the battle: it used to answer "a war is already running" and do nothing.
	-- A vehicle's reach attempt measures the way left along its route, not the straight line: in a city the right route
	-- runs around a block, gaining no straight-line ground for a while, and was thrown away as stalled while driven.
	do
		local p = { { x = 0, y = 0 }, { x = 1000, y = 0 }, { x = 1000, y = 1000 } }
		local goal = { x = 0, y = 1000 }
		Check(math.abs(NC.RouteLeft({ x = 0, y = 0 }, p, 2, goal) - 3000) < 1, "route left: to the next waypoint, the rest, then the goal")
		Check(math.abs(NC.RouteLeft({ x = 500, y = 0 }, p, 2, goal) - 2500) < 1, "route left: shrinks while driving away from the goal")
		Check(math.abs(NC.RouteLeft({ x = 0, y = 0 }, nil, 1, goal) - 1000) < 1 and math.abs(NC.RouteLeft({ x = 0, y = 0 }, p, 9, goal) - 1000) < 1,
			"route left: no route (or past its end) is the straight line")
		Check(io.open(Root .. "lua/tw/sv_unit_route.lua", "rb"):read("*a"):find("NetCheck.RouteLeft(", 1, true) ~= nil and io.open(Root .. "lua/tw/sv_unit_route.lua", "rb"):read("*a"):find("Basis = function() return me.Path end", 1, true) ~= nil, "route left: the reach probe uses it, measured along the current route")
	end
	Check(io.open(Root .. "lua/tw/sv_tick.lua", "rb"):read("*a"):find("TW.Battle and", 1, true) ~= nil, "battle: tw_status says when a battle is on")
	Check(NC.BattleStart(true, false, 2) == "new" and NC.BattleStart(true, false, 0) == "running" and NC.BattleStart(false, false, 0) == nil
		and NC.BattleStart(true, true, 1) == nil, "battle: a running war becomes the battle; adding a side is not one")
	Check(io.open(Root .. "lua/tw/sv_war.lua", "rb"):read("*a"):find('NC.BattleStart(', 1, true) ~= nil, "battle: War.Start asks it")
	-- An event battle keeps the map's own separation: the armies start far apart and drive to the fight (the approach
	-- is part of the battle), so nothing shortens it.
	Check(NC.BattleSeparation == nil and not io.open(Root .. "lua/tw/sv_war_place.lua", "rb"):read("*a"):find("TW.Battle", 1, true), "battle: armies start as far apart as in any war")
	Check(NC.ExclusionFor(100000, 2500) == 2500 and NC.ExclusionFor(3000, 2500) == 900 and NC.ExclusionFor(2000, 2500) == 600, "war: safe radius shrinks on small maps")
	-- On a tiny map (bases a few hundred units apart) a 600 u radius covered the whole map: no zone fitted between the
	-- bases and, with nobody ever outside their own base, nobody fired. The radius stays under half the gap.
	Check(NC.ExclusionFor(400, 2500) <= 400 * 0.45 and NC.ExclusionFor(400, 2500) >= 100 and NC.ExclusionFor(1000, 2500) <= 450
		and NC.ExclusionFor(1500, 2500) == 600, "war: on a tiny map the safe radius leaves ground between the bases (" .. NC.ExclusionFor(400, 2500) .. ")")
	Check(NC.Extent({}) == 0 and NC.Extent({ { x = 0, y = 0 }, { x = 300, y = 100 } }) == 300, "war: extent of no or two points")
	do
		-- Soldiers on a map linked on foot walk TW's path node by node (links a soldier's box passed), from close by:
		-- a 450 u straight leg left the deck of ttt_roy_the_ship and nobody moved. A waypoint is still farther off
		-- than the 200 u a soldier counts as arrived.
		local Done, Near = NC.PathStep(true, 450)
		local DoneOpen, NearOpen = NC.PathStep(false, 450)
		Check(Done > 200 and Done <= 250 and Near <= 2 * Done and DoneOpen == 350 and NearOpen == 900, "infantry: path steps on a foot-linked map (" .. Done .. ", " .. Near .. ")")
		-- A squad heads for the farthest of the next waypoints its soldiers can walk to straight (same floor), and asks
		-- for a new path when not even the current one is in reach: squads that drifted off the line of their path were
		-- sent back 465 u, or into the wall of the room beside the corridor (ttt_office_nightfire: 9 of 12 squads).
		do
			local P = { { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 }, { x = 400, y = 0, z = 0 }, { x = 600, y = 0, z = 0 }, { x = 800, y = 0, z = 0 }, { x = 800, y = 400, z = 300 } }
			local function Open() return true end
			local function WallPast(x) return function(_, q) return q.x <= x end end
			local I, Lost = NC.WaypointPick(P, 2, { x = 500, y = 0, z = 0 }, 210, 3, Open)
			Check(I == 5 and not Lost, "infantry waypoint: skips ahead to the farthest in reach (" .. I .. ")")
			I, Lost = NC.WaypointPick(P, 2, { x = 500, y = 0, z = 0 }, 210, 3, WallPast(600))
			Check(I == 4 and not Lost, "infantry waypoint: not past a wall (" .. I .. ")")
			I, Lost = NC.WaypointPick(P, 4, { x = 500, y = 0, z = 0 }, 210, 3, Open)
			Check(I == 5 and not Lost, "infantry waypoint: not to one on another floor (" .. I .. ")")
			I, Lost = NC.WaypointPick(P, 2, { x = 100, y = 300, z = 0 }, 210, 3, function() return false end)
			Check(I == 2 and Lost, "infantry waypoint: none in reach asks a new path")
			I, Lost = NC.WaypointPick(P, 2, { x = 150, y = 0, z = 0 }, 210, 0, Open)
			Check(I == 3 and not Lost, "infantry waypoint: a passed one still counts as passed (" .. I .. ")")
		end
		-- A squad with an order that has not moved 150 u in 30 s is stuck (the engine walk stopped at a wedge: alstoybarn's squads
	-- sat 100-300 u short of their goals for whole runs). Moving resets the clock; a fighting squad is not stuck.
	do
		local Fresh, Rec = NC.Stuck(nil, Vector(0, 0, 0), 10)
		Check(not Fresh and Rec.T == 10, "stuck: a squad with no record is not stuck and starts one")
		local Still, Rec2 = NC.Stuck(Rec, Vector(20, 0, 0), 25)
		Check(not Still and Rec2.T == 10, "stuck: 15 s and 20 u is not stuck yet, and the clock keeps running")
		local Gone, Rec3 = NC.Stuck(Rec2, Vector(20, 0, 0), 41)
		Check(Gone and Rec3 == Rec2, "stuck: 31 s within 150 u is stuck")
		local Moved, Rec4 = NC.Stuck(Rec2, Vector(400, 0, 0), 41)
		Check(not Moved and Rec4.T == 41, "stuck: moving 150 u or more restarts the clock")
	end
	-- A leg's ground is looked for under the ceiling over it: from 200 u up, indoors, the probe began above the
		-- next floor and sent soldiers to a point upstairs (ttt_office_nightfire: floor 6208, legs at 6384).
		local Top, Bottom = NC.LegProbe(6208, 6336)
		Check(Top < 6336 and Top > 6208 + 40 and Bottom < 6208, "infantry: a leg's ground probe starts under the ceiling (" .. Top .. ")")
		-- A squad forms on a ring in front of its base; in a cramped room that ring is inside the walls and the base
		-- never fielded anyone (ttt_office_nightfire: one side had no squad all war). Tighter rings, then other
		-- centers (the walkable node nearest the base), are tried before giving up.
		local function Room(x, y, z) if math.abs(x - 1000) < 60 and math.abs(y) < 60 then return { x = x, y = y, z = z } end end
		local Spots = NC.SquadSpots({ { x = 0, y = 0, z = 0 }, { x = 1000, y = 0, z = 0 } }, 4, { 90, 40 }, Room)
		Check(#Spots == 4 and math.abs(Spots[1].x - 1000) <= 40, "infantry: a squad forms at the next center, on a tighter ring, when the first is walled in (" .. #Spots .. ")")
		Check(#NC.SquadSpots({ { x = 0, y = 0, z = 0 } }, 4, { 90, 40 }, function(x, y, z) return { x = x, y = y, z = z } end) == 4
			and #NC.SquadSpots({ { x = 0, y = 0, z = 0 } }, 4, { 90, 40 }, function() return nil end) == 0, "infantry: open ground uses the first ring; nowhere gives none")
		-- An anti-tank soldier holds his launch when the warhead would land on him or his own side (cramped maps:
		-- gm_bunker_escape lost 12 of 26 soldiers to their own missiles).
		local T, Me = { x = 1000, y = 0, z = 0 }, { x = 0, y = 0, z = 0 }
		Check(NC.BlastClear(T, Me, { { x = 0, y = 50, z = 0 } }, 250) == true and NC.BlastClear(T, Me, { { x = 900, y = 0, z = 0 } }, 250) == false
			and NC.BlastClear({ x = 200, y = 0, z = 0 }, Me, {}, 250) == false and NC.BlastClear(T, Me, {}, 250) == true,
			"infantry: no launch onto a friend or from inside the blast")
		-- A soldier is not crushed by a vehicle of a side his is not at war with (awm_bigcity: all 19 soldiers lost in
		-- five minutes went under their own side's tracks where vehicles and squads form up). An enemy vehicle still
		-- runs him over, and anything that is not a TW vehicle crushes as the game decides.
		Check(NC.FriendlyCrush(true, true, false) == true and NC.FriendlyCrush(true, true, true) == false
			and NC.FriendlyCrush(true, false, false) == false and NC.FriendlyCrush(false, true, false) == false, "infantry: no crushing by a friendly vehicle")
		Check(io.open(Root .. "lua/tw/sv_factions.lua", "rb"):read("*a"):find("NetCheck.FriendlyCrush(", 1, true) ~= nil, "infantry: the soldier damage hook asks it")
		Top, Bottom = NC.LegProbe(225, nil)
		Check(Top == 225 + 200 and Bottom == 225 - 400, "infantry: open sky or a slope keeps the tall probe, about the leg's own height")
		-- A base site is probed the same way: from 160 u up the probe began inside an indoor ceiling and every site in
		-- a building read "no ground" (ttt_clue_se, md_ironsky_a6: no war could start).
		Top, Bottom = NC.LegProbe(0, 120, 160)
		local OpenTop = NC.LegProbe(0, nil, 160)
		Check(Top == 116 and Bottom == -400 and OpenTop == 160 and io.open(Root .. "lua/tw/sv_war_place.lua", "rb"):read("*a"):find("NC.LegProbe(", 1, true) ~= nil,
			"war: a base site's ground is probed from under the ceiling")
		-- And a vehicle spawn spot: from 300 u up the ray began above a mall's ceiling and landed on its roof, outside the
		-- world, so every vehicle was recycled at once (gm_mall: out_of_world at z 225 by a base at z 2).
		Check(io.open(Root .. "lua/tw/sv_vehicles.lua", "rb"):read("*a"):find("NetCheck.LegProbe(", 1, true) ~= nil,
			"vehicles: a spawn spot's ground is probed from under the ceiling")
	end

	local Cands, Comps = {}, {}
	for X = 0, 9 do for Y = 0, 9 do Cands[#Cands + 1] = { x = X * 1000, y = Y * 1000 } Comps[#Cands] = (X < 5) and 1 or 2 end end
	local Picked = NC.PickSpots(Cands, { { x = 0, y = 0 }, { x = 9000, y = 9000 } }, { Comp = Comps, MinSep = 1000 })
	Check(#Picked == 2 and Cands[Picked[1]].x < 5000 and Cands[Picked[2]].x < 5000, "war: both armies stay in one connected area (the far corner is on another island)")
	local P2 = NC.PickSpots(Cands, { { x = 0, y = 0 }, { x = 9000, y = 9000 } }, { MinSep = 1000 })
	Check(#P2 == 2 and Cands[P2[2]].x == 9000 and Cands[P2[2]].y == 9000, "war: two armies get the two wanted corners")
	local Valids = 0
	local P3 = NC.PickSpots(Cands, { { x = 0, y = 0 } }, { Valid = function(i) Valids = Valids + 1 return Cands[i].x >= 3000 end, MaxChecks = 5 })
	Check(#P3 == 0 and Valids <= 10, "war: ground checks are bounded (" .. Valids .. " calls)")
	local P4 = NC.PickSpots(Cands, { { x = 0, y = 0 } }, { Existing = { { x = 0, y = 0 } }, MinSep = 1500 })
	Check(#P4 == 1 and (Cands[P4[1]].x ^ 2 + Cands[P4[1]].y ^ 2) >= 1500 ^ 2, "war: a new army keeps its distance from an existing one")
	local P5, R5 = NC.PickSpots({ { x = 0, y = 0 }, { x = 800, y = 0 } }, { { x = 0, y = 0 }, { x = 0, y = 0 } }, { MinSep = 1500 })
	Check(#P5 == 2 and R5 == true, "war: on a tiny map the spacing relaxes instead of failing")
	Check(#NC.PickSpots({}, { { x = 0, y = 0 } }, {}) == 0, "war: no candidates, no crash")

-- plain-language text
	Check(NC.Humanize(nil) == "" and NC.Humanize("spawn: no controller in the dupe"):find("All-In-One", 1, true) ~= nil, "text: known errors become instructions")
	Check(NC.Humanize("weird engine thing"):find("Something went wrong") ~= nil and #NC.Humanize(string.rep("x", 900)) < 200, "text: unknown errors are passed through, shortened")
	Check(NC.Humanize({}) ~= nil, "text: a table error does not throw")
	Check(NC.OrderText(nil) == "Idle" and NC.OrderText("capture", "Bravo") == "Capturing Bravo" and NC.OrderText("retreat", "Bravo") == "Retreating", "text: order labels")
	Check(NC.OrderText("zzz weird") ~= "" and #NC.OrderText("x", string.rep("q", 99)) <= 40, "text: unknown orders and long zone names are bounded")

	-- diagnosis: every problem a player can see has a sentence, and a button where a fix exists
	local Healthy = { Enabled = true, HasVehicleMod = true, HasPaste = true, HasSweps = true, InfantryOn = true, NavReady = true, NavSource = "navmesh",
		Bases = 2, LibraryEnabled = 9, Errors = {} }
	Check(#NC.Diagnose(Healthy) == 0, "problems: a healthy war lists nothing")
	local function Find(facts, id)
		for _, p in ipairs(NC.Diagnose(facts)) do if p.Id == id then return p end end
	end
	local function With(key, val) local t = {} for k, v in pairs(Healthy) do t[k] = v end t[key] = val return t end
	local P = Find(With("HasSweps", false), "no_sweps")
	do -- review P1-2: one turret switch (Unit:SetTurrets), like SetEngines
		local n = 0
		for _, f in ipairs({ "sv_unit.lua", "sv_unit_spawn.lua", "sv_unit_stall.lua", "sv_unit_rescue.lua" }) do
			local h = io.open(Root .. "lua/tw/" .. f, "rb") local s = h:read("*a") h:close()
			for _ in s:gmatch('"Turrets", function%(turret%) turret:TriggerInput%("Active"') do n = n + 1 end
		end
		Check(n == 1, "units: turrets are switched in one place (" .. n .. ")")
	end
	do -- review P2-4: tw_debug_draw only draws; the recorder (poller, invariants, 30 s disk autosave) is tw_debug_record alone
		local h = io.open(Root .. "lua/tw/sv_debug.lua", "rb") local s = h:read("*a") h:close()
		Check(not s:find('AddChangeCallback("tw_debug_draw"', 1, true) and not s:find("CV%.Debug[%s:%)]"), "debug: drawing does not start the flight recorder")
	end
	Check(P and P.Link and P.Text:find("HL2 RPG") and not P.Fix, "problems: no SWEP pack says the HL2 RPG fallback is active and offers the link")
	do -- AdvDupe2 is optional (TW pastes vehicles itself; only tw_enlist copies with it): never a problem, and the menu says so
		local function Src(p) local h = io.open(Root .. p, "rb") local s = h:read("*a") h:close() return s end
		Check(#NC.Diagnose(With("HasPaste", false)) == 0 and not Src("lua/tw/sv_netcheck.lua"):find("no_paste", 1, true), "problems: a missing AdvDupe2 blocks nothing")
		Check(not Src("lua/tw/sv_netcheck.lua"):find("cannot build vehicles yet", 1, true), "problems: no sentence anywhere says AdvDupe2 is needed to build vehicles")
		-- The AdvDupe2 paste path (V.PasteAD2) is a dev tool: the shipped mod has no fallback to it, and the README must not promise one.
		Check(not Src("README.md"):find("falls back to AdvDupe2", 1, true) and Src("README.md"):find("tw_enlist", 1, true) ~= nil
			and not Src("lua/tw/sv_vehicles.lua"):find("function V.PasteAD2", 1, true), "docs: the README promises no AdvDupe2 fallback (the shipped mod has none)")
		Check(Src("lua/tw/sv_net.lua"):find("HasAD2 = AdvDupe2 ~= nil,", 1, true) ~= nil, "status: AdvDupe2 is reported as installed only when it is")
		Check(dofile(Root .. "dev/tests/menu_source.lua")(Root):find('LT("optional: only for enlisting your own designs")', 1, true) ~= nil, "status: a missing AdvDupe2 reads as optional, not ready")
	end
	P = Find(With("NavReady", false), "nav_missing")
	Check(P and P.Fix == "nav_rebuild" and P.FixLabel, "problems: no navigation offers Build it now")
	Check(Find(With("NavBuilding", true), "nav_building") and not Find(With("NavBuilding", true), "nav_missing"), "problems: while building, say so, not 'missing'")
	P = Find(With("NavSource", "grid"), "nav_grid")
	Check(P and P.Fix == nil and P.Sev == 1, "problems: grid navigation is information only (no minutes-long navmesh generation offered)")
	Check(Find(With("Bases", 1), "one_base").Fix == "add_enemy", "problems: one army has a fix")
	Check(Find(With("Enabled", false), "paused").Fix == "resume" and Find(With("LibraryEnabled", 0), "no_vehicles").Fix == "veh_reseed", "problems: paused and empty library have fixes")
	Check(Find(With("HasVehicleMod", false), "no_vehicle_mod").Link ~= nil, "problems: no ACF explains and links")
	do -- TW's vehicles belong to no player, so a base keeps no record of who placed it (OwnerSID was written in three
		-- places and read nowhere: a stored player identifier with no use)
		local n = 0
		for _, f in ipairs({ "sv_net.lua", "sv_vehicles.lua", "sv_war_place.lua", "sv_paste.lua", "sv_persist.lua" }) do
			local h = io.open(Root .. "lua/tw/" .. f, "rb") local s = h:read("*a") h:close()
			for _ in s:gmatch("OwnerSID") do n = n + 1 end
		end
		local h = io.open(Root .. "README.md", "rb") local readme = h:read("*a") h:close()
		Check(n == 0 and not readme:find("attributed to the base's placer", 1, true), "bases: no unused record of the placing player (" .. n .. ")")
	end
	do -- review P1-10: cl_hud.lua is the HUD only; a soldier's client-side corpse cleanup lives with the soldier entity
		local function Src(p) local h = io.open(Root .. p, "rb") local s = h:read("*a") h:close() return s end
		local hud, sol = Src("lua/tw/cl_hud.lua"), Src("lua/entities/tw_soldier.lua")
		Check(not hud:find("CreateClientsideRagdoll", 1, true) and not hud:find("Corpses", 1, true), "hud: no corpse cleanup in the HUD file")
		Check(sol:find('hook.Add("CreateClientsideRagdoll", "TW_Corpses"', 1, true) ~= nil and sol:find("CLIENT_CORPSE_TIME", 1, true) ~= nil and sol:find("CLIENT_MAX_CORPSES", 1, true) ~= nil,
			"soldier: the client corpse cleanup is in the soldier entity, with its limits named")
	end
	do -- review P3 "one chip class set": which classes are code chips is said once (Packs.CHIPS); the paster and the chip stripper share it
		local n, all = 0, {}
		for _, f in ipairs({ "sv_packs.lua", "sv_paste.lua", "sv_chips.lua", "sv_vehicles.lua", "sv_paste_constraints.lua" }) do
			local h = io.open(Root .. "lua/tw/" .. f, "rb") local s = h:read("*a") h:close()
			all[f] = s
			for _ in s:gmatch("gmod_wire_expression2 = true") do n = n + 1 end
		end
		Check(n == 1 and TW.Packs.CHIPS and TW.Packs.CHIPS.starfall_processor == true and all["sv_paste.lua"]:find("local CHIPS = TW.Packs.CHIPS", 1, true) ~= nil
			and all["sv_chips.lua"]:find("Chips.Classes = TW.Packs.CHIPS", 1, true) ~= nil, "chips: one class set, shared (" .. n .. " definitions)")
	end
	do -- review P3 "TW.KMH": the units-per-second to km/h factor is written once (Units.K.KMH, sv_unit.lua)
		local n, where = 0, ""
		for _, f in ipairs({ "sh_config.lua", "sv_chips.lua", "sv_debug_cmd.lua", "sv_unit.lua", "sv_unit_drive.lua", "sv_unit_stall.lua" }) do
			local h = io.open(Root .. "lua/tw/" .. f, "rb") local s = h:read("*a") h:close()
			for _ in s:gmatch("0%.09144") do n, where = n + 1, where .. " " .. f end
		end
		Check(n == 1 and where == " sv_unit.lua", "units: the km/h factor is written once, in sv_unit.lua (" .. n .. ":" .. where .. ")")
	end
	do -- the controller methods TW drives vehicles with: an ACF-3 whose controller lacks one is named, and blocks a war
		local Full = {}
		for _, Name in ipairs(NC.CONTROLLER_METHODS) do Full[Name] = function() end end
		Check(#NC.CONTROLLER_METHODS >= 6 and NC.ControllerLacks(Full) == nil, "problems: a controller with every method TW needs is fine (missile guidance is optional)")
		Full.LaseTarget = nil
		Check(NC.ControllerLacks(Full) == "LaseTarget" and NC.ControllerLacks({}) == NC.CONTROLLER_METHODS[1] and NC.ControllerLacks(nil) == nil,
			"problems: the first missing controller method is named (no controller at all is the other row)")
		local L = Find(With("ControllerLacks", "LaseTarget"), "old_vehicle_mod")
		Check(L and L.Sev == 3 and L.Link and L.Text:find("LaseTarget", 1, true) ~= nil, "problems: a controller of another ACF-3 version blocks with the method's name")
		Check(Find(With("HasController", false), "old_vehicle_mod").Text:find("LaseTarget", 1, true) == nil, "problems: a missing controller keeps its own sentence")
		local h = io.open(Root .. "lua/tw/sv_acf_netcheck.lua", "rb") local s = h:read("*a") h:close()
		Check(s:find("NC.ControllerLacks(", 1, true) ~= nil, "problems: the facts check the installed controller")
		local unit = ""
		for _, f in ipairs({ "sv_unit.lua", "sv_unit_sense.lua", "sv_unit_spawn.lua", "sv_unit_stall.lua", "sv_unit_drive.lua", "sv_unit_rescue.lua", "sv_unit_tactics.lua" }) do
			h = io.open(Root .. "lua/tw/" .. f, "rb") unit = unit .. h:read("*a") h:close()
		end
		local Listed, Unlisted = {}, nil
		for _, Name in ipairs(NC.CONTROLLER_METHODS) do Listed[Name] = true end
		for Name in pairs(NC.CONTROLLER_OPTIONAL) do Listed[Name] = true end
		for Name in unit:gmatch('AIO%("(%a+)"') do if not Listed[Name] then Unlisted = Name end end
		for Name in unit:gmatch("[Cc]trl:(%u%a+)%(") do
			-- entity methods and the controller's own settings accessors (made per entity by NetworkVar) are not listed
			if not Listed[Name] and not Name:find("^Get") and not Name:find("^Set") and Name ~= "EntIndex" and Name ~= "CFW_GetContraption" then Unlisted = Name end
		end
		Check(Unlisted == nil, "problems: every controller method the unit code calls is on the list (" .. tostring(Unlisted) .. ")")
	end
	do -- parts the server cannot make: the paster skips them, and the problem list says which and from which addon
		Check(NC.AddonOf("primitive_shape") == "Primitive" and NC.AddonOf("primitive_convex_hull") == "Primitive" and NC.AddonOf("sent_prop2mesh") == "prop2mesh"
			and NC.AddonOf("sent_tanktracks_auto") == "Tank Track Tool" and NC.AddonOf("gmod_wire_hydraulic") == "Wiremod" and NC.AddonOf("acf_gun") == "ACF-3"
			and NC.AddonOf("some_other_thing") == nil, "problems: a missing part's class names its addon")
		Check(Find(With("Missing", {}), "missing_parts") == nil, "problems: nothing missing, nothing said")
		local M = Find(With("Missing", { "primitive_shape", "sent_prop2mesh", "mystery_ent" }), "missing_parts")
		Check(M and M.Sev == 2 and M.Text:find("primitive_shape (Primitive)", 1, true) and M.Text:find("sent_prop2mesh (prop2mesh)", 1, true) and M.Text:find("mystery_ent", 1, true)
			and not M.Fix, "problems: vehicles built without parts name each missing class and its addon")
		local Many = {}
		for I = 1, 30 do Many[I] = "class_" .. I end
		Check(#Find(With("Missing", Many), "missing_parts").Text < 400, "problems: a long list of missing classes stays one readable sentence")
	end
	do -- release audit pass 9: nothing in the shipped Lua reaches for server-wide state that is not TW's own
		local function Src(p) local h = io.open(Root .. p, "rb") local s = h:read("*a") h:close() return s end
		Check(not Src("lua/tw/sv_debug_cmd.lua"):find("SetTimeScale", 1, true) and Src("lua/tw/dev/sv_debug_dev.lua"):find("game.SetTimeScale(", 1, true) ~= nil,
			"scope: the time-scale debug command is a dev tool, not shipped")
		Check(not Src("lua/tw/sv_tick.lua"):find('collectgarbage("setpause"', 1, true), "scope: TW never sets the garbage collector's pause")
		Check(not Src("lua/tw/sv_unit_spawn.lua"):find("debug.traceback", 1, true) and not Src("lua/tw/sv_unit_spawn.lua"):find("TW_EarlyRemove", 1, true),
			"scope: no leftover stack-trace diagnostic on vehicle removal")
	end
	do -- release audit pass 2: what the edit tier can reach when tw_menu_admin_only is 0
		Check(NC.CvarTier("max_units") == "edit" and NC.CvarTier("battle_mass") == "edit", "net: war rules stay with whoever may edit")
		Check(NC.CvarTier("debug_record") == "destructive"
			and NC.CvarTier("compat_patches") == "destructive" and NC.CvarTier("menu_admin_only") == "destructive",
			"net: performance, debug, maintenance settings and the admin switch itself need an admin")
		local roots = { "tw_vehicles", "advdupe2" }
		Check(NC.DupePath("advdupe2/tanks/t72.txt", roots) == "advdupe2/tanks/t72.txt" and NC.DupePath("tw_vehicles/enlisted/1_2.txt", roots) ~= nil, "net: a dupe file inside the dupe folders is accepted")
		Check(NC.DupePath("ulx/bans.txt", roots) == nil and NC.DupePath("advdupe2x/a.txt", roots) == nil and NC.DupePath("advdupe2/../ulx/a.txt", roots) == nil
			and NC.DupePath("advdupe2/a.json", roots) == nil and NC.DupePath("/advdupe2/a.txt", roots) == nil and NC.DupePath("C:" .. string.char(92) .. "a.txt", roots) == nil and NC.DupePath(5, roots) == nil,
			"net: any other file of the server's data folder is refused")
		local h = io.open(Root .. "lua/tw/sv_problems.lua", "rb") local s = h:read("*a") h:close()
		Check(not s:find("nav_generate", 1, true), "problems: TW runs no engine command of its own accord (the unreachable navmesh fix is gone)")
		h = io.open(Root .. "lua/tw/sv_net.lua", "rb") s = h:read("*a") h:close()
		Check(s:find("TW.Allowed(ply, NC.CvarTier(name))", 1, true) ~= nil and s:find("NC.DupePath(args.path, V.SEARCH_ROOTS)", 1, true) ~= nil, "net: the commands use both checks")
	end
	P = Find(With("HasController", false), "old_vehicle_mod") -- an ACF build without the All-In-One controller: nothing could drive
	Check(P and P.Sev == 3 and P.Link and P.Text:find("controller") and not Find(With("HasVehicleMod", false), "old_vehicle_mod"), "problems: an ACF without the controller is named, once")
	do
		local h = io.open(Root .. "lua/tw/sv_acf_netcheck.lua", "rb") local s = h:read("*a") h:close()
		Check(s:find('local controller = scripted_ents and scripted_ents.GetStored("acf_controller")', 1, true) ~= nil and s:find("facts.HasController = controller ~= nil", 1, true) ~= nil,
			"problems: the controller fact is read from the entity list")
	end
	local Errs = NC.Diagnose(With("Errors", { { Base = "Red", Text = "no spawn" }, { Base = "B", Text = "x" }, { Base = "C", Text = "y" }, { Base = "D", Text = "z" }, { Base = "E", Text = "w" } }))
	Check(#Errs == 3 and Errs[1].Fix == "retry", "problems: spawn errors are capped at three, each with Try again")
	local Order = NC.Diagnose({ Enabled = false, HasVehicleMod = false, Bases = 1, NavReady = true, NavSource = "grid" })
	local Sorted = true
	for I = 2, #Order do if Order[I - 1].Sev < Order[I].Sev then Sorted = false end end
	Check(Sorted and #Order >= 3, "problems: most serious first")
	Check(#NC.Diagnose({}) >= 0, "problems: an empty facts table does not throw")
	for _, Row in ipairs(NC.Diagnose({ Enabled = false, HasVehicleMod = true, HasPaste = false, LibraryEnabled = 0, Bases = 1, NavReady = false, Errors = { { Text = "no spawn" } } })) do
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

-- Debugger (sh_debuglog.lua, sv_debug.lua, sv_debug_cmd.lua): ring, filters, dump format, arg checks, invariants ------
if Feature("debugger") then -- feature block (not core): TW_TEST_ONLY=debugger or TW_TEST_ALL=1 runs it; body left unindented
dofile(Root .. "lua/tw/sh_debuglog.lua")
do
	local D = TW.DebugLog
	local JNULL = {}
	local function ParseJSON(s) -- strict enough to prove the encoder emits valid JSON
		local i = 1
		local function WS() i = s:find("[^ \t\r\n]", i) or #s + 1 end
		local val
		local function Str()
			local out = {}
			i = i + 1
			while true do
				local c = s:sub(i, i)
				if c == '"' then i = i + 1 return table.concat(out) end
				if c == "" then error("eof in string") end
				if c:byte() < 32 then error("raw control char in string") end
				if c == "\\" then
					local e = s:sub(i + 1, i + 1)
					if e == "u" then out[#out + 1] = string.char(tonumber(s:sub(i + 2, i + 5), 16)) i = i + 6
					else out[#out + 1] = ({ n = "\n", r = "\r", t = "\t" })[e] or e i = i + 2 end
				else out[#out + 1] = c i = i + 1 end
			end
		end
		local function Seq(close, item)
			i = i + 1 WS()
			if s:sub(i, i) == close then i = i + 1 return end
			while true do
				item() WS()
				local n = s:sub(i, i)
				i = i + 1
				if n == close then return end
				if n ~= "," then error("expected , at " .. i) end
			end
		end
		function val()
			WS()
			local c = s:sub(i, i)
			if c == "{" then local t = {} Seq("}", function() WS() local k = Str() WS() assert(s:sub(i, i) == ":", "colon") i = i + 1 t[k] = val() end) return t end
			if c == "[" then local t = {} Seq("]", function() t[#t + 1] = val() end) return t end
			if c == '"' then return Str() end
			for w, v in pairs({ null = JNULL, ["true"] = true, ["false"] = false }) do if s:sub(i, i + #w - 1) == w then i = i + #w return v end end
			local n = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
			if not n then error("bad value at " .. i) end
			i = i + #n
			return tonumber(n)
		end
		local v = val()
		WS()
		assert(i > #s, "trailing data")
		return v
	end

	-- Ring: fixed slots, oldest dropped, order kept
	local R = D.NewRing(16)
	local First = R.Slots[1]
	for I = 1, 40 do R:Push(I, I % 2 == 0 and "death" or "order", I % 5, I % 3 == 0 and "Red" or "Blue", "msg " .. I) end
	local Ts = {}
	R:Each(function(s) Ts[#Ts + 1] = s.T end)
	Check(R.Count == 16 and #R.Slots == 16 and R.Slots[1] == First and Ts[1] == 25 and Ts[16] == 40, "debug ring: bounded, reuses its slots, keeps the newest in order")
	Check(D.NewRing(1e9).Size == 16384 and D.NewRing(0 / 0).Size == 1024, "debug ring: size is clamped and NaN-safe")
	local function Q(str) local f = assert(D.ParseFilter(str)) return R:Query(f, 40) end
	local Deaths = Q("kind=death last=3")
	Check(#Deaths == 3 and Deaths[1].T == 36 and Deaths[3].T == 40, "debug filter: kind + last keeps the newest, oldest first")
	Check(#Q("base=red") == 5 and #Q("since=5") == 6 and #Q("msg 3") == 10 and #Q("unit=2 kind=death") == 1, "debug filter: base, since, words and unit")
	local Bad = 0
	for _, S in ipairs({ "bogus=1", "kind=nope", ("x"):rep(201), "unit=abc", "a b c d e f g h i", "since=-1" }) do if D.ParseFilter(S) == nil then Bad = Bad + 1 end end
	Check(Bad == 6, "debug filter: rejects unknown keys/kinds, long input, non-numbers, too many terms (" .. Bad .. "/6)")

	-- JSON encoder
	local T = { a = 0 / 0, b = 'q"\n\1', c = { 1, 2, 3 }, v = Vector(1.26, 2, 3), n = 1.5, e = {}, inf = math.huge }
	T.self = T
	local Ok, P = pcall(ParseJSON, D.ToJSON(T))
	Check(Ok and P.a == JNULL and P.inf == JNULL and P.b == 'q"\n\1' and P.c[3] == 3 and math.abs(P.v[1] - 1.3) < 1e-9 and P.self == "<cut>" and P.n == 1.5,
		"debug json: valid, NaN/inf -> null, escapes, vectors, cycles cut (" .. tostring(Ok and "ok" or P) .. ")")
	local Big, Y = {}, 0
	for I = 1, 2000 do Big[I] = { t = I, m = "x" } end
	local J = D.ToJSON(Big, function() Y = Y + 1 end)
	Check(Y > 0 and #ParseJSON(J) == 2000, "debug json: yields while encoding large dumps (" .. Y .. " yields)")

	-- Argument checks and rate limit
	Check(D.ParseUnitArg("look") == "look" and D.ParseUnitArg("12") == 12 and not D.ParseUnitArg("1.5") and not D.ParseUnitArg("-3")
		and not D.ParseUnitArg("1e99") and not D.ParseUnitArg("nan") and not D.ParseUnitArg("12; quit"), "debug args: unit id or look only")
	Check(not D.ParseNumber("0.05", 0.1, 4) and D.ParseNumber("2", 0.1, 4) == 2 and not D.ParseNumber("inf", 0.1, 4), "debug args: bounded finite numbers")
	Check(D.ParseLayers("units,nav") == 5 and D.ParseLayers("all") == 127 and D.ParseLayers("off") == 0 and D.ParseLayers("units units") == 1
		and not D.ParseLayers("units,bogus"), "debug args: overlay layers")
	local L = D.NewLimiter(1, 3)
	local A = { L:Allow("p", 0), L:Allow("p", 0), L:Allow("p", 0), L:Allow("p", 0), L:Allow("p", 1.01), L:Allow("q", 0) }
	Check(A[1] and A[3] and not A[4] and A[5] and A[6], "debug rate limit: burst, refill, per caller")

	-- Overlay codec: round trip, caps, every UInt fits its bit width
	local Q2, BitsOk = {}, true
	local W = {
		UInt = function(v, bits) if v ~= math.floor(v) or v < 0 or v >= 2 ^ bits then BitsOk = false end Q2[#Q2 + 1] = v end,
		Float = function(v) Q2[#Q2 + 1] = v end, String = function(v) Q2[#Q2 + 1] = v end, Bool = function(v) Q2[#Q2 + 1] = v end }
	local Pos = 0
	local Rd = {}
	local function Pop() Pos = Pos + 1 return Q2[Pos] end
	Rd.UInt, Rd.Float, Rd.String, Rd.Bool = Pop, Pop, Pop, Pop
	local Fr = { Mask = 127, units = {}, paths = { { Id = 3, Pts = { Vector(1, 2, 3), Vector(4, 5, 6) } } },
		nav = { Nodes = { Vector(0, 0, 0), Vector(100, 0, 0) }, Edges = { { 1, 2, true }, { 1, 400, false } } },
		zones = { { Pos = Vector(9, 9, 9), Radius = 650, Col = { 255, 0, 0 }, Label = ("z"):rep(300) } },
		spawn = { { Pos = Vector(1, 1, 1), Ok = false, Label = "too steep" } }, missiles = { { Pos = Vector(), Tgt = Vector(1, 0, 0) } },
		plan = { { Pos = Vector(), Col = { 0, 0, 255 }, Label = "Red: capture Alpha x2" } } }
	for I = 1, 60 do Fr.units[I] = { Id = I, Pos = Vector(I, 0, 0), Col = { 10, 20, 30 }, Label = "u" .. I, Tgt = I % 2 == 0 and Vector(0, I, 0) or nil } end
	D.PackOverlay(W, Fr)
	local U2 = D.UnpackOverlay(Rd)
	Check(BitsOk and Pos == #Q2, "debug overlay: every field fits its width and the reader consumes exactly what was written")
	Check(#U2.units == D.OverlayCaps.units and U2.units[2].Tgt.y == 2 and U2.units[1].Tgt == nil and U2.paths[1].Pts[2].z == 6
		and #U2.nav.Edges == 1 and U2.nav.Edges[1][3] == true and #U2.zones[1].Label == 96 and U2.spawn[1].Label == "too steep"
		and U2.missiles[1].Tgt.x == 1 and U2.plan[1].Col[3] == 255, "debug overlay: round trip keeps data, applies caps, drops edges to unsent nodes")
	Q2, Pos = {}, 0
	D.PackOverlay(W, { Mask = 0 })
	Check(#Q2 == 1 and D.UnpackOverlay(Rd).Mask == 0, "debug overlay: an empty frame is one byte (clears the client)")

	-- Invariants
	local St = {}
	local Ctx = { Now = 0, Units = { { Id = 1, Alive = true, Ents = 5, ValidEnts = 0 }, { Id = 2, Alive = true, ValidEnts = 3, Order = "capture", HasPath = false, PathPending = true } },
		Bases = { { Name = "Red", Points = -5 }, { Name = "Blue", Points = 10 } }, Orphans = 2, Sizes = {} }
	local function Keys(items) local k = {} for _, f in ipairs(items) do k[f.Key] = f end return k end
	local K1 = Keys(D.CheckInvariants(Ctx, St))
	Check(K1["noents:1"] and K1["money:Red"] and not K1["money:Blue"] and K1.orphans and not K1["nopath:2"],
		"debug invariants: no entities, negative money, orphans (and no false no-path at t=0)")
	Ctx.Now = 25
	local K2 = Keys(D.CheckInvariants(Ctx, St))
	Check(K2["nopath:2"] and K2["nopath:2"].Cause:find("queue"), "debug invariants: order without a path for 20 s names the stuck nav queue")
	Ctx.Units[2].HasPath = true
	D.CheckInvariants(Ctx, St)
	Check(St.NoPath[2] == nil, "debug invariants: no-path timer resets when a path arrives")
	local Grow, Flat = {}, {}
	for I = 1, 6 do
		Grow = Keys(D.CheckInvariants({ Now = I, Sizes = { cache = 100 + I, steady = 500 } }, St))
	end
	Check(Grow["grow:cache"] and not Grow["grow:steady"], "debug invariants: flags a table that grows on every check, not a large stable one")
	for I = 1, 6 do Flat = Keys(D.CheckInvariants({ Now = I, Sizes = { small = I } }, {})) end
	Check(not Flat["grow:small"], "debug invariants: small tables may grow")

	-- Plain-sentence diagnostics
	local Base = { Id = 1, Alive = true, Activated = true, Order = { Type = "capture" }, Path = { Vector(), Vector(1, 0, 0) }, PathIdx = 1, WantsMove = true }
	local function With(fields) local u = {} for k, v in pairs(Base) do u[k] = v end for k, v in pairs(fields) do u[k] = v end return u end
	local M = D.WhyNotMoving
	Check(M(With({ Order = false }), 0):find("no order") and M(With({ PathPending = true }), 0, { NavQueue = 4 }):find("4 requests")
		and M(With({ RecoverUntil = 5, StuckCount = 2 }), 0):find("unstuck") and M(With({}), 0, { Speed = 0 }):find("not moving")
		and M(With({}), 0, { Speed = 30 }):find("30 km/h") and M(With({ Arrived = true }), 0):find("holding") and M(With({ Alive = false }), 0):find("dead"),
		"debug why-moving: one sentence per cause")
	local S = D.WhyNotShooting
	Check(S(With({ InSafe = true }), 0, { SafeZone = true }):find("spawn protection") and S(With({ GunsOffUntil = 9, GunFaults = 1 }), 0):find("paused")
		and S(With({}), 0):find("no target") and S(With({ Target = { Visible = false } }), 0):find("line of sight")
		and S(With({ Target = { Visible = true }, AimValid = true }), 0):find("engaging") and S(With({}), 0, { HasGun = false }):find("no working main gun"),
		"debug why-shooting: one sentence per cause")

	-- sv_debug.lua under mocks: off costs nothing, hooks record, death/error dumps are valid JSON with the right shape
	local CVs, Written, Prints = {}, {}, {}
	local SavedCreate, SavedPrint = CreateConVar, print
	CreateConVar = function(name, def)
		local v = tonumber(def) or 0
		local c = { GetBool = function() return v ~= 0 end, GetFloat = function() return v end, GetInt = function() return v end, Set = function(_, x) v = x end }
		CVs[name] = c
		return c
	end
	cvars = { AddChangeCallback = function() end }
	file.Write = function(n, str) Written[n] = str end
	file.CreateDir, file.Find, file.Delete = function() end, function() return {} end, function() end
	MsgN = function() end
	ents = { FindByClass = function() return {} end }
	HUD_PRINTCONSOLE = 2
	game.GetTimeScale = function() return 1 end
	TW.Units.List = {}
	TW.CV.SafeZone = CV(1)
	TW.CV.DebugRecord = CreateConVar("tw_debug_record", "0") -- the recorder switch, settable below (CVs.tw_debug_record)
	if not (TW.Regions and TW.Regions.All) then dofile(Root .. "lua/tw/sv_regions.lua") end -- the dump's snapshot reads it; a test loads it in a full run
	dofile(Root .. "lua/tw/sv_debug.lua")
	local Dbg = TW.Debug
	Dbg.Apply()
	hook.Run("TW_UnitDied", { Id = 99 }, nil)
	Check(not Dbg.On and Timers.TW_DebugPoll == nil and Dbg.Ring.Seq == 0, "debug recorder off: no timers running, hooks record nothing")
	CVs.tw_debug_record:Set(1)
	Dbg.Apply()
	Check(Dbg.On and Timers.TW_DebugPoll and Timers.TW_DebugInvariants, "debug recorder on: poller and invariant timers running")
	local U = { Id = 7, Alive = true, Activated = true, Pos = Vector(10, 20, 0), Vel = Vector(), Role = "MBT", Entry = { Name = "T-1", ID = "t1" }, Spawned = Now,
		Order = { Type = "capture", Pos = Vector(500, 0, 0) }, Path = { Vector(0, 0, 0), Vector(500, 0, 0) }, PathIdx = 1, StuckCount = 0, Ents = {} }
	TW.Units.List = { U }
	hook.Run("TW_UnitReady", U)
	Timers.TW_DebugPoll.Fn()
	U.StuckCount = 1
	Now = Now + 0.5
	Timers.TW_DebugPoll.Fn()
	U.LastDmg = { Class = "acf_gun", Type = 1, Amount = 50, At = Now }
	hook.Run("TW_UnitDied", U, { Id = 3 })
	TW.Units.List = {} -- the real unit pump (sv_unit.lua) must not run the fake unit
	for _ = 1, 20 do Tick() end
	local DeathFile
	for N, Str in pairs(Written) do if N:find("_death_u7_", 1, true) then DeathFile = Str end end
	local DOk, Dump = pcall(ParseJSON, DeathFile or "")
	local Kinds, OnlyU7 = {}, true
	for _, E in ipairs(DOk and Dump.events or {}) do Kinds[E.k] = true if E.u ~= 7 then OnlyU7 = false end end
	Check(DOk and Dump.meta.reason == "death" and Dump.meta.unit == 7 and Dump.tracks["7"] and Dump.perf and Dump.zones and Dump.bases and OnlyU7,
		"debug dump: death dump is valid JSON with meta/events/tracks/perf/zones/bases for that unit only (" .. tostring(DOk or Dump) .. ")")
	Check(Kinds.spawn and Kinds.order and Kinds.path and Kinds.stall and Kinds.death, "debug recorder: spawn, order, path, stall and death events recorded")
	local Death
	Dbg.Ring:Each(function(e) if e.K == "death" then Death = e end end)
	Check(Death and Death.M:find("acf_gun") and Death.M:find("killer unit 3"), "debug recorder: death names its cause and killer (" .. tostring(Death and Death.M) .. ")")
	hook.Run("OnLuaError", "lua/tw/sv_unit.lua:10: boom", "server", {}, "pb_npc_bases")
	hook.Run("OnLuaError", "addons/acf/lua/x.lua:1: bad", "server", {}, "ACF")
	hook.Run("OnLuaError", "addons/acf/lua/x.lua:1: bad", "server", {}, "ACF")
	for _ = 1, 20 do Tick() end
	local ErrFile, Faults = false, 0
	for N in pairs(Written) do if N:find("_error_", 1, true) then ErrFile = true end end
	Dbg.Ring:Each(function(e) if e.K == "fault" then Faults = Faults + 1 end end)
	Check(ErrFile and Faults == 1, "debug recorder: TW error -> black-box dump; outside fault recorded once (" .. Faults .. ")")

	-- Commands: validation messages from the console, superadmin gate, rate limit
	local Cmds = {}
	concommand.Add = function(name, fn) Cmds[name] = fn end
	print = function(line) Prints[#Prints + 1] = tostring(line) end
	dofile(Root .. "lua/tw/sv_debug_cmd.lua")
	dofile(Root .. "lua/tw/dev/sv_debug_dev.lua")
	local function Run(name, argStr, ply)
		local args = {}
		for w2 in argStr:gmatch("%S+") do args[#args + 1] = w2 end
		Prints = {}
		Cmds[name](ply, name, args, argStr)
		return table.concat(Prints, "\n")
	end
	local function CountActions() local n = 0 Dbg.Ring:Each(function(e) if e.K == "action" then n = n + 1 end end) return n end
	TW.Units.List = { U }
	local Out = { Run("tw_debug_events", "bogus=1"), Run("tw_debug_timescale", "9"), Run("tw_debug_unit", "look"), Run("tw_debug_kill", "abc"), Run("tw_debug_why", "7"),
		Run("tw_debug_order", "7 fly"), Run("tw_debug_events", "kind=death"), Run("tw_debug_status", "") }
	TW.Units.List = {}
	print = SavedPrint
	do -- tw_debug_course scoring: arrived, recycled, killed and timed-out runs; done once every queued vehicle is accounted for
		local C = { N = 4, Failed = 1, Start = 0, Runs = {
			{ T0 = 0, Ordered = true, U = { Alive = true, Arrived = true, StuckTotal = 2 } },
			{ T0 = 0, U = { Alive = false, CourseRecycled = true, WaterEsc = 3 } },
			{ T0 = 0, U = { Alive = true, Arrived = false } } } }
		Check(Dbg.CourseStep(C, 50) == false, "tw_debug_course: a vehicle still driving keeps the course open")
		Check(C.Runs[1].Result == "arrived" and C.Runs[1].T == 50 and C.Runs[2].Result == "recycled", "tw_debug_course: arrival time and a recycle are scored")
		Check(Dbg.CourseStep(C, 700) == true and C.Runs[3].Result == "timeout", "tw_debug_course: a vehicle past the timeout ends the course")
		local S = Dbg.CourseSummary(C)
		Check(S.Arrived == 1 and S.Recycled == 1 and S.Timeout == 1 and S.Failed == 1 and S.Stalls == 2 and S.Water == 3 and S.MedianS == 50,
			"tw_debug_course: the summary counts every outcome")
		local K = { N = 1, Failed = 0, Start = 0, Runs = { { T0 = 0, U = { Alive = false } } } }
		Dbg.CourseStep(K, 10)
		Check(K.Runs[1].Result == "killed", "tw_debug_course: a vehicle that died without a recycle was killed")
		local O = { N = 1, Failed = 0, Start = 0, Runs = { { T0 = 0, U = { Alive = true, Arrived = true } } } }
		Check(Dbg.CourseStep(O, 30) == false and O.Runs[1].Result == nil, "tw_debug_course: arrival before the course order (not ready yet) does not count")
	end
	do -- tw_debug_mem's walk: second-level subtables ranked by size, shared tables counted once, a node budget
		local Big, Shared = {}, { 1, 2, 3 }
		for I = 1, 200 do Big[I] = { I } end
		local Root = { A = { Big = Big, Small = { 1 } }, B = { Again = Shared, Same = Shared } }
		local Sizes, Total, _, Nodes = Dbg.MemWalk(Root, 1e6)
		Check(Sizes[1][1] == "A.Big" and Total > 200 * 72 and Nodes > 400, "tw_debug_mem: the largest subtable ranks first, all reachable nodes counted")
		local Once = 0
		for _, S in ipairs(Sizes) do if S[1] == "B.Again" or S[1] == "B.Same" then Once = Once + 1 end end
		Check(Once == 1, "tw_debug_mem: a table reachable twice is counted once")
		local _, _, _, N2 = Dbg.MemWalk(Root, 50)
		Check(N2 < 120, "tw_debug_mem: the walk stops near its node budget")
	end
	Check(Out[1]:find("unknown filter key") and Out[2]:find("between") and Out[3]:find("needs a player") and Out[4]:find("id number") and Out[6]:find("order type"),
		"debug commands: bad arguments get one clear line")
	Check(Out[5]:find("Not moving%?") and Out[5]:find("Not shooting%?") and Out[7]:find("death") and Out[8]:find("recorder ON"), "debug commands: why, events and status read in a console")
	Check(CountActions() == 0, "debug commands: rejected actions are not logged as actions")
	local Msgs = {}
	local Ply = { IsSuperAdmin = function() return false end, SteamID = function() return "S1" end, Nick = function() return "p" end, PrintMessage = function(_, _, m2) Msgs[#Msgs + 1] = m2 end }
	Cmds.tw_debug_status(Ply, "tw_debug_status", {}, "")
	Check(Msgs[1] and Msgs[1]:find("superadmin only"), "debug commands: non-superadmins are refused")
	Ply.IsSuperAdmin = function() return true end
	Msgs = {}
	for _ = 1, 30 do Cmds.tw_debug_status(Ply, "tw_debug_status", {}, "") end
	local Limited = 0
	for _, M2 in ipairs(Msgs) do if M2:find("rate limit") then Limited = Limited + 1 end end
	Check(Limited >= 15, "debug commands: a flooding superadmin is rate-limited (" .. Limited .. " of 30 refused)")
	CVs.tw_debug_record:Set(0)
	Dbg.Apply()
	Check(not Dbg.On and Timers.TW_DebugPoll == nil, "debug recorder off again: timers removed")
	CreateConVar = SavedCreate
	concommand.Add = function() end
end
end -- debugger

-- Incremental paster (task P1)
dofile(Root .. "dev/tests/paste_test.lua")(Check, Root)
dofile(Root .. "dev/tests/paste_sample_test.lua")(Check, Root)
-- ACF endless-loop guard (dev/docs/HANG.md)
dofile(Root .. "dev/tests/patches_test.lua")(Check, Root)
dofile(Root .. "dev/tests/acf_guard_test.lua")(Check, Root)
-- Chip stripping (dev/docs/CHIPS.md)
dofile(Root .. "dev/tests/chips_test.lua")(Check, Root)
-- Real-server playtest fixes (prop protection, unreachable goals, casemates, splash near allies)
dofile(Root .. "dev/tests/playtest_fixes_test.lua")(Check, Root)
-- Vehicle lanes (dev/docs/VNAV.md)
dofile(Root .. "dev/tests/vnav_test.lua")(Check, Root)
-- Brains: predict -> attempt -> record (dev/docs/BRAIN.md)
dofile(Root .. "dev/tests/brain_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ambience_test.lua")(Check, Root)
dofile(Root .. "dev/tests/air_test.lua")(Check, Root)
dofile(Root .. "dev/tests/grid_test.lua")(Check, Root)
dofile(Root .. "dev/tests/war_test.lua")(Check, Root)
dofile(Root .. "dev/tests/hulldown_test.lua")(Check, Root)
dofile(Root .. "dev/tests/depression_test.lua")(Check, Root)
dofile(Root .. "dev/tests/settle_test.lua")(Check, Root)
dofile(Root .. "dev/tests/keep_loaded_test.lua")(Check, Root)
dofile(Root .. "dev/tests/seated_power_test.lua")(Check, Root)
dofile(Root .. "dev/tests/straight_clear_test.lua")(Check, Root)
dofile(Root .. "dev/tests/cover_avoid_test.lua")(Check, Root)
dofile(Root .. "dev/tests/screen_test.lua")(Check, Root)
dofile(Root .. "dev/tests/grief_test.lua")(Check, Root)
dofile(Root .. "dev/tests/sense_test.lua")(Check, Root)
dofile(Root .. "dev/tests/water_test.lua")(Check, Root)
dofile(Root .. "dev/tests/share_test.lua")(Check, Root)
dofile(Root .. "dev/tests/base_removed_test.lua")(Check, Root)
dofile(Root .. "dev/tests/veh_queue_test.lua")(Check, Root)
dofile(Root .. "dev/tests/standing_army_test.lua")(Check, Root)
dofile(Root .. "dev/tests/diff_follow_test.lua")(Check, Root)
dofile(Root .. "dev/tests/quota_test.lua")(Check, Root)
dofile(Root .. "dev/tests/fleet_test.lua")(Check, Root)
dofile(Root .. "dev/tests/saving_test.lua")(Check, Root)
dofile(Root .. "dev/tests/requisition_test.lua")(Check, Root)
dofile(Root .. "dev/tests/cv_registry_test.lua")(Check, Root)
dofile(Root .. "dev/tests/menu_spec_test.lua")(Check, Root)
dofile(Root .. "dev/tests/broad_test.lua")(Check, Root)
dofile(Root .. "dev/tests/quiet_test.lua")(Check, Root)
dofile(Root .. "dev/tests/holo_test.lua")(Check, Root)
dofile(Root .. "dev/tests/task_test.lua")(Check, Root)
dofile(Root .. "dev/tests/cami_test.lua")(Check, Root)
dofile(Root .. "dev/tests/menu_ranges_test.lua")(Check, Root)
dofile(Root .. "dev/tests/infantry_kinds_test.lua")(Check, Root)
dofile(Root .. "dev/tests/factions_test.lua")(Check, Root)
dofile(Root .. "dev/tests/caps_test.lua")(Check, Root)
dofile(Root .. "dev/tests/legion_test.lua")(Check, Root)
dofile(Root .. "dev/tests/providers_lvs_vj_test.lua")(Check, Root)
dofile(Root .. "dev/tests/faction_vehicles_test.lua")(Check, Root)
dofile(Root .. "dev/tests/infection_test.lua")(Check, Root)
dofile(Root .. "dev/tests/faction_troops_test.lua")(Check, Root)
dofile(Root .. "dev/tests/arsenal_test.lua")(Check, Root)
dofile(Root .. "dev/tests/medic_test.lua")(Check, Root)
dofile(Root .. "dev/tests/farfight_test.lua")(Check, Root)
dofile(Root .. "dev/tests/watch_test.lua")(Check, Root)
dofile(Root .. "dev/tests/battlecam_test.lua")(Check, Root)
dofile(Root .. "dev/tests/speed_test.lua")(Check, Root)
dofile(Root .. "dev/tests/expand_test.lua")(Check, Root)
dofile(Root .. "dev/tests/voice_test.lua")(Check, Root)
dofile(Root .. "dev/tests/events_test.lua")(Check, Root)
dofile(Root .. "dev/tests/emplace_test.lua")(Check, Root)
dofile(Root .. "dev/tests/emplace_parts_test.lua")(Check, Root)
dofile(Root .. "dev/tests/plate_debris_test.lua")(Check, Root)
dofile(Root .. "dev/tests/supply_test.lua")(Check, Root)
dofile(Root .. "dev/tests/purse_test.lua")(Check, Root)
dofile(Root .. "dev/tests/depot_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ledger_test.lua")(Check, Root)
dofile(Root .. "dev/tests/trials_test.lua")(Check, Root)
dofile(Root .. "dev/tests/carrier_test.lua")(Check, Root)
dofile(Root .. "dev/tests/arch_test.lua")(Check, Root)
dofile(Root .. "dev/tests/missile_spec_test.lua")(Check, Root)
dofile(Root .. "dev/tests/avoid_test.lua")(Check, Root)
dofile(Root .. "dev/tests/hands_test.lua")(Check, Root)
dofile(Root .. "dev/tests/save_test.lua")(Check, Root)
dofile(Root .. "dev/tests/hunt_test.lua")(Check, Root)
dofile(Root .. "dev/tests/insert_test.lua")(Check, Root)
dofile(Root .. "dev/tests/escort_test.lua")(Check, Root)
dofile(Root .. "dev/tests/banter_test.lua")(Check, Root)
dofile(Root .. "dev/tests/live_cmd_test.lua")(Check, Root)
dofile(Root .. "dev/tests/live_anim_test.lua")(Check, Root)
dofile(Root .. "dev/tests/soldier_vis_test.lua")(Check, Root)
dofile(Root .. "dev/tests/render_lod_test.lua")(Check, Root)
dofile(Root .. "dev/tests/resupply_test.lua")(Check, Root)
dofile(Root .. "dev/tests/service_test.lua")(Check, Root)
dofile(Root .. "dev/tests/depot_intel_test.lua")(Check, Root)
dofile(Root .. "dev/tests/at_comp_test.lua")(Check, Root)
dofile(Root .. "dev/tests/soldier_build_test.lua")(Check, Root)
dofile(Root .. "dev/tests/friendly_test.lua")(Check, Root)
dofile(Root .. "dev/tests/plan_split_test.lua")(Check, Root)
dofile(Root .. "dev/tests/graph_test.lua")(Check, Root)
dofile(Root .. "dev/tests/route_test.lua")(Check, Root)
dofile(Root .. "dev/tests/vnav_build_test.lua")(Check, Root)
dofile(Root .. "dev/tests/vnav_ramp_test.lua")(Check, Root)
dofile(Root .. "dev/tests/lifts_test.lua")(Check, Root)
dofile(Root .. "dev/tests/adapt_registry_test.lua")(Check, Root)
dofile(Root .. "dev/tests/crew_guard_test.lua")(Check, Root)
dofile(Root .. "dev/tests/stuck_test.lua")(Check, Root)
dofile(Root .. "dev/tests/wall_stare_test.lua")(Check, Root)
dofile(Root .. "dev/tests/sight_test.lua")(Check, Root)
dofile(Root .. "dev/tests/world_test.lua")(Check, Root)
dofile(Root .. "dev/tests/pieces_test.lua")(Check, Root)
dofile(Root .. "dev/tests/commander_turn_test.lua")(Check, Root)
dofile(Root .. "dev/tests/nerve_test.lua")(Check, Root)
dofile(Root .. "dev/tests/tube_test.lua")(Check, Root)
dofile(Root .. "dev/tests/wiggle_test.lua")(Check, Root)
dofile(Root .. "dev/tests/presses_test.lua")(Check, Root)
dofile(Root .. "dev/tests/spawn_escape_test.lua")(Check, Root)
dofile(Root .. "dev/tests/overshoot_test.lua")(Check, Root)
dofile(Root .. "dev/tests/gunnery_feedback_test.lua")(Check, Root)
dofile(Root .. "dev/tests/wall_ram_test.lua")(Check, Root)
dofile(Root .. "dev/tests/player_hunt_test.lua")(Check, Root)
dofile(Root .. "dev/tests/war_scale_test.lua")(Check, Root)
dofile(Root .. "dev/tests/war_axis_test.lua")(Check, Root)
dofile(Root .. "dev/tests/comeback_test.lua")(Check, Root)
dofile(Root .. "dev/tests/assault_test.lua")(Check, Root)
dofile(Root .. "dev/tests/war_yard_test.lua")(Check, Root)
dofile(Root .. "dev/tests/grid_roof_test.lua")(Check, Root)
dofile(Root .. "dev/tests/cliff_leg_test.lua")(Check, Root)
dofile(Root .. "dev/tests/vnav_shore_test.lua")(Check, Root)
dofile(Root .. "dev/tests/spawn_ledge_test.lua")(Check, Root)
dofile(Root .. "dev/tests/path_water_test.lua")(Check, Root)
dofile(Root .. "dev/tests/water_reverse_test.lua")(Check, Root)
dofile(Root .. "dev/tests/shortcut_water_test.lua")(Check, Root)
dofile(Root .. "dev/tests/wet_link_test.lua")(Check, Root)
dofile(Root .. "dev/tests/island_route_test.lua")(Check, Root)
dofile(Root .. "dev/tests/grid_link_test.lua")(Check, Root)
dofile(Root .. "dev/tests/corner_shift_test.lua")(Check, Root)
dofile(Root .. "dev/tests/dry_leg_test.lua")(Check, Root)
dofile(Root .. "dev/tests/wet_mark_test.lua")(Check, Root)
dofile(Root .. "dev/tests/dry_edge_test.lua")(Check, Root)
dofile(Root .. "dev/tests/reverse_hold_test.lua")(Check, Root)
dofile(Root .. "dev/tests/missile_warm_test.lua")(Check, Root)
dofile(Root .. "dev/tests/specialist_warm_test.lua")(Check, Root)
dofile(Root .. "dev/tests/vnav_pack_test.lua")(Check, Root)
dofile(Root .. "dev/tests/sound_warm_test.lua")(Check, Root)
dofile(Root .. "dev/tests/loader_test.lua")(Check, Root)
dofile(Root .. "dev/tests/upgrade_test.lua")(Check, Root)
dofile(Root .. "dev/tests/hull_learn_test.lua")(Check, Root)
dofile(Root .. "dev/tests/engine_gear_test.lua")(Check, Root)
dofile(Root .. "dev/tests/carry_test.lua")(Check, Root)
dofile(Root .. "dev/tests/slow_steps_test.lua")(Check, Root)
dofile(Root .. "dev/tests/war_size_test.lua")(Check, Root)
dofile(Root .. "dev/tests/death_log_test.lua")(Check, Root)
dofile(Root .. "dev/tests/tip_learn_test.lua")(Check, Root)
dofile(Root .. "dev/tests/goal_fail_test.lua")(Check, Root)
dofile(Root .. "dev/tests/water_goal_test.lua")(Check, Root)
dofile(Root .. "dev/tests/avoid_water_test.lua")(Check, Root)
dofile(Root .. "dev/tests/reverse_face_test.lua")(Check, Root)
dofile(Root .. "dev/tests/pivot_back_test.lua")(Check, Root)
dofile(Root .. "dev/tests/doctrine_adapt_test.lua")(Check, Root)
dofile(Root .. "dev/tests/probe_contact_test.lua")(Check, Root)
dofile(Root .. "dev/tests/palette_contrast_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ways_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ways_block_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ways_door_test.lua")(Check, Root)
dofile(Root .. "dev/tests/colony_road_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ribbon_test.lua")(Check, Root)
dofile(Root .. "dev/tests/director_test.lua")(Check, Root)
dofile(Root .. "dev/tests/job_budget_test.lua")(Check, Root)
dofile(Root .. "dev/tests/hulk_break_test.lua")(Check, Root)
dofile(Root .. "dev/tests/director_myth_test.lua")(Check, Root)
dofile(Root .. "dev/tests/pen_score_test.lua")(Check, Root)
dofile(Root .. "dev/tests/inf_war_test.lua")(Check, Root)
dofile(Root .. "dev/tests/cap_share_test.lua")(Check, Root)
dofile(Root .. "dev/tests/recover_dir_test.lua")(Check, Root)
dofile(Root .. "dev/tests/combined_arms_test.lua")(Check, Root)
dofile(Root .. "dev/tests/brain_why_test.lua")(Check, Root)
dofile(Root .. "dev/tests/general_brain_test.lua")(Check, Root)
dofile(Root .. "dev/tests/army_test.lua")(Check, Root)
-- The general holds its last order per unit (hold until change), but only while the unit still holds it: a unit whose
-- order was cleared elsewhere (a rearm, an errand's end, a sidestep) gets the general's next order again.
do
	local g = TW.General.New({ Name = "resend_t" })
	local ent = {}
	local zone = { Id = 9, Ent = ent }
	local p = Vector(100, 100, 0)
	local u = { Id = 77, Order = nil }
	local out = {}
	g:Order(out, u, "capture", zone, p, 0, nil)
	Check(#out == 1, "general order: a new order is sent")
	u.Order = { Type = "capture", Zone = ent, Pos = p }
	g:Order(out, u, "capture", zone, p, 0, nil)
	Check(#out == 1, "general order: the same order to a unit holding it is not sent again")
	u.Order = nil
	g:Order(out, u, "capture", zone, p, 0, nil)
	Check(#out == 2, "general order: the same order to a unit whose order was cleared is sent again")
	u.Order = { Type = "capture", Zone = ent, Pos = p }
	u.Errand = true
	g:Order(out, u, "retreat", zone, p, 0, nil)
	Check(#out == 2, "general order: a unit on an errand is not sent orders (the commander does not take them)")
	dofile(Root .. "dev/tests/orders_test.lua")(Check, Root)
	Check(TW.Units.Commandable({}) and not TW.Units.Commandable({ WingPly = true }) and not TW.Units.Commandable({ Errand = {} }), "units: one rule for who the commander orders")
	u.Errand = nil
end
dofile(Root .. "dev/tests/escort_leash_test.lua")(Check, Root)
dofile(Root .. "dev/tests/guerrilla_test.lua")(Check, Root)
dofile(Root .. "dev/tests/brain_context_test.lua")(Check, Root)
dofile(Root .. "dev/tests/want_hold_test.lua")(Check, Root)
dofile(Root .. "dev/tests/inf_trade_test.lua")(Check, Root)
dofile(Root .. "dev/tests/field_test.lua")(Check, Root)
dofile(Root .. "dev/tests/loss_field_test.lua")(Check, Root)
dofile(Root .. "dev/tests/target_toll_test.lua")(Check, Root)
dofile(Root .. "dev/tests/engage_test.lua")(Check, Root)
dofile(Root .. "dev/tests/reverse_test.lua")(Check, Root)
dofile(Root .. "dev/tests/brace_test.lua")(Check, Root)
dofile(Root .. "dev/tests/anti_infantry_test.lua")(Check, Root)
dofile(Root .. "dev/tests/avoid_scorer_test.lua")(Check, Root)
dofile(Root .. "dev/tests/scenery_avoid_test.lua")(Check, Root)
dofile(Root .. "dev/tests/damage_toll_test.lua")(Check, Root)
dofile(Root .. "dev/tests/attribution_test.lua")(Check, Root)
dofile(Root .. "dev/tests/threat_fade_test.lua")(Check, Root)
dofile(Root .. "dev/tests/toll_paid_test.lua")(Check, Root)
dofile(Root .. "dev/tests/at_kill_test.lua")(Check, Root)
dofile(Root .. "dev/tests/peek_test.lua")(Check, Root)
dofile(Root .. "dev/tests/trap_field_test.lua")(Check, Root)

-- Infantry anti-armour / anti-air aim (F1): intercept lead, top-attack waypoints, lone-big-unit focus -----------------
dofile(Root .. "lua/tw/sv_infantry_aim.lua")
do
	local Aim = TW.ATAim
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

-- Infantry AT targets: players' contraptions (seated vehicle, owned big ACF builds), never TW's own pastes ------------
do
	TW.Infantry = TW.Infantry or {}
	dofile(Root .. "lua/tw/sv_infantry_targets.lua")
	local Inf = TW.Infantry
	local function Ent(con, owner, parent) local e = { Con = con } function e:GetParent() return parent end function e:CFW_GetContraption() return self.Con end function e:CPPIGetOwner() return owner end return e end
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
	local TWCon = { totalMass = 50000, ents = {}, entsbyclass = { acf_gun = {} } }
	local TWE = Ent(TWCon, Ply) TWE.TW_Unit = {}
	TWCon.ents[TWE] = true
	CFW = { Contraptions = { [Heli] = true, [Tank] = true, [Junk] = true, [TWCon] = true } }
	local OldAll = player.GetAll
	player.GetAll = function() return { Ply } end
	local L = Inf.PlayerTargets(100)
	local By = {}
	for _, T in ipairs(L) do By[T.Con] = T end
	Check(#L == 2 and By[Heli] and By[Tank], "targets: the seated aircraft and the owned tank are targets; props and TW pastes are not (" .. #L .. ")")
	Check(By[Heli] and By[Heli].Ent == Root and By[Heli].Value > By[Tank].Value * 0 and By[Tank].Role == "MBT", "targets: aims at the root entity; heavy builds count as armour")
	Check(By[Heli] and By[Heli].Value == math.Clamp(6000 / 100, 40, 500) * 1.5, "targets: a manned contraption is worth more")
	Check(Inf.PlayerTargets(101) == L, "targets: rescans at most every 2 s")
	CFW, player.GetAll = nil, OldAll
end

-- Hunting: a spare squad goes for the lone hostile vehicle and stops at standoff range ----------------------------------
do
	local Inf = TW.Infantry
	local OldCV = TW.CV
	TW.CV = setmetatable({ ATRange = { GetFloat = function() return 3200 end } }, { __index = OldCV })
	local Friend, Foe = {}, {}
	local Lone = { Key = 1, P = Vector(2500, 0, 0), Escorts = 0, Value = 400, Side = Foe }
	local Escorted = { Key = 2, P = Vector(1500, 0, 0), Escorts = 3, Value = 400, Side = Foe }
	local Own = { Key = 3, P = Vector(800, 0, 0), Escorts = 0, Value = 500, Side = Friend }
	local Far = { Key = 4, P = Vector(9000, 0, 0), Escorts = 0, Value = 900, Side = Foe }
	Inf.ATTargets = function() return { Escorted, Own, Far, Lone } end
	Inf.ATHostile = function(_, t) return t.Side == Foe end
	local Orders = 0
	Inf.SetOrder = function(s, o) s.Order = o Orders = Orders + 1 end
	local Sq = { Pos = Vector(0, 0, 0) }
	Check(Inf.Hunt(Sq, 0, 3000) and Sq.Order.Target == Lone, "hunt: picks the lone hostile vehicle over an escorted one, a friendly or one out of reach")
	Check(Sq.Order and math.abs(Sq.Order.Pos:Distance(Lone.P) - 1600) < 1, "hunt: stands off at half the launch range (" .. (Sq.Order and math.floor(Sq.Order.Pos:Distance(Lone.P)) or -1) .. " u)")
	Inf.Hunt(Sq, 1, 3000)
	Check(Orders == 1, "hunt: an unchanged hunt does not reissue the order")
	Inf.ATTargets = function() return { Escorted, Own } end
	Check(not Inf.Hunt({ Pos = Vector(0, 0, 0) }, 2, 3000), "hunt: nothing lone and hostile in reach means no hunt")
	TW.CV, Inf.ATTargets, Inf.ATHostile, Inf.SetOrder = OldCV, nil, nil, nil
end

-- Infantry AT survival and the ACF launcher (combat-2): SWEP aim, cost-aware cadence, ambush, cover spots ---------------
do
	local Inf = TW.Infantry
	local Rad, Deg = math.rad, math.deg
	local AMeta = {}
	AMeta.__index = AMeta
	local OldAngle, OldGCV, OldMask = Angle, GetConVar, MASK_SOLID_BRUSHONLY
	Angle = function(p, y, r) return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, AMeta) end
	function AMeta:Forward() local p, y = Rad(self.p), Rad(self.y) return Vector(math.cos(p) * math.cos(y), math.cos(p) * math.sin(y), -math.sin(p)) end
	function VMeta:Angle() local h = math.sqrt(self.x ^ 2 + self.y ^ 2) return Angle(-Deg(math.atan2(self.z, h)), Deg(math.atan2(self.y, self.x)), 0) end
	function VMeta:Cross(o) return Vector(self.y * o.z - self.z * o.y, self.z * o.x - self.x * o.z, self.x * o.y - self.y * o.x) end
	function VMeta:Normalize() local l = self:Length() if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
	VMeta.__unm = function(a) return Vector(-a.x, -a.y, -a.z) end
	GetConVar = function() return nil end
	dofile(Root .. "lua/tw/sv_infantry_swep.lua")
	dofile(Root .. "lua/tw/sv_infantry_cover.lua")

	-- The pack's dumb rocket (82 m/s, falls at sv_gravity): TW's aim lands it on a crossing target.
	local Speed, G = 82 * 39.37, 600
	for _, Case in ipairs({ { Vector(1800, 0, 0), Vector(0, 0, 0), "still" }, { Vector(1500, 600, 0), Vector(0, 500, 0), "crossing" } }) do
		local Dir = Inf.SwepAim(Vector(0, 0, 0), Case[1], Case[2], Speed, G):Forward()
		local Best = math.huge
		for I = 1, 200 do
			local T = I * 0.01
			local P = Dir * (Speed * T) + Vector(0, 0, -0.5 * G * T * T)
			Best = math.min(Best, P:Distance(Case[1] + Case[2] * T))
		end
		Check(Best < 40, "swep: aimed rocket meets the " .. Case[3] .. " target (" .. math.floor(Best) .. " u miss)")
	end
	-- Cost-aware cadence: an expensive target is fired at sooner than a cheap one; the factor is bounded.
	local Cd = TW.ATAim.Cooldown
	Check(Cd(5, "normal", 600) < Cd(5, "normal", 60) and math.abs(Cd(5, "quick", 150) - 3) < 1e-9, "cadence: dear targets sooner, quick = 0.6x")
	Check(Cd(5, "patient", 1) <= 5 * 1.6 * 1.3 + 1e-9 and Cd(5, "?", 1e9) >= 5 * 0.75 - 1e-9, "cadence: bounded")

	-- Ambush: a moving lone vehicle is met beside its predicted path, on the squad's side, not chased.
	local OldCV = TW.CV
	TW.CV = setmetatable({ ATRange = { GetFloat = function() return 3200 end } }, { __index = OldCV })
	local Mover = { Key = 9, P = Vector(2000, 0, 0), V = Vector(0, 400, 0), Escorts = 0, Value = 300 }
	Inf.ATTargets = function() return { Mover } end
	Inf.ATHostile = function() return true end
	Inf.SetOrder = function(s, o) s.Order = o end
	local Sq = { Pos = Vector(0, 0, 0) }
	Inf.Hunt(Sq, 0, 4000)
	local Gp = Sq.Order and Sq.Order.Pos
	Check(Gp and Gp.y > 1000 and math.abs(Gp.x - 400) < 1, "hunt: ambush ahead of a moving vehicle, beside its path on the squad's side (" .. (Gp and string.format("%.0f,%.0f", Gp.x, Gp.y) or "none") .. ")")

	-- Cover: 15 candidates, wall 50 u high at x = -250 between squad and threat; hidden spots first, peek flagged, cached.
	local Traces = 0
	MASK_SOLID_BRUSHONLY = 0
	util.TraceLine = function(t)
		Traces = Traces + 1
		local o, a, b = t.output, t.start, t.endpos
		o.StartSolid, o.HitNormal = false, Vector(0, 0, 1)
		if a.x == b.x and a.y == b.y then o.Hit, o.HitPos = true, Vector(a.x, a.y, 0) return o end
		local f = (a.x - b.x) ~= 0 and (-250 - a.x) / (b.x - a.x)
		o.Hit = f and f > 0 and f < 1 and (a.z + (b.z - a.z) * f) <= 50 or false
		return o
	end
	local Sq2 = {}
	local Threat = Vector(2000, 0, 60)
	local Spots = Inf.CoverSpots(Sq2, Vector(0, 0, 0), Threat, 0)
	local Hid, Order = 0, true
	for I, S in ipairs(Spots) do if S.Hidden then Hid = Hid + 1 if I > Hid then Order = false end end end
	Check(#Spots == 6 and Hid == 4 and Order and Spots[1].Peek, "cover: keeps 6, the 4 behind the wall first, hull-down peek flagged (" .. Hid .. " hidden)")
	Check(Traces == 34, "cover: 15 x 2 traces plus one peek trace per kept hidden spot (" .. Traces .. ")")
	Inf.CoverSpots(Sq2, Vector(50, 0, 0), Threat + Vector(100, 0, 0), 5)
	Check(Traces == 34, "cover: cached while squad and threat stay put")
	Inf.CoverSpots(Sq2, Vector(0, 0, 0), Threat, 16)
	Check(Traces == 68, "cover: refreshed after 15 s")
	-- Posture: riflemen go to hidden spots, the AT soldier is left to the AT job.
	local Moves = {}
	local function NPC(at) local n = { TW_AT = at, P = Vector(0, 0, 0) } function n:GetPos() return self.P end function n:SetLastPosition(p) Moves[self] = p end function n:SetSchedule() end return n end
	local R1, R2, AT = NPC(false), NPC(false), NPC(true)
	Inf.TakeCover(Sq2, { R1, AT, R2 }, Vector(0, 0, 0), Threat, 16)
	Check(Moves[R1] and Moves[R1].x < -250 and Moves[R2] and Moves[R2].x < -250 and not Moves[AT], "cover: riflemen hide behind the wall, the AT soldier is not moved")
	-- Open ground and no launcher: they pull back from it; they used to string out toward it.
	util.TraceLine = function(t)
		local o, a, b = t.output, t.start, t.endpos
		o.StartSolid, o.HitNormal, o.Hit = false, Vector(0, 0, 1), a.x == b.x and a.y == b.y
		o.HitPos = Vector(a.x, a.y, 0)
		return o
	end
	Moves = {}
	Inf.TakeCover({ NextNade = 1e9 }, { R1, R2 }, Vector(0, 0, 0), Threat, 40)
	Check(Moves[R1] and Moves[R1].x < -400 and Moves[R2] and Moves[R2].x < -400, "cover: with no launcher and no cover they pull back")

	Angle, GetConVar, MASK_SOLID_BRUSHONLY = OldAngle, OldGCV, OldMask
	VMeta.Angle, VMeta.Cross, VMeta.Normalize, VMeta.__unm = nil, nil, nil, nil
	TW.CV, Inf.ATTargets, Inf.ATHostile, Inf.SetOrder, util.TraceLine = OldCV, nil, nil, nil, nil
end
dofile(Root .. "dev/tests/cover_cause_test.lua")(Check, Root)
dofile(Root .. "dev/tests/nade_test.lua")(Check, Root)
dofile(Root .. "dev/tests/design_test.lua")(Check, Root)
dofile(Root .. "dev/tests/bail_test.lua")(Check, Root)
dofile(Root .. "dev/tests/running_gear_test.lua")(Check, Root)
dofile(Root .. "dev/tests/acf_driver_test.lua")(Check, Root)
dofile(Root .. "dev/tests/acf_occupant_test.lua")(Check, Root)
dofile(Root .. "dev/tests/counter_test.lua")(Check, Root)
dofile(Root .. "dev/tests/mantlet_test.lua")(Check, Root)
dofile(Root .. "dev/tests/merge_test.lua")(Check, Root)
dofile(Root .. "dev/tests/tips_test.lua")(Check, Root)

-- Light/fast vehicles (combat-3): launch from the light reach, hunt from it, armour unchanged; intel threat mix ----------
do
	local Aim, Inf = TW.ATAim, TW.Infantry
	Check(Aim.LaunchRange(3200, "IFV", 0.55) == 4800 and Aim.LaunchRange(3200, "LT", 1) == 4800, "reach: light vehicles are engaged at the light reach whatever the adaptive range")
	Check(math.abs(Aim.LaunchRange(3200, "MBT", 0.55) - 1760) < 1e-6 and math.abs(Aim.LaunchRange(3200, nil, 0.8) - 2560) < 1e-6, "reach: armour and unknown keep the adaptive range factor")
	Check(Aim.Standoff(3200, "IFV") > Aim.LaunchRange(3200, "MBT", 1) and Aim.Standoff(3200, "IFV") < 4800 and Aim.Standoff(3200, "MBT") == 1600, "reach: hunt standoff inside the light reach, half range against armour")
	Check(Aim.SpeedCtx(Vector(300, 0, 0)) == "fast" and Aim.SpeedCtx(Vector(100, 100, 900)) == "slow" and Aim.SpeedCtx(nil) == "slow", "reach: speed bucket uses ground speed")
	Check(Aim.ThreatMix({ { Cls = "light", Cost = 200 }, { Cls = "armor", Cost = 150 }, { Cls = "inf", Cost = 900 } }) == "light", "mix: light vehicles most of the vehicle cost (infantry ignored)")
	Check(Aim.ThreatMix({ { Cls = "light", Cost = 100 }, { Cls = "heavy", Cost = 450 } }) == "armor" and Aim.ThreatMix({ { Cls = "inf", Cost = 45 } }) == nil and Aim.ThreatMix(nil) == nil, "mix: armour-heavy, or nothing known")
	local OldCV = TW.CV
	TW.CV = setmetatable({ ATRange = { GetFloat = function() return 3200 end } }, { __index = OldCV })
	local IFV = { Key = 7, P = Vector(5000, 0, 0), Escorts = 0, Value = 300, Role = "IFV" }
	Inf.ATTargets = function() return { IFV } end
	Inf.ATHostile = function() return true end
	Inf.SetOrder = function(s, o) s.Order = o end
	local Sq = { Pos = Vector(0, 0, 0) }
	Inf.Hunt(Sq, 0, 8000)
	local D = Sq.Order and Sq.Order.Pos:Distance(IFV.P) or -1
	Check(math.abs(D - Aim.Standoff(3200, "IFV")) < 1, "hunt: a still light vehicle is hunted from the light standoff (" .. math.floor(D) .. " u)")
	TW.CV, Inf.ATTargets, Inf.ATHostile, Inf.SetOrder = OldCV, nil, nil, nil
end

-- Choke learning (mobility-3): wedge cells per hull width class steer A* and spawn spots ---------------------------------
do
	local U = TW.Units
	U.Choke = TW.Adapt.New({ Name = "choke", Decay = 0.9 })
	local Cell, Ctx = U.ChokeKey(Vector(8500, 7400, 0)), U.ChokeCtx(300)
	local Avoid = {}
	U.ChokeAvoid(300, Avoid)
	Check(#Avoid == 0, "choke: nothing learned, nothing avoided")
	for I = 1, 3 do U.Choke:Report(Ctx, Cell, 0, "unit:" .. I) end
	U.ChokeAvoid(300, Avoid)
	Check(#Avoid == 1 and Avoid[1][4] and Avoid[1][3] > 4 and Avoid[1][1].x == 33 * 256 + 128, "choke: three wedged units make the cell a flat A* avoidance for that width class")
	Avoid = {}
	U.ChokeAvoid(120, Avoid)
	Check(#Avoid == 0, "choke: a narrow hull (other width class) is not steered away")
	for I = 4, 9 do U.Choke:Report(Ctx, Cell, 1, "unit:" .. I) end
	Avoid = {}
	U.ChokeAvoid(300, Avoid)
	Check(#Avoid == 0 or Avoid[1][3] < 3, "choke: later successes fade the avoidance")
end

-- Vehicle style genome (VEHICLE_GEN.md G1): the port gives the prototype's control points for every school at every tier
-- (dev/tests/style_fixture.lua, generated from the prototype), and a mix is a plausible, repeatable design.
dofile(Root .. "lua/tw/sv_style.lua")
do
	local Style = TW.Style
	local Fixture = dofile(Root .. "dev/tests/style_fixture.lua")
	local function Near(a, b) return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 1e-9 end
	local function SameList(a, b)
		if #a ~= #b then return false end
		for i = 1, #a do
			if type(a[i]) == "table" then
				if not SameList(a[i], b[i]) then return false end
			elseif not Near(a[i], b[i]) then
				return false
			end
		end
		return true
	end
	local bad = {}
	for _, key in ipairs(Style.SCHOOLS) do
		for tier = 0, Fixture[key] and 3 or -1 do -- the prototype's schools; later ones have no fixture
			-- the prototype had one body plan: compare without the body genes (Style.BODY) added since
			local base = {}
			for k, v in pairs(Style.DATA[key]) do if Style.BODY[k] == nil and k ~= "deckFront" then base[k] = v end end
			local want, got = Fixture[key][tier], Style.Shape(base, tier)
			local ok = SameList(got.hull, want.hull) and SameList(got.tur, want.tur) and Near(got.barrel, want.barrel)
				and Near(got.Hy, want.Hy) and Near(got.roofZ, want.roofZ) and Near(got.noseY, want.noseY)
				and Near(got.mant, want.mant) and #got.wedges == want.wedges and got.T.dome == want.T.dome
			for _, f in ipairs({ "h", "zf", "zr", "zc", "rw", "rearW", "smk" }) do ok = ok and Near(got.T[f], want.T[f]) end
			if not ok then bad[#bad + 1] = key .. tier end
		end
	end
	Check(#bad == 0, "style: every school at every tier matches the prototype's control points (" .. table.concat(bad, " ") .. ")")

	Check(#Style.SCHOOLS == 8 and Style.DATA.dome.tt == "dome" and Style.DATA.cast.eggTurret, "style: the eight schools are data, the dome is the round turret, the cast one an egg")
	local a, b = Style.Mix(7), Style.Mix(7)
	Check(a.ref == b.ref and a.tW == b.tW and a.gun == b.gun, "style: the same seed gives the same design")
	Check(Style.Mix(8).ref ~= a.ref, "style: another seed gives another design")

	-- A mix blends two schools (25-75%), jittered about 6%: each gene stays inside the schools' own range.
	local lo, hi = math.huge, -math.huge
	local wlo, whi = math.huge, -math.huge
	for _, key in ipairs(Style.SCHOOLS) do
		lo, hi = math.min(lo, Style.DATA[key].gun), math.max(hi, Style.DATA[key].gun)
		wlo, whi = math.min(wlo, Style.DATA[key].tW), math.max(whi, Style.DATA[key].tW)
	end
	local inRange, roundDome = true, true
	for seed = 1, 300 do
		local g = Style.Mix(seed)
		if g.gun < lo * 0.94 - 1e-9 or g.gun > hi * 1.06 + 1e-9 then inRange = false end
		if g.tW < wlo * 0.94 - 1e-9 or g.tW > whi * 1.06 + 1e-9 then inRange = false end
		if g.tt == "dome" and math.abs(g.tF - g.tR * (g.eggTurret and Style.EGG_FRONT or 1)) > 1e-9 then roundDome = false end
		if g.unmanned and g.tW > 26 then roundDome = false end
	end
	Check(inRange, "style: 300 mixes keep every gene inside the schools' range")
	Check(roundDome, "style: a dome mix stays round (a cast egg keeps its front to rear) and an unmanned mix keeps its narrow turret")

	-- The shape is finite and ordered for every mix too: nose above the roof of the track, turret inside the hull length.
	local sane = true
	for seed = 1, 300 do
		local g = Style.Mix(seed)
		for tier = 0, 3 do
			local s = Style.Shape(g, tier)
			if s.T.zf <= s.T.zr or s.noseY ~= s.noseY or s.mant < 12 or s.mant > 22 then sane = false end
		end
	end
	Check(sane, "style: 300 mixes at every tier give a turret that runs front to back and a sane mantlet")
end

-- Mount validator (VEHICLE_GEN.md G2): each refusal names its reason, and a part that passes is kept.
dofile(Root .. "lua/tw/sv_mount.lua")
do
	local Mount = TW.Mount
	local function V(x, y, z) return { x = x, y = y, z = z } end
	local hullTop = { min = { x = -60, y = -60, z = -100 }, max = { x = 60, y = 10, z = 100 } }
	local lowBox = { min = { x = -60, y = -60, z = -100 }, max = { x = 60, y = -40, z = 100 } }
	local small = { name = "part", w = 10, h = 5, d = 10, fx = 2, fz = 2 }
	local down = { x = 0, y = -1, z = 0 }
	local function Fresh(surfaces, keep, hull) return Mount.Context(surfaces, keep, hull) end

	Check(Mount.Place(Fresh({ hullTop }), small, { V(0, 50, 0) }, down) == nil, "mount: a part on a flat top is mounted")

	local ctx = Fresh({ hullTop })
	Mount.Place(ctx, small, { V(0, 50, 0) }, down)
	Check(#ctx.placed == 1 and math.abs(ctx.placed[1].bb.max.y - 15 + 0.4) < 1e-9, "mount: a kept part is recorded with its box")
	Check(Mount.Place(ctx, { name = "second", w = 10, h = 5, d = 10, fx = 2, fz = 2 }, { V(2, 50, 0) }, down) == "overlaps part",
		"mount: a part that overlaps a kept one is refused and names it")

	Check(Mount.Place(Fresh({ hullTop }), small, { V(80, 50, 0) }, down) == "no surface", "mount: aimed past the edge finds no surface")
	Check(Mount.Place(Fresh({ hullTop }), small, { V(0, 50, 0) }, { x = 0.02, y = -1, z = 0 }) == nil,
		"mount: a ray that comes square to the top still mounts")
	Check(Mount.Place(Fresh({ hullTop }), small, { V(-65, 12, 0) }, { x = 1, y = -0.05, z = 0 }) == "grazing",
		"mount: a ray that skims the top is refused as grazing")
	Check(Mount.Place(Fresh({ hullTop }), { name = "wide", w = 10, h = 5, d = 10, fx = 40, fz = 2 }, { V(55, 50, 0) }, down)
		== "not fully supported", "mount: a footprint hanging off the edge is not fully supported")
	Check(Mount.Place(Fresh({ hullTop }), { name = "low", w = 10, h = 5, d = 10, fx = 2, fz = 2, minY = 20 }, { V(0, 50, 0) }, down)
		== "wrong surface", "mount: a part that wants a higher surface is refused")

	Check(Mount.Place(Fresh({ hullTop }, { { min = { x = -3, y = 10, z = -3 }, max = { x = 3, y = 20, z = 3 } } }), small, { V(0, 50, 0) }, down)
		== "in the gun's way", "mount: a part in the gun's path is refused")

	local H = { zc = 0, Hy = 0, gy = -30, swR = 20 }
	Check(Mount.Place(Fresh({ hullTop }, nil, H), { name = "far", w = 10, h = 5, d = 10, fx = 2, fz = 2, hull = true },
		{ V(50, 50, 0) }, down) == "turret or gun would sweep it", "mount: a hull part far from the turret may not rise above the gun pivot")
	Check(Mount.Place(Fresh({ lowBox }, nil, H), { name = "far", w = 10, h = 3, d = 10, fx = 2, fz = 2, hull = true },
		{ V(50, 50, 0) }, down) == nil, "mount: a low far part under the pivot is mounted")
	Check(Mount.Place(Fresh({ hullTop }, nil, { zc = 0, Hy = 0, gy = -30, swR = 20, reach = 40 }), { name = "beyond", w = 10, h = 5,
		d = 10, fx = 2, fz = 2, hull = true }, { V(50, 50, 0) }, down) == nil, "mount: a hull part past the muzzle's reach may rise")

	local tries = Mount.Place(Fresh({ hullTop }), small, { V(80, 50, 0), V(0, 50, 0) }, down)
	Check(tries == nil, "mount: a later origin is tried when the first finds no surface")
	Check(Mount.Place(Fresh({ hullTop }), small, { V(80, 50, 0), V(90, 50, 0) }, down) == "no surface",
		"mount: when every origin fails, the last reason is kept")
end

-- Silhouette distance (VEHICLE_GEN.md G3): side, top and front masks compared by shared over covered cells.
do
	local Style = TW.Style
	local slab = Style.Silhouette(Style.DATA.slab, 2)
	Check(Style.Distance(slab, Style.Silhouette(Style.DATA.slab, 2)) == 0, "silhouette: the same design is distance 0")
	local masks, lowest, pair = {}, 1, ""
	for _, key in ipairs(Style.SCHOOLS) do masks[key] = Style.Silhouette(Style.DATA[key], 2) end
	local symmetric = true
	for _, a in ipairs(Style.SCHOOLS) do
		for _, b in ipairs(Style.SCHOOLS) do
			local d = Style.Distance(masks[a], masks[b])
			if math.abs(d - Style.Distance(masks[b], masks[a])) > 1e-12 or d < 0 or d > 1 then symmetric = false end
			if a < b and d < lowest then lowest, pair = d, a .. "/" .. b end
		end
	end
	Check(symmetric, "silhouette: distance is symmetric and between 0 and 1")
	-- The closest pair is heavy/slab at 0.050 (both Western slab turrets); the dome stands furthest out.
	Check(lowest > 0.03, string.format("silhouette: the seven schools are pairwise apart (closest %s %.3f)", pair, lowest))
	local long = {}
	for k, v in pairs(Style.DATA.slab) do long[k] = v end
	long.gun = long.gun + 60
	Check(Style.Distance(slab, Style.Silhouette(long, 2)) > 0, "silhouette: a longer gun alone changes the silhouette")
	Check(Style.Distance(Style.Silhouette(Style.DATA.slab, 0), slab) > 0.02, "silhouette: tier 0 boxes differ from the finished design")

	-- Body genes and separate volumes (G4): mixes spread further apart than the one-body-plan baseline (0.064 at 60 mixes),
	-- and every design at every tier still takes a hatch on the turret roof and stowage on the rear deck.
	local mixes, sum, n = {}, 0, 0
	for seed = 1, 40 do mixes[seed] = Style.Silhouette(Style.Mix(seed), 2) end
	for i = 1, 40 do
		for j = i + 1, 40 do sum, n = sum + Style.Distance(mixes[i], mixes[j]), n + 1 end
	end
	Check(sum / n > 0.1, string.format("body: 40 mixes average %.3f apart (one body plan gave 0.064)", sum / n))
	local hatch = { name = "hatch", w = 8, h = 2, d = 8, fx = 3, fz = 3 }
	local stowage = { name = "stowage", w = 14, h = 6, d = 10, fx = 5, fz = 4 }
	local refused = {}
	local function TryAll(label, g)
		for tier = 0, 3 do
			local s = Style.Shape(g, tier)
			for _, v in ipairs(s.vols) do
				if not (v.z1 - v.z0 >= 3 and v.y1 - v.y0 >= 3 and v.xOut - v.xIn >= 3) then refused[#refused + 1] = label .. tier .. " " .. v.name end
			end
			local ctx = TW.Mount.Context(Style.Boxes(s))
			local why = TW.Mount.Place(ctx, hatch, { { x = 0, y = 300, z = s.T.zc } }, { x = 0, y = -1, z = 0 })
			if why then refused[#refused + 1] = label .. tier .. " hatch: " .. why end
			-- several picks in order, as the generator gives a part (a long bustle box can cover the first)
			why = TW.Mount.Place(ctx, stowage, { { x = s.W * 0.4, y = 300, z = s.z0 + 25 }, { x = s.W * 0.6, y = 300, z = s.z0 + 25 },
				{ x = s.W * 0.6, y = 300, z = s.z0 + 40 } }, { x = 0, y = -1, z = 0 })
			if why then refused[#refused + 1] = label .. tier .. " stowage: " .. why end
		end
	end
	for _, key in ipairs(Style.SCHOOLS) do TryAll(key, Style.DATA[key]) end
	for seed = 1, 100 do TryAll("mix" .. seed .. " ", Style.Mix(seed)) end
	Check(#refused == 0, "body: every school and 100 mixes at every tier mount a roof hatch and rear stowage ("
		.. table.concat(refused, "; ", 1, math.min(#refused, 6)) .. ")")
	Check(Style.Shape(Style.DATA.unmanned, 2).TurY > Style.DATA.unmanned.Hy and Style.Shape(Style.DATA.unmanned, 0).TurY == Style.DATA.unmanned.Hy,
		"body: a turret ring lifts the turret from tier 1 on")
	local frontDeck = Style.Shape(Style.DATA.front, 2).vols
	local deckAhead = false
	for _, v in ipairs(frontDeck) do if v.name == "deck" and v.z0 >= Style.Shape(Style.DATA.front, 2).T.zf then deckAhead = true end end
	Check(deckAhead, "body: a front-engine design carries its raised deck ahead of the turret")
end

if Feature("vehicles") then -- feature block (not core): TW_TEST_ONLY=vehicles or TW_TEST_ALL=1 runs it; body left unindented
-- Components-first fit (VEHICLE_GEN.md G5): the armour grows around the crew, gun, powerpack and ammunition.
dofile(Root .. "lua/tw/sv_layout.lua")
do
	local Style, Layout = TW.Style, TW.Layout
	local function Names(parts)
		local t = {}
		for _, p in ipairs(parts) do t[p.name] = (t[p.name] or 0) + 1 end
		return t
	end
	local bad, shrunk = {}, false
	local function Audit(label, g0)
		local g, _, _, why = Layout.Fit(g0, 2)
		if why then bad[#bad + 1] = label .. " " .. why return end
		-- fitted at the design tier, the parts hold at every tier: tier 0's box turret covers them (tRmin)
		for tier = 0, 3 do
			local shape = Style.Shape(g, tier)
			local parts = Layout.Parts(g, shape)
			for i, p in ipairs(parts) do
				if Layout.Outside(shape, p) > 0 then bad[#bad + 1] = label .. " t" .. tier .. " " .. p.name .. " outside" end
				for j = i + 1, #parts do
					if Layout.Clash(p, parts[j]) > 0 then bad[#bad + 1] = label .. " t" .. tier .. " " .. p.name .. " in " .. parts[j].name end
				end
			end
		end
		for _, k in ipairs({ "Hy", "hW", "z1", "tR", "tH", "tW" }) do
			if (g[k] or Style.BODY[k]) < (g0[k] or Style.BODY[k]) - 1e-9 then shrunk = true end
		end
		if g.z0 > g0.z0 + 1e-9 then shrunk = true end
	end
	for _, key in ipairs(Style.SCHOOLS) do Audit(key, Style.DATA[key]) end
	for seed = 1, 1000 do Audit("mix" .. seed, Style.Mix(seed)) end
	for _, c in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 40 do Audit(c .. seed, Style.Vehicle(seed, { class = c })) end
	end
	Check(#bad == 0, "fit: every school, 1000 mixes and 40 of each class hold every part inside the armour at every tier ("
		.. table.concat(bad, "; ", 1, math.min(#bad, 5)) .. ")")
	Check(not shrunk, "fit: the armour only grows around the parts, never shrinks below the design")

	local _, _, manual = Layout.Fit(Style.DATA.slab, 2)
	local _, _, auto = Layout.Fit(Style.DATA.dome, 2)
	local _, _, crewless = Layout.Fit(Style.DATA.unmanned, 2)
	local m, a, u = Names(manual), Names(auto), Names(crewless)
	Check(m.loader == 1 and m.ammo == 1 and not m.carousel and a.carousel == 1 and not a.loader and not a.ammo,
		"fit: a manual loader rides in the turret with a bustle rack; an autoloader has a carousel and no loader")
	Check(u.gunner == 1 and u.commander == 1 and u.driver == 1 and not u.loader, "fit: the unmanned turret's crew sit in the hull")
	local unmannedShape = Style.Shape(Style.DATA.unmanned, 2)
	local inHull = true
	for _, p in ipairs(crewless) do
		if (p.name == "gunner" or p.name == "commander") and p.max.y > unmannedShape.Hy then inHull = false end
	end
	Check(inHull, "fit: no unmanned crew seat rises into the turret")
	local fg, fs, front = Layout.Fit(Style.DATA.front, 2)
	local pp
	for _, p in ipairs(front) do if p.name == "powerpack" then pp = p end end
	Check(pp and pp.min.z > fs.T.zc and fg.deckFront, "fit: a front-engine design carries its powerpack ahead of the turret")
	local a1, a2 = Layout.Fit(Style.Mix(77), 2), Layout.Fit(Style.Mix(77), 2)
	Check(a1.Hy == a2.Hy and a1.tW == a2.tW and a1.z1 == a2.z1, "fit: the same design fits the same way")
	local grownDome = Layout.Fit(Style.DATA.dome, 2)
	Check(grownDome.tR == grownDome.tF, "fit: a dome turret grows round")

	-- Doctrine (VEHICLE_GEN.md G6): each doctrine's fitted designs form their own group, told apart by the nearest group
	-- centre over the numeric genes, and lean the intended way.
	local docs, sets = { "protection", "mobility", "firepower" }, {}
	for _, d in ipairs(docs) do
		sets[d] = {}
		for seed = 1, 60 do sets[d][seed] = (Layout.Fit(Style.Mix(seed, { doctrine = d }), 2)) end
	end
	local keys, mean, sd = Style.NUM_KEYS, {}, {}
	for _, k in ipairs(keys) do
		local sum, sq, n = 0, 0, 0
		for _, d in ipairs(docs) do
			for _, g in ipairs(sets[d]) do
				local v = g[k] or Style.BODY[k]
				sum, sq, n = sum + v, sq + v * v, n + 1
			end
		end
		mean[k] = sum / n
		sd[k] = math.sqrt(math.max(1e-9, sq / n - mean[k] ^ 2))
	end
	local function Vec(g)
		local v = {}
		for i, k in ipairs(keys) do v[i] = ((g[k] or Style.BODY[k]) - mean[k]) / sd[k] end
		return v
	end
	local centre = {}
	for _, d in ipairs(docs) do
		local c = {}
		for i = 1, #keys do c[i] = 0 end
		for _, g in ipairs(sets[d]) do
			for i, x in ipairs(Vec(g)) do c[i] = c[i] + x / #sets[d] end
		end
		centre[d] = c
	end
	local worstAcc, worstPair = 1, ""
	for a = 1, #docs do
		for b = a + 1, #docs do
			local da, db, ok, n = docs[a], docs[b], 0, 0
			for _, d in ipairs({ da, db }) do
				for _, g in ipairs(sets[d]) do
					local v, ea, eb = Vec(g), 0, 0
					for i = 1, #keys do ea, eb = ea + (v[i] - centre[da][i]) ^ 2, eb + (v[i] - centre[db][i]) ^ 2 end
					if (ea < eb and da or db) == d then ok = ok + 1 end
					n = n + 1
				end
			end
			if ok / n < worstAcc then worstAcc, worstPair = ok / n, da .. "/" .. db end
		end
	end
	Check(worstAcc >= 0.9, string.format("doctrine: designs of two doctrines are told apart (worst %s %.2f)", worstPair, worstAcc))
	local function Mean(d, fn)
		local s = 0
		for _, g in ipairs(sets[d]) do s = s + fn(g) end
		return s / #sets[d]
	end
	local function Glacis(g) return g.glacis end
	local function Gun(g) return g.gun end
	local function Length(g) return g.z1 - g.z0 end
	Check(Mean("protection", Glacis) > Mean("mobility", Glacis) and Mean("mobility", Length) < Mean("protection", Length)
		and Mean("firepower", Gun) > Mean("protection", Gun) and Mean("firepower", Gun) > Mean("mobility", Gun),
		"doctrine: protection has the longer glacis, mobility the shorter hull, firepower the longer gun")

	local plain, again = Style.Mix(5), Style.Mix(5, nil)
	Check(plain.ref == again.ref and plain.gun == again.gun and plain.doctrine == nil, "doctrine: no options is the plain mix")
	local allDome = true
	for seed = 1, 30 do
		local g = Style.Mix(seed, { schools = { "dome" } })
		if g.tt ~= "dome" or g.tR ~= g.tF then allDome = false end
	end
	Check(allDome, "doctrine: a faction with one school builds that school, still round")
	local mob = Style.Mix(9, { doctrine = "mobility" })
	Check(mob.wheels >= 5 and mob.doctrine == "mobility" and mob.ref:find("mobility-first", 1, true) ~= nil,
		"doctrine: a design records its doctrine and keeps at least five road wheels")

	-- Vehicle classes (VEHICLE_GEN.md G7): each class fits its parts, takes fittings, and its silhouettes stand apart from
	-- the tanks' (further from them than tanks are from each other).
	local N, sil, classBad = 20, {}, {}
	local hatch = { name = "hatch", w = 8, h = 2, d = 8, fx = 3, fz = 3 }
	local stowage = { name = "stowage", w = 14, h = 6, d = 10, fx = 5, fz = 4 }
	for _, c in ipairs(Style.CLASS_ORDER) do
		sil[c] = {}
		for seed = 1, N do
			local g, shape, parts, why = Layout.Fit(Style.Vehicle(seed, { class = c }), 2)
			if why then classBad[#classBad + 1] = c .. seed .. " " .. why end
			local ctx = TW.Mount.Context(Style.Boxes(shape))
			local down = { x = 0, y = -1, z = 0 }
			local w1 = TW.Mount.Place(ctx, hatch, { { x = 0, y = 300, z = shape.T.zc } }, down)
			local w2 = TW.Mount.Place(ctx, stowage, { { x = shape.W * 0.4, y = 300, z = shape.z0 + 25 },
				{ x = shape.W * 0.6, y = 300, z = shape.z0 + 25 }, { x = shape.W * 0.6, y = 300, z = shape.z0 + 40 },
				{ x = shape.W * 0.8, y = 300, z = shape.z0 + 25 } }, down) -- out on the deck, past a wide bustle
			if w1 or w2 then classBad[#classBad + 1] = c .. seed .. " " .. (w1 or w2) end
			sil[c][seed] = Style.Silhouette(g, 2)
		end
	end
	Check(#classBad == 0, "class: every class fits its parts and mounts a hatch and stowage (" .. table.concat(classBad, "; ", 1, math.min(#classBad, 5)) .. ")")
	local function MeanD(a, b)
		local s, n = 0, 0
		for i = 1, N do
			for j = 1, N do
				if a ~= b or i < j then s, n = s + Style.Distance(sil[a][i], sil[b][j]), n + 1 end
			end
		end
		return s / n
	end
	local tankTank, apart = MeanD("tank", "tank"), {}
	for _, c in ipairs(Style.CLASS_ORDER) do
		if c ~= "tank" then
			local d = MeanD(c, "tank")
			if d < tankTank + 0.02 or d < MeanD(c, c) then apart[#apart + 1] = string.format("%s %.3f", c, d) end
		end
	end
	Check(#apart == 0, string.format("class: every class stands apart from the tanks (tanks %.3f apart; %s)", tankTank, table.concat(apart, ", ")))

	local function PartsOf(c)
		local g, shape, parts = Layout.Fit(Style.Vehicle(3, { class = c }), 2)
		return Names(parts), shape, g
	end
	local apc, apcShape = PartsOf("apc")
	local ifv = PartsOf("ifv")
	local _, spgShape = PartsOf("spg")
	local _, aaShape = PartsOf("aa")
	Check(apc.troops == 1 and apc.gunner == 1 and not apc.commander and not apc.loader and ifv.troops == 1 and ifv.gunner == 1,
		"class: carriers have a troop compartment; an APC's station is worked from the hull, an IFV's turret is crewed")
	Check(apcShape.T.h < 16, "class: an APC carries a small weapon station, not a turret")
	Check(spgShape.T.zc < (spgShape.z0 + spgShape.z1) / 2, "class: a self-propelled gun has its gun house at the rear")
	local radar = false
	for _, v in ipairs(aaShape.vols) do if v.name == "radar" then radar = true end end
	Check(radar and aaShape.gunX > 0, "class: an anti-aircraft vehicle has a radar and twin guns beside the turret")
	local v1, v2 = Style.Vehicle(11, { class = "spg" }), Style.Vehicle(11, { class = "spg" })
	Check(v1.tW == v2.tW and v1.zc == v2.zc and v1.class == "spg", "class: the same seed gives the same vehicle")
end

-- Plates (VEHICLE_GEN.md G8, step 1): every body of every design is sealed, faces outward, is flat face by face, and holds
-- the volume its cross-sections say.
dofile(Root .. "lua/tw/sv_plates.lua")
-- Bodies cut from planes: a box's six planes give the box; a slanted plane takes off the right volume; all stay sealed.
do
	local Plates = TW.Plates
	local function Plane(nx, ny, nz, px, py, pz) return Plates.Plane({ x = nx, y = ny, z = nz }, { x = px, y = py, z = pz }) end
	local box = { x0 = -10, x1 = 10, y0 = -10, y1 = 10, z0 = -10, z1 = 10 }
	local cube = Plates.Convex("cube", { Plane(1, 0, 0, 1, 0, 0), Plane(-1, 0, 0, -1, 0, 0), Plane(0, 1, 0, 0, 1, 0), Plane(0, -1, 0, 0, -1, 0),
		Plane(0, 0, 1, 0, 0, 1), Plane(0, 0, -1, 0, 0, -1) }, box)
	local cut = Plates.Convex("cut", { Plane(1, 0, 0, 1, 0, 0), Plane(-1, 0, 0, -1, 0, 0), Plane(0, 1, 0, 0, 1, 0), Plane(0, -1, 0, 0, -1, 0),
		Plane(0, 0, 1, 0, 0, 1), Plane(0, 0, -1, 0, 0, -1), Plane(1, 1, 0, 0.5, 0.5, 0) }, box)
	local untouched = Plates.Convex("big", { Plane(1, 0, 0, 20, 0, 0) }, box)
	local gone = Plates.Convex("none", { Plane(1, 0, 0, -20, 0, 0) }, box)
	Check(cube and #cube.faces == 6 and math.abs(Plates.Volume(cube) - 8) < 1e-6 and Plates.OpenEdges(cube) == 0,
		"plates: six planes cut a sealed 2x2x2 cube from the box")
	Check(cut and #cut.faces == 7 and math.abs(Plates.Volume(cut) - 7) < 1e-6 and Plates.OpenEdges(cut) == 0,
		"plates: a slanted plane takes its corner off the cube and the body stays sealed")
	Check(untouched and math.abs(Plates.Volume(untouched) - 8000) < 1e-6 and gone == nil,
		"plates: a plane outside the box leaves it whole; one past it leaves nothing")
	local square = { { 0, 0 }, { 0, 2 }, { 2, 2 }, { 2, 0 } }
	local plan = { { -1, 0 }, { 1, 0 }, { 1, 2 }, { -1, 2 } }
	local block = Plates.Outlined("block", { side = square, plan = plan })
	local nosed = Plates.Outlined("nosed", { side = { { 0, 0 }, { 2, 0 }, { 2, 1 }, { 1, 2 }, { 0, 2 } }, plan = plan })
	local arrow = Plates.Outlined("arrow", { side = square, plan = { { -1, 0 }, { 1, 0 }, { 1, 1 }, { 0, 2 }, { -1, 1 } } })
	local function Sealed(body, faces, volume)
		return body and #body.faces == faces and math.abs(Plates.Volume(body) - volume) < 1e-6 and Plates.OpenEdges(body) == 0
	end
	Check(Sealed(block, 6, 8), "plates: a square side across a square plan is a sealed cube, whichever way the outline winds")
	Check(Sealed(nosed, 7, 7), "plates: one cut point on the side outline takes the nose corner off")
	Check(Sealed(arrow, 7, 6), "plates: a plan whose sides slant back to a point gives the arrow front")
	local long = { { -1, 0 }, { 1, 0 }, { 1, 10 }, { -1, 10 } }
	local section = { z0 = 0, z1 = 10, y0 = 0, y1 = 4, frontShare = 0.3, backShare = 0.2 }
	local plainSide = Plates.Profile(section)
	section.front = { { 1, 0.5 } }
	local pointed = Plates.Profile(section)
	Check(Sealed(Plates.Outlined("plain", { side = plainSide, plan = long }), 6, 80) and Plates.IsConvex(plainSide),
		"plates: a block with no cut points keeps square ends")
	Check(Sealed(Plates.Outlined("pointed", { side = pointed, plan = long }), 7, 68) and Plates.IsConvex(pointed),
		"plates: one front point turns the front section into an upper and lower glacis meeting at the nose")
	local leaning = Plates.Outlined("leaning", { side = square, plan = plan, front = { { -1, 0 }, { 1, 0 }, { 0.5, 2 }, { -0.5, 2 } } })
	Check(Sealed(leaning, 6, 6), "plates: a front outline narrower at the top leans both sides in")
end
do
	local Style, Layout, Plates = TW.Style, TW.Layout, TW.Plates
	local abs = math.abs
	local function OutlineArea(outline)
		local area = 0
		for i, a in ipairs(outline) do
			local b = outline[i % #outline + 1]
			area = area + (a[1] * b[2] - b[1] * a[2]) / 2
		end
		return area
	end
	local function Blend(ringA, ringB, t)
		local outline = {}
		for i, a in ipairs(ringA.outline) do
			local b = ringB.outline[i]
			outline[i] = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t }
		end
		return outline
	end
	-- Volume from cross-sections: Simpson's rule, exact for the curved surface between two rings. A bent quad split in two
	-- triangles cuts slightly inside or outside that surface, so the mesh may differ by a fraction of a percent.
	local function SectionVolume(rings)
		local volume = 0
		for r = 1, #rings - 1 do
			local a, b = rings[r], rings[r + 1]
			local mid = OutlineArea(Blend(a, b, 0.5))
			volume = volume + (b.z - a.z) * (OutlineArea(a.outline) + 4 * mid + OutlineArea(b.outline)) / 6
		end
		return volume
	end
	-- Hull volume straight from Style.HullHalf, sampled on a 1-unit grid.
	local function OutlineVolume(shape)
		local volume = 0
		for z = shape.z0 + 0.5, shape.z1 - 0.5 do
			local section = Style.SectionAt(shape.hull, z)
			for y = section[2] + 0.25, section[3], 0.5 do
				volume = volume + 2 * (Style.HullHalf(section, y, shape.lowW, shape.guard) or 0) * 0.5
			end
		end
		return volume
	end

	local open, inverted, bent, wrongVolume, worstHullError = 0, 0, 0, 0, 0
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 40 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				local shape = Style.Shape(design, tier)
				local rings = Plates.Rings(shape)
				for b, body in ipairs(Plates.Mesh(shape)) do
					local volume = Plates.Volume(body)
					if Plates.OpenEdges(body) > 0 then open = open + 1 end
					if volume <= 0 then inverted = inverted + 1 end
					if abs(volume - SectionVolume(rings[b].rings)) > 0.005 * abs(volume) then wrongVolume = wrongVolume + 1 end
					for _, face in ipairs(body.faces) do
						if Plates.Bend(face.corners, face.normal) > Plates.MAX_BEND then bent = bent + 1 end
					end
					if b == 1 and seed <= 8 then
						worstHullError = math.max(worstHullError, abs(volume / OutlineVolume(shape) - 1))
					end
				end
			end
		end
	end
	Check(open == 0, "plates: every body is sealed, each edge shared with one neighbour (" .. open .. " open)")
	Check(inverted == 0, "plates: every body's faces point outward (" .. inverted .. " inverted)")
	Check(bent == 0, "plates: every face is flat within " .. Plates.MAX_BEND .. " (" .. bent .. " bent)")
	Check(wrongVolume == 0, "plates: each body holds the volume its cross-sections give (" .. wrongVolume .. " off)")
	Check(worstHullError < 0.03, string.format("plates: the hull matches the outline the fit uses (worst %.1f%%)", worstHullError * 100))

	local shape = Style.Shape(Layout.Fit(Style.Mix(5), 2), 2)
	local roles = {}
	for _, face in ipairs(Plates.Mesh(shape)[1].faces) do roles[face.role] = (roles[face.role] or 0) + 1 end
	Check(roles.front and roles.rear and roles.roof and roles.belly and roles.side,
		"plates: a hull has front, rear, roof, belly and side plates")
end

-- Slabs (VEHICLE_GEN.md G8, step 2): plates thickened inward with mitred corners, packed into custom props that a
-- starfall_prop dupe accepts.
dofile(Root .. "lua/tw/sv_slabs.lua")
do
	local Style, Layout, Plates, Slabs = TW.Style, TW.Layout, TW.Plates, TW.Slabs
	local ratios, backwards, tooClose, outOfRange, tooManyProps, overfullProp, mixedProp = {}, 0, 0, 0, 0, 0, 0
	local minSpacingSqr = Slabs.MIN_SPACING ^ 2
	local function TooClose(points)
		for i = 1, #points do
			for j = i + 1, #points do
				local a, b = points[i], points[j]
				if (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2 < minSpacingSqr then return true end
			end
		end
		return false
	end
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 30 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				local slabs = Slabs.Build(Plates.Mesh(Style.Shape(design, tier)))
				for _, slab in ipairs(slabs) do
					local ratio = Slabs.DepthRatio(slab)
					ratios[#ratios + 1] = ratio
					if ratio <= 0 then backwards = backwards + 1 end
					if TooClose(slab.points) then tooClose = tooClose + 1 end
					if #slab.points < 4 or #slab.points > 300 then outOfRange = outOfRange + 1 end
				end
				local props = Slabs.Pack(slabs)
				if #props > 12 then tooManyProps = tooManyProps + 1 end
				for _, prop in ipairs(props) do
					if #prop.slabs > Slabs.MAX_CONVEXES then overfullProp = overfullProp + 1 end
					for _, slab in ipairs(prop.slabs) do
						if slab.prop ~= prop.part then mixedProp = mixedProp + 1 end
					end
				end
			end
		end
	end
	table.sort(ratios)
	local median, low = ratios[math.floor(#ratios / 2)], ratios[math.floor(#ratios * 0.01)]
	Check(backwards == 0, "slabs: no plate is thickened outward or turned inside out (" .. backwards .. ")")
	Check(math.abs(median - 1) < 0.02 and low > 0.6,
		string.format("slabs: plates have their intended depth (median %.3f, 1st percentile %.3f)", median, low))
	Check(tooClose == 0 and outOfRange == 0, "slabs: every convex has 4-300 points at least 0.2 apart (" .. tooClose .. ", " .. outOfRange .. ")")
	Check(overfullProp == 0 and mixedProp == 0, "slabs: props hold at most 10 slabs, hull and turret apart")
	Check(tooManyProps == 0, "slabs: a vehicle's armour is at most 12 props (" .. tooManyProps .. " over)")

	local slabs = Slabs.Build(Plates.Mesh(Style.Shape(Layout.Fit(Style.Mix(5), 2), 2)))
	local frontDepth, sideDepth = 0, math.huge
	for _, slab in ipairs(slabs) do
		if slab.body == "hull" and slab.role == "front" then frontDepth = math.max(frontDepth, slab.thickness) end
		if slab.body == "hull" and slab.role == "side" then sideDepth = math.min(sideDepth, slab.thickness) end
	end
	Check(frontDepth > sideDepth, "slabs: the hull front is thicker than its sides")

	-- prop specs for the dupe: the dupe's frame (facing north), points relative to the prop, one material a convex
	local specs = Slabs.PropSpecs(Slabs.Pack(slabs))
	local inRange, materialsMatch, frontX, rearX = true, true, -math.huge, math.huge
	for _, spec in ipairs(specs) do
		if #spec.materials ~= #spec.convexes then materialsMatch = false end
		for _, convex in ipairs(spec.convexes) do
			for _, p in ipairs(convex) do
				if math.abs(p[1]) > 2048 or math.abs(p[2]) > 2048 or math.abs(p[3]) > 2048 then inRange = false end
			end
		end
	end
	for _, slab in ipairs(slabs) do
		if slab.body == "hull" and slab.role == "front" then frontX = math.max(frontX, slab.outer[1].z) end
		if slab.body == "hull" and slab.role == "rear" then rearX = math.min(rearX, slab.outer[1].z) end
	end
	local hullSpec = specs[1]
	local first = slabs[1].points[1] -- the first hull slab's first point, back in the dupe's frame
	local placed = hullSpec.convexes[1][1]
	local back = { placed[1] + hullSpec.origin.x, placed[2] + hullSpec.origin.y, placed[3] + hullSpec.origin.z }
	Check(inRange and materialsMatch, "slabs: dupe specs keep every point within 2048 of its prop and give each convex a material")
	Check(math.abs(back[1] - first.x) < 1e-6 and math.abs(back[2] - first.z) < 1e-6 and math.abs(back[3] - first.y) < 1e-6
		and frontX > rearX, "slabs: specs are in the dupe's frame (right +x, forward +y as ACF's orientation test wants, up +z)")
end

-- Chassis (VEHICLE_GEN.md G8, step 3b): baseplate, four Axis wheels and a fitted track around the armour.
dofile(Root .. "lua/tw/sv_rounds_table.lua")
dofile(Root .. "lua/tw/sv_rounds.lua")
dofile(Root .. "lua/tw/sv_chassis.lua")
Check(TW.Chassis.GROUND == TW.Style.GROUND, "chassis: the style's ground (tank clearance) is where the chassis stands the vehicle")
do
	local Style, Layout, Plates, Slabs, Chassis = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Chassis
	-- ACF-3's calibre limits (acf/entities/guns/*.lua CaliberLimits)
	local CALIBER_LIMITS = { ["ACF.Guns.Cannon"] = { 20, 170 }, ["ACF.Guns.Autocannon"] = { 20, 60 }, ["ACF.Guns.Machinegun"] = { 5.56, 15 },
		["ACF.Guns.Howitzer"] = { 75, 203 }, ["ACF.Guns.RotaryAutocannon"] = { 7.62, 37 } }
	local offGround, plateOutside, badTrack, overBudget, badDrive, badMotor, badGyro, badCrew, badPower, badGun, built = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	local tankRounds, fullRounds = 0, 0
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 30 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				local shape = Style.Shape(design, tier)
				local spec = Chassis.Spec(shape, design.wheels, tier, Layout.Parts(design, shape), class)
				built = built + 1
				local plate, track = spec.plate, spec.track
				for _, wheel in ipairs(spec.wheels) do
					local bottom = wheel.pos.z - wheel.radius
					local alongHull = wheel.pos.y > shape.z0 and wheel.pos.y < shape.z1
					if math.abs(bottom - Chassis.GROUND) > 1e-6 or not alongHull then offGround = offGround + 1 end
				end
				-- the baseplate is the floor: its top on the flat bottom, within the hull's length and lower width
				local belly = Chassis.Belly(shape)
				local plateEnds = plate.pos.y - plate.length / 2 >= shape.z0 - 1e-6 and plate.pos.y + plate.length / 2 <= shape.z1 + 1e-6
				local onBelly = math.abs(plate.pos.z + plate.thickness / 2 - belly) < 1e-6
				if not plateEnds or not onBelly or plate.length < 40 or plate.width <= 0 or plate.width / 2 > shape.lowW + 1e-6
					or plate.pos.z - plate.thickness / 2 <= Chassis.GROUND then
					plateOutside = plateOutside + 1
				end
				-- the drawn wheels reach the ground from the plate, inside the hull's length, and fit side by side
				local reach = plate.pos.z + track.systemOffsetZ - track.suspensionZ
				local trackRear = plate.pos.y + track.systemOffsetX - track.suspensionX / 2
				local trackFront = plate.pos.y + track.systemOffsetX + track.suspensionX / 2
				if math.abs(reach - Chassis.GROUND) > 1e-6 or trackRear < shape.z0 or trackFront > shape.z1 or track.wheelRadius <= 0
					or track.wheelCount ~= #Chassis.RunningGear(shape, design.wheels).roadZ + 2
					or track.whnBodygroup[design.deckFront and 1 or 2] ~= "001" or track.whnBodygroup[design.deckFront and 2 or 1] ~= "" then
					badTrack = badTrack + 1
				end
				-- the turret ring sits on the turret's floor inside its plan, the trunnion inside the turret at the mantlet
				local ring, trunnion, t = spec.ring, spec.trunnion, shape.T
				local ringOk = ring.size >= 2 and ring.size <= 512 and ring.pos.y > t.zr and ring.pos.y < t.zf
					and math.abs(ring.pos.z - shape.TurY) < 1e-6
				local trunnionOk = trunnion.size >= 4 and trunnion.size <= 48 and trunnion.pos.y > t.zc and trunnion.pos.y <= t.zf + 3
					and trunnion.pos.z > shape.TurY and trunnion.pos.z < shape.TurY + t.h
				if not (ringOk and trunnionOk) then badDrive = badDrive + 1 end
				-- each drive's motor within ACF's reach (acf_turret_motor: across the drive's axis its ring's radius x 1.2 + 12 + the
				-- motor's size x 7.5, along it 12 and more with the ring's height) and sizes; the ring turns about z, the trunnion about x
				for _, drive in ipairs({ ring, trunnion }) do
					local m = drive.motor
					local dx, dy, dz = m.pos.x - drive.pos.x, m.pos.y - drive.pos.y, m.pos.z - drive.pos.z
					local along, across = dz, math.sqrt(dx * dx + dy * dy)
					if drive == trunnion then along, across = dx, math.sqrt(dy * dy + dz * dz) end
					if math.abs(along) > 12 or across > drive.size / 2 * 1.2 + 12 + m.size * 7.5
						or m.size < 0.5 or m.size > 6 or m.teeth < 8 or m.teeth > 48 then
						badMotor = badMotor + 1
					end
				end
				-- the elevation motor clear of the gun's body (ACF disables a motor that overlaps the gun): beside it or under it
				local gun, m = Chassis.GUNS[class], trunnion.motor
				if gun then
					local scale = Chassis.Armament(Layout.Parts(design, shape), shape, class, tier).caliber / gun.base
					local beside = math.abs(m.pos.x - trunnion.pos.x) >= gun.side * scale + 4.67 * m.size
					local under = trunnion.pos.z - m.pos.z >= gun.below * scale + 7.69 * m.size
					if not (beside or under) then badMotor = badMotor + 1 end
				end
				if (tier >= 2) ~= (spec.gyro ~= nil) then badGyro = badGyro + 1 end
				-- ACF needs a gunner for a turret and a driver; every seat on the hull floor or the turret basket, above the plate
				local roles = {}
				for _, member in ipairs(spec.crew) do
					roles[member.role] = true
					if member.pos.z < plate.pos.z or member.pos.z > shape.Hy then badCrew = badCrew + 1 end
				end
				if not (roles.Gunner and roles.Driver) then badCrew = badCrew + 1 end
				-- the drivetrain in the powerpack: within the hull's length and above the plate, fuel tanks at ACF's sizes
				local drive = spec.drive
				if not drive then badPower = badPower + 1 else
					for _, piece in ipairs({ drive.engine, drive.gearbox, drive.fuel[1], drive.fuel[2] }) do
						if piece.pos.y < shape.z0 or piece.pos.y > shape.z1 or piece.pos.z < plate.pos.z then badPower = badPower + 1 end
					end
					-- the engine's shaft runs along the hull into the gearbox, and every wheel within ACF's 85 degrees of the
					-- gearbox's side output (80 here, for margin)
					if (drive.gearbox.pos.y > drive.engine.pos.y) ~= drive.forward then badPower = badPower + 1 end
					for _, wheel in ipairs(spec.wheels) do
						local across, along = math.abs(wheel.pos.x - drive.gearbox.pos.x), math.abs(wheel.pos.y - drive.gearbox.pos.y)
						if math.deg(math.atan2(along, across)) > 80 then badPower = badPower + 1 end
					end
					for _, tank in ipairs(drive.fuel) do
						if math.min(tank.length, tank.width, tank.height) < 6 or math.max(tank.length, tank.width, tank.height) > 96 then badPower = badPower + 1 end
						-- ACF switches off an engine overlapping its fuel: each tank clears the engine's half-width
						if math.abs(tank.pos.x - drive.engine.pos.x) - tank.width / 2 < drive.engine.kind.half then badPower = badPower + 1 end
					end
				end
				local props = #Slabs.Pack(Slabs.Build(Plates.Mesh(shape)))
				local arms = spec.armament
				local limits = arms and CALIBER_LIMITS[arms.weapon]
				if not (limits and arms.caliber >= limits[1] and arms.caliber <= limits[2] and (arms.crate.along or 0) >= 1 and arms.crate.across >= 1 and arms.crate.high >= 1
					and arms.crate.pos.y > shape.z0 and arms.crate.pos.y < shape.z1 and arms.pos.y > shape.T.zr and arms.pos.y < shape.T.zf + 7 + shape.barrel) then
					badGun = badGun + 1
				end
				-- a round from ACF's shortest (1.5 calibres) to the class's full length, which most tanks' racks hold
				if arms then
					local gun = Chassis.GUNS[class]
					local full = gun.roundLength * arms.caliber / gun.base / 2.54
					if arms.crate.length < 1.5 * arms.caliber / 25.4 or arms.crate.length > full + 1e-6 then badGun = badGun + 1 end
					if class == "tank" then
						tankRounds = tankRounds + 1
						if arms.crate.length > full - 1e-6 then fullRounds = fullRounds + 1 end
					end
				end
				if 1 + #spec.wheels + 1 + 2 + 3 + #spec.crew + 5 + props + 3 + 3 > 80 or 1 + #spec.wheels > 11 then overBudget = overBudget + 1 end
			end
		end
	end
	-- turret plans fit a square or a slightly long rectangle, after the fit has grown them
	local badPlan = 0
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 40 do
			local g = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			local ratio = (g.tF + g.tR) / (2 * g.tW)
			if ratio < Style.SQUAT_MIN - 1e-6 or ratio > Style.SQUAT_MAX + 1e-6 then badPlan = badPlan + 1 end
		end
	end
	Check(badPlan == 0, "style: every fitted turret is 1 to 1.3 times as long as wide (" .. badPlan .. " not)")
	Check(offGround == 0, "chassis: four physics wheels touch the ground under the hull (" .. offGround .. " off)")
	Check(plateOutside == 0, "chassis: the baseplate is the hull's floor, above the ground (" .. plateOutside .. " outside)")
	Check(badTrack == 0, "chassis: the track's drawn wheels reach the ground inside the hull's length, the sprocket at the engine's end (" .. badTrack .. " of " .. built .. ")")
	Check(badMotor == 0, "chassis: each turret drive's motor sits within ACF's reach, at ACF's sizes (" .. badMotor .. " off)")
	Check(badPower == 0, "chassis: an engine, a CVT reaching all four wheels and two fuel tanks in every powerpack (" .. badPower .. " off)")
	Check(badCrew == 0, "chassis: a gunner and a driver in every vehicle, every seat inside the hull (" .. badCrew .. " off)")
	Check(badGyro == 0, "chassis: a gyro steadies the turret from tier 2, not before (" .. badGyro .. " off)")
	Check(badDrive == 0, "chassis: the turret ring and gun trunnion sit in the turret, within ACF's sizes (" .. badDrive .. " off)")
	Check(badGun == 0, "chassis: every class has its gun at an ACF calibre, behind the drawn muzzle, and a crate of rounds in the hull's length, each ACF's shortest to full length (" .. badGun .. " off)")
	Check(fullRounds >= tankRounds * 0.7, "chassis: most tanks' racks hold full-length rounds (" .. fullRounds .. " of " .. tankRounds .. ")")
	-- a bustle crate rises to under the roof's armour where the turret is tall, inside the walls and the roof
	local outside, lightTanks, lightLoaded = 0, 0, 0
	for _, class in ipairs({ "tank", "spg" }) do
		for seed = 1, 20 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				local shape = Style.Shape(design, tier)
				local parts = Layout.Parts(design, shape)
				local arms, rack = Chassis.Armament(parts, shape, class, tier), nil
				for _, part in ipairs(parts) do if part.name == "ammo" then rack = part end end
				if rack then
					local crate, round = arms.crate, arms.caliber / 25.4
					local half, top = crate.along * crate.length / 2, crate.pos.z + crate.high * round / 2
					for _, z in ipairs({ rack.min.z, rack.max.z }) do
						local section = Style.SectionAt(shape.tur, z)
						if section then
							local share = math.max(0, math.min(1, (top - section[4]) / (section[5] - section[4])))
							if top > section[5] - 2 or half > section[2] + (section[3] - section[2]) * share - 2 then outside = outside + 1 end
						end
					end
					if class == "tank" and tier == 0 then
						lightTanks = lightTanks + 1
						local hull = arms.hullCrate
						if crate.along * crate.across * crate.high + (hull and hull.across * hull.high or 0) >= 40 then lightLoaded = lightLoaded + 1 end
					end
				end
			end
		end
	end
	Check(outside == 0, "chassis: bustle crates stay inside the turret's walls and under its roof armour (" .. outside .. " out)")
	Check(lightLoaded >= lightTanks * 0.8, "chassis: tier-0 tanks carry 40 rounds or more in the bustle and the hull rack (" .. lightLoaded .. " of " .. lightTanks .. ")")
	-- a seated crewman reaches past his seat's box (a tall one leans back): his model stays out of the ammunition racks,
	-- which ACF would otherwise disable him for overlapping
	local crewInRack, seats = 0, 0
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 20 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				local shape = Style.Shape(design, tier)
				local parts = Layout.Parts(design, shape)
				local arms = Chassis.Armament(parts, shape, class, tier)
				local crate = arms and not arms.crate.onGun and not arms.crate.autoload and arms.crate
				local crateHalf = crate and crate.across * arms.caliber / 25.4 * Chassis.GUNS[class].case * 1.02 / 2
				for _, member in ipairs(Chassis.Crew(parts, shape)) do
					seats = seats + 1
					local p, s = member.pos, member.seated
					for _, rack in ipairs(parts) do
						-- the bustle crate's own span along the hull (it may stop short of its rack), a carousel's whole part
						local back, front = rack.min.z, rack.max.z
						if rack.name == "ammo" and crate then back, front = crate.pos.y - crateHalf, crate.pos.y + crateHalf end
						if (rack.name == "ammo" or rack.name == "carousel") and rack.min.x < p.x + 11 and rack.max.x > p.x - 11
							and rack.min.y < p.z + s.head and rack.max.y > p.z
							and math.min(front, p.y + s.front) - math.max(back, p.y - s.back) > 1 then
							crewInRack = crewInRack + 1
						end
					end
				end
			end
		end
	end
	Check(crewInRack == 0, "chassis: every seated crewman clear of the ammunition racks (" .. crewInRack .. " of " .. seats .. " in one)")
	-- a belt-fed gun's box is clear of the gun's body (over, beside or under it): ACF disables a crate that overlaps its gun
	local boxInGun = 0
	for _, class in ipairs({ "aa", "apc" }) do
		local gun = Chassis.GUNS[class]
		for seed = 1, 10 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				local shape = Style.Shape(design, tier)
				local arms = Chassis.Armament(Layout.Parts(design, shape), shape, class, tier)
				local crate, width = arms.crate, arms.caliber / 25.4 * gun.case * 1.02
				local scale = arms.caliber / gun.base
				local over = crate.pos.z - crate.high * width / 2 >= arms.pos.z + gun.top * scale
				local under = crate.pos.z + crate.high * width / 2 <= arms.pos.z - gun.below * scale
				local beside = math.abs(crate.pos.x - arms.pos.x) - crate.across * width / 2 >= gun.side * scale
				if not (over or under or beside) then boxInGun = boxInGun + 1 end
			end
		end
	end
	Check(boxInGun == 0, "chassis: a belt-fed gun's box is clear of the gun's body (" .. boxInGun .. " inside)")
	Check(overBudget == 0, "chassis: under 80 entities and at most 11 physical ones (" .. overBudget .. " over)")
end

-- Look and kit (VEHICLE_GEN.md G8, steps 4 and 5): plates and detail as prop2mesh OBJ text, one mesh per part and paint.
dofile(Root .. "lua/tw/sv_look.lua")
dofile(Root .. "lua/tw/sv_kit.lua")
do -- a tank's engine grows with its era, and its CVT is scaled to carry the engine's whole torque (ACF caps it at the rating)
	local underRated, lastTorque, shrinking = 0, 0, 0
	for tier = 0, 3 do
		local engine = TW.Chassis.Engine("tank", tier)
		local parts = { { name = "powerpack", min = { x = -30, y = 0, z = 0 }, max = { x = 30, y = 38, z = 62 } } }
		local scale = TW.Chassis.Drivetrain(parts, { z0 = -200, z1 = 200 }, engine).gearbox.scale
		if math.floor(700 * 0.95 ^ 2 * scale ^ 3 / 10) * 10 < engine.torque or scale > 3 then underRated = underRated + 1 end
		if engine.torque <= lastTorque and tier > 0 then shrinking = shrinking + 1 end
		lastTorque = engine.torque
	end
	Check(underRated == 0, "chassis: every tank's CVT is rated for its engine's peak torque (" .. underRated .. " under)")
	Check(shrinking == 0, "chassis: a tank's engine gains torque with each tier (" .. shrinking .. " not)")
end
do -- the gun's depression: the shallower of the breech under the roof and the hull under the barrel
	local Style, Layout, Chassis, depthless, blocked = TW.Style, TW.Layout, TW.Chassis, 0, 0
	for seed = 1, 12 do
		for _, tier in ipairs({ 0, 3 }) do
			local design = Layout.Fit(Style.Vehicle(seed, { class = "tank" }), 2)
			local shape = Style.Shape(design, tier)
			local plates = TW.Plates.Mesh(shape)
			local spec = Chassis.Spec(shape, design.wheels, tier, Layout.Parts(design, shape), "tank", plates)
			local dip = spec.trunnion.depression
			if dip > -3 or dip < -10 then depthless = depthless + 1 end
			if TW.Kit.Depression(shape, plates, spec.ring.arc) > dip then blocked = blocked + 1 end
		end
	end
	Check(depthless == 0, "chassis: every tank gun dips between 3 and 10 degrees (" .. depthless .. " outside)")
	Check(blocked == 0, "chassis: the hull never meets the barrel inside its depression on any bearing its ring reaches (" .. blocked .. " blocked)")
end
do
	local Style, Layout, Plates, Look, Kit = TW.Style, TW.Layout, TW.Plates, TW.Look, TW.Kit
	local inward, badFace, badOrder, badPart, noGun, belowGround, largest = 0, 0, 0, 0, 0, 0, 0
	local placed, vehicles, unknownPaint = 0, 0, 0
	-- An OBJ text read back: its vertices and its faces (vertex numbers).
	local function Read(obj)
		local vertices, faces = {}, {}
		for line in obj:gmatch("[^\n]+") do
			local x, y, z = line:match("^v (%S+) (%S+) (%S+)$")
			if x then vertices[#vertices + 1] = { x = tonumber(x), y = tonumber(y), z = tonumber(z) } end
			if line:sub(1, 2) == "f " then
				local ids = {}
				for id in line:sub(3):gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
				faces[#faces + 1] = ids
			end
		end
		return vertices, faces
	end
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 12 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				local shape = Style.Shape(design, tier)
				local plates = Plates.Mesh(shape)
				local kit, count = Kit.Bodies(design, shape, tier, plates)
				vehicles, placed = vehicles + 1, placed + count
				local hasGun = false
				for _, body in ipairs(kit) do
					if body.name == "gun" then hasGun = true end
					if body.part ~= "hull" and body.part ~= "turret" and body.part ~= "gun" then badPart = badPart + 1 end
					if not Look.PAINTS[body.paint] then unknownPaint = unknownPaint + 1 end
					for _, face in ipairs(body.faces) do
						for _, p in ipairs(face.corners) do
							if p.y < TW.Chassis.GROUND then belowGround = belowGround + 1 end
						end
					end
				end
				if not hasGun then noGun = noGun + 1 end
				local parts = Look.Parts(plates, kit)
				if parts[1].part ~= "hull" or parts[#parts].part ~= "gun" then badOrder = badOrder + 1 end
				for _, part in ipairs(parts) do
					for _, mesh in ipairs(part.meshes) do
						largest = math.max(largest, #mesh.obj)
						local vertices, faces = Read(mesh.obj)
						if #faces ~= #mesh.normals then badFace = badFace + 1 end
						for k, ids in ipairs(faces) do
							local outward = mesh.normals[k] or { x = 0, y = 0, z = 0 }
							if #ids < 3 or #ids > 256 then badFace = badFace + 1 end
							-- every triangle of prop2mesh's fan faces outward (or is a sliver: corners in line)
							for i = 2, #ids - 1 do
								local a, b, c = vertices[ids[1]], vertices[ids[i]], vertices[ids[i + 1]]
								if not (a and b and c) then badFace = badFace + 1 break end
								local drawn = Look.DrawnNormal(a, b, c)
								if drawn.x * outward.x + drawn.y * outward.y + drawn.z * outward.z < -1e-6 then inward = inward + 1 end
							end
						end
					end
				end
			end
		end
	end
	Check(inward == 0, "look: every triangle prop2mesh draws faces outward (" .. inward .. " inward)")
	Check(badFace == 0, "look: one OBJ face per face, on real vertices, at most 256 corners (" .. badFace .. " bad)")
	Check(badOrder == 0, "look: the hull's mesh comes first, the gun's last")
	Check(largest < 60000, "look: a mesh's OBJ text stays small (largest " .. largest .. " bytes)")
	Check(noGun == 0, "kit: every vehicle has its gun (" .. noGun .. " without)")
	Check(badPart == 0 and unknownPaint == 0, "kit: every detail is on the hull, turret or gun, in a known paint")
	Check(belowGround == 0, "kit: no detail reaches below the ground (" .. belowGround .. " corners)")
	Check(placed / vehicles >= 8, string.format("kit: fittings find their places (%.1f a vehicle)", placed / vehicles))
	print(string.format("kit: %.1f fittings a vehicle over %d vehicles, largest mesh %d bytes", placed / vehicles, vehicles, largest))
end

-- Livery (FACTIONS.md F7): every plate takes a palette paint; the finish follows the research tier.
do
	local Style, Layout, Plates, Look = TW.Style, TW.Layout, TW.Plates, TW.Look
	local unpainted, notPrimer, patterned, lowAbove, moved = 0, 0, 0, 0, 0
	local function Same(a, b) return a.r == b.r and a.g == b.g and a.b == b.b end
	local primer, bare = Look.Paints("woodland", 0).paint.colour, Look.Paints("woodland", 0).low.colour
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 8 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			local first = {}
			for tier = 0, 3 do
				local shape = Style.Shape(design, tier)
				local plates = Look.PaintPlates(Plates.Mesh(shape), shape, tier, seed)
				for name in pairs(Look.LIVERIES) do
					local paints = Look.Paints(name, tier)
					local base = paints.paint.colour
					for _, group in ipairs({ "camo2", "camo3", "roof", "era" }) do
						if not Same(paints[group].colour, base) then patterned = patterned + 1 end
					end
					if paints.low.colour.r < 0.8 * base.r and tier > 0 then patterned = patterned + 1 end -- the lower hull is only weathered
					for _, body in ipairs(plates) do
						for _, face in ipairs(body.faces) do
							local paint = paints[face.paint]
							if not paint then unpainted = unpainted + 1 else
								if tier == 0 and not (Same(paint.colour, primer) or Same(paint.colour, bare)) then notPrimer = notPrimer + 1 end
							end
							if face.paint == "low" then
								local top = -math.huge
								for _, p in ipairs(face.corners) do top = math.max(top, p.y) end
								if top > shape.Hy then lowAbove = lowAbove + 1 end
							end
						end
					end
				end
				-- a plate keeps its paint name from tier 2 to tier 3 where the plate is the same
				for _, body in ipairs(plates) do
					for i, face in ipairs(body.faces) do
						local key = body.name .. i
						if tier == 2 then first[key] = { face.paint, face.corners[1] } end
						local was = tier == 3 and first[key]
						if was and was[2].x == face.corners[1].x and was[2].y == face.corners[1].y and was[2].z == face.corners[1].z
							and was[1] ~= face.paint then moved = moved + 1 end
					end
				end
			end
		end
	end
	Check(unpainted == 0, "livery: every plate takes a paint of the livery (" .. unpainted .. " not)")
	Check(notPrimer == 0, "livery: tier 0 is primer and bare steel only (" .. notPrimer .. " other)")
	Check(patterned == 0, "livery: one flat colour per vehicle at every tier, no camouflage (" .. patterned .. " groups differ)")
	Check(lowAbove == 0, "livery: the dark lower paint stays below the hull roof (" .. lowAbove .. " above)")
	local face = { corners = { { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 }, { x = 0, y = 1, z = 0 } }, normal = { x = 0, y = 0, z = 1 } }
	local faces = {}
	for _, group in ipairs({ "paint", "camo2", "camo3", "roof", "era", "low" }) do
		faces[#faces + 1] = { corners = face.corners, normal = face.normal, paint = group }
	end
	local merged = Look.Parts({ { name = "hull", part = "hull", faces = faces } })
	Check(#merged[1].meshes == 2, "livery: plate groups of the hull colour share one mesh (" .. #merged[1].meshes .. " meshes)")
	Check(moved == 0, "livery: a plate keeps its camo colour from tier to tier (" .. moved .. " changed)")
end

-- Markings (FACTIONS.md F8): anchors found on the plates, sent as one short string per look entity.
dofile(Root .. "lua/tw/sh_marks.lua")
do -- a marking never pops: full while it is a few pixels tall, fading, gone only once under a pixel
	local fade = TW.Marks.Fade
	Check(fade ~= nil and math.abs(fade(12, 2999, 720) - fade(12, 3001, 720)) < 0.01, "marks: no step at the old 3000 u cutoff")
	Check(fade ~= nil and fade(12, 100, 720) == 1 and fade(12, 100000, 720) == 0 and fade(12, 3000, 4000) == 1, "marks: near and zoomed are full, sub-pixel is gone")
end
do
	local Style, Layout, Plates, Marks = TW.Style, TW.Layout, TW.Plates, TW.Marks
	local designs, noSides, noGlacis, noRear, badTier0, noInsignia, badRoundTrip, tooLong = 0, 0, 0, 0, 0, 0, 0, 0
	local NW2_MAX = 511
	for _, class in ipairs(Style.CLASS_ORDER) do
		for seed = 1, 8 do
			local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
			for tier = 0, 3 do
				designs = designs + 1
				local shape = Style.Shape(design, tier)
				local marks = Marks.Find(shape, tier, Plates.Mesh(shape), "steppe", seed)
				local sides, glacis, rear, insignia, chalk, byPart = {}, 0, 0, 0, 0, {}
				for _, mark in ipairs(marks) do
					local n = mark.normal -- dupe frame: x right, y forward, z up
					if mark.part == "turret" and mark.kind ~= "insignia" then sides[n.x > 0 and 1 or -1] = true end
					if mark.part == "hull" and mark.kind == "number" and n.y > 0.1 then glacis = glacis + 1 end
					if mark.part == "hull" and n.y < -0.5 then rear = rear + 1 end
					if mark.kind == "insignia" then insignia = insignia + 1 end
					if mark.kind == "chalk" then chalk = chalk + 1 end
					byPart[mark.part] = byPart[mark.part] or { livery = marks.livery }
					byPart[mark.part][#byPart[mark.part] + 1] = mark
				end
				if not (sides[1] and sides[-1]) then noSides = noSides + 1 end
				if tier >= 1 and glacis == 0 then noGlacis = noGlacis + 1 end
				if tier >= 1 and rear == 0 then noRear = noRear + 1 end
				if tier == 0 and (insignia > 0 or chalk == 0) then badTier0 = badTier0 + 1 end
				if tier >= 2 and insignia < 2 then noInsignia = noInsignia + 1 end
				for _, own in pairs(byPart) do
					local text = Marks.Encode(own, { x = 0, y = 0, z = 0 })
					local back = Marks.Parse(text)
					if #text > NW2_MAX then tooLong = tooLong + 1 end
					if not back or #back.list ~= #own or back.list[1].kind ~= Marks.KINDS[own[1].kind] then badRoundTrip = badRoundTrip + 1 end
				end
			end
		end
	end
	Check(noSides == 0, "marks: a hull number on both turret sides (" .. noSides .. " of " .. designs .. " without)")
	Check(noGlacis == 0, "marks: a number on the glacis from tier 1 (" .. noGlacis .. " without)")
	Check(noRear == 0, "marks: a number on the rear plate from tier 1 (" .. noRear .. " without)")
	Check(badTier0 == 0, "marks: tier 0 is a chalked number and no insignia (" .. badTier0 .. " off)")
	Check(noInsignia == 0, "marks: the insignia on both sides from tier 2 (" .. noInsignia .. " without)")
	Check(badRoundTrip == 0, "marks: the networked string reads back the same markings (" .. badRoundTrip .. " off)")
	Check(tooLong == 0, "marks: each look entity's string fits a networked string (" .. tooLong .. " too long)")
end

end -- vehicles
dofile(Root .. "dev/tests/foundry_test.lua")(Check, Root)
dofile(Root .. "dev/tests/toolkit_test.lua")(Check, Root)
dofile(Root .. "dev/tests/form_test.lua")(Check, Root)
dofile(Root .. "dev/tests/realism_test.lua")(Check, Root)
dofile(Root .. "dev/tests/stage_level_test.lua")(Check, Root)
dofile(Root .. "dev/tests/stage_body_test.lua")(Check, Root)
dofile(Root .. "dev/tests/tales_test.lua")(Check, Root)
dofile(Root .. "dev/tests/stage_watch_test.lua")(Check, Root)
dofile(Root .. "dev/tests/flow_test.lua")(Check, Root)
dofile(Root .. "dev/tests/cascade_test.lua")(Check, Root)
dofile(Root .. "dev/tests/predict_test.lua")(Check, Root)
dofile(Root .. "dev/tests/concept_test.lua")(Check, Root)
dofile(Root .. "dev/tests/concept_vehicle_test.lua")(Check, Root)
dofile(Root .. "dev/tests/rounds_test.lua")(Check, Root)
dofile(Root .. "dev/tests/fit_test.lua")(Check, Root)
dofile(Root .. "dev/tests/designer_test.lua")(Check, Root)
dofile(Root .. "dev/tests/chassis_pin_test.lua")(Check, Root)
dofile(Root .. "dev/tests/foundry_v2_test.lua")(Check, Root)
dofile(Root .. "dev/tests/foundry_switch_test.lua")(Check, Root)
dofile(Root .. "dev/tests/overlap_test.lua")(Check, Root)
dofile(Root .. "dev/tests/shell_fit_test.lua")(Check, Root)
dofile(Root .. "dev/tests/track_clip_test.lua")(Check, Root)
dofile(Root .. "dev/tests/pack_test.lua")(Check, Root)
dofile(Root .. "dev/tests/foreign_kin_test.lua")(Check, Root)
dofile(Root .. "dev/tests/faction_no_vehicles_test.lua")(Check, Root)
dofile(Root .. "dev/tests/live_reload_test.lua")(Check, Root)

dofile(Root .. "dev/tests/nemesis_test.lua")(Check, Root)
dofile(Root .. "dev/tests/atlas_test.lua")(Check, Root)
dofile(Root .. "dev/tests/memory_test.lua")(Check, Root)
dofile(Root .. "dev/tests/memory_marks_test.lua")(Check, Root)

Check(JobErrors == 0, "no TW job, task or tick error was reported (" .. JobErrors .. ")")
dofile(Root .. "dev/tests/he_rounds_test.lua")(Check, Root)
dofile(Root .. "dev/tests/ammo_stowage_test.lua")(Check, Root)
dofile(Root .. "dev/tests/alarm_test.lua")(Check, Root)
dofile(Root .. "dev/tests/reload_angle_test.lua")(Check, Root)
dofile(Root .. "dev/tests/gene_order_test.lua")(Check, Root)
dofile(Root .. "dev/tests/rival_test.lua")(Check, Root)
dofile(Root .. "dev/tests/bare_test.lua")(Check, Root)
dofile(Root .. "dev/tests/stock_test.lua")(Check, Root)
dofile(Root .. "dev/tests/guide_test.lua")(Check, Root)
dofile(Root .. "dev/tests/contain_test.lua")(Check, Root)
dofile(Root .. "dev/tests/reason_test.lua")(Check, Root)
dofile(Root .. "dev/tests/arrive_test.lua")(Check, Root)
dofile(Root .. "dev/tests/place_test.lua")(Check, Root)
dofile(Root .. "dev/tests/abstract_test.lua")(Check, Root)
dofile(Root .. "dev/tests/heaven_write_test.lua")(Check, Root)
dofile(Root .. "dev/tests/choose_test.lua")(Check, Root)
dofile(Root .. "dev/tests/share_test.lua")(Check, Root)
dofile(Root .. "dev/tests/belief_test.lua")(Check, Root)
dofile(Root .. "dev/tests/mind_test.lua")(Check, Root)
dofile(Root .. "dev/tests/place_reader_test.lua")(Check, Root)
dofile(Root .. "dev/tests/matter_test.lua")(Check, Root)
print(string.format("%d passed, %d failed", Passed, Failures))
os.exit(Failures == 0 and 0 or 1)
