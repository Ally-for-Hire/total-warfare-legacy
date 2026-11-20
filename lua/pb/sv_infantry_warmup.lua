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
	local out, aTs = {}, Inf.ATWeapons and Inf.ATWeapons() or {}
	for kind, def in SortedPairs(Inf.Kinds) do
		local seen = {}
		for _, w in ipairs(def.Weapons) do
			if not seen[w] then seen[w] = true out[#out + 1] = { kind, def, w } end
		end
		for _, AT in ipairs(aTs) do if not seen[AT] then seen[AT] = true out[#out + 1] = { kind, def, AT } end end
	end
	return out
end

local function SpawnPoint()
	local s = ents.FindByClass("info_player_start")[1] or ents.FindByClass("info_player_*")[1]
	return IsValid(s) and s:GetPos() or nil
end

-- Inf.WarmStats: one row per warm-up NPC ({ Kind, Weapon, Ms }); the probe reports it (cold cost per pair).
PB.Sched.Warmup = function()
	for _, m in ipairs(WarmModels()) do
		local done = PB.Sched.Span("inf.warmup") -- measured per step, so the span is work, not wall time across yields
		if util.IsValidModel(m) then util.PrecacheModel(m) end
		done()
		PB.Sched.Yield()
	end
	local done
	local pos, stats = SpawnPoint(), {}
	Inf.WarmStats = stats
	if not pos then stats.NoSpawnPoint = true return end
	for _, pair in ipairs(WarmPairs()) do
		local kind, def, w = pair[1], pair[2], pair[3]
		done = PB.Sched.Span("inf.warmup")
		local T0 = SysTime()
		local bot = Inf.UseBots and Inf.UseBots()
		local NPC = ents.Create(bot and "pb_soldier" or def.Class)
		if IsValid(NPC) and bot then NPC.PBModel, NPC.PBHealth, NPC.PBWeapon = ((Inf.BotModels or {})[kind] or function() return "models/combine_soldier.mdl" end)(), def.Health, w end
		if IsValid(NPC) then
			NPC:SetPos(pos + Vector(0, 0, 8))
			NPC:SetKeyValue("squadname", "pb_warmup")
			NPC:SetKeyValue("spawnflags", tostring(bit.bor(256, 512, 8192)))
			for k, val in pairs(def.KeyValues or {}) do NPC:SetKeyValue(k, val) end
			NPC:SetKeyValue("additionalequipment", w)
			Inf.ShimOwner(NPC)
			NPC:Spawn()
			NPC:Activate()
			NPC:Remove() -- gone before its first AI think
		end
		stats[#stats + 1] = { Kind = kind, Weapon = w, Ms = (SysTime() - T0) * 1000 }
		done()
		coroutine.yield() -- one kind-weapon pair per tick
	end
end

hook.Add("InitPostEntity", "PB_InfantryWarmup", function()
	PB.Sched.Job("inf_warmup", PB.Sched.Warmup)
end)
