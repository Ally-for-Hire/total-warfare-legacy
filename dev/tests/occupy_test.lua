-- Headless test of what a holding squad does with its time (lua/tw/sv_infantry_occupy.lua): it picks a job by what it
-- lacks, sends one or two men on it, calls what it finds, and drops it all when shot at.
-- `luajit dev/tests/occupy_test.lua` from the addon.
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
CurTime = function() return 0 end
local Inf = TW.Infantry
dofile("lua/tw/sv_infantry_occupy.lua")
local O = Inf.Occupy

-- Needs and the draw: nothing lacking rests, one need alone always wins, shares follow the needs.
local none = O.Needs(0, 0, 0)
local never = true
for r = 0, 0.99, 0.01 do if O.Pick(none, r) then never = false end end
check(never, "pick: a squad that lacks nothing rests")
check(O.Pick({ sweep = 1, improve = 0, scout = 0 }, 0.99) == "sweep", "pick: a lone full need always wins")
check(O.Pick({ sweep = 0.5, improve = 0.5, scout = 0 }, 0.1) == "sweep" and O.Pick({ sweep = 0.5, improve = 0.5, scout = 0 }, 0.9) == "improve", "pick: equal needs split the draw")
check(O.Needs(0, 0, 500).scout == 1 and O.Needs(0, 0, 45).scout == 0.5, "needs: a long time since a look down the enemy's way fills the scout need")

-- A calm holding squad on open ground.
local function Man(x, y, family)
	local m = { x = x, y = y, Sounds = {}, Gestures = 0, Model = family }
	m.GetPos = function() return Vector(m.x, m.y, 0) end
	m.GetModel = function() return m.Model end
	m.GetEnemy = function() return nil end
	m.EmitSound = function(s, name) s.Sounds[#s.Sounds + 1] = name end
	m.Health = function() return 50 end
	return m
end
local function Squad(family)
	local men = { Man(0, 0, family), Man(40, 0, family), Man(0, 40, family), Man(-40, 0, family), Man(0, -40, family) }
	local squad = { Pos = Vector(0, 0, 0), Members = men, Order = { Type = "sweep" }, Base = {} }
	squad.TW_HoldOrder = squad.Order
	return squad, men
end
Inf.SpotAt = function(x, y, z) return { Pos = Vector(x, y, z) } end
TW.ActiveBases = function() return {} end
TW.BasesHostile = function() return false end

local squad, men = Squad("models/player/group03/male_01.mdl")
local function Tick(from, to, sq)
	for t = from, to do
		sq.TW_HoldNow = t
		O.Think(sq, t)
	end
end
Tick(1, O.CALM - 2, squad)
local early = 0
for _, m in ipairs(men) do if m.TW_Post then early = early + 1 end end
check(early == 0, "think: a squad that has just arrived is not sent off at once")
Tick(O.CALM - 1, 120, squad)
local out, keep = 0, 0
for _, m in ipairs(men) do
	if m.TW_Post and m.TW_Post.Keep then keep = keep + 1 end
	if m.TW_Post then out = out + 1 end
end
check(keep >= 1 and keep <= 2, "think: some of a calm squad go on errands, at most half (" .. keep .. ")")
check(keep == out, "think: every errand post is kept through the hold (Keep)")
for _, m in ipairs(men) do
	local p = m.TW_Post
	if p then check(p.Order == squad.TW_HoldOrder and p.Until > 0 and p.Pos:Distance(squad.Pos) < 700, "think: an errand post sits near the squad under its hold order") end
end

-- Arriving marks the ground known, and he calls it.
local errand
for _, m in ipairs(men) do if m.TW_Post and m.TW_Post.Keep then errand = m end end
local pos = errand and errand.TW_Post.Pos
if errand then errand.x, errand.y = pos.x, pos.y end
Tick(121, 123, squad)
local known = 0
for _ in pairs(squad.TW_Occ.Known) do known = known + 1 end
check(known >= 1, "arrive: the ground he reached is marked known")
local spoke = 0
for _, m in ipairs(men) do spoke = spoke + #m.Sounds end
check(spoke >= 1, "arrive: someone called it out")
local citizen = true
for _, m in ipairs(men) do for _, s in ipairs(m.Sounds) do if not s:find("vo/npc/male01/", 1, true) then citizen = false end end end
check(citizen, "talk: a citizen model speaks citizen lines")

-- Shot at: the errands end and the nearest man calls contact, once.
local before = 0
for _, m in ipairs(men) do before = before + #m.Sounds end
squad.Alarm = { Until = 200, At = Vector(300, 0, 0) }
O.Think(squad, 130)
O.Think(squad, 131)
local kept, after = 0, 0
for _, m in ipairs(men) do
	if m.TW_Post and m.TW_Post.Keep then kept = kept + 1 end
	after = after + #m.Sounds
end
check(kept == 0, "alarm: every errand ends the moment the squad is shot at")
check(after == before + 1, "alarm: one call of contact, not one a second (" .. (after - before) .. ")")

-- A squad that is not calm (fighting, a horde, two men) does nothing.
local busy, bmen = Squad("models/combine_soldier.mdl")
bmen[2].GetEnemy = function() return {} end
Tick(1, 200, busy)
local went = 0
for _, m in ipairs(bmen) do if m.TW_Post then went = went + 1 end end
check(went == 0, "calm: a squad in contact starts no errands")
local pair, pmen = Squad("models/combine_soldier.mdl")
pair.Members = { pmen[1], pmen[2] }
Tick(1, 200, pair)
check(not pmen[1].TW_Post and not pmen[2].TW_Post, "calm: two men are not enough to send one off")
local horde = Squad("x") horde.Swarm = true
Tick(1, 200, horde)
check(horde.TW_Occ == nil, "calm: a horde keeps no routine")

-- Men still walking in (far from the squad) are not sent anywhere and do not count toward its three.
local late, lmen = Squad("models/player/group03/male_01.mdl")
for i = 3, 5 do lmen[i].x, lmen[i].y = 3000 + i, 3000 end
Tick(1, 200, late)
local sent = 0
for _, m in ipairs(lmen) do if m.TW_Post then sent = sent + 1 end end
check(sent == 0, "gather: with only two men near the squad's middle nobody is sent (" .. sent .. ")")

-- An errand that ran out is dropped even when the squad is no longer calm, so the man can be sent again.
local gone, gmen = Squad("models/combine_soldier.mdl")
gmen[2].TW_Post = { Keep = "sweep", Until = 5, Pos = Vector(400, 0, 0) }
gmen[3].GetEnemy = function() return {} end
Tick(20, 21, gone)
check(gmen[2].TW_Post == nil, "expiry: a finished errand is cleared while the squad fights")

-- An errand man is told to go, told again if his goal is dropped, and given up on after three tries.
SCHED_FORCED_GO = 1
local walk, wmen = Squad("models/combine_soldier.mdl")
for _, m in ipairs(wmen) do
	m.SetLastPosition = function(s, p) s.TWGoalPos = p end
	m.SetSchedule = function(s) s.Goal = s.TWGoalPos s.Told = (s.Told or 0) + 1 end
end
Tick(1, O.CALM + 2, walk)
local goer
for _, m in ipairs(wmen) do if m.TW_Post then goer = m end end
check(goer and goer.Goal == goer.TW_Post.Pos, "walk: a man sent on an errand is told to go there")
if goer then
	goer.Goal, goer.Told = nil, 0
	Tick(O.CALM + 3, O.CALM + 3, walk)
	check(goer.Told == 1 and goer.Goal ~= nil, "walk: a dropped goal is given again")
	local post = goer.TW_Post
	for t = O.CALM + 4, O.CALM + 8 do goer.Goal = nil Tick(t, t, walk) end
	check(goer.TW_Post ~= post, "walk: no way there, the errand is given up")
end

print(string.format("occupy_test: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
