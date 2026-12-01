-- Developer tool, never shipped (addon.json ignores lua/tw/dev): times the engine and ACF calls inside the paster's
-- factory call and, on request, samples it by source line. Loaded only with tw_dev 1 (autorun loader) and by the tests.
-- The release paster calls its factory directly: it swaps no function and sets no debug hook.
local P = TW.Paste

-- Where a slow part's time goes (P.Spikes[i].Prof, ms): the engine and ACF calls a factory makes, timed only while TW's
-- own factory call runs (the originals are back before it returns, also on error). Wrappers are made once per name and
-- the target list once per ACF table, so a part costs a few table writes. ACF.Activate runs ACF.ComputeVolumetricMesh
-- in the same call (a per-triangle pass over the part's physics mesh): Volumetric is counted inside Activate too.
local ProfOrig, ProfMs, ProfWrap = {}, {}, {}
local function Wrap(name)
	local wrapper = ProfWrap[name]
	if not wrapper then
		wrapper = function(...)
			local startT = SysTime()
			local ret1, ret2, ret3 = ProfOrig[name](...)
			ProfMs[name] = ProfMs[name] + (SysTime() - startT) * 1000
			return ret1, ret2, ret3
		end
		ProfWrap[name] = wrapper
	end
	return wrapper
end

--- Runs fn(...) with each target { table, key, name } timed into ms[name] (0 when it was not called or is missing),
--- every original restored afterwards, also when fn throws. Returns ms, pcall's ok and fn's first two results.
function P.Profiled(targets, fn, ...)
	for i = 1, #targets do
		local target = targets[i]
		local tbl, key, name = target[1], target[2], target[3]
		local origFn = tbl and tbl[key]
		ProfMs[name] = 0
		if type(origFn) == "function" then ProfOrig[name], tbl[key] = origFn, Wrap(name) else ProfOrig[name] = nil end
	end
	local ok, ret1, ret2 = pcall(fn, ...)
	for i = #targets, 1, -1 do
		local target = targets[i]
		local origFn = ProfOrig[target[3]]
		if origFn then target[1][target[2]], ProfOrig[target[3]] = origFn, nil end
	end
	return ProfMs, ok, ret1, ret2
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
	local info = getinfo(2, "Sl")
	SampSrc, SampLine, SampT = info and info.short_src, info and info.currentline or 0, SysTime()
end

--- Runs fn(...) sampled every `every` instructions. Returns the per-source, per-line ms table, pcall's ok and fn's first
--- two results.
function P.Sampled(every, fn, ...)
	for key in pairs(SampMs) do SampMs[key] = nil end
	SampSrc = nil
	local prevFn, prevMask, prevCount = gethook()
	local jitOn = jit and jit.status and jit.status()
	if jitOn then jit.off() jit.flush() end
	sethook(SampHook, "", every)
	SampT = SysTime()
	local ok, ret1, ret2 = pcall(fn, ...)
	sethook()
	SampCharge(SysTime())
	if jitOn then jit.on() end
	if prevFn then sethook(prevFn, prevMask, prevCount) end
	return SampMs, ok, ret1, ret2
end

--- The n slowest lines of a P.Sampled table: { Line = "src:line", Ms }.
function P.TopLines(ms, n)
	local out = {}
	for src, lines in pairs(ms) do
		for line, msValue in pairs(lines) do out[#out + 1] = { Line = src .. ":" .. line, Ms = math.floor(msValue * 100) / 100 } end
	end
	table.sort(out, function(x, y) return x.Ms > y.Ms end)
	for i = #out, n + 1, -1 do out[i] = nil end
	return out
end
local function SampledCreate(create, v)
	local _, ok, ret1, ret2 = P.Sampled(P.SampleEvery, create, v)
	if not ok then error(ret1, 0) end
	return ret1, ret2
end

local ProfTargets, ProfAcf, ProfMeta, ProfModelData
--- The paster's factory call (sv_paste.lua ProfCreate), timed. Returns pcall's ok and the entity (or the error).
function P.DevCreate(create, v)
	local meta, acf = FindMetaTable and FindMetaTable("Entity"), ACF
	local md = acf and acf.ModelData
	if not ProfTargets or acf ~= ProfAcf or meta ~= ProfMeta or md ~= ProfModelData then
		ProfTargets, ProfAcf, ProfMeta, ProfModelData = {}, acf, meta, md
		for _, spec in ipairs({ { "PhysicsInit", "PhysicsInit" }, { "SetModel", "SetModel" }, { "Spawn", "Spawn" },
			{ "PhysicsInitMultiConvex", "MultiConvex" }, { "PhysicsInitConvex", "Convex" } }) do
			ProfTargets[#ProfTargets + 1] = { meta, spec[1], spec[2] }
		end
		ProfTargets[#ProfTargets + 1] = { acf, "Activate", "Activate" }
		ProfTargets[#ProfTargets + 1] = { acf, "ComputeVolumetricMesh", "Volumetric" }
		-- Inside Volumetric: the engine's physics mesh copy (Mesh) and the per-convex material, mass and health (Materials).
		ProfTargets[#ProfTargets + 1] = { md, "SanitizeMesh", "Mesh" }
		ProfTargets[#ProfTargets + 1] = { acf, "SetConvexMaterials", "Materials" }
	end
	local _, ok, ent
	if P.SampleEvery then _, ok, ent = P.Profiled(ProfTargets, SampledCreate, create, v) else _, ok, ent = P.Profiled(ProfTargets, create, v) end
	return ok, ent
end
P.ProfMs = ProfMs

--- What a slow part's record keeps of the last factory call (P.Spikes[i].Prof).
function P.SpikeProf()
	return { Init = ProfMs.PhysicsInit, Model = ProfMs.SetModel, Spawn = ProfMs.Spawn, Activate = ProfMs.Activate,
		MultiConvex = ProfMs.MultiConvex, Convex = ProfMs.Convex, Volumetric = ProfMs.Volumetric,
		Mesh = ProfMs.Mesh, Materials = ProfMs.Materials, Lines = P.SampleEvery and P.TopLines(SampMs, 5) or nil }
end
