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
	local sense = io.open(root .. "lua/pb/sv_unit_sense.lua"):read("*a")
	check(not sense:find("now - self.LastHit < 6", 1, true), "damage toll: target choice has no timed last-attacker bonus")
	local unit = io.open(root .. "lua/pb/sv_unit.lua"):read("*a")
	check(unit:find("PB.Intel.Hurt(self", 1, true) ~= nil, "damage toll: a unit's health drop books it")
	intelM.For, PB.General = savedFor, savedGen
end
