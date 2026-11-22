-- Upgrades (sv_quota.lua, sv_commander.lua): a base at its cap sitting on near-ceiling supply (live: 1809 and rising for
-- 140 s at a fair share of 2) hands back its cheapest dormant vehicle no player is near when the best it can afford
-- costs UPGRADE_GAIN times more; the freed slot buys the better one, so surplus supply is not wasted.
return function(check, root)
	local q = PB.Quota
	check(type(q.UpgradeVictim) == "function" and q.UPGRADE_RICH and q.UPGRADE_GAIN, "upgrade: Quota.UpgradeVictim exists")
	if type(q.UpgradeVictim) ~= "function" then return end
	local function u(price, dormant) return { Alive = true, Dormant = dormant, Pos = { x = 0, y = 0, z = 0 }, Entry = { P = price } } end
	local mine = { u(150, false), u(400, true), u(200, true) }
	local function price(e) return e.P end
	local far, near = function() return 1e12 end, function() return 1 end
	check(q.UpgradeVictim(mine, 600, price, far, 9e6) == mine[3], "upgrade: the cheapest dormant vehicle goes")
	check(q.UpgradeVictim(mine, 250, price, far, 9e6) == nil, "upgrade: none unless the better one costs UPGRADE_GAIN times more")
	check(q.UpgradeVictim(mine, 600, price, near, 9e6) == nil, "upgrade: never one a player is near")
	mine[3].Inserted = true
	check(q.UpgradeVictim(mine, 600, price, far, 9e6) == mine[2], "upgrade: never a player-inserted vehicle")
	local f = io.open(root .. "lua/pb/sv_commander.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("Upgrade(base, s, mine, now)", 1, true) ~= nil, "upgrade: the commander runs it with Yield")
	check(type(q.UpgradeOptions) == "function", "upgrade: Quota.UpgradeOptions exists")
	if type(q.UpgradeOptions) ~= "function" then return end
	local opts = { { P = 150 }, { P = 300 }, { P = 450 } }
	local kept = q.UpgradeOptions(opts, 300, price)
	check(#kept == 2 and kept[1].P == 300 and kept[2].P == 450, "upgrade: the next purchase after one costs at least the floor")
	check(q.UpgradeOptions(opts, 900, price) == opts and q.UpgradeOptions(opts, nil, price) == opts, "upgrade: the roster stays whole when nothing reaches the floor")
	check(s:find("Quota.UpgradeOptions(Roster(base), s.UpgradeMin, V.Price)", 1, true) ~= nil, "upgrade: Produce honours the floor")
end
