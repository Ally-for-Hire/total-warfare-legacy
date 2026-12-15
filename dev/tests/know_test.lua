-- Headless test of what TW knows (lua/tw/sv_know.lua): cells from a made-up navmesh of four areas, run with
-- `luajit dev/tests/know_test.lua` from the addon. Areas 1 and 2 share a cell; 3 is a storey above; 4 is far away.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end
SERVER, TW = true, {}
local function V(x, y, z) return { x = x, y = y, z = z, Unpack = function(s) return s.x, s.y, s.z end, SetUnpacked = function(s, a, b, c) s.x, s.y, s.z = a, b, c end } end
Vector = function(x, y, z) return V(x or 0, y or 0, z or 0) end
local A = {}
local function Area(id, x, y, z) A[id] = { GetID = function() return id end, GetCenter = function() return V(x, y, z) end } return A[id] end
Area(1, 100, 100, 0) Area(2, 300, 300, 0) Area(3, 100, 100, 400) Area(4, 5000, 5000, 0)
local VIS = { [1] = { 3 }, [2] = {}, [3] = { 1 }, [4] = {} } -- 1 sees 3 and 3 sees 1; nobody sees 4
for id, a in pairs(A) do a.GetVisibleAreas = function() local t = {} for _, v in ipairs(VIS[id]) do t[#t + 1] = A[v] end return t end end
navmesh = { IsLoaded = function() return true end, GetAllNavAreas = function() return { A[1], A[2], A[3], A[4] } end,
	GetNavArea = function(p) for _, a in pairs(A) do local c = a:GetCenter() if math.abs(c.x - p.x) < 50 and math.abs(c.y - p.y) < 50 and math.abs(c.z - p.z) < 100 then return a end end end }
local noop = function() end
hook, timer, util, net = { Add = noop }, { Create = noop }, { AddNetworkString = noop }, { Receive = noop }
math.Clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
SysTime, CurTime = os.clock, os.clock
game = { GetMap = function() return "test" end }
include = function(path) dofile("lua/" .. path) end
local K = dofile("lua/tw/sv_know.lua")
K.BuildMap()
local m = K.Map
check(m.N == 3, "know: four areas make three cells (1 and 2 share one)")
while not m.Ready do K.Step() end
local c1, c3, c4 = m.AreaCell[1], m.AreaCell[3], m.AreaCell[4]
check(m.AreaCell[2] == c1, "know: areas in one 512 u square and storey share a cell")
check(K.Sees(c1, c3) and K.Sees(c3, c1), "know: the navmesh's visibility carries over to cells")
check(K.Sees(c1, c1), "know: a cell sees itself")
check(not K.Sees(c1, c4) and not K.Sees(c4, c1), "know: what the navmesh does not see stays unseen")
check(K.CellAt(100, 100, 8) == c1 and K.CellAt(9999, 9999, 0) == nil, "know: a point finds its cell, or none")

-- Level 6, Minds: a side he is hostile to knows him as it knows an enemy side: where it last saw him (the cell he stands
-- in is in what its fighters see), kept when he breaks sight. A side he is not hostile to does not note him.
dofile("lua/tw/sv_know_players.lua")
local function Ply(id, x, y, z) return { UserID = function() return id end, GetPos = function() return V(x, y, z) end } end
local he = Ply(7, 100, 100, 400) -- in cell c3, which the soldier's cell c1 sees
player = { GetHumans = function() return { he } end }
ents = { FindByClass = function() return {} end }
K.Rows.N = 1
K.Rows.Side[1], K.Rows.Cell[1], K.Rows.X[1], K.Rows.Y[1], K.Rows.Z[1] = "combine 1", c1, 100, 100, 0
K.HostileTo = function(ply, side) return side == "combine 1" end
K.SyncObservers(50)
local saw = K.Sides["combine 1"] and K.Sides["combine 1"].Known["player 7"]
check(saw and saw.T == 50 and saw.X == 100 and saw.Z == 400, "minds: a hostile side that sees him knows where he is")
K.Rows.Side[1] = "rebels 2"
K.HostileTo = function() return false end
K.SyncObservers(51)
check(not (K.Sides["rebels 2"] and K.Sides["rebels 2"].Known["player 7"]), "minds: a side he is not hostile to does not note him")
K.Rows.Side[1] = "combine 1"
K.HostileTo = function(ply, side) return side == "combine 1" end
he.GetPos = function() return V(5000, 5000, 0) end -- he breaks sight: cell c4, seen by nobody
K.SyncObservers(60)
saw = K.Sides["combine 1"].Known["player 7"]
check(saw and saw.T == 50 and saw.X == 100, "minds: when he breaks sight they keep where he was, not where he is")

-- A map with no navmesh: the cells come from TW's own walking grid (TW.Nav), and sight from world traces between cell
-- centres within K.GRID_SIGHT. A wall stands between the nodes at x < 500 on either side of y = 1500.
navmesh.GetAllNavAreas, navmesh.GetNavArea = function() return {} end, function() return nil end
TW.Nav = { Ready = false, Count = 0, Pos = {} }
K.BuildMap()
check(K.Map.NoNav and K.Map.Ready and not K.MapStale(), "grid: no navmesh and no grid yet: no cells, nothing to rebuild")
TW.Nav = { Ready = true, Count = 5, Pos = { V(100, 100, 0), V(300, 300, 0), V(2000, 100, 0), V(100, 2000, 0), V(9000, 100, 0) } }
check(K.MapStale(), "grid: once the grid is built the empty map is rebuilt")
MASK_SOLID_BRUSHONLY = 1
util.TraceLine = function(t)
	local a, b = t.start, t.endpos
	local hit = (a.y > 1500 or b.y > 1500) and a.x < 500 and b.x < 500
	if t.output then t.output.Hit = hit end
	return t.output or { Hit = hit }
end
K.BuildMap()
m = K.Map
check(m.Grid and not m.NoNav and m.N == 4, "grid: five nodes make four cells (the first two share one)")
while not m.Ready do K.Step() end
local g1, g3, g4, g5 = K.CellAt(110, 110, 8), K.CellAt(2000, 100, 8), K.CellAt(100, 2000, 8), K.CellAt(9000, 100, 8)
check(g1 and g1 == K.CellAt(300, 300, 8) and K.CellAt(20000, 0, 0) == nil, "grid: a point finds its cell from the grid, or none")
check(K.Sees(g1, g3) and K.Sees(g3, g1) and K.Sees(g3, g4) and K.Sees(g1, g1), "grid: open ground is seen both ways")
check(not K.Sees(g1, g4) and not K.Sees(g4, g1), "grid: a wall hides a cell")
check(not K.Sees(g1, g5) and not K.Sees(g3, g5), "grid: nothing is seen past K.GRID_SIGHT")

-- A navmesh that was never analyzed for visibility (every area sees nothing): sight is traced instead.
for _, a in pairs(A) do a.GetVisibleAreas = function() return {} end end
navmesh.GetAllNavAreas = function() return { A[1], A[2], A[3], A[4] } end
navmesh.GetNavArea = function(p) for _, a in pairs(A) do local c = a:GetCenter() if math.abs(c.x - p.x) < 50 and math.abs(c.y - p.y) < 50 and math.abs(c.z - p.z) < 100 then return a end end end
util.TraceLine = function(t) t.output.Hit = false return t.output end
K.BuildMap()
m = K.Map
while not m.Ready do K.Step() end
local low, high, distant = K.CellAt(100, 100, 0), K.CellAt(100, 100, 400), K.CellAt(5000, 5000, 0)
check(m.Traced and K.Sees(low, high) and K.Sees(high, low), "traced: with no visibility data, open sight is found by traces")
check(not K.Sees(low, distant), "traced: still nothing past K.GRID_SIGHT")

print(("know: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
