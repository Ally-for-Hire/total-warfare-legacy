-- More zones on big maps (owner STATE 163: map-wide wars, larger and more engaging). A war now starts with its bases up
-- to most of the drivable area apart (STATE 185); a fixed 7 zones left long empty stretches between the fronts on such a
-- map. The auto zone count grows with the longest base-to-base distance, up to twice pb_zone_count; small maps keep it.
return function(check)
	local zones = PB.Zones
	check(zones.WantCount and zones.WantCount(7, 6000) == 7, "zone scale: a small war keeps pb_zone_count")
	local tiny = zones.WantCount(7, 1500)
	check(tiny >= 1 and tiny <= 3 and zones.WantCount(7, 100) == 1 and zones.WantCount(7, 3000) < 7, "zone scale: a tiny war has a few zones, never none (" .. tiny .. ")")
	check(zones.WantCount(7, 11000) == 7, "zone scale: up to the reference distance too")
	local big = zones.WantCount(7, 22500)
	check(big == 14, "zone scale: a bigcity-sized war gets twice as many fronts (" .. tostring(big) .. ")")
	check(zones.WantCount(7, 60000) == 14, "zone scale: at most twice")
	check(zones.WantCount(20, 60000) == 26, "zone scale: never past the setting's maximum")
	check(zones.WantCount(0, 60000) == 0, "zone scale: 0 zones stays 0")
end
