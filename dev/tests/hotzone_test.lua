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
	-- The holder's extra slot (sv_quota.lua): one vehicle over its cap and its fair share while it holds the hot zone and
	-- the global cap has room; pb_max_units is never passed.
	local q = PB.Quota
	local sv = { AB = PB.ActiveBases, Gov = PB.Gov, All = PB.Units.All, War = PB.War, V = PB.Vehicles }
	local function mk(n) return { N = n, GetBaseActive = function() return true end, GetUnitCount = function(b) return b.N end, GetMaxUnits = function() return 8 end } end
	local ba, bb = mk(2), mk(1)
	PB.ActiveBases = function() return { ba, bb } end
	PB.Gov = { MaxUnits = function() return 4 end }
	PB.Vehicles = PB.Vehicles or {}
	local savedQueue = PB.Vehicles.Queue
	PB.Vehicles.Queue = {}
	PB.Units.All = function() local t = {} for k = 1, ba.N + bb.N do t[k] = k end return t end
	local hot = { IsValid = function() return true end, GetOwnerBase = function() return ba end }
	PB.War = { Hot = nil }
	local plainCap, plainNow = q.AtCap(ba, 2), q.CapNow(ba, 2)
	PB.War.Hot = hot
	local hotCap, hotNow = q.AtCap(ba, 2), q.CapNow(ba, 2)
	ba.N = 3
	local full = q.AtCap(ba, 3)
	bb.N = 1
	local other = q.AtCap(bb, 1)
	check(plainCap and plainNow == 2 and not hotCap and hotNow == 3 and full and other,
		"hot zone: its holder may field one vehicle over its share while the global cap has room; then nobody buys")
	ba.N, bb.N = 2, 2
	check(q.AtCap(ba, 2) and q.CapNow(ba, 2) == 2, "hot zone: at the global cap the hot slot gives nothing (pb_max_units is never passed)")
	PB.ActiveBases, PB.Gov, PB.Units.All, PB.War, PB.Vehicles = sv.AB, sv.Gov, sv.All, sv.War, sv.V
	if PB.Vehicles then PB.Vehicles.Queue = savedQueue end
	f = io.open(root .. "lua/pb/sh_config.lua", "rb") s = f:read("*a") f:close()
	check(s:find('Var("hot_zone"', 1, true) ~= nil, "hot zone: pb_hot_zone convar")
end
