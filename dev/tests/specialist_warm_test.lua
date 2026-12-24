-- Infantry warm-up covers specialists: a rebel medic's body (one of nine models) and the vortigaunt and hunter creature
-- bodies were first loaded by a live squad, 0.5-0.7 s on each squad spawn and 3.2-3.8 s for the first squad with a
-- vortigaunt (bisected over swarm runs on gm_construct). Every model a squad can field is precached at map start, and each
-- specialist creature body is spawned once like the other kind-weapon pairs.
return function(check, root)
	local saved = { Arch = TW.Arch, Vector = Vector, SortedPairs = SortedPairs, hookAdd = hook and hook.Add }
	Vector = Vector or function(x, y, z) return { x = x, y = y, z = z } end
	SortedPairs = SortedPairs or function(t)
		local keys = {}
		for k in pairs(t) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		local i = 0
		return function() i = i + 1 local k = keys[i] if k ~= nil then return k, t[k] end end
	end
	TW.Infantry = TW.Infantry or {}
	if not TW.Arch then dofile(root .. "lua/tw/sh_arch.lua") end
	dofile(root .. "lua/tw/sv_infantry.lua")
	dofile(root .. "lua/tw/sv_infantry_warmup.lua")
	local inf = TW.Infantry
	local warmed = {}
	for _, model in ipairs(inf.WarmModels()) do warmed[model] = true end
	local missing = {}
	local function Need(model, why) if type(model) == "string" and not warmed[model] then missing[#missing + 1] = why .. " " .. model end end
	for kind, kindDef in pairs(inf.Kinds) do
		for _, model in ipairs(kindDef.Models or {}) do Need(model, kind) end
		for _, weapon in ipairs(kindDef.Weapons or {}) do
			local arch = TW.Arch.Get(weapon)
			for _, model in ipairs(arch and arch.Models or {}) do Need(model, kind .. " " .. weapon) end
		end
		for slot, special in pairs(kindDef.Special or {}) do
			local list = type(special.Model) == "table" and special.Model or { special.Model }
			for _, model in ipairs(list) do Need(model, kind .. " special " .. slot) end
			local arch = special.Arch and TW.Arch.Get(special.Arch)
			for _, model in ipairs(arch and arch.Models or {}) do Need(model, kind .. " " .. special.Arch) end
		end
	end
	check(#missing == 0, "warm-up: every model a squad fields is precached (missing: " .. table.concat(missing, ", ", 1, math.min(#missing, 4)) .. ")")
	-- A prop another module spawns mid-war (a mine, a supply crate) is registered in TW.WarmProps and warmed with the rest.
	local props = TW.WarmProps
	TW.WarmProps = { test_prop = "models/props_junk/test_warm_prop.mdl" }
	local withProp = {}
	for _, model in ipairs(inf.WarmModels()) do withProp[model] = true end
	TW.WarmProps = props
	check(withProp["models/props_junk/test_warm_prop.mdl"], "warm-up: every model in TW.WarmProps is precached")
	local medic = inf.Kinds.rebels.Special[3]
	check(type(medic.Model) == "table" and #medic.Model == 9, "warm-up: the medic's bodies are a list warm-up can read")
	local useBots = inf.UseBots
	inf.UseBots = function() return true end
	local pairsSeen = {}
	for _, pair in ipairs(inf.WarmPairs()) do pairsSeen[pair[1] .. "/" .. pair[3]] = true end
	inf.UseBots = useBots
	check(pairsSeen["rebels/vortigaunt"] and pairsSeen["combine/hunter"], "warm-up: specialist creature bodies are spawned once")
	-- With no base yet, map load preloads only what a new war will take (fewer models than every kind's).
	local data, bases = TW.FactionData, TW.ActiveBases
	TW.ActiveBases = function() return {} end
	TW.FactionData = { Next = function(standing) local f = ({ { Name = "Combine", Look = "combine" }, { Name = "Police", Look = "police" } })[#standing + 1] return f, f and f.Name end }
	local kinds, factions = inf.InPlay()
	check(kinds and kinds.combine and kinds.police and not kinds.rebels and #factions == 2, "warm-up: a new war's two armies are what is in play")
	check(#inf.WarmModels(kinds) < #inf.WarmModels(), "warm-up: only the armies in play are preloaded")
	-- A base added mid-war preloads as a job: one model a tick, and a loaded model is never asked IsValidModel (that call
	-- itself loads the model, 1-5 s cold): all the war's models in one tick froze a headless server for 20-40 s.
	local real = { util = util, file = file, GetConVar = GetConVar, Note = TW.JobNote, Vehicles = TW.Vehicles, isfunction = isfunction }
	isfunction = function(f) return type(f) == "function" end
	local models = inf.WarmModels(kinds) -- plus the missile bodies when sv_infantry_missile.lua is loaded (the full suite), as PreloadSides does
	for _, model in ipairs(inf.MissileModels and inf.MissileModels() or {}) do models[#models + 1] = model end
	local loaded, valid, resumes = { [models[1]] = true }, 0, 0
	util = { IsModelLoaded = function(m) return loaded[m] == true end, PrecacheModel = function() end,
		IsValidModel = function(m) valid = valid + 1 loaded[m] = true return true end }
	file, GetConVar, TW.JobNote, TW.Vehicles = {}, nil, function() end, nil
	local co = coroutine.create(function() inf.PreloadSides(true) end)
	local failed
	while coroutine.status(co) ~= "dead" and resumes < #models + 5 do
		local ok, err = coroutine.resume(co)
		if not ok then failed = err break end
		resumes = resumes + 1
	end
	util, file, GetConVar, TW.JobNote, TW.Vehicles, isfunction = real.util, real.file, real.GetConVar, real.Note, real.Vehicles, real.isfunction
	check(not failed, "preload as a job runs without error (" .. tostring(failed) .. ")")
	check(valid == #models - 1, "preload: a loaded model is not asked IsValidModel (asked " .. valid .. " of " .. #models .. ")")
	check(resumes == #models, "preload as a job yields once per model load (" .. resumes .. " resumes for " .. #models .. " models)")
	TW.FactionData, TW.ActiveBases = data, bases
	TW.Arch, Vector, SortedPairs = saved.Arch or TW.Arch, saved.Vector, saved.SortedPairs

	-- A new army's vehicle models preload one engine call a slice: asking about a model that is not installed is a file
	-- search too, so the job yields after every IsValidModel call, not only after a load.
	-- loaded in its own environment: every TW part it reaches for at load is an empty stub, and this test's TW is untouched
	local stub
	stub = function() return setmetatable({}, { __index = function(t, k) local s = stub() rawset(t, k, s) return s end, __call = function() end }) end
	local stubTW = stub()
	stubTW.Vehicles, stubTW.Packs = {}, { CleanLibrary = function() return {} end }
	local env = setmetatable({ TW = stubTW, file = { Read = function() end } }, { __index = _G })
	setfenv(assert(loadfile(root .. "lua/tw/sh_common.lua")), env)()
	local chunk = assert(loadfile(root .. "lua/tw/sv_vehicles.lua"))
	setfenv(chunk, env)
	chunk()
	local veh = env.TW.Vehicles
	veh.Library = { a = { ID = "a", Enabled = true } }
	veh.Cache.a = { Dupe = { Entities = { { Model = "gone1.mdl" }, { Model = "gone2.mdl" }, { Model = "gone3.mdl" }, { Model = "here.mdl" } } } }
	local savedUtil, asked, worst, probes = util, 0, 0, 0
	util = { IsValidModel = function(m) asked, probes = asked + 1, probes + 1 return m == "here.mdl" end, PrecacheModel = function() end }
	local vco = coroutine.create(function() veh.PrecacheModels(nil, coroutine.yield) end)
	local vfailed
	while coroutine.status(vco) ~= "dead" do
		asked = 0
		local ok, err = coroutine.resume(vco)
		if not ok then vfailed = err break end
		worst = math.max(worst, asked)
	end
	util = savedUtil
	check(not vfailed and probes == 4, "vehicle preload runs as a job over every model (" .. tostring(vfailed) .. ", " .. probes .. " asked)")
	check(worst == 1, "vehicle preload: at most one IsValidModel call a slice, installed or not (" .. worst .. " in one slice)")
end
