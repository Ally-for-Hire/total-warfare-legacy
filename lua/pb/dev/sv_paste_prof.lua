-- Developer tool, never shipped (addon.json ignores lua/pb/dev): times the engine and ACF calls inside the paster's
-- factory call and, on request, samples it by source line. Loaded only with pb_dev 1 (autorun loader) and by the tests.
-- The release paster calls its factory directly: it swaps no function and sets no debug hook.
local P = PB.Paste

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
local function SampledCreate(create, v)
	local _, ok, a, b = P.Sampled(P.SampleEvery, create, v)
	if not ok then error(a, 0) end
	return a, b
end

local ProfTargets, ProfAcf, ProfMeta, ProfModelData
--- The paster's factory call (sv_paste.lua ProfCreate), timed. Returns pcall's ok and the entity (or the error).
function P.DevCreate(create, v)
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
