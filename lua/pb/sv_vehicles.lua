-- Vehicle library. Default content = the public vehicles bundled with ACF-3
-- (data_static/acf_public_dupes), typed with ACF's own pack metadata (MBT, LT, IFV, SPG, AA,
-- Transport). Extra AdvDupe2 files from data/ can still be added from the PB Menu.
-- Decoded dupes are cached once; every paste goes through one global, rate-limited queue so the
-- unavoidable paste hitch never stacks. Each vehicle is profiled live (ACF cost, mass, guns,
-- power-to-weight) the first time it spawns, which is what the commanders use to pick roles.

PB.Vehicles = PB.Vehicles or {}
local V = PB.Vehicles

local LIB_FILE = "pb_bases/vehicles.json"
local SEARCH_ROOTS = { "pb_vehicles", "advdupe2" }

V.Library    = V.Library or {}   -- [id] = entry
V.Cache      = V.Cache or {}     -- [path] = { Dupe, YawOffset, Footprint, HeadZ }
V.Queue      = V.Queue or {}
V.LastPaste  = V.LastPaste or 0
V.LastByBase = V.LastByBase or {}

-- Library persistence ---------------------------------------------------------------------------

function V.Save()
	file.CreateDir("pb_bases")
	file.Write(LIB_FILE, util.TableToJSON(V.Library, true))
end

function V.Load()
	local Raw = file.Read(LIB_FILE, "DATA")
	local Tbl = Raw and util.JSONToTable(Raw)
	V.Library = istable(Tbl) and Tbl or {}
end
V.Load()

--- Merges ACF's bundled public dupes into the library. Keeps the user's per-entry choices
--- (enabled, type override, price override, rename, live profile); refreshes the metadata.
function V.SeedBundled()
	local Found = PB.Packs.Scan(function(Path) return file.Read(Path, "GAME") end,
		function(Root) local _, Dirs = file.Find(Root .. "/*", "GAME") return Dirs or {} end)
	local Seen = {}
	for _, M in ipairs(Found) do
		Seen[M.ID] = true
		local E = V.Library[M.ID]
		if not E then
			E = { ID = M.ID, Enabled = true, Role = "auto", CostOverride = 0 }
			V.Library[M.ID] = E
		end
		E.Bundled, E.File, E.Root = true, M.File, "GAME"
		E.Name = E.CustomName or M.Name
		E.Type, E.RawType, E.Mobility = M.Type, M.RawType, M.Mobility
		E.MetaCost, E.WeightT, E.Pack, E.PackName, E.Author, E.Description = M.Cost, M.WeightT, M.Pack, M.PackName, M.Author, M.Description
		E.Unsupported = nil
		if M.Mobility == "Aircraft" then
			E.Unsupported = "aircraft - PB drives ground vehicles only"
		elseif M.Mobility == "Other" then
			E.Unsupported = "mobility 'Other' (boats, emplacements): not driven over land by PB"
		elseif not M.Type then
			E.Unsupported = "unknown ACF type '" .. tostring(M.RawType) .. "' (set a type override)"
		end
		if E.Unsupported and E.Role == "auto" then E.Enabled = false end
	end
	-- Bundled dupes ACF no longer ships disappear from the library.
	for ID, E in pairs(V.Library) do
		if E.Bundled and not Seen[ID] then V.Library[ID] = nil end
	end
	V.Save()
	print(string.format("[PB] Vehicle library: %d bundled ACF public dupes", #Found))
end
hook.Add("InitPostEntity", "PB_SeedBundled", V.SeedBundled)
if game.GetWorld and IsValid(game.GetWorld()) then V.SeedBundled() end -- Lua refresh

local function SafeName(Path)
	return string.StripExtension(string.GetFileFromFilename(Path))
end

--- Recursively lists dupe files the server can read (depth/entry capped for big collections).
function V.ListFiles()
	local Out = {}
	local function Walk(Dir, Depth)
		if Depth > 5 or #Out >= 800 then return end
		local Files, Dirs = file.Find(Dir .. "/*", "DATA")
		for _, F in ipairs(Files or {}) do
			if string.EndsWith(F, ".txt") then Out[#Out + 1] = Dir .. "/" .. F end
		end
		for _, D in ipairs(Dirs or {}) do Walk(Dir .. "/" .. D, Depth + 1) end
	end
	for _, Root in ipairs(SEARCH_ROOTS) do Walk(Root, 0) end
	return Out
end

function V.Add(Path, Name, Role)
	if not isstring(Path) or not file.Exists(Path, "DATA") then return false, "file not found" end
	if string.find(Path, "..", 1, true) then return false, "bad path" end
	V.Library[Path] = V.Library[Path] or { ID = Path, File = Path, Root = "DATA", Enabled = true, Role = "auto", CostOverride = 0 }
	local E = V.Library[Path]
	E.Name = Name and Name ~= "" and string.sub(Name, 1, 48) or E.Name or SafeName(Path)
	if Role and (Role == "auto" or PB.Types[Role]) then E.Role = Role end
	V.Cache[Path] = nil
	V.Save()
	return true
end

function V.Remove(ID)
	local E = V.Library[ID]
	if E and E.Bundled then E.Enabled = false V.Save() return end -- bundled entries just disable
	V.Library[ID] = nil
	V.Cache[ID] = nil
	V.Save()
end

--- The vehicle's type: menu override first, then ACF's pack metadata, then a guess from the live profile.
function V.Role(E)
	if E.Role and E.Role ~= "auto" and PB.Types[E.Role] then return E.Role end
	if E.Type and PB.Types[E.Type] then return E.Type end
	return E.Profile and E.Profile.AutoType or "MBT"
end

--- Supply price. The cheapest profiled enabled vehicle costs 100; others scale by ACF cost.
function V.Price(E)
	if E.CostOverride and E.CostOverride > 0 then return E.CostOverride end
	local function CostOf(O) return (O.Profile and O.Profile.Cost and O.Profile.Cost > 0 and O.Profile.Cost) or O.MetaCost end
	local Cost = CostOf(E)
	if not Cost or Cost <= 0 then return 150 end
	local Cheapest = math.huge
	for _, O in pairs(V.Library) do
		local C = O.Enabled and CostOf(O)
		if C and C > 0 and C < Cheapest then Cheapest = C end
	end
	return math.Clamp(math.Round(100 * Cost / Cheapest), 60, 600)
end

--- Combat power estimate used for force ratios (1 = cheapest vehicle).
function V.Power(E)
	return V.Price(E) / 100
end

-- Decoding --------------------------------------------------------------------------------------

local function Analyze(Dupe)
	local Footprint, BaseYaw = 60, nil
	for _, Ent in pairs(Dupe.Entities) do
		local P = Ent.PhysicsObjects and Ent.PhysicsObjects[0]
		if P and P.Pos then
			Footprint = math.max(Footprint, math.sqrt(P.Pos.x * P.Pos.x + P.Pos.y * P.Pos.y))
			if Ent.Class == "acf_baseplate" and P.Angle then BaseYaw = P.Angle.y end
		end
	end
	return Footprint + 40, BaseYaw or 0
end

--- Decodes a library entry (or a DATA-relative path for entries not in the library yet).
function V.Decode(E)
	if isstring(E) then E = V.Library[E] or { ID = E, File = E, Root = "DATA" } end
	local Path = E.File or E.ID
	local C = V.Cache[E.ID]
	if C then return C end

	local Raw = file.Read(Path, E.Root or "DATA")
	if not Raw then return nil, "cannot read " .. Path end

	local Dupe, DecodeErr = PB.Codec.Decode(Raw) -- PB's own reader: AD2's deserializer is ~99 % of its decode time
	if not Dupe then return nil, "decode failed: " .. tostring(DecodeErr) end

	local HasController = false
	for _, Ent in pairs(Dupe.Entities) do
		if Ent.Class == "acf_controller" then HasController = true break end
	end
	if not HasController then return nil, "dupe has no ACF All-In-One controller (acf_controller)" end

	local Footprint, BaseYaw = Analyze(Dupe)
	C = { Dupe = Dupe, Footprint = Footprint, BaseYaw = BaseYaw, HeadZ = tonumber(Dupe.HeadEnt.Z) or 0 }
	V.Cache[E.ID] = C
	return C
end

-- Paste -----------------------------------------------------------------------------------------

hook.Add("PlayerSpawnedSENT", "PB_BaseOwner", function(Ply, Ent)
	if Ent.PB_IsBase and Ent.PBState then Ent.PBState.OwnerSID = Ply:SteamID64() end
end)

-- No player is involved in a PB paste: AdvDupe2's Paste has a complete Player == nil path (docs/PASTE.md 4.1),
-- so nothing about undo lists, cleanup, limits or the Player metatable is touched.
-- Primitive and prop2mesh entity factories call ply:CheckLimit(...) with no nil check, so a player-less paste lost
-- every one of them (task 1.4: 456 entities in the bundled dupes). For the duration of one paste, those classes get
-- a stand-in owner. It is a plain table: IsValid() is false for it, so Primitive skips its owner-only branch, and
-- prop2mesh just stores it. The registry is restored afterwards, even on error.
local OwnerStub = { CheckLimit = function() return true end }

local function IsStubClass(Class)
	return type(Class) == "string" and (Class:sub(1, 10) == "primitive_" or Class == "sent_prop2mesh" or Class == "sent_prop2mesh_legacy")
end

local function WithOwnerStub(Ents)
	local Reg, Saved = duplicator.EntityClasses, {}
	if type(Reg) ~= "table" then return Saved end
	local Seen = {}
	for _, Data in pairs(Ents) do
		local Class = type(Data) == "table" and Data.Class
		if IsStubClass(Class) and not Seen[Class] then
			Seen[Class] = true
			local Entry = Reg[Class]
			local Func = type(Entry) == "table" and Entry.Func
			if isfunction(Func) then
				Saved[Class] = Func
				Entry.Func = function(Ply, ...)
					if Ply == nil then Ply = OwnerStub end
					return Func(Ply, ...)
				end
			end
		end
	end
	return Saved
end

local function RestoreOwnerStub(Saved)
	for Class, Func in pairs(Saved) do
		local Entry = duplicator.EntityClasses[Class]
		if type(Entry) == "table" then Entry.Func = Func end
	end
end

local function PasteGuarded(Ents, Cons, Pos, Ang)
	local Saved = WithOwnerStub(Ents)
	local Ok, Created = pcall(AdvDupe2.duplicator.Paste, nil, Ents, Cons, Pos, Ang, nil, true)
	RestoreOwnerStub(Saved)
	if not Ok then return nil, tostring(Created) end
	return Created
end

local HullTr = {}
local HullData = { output = HullTr, mask = MASK_SOLID }

--- True when a damaging map trigger overlaps the vehicle's footprint (maps have kill zones, acid, out-of-bounds hurt volumes).
local function InHazard(Ground, Footprint)
	for _, E in ipairs(ents.FindInBox(Ground - Vector(Footprint, Footprint, 40), Ground + Vector(Footprint, Footprint, 200))) do
		local C = E:GetClass()
		if C == "trigger_hurt" or C == "trigger_hurt_ghost" or C == "point_hurt" or C == "func_nobuild" then return true end
	end
	return false
end

local function HullClear(Ground, Footprint, Filter)
	if InHazard(Ground, Footprint) then return false end
	HullData.start = Ground + Vector(0, 0, 24)
	HullData.endpos = Ground + Vector(0, 0, 26)
	HullData.mins = Vector(-Footprint, -Footprint, 0)
	HullData.maxs = Vector(Footprint, Footprint, 120)
	HullData.filter = Filter
	util.TraceHull(HullData)
	return not HullTr.Hit
end

--- Spawn spots learn: every clear candidate is offered to PB.Adapt (context = the base's area, option = a 256 u cell of the
--- map), prior = how good the ray order says it is. A spot whose vehicle stalled (Unit:ReportSpot 0) loses share; one whose
--- vehicle got away keeps it. The map's own geometry decides which spots are bad, nothing is hand-listed.
V.Spot = V.Spot or PB.Adapt.New({ Name = "spawn spot" })
function V.SpotCtx(BasePos) return "s:" .. math.floor(BasePos.x / 1024) .. ":" .. math.floor(BasePos.y / 1024) end
function V.SpotKey(Pos) return math.floor(Pos.x / 256) .. "," .. math.floor(Pos.y / 256) end

--- Finds a clear ground spot around Center for a vehicle with the given footprint radius.
--- Ladder: rays around the preferred facing first (several clear candidates, then the learned choice among them); then
--- known-drivable navmesh nodes nearest the base (city streets, tight yards); the caller reports failure only when both find nothing.
function V.FindSpawnSpot(Center, Footprint, Facing, Filter)
	-- A spot must lie on the base's own navmesh component, within 250 u (3D) of a node: that rules out rooftops,
	-- overhangs and fenced-off islands that a straight-down trace happily accepts on a city map.
	local Nav = PB.Nav
	local Root = Nav and Nav.Ready and Nav.Nearest(Center)
	local Comp = Root and Nav.Comp[Root]
	local function OnNav(P)
		if not Comp then return true, nil end
		local N, D2 = Nav.Nearest(P, Comp)
		return N ~= nil and D2 < 250 * 250, N
	end
	local Step = 360 / 12
	local Cands, Seen = {}, {}
	for Ring = 1, 4 do
		local Dist = 250 + Footprint * 1.4 * Ring
		for I = 0, 11 do
			-- 0, +30, -30, +60, -60 ... degrees around the preferred facing
			local Yaw = Facing + math.ceil(I / 2) * Step * (I % 2 == 0 and 1 or -1)
			local Dir = Angle(0, Yaw, 0):Forward()
			local P = Center + Dir * Dist
			local Down = util.TraceLine({ start = P + Vector(0, 0, 300), endpos = P - Vector(0, 0, 800), mask = MASK_SOLID_BRUSHONLY })
			if Down.Hit and Down.HitNormal.z > 0.8 and not Down.StartSolid then
				local Ok, Node = OnNav(Down.HitPos)
				local Key = V.SpotKey(Down.HitPos)
				if Ok and not Seen[Key] and HullClear(Down.HitPos, Footprint, Filter) then
					Seen[Key] = true
					local Prior = 0.9 - 0.1 * #Cands
					local Wid = Node and Nav.Wid and Nav.Wid[Node]
					if Wid then Prior = Prior + (Wid >= Footprint * 2.2 and 0.05 or -0.15) end -- room to drive away
					Cands[#Cands + 1] = { P = Down.HitPos, Key = Key, Prior = math.Clamp(Prior, 0.1, 0.95) }
					if #Cands >= 5 then break end
				end
			end
		end
		if #Cands >= 5 then break end
	end
	if #Cands > 0 then
		local Opts = {}
		for I, C in ipairs(Cands) do Opts[I] = { Key = C.Key, Prior = C.Prior } end
		local Pick = V.Spot:Choose(V.SpotCtx(Center), Opts)
		for _, C in ipairs(Cands) do if C.Key == Pick then return C.P end end
		return Cands[1].P
	end

	if not (Nav and Nav.Ready) then return end
	local Near, MaxD2 = {}, 3500 * 3500
	for N = 1, Nav.Count do
		local D2 = Nav.Pos[N]:DistToSqr(Center)
		if D2 < MaxD2 and D2 > 200 * 200 and (not Comp or Nav.Comp[N] == Comp) then Near[#Near + 1] = { N = N, D2 = D2 } end
	end
	table.sort(Near, function(A, B) return A.D2 < B.D2 end)
	for I = 1, math.min(#Near, 40) do
		local P = Nav.Pos[Near[I].N]
		if HullClear(P, Footprint, Filter) then return P end
	end
end

--- Synchronously pastes a library entry. Returns entity list, controller (or nil, error).
function V.Spawn(E, Pos, Yaw)
	local C, Err = V.Decode(E)
	if not C then E.Error = Err return nil, nil, Err end
	if not (AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Paste) then
		return nil, nil, "Advanced Duplicator 2 is not installed" -- the paste step still needs it (docs/PASTE.md)
	end

	local Ents, Cons = table.Copy(C.Dupe.Entities), table.Copy(C.Dupe.Constraints or {})
	local Created, PErr = PasteGuarded(Ents, Cons, Pos + Vector(0, 0, C.HeadZ + 6), Angle(0, Yaw - C.BaseYaw, 0))
	if not Created then E.Error = PErr return nil, nil, PErr end

	local List, Controllers = {}, {}
	for _, Ent in pairs(Created) do
		if IsValid(Ent) then
			List[#List + 1] = Ent
			if Ent:GetClass() == "acf_controller" then Controllers[#Controllers + 1] = Ent end
		end
	end

	if #Controllers == 0 then
		for _, Ent in ipairs(List) do Ent:Remove() end
		E.Error = "paste produced no controller"
		return nil, nil, E.Error
	end

	E.Error = nil
	return List, Controllers
end

-- Profiling -------------------------------------------------------------------------------------

-- Type guess for custom (non-bundled) dupes that carry no ACF metadata.
local function AutoType(P)
	if P.Guns == 0 and P.Racks == 0 then return "Transport" end
	if P.Caliber < 50 then return P.Mass < 10000 and "Transport" or "IFV" end
	if P.Caliber >= 100 and P.Mass >= 30000 then return "MBT" end
	if P.Mass < 22000 then return "LT" end
	return "MBT"
end

--- Measures a live vehicle and stores the profile on its library entry.
function V.Profile(E, Ctrl)
	if not IsValid(Ctrl) then return end
	local Con = Ctrl.CFW_GetContraption and Ctrl:CFW_GetContraption()
	if not Con then return end

	local P = { Mass = 0, Caliber = 0, MuzzleVel = 0, Power = 0, Guns = 0, Racks = 0, Crew = 0, Ents = 0, Cost = 0 }
	for Ent in pairs(Con.ents or {}) do
		if IsValid(Ent) then
			P.Ents = P.Ents + 1
			local Phys = Ent:GetPhysicsObject()
			if IsValid(Phys) then P.Mass = P.Mass + Phys:GetMass() end
		end
	end
	for Gun in pairs(Ctrl.Guns or {}) do
		if IsValid(Gun) and not (Ctrl.GunsSmoke and Ctrl.GunsSmoke[Gun]) then
			P.Guns = P.Guns + 1
			if (Gun.Caliber or 0) > P.Caliber then
				P.Caliber = Gun.Caliber or 0
				P.MuzzleVel = Gun.BulletData and Gun.BulletData.MuzzleVel or 0
			end
		end
	end
	for Rack in pairs(Ctrl.Racks or {}) do if IsValid(Rack) then P.Racks = P.Racks + 1 end end
	for Eng in pairs(Ctrl.Engines or {}) do if IsValid(Eng) then P.Power = P.Power + (Eng.PeakPower or 0) end end
	for _ in pairs(Con.entsbyclass and Con.entsbyclass.acf_crew or {}) do P.Crew = P.Crew + 1 end

	local CostSystem = ACF and ACF.Contraption and ACF.Contraption.CostSystem
	if CostSystem and CostSystem.CalcCostsFromContraption then
		local Ok, Cost = pcall(CostSystem.CalcCostsFromContraption, Con)
		if Ok and isnumber(Cost) then P.Cost = Cost end
	end
	if P.Cost <= 0 then P.Cost = P.Mass / 100 + P.Caliber * 3 end

	P.PW = P.Mass > 0 and P.Power / (P.Mass / 1000) or 0 -- kW per tonne
	P.AutoType = AutoType(P)
	P.When = os.time()
	E.Profile = P
	V.Save()
	return P
end

-- Global paste queue ----------------------------------------------------------------------------

--- Request = { Base, Entry, OnSpawned(entList, controllers) , OnFail(err) }
function V.Enqueue(Req)
	V.Queue[#V.Queue + 1] = Req
end

function V.QueuedFor(Base)
	local N = 0
	for _, R in ipairs(V.Queue) do if R.Base == Base then N = N + 1 end end
	return N
end

-- Warm-up: decode every enabled dupe and load its models once at map start, before anyone plays. First-use decode
-- (185-764 ms) and cold model loads made the first paste of each dupe cost up to 1.2 s (task 1.9, runs b15, w18).
function V.Warmup()
	coroutine.yield() -- let every InitPostEntity hook (library seeding) finish first
	local Ids = {}
	for ID, E in pairs(V.Library) do
		if E.Enabled and not E.Unsupported then Ids[#Ids + 1] = ID end
	end
	table.sort(Ids)
	for _, ID in ipairs(Ids) do
		local Done = PB.Sched.Span("veh.warmup")
		local C = V.Decode(V.Library[ID])
		if C then
			local Seen = {}
			for _, Ent in pairs(C.Dupe.Entities) do
				local M = Ent.Model
				if isstring(M) and not Seen[M] then
					Seen[M] = true
					if util.IsValidModel(M) then util.PrecacheModel(M) end
				end
			end
		end
		Done()
		coroutine.yield() -- one dupe per tick
	end
end

hook.Add("InitPostEntity", "PB_VehicleWarmup", function() PB.Sched.Job("veh_warmup", V.Warmup) end)

-- Paste timing: AD2 fires PreCreateEntity at the start of every entity, so the first and last firing split a paste
-- into the entity loop and the tail (constraints, PostEntityPaste, FinishPasting). Measurement only: never yield here,
-- a vehicle must be fully pasted within one tick (parts and chips react to half-built neighbours; see docs/PASTE.md 3b).
hook.Add("AdvDupe2_PreCreateEntity", "PB_PasteTiming", function()
	if not V.Timing then return end
	local Now = SysTime()
	V.Timing.First = V.Timing.First or Now
	V.Timing.Last = Now
end)

PB.Sched.Every("vehicle_paste", 0.25, function(Now)
	if #V.Queue == 0 then return end
	if PB.Sched.JobRunning("veh_warmup") then return end -- ends or fails on its own; never blocks forever
	if Now - V.LastPaste < PB.CV.SpawnInterval:GetFloat() then return end
	if PB.Sched.Stats.AvgMs > PB.CV.BudgetMs:GetFloat() * 1.5 then return end -- AI already busy; wait

	-- Fairness: the base that pasted least recently goes first.
	local Pick, PickT = nil, math.huge
	for I = #V.Queue, 1, -1 do
		local R = V.Queue[I]
		if not IsValid(R.Base) then
			table.remove(V.Queue, I)
		else
			local T = V.LastByBase[R.Base] or 0
			if T <= PickT then Pick, PickT = I, T end
		end
	end
	if not Pick then return end

	local Req = table.remove(V.Queue, Pick)
	V.LastPaste = Now
	V.LastByBase[Req.Base] = Now

	local Spot = V.FindSpawnSpot(Req.Base:GetPos(), (V.Decode(Req.Entry) or {}).Footprint or 150, Req.Yaw or Req.Base:GetAngles().y, { Req.Base })
	if not Spot then
		if Req.OnFail then Req.OnFail("no clear spawn spot near base") end
		return
	end

	V.Timing = {}
	local T0 = SysTime()
	local List, Controllers, Err = V.Spawn(Req.Entry, Spot, Req.Yaw or Req.Base:GetAngles().y)
	local Ms = (SysTime() - T0) * 1000
	V.PasteStats = V.PasteStats or { Count = 0, MaxMs = 0, LastMs = 0 }
	V.PasteStats.Count, V.PasteStats.LastMs = V.PasteStats.Count + 1, Ms
	V.PasteStats.MaxMs = math.max(V.PasteStats.MaxMs, Ms)
	local Tm = V.Timing
	if Tm and Tm.First then
		local St = V.PasteStats
		St.LoopMs = math.max(St.LoopMs or 0, (Tm.Last - Tm.First) * 1000)               -- entity loop up to the last entity's start
		St.TailMs = math.max(St.TailMs or 0, (SysTime() - Tm.Last) * 1000)              -- last entity + constraints + PostEntityPaste + FinishPasting
		St.PreMs = math.max(St.PreMs or 0, (Tm.First - T0) * 1000)                      -- before the first entity (setup)
	end
	V.Timing = nil
	if not List then
		if Req.OnFail then Req.OnFail(Err) end
		return
	end
	Req.OnSpawned(List, Controllers, Spot)
end)

function V.RemoveEnts(List)
	for _, Ent in ipairs(List or {}) do
		if IsValid(Ent) then Ent:Remove() end
	end
end
