-- Trading a vehicle for squads (Commander.Reassign): a general whose purchase want is infantry while its base holds
-- every vehicle slot it may (so no war slot is free) hands back its cheapest calm vehicle no player is near, and always
-- keeps one vehicle (Quota.Victim with Keep). The freed slot becomes rifle squads (Inf.WarSlots), which also stops a
-- second trade until the want changes: no timer decides it.
return function(check, root)
	dofile(root .. "lua/tw/sv_quota.lua")
	local q = TW.Quota
	check(q.Victim ~= nil and q.TradeVictim == nil and q.TRADE_EVERY == nil, "inf trade: one victim rule, no trade timers")
	if not q.Victim then return end
	local function Price(e) return e.P end
	local far = function() return math.huge end
	local function Mk(p, calm) return { Alive = true, Entry = { P = p }, Pos = Vector(0, 0, 0), Target = not calm and {} or nil } end
	local mine = { Mk(400, true), Mk(150, true), Mk(300, false) }
	local now = 1000
	check(q.Victim(mine, now, Price, far, 1, nil, true) == mine[2], "inf trade: the cheapest calm vehicle goes")
	check(q.Victim({ mine[3], Mk(500, false) }, now, Price, far, 1, nil, true) == nil, "inf trade: never one in a fight")
	check(q.Victim({ mine[1] }, now, Price, far, 1, nil, true) == nil, "inf trade: the last vehicle stays")
	check(q.Victim(mine, now, Price, function() return 0 end, 1, nil, true) == nil, "inf trade: never one a player is near")
	local hold = q.HoldForSquads
	check(hold ~= nil and hold("INF", 100) and not hold("IFV", 100), "inf trade: an infantry want holds the money of a side that is not rich")
	check(hold ~= nil and not hold("INF", 2500) and not hold("INF", 400000), "inf trade: a side at the supply ceiling buys vehicles whatever the want")
	local savedCap = TW.CV.SupplyCap
	TW.CV.SupplyCap = { GetFloat = function() return 600 end }
	check(q.Rich and q.Rich() == 600 and not hold("INF", 600), "inf trade: a smaller treasury is full sooner, so idle money still buys")
	TW.CV.SupplyCap = savedCap
	local cmd = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(cmd:find("math.min(TW.CV.SupplyCap:GetFloat(), points + rate * dt)", 1, true) ~= nil, "scarcity: no source can bank more than tw_req_cap")
	local _, uses = cmd:gsub("Quota%.HoldForSquads", "")
	check(uses == 2, "inf trade: both the purchase brake and the trade use the one rule")
	check(cmd:find("Reassign(base, s, mine, now, r)", 1, true) ~= nil, "inf trade: the commander runs the slot rule each plan")
end
