-- Map-wide wars (owner: battles must start on a map-wide scale, not in a tiny radius). The bases of a new war were
-- never more than 8000 u apart and centred on the player's crosshair, so on bigcity (about 30 000 u of drivable city)
-- the whole war stayed in one district. Now they stand most of the drivable area apart, around its middle.
return function(check)
	local nc = TW.NetCheck
	check(nc.WarSeparation(30000) >= 20000, "war scale: on a 30 000 u map the armies start at least 20 000 u apart (" .. nc.WarSeparation(30000) .. ")")
	check(nc.WarSeparation(6000) <= 6000 * 0.85 and nc.WarSeparation(6000) >= 3500, "war scale: a small map keeps them inside it")
	check(nc.WarSeparation(2000) <= 1700, "war scale: a tiny map still fits both")
	local cx, cy = nc.WarCenter({ { x = -10000, y = 0 }, { x = 20000, y = 4000 }, { x = 0, y = -6000 } })
	check(cx == 5000 and cy == -1000, "war scale: a war is centred on the middle of the drivable area")

	-- War size follows map size: tiny wars for tiny maps, big wars for big maps, on every map.
	-- NC.WarScale turns the playable extent into the factor the caps are multiplied by (governor, zones).
	check(nc.WarScale(nc.SCALE_REF) == 1, "map scale: a map of the reference size fights the configured war")
	check(nc.WarScale(nc.SCALE_REF * 2) == 2 and nc.WarScale(nc.SCALE_REF * 100) == nc.SCALE_MAX, "map scale: a bigger map fights a bigger war, up to the cap")
	check(nc.WarScale(nc.SCALE_REF / 2) == 0.5 and nc.WarScale(100) == nc.SCALE_MIN, "map scale: a smaller map fights a smaller war, down to the floor")
	check(nc.WarScale(nil) == 1 and nc.WarScale(0) == 1 and nc.WarScale(0 / 0) == 1, "map scale: an unmeasured map fights the configured war")
	check(nc.Scaled(4, 3) == 12 and nc.Scaled(4, 0.5) == 2 and nc.Scaled(12, 0.25) == 3, "map scale: a cap is multiplied and rounded")
	check(nc.Scaled(4, 0.25, 2) == 2 and nc.Scaled(2, 0.25) == 1 and nc.Scaled(0, 3) == 0 and nc.Scaled(0, 3, 2) == 0,
		"map scale: a scaled cap keeps its floor, and a cap of 0 stays 0")
	check(nc.WarVehicles(nc.VEHICLE_MIN_EXTENT) == true and nc.WarVehicles(nc.VEHICLE_MIN_EXTENT - 1) == false and nc.WarVehicles(nil) == true,
		"map scale: a map too small to drive on fights with infantry only; an unmeasured one keeps its vehicles")
	-- A tiny map still gets a war: both bases fit inside it.
	check(nc.WarSeparation(800) <= 800 * 0.85 and nc.WarSeparation(800) >= 400, "map scale: on an 800 u map the armies fit (" .. nc.WarSeparation(800) .. ")")
	check(nc.MinBaseGap(nc.WarSeparation(800)) < nc.WarSeparation(800) and math.abs(nc.MinBaseGap(6000) - 3300) < 0.01 and nc.MinBaseGap(1500) == 1200,
		"map scale: the smallest gap between bases shrinks with a tiny map and is unchanged on others")
end
