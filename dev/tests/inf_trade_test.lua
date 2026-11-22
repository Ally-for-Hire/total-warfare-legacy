-- Trading a vehicle for squads: a general whose purchase want is infantry while its base holds every vehicle slot it
-- may (so no war slot is free) hands back its cheapest calm vehicle no player is near, once the want has lasted
-- Q.TRADE_AFTER s, and always keeps one vehicle. The freed slot becomes rifle squads (Inf.WarSlots).
return function(check, root)
	dofile(root .. "lua/pb/sv_quota.lua")
	local q = PB.Quota
	check(q.TradeVictim ~= nil and q.TRADE_AFTER and q.TRADE_EVERY, "inf trade: Quota.TradeVictim and its timings exist")
	if not q.TradeVictim then return end
	local function Price(e) return e.P end
	local far = function() return math.huge end
	local function Mk(p, calm) return { Alive = true, Entry = { P = p }, Pos = Vector(0, 0, 0), Target = not calm and {} or nil } end
	local mine = { Mk(400, true), Mk(150, true), Mk(300, false) }
	local now = 1000
	check(q.TradeVictim(mine, nil, now, Price, far, 1) == nil, "inf trade: none while the general does not want infantry")
	check(q.TradeVictim(mine, now - 5, now, Price, far, 1) == nil, "inf trade: none before the want has lasted TRADE_AFTER s")
	local since = now - q.TRADE_AFTER
	check(q.TradeVictim(mine, since, now, Price, far, 1) == mine[2], "inf trade: the cheapest calm vehicle goes")
	check(q.TradeVictim({ mine[3] }, since, now, Price, far, 1) == nil, "inf trade: never one in a fight")
	check(q.TradeVictim({ mine[1] }, since, now, Price, far, 1) == nil, "inf trade: the last vehicle stays")
	check(q.TradeVictim(mine, since, now, Price, function() return 0 end, 1) == nil, "inf trade: never one a player is near")
	local cmd = io.open(root .. "lua/pb/sv_commander.lua"):read("*a")
	check(cmd:find("Trade(base, s, mine, now, r)", 1, true) ~= nil, "inf trade: the commander runs the trade each plan")
end
