-- Infantry warm-up: pays first-use model and NPC spawn costs at map start, one step per tick (split from sv_infantry.lua).
-- Each warm-up soldier is built the way SpawnSoldier builds a real one (the same class: a PB soldier when
-- pb_infantry_engine is 1, else the engine NPC; squad, spawn flags, Activate, every weapon a kind can carry including the
-- anti-armour one), so nothing is first-used by the first real squad. PB soldiers have a first-use cost too: live on
-- gm_construct the first real PB squad cost 1229 ms in one tick before they were warmed.

local IsValid, Vector, SysTime = IsValid, Vector, SysTime
local Inf = PB.Infantry

local function WarmModels()
	local Models = { "models/combine_soldier.mdl", "models/combine_soldier_prisonguard.mdl", "models/combine_super_soldier.mdl", "models/police.mdl" }
	for _, Pattern in ipairs({ "models/humans/group03/male_%02d.mdl", "models/humans/group03/female_%02d.mdl" }) do
		for I = 1, 9 do Models[#Models + 1] = string.format(Pattern, I) end
	end
	return Models
end

local function WarmPairs() -- every distinct (kind, weapon) a real squad can field
	local Out, ATs = {}, Inf.ATWeapons and Inf.ATWeapons() or {}
	for Kind, Def in SortedPairs(Inf.Kinds) do
		local Seen = {}
		for _, W in ipairs(Def.Weapons) do
			if not Seen[W] then Seen[W] = true Out[#Out + 1] = { Kind, Def, W } end
		end
		for _, AT in ipairs(ATs) do if not Seen[AT] then Seen[AT] = true Out[#Out + 1] = { Kind, Def, AT } end end
	end
	return Out
end

local function SpawnPoint()
	local S = ents.FindByClass("info_player_start")[1] or ents.FindByClass("info_player_*")[1]
	return IsValid(S) and S:GetPos() or nil
end

-- Inf.WarmStats: one row per warm-up NPC ({ Kind, Weapon, Ms }); the probe reports it (cold cost per pair).
PB.Sched.Warmup = function()
	for _, M in ipairs(WarmModels()) do
		local Done = PB.Sched.Span("inf.warmup") -- measured per step, so the span is work, not wall time across yields
		if util.IsValidModel(M) then util.PrecacheModel(M) end
		Done()
		PB.Sched.Yield()
	end
	local Done
	local Pos, Stats = SpawnPoint(), {}
	Inf.WarmStats = Stats
	if not Pos then Stats.NoSpawnPoint = true return end
	for _, Pair in ipairs(WarmPairs()) do
		local Kind, Def, W = Pair[1], Pair[2], Pair[3]
		Done = PB.Sched.Span("inf.warmup")
		local T0 = SysTime()
		local Bot = Inf.UseBots and Inf.UseBots()
		local NPC = ents.Create(Bot and "pb_soldier" or Def.Class)
		if IsValid(NPC) and Bot then NPC.PBModel, NPC.PBHealth, NPC.PBWeapon = ((Inf.BotModels or {})[Kind] or function() return "models/combine_soldier.mdl" end)(), Def.Health, W end
		if IsValid(NPC) then
			NPC:SetPos(Pos + Vector(0, 0, 8))
			NPC:SetKeyValue("squadname", "pb_warmup")
			NPC:SetKeyValue("spawnflags", tostring(bit.bor(256, 512, 8192)))
			for K, Val in pairs(Def.KeyValues or {}) do NPC:SetKeyValue(K, Val) end
			NPC:SetKeyValue("additionalequipment", W)
			Inf.ShimOwner(NPC)
			NPC:Spawn()
			NPC:Activate()
			NPC:Remove() -- gone before its first AI think
		end
		Stats[#Stats + 1] = { Kind = Kind, Weapon = W, Ms = (SysTime() - T0) * 1000 }
		Done()
		coroutine.yield() -- one kind-weapon pair per tick
	end
end

hook.Add("InitPostEntity", "PB_InfantryWarmup", function()
	PB.Sched.Job("inf_warmup", PB.Sched.Warmup)
end)
