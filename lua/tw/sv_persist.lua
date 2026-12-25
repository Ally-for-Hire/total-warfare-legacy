-- Per-map persistence. Bases flagged Persistent are written to
-- data/tw_bases/maps/<map>.json and restored on map load and after admin map cleanups.
-- Works on its own (no perma-prop addon needed). Bases also carry their config in NetworkVars and
-- a duplicator modifier, so sandbox "Make Persistent", AdvDupe2 and DT-restoring perma-prop tools
-- restore them too; the PersistID dedupe below prevents double spawns when several are in use.

TW.Persist = TW.Persist or {}
local Persist = TW.Persist

local function MapFile() return "tw_bases/maps/" .. game.GetMap() .. ".json" end

local function VecT(vec) return { x = vec.x, y = vec.y, z = vec.z } end
local function TVec(pos) return Vector(pos.x or 0, pos.y or 0, pos.z or 0) end

-- Save files are untrusted input (hand edits, other tools, a crash mid-write). Persist.Clean keeps only well-formed records:
-- finite positions inside the largest Source world, finite yaw, a config table (ApplyConfig clamps its fields), string
-- ids of bounded length, bounded counts. Older files' Zones list (capture zones, gone) is ignored. Anything else is dropped, never passed to the engine. Pure (tested).
local WORLD, MAX_BASES = 65536, 32
local Num = TW.Finite
local function Pos(vec) return type(vec) == "table" and Num(vec.x) and Num(vec.y) and Num(vec.z) and math.abs(vec.x) < WORLD and math.abs(vec.y) < WORLD and math.abs(vec.z) < WORLD end
function Persist.Clean(data)
	if type(data) ~= "table" then return nil end
	local out = { Bases = {} }
	for _, rec in ipairs(type(data.Bases) == "table" and data.Bases or {}) do
		if #out.Bases >= MAX_BASES then break end
		if type(rec) == "table" and Pos(rec.Pos) and (rec.Yaw == nil or Num(rec.Yaw)) and (rec.Cfg == nil or type(rec.Cfg) == "table") then
			local cfg = rec.Cfg or {}
			if cfg.ID ~= nil and not (type(cfg.ID) == "string" and #cfg.ID <= 40) then cfg.ID = nil end
			if cfg.Color ~= nil and type(cfg.Color) ~= "table" then cfg.Color = nil end
			out.Bases[#out.Bases + 1] = { Pos = rec.Pos, Yaw = rec.Yaw or 0, Cfg = cfg }
		end
	end
	return out
end

--- An unreadable save is moved aside (<file>.bad) so it is reported once and never retried at every map load. An older
--- .bad file is replaced: file.Rename does not overwrite, and a failed rename would leave the bad save in place.
local function Quarantine(path, why)
	if file.Delete then file.Delete(path .. ".bad") end
	if file.Rename then file.Rename(path, path .. ".bad") end
	TW.Print("[TW] save file " .. path .. " is unreadable (" .. why .. "): moved to " .. path .. ".bad, starting without it")
end

-- Nothing is written before the map's save has been read once (Persist.Loaded, set by Persist.Load): a base spawned or changed in
-- the first seconds (a perma-prop addon restoring its copy, an admin, a test) would otherwise save only the bases alive
-- then, over the previous session's file, before Persist.Load reads it. A save asked for meanwhile is written right after.
-- Returns false when the save was deferred.
function Persist.Save()
	if not TW.CV.Enabled:GetBool() then return false end -- off: nothing is written over the saves (sv_switch.lua)
	if Persist.Loading then return false end
	if not Persist.Loaded then Persist.SaveWanted = true return false end
	local data, saved = { Version = 1, Bases = {} }, {}
	for _, base in ipairs(TW.ActiveBases()) do
		if base:GetPersistent() then
			local cfg = base:GetConfig()
			cfg.Color = VecT(cfg.Color)
			data.Bases[#data.Bases + 1] = { Pos = VecT(base:GetPos()), Yaw = base:GetAngles().y, Cfg = cfg }
			if base:GetNW2Bool("TW_Fallen", false) then cfg.Active, Persist.Fallen[cfg.ID] = true, data.Bases[#data.Bases] end
			saved[cfg.ID] = true
		end
	end
	for id, rec in pairs(Persist.Fallen) do if not saved[id] then data.Bases[#data.Bases + 1] = rec end end
	TW.SaveFile(MapFile(), data, true)
	return true
end

Persist.Fallen = Persist.Fallen or {} -- [id] = record: a hand-placed base destroyed in a war stands again when the map next loads

function Persist.SaveSoon()
	timer.Create("TW_PersistSave", 2, 1, Persist.Save)
end

hook.Add("TW_BaseChanged", "TW_Persist", function() Persist.SaveSoon() end)
-- Recorded while it still stands. Save answers, and an answer would keep the event from every listener after this one.
hook.Add("TW_BaseFell", "TW_Persist", function() Persist.Save() end)
hook.Add("ShutDown", "TW_Persist", function() timer.Remove("TW_PersistSave") Persist.Save() end)

-- After the first read (file or not) saving is allowed, and a save deferred until now is written.
local function LoadDone()
	Persist.Loaded = true
	if Persist.SaveWanted then Persist.SaveWanted = nil Persist.SaveSoon() end
end

--- Spawns one base record ({ Pos, Yaw, Cfg }: a save's).
function Persist.Restore(rec)
	local cfg = rec.Cfg
	local ok, err = pcall(function()
		local base = ents.Create("tw_base")
		if not IsValid(base) then return end
		base:SetPos(TVec(rec.Pos))
		base:SetAngles(Angle(0, rec.Yaw, 0))
		if cfg.ID then base:SetPersistID(cfg.ID) end -- before Spawn so defaults are skipped
		base:Spawn()
		base:Activate()
		base:ApplyConfig(cfg) -- types and bounds every field; a save without a colour keeps the base's default
	end)
	if not ok then TW.Print("[TW] a saved base could not be restored: " .. tostring(err)) end
end

function Persist.Load()
	if not TW.CV.Enabled:GetBool() then return end -- off: nothing is laid; sv_switch.lua reads the save when it is on again
	local raw = file.Read(MapFile(), "DATA")
	if not raw or raw == "" then return LoadDone() end
	local data = #raw < 4e6 and Persist.Clean(util.JSONToTable(raw)) or nil
	if not data then Quarantine(MapFile(), #raw >= 4e6 and "too large" or "not a TW save") return LoadDone() end

	Persist.Loading, Persist.Fallen = true, {}
	for _, rec in ipairs(data.Bases) do
		if not (rec.Cfg.ID and TW.FindBaseByID(rec.Cfg.ID)) then Persist.Restore(rec) end
	end

	Persist.Loading = false
	TW.Print(string.format("[TW] Restored %d bases for %s", #(data.Bases or {}), game.GetMap()))
	LoadDone()
end

-- Delay so DT-restoring perma-prop addons and sandbox persistence spawn their copies first.
hook.Add("InitPostEntity", "TW_PersistLoad", function() timer.Simple(3, Persist.Load) end)
-- This file loaded after map start (not through autorun at boot): InitPostEntity has passed, so read the save now, or
-- saving would stay deferred. A Lua reload keeps TW.Persist, so Persist.Loaded is already set and nothing is read twice.
if Persist.Loaded == nil and CurTime() > 5 then timer.Simple(0, Persist.Load) end
hook.Add("PostCleanupMap", "TW_PersistLoad", function()
	-- Live units were wiped with the map; drop their brains and restore persistent bases.
	for i = #TW.Units.List, 1, -1 do TW.Units.List[i]:Shutdown() end
	TW.Vehicles.Queue = {}
	timer.Simple(1, function()
		Persist.Load()
	end)
end)

-- Learned choices (adaptive selectors) are kept per map in their own file, so a bad or missing file never touches bases.
local function AdaptFile() return "tw_bases/adapt/" .. game.GetMap() .. ".json" end
local Dirty = false

function Persist.SaveAdapt()
	if not Dirty or not TW.Commander or not TW.Commander.Buy then return end
	Dirty = false
	TW.SaveFile(AdaptFile(), TW.Adapt.ExportAll()) -- every learner registered with Adapt.Persist
end

function Persist.LoadAdapt()
	local data = TW.LoadFile(AdaptFile(), 2e6)
	if data then TW.Adapt.ImportAll(data) end
end

hook.Add("TW_UnitDied", "TW_PersistAdapt", function() Dirty = true end)
hook.Add("TW_UnitRecycled", "TW_PersistAdapt", function() Dirty = true end)
hook.Add("InitPostEntity", "TW_PersistAdaptLoad", Persist.LoadAdapt)
hook.Add("ShutDown", "TW_PersistAdaptSave", Persist.SaveAdapt)
timer.Create("TW_PersistAdaptSave", 120, 0, Persist.SaveAdapt)
