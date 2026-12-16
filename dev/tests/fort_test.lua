-- Fortifications (sv_fort.lua): a side's held zones and its bases grow concrete cover, one piece at a time from spare
-- supply, on an arc facing the nearest enemy base with gaps to drive through. Each piece is a low sight blocker
-- (TW.Strike.Block), so hull-down search, infantry cover and vehicle sight all use it.
return function(check, root)
	dofile(root .. "lua/tw/sv_strike.lua")
	dofile(root .. "lua/tw/sv_fort.lua")
	local fValue, sValue = TW.Fort, TW.Strike
	local x1, y1 = fValue.Slot(1, 0, 0, 500, 0)
	check(math.abs(x1 - 500) < 1e-6 and math.abs(y1) < 1e-6, "fort: the first piece stands in the middle of the arc, toward the enemy")
	-- A piece goes up only where a crew member stands to build it: the first free slot in build order with one within
	-- reach, and that member; none within reach builds nothing.
	local free = { { K = 1, X = 0, Y = 0, Z = 0 }, { K = 2, X = 400, Y = 0, Z = 0 }, { K = 3, X = 800, Y = 0, Z = 0 } }
	local k1, who1 = fValue.Builder(free, { Vector(820, 30, 0), Vector(5000, 0, 0) }, 200)
	check(k1 == 3 and who1 == 1, "fort: the piece goes where a crew member stands (" .. tostring(k1) .. ", " .. tostring(who1) .. ")")
	local k2, who2 = fValue.Builder(free, { Vector(820, 0, 0), Vector(390, 0, 0) }, 200)
	check(k2 == 2 and who2 == 2, "fort: of slots with a builder near, the first in build order goes up first")
	check(fValue.Builder(free, { Vector(2000, 0, 0) }, 200) == nil, "fort: no crew member within reach, nothing is built")
	check(fValue.Builder(free, { Vector(0, 0, 400) }, 200) == nil, "fort: a crew member on another floor is not in reach")
	local x2, y2 = fValue.Slot(2, 0, 0, 500, 0)
	local x3, y3 = fValue.Slot(3, 0, 0, 500, 0)
	check(y2 > 0 and y3 < 0 and math.abs(y2 + y3) < 1e-6, "fort: later pieces alternate either side")
	check(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) > fValue.GAP, "fort: pieces leave a gap to drive through")
	check(fValue.Want(0, fValue.PER_CELL, fValue.COST + fValue.RESERVE, 100, 0) and not fValue.Want(0, fValue.PER_CELL, fValue.COST + fValue.RESERVE - 1, 100, 0),
		"fort: a side builds only from supply it can spare")
	check(fValue.Want(0, fValue.PER_CELL, fValue.COST, 100, 0, nil, true) and not fValue.Want(0, fValue.PER_CELL, fValue.COST - 1, 100, 0, nil, true),
		"fort: under threat (the enemy seen, men lost) a side digs in before it saves for vehicles")
	-- A wall is as long as its open ground: the pieces a site can have are its plan's, never more than its cap
	local planned, unplanned = {}, {}
	fValue.Plans[planned] = { Pieces = { {}, {}, {} } }
	check(fValue.Cap(unplanned, 6) == 6 and fValue.Cap(planned, 6) == 3 and fValue.Cap(planned, 2) == 2,
		"fort: a site's pieces are its plan's length, at most its cap, and its cap until it is planned")
	fValue.Plans[planned] = { Pieces = {} }
	check(fValue.Cap(planned, 6) == 0, "fort: a site with no open ground to wall has no pieces to wait for")
	fValue.Plans[planned] = nil
	-- the way a site faces with no lost cell round it: toward the nearest hostile base
	local savedBases, savedHostile = TW.ActiveBases, TW.BasesHostile
	local me, near, far = {}, { GetPos = function() return Vector(0, 3000, 0) end }, { GetPos = function() return Vector(9000, 0, 0) end }
	TW.ActiveBases = function() return { me, far, near } end
	TW.BasesHostile = function(a, b) return a ~= b end
	check(math.abs(fValue.EnemyYaw(me, Vector(0, 0, 0)) - 90) < 1e-6, "fort: a site faces the nearest hostile base")
	TW.ActiveBases = function() return { me } end
	check(fValue.EnemyYaw(me, Vector(0, 0, 0)) == nil, "fort: with no hostile base there is no facing")
	TW.ActiveBases, TW.BasesHostile = savedBases, savedHostile
	local full = { GetUnitCount = function() return 2 end, GetCapNow = function() return 2 end, IsValid = function() return true end }
	local room = { GetUnitCount = function() return 1 end, GetCapNow = function() return 2 end }
	check(fValue.Saving and not fValue.Saving(full) and fValue.Saving(room), "fort: a side at its vehicle cap saves nothing for vehicles, so it digs in")
	-- A site that wants a piece with nobody at its slot posts a dig job (a squad of its side walks there); a stale job
	-- (older than DIG_LIFE) is dropped.
	check(fValue.DigList, "fort: the dig jobs list exists")
	if fValue.DigList then
		local siteA, siteB = {}, {}
		fValue.Digs = { [siteA] = { Owner = full, Pos = Vector(0, 0, 0), Until = 50, Done = true }, [siteB] = { Owner = full, Pos = Vector(9, 0, 0), Until = 150, Done = true } }
		local jobs = fValue.DigList(100)
		check(#jobs == 1 and jobs[1].Pos.x == 9 and jobs[1].Done and fValue.Digs[siteA] == nil, "fort: a live dig job is listed, a stale one dropped")
		local siteC = {}
		fValue.Digs[siteC] = { Owner = full, Pos = Vector(5, 0, 0), Until = 150, Done = true, Manned = true }
		jobs = fValue.DigList(100)
		check(#jobs == 1 and fValue.Digs[siteC] ~= nil, "fort: a manned dig job is kept for its digger but offered to no other squad")
		fValue.Digs = {}
	end
	-- A piece rises only where its whole footprint is clear: a wall rose into a tank parked 85-140 u from the slot's centre
	-- (outside the old sphere test), on the piece's long axis. Footprint: length along the wall's yaw, depth across it.
	local savedEnts = ents
	local phys = { Valid = true }
	local function Thing(lo, hi, extra)
		local e = { Valid = true, WorldSpaceAABB = function() return lo, hi end, GetPhysicsObject = function() return phys end,
			IsPlayer = function() return false end, IsNPC = function() return false end, IsNextBot = function() return false end }
		for k, v in pairs(extra or {}) do e[k] = v end
		return e
	end
	local inBox = {}
	ents = setmetatable({ FindInBox = function() return inBox end }, { __index = savedEnts })
	inBox = { Thing(Vector(80, -20, 10), Vector(140, 20, 60)) }
	check(fValue.Occupied(0, 0, 0, 0, 200, 30), "fort: a vehicle part at the end of a long piece blocks it")
	check(not fValue.Occupied(0, 0, 0, 90, 200, 30), "fort: the same part beside a piece turned across it does not")
	inBox = { Thing(Vector(80, -20, 10), Vector(140, 20, 60), { TW_Fort = true }) }
	check(not fValue.Occupied(0, 0, 0, 0, 200, 30), "fort: another fort piece does not block")
	inBox = { Thing(Vector(-20, 30, 10), Vector(20, 60, 60)) }
	check(not fValue.Occupied(0, 0, 0, 0, 200, 30), "fort: a thing past the piece's depth does not block")
	ents = savedEnts
	check(not fValue.Want(fValue.PER_CELL, fValue.PER_CELL, 9999, 100, 0) and not fValue.Want(0, fValue.PER_CELL, 9999, 100, 200), "fort: up to its cap, one piece per interval")
	-- The wall plan (owner: "buildings and fortifications should always be connected to eachother and actual walls")
	local len = 100
	local function Flat() return 0 end
	local function Open() return false end
	local function Joined(pieces) -- every piece but the first on each side of the gate meets one built before it
		local seen = {}
		for i = 1, #pieces do
			local side = pieces[i].Deg < 0
			local near = not seen[side]
			seen[side] = true
			for j = 1, i - 1 do
				if math.sqrt((pieces[i].X - pieces[j].X) ^ 2 + (pieces[i].Y - pieces[j].Y) ^ 2) <= len * 1.02 then near = true break end
			end
			if not near then return false end
		end
		return true
	end
	local flat = fValue.PlanWall(0, 0, 0, 450, 0, len, Flat, Open)
	-- gm_genesis: a 180 u gate for a 158 u howitzer. The gate is the owner's vehicles' way out.
	local left, right = math.huge, -math.huge
	for _, piece in ipairs(flat) do
		for _, side in ipairs({ -1, 1 }) do
			local y = piece.Y + side * math.sin(math.rad(piece.Yaw)) * len / 2
			if y > 0 then left = math.min(left, y) else right = math.max(right, y) end
		end
	end
	check(left - right >= 320, "fort wall: the gate lets the widest hulls out with room each side (" .. math.floor(left - right) .. ")")
	check(#flat >= 8, "fort wall: open flat ground gets a long wall (" .. #flat .. " pieces)")
	check(Joined(flat), "fort wall: built from the middle outward, each new piece joins one already standing")
	local byDeg = {}
	for _, piece in ipairs(flat) do byDeg[#byDeg + 1] = piece end
	table.sort(byDeg, function(a, b) return a.Deg < b.Deg end)
	local tight = true
	local gateWidth
	for i = 2, #byDeg do
		local gap = math.sqrt((byDeg[i].X - byDeg[i - 1].X) ^ 2 + (byDeg[i].Y - byDeg[i - 1].Y) ^ 2)
		if byDeg[i].Deg > 0 and byDeg[i - 1].Deg < 0 then gateWidth = gap - len
		elseif gap > len or gap < len * 0.8 then tight = false end
	end
	check(tight, "fort wall: neighbours meet end to end, no gaps and no pile-ups")
	check(gateWidth and gateWidth >= fValue.WALL_GATE * 0.8 and gateWidth <= fValue.WALL_GATE * 2.5,
		"fort wall: a gate is left in the middle for the side's own troops (" .. tostring(gateWidth) .. ")")
	check(math.abs(flat[1].Deg) < math.deg((fValue.WALL_GATE + len) / 2 / 450) + fValue.WALL_STEP + 0.5 and math.abs(flat[1].Yaw - 90 - flat[1].Deg) < 5, "fort wall: the first piece is a gatepost facing the enemy, running across his approach")
	local function Apart(p, q) return math.sqrt((p.X - q.X) ^ 2 + (p.Y - q.Y) ^ 2) end
	check(flat[1].Deg * flat[2].Deg > 0 and Apart(flat[1], flat[2]) <= len * 1.02, "fort wall: the first two pieces up are joined, not two lone gateposts")
	check(flat[3].Deg * flat[1].Deg < 0 and math.abs(flat[1].Deg + flat[3].Deg) < 2 and flat[3].Deg * flat[4].Deg > 0 and Apart(flat[3], flat[4]) <= len * 1.02,
		"fort wall: then a joined pair at the other gatepost")
	-- A building closes everything past 20 degrees: the wall ends against it
	local function Building(a, b) return math.deg(math.atan2(b.y - a.y, b.x - a.x)) > 20 and a.x == 0 end
	local walled = fValue.PlanWall(0, 0, 0, 450, 0, len, Flat, Building)
	local past = false
	for _, piece in ipairs(walled) do if piece.Deg > 22 then past = true end end
	check(#walled > 0 and not past and #walled < #flat, "fort wall: where a building already closes the way, no wall is built behind it")
	-- Water on one side, a cliff step on the other
	local function Wet(x, y) if y < -150 then return nil end return 0 end
	local dry = fValue.PlanWall(0, 0, 0, 450, 0, len, Wet, Open)
	local wetPiece = false
	for _, piece in ipairs(dry) do if piece.Y < -150 then wetPiece = true end end
	check(#dry > 0 and not wetPiece, "fort wall: nothing is built in water")
	local function Cliff(x, y) return y > 100 and 200 or 0 end
	local cliff = fValue.PlanWall(0, 0, 0, 450, 0, len, Cliff, Open)
	local straddle = false
	for _, piece in ipairs(cliff) do if piece.Z > 10 and piece.Z < 190 then straddle = true end end
	check(#cliff > 0 and not straddle, "fort wall: a cliff step breaks the wall, no piece hangs over it")
	-- Higher ground just beyond the radius: the wall takes the crest
	local function Ridge(x, y) return math.sqrt(x * x + y * y) > 480 and 40 or 0 end
	local crest = fValue.PlanWall(0, 0, 0, 450, 0, len, Ridge, Open)
	check(#crest > 0 and crest[1].Z >= 39 and math.sqrt(crest[1].X ^ 2 + crest[1].Y ^ 2) > 480, "fort wall: it is built on the crest when higher ground is near")
	check(#fValue.PlanWall(0, 0, 0, 450, 0, len, Flat, function() return true end) == 0, "fort wall: a site the world already encloses builds none")
	-- Open ground only in a window of Span degrees around 40 (an alley between buildings): too short for two pieces,
	-- no wall at all; long enough, a wall of at least two joined pieces.
	local function Window(span) return function(x, y) return math.abs(math.deg(math.atan2(y, x)) - 40) <= span / 2 and 0 or nil end end
	check(#fValue.PlanWall(0, 0, 0, 450, 0, len, Window(14), Open) == 0, "fort wall: a gap too short for two pieces gets no lone piece")
	local alley = fValue.PlanWall(0, 0, 0, 450, 0, len, Window(40), Open)
	check(#alley >= fValue.WALL_MIN and Joined(alley), "fort wall: a gap long enough gets a wall of joined pieces (" .. #alley .. ")")

	-- Real extents: a Combine barricade's floor plate makes it deeper (X 142) than its shield is wide (Y 129); its wall
	-- still runs along Y. A bar four times longer along X is laid along X.
	local savedEnts = ents
	local boxes = { ["plate.mdl"] = { Vector(-71, -64, -31), Vector(71, 65, 101) }, ["bar.mdl"] = { Vector(-80, -10, 0), Vector(80, 10, 40) } }
	ents = { Create = function()
		local model
		return { IsValid = function() return true end, SetModel = function(_, m) model = m end, OBBMins = function() return boxes[model][1] end,
			OBBMaxs = function() return boxes[model][2] end, Remove = function() end }
	end }
	_G.IsValid = _G.IsValid or function(v) return v ~= nil end
	local plateLen, plateTurn = fValue.ModelSpan("plate.mdl")
	local barLen, barTurn = fValue.ModelSpan("bar.mdl")
	ents = savedEnts
	check(plateLen == 129 and plateTurn == -90, "fort wall: a barricade with a floor plate runs along its shield, not its plate")
	check(barLen == 160 and barTurn == 0, "fort wall: a long bar along X is laid along X")
	fValue.Spans["short.mdl"], fValue.Spans["long.mdl"], fValue.Spans["mid.mdl"] = { 37, -90 }, { 113, -90 }, { 65, 0 }
	local walls = { Cover = { "short.mdl", "long.mdl", "mid.mdl" } }
	check(fValue.WallModel(walls) == "long.mdl", "fort wall: built from the kind's longest piece, not a row of sawhorses")
	check(fValue.WallModel(walls, function(m) return m ~= "long.mdl" end) == "mid.mdl" and fValue.WallModel(nil) == fValue.MODEL,
		"fort wall: the longest installed piece, else the plain barrier")
	-- Every fort pass picks each site's wall model: whether a cover model is installed is asked of the engine once per
	-- model, not on every pass for every site.
	local savedUtil, asked = util, {}
	util = setmetatable({ IsValidModel = function(m) asked[m] = (asked[m] or 0) + 1 return m ~= "long.mdl" end }, { __index = savedUtil })
	local picks = {}
	for pass = 1, 5 do picks[pass] = fValue.WallModel(walls, fValue.Installed) end
	util = savedUtil
	check(picks[1] == "mid.mdl" and picks[5] == "mid.mdl", "fort wall: a model the engine says is not installed is passed over (" .. tostring(picks[1]) .. ")")
	check(asked["long.mdl"] == 1 and asked["mid.mdl"] == 1 and asked["short.mdl"] == 1,
		"fort wall: each cover model is asked IsValidModel once over five passes (long " .. tostring(asked["long.mdl"]) .. ")")
	-- Set down on the slope (owner: "the barriers being partly underground in the corners due to the slope")
	local seat, rise, tilt = fValue.Footing(100, 0, 0, 100, 20, 0, function() return 5 end)
	check(seat == 5 and rise == 0 and tilt == 0, "fort footing: on flat ground a piece stands level on it")
	seat, rise, tilt = fValue.Footing(100, 0, 0, 100, 20, 0, function(x) return x * 0.2 end)
	check(math.abs(seat - 20) < 1e-6 and math.abs(rise - 20) < 1e-6 and math.abs(tilt) < 1e-6,
		"fort footing: on a slope along the wall it rises end to end with the ground, its centre on the ground")
	seat, rise, tilt = fValue.Footing(100, 0, 0, 100, 20, 0, function(_, y) return y * 0.5 end)
	check(math.abs(rise) < 1e-6 and math.abs(tilt - 10) < 1e-6, "fort footing: a slope across the wall leans it face to face")
	check(fValue.Footing(100, 0, 0, 100, 20, 0, function(x) return x < 80 and 0 or nil end) == nil, "fort footing: an end over water: it stands level")
	check(fValue.Footing(100, 0, 0, 100, 20, 0, function(_, y) return y > 0 and 16 or 0 end) == nil, "fort footing: a kerb under one face is no slope: it stands level")
	check(fValue.Footing(100, 0, 0, 100, 20, 0, function(x) return x * 0.8 end) == nil, "fort footing: ground too steep to lean on: it stands level")
	local kit = { Cover = { "a.mdl", "b.mdl" } }
	check(fValue.CoverModel(kit, 1) == "a.mdl" and fValue.CoverModel(kit, 2) == "b.mdl" and fValue.CoverModel(kit, 3) == "a.mdl", "fort: a kind's cover models take turns along the wall")
	check(fValue.CoverModel(nil, 1) == fValue.MODEL and fValue.CoverModel({}, 2) == fValue.MODEL, "fort: a kind without cover builds the plain barrier")
	check(fValue.CoverModel(kit, 1, function(m) return m ~= "a.mdl" end) == fValue.MODEL, "fort: a cover model that is not installed falls back to the plain barrier")

	sValue.Screens = {}
	local piece = { Valid = true }
	sValue.Block(0, 0, 20, fValue.BLOCK_R, piece)
	check(sValue.Blocks(Vector(-80, 0, 40), Vector(3000, 0, 40), 1), "fort: a hull behind a piece is hidden from the enemy")
	check(not sValue.Blocks(Vector(-80, 0, 100), Vector(3000, 0, 100), 1), "fort: a gun above it still sees over")
	piece.Valid = false
	check(not sValue.Blocks(Vector(-80, 0, 40), Vector(3000, 0, 40), 1) and #sValue.Screens == 0, "fort: a destroyed piece stops covering")

	local function Src(f) local h = io.open(root .. f, "rb") local s = h:read("*a") h:close() return s end
	check(Src("lua/tw/sv_unit_tactics.lua"):find("Strike.Blocks", 1, true) and Src("lua/tw/sv_infantry_cover.lua"):find("Strike.Blocks", 1, true),
		"fort: hull-down search and infantry cover count placed cover")
	sValue.Screens = {}
	-- Blasts wreck cover: every barrier within BREAK_R of a TW explosion sinks away.
	local function Piece(x) return { Valid = true, GetPos = function() return Vector(x, 0, 0) end, SetNW2Bool = function() end } end
	local near1, near2, far = Piece(50), Piece(-120), Piece(900)
	for _, piece in ipairs({ near1, far, near2 }) do TW.Works.Add("cover", piece, {}, nil) end
	local hit = TW.Works.Near(Vector(0, 0, 0), TW.Works.Kinds.cover.Radius, "cover")
	check(#hit == 2 and hit[1].Ent == near1 and hit[2].Ent == near2, "fort: a blast reaches the barriers within reach, not the rest")
	for _, piece in ipairs({ near1, far, near2 }) do TW.Works.Lose(piece, "retired") end
	local h = io.open(root .. "lua/tw/sv_strike.lua", "rb") local strike = h:read("*a") h:close()
	local _, wreckCalls = strike:gsub("Works%.Wreck%(", "")
	check(strike:find("TW.Works.Wreck(pos)", 1, true) and wreckCalls == 1 and TW.Fort.Wreck == nil and not strike:find("Fort.Wreck", 1, true)
		and not strike:find("Emplace.Wreck", 1, true), "fort: every TW explosion wrecks works through one call to the works")
	-- A wrecked piece stays frozen (no loose prop), stops covering at once and sinks away on its timer.
	local realTimer, realEffect, realUtilEffect, realStrike, realPieces = timer, EffectData, util.Effect, TW.Strike, fValue.Pieces
	local ticks, motion, removed = {}, false, false
	timer = { Create = function(_, _, _, fn) ticks[#ticks + 1] = fn end, Remove = function() end, Simple = function() end }
	EffectData = function() return { SetOrigin = function() end, SetScale = function() end } end
	util.Effect = function() end
	local ph = { EnableMotion = function(_, on) motion = on end, ApplyForceCenter = function() error("thrown") end }
	ph.IsValid = function() return true end
	local at, wreck = Vector(40, 0, 0), {}
	function wreck:IsValid() return not removed end
	wreck.Valid = true
	function wreck:GetPos() return at end
	function wreck:SetPos(p) at = p end
	function wreck:GetAngles() return Angle(0, 0, 0) end
	function wreck:SetAngles() end
	function wreck:OBBMins() return Vector(-10, -50, 0) end
	function wreck:OBBMaxs() return Vector(10, 50, 40) end
	function wreck:GetPhysicsObject() return ph end
	function wreck:SetNW2Bool() end
	function wreck:EntIndex() return 7 end
	function wreck:Remove() removed = true end
	TW.Strike = { Screens = { { Ent = wreck, Until = math.huge }, { Ent = {}, Until = math.huge } } }
	fValue.Pieces = { [{}] = { wreck } }
	TW.Works.Add("cover", wreck, {}, nil)
	TW.Works.Wreck(Vector(0, 0, 0))
	check(motion == false and wreck.TW_Wrecked, "fort: a wrecked piece stays frozen, never thrown loose")
	check(TW.Strike.Screens[1].Until == 0 and TW.Strike.Screens[2].Until == math.huge, "fort: a wrecked piece stops covering at once, the others stand")
	local oldCurTime = CurTime
	CurTime = function() return oldCurTime() + fValue.WRECK_LIFE + 1 end
	if ticks[1] then ticks[1]() end
	CurTime = oldCurTime
	check(removed and at.z < -40, "fort: a wrecked piece sinks out of sight and goes")
	-- cover and mines are works (sv_works.lua): a blast reaches cover through the registry, a retired piece leaves it
	local works = TW.Works
	check(works.Kinds.cover and works.Kinds.cover.Radius == fValue.BREAK_R and works.Kinds.mine == nil,
		"fort: cover is a work a blast wrecks within BREAK_R; a mine is not")
	local struck = setmetatable({ Valid = true, TW_Wrecked = false }, { __index = wreck })
	works.Add("cover", struck, {}, nil)
	works.Wreck(Vector(0, 0, 0))
	check(struck.TW_Wrecked == true and works.ByEnt[struck] == nil, "fort: a blast through the works takes cover down")
	local retiredWhy
	hook.Add("TW_WorkLost", "fort_test", function(_, why) retiredWhy = why end)
	local stray = setmetatable({ Valid = true, TW_Wrecked = false }, { __index = wreck })
	works.Add("cover", stray, {}, nil)
	fValue.Retire(stray, Vector(0, 0, 0))
	check(works.ByEnt[stray] == nil and retiredWhy == "retired", "fort: a piece its builder takes down leaves the works as retired")
	hook.Remove("TW_WorkLost", "fort_test")
	local fortSrc = io.open(root .. "lua/tw/sv_fort.lua", "rb"):read("*a")
	check(fortSrc:find('Works.Add("cover", ent', 1, true) and fortSrc:find('Works.Add("mine", ent', 1, true) and not fortSrc:find('SetNW2Bool("TW_Fort"', 1, true),
		"fort: cover and mines register as works; the works own the war map flag")
	timer, EffectData, util.Effect, TW.Strike, fValue.Pieces = realTimer, realEffect, realUtilEffect, realStrike, realPieces
	-- A wall stuck at one piece (crew gone, cell dropped) is a stray: it goes once STRAY_AFTER has passed since it rose.
	local function Built(t) return { IsValid = function() return true end, TW_Built = t } end
	local lone, pairA, pairB, fresh = Built(0), Built(0), Built(0), Built(100)
	_G.IsValid = _G.IsValid or function(e) return e ~= nil and (not e.IsValid or e:IsValid()) end
	local strays = fValue.Strays({ [{}] = { lone }, [{}] = { pairA, pairB }, [{}] = { fresh } }, 100 + fValue.STRAY_AFTER - 1)
	check(#strays == 1 and strays[1] == lone, "fort: a wall left at one piece goes after a while; a joined wall and a new piece stay")
	-- Engineers (BF6): a friendly squad inside a site is its work crew; cover goes up faster and rises out of the ground.
	local ours, ally, foe = {}, {}, {}
	local function Hostile(x, y) return x ~= y and not ((x == ours and y == ally) or (x == ally and y == ours)) end
	local function Sq(x, base) return { Pos = Vector(x, 0, 0), Base = base, Members = { 1 } } end
	check(TW.Fort.Crew({ Sq(50, foe), Sq(900, ours) }, ours, Vector(0, 0, 0), 300, Hostile) == nil, "engineers: no friendly squad on site, no crew")
	local crew = Sq(100, ally)
	check(TW.Fort.Crew({ Sq(50, foe), crew }, ours, Vector(0, 0, 0), 300, Hostile) == crew, "engineers: an allied squad on site is the crew")
	local walking = Sq(100, ally)
	walking.Bailed = true
	check(TW.Fort.Crew({ walking }, ours, Vector(0, 0, 0), 300, Hostile) == nil, "engineers: prisoners and crews walking home build nothing and defuse nothing")
	-- When cover is carried, a squad none of whose men can carry it (a launcher team) is no crew: the site still calls
	-- diggers, and the next squad on site with a man who can carry is its crew.
	local launchers, rifles = Sq(60, ours), Sq(120, ours)
	launchers.Members, rifles.Members = { { Launcher = true } }, { { Launcher = true }, {} }
	local function CanCarry(man) return not man.Launcher end
	check(TW.Fort.Crew({ launchers, rifles }, ours, Vector(0, 0, 0), 300, Hostile, CanCarry) == rifles
		and TW.Fort.Crew({ launchers }, ours, Vector(0, 0, 0), 300, Hostile, CanCarry) == nil
		and TW.Fort.Crew({ launchers }, ours, Vector(0, 0, 0), 300, Hostile) == launchers, "engineers: a squad that cannot carry its cover is no crew where cover is carried")
	local fsrc = io.open(root .. "lua/tw/sv_fort.lua", "rb") local ftext = fsrc:read("*a") fsrc:close()
	check(ftext:find("F.Crew(TW.Infantry.Squads or {}, owner, pos, radius + 300, TW.BasesHostile, haul and haul.Able)", 1, true), "engineers: a site's crew is a squad that can carry when cover is carried")
	check(ftext:find("if not crew then Dig(site, owner, Vector(pos.x, pos.y, pos.z), now) return end", 1, true) and not ftext:find("F.Every", 1, true), "engineers: cover only goes up where a squad is on site to build it")
	local src = io.open(root .. "lua/tw/sv_fort.lua", "rb") local fs = src:read("*a") src:close()
	check(fs:find("RISE", 1, true) and fs:find("util.Effect", 1, true), "engineers: cover rises out of the ground in dust")
	-- Minefields: crews bury AT mines on the approach once a zone's cover is complete; a hostile vehicle over one sets it off.
	local mines = { { Base = ours, X = 0, Y = 0, Z = 0 }, { Base = ours, X = 1000, Y = 0, Z = 0 } }
	check(TW.Fort.Tripped(mines, 1050, 20, 0, foe, TW.Fort.MINE_R, Hostile) == 2, "mines: a hostile vehicle over a mine sets it off")
	check(TW.Fort.Tripped(mines, 1050, 20, 0, ally, TW.Fort.MINE_R, Hostile) == nil, "mines: friendly and allied vehicles pass safely")
	check(TW.Fort.Tripped(mines, 500, 0, 0, foe, TW.Fort.MINE_R, Hostile) == nil, "mines: a vehicle between mines is safe")
	check(TW.Fort.Tripped(mines, 0, 0, 400, foe, TW.Fort.MINE_R, Hostile) == nil, "mines: a vehicle on a bridge above is safe")
	check(TW.Fort.Want(0, TW.Fort.MINES, TW.Fort.MINE_COST + TW.Fort.RESERVE, 100, 0, TW.Fort.MINE_COST)
		and not TW.Fort.Want(0, TW.Fort.MINES, TW.Fort.MINE_COST + TW.Fort.RESERVE - 1, 100, 0, TW.Fort.MINE_COST), "mines: laid only from supply a side can spare")
	check(ftext:find("TW_Mine", 1, true) and ftext:find("COLLISION_GROUP_DEBRIS", 1, true), "mines: real props vehicles drive over")
	-- A blown mine marks its field: hostile routes steer around the spot for KNOWN_LIFE s; the layer's own side does not care.
	local known = { { X = 100, Y = 0, Base = ours, Until = 50 }, { X = 900, Y = 0, Base = ours, Until = 5 } }
	local av = {}
	TW.Fort.MineAvoid(known, foe, av, 10, Hostile)
	check(#av == 1 and av[1][1].x == 100 and av[1][4] == true and av[1][2] == TW.Fort.KNOWN_R ^ 2, "mines: a hostile route avoids a fresh blast spot, not an old one")
	av = {}
	TW.Fort.MineAvoid(known, ally, av, 10, Hostile)
	check(#av == 0, "mines: the laying side's routes ignore its own fields")
	check(io.open(root .. "lua/tw/sv_unit_route.lua", "rb"):read("*a"):find("Fort.MineAvoid", 1, true), "mines: vehicle routes use known minefields")
	-- Counterplay: a hostile squad on a mine defuses it; shooting one sets it off where it lies.
	local mine = { Base = ours, X = 0, Y = 0, Z = 0 }
	local sapper = Sq(150, foe)
	check(TW.Fort.Sapper({ Sq(100, ally), sapper }, mine, Hostile) == sapper, "mines: a hostile squad on a mine is its sapper")
	check(TW.Fort.Sapper({ Sq(100, ally), Sq(900, foe) }, mine, Hostile) == nil, "mines: friendly squads and distant foes do not defuse")
	local f2 = io.open(root .. "lua/tw/sv_fort.lua", "rb") local ft2 = f2:read("*a") f2:close()
	check(ft2:find('"EntityTakeDamage", "TW_Mines"', 1, true), "mines: shooting a mine sets it off")
	-- Players lay mines too: on the ground within reach, from their side's supply, up to PLAYER_MINES each.
	local F = TW.Fort
	check(F.CanPlace(100, true, F.MINE_COST, 0) == true, "mines: a player buries one on the ground at their feet")
	check(select(2, F.CanPlace(F.PLACE_R + 1, true, 999, 0)):find("closer"), "mines: not out of reach")
	check(select(2, F.CanPlace(100, false, 999, 0)):find("ground"), "mines: only on the ground")
	check(select(2, F.CanPlace(100, true, F.MINE_COST - 1, 0)):find("supply"), "mines: paid from the side's supply")
	check(select(2, F.CanPlace(100, true, 999, F.PLAYER_MINES)):find("already"), "mines: a few per player")
	check(Src("lua/tw/sv_fort.lua"):find("TW.Boom(pos, F.MINE_FILLER, IsValid(m.Ply) and m.Ply or nil)", 1, true), "mines: a player's mine credits its kills to them")
	check(ft2:find('"tw_mine"', 1, true) and dofile(root .. "dev/tests/menu_source.lua")(root):find('"tw_mine"', 1, true), "mines: tw_mine and a menu button")
	-- A war's cover goes with it: when a base or zone is removed (war end, a zone regenerated), its pieces are removed
	-- too instead of standing on the map into the next war.
	local gone = 0
	local site, piece = { Valid = true }, { Valid = true, Remove = function() gone = gone + 1 end }
	fValue.Pieces[site] = { piece }
	check(fValue.SiteRemoved ~= nil, "fort: a removed site is handled")
	if fValue.SiteRemoved then fValue.SiteRemoved(site) end
	check(gone == 1 and fValue.Pieces[site] == nil, "fort: a removed base or zone takes its cover with it")
	-- A removed base also takes what it dug elsewhere: its cover on the cells (tagged with their builder) and its mines;
	-- another side's pieces and mines stay.
	do
		local base, other = { Valid = true }, { Valid = true }
		local cell = { Valid = true }
		local removed = {}
		local function P(owner, name) return { Valid = true, TW_FortOwner = owner, Remove = function() removed[name] = true end } end
		fValue.Pieces[cell] = { P(base, "mine1"), P(other, "theirs"), P(base, "mine2") }
		local savedMines = fValue.Mines
		fValue.Mines = { { Ent = P(base, "mineA"), Base = base }, { Ent = P(other, "mineB"), Base = other } }
		fValue.BaseRemoved(base)
		check(removed.mine1 and removed.mine2 and not removed.theirs and #fValue.Pieces[cell] == 1 and removed.mineA and not removed.mineB
			and #fValue.Mines == 1 and fValue.Mines[1].Base == other,
			"fort: a removed base takes its cell cover and mines with it, and leaves another side's")
		fValue.Pieces[cell], fValue.Mines = nil, savedMines
	end
	-- A dead player digs no mine (the trace and the distance check would run from the death camera).
	do
		local sPB = TW.PlayerBase
		TW.PlayerBase = function() return { Valid = true, GetPoints = function() return 1e6 end } end
		local dead = { Valid = true, Alive = function() return false end, InVehicle = function() return false end }
		local ok, why = fValue.PlayerMine(dead)
		check(ok == false and type(why) == "string", "mines: a dead player cannot bury one (" .. tostring(why) .. ")")
		TW.PlayerBase = sPB
	end
end
