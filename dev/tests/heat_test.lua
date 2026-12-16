-- Headless test of feeling under fire (lua/tw/sv_infantry_heat.lua): rounds passing close raise one number per squad,
-- every change of state is called out, pinned men shoot worse, a mate returns fire and one moves round.
-- `luajit dev/tests/heat_test.lua` from the addon.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end
SERVER, TW = true, { Infantry = {} }
local VM = {}
VM.__index = VM
Vector = function(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VM) end
VM.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VM.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
VM.__mul = function(a, n) return Vector(a.x * n, a.y * n, a.z * n) end
function VM:DistToSqr(b) return (self.x - b.x) ^ 2 + (self.y - b.y) ^ 2 + (self.z - b.z) ^ 2 end
function VM:Distance(b) return math.sqrt(self:DistToSqr(b)) end
IsValid = function(e) return e ~= nil and not e.Gone end
local now = 0
CurTime = function() return now end
local Hooks = {}
hook = { Add = function(name, _, fn) Hooks[name] = fn end, Remove = function() end }
MASK_SHOT = 1
local wall -- distance to the first thing a round hits; nil: open ground
util = { TraceLine = function(t) t.output.Fraction = wall and wall / 6000 or 1 end }
timer = { Create = function() end, Remove = function() end }
SysTime = os.clock
engine = { TickInterval = function() return 1 / 66 end }
player = { GetHumans = function() return {} end }
table.HasValue = function(list, value) for _, v in ipairs(list) do if v == value then return true end end return false end
ErrorNoHalt = function(text) failed = failed + 1 print(text) end
SCHED_FORCED_GO_RUN = 1
local Inf = TW.Infantry
local alarms, said = {}, {}
Inf.Alarm = function(squad, from, t) squad.Alarm = { At = from, Until = t + 5 } alarms[#alarms + 1] = squad end
Inf.SpotAt = function(x, y, z) return { Pos = Vector(x, y, z) } end
Inf.Occupy = { Say = function(man, what) said[#said + 1] = what end }
local inSight = true
Inf.ATVisible = function() return inSight end
TW.Friendly = function(ent, base) return ent.Side == base end
dofile("lua/tw/sv_cascade.lua")
dofile("lua/tw/sv_field.lua")
dofile("lua/tw/sv_signal.lua")
dofile("lua/tw/sv_infantry_heat.lua")
dofile("lua/tw/sv_infantry_hear.lua")
local H, C = Inf.Heat, TW.Cascade
-- One pass over a squad, then everything it set off.
local function Update(squad)
	H.Update(squad, now)
	for _ = 1, 3 do C.Run(now, 1) end
end

local function Man(x, y)
	local m = { x = x, y = y, NextShot = 0 }
	m.GetPos = function() return Vector(m.x, m.y, 0) end
	m.GetEnemy = function() return m.Enemy end
	m.Health = function() return 50 end
	m.SetLastPosition = function(_, p) m.Goal = p end
	m.SetSchedule = function() end
	return m
end
local function Squad()
	local men = { Man(0, 0), Man(60, 0), Man(0, 60), Man(-60, 0), Man(0, -60) }
	return { Pos = Vector(0, 0, 0), Members = men, Base = "us" }, men
end

local them, us = { Side = "them" }, { Side = "us" }
local squad, men = Squad()
Inf.Squads = { squad }
local function Fire(shooter, x, y, dx, dy) H.Shot(shooter, Vector(x, y, 40), Vector(dx, dy, 0), now) end

Fire(them, -2000, 900, 1, 0)
check(H.Level(squad, now) == 0, "near: a round 900 u wide is not felt")
Fire(them, 2000, 0, 1, 0)
check(H.Level(squad, now) == 0, "near: a round fired away from them is not felt")
Fire(us, -2000, 30, 1, 0)
check(H.Level(squad, now) == 0, "side: their own side's fire is not felt")
Fire(them, -2000, 60, 1, 0)
check(H.Level(squad, now) == 1, "near: a round passing 60 u off is felt")
now = H.HALF
check(math.abs(H.Level(squad, now) - 0.5) < 0.01, "decay: half after HALF seconds")

now = 100
Fire(them, -2000, 60, 1, 0) Fire(them, -2000, -60, 1, 0)
Update(squad)
check(squad.TW_HeatState == "fire" and #alarms >= 1, "state: two rounds close and the squad is under fire and takes cover")
check(said[#said] == "fire", "call: coming under fire is shouted")
check(men[1].TW_ShakeMul == H.Spread(H.Level(squad, now)) and men[1].TW_ShakeMul > 1, "aim: a man under fire shoots worse")
for i = 1, 8 do Fire(them, -2000, 10 * i - 40, 1, 0) end
Update(squad)
check(squad.TW_HeatState == "pinned" and said[#said] == "pinned", "state: a burst pins the squad, and it says so")
check(math.abs(men[1].TW_ShakeMul - H.SPREAD) < 0.01 and men[1].NextShot > now, "aim: a pinned man ducks: worse aim, a late shot")

-- A mate with nobody in sight fires back where the rounds come from.
local back = 0
for _, m in ipairs(men) do if m.TW_SupAt and m.TW_SupUntil > now then back = back + 1 end end
check(back >= 1 and back <= 2, "suppress: one or two men return fire toward the shooter (" .. back .. ")")
check(men[1].TW_SupAt == nil or men[1].TW_SupAt.x < -1000, "suppress: they fire toward where it came from")

-- Kept under fire: one man goes round.
local flanker
for t = 101, 108 do
	now = t
	for i = 1, 3 do Fire(them, -2000, 20 * i - 40, 1, 0) end
	Update(squad)
	for _, m in ipairs(men) do if m.TW_Post and m.TW_Post.Keep == "flank" then flanker = m end end
end
check(flanker ~= nil, "flank: held under fire, a man moves round")
check(flanker and math.abs(flanker.TW_Post.Pos.y) > 300, "flank: to the side of the line of fire")

-- It stops: the number falls, they call it and aim as before.
now = 140
Update(squad)
check(squad.TW_HeatState == nil and said[#said] == "recover", "recover: quiet again, and it is called")
check(men[1].TW_ShakeMul == nil and men[2].TW_SupAt == nil, "recover: aim and return fire end")

for _ = 1, 8 do now = now + 1 C.Run(now, 1) end
check(#C.Waiting == 0 and squad.CascadeHeatDue == nil, "idle: a calm squad has nothing queued")

-- Fire alone runs the whole chain, with nobody calling Update.
local fresh, crew = Squad()
Inf.Squads = { fresh }
for i = 1, 9 do Fire(them, -2000, 10 * i - 50, 1, 0) end
check(#C.Waiting == 1, "chain: a burst queues one step for the squad, not one a round")
for _ = 1, 3 do C.Run(now, 1) end
check(fresh.TW_HeatState == "pinned" and said[#said] == "pinned" and crew[2].NextShot > now, "chain: fire alone pins and shouts")
for _ = 1, 14 do
	now = now + 0.25
	Fire(them, -2000, 20, 1, 0) Fire(them, -2000, -20, 1, 0)
	C.Run(now, 1)
end
local why
for _, record in pairs(C.Records) do
	if record.Key == fresh then
		for _, name in ipairs(record.By) do if name == "flank" then why = C.Why(record.Id) end end
	end
end
check(why and why[1].Kind == "signal" and why[2].Kind == "heat" and why[#why].Kind == "heat.under", "why: a man going round traces back to the fire on them")
for _ = 1, 60 do now = now + 0.25 C.Run(now, 1) end
check(fresh.TW_HeatState == nil and crew[1].TW_ShakeMul == nil and #C.Waiting == 0, "chain: left alone it recovers, and nothing is queued")

-- The same ground holds it for anyone it is against: a second squad standing there feels what the first was sent.
local first, second = Squad(), Squad()
second.Pos = Vector(40, 40, 0)
Inf.Squads = { first, second }
now = now + 60
Fire(them, -2000, 20, 1, 0)
check(math.abs(H.Level(first, now) - 1) < 0.01 and math.abs(H.Level(second, now) - 1) < 0.01, "ground: one round, felt once by each squad on the patch")
local theirs = Squad() theirs.Base = "them"
check(H.Level(theirs, now) == 0, "ground: the side that fired feels nothing")

now = now + 60
H.Level(first, now)
check(next(TW.Signal.Makers.fire) == nil and next(TW.Field.Ch) == nil, "ground: faded signals leave no maker and no channel")

-- The plan's scenes, as far as they go without a game (F1-F4).
local function Scene() local s, m = Squad() Inf.Squads = { s } now = now + 60 return s, m end
check(H.Fear(0) == 1 and H.Fear(H.PIN) == 4 and H.Fear(99) == 4, "fear: 1 calm, 4 at the strength that pins")

local s1 = Scene()
for i = 1, 30 do now = now + 0.08 Fire(them, -1500, 10 * (i % 5), 1, 0) C.Run(now, 1) end
check(s1.TW_HeatState == "pinned", "F1: a magazine just over them pins them")
for _ = 1, 40 do now = now + 0.25 C.Run(now, 1) end
check(s1.TW_HeatState == nil, "F1: calm again within 10 s of it stopping")

local s2 = Scene()
wall = 1200 -- the squad is 2000 along the line: far behind the wall
for i = 1, 30 do Fire(them, -2000, 10 * (i % 5), 1, 0) end
for _ = 1, 3 do C.Run(now, 1) end
check(H.Level(s2, now) == 0 and s2.TW_HeatState == nil and #C.Waiting == 0, "F2: fire that hit a wall in front pins nobody")
wall = 1900
Fire(them, -2000, 0, 1, 0)
check(H.Level(s2, now) == 1, "F2: a hit within reach of them is still felt")
wall = nil

local s3, m3 = Scene()
inSight = false
local window = Vector(-2000, 0, 40)
Fire(them, window.x, window.y, 1, 0)
for _ = 1, 3 do C.Run(now, 1) end
local guess = s3.TW_HeatFrom
check(guess and math.abs(guess:Distance(window) - 0.15 * window:Distance(s3.Pos)) < 1, "F3: unseen, they place the shooter 15% of the range off")
now = now + 0.5
Fire(them, -1500, -40, 1, 0)
for _ = 1, 3 do C.Run(now, 1) end
check(s3.TW_HeatFrom == guess, "F3: the shooter moves unseen and they still fire where they guessed")
inSight = true
now = now + 0.5
Fire(them, -1500, -40, 1, 0)
for _ = 1, 3 do C.Run(now, 1) end
check(s3.TW_HeatFrom.x == -1500 and s3.TW_HeatFrom.y == -40, "F3: once a man sees them, they know")

local function Gun(mm)
	return { Side = "them", Caliber = mm, GetClass = function() return "acf_gun" end, GetPos = function() return Vector(-2000, 0, 40) end,
		GetForward = function() return Vector(1, 0, 0) end }
end
for _, case in ipairs({ { 7.62, 1 }, { 12.7, 12.7 / 7.62 }, { 75, 4 } }) do
	local s4 = Scene()
	local answer = Hooks.ACF_PreFireWeapon(Gun(case[1]))
	check(answer == nil and math.abs(H.Level(s4, now) - case[2]) < 0.01, "F4: a " .. case[1] .. " mm ACF gun is felt by its size, and ACF is told nothing")
end
local s5 = Scene()
Hooks.EntityFireBullets(them, { Src = Vector(-2000, 0, 40), Dir = Vector(1, 0, 0), Damage = 22, Num = 1 })
check(math.abs(H.Level(s5, now) - 22 / 8) < 0.01, "weight: a .357 weighs more than a rifle round")
now = now + 60
Hooks.EntityFireBullets(them, { Src = Vector(-2000, 0, 40), Dir = Vector(1, 0, 0), Damage = 3, Num = 1 })
check(math.abs(H.Level(s5, now) - 0.5) < 0.01, "weight: the lightest still counts half")
local errorsBefore = failed
ErrorNoHalt = function() end
check(pcall(Hooks.ACF_PreFireWeapon, { GetClass = function() error("gone") end }) and failed == errorsBefore, "a broken gun cannot throw out of the hook")
Inf.Squads = { squad }
now = now + 60

-- Hit men count for more; a horde never takes cover.
H.Hurt(squad, Vector(-500, 0, 0), now)
check(H.Level(squad, now) >= H.FIRE, "hurt: a man hit puts the squad under fire at once")
local horde = Squad() horde.Swarm = true
Inf.Squads = { horde }
Fire(them, -2000, 60, 1, 0)
check(H.Level(horde, now) == 0, "horde: feels no fire")

print(string.format("heat_test: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
