-- Sandbox hands off the war (sv_factions.lua): non-admins cannot toolgun, use properties, gravity-gun or unfreeze PB
-- vehicle parts, soldiers, bases or zones; admins can; everything else is untouched.
return function(check, root)
	local savedHooks = {}
	local added = {}
	local savedAdd = hook.Add
	hook.Add = function(ev, id, fn) added[ev .. "/" .. id] = fn return savedAdd(ev, id, fn) end
	local savedGT = hook.GetTable
	hook.GetTable = hook.GetTable or function() return {} end
	local ok, err = pcall(dofile, root .. "lua/pb/sv_factions.lua")
	hook.GetTable = savedGT
	hook.Add = savedAdd
	check(ok, "hands: sv_factions loads headless (" .. tostring(err) .. ")")
	if not ok then return end
	local function Ent(class, f) f = f or {} f.Valid = true f.GetClass = function() return class end return f end
	local playerValue = { Valid = true, IsAdmin = function() return false end }
	local admin = { Valid = true, IsAdmin = function() return true end }
	local part, base, prop = Ent("prop_physics", { PB_Unit = {} }), Ent("pb_base"), Ent("prop_physics")
	local tool, prop2, grav, unf = added["CanTool/PB_NoTool"], added["CanProperty/PB_NoProperty"], added["GravGunPickupAllowed/PB_NoGravGun"], added["CanPlayerUnfreeze/PB_NoUnfreeze"]
	check(tool and tool(playerValue, { Entity = part }) == false and tool(playerValue, { Entity = base }) == false, "hands: no toolgun on PB parts or bases for players")
	check(tool(admin, { Entity = part }) == nil and tool(playerValue, { Entity = prop }) == nil, "hands: admins may; other props are not PB's business")
	check(prop2(playerValue, "remover", part) == false and grav(playerValue, part) == false and unf(playerValue, part) == false,
		"hands: no properties, gravity gun or unfreeze on PB parts for players")

	-- ACF's lethal check (a player must be seated): PB's wrapper is a patch-registry entry like the other outside
	-- patches, so it comes off on ShutDown and with pb_compat_patches 0, and only PB's own entities skip ACF's check.
	do
		local asked = 0
		local acfCheck = function() asked = asked + 1 return false end
		local tbl = { ACF_PreFireWeapon = { ACF_CheckPlayerContraptionLethals = acfCheck } }
		local sGT, sAdd, sCV = hook.GetTable, hook.Add, PB.CV
		hook.GetTable = function() return tbl end
		hook.Add = function(ev, id, fn) tbl[ev] = tbl[ev] or {} tbl[ev][id] = fn end
		PB.CV = setmetatable({ BypassPlayer = { GetBool = function() return true end } }, { __index = sCV })
		local patch = PB.Patches
		check(patch.ByName.acf_lethal ~= nil and patch.Install("acf_lethal") == true and tbl.ACF_PreFireWeapon.ACF_CheckPlayerContraptionLethals ~= acfCheck,
			"lethal: the wrapper is a registry patch over ACF's hook")
		local w = tbl.ACF_PreFireWeapon.ACF_CheckPlayerContraptionLethals
		check(w({}) == false and asked == 1, "lethal: another addon's or player's weapon gets ACF's own answer")
		local con = {}
		check(w({ PB_Unit = {}, CFW_GetContraption = function() return con end }) == nil and asked == 1, "lethal: a PB vehicle with living crew may fire unseated")
		con.ACF_AllCrewKilled = true
		check(w({ PB_Unit = {}, CFW_GetContraption = function() return con end }) == false, "lethal: ACF's crew rule still stops it")
		check(patch.Restore("acf_lethal") == true and tbl.ACF_PreFireWeapon.ACF_CheckPlayerContraptionLethals == acfCheck, "lethal: taking the patch off puts ACF's own hook back")
		hook.GetTable, hook.Add, PB.CV = sGT, sAdd, sCV
	end

	-- Dupes: a base or zone in a player's dupe is created only for someone who may create one from the menu; soldiers
	-- and missiles never. PB does not rely on the duplicator addon's own admin check.
	do
		local savedDup, savedAllowed, made = duplicator, PB.Allowed, 0
		duplicator = { GenericDuplicatorFunction = function(_, data) made = made + 1 return { Class = data.Class } end }
		local may = false
		PB.Allowed = function(_, tier) return tier == "edit" and may end
		check(PB.PasteWarEntity and PB.PasteWarEntity(playerValue, { Class = "pb_base" }) == nil and made == 0, "dupes: a base in a dupe is not created for a player who may not edit")
		may = true
		check(PB.PasteWarEntity and PB.PasteWarEntity(playerValue, { Class = "pb_zone" }) ~= nil and made == 1, "dupes: it is for one who may")
		check(PB.PasteWarEntity and PB.PasteWarEntity(admin, { Class = "pb_soldier" }) == nil and PB.PasteWarEntity(admin, { Class = "pb_missile" }) == nil and made == 1,
			"dupes: soldiers and missiles are never pasted by a player")
		duplicator, PB.Allowed = savedDup, savedAllowed
		local h = io.open(root .. "lua/pb/sv_factions.lua", "rb") local s = h:read("*a") h:close()
		local n = 0
		for _ in s:gmatch("duplicator%.RegisterEntityClass%(") do n = n + 1 end
		check(n == 1 and s:find('for class in pairs(PB_CLASSES) do', 1, true) ~= nil, "dupes: every PB entity class has PB's factory")
		h = io.open(root .. "lua/entities/pb_base/init.lua", "rb") s = h:read("*a") h:close()
		check(s:find("#cfg.ID <= 40", 1, true) ~= nil and s:find("ROSTER_MAX", 1, true) ~= nil and s:find("Unit01(", 1, true) ~= nil,
			"dupes: a pasted base's id, colour and roster are bounded")
	end

	-- Aggro countdown: provoking a faction sends the player their hostile factions and until when.
	local savedNet, savedNames, savedCV, savedNotify, savedMEB = net, PB.Net, PB.CV, PB.NotifyPlayer, MAX_EDICT_BITS
	local message
	net = { Start = function() message = {} end, WriteUInt = function(v) message[#message + 1] = v end, WriteFloat = function(v) message[#message + 1] = v end, Send = function() end }
	PB.Net, MAX_EDICT_BITS = { Aggro = "pb_aggro" }, 13
	PB.CV = setmetatable({ AggroMinutes = { GetFloat = function() return 1 end }, AggroMax = { GetFloat = function() return 5 end } }, { __index = savedCV })
	PB.NotifyPlayer = function() end
	local savedColor = Color
	Color = Color or function(r, g, b) return { r = r, g = g, b = b } end
	local ply = { Valid = true, IsPlayer = function() return true end }
	local fac = { Valid = true, EntIndex = function() return 42 end, GetFactionName = function() return "F" end, GetAlliance = function() return 0 end, GetPersistID = function() return "f1" end }
	PB.Provoke(ply, fac, true)
	check(message and message[1] == 1 and message[2] == 42 and message[3] and message[3] > CurTime(), "aggro: a provoked player is told the hostile faction and until when")
	-- Repeat offenders: waiting out the timer and attacking again escalates; ten friendly minutes forget it; still capped.
	local savedCT = CurTime
	local t = 1000
	CurTime = function() return t end
	local p2 = { Valid = true, IsPlayer = function() return true end }
	local function Left() return p2.PB_Aggro[PB.SideKey(fac)].Until - t end
	PB.Provoke(p2, fac, false)
	check(Left() == 60, "aggro: a first attack is one step (1 min)")
	t = 1100 PB.Provoke(p2, fac, false)
	check(Left() == 120, "aggro: attacking again 40 s after it ended starts one step higher (2 min)")
	t = 1300 PB.Provoke(p2, fac, false)
	check(Left() == 180, "aggro: and higher again on the next repeat (3 min)")
	t = 1300 + 180 + 601 PB.Provoke(p2, fac, false)
	check(Left() == 60, "aggro: ten friendly minutes and the record is clean again")
	for i = 1, 8 do t = t + Left() + 1 PB.Provoke(p2, fac, false) end
	check(Left() == 300, "aggro: repeats never pass the cap (aggro_max 5 min)")
	CurTime = savedCT
	net, PB.Net, PB.CV, PB.NotifyPlayer, MAX_EDICT_BITS, Color = savedNet, savedNames, savedCV, savedNotify, savedMEB, savedColor

	-- PB soldier deaths never reach the game's kill feed; other NPCs' deaths still do.
	local quiet, heard = added["OnNPCKilled/PB_QuietDeath"], {}
	local savedRun = hook.Run
	hook.Run = function(ev, npc) if ev == "PB_NPCKilled" then heard[#heard + 1] = npc end end
	local pbNpc = { PB_Squad = {} }
	check(quiet and quiet(pbNpc) == true and heard[1] == pbNpc, "kill feed: a PB soldier death goes to PB_NPCKilled and stops the gamemode's feed")
	check(quiet and quiet({}) == nil and #heard == 1, "kill feed: another NPC's death is left to the game")
	hook.Run = savedRun

	-- Spawn protection, not a home fortress: a soldier at home is shielded only within safe_zone_time of spawning.
	local savedCV, savedCT = PB.CV, CurTime
	PB.CV = setmetatable({ SafeZone = { GetBool = function() return true end }, SafeZoneTime = { GetFloat = function() return 20 end } }, { __index = savedCV })
	local home = { Valid = true, GetExclusion = function() return 2500 end, GetPos = function() return Vector(0, 0, 0) end }
	local soldier = { PB_ShieldUntil = 120 }
	CurTime = function() return 110 end
	check(PB.SoldierShielded(soldier, home, Vector(300, 0, 0)) == true, "safe zone: a soldier just spawned at home is protected")
	check(PB.SoldierShielded(soldier, home, Vector(4000, 0, 0)) == false, "safe zone: protection ends outside the home radius")
	CurTime = function() return 130 end
	check(PB.SoldierShielded(soldier, home, Vector(300, 0, 0)) == false, "safe zone: after safe_zone_time a soldier at home can be hurt")
	check(PB.SoldierShielded({}, home, Vector(300, 0, 0)) == false, "safe zone: a soldier with no spawn time has no protection")
	PB.CV, CurTime = savedCV, savedCT

	-- GMod's "Ignore Players" (ai_ignoreplayers) and notarget: no PB soldier or vehicle treats such a player as a target,
	-- not even a provoked or always-hostile one.
	local savedGCV, savedNT = GetConVar, FL_NOTARGET
	local ignore = false
	GetConVar = function(n) if n == "ai_ignoreplayers" then return { GetBool = function() return ignore end } end end
	FL_NOTARGET = 32
	PB.CV = setmetatable({ PlayersHostile = { GetBool = function() return true end } }, { __index = savedCV })
	local foe = { Valid = true, Alive = function() return true end, IsFlagSet = function(me, f) return me.NT and f == 32 end }
	check(PB.PlayerHostileTo(foe, fac) == true, "ignore players: a factionless player is a target while players_hostile is on")
	ignore = true
	check(PB.PlayerHostileTo(foe, fac) == false and PB.IgnoresPlayer(foe), "ignore players: ai_ignoreplayers 1 makes every player friendly")
	ignore, foe.NT = false, true
	check(PB.PlayerHostileTo(foe, fac) == false, "ignore players: a notarget player is no target")
	GetConVar, FL_NOTARGET, PB.CV = savedGCV, savedNT, savedCV

	-- Aggro credit: a player's own AI- or chip-driven contraption (no one seated in it) does not make factions hostile
	-- to its owner; the tank they sit in, their hand weapon or a lone prop does.
	local tankA, tankB = {}, {}
	local owner = { Valid = true, IsPlayer = function() return true end, InVehicle = function(me) return me.Seat ~= nil end, GetVehicle = function(me) return me.Seat end }
	local function Part(con, f) f = f or {} f.Valid = true f.IsPlayer = function() return false end f.IsVehicle = function() return false end
		f.IsWeapon = function() return f.Weapon == true end f.CPPIGetOwner = function() return owner end
		f.CFW_GetContraption = function() return con end return f end
	local gun, seat, swep, lone = Part(tankA), Part(tankA), Part(nil, { Weapon = true }), Part(nil)
	check(PB.DamageCredit(owner, gun) == nil, "credit: a player's unmanned AI tank firing does not blame its owner")
	check(PB.DamageCredit(gun, gun) == nil, "credit: nor when the gun itself is the attacker")
	owner.Seat = seat
	check(PB.DamageCredit(owner, gun) == owner, "credit: the tank the player sits in is theirs")
	check(PB.DamageCredit(owner, Part(tankB)) == nil, "credit: sitting in one tank does not make their other AI tank theirs")
	owner.Seat = nil
	check(PB.DamageCredit(owner, swep) == owner and PB.DamageCredit(lone, lone) == owner and PB.DamageCredit(owner, owner) == owner,
		"credit: a hand weapon, a lone prop or the player themself is credited")
end
