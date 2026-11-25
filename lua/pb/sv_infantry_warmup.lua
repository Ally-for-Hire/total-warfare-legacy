-- Infantry warm-up: pays first-use model and NPC spawn costs at map start, one step per tick (split from sv_infantry.lua).
-- Each warm-up soldier is built the way SpawnSoldier builds a real one (the same class: a PB soldier when
-- pb_infantry_engine is 1, else the engine NPC; squad, spawn flags, Activate, every weapon a kind can carry including the
-- anti-armour one), so nothing is first-used by the first real squad. PB soldiers have a first-use cost too: live on
-- gm_construct the first real PB squad cost 1229 ms in one tick before they were warmed.

local IsValid, Vector, SysTime = IsValid, Vector, SysTime
local Inf = PB.Infantry

local function WarmModels()
	local models = { "models/combine_soldier.mdl", "models/combine_soldier_prisonguard.mdl", "models/combine_super_soldier.mdl", "models/police.mdl" }
	for _, pattern in ipairs({ "models/humans/group03/male_%02d.mdl", "models/humans/group03/female_%02d.mdl" }) do
		for i = 1, 9 do models[#models + 1] = string.format(pattern, i) end
	end
	return models
end

local function WarmPairs() -- every distinct (kind, weapon) a real squad can field
	local result, atWeapons = {}, Inf.ATWeapons and Inf.ATWeapons() or {}
	for kind, kindDef in SortedPairs(Inf.Kinds) do
		local seen = {}
		for _, weapon in ipairs(kindDef.Weapons) do
			if not seen[weapon] then seen[weapon] = true result[#result + 1] = { kind, kindDef, weapon } end
		end
		for _, atWeapon in ipairs(atWeapons) do if not seen[atWeapon] then seen[atWeapon] = true result[#result + 1] = { kind, kindDef, atWeapon } end end
	end
	return result
end

-- A player start, else any in-world info_* point (Empire maps have no info_player_*: live emp_blackmountain warmed
-- nothing and its first squad cost ~200 ms at war start), else the map origin when it is in the world.
local function SpawnPoint()
	local start = ents.FindByClass("info_player_start")[1] or ents.FindByClass("info_player_*")[1]
	if IsValid(start) then return start:GetPos() end
	for _, ent in ipairs(ents.FindByClass("info_*")) do
		if IsValid(ent) and util.IsInWorld(ent:GetPos()) then return ent:GetPos() end
	end
	return util.IsInWorld(vector_origin) and Vector(0, 0, 0) or nil
end

-- Inf.WarmStats: one row per warm-up NPC ({ Kind, Weapon, Ms }); the probe reports it (cold cost per pair).
PB.Sched.Warmup = function()
	local models = WarmModels()
	for _, model in ipairs(Inf.MissileModels and Inf.MissileModels() or {}) do models[#models + 1] = model end
	if Inf.LAUNCH_SOUND then util.PrecacheSound(Inf.LAUNCH_SOUND) end
	for _, model in ipairs(models) do
		local done = PB.Sched.Span("inf.warmup") -- measured per step, so the span is work, not wall time across yields
		if util.IsValidModel(model) then util.PrecacheModel(model) end
		done()
		PB.Sched.Yield()
	end
	local done
	-- Each warhead's ACF round, tuned once (up to 40 ACF CreateSpec calls): otherwise paid at the first impact.
	for _, kind in SortedPairs(Inf.ATKinds or {}) do
		done = PB.Sched.Span("inf.warmup")
		if Inf.ATWarheadOf then Inf.ATWarheadOf(kind) end
		done()
		coroutine.yield()
	end
	local pos, stats = SpawnPoint(), {}
	Inf.WarmStats = stats
	if not pos then stats.NoSpawnPoint = true return end
	for _, pair in ipairs(WarmPairs()) do
		local kind, weapon = pair[1], pair[3]
		done = PB.Sched.Span("inf.warmup")
		local startedAt = SysTime()
		local npc = Inf.BuildSoldier(kind, weapon, pos + Vector(0, 0, 8), "pb_warmup") -- the same soldier a squad spawns
		if npc then
			npc:Spawn()
			npc:Activate()
			npc:Remove() -- gone before its first AI think
		end
		stats[#stats + 1] = { Kind = kind, Weapon = weapon, Ms = (SysTime() - startedAt) * 1000 }
		done()
		coroutine.yield() -- one kind-weapon pair per tick
	end
	-- One missile body: its entity class is first used here, not by the first launch in a fight.
	done = PB.Sched.Span("inf.warmup")
	if scripted_ents.Get("pb_missile") then
		local missile = ents.Create("pb_missile")
		if IsValid(missile) then missile:SetPos(pos + Vector(0, 0, 8)) missile:Spawn() missile:Remove() end
	end
	done()
end

hook.Add("InitPostEntity", "PB_InfantryWarmup", function()
	PB.Sched.Job("inf_warmup", PB.Sched.Warmup)
end)
