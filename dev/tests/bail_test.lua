-- Bail-out (sv_infantry_ride.lua): a dead PB vehicle's standing ACF crew climb out as a hurt squad worth nothing that
-- falls back to its base; no crew seats, no soldiers.
return function(check)
	local inf = PB.Infantry
	local function E(cls, valid) return { Valid = valid ~= false, GetClass = function() return cls end } end
	check(inf.CrewLeft({ E("acf_crew"), E("prop_physics"), E("acf_crew", false), E("acf_crew") }) == 2, "bail: only standing crew seats climb out")
	check(inf.CrewLeft({ E("acf_crew"), E("acf_crew"), E("acf_crew"), E("acf_crew"), E("acf_crew") }) == inf.BAIL_MAX, "bail: at most BAIL_MAX soldiers")
	local savedSpawn, savedSimple, savedOrder = inf.SpawnSquad, timer.Simple, inf.SetOrder
	local made, ordered, asked
	local member = { Health = function() return 50 end, SetHealth = function(s, h) s.H = h end }
	inf.SpawnSquad = function(base, at, role, n) asked = n made = { Members = { member } } return made end
	inf.SetOrder = function(s, o) ordered = o end
	timer.Simple = function(_, fn) fn() end
	local base = { Valid = true, GetPos = function() return Vector(1000, 0, 0) end }
	inf.BailOut({ Pos = Vector(0, 0, 0), Base = base, Ents = { E("acf_crew"), E("acf_crew") } })
	check(asked == 2 and made.Bailed and made.Price == 0 and member.H < 50 and ordered and ordered.Type == "retreat", "bail: the crew climb out hurt, worth nothing, and fall back")
	asked = nil
	inf.BailOut({ Pos = Vector(0, 0, 0), Base = base, Ents = { E("prop_physics") } })
	inf.BailOut({ Pos = Vector(0, 0, 0), Base = base, Inserted = true, Ents = { E("acf_crew") } })
	check(asked == nil, "bail: no crew seats, or a player's own vehicle, no soldiers")
	inf.SpawnSquad, timer.Simple, inf.SetOrder = savedSpawn, savedSimple, savedOrder
end
