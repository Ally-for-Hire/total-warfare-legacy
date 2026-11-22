-- Owner (STATE 202 slice 2, 204): a beaten side can come back, and overreaching costs. NC.Comeback turns a side's lead
-- (-1 losing badly .. 1 crushing, NC.Lead) into an income multiplier: a side well behind gets a resource surge (up to
-- x1.75), a side far ahead pays overextension upkeep (down to x0.85); an even war is untouched. pb_comeback scales it.
-- Its aim, reactions and difficulty are untouched: it buys its way back, it is not handed hits.
return function(check)
	local nc = PB.NetCheck
	check(type(nc.Comeback) == "function", "comeback: NC.Comeback exists")
	if type(nc.Comeback) ~= "function" then return end
	check(nc.Comeback(0, 1) == 1 and nc.Comeback(0.3, 1) == 1 and nc.Comeback(-0.15, 1) == 1, "comeback: an even war is untouched")
	local behind, beaten = nc.Comeback(-0.5, 1), nc.Comeback(-0.9, 1)
	check(behind > 1.2 and behind < beaten and math.abs(beaten - 1.75) < 1e-9, "comeback: a side behind earns more, the more it is behind, up to x1.75 (" .. behind .. ", " .. beaten .. ")")
	local ahead = nc.Comeback(1, 1)
	check(math.abs(ahead - 0.85) < 1e-9 and nc.Comeback(0.6, 1) < 1, "comeback: a side far ahead pays overextension upkeep, down to x0.85")
	check(nc.Comeback(-0.9, 0) == 1 and nc.Comeback(1, 0) == 1 and math.abs(nc.Comeback(-0.9, 0.5) - 1.375) < 1e-9, "comeback: pb_comeback scales it; 0 turns it off")
	check(nc.Comeback(0 / 0, 1) == 1 and nc.Comeback(nil, 1) == 1, "comeback: a missing or bad lead changes nothing")
	-- Income carries it: what the commander spends and the HUD shows.
	local base = { PBState = { Comeback = 1.5 }, GetZonesHeld = function() return 2 end, GetIncomeMult = function() return 1 end, GetDifficulty = function() return 3 end }
	local plain = { PBState = {}, GetZonesHeld = function() return 2 end, GetIncomeMult = function() return 1 end, GetDifficulty = function() return 3 end }
	local savedDiff = PB.DiffOf
	PB.DiffOf = function() return { Income = 1 } end
	check(math.abs(PB.BaseIncome(base) - PB.BaseIncome(plain) * 1.5) < 1e-9, "comeback: a base's income carries its comeback multiplier")
	PB.DiffOf = savedDiff
end
