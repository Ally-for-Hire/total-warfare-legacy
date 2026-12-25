-- What TW knows, level 2 (dev/FOUNDATIONS.md): every pillar's truth as TW's own plain numbers, built only from the
-- level-1 getters (sv_truth.lua). Nothing here decides; level 3 (the rules) reads only this.
--   Map      cells: the navmesh's areas grouped into 512 u cells, each with the set of cells seen from it
--   Players  per player: his cell, Now (cells seen from it), Soon (seen from the cells around it), Known (witnessed)
--   Minds    per side: Now (cells its fighters see) and Known (where each enemy side, or player hostile to it, was last seen or heard)
--   Bodies   rows: every TW fighter as numbers, read from the engine once a second
--   Install  the server's profile and each client's, and what they share
--   Forces   the sides present, their souls, the seed
--   History  deaths kept in a chronicle, saved per map
--   Cost     the budget: tick, worst gap, heap growth, edict room, and what this file costs
include("tw/sv_truth.lua")
include("tw/sv_rules.lua") -- hearing is a Players rule (R.Heard)
TW.Know = TW.Know or {}
local K, T, Rules = TW.Know, TW.Truth, TW.Rules
local band, bor, lshift, floor = bit.band, bit.bor, bit.lshift, math.floor
include("tw/sv_know_grid.lua") -- cells from TW's walking grid on a map with no navmesh

K.CELL, K.BAND = 512, 128 -- a cell's width, and its height band (storeys are told apart)
K.KNOWN_MAX, K.CHRONICLE_MAX, K.SAVE_S = 200, 500, 30
K.BUILD_MS = TW.JOB_MS or 2 -- the cell build's share of a tick

-- Map ---------------------------------------------------------------------------------------------------------------

local function Key(x, y, z)
	return (floor(x / K.CELL) + 64) * 65536 + (floor(y / K.CELL) + 64) * 256 + math.Clamp(floor(z / K.BAND) + 128, 0, 255)
end

--- Starts building the cells for the loaded map: the grouping here, visibility a slice per tick (K.Step).
function K.BuildMap()
	local areas, sky = {}, TW.Nav and TW.Nav.InSkyRoom -- a navmesh can cover the 3D skybox: nobody is ever there
	local function Pause(i) if i % 128 == 0 and TW.Yield then TW.Yield() end end
	for i, area in ipairs(navmesh.IsLoaded() and navmesh.GetAllNavAreas() or {}) do
		Pause(i)
		local at = area:GetCenter()
		if not (sky and sky(at.x, at.y, at.z)) then areas[#areas + 1] = area end
	end
	local m = { Name = game.GetMap(), N = 0, Of = {}, Key = {}, X = {}, Y = {}, Z = {}, Vis = {}, AreaCell = {}, Areas = #areas, Done = 0, BuildMs = 0 }
	local t0 = SysTime()
	if #areas == 0 and not K.GridCells(m, Key) then m.NoNav, m.Ready = true, true K.Map = m return end -- no grid yet: K.MapStale
	for i, area in ipairs(areas) do
		Pause(i)
		local x, y, z = area:GetCenter():Unpack()
		local key = Key(x, y, z)
		local c = m.Of[key]
		if not c then
			m.N = m.N + 1
			c = m.N
			m.Of[key], m.Key[c], m.X[c], m.Y[c], m.Z[c] = c, key, x, y, z
		end
		m.AreaCell[area:GetID()] = c
	end
	m.W = math.ceil(m.N / 32)
	for c = 1, m.N do
		Pause(c)
		local row = {}
		for w = 1, m.W do row[w] = 0 end
		row[floor((c - 1) / 32) + 1] = lshift(1, (c - 1) % 32) -- a cell sees itself
		m.Vis[c] = row
	end
	m.Queue = areas
	m.BuildMs = (SysTime() - t0) * 1000
	K.Map = m -- whole from the first moment anyone reads it
end

--- One slice of the visibility build: each area's visible areas set bits in its cell's row.
function K.Step()
	local m = K.Map
	if not m or m.Ready then return end
	if m.Grid or m.Traced then return K.GridStep(m, K.BUILD_MS) end
	local t0, queue, cellOf = SysTime(), m.Queue, m.AreaCell
	while m.Done < #queue and SysTime() - t0 < K.BUILD_MS / 1000 do
		m.Done = m.Done + 1
		local area = queue[m.Done]
		local row = m.Vis[cellOf[area:GetID()]]
		for _, seen in ipairs(area:GetVisibleAreas()) do
			local c = cellOf[seen:GetID()]
			if c then
				if seen ~= area and c ~= cellOf[area:GetID()] then m.Cross = true end
				local w = floor((c - 1) / 32) + 1
				row[w] = bor(row[w], lshift(1, (c - 1) % 32))
			end
		end
	end
	m.BuildMs = m.BuildMs + (SysTime() - t0) * 1000
	if m.Done < #queue then return end
	m.Queue = nil
	-- A navmesh never analyzed for visibility says no cell sees another, and every side would be blind: trace it instead.
	if m.N > 1 and not m.Cross then m.Traced, m.A, m.B = true, 1, 1 else m.Ready = true end
end

--- Does a viewer in cell `from` see cell `to`? (the navmesh's visibility grouped, or traced where it has none)
function K.Sees(from, to)
	local m = K.Map
	local row = m and m.Ready and from and to and m.Vis[from]
	return row ~= nil and row ~= false and band(row[floor((to - 1) / 32) + 1], lshift(1, (to - 1) % 32)) ~= 0
end
local InWords = Rules.In

local P = Vector()
--- The cell under a point, or nil (no navmesh, or no area within 200 u below).
function K.CellAt(x, y, z)
	local m = K.Map
	if not (m and m.N > 0) then return nil end
	if m.Grid then return K.GridCellAt(m, Key, x, y, z) end
	P:SetUnpacked(x, y, z)
	local area = navmesh.GetNavArea(P, 200)
	return area and m.AreaCell[area:GetID()] or nil
end

-- Soon: everything seen from the cells around this one (one step in every direction and storey).
local function SoonOf(c)
	local m, soon = K.Map, {}
	for w = 1, m.W do soon[w] = 0 end
	local key = m.Key[c]
	for dx = -1, 1 do for dy = -1, 1 do for dz = -1, 1 do
		local n = m.Of[key + dx * 65536 + dy * 256 + dz]
		local row = n and m.Vis[n]
		if row then for w = 1, m.W do soon[w] = bor(soon[w], row[w]) end end
	end end end
	return soon
end

-- Bodies: the rows ------------------------------------------------------------------------------------------------

K.Rows = K.Rows or { N = 0, Ent = {}, X = {}, Y = {}, Z = {}, Side = {}, HP = {}, Cell = {} }

local function SideOf(ent)
	local base = ent.TW_Base
	return IsValid(base) and base.GetFactionName and base:GetFactionName() or "none"
end

local function SyncRows()
	local r, n = K.Rows, 0
	for _, ent in ipairs(ents.FindByClass("tw_soldier")) do
		if ent:Health() > 0 then
			n = n + 1
			local x, y, z = ent:GetPos():Unpack()
			local cell = K.CellAt(x, y, z + 8)
			r.Ent[n], r.X[n], r.Y[n], r.Z[n], r.Side[n], r.HP[n], r.Cell[n] = ent, x, y, z, SideOf(ent), ent:Health(), cell or 0
			ent.TW_Cell = cell
		end
	end
	for i = n + 1, r.N do r.Ent[i], r.Side[i] = nil, nil end
	r.N = n
end

-- Players and Minds: the observers ---------------------------------------------------------------------------------

K.Players = K.Players or {} -- [UserID] = { Cell, Soon, Known = { {T, Kind, X, Y, Z}, ... } }
K.Sides = K.Sides or {} -- [side] = { Souls, Now = words, Known = { [enemy side] = {T, X, Y, Z} } }

local function SyncObservers(now)
	now = now or CurTime()
	local m = K.Map
	for _, ply in ipairs(player.GetHumans()) do
		local o = K.Players[ply:UserID()] or { Known = {} }
		K.Players[ply:UserID()] = o
		local x, y, z = ply:GetPos():Unpack()
		local c = K.CellAt(x, y, z + 8)
		if c ~= o.Cell or (c and not o.Soon) then o.Cell, o.Soon = c, c and m.Ready and SoonOf(c) or nil end -- again once the cells are built
	end
	local r = K.Rows
	for _, s in pairs(K.Sides) do s.Souls, s.Now = 0, nil end
	for i = 1, r.N do
		local s = K.Sides[r.Side[i]] or { Known = {}, Souls = 0 }
		K.Sides[r.Side[i]] = s
		s.Souls = s.Souls + 1
		local row = m and m.Ready and r.Cell[i] > 0 and m.Vis[r.Cell[i]]
		if row then
			s.Now = s.Now or {}
			for w = 1, m.W do s.Now[w] = bor(s.Now[w] or 0, row[w]) end
		end
	end
	if K.NotePlayers then K.NotePlayers(now) end -- Minds: the players each side has seen (sv_know_players.lua)
end
K.SyncObservers = SyncObservers
-- What a side knew of the enemy goes with its base: the next war's side of that name was not there.
hook.Add("TW_BaseRemoved", "TW_Know", function(base) K.Sides[base:GetFactionName()] = nil end)

-- History: the chronicle --------------------------------------------------------------------------------------------

K.Chronicle = K.Chronicle or {}
local dirty, savedAt = false, 0
local function SavePath() return "tw_know/" .. game.GetMap() .. ".json" end

-- The map's chronicle from earlier sessions: a file is untrusted input, so only well-formed records are kept.
local function Load()
	local list = TW.LoadFile(SavePath(), 8e6) or {}
	local kept = {}
	for _, e in ipairs(list) do
		if istable(e) and isnumber(e.T) and isnumber(e.X) and isnumber(e.Y) and isnumber(e.Z) and isstring(e.Side) then
			kept[#kept + 1] = { T = e.T, Side = string.sub(e.Side, 1, 64), X = e.X, Y = e.Y, Z = e.Z }
		end
	end
	while #kept > K.CHRONICLE_MAX do table.remove(kept, 1) end
	K.Chronicle, K.ChronicleMap = kept, game.GetMap()
end

local function Save()
	if not dirty or CurTime() - savedAt < K.SAVE_S then return end
	dirty, savedAt = false, CurTime()
	TW.SaveFile(SavePath(), K.Chronicle)
end

-- Every happening, as it is recorded: who could know it ---------------------------------------------------------------

local function Witness(list, rec)
	list[#list + 1] = rec
	if #list > K.KNOWN_MAX then table.remove(list, 1) end
end

T.Listener = function(ring, i)
	local x, y, z = ring.X[i], ring.Y[i], ring.Z[i]
	local shooter = ring.C[i]
	local cell = IsValid(shooter) and shooter.TW_Cell or K.CellAt(x, y, z + 8)
	local kind = ring == T.Noise and "shot" or ring == T.Deaths and "death" or "hit"
	local rec = { T = ring.T[i], Kind = kind, X = x, Y = y, Z = z, Cell = cell }
	-- Players: seen from where he stands, or a shot heard (open ground carries farther than walls: R.Heard).
	for _, ply in ipairs(player.GetHumans()) do
		local o = K.Players[ply:UserID()]
		if o then
			local seen = cell and o.Cell and K.Sees(o.Cell, cell)
			local px, py, pz = ply:GetPos():Unpack()
			local heard = kind == "shot" and Rules.Heard((px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2, InWords(o.Soon, cell))
			if seen or heard then Witness(o.Known, rec) end
		end
	end
	-- Minds: a shot tells every other side where its maker is, if one of them sees the cell or is within earshot.
	if kind == "shot" then
		local side, r = ring.B[i], K.Rows
		for name, s in pairs(K.Sides) do
			if name ~= side then
				local knows = cell and InWords(s.Now, cell)
				if not knows then
					for j = 1, r.N do
						if r.Side[j] == name then
							local dx, dy, dz = r.X[j] - x, r.Y[j] - y, r.Z[j] - z
							if Rules.Heard(dx * dx + dy * dy + dz * dz, false) then knows = true break end -- unseen: walls between
						end
					end
				end
				-- A player's shot is known under his own name, and only to a side he is hostile to (level 6).
				local who = side
				if side == "player" then who = IsValid(shooter) and shooter:IsPlayer() and K.HostileTo and K.HostileTo(shooter, name) and K.PlayerKey(shooter) or nil end
				if knows and who then s.Known[who] = { T = rec.T, X = x, Y = y, Z = z } end
			end
		end
	end
	-- History: deaths are kept.
	if kind == "death" then
		local c = K.Chronicle
		c[#c + 1] = { T = math.floor(rec.T), Side = ring.B[i], X = math.floor(x), Y = math.floor(y), Z = math.floor(z) }
		if #c > K.CHRONICLE_MAX then table.remove(K.Chronicle, 1) end
		dirty = true
	end
end

-- Install: the server's profile, each client's, and what they share ---------------------------------------------------

util.AddNetworkString("TW_Know_Install")
K.Install = K.Install or { Clients = {} }
-- Every model a kind (TW.Arch) can wear: what a machine reports is kept only if it is one of these.
local function KindModels()
	local set = {}
	for _, def in pairs(TW.Arch and TW.Arch.ByName or {}) do for _, mdl in ipairs(def.Models) do set[mdl] = true end end
	return set
end
local function ServerProfile()
	local p = T.Install()
	p.Episodes = file.Exists("models/hunter.mdl", "GAME") -- Episode Two's hunter: the episodes are not their own game since 2024
	p.Models = {}
	for mdl in pairs(KindModels()) do if file.Exists(mdl, "GAME") then p.Models[mdl] = true end end
	return p
end
net.Receive("TW_Know_Install", function(_, ply)
	local p = { SProps = net.ReadBool(), Episodes = net.ReadBool(), Models = {} }
	local known = KindModels()
	for _ = 1, math.min(net.ReadUInt(8), 64) do
		local mdl = net.ReadString()
		if known[mdl] then p.Models[mdl] = true end
	end
	K.Install.Clients[ply:SteamID64() or tostring(ply:UserID())] = p
end)
--- What every connected machine has: a part is used only if the server and every client have it.
function K.Shared()
	local s = K.Install.Server or ServerProfile()
	local shared = { SProps = s.SProps, Episodes = s.Episodes, Providers = s.Providers }
	for _, ply in ipairs(player.GetHumans()) do
		local c = K.Install.Clients[ply:SteamID64() or tostring(ply:UserID())]
		if not c then shared.Waiting = true
		else shared.SProps, shared.Episodes = shared.SProps and c.SProps, shared.Episodes and c.Episodes end
	end
	return shared
end

-- Forces and Cost -----------------------------------------------------------------------------------------------------

function K.Forces()
	local f = T.Forces()
	f.Sides = {}
	for name, s in pairs(K.Sides) do if (s.Souls or 0) > 0 then f.Sides[name] = s.Souls end end
	return f
end

K.SelfMs = K.SelfMs or 0
function K.Budget()
	local rows = T.Rows(T.Cost)
	local last, gaps = rows[#rows], {}
	for k = math.max(1, #rows - 9), #rows do gaps[#gaps + 1] = rows[k].z end
	table.sort(gaps)
	return { TickMs = engine.TickInterval() * 1000, WorstGapMs = gaps[math.ceil(#gaps / 2)], HeapKB = last and last.x,
		HeapGrowKBs = TW.Rules and TW.Rules.HeapGrowth(rows),
		EdictRoom = last and 8192 - last.y, KnowMs = K.SelfMs, MapBuildMs = K.Map and K.Map.BuildMs }
end

--- Must the cells be (re)built? A new map, or a map with no navmesh whose walking grid was built since.
function K.MapStale()
	local m = K.Map
	return not m or m.Name ~= game.GetMap() or (m.NoNav == true and K.GridReady())
end

-- The heartbeat -------------------------------------------------------------------------------------------------------

local function Cells()
	K.BuildMap()
	while not K.Map.Ready do K.Step() coroutine.yield() end
end

TW.Every("TW_Know", 1, function()
	local t0 = SysTime()
	if K.MapStale() and not TW.JobRunning("know_cells") then TW.Job("know_cells", Cells) end
	if not (K.Install.Server and K.Install.Server.Models and K.Install.Server.Providers) then K.Install.Server = ServerProfile() end -- kept profiles lack these
	if K.ChronicleMap ~= game.GetMap() then Load() end
	SyncRows()
	SyncObservers()
	Save()
	K.SelfMs = (SysTime() - t0) * 1000
end)

return K
