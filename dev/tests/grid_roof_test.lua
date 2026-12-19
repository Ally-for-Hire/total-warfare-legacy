-- Grid nav on a map with no player spawns (STATE 230): emp_blackmountain's grid started its down-traces at z 2500,
-- above the map in the solid void, and every trace stopped on the world shell's outer top face at z 2304; 3721 nodes
-- sat on the roof and no war base fit (CONTENTS_SOLID just above every one). Nav.GridGround steps through such a roof
-- and keeps tracing down to the real ground.
return function(check, root)
	local nav = TW.Nav
	check(type(nav.GridGround) == "function", "grid roof: Nav.GridGround exists")
	if type(nav.GridGround) ~= "function" then return end
	local spc, scs, scw = util.PointContents, CONTENTS_SOLID, CONTENTS_WATER
	local fbc0 = ents.FindByClass
	ents.FindByClass = function() return {} end -- no sky camera unless a case places one
	nav.SkyCamPos = nil
	CONTENTS_SOLID, CONTENTS_WATER = 1, 32
	-- World: void above z 2320, a roof brush 2304..2320, open sky down to the ground at z 0.
	util.PointContents = function(p) return (p.z > 2304) and 1 or 0 end
	local function World(t)
		local o, sz = t.output, t.start.z
		o.StartSolid, o.HitSky, o.Hit = false, false, true
		o.HitNormal = Vector(0, 0, 1)
		if sz > 2320 then o.HitPos = Vector(t.start.x, t.start.y, 2320)
		elseif sz > 2304 then o.StartSolid, o.HitPos = true, Vector(t.start.x, t.start.y, sz)
		else o.HitPos = Vector(t.start.x, t.start.y, 0) end
	end
	local p = nav.GridGround(10, 20, 2500, -4000, World)
	check(p ~= nil and math.abs(p.z) < 1, "grid roof: a trace from the void reaches the ground under the roof")
	util.PointContents = function() return 0 end
	local q = nav.GridGround(10, 20, 2000, -4000, World)
	check(q ~= nil and math.abs(q.z) < 1, "grid roof: an ordinary trace is unchanged")
	-- A 3D skybox room over the map: its camera at z 1700 sees the room's floor at 1500 (|x| < 100) and nothing
	-- outside its walls. That floor is no ground; the column goes on to the ground. Ground at 1500 outside the room is.
	local function Sky(t)
		local o, sz = t.output, t.start.z
		o.StartSolid, o.HitSky, o.Hit, o.HitNormal = false, false, true, Vector(0, 0, 1)
		o.HitPos = Vector(t.start.x, t.start.y, sz > 1500 and 1500 or 0)
	end
	local fbc, stl = ents.FindByClass, util.TraceLine
	local spawnX, spawnZ = 0, 0
	ents.FindByClass = function(class)
		if class == "sky_camera" then return { { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 1700) end } } end
		if class == "info_player_*" then return { { IsValid = function() return true end, GetPos = function() return Vector(spawnX, 0, spawnZ) end } } end
		return {}
	end
	_G.IsValid = _G.IsValid or function(e) return e ~= nil end
	-- Brush lines: the room is |x| < 100, z 1400..1800 under its ceiling; outside it the map's sky is at 1600. A
	-- miniature hill hides the room's floor beyond x 50 from the camera.
	local function InRoom(p) return math.abs(p.x) < 100 and p.z > 1400 and p.z < 1800 end
	util.TraceLine = function(t)
		local a, b = t.start, t.endpos
		if a.x == b.x and a.y == b.y and b.z > a.z then
			local top = InRoom(a) and 1800 or 1600
			return { Hit = true, StartSolid = false, HitPos = Vector(a.x, a.y, top) }
		end
		local hill = a.z == 1700 and a.x == 0 and b.x > 50
		return { Hit = hill or not (InRoom(a) and InRoom(b)), StartSolid = false, HitPos = b }
	end
	nav.SkyCamPos = nil
	local under = nav.GridGround(10, 20, 2000, -4000, Sky)
	-- The room's floor can be sky-textured (gm_construct: the column starts inside its 3D skybox room, which spans the map
	-- about 11 000 u up, and meets the room's sky floor first). Inside the room a sky face is no pit: on to the ground.
	local function SkyFloor(t) Sky(t) if t.start.z > 1500 and math.abs(t.start.x) < 100 then t.output.HitSky = true end end
	nav.SkyCamPos = nil
	local skyFloor, whySkyFloor = nav.GridGround(10, 20, 2000, -4000, SkyFloor)
	local hidden = nav.GridGround(80, 20, 2000, -4000, Sky)
	local beside = nav.GridGround(500, 20, 2000, -4000, Sky)
	-- A player spawn the camera reaches only under the ceiling, past the hill (gm_genesis: the camera stands in the play
	-- area among the hills): no skybox.
	nav.SkyCamPos, spawnX, spawnZ = nil, 80, 1484
	local misplaced = nav.GridGround(10, 20, 2000, -4000, Sky)
	-- No spawn reaches the camera (a closed spawn room), but the navmesh covers ground the camera reaches: no skybox.
	spawnX, spawnZ = 0, 0
	local realNavmesh = navmesh
	navmesh = { IsLoaded = function() return true end, GetAllNavAreas = function()
		return { { GetCenter = function() return Vector(500, 0, 0) end }, { GetCenter = function() return Vector(80, 20, 1484) end } }
	end }
	nav.SkyCamPos = nil
	local byNavmesh = nav.GridGround(10, 20, 2000, -4000, Sky)
	navmesh = realNavmesh
	-- No spawn reaches it and there is no navmesh, but a physics prop stands where it reaches (a camera in the open on a
	-- map whose spawn room is closed): moving props are never placed in a 3D skybox, so no skybox.
	local camFind = ents.FindByClass
	ents.FindByClass = function(class)
		if class == "prop_physics*" then return { { IsValid = function() return true end, GetPos = function() return Vector(80, 20, 1484) end } } end
		return camFind(class)
	end
	nav.SkyCamPos = nil
	local byProp = nav.GridGround(10, 20, 2000, -4000, Sky)
	ents.FindByClass = function() return {} end
	nav.SkyCamPos = nil
	local noCam = nav.GridGround(10, 20, 2000, -4000, Sky)
	ents.FindByClass, util.TraceLine, nav.SkyCamPos = fbc, stl, nil
	check(under ~= nil and math.abs(under.z) < 1, "grid roof: the 3D skybox's floor is no ground; the ground under it is")
	check(skyFloor ~= nil and math.abs(skyFloor.z) < 1, "grid roof: a sky-textured floor in the 3D skybox room is stepped through to the ground (" .. tostring(skyFloor and skyFloor.z or whySkyFloor) .. ")")
	check(hidden ~= nil and math.abs(hidden.z) < 1, "grid roof: skybox floor hidden from the camera by a miniature is found under its ceiling")
	check(beside ~= nil and math.abs(beside.z - 1500) < 1, "grid roof: ground outside the skybox room is unchanged")
	check(misplaced ~= nil and math.abs(misplaced.z - 1500) < 1, "grid roof: a camera a player spawn reaches marks no skybox")
	check(byNavmesh ~= nil and math.abs(byNavmesh.z - 1500) < 1, "grid roof: a camera the navmesh reaches marks no skybox")
	check(byProp ~= nil and math.abs(byProp.z - 1500) < 1, "grid roof: a camera a physics prop reaches marks no skybox (closed spawn room, no navmesh)")
	check(noCam ~= nil and math.abs(noCam.z - 1500) < 1, "grid roof: a map with no sky camera has no skybox")
	-- A sealed sky room (no spawn in the camera's visibility set) is what that set holds, even where its navmesh would
	-- read as play area (gm_genesis: 10 066 navmesh areas and half the war were inside the 3D skybox).
	local wasFind, wasSealed = ents.FindByClass, nav.Sealed
	local function SkyWorld(seesSpawn)
		ents.FindByClass = function(class)
			if class == "sky_camera" then
				return { { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 14016) end,
					TestPVS = function(_, p) return p.z > 12288 or seesSpawn end } }
			end
			if class == "info_player_*" then return { { IsValid = function() return true end, GetPos = function() return Vector(0, 0, -8830) end } } end
			return {}
		end
		nav.SkyCamPos, nav.Sealed = nil, nil
	end
	SkyWorld(false)
	check(nav.InSkyRoom(1224, 1613, 13312) == true and nav.InSkyRoom(1224, 1613, -14975) == false, "sky room: a sealed one is told by the camera's visibility set")
	SkyWorld(true)
	nav.SkyCamPos = false
	check(nav.InSkyRoom(1224, 1613, 13312) == false, "sky room: a camera that sees a spawn seals nothing")
	ents.FindByClass, nav.SkyCamPos, nav.Sealed = wasFind, nil, wasSealed
	local steep = function(t) local o = t.output o.StartSolid, o.HitSky, o.Hit = false, false, true o.HitPos, o.HitNormal = Vector(0, 0, 0), Vector(0.7, 0, 0.7) end
	check(nav.GridGround(0, 0, 100, -100, steep) == nil, "grid roof: steep ground is still no node")
	util.PointContents = function(p) return 32 end
	check(nav.GridGround(10, 20, 2000, -4000, World) == nil, "grid roof: water is still no node")
	util.PointContents = function() return 1 end
	check(nav.GridGround(10, 20, 2500, -4000, World) == nil, "grid roof: solid all the way down gives no node")
	-- A sky ceiling is a roof too: on a map whose sky is lower than the trace's start (small maps: every column), the
	-- trace from the void hits the top of the sky brush. That is stepped through like any roof; a sky-textured pit met
	-- from inside the map (open space above the hit) is still no ground.
	util.PointContents = function(p) return (p.z > 2304) and 1 or 0 end
	local function SkyRoof(t)
		World(t)
		if t.start.z > 2320 then t.output.HitSky = true end
	end
	local sr, why = nav.GridGround(10, 20, 2500, -4000, SkyRoof)
	check(sr ~= nil and math.abs(sr.z) < 1, "grid roof: a trace from the void steps through a sky ceiling to the ground (" .. tostring(why) .. ")")
	util.PointContents = function() return 0 end
	local pit = function(t) local o = t.output o.StartSolid, o.HitSky, o.Hit = false, true, true o.HitPos, o.HitNormal = Vector(0, 0, -500), Vector(0, 0, 1) end
	local none, whyPit = nav.GridGround(10, 20, 2000, -4000, pit)
	check(none == nil and whyPit == "sky", "grid roof: a sky pit met from inside the map is still no node")
	-- A thick sky brush (ttt_island_2013: 2176 down to 1660): the step into it starts solid, and that trace already
	-- leaves the brush and lands on the ground. Eight 64 u steps never got through 500 u of it.
	util.PointContents = function(p) return (p.z > 1660) and 1 or 0 end
	local function ThickSky(t)
		local o, sz = t.output, t.start.z
		o.StartSolid, o.HitSky, o.Hit, o.FractionLeftSolid = false, false, true, 0
		o.HitNormal = Vector(0, 0, 1)
		if sz > 2176 then o.HitPos, o.HitSky = Vector(t.start.x, t.start.y, 2176), true
		elseif sz > 1660 then o.StartSolid, o.FractionLeftSolid, o.HitPos = true, (sz - 1660) / (sz - t.endpos.z), Vector(t.start.x, t.start.y, -528)
		else o.HitPos = Vector(t.start.x, t.start.y, -528) end
	end
	local thick, whyThick = nav.GridGround(10, 20, 3437, -4481, ThickSky)
	check(thick ~= nil and math.abs(thick.z + 528) < 1, "grid roof: a trace that starts inside a thick sky brush lands on the ground under it (" .. tostring(whyThick) .. ")")
	-- A ray that starts inside solid (the shell above a sky ceiling) and leaves it does not meet a map's displacement
	-- ground afterwards (gm_genesis: from the world's top every column reported a flat floor 1100 u under the terrain,
	-- so every grid node and base was inside the world). The column is traced again from just under where it left.
	util.PointContents = function(p) return p.z > 15360 and 1 or 0 end
	local function ShellOverDisp(t)
		local o, sz = t.output, t.start.z
		o.StartSolid, o.HitSky, o.Hit, o.FractionLeftSolid = false, false, true, 0
		o.HitNormal = Vector(0, 0, 1)
		if sz > 15360 then o.StartSolid, o.FractionLeftSolid, o.HitPos = true, (sz - 15360) / (sz - t.endpos.z), Vector(t.start.x, t.start.y, 13312)
		else o.HitPos = Vector(t.start.x, t.start.y, 14428) end
	end
	local disp, whyDisp = nav.GridGround(10, 20, 15488, -15488, ShellOverDisp)
	check(disp ~= nil and math.abs(disp.z - 14428) < 1, "grid roof: a column traced from inside the shell finds the ground the ray passed (" .. tostring(disp and disp.z or whyDisp) .. ")")
	-- Stacked spaces (md_ironsky_a6): a water body lies above the play area, whose roof and floor are further down the
	-- column. Water is no node, but dry ground under its bed is; a lake with nothing under it stays "wet".
	util.PointContents = function(p) return p.z > -12288 and 32 or p.z > -13738 and 1 or 0 end
	local function Stacked(t)
		local o, sz = t.output, t.start.z
		o.StartSolid, o.HitSky, o.Hit, o.FractionLeftSolid = false, false, true, 0
		o.HitNormal = Vector(0, 0, 1)
		o.HitPos = Vector(t.start.x, t.start.y, sz > -12288 and -12288 or sz > -13738 and -13738 or -13930)
	end
	local under, whyUnder = nav.GridGround(10, 20, -11430, -17930, Stacked)
	check(under ~= nil and math.abs(under.z + 13930) < 1, "grid roof: dry ground under a water body's bed is found (" .. tostring(whyUnder) .. ")")
	util.PointContents = function(p) return p.z > 0 and 32 or 1 end
	local function Lake(t)
		local o, sz = t.output, t.start.z
		o.StartSolid, o.HitSky, o.Hit, o.FractionLeftSolid = sz <= 0, false, true, 0
		o.HitNormal = Vector(0, 0, 1)
		o.HitPos = Vector(t.start.x, t.start.y, sz > 0 and 0 or sz)
	end
	local lake, whyLake = nav.GridGround(10, 20, 500, -4000, Lake)
	check(lake == nil and whyLake == "wet", "grid roof: a lake with nothing under it is still wet (" .. tostring(whyLake) .. ")")
	-- A small map gets a finer grid: the first pass (420 u or more between samples, over at least 25 000 u) puts only a
	-- handful of nodes on a map 1500 u across. When the ground it found is small, the grid is laid again over that ground
	-- alone at a spacing that gives it a real graph. A big map keeps the first grid.
	local reach, spacing = nav.GridRefine(600, 420)
	check(reach ~= nil and reach >= 600 + 420 and spacing >= nav.GRID_FINE_SPACING and spacing <= 420 * 0.67,
		"grid refine: ground 1200 u across is sampled again, finer (" .. tostring(reach) .. ", " .. tostring(spacing) .. ")")
	local r2, s2 = nav.GridRefine(4000, 420)
	check(r2 ~= nil and s2 < 420 and (2 * math.ceil(r2 / s2) + 1) ^ 2 <= 160 * 160, "grid refine: a mid-sized map too, within the sample budget")
	check(nav.GridRefine(20000, 420) == nil and nav.GridRefine(30000, 840) == nil, "grid refine: a big map keeps its first grid")
	check(nav.GridRefine(0, 420) == nil and nav.GridRefine(nil, 420) == nil, "grid refine: no ground, no second pass")
	-- Wider ground earns the finer grid when the first one is in pieces (dm_paincity2_v2: 150 nodes in 74 pieces,
	-- gm_bunker_escape: 245 in 78), as long as the finer grid is still at least twice as fine.
	local r3, s3 = nav.GridRefine(8000, 420, true)
	check(nav.GridRefine(8000, 420) == nil and r3 ~= nil and s3 <= 210 and nav.GridRefine(20000, 420, true) == nil,
		"grid refine: mid-sized ground in pieces is sampled again; whole, or too big to gain, it is not")
	-- Ground too small to drive on is walked: its links are tested with a soldier's box, not a vehicle's.
	-- Decided by what the grid shows, not by size: a vehicle-hull grid in pieces (largest under 0.4 of it) that a
	-- soldier's box at least doubles (ttt_roy_the_ship: 117 nodes in 53 pieces, the largest 18).
	check(nav.GridFootOnly(18, 117, 60) == true and nav.GridFootOnly(100, 117, 110) == false and nav.GridFootOnly(18, 117, 25) == false
		and nav.GridFootOnly(0, 0, 0) == false, "grid refine: ground a vehicle hull leaves in pieces links with a soldier's hull")
	-- Or a grid that is whole but not where players stand (md_ironsky_a6: 9 nodes on the roofs, none by the 12 spawns).
	check(nav.GridFootOnly(7, 9, 300, 0) == true and nav.GridFootOnly(7, 9, 300, 1) == false and nav.GridFootOnly(0, 0, 40) == true,
		"grid refine: a grid away from the spawns, or no grid, gives way to one grown from them")
	-- A drivable piece big enough to fight in keeps the vehicles, however much more a soldier can walk
	-- (gm_functional_flatgrass3: 2246 of 20079 nodes at 174 u, about 8000 u across, was ruled infantry only).
	check(nav.GridFootOnly(2246, 20079, 6000, 1, 174) == false and nav.GridFootOnly(18, 117, 60, 1, 210) == true
		and nav.GridFootOnly(7, 9, 300, 0, 174) == true, "grid refine: a big enough drivable piece keeps the vehicles")
	-- And a drivable piece too small to drive in is walked whatever its share (md_ironsky_a6: 7 of 9 nodes at 140 u, the
	-- spawns reached, kept as a 9-node grid with no room for a zone); open ground stays as it is.
	check(nav.GridFootOnly(7, 9, 300, 1, 140) == true and nav.GridFootOnly(300, 400, 700, 1, 420) == false,
		"grid refine: ground too small to drive in is walked")
	check(io.open(root .. "lua/tw/sv_nav.lua", "rb"):read("*a"):find("math.sqrt(hullLargest) * spacing < Nav.FOOT_DRIVE_SIDE", 1, true) ~= nil,
		"grid refine: the build tries the walked grid for it")
	check(nav.GridCovered({ Vector(0, 0, 0), Vector(900, 0, 0) }, { Vector(50, 50, 10), Vector(900, 0, 400), Vector(5000, 0, 0) }, 200) == 1 / 3,
		"grid refine: a spawn is covered by a node beside it on its own floor")
	-- Grown from the spawns (Nav.GridFlood): walkable space reached step by step, floor by floor. A hall (z 0) with a
	-- wall and a doorway, a stairway up to a second floor (z 196), and a roof over the hall (z 400) nothing leads to.
	do
		local function Ground(x, y, top, bottom)
			if y < 0 or y > 300 or x < 0 or x > 2000 then return nil end
			local z = x <= 1000 and 0 or x < 1280 and (x - 1000) * 0.7 or 196
			if x <= 1000 and 400 <= top and 400 >= bottom then return Vector(x, y, 400) end
			if z <= top and z >= bottom then return Vector(x, y, z) end
		end
		local function LinkOk(a, b)
			if (a.x < 500) ~= (b.x < 500) and (a.y + b.y) / 2 < 140 then return false end
			return math.abs(a.z - b.z) < 126
		end
		local pos, pairs = nav.GridFlood({ Vector(70, 70, 0) }, 140, 126, Ground, LinkOk, 5000)
		local roof, upstairs, seen, stack = 0, 0, { true }, { 1 }
		for _, p in ipairs(pos) do
			if p.z > 300 then roof = roof + 1 elseif p.z > 150 then upstairs = upstairs + 1 end
		end
		local adj = {}
		for i = 1, #pairs, 2 do
			adj[pairs[i]] = adj[pairs[i]] or {} adj[pairs[i + 1]] = adj[pairs[i + 1]] or {}
			table.insert(adj[pairs[i]], pairs[i + 1]) table.insert(adj[pairs[i + 1]], pairs[i])
		end
		local reached = 1
		while #stack > 0 do
			local n = table.remove(stack)
			for _, m in ipairs(adj[n] or {}) do if not seen[m] then seen[m] = true reached = reached + 1 stack[#stack + 1] = m end end
		end
		check(#pos >= 40 and #pos <= 50 and roof == 0 and upstairs >= 12 and reached == #pos,
			"grid flood: both floors, no roof, one piece (" .. #pos .. " nodes, " .. upstairs .. " upstairs, " .. roof .. " on the roof, " .. reached .. " reached)")
		local few = nav.GridFlood({ Vector(70, 70, 0) }, 140, 126, Ground, LinkOk, 10)
		check(#few <= 10 + 8, "grid flood: stops at the node budget (" .. #few .. ")")
		check(#nav.GridFlood({ Vector(70, 70, 9000) }, 140, 126, Ground, LinkOk, 100) == 0, "grid flood: a spawn with no ground under it seeds nothing")
	end
	-- A closed door is no wall to a soldier: links made on foot pass through door brushes (ttt_clue_se: a mansion of
	-- rooms, 127 nodes in 84 pieces).
	check(nav.FootIgnores("func_door") and nav.FootIgnores("func_door_rotating") and not nav.FootIgnores("func_brush") and not nav.FootIgnores("worldspawn"),
		"grid on foot: door brushes do not cut a link, other brushes do")
	local wsrc = io.open(root .. "lua/tw/sv_war_place.lua", "rb"):read("*a")
	check(wsrc:find("Nav.FootOnly", 1, true) ~= nil, "grid refine: a map linked on foot fields no vehicles")
	-- A stairway (rise 0.7 of the run) links on foot and not for a vehicle.
	local flat = function() return true end
	local stairGround = function(x, y) return Vector(x, y, 49) end
	local lo, hi = Vector(0, 0, 0), Vector(140, 0, 98)
	check(nav.GridLink(lo, hi, 140, flat, stairGround, nav.FOOT_GRADE) == true and nav.GridLink(lo, hi, 140, flat, stairGround) == false,
		"grid refine: a stairway links for soldiers, not for vehicles")
	local s2src = io.open(root .. "lua/tw/sv_nav.lua", "rb"):read("*a")
	check(s2src:find("FOOT_MINS", 1, true) ~= nil and s2src:find("Nav.GridFootOnly(", 1, true) ~= nil and s2src:find("Nav.FootOnly = ", 1, true) ~= nil, "grid refine: the build uses it")
	util.PointContents, CONTENTS_SOLID, CONTENTS_WATER = spc, scs, scw
	ents.FindByClass, nav.SkyCamPos = fbc0, nil
	-- A map with no player spawns centers the grid on gameplay anchors (emp_fuel_a3_2013: ground at z -8500, the origin
	-- fallback traced 2500..-4000 and hit only sky, 0 nodes).
	check(type(nav.AnchorClass) == "function", "grid anchors: Nav.AnchorClass exists")
	if type(nav.AnchorClass) == "function" then
		check(nav.AnchorClass("emp_resource_point") and nav.AnchorClass("emp_building_imp_barracks") and nav.AnchorClass("emp_cap_point")
			and nav.AnchorClass("info_player_teamspawn") and nav.AnchorClass("emp_nf_commander"), "grid anchors: spawn, cap, resource, building, commander")
		check(not nav.AnchorClass("sky_camera") and not nav.AnchorClass("light_spot") and not nav.AnchorClass("env_sprite")
			and not nav.AnchorClass("func_brush")
			and not nav.AnchorClass("prop_physics_multiplayer") and not nav.AnchorClass("worldspawn"), "grid anchors: not sky_camera, lights, sprites or brushes")
	end
	-- Classes the game does not know (Empires) are never created, so their origins come from the map's entity lump.
	check(type(nav.LumpAnchors) == "function", "grid anchors: Nav.LumpAnchors exists")
	if type(nav.LumpAnchors) == "function" then
		local lump = [[
{
"classname" "worldspawn"
}
{
"origin" "2048 2048 -8536.46"
"classname" "emp_resource_point"
}
{
"classname" "light"
"origin" "1 2 3"
}
{
"classname" "sky_camera"
"origin" "0 0 7552"
}
{
"classname" "emp_building_imp_refinery"
"origin" "11776 -12800 -8376"
}
]]
		local pts = nav.LumpAnchors(lump)
		check(#pts == 2 and math.abs(pts[1].z + 8536.46) < 0.1 and math.abs(pts[2].x - 11776) < 0.1, "grid anchors: two anchors read from the lump")
		check(#nav.LumpAnchors("") == 0 and #nav.LumpAnchors(nil) == 0, "grid anchors: an empty lump gives none")
	end
	local f = io.open(root .. "lua/tw/sv_nav.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("Nav.LumpAnchors(", 1, true) ~= nil and s:find('"maps/" .. game.GetMap() .. ".bsp"', 1, true) ~= nil,
		"grid anchors: GridCenters reads the map's entity lump")
	-- With no spawns the bot player stands at the origin in the void (ws22 emp_fuel_a3_2013: "1 centers, mid 0 0").
	check(s:find("util.IsInWorld(ply:GetPos())", 1, true) ~= nil, "grid anchors: a player counts as a center only inside the world")
	-- ws23: the origin passes IsInWorld on both Empires maps (open air above the ground), so map facts come first.
	local gc = s:match("local function GridCenters%(%)(.-)return centers")
	local iLump, iPly = gc and gc:find("Nav.LumpAnchors(", 1, true), gc and gc:find("player.GetAll()", 1, true)
	check(iLump and iPly and iLump < iPly, "grid anchors: spawns and map anchors come before players")
	check(s:find("Nav.AnchorClass(e:GetClass())", 1, true) ~= nil, "grid anchors: GridCenters uses Nav.AnchorClass")
	check(s:find("Nav.GridGround(x, y, top, bottom)", 1, true) ~= nil, "grid roof: the grid build uses Nav.GridGround")
end
