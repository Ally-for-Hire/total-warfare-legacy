-- Navigation graph + pathfinding.
-- Sources, best first:
--   1. Source navmesh (.nav)              - navmesh.* API, area centers as nodes
--   2. AI node graph (maps/graphs/*.ain)  - the "map nodes" HL2 NPCs use, parsed from disk
--   3. Procedural trace grid              - sampled around bases/zones when a map has neither
-- Graph build and every path search run inside the time-budgeted scheduler, so a 10k-node map
-- never causes a hitch. Searches reuse generation-stamped arrays (no per-search garbage).

local Vector, SysTime, math_floor, math_sqrt = Vector, SysTime, math.floor, math.sqrt
local util_TraceLine, util_TraceHull = util.TraceLine, util.TraceHull

TW.Nav = TW.Nav or { Source = "none", Count = 0, Ready = false, Pos = {}, Adj = {}, Comp = {}, Hash = {} }
local Nav = TW.Nav
if not TW.Graph then include("tw/sv_graph.lua") end -- a Lua refresh can load this before the graph helpers
local Graph = TW.Graph

local CELL = 512
local function CellKey(cx, cy) return cx * 65536 + cy end
local function Cell(v) return math_floor(v.x / CELL), math_floor(v.y / CELL) end

--- True for a usable map position. Hang fix (dev/docs/HANG.md): an inf or huge coordinate (a flung or exploded entity, a
--- contact estimated from one) made Cell() return inf, and `for X = CX - 1, CX + 1` never ends there (inf + 1 == inf).
--- Every grid walk over a caller's position checks this first. The comparisons are false for NaN too.
local WORLD_LIM = 1e6
function Nav.InWorld(p)
	return p ~= nil and p.x > -WORLD_LIM and p.x < WORLD_LIM and p.y > -WORLD_LIM and p.y < WORLD_LIM
end

-- Graph construction helpers ---------------------------------------------------------------------

local function NewGraph() return { Pos = {}, Adj = {}, Count = 0, Wid = {}, Rough = {} } end

local function AddNode(g, pos)
	local n = g.Count + 1
	g.Count, g.Pos[n], g.Adj[n] = n, pos, {}
	return n
end

local function Link(g, a, b)
	local l = g.Adj[a]
	for i = 1, #l do if l[i] == b then return end end
	l[#l + 1] = b
end

local Yield = function() TW.Yield() end

Nav.SHORE_R = 128
local ShoreP = Vector()
local SHORE_DZ = { 24, -72 } -- a shore slopes down to the water: above P's floor and below it
local DIRS = {}
for k = 0, 7 do DIRS[k + 1] = { math.cos(k * math.pi / 4), math.sin(k * math.pi / 4) } end
--- True when water lies R from P in any of 8 directions, at two heights.
function Nav.WaterNear(p, r)
	for k = 1, 8 do
		local dir = DIRS[k]
		for h = 1, 2 do
			ShoreP:SetUnpacked(p.x + dir[1] * r, p.y + dir[2] * r, p.z + SHORE_DZ[h])
			if bit.band(util.PointContents(ShoreP) or 0, CONTENTS_WATER) ~= 0 then return true end
		end
	end
	return false
end
--- True when water lies within SHORE_R of P.
function Nav.Shore(p) return Nav.WaterNear(p, Nav.SHORE_R) end
-- Open sky above dry ground: wars and zones belong on the surface. A generated navmesh can cover large areas under or
-- inside the map (gm_desertdriving_2017: the whole war was placed underground on the "largest" piece).
local SkyTr, SkyA, SkyB, SkyP = { mask = MASK_SOLID_BRUSHONLY, output = {} }, Vector(), Vector(), Vector()
SkyTr.start, SkyTr.endpos = SkyA, SkyB
--- True when P is dry, not inside solid, and a trace up from it hits the skybox. A lake surface is open sky too, and
--- most vehicles drown there; a trace that hits nothing has left the world (the void above a point under the map).
function Nav.Outdoors(p)
	SkyP:SetUnpacked(p.x, p.y, p.z + 24)
	local cont = util.PointContents and util.PointContents(SkyP) or 0
	if bit.band(cont, CONTENTS_WATER) ~= 0 or bit.band(cont, CONTENTS_SOLID) ~= 0 then return false end
	SkyA:SetUnpacked(p.x, p.y, p.z + 40)
	SkyB:SetUnpacked(p.x, p.y, p.z + 32768)
	util.TraceLine(SkyTr)
	local out = SkyTr.output
	return out.HitSky == true and not out.StartSolid
end
local LINK_K = 2097152 -- link key a * LINK_K + b; above any node count
Nav.LINK_K = LINK_K
-- Water this deep at the ground is a ford a vehicle drives through (an AFV fords about 1 m unprepared); deeper is water
-- it does not (lanes, Units.Wet, the drowning check). gm_marsh, STATE 853.
TW.FORD_DEPTH = 40
Nav.FORD = TW.FORD_DEPTH -- kept on TW too: tests replace TW.Nav with a mock
local LINK_DIP = 200 -- a creek bed this far under the straight line between two node floors still counts
local LinkQ, LinkFrom, LinkTo, LinkTr = Vector(), Vector(), Vector(), {}
local LinkData = { start = LinkFrom, endpos = LinkTo, output = LinkTr, mask = MASK_SOLID_BRUSHONLY }
local function Contents(x, y, z)
	LinkQ:SetUnpacked(x, y, z)
	return bit.band(util.PointContents(LinkQ) or 0, CONTENTS_WATER) ~= 0
end
--- Water at the ground under (x, y, z) deeper than a ford: at z + FORD, or in a dip down to LINK_DIP whose own floor is wet (a water brush
--- reaching under a dry bank is not).
local function WetUnder(x, y, z)
	if Contents(x, y, z + Nav.FORD) then return true end
	if not Contents(x, y, z - LINK_DIP) then return false end
	LinkFrom:SetUnpacked(x, y, z + Nav.FORD)
	LinkTo:SetUnpacked(x, y, z - LINK_DIP - 40)
	LinkData.start, LinkData.endpos = LinkFrom, LinkTo
	util.TraceLine(LinkData)
	return LinkTr.Hit and not LinkTr.StartSolid and Contents(x, y, LinkTr.HitPos.z + Nav.FORD) or false
end
local SHIFT_DROP = 64
local ShiftFrom, ShiftTo, ShiftTr = Vector(), Vector(), {}
local ShiftData = { start = ShiftFrom, endpos = ShiftTo, output = ShiftTr, mask = MASK_SOLID_BRUSHONLY }
local function GroundNear(x, y, z)
	ShiftFrom:SetUnpacked(x, y, z + 48)
	ShiftTo:SetUnpacked(x, y, z - SHIFT_DROP)
	ShiftData.start, ShiftData.endpos = ShiftFrom, ShiftTo
	util.TraceLine(ShiftData)
	return ShiftTr.Hit and not ShiftTr.StartSolid
end
--- Whether a route corner P may move to Q: ground within SHIFT_DROP of P's height under Q and under the hull's outer edge
--- HALF beyond Q, and no water at Q. Centring between a railing and an open drop reads the drop as room (live ws51
--- emp_fuel_a3_2013: three vehicles off one causeway corner).
function Nav.ShiftOk(p, q, half)
	local dx, dy = q.x - p.x, q.y - p.y
	local dist = math.sqrt(dx * dx + dy * dy)
	if dist < 1 then return true end
	if not GroundNear(q.x, q.y, p.z) or not GroundNear(q.x + dx / dist * half, q.y + dy / dist * half, p.z) then return false end
	return not (Nav.HasWater and WetUnder(q.x, q.y, p.z))
end
local function LinkWet(a, b)
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	local steps = math.min(16, math.max(1, math.floor(math.sqrt(dx * dx + dy * dy) / 64)))
	for k = 1, steps do
		local frac = k / (steps + 1)
		if WetUnder(a.x + dx * frac, a.y + dy * frac, a.z + dz * frac) then return true end
	end
	return false
end
--- Links between two dry nodes whose leg crosses water at its ground, keyed both ways; and how many.
function Nav.WetLinks(g, water)
	local out, n = {}, 0
	if not Nav.HasWater then return out, 0 end
	for a = 1, g.Count do
		if not water[a] then
			local l = g.Adj[a]
			for i = 1, #l do
				local b = l[i]
				if b > a and not water[b] and LinkWet(g.Pos[a], g.Pos[b]) then
					out[a * LINK_K + b], out[b * LINK_K + a], n = true, true, n + 1
				end
			end
		end
		if a % 16 == 0 then Yield() end
	end
	return out, n
end

local function Finalize(g, source)
	if source ~= "grid" then Nav.FootOnly = false end
	-- Connected components (so zones/goals are only chosen where a base can actually drive).
	local comp, nextComp, sizes = Graph.Label(g.Adj, g.Count, nil, Yield)
	local largest = 0
	for i = 1, nextComp do if (sizes and sizes[i] or 0) > largest then largest = sizes[i] end end

	-- Spatial hash for Nearest() lookups.
	local hash = {}
	for n = 1, g.Count do
		local cx, cy = Cell(g.Pos[n])
		local k = CellKey(cx, cy)
		local bucket = hash[k]
		if not bucket then bucket = {} hash[k] = bucket end
		bucket[#bucket + 1] = n
		if n % 512 == 0 then Yield() end
	end

	-- Water at a node (FORD above its floor): vehicles do not route through it (AStar), infantry may. A dry node with
	-- water within SHORE_R is shore: wide vehicles pay more there.
	local water, shore, wp = {}, {}, Vector()
	for n = 1, g.Count do
		local p = g.Pos[n]
		wp:SetUnpacked(p.x, p.y, p.z + Nav.FORD)
		if bit.band(util.PointContents(wp), CONTENTS_WATER) ~= 0 then water[n] = true end
		if n % 256 == 0 then Yield() end
	end
	-- HasWater: the map has water near the graph (Units.Wet answers dry everywhere without it). Not only a wet node:
	-- gm_construct's navmesh has no node in its lake.
	local nw, ns, far = 0, 0, false
	for n = 1, g.Count do
		if water[n] then nw = nw + 1 elseif Nav.Shore(g.Pos[n]) then shore[n] = true ns = ns + 1 end
		if n % 64 == 0 then Yield() end
	end
	if nw + ns == 0 then
		for n = 1, g.Count do
			if Nav.WaterNear(g.Pos[n], 512) then far = true break end
			if n % 64 == 0 then Yield() end
		end
	end
	Nav.Water, Nav.ShoreN, Nav.HasWater = water, shore, nw + ns > 0 or far
	Yield()
	if TW.JobNote then TW.JobNote("nav wet links") end
	local wetL, nl = Nav.WetLinks(g, water)
	Nav.WetL = wetL
	if Nav.HasWater then TW.Print(string.format("[TW] Nav: water near the graph (%d nodes in water, %d on a shore, %d wet links)", nw, ns, nl)) end
	-- Dry pieces: connected through dry nodes only (islands joined by water are separate). War sites and zones must share
	-- a dry piece, so a non-amphibious vehicle can reach every objective without swimming.
	local dry = Graph.Label(g.Adj, g.Count, function(n) return not water[n] end, Yield)
	Nav.DryComp = dry

	Nav.Pos, Nav.Adj, Nav.Comp, Nav.Hash, Nav.Count = g.Pos, g.Adj, comp, hash, g.Count
	-- Wid[n]: corridor width at the node (navmesh area's short side; nil when the source has no width), Rough[n]: true on soft ground.
	Nav.Wid, Nav.Rough = g.Wid, g.Rough
	Nav.Source, Nav.Ready, Nav.Generation = source, g.Count > 0, (Nav.Generation or 0) + 1

	TW.Print(string.format("[TW] Nav ready: %s, %d nodes, %d components (largest %d)", source, g.Count, nextComp, largest))
	Yield()
	if TW.JobNote then TW.JobNote("nav ready listeners") end
	hook.Run("TW_NavReady", source, g.Count)
end

-- Source 1: navmesh ------------------------------------------------------------------------------

local RoughOut = {}
local RoughTr = { output = RoughOut, mask = MASK_SOLID_BRUSHONLY }

local function BuildFromNavmesh()
	if not (navmesh and navmesh.IsLoaded and navmesh.IsLoaded()) then return end
	if navmesh.GetNavAreaCount() < 30 then return end

	local g, idOf = NewGraph(), {}
	local areas = navmesh.GetAllNavAreas()

	for _, area in ipairs(areas) do
		local at = area:GetCenter()
		if not area:IsUnderwater() and area:GetSizeX() >= 40 and area:GetSizeY() >= 40 and not Nav.InSkyRoom(at.x, at.y, at.z) then
			local n = AddNode(g, at)
			idOf[area:GetID()] = n
			g.Wid[n] = math.min(area:GetSizeX(), area:GetSizeY())
			-- Soft ground (grass, dirt, sand) is slow and bogs wheels: roads and paving are preferred. One short trace per area.
			RoughTr.start = g.Pos[n] + Vector(0, 0, 24)
			RoughTr.endpos = g.Pos[n] - Vector(0, 0, 24)
			util_TraceLine(RoughTr)
			local matType = RoughOut.MatType
			if RoughOut.Hit and (matType == MAT_GRASS or matType == MAT_DIRT or matType == MAT_SAND or matType == MAT_SNOW or matType == MAT_FOLIAGE) then g.Rough[n] = true end
		end
		Yield()
	end

	for _, area in ipairs(areas) do
		local i = idOf[area:GetID()]
		if i then
			for _, other in ipairs(area:GetAdjacentAreas()) do
				local j = idOf[other:GetID()]
				if j and g.Pos[j].z - g.Pos[i].z < 72 then Link(g, i, j) end
			end
		end
		Yield()
	end

	if g.Count < 30 then return end
	return g
end

-- Source 2: AI node graph (.ain, format version 37) ----------------------------------------------
-- Layout (Source SDK 2013 ai_network): int version, int mapversion, int numNodes,
-- per node: float x,y,z, float yaw, float offsets[NUM_HULLS=10], byte type, ushort info, short zone;
-- int numLinks, per link: short src, short dest, byte moves[NUM_HULLS].
local AIN_VERSION, NUM_HULLS, NODE_GROUND = 37, 10, 2
local HULL_PREFERENCE = { 8, 6, 3, 1 } -- 1-based: LARGE, MEDIUM, WIDE_HUMAN, HUMAN
local CAP_MOVE_GROUND = 1

local function BuildFromAIN()
	local path = "maps/graphs/" .. game.GetMap() .. ".ain"
	if not file.Exists(path, "GAME") then return end

	local ainFile = file.Open(path, "rb", "GAME")
	if not ainFile then return end

	local ok, g = pcall(function()
		local version = ainFile:ReadLong()
		ainFile:ReadLong() -- map version
		local numNodes = ainFile:ReadLong()
		if version ~= AIN_VERSION or numNodes <= 0 or numNodes > 65535 then return end

		local g, map = NewGraph(), {}
		for i = 0, numNodes - 1 do
			local x, y, z = ainFile:ReadFloat(), ainFile:ReadFloat(), ainFile:ReadFloat()
			ainFile:ReadFloat() -- yaw
			for _ = 1, NUM_HULLS do ainFile:ReadFloat() end
			local kind = ainFile:ReadByte()
			ainFile:ReadUShort()
			ainFile:ReadShort()
			if kind == NODE_GROUND then map[i] = AddNode(g, Vector(x, y, z)) end
			if i % 256 == 0 then Yield() end
		end

		local numLinks = ainFile:ReadLong()
		if numLinks < 0 or numLinks > 1000000 then return end

		local links, hullCount = {}, { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
		for i = 1, numLinks do
			local src, dst = ainFile:ReadShort(), ainFile:ReadShort()
			local moves = {}
			for h = 1, NUM_HULLS do
				local moveFlags = ainFile:ReadByte()
				moves[h] = moveFlags
				if bit.band(moveFlags, CAP_MOVE_GROUND) ~= 0 then hullCount[h] = hullCount[h] + 1 end
			end
			links[i] = { src, dst, moves }
			if i % 512 == 0 then Yield() end
		end

		-- Use the biggest hull that still has a usable share of the human-hull links.
		local hull = 1
		for _, h in ipairs(HULL_PREFERENCE) do
			if hullCount[h] >= hullCount[1] * 0.35 and hullCount[h] > 0 then hull = h break end
		end

		for i = 1, #links do
			local linkRec = links[i]
			local fromNode, toNode = map[linkRec[1]], map[linkRec[2]]
			if fromNode and toNode and bit.band(linkRec[3][hull], CAP_MOVE_GROUND) ~= 0 then
				Link(g, fromNode, toNode)
				Link(g, toNode, fromNode)
			end
		end

		return g
	end)

	ainFile:Close()
	if not ok then ErrorNoHalt("[TW] .ain parse failed: " .. tostring(g) .. "\n") return end
	if not g or g.Count < 20 then return end
	return g
end

-- Source 3: procedural grid ----------------------------------------------------------------------

-- The grid covers the whole map (the world's box) and the box around every base plus GRID_MARGIN (at least
-- GRID_MIN_REACH from its middle); past GRID_HALF_MAX samples per side the spacing grows instead, so a map-wide war
-- stays one budgeted job.
local GRID_SPACING, GRID_MIN_REACH, GRID_MARGIN, GRID_HALF_MAX = 420, 12600, 6000, 75
local HULL_MINS, HULL_MAXS = Vector(-44, -44, 0), Vector(44, 44, 48)

-- Gameplay anchors a mapper places where play happens: what centers the grid on a map with no HL2 player spawns
-- (Empires maps: resource and capture points, buildings, commanders).
local ANCHOR_WORDS = { "spawn", "info_player", "cap_point", "resource_point", "commander", "building", "flag" }
--- True when an entity class Cls names a gameplay anchor.
function Nav.AnchorClass(cls)
	if cls == "sky_camera" or cls == "worldspawn" then return false end -- worldspawn sits at the origin (ws26)
	for i = 1, #ANCHOR_WORDS do
		if string.find(cls, ANCHOR_WORDS[i], 1, true) then return true end
	end
	return false
end

--- Origins (Vectors) of the anchor entities (Nav.AnchorClass) in a BSP entity lump's text.
function Nav.LumpAnchors(text)
	local out = {}
	if type(text) ~= "string" then return out end
	for block in string.gmatch(text, "%b{}") do
		local cls = string.match(block, '"classname"%s+"([^"]*)"')
		if cls and Nav.AnchorClass(cls) then
			local x, y, z = string.match(block, '"origin"%s+"(%S+)%s+(%S+)%s+([^"]+)"')
			x, y, z = tonumber(x), tonumber(y), tonumber(z)
			if x and y and z then out[#out + 1] = Vector(x, y, z) end
		end
	end
	return out
end

-- The map file's entity lump (lump 0: offset and length right after the 8-byte header); nil when unreadable.
local function MapEntityText()
	local f = file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
	if not f then return nil end
	f:Seek(8)
	local ofs, len = f:ReadLong(), f:ReadLong()
	local text
	if ofs and len and ofs > 0 and len > 0 and len < 16 * 1024 * 1024 then
		f:Seek(ofs)
		text = f:Read(len)
	end
	f:Close()
	return text
end

local function GridCenters()
	local centers = {}
	for _, base in ipairs(TW.ActiveBases()) do centers[#centers + 1] = base:GetPos() end
	local src = "bases"
	-- Before any base: map facts first. Spawn points give real ground (the map origin did not: a map whose ground lies
	-- at z = -8000 got a grid of 0 nodes, every down-trace ended above the ground).
	if #centers == 0 then
		src = "spawns"
		for _, cls in ipairs({ "info_player_start", "info_player_deathmatch", "info_player_combine", "info_player_rebel" }) do
			for _, e in ipairs(ents.FindByClass(cls)) do centers[#centers + 1] = e:GetPos() end
		end
	end
	-- No player spawns (emp_fuel_a3_2013: ground at z -8500): gameplay anchors the map placed.
	if #centers == 0 then
		src = "anchor entities"
		for _, e in ipairs(ents.GetAll()) do
			-- WorldSpaceCenter: a brush entity's GetPos is the map origin.
			if e:CreatedByMap() and Nav.AnchorClass(e:GetClass()) then
				centers[#centers + 1] = e:WorldSpaceCenter()
				if #centers == 1 then src = "anchor entities (" .. e:GetClass() .. ")" end
			end
		end
	end
	-- Classes this game does not know (Empires) are never created: read their origins from the map file.
	if #centers == 0 then
		src = "map file anchors"
		local text = MapEntityText()
		centers = Nav.LumpAnchors(text)
		TW.Print(string.format("[TW] Nav: no spawns or anchor entities; map file entity lump %s bytes, %d anchors", text and #text or "no", #centers))
	end
	-- Players last: on a map with no spawns they start at the origin, in the air above the ground or outside the world.
	if #centers == 0 then
		src = "players"
		for _, ply in ipairs(player.GetAll()) do if util.IsInWorld(ply:GetPos()) then centers[#centers + 1] = ply:GetPos() end end
	end
	if #centers == 0 then centers[1], src = Vector(0, 0, 0), "map origin" end
	return centers, src
end

-- A grid column's ground. A down-trace that starts above the map (in the void) stops on the world shell's outer face,
-- where the point just above is CONTENTS_SOLID: step GRID_ROOF_SKIP into that roof and trace again, at most
-- GRID_ROOF_STEPS times.
Nav.GRID_ROOF_STEPS, Nav.GRID_ROOF_SKIP = 8, 64
local GgOut = {}
local GgData = { mask = MASK_SOLID_BRUSHONLY, output = GgOut }
local GgA, GgB, GgUp = Vector(), Vector(), Vector()
--- Walkable dry ground in the column (X, Y) from Top down to Bottom: its position (a fresh Vector), or nil and why
--- ("miss", "sky", "roof", "steep", "wet"). Trace
--- defaults to util.TraceLine (filling Data.output).
function Nav.GridGround(x, y, top, bottom, trace)
	trace = trace or util_TraceLine
	local z, wet = top, false
	for _ = 1, Nav.GRID_ROOF_STEPS do
		GgA:SetUnpacked(x, y, z)
		GgB:SetUnpacked(x, y, bottom)
		GgData.start, GgData.endpos = GgA, GgB
		trace(GgData)
		if not GgOut.Hit then return nil, wet and "wet" or "miss" end
		local hz = GgOut.HitPos.z
		GgUp:SetUnpacked(x, y, hz + 8)
		local contents = util.PointContents(GgUp)
		-- Met from the void (solid just above the hit): the shell's roof, a sky ceiling included. On a map whose sky is
		-- lower than Top every column starts above it, and refusing "sky" first left such maps with no ground at all.
		-- A trace that starts inside a brush passes displacements after it leaves (gm_genesis: its terrain was missed and
		-- a floor 1100 u under it taken), so the column is traced again from just under where it left: a sky brush
		-- hundreds of units thick still costs one step, not GRID_ROOF_SKIP at a time.
		local solidAbove = bit.band(contents, CONTENTS_SOLID) ~= 0
		local left = GgOut.FractionLeftSolid or 0
		if GgOut.StartSolid then
			z = left > 0 and left < 1 and z + (bottom - z) * left - 1 or z - Nav.GRID_ROOF_SKIP
			if z <= bottom then break end
		elseif solidAbove then
			z = hz - Nav.GRID_ROOF_SKIP
			if z <= bottom then break end
		elseif GgOut.HitSky and not Nav.InSkyRoom(x, y, hz) then
			return nil, "sky" -- sky met from inside the map: a pit, not ground
		elseif GgOut.HitSky then
			z = hz - Nav.GRID_ROOF_SKIP -- a sky face in the 3D skybox room (gm_construct: its floor) is no pit: on through it
			if z <= bottom then break end
		else
			if GgOut.HitNormal.z <= 0.75 then return nil, "steep" end
			if Nav.InSkyRoom(x, y, hz) then
				z = hz - Nav.GRID_ROOF_SKIP -- the 3D skybox's floor, wherever the room sits: on through it
				if z <= bottom then break end
			elseif bit.band(contents, CONTENTS_WATER) == 0 then return Vector(x, y, hz)
			else -- water: no node, but a map can stack spaces, and dry ground may lie under this bed
				wet, z = true, hz - Nav.GRID_ROOF_SKIP
				if z <= bottom then break end
			end
		end
	end
	return nil, wet and "wet" or "roof"
end

--- Whether grid nodes A and B (SPACING apart) link: under 0.55 * SPACING of height between them, and Clear(p, q) on the
--- straight line or on two halves bent at the ground under the midpoint (Ground(x, y, top, bottom), as Nav.GridGround):
--- each half no steeper than a whole link, and the bend off the straight line within GRID_BEND_GRADE of a half (live ws46:
--- 29 degree ridge faces flipped light vehicles; ws48: capping each half's own rise cut every even slope). A crest between
--- two nodes is no wall.
Nav.GRID_BEND_GRADE = 0.3
function Nav.GridLink(a, b, spacing, clear, ground, grade)
	local lim = spacing * (grade or 0.55) -- Grade: the steepest link (rise over Spacing); a stairway needs FOOT_GRADE
	if math.abs(a.z - b.z) >= lim then return false, "dz" end
	-- The ground between: a clear trace above both nodes says nothing about a gorge under it (live ws57 emp_blackmountain:
	-- vehicles off mountain roads, 300-600 u down). Water there is left to the wet links (Nav.WetLinks).
	local mid, why = ground((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, math.max(a.z, b.z) + lim, math.min(a.z, b.z) - lim)
	if mid then mid.z = mid.z + 4 end
	if why ~= "wet" and (not mid or mid.z < (a.z + b.z) * 0.5 - lim * 0.5) then return false, "gap" end
	if clear(a, b) then return true end
	if not mid then return false, "mid_" .. tostring(why) end
	local rise = spacing * 0.5 * Nav.GRID_BEND_GRADE
	if math.abs(mid.z - (a.z + b.z) * 0.5) >= rise then return false, "bend" end
	if math.abs(mid.z - a.z) >= lim * 0.5 or math.abs(mid.z - b.z) >= lim * 0.5 then return false, "steep" end
	if clear(a, mid) and clear(mid, b) then
		Nav.GridBent = (Nav.GridBent or 0) + 1
		return true
	end
	return false, "hull"
end

--- A finer second grid for small ground. HalfExtent: half the longest side of the ground the first grid found; Spacing:
--- that grid's. Returns the reach and spacing to lay it again with (one coarse cell of margin, at least
--- GRID_FINE_SPACING, a hull's width), or nil when the ground is big (over GRID_FINE_MAX_HALF) and whole (not
--- InPieces: the first grid's largest piece is most of it), or the gain is under 2x.
Nav.GRID_FINE_SPACING, Nav.GRID_FINE_MAX_HALF = 140, 5000
-- Small ground a vehicle hull leaves in pieces, or a grid that is not where players spawn (a top-down grid sees one
-- surface a column: roofs, on an indoor map), is fought over on foot: links are tested with a soldier's box (FOOT_MINS,
-- FOOT_MAXS), so corridors, decks and stairways connect, and the war fields no vehicles (Nav.FootOnly).
Nav.FOOT_MAIN_SHARE, Nav.FOOT_GAIN, Nav.FOOT_COVER, Nav.FLOOD_MAX = 0.4, 2, 0.5, 6000
Nav.FOOT_DRIVE_SIDE = 2500 -- room to drive, as NC.VEHICLE_MIN_EXTENT
Nav.FOOT_GRADE = 0.9 -- Source stairs rise about 0.67 of their run; the vehicle limit (0.55) cut every stairway
local FOOT_MINS, FOOT_MAXS = Vector(-16, -16, 0), Vector(16, 16, 52)
Nav.FOOT_MINS, Nav.FOOT_MAXS = FOOT_MINS, FOOT_MAXS -- the soldier's box (squads' waypoint checks use it too)
--- Brush entities a soldier walks through: doors (he opens them).
function Nav.FootIgnores(class) return string.sub(class, 1, 9) == "func_door" end
local function FootFilter(e) return not Nav.FootIgnores(e:GetClass()) end
Nav.FootFilter = FootFilter
--- HullLargest of HullCount nodes: the largest connected piece of the vehicle-hull grid; FootLargest: of the best grid
--- made on foot; Covered: the share of spawns the hull grid reaches (Nav.GridCovered; 1 when not given). Spacing (u):
--- a largest piece at least Nav.FOOT_DRIVE_SIDE across keeps the vehicles, however much more ground is walked, and
--- one smaller than that is walked whatever its share (no room to drive in it either way).
function Nav.GridFootOnly(hullLargest, hullCount, footLargest, covered, spacing)
	if footLargest < math.max(1, hullLargest) * Nav.FOOT_GAIN then return false end
	if (covered or 1) < Nav.FOOT_COVER or hullCount == 0 then return true end
	local small = math.sqrt(hullLargest) * (spacing or 0) < Nav.FOOT_DRIVE_SIDE
	return small and (spacing ~= nil or hullLargest < hullCount * Nav.FOOT_MAIN_SHARE)
end

--- The share of Centers with one of Pos within Dist of it, level and height.
function Nav.GridCovered(pos, centers, dist)
	local hit = 0
	for _, c in ipairs(centers) do
		for i = 1, #pos do
			local p = pos[i]
			if math.abs(p.x - c.x) < dist and math.abs(p.y - c.y) < dist and math.abs(p.z - c.z) < dist then hit = hit + 1 break end
		end
	end
	return #centers > 0 and hit / #centers or 0
end

--- A grid grown from Centers: from each node, the eight lattice neighbours Spacing away whose ground lies within Rise
--- of it and that link to it, floor by floor (several nodes a column). Ground(x, y, top, bottom) gives a position or
--- nil, Link(a, b) whether two positions join. Stops adding near MaxNodes. Returns the positions and the links as a
--- flat list of index pairs.
function Nav.GridFlood(centers, spacing, rise, ground, link, maxNodes, yield)
	local pos, links, cols, tried, qx, qy = {}, {}, {}, {}, {}, {}
	local function At(gx, gy, z)
		local col = cols[(gx + 8192) * 16384 + gy + 8192]
		if not col then return nil end
		for i = 1, #col do if math.abs(pos[col[i]].z - z) < rise then return col[i] end end
	end
	local function Add(gx, gy, p)
		local n, colKey = #pos + 1, (gx + 8192) * 16384 + gy + 8192
		pos[n], qx[n], qy[n] = p, gx, gy
		cols[colKey] = cols[colKey] or {}
		cols[colKey][#cols[colKey] + 1] = n
		return n
	end
	for _, c in ipairs(centers) do
		for dxValue = 0, 1 do
			for dyValue = 0, 1 do
				local gx, gy = math.floor(c.x / spacing) + dxValue, math.floor(c.y / spacing) + dyValue
				local p = not At(gx, gy, c.z) and ground(gx * spacing, gy * spacing, c.z + rise, c.z - rise)
				if p and not At(gx, gy, p.z) then Add(gx, gy, p) end
			end
		end
	end
	local head = 1
	while head <= #pos do
		local p, gx, gy = pos[head], qx[head], qy[head]
		for dxValue = -1, 1 do
			for dyValue = -1, 1 do
				if dxValue ~= 0 or dyValue ~= 0 then
					local nx, ny = gx + dxValue, gy + dyValue
					local m = At(nx, ny, p.z)
					if m then
						local k = head < m and head * 65536 + m or m * 65536 + head
						if not tried[k] then
							tried[k] = true
							if link(p, pos[m]) then links[#links + 1] = head links[#links + 1] = m end
						end
					elseif #pos < maxNodes then
						local q = ground(nx * spacing, ny * spacing, p.z + rise, p.z - rise)
						if q and not At(nx, ny, q.z) and link(p, q) then
							m = Add(nx, ny, q)
							tried[head * 65536 + m] = true
							links[#links + 1] = head
							links[#links + 1] = m
						end
					end
				end
			end
		end
		head = head + 1
		if yield then yield() end
	end
	return pos, links
end
local function Largest(g)
	local _, n, sizes = Graph.Label(g.Adj, g.Count, nil, Yield)
	local best = 0
	for i = 1, n do if sizes[i] > best then best = sizes[i] end end
	return best
end
function Nav.GridRefine(halfExtent, spacing, inPieces)
	if not halfExtent or halfExtent <= 0 or (halfExtent > Nav.GRID_FINE_MAX_HALF and not inPieces) then return nil end
	local reach = halfExtent + spacing
	local fine = math.max(Nav.GRID_FINE_SPACING, math.ceil(reach / GRID_HALF_MAX))
	if fine > spacing * 0.5 then return nil end
	return reach, fine
end

--- The world's bounding box (mins, maxs), or nil.
function Nav.WorldBox()
	local world = game.GetWorld and game.GetWorld()
	if not (world and world.GetModelBounds) then return nil end
	local ok, mins, maxs = pcall(world.GetModelBounds, world)
	if ok and mins and maxs and maxs.x > mins.x and maxs.y > mins.y then return mins, maxs end
end

--- The 3D skybox room around the map's sky_camera as a box { MinX, MaxX, MinY, MaxY, MinZ, MaxZ }, or nil: a trace
--- from the camera along each axis finds its walls.
local function Clear(a, b) return not util.TraceLine({ start = a, endpos = b, mask = MASK_SOLID_BRUSHONLY }).Hit end

-- Whether a brush line joins the camera to (X, Y, Z): directly, or up to the ceiling over the point, across just under
-- it to the camera's column, then down to the camera.
local function Reaches(cam, x, y, z)
	local at = Vector(x, y, z + 16)
	if Clear(cam, at) then return true end
	local up = util.TraceLine({ start = at, endpos = Vector(x, y, z + 65536), mask = MASK_SOLID_BRUSHONLY })
	if up.StartSolid or not up.Hit then return false end
	local roof = up.HitPos.z - 8
	if roof <= cam.z then return false end
	local over = Vector(cam.x, cam.y, roof)
	return Clear(Vector(x, y, roof), over) and Clear(over, cam)
end

Nav.SKY_PLAY_AREAS = 48 -- navmesh areas sampled as known play area when checking the sky camera

Nav.SKY_PLAY_PROPS = 48 -- loose map props sampled as known play area when checking the sky camera
-- Classes a mapper never puts in a 3D skybox: things that move, open or are picked up.
Nav.SKY_PLAY_CLASSES = { "prop_physics*", "prop_door_rotating", "func_door*", "item_*", "weapon_*" }

-- Places surely in the play area: player spawns, the players, a spread of the map's navmesh areas, and loose props,
-- doors and pickups (a spawn room can be closed off from the rest, as on gm_genesis; a navmesh never covers the skybox,
-- and with neither a navmesh nor a spawn in the open, the props are what is left).
local function PlayArea()
	local out = {}
	for _, spawn in ipairs(ents.FindByClass("info_player_*")) do
		if IsValid(spawn) then out[#out + 1] = spawn:GetPos() end
	end
	for _, ply in ipairs(player.GetAll and player.GetAll() or {}) do
		if IsValid(ply) and ply:Alive() then out[#out + 1] = ply:GetPos() end
	end
	local props = 0
	for _, class in ipairs(Nav.SKY_PLAY_CLASSES) do
		for _, ent in ipairs(ents.FindByClass(class)) do
			if props >= Nav.SKY_PLAY_PROPS then break end
			if IsValid(ent) then out[#out + 1], props = ent:GetPos(), props + 1 end
		end
	end
	if navmesh and navmesh.IsLoaded and navmesh.IsLoaded() then
		local areas = navmesh.GetAllNavAreas()
		local stride = math.max(1, math.floor(#areas / Nav.SKY_PLAY_AREAS))
		for n = 1, #areas, stride do out[#out + 1] = areas[n]:GetCenter() end
	end
	return out
end

-- A real 3D skybox is a sealed room: no player spawn is in its camera's visibility set. Then that set says what is in
-- it, whatever a navmesh generated in there claims (gm_genesis: 10 066 areas up there, none of the 39 093 others).
local function SealedSky()
	if Nav.Sealed ~= nil then return Nav.Sealed end
	local cam, spawns = ents.FindByClass("sky_camera")[1], ents.FindByClass("info_player_*")
	local sealed = IsValid(cam) and cam.TestPVS and #spawns > 0 and cam or false
	for _, spawn in ipairs(sealed and spawns or {}) do
		if IsValid(spawn) and cam:TestPVS(spawn:GetPos() + Vector(0, 0, 40)) then sealed = false break end
	end
	Nav.Sealed = sealed
	return sealed
end

--- The 3D skybox camera's position, or false: no sky_camera, or one that reaches the play area (gm_genesis: it stands
--- in the open at the map's middle; then no space it reaches is a skybox). Found once per map.
function Nav.SkyCam()
	if Nav.SkyCamPos ~= nil then return Nav.SkyCamPos end
	local cam = ents.FindByClass("sky_camera")[1]
	local pos = IsValid(cam) and cam:GetPos() or false
	if pos then
		for _, at in ipairs(PlayArea()) do
			if Reaches(pos, at.x, at.y, at.z) then
				pos = false
				break
			end
		end
	end
	Nav.SkyCamPos = pos
	return pos
end
local function ForgetSkyCam() Nav.SkyCamPos, Nav.Sealed = nil, nil end -- asked before the map's entities exist, it found none
hook.Add("InitPostEntity", "TW_NavSkyCam", ForgetSkyCam)
hook.Add("PostCleanupMap", "TW_NavSkyCam", ForgetSkyCam)

--- Whether ground at (X, Y, Z) lies in the 3D skybox room: the room is sealed by brushes, so a clear brush line from its
--- camera reaches only its own space. The room's miniature hills and buildings hide much of its floor from the camera,
--- so a second way is tried: up to the ceiling over the point, across just under it to the camera's column, down to
--- the camera. Axis traces from the camera (Nav.FindSkyBox) stop on those same miniatures and miss most of the room
--- (gm_construct: a 570 u box in a room spanning the map 11 000 u up).
function Nav.InSkyRoom(x, y, z)
	local sealed = SealedSky()
	if sealed then return IsValid(sealed) and sealed:TestPVS(Vector(x, y, z + 8)) end
	local cam = Nav.SkyCam()
	return cam and Reaches(cam, x, y, z) or false
end

function Nav.FindSkyBox()
	local cam = ents.FindByClass("sky_camera")[1]
	if not IsValid(cam) then return nil end
	local p, out = cam:GetPos(), {}
	local function Wall(dx, dy, dz)
		util_TraceLine({ start = p, endpos = p + Vector(dx, dy, dz) * 32768, mask = MASK_SOLID_BRUSHONLY, output = out })
		return out.HitPos
	end
	local pad = 64
	return { MinX = Wall(-1, 0, 0).x - pad, MaxX = Wall(1, 0, 0).x + pad, MinY = Wall(0, -1, 0).y - pad, MaxY = Wall(0, 1, 0).y + pad,
		MinZ = Wall(0, 0, -1).z - pad, MaxZ = Wall(0, 0, 1).z + pad }
end

local function BuildFromGrid()
	local centers, src = GridCenters()
	Nav.FootOnly = false
	TW.Print(string.format("[TW] Nav: grid centered on %d %s", #centers, src))
	local minX, maxX, minY, maxY, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
	for _, c in ipairs(centers) do
		minX, maxX, minY, maxY = math.min(minX, c.x), math.max(maxX, c.x), math.min(minY, c.y), math.max(maxY, c.y)
		minZ, maxZ = math.min(minZ, c.z), math.max(maxZ, c.z)
	end
	local top, bottom = maxZ + 2500, minZ - 4000
	minX, maxX, minY, maxY = minX - GRID_MARGIN, maxX + GRID_MARGIN, minY - GRID_MARGIN, maxY + GRID_MARGIN
	local wmin, wmax = Nav.WorldBox()
	if wmin then
		minX, maxX, minY, maxY = math.min(minX, wmin.x), math.max(maxX, wmax.x), math.min(minY, wmin.y), math.max(maxY, wmax.y)
		-- Before any base the centers' height says nothing (player spawns can be in a room under the map): the columns
		-- run from the world's top to its bottom, so the open ground on top is found.
		if src ~= "bases" then top, bottom = wmax.z - 1, wmin.z + 1 end
	end
	local mid = Vector((minX + maxX) / 2, (minY + maxY) / 2, 0)
	local reach = math.max(GRID_MIN_REACH, math.max(maxX - minX, maxY - minY) / 2)
	local spacing = math.max(GRID_SPACING, math.ceil(reach / GRID_HALF_MAX))
	local fails

	-- One grid: samples every Spacing over Half cells each way from Mid, linked (Foot: with a soldier's box). Returns
	-- the graph.
	local function Lay(mid, half, spacing, foot)
	local g, index = NewGraph(), {}
	fails = { miss = 0, sky = 0, roof = 0, steep = 0, wet = 0 }

	for gx = -half, half do
		for gy = -half, half do
			local x, y = mid.x + gx * spacing, mid.y + gy * spacing
			local ground, why = Nav.GridGround(x, y, top, bottom)
			if ground then
				ground.z = ground.z + 4
				index[gx * 1024 + gy] = AddNode(g, ground)
			else
				fails[why] = fails[why] + 1
			end
			Yield()
		end
	end

	local hullTr = {}
	local hullData = { mins = foot and FOOT_MINS or HULL_MINS, maxs = foot and FOOT_MAXS or HULL_MAXS, mask = MASK_PLAYERSOLID_BRUSHONLY, output = hullTr,
		filter = foot and FootFilter or nil }
	local up = Vector(0, 0, foot and 20 or 40)
	local function Clear(p, q)
		hullData.start, hullData.endpos = p + up, q + up
		util_TraceHull(hullData)
		return not hullTr.Hit
	end
	Nav.GridBent = 0
	local cut = {}
	for gx = -half, half do
		for gy = -half, half do
			local a = index[gx * 1024 + gy]
			if a then
				for dxValue = 0, 1 do
					for dyValue = -1, 1 do
						if dxValue == 1 or dyValue == 1 then
							local b = index[(gx + dxValue) * 1024 + gy + dyValue]
							if b then
								local ok, why = Nav.GridLink(g.Pos[a], g.Pos[b], spacing, Clear, Nav.GridGround, foot and Nav.FOOT_GRADE or nil)
								if ok then
									Link(g, a, b)
									Link(g, b, a)
								else
									cut[why] = (cut[why] or 0) + 1
								end
							end
						end
					end
				end
			end
			Yield()
		end
	end

	local cuts = {}
	for k, v in pairs(cut) do cuts[#cuts + 1] = k .. " " .. v end
	table.sort(cuts)
	TW.Print(string.format("[TW] Nav: grid of %d nodes at %d u (columns refused: %d miss, %d sky, %d roof, %d steep, %d wet); links bent over %d crests; cut: %s", g.Count, spacing, fails.miss, fails.sky, fails.roof, fails.steep, fails.wet, Nav.GridBent, table.concat(cuts, ", ")))
	return g
	end

	-- A grid grown from the centers on foot (Nav.GridFlood), as a graph.
	local function Flood(step)
		local tr = {}
		local data = { mins = FOOT_MINS, maxs = FOOT_MAXS, mask = MASK_PLAYERSOLID_BRUSHONLY, output = tr, filter = FootFilter }
		local up = Vector(0, 0, 20)
		local function Clear(p, q)
			data.start, data.endpos = p + up, q + up
			util_TraceHull(data)
			return not tr.Hit
		end
		local pos, links = Nav.GridFlood(centers, step, step * Nav.FOOT_GRADE, function(x, y, zTop, zBottom)
			local p = Nav.GridGround(x, y, zTop, zBottom)
			if p then p.z = p.z + 4 end
			return p
		end, function(a, b) return (Nav.GridLink(a, b, step, Clear, Nav.GridGround, Nav.FOOT_GRADE)) end, Nav.FLOOD_MAX, Yield)
		local f = NewGraph()
		for i = 1, #pos do AddNode(f, pos[i]) end
		for i = 1, #links, 2 do
			Link(f, links[i], links[i + 1])
			Link(f, links[i + 1], links[i])
		end
		return f
	end

	local g = Lay(mid, math.ceil(reach / spacing), spacing)
	local fineLaid, fineMid, fineHalf = false, nil, nil
	-- Small ground (Nav.GridRefine): lay the grid again over the ground just found, finer.
	if g.Count > 0 then
		local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
		for n = 1, g.Count do
			local q = g.Pos[n]
			x0, x1, y0, y1 = math.min(x0, q.x), math.max(x1, q.x), math.min(y0, q.y), math.max(y1, q.y)
		end
		local fineReach, fineSpacing = Nav.GridRefine(math.max(x1 - x0, y1 - y0) / 2, spacing, Largest(g) < g.Count * Nav.FOOT_MAIN_SHARE)
		if fineReach then
			fineMid, fineHalf = Vector((x0 + x1) / 2, (y0 + y1) / 2, 0), math.ceil(fineReach / fineSpacing)
			local fine = Lay(fineMid, fineHalf, fineSpacing)
			if fine.Count > g.Count then g, spacing, fineLaid = fine, fineSpacing, true end
		end
	end
	-- Small or no ground: is it one piece, and where the players spawn? If not, the same grid linked on foot or one
	-- grown from the spawns (whichever holds together better) replaces it when it is at least FOOT_GAIN better.
	if g.Count == 0 or fineLaid then
		local hullLargest, covered = Largest(g), Nav.GridCovered(g.Pos, centers, spacing * 1.5)
		if g.Count == 0 or hullLargest < g.Count * Nav.FOOT_MAIN_SHARE or covered < Nav.FOOT_COVER
			or math.sqrt(hullLargest) * spacing < Nav.FOOT_DRIVE_SIDE then
			local fine = Nav.GRID_FINE_SPACING
			local best, how = Flood(fine), "grown from the spawns"
			local bestLargest = Largest(best)
			if fineLaid then
				local foot = Lay(fineMid, fineHalf, spacing, true)
				local footLargest = Largest(foot)
				if footLargest >= bestLargest then best, bestLargest, how, fine = foot, footLargest, "the same grid", spacing end
			end
			if Nav.GridFootOnly(hullLargest, g.Count, bestLargest, covered, spacing) then
				TW.Print(string.format("[TW] Nav: a vehicle cannot use this ground (largest piece %d of %d nodes, %d%% of spawns reached); linked on foot, %s (%d nodes, largest piece %d)",
					hullLargest, g.Count, covered * 100, how, best.Count, bestLargest))
				g, spacing, Nav.FootOnly = best, fine, true
			end
		end
	end
	if g.Count == 0 then
		TW.Print(string.format("[TW] Nav: grid found no ground (%d centers, mid %d %d, z %d..%d, spacing %d): %d miss, %d sky, %d roof, %d steep, %d wet",
			#centers, mid.x, mid.y, top, bottom, spacing, fails.miss, fails.sky, fails.roof, fails.steep, fails.wet))
		-- What the column over the first center met on its way down, for whoever reads the console.
		local c, z, steps = centers[1], top, {}
		local out = {}
		for _ = 1, 6 do
			util_TraceLine({ start = Vector(c.x, c.y, z), endpos = Vector(c.x, c.y, bottom), mask = MASK_SOLID_BRUSHONLY, output = out })
			steps[#steps + 1] = string.format("from %d: %s z %d%s%s, left solid at %.3f, above %d", z, out.Hit and "hit" or "no hit", out.HitPos.z,
				out.StartSolid and " startsolid" or "", out.HitSky and " sky" or "", out.FractionLeftSolid or -1, util.PointContents(out.HitPos + Vector(0, 0, 8)))
			if not out.Hit then break end
			z = (out.StartSolid and z or out.HitPos.z) - Nav.GRID_ROOF_SKIP
		end
		TW.Print(string.format("[TW] Nav: column over the first center (%d %d %d): %s", c.x, c.y, c.z, table.concat(steps, "; ")))
	end
	return g
end

-- Build orchestration ----------------------------------------------------------------------------

-- Coverage (auto source only): a navmesh or node graph with no node within COVER_DIST of some base leaves that base
-- without spawn spots or routes, and node graphs that are mostly islands (largest connected piece under MIN_MAIN_SHARE
-- of the nodes; gm_freespace_09_extended: 909 nodes in ~470 pieces, a base 14.8k u from any node) give no routes
-- across the map. Either way the grid, which is sized to cover every base, is used instead.
-- Before any base, a graph must span at least MIN_MAP_SHARE of the world's floor plan (gm_desertdriving_2017: the
-- navmesh covers only the spawn room under the map, about 7%, and every war and soldier was placed in it).
local COVER_DIST, MIN_MAIN_SHARE, MIN_MAP_SHARE = 1500, 0.4, 0.15

--- The share of the world's floor plan (x-y box) that G's nodes span; 1 when the world has no box.
function Nav.MapShare(g)
	local wmin, wmax = Nav.WorldBox()
	if not wmin or g.Count == 0 then return wmin and 0 or 1 end
	local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
	for n = 1, g.Count do
		local q = g.Pos[n]
		x0, x1, y0, y1 = math.min(x0, q.x), math.max(x1, q.x), math.min(y0, q.y), math.max(y1, q.y)
	end
	return (x1 - x0) * (y1 - y0) / ((wmax.x - wmin.x) * (wmax.y - wmin.y))
end

--- Is the graph in use one a war must not start on: no base yet, auto source, and a navmesh or AI-node graph that
--- spans under MIN_MAP_SHARE of the map (built before that rule, or the map changed under it)? "Start war" then
--- rebuilds first.
function Nav.Stale()
	if not Nav.Ready or Nav.Source == "grid" or Nav.SourceSetting() ~= "auto" or #TW.ActiveBases() > 0 then return false end
	return Nav.MapShare({ Pos = Nav.Pos, Count = Nav.Count }) < MIN_MAP_SHARE
end

local function LargestShare(g)
	local _, n, sizes = Graph.Label(g.Adj, g.Count, nil, Yield)
	local best = 0
	for i = 1, n do if sizes[i] > best then best = sizes[i] end end
	return g.Count > 0 and best / g.Count or 0
end

--- Distance from the first base with no graph node within COVER_DIST to its nearest node; nil when every base is covered.
local function UncoveredDist(g, bases)
	local lim = COVER_DIST * COVER_DIST
	for _, p in ipairs(bases) do
		local best = math.huge
		for n = 1, g.Count do
			local distSqr = g.Pos[n]:DistToSqr(p)
			if distSqr < best then best = distSqr if distSqr < lim then break end end
			if n % 2048 == 0 then Yield() end
		end
		if best >= lim then return math.sqrt(best) end
	end
end

local function Skip(source, why) TW.Print(string.format("[TW] Nav: %s not used (%s); TW's own grid covers the map instead", source, why)) end

local SOURCES, Warned = { auto = true, navmesh = true, ain = true, grid = true }, nil
--- The tw_nav_source to build from: a value that is not a source warns once (per value) and builds as auto.
function Nav.SourceSetting()
	local setting = string.lower(TW.CV.NavSource:GetString())
	if SOURCES[setting] then return setting end
	if Warned ~= setting then
		Warned = setting
		TW.Print(string.format("[TW] tw_nav_source \"%s\" is not a source (auto, navmesh, ain or grid): building as auto", setting))
	end
	return "auto"
end

function Nav.Build(force)
	if TW.JobRunning("nav_build") then return end
	if Nav.Ready and not force then return end

	local forced = Nav.SourceSetting()
	local bases, builtFor = {}, {}
	for _, b in ipairs(TW.ActiveBases()) do bases[#bases + 1] = b:GetPos() builtFor[b] = true end
	Nav.BuiltFor = builtFor
	TW.Job("nav_build", function()
		local g
		if forced == "auto" or forced == "navmesh" then
			g = BuildFromNavmesh()
			local far = g and forced == "auto" and UncoveredDist(g, bases)
			if far then Skip("navmesh", string.format("a base is %d u from it", far)) g = nil end
			local share = g and forced == "auto" and #bases == 0 and Nav.MapShare(g)
			if share and share < MIN_MAP_SHARE then
				Skip("navmesh", string.format("it spans %d%% of the map", math.floor(share * 100))) g = nil
			end
			if g then return Finalize(g, "navmesh") end
		end
		if forced == "auto" or forced == "ain" then
			g = BuildFromAIN()
			if g and forced == "auto" then
				local share, far = LargestShare(g), UncoveredDist(g, bases)
				if share < MIN_MAIN_SHARE then
					Skip("ai nodes", string.format("largest connected piece is %d%% of %d nodes", math.floor(share * 100), g.Count))
					g = nil
				elseif far then
					Skip("ai nodes", string.format("a base is %d u from any node", far))
					g = nil
				elseif #bases == 0 and Nav.MapShare(g) < MIN_MAP_SHARE then
					Skip("ai nodes", string.format("they span %d%% of the map", math.floor(Nav.MapShare(g) * 100)))
					g = nil
				end
			end
			if g then return Finalize(g, "ai nodes") end
		end
		Finalize(BuildFromGrid(), "grid")
	end)
end

--- True when a base the current graph was not built for has no node within COVER_DIST (placed after the build, outside
--- the grid or beyond a partial navmesh). Each base triggers at most one rebuild: the rebuild records it in BuiltFor.
local function NeedsCover()
	if not Nav.Ready or Nav.SourceSetting() ~= "auto" then return false end
	local builtFor = Nav.BuiltFor or {}
	for _, b in ipairs(TW.ActiveBases()) do
		if not builtFor[b] then
			local n, d2 = Nav.Nearest(b:GetPos())
			if not n or d2 >= COVER_DIST * COVER_DIST then return true end
		end
	end
	return false
end

hook.Add("InitPostEntity", "TW_NavBuild", function() timer.Simple(4, function() Nav.Build() end) end)
-- No usable graph yet (a map with neither navmesh nor nodes whose first grid found no ground): build again around the
-- players and bases once there are some.
timer.Create("TW_NavRetry", 10, 0, function()
	if TW.JobRunning("nav_build") then return end
	if Nav.Ready then
		if NeedsCover() then Nav.Build(true) end
		return
	end
	if #player.GetAll() > 0 or #TW.ActiveBases() > 0 then Nav.Build(true) end
end)
concommand.Add("tw_nav_rebuild", function(ply)
	if not TW.Allowed(ply, "destructive") then return end
	Nav.Build(true)
end, nil, "Rebuild TW's navigation for this map (slow; the result is cached).")

-- Queries ----------------------------------------------------------------------------------------

--- Nearest node to Pos (optionally restricted to a connected component, and to nodes Ok(pos, nodePos) accepts, tested
--- only on a node closer than the best so far; with none accepted, the nearest). Returns id, distSqr.
-- Ok is a trace (a soldier's walk to the node): it runs on at most OK_TRIES candidates of the ring search, and when none
-- passes, the plain nearest node is the answer. Unbounded, a squad walled off from every node near it traced every node
-- of its rings and then every node of the map in one job slice (live: 50-110 ms slices in a city war).
local OK_TRIES = 16
--- Pause: the caller is a job that may be paused (the whole-map fallback then yields; it ran 232 ms in one slice).
function Nav.Nearest(pos, comp, ok, pause)
	if not Nav.Ready or not Nav.InWorld(pos) then return end
	local cx, cy = Cell(pos)
	local best, bestD = nil, math.huge
	local hash, nPos, nComp = Nav.Hash, Nav.Pos, Nav.Comp
	local tries = 0

	for ring = 0, 4 do
		for x = cx - ring, cx + ring do
			for y = cy - ring, cy + ring do
				if ring == 0 or x == cx - ring or x == cx + ring or y == cy - ring or y == cy + ring then
					local bucket = hash[CellKey(x, y)]
					if bucket then
						for i = 1, #bucket do
							local n = bucket[i]
							if not comp or nComp[n] == comp then
								local distSqr = nPos[n]:DistToSqr(pos)
								if distSqr < bestD then
									if not ok then
										best, bestD = n, distSqr
									elseif tries < OK_TRIES then
										tries = tries + 1
										if ok(pos, nPos[n]) then best, bestD = n, distSqr end
									end
								end
							end
						end
					end
				end
			end
		end
		-- Anything found within this ring is guaranteed closer than anything two rings out.
		if best and bestD < ((ring) * CELL) ^ 2 then break end
	end

	if not best and ok then return Nav.Nearest(pos, comp, nil, pause) end
	if not best then
		for n = 1, Nav.Count do
			if pause and n % 2000 == 0 then Yield() end
			if not comp or nComp[n] == comp then
				local distSqr = nPos[n]:DistToSqr(pos)
				if distSqr < bestD then best, bestD = n, distSqr end
			end
		end
	end

	return best, bestD
end

-- A* (binary heap, generation-stamped scratch arrays) ---------------------------------------------

local GScore, Came, Stamp, Closed = {}, {}, {}, {}
local Gen = 0
local SliceT = 0
local Empty = {}

local HeapPush, HeapPop = Graph.Heap()

-- Route modes (learned per goal area and vehicle size through TW.Adapt, see Unit:Repath): 1 = shortest, 2 = stay on wide
-- roads and hard ground, 3 = a deliberately different route (per-node cost jitter) for when the others got stuck.
Nav.Modes = { "std", "wide", "alt" }
local NARROW_K, ROUGH_K = { 2, 5, 3 }, { 0.3, 1, 0.5 }

--- "Got stuck here" (field channel "stuck"): a one-off blocker (a wedged unit, a prop) fades, a real choke stays
--- costly while it keeps happening.
function Nav.MarkBad(pos, weight, radius)
	if Nav.InWorld(pos) then TW.Field.Deposit("stuck", pos.x, pos.y, weight, radius or 350, CurTime()) end
end

local function PruneBad() TW.Field.Prune(CurTime()) Nav.BadCount = TW.Field.Count() end

local function NodePenalty(pos, avoid)
	local penalty = 0
	for i = 1, #avoid do
		local entry = avoid[i]
		local center = entry[1]
		if entry[4] then -- flat (x/y only): learned choke cells carry no height
			local dx, dy = pos.x - center.x, pos.y - center.y
			if dx * dx + dy * dy < entry[2] then penalty = penalty + entry[3] end
		elseif pos:DistToSqr(center) < entry[2] then penalty = penalty + entry[3] end
	end
	return penalty
end

--- Returns an array of node ids from Start to Goal, or nil. Avoid = { {pos, radiusSqr, weight[, flat]}, ... }.
--- Width (hull width the vehicle needs) and Mode (1..3) shape the cost; Seed varies mode 3. Yields inside the nav_solve job.
local STEEP_K = 8
local HARD_NARROW = 0.5
local SHORE_K = 1.5
local function AStar(start, goal, avoid, maxIter, width, mode, seed, strict, allowWater, loss)
	Gen = Gen + 1
	local nPos, nAdj, nWid, nRough, stuck, fRead = Nav.Pos, Nav.Adj, Nav.Wid or Empty, Nav.Rough or Empty, TW.Field.Chan("stuck"), TW.Field.Read
	local trap = TW.Field.Chan("trap")
	local lossC, lossK = loss and TW.Field.Ch[loss], TW.Field.LOSS_K
	local oldC, oldK = TW.Field.Ch.old, TW.Field.OLD_K -- remembered killing ground (sv_memory.lua), the same for every side
	local nWater, nShore, nWetL = Nav.Water or Empty, Nav.ShoreN or Empty, Nav.WetL or Empty
	local goalPos = nPos[goal]
	local size, now = 0, CurTime()
	local narrowK, roughK = NARROW_K[mode] or 2, ROUGH_K[mode] or 0.3
	width = width or 0
	seed = seed or 0
	local gen0 = Nav.Generation
	SliceT = SysTime()
	local stats = Nav.Stats

	Stamp[start], GScore[start], Came[start], Closed[start] = Gen, 0, nil, nil
	size = HeapPush(size, start, nPos[start]:Distance(goalPos))

	local iter = 0
	while size > 0 do
		local cur
		cur, size = HeapPop(size)
		if cur == goal then
			Nav.LastIter = iter
			local out, n = {}, goal
			while n do
				out[#out + 1] = n
				n = Came[n]
			end
			-- reverse in place
			local outLen = #out
			for i = 1, math_floor(outLen / 2) do out[i], out[outLen - i + 1] = out[outLen - i + 1], out[i] end
			return out
		end

		if Closed[cur] ~= Gen then
			Closed[cur] = Gen
			iter = iter + 1
			if iter > maxIter then Nav.LastIter = iter return end
			-- One node costs up to ~0.5 ms (avoid zones and field reads for every neighbour), so the budget is checked every
			-- 16 nodes: at 192 a single slice ran 56-88 ms in a large war.
			if iter % 16 == 0 then
				local gap = (SysTime() - SliceT) * 1000
				if gap > (stats.WorstGapMs or 0) then stats.WorstGapMs = gap end
				Yield() -- the shared scratch arrays are only touched by this job, so waiting mid-search is safe
				SliceT = SysTime()
				if Nav.Generation ~= gen0 then return end -- graph rebuilt underneath us
			end

			local curPos, curG = nPos[cur], GScore[cur]
			local adjList = nAdj[cur]
			for i = 1, #adjList do
				local nb = adjList[i]
				local nodeWidth = nWid[nb]
				-- A gap under half the hull width the vehicle needs is not a cheaper route, it is a wall: vehicles drove
				-- into spaces their size could never pass and wedged there. Walkers (Width 0) are unaffected.
				local wet = width > 0 and not allowWater and (nWater[nb] or nWetL[cur * LINK_K + nb])
				if Closed[nb] ~= Gen and not (strict and ((nodeWidth and nodeWidth < width * HARD_NARROW) or wet) and nb ~= goal) then
					local nbPos = nPos[nb]
					local costMul = 1
					if avoid then costMul = costMul + NodePenalty(nbPos, avoid) end
					if nodeWidth and nodeWidth < width then costMul = costMul + (1 - nodeWidth / width) * narrowK end
					if nRough[nb] then costMul = costMul + roughK end
					if wet then costMul = costMul + 8 end -- soft pass only: water is a last resort for vehicles
					if width > 0 and nShore[nb] then costMul = costMul + SHORE_K end -- live: wide hulls slid off lake edges
					costMul = costMul + fRead(stuck, nbPos.x, nbPos.y, now) + fRead(trap, nbPos.x, nbPos.y, now)
					if lossC then costMul = costMul + lossK * fRead(lossC, nbPos.x, nbPos.y, now) end
					if oldC then costMul = costMul + oldK * fRead(oldC, nbPos.x, nbPos.y, now) end
					if mode == 3 then costMul = costMul + ((nb * 7919 + seed * 104729) % 1009) / 1009 * 0.9 end
					local stepLen = curPos:Distance(nbPos)
					if width > 0 then -- vehicles: steep links (stairs, ramps over ~14 degrees) cost more; walkers do not care
						local dz = math.abs(nbPos.z - curPos.z)
						local h2 = stepLen * stepLen - dz * dz
						if dz > 0.25 * stepLen then costMul = costMul + (h2 > 1 and dz / math_sqrt(h2) - 0.25 or 4) * STEEP_K end
					end
					local tentative = curG + stepLen * costMul
					if Stamp[nb] ~= Gen or tentative < GScore[nb] then
						Stamp[nb], GScore[nb], Came[nb], Closed[nb] = Gen, tentative, cur, nil
						size = HeapPush(size, nb, tentative + nbPos:Distance(goalPos))
					end
				end
			end
		end
	end
	Nav.LastIter = iter
end

-- Hull-aware smoothing (task mobility-2: wide hulls scraped walls on bigcity street corners). Traces are world-only
-- (props move, units are handled by the drive probe) and time-sliced with the search.
local WallTr = { mask = MASK_PLAYERSOLID_BRUSHONLY, output = {} }
-- A straight leg's water: hull traces do not see it, so a corner cut over a lake shore looked clear (live: gm_construct).
--- True when the straight leg A -> B is dry at its ground (WetUnder) every 64 u (at most 16, the ends excluded): a line
--- out of a wet basin runs above the water in its dip (live ws44 emp_insurrection_rc4).
function Nav.LegDry(a, b)
	if not Nav.HasWater then return true end
	return not LinkWet(a, b)
end
local LIFT, Traces = Vector(0, 0, 48), 0
local function Sliced() Traces = Traces + 1 if Traces % 16 == 0 then Yield() end end
local function HullClear(a, b, half)
	WallTr.start, WallTr.endpos = a + LIFT, b + LIFT
	WallTr.mins, WallTr.maxs = Vector(-half, -half, 0), Vector(half, half, 40)
	util_TraceHull(WallTr)
	Sliced()
	return not WallTr.output.Hit
end
local function WallDist(p, dir, range)
	WallTr.start, WallTr.endpos = p + LIFT, p + LIFT + dir * range
	util_TraceLine(WallTr)
	Sliced()
	return (WallTr.output.Fraction or 1) * range
end

-- Drops near-collinear nodes so vehicles get a few long legs instead of dozens of short ones. With a hull width, a node is
-- only dropped when the straight leg past it is clear for that hull, and every kept waypoint is moved toward the middle
-- of the corridor (between the walls within reach), so a wide vehicle following the legs keeps its flanks off the walls.
-- Always builds new vectors: the inputs are the graph's own node positions.
-- The off-graph final leg: a goal ground-snapped to the foot of a cliff beside its node (live: emp_blackmountain, 385 u
-- below over 43 u) is reached at the node instead. Arrival is judged in 2D, so the order still completes.
Nav.CLIFF_DZ, Nav.CLIFF_SLOPE = 160, 1.5
--- To, or Last when the leg Last -> To climbs or drops more than CLIFF_DZ at a slope steeper than CLIFF_SLOPE.
function Nav.EndLeg(last, to)
	if not last then return to end
	local dz = math.abs(to.z - last.z)
	if dz <= Nav.CLIFF_DZ then return to end
	local dx, dy = to.x - last.x, to.y - last.y
	if dz > Nav.CLIFF_SLOPE * math.sqrt(dx * dx + dy * dy) then return last end
	return to
end

local function Simplify(ids, from, to, width)
	local nPos = Nav.Pos
	local half = math.min((width or 0) * 0.5, 120)
	local pts = { from }
	for i = 1, #ids do pts[#pts + 1] = nPos[ids[i]] end
	pts[#pts + 1] = Nav.EndLeg(#ids > 0 and nPos[ids[#ids]] or nil, to)

	local out = { pts[1] }
	for i = 2, #pts - 1 do
		local a, midPt, c = out[#out], pts[i], pts[i + 1]
		local leg1, leg2 = (midPt - a), (c - midPt)
		leg1.z, leg2.z = 0, 0
		local len1, len2 = leg1:Length(), leg2:Length()
		local keep = len1 > 1 and len2 > 1 and leg1:Dot(leg2) / (len1 * len2) < 0.985 or math.abs(midPt.z - a.z) > 96
		if keep or a:DistToSqr(midPt) > 2500 * 2500 or (half > 0 and not HullClear(a, c, half)) or not Nav.LegDry(a, c) then out[#out + 1] = midPt end
	end
	out[#out + 1] = pts[#pts]
	if half > 0 then
		local range = half + 100
		for i = 2, #out - 1 do
			local dir = out[i + 1] - out[i - 1]
			dir.z = 0
			local dirLen = dir:Length()
			if dirLen > 1 then
				local side = Vector(-dir.y / dirLen, dir.x / dirLen, 0)
				local shift = (WallDist(out[i], side, range) - WallDist(out[i], side * -1, range)) * 0.5
				if Nav.ShiftOk(out[i], out[i] + side * shift, half) then out[i] = out[i] + side * shift end
			end
		end
	end
	table.remove(out, 1) -- the vehicle is already at From
	return out
end

-- Request queue (drained by the nav_solve job) -------------------------------------

Nav.Queue = Nav.Queue or {}
Nav.Stats = Nav.Stats or { Searches = 0, Fails = 0, Iter = 0, MaxIter = 0, WorstSliceMs = 0, WorstSearchMs = 0, TotalMs = 0 }

--- Asynchronously finds a path. Callback(pathVectors|nil, why). Requester is any table (dedupes requests).
--- Opts (all optional): Width = hull width the vehicle needs, Mode = 1..3 (see Nav.Modes), Seed = variation for mode 3.
function Nav.Request(requester, from, to, avoid, callback, opts)
	-- A newer ask keeps the older one's place. A vehicle (it gives its Width) goes ahead of the squads: it stands still
	-- for its route, and waited behind thirty of theirs (live: "pathwait" stalls).
	local queue, at = Nav.Queue, nil
	for i = 1, #queue do if queue[i].Requester == requester then at = i break end end
	local req = { Requester = requester, From = from, To = to, Avoid = avoid, Callback = callback, Opts = opts }
	if at then queue[at] = req
	else
		at = #queue + 1
		if opts and opts.Width then
			at = 1
			while queue[at] and queue[at].Opts and queue[at].Opts.Width do at = at + 1 end
		end
		table.insert(queue, at, req)
	end
	if not TW.JobRunning("nav_solve") then TW.Job("nav_solve", Nav.Drain) end
end

local ISLAND_REACH2, ISLAND_JOIN2 = 1500 * 1500, 3000 * 3000
--- Start and goal nodes for a route (and why there are none). The goal decides the component: a vehicle within 900 u
--- of the goal's piece routes from it. Else its own piece, while that comes within ISLAND_REACH of the goal; a piece
--- that does not is an island (kerbs, pads, fenced yards, a basin) and the vehicle joins the goal's piece at its node
--- nearest the vehicle when that is within ISLAND_JOIN (live ws43: a base's large piece joined 19800 u away, a straight
--- drive across the map).
function Nav.Ends(from, to, reach)
	local goalNode = Nav.Nearest(to, nil, nil, true)
	local near, nearDistSqr
	if goalNode then
		near, nearDistSqr = Nav.Nearest(from, Nav.Comp[goalNode], reach, true)
		if near and nearDistSqr < 900 * 900 then return near, goalNode end
	end
	local startNode = Nav.Nearest(from, nil, reach, true)
	if not startNode then return nil, nil, "nonav" end
	local own = Nav.Nearest(to, Nav.Comp[startNode], nil, true)
	if own and Nav.Pos[own]:DistToSqr(to) <= ISLAND_REACH2 then return startNode, own end
	if near and nearDistSqr < ISLAND_JOIN2 then
		local stats = Nav.Stats
		stats.IslandJoins = (stats.IslandJoins or 0) + 1
		if stats.IslandJoins <= 3 then TW.Print(string.format("[TW] Nav: island start at %.0f %.0f joins the goal's piece %.0f u away", from.x, from.y, math.sqrt(nearDistSqr))) end
		return near, goalNode
	end
	if not own then return startNode, nil, "nogoal" end
	return startNode, own
end

local function Solve(req)
	if not Nav.Ready then return nil, "nonav" end
	TW.JobNote("nav ends")
	local endsAt = SysTime()
	local startNode, goalNode, why = Nav.Ends(req.From, req.To, req.Opts and req.Opts.Reach)
	local endsMs = (SysTime() - endsAt) * 1000
	if endsMs > (Nav.Stats.WorstEndsMs or 0) then Nav.Stats.WorstEndsMs = endsMs end
	if not startNode then return nil, why end
	if not goalNode then return nil, why end
	if startNode == goalNode then return { Nav.EndLeg(Nav.Pos[goalNode], req.To) }, "ok" end

	local opts = req.Opts or {}
	-- Strict first (gaps far narrower than the hull are walls); a map whose only way out is measured narrower (dense
	-- city blocks) falls back to the soft penalty rather than leaving the vehicle with no route at all.
	TW.JobNote(string.format("nav search avoid %d width %d mode %s", req.Avoid and #req.Avoid or 0, opts.Width or 0, tostring(opts.Mode)))
	local ids = AStar(startNode, goalNode, req.Avoid, 40000, opts.Width, opts.Mode, opts.Seed, (opts.Width or 0) > 0, opts.Water, opts.Loss)
	if not ids and (opts.Width or 0) > 0 then
		Nav.Stats.StrictMiss = (Nav.Stats.StrictMiss or 0) + 1
		ids = AStar(startNode, goalNode, req.Avoid, 40000, opts.Width, opts.Mode, opts.Seed, false, opts.Water, opts.Loss)
	end
	if not ids then return nil, "noroute" end
	if opts.Raw then -- every node (soldiers pull the string from where they stand: NC.WaypointPick)
		local out, nPos = {}, Nav.Pos
		for i = 1, #ids do out[i] = nPos[ids[i]] end
		out[#out + 1] = Nav.EndLeg(nPos[ids[#ids]], req.To)
		return out, "ok"
	end
	TW.JobNote("nav simplify")
	return Simplify(ids, req.From, req.To, opts.Width), "ok"
end

function Nav.Drain()
	local stats = Nav.Stats
	while #Nav.Queue > 0 do
		local req = table.remove(Nav.Queue, 1)
		local t0 = SysTime()
		local ok, path, why = pcall(Solve, req)
		if not ok then ErrorNoHalt("[TW] path: " .. tostring(path) .. "\n") path, why = nil, "error" end
		local ms = (SysTime() - t0) * 1000 -- includes time spent yielded; the slice cost is bounded by the scheduler budget
		stats.Searches, stats.Iter = stats.Searches + 1, stats.Iter + (Nav.LastIter or 0)
		stats.MaxIter = math.max(stats.MaxIter, Nav.LastIter or 0)
		stats.TotalMs = stats.TotalMs + ms
		if not path then stats.Fails = stats.Fails + 1 end
		TW.JobNote("nav callback")
		local calledAt = SysTime()
		req.Callback(path, why)
		local callMs = (SysTime() - calledAt) * 1000
		if callMs > (stats.WorstCallbackMs or 0) then stats.WorstCallbackMs = callMs end
		Yield()
	end
end

timer.Create("TW_NavCacheFlush", 30, 0, function() if TW.CV.Enabled:GetBool() then PruneBad(CurTime()) end end)

--- Synchronous helper for setup code (zone generation). Not for per-tick use.
function Nav.Connected(a, b)
	local nodeA, nodeB = Nav.Nearest(a), Nav.Nearest(b)
	return nodeA and nodeB and Nav.Comp[nodeA] == Nav.Comp[nodeB]
end
