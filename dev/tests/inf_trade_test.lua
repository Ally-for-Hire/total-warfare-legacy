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
	local cmd = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(cmd:find("Reassign(base, s, mine, now, r)", 1, true) ~= nil, "inf trade: the commander runs the slot rule each plan")
end
