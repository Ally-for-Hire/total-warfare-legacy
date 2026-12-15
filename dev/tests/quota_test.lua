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
	a.TWState = { RivalSlot = true }
	queue[1], queue[2] = {}, {}
	check(q.Filled and q.Filled() == 3 and q.Used() == 4 and q.AtCap(a, 1), "quota: a waiting hunter's claim takes the next free slot from other spenders")
	queue[1], queue[2], a.TWState = nil, nil, nil
	local src = io.open(root .. "lua/tw/sv_intel.lua"):read("*a")
	check(src:find("TW.Quota.AtCap", 1, true) ~= nil, "quota: the general's AtCap is the commander's (sv_intel uses TW.Quota.AtCap)")
	local fielded = 1
	local saving = { TWState = { WorksFund = 20, RivalHold = 168 }, GetPoints = function() return 200 end, GetUnitCount = function() return fielded end }
	check(q.ForVehicles and q.ForVehicles(saving) == 12, "quota: vehicle buying leaves the works' share and the hunter's savings alone")
	fielded = 0
	check(q.ForVehicles(saving) == 180, "quota: a side with no vehicle on the field buys one before it saves for a hunter")
	saving.TWState.Pending = 1
	check(q.ForVehicles(saving) == 12, "quota: one already on its way counts as fielded")
	saving.TWState.Pending, fielded = nil, 1
	saving.TWState = {}
	check(q.ForVehicles and q.ForVehicles(saving) == 200, "quota: with nothing held, the whole purse buys vehicles")
	local cmd = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(select(2, cmd:gsub("Quota%.ForVehicles%(base%)", "")) == 2, "quota: the commander's purchase and its upgrade both ask that rule")
	check(cmd:find("Quota.AtCap(base, live + s.Pending)", 1, true) ~= nil and not cmd:find("function Cmd.CapNow", 1, true),
		"quota: the commander buys through the same check and keeps no copy of the rules")
	TW.ActiveBases, TW.Vehicles, TW.Gov, TW.Units.All = savedAB, savedV, savedGov, savedAll
end
