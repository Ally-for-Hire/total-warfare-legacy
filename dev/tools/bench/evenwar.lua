-- One worker of dev/tools/evenwar.py: luajit evenwar.lua <addon root/> <quick|long|endless> <wars> <seed>
-- Plays wars between two thrown-in sides and prints a line for each. Real code: placing, draw, arrivals, squads, merging,
-- veterans, sieges, infection, and every gun's and creature's numbers. Simple here: flat ground without walls, men walk
-- straight at the nearest enemy they can see (Sight, a different one each war), a man shot at aims worse (HEAT), and a
-- frag does what its charge does without a vehicle mod. Not here: vehicles, cover, morale, players.
local Root, MODE, WARS, SEED = arg[1], arg[2], tonumber(arg[3]), tonumber(arg[4])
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
for _, f in ipairs({ "sh_common.lua", "sh_config.lua", "sh_doctrine.lua", "sh_factions.lua", "sv_tick.lua", "sv_netcheck.lua", "sv_governor.lua", "sv_adapt.lua", "sv_quota.lua", "sh_arch.lua", "sv_infantry.lua", "sv_arrive.lua", "sh_presets.lua", "sv_presets.lua" }) do L(f) end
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
local function Ent(class)
	local e = setmetatable({ Valid = true, class = class, pos = Vector() }, { __index = function(_, k) if type(k) == "string" and (k:match("^Set") or k:match("^Emit") or k:match("^Is") or k == "Spawn" or k == "Activate" or k == "SetKeyValue" or k == "Fire" or k == "DeleteOnRemove" or k == "CallOnRemove" or k == "TakeFaction0") then return function() end end end })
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
		function e:ApplyConfig(c) self.name = c.Name or self.name self.income = c.Income or self.income end
		function e:GetUnitCount() return 0 end
		bases[#bases + 1] = e
	end
	return e
end
ents = { Create = Ent, FindInSphere = function() return {} end }
TW.ActiveBases = function() local o = {} for _, b in ipairs(bases) do if b.Valid ~= false and not b.gone then o[#o + 1] = b end end return o end
TW.UnregisterBase = function(b) b.gone = true end
TW.BasesHostile = function(a, b) return a ~= b end
TW.PlayerBase, TW.CanEdit = function() end, function() return true end
TW.Units = { All = function() return {} end, ForBase = function() return {} end }
TW.Providers = { Available = function() return true end, Merge = function() return {} end }
TW.Nav = { Ready = true, Stale = function() return false end, Build = function() end, Comp = setmetatable({}, { __index = function() return 1 end }), Pos = {}, Outdoors = function(p) return (math.floor(p.x / 900) + math.floor(p.y / 900)) % 3 ~= 0 end }
TW.Nav.Nearest = function(p) TW.Nav.Pos[1] = Vector(math.Clamp(p.x, -MAP, MAP), math.Clamp(p.y, -MAP, MAP), 0) return 1 end
TW.SoldierWatched = function() return false end
TW.Sectors = { Share = function(b) local n, all = 0, 0 for _, s in ipairs(TW.Infantry.Squads) do all = all + 1 if s.Base == b then n = n + 1 end end return all > 0 and n / all * 0.6 or 0 end }
L("sv_war_place.lua") L("sv_siege.lua") L("sv_draw.lua") L("sv_infection.lua") L("sv_infantry_ride.lua") TW.Units.Veterancy = assert(loadstring("return function" .. io.open(Root .. "lua/tw/sv_unit.lua"):read("*a"):match("function Units%.Veterancy([^\n]+)")))()
TW.WarNavCandidates = function() local o = {} for x = -MAP, MAP, 1000 do for y = -MAP, MAP, 1000 do o[#o + 1] = Vector(x, y, 0) end end return o end
TW.War.Facts, TW.War.Blocked, TW.War.Tag = function() return {} end, function() end, function() end
TW.War.Say = function(_, why) real("REFUSED", why) end
TW.FactionData.Ready = function() return true end
local Inf = TW.Infantry
Inf.UseBots = function() return true end
Inf.ArmAT = function() end Inf.ATCount = function() return 0 end
Inf.ArmorKnown = function() return false end
Inf.RelateAll = function() end
TW.JobRunning = function() return false end
-- a soldier is an Ent with a base and the numbers of the real one
local soldierSrc = io.open(Root .. "lua/entities/tw_soldier.lua"):read("*a")
local GUNS = assert(loadstring("return " .. soldierSrc:match("local WEAPONS = (%b{})")))()
local PROF = assert(loadstring("return " .. soldierSrc:match("local PROF_SPREAD = (%b{})")))()
do local c = io.open(Root .. "lua/tw/sv_infantry_cover.lua"):read("*a") for _, l in ipairs({ "Inf%.NADE_FLIGHT, [^\n]+", "Inf%.FRAG_MODEL, [^\n]+" }) do assert(loadstring("local Inf = ... " .. c:match(l)))(Inf) end end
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
	return m
end
-- chance that one round lands: two uniforms averaged per axis, as the engine spreads bullets
local function Axis(k) return k >= 1 and 1 or 1 - (1 - k) * (1 - k) end
local HEAT, FRAG = 1.6, 315 * 0.4 ^ (1 / 3) -- HEAT a guess; FRAG: reach and harm of TW.Blast without a vehicle mod
local HURT = TW.CV.InfantryDamage:GetFloat()
local function Dist(a, b) local dx, dy = a.pos.x - b.pos.x, a.pos.y - b.pos.y return math.sqrt(dx * dx + dy * dy) end
local nades = {}
local function Safe(m, now) return m.TW_Held or m.under or now < (m.TW_ShieldUntil or 0) and m.pos:DistToSqr(m.TW_Base.pos) < m.TW_Base.excl ^ 2 end
local function Harm(by, m, dmg, now) if m.hp > 0 and not Safe(m, now) then m.hp = m.hp - dmg if m.hp <= 0 then m.killer = by end end end
local function Walk(m, to, step, stop)
	local dx, dy = to.x - m.pos.x, to.y - m.pos.y
	local len = math.sqrt(dx * dx + dy * dy)
	local go = math.min(step, len - (stop or 0))
	if go > 0 then m.pos.x, m.pos.y = m.pos.x + dx / len * go, m.pos.y + dy / len * go end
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

local DT = 0.25
local function War(want, length, limit, sight, apart)
	for _, b in ipairs(bases) do b.gone = true end
	bases, simple, nades = {}, {}, {}
	for i = #Inf.Squads, 1, -1 do Inf.Squads[i] = nil end
	for i = #TW.Arrive.Holes, 1, -1 do TW.Arrive.Holes[i] = nil end
	local start = CurTime()
	local ply, ids, sides = Ent("player"), {}, {}
	for _, f in ipairs(TW.FactionData.List) do ids[#ids + 1] = f.Id end
	for i = 1, 2 do
		sides[i] = TW.War.ThrowIn(ply, Vector(i == 1 and -apart or apart, 0, 0), want[i].Id or ids[math.random(#ids)], false, want[i], length)
		if not sides[i] then return "refused" end
		sides[i].side = i
	end
	for _, b in ipairs(sides) do b.born = CurTime() end
	local peak, news, dead = 0, 0, 0
	local known = { [sides[1]] = true, [sides[2]] = true }
	for t = 1, limit / DT do
		SetNow(start + t * DT)
		local now = CurTime()
		for i = #simple, 1, -1 do if simple[i] and simple[i][1] <= now then table.remove(simple, i)[2]() end end
		if t % (2 / DT) == 0 then
			for _, name in ipairs({ "TW_Siege", "TW_Draw" }) do TestTimers[name].Fn(now) end
			for _, b in ipairs(TW.ActiveBases()) do
				if not known[b] then b.born = now known[b] = true news = news + 1 end
				if b.active then Inf.Produce(b, Inf.ForBase(b), now) end
			end
			for _, s in ipairs(Inf.Squads) do s.Pos = s.Members[1] and s.Members[1].pos end
			if t % (6 / DT) == 0 then for _, pair in ipairs(Inf.MergePlan(Inf.Squads)) do Inf.Merge(pair[1], pair[2]) end end
			for _, s in ipairs(Inf.Squads) do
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
					best = nil
					local bd = math.huge
					local mx, my = m.pos.x, m.pos.y
					for _, o in ipairs(all) do if o.hp > 0 and not o.under and o.TW_Squad.Base ~= base then
						local dx, dy = o.pos.x - mx, o.pos.y - my
						local d = dx * dx + dy * dy
						if d < bd then best, bd = o, d end
					end end
					m.foe, m.look = best, t + math.random(1, 3)
				end
				local d = best and Dist(m, best) or math.huge
				if d < math.min(sight, m.TW_Range or 2600) then Fight(m, best, d, now, DT)
				else
					m.due = nil
					local foe, sq = TW.NearestEnemyBase(base, m.pos), m.TW_Squad
					if sq.Id % 3 ~= 0 and now < base.born + 150 and (not sq.roam or now > sq.roamT) then sq.roam, sq.roamT = Vector(math.Rand(-MAP, MAP), math.Rand(-MAP, MAP), 0), now + 45 end
					if now > base.born + 150 then sq.roam = nil end
					local to = d < 3500 and best.pos or sq.roam or foe and foe.pos
					if to then Walk(m, to, m.run * DT, to == (foe and foe.pos) and 250 or 60) end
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
if MODE == "endless" then
	local _, took, _, _, dead, news = War({ {}, {} }, MODE, 3600, 1800, 3000)
	real(string.format("endless: %.0f min, %d dead, %d newcomers, standing %d", took / 60, dead, news, #TW.ActiveBases()))
	return
end
for i = 1, WARS do -- winner (1, 2; 3: a splinter or nobody), seconds, dead, peak, sight, half the way between them; faction, parts, men a side
	local sight, apart = ({ 1000, 1800, 3000 })[i % 3 + 1], ({ 2200, 3000, 4500 })[math.random(3)]
	local won, took, peak, sides, dead = War({ {}, {} }, MODE, 1800, sight, apart)
	local line = { tostring(won), math.floor(took), dead, peak, sight, apart }
	for s = 1, 2 do
		local draw = sides[s].TW_Draw
		for _, value in ipairs({ TW.FactionData.OfBase(sides[s]).Id, draw.Come, draw.Men, draw.Nature, draw.Full }) do line[#line + 1] = value end
	end
	real(table.concat(line, " "))
end
