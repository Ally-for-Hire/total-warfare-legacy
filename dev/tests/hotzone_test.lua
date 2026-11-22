-- Hot zone (STATE 202 slice 4): every pb_hot_zone s the war director names one zone every general values
-- Intel.HOT_VALUE times (announced), so the front keeps moving. NC.PickHot picks it: not the last one and not a zone
-- that is some base's nearest (its home zone), unless nothing else is left.
return function(check, root)
	local nc, intel = PB.NetCheck, PB.Intel
	check(type(nc.PickHot) == "function", "hot zone: NC.PickHot exists")
	if type(nc.PickHot) ~= "function" then return end
	local zones = { { x = 1000, y = 0 }, { x = 5000, y = 0 }, { x = 9000, y = 0 }, { x = 5000, y = 4000 } }
	local bases = { { x = 0, y = 0 }, { x = 10000, y = 0 } }
	local seen = {}
	for k = 1, 8 do seen[nc.PickHot(zones, bases, 2, function(n) return (k - 1) % n + 1 end)] = true end
	check(seen[4] and not seen[1] and not seen[3] and not seen[2], "hot zone: never a base's home zone nor the last hot zone")
	check(nc.PickHot({ zones[1], zones[3] }, bases, nil, function() return 1 end) ~= nil, "hot zone: falls back when only home zones exist")
	check(nc.PickHot({}, bases, nil, function() return 1 end) == nil, "hot zone: no zones, no hot zone")
	check(intel.HOT_VALUE == 2, "hot zone: worth twice (sim A/B, dev/docs/GENERAL.md)")
	local z, saved = {}, PB.War
	PB.War = { Hot = z }
	check(intel.HotValue(z) == 2 and intel.HotValue({}) == 1, "hot zone: only the hot zone is worth more")
	PB.War = saved
	local f = io.open(root .. "lua/pb/sv_intel.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("Intel.HotValue(z)", 1, true) ~= nil, "hot zone: the general's world picture carries it")
	f = io.open(root .. "lua/pb/sh_config.lua", "rb") s = f:read("*a") f:close()
	check(s:find('Var("hot_zone"', 1, true) ~= nil, "hot zone: pb_hot_zone convar")
end
