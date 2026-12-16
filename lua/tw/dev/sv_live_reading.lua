-- Dev tool (lua/tw/dev is never shipped): runs the Reading (lua/tw/sv_reading.lua) over the map
-- that is loaded, to judge it on real places. `tw_live_reading` (host or console) walks a grid of columns over the
-- world's bounds, finds up to LEVELS floors in each column, reads each floor spot and writes data/tw_live/reading.json:
-- counts per kind, a top-down picture of the highest floor, a second picture of what is built ("#" a made floor with
-- built sides, "=" a made floor, "+" built sides on earth, "." land), and a few sample spots of each kind to look at.
-- Read-only: traces only, nothing is spawned or changed. A slice stops after SLICE_MS, so a big map cannot stall a tick.
include("tw/sv_reading.lua")
local R = TW.Reading
local COLS_MAX, LEVELS, SLICE_MS, SAMPLES = 61, 4, 2, 6
local LETTER = { open = "o", interior = "I", roof = "R", choke = "c", edge = "e", wall = "w", street = "s", water = "~", void = " " }

-- Only the map counts: its brushes, static props, brush entities, doors and the mapper's dynamic props.
local function OfMap(ent)
	local class = ent:GetClass()
	return class:find("^func_") ~= nil or class == "prop_door_rotating" or class == "prop_dynamic"
end
-- One trace table, its result table and three vectors are reused by every query, so a query allocates as little as the
-- engine allows (fresh ones cost about 1.5 KB a query, and the garbage set how often the collector stalled).
local A, B, C, TR = Vector(), Vector(), Vector(), {}
local T = { mask = MASK_PLAYERSOLID, filter = OfMap, start = A, endpos = B, output = TR }
local function Trace(from, to) T.start, T.endpos = from, to return util.TraceLine(T) end
local function TraceXYZ(x, y, z, x2, y2, z2) A:SetUnpacked(x, y, z) B:SetUnpacked(x2, y2, z2) T.start, T.endpos = A, B return util.TraceLine(T) end
-- Built, not grown: the surface is not terrain (a displacement) and not earth, grass, sand, snow or leaves.
local GROWN = { [MAT_DIRT] = true, [MAT_GRASS] = true, [MAT_SAND] = true, [MAT_SNOW] = true, [MAT_FOLIAGE] = true, [MAT_SLOSH] = true }
local function Built(tr) return tr.Hit and tr.HitTexture ~= "**displacement**" and not GROWN[tr.MatType] end

local Ctx = {
	Probe = function(x, y, z)
		local tr = TraceXYZ(x, y, z + 48, x, y, z - R.DROP - 64)
		if tr.StartSolid then return nil, false, true, Built(tr) end
		if not tr.Hit then return nil end
		local hx, hy, hz = tr.HitPos:Unpack()
		C:SetUnpacked(hx, hy, hz + 4)
		return hz, bit.band(util.PointContents(C), CONTENTS_WATER) ~= 0, false, Built(tr)
	end,
	Line = function(x, y, z, x2, y2)
		local tr = TraceXYZ(x, y, z + 40, x2, y2, z + 40)
		return tr.Hit, Built(tr)
	end,
	Sky = function(x, y, z)
		local tr = TraceXYZ(x, y, z + 8, x, y, z + 4096)
		if tr.Hit and not tr.HitSky then return tr.HitPos.z - z end
	end,
}

-- The floors under one column, highest first: each is ground with room for a man over it. Above the map and deep
-- inside solid the walk down takes long steps; for 1024 u under a floor it takes short ones, so storeys are found.
local function Floors(x, y, top, bottom)
	local floors, z, long, last = {}, top, math.max(64, (top - bottom) / 48), nil
	for _ = 1, 240 do
		if #floors >= LEVELS or z <= bottom then break end
		local from = Vector(x, y, z)
		if not util.IsInWorld(from) then
			z = z - ((last and last - z < 1024) and 64 or long)
		else
			local tr = Trace(from, Vector(x, y, bottom))
			if tr.StartSolid then z = z - 64
			elseif not tr.Hit then break
			else
				-- A tool texture (nodraw, clip) is the hidden side of something sealed, not a floor (seen on rp_city17_build210:
				-- a "choke" on TOOLS/TOOLSNODRAW 700 u up inside a building's shell).
				local tool = type(tr.HitTexture) == "string" and tr.HitTexture:upper():find("^TOOLS/") ~= nil
				if not tr.HitSky and not tool and tr.HitNormal.z > 0.7 and z - tr.HitPos.z >= 72 then floors[#floors + 1] = tr.HitPos.z end
				last = tr.HitPos.z
				z = last - 72
			end
		end
	end
	return floors
end

-- `tw_live_reading [cx cy half [z]]`: with no arguments the whole map; with a centre and half-size (plain numbers) only
-- that square, more finely. The picture shows each column's highest floor, or with z the floor nearest that height.
concommand.Add("tw_live_reading", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local mins, maxs = game.GetWorld():GetModelBounds()
	local cx, cy, half, nearZ = tonumber(args[1]), tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
	if cx and cy and half and half >= 64 then
		mins, maxs = Vector(math.max(mins.x, cx - half), math.max(mins.y, cy - half), mins.z), Vector(math.min(maxs.x, cx + half), math.min(maxs.y, cy + half), maxs.z)
	end
	local step = math.Clamp(math.max(maxs.x - mins.x, maxs.y - mins.y) / (COLS_MAX - 1), 64, 4096)
	local nx, ny = math.min(COLS_MAX, math.floor((maxs.x - mins.x) / step) + 1), math.min(COLS_MAX, math.floor((maxs.y - mins.y) / step) + 1)
	local out = { Map = game.GetMap(), Step = math.Round(step), Cols = { nx, ny }, Mins = { mins.x, mins.y, mins.z }, Maxs = { maxs.x, maxs.y, maxs.z },
		Spots = 0, Counts = {}, Samples = {}, Picture = {}, MadePicture = {}, MadeFloors = 0, BuiltSides = 0, Ms = 0, WorstSliceMs = 0 }
	local seen, i, j, row, madeRow = {}, 0, 0, {}, {}
	timer.Create("TW_LiveReading", 0, 0, function()
		local began = SysTime()
		while (SysTime() - began) * 1000 < SLICE_MS do
			if j >= ny then
				out.Ms = math.Round(out.Ms, 1)
				file.Write("tw_live/reading.json", util.TableToJSON(out, true))
				MsgN("[TW-live] reading: " .. out.Spots .. " spots on " .. out.Map)
				timer.Remove("TW_LiveReading")
				return
			end
			local x, y = mins.x + i * step, maxs.y - j * step
			local letter, letterOff, mark = " ", math.huge, " "
			for level, z in ipairs(Floors(x, y, maxs.z - 8, mins.z)) do
				-- A floor under another with open sky over it is the space beneath the terrain (a displacement has no
				-- underside to hit), not a place: skip it. A tunnel or a cellar has a ceiling and is kept.
				local spot = (level == 1 or Ctx.Sky(x, y, z)) and R.Spot(x, y, z, Ctx) or { Kind = "void" }
				out.Spots = out.Spots + 1
				out.Counts[spot.Kind] = (out.Counts[spot.Kind] or 0) + 1
				seen[spot.Kind] = (seen[spot.Kind] or 0) + 1
				local list = out.Samples[spot.Kind] or {}
				out.Samples[spot.Kind] = list
				-- Keep SAMPLES spread over the run: the first few, then every eighth one replaces the oldest.
				if #list < SAMPLES then list[#list + 1] = { math.Round(x), math.Round(y), math.Round(z), level }
				elseif seen[spot.Kind] % 8 == 0 then table.remove(list, 1) list[#list + 1] = { math.Round(x), math.Round(y), math.Round(z), level } end
				if spot.Made then out.MadeFloors = out.MadeFloors + 1 end
				if (spot.Built or 0) > 0 then out.BuiltSides = out.BuiltSides + 1 end
				local off = nearZ and math.abs(z - nearZ) or level
				if off < letterOff then
					letter, letterOff = LETTER[spot.Kind] or "?", off
					mark = (spot.Made and (spot.Built or 0) > 0) and "#" or spot.Made and "=" or (spot.Built or 0) > 0 and "+" or "."
				end
			end
			row[#row + 1], madeRow[#madeRow + 1] = letter, mark
			i = i + 1
			if i >= nx then
				out.Picture[#out.Picture + 1], out.MadePicture[#out.MadePicture + 1] = table.concat(row), table.concat(madeRow)
				i, j, row, madeRow = 0, j + 1, {}, {}
			end
		end
		local ms = (SysTime() - began) * 1000
		out.Ms, out.WorstSliceMs = out.Ms + ms, math.max(out.WorstSliceMs, math.Round(ms, 2))
	end)
end)

-- Which maps are installed (`tw_live_maps` -> data/tw_live/maps.json: Half-Life 2, episode and roleplay maps by name,
-- and how many others), and going to one (`tw_live_map <name>`: an installed map's plain name only). Host or console.
local WANTED = { "^d1_", "^d2_", "^d3_", "^ep1_", "^ep2_", "^rp_" }
concommand.Add("tw_live_maps", function(ply)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local names, others = {}, 0
	for _, f in ipairs(file.Find("maps/*.bsp", "GAME")) do
		local name, wanted = f:gsub("%.bsp$", ""), false
		for _, pattern in ipairs(WANTED) do if name:find(pattern) then wanted = true break end end
		if wanted and #names < 400 then names[#names + 1] = name else others = others + 1 end
	end
	table.sort(names)
	file.Write("tw_live/maps.json", util.TableToJSON({ Now = game.GetMap(), Maps = names, Others = others }, true))
end)

concommand.Add("tw_live_map", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local name = args[1]
	if type(name) ~= "string" or not name:find("^[%w_%-]+$") or not file.Exists("maps/" .. name .. ".bsp", "GAME") then
		MsgN("[TW-live] tw_live_map: not an installed map")
		return
	end
	MsgN("[TW-live] changing level to " .. name)
	RunConsoleCommand("changelevel", name)
end)

-- What content this game has (`tw_live_games` -> data/tw_live/games.json): each Source game the engine knows, whether
-- it is owned, installed and mounted, and the Workshop addons that are mounted. Read-only.
concommand.Add("tw_live_games", function(ply)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local games, addons = {}, {}
	for _, g in ipairs(engine.GetGames()) do
		games[#games + 1] = { Title = g.title, Folder = g.folder, Owned = g.owned, Installed = g.installed, Mounted = g.mounted }
	end
	for _, a in ipairs(engine.GetAddons()) do
		if a.mounted and #addons < 400 then addons[#addons + 1] = { Title = a.title, Id = a.wsid, Tags = a.tags } end
	end
	file.Write("tw_live/games.json", util.TableToJSON({ Games = games, Addons = addons }, true))
end)

-- Fetching Workshop maps, through Garry's Mod's own Workshop download (no Steam
-- subscription): `tw_live_ugc <id> [<id> ...]` queues them, one at a time; each downloaded addon is mounted and its
-- maps listed. Progress and results -> data/tw_live/ugc.json. Only plain numeric ids are accepted.
local Ugc = { Queue = {}, Results = {}, Busy = false }
local function UgcWrite() file.Write("tw_live/ugc.json", util.TableToJSON({ Busy = Ugc.Busy, Queue = Ugc.Queue, Results = Ugc.Results }, true)) end
local function UgcNext()
	if Ugc.Busy then return end
	local id = table.remove(Ugc.Queue, 1)
	if not id then UgcWrite() return end
	Ugc.Busy = id
	local row = { Id = id, Started = os.time() }
	Ugc.Results[#Ugc.Results + 1] = row
	UgcWrite()
	-- The server realm has no steamworks.DownloadUGC (seen on a live server), so the host's client fetches it and writes where
	-- the file landed; the server then mounts that same file.
	local host
	for _, p in ipairs(player.GetHumans()) do if p:IsListenServerHost() then host = p end end
	if not IsValid(host) then row.Err = "no listen host to fetch it" Ugc.Busy = false UgcWrite() return end
	file.Delete("tw_live/ugc_" .. id .. ".txt")
	host:SendLua(string.format([[steamworks.DownloadUGC(%q,function(p)file.Write("tw_live/ugc_%s.txt",p or"")end)]], id, id))
	local waited = 0
	timer.Create("TW_LiveUgc", 2, 0, function()
		waited = waited + 2
		local got = file.Read("tw_live/ugc_" .. id .. ".txt", "DATA")
		if got == nil and waited < 900 then return end
		timer.Remove("TW_LiveUgc")
		Ugc.Results[#Ugc.Results].ClientPath = got
		;(function(path)
		row.Done, row.Path = os.time(), path
		if not path then row.Err = "download failed (removed, private or not a workshop item)"
		else
			local ok, files = game.MountGMA(path)
			row.Mounted = ok
			row.Maps = {}
			for _, f in ipairs(files or {}) do if f:find("^maps/.+%.bsp$") then row.Maps[#row.Maps + 1] = f end end
			row.Files = files and #files or 0
		end
		Ugc.Busy = false
		UgcWrite()
		timer.Simple(1, UgcNext)
		end)((got and got ~= "") and got or nil)
	end)
end
concommand.Add("tw_live_ugc", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	for _, id in ipairs(args) do if id:find("^%d+$") and #Ugc.Queue < 16 then Ugc.Queue[#Ugc.Queue + 1] = id end end
	UgcNext()
end)

-- The live survey (R.Survey, R.Step) over the walking graph TW already builds for this map (TW.Nav.Pos), BUDGET queries
-- a tick: `tw_live_survey` -> data/tw_live/survey.json (counts, worst tick cost, a top-down picture binned to 61 cells).
local BUDGET = 200
-- Why a survey tick runs long (worst 56 ms on gm_genesis though 1.2 ms on average): every query is
-- timed, and each tick notes its slowest query and the Lua heap before and after. A slow trace shows as one query
-- near the tick's time; a garbage collection as a tick far longer than its queries with the heap smaller after.
local Prof = { Q = 0, TopMs = 0 }
local function Timed(kind, fn)
	return function(x, y, z, x2, y2)
		local t = SysTime()
		local a, b, c, d = fn(x, y, z, x2, y2)
		local ms = (SysTime() - t) * 1000
		Prof.Q = Prof.Q + ms
		if ms > Prof.TopMs then
			-- The same query again at once: a repeatable cost is the trace itself, a one-off is a stall around it.
			local kb, t2 = collectgarbage("count"), SysTime()
			if ms > 20 then fn(x, y, z, x2, y2) end
			Prof.TopMs, Prof.Top = ms, { Kind = kind, Ms = math.Round(ms, 2), AgainMs = ms > 20 and math.Round((SysTime() - t2) * 1000, 2) or nil,
				AgainHeapKB = ms > 20 and math.Round(collectgarbage("count") - kb) or nil,
				At = { math.Round(x), math.Round(y), math.Round(z or 0), x2 and math.Round(x2), y2 and math.Round(y2) } }
		end
		return a, b, c, d
	end
end
local TimedCtx = { Probe = Timed("Probe", Ctx.Probe), Line = Timed("Line", Ctx.Line), Sky = Timed("Sky", Ctx.Sky), Clock = SysTime }
-- `tw_live_survey nogc` pauses the Lua collector for the survey (about 6 s) to tell a collection from a trace stall.
concommand.Add("tw_live_survey", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local noGC = args[1] == "nogc"
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Pos) then MsgN("[TW-live] survey: no walking graph yet") return end
	local pts = {}
	for _, p in pairs(nav.Pos) do pts[#pts + 1] = { p.x, p.y, p.z } end
	local survey = R.Survey(pts, TimedCtx)
	local worst, total, ticks, slow, drops = 0, 0, 0, {}, 0
	if noGC then collectgarbage("stop") end
	local startKB = collectgarbage("count")
	timer.Create("TW_LiveSurvey", 0, 0, function()
		Prof.Q, Prof.TopMs, Prof.Top = 0, 0, nil
		local kb = collectgarbage("count")
		local began = SysTime()
		local done = R.Step(survey, BUDGET, 2)
		local ms = (SysTime() - began) * 1000
		local after = collectgarbage("count")
		if after < kb then drops = drops + 1 end
		if ms > 10 and #slow < 24 then
			slow[#slow + 1] = { Ms = math.Round(ms, 2), QueryMs = math.Round(Prof.Q, 2), Top = Prof.Top, HeapKB = math.Round(kb), HeapAfterKB = math.Round(after) }
		end
		worst, total, ticks = math.max(worst, ms), total + ms, ticks + 1
		if not done and ticks < 20000 then return end
		timer.Remove("TW_LiveSurvey")
		local allocKB = collectgarbage("count") - startKB
		if noGC then collectgarbage("restart") end
		local counts, made, minX, minY, maxX, maxY = {}, 0, math.huge, math.huge, -math.huge, -math.huge
		for _, s in ipairs(survey.Spots) do
			counts[s.Kind] = (counts[s.Kind] or 0) + 1
			if s.Made then made = made + 1 end
			if s.X then minX, minY, maxX, maxY = math.min(minX, s.X), math.min(minY, s.Y), math.max(maxX, s.X), math.max(maxY, s.Y) end
		end
		local n, rank = 61, { interior = 7, choke = 6, roof = 5, street = 4, wall = 3, edge = 2, open = 1, water = 0, void = 0 }
		local cell, grid = math.max(maxX - minX, maxY - minY, 1) / n, {}
		for _, s in ipairs(survey.Spots) do
			if s.X then
				local i, j = math.min(n - 1, math.floor((s.X - minX) / cell)), math.min(n - 1, math.floor((maxY - s.Y) / cell))
				local key = j * n + i
				if not grid[key] or (rank[s.Kind] or 0) > (rank[grid[key]] or 0) then grid[key] = s.Kind end
			end
		end
		local picture = {}
		for j = 0, n - 1 do
			local row = {}
			for i = 0, n - 1 do row[#row + 1] = grid[j * n + i] and LETTER[grid[j * n + i]] or " " end
			picture[#picture + 1] = table.concat(row)
		end
		file.Write("tw_live/survey.json", util.TableToJSON({ Map = game.GetMap(), Points = #survey.Points, Counts = counts, Made = made,
			Queries = survey.Queries, Ticks = ticks, WorstTickMs = math.Round(worst, 2), TotalMs = math.Round(total, 1), Slow = slow, HeapDrops = drops, NoGC = noGC, AllocKB = noGC and math.Round(allocKB) or nil, Cell = math.Round(cell), Picture = picture }, true))
		MsgN("[TW-live] survey: " .. #survey.Points .. " spots in " .. ticks .. " ticks")
	end)
end)

-- `tw_live_bigtables`: the largest Lua tables reachable from _G (depth 5), by entries, to data/tw_live/bigtables.json.
-- LuaJIT marks a table whole in one collector step, so one huge table is one long step (a 44 ms step in
-- a 178 ms cycle on gm_genesis). In-memory walk only; it reads nothing from disk and touches no entity.
concommand.Add("tw_live_bigtables", function(ply)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local began, seen, top, walked = SysTime(), {}, {}, 0
	local function Walk(t, path, depth)
		if seen[t] then return end
		seen[t], walked = true, walked + 1
		local n = 0
		for k, v in pairs(t) do
			n = n + 1
			if depth < 5 and type(v) == "table" and n <= 4096 then Walk(v, path .. "." .. tostring(k), depth + 1) end
		end
		if n >= 20000 then top[#top + 1] = { Path = path, N = n } end
	end
	Walk(_G, "_G", 0)
	if debug and debug.getregistry then Walk(debug.getregistry(), "REG", 0) end
	table.sort(top, function(a, b) return a.N > b.N end)
	while #top > 20 do top[#top] = nil end
	file.Write("tw_live/bigtables.json", util.TableToJSON({ Tables = walked, Ms = math.Round((SysTime() - began) * 1000), Top = top }, true))
	MsgN("[TW-live] bigtables: " .. walked .. " tables walked")
end)

-- `tw_live_content`: which building-prop packs this game has mounted (one file.Exists and one file.Find per pack, no
-- walk), to data/tw_live/content.json. For the vehicle Builder (dev/PLAN_PROTOTYPE.md 1b): the archive of old builds
-- is mostly SProps, a Workshop pack, so its presence decides the palette.
concommand.Add("tw_live_content", function(ply)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local packs = {
		sprops = "models/sprops/rectangles/size_1/rect_3x3x3.mdl",
		phx_plates = "models/hunter/plates/plate1x1.mdl",
		phx_construct = "models/props_phx/construct/metal_plate1.mdl",
		hl2_vents = "models/props_vents/vent_medium_grill002.mdl",
		hl2_lever = "models/props_wasteland/panel_leverhandle001a.mdl",
	}
	local out = {}
	for name, path in pairs(packs) do out[name] = file.Exists(path, "GAME") end
	out.sprops_rect_dirs = #select(2, file.Find("models/sprops/rectangles/*", "GAME"))
	file.Write("tw_live/content.json", util.TableToJSON(out, true))
	MsgN("[TW-live] content written")
end)
