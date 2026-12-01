-- The vehicle cap rules (review P1-5): one place decides whether a base may field another vehicle. The commander buys
-- through AtCap and the general's "waiting will not strengthen the army" reads the same AtCap, so the two can no longer
-- disagree. Used counts live vehicles plus queued pastes: a queued paste already holds its slot.
--
-- The global cap is split evenly: each active base fields at most its share, ceil(cap / active bases), never over its
-- own cap, and never a rival's unused slots (two sides on a cap of 6 field 3 each; the HUD shows n/3). A base over its
-- share (a base joined, or the cap fell) hands vehicles back.

TW.Quota = TW.Quota or {}
local Q = TW.Quota

--- The governor-scaled global vehicle cap.
function Q.GlobalCap() return TW.Gov and TW.Gov.MaxUnits() or TW.CV.MaxUnits:GetInt() end
--- The ceiling without the lag scale (tw_max_units after the map scale).
function Q.Ceiling() return TW.Gov and TW.Gov.CeilingUnits and TW.Gov.CeilingUnits() or TW.CV.MaxUnits:GetInt() end
--- Vehicles holding a slot of the global cap: live ones and queued pastes.
function Q.Used() return #TW.Units.All() + #TW.Vehicles.Queue end
function Q.Share(global, baseCount) return math.max(1, math.ceil(global / math.max(baseCount or 1, 1))) end

--- How many vehicles Base may field (what the HUD shows): its share of the global cap (all of it with one base), never
--- over its own cap; 0 when the global cap is 0.
function Q.CapNow(base)
	local global = Q.GlobalCap()
	if global <= 0 then return 0 end -- no vehicles at all: the share's floor of 1 must not hand one out
	return math.min(base:GetMaxUnits(), Q.Share(global, #TW.ActiveBases()))
end
--- Does Base field more than it may (Own: its live vehicles plus pending purchases)? Also returns what it may.
function Q.OverShare(base, own)
	local limit = Q.CapNow(base)
	return own > limit, limit
end
--- May Base not field another vehicle? Own counts its live vehicles plus purchases still pending.
function Q.AtCap(base, own) return own >= Q.CapNow(base) or Q.Used() >= Q.GlobalCap() end
--- How many vehicles stand over the ceiling (a lowered tw_max_units, a smaller war, a player's insert): the commander
--- hands that many back, calm ones first.
function Q.Excess() return Q.Used() - Q.Ceiling() end
--- Does Base hold at least as many vehicles as every other active base (the one to give one back)?
function Q.MostHeld(base)
	local mine = base:GetUnitCount()
	for _, other in ipairs(TW.ActiveBases()) do if other ~= base and other:GetUnitCount() > mine then return false end end
	return true
end

-- Giving a slot up (the commander's Reassign): the vehicle that goes is the cheapest calm one (no target and no standing
-- threat, Units.Threatened). Upgrades: a base at its cap with at least UPGRADE_RICH supply (about a minute of income short of the
-- 2500 ceiling, where income is lost) trades one for the best it can afford when that costs UPGRADE_GAIN times more.
Q.UPGRADE_RICH, Q.UPGRADE_GAIN = 1500, 1.5
function Q.Calm(unit, now)
	return not unit.Target and not TW.Units.Threatened(unit, now)
end
--- The vehicle to give up, or nil: not player-inserted, not on an errand (an arena fight, a drop run: generals leave those
--- alone), calm, no player nearer than sqrt(Far2) (Nearest2(pos) is the
--- squared distance), priced at most MaxP (PriceOf(entry); nil: any), cheapest first; with Keep,
--- never the last live vehicle.
function Q.Victim(mine, now, priceOf, nearestDistSqr, farDistSqr, maxPrice, keep)
	local alive, best, bestPrice = 0
	for _, unit in ipairs(mine) do
		if unit.Alive then
			alive = alive + 1
			if not unit.Inserted and not unit.Errand and Q.Calm(unit, now) then
				local price = unit.Entry and priceOf(unit.Entry) or 0
				if (not maxPrice or price <= maxPrice) and (not bestPrice or price < bestPrice) and unit.Pos and nearestDistSqr(unit.Pos) > farDistSqr then best, bestPrice = unit, price end
			end
		end
	end
	if not keep or alive >= 2 then return best end
end

--- The purchase options after an upgrade: only those costing at least Floor (the recycled vehicle's price x
--- UPGRADE_GAIN), so the freed slot is not spent on the same cheap type; all of them when none reach it.
function Q.UpgradeOptions(options, floor, priceOf)
	if not floor then return options end
	local kept = {}
	for _, e in ipairs(options) do if priceOf(e) >= floor then kept[#kept + 1] = e end end
	return #kept > 0 and kept or options
end
