-- Squad merge (sv_infantry_ride.lua): two friendly squads both down to half strength or less, close together and free,
-- join into one; the emptied squad leaves the list without counting as wiped.
return function(check, root)
	local inf = TW.Infantry
	local function Man() return { SetSquad = function(s, n) s.Sq = n end, SetCurrentWeaponProficiency = function() end, GetActiveWeapon = function() end, SetColor = function() end } end
	local blue, red = { GetDifficulty = function() return 2 end }, { GetDifficulty = function() return 2 end }
	local function Sq(base, x, n, size, extra)
		local s = { Base = base, Pos = Vector(x, 0, 0), Members = {}, Size = size, Name = "sq" .. x, Price = 45 }
		for i = 1, n do s.Members[i] = Man() end
		for k, v in pairs(extra or {}) do s[k] = v end
		return s
	end
	local a, b = Sq(blue, 0, 2, 4), Sq(blue, 300, 2, 4, { Kills = 3, Vet = 1 })
	local plan = inf.MergePlan and inf.MergePlan({ a, b }) or {}
	check(#plan == 1 and (plan[1][1] == a or plan[1][1] == b), "merge: two half squads close together join")
	check(#inf.MergePlan({ a, Sq(blue, 300, 3, 4) }) == 0, "merge: not with a squad still mostly whole")
	check(#inf.MergePlan({ a, Sq(red, 300, 2, 4) }) == 0, "merge: never across sides")
	check(#inf.MergePlan({ a, Sq(blue, 2000, 2, 4) }) == 0, "merge: only close by")
	check(#inf.MergePlan({ a, Sq(blue, 300, 2, 4, { EscortPly = true }) }) == 0 and #inf.MergePlan({ a, Sq(blue, 300, 2, 4, { Bailed = true }) }) == 0
		and #inf.MergePlan({ a, Sq(blue, 300, 2, 4, { Riding = true }) }) == 0, "merge: not a player's escort, a crew going home or riders")
	check(#inf.MergePlan({ a, b, Sq(blue, 100, 1, 4) }) == 1, "merge: each squad joins once per pass")
	check(#inf.MergePlan({ a, Sq(blue, 300, 2, 4, { Errand = math.huge }) }) == 0, "merge: never a squad on an errand (a colony crew)")
	local squads = { a, b }
	local savedSquads = inf.Squads
	inf.Squads = squads
	inf.Merge(a, b)
	check(#b.Members == 4 and #squads == 1 and squads[1] == b and b.Members[3].Sq == b.Name and b.Members[4].Sq == b.Name, "merge: the men join the other squad")
	check(b.Price == 90 and b.Kills == 3 and b.Vet == 1 and #a.Members == 0, "merge: value adds up, the better record stays")
	local l1, l2 = Sq(blue, 0, 2, 4, { Launcher = { Pos = true }, LastLoss = 50 }), Sq(blue, 300, 2, 4, { LastLoss = 10 })
	inf.Squads = { l1, l2 }
	inf.Merge(l1, l2)
	check(l2.Launcher == l1.Launcher and l2.LastLoss == 50, "merge: a dropped launcher is still picked up, and the squad is not quiet while either half was hit")
	local c, d = Sq(blue, 0, 2, 4), Sq(blue, 300, 2, 4)
	c.Officer, d.Officer = c.Members[1], d.Members[1]
	c.Officer.TW_Officer, d.Officer.TW_Officer = true, true
	inf.Squads = { c, d }
	inf.Merge(c, d)
	check(d.Officer.TW_Officer and not c.Members[1] and not d.Members[3].TW_Officer, "merge: one officer leads; the other is a soldier now (his death breaks nobody)")
	inf.Squads = savedSquads
	-- Surrender: a broken squad down to its last men with a hostile player on foot close by gives up; disarmed, it
	-- walks to the captor's base as prisoners and is worth supply there.
	local function P(x, inVeh, alive)
		return { P = Vector(x, 0, 0), GetPos = function(s) return s.P end, Alive = function() return alive ~= false end, InVehicle = function() return inVeh == true end }
	end
	local hostile = function(p, base) return base == red end
	local broke = Sq(red, 0, 2, 4, { BrokenUntil = 150 })
	local near, rider, far3 = P(300), P(100, true), P(2000)
	check(inf.SurrenderTo and inf.SurrenderTo(broke, { far3, rider, near }, 100, hostile) == near, "surrender: a broken squad gives up to the hostile player on foot close by")
	check(inf.SurrenderTo(broke, { near }, 200, hostile) == nil, "surrender: not once it has rallied")
	check(inf.SurrenderTo(Sq(red, 0, 1, 4, { BrokenUntil = 150, Riding = true }), { near }, 100, hostile) == nil, "surrender: not while riding a vehicle (it rides away, it is not left parented to it)")
	check(inf.SurrenderTo(Sq(red, 0, 3, 4, { BrokenUntil = 150 }), { near }, 100, hostile) == nil, "surrender: not while it has men to fight")
	check(inf.SurrenderTo(Sq(red, 0, 2, 4), { near }, 100, hostile) == nil, "surrender: not with its officer alive")
	check(inf.SurrenderTo(Sq(blue, 0, 2, 4, { BrokenUntil = 150 }), { near }, 100, hostile) == nil, "surrender: never to a friend")
	check(inf.SurrenderTo(Sq(red, 0, 2, 4, { BrokenUntil = 150, Errand = math.huge }), { near }, 100, hostile) == nil, "surrender: a squad on an errand (a colony crew) does not give up")
	-- AI squads take prisoners too: a hostile squad of SquadCaptor's strength close by.
	local hb = function(a, b) return a ~= b end
	local strong, weak2, friendSq = Sq(blue, 300, 3, 4), Sq(blue, 100, 2, 4), Sq(red, 50, 4, 4)
	check(inf.SquadCaptor and inf.SquadCaptor(broke, { broke, friendSq, weak2, strong }, 100, hb) == strong, "surrender: a broken squad gives up to a strong hostile squad close by")
	check(inf.SquadCaptor(broke, { Sq(blue, 2000, 4, 4) }, 100, hb) == nil and inf.SquadCaptor(broke, { strong }, 200, hb) == nil, "surrender: not to one far off, not once rallied")
	check(inf.SquadCaptor(broke, { Sq(blue, 300, 4, 4, { Captive = true }) }, 100, hb) == nil, "surrender: never to prisoners")
	check(inf.SquadCaptor(broke, { Sq(blue, 300, 4, 4, { Swarm = true }) }, 100, hb) == nil, "surrender: never to creatures")
	local savedRelate, savedOrder2, savedNote = inf.RelateAll, inf.SetOrder, TW.NotifySide
	TW.NotifySide = nil
	Color = Color or function() end
	local related = 0
	inf.RelateAll = function() related = related + 1 end
	inf.SetOrder = function(s, o) s.Order = o end
	blue.GetPos = function() return Vector(5000, 0, 0) end
	inf.Surrender(broke, near, blue)
	check(broke.Base == blue and broke.Captive == near and broke.Bailed and broke.Price == 0 and related == 2 and broke.Order.Type == "retreat" and broke.Order.Pos.x == 5000,
		"surrender: the prisoners change sides, disarmed, and walk to the captor's base")
	local byAi = Sq(red, 0, 1, 4, { BrokenUntil = 150, Satchel = {}, Launcher = {} })
	local taken = 0
	for _, man in ipairs(byAi.Members) do man.Disarm = function() taken = taken + 1 end end
	inf.Surrender(byAi, nil, blue)
	check(taken == #byAi.Members and taken > 0, "surrender: every man gives up his gun")
	check(byAi.Captive == true and byAi.Bailed, "surrender: prisoners of a TW squad are still prisoners (cashed in at the HQ, not kept as infantry)")
	check(byAi.Satchel == nil and byAi.Launcher == nil, "surrender: a charge run or a launcher pickup under way is dropped (no prisoner plants or re-arms)")
	inf.RelateAll, inf.SetOrder, TW.NotifySide = savedRelate, savedOrder2, savedNote
	local function Src(f) local h = io.open(root .. "lua/tw/" .. f, "rb") local s = h:read("*a") h:close() return s end
	check(Src("sv_infantry_ride.lua"):find("CapabilitiesRemove(CAP_USE_WEAPONS)", 1, true) and Src("sv_infantry_brain.lua"):find("if not squad.Captive then -- prisoners", 1, true),
		"surrender: prisoners pick up no guns and do not fight on the way in")
	check(Src("sv_colony_run.lua"):find("squad.Work, squad.Errand = s, math.huge", 1, true) and Src("sv_infantry.lua"):find("if squad.Captive or squad.Work then", 1, true),
		"errand: a colony crew runs its own errand and fills no war slot")
end
