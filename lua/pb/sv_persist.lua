-- Per-map persistence. Bases flagged Persistent and all manual zones are written to
-- data/pb_bases/maps/<map>.json and restored on map load and after admin map cleanups.
-- Works on its own (no perma-prop addon needed). Bases also carry their config in NetworkVars and
-- a duplicator modifier, so sandbox "Make Persistent", AdvDupe2 and DT-restoring perma-prop tools
-- restore them too; the PersistID dedupe below prevents double spawns when several are in use.

PB.Persist = PB.Persist or {}
local P = PB.Persist

local function MapFile() return "pb_bases/maps/" .. game.GetMap() .. ".json" end

local function VecT(v) return { x = v.x, y = v.y, z = v.z } end
local function TVec(t) return Vector(t.x or 0, t.y or 0, t.z or 0) end

-- Save files are untrusted input (hand edits, other tools, a crash mid-write). P.Clean keeps only well-formed records:
-- finite positions inside the largest Source world, finite yaw, a config table (ApplyConfig clamps its fields), string
-- ids and names of bounded length, bounded counts. Anything else is dropped, never passed to the engine. Pure (tested).
local WORLD, MAX_BASES, MAX_ZONES = 65536, 32, 64
local function Num(x) return type(x) == "number" and x == x and x > -math.huge and x < math.huge end
local function Pos(t) return type(t) == "table" and Num(t.x) and Num(t.y) and Num(t.z) and math.abs(t.x) < WORLD and math.abs(t.y) < WORLD and math.abs(t.z) < WORLD end
function P.Clean(data)
	if type(data) ~= "table" then return nil end
	local out = { Bases = {}, Zones = {} }
	for _, rec in ipairs(type(data.Bases) == "table" and data.Bases or {}) do
		if #out.Bases >= MAX_BASES then break end
		if type(rec) == "table" and Pos(rec.Pos) and (rec.Yaw == nil or Num(rec.Yaw)) and (rec.Cfg == nil or type(rec.Cfg) == "table") then
			local cfg = rec.Cfg or {}
			if cfg.ID ~= nil and not (type(cfg.ID) == "string" and #cfg.ID <= 40) then cfg.ID = nil end
			if cfg.Color ~= nil and type(cfg.Color) ~= "table" then cfg.Color = nil end
			out.Bases[#out.Bases + 1] = { Pos = rec.Pos, Yaw = rec.Yaw or 0, Cfg = cfg }
		end
	end
	for _, rec in ipairs(type(data.Zones) == "table" and data.Zones or {}) do
		if #out.Zones >= MAX_ZONES then break end
		if type(rec) == "table" and Pos(rec.Pos) and type(rec.Name) == "string" and #rec.Name <= 32 and (rec.Radius == nil or Num(rec.Radius)) then
			out.Zones[#out.Zones + 1] = { Pos = rec.Pos, Name = rec.Name, Radius = rec.Radius and math.Clamp(rec.Radius, 150, 4000) or nil }
		end
	end
	return out
end

--- An unreadable save is moved aside (<file>.bad) so it is reported once and never retried at every map load.
local function Quarantine(path, why)
	if file.Rename then file.Rename(path, path .. ".bad") end
	print("[PB] save file " .. path .. " is unreadable (" .. why .. "): moved to " .. path .. ".bad, starting without it")
end
P.Quarantine = Quarantine

-- Nothing is written before the map's save has been read once (P.Loaded, set by P.Load): a base spawned or changed in
-- the first seconds (a perma-prop addon restoring its copy, an admin, a test) would otherwise save only the bases alive
-- then, over the previous session's file, before P.Load reads it. A save asked for meanwhile is written right after.
-- Returns false when the save was deferred.
function P.Save()
	if P.Loading then return false end
	if not P.Loaded then P.SaveWanted = true return false end
	local data = { Version = 1, Bases = {}, Zones = {} }
	for _, base in ipairs(PB.ActiveBases()) do
		if base:GetPersistent() then
			local cfg = base:GetConfig()
			cfg.Color = VecT(cfg.Color)
			data.Bases[#data.Bases + 1] = { Pos = VecT(base:GetPos()), Yaw = base:GetAngles().y, Cfg = cfg }
		end
	end
	for _, z in ipairs(PB.Zones.All()) do
		if z:GetManual() then
			data.Zones[#data.Zones + 1] = { Pos = VecT(z:GetPos()), Name = z:GetZoneName(), Radius = z:GetRadius() }
		end
	end
	file.CreateDir("pb_bases/maps")
	file.Write(MapFile(), util.TableToJSON(data, true))
	return true
end

function P.SaveSoon()
	timer.Create("PB_PersistSave", 2, 1, P.Save)
end

hook.Add("PB_BaseChanged", "PB_Persist", function() P.SaveSoon() end)
hook.Add("PB_ZonesChanged", "PB_Persist", function() P.SaveSoon() end)
hook.Add("ShutDown", "PB_Persist", function() timer.Remove("PB_PersistSave") P.Save() end)

-- After the first read (file or not) saving is allowed, and a save deferred until now is written.
local function LoadDone()
	P.Loaded = true
	if P.SaveWanted then P.SaveWanted = nil P.SaveSoon() end
end

function P.Load()
	local raw = file.Read(MapFile(), "DATA")
	if not raw or raw == "" then return LoadDone() end
	local data = #raw < 4e6 and P.Clean(util.JSONToTable(raw)) or nil
	if not data then Quarantine(MapFile(), #raw >= 4e6 and "too large" or "not a PB save") return LoadDone() end

	P.Loading = true
	for _, rec in ipairs(data.Bases) do
		local cfg = rec.Cfg
		if not (cfg.ID and PB.FindBaseByID(cfg.ID)) then
			local ok, err = pcall(function()
				local base = ents.Create("pb_base")
				if not IsValid(base) then return end
				base:SetPos(TVec(rec.Pos))
				base:SetAngles(Angle(0, rec.Yaw, 0))
				if cfg.ID then base:SetPersistID(cfg.ID) end -- before Spawn so defaults are skipped
				base:Spawn()
				base:Activate()
				cfg.Color = TVec(cfg.Color or {})
				base:ApplyConfig(cfg)
			end)
			if not ok then print("[PB] a saved base could not be restored: " .. tostring(err)) end
		end
	end

	local existing = {}
	for _, z in ipairs(PB.Zones.All()) do existing[z:GetZoneName()] = z end
	for _, rec in ipairs(data.Zones) do
		if not (existing[rec.Name] and existing[rec.Name]:GetManual()) then
			local ok, err = pcall(PB.Zones.Create, TVec(rec.Pos), rec.Name, rec.Radius, true)
			if not ok then print("[PB] a saved zone could not be restored: " .. tostring(err)) end
		end
	end
	P.Loading = false
	print(string.format("[PB] Restored %d bases and %d zones for %s", #(data.Bases or {}), #(data.Zones or {}), game.GetMap()))
	LoadDone()
end

-- Delay so DT-restoring perma-prop addons and sandbox persistence spawn their copies first.
hook.Add("InitPostEntity", "PB_PersistLoad", function() timer.Simple(3, P.Load) end)
-- This file loaded after map start (not through autorun at boot): InitPostEntity has passed, so read the save now, or
-- saving would stay deferred. A Lua reload keeps PB.Persist, so P.Loaded is already set and nothing is read twice.
if P.Loaded == nil and CurTime() > 5 then timer.Simple(0, P.Load) end
hook.Add("PostCleanupMap", "PB_PersistLoad", function()
	-- Live units were wiped with the map; drop their brains and restore persistent bases/zones.
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i]:Shutdown() end
	PB.Vehicles.Queue = {}
	timer.Simple(1, function()
		P.Load()
		timer.Simple(2, function()
			for _, z in ipairs(PB.Zones.All()) do if not z:GetManual() then return end end
			if PB.Nav.Ready then PB.Zones.AutoGenerate() end
		end)
	end)
end)

-- Learned choices (adaptive selectors) are kept per map in their own file, so a bad or missing file never touches bases.
local function AdaptFile() return "pb_bases/adapt/" .. game.GetMap() .. ".json" end
local Dirty = false

function P.SaveAdapt()
	if not Dirty or not PB.Commander or not PB.Commander.Buy then return end
	Dirty = false
	file.CreateDir("pb_bases/adapt")
	file.Write(AdaptFile(), util.TableToJSON({ Version = 1, Buy = PB.Commander.Buy:Export(), Route = PB.Units and PB.Units.Route and PB.Units.Route:Export() or nil, Spot = PB.Vehicles and PB.Vehicles.Spot and PB.Vehicles.Spot:Export() or nil, Counter = PB.General and PB.General.Counter:Export() or nil, Assault = PB.General and PB.General.Assault and PB.General.Assault:Export() or nil, Drive = PB.Vehicles and PB.Vehicles.Drive and PB.Vehicles.Drive:Export() or nil, Choke = PB.Units and PB.Units.Choke and PB.Units.Choke:Export() or nil, Hull = PB.Units and PB.Units.ExportHull and PB.Units.ExportHull() or nil }))
end

function P.LoadAdapt()
	local raw = file.Read(AdaptFile(), "DATA")
	local data = raw and #raw < 2e6 and util.JSONToTable(raw)
	if type(data) ~= "table" then return end
	if PB.Commander and PB.Commander.Buy then PB.Commander.Buy:Import(data.Buy) end
	if PB.Units and PB.Units.Route and data.Route then PB.Units.Route:Import(data.Route) end
	if PB.Vehicles and PB.Vehicles.Spot and data.Spot then PB.Vehicles.Spot:Import(data.Spot) end
	if PB.General and data.Counter then PB.General.Counter:Import(data.Counter) end -- threat -> counter table
	if PB.General and PB.General.Assault and data.Assault then PB.General.Assault:Import(data.Assault) end -- assault threshold
	if PB.Vehicles and PB.Vehicles.Drive and data.Drive then PB.Vehicles.Drive:Import(data.Drive) end -- drive self-test (per-map immobile)
	if PB.Units and PB.Units.Choke and data.Choke then PB.Units.Choke:Import(data.Choke) end -- wedge cells per hull width (mobility-3)
	if PB.Units and PB.Units.ImportHull and data.Hull then PB.Units.ImportHull(data.Hull) end -- how each dupe drives (STATE 194)
end

hook.Add("PB_UnitDied", "PB_PersistAdapt", function() Dirty = true end)
hook.Add("PB_UnitRecycled", "PB_PersistAdapt", function() Dirty = true end)
hook.Add("InitPostEntity", "PB_PersistAdaptLoad", P.LoadAdapt)
hook.Add("ShutDown", "PB_PersistAdaptSave", P.SaveAdapt)
timer.Create("PB_PersistAdaptSave", 120, 0, P.SaveAdapt)
