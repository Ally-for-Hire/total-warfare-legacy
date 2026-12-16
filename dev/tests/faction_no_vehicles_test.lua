-- Factions that field no vehicles (sh_factions.lua Vehicles = false, sv_commander.lua Roster): the creature hordes buy
-- none and their slots go to squads, unless their base was given a roster of its own.
return function(check, root)
	dofile(root .. "lua/tw/sv_providers.lua")
	dofile(root .. "lua/tw/sh_factions.lua")
	local okCmd, errCmd = pcall(dofile, root .. "lua/tw/sv_commander.lua")
	check(okCmd, "no vehicles: sv_commander.lua loads headlessly (" .. tostring(errCmd) .. ")")
	local f, cmd = TW.FactionData, TW.Commander or {}
	check(f.ById.zombies.Vehicles == false and f.ById.antlions.Vehicles == false, "no vehicles: the zombie horde and antlion hive field none")
	check(f.ById.combine.Vehicles == nil and f.ById.resistance.Vehicles == nil, "no vehicles: the armies keep theirs")
	local made = f.Register({ Id = "test_swarm", Name = "Test Swarm", Vehicles = false, Roster = {} })
	check(made and made.Vehicles == false, "no vehicles: a faction file can say Vehicles = false")
	if not cmd.Roster then check(false, "no vehicles: TW.Commander.Roster is reachable") return end

	local savedOf = f.OfBase
	local faction = f.ById.zombies
	f.OfBase = function() return faction end
	local function Base(roster) return { TWState = { Roster = roster or {} } } end
	local out, starved = cmd.Roster(Base())
	check(#out == 0 and starved == true, "no vehicles: a horde base buys nothing and is starved, so its slots become squads")
	local own = cmd.Roster(Base({ ["some/vehicle"] = true }))
	check(type(own) == "table", "no vehicles: a horde base given a roster of its own still reads it")
	f.OfBase = savedOf
	f.ById.test_swarm = nil
	for i = #f.List, 1, -1 do if f.List[i].Id == "test_swarm" then table.remove(f.List, i) end end
end
