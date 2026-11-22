-- Damage is toll as it lands: each health drop books its share of the victim's price against whoever hit it last,
-- and the kill books only what is left, so a vehicle's total toll is still its price. The shooter that is hurting a
-- unit draws its guns by that evidence, not by a timed "hit me in the last N s" bonus.
return function(check, root)
	local intelM = PB.Intel
	check(intelM.Hurt ~= nil, "damage toll: Intel.Hurt exists")
	if not intelM.Hurt then return end
	local savedFor, savedGen = intelM.For, PB.General
	local intel = intelM.New()
	intelM.For = function() return intel end
	PB.General = setmetatable({ ThreatClass = function() return "mbt" end, Learn = function() end }, { __index = savedGen })
	local base = { PBState = {}, IsValid = function() return true end }
	local u = { Id = 9, Base = base, Price = 1000, Role = "MBT", LastBy = 41 }
	intelM.Hurt(u, 300)
	check(math.abs(intel:TollOf(41, CurTime()) - 300) < 1e-6, "damage toll: 300 of damage books 300 against the attacker")
	intelM.Hurt({ Base = base, Price = 500 }, 100)
	check(intel:TollOf(41, CurTime()) < 300 + 1e-6, "damage toll: a hit with no known attacker books nothing")
	intelM.UnitDied(u, { Id = 41, Role = "MBT", Price = 900, Base = base })
	check(math.abs(intel:TollOf(41, CurTime()) - 1000) < 1e-6, "damage toll: the kill books only the rest of the price")
	-- Kill credit with no PB killer: whoever hit it last (LastBy), however long ago; no credit window.
	local sq = { Id = 4, Base = { PBState = {} } }
	local ply = { UserID = function() return 3 end, IsValid = function() return true end }
	local v2 = { Id = 10, Base = base, Price = 200, Role = "MBT", LastSquad = sq, LastSquadAt = -1e6, PB_LastPly = ply, PB_LastPlyAt = -1e6, LastBy = "p3" }
	intelM.UnitDied(v2, nil)
	check(math.abs(intel:TollOf("p3", CurTime()) - 200) < 1e-6 and intel:TollOf("s4", CurTime()) == 0,
		"damage toll: the player who hit last is credited, not the squad that hit before, however long ago")
	v2 = { Id = 11, Base = base, Price = 100, Role = "MBT", LastSquad = sq, LastSquadAt = -1e6, PB_LastPly = ply, LastBy = "s4" }
	intelM.UnitDied(v2, nil)
	check(math.abs(intel:TollOf("s4", CurTime()) - 100) < 1e-6, "damage toll: a squad that hit last is credited")
	local isrc = io.open(root .. "lua/pb/sv_intel.lua"):read("*a")
	check(not isrc:find("SQUAD_CREDIT", 1, true) and not isrc:find("PB_LastPlyAt or 0) < 15", 1, true), "damage toll: no kill-credit window")
	local sense = io.open(root .. "lua/pb/sv_unit_sense.lua"):read("*a")
	check(not sense:find("now - self.LastHit < 6", 1, true), "damage toll: target choice has no timed last-attacker bonus")
	local unit = io.open(root .. "lua/pb/sv_unit.lua"):read("*a")
	check(unit:find("PB.Intel.Hurt(self", 1, true) ~= nil, "damage toll: a unit's health drop books it")
	intelM.For, PB.General = savedFor, savedGen
end
