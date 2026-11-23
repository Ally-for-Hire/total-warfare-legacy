-- PB's own vehicle paster (task P1): builds a PB.Codec-decoded dupe across several ticks inside a per-tick slice, so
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

PB.Paste = PB.Paste or {}
local P = PB.Paste

-- Entity and constraint work per paste step (one part can overshoot it; the probe reports the worst tick), and a step
-- every P.StepEvery ticks: a vehicle builds over several seconds at a small share of each tick instead of in a burst.
P.SliceMs = 2.5
P.StepEvery = 2
-- A tick that overran the slice (one part can cost 20-110 ms: an ACF crew seat or gearbox) is paid back: the paste rests
-- that many slices' worth of ticks (at most REST_MAX), so heavy parts never stack and a vehicle builds over seconds.
local REST_MAX = 66
P.Rest = 0

--- Rest ticks owed after a paste tick of Ms.
function P.RestTicks(ms)
	if ms <= P.SliceMs then return 0 end
	return math.min(REST_MAX, math.floor((ms - P.SliceMs) / P.SliceMs))
end
P.Stats = P.Stats or { Count = 0, Fail = 0, MaxMs = 0, FinalMaxMs = 0, WallMaxMs = 0, TicksMax = 0, ModErrors = 0 }

local SysTime, pairs, ipairs, pcall, IsValid = SysTime, pairs, ipairs, pcall, IsValid
local CHIPS = { gmod_wire_expression2 = true, starfall_processor = true }
local POS = { pos = true, Pos = true, position = true, Position = true }
local ANG = { ang = true, Ang = true, angle = true, Angle = true }
local MODEL = { model = true, Model = true }

-- Primitive and prop2mesh factories call ply:CheckLimit with no nil check (task 1.4). A plain table: IsValid() is false
-- for it, so Primitive skips its owner-only branch and prop2mesh just stores it.
P.OwnerStub = { CheckLimit = function() return true end }
function P.IsStubClass(class)
	return type(class) == "string" and (class:sub(1, 10) == "primitive_" or class == "sent_prop2mesh" or class == "sent_prop2mesh_legacy")
end

local Deadline = math.huge
local function Pause()
	if SysTime() > Deadline then coroutine.yield() end
end

local function Report(_, message)
	P.Stats.ModErrors = P.Stats.ModErrors + 1
	if P.Stats.ModErrors <= 20 then print("[PB] paste: " .. tostring(message)) end
end
P.Report = Report

-- Creation (AD2 CreateEntityFromTable, Player == nil) ----------------------------------------------------------------

local function DoGenericPhysics(ent, data)
	if type(data.PhysicsObjects) ~= "table" then return end
	for bone, args in pairs(data.PhysicsObjects) do
		local phys = ent:GetPhysicsObjectNum(bone)
		if IsValid(phys) then phys:SetPos(args.Pos) phys:SetAngles(args.Angle) phys:EnableMotion(false) end
	end
end

local function Generic(data)
	if not util.IsValidModel(data.Model) then return nil end
	local ent = ents.Create(data.Class)
	if not IsValid(ent) then return nil end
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

local function Create(v)
	P.LastWhy = nil
	hook.Run("AdvDupe2_PreCreateEntity", v, nil) -- ACF converts old tables here (acf/core/entities/compat.lua)
	local class = v.Class
	if scripted_ents.GetMember(class, "DoNotDuplicate") then return nil end
	if hook.Run("AdvDupe2_CanCreateEntity", nil, class) == false then return nil end
	local ec = duplicator.FindEntityClass(class)
	local ent, sent
	if not ec then
		ent, sent = Generic(v), true
	else
		local args = {}
		for i, key in pairs(ec.Args) do
			if POS[key] then key = "Pos" elseif ANG[key] then key = "Angle" elseif MODEL[key] then key = "Model" end
			local val = v[key]
			if key == "VehicleTable" and type(val) == "table" and type(val.KeyValues) == "table" then
				val.KeyValues = { limitview = val.KeyValues.limitview, vehiclescript = val.KeyValues.vehiclescript }
			end
			args[i] = key == "Data" and v or val
		end
		if class == "prop_physics" then
			ent = MakeProp(unpack(args, 1, #ec.Args))
		else
			local why
			ent, why = ec.Func(P.IsStubClass(class) and P.OwnerStub or nil, unpack(args, 1, #ec.Args))
			sent, P.LastWhy = true, why -- ACF factories return nil and a reason instead of throwing
		end
	end
	if not IsValid(ent) then return nil end
	if sent then
		for bone = 0, ent:GetPhysicsObjectCount() - 1 do
			local phys = ent:GetPhysicsObjectNum(bone)
			if IsValid(phys) then phys:EnableMotion(false) end
		end
		if v.Skin then ent:SetSkin(v.Skin) end
		if type(v.BodyG) == "table" then for k, b in pairs(v.BodyG) do ent:SetBodygroup(k, b) end end
		if ent.RestoreNetworkVars then ent:RestoreNetworkVars(v.DT) end
	end
	return ent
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
local ModWorst, ModWorstMs, DupedMs = nil, 0, 0 -- this part's slowest modifier and its OnDuplicated (P.Spikes)
-- Modifiers PB applies itself when no addon registered them. MakeSphericalCollisions: ACF's suspension tool (and the
-- Make Spherical addon) store it on wheels; only the addon registers it, so without it pasted wheels stayed flat plates
-- and the vehicle scraped along. Same physics as the tool: a sphere of the stored radius (1..200), stored mass.
local FALLBACK_MODS = {
	MakeSphericalCollisions = function(_, ent, data)
		if type(data) ~= "table" or data.enabled == false then return end
		local phys = ent:GetPhysicsObject()
		if not (phys and phys:IsValid()) then return end
		local r, mass, move = math.Clamp(tonumber(data.radius) or 0, 1, 200), tonumber(data.mass) or phys:GetMass(), phys:IsMoveable()
		ent:PhysicsInitSphere(r, phys:GetMaterial())
		ent:SetCollisionBounds(Vector(-r, -r, -r), Vector(r, r, r))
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
		-- CanTool always passes for the stand-in owner, for this call only (PB.Patches.With restores hook.Run).
		local orig = hook.Run
		ok, err = pcall(PB.Patches.With, hook, "Run", function(name, ...)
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

local function Finish(job, ent, v) -- AD2 Paste, per created entity (the non-solid step is left out: see the header)
	ent.BoneMods = table.Copy(v.BoneMods)
	ent.EntityMods = table.Copy(v.EntityMods)
	ent.PhysicsObjects = table.Copy(v.PhysicsObjects)
	if v.CollisionGroup then ent:SetCollisionGroup(v.CollisionGroup) end
	ModWorst, ModWorstMs = nil, 0
	local d0 = SysTime()
	if ent.OnDuplicated then ent:OnDuplicated(v) end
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
local function Place(v, pos, ang)
	local po = v.PhysicsObjects
	local p0 = type(po) == "table" and po[0]
	if type(p0) ~= "table" or not isvector(p0.Pos) or not isangle(p0.Angle) then return false end
	if type(v.BuildDupeInfo) ~= "table" then v.BuildDupeInfo = {} end
	local info = v.BuildDupeInfo
	info.PhysicsObjects = table.Copy(po)
	local base = p0.Pos
	info.PhysicsObjects[0].Pos = Vector(0, 0, 0)
	for i, b in pairs(info.PhysicsObjects) do
		if type(b) ~= "table" or not isvector(b.Pos) or not isangle(b.Angle) then return false end
		po[i].Pos, po[i].Angle = LocalToWorld(b.Pos + base, b.Angle, pos, ang)
		po[i].Frozen = true
	end
	v.Pos, v.Angle = po[0].Pos, po[0].Angle
	info.PosReset, info.AngleReset = v.Pos, v.Angle
	return true
end

-- Play-time parts over SPIKE_MS (class, model, factory vs modifier ms, heap delta: negative = a GC step ran inside it).
local SPIKE_MS = 20
P.Spikes = P.Spikes or {}

local CaptureJob -- the job whose factory is running: everything created meanwhile is its to remove on failure
local function Capture(e) local owned = CaptureJob and CaptureJob.Owned if owned then owned[#owned + 1] = e end end
-- Installed once: it records only while a factory runs (CaptureJob set). Adding and removing it around every part cost
-- 2.2 KB of garbage per part live (hook libraries such as DLib rebuild their tables on each change).
hook.Add("OnEntityCreated", "PB_PasteCapture", Capture)

-- Garbage per paste stage, KB summed over every part (only growth; a GC step inside a stage reads as 0): which of the
-- copy, placement, capture hook and the class factory makes a paste's garbage. Printed by pb_debug_perf.
P.Gc = { Copy = 0, Place = 0, Hook = 0, Create = 0, Finish = 0, Parts = 0 }
local function GcAdd(key, k0)
	local d = collectgarbage("count") - k0
	if d > 0 then P.Gc[key] = P.Gc[key] + d end
	return collectgarbage("count")
end
-- Where a slow part's time goes (P.Spikes[i].Prof, ms): the engine and ACF calls a factory makes, timed only while PB's
-- own factory call runs (the originals are back before it returns, also on error). Wrappers are made once per name and
-- the target list once per ACF table, so a part costs a few table writes. ACF.Activate runs ACF.ComputeVolumetricMesh
-- in the same call (a per-triangle pass over the part's physics mesh): Volumetric is counted inside Activate too.
local ProfOrig, ProfMs, ProfWrap = {}, {}, {}
local function Wrap(name)
	local w = ProfWrap[name]
	if not w then
		w = function(...)
			local t0 = SysTime()
			local a, b, c = ProfOrig[name](...)
			ProfMs[name] = ProfMs[name] + (SysTime() - t0) * 1000
			return a, b, c
		end
		ProfWrap[name] = w
	end
	return w
end

--- Runs fn(...) with each target { table, key, name } timed into ms[name] (0 when it was not called or is missing),
--- every original restored afterwards, also when fn throws. Returns ms, pcall's ok and fn's first two results.
function P.Profiled(targets, fn, ...)
	for i = 1, #targets do
		local t = targets[i]
		local tbl, key, name = t[1], t[2], t[3]
		local f = tbl and tbl[key]
		ProfMs[name] = 0
		if type(f) == "function" then ProfOrig[name], tbl[key] = f, Wrap(name) else ProfOrig[name] = nil end
	end
	local ok, a, b = pcall(fn, ...)
	for i = #targets, 1, -1 do
		local t = targets[i]
		local f = ProfOrig[t[3]]
		if f then t[1][t[2]], ProfOrig[t[3]] = f, nil end
	end
	return ProfMs, ok, a, b
end

-- Test-only line sampler (P.SampleEvery = instructions between samples; nil, the default, keeps it off): while one
-- factory call runs, a count hook charges the time since its last sample to the Lua line that was running then, so
-- time inside an engine call lands on the line that called it. The JIT is off for the call (compiled code fires no
-- count hooks) and any hook set before (Starfall's CPU quota) is put back.
local SampMs, SampSrc, SampLine, SampT = {}, nil, 0, 0
local getinfo, gethook, sethook = debug.getinfo, debug.gethook, debug.sethook
local function SampCharge(now)
	if not SampSrc then return end
	local bySrc = SampMs[SampSrc]
	if not bySrc then bySrc = {} SampMs[SampSrc] = bySrc end
	bySrc[SampLine] = (bySrc[SampLine] or 0) + (now - SampT) * 1000
end
local function SampHook()
	local now = SysTime()
	SampCharge(now)
	local i = getinfo(2, "Sl")
	SampSrc, SampLine, SampT = i and i.short_src, i and i.currentline or 0, SysTime()
end

--- Runs fn(...) sampled every `every` instructions. Returns the per-source, per-line ms table, pcall's ok and fn's first
--- two results.
function P.Sampled(every, fn, ...)
	for k in pairs(SampMs) do SampMs[k] = nil end
	SampSrc = nil
	local pf, pm, pc = gethook()
	local jitOn = jit and jit.status and jit.status()
	if jitOn then jit.off() jit.flush() end
	sethook(SampHook, "", every)
	SampT = SysTime()
	local ok, a, b = pcall(fn, ...)
	sethook()
	SampCharge(SysTime())
	if jitOn then jit.on() end
	if pf then sethook(pf, pm, pc) end
	return SampMs, ok, a, b
end

--- The n slowest lines of a P.Sampled table: { Line = "src:line", Ms }.
function P.TopLines(ms, n)
	local out = {}
	for src, lines in pairs(ms) do
		for line, t in pairs(lines) do out[#out + 1] = { Line = src .. ":" .. line, Ms = math.floor(t * 100) / 100 } end
	end
	table.sort(out, function(x, y) return x.Ms > y.Ms end)
	for i = #out, n + 1, -1 do out[i] = nil end
	return out
end
local function SampledCreate(v)
	local _, ok, a, b = P.Sampled(P.SampleEvery, Create, v)
	if not ok then error(a, 0) end
	return a, b
end

local ProfTargets, ProfAcf, ProfMeta, ProfModelData
local function ProfCreate(v)
	local meta, acf = FindMetaTable and FindMetaTable("Entity"), ACF
	local md = acf and acf.ModelData
	if not ProfTargets or acf ~= ProfAcf or meta ~= ProfMeta or md ~= ProfModelData then
		ProfTargets, ProfAcf, ProfMeta, ProfModelData = {}, acf, meta, md
		for _, k in ipairs({ { "PhysicsInit", "PhysicsInit" }, { "SetModel", "SetModel" }, { "Spawn", "Spawn" },
			{ "PhysicsInitMultiConvex", "MultiConvex" }, { "PhysicsInitConvex", "Convex" } }) do
			ProfTargets[#ProfTargets + 1] = { meta, k[1], k[2] }
		end
		ProfTargets[#ProfTargets + 1] = { acf, "Activate", "Activate" }
		ProfTargets[#ProfTargets + 1] = { acf, "ComputeVolumetricMesh", "Volumetric" }
		-- Inside Volumetric: the engine's physics mesh copy (Mesh) and the per-convex material, mass and health (Materials).
		ProfTargets[#ProfTargets + 1] = { md, "SanitizeMesh", "Mesh" }
		ProfTargets[#ProfTargets + 1] = { acf, "SetConvexMaterials", "Materials" }
	end
	local _, ok, ent = P.Profiled(ProfTargets, P.SampleEvery and SampledCreate or Create, v)
	return ok, ent
end
P.ProfMs = ProfMs

local function Spawn(job, k, src)
	local s0, g0 = SysTime(), collectgarbage("count")
	local v = table.Copy(src) -- the cached dupe is never modified
	local gk = GcAdd("Copy", g0)
	P.Gc.Parts = P.Gc.Parts + 1
	job.EntityList[k] = v
	if type(v.Class) ~= "string" or not Place(v, job.Pos, job.Ang) then job.Why = "no placement" return end
	gk = GcAdd("Place", gk)
	local mark = #job.Owned
	CaptureJob = job
	-- Restore whatever AdvDupe2 had: a player's queued AD2 paste spans many ticks with this flag held, and PB pasting a
	-- part in between used to force it false in the middle of the player's paste (their tank came out unlinked).
	local prevSpawning = AdvDupe2 and AdvDupe2.SpawningEntity
	if AdvDupe2 then AdvDupe2.SpawningEntity = true end
	local ok, ent = ProfCreate(v)
	if AdvDupe2 then AdvDupe2.SpawningEntity = prevSpawning end
	gk = GcAdd("Create", gk)
	CaptureJob = nil
	if not ok then -- AD2 removes what a failed factory left behind
		Report(job, v.Class .. ": " .. tostring(ent))
		for i = #job.Owned, mark + 1, -1 do SafeRemoveEntity(job.Owned[i]) job.Owned[i] = nil end
		return
	end
	if not ent then job.Why = "factory: " .. tostring(P.LastWhy) return end
	job.Created[k] = ent
	local s1 = SysTime()
	local fOk, err = pcall(Finish, job, ent, v)
	if not fOk then Report(job, v.Class .. " modifiers: " .. tostring(err)) end
	GcAdd("Finish", gk)
	local ms = (SysTime() - s0) * 1000 -- the slowest single part, to find what overshoots a slice
	if ms > job.WorstEntMs then job.WorstEntMs, job.WorstEntClass = ms, v.Class end
	if ms > SPIKE_MS and not job.Warm then
		local sp = P.Spikes
		if #sp >= 16 then table.remove(sp, 1) end
		sp[#sp + 1] = { At = CurTime(), Class = v.Class, Model = tostring(v.Model), Ms = ms, CreateMs = (s1 - s0) * 1000,
			GcKb = math.floor(collectgarbage("count") - g0),
			Prof = { Init = ProfMs.PhysicsInit, Model = ProfMs.SetModel, Spawn = ProfMs.Spawn, Activate = ProfMs.Activate,
				MultiConvex = ProfMs.MultiConvex, Convex = ProfMs.Convex, Volumetric = ProfMs.Volumetric,
				Mesh = ProfMs.Mesh, Materials = ProfMs.Materials, Lines = P.SampleEvery and P.TopLines(SampMs, 5) or nil,
				Mod = ModWorst, ModMs = ModWorstMs, Duped = DupedMs } }
	end
end

-- AdvDupe_FinishPasting listeners that only act on each pasted part by itself (no cross-part or chip state), so PB may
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
function P.RelinkController(job, k, ent, items, created)
	if ent:GetClass() ~= "acf_controller" or IsValid(PB.ACFLink(ent, "Baseplate")) then return false end
	local mods = type(items[k]) == "table" and type(items[k].EntityMods) == "table" and items[k].EntityMods
	local ud = type(items[k]) == "table" and type(items[k].ACF_UserData) == "table" and items[k].ACF_UserData
	-- master: EntityMods.Baseplate = { index }; dev: ACF_UserData.Baseplate = index
	local ref = (mods and type(mods.Baseplate) == "table" and mods.Baseplate[1]) or (ud and tonumber(ud.Baseplate))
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
		for _, ce in pairs(type(src) == "table" and type(src.Entity) == "table" and src.Entity or {}) do
			if type(ce) == "table" and chips[ce.Index] then waits = true end
		end
		if waits then later[#later + 1] = src else P.MakeConstraint(job, src) Pause() end -- MakeConstraint: sv_paste_constraints.lua
	end

	coroutine.yield("final") -- the rest runs in one tick, so nothing sees a vehicle with only some links restored
	local f0 = SysTime()
	for k, src in pairs(chips) do Spawn(job, k, src) end
	for _, src in ipairs(later) do P.MakeConstraint(job, src) end
	local f1, postBy = SysTime(), {}
	local created, items = job.Created, job.EntityList
	for k, ent in pairs(created) do
		if IsValid(ent) then
			if ent.PostEntityPaste then
				local q0 = SysTime()
				local ok, err = pcall(ent.PostEntityPaste, ent, nil, ent, created)
				if not ok then Report(job, "PostEntityPaste " .. tostring(err)) end
				local cl = ent:GetClass()
				postBy[cl] = (postBy[cl] or 0) + (SysTime() - q0) * 1000
			end
			P.RelinkController(job, k, ent, items, created)
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then phys:EnableMotion(false) end
			local parent = created[items[k].BuildDupeInfo.DupeParentID]
			if IsValid(parent) then ent:SetParent(parent) end
			ent:SetNotSolid(ent.SolidMod)
		end
	end
	local f2 = SysTime()
	local data = { { EntityList = items, CreatedEntities = created, ConstraintList = job.ConstraintList,
		CreatedConstraints = job.Constraints, HitPos = job.Pos, Player = nil } }
	local deferred, finishBy = FinishPasting(job, data)
	job.Split = { Chips = (f1 - f0) * 1000, Post = (f2 - f1) * 1000, Finish = (SysTime() - f2) * 1000, PostBy = postBy, FinishBy = finishBy }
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
	-- No spawn effect for PB parts while it builds (the previous value comes back afterwards).
	local ok, err = pcall(PB.Patches.With, _G, "DisablePropCreateEffect", true, function()
		-- Deadline is infinite outside Step: Pause never yields; skip the "final" yield
		local co = coroutine.create(Build)
		local r1, r2 = coroutine.resume(co, job)
		if r1 and coroutine.status(co) ~= "dead" then r1, r2 = coroutine.resume(co) end
		if not r1 then error(r2, 0) end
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
	local ok, err = pcall(PB.Patches.With, _G, "DisablePropCreateEffect", true, Spawn, job, 1, src)
	local made = IsValid(job.Created[1])
	Discard(job)
	return ok and made, not ok and tostring(err) or job.Why or (not made and "removed while finishing") or nil
end

--- Starts building Dupe (a PB.Codec table; never modified) at Pos/Ang over the next ticks. Opts.Alive() returning false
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
	local st = P.Stats
	job.WallMs = (SysTime() - job.T0) * 1000
	if err then
		st.Fail, st.LastErr = st.Fail + 1, tostring(err)
		Discard(job)
	else
		st.Count = st.Count + 1
		st.MaxMs, st.FinalMaxMs = math.max(st.MaxMs, job.MaxMs), math.max(st.FinalMaxMs, job.FinalMs)
		st.WallMaxMs, st.TicksMax = math.max(st.WallMaxMs, job.WallMs), math.max(st.TicksMax, job.Ticks)
	end
	P.Last = { WallMs = job.WallMs, MaxMs = job.MaxMs, FinalMs = job.FinalMs, Ticks = job.Ticks, Err = err and tostring(err),
		WorstEntMs = job.WorstEntMs, WorstEntClass = job.WorstEntClass, Split = job.Split } -- numbers only: the job holds a dupe copy
	if job.Opts.Done then job.Opts.Done(not err and Valid(job) or nil, err, job) end
end

--- Advances the active paste by one slice. Runs every tick from the scheduler.
function P.Step()
	local job = P.Active
	if not job then return end
	if job.Opts.Alive and not job.Opts.Alive() then return Close(job, "aborted: the owner is gone") end
	local t0 = SysTime()
	Deadline = t0 + P.SliceMs / 1000
	local ok, res = PB.Patches.With(_G, "DisablePropCreateEffect", true, coroutine.resume, job.Co, job)
	Deadline = math.huge
	local ms = (SysTime() - t0) * 1000
	job.Ticks = job.Ticks + 1
	job.MaxMs = math.max(job.MaxMs, ms)
	P.Rest = P.RestTicks(ms)
	if job.InFinal then job.FinalMs, job.InFinal = ms, false end -- the tick after the "final" yield is the final tick
	if res == "final" then job.InFinal = true end
	if not ok then return Close(job, res) end
	if coroutine.status(job.Co) == "dead" then Close(job) end
end

local StepTick = 0
PB.Sched.Every("paste_step", 0, function()
	StepTick = StepTick + 1
	if P.Rest > 0 then P.Rest = P.Rest - 1 return end
	if StepTick >= P.StepEvery then StepTick = 0 P.Step() end
end)
