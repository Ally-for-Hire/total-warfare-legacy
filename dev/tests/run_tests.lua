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
file = { Exists = function() return false end, Read = function() end }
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
do -- the game loads sh_common.lua before every other file, whatever table a test has put in TW's place
	local Load = dofile
	dofile = function(path, ...)
		if TW and not TW.Every and type(path) == "string" and path:find("lua/tw/", 1, true) then Load(Root .. "lua/tw/sh_common.lua") end
		return Load(path, ...)
	end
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
	SavedPB.L, SavedPB.LSlug, SavedPB.LT = TW.L, TW.LSlug, TW.LT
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
	-- ACF's pack.json read as a Lua table: enough JSON for those files.
	util.JSONToTable = function(s) return assert(loadstring("return " .. s:gsub("%[", "{"):gsub("%]", "}"):gsub('"([%w_]+)"%s*:', '["%1"]='):gsub("null", "nil")))() end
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
		for _ = 1, 200 do if got then break end Tick() end -- a search pauses by the clock: on a busy machine it takes more ticks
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

	-- The reserve stands behind the ground nearest home, goes where the war is loud, does not dither, and comes back.
	do
		local Held, Near, Far, Loud = Gen.New(), Pt(3000, 1000), Pt(3600, -1000), {}
		local function Stand(K)
			local W = World(K * 4, { Zn(1, 4000, 0, 1), Zn(2, 12000, 0, -1, 300) }, Army(8, 150, "MBT", 3100, 0))
			W.Frontier, W.Call = { Near, Far }, function(P) return Loud[P] or 0 end
			Held:Think(W)
			return Held.ResAt
		end
		Check(Stand(1) == Near, "general: with nothing heard the reserve covers the ground nearest home")
		Loud[Far] = 1
		Check(Stand(2) == Far, "general: it goes to the ground where the war is loud")
		Loud[Near] = 1.1
		Check(Stand(3) == Far, "general: a little more noise elsewhere does not turn it round")
		Loud = {}
		Check(Stand(4) == Near, "general: when it is quiet it goes back")
	end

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
		Check(NC.CmdSpec.war_end.Tier == "destructive" and NC.CmdSpec.preset.Tier == "destructive"
			and NC.CmdSpec.base_goto.Tier == nil, "net: ending the war and starting a preset are destructive-tier commands")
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
	Check(NC.BattleSeparation == nil and not io.open(Root .. "lua/tw/sv_war_place.lua", "rb"):read("*a"):match("^(.-)War%.Place = Place"):find("TW.Battle", 1, true), "battle: armies start as far apart as in any war")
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
		-- The AdvDupe2 paste path (V.PasteAD2) is a dev tool: the shipped mod has no fallback to it, and the guide must not promise one.
		Check(not Src("GUIDE.md"):find("falls back to AdvDupe2", 1, true) and Src("GUIDE.md"):find("tw_enlist", 1, true) ~= nil
			and not Src("lua/tw/sv_vehicles.lua"):find("function V.PasteAD2", 1, true), "docs: the guide promises no AdvDupe2 fallback (the shipped mod has none)")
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
		local h = io.open(Root .. "GUIDE.md", "rb") local readme = h:read("*a") h:close()
		Check(n == 0 and not readme:find("attributed to the base's placer", 1, true), "bases: no unused record of the placing player (" .. n .. ")")
	end
	do -- review P1-10: cl_hud.lua is the HUD only; a soldier's client-side corpse cleanup lives with the soldier entity
		local function Src(p) local h = io.open(Root .. p, "rb") local s = h:read("*a") h:close() return s end
		local hud, sol = Src("lua/tw/cl_hud.lua"), Src("lua/entities/tw_soldier.lua")
		local shoot, melee = sol:match("\nfunction ENT:Shoot(.-)\nend"), sol:match("\nfunction ENT:Melee(.-)\nend")
		Check(shoot:find("TW_ShieldUntil = nil", 1, true) and melee:find("TW_ShieldUntil = nil", 1, true), "a soldier who attacks has no spawn protection")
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
		local h = io.open(Root .. "lua/tw/sv_problems.lua", "rb") local s = h:read("*a") h:close()
		Check(not s:find("nav_generate", 1, true), "problems: TW runs no engine command of its own accord (the unreachable navmesh fix is gone)")
		h = io.open(Root .. "lua/tw/sv_net.lua", "rb") s = h:read("*a") h:close()
		Check(s:find("TW.Allowed(ply, NC.CvarTier(name))", 1, true) ~= nil, "net: the settings command checks each setting's tier")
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

end

-- ACF endless-loop guard (dev/docs/HANG.md)
dofile(Root .. "dev/tests/patches_test.lua")(Check, Root)
dofile(Root .. "dev/tests/base_removed_test.lua")(Check, Root)
dofile(Root .. "dev/tests/cv_registry_test.lua")(Check, Root)
dofile(Root .. "dev/tests/menu_spec_test.lua")(Check, Root)
dofile(Root .. "dev/tests/broad_test.lua")(Check, Root)
dofile(Root .. "dev/tests/factions_test.lua")(Check, Root)
dofile(Root .. "dev/tests/draw_test.lua")(Check, Root)
dofile(Root .. "dev/tests/arrive_test.lua")(Check, Root)
dofile(Root .. "dev/tests/story_test.lua")(Check, Root)
dofile(Root .. "dev/tests/stuck_test.lua")(Check, Root)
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

-- Ordinary damage on ACF vehicles (sv_acf_blows.lua): a hit is spent on the plates in its way, what is left goes on ----------
do
	local OldACF, OldVM, OldTrace, OldMatter, OldOwner, OldHostile = ACF, {}, util.TraceLine, TW.Matter, TW.TWOwner, TW.BasesHostile
	TW.TWOwner = function(e) return e and e.TW_Squad and e.TW_Squad.Base end
	TW.BasesHostile = function(a, b) return a ~= b end
	for _, k in ipairs({ "IsZero", "Normalize", "__unm" }) do OldVM[k] = VMeta[k] end
	VMeta.__unm = function(v) return Vector(-v.x, -v.y, -v.z) end
	VMeta.Normalize = function(v) local l = v:Length() v.x, v.y, v.z = v.x / l, v.y / l, v.z / l end
	VMeta.IsZero = function(v) return v.x == 0 and v.y == 0 and v.z == 0 end
	DMG_BULLET, DMG_BUCKSHOT, DMG_SLASH, DMG_CLUB, DMG_BLAST, DMG_AIRBOAT, DMG_SNIPER, DMG_ENERGYBEAM, DMG_DISSOLVE = 2, 536870912, 4, 128, 64, 33554432, 1073741824, 1024, 67108864
	game.GetWorld = function() return NULL end
	local Con, Hurt, Unit = { ACF_IsACFContraption = function() return true end }, {}, { Footprint = 200, HalfW = 60 }
	local function Part(x, mm)
		return { X = x, MM = mm, TW_Unit = Unit, IsPlayer = function() return false end, IsNPC = function() return false end, IsNextBot = function() return false end,
			CFW_GetContraption = function() return Con end, WorldSpaceCenter = function() return Vector(x, 0, 0) end, GetPos = function() return Vector(x, 0, 0) end }
	end
	local Plate, Crew = Part(50, 10), Part(0, 0)
	-- the plate covers the front (x 50) alone; a wall stands further out and must not end the line
	util.TraceLine = function(t)
		local o, best = t.output, nil
		o.Hit, o.Entity = false, nil
		for _, e in ipairs({ Plate, Crew }) do
			local on = Plate.All or t.start.y == 0 and t.endpos.y == 0 and (t.start.x - e.X) * (t.endpos.x - e.X) <= 0 or e == Crew
			if on and t.filter(e) and (not best or math.abs(e.X - t.start.x) < math.abs(best.X - t.start.x)) then best = e end
		end
		if best then o.Hit, o.Entity, o.HitPos = true, best, Vector(best.X, 0, 0) end
		if not t.ignoreworld then o.Hit, o.Entity = true, NULL end
		return o
	end
	ACF = { APKill = function() end, Damage = {
		getBulletDamage = function(b, tr) return { GetThickness = function() return tr.Entity.MM end, Pen = b:GetPenetration(), Area = b.ProjArea }, { SetType = function() end } end,
		dealDamage = function(e, r) Hurt[#Hurt + 1] = { e, r.Pen, r.Area } return {} end } }
	TW.Matter = { Source = { LineArmour = function(e) return e.MM end } }
	dofile(Root .. "lua/tw/sv_acf_blows.lua")
	local function Hit(ent, amount, kind, by)
		Hurt = {}
		Hooks.EntityTakeDamage.TW_ACFBlows(ent, { GetDamage = function() return amount end, IsDamageType = function(_, k) return bit.band(k, kind) ~= 0 end,
			GetAttacker = function() return by end, GetInflictor = function() return by end, GetDamagePosition = function() return Vector(50, 0, 0) end, GetDamageForce = function() return Vector(-1, 0, 0) end })
		return #Hurt
	end
	Check(Hit(Plate, 8, DMG_BULLET) == 1, "blows: a weak bullet stops in the plate")
	Check(Hit(Plate, 25, DMG_BULLET) == 2 and Hurt[2][1] == Crew and Hurt[2][2] == 15, "blows: a strong one goes on to the crew with what is left")
	Check(Hit(Plate, 25, DMG_BLAST) == 1, "blows: a blast is counted once a part, the engine hits the others itself")
	Check(Hit(Plate, 56, DMG_BUCKSHOT) == 1 and Hurt[1][2] == 8, "blows: a shotgun goes through as its pellets do, not as their sum")
	Check(Hit(Plate, 25, 1) == 0 and Hit(Plate, 25, 32) == 0, "blows: a crush or a fall is no shot")
	ACF.AllowSourceDamage = true
	Check(Hit(Plate, 25, DMG_BULLET) == 0, "blows: an ACF that does it itself is left to it")
	ACF.AllowSourceDamage = nil
	local Given = 0
	ACF.Damage.applySourceDamage = function(e, d) Given = Given + (e == Plate and d:GetDamage() or 0) Hooks.EntityTakeDamage.TW_ACFBlows(e, d) end
	Check(Hit(Plate, 25, DMG_BULLET) == 0 and Given == 25, "blows: an ACF that can carry a hit is given the war's, once, with its setting off")
	Check(Hit(Plate, 25, DMG_BULLET, { TW_Squad = { Base = "red" }, WorldSpaceCenter = Vector }) == 0 and Given == 50, "blows: a soldier's hit goes the same way")
	ACF.AllowSourceDamage = true
	Check(Hit(Plate, 25, DMG_BULLET) == 0 and Given == 50, "blows: with ACF's setting on nothing is handed over twice")
	ACF.AllowSourceDamage, ACF.Damage.applySourceDamage = nil, nil
	Plate.TW_Unit = nil
	Check(Hit(Plate, 25, DMG_BULLET, { WorldSpaceCenter = Vector }) == 0 and Hit(Plate, 25, DMG_BULLET, { TW_Squad = { Base = "red" }, WorldSpaceCenter = Vector }) == 2, "blows: a build outside the war is hurt by war soldiers alone")
	Plate.TW_Unit, Unit.Base = Unit, "red"
	Check(Hit(Plate, 25, DMG_BULLET, { TW_Squad = { Base = "red" }, WorldSpaceCenter = Vector }) == 0 and Hit(Plate, 25, DMG_BULLET, { TW_Squad = { Base = "blue" }, WorldSpaceCenter = Vector }) == 2, "blows: a stray round of its own side does nothing")
	Unit.Baseplate = Crew
	Crew.GetForward, Crew.GetRight = function() return Vector(1, 0, 0) end, function() return Vector(0, 1, 0) end
	Unit.CombatParts = { Crews = { Crew } }
	Crew.IsAlive = true
	local Soft = TW.Blows.Soft(Unit, 1)
	Check(Soft and Soft.Need == 0 and Soft.Side ~= 1, "blows: the soft side is the one no plate covers")
	Check(TW.Blows.Bites(Unit, 12, 1), "blows: an open vehicle is prey")
	local Layers = TW.Blows.LAYERS
	Plate.X, Plate.All, TW.Blows.LAYERS, Unit.TW_Soft = 0, true, 1, nil -- a plate on every side, and no more parts looked at than it
	Check(TW.Blows.Soft(Unit, 1) == nil, "blows: a line that never got to the crew says nothing of its armour")
	Plate.X, Plate.All, TW.Blows.LAYERS = 50, nil, Layers
	Unit.TW_Soft = { Until = 99, Need = 40, Side = 2, Crew = Crew }
	Check(not TW.Blows.Bites(Unit, 38, 1) and TW.Blows.Bites(Unit, 48, 1), "blows: a hull is prey only for a creature that gets through it")
	Crew.IsAlive, Unit.TW_Soft = false, nil
	Check(not TW.Blows.Bites(Unit, 48, 1), "blows: nobody living inside, no prey")
	Check(TW.Blows.Spot(Unit):Distance(Crew:GetPos()) == 0, "blows: with no soft side known it goes for the middle")
	Hooks.EntityTakeDamage.TW_ACFBlows = nil
	ACF, util.TraceLine, TW.Matter, TW.TWOwner, TW.BasesHostile = OldACF, OldTrace, OldMatter, OldOwner, OldHostile
	VMeta.IsZero, VMeta.Normalize, VMeta.__unm = OldVM.IsZero, OldVM.Normalize, OldVM.__unm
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

dofile(Root .. "dev/tests/faction_no_vehicles_test.lua")(Check, Root)


Check(JobErrors == 0, "no TW job, task or tick error was reported (" .. JobErrors .. ")")
dofile(Root .. "dev/tests/common_test.lua")(Check, Root)
print(string.format("%d passed, %d failed", Passed, Failures))
os.exit(Failures == 0 and 0 or 1)
