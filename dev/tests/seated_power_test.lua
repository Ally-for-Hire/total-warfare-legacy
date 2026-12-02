-- Seated power (sv_unit_sense.lua Units.SeatedPower): a player in an armed vehicle is as much a threat as the vehicle's
-- weight says, on the units' price scale, so a heavy player tank close by outranks a light enemy far off.
return function(check)
	local units = TW.Units
	local ply, other = {}, {}
	local heavyTank = { Ply = ply, Manned = true, Armed = true, Value = 400 * 1.5 }
	check(units.SeatedPower(ply, { heavyTank }) == 6, "seated power: a manned heavy tank counts as the dearest unit")
	check(units.SeatedPower(ply, { { Ply = ply, Manned = true, Armed = true, Value = 40 * 1.5 } }) == 1.5, "seated power: a light armed car keeps the floor")
	check(units.SeatedPower(ply, { { Ply = ply, Manned = true, Armed = false, Value = 600 } }) == 1.5, "seated power: an unarmed vehicle is no gun threat")
	check(units.SeatedPower(ply, { { Ply = other, Manned = true, Armed = true, Value = 600 } }) == 1.5, "seated power: another player's tank is not his")
	check(units.SeatedPower(ply, nil) == 1.5, "seated power: no player targets, the floor")
end
