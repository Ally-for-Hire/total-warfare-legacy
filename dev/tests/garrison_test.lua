-- Headless test of living in the map (lua/tw/sv_ways_ladders.lua, lua/tw/sv_garrison.lua): the map's ladders become
-- rails soldiers climb, raised and sheltered floors become places, and a holding squad mans one and lets it go.
-- `luajit dev/tests/garrison_test.lua` from the addon.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end
SERVER, TW = true, {}
local VM = {}
VM.__index = VM
Vector = function(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VM) end
VM.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VM.__div = function(a, n) return Vector(a.x / n, a.y / n, a.z / n) end
function VM:Add(b) self.x, self.y, self.z = self.x + b.x, self.y + b.y, self.z + b.z end
function VM:DistToSqr(b) return (self.x - b.x) ^ 2 + (self.y - b.y) ^ 2 + (self.z - b.z) ^ 2 end
function VM:Distance(b) return math.sqrt(self:DistToSqr(b)) end
IsValid = function(e) return e ~= nil and not e.Gone end
CurTime = function() return 0 end
timer = { Create = function() end }
game = { GetMap = function() return "test" end }
math.Clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
dofile("lua/tw/sv_ways_ladders.lua")
dofile("lua/tw/sv_garrison.lua")
if io.open("lua/tw/sv_garrison_send.lua") then dofile("lua/tw/sv_garrison_send.lua") end
local W, G = TW.Ways, TW.Garrison

-- gm_marsh's bunker: a ladder leaning from y 960 (ground -128) up to y 1088 (deck 128).
local text = [[{
"maxs.z" "128" "maxs.y" "1088" "maxs.x" "5792" "mins.z" "-112" "mins.y" "960" "mins.x" "5760"
"classname" "info_ladder"
}
{
"classname" "func_useableladder" "point0" "0 0 300" "point1" "0 32 0"
}
{
"classname" "info_ladder" "mins.x" "nan" "maxs.z" "1e99"
}]]
local ladders = W.ParseLadders(text)
check(#ladders == 2, "ladders: both kinds read, the broken one refused")
check(ladders[2].P0[3] == 0 and ladders[2].P1[3] == 300, "ladders: the lower point comes first")
local function Bunker(x, y, top, bottom)
	for _, z in ipairs({ y >= 1088 and 128 or -128, -128 }) do
		if z <= top and z >= bottom then return Vector(x, y, z) end -- as Nav.GridGround: a point
	end
end
local rail = W.LadderRail(ladders[1], Bunker)
check(rail and rail.Foot.y < 960 and rail.Foot.z == -128, "ladders: the foot is on the ground at the low end")
check(rail and rail.Head.y > 1088 and rail.Head.z == 128, "ladders: the head is on the deck at the high end")
check(rail and rail.Low.y < 960 and rail.High.y < 1088 and rail.High.y > rail.Low.y, "ladders: the rail leans with the ladder, a body off it")
check(W.LadderRail(ladders[1], function() return nil end) == nil, "ladders: no floor, no rail")

W.ColKey = function(gx, gy) return gx * 65536 + gy end
W.LADDER = 5
W.Linked = function(g, a, b) for i = 1, #g.Adj[a], 2 do if g.Adj[a][i] == b then return true end end return false end
W.Link = function(g, a, b, k) local adj = g.Adj[a] adj[#adj + 1], adj[#adj + 2] = b, k end
local g = { Spacing = 112, Count = 2, Pos = { Vector(5712, 896, -128), Vector(5824, 1120, 128) }, Adj = { {}, {} }, Col = {}, Cols = {} }
for n, p in ipairs(g.Pos) do g.Cols[W.ColKey(math.floor(p.x / 112 + 0.5), math.floor(p.y / 112 + 0.5))] = { n } end
local joined, missed = W.JoinLadders(g, { rail })
check(joined == 1 and missed == 0 and W.Linked(g, 1, 2) and W.Linked(g, 2, 1), "ladders: the floors at both ends are joined both ways")
W.Rails = { rail }
local got, up = W.RailFor(g.Pos[2], g.Pos[1])
check(got == rail and up == true, "ladders: a step to the head from below goes up the rail")
got, up = W.RailFor(g.Pos[1], g.Pos[2])
check(got == rail and up == false, "ladders: a step to the foot from above goes down it")
local climb = W.RailClimb(rail, true, g.Pos[1], g.Pos[2], 10, 150)
local mid = W.RailAt(climb, 10 + climb.Total / 150 / 2)
check(mid.z > -128 and mid.z < 132 and mid.y < 1088, "ladders: half way he is on the ladder, not inside the wall")
local at, done = W.RailAt(climb, 10 + climb.Total / 150 + 0.1)
check(done and at.y == 1120 and at.z == 132, "ladders: the climb ends on the head floor")

-- Places: a deck of three floors reached only by ladder, a hillside walked onto from many sides.
local pos, adj, mark = {}, {}, {}
for i = 1, 3 do pos[i], adj[i], mark[i] = Vector(i * 112, 0, 128), {}, "high" end
adj[1], adj[2], adj[3] = { 2, 1 }, { 1, 1, 3, 1 }, { 2, 1, 4, 5 }
pos[4], adj[4] = Vector(448, 0, -128), {}
for i = 5, 8 do
	pos[i], adj[i], mark[i] = Vector(i * 112, 900, 0), {}, "high"
	for k = 1, 3 do adj[i][#adj[i] + 1], adj[i][#adj[i] + 2] = 4, 1 end
end
adj[5][7], adj[5][8] = 6, 1
local groups = G.Cluster(pos, adj, 8, mark, 1)
local places = {}
for _, group in ipairs(groups) do if G.IsPlace(group) then places[#places + 1] = group end end
check(#places == 1 and #places[1].Nodes == 3, "places: the deck is one, the hillside is not")
local spots = G.Spots({ Vector(0, 0, 0), Vector(10, 0, 0), Vector(200, 0, 0), Vector(-200, 0, 0) }, Vector(0, 0, 0), 4)
check(#spots == 3 and spots[1].x ~= 0, "places: spots are spread, edges first")

-- Holding: only a squad with a fresh post under its order mans a place, long guns first, half at most, and lets go.
local function Man(weapon, x)
	local m = { WeaponClass = weapon, P = Vector(x, 0, 0) }
	function m:GetPos() return self.P end
	function m:Health() return 100 end
	return m
end
TW.Infantry = { PostRole = function(w) return w end, Heading = function() return 1 end }
local order = { Type = "garrison" }
local squad = { Pos = Vector(), Order = order, Base = {}, Members = { Man("rifle", 0), Man("close", 0), Man("marksman", 0), Man("rifle", 0) } }
squad.TW_HoldNow, squad.TW_HoldOrder = 10, order -- what Inf.HoldGround leaves
check(G.Holding(squad, 10) == order, "hold: a squad whose hold just ran is holding")
check(G.Holding(squad, 20) == nil, "hold: one that moved on since is not, whatever posts it left")
local deck = { Pos = Vector(300, 0, 128), Radius = 100, Size = 8, Ground = -128, Spots = {
	{ Pos = Vector(250, 0, 128), Look = Vector(0, 0, 0) }, { Pos = Vector(380, 0, 128), Look = Vector(900, 0, 0) },
	{ Pos = Vector(300, 120, 128), Look = Vector(300, 900, 0) } } }
G.Places, TW.Infantry.Squads = { deck }, { squad }
G.Think(10)
local up2 = {}
for _, m in ipairs(squad.Members) do if m.TW_Post and m.TW_Post.Perch == deck then up2[#up2 + 1] = m end end
check(#up2 == 2 and squad.Members[3].TW_Post.Perch == deck, "hold: half the squad goes up, the marksman among them")
check(not (squad.Members[2].TW_Post and squad.Members[2].TW_Post.Perch), "hold: the shotgun stays below")
check(#G.Sites() == 0, "forts: nobody there yet, no wall")
for _, m in ipairs(up2) do m.P = m.TW_Post.Pos end
squad.TW_HoldNow = 12
G.Think(12)
local sites = G.Sites()
check(#sites == 1 and sites[1].Pos.z == -128 and G.Sites()[1].Site == sites[1].Site, "forts: a held building is one lasting site on the ground")
G.Think(20)
check(deck.By == squad, "hold: a moment without the hold keeps them up")
-- Inf.HoldGround does not run while the squad is in contact, so the hold's last run goes stale exactly when enemies are
-- about: the place stays manned for as long as the squad keeps the order it holds under.
G.Think(400)
local stillUp = 0
for _, m in ipairs(squad.Members) do if m.TW_Post and m.TW_Post.Perch == deck then stillUp = stillUp + 1 end end
check(deck.By == squad and stillUp == 2, "hold: a squad that keeps its order keeps its men up however long its hold goes unrefreshed")
squad.TW_HoldNow = 400
G.Think(400)
squad.Order = { Type = "attack" }
G.Think(402)
check(deck.By == nil and not squad.Members[3].TW_Post, "hold: a new order brings the men down")
-- a squad with no order holds its standing ground; a standing record left behind by an earlier stop holds nothing once it marches
local stand = { Type = "stand" }
local idle = { Pos = Vector(), Base = {}, Members = { Man("rifle", 0), Man("marksman", 0), Man("rifle", 0), Man("rifle", 0) }, Standing = stand }
idle.TW_HoldNow, idle.TW_HoldOrder = 500, stand
deck.By = nil
G.Places, TW.Infantry.Squads = { deck }, { idle }
G.Think(500)
check(deck.By == idle, "hold: a squad standing with no order mans a place")
G.Think(900)
check(deck.By == idle, "hold: and keeps it while it has no other order")
idle.Order = { Type = "attack" }
G.Think(902)
check(deck.By == nil, "hold: a stale standing record holds nothing once the squad marches")
local gone = { Pos = Vector(), Order = order, Base = {}, Members = { Man("rifle", 0), Man("marksman", 0) } }
gone.TW_HoldNow, gone.TW_HoldOrder = 1000, order
deck.By = nil
G.Places, TW.Infantry.Squads = { deck }, { gone }
G.Think(1000)
check(deck.By == gone, "hold: another squad takes the place")
TW.Infantry.Squads = {}
G.Think(1002)
check(deck.By == nil, "hold: a squad that no longer exists lets the place go")

-- Looking alive (sv_infantry_idle.lua): an idle man turns his head, and faces front again the moment something happens.
MASK_SOLID = 1
dofile("lua/tw/sv_infantry_idle.lua")
local Inf = TW.Infantry
local lad = Man("rifle", 0)
lad.Pose = {}
function lad:LookupPoseParameter(name) return name == "head_yaw" and 0 or name == "head_pitch" and 1 or -1 end
function lad:SetPoseParameter(name, v) self.Pose[name] = v end
function lad:LookupSequence() return -1 end
local mates = { Pos = Vector(100, 0, 0), Members = { lad } }
Inf.Squads = { mates }
math.Rand = function(a, b) return b end
local roll, real = 0, math.random
math.random = function(a, b) if a then return real(a, b) end return roll end
Inf.IdleLife(0)
Inf.IdleLife(20)
check(lad.TW_Idle ~= nil, "life: a man with nothing to do takes something up")
Inf.IdleLife(21)
check(lad.Pose.head_yaw and math.abs(lad.Pose.head_yaw) <= 60 and lad.Pose.head_yaw ~= 0, "life: he turns his head to look")
mates.Alarm = { Until = 100 }
Inf.IdleLife(22)
check(lad.Pose.head_yaw == 0 and lad.TW_Idle == nil, "life: shot at, his head comes back to the front")
math.random = real

-- A tower: a ladder that starts above the ground, up to a platform too small for the floor map's lattice.
local tower = W.LadderRail({ Min = { 0, 0, -24 }, Max = { 16, 56, 598 } }, function(x, y, top, bottom)
	local z = x > 16 and 598 or -96
	if z <= top and z >= bottom then return Vector(x, y, z) end
end)
check(tower and tower.Foot.z == -96 and tower.Head.z == 598, "tower: a ladder starting above the ground still has its foot")
W.AddNode = function(g2, gx, gy, p) local n = #g2.Pos + 1 g2.Pos[n], g2.Adj[n] = p, {} local k = W.ColKey(gx, gy) g2.Cols[k] = g2.Cols[k] or {} table.insert(g2.Cols[k], n) return n end
local low = tower and tower.Foot or Vector()
local g3 = { Spacing = 112, Count = 1, Pos = { low }, Adj = { {} }, Col = {}, Cols = { [W.ColKey(math.floor(low.x / 112 + 0.5), math.floor(low.y / 112 + 0.5))] = { 1 } } }
joined, missed = W.JoinLadders(g3, { tower })
check(joined == 1 and #g3.Pos == 2 and g3.Pos[2].z == 598 and W.Linked(g3, 1, 2), "tower: its platform becomes a floor of the map")
check(G.IsPlace({ Kind = "high", Nodes = { 1 }, Exits = 0, Ladder = true }) and not G.IsPlace({ Kind = "high", Nodes = { 1 }, Exits = 0 }), "tower: one man's platform is a place only where a ladder lands")

-- A room has walls round it; the ground under a deck on stilts has none.
check(G.Walled(function(i) return i <= 5 end) and not G.Walled(function(i) return i == 2 or i == 6 end), "walls: inside needs walls on half the compass, a pair of posts is not a room")

-- Spare squads go to hold places on their own side of the map.
do
	local function Base(x) return { GetPos = function() return Vector(x, 0, 0) end } end
	local ours, theirs = Base(0), Base(20000)
	local function Squad(x, base) return { Base = base or ours, Pos = Vector(x, 0, 0), Members = { 1, 2, 3, 4 } } end
	local near = { Pos = Vector(3000, 0, 300), Ground = 0 }
	local back = { Pos = Vector(-5000, 0, 100), Ground = -20 }
	local enemy = { Pos = Vector(16000, 0, 300), Ground = 0 }
	local a, b, c = Squad(100), Squad(200), Squad(300)
	local squads = { a, b, c }
	TW.ActiveBases = function() return { ours, theirs } end
	TW.BasesHostile = function(x, y) return x ~= y end
	TW.Infantry = { Squads = squads, ForBase = function() return squads end,
		SetOrder = function(squad, order) squad.Order = order end }
	G.Places = { enemy, near, back }
	check(G.Send and G.Send(a) and a.Order.Type == "garrison" and a.Order.Place == near, "send: a spare squad takes the nearest place on its side")
	check(a.Order and a.Order.Pos.z == 0, "send: it walks to the ground under the place")
	local first = a.Order
	check(G.Send and G.Send(a) and a.Order == first, "send: it keeps the place it has")
	check(G.Send and not G.Send(b) and not b.Order, "send: a quarter of a side at most, never less than one")
	for i = 4, 8 do squads[i] = Squad(400) end
	check(G.Send and G.Send(b) and b.Order.Place == back, "send: the next squad takes the next place, never the enemy's side")
	check(G.Send and not G.Send(c), "send: two of eight")
	a.Order, b.Order = nil, nil
	local horde = Squad(100) horde.Swarm = true
	check(G.Send and not G.Send(horde), "send: a horde does not garrison")
	local last = Squad(100) last.Members = { 1, 2 }
	check(G.Send and not G.Send(last), "send: two survivors are not a garrison")
end

print(string.format("garrison_test: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
