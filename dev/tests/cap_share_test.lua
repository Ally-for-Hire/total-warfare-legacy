-- W2 (judge, ttt_alstoybarn_night, two seeds, ACF and bare): the Combine lost its last squad at ~140 s and then held 180 to
-- 500 points for 280 s, buying nothing; the Rebels held 14 soldiers and a bank and bought nothing either. The cause: the
-- soldier cap is one pool for every side (Inf.SpawnSquad), so the side that still has men fills each freed place and a
-- side with none never fits a squad under the cap. Each side now has its share (Inf.Room); zero men is not a special path.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	dofile(root .. "lua/tw/sv_infantry.lua")
	local inf = TW.Infantry
	local saved = { CV = TW.CV, Gov = TW.Gov, Active = TW.ActiveBases, Job = TW.JobRunning, Nav = TW.Nav, Check = TW.NetCheck,
		Build = inf.BuildSoldier, Squads = inf.Squads, AT = inf.ComposeAT, Id = inf.NextId, Rules = TW.Rules, Quota = TW.Quota,
		Hook = hook.Run, Players = player, Trace = util.TraceHull, Expand = TW.Expand, Intel = TW.Intel, Arch = TW.Arch,
		Weapon = inf.WeaponRange, KindFor = inf.KindFor, UseBots = inf.UseBots, Prof = inf.Proficiency, Tint = TW.FactionData, Foreign = TW.Foreign, Bases = TW.BasesHostile }
	local function Num(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	local size = 3
	TW.CV = setmetatable({ ATSquads = Num(0), SquadsPerBase = Num(6), ATSquadPrice = Num(100), SquadSize = Num(size), MaxNPCs = Num(12),
		SafeZoneTime = Num(0) }, { __index = saved.CV })
	TW.Gov, TW.Rules, TW.Quota, TW.Expand, TW.Intel, TW.Arch, TW.FactionData, TW.Foreign = { MaxNPCs = function() return 12 end, Scale = 1 }, nil, nil, nil, nil, nil, nil, nil
	TW.JobRunning = function() return false end
	TW.Nav = {}
	TW.BasesHostile = function() return true end
	TW.NetCheck = { SquadSpots = function(_, count) local out = {} for i = 1, count do out[i] = Vector(i, 0, 0) end return out end }
	util.TraceHull = function() return { Hit = true, StartSolid = false, HitPos = Vector(0, 0, 0) } end
	player = { GetAll = function() return {} end, GetHumans = function() return {} end }
	hook.Run = function() end
	inf.ComposeAT, inf.WeaponRange, inf.Proficiency = function() end, function() return 100 end, function() return 1 end
	inf.BuildSoldier = function()
		local npc = { IsValid = function() return true end }
		for _, name in ipairs({ "SetAngles", "Spawn", "Activate", "SetHealth", "SetMaxHealth", "SetCurrentWeaponProficiency", "SetColor",
			"SetNWBool", "CallOnRemove" }) do npc[name] = function() end end
		return npc
	end
	inf.UseBots = function() return false end
	inf.Squads, inf.NextId = {}, 0

	local function Base(name)
		return { Name = name, TWState = {}, GetPos = function() return Vector(0, 0, 0) end, GetForward = function() return Vector(1, 0, 0) end,
			GetPoints = function(self) return self.Bank end, SetPoints = function(self, p) self.Bank = p end, Bank = 500 }
	end
	local a, b = Base("rebels"), Base("combine")
	TW.ActiveBases = function() return { a, b } end
	inf.KindFor = function() return "rebels" end
	local kind = inf.Kinds.rebels
	check(kind ~= nil, "cap share: the test's soldier kind exists")
	if not kind then
		TW.CV, TW.Gov, TW.ActiveBases, TW.JobRunning, TW.Nav, TW.NetCheck, inf.BuildSoldier, inf.Squads = saved.CV, saved.Gov, saved.Active, saved.Job, saved.Nav, saved.Check, saved.Build, saved.Squads
		return
	end
	local function Men(base)
		local count = 0
		for _, squad in ipairs(inf.Squads) do if squad.Base == base then count = count + #squad.Members end end
		return count
	end
	local function Buy(base, tick)
		base.TWState.NextSquad = nil
		inf.Produce(base, inf.ForBase(base), tick)
	end

	-- Both sides begin empty with a bank, past the opening deployment, and field only soldiers (no vehicles on this install).
	-- The cap is first come, but a side with fewer men than one squad keeps room for one: the Rebels cannot fill it all.
	a.TWState.Deployed, b.TWState.Deployed = true, true
	for tick = 1, 12 do Buy(b, tick) end
	check(Men(b) == 9, "cap room: the first side fills the cap but for the room of one squad kept for the empty one (" .. Men(b) .. " of 12)")
	for tick = 20, 30 do Buy(a, tick) end
	check(Men(a) == size, "cap room: the empty side fields the squad kept for it (" .. Men(a) .. ")")
	local kept = {}
	for _, squad in ipairs(inf.Squads) do if squad.Base ~= b then kept[#kept + 1] = squad end end
	inf.Squads = kept -- the Combine's squads die; the Rebels are left with one
	for tick = 40, 80 do Buy(a, tick) end
	check(Men(a) > 6 and Men(a) + size <= inf.NPCCap(), "cap room: a side with men fills beyond half the cap while the other side's squad is kept (" .. Men(a) .. ")")
	local bank = b.Bank
	for tick = 90, 100 do Buy(b, tick) end
	check(Men(b) > 0 and b.Bank < bank, "cap room: a side with no men and a bank buys a squad (men " .. Men(b) .. ", bank " .. b.Bank .. ")")

	-- The opposite: an empty bank buys nothing at any men count, and the cap is never passed.
	local poor = Base("poor")
	poor.Bank, poor.TWState.Deployed = 0, true
	TW.ActiveBases = function() return { a, b, poor } end
	for tick = 110, 120 do Buy(poor, tick) end
	check(Men(poor) == 0 and poor.Bank == 0, "cap room: no men and an empty bank buys nothing (" .. Men(poor) .. ")")
	check(inf.NPCCount() <= inf.NPCCap(), "cap room: the soldier cap is never passed (" .. inf.NPCCount() .. " of " .. inf.NPCCap() .. ")")

	check(inf.Room ~= nil, "cap room: Inf.Room exists")
	if inf.Room then
		TW.ActiveBases = function() return { a } end
		check(inf.Room(a, size) == inf.NPCCap() - inf.NPCCount(), "cap room: a lone side may use all the room")
		TW.CV.MaxNPCs = Num(2)
		TW.Gov = { MaxNPCs = function() return 2 end, Scale = 1 }
		TW.ActiveBases = function() return { a, b } end
		inf.Squads = {}
		check(inf.Room(b, size) == 0, "cap room: never below zero when the kept room exceeds the cap")
	end

	TW.CV, TW.Gov, TW.ActiveBases, TW.JobRunning, TW.Nav, TW.NetCheck = saved.CV, saved.Gov, saved.Active, saved.Job, saved.Nav, saved.Check
	TW.Rules, TW.Quota, TW.Expand, TW.Intel, TW.Arch, TW.FactionData, TW.Foreign, TW.BasesHostile = saved.Rules, saved.Quota, saved.Expand, saved.Intel, saved.Arch, saved.Tint, saved.Foreign, saved.Bases
	inf.BuildSoldier, inf.Squads, inf.ComposeAT, inf.NextId, inf.WeaponRange, inf.Proficiency = saved.Build, saved.Squads, saved.AT, saved.Id, saved.Weapon, saved.Prof
	hook.Run, player, util.TraceHull, inf.KindFor, inf.UseBots = saved.Hook, saved.Players, saved.Trace, saved.KindFor, saved.UseBots
end
