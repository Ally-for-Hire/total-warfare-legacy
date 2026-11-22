-- Upgrades (sv_quota.lua, sv_commander.lua): a base at its cap sitting on near-ceiling supply (live: 1809 and rising for
-- 140 s at a fair share of 2) hands back its cheapest calm vehicle (asleep, or no target and not shot at or threatened
-- for UPGRADE_CALM s: live, war units are rarely asleep) no player is near when the best it can afford
-- costs UPGRADE_GAIN times more; the freed slot buys the better one, so surplus supply is not wasted.
return function(check, root)
	local q = PB.Quota
	check(type(q.Victim) == "function" and q.UPGRADE_RICH and q.UPGRADE_GAIN and q.UpgradeVictim == nil, "upgrade: one victim rule, Quota.Victim")
	if type(q.Victim) ~= "function" then return end
	local now = 1000
	local function u(price, calm) return { Alive = true, Dormant = false, ThreatTime = calm and 0 or now - 2, Pos = Vector(0, 0, 0),
		ThreatPt = Vector(100, 0, 0), ThreatSpot = Vector(0, 0, 0), ThreatBy = false, Entry = { P = price } } end
	local mine = { u(150, false), u(400, true), u(200, true) }
	local function price(e) return e.P end
	local far, near = function() return 1e12 end, function() return 1 end
	check(q.Victim(mine, now, price, far, 9e6, 600 / q.UPGRADE_GAIN) == mine[3], "upgrade: the cheapest calm vehicle goes, not one under threat")
	mine[1].ThreatTime, mine[1].Dormant = now - 2, true
	check(q.Victim(mine, now, price, far, 9e6, 600 / q.UPGRADE_GAIN) == mine[1], "upgrade: an asleep vehicle is calm")
	mine[1].Dormant, mine[3].Target = false, {}
	check(q.Victim(mine, now, price, far, 9e6, 600 / q.UPGRADE_GAIN) == mine[2], "upgrade: never one with a target")
	mine[3].Target = nil
	check(q.Victim(mine, now, price, far, 9e6, 250 / q.UPGRADE_GAIN) == nil, "upgrade: none unless the better one costs UPGRADE_GAIN times more")
	check(q.Victim(mine, now, price, near, 9e6, 600 / q.UPGRADE_GAIN) == nil, "upgrade: never one a player is near")
	mine[3].Inserted = true
	check(q.Victim(mine, now, price, far, 9e6, 600 / q.UPGRADE_GAIN) == mine[2], "upgrade: never a player-inserted vehicle")
	local f = io.open(root .. "lua/pb/sv_commander.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("Reassign(base, s, mine, now, r)", 1, true) ~= nil and not s:find("UPGRADE_EVERY", 1, true), "upgrade: one slot rule with yield and trade, on no timer")
	check(type(q.OwnSlot) == "function" and q.OwnSlot(2, 4, 2) and not q.OwnSlot(3, 4, 2) and q.OwnSlot(5, 4, 1),
		"upgrade: only a slot within the fair share is the base's own (live: one over its share upgraded and the rival took the slot)")
	check(q.OwnSlot(3, 4, 2, 1) and not q.OwnSlot(4, 4, 2, 1),
		"upgrade: the hot zone's extra slot is the holder's own (live: Crimson held 3 of a share of 2 at 2500 supply, never upgraded)")
	check(s:find("Quota.OwnSlot(#mine, Quota.GlobalCap(), #PB.ActiveBases(), Quota.HotBonus(base))", 1, true) ~= nil, "upgrade: the commander upgrades only its own slot")
	check(type(q.UpgradeOptions) == "function", "upgrade: Quota.UpgradeOptions exists")
	if type(q.UpgradeOptions) ~= "function" then return end
	local opts = { { P = 150 }, { P = 300 }, { P = 450 } }
	local kept = q.UpgradeOptions(opts, 300, price)
	check(#kept == 2 and kept[1].P == 300 and kept[2].P == 450, "upgrade: the next purchase after one costs at least the floor")
	check(q.UpgradeOptions(opts, 900, price) == opts and q.UpgradeOptions(opts, nil, price) == opts, "upgrade: the roster stays whole when nothing reaches the floor")
	check(s:find("Quota.UpgradeOptions(Roster(base), s.UpgradeMin, V.Price)", 1, true) ~= nil, "upgrade: Produce honours the floor")
end
