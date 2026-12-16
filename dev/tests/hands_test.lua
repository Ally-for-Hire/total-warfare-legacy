-- Sandbox hands off the war (sv_factions.lua): non-admins cannot toolgun, use properties, gravity-gun or unfreeze TW
-- vehicle parts, soldiers, bases or zones; admins can; everything else is untouched.
return function(check, root)
	local savedHooks = {}
	local added = {}
	local savedAdd = hook.Add
	hook.Add = function(ev, id, fn) added[ev .. "/" .. id] = fn return savedAdd(ev, id, fn) end
	local savedGT = hook.GetTable
	hook.GetTable = hook.GetTable or function() return {} end
	local ok, err = pcall(dofile, root .. "lua/tw/sv_factions.lua")
	local okD, errD = pcall(dofile, root .. "lua/tw/sv_acf_damage.lua")
	if not okD then ok, err = false, errD end
	hook.GetTable = savedGT
	hook.Add = savedAdd
	check(ok, "hands: sv_factions loads headless (" .. tostring(err) .. ")")
	if not ok then return end
	local function Ent(class, f) f = f or {} f.Valid = true f.GetClass = function() return class end return f end
	local playerValue = { Valid = true, IsAdmin = function() return false end }
	local admin = { Valid = true, IsAdmin = function() return true end }
	local part, base, prop = Ent("prop_physics", { TW_Unit = {} }), Ent("tw_base"), Ent("prop_physics")
	local tool, prop2, grav, unf = added["CanTool/TW_NoTool"], added["CanProperty/TW_NoProperty"], added["GravGunPickupAllowed/TW_NoGravGun"], added["CanPlayerUnfreeze/TW_NoUnfreeze"]
	check(tool and tool(playerValue, { Entity = part }) == false and tool(playerValue, { Entity = base }) == false, "hands: no toolgun on TW parts or bases for players")
	check(tool(admin, { Entity = part }) == nil and tool(playerValue, { Entity = prop }) == nil, "hands: admins may; other props are not TW's business")
	check(prop2(playerValue, "remover", part) == false and grav(playerValue, part) == false and unf(playerValue, part) == false,
		"hands: no properties, gravity gun or unfreeze on TW parts for players")

	-- ACF's lethal check (a player must be seated): TW's wrapper is a patch-registry entry like the other outside
	-- patches, so it comes off on ShutDown and with tw_compat_patches 0, and only TW's own entities skip ACF's check.
	do
		local asked = 0
		local acfCheck = function() asked = asked + 1 return false end
		local tbl = { ACF_PreFireWeapon = { ACF_CheckPlayerContraptionLethals = acfCheck } }
		local sGT, sAdd, sCV = hook.GetTable, hook.Add, TW.CV
		hook.GetTable = function() return tbl end
		hook.Add = function(ev, id, fn) tbl[ev] = tbl[ev] or {} tbl[ev][id] = fn end
		TW.CV = setmetatable({ BypassPlayer = { GetBool = function() return true end } }, { __index = sCV })
		local patch = TW.Patches
		check(patch.ByName.acf_lethal ~= nil and patch.Install("acf_lethal") == true and tbl.ACF_PreFireWeapon.ACF_CheckPlayerContraptionLethals ~= acfCheck,
			"lethal: the wrapper is a registry patch over ACF's hook")
		local w = tbl.ACF_PreFireWeapon.ACF_CheckPlayerContraptionLethals
		check(w({}) == false and asked == 1, "lethal: another addon's or player's weapon gets ACF's own answer")
		local con = {}
		check(w({ TW_Unit = {}, CFW_GetContraption = function() return con end }) == nil and asked == 1, "lethal: a TW vehicle with living crew may fire unseated")
		con.ACF_AllCrewKilled = true
		check(w({ TW_Unit = {}, CFW_GetContraption = function() return con end }) == false, "lethal: ACF's crew rule still stops it")
		check(patch.Restore("acf_lethal") == true and tbl.ACF_PreFireWeapon.ACF_CheckPlayerContraptionLethals == acfCheck, "lethal: taking the patch off puts ACF's own hook back")
		hook.GetTable, hook.Add, TW.CV = sGT, sAdd, sCV
	end

	-- Dupes: a base or zone in a player's dupe is created only for someone who may create one from the menu; soldiers
	-- and missiles never. TW does not rely on the duplicator addon's own admin check.
	do
		local savedDup, savedAllowed, made = duplicator, TW.Allowed, 0
		duplicator = { GenericDuplicatorFunction = function(_, data) made = made + 1 return { Class = data.Class } end }
		local may = false
		TW.Allowed = function(_, tier) return tier == "edit" and may end
		check(TW.PasteWarEntity and TW.PasteWarEntity(playerValue, { Class = "tw_base" }) == nil and made == 0, "dupes: a base in a dupe is not created for a player who may not edit")
		may = true
		check(TW.PasteWarEntity and TW.PasteWarEntity(playerValue, { Class = "tw_base" }) ~= nil and made == 1, "dupes: it is for one who may")
		check(TW.PasteWarEntity and TW.PasteWarEntity(admin, { Class = "tw_soldier" }) == nil and TW.PasteWarEntity(admin, { Class = "tw_missile" }) == nil and made == 1,
			"dupes: soldiers and missiles are never pasted by a player")
		duplicator, TW.Allowed = savedDup, savedAllowed
		local h = io.open(root .. "lua/tw/sv_factions.lua", "rb") local s = h:read("*a") h:close()
		local n = 0
		for _ in s:gmatch("duplicator%.RegisterEntityClass%(") do n = n + 1 end
		check(n == 1 and s:find('for class in pairs(TW_CLASSES) do', 1, true) ~= nil, "dupes: every TW entity class has TW's factory")
		h = io.open(root .. "lua/entities/tw_base/init.lua", "rb") s = h:read("*a") h:close()
		check(s:find("#cfg.ID <= 40", 1, true) ~= nil and s:find("ROSTER_MAX", 1, true) ~= nil and s:find("Unit01(", 1, true) ~= nil,
			"dupes: a pasted base's id, colour and roster are bounded")
	end

	-- Aggro: provoking a faction makes it hostile to the player for a while (internal; nothing is shown).
	local savedCV = TW.CV
	local ply = { Valid = true, IsPlayer = function() return true end }
	local fac = { Valid = true, EntIndex = function() return 42 end, GetFactionName = function() return "F" end, GetAlliance = function() return 0 end, GetPersistID = function() return "f1" end }
	TW.Provoke(ply, fac, true)
	check(TW.AggroLeft(ply, fac) > 0, "aggro: a provoked faction is hostile to the player for a while")
	-- Repeat offenders: waiting out the timer and attacking again escalates; ten friendly minutes forget it; still capped.
	local savedCT = CurTime
	local t = 1000
	CurTime = function() return t end
	local p2 = { Valid = true, IsPlayer = function() return true end }
	local function Left() return p2.TW_Aggro[TW.SideKey(fac)].Until - t end
	TW.Provoke(p2, fac, false)
	check(Left() == 60, "aggro: a first attack is one step (1 min)")
	t = 1100 TW.Provoke(p2, fac, false)
	check(Left() == 120, "aggro: attacking again 40 s after it ended starts one step higher (2 min)")
	t = 1300 TW.Provoke(p2, fac, false)
	check(Left() == 180, "aggro: and higher again on the next repeat (3 min)")
	t = 1300 + 180 + 601 TW.Provoke(p2, fac, false)
	check(Left() == 60, "aggro: ten friendly minutes and the record is clean again")
	for i = 1, 8 do t = t + Left() + 1 TW.Provoke(p2, fac, false) end
	check(Left() == 300, "aggro: repeats never pass the cap (5 min)")
	CurTime = savedCT

	-- TW soldier deaths never reach the game's kill feed; other NPCs' deaths still do.
	local quiet, heard = added["OnNPCKilled/TW_QuietDeath"], {}
	local savedRun = hook.Run
	hook.Run = function(ev, npc) if ev == "TW_NPCKilled" then heard[#heard + 1] = npc end end
	local pbNpc = { TW_Squad = {} }
	check(quiet and quiet(pbNpc) == true and heard[1] == pbNpc, "kill feed: a TW soldier death goes to TW_NPCKilled and stops the gamemode's feed")
	check(quiet and quiet({}) == nil and #heard == 1, "kill feed: another NPC's death is left to the game")
	hook.Run = savedRun

	-- Spawn protection, not a home fortress: a soldier at home is shielded only within safe_zone_time of spawning.
	local savedCV, savedCT = TW.CV, CurTime
	TW.CV = setmetatable({ SafeZone = { GetBool = function() return true end }, SafeZoneTime = { GetFloat = function() return 20 end } }, { __index = savedCV })
	local home = { Valid = true, GetExclusion = function() return 2500 end, GetPos = function() return Vector(0, 0, 0) end }
	local soldier = { TW_ShieldUntil = 120 }
	CurTime = function() return 110 end
	check(TW.SoldierShielded(soldier, home, Vector(300, 0, 0)) == true, "safe zone: a soldier just spawned at home is protected")
	check(TW.SoldierShielded(soldier, home, Vector(4000, 0, 0)) == false, "safe zone: protection ends outside the home radius")
	CurTime = function() return 130 end
	check(TW.SoldierShielded(soldier, home, Vector(300, 0, 0)) == false, "safe zone: after safe_zone_time a soldier at home can be hurt")
	check(TW.SoldierShielded({}, home, Vector(300, 0, 0)) == false, "safe zone: a soldier with no spawn time has no protection")
	TW.CV, CurTime = savedCV, savedCT

	-- GMod's "Ignore Players" (ai_ignoreplayers) and notarget: no TW soldier or vehicle treats such a player as a target,
	-- not even a provoked or always-hostile one.
	local savedGCV, savedNT = GetConVar, FL_NOTARGET
	local ignore = false
	GetConVar = function(n) if n == "ai_ignoreplayers" then return { GetBool = function() return ignore end } end end
	FL_NOTARGET = 32
	local friend = false -- tw_player_friend off: the usual rules
	TW.CV = setmetatable({ PlayerFriend = { GetBool = function() return friend end } }, { __index = TW.CV })
	local foe = { Valid = true, IsPlayer = function() return true end, Alive = function() return true end, IsFlagSet = function(me, f) return me.NT and f == 32 end }
	TW.Provoke(foe, fac, true)
	check(TW.PlayerHostileTo(foe, fac) == true, "ignore players: a player who provoked a faction is its target")
	friend = true
	local aggroed = foe.TW_Aggro
	check(TW.PlayerHostileTo(foe, fac) == true, "ignore players: a friend who attacked a side is its target (owner: attacked things retaliate)")
	foe.TW_Aggro = nil
	check(TW.PlayerHostileTo(foe, fac) == false, "ignore players: a friend (tw_player_friend 1) who never attacked is no target")
	foe.TW_Aggro = aggroed
	-- Friend mode covers a player on foot, not the war vehicle they fight in (live: enemies ignored the owner's vehicle).
	local savedInf = TW.Infantry
	local kinds = { acf_engine = {} }
	TW.Infantry = { ConOf = function() return { entsbyclass = kinds } end }
	foe.InVehicle, foe.GetVehicle = function() return true end, function() return { Valid = true } end
	check(TW.PlayerHostileTo(foe, fac) == true, "mounted: a friend in a war vehicle is a target for a side at war with them")
	kinds, foe.TW_MountedAt = {}, nil
	check(TW.IgnoresPlayer(foe) == true, "mounted: a seat on a plain build is still a friend")
	foe.InVehicle, foe.GetVehicle, foe.TW_MountedAt, TW.Infantry = nil, nil, nil, savedInf
	friend, ignore = false, true
	check(TW.PlayerHostileTo(foe, fac) == false and TW.IgnoresPlayer(foe), "ignore players: ai_ignoreplayers 1 makes every player friendly")
	ignore, foe.NT = false, true
	check(TW.PlayerHostileTo(foe, fac) == false, "ignore players: a notarget player is no target")
	GetConVar, FL_NOTARGET, TW.CV = savedGCV, savedNT, savedCV

	-- Aggro credit: whatever a player owns that hits TW counts against them, seated in it or not.
	local tankA = {}
	local owner = { Valid = true, IsPlayer = function() return true end }
	local function Part(con, f) f = f or {} f.Valid = true f.IsPlayer = function() return false end f.IsVehicle = function() return false end
		f.IsWeapon = function() return f.Weapon == true end f.CPPIGetOwner = function() return owner end
		f.CFW_GetContraption = function() return con end return f end
	local gun, swep, lone = Part(tankA), Part(nil, { Weapon = true }), Part(nil)
	check(TW.DamageCredit(owner, gun) == owner and TW.DamageCredit(gun, gun) == owner, "credit: a player's tank firing is theirs, seated or not")
	check(TW.DamageCredit(owner, swep) == owner and TW.DamageCredit(lone, lone) == owner and TW.DamageCredit(owner, owner) == owner,
		"credit: a hand weapon, a lone prop or the player themself is credited")
end
