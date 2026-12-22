-- W2 part two: the cap also holds colony crews (Work squads), which are no side's army. A side short of its army must
-- never be left with a bank and no room for one squad while crews hold the places: crews take only room no short side
-- needs, and a squad that finds no room releases the oldest crews.
-- W2 (judge, ttt_alstoybarn_night, two seeds, ACF and bare): the Combine lost its last squad at ~140 s and then held 180 to
-- 500 points for 280 s, buying nothing; the Rebels held 14 soldiers and a bank and bought nothing either. The cause: the
-- soldier cap is one pool for every side (Inf.SpawnSquad), so the side that still has men fills each freed place and a
-- side with none never fits a squad under the cap. Each side now has its share (Inf.Room); zero men is not a special path.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	dofile(root .. "lua/tw/sv_infantry.lua")
	local savedAngle, savedColor = Angle, Color
	Angle, Color = Angle or function() return {} end, Color or function() return {} end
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
		check(inf.Room(a) == inf.NPCCap() - inf.NPCCount(), "cap room: a lone side may use all the room")
		TW.CV.MaxNPCs = Num(2)
		TW.Gov = { MaxNPCs = function() return 2 end, Scale = 1 }
		TW.ActiveBases = function() return { a, b } end
		inf.Squads = { { Base = b, Members = { {} } } }
		check(inf.Room(b) == 0, "cap room: never below zero when the kept room exceeds the cap")

		-- Five sides under a cap of 44: the biggest army leaves freed places to the smaller ones that can pay, smallest first.
		local big, horde, small, broke = Base("big"), Base("horde"), Base("small"), Base("broke")
		TW.CV.MaxNPCs, TW.Gov = Num(44), { MaxNPCs = function() return 44 end, Scale = 1 }
		TW.ActiveBases = function() return { big, horde, small, broke } end
		local function Army(base, count) local men = {} for i = 1, count do men[i] = {} end return { Base = base, Members = men, Role = "rifle" } end
		inf.Squads = { Army(big, 22), Army(horde, 6), Army(small, 4), Army(broke, 5) }
		broke.Bank = 0
		local free = inf.NPCCap() - inf.NPCCount()
		check(inf.Room(big) == math.max(free - 2 * size, 0), "cap room: the biggest army keeps a squad's room for each smaller side that can pay (" .. inf.Room(big) .. " of " .. free .. ")")
		check(inf.Room(small) == free, "cap room: the smallest army goes first (" .. inf.Room(small) .. ")")
		check(inf.Room(horde) == free - size, "cap room: the next waits for the smaller one only (" .. inf.Room(horde) .. ")")
		horde.Bank, small.Bank = 0, 0
		check(inf.Room(big) == free, "cap room: sides that cannot pay hold no place back, so the war stays full (" .. inf.Room(big) .. ")")
	end

	-- Crews: a cap of 26, a side of 10 men, the other of 1, and 11 men in crews. A squad of 6 needs 6 places, the cap leaves 4.
	TW.CV.SquadsPerBase, TW.CV.MaxNPCs = Num(6), Num(26)
	TW.Gov = { MaxNPCs = function() return 26 end, Scale = 1 }
	TW.ActiveBases = function() return { a, b } end
	inf.Squads, inf.NextId = {}, 0
	local function Put(base, count, work, born)
		local squad = { Id = #inf.Squads + 1, Base = base, Members = {}, Role = "rifle", Kind = "rebels", Work = work, Spawned = born, Size = count }
		for i = 1, count do
			local npc = { gone = false, TW_Squad = squad, GetPos = function() return Vector(0, 0, 0) end, Health = function() return 0 end }
			npc.IsValid = function(self) return not self.gone end
			npc.Remove = function(self) self.gone = true inf.OnMemberGone(self) end
			squad.Members[i] = npc
		end
		inf.Squads[#inf.Squads + 1] = squad
		return squad
	end
	local function Crewmen()
		local count = 0
		for _, squad in ipairs(inf.Squads) do if squad.Work then count = count + #squad.Members end end
		return count
	end
	Put(a, 6, nil, 1) Put(a, 4, nil, 2) Put(b, 1, nil, 3)
	local oldest = Put(a, 4, true, 10)
	Put(b, 4, true, 20) Put(a, 3, true, 30)
	b.Bank = 500
	check(inf.NPCCount() == 22 and inf.NPCCap() == 26 and inf.Room(b) == 4, "cap crews: 22 of 26 held, room for 4 against a squad of 6 (" .. inf.Room(b) .. ")")
	check(inf.SpareRoom ~= nil and inf.MakeRoom ~= nil, "cap crews: Inf.SpareRoom and Inf.MakeRoom exist")
	TW.CV.SquadSize = Num(6)
	local menBefore, crewBefore = Men(b), Crewmen()
	for tick = 200, 214 do Buy(b, tick) end
	check(Men(b) > menBefore and b.Bank < 500, "cap crews: a side short of its army with a bank fields a squad though crews hold the places (men " .. menBefore .. " to " .. Men(b) .. ", bank " .. b.Bank .. ")")
	check(Crewmen() < crewBefore and Crewmen() > 0, "cap crews: only as many crews are released as the squad needed (" .. crewBefore .. " to " .. Crewmen() .. " men)")
	check(oldest.Members[1] == nil or not oldest.Members[1]:IsValid(), "cap crews: the oldest crew goes first")
	check(inf.NPCCount() <= inf.NPCCap(), "cap crews: the cap is never passed (" .. inf.NPCCount() .. " of " .. inf.NPCCap() .. ")")
	-- army squads are never released for another army squad
	local armyMen = 0
	for _, squad in ipairs(inf.Squads) do if not squad.Work and squad.Base == a then armyMen = armyMen + #squad.Members end end
	check(armyMen == 10, "cap crews: the other side's army is left whole (" .. armyMen .. " men)")
	-- crews never retake the places a short side needs
	for tick = 300, 330 do Buy(b, tick) end
	local fielded = Men(b)
	local crew = inf.SpawnSquad(a, nil, "rifle", 1, true)
	check(crew == nil and inf.NPCCount() <= inf.NPCCap(), "cap crews: no crew retakes the places the short side needs")
	for _, squad in ipairs(inf.Squads) do if squad.Work then inf.AddMember(squad, nil, Vector(0, 0, 0)) end end
	check(inf.NPCCount() <= inf.NPCCap(), "cap crews: crews added to never pass the cap (" .. inf.NPCCount() .. ")")
	check(Men(b) >= fielded, "cap crews: the short side's men are not removed for a crew")
	-- Without enough crews to make room nobody is released.
	inf.Squads = {}
	Put(a, 12, nil, 1) Put(b, 6, nil, 2) Put(a, 2, true, 3)
	TW.CV.MaxNPCs, TW.Gov = Num(20), { MaxNPCs = function() return 20 end, Scale = 1 }
	local kept = Crewmen()
	if inf.MakeRoom then inf.MakeRoom(a, 6) end
	check(Crewmen() == kept, "cap crews: crews too few to make room are left alone (" .. Crewmen() .. " men)")
	-- And crews exist when room allows: nothing short of its army holds a reserve it does not need.
	inf.Squads = {}
	TW.CV.MaxNPCs, TW.Gov = Num(26), { MaxNPCs = function() return 26 end, Scale = 1 }
	local worker = inf.SpawnSquad(a, nil, "rifle", 1, true)
	check(worker ~= nil and worker.Work and #worker.Members == 1, "cap crews: a crew spawns while room is left over for the armies")
	inf.Squads = {}
	TW.CV.MaxNPCs, TW.Gov = Num(10), { MaxNPCs = function() return 10 end, Scale = 1 }
	check(inf.SpawnSquad(a, nil, "rifle", 1, true) == nil, "cap crews: no crew while the room left is the armies' own reserve")

	TW.CV, TW.Gov, TW.ActiveBases, TW.JobRunning, TW.Nav, TW.NetCheck = saved.CV, saved.Gov, saved.Active, saved.Job, saved.Nav, saved.Check
	TW.Rules, TW.Quota, TW.Expand, TW.Intel, TW.Arch, TW.FactionData, TW.Foreign, TW.BasesHostile = saved.Rules, saved.Quota, saved.Expand, saved.Intel, saved.Arch, saved.Tint, saved.Foreign, saved.Bases
	inf.BuildSoldier, inf.Squads, inf.ComposeAT, inf.NextId, inf.WeaponRange, inf.Proficiency = saved.Build, saved.Squads, saved.AT, saved.Id, saved.Weapon, saved.Prof
	hook.Run, player, util.TraceHull, inf.KindFor, inf.UseBots = saved.Hook, saved.Players, saved.Trace, saved.KindFor, saved.UseBots
	Angle, Color = savedAngle, savedColor
end
