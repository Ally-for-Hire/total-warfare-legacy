-- One soldier builder (owner STATE 155, review P1-7): squad spawns (sv_infantry.lua) and the map-start warm-up
-- (sv_infantry_warmup.lua) build a soldier the same way, so the warm-up pays the cold cost of exactly what a war spawns.
return function(check, root)
	PB.Infantry = PB.Infantry or {}
	dofile(root .. "lua/pb/sv_infantry.lua")
	local inf = PB.Infantry
	local savedEnts, savedBots, savedShim = ents, inf.UseBots, inf.ShimOwner
	local made
	ents = setmetatable({ Create = function(cls)
		made = { Class = cls, KV = {}, IsValid = function() return true end }
		function made:SetPos(p) self.Pos = p end
		function made:SetKeyValue(k, v) self.KV[k] = v end
		return made
	end }, { __index = savedEnts })
	inf.ShimOwner = function() end
	inf.Kinds.test_kind = { Class = "npc_test", Health = 77, Weapons = { "weapon_smg1" }, KeyValues = { citizentype = "3" } }
	inf.UseBots = function() return false end
	local npc = inf.BuildSoldier and inf.BuildSoldier("test_kind", "weapon_ar2", Vector(1, 2, 3), "pb_squad_9")
	check(npc and npc.Class == "npc_test" and npc.Pos.x == 1, "soldier build: an engine NPC of the kind's class at the spot")
	check(npc and npc.KV.squadname == "pb_squad_9" and npc.KV.additionalequipment == "weapon_ar2" and npc.KV.citizentype == "3",
		"soldier build: squad, weapon and the kind's keyvalues")
	check(npc and npc.KV.spawnflags == tostring(inf.SOLDIER_FLAGS), "soldier build: the named spawn flags")
	inf.UseBots = function() return true end
	local bot = inf.BuildSoldier("test_kind", "weapon_ar2", Vector(0, 0, 0), "pb_warmup")
	check(bot and bot.Class == "pb_soldier" and bot.PBHealth == 77 and bot.PBWeapon == "weapon_ar2" and type(bot.PBModel) == "string",
		"soldier build: a PB soldier carries its model, health and weapon")
	inf.Kinds.test_kind = nil
	ents, inf.UseBots, inf.ShimOwner = savedEnts, savedBots, savedShim
end
