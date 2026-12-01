-- Fortifications (sv_fort.lua): a side's held zones and its bases grow concrete cover, one piece at a time from spare
-- supply, on an arc facing the nearest enemy base with gaps to drive through. Each piece is a low sight blocker
-- (TW.Strike.Block), so hull-down search, infantry cover and vehicle sight all use it.
return function(check, root)
	dofile(root .. "lua/tw/sv_strike.lua")
	dofile(root .. "lua/tw/sv_fort.lua")
	local fValue, sValue = TW.Fort, TW.Strike
	local x1, y1 = fValue.Slot(1, 0, 0, 500, 0)
	check(math.abs(x1 - 500) < 1e-6 and math.abs(y1) < 1e-6, "fort: the first piece stands in the middle of the arc, toward the enemy")
	local x2, y2 = fValue.Slot(2, 0, 0, 500, 0)
	local x3, y3 = fValue.Slot(3, 0, 0, 500, 0)
	check(y2 > 0 and y3 < 0 and math.abs(y2 + y3) < 1e-6, "fort: later pieces alternate either side")
	check(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) > fValue.GAP, "fort: pieces leave a gap to drive through")
	check(fValue.Want(0, fValue.PER_CELL, fValue.COST + fValue.RESERVE, 100, 0) and not fValue.Want(0, fValue.PER_CELL, fValue.COST + fValue.RESERVE - 1, 100, 0),
		"fort: a side builds only from supply it can spare")
	check(not fValue.Want(fValue.PER_CELL, fValue.PER_CELL, 9999, 100, 0) and not fValue.Want(0, fValue.PER_CELL, 9999, 100, 200), "fort: up to its cap, one piece per interval")
	-- The wall plan (owner: "buildings and fortifications should always be connected to eachother and actual walls")
	local len = 100
	local function Flat() return 0 end
	local function Open() return false end
	local function Joined(pieces) -- every piece after the two gateposts meets one built before it on its side
		for i = 2, #pieces do
			local near = i == 2 and pieces[1].Deg * pieces[2].Deg < 0
			for j = 1, i - 1 do
				if math.sqrt((pieces[i].X - pieces[j].X) ^ 2 + (pieces[i].Y - pieces[j].Y) ^ 2) <= len * 1.02 then near = true break end
			end
			if not near then return false end
		end
		return true
	end
	local flat = fValue.PlanWall(0, 0, 0, 450, 0, len, Flat, Open)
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
	check(math.abs(flat[1].Deg) < 20 and math.abs(flat[1].Deg + flat[2].Deg) < 2 and math.abs(flat[1].Yaw - 90 - flat[1].Deg) < 5, "fort wall: the first two pieces are matching gateposts facing the enemy, running across his approach")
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
	-- Set down on the slope (owner: "the barriers being partly underground in the corners due to the slope")
	local seat, rise, tilt = fValue.Footing(100, 0, 0, 100, 20, 0, function() return 5 end)
	check(seat == 5 and rise == 0 and tilt == 0, "fort footing: on flat ground a piece stands level on it")
	seat, rise, tilt = fValue.Footing(100, 0, 0, 100, 20, 0, function(x) return x * 0.2 end)
	check(math.abs(seat - 20) < 1e-6 and math.abs(rise - 20) < 1e-6 and math.abs(tilt) < 1e-6,
		"fort footing: on a slope along the wall it rises end to end with the ground, its centre on the ground")
	seat, rise, tilt = fValue.Footing(100, 0, 0, 100, 20, 0, function(_, y) return y * 0.5 end)
	check(math.abs(rise) < 1e-6 and math.abs(tilt - 10) < 1e-6, "fort footing: a slope across the wall leans it face to face")
	check(fValue.Footing(100, 0, 0, 100, 20, 0, function(x) return x < 80 and 0 or nil end) == nil, "fort footing: an end over water: it stands level")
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
	-- Blasts wreck cover: every barrier within BREAK_R of a TW explosion is thrown and goes.
	local function Piece(x) return { Valid = true, GetPos = function() return Vector(x, 0, 0) end } end
	local near1, near2, far = Piece(50), Piece(-120), Piece(900)
	local hit = TW.Fort.Hit({ near1, far, near2 }, Vector(0, 0, 0), TW.Fort.BREAK_R)
	check(#hit == 2 and hit[1] == near1 and hit[2] == near2, "fort: a blast wrecks the barriers within reach, not the rest")
	local h = io.open(root .. "lua/tw/sv_strike.lua", "rb") local strike = h:read("*a") h:close()
	check(strike:find("TW.Fort.Wreck(pos", 1, true), "fort: every TW explosion can wreck cover")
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
	local fsrc = io.open(root .. "lua/tw/sv_fort.lua", "rb") local ftext = fsrc:read("*a") fsrc:close()
	check(ftext:find("if not crew then return end", 1, true) and not ftext:find("F.Every", 1, true), "engineers: cover only goes up where a squad is on site to build it")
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
	check(ft2:find('"tw_mine"', 1, true) and Src("lua/tw/cl_menu.lua"):find('"tw_mine"', 1, true), "mines: tw_mine and a menu button")
	-- A war's cover goes with it: when a base or zone is removed (war end, a zone regenerated), its pieces are removed
	-- too instead of standing on the map into the next war.
	local gone = 0
	local site, piece = { Valid = true }, { Valid = true, Remove = function() gone = gone + 1 end }
	fValue.Pieces[site] = { piece }
	check(fValue.SiteRemoved ~= nil, "fort: a removed site is handled")
	if fValue.SiteRemoved then fValue.SiteRemoved(site) end
	check(gone == 1 and fValue.Pieces[site] == nil, "fort: a removed base or zone takes its cover with it")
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
