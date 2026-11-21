-- Map-wide wars (owner: battles must start on a map-wide scale, not in a tiny radius). The bases of a new war were
-- never more than 8000 u apart and centred on the player's crosshair, so on bigcity (about 30 000 u of drivable city)
-- the whole war stayed in one district. Now they stand most of the drivable area apart, around its middle.
return function(check)
	local nc = PB.NetCheck
	check(nc.WarSeparation(30000) >= 20000, "war scale: on a 30 000 u map the armies start at least 20 000 u apart (" .. nc.WarSeparation(30000) .. ")")
	check(nc.WarSeparation(6000) <= 6000 * 0.85 and nc.WarSeparation(6000) >= 3500, "war scale: a small map keeps them inside it")
	check(nc.WarSeparation(2000) <= 1700, "war scale: a tiny map still fits both")
	local cx, cy = nc.WarCenter({ { x = -10000, y = 0 }, { x = 20000, y = 4000 }, { x = 0, y = -6000 } })
	check(cx == 5000 and cy == -1000, "war scale: a war is centred on the middle of the drivable area")
end
