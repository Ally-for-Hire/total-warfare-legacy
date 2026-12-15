-- The atlas in the world (dev/docs/ATLAS.md): surveys the map from above after it loads, writes its history once, keeps
-- what the wars fought here add to it, hands the history's commanders to the live war (sv_nemesis.lua) and sends the
-- sheet to whoever opens it (cl_atlas.lua). The survey and the writing run as one job inside TW's tick budget.
if not SERVER then return end

local A = TW.Atlas
local N = TW.Nemesis

util.AddNetworkString(A.HERE)
util.AddNetworkString(A.NET)
util.AddNetworkString(A.ASK)

local CV = CreateConVar("tw_atlas", "1", FCVAR_ARCHIVE, "1 = each map has an atlas: its places, and the war it had before you came.", 0, 1)

local DIR = "tw_bases/atlas/"
local LIVE_MAX, LIVE_GAP, SAVE_GAP, ASK_GAP = 60, 60, 20, 2
local SCHOOLS = { army = true, combine = true, resistance = true, brood = true }
local KINDS = { battle = true, repulse = true, claim = true }
local function FilePath() return DIR .. game.GetMap() .. ".json" end

A.Live = A.Live or {}
local Asked, Said, Merged = setmetatable({}, { __mode = "k" }), {}, {}

-- The survey ----------------------------------------------------------------------------------------------------------

local Out = {}
local function WorldOnly() return false end
local Tr = { output = Out, filter = WorldOnly, mask = MASK_SOLID_BRUSHONLY }
local function Down(x, y, top, bottom, mask)
	Tr.start, Tr.endpos, Tr.mask = Vector(x, y, top), Vector(x, y, bottom), mask or MASK_SOLID_BRUSHONLY
	util.TraceLine(Tr)
	return Out
end

-- The sky over the first spawn point: everything the players can see from above lies under it.
local function Ceiling(top)
	for _, class in ipairs({ "info_player_start", "info_player_deathmatch", "info_player_combine", "info_player_rebel", "info_player_terrorist" }) do
		local ent = ents.FindByClass(class)[1]
		if IsValid(ent) then
			local z = ent:GetPos().z + 16
			for _ = 1, 8 do
				Tr.start, Tr.endpos, Tr.mask = Vector(ent:GetPos().x, ent:GetPos().y, z), Vector(ent:GetPos().x, ent:GetPos().y, top), MASK_SOLID_BRUSHONLY
				util.TraceLine(Tr)
				if not Out.Hit then return top end
				if Out.HitSky then return Out.HitPos.z end
				z = Out.HitPos.z + 48
			end
		end
	end
	return top
end

--- The ground of the column at (x, y): height and whether it is water, or false where there is none.
local function Column(x, y, ceiling, bottom)
	local o = Down(x, y, ceiling - 2, bottom)
	if o.StartSolid or not o.Hit or o.HitSky then return false end
	local z = o.HitPos.z
	local w = Down(x, y, ceiling - 2, z, MASK_WATER)
	if w.Hit and not w.StartSolid and w.HitPos.z > z + 8 then return w.HitPos.z, true end
	return z, false
end

local function Survey()
	local mins, maxs = game.GetWorld():GetModelBounds()
	local ceiling = Ceiling(maxs.z)
	-- a coarse pass finds where ground is, so the fine one spends its cells there
	local coarse = math.max(maxs.x - mins.x, maxs.y - mins.y) / 64
	local xs, ys = {}, {}
	for x = mins.x + coarse / 2, maxs.x, coarse do
		for y = mins.y + coarse / 2, maxs.y, coarse do
			if Column(x, y, ceiling, mins.z) then xs[#xs + 1], ys[#ys + 1] = x, y end
			TW.Yield()
		end
	end
	if #xs < 16 then return nil end
	table.sort(xs)
	table.sort(ys)
	local skip = math.floor(#xs / 200)
	local minx, maxx = xs[1 + skip] - coarse / 2, xs[#xs - skip] + coarse / 2
	local miny, maxy = ys[1 + skip] - coarse / 2, ys[#ys - skip] + coarse / 2
	local cell = math.max(maxx - minx, maxy - miny) / A.CELLS
	local w, h = math.ceil((maxx - minx) / cell), math.ceil((maxy - miny) / cell)
	local grid = A.Grid(math.min(w, A.CELLS), math.min(h, A.CELLS), cell, minx, miny)
	for i = 1, grid.W * grid.H do
		local x, y = A.CellPos(grid, i)
		grid.Z[i], grid.Wet[i] = Column(x, y, ceiling, mins.z)
		TW.Yield()
	end
	return grid
end

-- Houses and the kept file --------------------------------------------------------------------------------------------

local function Byte(v) return math.Clamp(math.floor(tonumber(v) or 128), 0, 255) end

local function CleanHouse(t)
	if type(t) ~= "table" or type(t.Name) ~= "string" or t.Name == "" then return nil end
	return { Name = string.sub(t.Name, 1, 40), School = SCHOOLS[t.School] and t.School or "army", R = Byte(t.R), G = Byte(t.G), B = Byte(t.B) }
end

-- The sides of this map's history: whoever is fighting when it is first written, else TW's own.
local function Houses()
	local out, seen = {}, {}
	local function Add(house)
		if not house or seen[house.Name] or #out >= A.MAX_HOUSES then return end
		seen[house.Name] = true
		out[#out + 1] = house
	end
	for _, base in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		local name, color = base:GetFactionName(), base:GetColorObj()
		local faction = TW.FactionData and TW.FactionData.OfBase(base)
		if color then Add(CleanHouse({ Name = name, School = N.School(faction or name), R = color.r, G = color.g, B = color.b })) end
	end
	for _, house in ipairs(A.DefaultHouses()) do
		if #out < 3 then Add(CleanHouse(house)) end
	end
	return out
end

--- The kept file made safe: { Houses, Live }.
function A.CleanFile(data)
	local out = { Houses = {}, Live = {} }
	if type(data) ~= "table" or data.Version ~= A.VERSION then return out end
	for _, t in ipairs(type(data.Houses) == "table" and data.Houses or {}) do
		local house = CleanHouse(t)
		if house and #out.Houses < A.MAX_HOUSES then out.Houses[#out.Houses + 1] = house end
	end
	for _, e in ipairs(type(data.Live) == "table" and data.Live or {}) do
		if type(e) == "table" and KINDS[e.K] and type(e.T) == "string" and #out.Live < LIVE_MAX then
			local p, h = tonumber(e.P), tonumber(e.H)
			out.Live[#out.Live + 1] = { K = e.K, T = string.sub(e.T, 1, 160), P = p and math.floor(p) or nil, H = h and math.floor(h) or nil }
		end
	end
	return out
end

function A.Save()
	timer.Remove("TW_AtlasSave")
	if not A.History then return end
	file.CreateDir("tw_bases")
	file.CreateDir("tw_bases/atlas")
	local houses = {}
	for i, side in ipairs(A.History.Houses) do houses[i] = { Name = side.Name, School = side.School, R = side.R, G = side.G, B = side.B } end
	file.Write(FilePath(), util.TableToJSON({ Version = A.VERSION, Houses = houses, Live = A.Live }))
end

function A.Build()
	if not CV:GetBool() or A.History or TW.JobRunning("atlas") then return end
	A.Tried = true
	TW.Job("atlas", function()
		local started = SysTime()
		A.Yield = TW.Yield
		local grid = Survey()
		local atlas = grid and A.Read(grid, game.GetMap())
		if not atlas then return end
		local raw = file.Read(FilePath(), "DATA")
		local kept = A.CleanFile(raw and util.JSONToTable(raw) or nil)
		local houses = #kept.Houses > 1 and kept.Houses or Houses()
		if #houses < 2 then return end
		TW.Yield()
		if not CV:GetBool() then return end -- turned off while it was being surveyed
		A.World, A.Live, Merged = atlas, kept.Live, {}
		A.History = A.Write(atlas, houses, A.Hash(game.GetMap()))
		if #kept.Houses < 2 then A.Save() end
		local names = {}
		for i, p in ipairs(atlas.Places) do names[i] = p.Name end
		TW.MsgN(string.format("[TW] atlas: %dx%d cells, %d places (%s), %d events in %.1f s", grid.W, grid.H, #atlas.Places,
			table.concat(names, ", "), #A.History.Events, SysTime() - started))
	end)
end

--- True while this map's past is still to be written: a side that waits for it gets its commanders from it.
function A.Pending()
	return CV:GetBool() and (not A.Tried or TW.JobRunning("atlas"))
end

--- The name the war here gave the ground under Pos, or nil.
function A.NameOf(pos)
	if not (A.History and pos) then return nil end
	local i = A.CellOf(A.World.Grid, pos.x, pos.y)
	return i and A.World.Land[i] and A.History.PlaceNames[A.World.Land[i]] or nil
end

-- What the live war inherits ------------------------------------------------------------------------------------------

local function Copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = Copy(v) end
	return out
end

-- History's hatreds are long; in the live war they start warm, and only the worst burns.
local function Heat(v) return math.min(N.GRUDGE_BURNS, math.ceil(v / 4)) end

--- Gives the roster side Name its past on this map. A side nobody has led yet starts with the history's commanders; one
--- that already has people keeps them and they take up the ground's old grudges. Safe to repeat. NextId gives roster ids.
function A.Inherit(name, side, nextId)
	if not A.History or Merged[name] then return false end
	local heirs = A.Heirs(A.History, name)
	if not heirs then return false end
	Merged[name] = true
	if #side.Officers == 0 then
		for _, old in ipairs(heirs.Officers) do
			if #side.Officers < N.OFFICERS then
				local o = Copy(old)
				o.Id, o.Strength, o.Rival, o.Reborn = nextId(), math.min(60, o.Strength), nil, nil
				for key, v in pairs(o.Grudges) do o.Grudges[key] = Heat(v) end
				side.Officers[#side.Officers + 1] = o
				if old.Id == heirs.ChiefId then side.Chief = o.Id end
			end
		end
		for _, line in ipairs(heirs.Fallen) do side.Fallen[#side.Fallen + 1] = line end
		while #side.Fallen > N.MAX_FALLEN do table.remove(side.Fallen, 1) end
	else
		for _, o in ipairs(side.Officers) do
			for _, old in ipairs(heirs.Officers) do
				for key, v in pairs(old.Grudges) do
					if (o.Grudges[key] or 0) < Heat(v) then o.Grudges[key] = Heat(v) end
				end
			end
		end
	end
	local told = {}
	for _, line in ipairs(side.Story) do told[line] = true end
	for i = math.max(1, #heirs.Story - 5), #heirs.Story do
		if not told[heirs.Story[i]] then side.Story[#side.Story + 1] = heirs.Story[i] end
	end
	while #side.Story > N.MAX_STORY do table.remove(side.Story, 1) end
	return true
end

-- What the war here adds ----------------------------------------------------------------------------------------------

local function HouseOf(name)
	for i, side in ipairs(A.History.Houses) do if side.Name == name then return i end end
end

local function Add(kind, base, region)
	if not (A.History and IsValid(base) and region and region.GetPos) then return end
	local i = A.CellOf(A.World.Grid, region:GetPos().x, region:GetPos().y)
	local place = i and A.World.Land[i]
	if not place then return end
	local name = base:GetFactionName()
	local key = kind .. place .. name
	if (Said[key] or 0) > CurTime() then return end
	Said[key] = CurTime() + LIVE_GAP
	local where = A.History.PlaceNames[place]
	local line = kind == "repulse" and "%s came at %s and was thrown back." or "%s took %s."
	local text = string.format(line, A.The(name), where)
	text = string.sub(string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2), 1, 160)
	for i = #A.Live, 1, -1 do -- ground that is told the same way twice running has not changed
		if A.Live[i].P == place then
			if A.Live[i].T == text then return end
			break
		end
	end
	A.Live[#A.Live + 1] = { K = kind, T = text, P = place, H = HouseOf(name) }
	while #A.Live > LIVE_MAX do table.remove(A.Live, 1) end
	if not timer.Exists("TW_AtlasSave") then timer.Create("TW_AtlasSave", SAVE_GAP, 1, A.Save) end
end

hook.Add("TW_RegionTaken", "TW_Atlas", function(region, base) Add("battle", base, region) end)
hook.Add("TW_AssaultEnded", "TW_Atlas", function(base, region, taken) if not taken then Add("repulse", base, region) end end)
hook.Add("ShutDown", "TW_Atlas", function() if timer.Exists("TW_AtlasSave") then A.Save() end end)

-- Sending -------------------------------------------------------------------------------------------------------------

-- No sheet yet: still being surveyed, or turned off.
local function SendNone(ply)
	net.Start(A.NET) net.WriteBool(false) net.WriteBool(not CV:GetBool()) net.Send(ply)
end

local function Send(ply)
	if not CV:GetBool() then return SendNone(ply) end
	if not A.History then
		A.Build()
		return SendNone(ply)
	end
	local head, bytes = A.Pack(A.View(A.World, A.History, A.Live))
	local a, b = util.Compress(util.TableToJSON(head)), util.Compress(bytes)
	if not (a and b) or #a + #b > 64000 then return end
	net.Start(A.NET)
	net.WriteBool(true)
	net.WriteUInt(#a, 16) net.WriteData(a, #a)
	net.WriteUInt(#b, 16) net.WriteData(b, #b)
	net.Send(ply)
end

net.Receive(A.ASK, function(_, ply)
	if not IsValid(ply) or (Asked[ply] or 0) > CurTime() then return end
	Asked[ply] = CurTime() + ASK_GAP
	Send(ply)
end)

-- Walking the ground ---------------------------------------------------------------------------------------------------
-- A player who crosses into a place and stays is told its name and what it is remembered for, once in a long while.

local AGAIN = 420
local Walkers = setmetatable({}, { __mode = "k" })

local function Walk()
	if not (CV:GetBool() and A.History) then return end
	for _, ply in ipairs(player.GetHumans()) do
		if ply:Alive() then
			local pos = ply:GetPos()
			local i = A.CellOf(A.World.Grid, pos.x, pos.y)
			local place = i and A.World.Land[i]
			local w = Walkers[ply]
			if not w then w = { Told = {} } Walkers[ply] = w end
			-- two looks in the same place: a border walked along does not flicker
			if place and place == w.Last and place ~= w.In then
				w.In = place
				if (w.Told[place] or 0) <= CurTime() then
					w.Told[place] = CurTime() + AGAIN
					local tale = A.Tale(A.History, A.Live, place)
					local side = tale.Holder and A.History.Houses[tale.Holder]
					net.Start(A.HERE)
					net.WriteString(tale.Name)
					net.WriteUInt(math.min(255, tale.Fights), 8)
					net.WriteString(side and side.Name or "")
					net.WriteColor(side and Color(side.R, side.G, side.B) or color_white)
					net.WriteString(string.sub(tale.Line, 1, 200))
					net.Send(ply)
				end
			end
			w.Last = place
		end
	end
end
timer.Create("TW_AtlasWalk", 1.5, 0, function() if TW.CV.Enabled:GetBool() then Walk() end end)

cvars.AddChangeCallback("tw_atlas", function()
	if CV:GetBool() then return A.Build() end
	if timer.Exists("TW_AtlasSave") then A.Save() end
	A.History, A.World = nil, nil -- every reader of the past asks for these first
end, "TW_Atlas")

hook.Add("InitPostEntity", "TW_Atlas", function() timer.Simple(6, A.Build) end)
if game.GetWorld and IsValid(game.GetWorld()) then timer.Simple(1, A.Build) end -- loaded into a running map
