-- Gunners weigh a target by what it has cost their side: 1 + its toll (Intel: our cost it killed, fading) over the
-- shooter's own price. A player, squad or vehicle that keeps killing this side draws every gun; one that has done
-- nothing is weighed by its power alone. No contact is special; the same numbers drive the general's hunts.
return function(check, root)
	local units = PB.Units
	check(units.TollMult ~= nil and PB.Intel.New().TollOf ~= nil, "target toll: Units.TollMult and Intel TollOf exist")
	if not units.TollMult then return end
	local savedFor = PB.Intel.For
	local intel = PB.Intel.New()
	PB.Intel.For = function() return intel end
	local base = { PBState = {} }
	local shooter = { Base = base, Price = 200 }
	local foe = { Unit = { Id = 41 } }
	local ply = { Ply = { UserID = function() return 7 end } }
	local squad = { Id = 3 }
	local npc = { Npc = { PB_Squad = squad } }
	check(units.TollMult(shooter, foe, 100) == 1, "target toll: a contact that killed nothing weighs 1")
	intel:Toll(41, 400, 100)
	check(math.abs(units.TollMult(shooter, foe, 100) - 3) < 1e-9, "target toll: 400 of ours killed by it, against a 200 shooter, weighs 3")
	intel:Toll("p7", 200, 100)
	intel:Toll("s3", 100, 100)
	check(math.abs(units.TollMult(shooter, ply, 100) - 2) < 1e-9 and math.abs(units.TollMult(shooter, npc, 100) - 1.5) < 1e-9,
		"target toll: players and squads by the same rule as vehicles")
	check(units.TollMult(shooter, foe, 100 + 20 * PB.Intel.Cfg.TollHalf) < 1.01, "target toll: it fades as the contact stops killing")
	local sense = io.open(root .. "lua/pb/sv_unit_sense.lua"):read("*a")
	check(sense:find("Units.TollMult(self, c, now)", 1, true) ~= nil, "target toll: target choice uses it")
	PB.Intel.For = savedFor
end
