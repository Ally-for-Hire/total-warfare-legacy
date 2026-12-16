-- Credit: AdvDupe2 (https://github.com/wiremod/advdupe2), Copyright the AdvDupe2 authors, licensed under the Apache License, Version 2.0
-- (text: lua/tw/licenses.lua, or http://www.apache.org/licenses/LICENSE-2.0). This file is TW's code written following
-- AdvDupe2's paste procedure, and is treated as derived from it in part; it was changed for TW as described below.
-- TW's own vehicle paster (task P1): builds a TW.Codec-decoded dupe across several ticks, a slice of each (TW.Yield), so
-- spawning a vehicle never hitches the server, with no player and without AdvDupe2. It follows AdvDupe2's player-less
-- Paste step for step (advdupe2 sv_clipboard.lua: CreateEntityFromTable :951, Paste :1165, CreateConstraintFromTable
-- :526, ApplyEntityModifiers :736) with three deliberate differences, each needed because the vehicle now exists
-- across ticks (dev/docs/PASTE.md 3b, 3c):
--  1. Parts stay solid while building. AD2 makes every part non-solid until its tail; ACF detours SetNotSolid with a
--     next-tick legality check (ACF contraption_sv.lua:466), and a part caught non-solid is disabled for
--     ACF.IllegalDisableTime (30 s): guns unload, engines stop. That was the failed P1 yield. Parts are frozen, so solid
--     parts never push each other.
--  2. Code chips (E2, Starfall) and their constraints are made in the final tick, so no chip timer sees half a vehicle.
--  3. Generic (unregistered) classes skip AD2's non-strict table.Add (it appends values under integer keys: junk).
-- Entities, then constraints, are spread over ticks (every part is frozen); PostEntityPaste, parenting, solidity and
-- AdvDupe_FinishPasting run together in the final tick, in AD2's order. Unfreezing stays with the unit (sv_unit.lua).

TW.Paste = TW.Paste or {}
local P = TW.Paste

P.Stats = P.Stats or { Count = 0, Fail = 0, MaxMs = 0, FinalMaxMs = 0, WallMaxMs = 0, TicksMax = 0, ModErrors = 0 }

local SysTime, pairs, ipairs, pcall, IsValid = SysTime, pairs, ipairs, pcall, IsValid
local CHIPS = TW.Packs.CHIPS
local POS = { pos = true, Pos = true, position = true, Position = true }
local ANG = { ang = true, Ang = true, angle = true, Angle = true }
local MODEL = { model = true, Model = true }

-- Primitive and prop2mesh factories call ply:CheckLimit with no nil check (task 1.4). A plain table: IsValid() is false
-- for it, so Primitive skips its owner-only branch and prop2mesh just stores it.
P.OwnerStub = { CheckLimit = function() return true end }
function P.IsStubClass(class)
	return type(class) == "string" and (class:sub(1, 10) == "primitive_" or class == "sent_prop2mesh" or class == "sent_prop2mesh_legacy")
end

--- The "player" a class's duplicator factory is given. starfall_prop (a generated vehicle's armour) checks a per-player
--- vertex limit that refuses a nil player; Starfall's own SF.Superuser skips that limit and still runs every mesh check.
function P.OwnerFor(class)
	if class == "starfall_prop" and SF and SF.Superuser then return SF.Superuser end
	if P.IsStubClass(class) then return P.OwnerStub end
	return nil
end

-- Between parts the build pauses once it has had its share of this tick (TW.JOB_MS; one part can overshoot it: the
-- probe reports the worst tick).
local function Pause() TW.Yield() end

local function Report(_, message)
	P.Stats.ModErrors = P.Stats.ModErrors + 1
	if P.Stats.ModErrors <= 20 then TW.Print("[TW] paste: " .. tostring(message)) end
end
P.Report = Report

-- Creation (AD2 CreateEntityFromTable, Player == nil) ----------------------------------------------------------------

-- A pose from a dupe is hostile input: NaN, infinity or a place far outside any map faults vphysics.dll, so only a finite
-- pose within POSE_MAX of the origin reaches a physics object.
local POSE_MAX = 32768
local function Finite(n) return type(n) == "number" and n == n and n > -POSE_MAX and n < POSE_MAX end
local function SanePos(v) return (type(v) == "table" or type(v) == "userdata") and Finite(v.x) and Finite(v.y) and Finite(v.z) end
local function SaneAngle(a) return a ~= nil and Finite(a.p) and Finite(a.y) and Finite(a.r) end

local function DoGenericPhysics(ent, data)
	if type(data.PhysicsObjects) ~= "table" then return end
	for bone, args in pairs(data.PhysicsObjects) do
		local phys = ent:GetPhysicsObjectNum(bone)
		if IsValid(phys) and type(args) == "table" then
			if SanePos(args.Pos) then phys:SetPos(args.Pos) end
			if SaneAngle(args.Angle) then phys:SetAngles(args.Angle) end
			phys:EnableMotion(false)
		end
	end
end
P.DoGenericPhysics = DoGenericPhysics -- tests

-- Classes this server cannot make (P.Missing[class] = parts skipped): a bundled vehicle's part from an addon that is
-- not installed (Primitive, prop2mesh, Tank Track Tool, Wiremod). The part is skipped as AdvDupe2 skips it; the class
-- is kept for the problem list (sv_problems.lua) and the engine is not asked again, which would print one console error
-- per part. Only a class with no scripted entity behind it is recorded, and never while the server is out of edicts
-- (then every class fails to create).
P.Missing = P.Missing or {}
local MISSING_MAX, EDICT_NEAR_FULL = 32, 7900
local function Unmakeable(class)
	local n = P.Missing[class]
	if n then P.Missing[class] = n + 1 end
	P.LastWhy = "this server has no entity class " .. tostring(class)
	return nil
end
--- The classes skipped so far, sorted.
function P.MissingClasses()
	local out = {}
	for class in pairs(P.Missing) do out[#out + 1] = class end
	table.sort(out)
	return out
end

local function Generic(data)
	if not util.IsValidModel(data.Model) then return nil end
	local class = data.Class
	if P.Missing[class] then return Unmakeable(class) end
	local ent = ents.Create(class)
	if not IsValid(ent) then
		local known = scripted_ents.GetStored and scripted_ents.GetStored(class) ~= nil
		local full = ents.GetEdictCount and ents.GetEdictCount() >= EDICT_NEAR_FULL
		if known or full then return nil end
		local count = 0
		for _ in pairs(P.Missing) do count = count + 1 end
		if count < MISSING_MAX then P.Missing[class] = 0 end
		return Unmakeable(class)
	end
	duplicator.DoGeneric(ent, data)
	ent:Spawn()
	ent:Activate()
	DoGenericPhysics(ent, data)
	return ent
end

local function MakeProp(pos, ang, model, _, data) -- AD2's MakeProp: no spawn effect, frozen
	if data.ModelScale then data.ModelScale = math.Clamp(data.ModelScale, 1e-5, 1e5) end
	if not util.IsValidModel(model) then return nil end
	data.Pos, data.Angle, data.Model, data.Frozen = pos, ang, model, true
	local prop = ents.Create("prop_physics")
	if not IsValid(prop) then return nil end
	duplicator.DoGeneric(prop, data)
	prop:Spawn()
	DoGenericPhysics(prop, data)
	if data.Flex then duplicator.DoFlex(prop, data.Flex, data.FlexScale) end
	return prop
end

local function Create(saved)
	P.LastWhy = nil
	hook.Run("AdvDupe2_PreCreateEntity", saved, nil) -- ACF converts old tables here (acf/core/entities/compat.lua)
	local class = saved.Class
	if scripted_ents.GetMember(class, "DoNotDuplicate") then return nil end
	if hook.Run("AdvDupe2_CanCreateEntity", nil, class) == false then return nil end
	local ec = duplicator.FindEntityClass(class)
	local ent, sent
	if not ec then
		ent, sent = Generic(saved), true
	else
		local args = {}
		for i, key in pairs(ec.Args) do
			if POS[key] then key = "Pos" elseif ANG[key] then key = "Angle" elseif MODEL[key] then key = "Model" end
			local val = saved[key]
			if key == "VehicleTable" and type(val) == "table" and type(val.KeyValues) == "table" then
				val.KeyValues = { limitview = val.KeyValues.limitview, vehiclescript = val.KeyValues.vehiclescript }
			end
			args[i] = key == "Data" and saved or val
		end
		if class == "prop_physics" then
			ent = MakeProp(unpack(args, 1, #ec.Args))
		else
			local why
			ent, why = ec.Func(P.OwnerFor(class), unpack(args, 1, #ec.Args))
			sent, P.LastWhy = true, why -- ACF factories return nil and a reason instead of throwing
		end
	end
	if not IsValid(ent) then return nil end
	if sent then
		for bone = 0, ent:GetPhysicsObjectCount() - 1 do
			local phys = ent:GetPhysicsObjectNum(bone)
			if IsValid(phys) then phys:EnableMotion(false) end
		end
		if saved.Skin then ent:SetSkin(saved.Skin) end
		if type(saved.BodyG) == "table" then for k, b in pairs(saved.BodyG) do ent:SetBodygroup(k, b) end end
		if ent.RestoreNetworkVars then ent:RestoreNetworkVars(saved.DT) end
	end
	return ent
end

-- Clip modifiers (proper_clipping and the formats it imports) ask CanTool for the paster's player and call
-- ply:ChatPrint when refused. A TW paste has no player, so prop protection refuses and the handler throws: every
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
	Nick = function() return "TW" end, Name = function() return "TW" end, GetName = function() return "TW" end,
	GetUserGroup = function() return "" end, CheckLimit = function() return true end, AddCount = Nop, AddCleanup = Nop },
	{ __index = function() return Nop end })
local ModWorst, ModWorstMs, DupedMs = nil, 0, 0 -- this part's slowest modifier and its OnDuplicated (P.Spikes)
-- Modifiers TW applies itself when no addon registered them. MakeSphericalCollisions: ACF's suspension tool (and the
-- Make Spherical addon) store it on wheels; only the addon registers it, so without it pasted wheels stayed flat plates
-- and the vehicle scraped along. Same physics as the tool: a sphere of the stored radius (1..200), stored mass.
local FALLBACK_MODS = {
	MakeSphericalCollisions = function(_, ent, data)
		if type(data) ~= "table" or data.enabled == false then return end
		local phys = ent:GetPhysicsObject()
		if not (phys and phys:IsValid()) then return end
		local radius, mass, move = math.Clamp(tonumber(data.radius) or 0, 1, 200), tonumber(data.mass) or phys:GetMass(), phys:IsMoveable()
		ent:PhysicsInitSphere(radius, phys:GetMaterial())
		ent:SetCollisionBounds(Vector(-radius, -radius, -radius), Vector(radius, radius, radius))
		phys = ent:GetPhysicsObject()
		if phys and phys:IsValid() then phys:SetMass(mass) phys:EnableMotion(move) phys:Wake() end
		ent.noradius, ent.obbcenter = data.noradius, data.obbcenter
	end,
}
local function ApplyMod(job, ent, kind, data)
	local fn = duplicator.EntityModifiers[kind] or FALLBACK_MODS[kind]
	if not fn then return end
	-- Some bundled parts store a mass modifier without a mass; handlers then call SetMass(nil) and throw.
	if kind == "mass" and not (type(data) == "table" and tonumber(data.Mass)) then return end
	-- ACF-3 replaces the mass asked for on its own parts with ent.ACF.Mass (contraption_sv.lua PhysObj:SetMass) and
	-- passes nil on while ACF has not worked that mass out yet; CFW's SetMass detour then throws. The throwing call
	-- set no mass, so skipping it changes nothing but the error. Same condition as ACF's: without an ACF table the
	-- normal SetMass runs and the modifier must too.
	if kind == "mass" and ent.IsACFEntity and not ent.ACF_UserWeighable and ent.ACF and not ent.ACF.Mass then return end
	local ok, err
	local m0 = SysTime()
	if CLIP_MODS[kind] then
		-- CanTool always passes for the stand-in owner, for this call only (TW.Patches.With restores hook.Run).
		local orig = hook.Run
		ok, err = pcall(TW.Patches.With, hook, "Run", function(name, ...)
			if name == "CanTool" then return true end
			return orig(name, ...)
		end, fn, ClipOwner, ent, data)
	else
		-- Every other modifier also gets the stand-in rather than nil: handlers that index the player (ply:ChatPrint,
		-- ply:CheckLimit) no longer throw on a player-less paste, and IsValid(ply) is still false for them.
		ok, err = pcall(fn, ClipOwner, ent, data)
	end
	local ms = (SysTime() - m0) * 1000
	if ms > ModWorstMs then ModWorst, ModWorstMs = kind, ms end
	if not ok then Report(job, "entity modifier " .. tostring(kind) .. ": " .. tostring(err)) end
end
P.ApplyMod = ApplyMod -- tests

local function Finish(job, ent, saved) -- AD2 Paste, per created entity (the non-solid step is left out: see the header)
	ent.BoneMods = table.Copy(saved.BoneMods)
	ent.EntityMods = table.Copy(saved.EntityMods)
	ent.PhysicsObjects = table.Copy(saved.PhysicsObjects)
	if saved.CollisionGroup then ent:SetCollisionGroup(saved.CollisionGroup) end
	ModWorst, ModWorstMs = nil, 0
	local d0 = SysTime()
	if ent.OnDuplicated then ent:OnDuplicated(saved) end
	DupedMs = (SysTime() - d0) * 1000
	local mods = ent.EntityMods
	if type(mods) == "table" then
		if type(mods.trail) == "table" then
			mods.trail.EndSize = math.Clamp(tonumber(mods.trail.EndSize) or 0, 0, 1024)
			mods.trail.StartSize = math.Clamp(tonumber(mods.trail.StartSize) or 0, 0, 1024)
		end
		for kind, data in SortedPairs(mods) do ApplyMod(job, ent, kind, data) end
		if mods.mass then ApplyMod(job, ent, "mass", mods.mass) end         -- AD2 applies these two again, last
		if mods.buoyancy then ApplyMod(job, ent, "buoyancy", mods.buoyancy) end
	end
	if type(ent.BoneMods) == "table" and type(ent.PhysicsObjects) == "table" then
		for kind, fn in pairs(duplicator.BoneModifiers) do
			for bone in pairs(ent.PhysicsObjects) do
				local bm = ent.BoneMods[bone]
				if type(bm) == "table" and bm[kind] then
					local ok, err = pcall(fn, nil, ent, bone, ent:GetPhysicsObjectNum(bone), bm[kind])
					if not ok then Report(job, "bone modifier " .. tostring(kind) .. ": " .. tostring(err)) end
				end
			end
		end
	end
	ent.SolidMod = not ent:IsSolid()
end

--- World placement of every bone (AD2 Paste, the OrigPos == nil branch). False when the table has no usable bone 0.
local function Place(saved, pos, ang)
	local po = saved.PhysicsObjects
	local root = type(po) == "table" and po[0]
	if type(root) ~= "table" or not isvector(root.Pos) or not isangle(root.Angle) then return false end
	if type(saved.BuildDupeInfo) ~= "table" then saved.BuildDupeInfo = {} end
	local info = saved.BuildDupeInfo
	info.PhysicsObjects = table.Copy(po)
	local base = root.Pos
	info.PhysicsObjects[0].Pos = Vector(0, 0, 0)
	for i, bone in pairs(info.PhysicsObjects) do
		if type(bone) ~= "table" or not isvector(bone.Pos) or not isangle(bone.Angle) then return false end
		po[i].Pos, po[i].Angle = LocalToWorld(bone.Pos + base, bone.Angle, pos, ang)
		po[i].Frozen = true
	end
	saved.Pos, saved.Angle = po[0].Pos, po[0].Angle
	info.PosReset, info.AngleReset = saved.Pos, saved.Angle
	return true
end

-- Play-time parts over SPIKE_MS (class, model, factory vs modifier ms, heap delta: negative = a GC step ran inside it).
local SPIKE_MS = 20
P.Spikes = P.Spikes or {}

local CaptureJob -- the job whose factory is running: everything created meanwhile is its to remove on failure
local function Capture(e) local owned = CaptureJob and CaptureJob.Owned if owned then owned[#owned + 1] = e end end
-- Installed once: it records only while a factory runs (CaptureJob set). Adding and removing it around every part cost
-- 2.2 KB of garbage per part live (hook libraries such as DLib rebuild their tables on each change).
hook.Add("OnEntityCreated", "TW_PasteCapture", Capture)

-- Garbage per paste stage, KB summed over every part (only growth; a GC step inside a stage reads as 0): which of the
-- copy, placement, capture hook and the class factory makes a paste's garbage. Printed by tw_debug_perf.
P.Gc = { Copy = 0, Place = 0, Hook = 0, Create = 0, Finish = 0, Parts = 0 }
local function GcAdd(key, k0)
	local delta = collectgarbage("count") - k0
	if delta > 0 then P.Gc[key] = P.Gc[key] + delta end
	return collectgarbage("count")
end
-- Developer tools may time the factory call (P.DevCreate, lua/tw/dev/sv_paste_prof.lua: not shipped). The release
-- calls it directly: no engine or ACF function is swapped and no debug hook is set.
local function ProfCreate(saved)
	local dev = P.DevCreate
	if dev then return dev(Create, saved) end
	return pcall(Create, saved)
end

local function Spawn(job, k, src)
	local startT, heapStart = SysTime(), collectgarbage("count")
	local part = table.Copy(src) -- the cached dupe is never modified
	local gcMark = GcAdd("Copy", heapStart)
	P.Gc.Parts = P.Gc.Parts + 1
	job.EntityList[k] = part
	if type(part.Class) ~= "string" or not Place(part, job.Pos, job.Ang) then job.Why = "no placement" return end
	gcMark = GcAdd("Place", gcMark)
	local mark = #job.Owned
	CaptureJob = job
	-- Restore whatever AdvDupe2 had: a player's queued AD2 paste spans many ticks with this flag held, and TW pasting a
	-- part in between used to force it false in the middle of the player's paste (their tank came out unlinked).
	local prevSpawning = AdvDupe2 and AdvDupe2.SpawningEntity
	if AdvDupe2 then AdvDupe2.SpawningEntity = true end
	local ok, ent = ProfCreate(part)
	if AdvDupe2 then AdvDupe2.SpawningEntity = prevSpawning end
	gcMark = GcAdd("Create", gcMark)
	CaptureJob = nil
	if not ok then -- AD2 removes what a failed factory left behind
		Report(job, part.Class .. ": " .. tostring(ent))
		for i = #job.Owned, mark + 1, -1 do SafeRemoveEntity(job.Owned[i]) job.Owned[i] = nil end
		return
	end
	if not ent then job.Why = "factory: " .. tostring(P.LastWhy) return end
	job.Created[k] = ent
	local createT = SysTime()
	local fOk, err = pcall(Finish, job, ent, part)
	if not fOk then Report(job, part.Class .. " modifiers: " .. tostring(err)) end
	GcAdd("Finish", gcMark)
	local ms = (SysTime() - startT) * 1000 -- the slowest single part, to find what overshoots a slice
	if ms > job.WorstEntMs then job.WorstEntMs, job.WorstEntClass = ms, part.Class end
	if ms > SPIKE_MS and not job.Warm then
		local prof = P.SpikeProf and P.SpikeProf() or {} -- factory timings only with the dev profiler
		prof.Mod, prof.ModMs, prof.Duped = ModWorst, ModWorstMs, DupedMs
		local sp = P.Spikes
		if #sp >= 16 then table.remove(sp, 1) end
		sp[#sp + 1] = { At = CurTime(), Class = part.Class, Model = tostring(part.Model), Ms = ms, CreateMs = (createT - startT) * 1000,
			GcKb = math.floor(collectgarbage("count") - heapStart),
			Prof = prof }
	end
end

-- AdvDupe_FinishPasting listeners that only act on each pasted part by itself (no cross-part or chip state), so TW may
-- call them once per part over several ticks. proper_clipping rebuilds clipped physics there: most of the final tick.
P.PerPartFinish = { proper_clipping = true }

--- AD2's hook.Call("AdvDupe_FinishPasting", nil, Data, 1), one listener at a time (timed; a throwing one does not stop
--- the rest). Returns the per-part listeners left for later and the cost of each listener run now.
local function FinishPasting(job, data)
	local tab, deferred, by = hook.GetTable and hook.GetTable().AdvDupe_FinishPasting, {}, {}
	if type(tab) ~= "table" then -- unknown hook library: AD2's exact call
		local ok, err = pcall(hook.Call, "AdvDupe_FinishPasting", nil, data, 1)
		if not ok then Report(job, "FinishPasting " .. tostring(err)) end
		return deferred, by
	end
	local copy = {}
	for name, fn in pairs(tab) do copy[name] = fn end -- a listener may add or remove hooks
	for name, fn in pairs(copy) do
		if type(fn) ~= "function" then -- not a listener
		elseif type(name) ~= "string" then -- object-keyed hook: GMod passes the object first and drops it once invalid
			if IsValid(name) then
				local ok, err = pcall(fn, name, data, 1)
				if not ok then Report(job, "FinishPasting " .. tostring(name) .. ": " .. tostring(err)) end
			end
		else
			if P.PerPartFinish[name] then
				deferred[name] = fn
			else
				local t0 = SysTime()
				local ok, err = pcall(fn, data, 1)
				if not ok then Report(job, "FinishPasting " .. tostring(name) .. ": " .. tostring(err)) end
				by[tostring(name)] = (SysTime() - t0) * 1000
			end
		end
	end
	local gm = gmod and gmod.GetGamemode and gmod.GetGamemode()
	if gm and type(gm.AdvDupe_FinishPasting) == "function" then pcall(gm.AdvDupe_FinishPasting, gm, data, 1) end
	return deferred, by
end

--- ACF's controller PostEntityPaste restores every link in one loop, so one throwing or refused link (a turret, a gun)
--- silently drops the ones after it, and an AIO with no baseplate cannot drive (the didikrup LT2 dupe despawned at 4 s).
--- After PostEntityPaste, a controller still missing its baseplate links it again from the saved dupe data, and says why
--- if ACF refuses. Returns true when a relink was needed.
--- Links each remote turret controller (a gunner's screen) to its gunner once both are parented: ACF links it in
--- PostEntityPaste, before the paste parents anything, and the link needs the two to share a parent.
function P.RelinkScreens(items, created)
	for k, ent in pairs(created) do
		local crewId = IsValid(ent) and ent:GetClass() == "acf_turret_controller" and items[k].ACF_UserData and items[k].ACF_UserData.Crew
		local crew = crewId and created[crewId]
		if IsValid(crew) and ent.Link and not IsValid(ent.ACF_GetUserVar and ent:ACF_GetUserVar("Crew")) then pcall(ent.Link, ent, crew) end
	end
end

function P.RelinkController(job, k, ent, items, created)
	if ent:GetClass() ~= "acf_controller" or IsValid(TW.ACFLink(ent, "Baseplate")) then return false end
	local mods = type(items[k]) == "table" and type(items[k].EntityMods) == "table" and items[k].EntityMods
	local userData = type(items[k]) == "table" and type(items[k].ACF_UserData) == "table" and items[k].ACF_UserData
	-- master: EntityMods.Baseplate = { index }; dev: ACF_UserData.Baseplate = index
	local ref = (mods and type(mods.Baseplate) == "table" and mods.Baseplate[1]) or (userData and tonumber(userData.Baseplate))
	local target = ref and created[ref]
	if not IsValid(target) or not ent.Link then
		Report(job, "controller has no baseplate in the dupe (entity mod Baseplate " .. tostring(ref) .. ")")
		return false
	end
	local ok, linked, why = pcall(ent.Link, ent, target)
	if not ok then Report(job, "controller baseplate relink: " .. tostring(linked)) end
	if ok and not linked then Report(job, "controller baseplate relink refused: " .. tostring(why)) end
	P.Stats.Relinked = (P.Stats.Relinked or 0) + 1
	return true
end

-- The build, in AD2's order --------------------------------------------------------------------------------------------

local function Build(job)
	local dupe, chips = job.Dupe, {}
	for k, src in pairs(dupe.Entities) do
		if type(src) == "table" and CHIPS[src.Class] then chips[k] = src else Spawn(job, k, src) Pause() end
	end
	local later = {}
	for _, src in pairs(dupe.Constraints or {}) do
		local waits = false
		for _, linkEnd in pairs(type(src) == "table" and type(src.Entity) == "table" and src.Entity or {}) do
			if type(linkEnd) == "table" and chips[linkEnd.Index] then waits = true end
		end
		if waits then later[#later + 1] = src else P.MakeConstraint(job, src) Pause() end -- MakeConstraint: sv_paste_constraints.lua
	end

	coroutine.yield("final") -- the rest runs in one tick, so nothing sees a vehicle with only some links restored
	local finalStart = SysTime()
	for k, src in pairs(chips) do Spawn(job, k, src) end
	for _, src in ipairs(later) do P.MakeConstraint(job, src) end
	local chipsEnd, postBy = SysTime(), {}
	local created, items = job.Created, job.EntityList
	for k, ent in pairs(created) do
		if IsValid(ent) then
			if ent.PostEntityPaste then
				local postStart = SysTime()
				local ok, err = pcall(ent.PostEntityPaste, ent, nil, ent, created)
				if not ok then Report(job, "PostEntityPaste " .. tostring(err)) end
				local class = ent:GetClass()
				postBy[class] = (postBy[class] or 0) + (SysTime() - postStart) * 1000
			end
			P.RelinkController(job, k, ent, items, created)
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then phys:EnableMotion(false) end
			local parent = created[items[k].BuildDupeInfo.DupeParentID]
			if IsValid(parent) then ent:SetParent(parent) end
			ent.TW_Part = items[k].TW_Part -- a generated body's part name (sv_slabs.lua): which drawn body a trace or check hit
			ent:SetNotSolid(ent.SolidMod)
		end
	end
	P.RelinkScreens(items, created)
	local postEnd = SysTime()
	local data = { { EntityList = items, CreatedEntities = created, ConstraintList = job.ConstraintList,
		CreatedConstraints = job.Constraints, HitPos = job.Pos, Player = nil } }
	local deferred, finishBy = FinishPasting(job, data)
	job.Split = { Chips = (chipsEnd - finalStart) * 1000, Post = (postEnd - chipsEnd) * 1000, Finish = (SysTime() - postEnd) * 1000, PostBy = postBy, FinishBy = finishBy }
	-- Per-part listeners after the final tick, one part per call and sliced: the vehicle is complete, frozen and not yet
	-- handed to a unit (Done runs after this), so nothing sees it between slices.
	local one = {}
	local part = { { EntityList = items, CreatedEntities = one, ConstraintList = job.ConstraintList,
		CreatedConstraints = job.Constraints, HitPos = job.Pos, Player = nil } }
	for name, fn in pairs(deferred) do
		for k, ent in pairs(created) do
			if IsValid(ent) then
				Pause()
				one[k] = ent
				local ok, err = pcall(fn, part, 1)
				one[k] = nil
				if not ok then Report(job, "FinishPasting " .. tostring(name) .. ": " .. tostring(err)) end
			end
		end
	end
end

local function NewJob(dupe, pos, ang, opts)
	return { Dupe = dupe, Pos = pos, Ang = ang, Opts = opts or {}, T0 = SysTime(), Ticks = 0, MaxMs = 0, FinalMs = 0, WorstEntMs = 0,
		Created = {}, EntityList = {}, ConstraintList = {}, Constraints = {}, Owned = {} }
end

local function Valid(job)
	local out = {}
	for _, ent in pairs(job.Created) do if IsValid(ent) then out[#out + 1] = ent end end
	return out
end

local function Discard(job)
	for _, ent in pairs(job.Created) do SafeRemoveEntity(ent) end
	for _, ent in ipairs(job.Owned) do SafeRemoveEntity(ent) end
end

--- Builds Dupe at Pos/Ang in this call (tests, admin test spawns). Returns the created entities, or nil and an error.
function P.Run(dupe, pos, ang)
	if type(dupe) ~= "table" or type(dupe.Entities) ~= "table" then return nil, "no entities" end
	local job = NewJob(dupe, pos, ang)
	-- No spawn effect for TW parts while it builds (the previous value comes back afterwards).
	local ok, err = pcall(TW.Patches.With, _G, "DisablePropCreateEffect", true, function()
		-- Build pauses between slices and before its final step; here it is resumed until it ends.
		local co = coroutine.create(Build)
		local resumed, result = coroutine.resume(co, job)
		while resumed and coroutine.status(co) ~= "dead" do resumed, result = coroutine.resume(co) end
		if not resumed then error(result, 0) end
	end)
	if not ok then Discard(job) return nil, tostring(err) end
	return Valid(job), nil, job
end

--- Builds one part of a dupe (factory and modifiers, as a paste does) and removes it in the same call: map-start
--- warm-up, so the first play-time paste does not pay a class's first-use cost (class tables, ACF init). No chips.
--- Returns whether the part was built, and why not.
function P.WarmPart(src, pos, ang)
	if type(src) ~= "table" or CHIPS[src.Class] then return false end
	local job = NewJob(nil, pos, ang)
	job.Warm = true
	local ok, err = pcall(TW.Patches.With, _G, "DisablePropCreateEffect", true, Spawn, job, 1, src)
	local made = IsValid(job.Created[1])
	Discard(job)
	return ok and made, not ok and tostring(err) or job.Why or (not made and "removed while finishing") or nil
end

--- Starts building Dupe (a TW.Codec table; never modified) at Pos/Ang over the next ticks. Opts.Alive() returning false
--- aborts and removes the parts; Opts.Done(List, Err, Job) is called once at the end. One paste at a time.
function P.Start(dupe, pos, ang, opts)
	if P.Active then return false, "another paste is running" end
	if type(dupe) ~= "table" or type(dupe.Entities) ~= "table" then return false, "no entities" end
	local job = NewJob(dupe, pos, ang, opts)
	job.Co = coroutine.create(Build)
	P.Active = job
	return true
end

local function Close(job, err)
	P.Active = nil
	local stats = P.Stats
	job.WallMs = (SysTime() - job.T0) * 1000
	if err then
		stats.Fail, stats.LastErr = stats.Fail + 1, tostring(err)
		Discard(job)
	else
		stats.Count = stats.Count + 1
		stats.MaxMs, stats.FinalMaxMs = math.max(stats.MaxMs, job.MaxMs), math.max(stats.FinalMaxMs, job.FinalMs)
		stats.WallMaxMs, stats.TicksMax = math.max(stats.WallMaxMs, job.WallMs), math.max(stats.TicksMax, job.Ticks)
	end
	P.Last = { WallMs = job.WallMs, MaxMs = job.MaxMs, FinalMs = job.FinalMs, Ticks = job.Ticks, Err = err and tostring(err),
		WorstEntMs = job.WorstEntMs, WorstEntClass = job.WorstEntClass, Split = job.Split } -- numbers only: the job holds a dupe copy
	if job.Opts.Done then job.Opts.Done(not err and Valid(job) or nil, err, job) end
end

--- Advances the active paste by one slice. Runs every tick (Tick hook TW_PasteStep).
function P.Step()
	local job = P.Active
	if not job then return end
	if job.Opts.Alive and not job.Opts.Alive() then return Close(job, "aborted: the owner is gone") end
	local t0 = SysTime()
	local ok, res = TW.Patches.With(_G, "DisablePropCreateEffect", true, TW.Resume, job.Co, job)
	local ms = (SysTime() - t0) * 1000
	job.Ticks = job.Ticks + 1
	job.MaxMs = math.max(job.MaxMs, ms)
	if job.InFinal then job.FinalMs, job.InFinal = ms, false end -- the tick after the "final" yield is the final tick
	if res == "final" then job.InFinal = true end
	if not ok then return Close(job, res) end
	if coroutine.status(job.Co) == "dead" then Close(job) end
end

local function Tick()
	if TW.CV.Enabled:GetBool() then P.Step() end
end
hook.Add("Tick", "TW_PasteStep", TW.Paced and TW.Paced(Tick) or Tick) -- a slow part is repaid by idle ticks (sv_tick.lua)
