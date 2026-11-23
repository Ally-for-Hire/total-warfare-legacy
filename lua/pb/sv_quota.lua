-- The vehicle cap rules (review P1-5): one place decides whether a base may field another vehicle. The commander buys
-- through AtCap and the general's "waiting will not strengthen the army" reads the same AtCap, so the two can no longer
-- disagree. Used counts live vehicles plus queued pastes: a queued paste already holds its slot.
--
-- The global cap is shared: a base at or over its share, ceil(cap / active bases), takes no slot while another active
-- base is below its share (and below its own cap). Without this the first base to fill the cap held every slot for good
-- (live, gm_construct: four dormant vehicles on one side, none on the other, for 27+ minutes).

PB.Quota = PB.Quota or {}
local Q = PB.Quota

--- The governor-scaled global vehicle cap.
function Q.GlobalCap() return PB.Gov and PB.Gov.MaxUnits() or PB.CV.MaxUnits:GetInt() end
--- Vehicles holding a slot of the global cap: live ones and queued pastes.
function Q.Used() return #PB.Units.All() + #PB.Vehicles.Queue end
function Q.Share(global, nb) return math.max(1, math.ceil(global / math.max(nb or 1, 1))) end
--- Another active base below min(Share, its own cap), or nil. Slots a base turned into rifle squads (Inf.WarSlots,
--- PBState.FreeSlots) and purchases it is already pasting (PBState.Pending) are its share in use, not missing.
function Q.Starved(base, share)
	for _, b in ipairs(PB.ActiveBases()) do
		local st = b.PBState
		local used = b:GetUnitCount() + (st and (st.FreeSlots or 0) + (st.Pending or 0) or 0)
		if b ~= base and b:GetBaseActive() and used < math.min(share, b:GetMaxUnits()) then return b end
	end
end
-- The hot zone's holder (sv_war.lua) may field HOT_SLOTS vehicles over its own cap, its fair share and the global cap
-- (scratch sim, 96 seeds: wars closer, mean end zone margin 2.02 -> 1.58): a prize a full cap does not block.
Q.HOT_SLOTS = 1
function Q.HotBonus(base)
	local w = PB.War
	local z = w and w.Hot
	return z and z.IsValid and z:IsValid() and z.GetOwnerBase and z:GetOwnerBase() == base and Q.HOT_SLOTS or 0
end

--- Is Base held back by the fair share (at or over it while a rival is starved)? Also returns the share.
function Q.OverShare(base, own)
	own = own - Q.HotBonus(base)
	local nb = #PB.ActiveBases()
	if nb < 2 then return false end
	local share = Q.Share(Q.GlobalCap(), nb)
	return own >= share and Q.Starved(base, share) ~= nil, share
end
--- May Base not field another vehicle? Own counts its live vehicles plus purchases still pending.
function Q.AtCap(base, own)
	local bonus = Q.HotBonus(base)
	return own - bonus >= base:GetMaxUnits() or Q.Used() - bonus >= Q.GlobalCap() or Q.OverShare(base, own) or false
end

-- Giving a slot up (the commander's Reassign): the vehicle that goes is the least useful one, asleep first, else the
-- cheapest calm one (asleep, or no target and no standing threat, Units.Threatened: live, war units are
-- rarely asleep). Upgrades: a base at its cap with at least UPGRADE_RICH supply (about a minute of income short of the
-- 2500 ceiling, where income is lost) trades one for the best it can afford when that costs UPGRADE_GAIN times more.
Q.UPGRADE_RICH, Q.UPGRADE_GAIN = 1500, 1.5
function Q.Calm(u, now)
	return u.Dormant or not u.Target and not PB.Units.Threatened(u, now)
end
--- The vehicle to give up, or nil: not player-inserted, calm, no player nearer than sqrt(Far2) (Nearest2(pos) is the
--- squared distance), priced at most MaxP (PriceOf(entry); nil: any), asleep before awake, then cheapest; with Keep,
--- never the last live vehicle.
function Q.Victim(mine, now, priceOf, nearest2, far2, maxP, keep)
	local alive, best, bestP = 0
	for _, u in ipairs(mine) do
		if u.Alive then
			alive = alive + 1
			if not u.Inserted and Q.Calm(u, now) then
				local p = u.Entry and priceOf(u.Entry) or 0
				local rank = u.Dormant and p - 1e6 or p
				if (not maxP or p <= maxP) and (not bestP or rank < bestP) and nearest2(u.Pos) > far2 then best, bestP = u, rank end
			end
		end
	end
	if not keep or alive >= 2 then return best end
end

--- Is a vehicle slot of a base holding Own vehicles its own to refill (within its fair share of Global among Nb active
--- bases, plus Bonus hot zone slots)? A base over that hands slots back instead (Reassign): an upgrade there gives the
--- slot to a rival.
function Q.OwnSlot(own, global, nb, bonus) return (nb or 1) < 2 or own - (bonus or 0) <= Q.Share(global, nb) end

--- The purchase options after an upgrade: only those costing at least Floor (the recycled vehicle's price x
--- UPGRADE_GAIN), so the freed slot is not spent on the same cheap type; all of them when none reach it.
function Q.UpgradeOptions(options, floor, priceOf)
	if not floor then return options end
	local kept = {}
	for _, e in ipairs(options) do if priceOf(e) >= floor then kept[#kept + 1] = e end end
	return #kept > 0 and kept or options
end

--- How many vehicles Base may field now (what the HUD shows, not the base's paper cap): its own cap, what the global
--- cap leaves after the other bases' vehicles, held to its fair share while a rival is short of its own.
function Q.CapNow(base, own)
	local global = Q.GlobalCap()
	if global <= 0 then return 0 end -- no vehicles at all: the fair share's floor of 1 must not hand one out
	local bonus = Q.HotBonus(base)
	if bonus > 0 then return Q.CapNow0(base, own - bonus, global) + bonus end
	return Q.CapNow0(base, own, global)
end
--- CapNow without the hot zone slot.
function Q.CapNow0(base, own, global)
	local eff = math.min(base:GetMaxUnits(), math.max(own, global - (Q.Used() - own)))
	local nb = #PB.ActiveBases()
	if nb > 1 then
		local share = Q.Share(global, nb)
		if own < share then eff = math.max(eff, math.min(base:GetMaxUnits(), share)) -- owed its share: rivals hand slots back
		elseif Q.Starved(base, share) then eff = math.min(eff, math.max(own, share)) end
	end
	return math.max(0, eff)
end
