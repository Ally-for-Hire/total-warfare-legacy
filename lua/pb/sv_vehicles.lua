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
	for _, E in pairs(V.Library) do if istable(E) then E.Immobile = nil end end -- old global flag: immobility is per map now (V.Immobile)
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
		E.Type, E.RawType, E.Mobility = M.Type, M.RawType, E.PartsAir and "Aircraft" or M.Mobility -- parts beat metadata (V.Decode)
		E.MetaCost, E.WeightT, E.Pack, E.PackName, E.Author, E.Description = M.Cost, M.WeightT, M.Pack, M.PackName, M.Author, M.Description
		E.Unsupported = nil
		if E.Mobility == "Aircraft" then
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
	-- Half-width across the hull (baseplate frame): what a lane must clear, unlike the turning radius above.
	local Yaw, HalfW = math.rad(-(BaseYaw or 0)), 40
	local C, S = math.cos(Yaw), math.sin(Yaw)
	for _, Ent in pairs(Dupe.Entities) do
		local P = Ent.PhysicsObjects and Ent.PhysicsObjects[0]
		if P and P.Pos then HalfW = math.max(HalfW, math.abs(P.Pos.x * S + P.Pos.y * C)) end
	end
	return Footprint + 40, BaseYaw or 0, HalfW + 30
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

	-- PB never runs a public vehicle's chips: strip them and drive what they fed itself (sv_chips.lua, docs/CHIPS.md).
	local ChipBindings, ChipReport = PB.Chips.Strip(Dupe)
	if ChipReport.Removed > 0 or (ChipReport.Kept and ChipReport.Kept[1]) then
		print(string.format("[PB] %s: stripped %d chip(s) (%s), kept suspension (%s); %d input(s) now AIO or PB driven%s", tostring(E.Name or E.ID),
			ChipReport.Removed, table.concat(ChipReport.Names, ", "), table.concat(ChipReport.Kept or {}, ", "), ChipReport.Bound,
			#ChipReport.Dropped > 0 and ("; dropped " .. table.concat(ChipReport.Dropped, ", ")) or ""))
	end
	local Footprint, BaseYaw, HalfW = Analyze(Dupe)
	-- Amphibious: the dupe carries ACF waterjets (only those vehicles are routed through water).
	local Amphibious = false
	for _, Ent in pairs(Dupe.Entities) do if type(Ent) == "table" and Ent.Class == "acf_waterjet" then Amphibious = true break end end
	C = { Dupe = Dupe, Footprint = Footprint, BaseYaw = BaseYaw, HalfW = HalfW, Amphibious = Amphibious, HeadZ = tonumber(Dupe.HeadEnt.Z) or 0, ChipBindings = ChipBindings }
	V.Cache[E.ID] = C
	-- Volumetric ACF armours each convex by its saved material; a part with none is "Default", effectively unarmoured.
	-- A dupe made for mass-based armour (no ACF_ArmorMesh / ACF_Armor on any prop) would field paper vehicles.
	if ACF and ACF.ComputeVolumetricMesh and not E.Paper then
		local Props, Armoured = 0, 0
		for _, Ent in pairs(Dupe.Entities) do
			local Cl = type(Ent) == "table" and Ent.Class
			if Cl == "prop_physics" or (isstring(Cl) and Cl:sub(1, 10) == "primitive_") then
				Props = Props + 1
				local M = Ent.EntityMods
				if M and (M.ACF_ArmorMesh or M.ACF_Armor) then Armoured = Armoured + 1 end
			end
		end
		if Props > 0 and Armoured == 0 then
			E.Paper = true
			print("[PB] " .. tostring(E.Name) .. ": no armour data for this ACF's volumetric armour (" .. Props .. " plates on Default); not bought while armoured vehicles exist")
		end
	end
	-- Its parts decide whether it is a ground vehicle (warmup decodes every enabled entry, so this lands before most buys).
	if PB.Packs.PartsMobility(Dupe.Entities) == "Air" and V.Library[E.ID] == E and not E.PartsAir then
		E.PartsAir, E.Mobility = true, "Aircraft"
		E.Unsupported = "aircraft by its parts (airfoils, no wheels or tracks) - PB drives ground vehicles only"
		if E.Role == "auto" then E.Enabled = false end
		V.Save()
		print("[PB] " .. tostring(E.Name) .. ": typed by its parts as an aircraft, not bought for ground war")
	end
	return C
end

-- Paste -----------------------------------------------------------------------------------------

hook.Add("PlayerSpawnedSENT", "PB_BaseOwner", function(Ply, Ent)
	if Ent.PB_IsBase and Ent.PBState then Ent.PBState.OwnerSID = Ply:SteamID64() end
end)

-- PB pastes with its own paster (sv_paste.lua, no player, no AdvDupe2). AdvDupe2's player-less Paste stays as the
-- fallback (docs/PASTE.md 4.1). For it, Primitive and prop2mesh factories (ply:CheckLimit on nil, task 1.4) get the
-- paster's stand-in owner for the duration of one paste; the registry is restored afterwards, even on error.
local function WithOwnerStub(Ents)
	local Reg, Saved = duplicator.EntityClasses, {}
	if type(Reg) ~= "table" then return Saved end
	for _, Data in pairs(Ents) do
		local Class = type(Data) == "table" and Data.Class
		if PB.Paste.IsStubClass(Class) and not Saved[Class] then
			local Entry = Reg[Class]
			local Func = type(Entry) == "table" and Entry.Func
			if isfunction(Func) then
				Saved[Class] = Func
				Entry.Func = function(Ply, ...)
					if Ply == nil then Ply = PB.Paste.OwnerStub end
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

local function PasteAD2(C, Pos, Ang)
	if not (AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Paste) then return nil, "Advanced Duplicator 2 is not installed" end
	local Ents, Cons = table.Copy(C.Dupe.Entities), table.Copy(C.Dupe.Constraints or {})
	local Saved = WithOwnerStub(Ents)
	local Ok, Created = pcall(AdvDupe2.duplicator.Paste, nil, Ents, Cons, Pos, Ang, nil, true)
	RestoreOwnerStub(Saved)
	if not Ok then return nil, tostring(Created) end
	local List = {}
	for _, Ent in pairs(Created) do if IsValid(Ent) then List[#List + 1] = Ent end end
	return List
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
	-- Not into water: every vehicle recycled on gm_guadalcanal had spawned into water and never moved.
	if util.PointContents and bit.band(util.PointContents(Ground + Vector(0, 0, 24)) or 0, CONTENTS_WATER) ~= 0 then return false end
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

--- Drive self-test outcomes (Unit:SelfTest), learned per map like the other selectors (saved in data/pb_bases/adapt/<map>.json):
--- 1 = the dupe moved under throttle here, 0 = it did not even after brake release and the other steering mode. A dupe
--- whose estimate falls below IMMOBILE_AT (two failures on this map, fewer if it never passed) is not bought here again.
V.Drive = V.Drive or PB.Adapt.New({ Name = "drive self-test" })
local DRIVE_PRIOR, IMMOBILE_AT = 0.6, 0.35
function V.DriveReport(E, Outcome, Source) if E and E.ID then V.Drive:Report("drive", E.ID, Outcome, Source) end end
function V.Immobile(E) return E ~= nil and E.ID ~= nil and V.Drive:Estimate("drive", E.ID, DRIVE_PRIOR) < IMMOBILE_AT end

--- How far (0..1 of Len) a hull of the vehicle's width can drive straight out of a spot along Yaw: world and props, so a
--- spot facing a wall, a fence or a parked vehicle scores low. One trace.
local ExitTr = { mask = MASK_SOLID, output = {} }
local function ExitFrac(Ground, Footprint, Yaw, Len, Filter)
	local Half = math.min(Footprint * 0.6, 150)
	ExitTr.start = Ground + Vector(0, 0, 30)
	ExitTr.endpos = ExitTr.start + Angle(0, Yaw, 0):Forward() * Len
	ExitTr.mins, ExitTr.maxs = Vector(-8, -Half, 0), Vector(8, Half, 70)
	ExitTr.filter = Filter
	util.TraceHull(ExitTr)
	return ExitTr.output.StartSolid and 0 or ExitTr.output.Fraction
end

local SPOT_LEVEL_DZ = 120 -- a spawn spot this far above or below the base is on another level
local EXIT_OFFSETS = { 0, 45, -45 }
--- Finds a clear ground spot around Center for a vehicle with the given footprint radius; returns it and the yaw to spawn
--- with (the clearest exit near Facing; nil from the navmesh fallback, meaning keep Facing).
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
					-- Another level than the base (a pit, a lower road, a roof): graph links down are one way, so a vehicle spawned
					-- there has no route back (bigcity mob3d: AA15 / WCV units at z -11290, 111 noroute searches). Last choice only.
					local Dz = math.abs(Down.HitPos.z - Center.z)
					if Dz > SPOT_LEVEL_DZ then Prior = Prior - 0.5 end
					-- A clear drivable exit toward the front (or 45 degrees off it): spawned facing it. Walled-in spots lose.
					local ExitYaw, Exit = Facing, -1
					for _, Off in ipairs(EXIT_OFFSETS) do
						local F = ExitFrac(Down.HitPos, Footprint, Facing + Off, 700, Filter)
						if F > Exit + 0.05 then ExitYaw, Exit = Facing + Off, F end
					end
					Prior = Prior + (Exit - 0.6) * 0.5 - (Exit < 0.35 and 0.3 or 0)
					-- A way out through cells where this width wedged before (learned, Units.Choke) is a worse spot.
					if PB.Units and PB.Units.ChokePenalty then Prior = Prior - math.min(0.4, 0.15 * PB.Units.ChokePenalty(Footprint, Down.HitPos, ExitYaw)) end
					Cands[#Cands + 1] = { P = Down.HitPos, Key = Key, Prior = math.Clamp(Prior, 0.1, 0.95), Yaw = ExitYaw }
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
		for _, C in ipairs(Cands) do if C.Key == Pick then return C.P, C.Yaw end end
		return Cands[1].P, Cands[1].Yaw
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

local function PasteAt(C, Pos, Yaw)
	return Pos + Vector(0, 0, C.HeadZ + 6), Angle(0, Yaw - C.BaseYaw, 0)
end

--- Entity list and controllers of a finished paste; removes the parts when no controller came out.
local function Collect(E, List, Err)
	if not List then E.Error = Err return nil, nil, Err end
	local Controllers = {}
	for _, Ent in ipairs(List) do
		if Ent:GetClass() == "acf_controller" then Controllers[#Controllers + 1] = Ent end
	end
	if #Controllers == 0 then
		V.RemoveEnts(List)
		E.Error = "paste produced no controller"
		return nil, nil, E.Error
	end
	E.Error = nil
	return List, Controllers
end

--- Pastes a library entry in this call (admin test spawns, the bench). Mode "ad2" forces the AdvDupe2 path; otherwise
--- PB's paster, falling back to AdvDupe2 when it fails. Returns entity list, controllers (or nil, nil, error).
function V.Spawn(E, Pos, Yaw, Mode)
	local C, Err = V.Decode(E)
	if not C then E.Error = Err return nil, nil, Err end
	local P, A = PasteAt(C, Pos, Yaw)
	local List, PErr
	if Mode ~= "ad2" then List, PErr = PB.Paste.Run(C.Dupe, P, A) end
	if not List then List, PErr = PasteAD2(C, P, A) end
	return Collect(E, List, PErr)
end

--- Pastes a library entry over the next ticks with PB's paster. Done(List, Controllers, Err) is called once.
--- Alive() returning false aborts the paste and removes its parts. Returns false when it could not start.
function V.SpawnAsync(E, Pos, Yaw, Alive, Done)
	local C, Err = V.Decode(E)
	if not C then E.Error = Err return false, Err end
	local P, A = PasteAt(C, Pos, Yaw)
	return PB.Paste.Start(C.Dupe, P, A, { Alive = Alive, Done = function(List, PErr, Job)
		if not List and not Alive() then return Done(nil, nil, PErr, Job) end -- aborted with its owner: not the dupe's fault
		local L, Ctrls, CErr = Collect(E, List, PErr and ("PB paster: " .. tostring(PErr)))
		if L and Job then PB.Chips.Attach(C.ChipBindings, Job.Created, Ctrls) end
		Done(L, Ctrls, CErr, Job)
	end })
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
-- Part warm-up: one part of each class and model, built and removed, one per tick (first-use class cost and a model's
-- first physics init, PASTE.md 3e). ACF installs its mass/model helpers 1 s after Initialize (contraption_sv.lua
-- "ACF Meta Detour"); an ACF part built before that throws inside ACF, so this waits for them (10 s at most).
local function WarmParts(Caches)
	local Spot = ents.FindByClass("info_player_start")[1] or ents.FindByClass("info_player_*")[1]
	if not IsValid(Spot) or not (PB.Paste and PB.Paste.WarmPart) then return end
	local WarmPos, Warmed, Wait = Spot:GetPos() + Vector(0, 0, 64), {}, SysTime() + 10
	while not (ACF and ACF.Contraption and ACF.Contraption.SetMass) and SysTime() < Wait do coroutine.yield() end
	for Pass = 1, 2 do -- pass 1: one part per class (the large first-use costs, early); pass 2: every other model
		for _, C in ipairs(Caches) do
			for _, Ent in pairs(C.Dupe.Entities) do
				local Cl = type(Ent) == "table" and Ent.Class
				local Key = isstring(Cl) and Cl .. "|" .. tostring(Ent.Model)
				if Key and not Warmed[Key] and (Pass == 2 or not Warmed[Cl]) then
					Warmed[Key], Warmed[Cl] = true, true
					local Done, T0 = PB.Sched.Span("veh.warmpart"), SysTime()
					local Ok, Why = PB.Paste.WarmPart(Ent, WarmPos, Angle(0, 0, 0))
					local Ms, Old = (SysTime() - T0) * 1000, V.WarmStats[Cl] -- per class: the worst model, or a failure
					if not Old or Ms > Old.Ms or not Ok then
						V.WarmStats[Cl] = { Ms = Ms, Ok = Ok, Why = Why, Model = tostring(Ent.Model), N = (Old and Old.N or 0) + 1 }
					else
						Old.N = Old.N + 1
					end
					Done()
					coroutine.yield()
				end
			end
		end
	end
	V.WarmDoneAt = CurTime()
end

function V.Warmup()
	coroutine.yield() -- let every InitPostEntity hook (library seeding) finish first
	local Ids, Caches = {}, {}
	for ID, E in pairs(V.Library) do
		if E.Enabled and not E.Unsupported then Ids[#Ids + 1] = ID end
	end
	table.sort(Ids)
	V.WarmStats = {}
	for _, ID in ipairs(Ids) do
		local Done = PB.Sched.Span("veh.decode")
		local C = V.Decode(V.Library[ID])
		Done()
		if C then -- model precache loads from disk: yield between models once the tick budget is spent
			Caches[#Caches + 1] = C
			local Seen = {}
			for _, Ent in pairs(C.Dupe.Entities) do
				local M = Ent.Model
				if isstring(M) and not Seen[M] then
					Seen[M] = true
					Done = PB.Sched.Span("veh.precache")
					if util.IsValidModel(M) then util.PrecacheModel(M) end
					Done()
					PB.Sched.Yield()
				end
			end
		end
		coroutine.yield() -- at most one decode per tick
	end
	WarmParts(Caches)
end

hook.Add("InitPostEntity", "PB_VehicleWarmup", function() PB.Sched.Job("veh_warmup", V.Warmup) end)

-- Paste statistics (probe field `paste`): MaxMs is the worst single server tick spent pasting, the hitch a player feels.
local function Record(Ms, Job, Mode)
	local St = V.PasteStats or { Count = 0, MaxMs = 0, LastMs = 0, Fallbacks = 0 }
	V.PasteStats = St
	St.Count, St.LastMs, St.Mode = St.Count + 1, Ms, Mode
	St.MaxMs = math.max(St.MaxMs, Ms)
	if Job then
		if (Job.MaxMs or 0) >= (St.WorstMs or 0) then -- the worst PB paste's breakdown (numbers only; the job holds a dupe copy)
			St.WorstMs = Job.MaxMs
			St.Worst = { Final = Job.FinalMs, Ent = Job.WorstEntClass, EntMs = Job.WorstEntMs, Split = Job.Split, Ticks = Job.Ticks }
		end
		St.WallMs = math.max(St.WallMs or 0, Job.WallMs or 0)
		St.FinalMs = math.max(St.FinalMs or 0, Job.FinalMs or 0)
		St.Ticks = math.max(St.Ticks or 0, Job.Ticks or 0)
	end
end

-- After PASTER_FAILS PB paster failures in a row the paster pauses PASTER_PAUSE s, then tries again. AdvDupe2 is no
-- longer a live fallback: it builds the whole vehicle in one tick (a 0.5-2 s freeze on an average server) and fails the
-- same way PB's paster did (a prop protection addon that rejects owner-less parts breaks both).
local PASTER_FAILS, PASTER_PAUSE = 3, 30
V.PasterFails = V.PasterFails or 0
V.PasterPausedUntil = V.PasterPausedUntil or 0
V.AllowAD2Fallback = V.AllowAD2Fallback or false -- opt-in (tools/tests); never on by default

local function Fallback(Req, Spot, Yaw, Why)
	print("[PB] paste: falling back to AdvDupe2 (" .. tostring(Why) .. ")")
	local T0 = SysTime()
	local List, Controllers, Err = V.Spawn(Req.Entry, Spot, Yaw, "ad2")
	Record((SysTime() - T0) * 1000, nil, "ad2")
	V.PasteStats.Fallbacks = V.PasteStats.Fallbacks + 1
	if not List then
		if Req.OnFail then Req.OnFail(Err) end
		return
	end
	Req.OnSpawned(List, Controllers, Spot)
end

PB.Sched.Every("vehicle_paste", 0.25, function(Now)
	if #V.Queue == 0 or PB.Paste.Active or Now < V.PasterPausedUntil then return end
	if PB.Sched.JobRunning("veh_warmup") then return end -- ends or fails on its own; never blocks forever
	if Now - V.LastPaste < (PB.Gov and PB.Gov.SpawnInterval() or PB.CV.SpawnInterval:GetFloat()) then return end -- slower while the server lags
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

	local Dec = V.Decode(Req.Entry)
	if Req.Entry.Mobility == "Aircraft" then -- never sent on ground paths, whatever bought it
		if Req.OnFail then Req.OnFail(Req.Entry.Unsupported or "aircraft") end
		return
	end
	local Yaw = Req.Yaw or Req.Base:GetAngles().y
	local Spot, ExitYaw = V.FindSpawnSpot(Req.Base:GetPos(), (Dec or {}).Footprint or 150, Yaw, {})
	Yaw = ExitYaw or Yaw
	if not Spot then
		if Req.OnFail then Req.OnFail("no clear spawn spot near base") end
		return
	end

	local Base = Req.Base
	local Started, Err = V.SpawnAsync(Req.Entry, Spot, Yaw, function() return IsValid(Base) end, function(List, Controllers, PErr, Job)
		if List then
			V.PasterFails = 0
			Record(Job.MaxMs, Job, "pb")
			return Req.OnSpawned(List, Controllers, Spot)
		end
		if not IsValid(Base) then return end -- aborted with its base: nothing to report to
		V.PasterFails = V.PasterFails + 1
		if V.PasterFails >= PASTER_FAILS then
			V.PasterFails, V.PasterPausedUntil = 0, CurTime() + PASTER_PAUSE
			print("[PB] paste: " .. PASTER_FAILS .. " failures in a row; pausing vehicle spawns for " .. PASTER_PAUSE .. " s")
		end
		if V.AllowAD2Fallback then return Fallback(Req, Spot, Yaw, PErr) end
		print("[PB] paste failed: " .. tostring(PErr))
		if Req.OnFail then Req.OnFail(PErr) end
	end)
	if not Started then
		if Req.OnFail then Req.OnFail(Err) end
	end
end)

function V.RemoveEnts(List)
	for _, Ent in ipairs(List or {}) do
		if IsValid(Ent) then Ent:Remove() end
	end
end
