-- The vehicle library decodes a generated vehicle once and keeps it (TW.Vehicles.Cache), so that cache must be dropped
-- when a version 2 build finishes and when tw_vehicle_gen changes, or the first build is fielded for the rest of the map.
-- Foundry.DupeV2 is stubbed: what a build contains is foundry_v2_test's business.
return function(check, root)
	local savedTW, savedCvars, savedIstable, savedCreate, savedFlag = TW, cvars, istable, CreateConVar, FCVAR_ARCHIVE
	local setting = 1
	FCVAR_ARCHIVE = FCVAR_ARCHIVE or 128
	CreateConVar = function() return { GetInt = function() return setting end } end
	istable = istable or function(v) return type(v) == "table" end
	local callbacks = {}
	cvars = { AddChangeCallback = function(name, fn) callbacks[name] = fn end }
	TW = { Print = function() end, Chassis = {} }
	TW.Job = function(_, fn) -- the job runs to its end at once
		local co = coroutine.create(fn)
		while coroutine.status(co) ~= "dead" do assert(coroutine.resume(co)) end
	end
	dofile(root .. "lua/tw/sv_foundry.lua")
	dofile(root .. "lua/tw/dev/sv_foundry_v2.lua")
	local foundry, built = TW.Foundry, 0
	foundry.DupeV2 = function() built = built + 1 return { Entities = {} } end
	local tank = { Class = "tank", Seed = 1, Tier = 2, Livery = "woodland" }
	local library = { ["gen:test/tank"] = { Generated = tank }, ["gen:test/ifv"] = { Generated = { Class = "ifv", Seed = 2 } } }
	local function Fill() return { ["gen:test/tank"] = {}, ["gen:test/ifv"] = {} } end
	TW.Vehicles = { Library = library, Cache = Fill() }
	local function OnlyTankDropped()
		return TW.Vehicles.Cache["gen:test/tank"] == nil and TW.Vehicles.Cache["gen:test/ifv"] ~= nil
	end

	foundry.Prebuild(library)
	check(built == 1 and OnlyTankDropped(), "foundry switch: a finished build drops the tank's cached version 1 build, and only that")

	local change = callbacks.tw_vehicle_gen
	check(change ~= nil, "foundry switch: a change of tw_vehicle_gen is watched")
	if change then
		TW.Vehicles.Cache, built = Fill(), 0
		change("tw_vehicle_gen", "1", "2")
		check(built == 1 and OnlyTankDropped(), "foundry switch: 2 chosen mid-game builds the tanks and drops their cached builds")
		TW.Vehicles.Cache, built = Fill(), 0
		change("tw_vehicle_gen", "2", "1")
		check(built == 0 and OnlyTankDropped(), "foundry switch: back to 1 drops the cached version 2 tank and builds nothing")
	end

	-- A tank the war asks for before it is built goes to the head of the queue.
	setting = 2
	local order, queued = {}, {}
	foundry.DupeV2 = function(recipe) order[#order + 1] = recipe.Seed return { Entities = {} } end
	for seed = 11, 14 do queued["gen:queue/tank" .. seed] = { Generated = { Class = "tank", Seed = seed, Tier = 2, Livery = "woodland" } } end
	foundry.Dupe(queued["gen:queue/tank13"].Generated) -- asked for: not built yet, so version 1 serves (nothing loaded here)
	foundry.Prebuild(queued)
	check(order[1] == 13 and order[2] == 11 and #order == 4, "foundry switch: a tank asked for before it is built is built first (" .. table.concat(order, " ") .. ")")

	TW, cvars, istable, CreateConVar, FCVAR_ARCHIVE = savedTW, savedCvars, savedIstable, savedCreate, savedFlag
end
