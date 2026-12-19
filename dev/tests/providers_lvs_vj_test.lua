-- The LVS and VJ Base providers (sv_lvs_provider.lua, sv_vj_provider.lua). Neither mod is installed in the test: the mocks
-- follow the calls the mods' source defines (LVS: ENT.LVS, SetAI, SetAITEAM, AISetMovementTarget, the "LVS.UpdateRelationship"
-- hook, list "SpawnableEntities"; VJ Base: VJ.AddNPC, list "VJBASE_SPAWNABLE_NPC", VJ_NPC_Class, SCHEDULE_GOTO_POSITION).
-- Shown: both are inert when their mod is absent; the catalogs list the mod's units; a spawned unit has its AI on and
-- takes the side of its base; hostile bases get hostile settings and allied bases the same one; a move order reaches the
-- mod's own move call; the legion path (sv_legion.lua) drives all of it.
return function(check, root)
	local keys = { "LVS", "VJ", "list", "scripted_ents", "ents", "IsValid", "CurTime", "hook", "isfunction", "istable", "VJ_MOVETYPE_STATIONARY",
		"SCHED_FORCED_GO_RUN", "D_HT" }
	local tws = { "Providers", "FactionData", "Caps", "CV", "BasesHostile", "ActiveBases", "Legion", "Carrier", "Ledger", "Quota", "FarFight" }
	local saved, savedTW = {}, {}
	for _, k in ipairs(keys) do saved[k] = _G[k] end
	for _, k in ipairs(tws) do savedTW[k] = TW[k] end
	TW.Carrier, TW.Ledger, TW.Quota, TW.FarFight = nil, nil, nil, nil -- the buying path under test is the plain one
	IsValid = function(e) return e ~= nil and e.Valid ~= false end
	local now = 100
	CurTime = function() return now end
	isfunction = function(v) return type(v) == "function" end
	istable = function(v) return type(v) == "table" end
	SCHED_FORCED_GO_RUN, D_HT = 71, 1
	local relationshipUpdates = {}
	hook = { Add = function() end, Run = function(name, ent) if name == "LVS.UpdateRelationship" then relationshipUpdates[#relationshipUpdates + 1] = ent end end }
	VJ_MOVETYPE_STATIONARY = 4

	-- the mods' lists, as the mods fill them
	local lists = { SpawnableEntities = {}, NPC = {}, VJBASE_SPAWNABLE_NPC = {} }
	list = { Get = function(name) return lists[name] or {} end }
	local lvsDefs, bases = {}, {}
	scripted_ents = {
		Get = function(name) return lvsDefs[name] end,
		IsBasedOn = function(name, base) local d = lvsDefs[name] return d ~= nil and d.Chain[base] == true end,
	}
	local function AddLvs(class, label, chain)
		lists.SpawnableEntities[class] = { PrintName = label, ClassName = class, Category = "[LVS] - Test" }
		lvsDefs[class] = { LVS = true, Chain = chain or { lvs_base_wheeldrive = true, lvs_base = true } }
	end
	AddLvs("lvs_test_car", "Test Car")
	AddLvs("lvs_test_heli", "Test Helicopter", { lvs_base_helicopter = true, lvs_base = true })
	lists.SpawnableEntities["weapon_not_a_vehicle"] = { PrintName = "A weapon", ClassName = "weapon_not_a_vehicle" }
	lists.SpawnableEntities["lvs_not_spawnable_base"] = { PrintName = "Plain entity", ClassName = "lvs_not_spawnable_base" }

	local made = {}
	ents = { Create = function(class)
		local e = { Valid = true, Class = class, IsNPC = function() return false end, SpawnNormalOffset = 15, Calls = {},
			SetPos = function(self, p) self.Pos = p end, Spawn = function(self) self.Calls[#self.Calls + 1] = "Spawn" end,
			Activate = function(self) self.Calls[#self.Calls + 1] = "Activate" end, Remove = function(self) self.Valid = false end }
		if lvsDefs[class] then
			e.SetAI = function(self, on) self.AI = on end
			e.SetAITEAM = function(self, team) self.AITeam = team end
			if class == "lvs_test_car" then e.AISetMovementTarget = function(self, pos, dist) self.Goto, self.GotoDist = pos, dist end end
		elseif class:find("^npc_vj_") then
			e.IsNPC = function() return true end
			e.KV, e.Rel = {}, {}
			e.SetKeyValue = function(self, k, v) self.KV[k] = v end
			e.SetSchedule = function() end
			e.SetLastPosition = function(self, p) self.Last = p end
			e.AddEntityRelationship = function(self, o, d) self.Rel[o] = d end
			e.GetEnemy = function(self) return self.Enemy end
			e.VJ_NPC_Class = { "CLASS_VJ_BASE" }
			e.MovementType = class == "npc_vj_test_turret" and VJ_MOVETYPE_STATIONARY or 1
			e.SCHEDULE_GOTO_POSITION = function(self, task, custom)
				local schedule = {}
				if custom then custom(schedule) end
				self.Sched = { Task = task, Schedule = schedule, Last = self.Last }
			end
		end
		made[#made + 1] = e
		return e
	end }

	-- the engine side: providers, caps, factions, the legion
	TW.Providers = nil
	dofile(root .. "lua/tw/sv_providers.lua")
	TW.Caps = nil
	dofile(root .. "lua/tw/sv_caps.lua")
	TW.FactionData = nil
	dofile(root .. "lua/tw/sh_factions.lua")
	TW.CV = { LegionCap = { GetInt = function() return 4 end } }
	TW.BasesHostile = function(a, b)
		if a == b then return false end
		local x, y = a:GetAlliance(), b:GetAlliance()
		return x == 0 or x ~= y
	end
	TW.ActiveBases = function() return bases end
	dofile(root .. "lua/tw/sv_spawnmenu_provider.lua")
	dofile(root .. "lua/tw/sv_lvs_provider.lua")
	dofile(root .. "lua/tw/sv_vj_provider.lua")
	local lvs, vj = TW.Providers.Get("lvs"), TW.Providers.Get("vj")
	check(lvs ~= nil and vj ~= nil, "lvs/vj: both providers register")

	-- 1. inert when the mod is absent
	LVS, VJ = nil, nil
	check(not lvs.Available() and not vj.Available() and not TW.Providers.Available("lvs") and not TW.Providers.Available("vj"), "lvs/vj: neither provider is available without its mod")
	check(#lvs.Catalog() == 0 and #vj.Catalog() == 0 and not lvs.Has("lvs_test_car") and not vj.Has("npc_vj_test_a"), "lvs/vj: an absent mod lists and has nothing")
	check(lvs.Spawn("lvs_test_car", Vector(0, 0, 0)) == nil and vj.Spawn("npc_vj_test_a", Vector(0, 0, 0)) == nil and #made == 0, "lvs/vj: an absent mod spawns nothing")
	TW.FactionData.Register({ Id = "mixed", Name = "Mixed", Color = { r = 1, g = 2, b = 3 }, Roster = { { Provider = "lvs", Entry = "lvs_test_car" }, { Provider = "vj", Entry = "npc_vj_test_a" } } })
	check(#TW.FactionData.Available(TW.FactionData.Get("mixed")) == 0, "lvs/vj: a faction's rows naming an absent mod are skipped")

	-- 2. catalogs with the mods present
	LVS = { GetVehicles = function() return {} end }
	VJ = { AddNPC = function() end }
	local function AddVj(class, name, weapons)
		local row = { Name = name, Class = class, Category = "VJ Test", Weapons = weapons }
		lists.VJBASE_SPAWNABLE_NPC[class], lists.NPC[class] = row, row -- VJ.AddNPC fills both lists
	end
	AddVj("npc_vj_test_a", "Test Soldier", { "weapon_vj_ak47" })
	AddVj("npc_vj_test_b", "Test Creature")
	AddVj("npc_vj_test_turret", "Test Turret")
	lists.NPC["npc_zombie"] = { Name = "Zombie", Class = "npc_zombie" } -- a stock NPC: the spawn-menu provider's, not VJ's
	check(lvs.Available() and vj.Available() and TW.Providers.Available("lvs") and TW.Providers.Available("vj"), "lvs/vj: both are available when their mods are present")
	local cat = lvs.Catalog()
	check(#cat == 2 and cat[1].Id == "lvs_test_car" and cat[1].Label == "Test Car" and cat[1].Roles[1] == "line" and cat[2].Id == "lvs_test_heli" and cat[2].Roles[1] == "air",
		"lvs: the catalog lists LVS vehicles only (a weapon and a non-LVS entity are left out), aircraft as air")
	check(lvs.Has("lvs_test_car") and not lvs.Has("weapon_not_a_vehicle") and not lvs.Has("lvs_not_spawnable_base") and not lvs.Has(nil), "lvs: Has is true for LVS vehicles alone")
	local vcat = vj.Catalog()
	check(#vcat == 3 and vcat[1].Id == "npc_vj_test_a" and vcat[1].Label == "Test Soldier" and vj.Has("npc_vj_test_b") and not vj.Has("npc_zombie"), "vj: the catalog lists VJ Base NPCs only")
	check(#TW.FactionData.Available(TW.FactionData.Get("mixed")) == 2, "lvs/vj: a faction's rows are fielded once the mods are present")

	-- 3. spawn: LVS has its AI on and its provider tag; VJ is made by the spawn-menu path
	local car = lvs.Spawn("lvs_test_car", Vector(10, 20, 30))
	check(car and car.Class == "lvs_test_car" and car.AI == true and car.TW_Provider == "lvs" and car.Pos.x == 10 and car.Pos.z == 45 and car.Calls[1] == "Spawn" and car.Calls[2] == "Activate",
		"lvs: a spawned vehicle is created at the point (lifted by LVS's own offset), activated and has its AI switched on")
	check(lvs.Spawn("weapon_not_a_vehicle", Vector(0, 0, 0)) == nil, "lvs: a non-LVS entry does not spawn")
	local npc = vj.Spawn("npc_vj_test_a", Vector(1, 2, 3))
	check(npc and npc.Class == "npc_vj_test_a" and npc.TW_Provider == "vj" and npc.KV.additionalequipment == "weapon_vj_ak47" and vj.Spawn("npc_zombie", Vector(0, 0, 0)) == nil,
		"vj: a VJ NPC spawns through the spawn-menu path with its weapon and a provider tag; a stock NPC is not VJ's to field")
	local c = TW.Caps.Of(car)
	check(c.Moves and c.Hostile and TW.Caps.Rung(c) == "full", "lvs: caps say the vehicle moves and fights (its own AI drives), though it is not an NPC")
	c = TW.Caps.Of(npc)
	check(c.Moves and c.Hostile, "vj: caps say the NPC moves and fights")
	local turret = vj.Spawn("npc_vj_test_turret", Vector(0, 0, 0))
	check(not TW.Caps.Of(turret).Moves and TW.Caps.Of(turret).Hostile, "vj: a stationary VJ NPC is hostile but is not a mover")

	-- 4. sides through the legion: two hostile bases, one allied
	local function Base(id, name, alliance, points)
		local b = { Valid = true, TWState = {}, Points = points or 500, Id = id, Alliance = alliance, GetFactionName = function() return name end,
			GetPos = function() return Vector(0, 0, 0) end, GetPoints = function(self) return self.Points end, SetPoints = function(self, v) self.Points = v end,
			GetAlliance = function(self) return self.Alliance end, EntIndex = function(self) return self.Id end }
		bases[#bases + 1] = b
		return b
	end
	TW.Legion = nil
	dofile(root .. "lua/tw/sv_legion.lua")
	local legion = TW.Legion
	TW.FactionData.Register({ Id = "reds", Name = "Reds", Color = { r = 1, g = 2, b = 3 }, Roster = { { Provider = "lvs", Entry = "lvs_test_car" }, { Provider = "vj", Entry = "npc_vj_test_a" } } })
	TW.FactionData.Register({ Id = "blues", Name = "Blues", Color = { r = 1, g = 2, b = 3 }, Roster = { { Provider = "lvs", Entry = "lvs_test_car" }, { Provider = "vj", Entry = "npc_vj_test_a" } } })
	local red, blue, mate, third = Base(11, "Reds", 0), Base(12, "Blues", 0), Base(13, "Reds", 7), Base(14, "Reds", 7)
	-- red/blue hostile; mate and third are allied with each other (alliance 7) and hostile to both red and blue
	local function Field(base, provider, entry, objective)
		local row = { Provider = provider, Entry = entry }
		local unit = TW.Providers.Get(provider).Spawn(entry, Vector(0, 0, 0))
		unit.TW_Base, unit.TW_Legion, unit.TW_Provider, unit.TW_Entry = base, true, row.Provider, row.Entry
		legion.Of(base)[#legion.Of(base) + 1] = unit
		legion.Provoke(unit, base)
		if objective then TW.Caps.MoveTo(unit, objective) end
		return unit
	end
	local rCar, bCar = Field(red, "lvs", "lvs_test_car", "OBJ"), Field(blue, "lvs", "lvs_test_car", "OBJ")
	check(rCar.AITeam ~= nil and bCar.AITeam ~= nil and rCar.AITeam ~= bCar.AITeam and (rCar.AITeam == 1 or rCar.AITeam == 2) and (bCar.AITeam == 1 or bCar.AITeam == 2),
		"lvs: two hostile bases are put on different LVS AI teams (1 and 2)")
	local rCar2 = Field(red, "lvs", "lvs_test_heli")
	check(rCar2.AITeam == rCar.AITeam, "lvs: a base's vehicles share one team")
	local mCar, tCar = Field(mate, "lvs", "lvs_test_car"), Field(third, "lvs", "lvs_test_car")
	check(mCar.AITeam == 3 and tCar.AITeam == 3, "lvs: allied bases share a team (3, hostile to all, as both real teams are taken by their enemies)")
	check(#relationshipUpdates >= 5 and relationshipUpdates[1] == rCar, "lvs: LVS is told to refresh its relationships after a vehicle changes team")
	local friend = Base(15, "Blues", 0)
	friend.Alliance = 0
	-- an ally of red (alliance shared with red) takes red's team
	red.Alliance, friend.Alliance = 9, 9
	friend.TW_LvsTeam = nil
	check(Field(friend, "lvs", "lvs_test_car").AITeam == red.TW_LvsTeam, "lvs: a base allied with another shares its team")
	check(rCar.Goto == "OBJ" and rCar.GotoDist == 500, "lvs: the objective reaches LVS's own movement target (AISetMovementTarget)")
	check(TW.Caps.MoveTo(rCar2, "OBJ") == false and rCar2.Goto == nil, "lvs: a vehicle type with no way to be given a place is not ordered (it roams on its own AI)")

	local rNpc, bNpc = Field(red, "vj", "npc_vj_test_a"), Field(blue, "vj", "npc_vj_test_b")
	local rNpc2, mNpc, tNpc = Field(red, "vj", "npc_vj_test_a"), Field(mate, "vj", "npc_vj_test_a"), Field(third, "vj", "npc_vj_test_a")
	check(#rNpc.VJ_NPC_Class == 1 and #bNpc.VJ_NPC_Class == 1 and rNpc.VJ_NPC_Class[1] ~= bNpc.VJ_NPC_Class[1], "vj: hostile bases get different VJ relationship classes, replacing the NPC's own")
	check(rNpc.VJ_NPC_Class[1] == rNpc2.VJ_NPC_Class[1], "vj: units of one base share a class, so they are allies and fight no one of their own side")
	check(mNpc.VJ_NPC_Class[1] == tNpc.VJ_NPC_Class[1] and mNpc.VJ_NPC_Class[1] ~= rNpc.VJ_NPC_Class[1], "vj: allied bases share one class between them")

	-- 5. move orders reach VJ's own calls; an NPC in a fight is left to VJ's AI; the stock caps are untouched for other units
	legion.Provoke(npc, red)
	check(TW.Caps.MoveTo(npc, "GOAL") == true and npc.Last == "GOAL" and npc.Sched.Task == "TASK_RUN_PATH" and npc.Sched.Last == "GOAL" and npc.Sched.Schedule.CanShootWhenMoving == true,
		"vj: a move order sets the last position and starts VJ's goto schedule (running, shooting on the way)")
	npc.Sched, npc.Enemy = nil, { Valid = true }
	check(TW.Caps.MoveTo(npc, "GOAL2") == false and npc.Sched == nil, "vj: an NPC that has an enemy is not interrupted")
	check(TW.Caps.MoveTo(turret, "GOAL") == false and turret.Sched == nil, "vj: a stationary NPC is not ordered")
	local stock = { Valid = true, IsNPC = function() return true end, SetLastPosition = function(self, p) self.Last = p end, SetSchedule = function(self, s) self.Sched = s end }
	check(TW.Caps.MoveTo(stock, "P") and stock.Last == "P" and stock.Sched == 71, "caps: a unit with no provider is still sent the stock way")

	-- 6. the whole buying path: a faction of LVS vehicles buys one and puts it on a side and toward the objective
	TW.FactionData.Register({ Id = "tankers", Name = "Tankers", Color = { r = 1, g = 2, b = 3 }, Roster = { { Provider = "lvs", Entry = "lvs_test_car" } } })
	local tankers = Base(22, "Tankers", 0, 500)
	legion.Plan(tankers, { GetPos = function() return "FOCUS" end }, nil)
	local bought = legion.Of(tankers)[1]
	check(bought and bought.Class == "lvs_test_car" and bought.AI == true and bought.AITeam ~= nil and bought.Goto == "FOCUS" and tankers.Points == 480,
		"lvs: the legion buys a vehicle with its AI on, on a team, sent to the general's objective")

	for _, k in ipairs(keys) do _G[k] = saved[k] end
	for _, k in ipairs(tws) do TW[k] = savedTW[k] end
end
