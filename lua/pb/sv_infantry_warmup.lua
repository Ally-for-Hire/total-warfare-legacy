-- Infantry warm-up: pays first-use model and NPC spawn costs at map start, one step per tick (split from sv_infantry.lua).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf = PB.Infantry

local function WarmModels()
	local Models = { "models/combine_soldier.mdl", "models/combine_soldier_prisonguard.mdl", "models/combine_super_soldier.mdl", "models/police.mdl" }
	for _, Pattern in ipairs({ "models/humans/group03/male_%02d.mdl", "models/humans/group03/female_%02d.mdl" }) do
		for I = 1, 9 do Models[#Models + 1] = string.format(Pattern, I) end
	end
	return Models
end

PB.Sched.Warmup = function()
	local Done = PB.Sched.Span("inf.warmup")
	for _, M in ipairs(WarmModels()) do
		if util.IsValidModel(M) then util.PrecacheModel(M) end
		PB.Sched.Yield()
	end
	local Spawn = ents.FindByClass("info_player_start")[1]
	if Spawn then
		for _, Def in pairs(Inf.Kinds) do
			for _, W in ipairs(Def.Weapons) do
				local NPC = ents.Create(Def.Class)
				if IsValid(NPC) then
					NPC:SetPos(Spawn:GetPos() + Vector(0, 0, 8))
					for K, Val in pairs(Def.KeyValues or {}) do NPC:SetKeyValue(K, Val) end
					NPC:SetKeyValue("additionalequipment", W)
					NPC:Spawn()
					NPC:Remove() -- gone before its first AI think
				end
				Done()
				Done = PB.Sched.Span("inf.warmup")
				coroutine.yield() -- one kind-weapon pair per tick
			end
		end
	end
	Done()
end

hook.Add("InitPostEntity", "PB_InfantryWarmup", function() PB.Sched.Job("inf_warmup", PB.Sched.Warmup) end)
