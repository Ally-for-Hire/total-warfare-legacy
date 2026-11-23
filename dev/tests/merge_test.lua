-- Squad merge (sv_infantry_ride.lua): two friendly squads both down to half strength or less, close together and free,
-- join into one; the emptied squad leaves the list without counting as wiped.
return function(check)
	local inf = PB.Infantry
	local function Man() return { SetSquad = function(s, n) s.Sq = n end, SetCurrentWeaponProficiency = function() end } end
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
	local squads = { a, b }
	local savedSquads = inf.Squads
	inf.Squads = squads
	inf.Merge(a, b)
	check(#b.Members == 4 and #squads == 1 and squads[1] == b and b.Members[3].Sq == b.Name and b.Members[4].Sq == b.Name, "merge: the men join the other squad")
	check(b.Price == 90 and b.Kills == 3 and b.Vet == 1 and #a.Members == 0, "merge: value adds up, the better record stays")
	local c, d = Sq(blue, 0, 2, 4), Sq(blue, 300, 2, 4)
	c.Officer, d.Officer = c.Members[1], d.Members[1]
	c.Officer.PB_Officer, d.Officer.PB_Officer = true, true
	inf.Squads = { c, d }
	inf.Merge(c, d)
	check(d.Officer.PB_Officer and not c.Members[1] and not d.Members[3].PB_Officer, "merge: one officer leads; the other is a soldier now (his death breaks nobody)")
	inf.Squads = savedSquads
end
