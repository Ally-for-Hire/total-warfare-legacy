-- One quota module (review P1-5, owner STATE 154): the commander's purchase check and the general's "at cap" are the same
-- predicate, TW.Quota.AtCap. Intel used to count neither the base's pending purchase nor the paste queue, so with the
-- global cap full of queued pastes the general waited for reinforcements the commander would never buy.
return function(check, root)
	local savedAB, savedV, savedGov, savedAll = TW.ActiveBases, TW.Vehicles, TW.Gov, TW.Units.All
	dofile(root .. "lua/tw/sv_quota.lua")
	local q = TW.Quota
	check(q and q.AtCap and q.Used and q.CapNow and q.OverShare, "quota: TW.Quota holds the cap rules")
	if not (q and q.AtCap) then return end
	local function MkBase(n, max)
		return { N = n, GetBaseActive = function() return true end, GetUnitCount = function(b) return b.N end, GetMaxUnits = function() return max end }
	end
	local a = MkBase(1, 8)
	TW.ActiveBases = function() return { a } end
	TW.Gov = { MaxUnits = function() return 4 end }
	local live, queue = { 1 }, {}
	TW.Units.All = function() return live end
	TW.Vehicles = { Queue = queue }
	check(q.Used() == 1 and not q.AtCap(a, 1), "quota: one vehicle of four is not at the cap")
	queue[1], queue[2], queue[3] = {}, {}, {}
	check(q.Used() == 4 and q.AtCap(a, 1), "quota: queued pastes count toward the global cap")
	queue[1], queue[2], queue[3] = nil, nil, nil
	check(q.AtCap(MkBase(8, 8), 8), "quota: a base at its own cap is at cap")
	local src = io.open(root .. "lua/tw/sv_intel.lua"):read("*a")
	check(src:find("TW.Quota.AtCap", 1, true) ~= nil, "quota: the general's AtCap is the commander's (sv_intel uses TW.Quota.AtCap)")
	local cmd = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(cmd:find("Quota.AtCap(base, live + s.Pending)", 1, true) ~= nil and not cmd:find("function Cmd.CapNow", 1, true),
		"quota: the commander buys through the same check and keeps no copy of the rules")
	TW.ActiveBases, TW.Vehicles, TW.Gov, TW.Units.All = savedAB, savedV, savedGov, savedAll
end
