-- PB's own vehicle paster (task P1): builds a PB.Codec-decoded dupe across several ticks inside a per-tick slice, so
-- spawning a vehicle never hitches the server, with no player and without AdvDupe2. It follows AdvDupe2's player-less
-- Paste step for step (advdupe2 sv_clipboard.lua: CreateEntityFromTable :951, Paste :1165, CreateConstraintFromTable
-- :526, ApplyEntityModifiers :736) with three deliberate differences, each needed because the vehicle now exists
-- across ticks (docs/PASTE.md 3b, 3c):
--  1. Parts stay solid while building. AD2 makes every part non-solid until its tail; ACF detours SetNotSolid with a
--     next-tick legality check (ACF contraption_sv.lua:466), and a part caught non-solid is disabled for
--     ACF.IllegalDisableTime (30 s): guns unload, engines stop. That was the failed P1 yield. Parts are frozen, so solid
--     parts never push each other.
--  2. Code chips (E2, Starfall) and their constraints are made in the final tick, so no chip timer sees half a vehicle.
--  3. Generic (unregistered) classes skip AD2's non-strict table.Add (it appends values under integer keys: junk).
-- Entities, then constraints, are spread over ticks (every part is frozen); PostEntityPaste, parenting, solidity and
-- AdvDupe_FinishPasting run together in the final tick, in AD2's order. Unfreezing stays with the unit (sv_unit.lua).

PB.Paste = PB.Paste or {}
local P = PB.Paste

P.SliceMs = 5 -- entity and constraint work per tick; one part can overshoot it, the probe reports the worst tick
P.Stats = P.Stats or { Count = 0, Fail = 0, MaxMs = 0, FinalMaxMs = 0, WallMaxMs = 0, TicksMax = 0, ModErrors = 0 }

local SysTime, pairs, ipairs, pcall, IsValid = SysTime, pairs, ipairs, pcall, IsValid
local CHIPS = { gmod_wire_expression2 = true, starfall_processor = true }
local POS = { pos = true, Pos = true, position = true, Position = true }
local ANG = { ang = true, Ang = true, angle = true, Angle = true }
local MODEL = { model = true, Model = true }

-- Primitive and prop2mesh factories call ply:CheckLimit with no nil check (task 1.4). A plain table: IsValid() is false
-- for it, so Primitive skips its owner-only branch and prop2mesh just stores it.
P.OwnerStub = { CheckLimit = function() return true end }
function P.IsStubClass(Class)
	return type(Class) == "string" and (Class:sub(1, 10) == "primitive_" or Class == "sent_prop2mesh" or Class == "sent_prop2mesh_legacy")
end

local Deadline = math.huge
local function Pause()
	if SysTime() > Deadline then coroutine.yield() end
end

local function Report(_, Msg)
	P.Stats.ModErrors = P.Stats.ModErrors + 1
	if P.Stats.ModErrors <= 20 then print("[PB] paste: " .. tostring(Msg)) end
end
P.Report = Report

-- Creation (AD2 CreateEntityFromTable, Player == nil) ----------------------------------------------------------------

local function DoGenericPhysics(Ent, Data)
	if type(Data.PhysicsObjects) ~= "table" then return end
	for Bone, Args in pairs(Data.PhysicsObjects) do
		local Phys = Ent:GetPhysicsObjectNum(Bone)
		if IsValid(Phys) then Phys:SetPos(Args.Pos) Phys:SetAngles(Args.Angle) Phys:EnableMotion(false) end
	end
end

local function Generic(Data)
	if not util.IsValidModel(Data.Model) then return nil end
	local Ent = ents.Create(Data.Class)
	if not IsValid(Ent) then return nil end
	duplicator.DoGeneric(Ent, Data)
	Ent:Spawn()
	Ent:Activate()
	DoGenericPhysics(Ent, Data)
	return Ent
end

local function MakeProp(Pos, Ang, Model, _, Data) -- AD2's MakeProp: no spawn effect, frozen
	if Data.ModelScale then Data.ModelScale = math.Clamp(Data.ModelScale, 1e-5, 1e5) end
	if not util.IsValidModel(Model) then return nil end
	Data.Pos, Data.Angle, Data.Model, Data.Frozen = Pos, Ang, Model, true
	local Prop = ents.Create("prop_physics")
	if not IsValid(Prop) then return nil end
	duplicator.DoGeneric(Prop, Data)
	Prop:Spawn()
	DoGenericPhysics(Prop, Data)
	if Data.Flex then duplicator.DoFlex(Prop, Data.Flex, Data.FlexScale) end
	return Prop
end

local function Create(V)
	P.LastWhy = nil
	hook.Run("AdvDupe2_PreCreateEntity", V, nil) -- ACF converts old tables here (acf/core/entities/compat.lua)
	local Class = V.Class
	if scripted_ents.GetMember(Class, "DoNotDuplicate") then return nil end
	if hook.Run("AdvDupe2_CanCreateEntity", nil, Class) == false then return nil end
	local EC = duplicator.FindEntityClass(Class)
	local Ent, Sent
	if not EC then
		Ent, Sent = Generic(V), true
	else
		local Args = {}
		for I, Key in pairs(EC.Args) do
			if POS[Key] then Key = "Pos" elseif ANG[Key] then Key = "Angle" elseif MODEL[Key] then Key = "Model" end
			local Val = V[Key]
			if Key == "VehicleTable" and type(Val) == "table" and type(Val.KeyValues) == "table" then
				Val.KeyValues = { limitview = Val.KeyValues.limitview, vehiclescript = Val.KeyValues.vehiclescript }
			end
			Args[I] = Key == "Data" and V or Val
		end
		if Class == "prop_physics" then
			Ent = MakeProp(unpack(Args, 1, #EC.Args))
		else
			local Why
			Ent, Why = EC.Func(P.IsStubClass(Class) and P.OwnerStub or nil, unpack(Args, 1, #EC.Args))
			Sent, P.LastWhy = true, Why -- ACF factories return nil and a reason instead of throwing
		end
	end
	if not IsValid(Ent) then return nil end
	if Sent then
		for Bone = 0, Ent:GetPhysicsObjectCount() - 1 do
			local Phys = Ent:GetPhysicsObjectNum(Bone)
			if IsValid(Phys) then Phys:EnableMotion(false) end
		end
		if V.Skin then Ent:SetSkin(V.Skin) end
		if type(V.BodyG) == "table" then for K, B in pairs(V.BodyG) do Ent:SetBodygroup(K, B) end end
		if Ent.RestoreNetworkVars then Ent:RestoreNetworkVars(V.DT) end
	end
	return Ent
end

-- Clip modifiers (proper_clipping and the formats it imports) ask CanTool for the paster's player and call
-- ply:ChatPrint when refused. A PB paste has no player, so prop protection refuses and the handler throws: every
-- visual clip was lost. For the synchronous call the tool check is answered yes; the stand-in player absorbs the
-- refusal message of the handler's deferred physics-clip check, so visual clips apply and physics clips are skipped.
local CLIP_MODS = { proper_clipping = true, clips = true, clipping_all_prop_clips = true, improved_clipping = true }
-- Hooks run later by other clip addons receive this object as "the player" (ULib calls ply:IsValid() on it), so it
-- answers the usual player methods as an invalid non-player, and any other method call returns nil instead of erroring.
local function No() return false end
local function Nop() end
local ClipOwner = setmetatable({ ChatPrint = Nop, PrintMessage = Nop, SendLua = Nop, IsValid = No, IsPlayer = No,
	IsAdmin = No, IsSuperAdmin = No, IsWorld = No, IsBot = No, IsUserGroup = No, CheckGroup = No,
	SteamID = function() return "" end, SteamID64 = function() return "0" end, UniqueID = function() return "0" end,
	Nick = function() return "PB" end, Name = function() return "PB" end, GetName = function() return "PB" end,
	GetUserGroup = function() return "" end, CheckLimit = function() return true end, AddCount = Nop, AddCleanup = Nop },
	{ __index = function() return Nop end })
local function AllowTool(Name, ...)
	if Name == "CanTool" then return true end
	return P.HookRun(Name, ...)
end

local function ApplyMod(Job, Ent, Type, Data)
	local Fn = duplicator.EntityModifiers[Type]
	if not Fn then return end
	-- Some bundled parts store a mass modifier without a mass; handlers then call SetMass(nil) and throw.
	if Type == "mass" and not (type(Data) == "table" and tonumber(Data.Mass)) then return end
	local Ok, Err
	if CLIP_MODS[Type] then
		P.HookRun = hook.Run
		hook.Run = AllowTool
		Ok, Err = pcall(Fn, ClipOwner, Ent, Data)
		hook.Run = P.HookRun
	else
		-- Every other modifier also gets the stand-in rather than nil: handlers that index the player (ply:ChatPrint,
		-- ply:CheckLimit) no longer throw on a player-less paste, and IsValid(ply) is still false for them.
		Ok, Err = pcall(Fn, ClipOwner, Ent, Data)
	end
	if not Ok then Report(Job, "entity modifier " .. tostring(Type) .. ": " .. tostring(Err)) end
end
P.ApplyMod = ApplyMod -- tests

local function Finish(Job, Ent, V) -- AD2 Paste, per created entity (the non-solid step is left out: see the header)
	Ent.BoneMods = table.Copy(V.BoneMods)
	Ent.EntityMods = table.Copy(V.EntityMods)
	Ent.PhysicsObjects = table.Copy(V.PhysicsObjects)
	if V.CollisionGroup then Ent:SetCollisionGroup(V.CollisionGroup) end
	if Ent.OnDuplicated then Ent:OnDuplicated(V) end
	local Mods = Ent.EntityMods
	if type(Mods) == "table" then
		if type(Mods.trail) == "table" then
			Mods.trail.EndSize = math.Clamp(tonumber(Mods.trail.EndSize) or 0, 0, 1024)
			Mods.trail.StartSize = math.Clamp(tonumber(Mods.trail.StartSize) or 0, 0, 1024)
		end
		for Type, Data in SortedPairs(Mods) do ApplyMod(Job, Ent, Type, Data) end
		if Mods.mass then ApplyMod(Job, Ent, "mass", Mods.mass) end         -- AD2 applies these two again, last
		if Mods.buoyancy then ApplyMod(Job, Ent, "buoyancy", Mods.buoyancy) end
	end
	if type(Ent.BoneMods) == "table" and type(Ent.PhysicsObjects) == "table" then
		for Type, Fn in pairs(duplicator.BoneModifiers) do
			for Bone in pairs(Ent.PhysicsObjects) do
				local BM = Ent.BoneMods[Bone]
				if type(BM) == "table" and BM[Type] then
					local Ok, Err = pcall(Fn, nil, Ent, Bone, Ent:GetPhysicsObjectNum(Bone), BM[Type])
					if not Ok then Report(Job, "bone modifier " .. tostring(Type) .. ": " .. tostring(Err)) end
				end
			end
		end
	end
	Ent.SolidMod = not Ent:IsSolid()
end

--- World placement of every bone (AD2 Paste, the OrigPos == nil branch). False when the table has no usable bone 0.
local function Place(V, Pos, Ang)
	local PO = V.PhysicsObjects
	local P0 = type(PO) == "table" and PO[0]
	if type(P0) ~= "table" or not isvector(P0.Pos) or not isangle(P0.Angle) then return false end
	if type(V.BuildDupeInfo) ~= "table" then V.BuildDupeInfo = {} end
	local Info = V.BuildDupeInfo
	Info.PhysicsObjects = table.Copy(PO)
	local Base = P0.Pos
	Info.PhysicsObjects[0].Pos = Vector(0, 0, 0)
	for I, B in pairs(Info.PhysicsObjects) do
		if type(B) ~= "table" or not isvector(B.Pos) or not isangle(B.Angle) then return false end
		PO[I].Pos, PO[I].Angle = LocalToWorld(B.Pos + Base, B.Angle, Pos, Ang)
		PO[I].Frozen = true
	end
	V.Pos, V.Angle = PO[0].Pos, PO[0].Angle
	Info.PosReset, Info.AngleReset = V.Pos, V.Angle
	return true
end

-- Play-time parts over SPIKE_MS (class, model, factory vs modifier ms, heap delta: negative = a GC step ran inside it).
local SPIKE_MS = 20
P.Spikes = P.Spikes or {}

local CaptureJob -- the job whose factory is running: everything created meanwhile is its to remove on failure
local function Capture(E) local Owned = CaptureJob and CaptureJob.Owned if Owned then Owned[#Owned + 1] = E end end
-- Installed once: it records only while a factory runs (CaptureJob set). Adding and removing it around every part cost
-- 2.2 KB of garbage per part live (hook libraries such as DLib rebuild their tables on each change).
hook.Add("OnEntityCreated", "PB_PasteCapture", Capture)

-- Garbage per paste stage, KB summed over every part (only growth; a GC step inside a stage reads as 0): which of the
-- copy, placement, capture hook and the class factory makes a paste's garbage. Printed by pb_debug_perf.
P.Gc = { Copy = 0, Place = 0, Hook = 0, Create = 0, Finish = 0, Parts = 0 }
local function GcAdd(Key, K0)
	local D = collectgarbage("count") - K0
	if D > 0 then P.Gc[Key] = P.Gc[Key] + D end
	return collectgarbage("count")
end
local function Spawn(Job, K, Src)
	local S0, G0 = SysTime(), collectgarbage("count")
	local V = table.Copy(Src) -- the cached dupe is never modified
	local Gk = GcAdd("Copy", G0)
	P.Gc.Parts = P.Gc.Parts + 1
	Job.EntityList[K] = V
	if type(V.Class) ~= "string" or not Place(V, Job.Pos, Job.Ang) then Job.Why = "no placement" return end
	Gk = GcAdd("Place", Gk)
	local Mark = #Job.Owned
	CaptureJob = Job
	-- Restore whatever AdvDupe2 had: a player's queued AD2 paste spans many ticks with this flag held, and PB pasting a
	-- part in between used to force it false in the middle of the player's paste (their tank came out unlinked).
	local PrevSpawning = AdvDupe2 and AdvDupe2.SpawningEntity
	if AdvDupe2 then AdvDupe2.SpawningEntity = true end
	local Ok, Ent = pcall(Create, V)
	if AdvDupe2 then AdvDupe2.SpawningEntity = PrevSpawning end
	Gk = GcAdd("Create", Gk)
	CaptureJob = nil
	if not Ok then -- AD2 removes what a failed factory left behind
		Report(Job, V.Class .. ": " .. tostring(Ent))
		for I = #Job.Owned, Mark + 1, -1 do SafeRemoveEntity(Job.Owned[I]) Job.Owned[I] = nil end
		return
	end
	if not Ent then Job.Why = "factory: " .. tostring(P.LastWhy) return end
	Job.Created[K] = Ent
	local S1 = SysTime()
	local FOk, Err = pcall(Finish, Job, Ent, V)
	if not FOk then Report(Job, V.Class .. " modifiers: " .. tostring(Err)) end
	GcAdd("Finish", Gk)
	local Ms = (SysTime() - S0) * 1000 -- the slowest single part, to find what overshoots a slice
	if Ms > Job.WorstEntMs then Job.WorstEntMs, Job.WorstEntClass = Ms, V.Class end
	if Ms > SPIKE_MS and not Job.Warm then
		local Sp = P.Spikes
		if #Sp >= 16 then table.remove(Sp, 1) end
		Sp[#Sp + 1] = { At = CurTime(), Class = V.Class, Model = tostring(V.Model), Ms = Ms, CreateMs = (S1 - S0) * 1000,
			GcKb = math.floor(collectgarbage("count") - G0) }
	end
end

-- AdvDupe_FinishPasting listeners that only act on each pasted part by itself (no cross-part or chip state), so PB may
-- call them once per part over several ticks. proper_clipping rebuilds clipped physics there: most of the final tick.
P.PerPartFinish = { proper_clipping = true }

--- AD2's hook.Call("AdvDupe_FinishPasting", nil, Data, 1), one listener at a time (timed; a throwing one does not stop
--- the rest). Returns the per-part listeners left for later and the cost of each listener run now.
local function FinishPasting(Job, Data)
	local Tab, Deferred, By = hook.GetTable and hook.GetTable().AdvDupe_FinishPasting, {}, {}
	if type(Tab) ~= "table" then -- unknown hook library: AD2's exact call
		local Ok, Err = pcall(hook.Call, "AdvDupe_FinishPasting", nil, Data, 1)
		if not Ok then Report(Job, "FinishPasting " .. tostring(Err)) end
		return Deferred, By
	end
	local Copy = {}
	for Name, Fn in pairs(Tab) do Copy[Name] = Fn end -- a listener may add or remove hooks
	for Name, Fn in pairs(Copy) do
		if type(Fn) ~= "function" then -- not a listener
		elseif type(Name) ~= "string" then -- object-keyed hook: GMod passes the object first and drops it once invalid
			if IsValid(Name) then
				local Ok, Err = pcall(Fn, Name, Data, 1)
				if not Ok then Report(Job, "FinishPasting " .. tostring(Name) .. ": " .. tostring(Err)) end
			end
		else
			if P.PerPartFinish[Name] then
				Deferred[Name] = Fn
			else
				local T0 = SysTime()
				local Ok, Err = pcall(Fn, Data, 1)
				if not Ok then Report(Job, "FinishPasting " .. tostring(Name) .. ": " .. tostring(Err)) end
				By[tostring(Name)] = (SysTime() - T0) * 1000
			end
		end
	end
	local GM = gmod and gmod.GetGamemode and gmod.GetGamemode()
	if GM and type(GM.AdvDupe_FinishPasting) == "function" then pcall(GM.AdvDupe_FinishPasting, GM, Data, 1) end
	return Deferred, By
end

--- ACF's controller PostEntityPaste restores every link in one loop, so one throwing or refused link (a turret, a gun)
--- silently drops the ones after it, and an AIO with no baseplate cannot drive (the didikrup LT2 dupe despawned at 4 s).
--- After PostEntityPaste, a controller still missing its baseplate links it again from the saved dupe data, and says why
--- if ACF refuses. Returns true when a relink was needed.
function P.RelinkController(Job, K, Ent, List, Created)
	if Ent:GetClass() ~= "acf_controller" or IsValid(PB.ACFLink(Ent, "Baseplate")) then return false end
	local Mods = type(List[K]) == "table" and type(List[K].EntityMods) == "table" and List[K].EntityMods
	local UD = type(List[K]) == "table" and type(List[K].ACF_UserData) == "table" and List[K].ACF_UserData
	-- master: EntityMods.Baseplate = { index }; dev: ACF_UserData.Baseplate = index
	local Ref = (Mods and type(Mods.Baseplate) == "table" and Mods.Baseplate[1]) or (UD and tonumber(UD.Baseplate))
	local Target = Ref and Created[Ref]
	if not IsValid(Target) or not Ent.Link then
		Report(Job, "controller has no baseplate in the dupe (entity mod Baseplate " .. tostring(Ref) .. ")")
		return false
	end
	local Ok, Linked, Why = pcall(Ent.Link, Ent, Target)
	if not Ok then Report(Job, "controller baseplate relink: " .. tostring(Linked)) end
	if Ok and not Linked then Report(Job, "controller baseplate relink refused: " .. tostring(Why)) end
	P.Stats.Relinked = (P.Stats.Relinked or 0) + 1
	return true
end

-- The build, in AD2's order --------------------------------------------------------------------------------------------

local function Build(Job)
	local Dupe, Chips = Job.Dupe, {}
	for K, Src in pairs(Dupe.Entities) do
		if type(Src) == "table" and CHIPS[Src.Class] then Chips[K] = Src else Spawn(Job, K, Src) Pause() end
	end
	local Later = {}
	for _, Src in pairs(Dupe.Constraints or {}) do
		local Waits = false
		for _, CE in pairs(type(Src) == "table" and type(Src.Entity) == "table" and Src.Entity or {}) do
			if type(CE) == "table" and Chips[CE.Index] then Waits = true end
		end
		if Waits then Later[#Later + 1] = Src else P.MakeConstraint(Job, Src) Pause() end -- MakeConstraint: sv_paste_constraints.lua
	end

	coroutine.yield("final") -- the rest runs in one tick, so nothing sees a vehicle with only some links restored
	local F0 = SysTime()
	for K, Src in pairs(Chips) do Spawn(Job, K, Src) end
	for _, Src in ipairs(Later) do P.MakeConstraint(Job, Src) end
	local F1, PostBy = SysTime(), {}
	local Created, List = Job.Created, Job.EntityList
	for K, Ent in pairs(Created) do
		if IsValid(Ent) then
			if Ent.PostEntityPaste then
				local Q0 = SysTime()
				local Ok, Err = pcall(Ent.PostEntityPaste, Ent, nil, Ent, Created)
				if not Ok then Report(Job, "PostEntityPaste " .. tostring(Err)) end
				local Cl = Ent:GetClass()
				PostBy[Cl] = (PostBy[Cl] or 0) + (SysTime() - Q0) * 1000
			end
			P.RelinkController(Job, K, Ent, List, Created)
			local Phys = Ent:GetPhysicsObject()
			if IsValid(Phys) then Phys:EnableMotion(false) end
			local Parent = Created[List[K].BuildDupeInfo.DupeParentID]
			if IsValid(Parent) then Ent:SetParent(Parent) end
			Ent:SetNotSolid(Ent.SolidMod)
		end
	end
	local F2 = SysTime()
	local Data = { { EntityList = List, CreatedEntities = Created, ConstraintList = Job.ConstraintList,
		CreatedConstraints = Job.Constraints, HitPos = Job.Pos, Player = nil } }
	local Deferred, FinishBy = FinishPasting(Job, Data)
	Job.Split = { Chips = (F1 - F0) * 1000, Post = (F2 - F1) * 1000, Finish = (SysTime() - F2) * 1000, PostBy = PostBy, FinishBy = FinishBy }
	-- Per-part listeners after the final tick, one part per call and sliced: the vehicle is complete, frozen and not yet
	-- handed to a unit (Done runs after this), so nothing sees it between slices.
	local One = {}
	local Part = { { EntityList = List, CreatedEntities = One, ConstraintList = Job.ConstraintList,
		CreatedConstraints = Job.Constraints, HitPos = Job.Pos, Player = nil } }
	for Name, Fn in pairs(Deferred) do
		for K, Ent in pairs(Created) do
			if IsValid(Ent) then
				Pause()
				One[K] = Ent
				local Ok, Err = pcall(Fn, Part, 1)
				One[K] = nil
				if not Ok then Report(Job, "FinishPasting " .. tostring(Name) .. ": " .. tostring(Err)) end
			end
		end
	end
end

local function NewJob(Dupe, Pos, Ang, Opts)
	return { Dupe = Dupe, Pos = Pos, Ang = Ang, Opts = Opts or {}, T0 = SysTime(), Ticks = 0, MaxMs = 0, FinalMs = 0, WorstEntMs = 0,
		Created = {}, EntityList = {}, ConstraintList = {}, Constraints = {}, Owned = {} }
end

local function Valid(Job)
	local Out = {}
	for _, Ent in pairs(Job.Created) do if IsValid(Ent) then Out[#Out + 1] = Ent end end
	return Out
end

local function Discard(Job)
	for _, Ent in pairs(Job.Created) do SafeRemoveEntity(Ent) end
	for _, Ent in ipairs(Job.Owned) do SafeRemoveEntity(Ent) end
end

--- Builds Dupe at Pos/Ang in this call (tests, admin test spawns). Returns the created entities, or nil and an error.
function P.Run(Dupe, Pos, Ang)
	if type(Dupe) ~= "table" or type(Dupe.Entities) ~= "table" then return nil, "no entities" end
	local Job = NewJob(Dupe, Pos, Ang)
	DisablePropCreateEffect = true
	local Ok, Err = pcall(function() -- Deadline is infinite outside Step: Pause never yields; skip the "final" yield
		local Co = coroutine.create(Build)
		local R1, R2 = coroutine.resume(Co, Job)
		if R1 and coroutine.status(Co) ~= "dead" then R1, R2 = coroutine.resume(Co) end
		if not R1 then error(R2, 0) end
	end)
	DisablePropCreateEffect = nil
	if not Ok then Discard(Job) return nil, tostring(Err) end
	return Valid(Job), nil, Job
end

--- Builds one part of a dupe (factory and modifiers, as a paste does) and removes it in the same call: map-start
--- warm-up, so the first play-time paste does not pay a class's first-use cost (class tables, ACF init). No chips.
--- Returns whether the part was built, and why not.
function P.WarmPart(Src, Pos, Ang)
	if type(Src) ~= "table" or CHIPS[Src.Class] then return false end
	local Job = NewJob(nil, Pos, Ang)
	Job.Warm = true
	local Was = DisablePropCreateEffect
	DisablePropCreateEffect = true
	local Ok, Err = pcall(Spawn, Job, 1, Src)
	DisablePropCreateEffect = Was
	local Made = IsValid(Job.Created[1])
	Discard(Job)
	return Ok and Made, not Ok and tostring(Err) or Job.Why or (not Made and "removed while finishing") or nil
end

--- Starts building Dupe (a PB.Codec table; never modified) at Pos/Ang over the next ticks. Opts.Alive() returning false
--- aborts and removes the parts; Opts.Done(List, Err, Job) is called once at the end. One paste at a time.
function P.Start(Dupe, Pos, Ang, Opts)
	if P.Active then return false, "another paste is running" end
	if type(Dupe) ~= "table" or type(Dupe.Entities) ~= "table" then return false, "no entities" end
	local Job = NewJob(Dupe, Pos, Ang, Opts)
	Job.Co = coroutine.create(Build)
	P.Active = Job
	return true
end

local function Close(Job, Err)
	P.Active = nil
	local St = P.Stats
	Job.WallMs = (SysTime() - Job.T0) * 1000
	if Err then
		St.Fail, St.LastErr = St.Fail + 1, tostring(Err)
		Discard(Job)
	else
		St.Count = St.Count + 1
		St.MaxMs, St.FinalMaxMs = math.max(St.MaxMs, Job.MaxMs), math.max(St.FinalMaxMs, Job.FinalMs)
		St.WallMaxMs, St.TicksMax = math.max(St.WallMaxMs, Job.WallMs), math.max(St.TicksMax, Job.Ticks)
	end
	P.Last = { WallMs = Job.WallMs, MaxMs = Job.MaxMs, FinalMs = Job.FinalMs, Ticks = Job.Ticks, Err = Err and tostring(Err),
		WorstEntMs = Job.WorstEntMs, WorstEntClass = Job.WorstEntClass, Split = Job.Split } -- numbers only: the job holds a dupe copy
	if Job.Opts.Done then Job.Opts.Done(not Err and Valid(Job) or nil, Err, Job) end
end

--- Advances the active paste by one slice. Runs every tick from the scheduler.
function P.Step()
	local Job = P.Active
	if not Job then return end
	if Job.Opts.Alive and not Job.Opts.Alive() then return Close(Job, "aborted: the owner is gone") end
	local T0 = SysTime()
	Deadline = T0 + P.SliceMs / 1000
	DisablePropCreateEffect = true
	local Ok, Res = coroutine.resume(Job.Co, Job)
	DisablePropCreateEffect = nil
	Deadline = math.huge
	local Ms = (SysTime() - T0) * 1000
	Job.Ticks = Job.Ticks + 1
	Job.MaxMs = math.max(Job.MaxMs, Ms)
	if Job.InFinal then Job.FinalMs, Job.InFinal = Ms, false end -- the tick after the "final" yield is the final tick
	if Res == "final" then Job.InFinal = true end
	if not Ok then return Close(Job, Res) end
	if coroutine.status(Job.Co) == "dead" then Close(Job) end
end

PB.Sched.Every("paste_step", 0, P.Step)
