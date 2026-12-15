-- Ladders a work carries (TW.Structure.Rails, TW.Ways.SetBuilt, sv_ways_ladders.lua): a thin "ladder" piece up a wall
-- is a rail the soldiers climb like a map's, joined to the live floors while the work stands and gone with it.
return function(check, root)
	local saved = { Vector = Vector, game = game, Job = TW and TW.Job, JobRunning = TW and TW.JobRunning }
	local vm = {}
	vm.__index = vm
	function vm:DistToSqr(b) return (self.x - b.x) ^ 2 + (self.y - b.y) ^ 2 + (self.z - b.z) ^ 2 end
	function vm:Distance(b) return math.sqrt(self:DistToSqr(b)) end
	local function Vec(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vm) end
	Vector = Vec
	game = { GetMap = function() return "ladder_built_test" end }
	TW = TW or {}
	dofile(root .. "lua/tw/sv_structure.lua")
	dofile(root .. "lua/tw/sv_kits.lua")
	dofile(root .. "lua/tw/sv_kits_field.lua")
	dofile(root .. "lua/tw/sv_kits_gen.lua")
	dofile(root .. "lua/tw/sv_ways.lua")
	dofile(root .. "lua/tw/sv_ways_ladders.lua")
	local s, k, w = TW.Structure, TW.Kits, TW.Ways

	-- The pillbox's own ladder piece, as a finished structure at a place and a turn.
	local function Pill(x, y, yaw)
		local bits = {}
		for _, part in ipairs(k.FIELD_MODULES.pill.Parts) do
			bits[#bits + 1] = { X = part.X, Y = part.Y, Z = (part.Z or 0) + part.Box[3] / 2, HX = part.Box[1] / 2, HY = part.Box[2] / 2, HZ = part.Box[3] / 2,
				Stage = part.Stage, HP = 100, Role = part.Role }
		end
		local st = s.New({ Kind = "pill", Cost = 10, X = x, Y = y, Z = 0, Yaw = yaw, Pieces = bits })
		s.Work(st, 1e6)
		return st
	end
	local st = Pill(0, 0, 0)
	local rails = s.Rails(st)
	check(#rails == 1, "built ladder: the pillbox has one ladder piece and so one rail")
	local rail = rails[1]
	check(rail and rail.Head.z - rail.Foot.z == 108 and rail.Head.z - rail.Foot.z > w.MANTLE_MAX, "built ladder: it climbs a roof above a man's mantle (" .. (rail and rail.Head.z - rail.Foot.z or "nil") .. " > " .. w.MANTLE_MAX .. ")")
	check(rail and rail.Foot.x < -74 and rail.Head.x > -74 and rail.Foot.y == 40 and rail.Head.y == 40, "built ladder: the foot is outside the back wall, the head a step in over the roof")
	check(rail and s.PieceAtPoint(st, rail.Head.x, rail.Head.y, rail.Head.z - 1, 0) ~= nil and s.PieceAtPoint(st, rail.Head.x, rail.Head.y, rail.Head.z + 1, 0) == nil,
		"built ladder: the head floor is the top of a piece, with air above it")
	check(rail and s.PieceAtPoint(st, rail.Foot.x, rail.Foot.y, rail.Foot.z + 10, 0) == nil and rail.High.z == rail.Head.z + 4 and rail.Low.z == rail.Foot.z + 4,
		"built ladder: the foot is on open ground and the climb runs from foot to head")
	-- Moved and turned with the structure.
	local turned = Pill(300, -200, 90)
	local moved = s.Rails(turned)[1]
	check(moved and math.abs((moved.Foot.x - 300) - (-(rail.Foot.y - 0))) < 1e-6 and math.abs((moved.Foot.y + 200) - rail.Foot.x) < 1e-6 and moved.Foot.z == rail.Foot.z,
		"built ladder: the rail turns and moves with the structure")
	-- Take the piece away: no rail. A short piece is no ladder.
	local broken = Pill(0, 0, 0)
	for i, p in ipairs(broken.Pieces) do if p.Role == "ladder" then s.Damage(broken, i, 1e9) end end
	check(#s.Rails(broken) == 0, "built ladder: a broken ladder piece gives no rail")
	local short = s.New({ Kind = "x", Cost = 1, X = 0, Y = 0, Z = 0, Pieces = { { X = 0, Y = 0, Z = 4, HX = 4, HY = 4, HZ = 4, Stage = 2 }, { X = 20, Y = 0, Z = 20, HX = 3, HY = 12, HZ = 20, Stage = 2, Role = "ladder" } } })
	s.Work(short, 1e6)
	check(#s.Rails(short) == 0, "built ladder: a piece under 48 tall is no ladder")

	-- The floors: one live graph with the ground floor at the ladder's foot.
	local function Live(x, y, z)
		w.Spacing, w.Count, w.Kinds, w.Adj, w.Pos, w.Col, w.Cols = 48, 1, { 0, 0, 0, 0, 0 }, { {} }, { Vec(x, y, z) }, {}, {}
		w.Cols[w.ColKey(math.floor(x / 48 + 0.5), math.floor(y / 48 + 0.5))] = { 1 }
		w.Ready, w.Source, w.Cache, w.CacheN, w.Built, w.BuiltQueue = true, "test", { x = 1 }, 1, {}, {}
	end
	local function Vecs(r) return { Foot = Vec(r.Foot.x, r.Foot.y, r.Foot.z), Head = Vec(r.Head.x, r.Head.y, r.Head.z), Low = Vec(r.Low.x, r.Low.y, r.Low.z), High = Vec(r.High.x, r.High.y, r.High.z) } end
	local adopted = 0
	w.Adopt = function(g) adopted = adopted + 1 w.Count = g.Count end
	TW.Job = function(_, fn) fn() end
	TW.JobRunning = function() return false end
	Live(rail.Foot.x, rail.Foot.y, rail.Foot.z)
	local owner = {}
	check(w.SetBuilt(owner, { Vecs(rail) }) == 1, "built ladder: a rail is laid")
	check(w.Count == 2 and w.Linked(w, 1, 2) and w.Linked(w, 2, 1) and adopted == 1 and w.Kinds[w.LADDER] == 2,
		"built ladder: the head floor is added and joined both ways, and the graph taken again once")
	local got, up = w.RailFor(w.Pos[2], w.Pos[1])
	check(got ~= nil and up == true, "built ladder: a step to the head from below climbs the built rail")
	got, up = w.RailFor(w.Pos[1], w.Pos[2])
	check(got ~= nil and up == false, "built ladder: a step to the foot from above climbs down it")
	local other = {}
	check(w.SetBuilt(other, { Vecs(rail) }) == 1 and w.Linked(w, 1, 2), "built ladder: a second owner's rail over the same floors is its own")
	w.SetBuilt(owner, nil)
	check(w.Linked(w, 1, 2), "built ladder: one owner's rail going leaves the other's links")
	w.SetBuilt(other, nil)
	check(not w.Linked(w, 1, 2) and not w.Linked(w, 2, 1) and w.Kinds[w.LADDER] == 0 and w.RailFor(w.Pos[2], w.Pos[1]) == nil,
		"built ladder: the last rail gone takes its links and its climb with it")

	-- Hostile rails are refused; the registry is bounded; a graph that is not ready keeps the rail for the build.
	check(w.SetBuilt(owner, { { Foot = Vec(0, 0, 0), Head = Vec(0, 0, 10), Low = Vec(0, 0, 4), High = Vec(0, 0, 14) } }) == 0, "built ladder: a climb under 48 is refused")
	check(w.SetBuilt(owner, { { Foot = Vec(0 / 0, 0, 0), Head = Vec(0, 0, 100), Low = Vec(0, 0, 4), High = Vec(0, 0, 104) } }) == 0 and w.SetBuilt(owner, { "x" }) == 0
		and w.SetBuilt(nil, { Vecs(rail) }) == 0, "built ladder: a rail that is not finite points, or has no owner, is refused")
	local many = {}
	for i = 1, w.BUILT_MAX + 10 do many[i] = Vecs(rail) end
	check(w.SetBuilt(owner, many) == w.BUILT_MAX, "built ladder: no more than " .. w.BUILT_MAX .. " rails at once")
	w.SetBuilt(owner, nil)
	w.Ready = false
	adopted = 0
	check(w.SetBuilt(owner, { Vecs(rail) }) == 1 and adopted == 0 and #w.MapRails() == 1, "built ladder: with no floor map yet the rail waits, and the map's build takes it in")
	w.SetBuilt(owner, nil)
	check(#w.MapRails() == 0, "built ladder: gone from the map's rails with its owner")

	Vector, game, TW.Job, TW.JobRunning = saved.Vector, saved.game, saved.Job, saved.JobRunning
end
