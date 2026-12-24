-- One worker of dev/tools/evenwar.py: luajit evenwar.lua <addon root/> <quick|long|endless> <wars> <seed> <guns> [field]
-- Plays wars between two thrown-in sides and prints a line for each. Real code: placing, draw, arrivals, squads, merging,
-- veterans, sieges, infection, what a side may field and buys, missile teams, and every gun's and creature's numbers.
-- Ground: bench/fields.txt, real maps the mod has walked (bench/fields.py), and "open", flat and bare. A man fights what
-- he can see: ground that rises or that nobody can walk on hides the rest. He walks the map's own ways to it.
-- Vehicles: ACF's public dupes at their real price and with their real guns (ARMS). <guns> is how much of the time one in
-- sight of an enemy hits with them: 1 is what the guns do on paper, 0 is no vehicle mod installed. no record
-- says how many men a vehicle really kills, so judge the sides by more than one value (evenwar.py).
-- Simple here: a man shot at aims worse (HEAT), a frag does what its charge does without a vehicle mod, a vehicle drives at
-- the nearest enemy base, slower while it shoots, and shells it, riflemen satchel one that stands near and the base, a blow gets through a hull by its kind (STEEL). Not here: men in cover or in vehicles, morale, the general's plans, players.
local Root, MODE, WARS, SEED, GUNS_ON, ONLY = arg[1], arg[2], tonumber(arg[3]), tonumber(arg[4]), tonumber(arg[5]) or 0, arg[6]
local src = io.open(Root .. "dev/tests/run_tests.lua"):read("*a")
local cutAt = src:find("\ndofile%(")
arg = { [0] = Root .. "dev/tests/run_tests.lua" }
assert(loadstring(src:sub(1, cutAt) .. "\nfunction SetNow(v) Now = v end", "prelude"))()
math.randomseed(SEED)
local real = print
ErrorNoHaltWithStack = function(e) real("ERR", e) os.exit(1) end ErrorNoHalt = ErrorNoHaltWithStack
math.Rand = function(a, b) return a + math.random() * (b - a) end
math.Clamp = function(v, a, b) return math.min(math.max(v, a), b) end
local simple = {}
timer.Simple = function(s, fn) simple[#simple + 1] = { CurTime() + s, fn } end
table.Copy = function(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end
SERVER, CLIENT = true, false
AddCSLuaFile = function() end
FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY, FCVAR_USERINFO = 1, 2, 4, 8
isstring = function(v) return type(v) == "string" end isnumber = function(v) return type(v) == "number" end istable = function(v) return type(v) == "table" end
isfunction = function(v) return type(v) == "function" end isbool = function(v) return type(v) == "boolean" end isentity = isentity or function() return false end
CreateConVar = function(name, def) local v = def return { GetFloat = function() return tonumber(v) or 0 end, GetInt = function() return math.floor(tonumber(v) or 0) end, GetBool = function() return (tonumber(v) or 0) ~= 0 end, GetString = function() return tostring(v) end } end
GetConVar = function() return nil end cvars = { AddChangeCallback = function() end }
TW = { }
player = { GetHumans = function() return {} end, GetAll = function() return {} end }
local function L(f) SERVER = f ~= "sh_config.lua" local ok, e = xpcall(function() dofile(Root .. "lua/tw/" .. f) end, debug.traceback) if not ok then real("LOAD " .. f, e) os.exit(1) end end
util.AddNetworkString = function() end net = setmetatable({}, { __index = function() return function() end end }) resource = net
for _, f in ipairs({ "sh_common.lua", "sh_config.lua", "sh_doctrine.lua", "sh_factions.lua", "sv_tick.lua", "sv_netcheck.lua", "sv_governor.lua", "sv_adapt.lua", "sv_quota.lua", "sh_arch.lua", "sv_infantry.lua", "sv_arrive.lua", "sh_presets.lua", "sv_presets.lua", "sv_infantry_aim.lua", "sv_packs.lua" }) do L(f) end
MASK_SOLID_BRUSHONLY, MASK_SOLID, MASK_NPCSOLID, CONTENTS_WATER, COLLISION_GROUP_DEBRIS = 1, 2, 3, 32, 1
bit = bit or require("bit")
Color = Color or function(r, g, b) return { r = r, g = g, b = b } end
local ang = { Forward = function() return Vector(1, 0, 0) end, Right = function() return Vector(0, 1, 0) end, RotateAroundAxis = function() end, y = 0 }
Angle = function() return ang end
local vm = getmetatable(Vector()) vm.Angle = function() return ang end
EffectData = function() return { SetOrigin = function() end, SetScale = function() end } end
util.Effect, util.ScreenShake = function() end, function() end
util.TraceLine = function(t) local down = t.endpos.z < t.start.z return { Hit = down, HitSky = false, StartSolid = false, HitPos = Vector(t.start.x, t.start.y, down and 0 or t.endpos.z), HitNormal = Vector(0, 0, 1) } end
util.TraceHull = function(t) if t.endpos.z < t.start.z then return { Hit = true, HitPos = Vector(t.start.x, t.start.y, 0) } end return { Hit = false } end
util.PointContents = function() return 0 end
SafeRemoveEntityDelayed = function(e) if e and e.TW_Hole then e.Valid = false end end
SafeRemoveEntity = function(e) e.Valid = false end
undo = setmetatable({}, { __index = function() return function() end end })
scripted_ents = { Get = function() return {} end }
local MAP = 7000
local bases, holes = {}, 0
-- what an entity here does not have: a setter or a question of the engine does nothing, any other name is nil
local function Nothing() end
local Named = {}
local Meta = { __index = function(_, k)
	local is = Named[k]
	if is == nil then
		is = type(k) == "string" and (k:match("^Set") or k:match("^Emit") or k:match("^Is") or k == "Spawn" or k == "Activate" or k == "Fire" or k == "DeleteOnRemove" or k == "CallOnRemove" or k == "TakeFaction0") and Nothing or false
		Named[k] = is
	end
	return is or nil
end }
local function Ent(class)
	local e = setmetatable({ Valid = true, class = class, pos = Vector() }, Meta)
	function e:SetPos(p) self.pos = Vector(p.x, p.y, p.z) end
	function e:GetPos() return Vector(self.pos.x, self.pos.y, self.pos.z) end
	function e:GetClass() return class end
	ENTS = (ENTS or 0) + 1 local index = ENTS
	function e:EntIndex() return index end
	function e:GetInternalVariable() return true end
	function e:GetForward() return Vector(1, 0, 0) end
	function e:GetPhysicsObject() return nil end
	function e:Remove() if self.TW_IsBase and self.Valid then hook.Run("TW_BaseRemoved", self) end self.Valid = false end
	if class == "tw_base" then
		e.TW_IsBase, e.TWState, e.points, e.income, e.excl, e.active, e.name = true, { Stats = {} }, 60, 1, 600, true, "?"
		function e:GetPoints() return self.points end function e:SetPoints(v) self.points = v end
		function e:GetExclusion() return self.excl end function e:SetExclusion(v) self.excl = v end
		function e:GetWarMade() return true end function e:GetFactionName() return self.name end
		function e:GetBaseActive() return self.active end function e:SetBaseActive(v) self.active = v end
		function e:TakeFaction(_, id) self.name = TW.FactionData.Get(id).Name end
		function e:ApplyConfig(c) self.name = c.Name or self.name self.income = c.Income or self.income self.points = c.Points or self.points end
		function e:GetUnitCount() return #TW.Units.ForBase(self) end
		function e:GetMaxUnits() return 6 end
		function e:GetIncomeMult() return self.income end
		function e:GetAngles() return { y = 0 } end
		bases[#bases + 1] = e
	end
	return e
end
ents = { Create = Ent, FindInSphere = function() return {} end }
TW.ActiveBases = function() local o = {} for _, b in ipairs(bases) do if b.Valid ~= false and not b.gone then o[#o + 1] = b end end return o end
TW.UnregisterBase = function(b) b.gone = true end
TW.BasesHostile = function(a, b) return a ~= b end
TW.TWOwner = function(e) return e and (e.TW_Unit and e.TW_Unit.Base or e.TW_Squad and e.TW_Squad.Base) end
TW.PlayerBase, TW.CanEdit = function() end, function() return true end
local Units, World = {}, nil -- the vehicles alive, and the ground of this war
TW.Units = { All = function() return Units end, Struck = function() return false end, ForBase = function(base)
	local o = {}
	for _, u in ipairs(Units) do if u.Base == base then o[#o + 1] = u end end
	return o
end }
TW.Providers = { Available = function() return true end, Merge = function() return {} end, Roster = function() return nil end }
TW.Nav = { Ready = true, Stale = function() return false end, Build = function() end, Comp = setmetatable({}, { __index = function() return 1 end }), Pos = {}, Outdoors = function(p) return (math.floor(p.x / 900) + math.floor(p.y / 900)) % 3 ~= 0 end }
TW.Nav.Nearest = function(p) TW.Nav.Pos[1] = World.Snap(p) return 1 end
TW.SoldierWatched = function() return false end
TW.Sectors = { Total = 1, Share = function(b) local n, all = 0, 0 for _, s in ipairs(TW.Infantry.Squads) do all = all + 1 if s.Base == b then n = n + 1 end end return all > 0 and n / all * 0.6 or 0 end }
L("sv_war_place.lua") L("sv_siege.lua") L("sv_draw.lua") L("sv_infection.lua") L("sv_infantry_ride.lua") TW.Units.Veterancy = assert(loadstring("return function" .. io.open(Root .. "lua/tw/sv_unit.lua"):read("*a"):match("function Units%.Veterancy([^\n]+)")))()
TW.WarNavCandidates = function() return World.Spots end
TW.War.Facts, TW.War.Blocked, TW.War.Tag = function() return {} end, function() end, function() end
TW.War.Say = function() end
TW.FactionData.Ready = function() return true end
local Inf = TW.Infantry
Inf.UseBots = function() return true end
Inf.ArmorKnown = function(base) for _, u in ipairs(Units) do if u.Base ~= base and u.Seen then return true end end return false end
Inf.RelateAll = function() end
TW.JobRunning = function() return false end
-- a soldier is an Ent with a base and the numbers of the real one
local soldierSrc = io.open(Root .. "lua/entities/tw_soldier.lua"):read("*a")
local GUNS = assert(loadstring("return " .. soldierSrc:match("local WEAPONS = (%b{})")))()
local PROF = assert(loadstring("return " .. soldierSrc:match("local PROF_SPREAD = (%b{})")))()
do local c = io.open(Root .. "lua/tw/sv_infantry_cover.lua"):read("*a") for _, l in ipairs({ "Inf%.NADE_FLIGHT, [^\n]+", "Inf%.FRAG_MODEL, [^\n]+", "Inf%.SATCHEL_MODEL, [^\n]+", "Inf%.SATCHEL_PLANT_R, [^\n]+" }) do assert(loadstring("local Inf = ... " .. c:match(l)))(Inf) end end
Inf.BuildSoldier = function(_, weapon, pos)
	local m = Ent("tw_soldier")
	m:SetPos(pos)
	local arch = TW.Arch.Get(weapon)
	m.hp, m.TWArch, m.Arch, m.Gun, m.shot = 100, arch and weapon or nil, arch, not arch and (GUNS[weapon] or GUNS.weapon_smg1) or nil, 0
	m.run = arch and arch.Run or 230
	m.wide, m.tall = arch and arch.Bounds[2].x or 13, arch and arch.Bounds[2].z / 2 or 36
	function m:Health() return self.hp end
	function m:SetHealth(h) self.hp, self.max = h, h end
	m.prof = 2
	function m:SetCurrentWeaponProficiency(p) self.prof = p end
	function m:Hold() self.TW_Held = true end
	function m:Surface() self.TW_Held = nil end
	function m:GetModel() return "" end
	function m:SelectWeapon(class) self.Gun = GUNS[class] or self.Gun end
	return m
end
-- chance that one round lands: two uniforms averaged per axis, as the engine spreads bullets
local function Axis(k) return k >= 1 and 1 or 1 - (1 - k) * (1 - k) end
local Shot = 0 -- men killed by vehicles this war
local HEAT, FRAG = 1.6, 315 * 0.4 ^ (1 / 3) -- HEAT a guess; FRAG: reach and harm of TW.Blast without a vehicle mod
local HURT = TW.CV.InfantryDamage:GetFloat()
local function Dist(a, b) local dx, dy = a.pos.x - b.pos.x, a.pos.y - b.pos.y return math.sqrt(dx * dx + dy * dy) end
local nades = {}
local function Safe(m, now) return m.TW_Held or m.under or now < (m.TW_ShieldUntil or 0) and m.pos:DistToSqr(m.TW_Base.pos) < m.TW_Base.excl ^ 2 end
local function Harm(by, m, dmg, now) if m.hp > 0 and not Safe(m, now) then m.hp = m.hp - dmg if m.hp <= 0 then m.killer = by if by.TW_Unit then Shot = Shot + 1 end end end end
local function Walk(m, to, step, stop)
	local dx, dy = to.x - m.pos.x, to.y - m.pos.y
	local len = math.sqrt(dx * dx + dy * dy)
	local go = math.min(step, len - (stop or 0))
	if go > 0 then m.pos.x, m.pos.y = m.pos.x + dx / len * go, m.pos.y + dy / len * go end
end
-- The ground: 64 x 64 cells of 224 u (bench/fields.py writes them), a cell nil where nobody can stand.
local N, CELL, HALF, EYE = 64, 224, 64 * 224 / 2, 60
local AROUND = { 1, N, -1, -N, N + 1, N - 1, -N - 1, 1 - N }
local ffi = require("ffi")
local Cells = ffi.typeof("uint16_t[" .. N * N + 1 .. "]")
local Queue, Around, Bit = Cells(), ffi.new("int[8]", AROUND), ffi.new("int[8]", { 1, 2, 4, 8, 16, 32, 64, 128 })
local function CellAt(x, y)
	local cx, cy = math.floor((x + HALF) / CELL), math.floor((y + HALF) / CELL)
	return cx >= 0 and cy >= 0 and cx < N and cy < N and cy * N + cx + 1 or nil
end
local function Mid(c) return ((c - 1) % N + 0.5) * CELL - HALF, (math.floor((c - 1) / N) + 0.5) * CELL - HALF end
local function Field(name, rows)
	local f = { Name = name, High = {}, Ways = {}, Foot = {}, Track = {}, NearFoot = {}, NearTrack = {}, Spots = {} }
	local code = {}
	for i = 1, 64 do code[("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"):byte(i)] = i - 1 end
	for c = 1, N * N do
		local x, y = (c - 1) % N, math.floor((c - 1) / N)
		local a, b, d = nil, nil, nil
		if rows then a, b, d = rows[y + 1]:byte(x * 3 + 1, x * 3 + 3) end
		if not rows then
			f.High[c], f.Ways[c] = 0, 256
			for i, by in ipairs(AROUND) do
				local tx = x + (i % 2 == 1 and i < 5 and by or (i == 5 or i == 8) and 1 or i > 5 and -1 or 0)
				if tx >= 0 and tx < N and c + by >= 1 and c + by <= N * N then f.Ways[c] = f.Ways[c] + 2 ^ (i - 1) end
			end
		elseif a ~= 46 then f.High[c], f.Ways[c] = code[a] * 16, code[b] * 64 + code[d] end
	end
	-- the way to cell To from every cell: the neighbour to step to, 0 where there is none (Tracks: for a vehicle)
	local ways = Cells()
	for c, w in pairs(f.Ways) do ways[c] = w + 512 end
	function f.Flow(to, tracks)
		local memo = tracks and f.Track or f.Foot
		if memo[to] then return memo[to] end
		local flow, need, first, last = Cells(), tracks and 256 or 512, 0, 1
		flow[to], Queue[0] = to, to
		while first < last do
			local c = Queue[first]
			first = first + 1
			for i = 0, 7 do
				local from = c - Around[i]
				if from > 0 and from <= N * N and flow[from] == 0 and bit.band(ways[from], Bit[i]) ~= 0 and bit.band(ways[from], need) ~= 0 then flow[from] = c Queue[last] = from last = last + 1 end
			end
		end
		memo[to] = flow
		return flow
	end
	-- the free cell nearest a point (Tracks: one a vehicle fits)
	function f.Near(x, y, tracks)
		local c = CellAt(x, y)
		if c and f.Ways[c] and (not tracks or f.Ways[c] >= 256) then return c end
		local memo = tracks and f.NearTrack or f.NearFoot
		if c and memo[c] then return memo[c] end
		local best, bd = nil, math.huge
		for o, ways in pairs(f.Ways) do if not tracks or ways >= 256 then
			local mx, my = Mid(o)
			local d = (mx - x) ^ 2 + (my - y) ^ 2
			if d < bd then best, bd = o, d end
		end end
		if c then memo[c] = best end
		return best
	end
	function f.Snap(p) local c = CellAt(p.x, p.y) if c and f.Ways[c] then return Vector(p.x, p.y, 0) end return Vector(Mid(f.Near(p.x, p.y))) end
	-- can A and B see each other: standing men, over the ground between them
	function f.Sees(a, b)
		local dx, dy = b.x - a.x, b.y - a.y
		local steps = math.ceil(math.sqrt(dx * dx + dy * dy) / (CELL / 2))
		local ca, cb = CellAt(a.x, a.y), CellAt(b.x, b.y)
		local ha, hb = ca and f.High[ca], cb and f.High[cb]
		if not (ha and hb) then return false end
		for i = 1, steps - 1 do
			local k = i / steps
			local h = f.High[CellAt(a.x + dx * k, a.y + dy * k) or 0]
			if not h or h > ha + (hb - ha) * k + EYE then return false end
		end
		return true
	end
	for c = 1, N * N, 7 do if f.Ways[c] then f.Spots[#f.Spots + 1] = Vector(Mid(c)) end end
	return f
end
local Fields = { { "open" } }
do local name, rows
	for line in io.lines(Root .. "dev/tools/bench/fields.txt") do
		line = line:gsub("\r", "")
		if #line < N * 3 then name, rows = line, {} Fields[#Fields + 1] = { name, rows } else rows[#rows + 1] = line end
	end
end
-- along the map's ways to a point, Step u, stopping Stop u short of it
local function March(m, to, step, stop, tracks)
	local x, y = m.pos.x, m.pos.y
	local here, goal = CellAt(x, y), World.Near(to.x, to.y, tracks)
	if not (here and World.Ways[here]) then m.pos = World.Snap(m.pos) return end
	if here == goal then if not tracks or CellAt(to.x, to.y) == goal then Walk(m, to, step, stop) end return end
	local flow = World.Flow(goal, tracks)
	while step > 0 and here ~= goal do
		local nextOne = flow[here] -- every cell a man or a vehicle may stand on reaches every other (fields.py)
		local mx, my = Mid(nextOne)
		local dx, dy = mx - x, my - y
		local len = math.sqrt(dx * dx + dy * dy)
		if len > step then m.pos.x, m.pos.y = x + dx / len * step, y + dy / len * step return end
		x, y, here, step = mx, my, nextOne, step - len
		m.pos.x, m.pos.y = x, y
	end
end
local function Fight(m, foe, d, now, dt)
	if m.Gun then
		local keep = (m.TW_Range or 2600) * 0.55
		if d > keep then Walk(m, foe.pos, m.run * dt, keep) end
		local g = m.Gun
		if g.Num > 0 and now >= m.shot then
			m.TW_ShieldUntil = nil
			local s = g.Spread * PROF[m.prof] * (now < (m.shaken or 0) and HEAT or 1) * math.max(d, 1)
			local p = Axis(foe.wide / s) * Axis(foe.tall / s)
			for _ = 1, g.Burst * g.Num do if math.random() < p then Harm(m, foe, g.Dmg * HURT, now) end end
			if not foe.Arch then foe.shaken = now + 3 end
			m.shot = now + g.Gap * (g.Burst - 1) + g.Gap * g.Burst * (1.5 + math.random())
		end
		local sq = m.TW_Squad
		if d >= Inf.FRAG_MIN and d <= Inf.FRAG_MAX and now >= (sq.NextNade or 0) then
			local clear = true
			for _, mate in ipairs(sq.Members) do if mate ~= m and Dist(mate, foe) < Inf.FRAG_SAFE then clear = false end end
			if clear then sq.NextNade = now + Inf.NADE_EVERY nades[#nades + 1] = { m, foe.pos.x, foe.pos.y, now + Inf.NADE_FUSE } end
		end
		return
	end
	local a = m.Arch
	if m.due then
		if now < m.due then return end
		m.due = nil
		if m.on.hp > 0 and Dist(m, m.on) <= a.Range * 1.35 then Harm(m, m.on, a.Dmg, now) end
		return
	end
	if a.Burrow and d > a.Burrow.Min and now >= (m.dig or 0) then m.dig, m.under, m.at = now + a.Burrow.Gap, now + a.Burrow.Time + 0.3, foe return end
	if d > a.Range then
		if a.Leap and d >= a.Leap.Min and d <= a.Leap.Range and now >= (m.leap or 0) then m.leap = now + a.Leap.Gap Walk(m, foe.pos, d, a.Range * 0.9) return end
		Walk(m, foe.pos, m.run * (a.Rush and d < a.Rush.Range and a.Rush.Mul or 1) * dt, a.Range * 0.9)
	elseif now >= m.shot then
		m.TW_ShieldUntil = nil
		local wait = a.HitAt or a.HitFrac and 1.2 or 0
		m.shot = now + math.max(a.Gap * (0.85 + math.random() * 0.3), wait + 0.1)
		if wait > 0 then m.due, m.on = now + wait, foe else Harm(m, foe, a.Dmg, now) end
	end
end

-- Vehicles: what the public dupes carry (read from the dupe files with sv_dupecodec.lua, 2026-12). Mg: mm and how many;
-- Gun: mm of the cannon; He: it has a round that kills by blast, the only kind a cannon over 30 mm spends on men.
local ARMS = {
	wpv12 = { Mg = { 12.7, 1 } }, wtv12 = { Mg = { 12.7, 1 } }, quad_ak47_toyota_hilux = { Mg = { 7.62, 4 }, Open = true }, aa15 = { Mg = { 15, 2 } },
	aa35 = { Gun = 35 }, wfv25 = { Mg = { 12.7, 1 }, Gun = 25 }, ifv10030 = { Mg = { 30, 1 }, Gun = 100, He = true },
	wcv105 = { Mg = { 12.7, 1 }, Gun = 105 }, lt85 = { Mg = { 7.62, 1 }, Gun = 85 }, ["t-85m"] = { Mg = { 12.7, 1 }, Gun = 125 },
	["y-266_g"] = { Mg = { 14.5, 1 }, Gun = 115, He = true }, ur_inal = { Mg = { 12.7, 2 }, Gun = 125 }, to_let_bol = { Gun = 130 },
	spg152 = { Mg = { 12.7, 1 }, Gun = 152, He = true }, spg170 = { Mg = { 12.7, 1 }, Gun = 170 },
	didikruppididldoboombarolla_lt2 = { Mg = { 7.62, 1 }, Gun = 155, He = true },
}
local Lines = {}
local V = { Library = {}, Seeded = true, Queue = Lines }
if GUNS_ON > 0 then
	local acf = os.getenv("TW_ACF_ROOT") or Root .. "../ACF-3/"
	local function Read(path) local f = io.open(acf .. path, "rb") if not f then return end local s = f:read("*a") f:close() return s end
	util.JSONToTable = function(s) return assert(loadstring("return " .. s:gsub("%[", "{"):gsub("%]", "}"):gsub('"([%w_]+)"%s*:', '["%1"]='):gsub("null", "nil")))() end
	local packs = TW.Packs.Scan(Read, function() return { "afloorida_fazel", "bathroom_pass", "norinco_ground", "pack-a-punch", "quad_ak47_toyot", "y-2_series" } end)
	for _, meta in ipairs(packs) do
		local arms = ARMS[meta.File:match("([^/]+)%.txt$")]
		if arms and meta.Type then V.Library[meta.ID] = { ID = meta.ID, Name = meta.Name, Enabled = true, Type = meta.Type, Mobility = meta.Mobility, MetaCost = meta.Cost, Arms = arms } end
	end
	if not next(V.Library) then real("no public dupes under " .. acf) os.exit(1) end
end
do local s = io.open(Root .. "lua/tw/sv_vehicles.lua"):read("*a")
	for _, name in ipairs({ "Role", "Price", "Power" }) do assert(loadstring("local V = ... " .. s:match("\n(function V%." .. name .. "%(.-\nend)\n")))(V) end
	math.Round = math.Round or function(v) return math.floor(v + 0.5) end
end
V.Immobile = function() return false end
V.Enqueue = function(order) Lines[#Lines + 1] = order end
TW.Vehicles = V
L("sv_intel.lua") L("sv_commander.lua")
TW.BaseUpkeep = nil
local ERROR = 0.35 -- degrees a crew lays off its target, sh_config.lua SKILL_BASE.AimError
local SHELL = 100 -- points of a base's 3000 a 100 mm shell takes: a guess
local SPEED, REACH, BLAST_MIN = 300, 4500, 400 -- u/s: a guess; a machine gun's fire; no nearer with a blast (sv_unit_sense.lua)
local HEAVY = TW.CV.SoldierVehicleDamage:GetFloat()
local function Off(u, now) return now < u.Born + TW.CV.SafeZoneTime:GetFloat() and u.pos:DistToSqr(u.Base.pos) < u.Base.excl ^ 2 end
local function Hurt(u, now) if u.Alive and not Off(u, now) then u.Hits = u.Hits + 1 if u.Hits >= TW.ATAim.Need(u.Role) then u.Alive = false end end end
-- the nearest vehicle of the other sides in reach and in sight of a point
local function Hull(base, at, reach, now)
	local best, bd = nil, reach * reach
	for _, u in ipairs(Units) do if u.Alive and u.Base ~= base and not Off(u, now) then
		local d = (u.pos.x - at.x) ^ 2 + (u.pos.y - at.y) ^ 2
		if d < bd and World.Sees(at, u.pos) then best, bd = u, d end
	end end
	return best, math.sqrt(bd)
end
local function Deliver(now)
	if Lines[1] and now >= (Lines.At or 0) then
		local order = table.remove(Lines, 1)
		Lines.At = now + TW.Gov.SpawnInterval()
		if order.Base.gone then return end
		local x, y = Mid(World.Near(order.Base.pos.x, order.Base.pos.y, true))
		local u = { Valid = true, Alive = true, Activated = true, Base = order.Base, Entry = order.Entry, Role = V.Role(order.Entry), pos = Vector(x, y, 0), Born = now, Hits = 0, Loaded = 0, Lay = 0, Men = 0 }
		u.Pos, u.gun = u.pos, Ent("acf_gun")
		u.gun.TW_Unit = u
		function u:IsValid() return self.Alive end
		function u:CanSee(at) return World.Sees(self.pos, at) end
		function u:SetOrder(o) self.Order = o end
		Units[#Units + 1], Units.Built = u, (Units.Built or 0) + 1
		local state = order.Base.TWState
		state.Pending, state.LastError = math.max(0, (state.Pending or 0) - 1), nil
	end
end
local function Drive(u, all, now, dt)
	local arms = u.Entry.Arms
	local home, foe, bd = TW.NearestEnemyBase(u.Base, u.pos), nil, nil
	if not Off(u, now) then -- the nearest man it sees, a missile man before any other
		for _, m in ipairs(all) do if m.hp > 0 and not m.under and m.TW_Squad.Base ~= u.Base then
			local d = Dist(u, m)
			local rank = m.TW_AT and d / 4 or d
			if d < REACH and (not bd or rank < bd) and World.Sees(u.pos, m.pos) then foe, bd = m, rank end
		end end
	end
	local hull, hd = Hull(u.Base, u.pos, 2 * HALF, now)
	if hull and not (arms.Gun and (arms.Gun > 40 or TW.ATAim.Need(hull.Role) == 1)) then hull = nil end -- nothing to spend on it: it drives on
	if foe and not (arms.Mg or arms.Gun <= 30 or arms.He or foe.TW_AT) then foe = nil end
	-- it never sits and watches (sv_unit_engage.lua): it closes in, slower with somebody to shoot, and halts at arm's length
	local from = Vector(u.pos.x, u.pos.y, 0)
	if home and not (foe and Dist(u, foe) < BLAST_MIN * 2) then March(u, home.pos, SPEED * dt * ((foe or hull) and 0.5 or 1), 250, true) end
	u.Slow = from:Distance(u.pos) / dt
	if foe or hull then
		if foe then foe.TW_Squad.Base.TWState.Known = true end
		if now < u.Lay then return end
		if u.On ~= (hull or foe) then u.On, u.Lay = hull or foe, now + TW.Skill.Reaction return end
		if math.random() >= GUNS_ON then return end
		local d = foe and Dist(u, foe) or 0
		if foe and arms.Mg and (arms.Mg[1] <= 30) then
			local mm, count = arms.Mg[1], arms.Mg[2]
			local s = math.tan(math.rad(ERROR + 0.16)) * math.max(d, 1)
			local p, dmg = Axis(foe.wide / s) * Axis(foe.tall / s), math.pi * (mm / 20) ^ 2 * 15 * HEAVY
			for _ = 1, math.floor((mm >= 20 and 225 or 900 - (mm - 5.56) * 31.8) / 60 * dt * count + math.random()) do if math.random() < p then Harm(u.gun, foe, dmg, now) end end
		end
		if arms.Gun and now >= u.Loaded then
			local kg = 20.76 * (arms.Gun / 152) ^ 3 -- of charge, as spg152's crate holds
			if hull then
				u.Loaded = now + 1 + 7.5 * (arms.Gun / 152) ^ 3
				if math.random() < math.min(1, 60 / (math.tan(math.rad(ERROR)) * math.max(hd, 1))) then Hurt(hull, now) end
			elseif foe and (arms.Gun <= 30 or foe.TW_AT) then
				u.Loaded = now + 1 + 7.5 * (arms.Gun / 152) ^ 3
				local s = math.tan(math.rad(ERROR)) * math.max(d, 1)
				if math.random() < Axis(foe.wide / s) * Axis(foe.tall / s) then Harm(u.gun, foe, 1000, now) end
			elseif foe and arms.He and d >= BLAST_MIN then
				u.Loaded = now + 1 + 7.5 * (arms.Gun / 152) ^ 3
				local reach = kg ^ 0.33 * 8 * 39.37 * 0.35 -- a guess: it kills within a third of what ACF calls its radius
				for _, m in ipairs(all) do if m.TW_Squad.Base ~= u.Base and Dist(foe, m) < reach and World.Sees(foe.pos, m.pos) then Harm(u.gun, m, 200 * (1 - Dist(foe, m) / reach), now) end end
			end
		end
		return
	end
	if home and arms.Gun and now >= u.Loaded and Dist(u, home) < REACH and World.Sees(u.pos, home.pos) and TW.Siege.Standing(home) then -- nobody to fight: it shells the base
		u.Loaded = now + 1 + 7.5 * (arms.Gun / 152) ^ 3
		if math.random() < GUNS_ON then TW.Siege.Hit(home, SHELL * arms.Gun / 100, { GetAttacker = function() return u.gun end }) end
	end
end
-- a rifleman of the squad runs a satchel charge to a base or a vehicle that stands near (sv_infantry_cover.lua); half get there, a guess
local function Satchel(sq, now)
	local one = sq.Members[1]
	if now < (sq.NextSatchel or 0) or not one or one.Arch then return end
	local u = Hull(sq.Base, one.pos, Inf.SATCHEL_REACH, now)
	if u and (u.Slow or 0) >= Inf.SATCHEL_STILL then u = nil end
	local base = not u and TW.NearestEnemyBase(sq.Base, one.pos)
	if base and not (TW.Siege.Standing(base) and Dist(one, base) < Inf.SATCHEL_REACH) then base = nil end
	if not (u or base) then return end
	sq.NextSatchel = now + Inf.SATCHEL_EVERY
	if math.random() < 0.5 then
		if u then Hurt(u, now) else TW.Siege.Hit(base, 315 * Inf.SATCHEL_FILLER ^ (1 / 3), { GetAttacker = function() return one end }) end
	end
end
-- Steel (mm) between a crew and a blow on its vehicle's soft side (sv_acf_blows.lua), and the points of harm that empty it:
-- guesses. A crewman bears about 32 points by ACF's flesh numbers, a vehicle fights on with one or two of three.
local STEEL, CREW = { MBT = 60, TD = 40, SPG = 20, LT = 25, IFV = 15, AA = 10, CAR = 0 }, 80
local function Steel(u) return u.Entry.Arms.Open and STEEL.CAR or STEEL[u.Role] or 25 end
-- a man or creature whose blow gets through strikes the vehicle, when it is nearer than any man he sees
local function Bite(m, d, now, dt)
	local dmg = m.Arch and m.Arch.Dmg or m.Gun and m.Gun.Num > 0 and m.Gun.Dmg or 0
	local u, far = Hull(m.TW_Squad.Base, m.pos, math.min(d, m.Arch and 2600 or m.TW_Range or 2600), now)
	if not u or dmg <= Steel(u) then return end
	local reach = m.Arch and m.Arch.Range + 100 or 2600 * 0.55
	if far > reach then Walk(m, u.pos, m.run * dt, reach) end
	if now >= m.shot and (far <= reach or m.Gun) then
		local g, hits = m.Gun, 1
		if g then
			hits = 0
			for _ = 1, g.Burst * g.Num do if math.random() < Axis(60 / (g.Spread * PROF[m.prof] * math.max(far, 1))) then hits = hits + 1 end end
		end
		m.shot, m.TW_ShieldUntil = now + (g and g.Gap * (g.Burst - 1) + g.Gap * g.Burst * (1.5 + math.random()) or m.Arch.Gap), nil
		u.Bled = (u.Bled or 0) + hits * dmg
		if u.Bled >= CREW and u.Alive then u.Alive, Units.Bitten = false, (Units.Bitten or 0) + 1 end
	end
	return true
end
-- a missile man: a missile at the nearest vehicle he sees
local function Launch(m, now)
	local u, d = Hull(m.TW_Squad.Base, m.pos, m.TW_Range or 3400, now)
	if not u then return end
	if now >= m.shot then
		m.shot, m.TW_ShieldUntil = now + TW.CV.ATCooldown:GetFloat(), nil
		if math.random() < math.min(1, 60 / (math.tan(math.rad(TW.CV.ATAimError:GetFloat())) * d)) then Hurt(u, now) end
		if m.TW_ATAmmo then m.TW_ATAmmo = m.TW_ATAmmo - 1 if m.TW_ATAmmo <= 0 then Inf.DisarmAT(m) end end
	end
	return true
end

local DT = 0.25
local function War(want, length, limit, apart)
	for _, b in ipairs(bases) do b.gone = true end
	bases, simple, nades = {}, {}, {}
	for i = #Units, 1, -1 do Units[i] = nil end
	for i = #Lines, 1, -1 do Lines[i] = nil end
	Units.Built, Units.Lost, Units.Bitten, Lines.At = 0, 0, 0, 0
	local spots = World.Spots
	local at, to = nil, nil
	for _ = 1, 60 do
		at, to = spots[math.random(#spots)], spots[math.random(#spots)]
		if math.abs(at:Distance(to) - apart) < 500 then break end
	end
	for i = #Inf.Squads, 1, -1 do Inf.Squads[i] = nil end
	for i = #TW.Arrive.Holes, 1, -1 do TW.Arrive.Holes[i] = nil end
	local start = CurTime()
	local ply, ids, sides = Ent("player"), {}, {}
	for _, f in ipairs(TW.FactionData.List) do ids[#ids + 1] = f.Id end
	for i = 1, 2 do
		sides[i] = TW.War.ThrowIn(ply, i == 1 and at or to, want[i].Id or ids[math.random(#ids)], false, want[i], length)
		if not sides[i] then return "refused" end
		sides[i].side = i
	end
	for _, b in ipairs(sides) do b.born, b.pos = CurTime(), World.Snap(b.pos) end
	local peak, news, dead = 0, 0, 0
	local known = { [sides[1]] = true, [sides[2]] = true }
	for t = 1, limit / DT do
		SetNow(start + t * DT)
		local now = CurTime()
		for i = #simple, 1, -1 do if simple[i] and simple[i][1] <= now then table.remove(simple, i)[2]() end end
		if GUNS_ON > 0 then Deliver(now) end
		if t % (4 / DT) == 0 then
			local humans = player.GetHumans
			player.GetHumans = function() return { true } end
			for _, b in ipairs(TW.ActiveBases()) do if b.active and not b.TW_FallAt then
				local s, mine = b.TWState, TW.Units.ForBase(b)
				s.Pending, s.Roster, s.Stats.Spawned = s.Pending or 0, s.Roster or {}, 0
				b:SetPoints(math.min(TW.CV.SupplyCap:GetFloat(), b:GetPoints() + TW.BaseIncome(b) * 4))
				local none, _, starved = GUNS_ON <= 0, TW.Commander.Roster(b)
				s.FreeSlots = Inf.WarSlots(starved or none, #mine + s.Pending, none and 0 or TW.Quota.GlobalCap(), #TW.ActiveBases(), b:GetMaxUnits())
				if not none then TW.Commander.Produce(b, s, nil, #mine, now, nil) end
			end end
			player.GetHumans = humans
		end
		if t % (2 / DT) == 0 then
			for _, name in ipairs({ "TW_Siege", "TW_Draw" }) do TestTimers[name].Fn(now) end
			for _, b in ipairs(TW.ActiveBases()) do
				if not known[b] then b.born = now known[b] = true news = news + 1 end
				if b.active then Inf.Produce(b, Inf.ForBase(b), now) end
			end
			for _, s in ipairs(Inf.Squads) do s.Pos = s.Members[1] and s.Members[1].pos end
			if t % (6 / DT) == 0 then for _, pair in ipairs(Inf.MergePlan(Inf.Squads)) do Inf.Merge(pair[1], pair[2]) end end
			for _, s in ipairs(Inf.Squads) do
				Satchel(s, now)
				local worst
				for _, m in ipairs(s.Members) do if m.TW_Medic then for _, o in ipairs(s.Members) do if o ~= m and o.hp < o.max and Dist(m, o) < 220 and (not worst or o.hp / o.max < worst.hp / worst.max) then worst = o end end end end
				if worst then worst.hp = math.min(worst.max, worst.hp + 12) end
			end
		end
		for id, tm in pairs(TestTimers) do if id:match("^TW_Canister") and tm.Next <= now then tm.Next = now + tm.Delay tm.Fn() end end
		local all = {}
		for _, s in ipairs(Inf.Squads) do local m = s.Members[1] s.Pos = m and m.pos end
		for _, s in ipairs(Inf.Squads) do for _, m in ipairs(s.Members) do if m.Valid and not m.TW_Held then all[#all + 1] = m end end end
		peak = math.max(peak, #all)
		for i = #Units, 1, -1 do local u = Units[i] if not u.Alive or u.Base.gone then if not u.Alive then Units.Lost = Units.Lost + 1 end table.remove(Units, i) end end
		for _, u in ipairs(Units) do Drive(u, all, now, DT) end
		for i = #nades, 1, -1 do local n = nades[i] if now >= n[4] then
			table.remove(nades, i)
			for _, m in ipairs(all) do if m == n[1] or m.TW_Squad.Base ~= n[1].TW_Squad.Base then
				local d = math.sqrt((m.pos.x - n[2]) ^ 2 + (m.pos.y - n[3]) ^ 2)
				if d < 260 and not m.Arch then d = d + math.min(240, m.run * 0.8) end
				if d < FRAG then Harm(n[1], m, FRAG - d, now) end
			end end
		end end
		for _, m in ipairs(all) do
			if m.under and now >= m.under then
				m.under = nil
				if m.at.hp > 0 then local a, r = math.random() * 6.28, math.Rand((m.Arch.Burrow.Near or 120), (m.Arch.Burrow.Near or 120) + 140) m.pos = Vector(m.at.pos.x + math.cos(a) * r, m.at.pos.y + math.sin(a) * r, 0) end
			end
			if m.hp > 0 and not m.under then
				local base, best = m.TW_Squad.Base, m.foe
				if not best or best.hp <= 0 or not best.Valid or best.under or best.TW_Squad.Base == base or t >= (m.look or 0) then
					-- the nearest of the three nearest he can see, as the soldier's own Scan; else the nearest he knows of
					best, m.sees = nil, false
					local d1, d2, d3, b2, b3 = math.huge, math.huge, math.huge, nil, nil
					local mx, my = m.pos.x, m.pos.y
					for _, o in ipairs(all) do if o.hp > 0 and not o.under and o.TW_Squad.Base ~= base then
						local dx, dy = o.pos.x - mx, o.pos.y - my
						local d = dx * dx + dy * dy
						if d < d1 then best, d1, b2, d2, b3, d3 = o, d, best, d1, b2, d2 elseif d < d2 then b2, d2, b3, d3 = o, d, b2, d2 elseif d < d3 then b3, d3 = o, d end
					end end
					local view = (m.TW_Range or 2600) ^ 2
					if best and d1 < view and World.Sees(m.pos, best.pos) then m.sees = true
					elseif b2 and d2 < view and World.Sees(m.pos, b2.pos) then best, m.sees = b2, true
					elseif b3 and d3 < view and World.Sees(m.pos, b3.pos) then best, m.sees = b3, true end
					m.foe, m.look = best, t + math.random(1, 3)
				end
				local d = best and Dist(m, best) or math.huge
				if m.TW_AT and Launch(m, now) then -- he stands and guides it
				elseif Units[1] and not m.due and Bite(m, m.sees and d or math.huge, now, DT) then
				elseif m.sees and d < (m.TW_Range or 2600) then Fight(m, best, d, now, DT)
				else
					m.due = nil
					local foe, sq = TW.NearestEnemyBase(base, m.pos), m.TW_Squad
					if sq.Id % 3 ~= 0 and now < base.born + 150 and (not sq.roam or now > sq.roamT) then sq.roam, sq.roamT = World.Spots[math.random(#World.Spots)], now + 45 end
					if now > base.born + 150 then sq.roam = nil end
					local to = d < 3500 and best.pos or sq.roam or foe and foe.pos
					if to then March(m, to, m.run * DT, to == (foe and foe.pos) and 250 or 60) end
				end
			end
		end
		for _, m in ipairs(all) do if m.hp <= 0 and m.Valid then dead = dead + 1 hook.Run("TW_NPCKilled", m, m.killer) Inf.OnMemberGone(m) m.Valid = false end end
		if length ~= "endless" then
			local up = {}
			for _, b in ipairs(TW.ActiveBases()) do if not b.TW_FallAt then up[#up + 1] = b end end
			if #up <= 1 then return up[1] == sides[1] and 1 or up[1] == sides[2] and 2 or 3, t * DT, peak, sides, dead, news end
		end
	end
	return "over", limit, peak, sides, dead, news
end
local function Ground(i)
	local pick = ONLY
	for _, f in ipairs(Fields) do if f[1] == pick then World = Field(f[1], f[2]) return end end
	if pick then real("no ground called " .. pick) os.exit(1) end
	World = Field(unpack(Fields[i % #Fields + 1]))
end
if MODE == "endless" then
	Ground(SEED)
	local _, took, _, _, dead, news = War({ {}, {} }, MODE, 3600, 6000)
	real(string.format("endless on %s: %.0f min, %d dead, %d newcomers, standing %d; vehicles %d built, %d lost", World.Name, took / 60, dead, news, #TW.ActiveBases(), Units.Built, Units.Lost))
	return
end
-- a line: winner (1, 2; 3: a splinter or nobody), seconds, dead, peak, ground, way between them, vehicles built, lost, lost to blows,
-- men they killed; then faction, parts, men of each side
for i = 1, WARS do
	if i % 20 == 1 or not World then Ground(math.floor(i / 20) + SEED) end -- its ways are worked out once for twenty wars
	local apart = ({ 4400, 6000, 9000 })[math.random(3)]
	local won, took, peak, sides, dead
	repeat -- a side with nowhere to land is refused, as in the game: another try
		Shot = 0
		won, took, peak, sides, dead = War({ {}, {} }, MODE, 1800, apart)
	until won ~= "refused"
	local line = { tostring(won), math.floor(took), dead, peak, World.Name, apart, Units.Built, Units.Lost, Units.Bitten, Shot }
	for s = 1, 2 do
		local draw = sides[s].TW_Draw
		for _, value in ipairs({ TW.FactionData.OfBase(sides[s]).Id, draw.Come, draw.Men, draw.Nature, draw.Full }) do line[#line + 1] = value end
	end
	real(table.concat(line, " "))
end
