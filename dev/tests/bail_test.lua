-- Bail-out (sv_infantry_ride.lua): a dead TW vehicle's standing ACF crew climb out as a hurt squad worth nothing that
-- falls back to its base; no crew seats, no soldiers.
return function(check, root)
	local inf = TW.Infantry
	local function E(cls, valid) return { Valid = valid ~= false, GetClass = function() return cls end } end
	check(inf.CrewLeft({ E("acf_crew"), E("prop_physics"), E("acf_crew", false), E("acf_crew") }) == 2, "bail: only standing crew seats climb out")
	check(inf.CrewLeft({ E("acf_crew"), E("acf_crew"), E("acf_crew"), E("acf_crew"), E("acf_crew") }) == inf.BAIL_MAX, "bail: at most BAIL_MAX soldiers")
	local function Crew(alive) local c = E("acf_crew") c.IsAlive = alive return c end
	check(inf.CrewLeft({ Crew(false), Crew(false), Crew(false) }) == 0, "bail: a vehicle whose crew all died bails no one")
	check(inf.CrewLeft({ Crew(false), Crew(true), Crew(false) }) == 1, "bail: only the living crew climb out")
	local savedSpawn, savedSimple, savedOrder = inf.SpawnSquad, timer.Simple, inf.SetOrder
	local made, ordered, asked
	local member = { Health = function() return 50 end, SetHealth = function(s, h) s.H = h end, SetCurrentWeaponProficiency = function() end }
	inf.SpawnSquad = function(base, at, role, n) asked = n made = { Members = { member }, Base = base } return made end
	inf.SetOrder = function(s, o) ordered = o end
	timer.Simple = function(_, fn) fn() end
	local base = { Valid = true, GetPos = function() return Vector(1000, 0, 0) end, GetDifficulty = function() return 3 end }
	inf.BailOut({ Pos = Vector(0, 0, 0), Base = base, Ents = { E("acf_crew"), E("acf_crew") } })
	check(asked == 2 and made.Bailed and made.Price == 0 and member.H < 50 and ordered and ordered.Type == "retreat", "bail: the crew climb out hurt, worth nothing, and fall back")
	asked = nil
	inf.BailOut({ Pos = Vector(0, 0, 0), Base = base, Ents = { E("prop_physics") } })
	inf.BailOut({ Pos = Vector(0, 0, 0), Base = base, Inserted = true, Ents = { E("acf_crew") } })
	check(asked == nil, "bail: no crew seats, or a player's own vehicle, no soldiers")
	-- Veteran crews come home: a bailed crew with kills reaching its base takes the next vehicle there.
	inf.BailOut({ Pos = Vector(0, 0, 0), Base = base, Kills = 4, Entry = { Name = "T" }, Ents = { E("acf_crew") } })
	check(made.Kills == 4, "bail: the crew carry their vehicle's kills")
	local pool = {}
	check(not inf.CrewHome(pool, { Bailed = true, Kills = 4, Pos = Vector(2000, 0, 0) }, Vector(0, 0, 0)), "bail: a crew still on the way is not home")
	check(not inf.CrewHome(pool, { Bailed = true, Kills = 1, Pos = Vector(100, 0, 0) }, Vector(0, 0, 0)) and #pool == 0, "bail: a green crew stays infantry")
	check(inf.CrewHome(pool, { Bailed = true, Kills = 4, Pos = Vector(100, 0, 0) }, Vector(0, 0, 0)) and inf.CrewHome(pool, { Bailed = true, Kills = 7, Pos = Vector(100, 0, 0) }, Vector(0, 0, 0)), "bail: a veteran crew at home joins the base's crew pool")
	check(inf.TakeCrew(pool) == 7 and inf.TakeCrew(pool) == 4 and inf.TakeCrew(pool) == nil, "bail: the next vehicle gets the best waiting crew")
	-- Veteran squads: a squad's kills (a bailed crew starts with its vehicle's) raise its men's aim by the vehicle
	-- veterancy tiers, on top of the one skill every side has (GMod proficiency 0 poor .. 4 perfect).
	check(inf.Proficiency and inf.Proficiency(0) == 2 and inf.Proficiency(2) == 3 and inf.Proficiency(9) == 4 and inf.Proficiency() == 2, "veteran squad: aim by veterancy only, never past perfect")
	local aims, savedNotify, told = {}, TW.NotifySide, 0
	TW.NotifySide = function() told = told + 1 end
	Color = Color or function() end
	local man = { SetCurrentWeaponProficiency = function(_, p) aims[#aims + 1] = p end }
	local sq = { Members = { man }, Base = { GetDifficulty = function() return 2 end } }
	check(inf.CreditKill(sq) == nil and #aims == 0, "veteran squad: one kill is not yet veteran")
	check(inf.CreditKill(sq) == 1 and aims[1] == 3 and sq.Kills == 2, "veteran squad: two kills and its men aim better")
	sq.Kills = 4
	check(inf.CreditKill(sq) == 2 and aims[2] == 4, "veteran squad: five kills, elite")
	check(inf.CreditKill(sq) == nil and told == 2, "veteran squad: told once per tier")
	TW.NotifySide = savedNotify
	local h = io.open(root .. "lua/tw/sv_net.lua", "rb") local net = h:read("*a") h:close()
	check(net:find("Mk.Vet[n], Mk.Spot[n] = sq.Vet or 0, false", 1, true), "veteran squad: the HUD marker reads Veteran / Elite Infantry")
	check(net:find('sq.Captive and "Prisoners" or sq.Bailed and "Crew going home" or (sq.BrokenUntil or 0) > now and "Broken"', 1, true), "squad markers: prisoners, bailed crews and broken squads say so")
	inf.SpawnSquad, timer.Simple, inf.SetOrder = savedSpawn, savedSimple, savedOrder
end
