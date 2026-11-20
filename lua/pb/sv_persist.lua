-- Per-map persistence. Bases flagged Persistent and all manual zones are written to
-- data/pb_bases/maps/<map>.json and restored on map load and after admin map cleanups.
-- Works on its own (no perma-prop addon needed). Bases also carry their config in NetworkVars and
-- a duplicator modifier, so sandbox "Make Persistent", AdvDupe2 and DT-restoring perma-prop tools
-- restore them too; the PersistID dedupe below prevents double spawns when several are in use.

PB.Persist = PB.Persist or {}
local P = PB.Persist

local function MapFile() return "pb_bases/maps/" .. game.GetMap() .. ".json" end

local function VecT(V) return { x = V.x, y = V.y, z = V.z } end
local function TVec(T) return Vector(T.x or 0, T.y or 0, T.z or 0) end

-- Save files are untrusted input (hand edits, other tools, a crash mid-write). P.Clean keeps only well-formed records:
-- finite positions inside the largest Source world, finite yaw, a config table (ApplyConfig clamps its fields), string
-- ids and names of bounded length, bounded counts. Anything else is dropped, never passed to the engine. Pure (tested).
local WORLD, MAX_BASES, MAX_ZONES = 65536, 32, 64
local function Num(X) return type(X) == "number" and X == X and X > -math.huge and X < math.huge end
local function Pos(T) return type(T) == "table" and Num(T.x) and Num(T.y) and Num(T.z) and math.abs(T.x) < WORLD and math.abs(T.y) < WORLD and math.abs(T.z) < WORLD end
function P.Clean(Data)
	if type(Data) ~= "table" then return nil end
	local Out = { Bases = {}, Zones = {} }
	for _, Rec in ipairs(type(Data.Bases) == "table" and Data.Bases or {}) do
		if #Out.Bases >= MAX_BASES then break end
		if type(Rec) == "table" and Pos(Rec.Pos) and (Rec.Yaw == nil or Num(Rec.Yaw)) and (Rec.Cfg == nil or type(Rec.Cfg) == "table") then
			local Cfg = Rec.Cfg or {}
			if Cfg.ID ~= nil and not (type(Cfg.ID) == "string" and #Cfg.ID <= 40) then Cfg.ID = nil end
			if Cfg.Color ~= nil and type(Cfg.Color) ~= "table" then Cfg.Color = nil end
			Out.Bases[#Out.Bases + 1] = { Pos = Rec.Pos, Yaw = Rec.Yaw or 0, Cfg = Cfg }
		end
	end
	for _, Rec in ipairs(type(Data.Zones) == "table" and Data.Zones or {}) do
		if #Out.Zones >= MAX_ZONES then break end
		if type(Rec) == "table" and Pos(Rec.Pos) and type(Rec.Name) == "string" and #Rec.Name <= 32 and (Rec.Radius == nil or Num(Rec.Radius)) then
			Out.Zones[#Out.Zones + 1] = { Pos = Rec.Pos, Name = Rec.Name, Radius = Rec.Radius and math.Clamp(Rec.Radius, 150, 4000) or nil }
		end
	end
	return Out
end

--- An unreadable save is moved aside (<file>.bad) so it is reported once and never retried at every map load.
local function Quarantine(Path, Why)
	if file.Rename then file.Rename(Path, Path .. ".bad") end
	print("[PB] save file " .. Path .. " is unreadable (" .. Why .. "): moved to " .. Path .. ".bad, starting without it")
end
P.Quarantine = Quarantine

function P.Save()
	if P.Loading then return end
	local Data = { Version = 1, Bases = {}, Zones = {} }
	for _, Base in ipairs(PB.ActiveBases()) do
		if Base:GetPersistent() then
			local Cfg = Base:GetConfig()
			Cfg.Color = VecT(Cfg.Color)
			Data.Bases[#Data.Bases + 1] = { Pos = VecT(Base:GetPos()), Yaw = Base:GetAngles().y, Cfg = Cfg }
		end
	end
	for _, Z in ipairs(PB.Zones.All()) do
		if Z:GetManual() then
			Data.Zones[#Data.Zones + 1] = { Pos = VecT(Z:GetPos()), Name = Z:GetZoneName(), Radius = Z:GetRadius() }
		end
	end
	file.CreateDir("pb_bases/maps")
	file.Write(MapFile(), util.TableToJSON(Data, true))
end

function P.SaveSoon()
	timer.Create("PB_PersistSave", 2, 1, P.Save)
end

hook.Add("PB_BaseChanged", "PB_Persist", function() P.SaveSoon() end)
hook.Add("PB_ZonesChanged", "PB_Persist", function() P.SaveSoon() end)
hook.Add("ShutDown", "PB_Persist", function() timer.Remove("PB_PersistSave") P.Save() end)

function P.Load()
	local Raw = file.Read(MapFile(), "DATA")
	if not Raw or Raw == "" then return end
	local Data = #Raw < 4e6 and P.Clean(util.JSONToTable(Raw)) or nil
	if not Data then return Quarantine(MapFile(), #Raw >= 4e6 and "too large" or "not a PB save") end

	P.Loading = true
	for _, Rec in ipairs(Data.Bases) do
		local Cfg = Rec.Cfg
		if not (Cfg.ID and PB.FindBaseByID(Cfg.ID)) then
			local Ok, Err = pcall(function()
				local Base = ents.Create("pb_base")
				if not IsValid(Base) then return end
				Base:SetPos(TVec(Rec.Pos))
				Base:SetAngles(Angle(0, Rec.Yaw, 0))
				if Cfg.ID then Base:SetPersistID(Cfg.ID) end -- before Spawn so defaults are skipped
				Base:Spawn()
				Base:Activate()
				Cfg.Color = TVec(Cfg.Color or {})
				Base:ApplyConfig(Cfg)
			end)
			if not Ok then print("[PB] a saved base could not be restored: " .. tostring(Err)) end
		end
	end

	local Existing = {}
	for _, Z in ipairs(PB.Zones.All()) do Existing[Z:GetZoneName()] = Z end
	for _, Rec in ipairs(Data.Zones) do
		if not (Existing[Rec.Name] and Existing[Rec.Name]:GetManual()) then
			local Ok, Err = pcall(PB.Zones.Create, TVec(Rec.Pos), Rec.Name, Rec.Radius, true)
			if not Ok then print("[PB] a saved zone could not be restored: " .. tostring(Err)) end
		end
	end
	P.Loading = false
	print(string.format("[PB] Restored %d bases and %d zones for %s", #(Data.Bases or {}), #(Data.Zones or {}), game.GetMap()))
end

-- Delay so DT-restoring perma-prop addons and sandbox persistence spawn their copies first.
hook.Add("InitPostEntity", "PB_PersistLoad", function() timer.Simple(3, P.Load) end)
hook.Add("PostCleanupMap", "PB_PersistLoad", function()
	-- Live units were wiped with the map; drop their brains and restore persistent bases/zones.
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I]:Shutdown() end
	PB.Vehicles.Queue = {}
	timer.Simple(1, function()
		P.Load()
		timer.Simple(2, function()
			for _, Z in ipairs(PB.Zones.All()) do if not Z:GetManual() then return end end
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
	file.Write(AdaptFile(), util.TableToJSON({ Version = 1, Buy = PB.Commander.Buy:Export(), Route = PB.Units and PB.Units.Route and PB.Units.Route:Export() or nil, Spot = PB.Vehicles and PB.Vehicles.Spot and PB.Vehicles.Spot:Export() or nil, Counter = PB.General and PB.General.Counter:Export() or nil, Assault = PB.General and PB.General.Assault and PB.General.Assault:Export() or nil, Drive = PB.Vehicles and PB.Vehicles.Drive and PB.Vehicles.Drive:Export() or nil, Choke = PB.Units and PB.Units.Choke and PB.Units.Choke:Export() or nil }))
end

function P.LoadAdapt()
	local Raw = file.Read(AdaptFile(), "DATA")
	local Data = Raw and #Raw < 2e6 and util.JSONToTable(Raw)
	if type(Data) ~= "table" then return end
	if PB.Commander and PB.Commander.Buy then PB.Commander.Buy:Import(Data.Buy) end
	if PB.Units and PB.Units.Route and Data.Route then PB.Units.Route:Import(Data.Route) end
	if PB.Vehicles and PB.Vehicles.Spot and Data.Spot then PB.Vehicles.Spot:Import(Data.Spot) end
	if PB.General and Data.Counter then PB.General.Counter:Import(Data.Counter) end -- threat -> counter table
	if PB.General and PB.General.Assault and Data.Assault then PB.General.Assault:Import(Data.Assault) end -- assault threshold
	if PB.Vehicles and PB.Vehicles.Drive and Data.Drive then PB.Vehicles.Drive:Import(Data.Drive) end -- drive self-test (per-map immobile)
	if PB.Units and PB.Units.Choke and Data.Choke then PB.Units.Choke:Import(Data.Choke) end -- wedge cells per hull width (mobility-3)
end

hook.Add("PB_UnitDied", "PB_PersistAdapt", function() Dirty = true end)
hook.Add("PB_UnitRecycled", "PB_PersistAdapt", function() Dirty = true end)
hook.Add("InitPostEntity", "PB_PersistAdaptLoad", P.LoadAdapt)
hook.Add("ShutDown", "PB_PersistAdaptSave", P.SaveAdapt)
timer.Create("PB_PersistAdaptSave", 120, 0, P.SaveAdapt)
