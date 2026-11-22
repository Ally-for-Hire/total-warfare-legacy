-- Squads hide from a vehicle while it hunts them: it is aiming at one of their soldiers, or it has been killing their
-- side (its toll is at least one soldier). A vehicle parked in range that is busy elsewhere does not pin them, with no
-- cover clock or break clock.
return function(check, root)
	local inf = PB.Infantry
	check(inf.Hunted ~= nil, "cover: Inf.Hunted exists")
	if not inf.Hunted then return end
	local savedFor, savedCost = PB.Intel.For, inf.SoldierCost
	local intel = PB.Intel.New()
	PB.Intel.For = function() return intel end
	inf.SoldierCost = function() return 40 end
	local squad = { Base = { PBState = {} } }
	local mine = { PB_Squad = squad, IsValid = function() return true end }
	local other = { PB_Squad = {}, IsValid = function() return true end }
	local tank = { Id = 5 }
	local t = { Unit = tank }
	check(inf.Hunted(squad, t, 10) == false, "cover: a vehicle aiming at nobody and with no toll is no reason to hide")
	tank.Target = { Npc = other }
	check(inf.Hunted(squad, t, 10) == false, "cover: one busy with another squad is not either")
	tank.Target = { Npc = mine }
	check(inf.Hunted(squad, t, 10) == true, "cover: one aiming at our soldier is")
	tank.Target = nil
	intel:Toll(5, 40, 10)
	check(inf.Hunted(squad, t, 10) == true, "cover: one that has killed a soldier's worth of our side is")
	check(inf.Hunted(squad, t, 10 + 10 * PB.Intel.Cfg.TollHalf) == false, "cover: that fades as it stops killing")
	local ply = { UserID = function() return 3 end }
	intel:Toll("p3", 80, 10)
	check(inf.Hunted(squad, { Ply = ply }, 10) == true, "cover: a player's vehicle by the same toll")
	local brain = io.open(root .. "lua/pb/sv_infantry_brain.lua"):read("*a")
	check(not brain:find("CoverBreakUntil", 1, true) and not brain:find("CoverSince > 25", 1, true) and brain:find("Inf.Hunted(squad", 1, true) ~= nil,
		"cover: the squad brain asks Hunted, with no cover or break clock")
	PB.Intel.For, inf.SoldierCost = savedFor, savedCost
end
