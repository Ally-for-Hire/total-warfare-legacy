-- The vehicle cap rules (review P1-5): one place decides whether a base may field another vehicle. The commander buys
-- through AtCap and the general's "waiting will not strengthen the army" reads the same AtCap, so the two can no longer
-- disagree. Used counts live vehicles plus queued pastes: a queued paste already holds its slot.
--
-- The global cap is split evenly: each base that fields vehicles takes at most its share, ceil(cap / those bases), never over its
-- own cap, and never a rival's unused slots (two sides on a cap of 6 field 3 each; the HUD shows n/3). A base over its
-- share (a base joined, or the cap fell) hands vehicles back.

TW.Quota = TW.Quota or {}
local Q = TW.Quota

--- The governor-scaled global vehicle cap.
function Q.GlobalCap() return TW.Gov and TW.Gov.MaxUnits() or TW.CV.MaxUnits:GetInt() end
--- No vehicle can be bought: the cap is zero, or no mod that builds vehicles is installed (a provider registered with
--- Vehicles). A side that saves for one then holds that supply back from its squads for good.
function Q.NoVehicles()
	local providers, builders = TW.Providers, 0
	for _, def in ipairs(providers and providers.List or {}) do
		if def.Vehicles then
			if providers.Available(def.Name) then return Q.GlobalCap() <= 0 end
			builders = builders + 1
		end
	end
	return builders > 0 or Q.GlobalCap() <= 0
end
--- The ceiling without the lag scale (tw_max_units after the map scale).
function Q.Ceiling() return TW.Gov and TW.Gov.CeilingUnits and TW.Gov.CeilingUnits() or TW.CV.MaxUnits:GetInt() end
--- Slots of the global cap taken by a vehicle: live ones and queued pastes.
function Q.Filled() return #TW.Units.All() + #TW.Vehicles.Queue end
--- Filled slots plus those a waiting hunter has claimed (TWState.RivalSlot, sv_rival.lua): a claimed slot is not for sale.
function Q.Used()
	local used = Q.Filled()
	for _, base in ipairs(TW.ActiveBases()) do
		if base.TWState and base.TWState.RivalSlot then used = used + 1 end
	end
	return used
end
function Q.Share(global, baseCount) return math.max(1, math.ceil(global / math.max(baseCount or 1, 1))) end

--- How many vehicles Base may field (what the HUD shows): its share of the global cap (all of it with one base), never
--- over its own cap; 0 when the global cap is 0.
--- Active bases that may field vehicles: one whose faction has none (sh_factions.lua Vehicles = false) or whose own
--- limit is 0 takes no share of the cap (else a gun side fields only its part beside a side that can use none of its).
function Q.Fielding()
	local data, count = TW.FactionData, 0
	for _, base in ipairs(TW.ActiveBases()) do
		local faction = data and data.OfBase and data.OfBase(base)
		if not (faction and faction.Vehicles == false) and base:GetMaxUnits() > 0 then count = count + 1 end
	end
	return count
end
function Q.CapNow(base)
	local global = Q.GlobalCap()
	if global <= 0 then return 0 end -- no vehicles at all: the share's floor of 1 must not hand one out
	return math.min(base:GetMaxUnits(), Q.Share(global, Q.Fielding()))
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
-- threat, Units.Threatened). Upgrades: a base at its cap with at least UPGRADE_RICH supply (the income ceiling, where more is
-- lost; short of it a working vehicle is kept, not scrapped for part of its price) trades one for the best it can afford
-- when that costs UPGRADE_GAIN times more.
Q.UPGRADE_RICH, Q.UPGRADE_GAIN = 1000, 1.5
--- Supply from which money is idle: UPGRADE_RICH, or the treasury's own limit when that is lower.
function Q.Rich()
	local cap = TW.CV and TW.CV.SupplyCap
	return cap and math.min(Q.UPGRADE_RICH, cap:GetFloat()) or Q.UPGRADE_RICH
end

-- An infantry want leaves vehicle slots to squads, but only while supply is short of the income ceiling: past it the
-- money is idle, and a side sitting on it with one vehicle never finishes its war.
Q.SURPLUS = Q.UPGRADE_RICH
function Q.HoldForSquads(want, points) return want == "INF" and points < math.min(Q.SURPLUS, Q.Rich()) end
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

-- Fleet mix: a side's purchases are offered only from what
-- keeps its fleet mixed: no type over ROLE_SHARE of it, tanks and howitzers a small HEAVY share (times the doctrine's
-- taste, less on soft ground), and within a type the design fielded least.
Q.ROLE_SHARE, Q.HEAVY, Q.HEAVY_SOFT = 0.5, { MBT = 0.34, SPG = 0.25 }, 0.4
-- Soft: the share of the walking graph in or beside water, 0 at SOFT_FROM or less, 1 at SOFT_FULL (gm_marsh: 0.8).
Q.SOFT_FROM, Q.SOFT_FULL = 0.15, 0.6
local GROUND = { LT = 1.4, IFV = 1.2, Transport = 1.2, MBT = 0.6, SPG = 0.7 }
local SoftOf, SoftShare

--- How soft (wet) this map is, 0..1, from the walking graph (sv_nav.lua); 0 until it is read.
function Q.Soft()
	local nav = TW.Nav
	if not (nav and nav.ShoreN and (nav.Count or 0) > 0) then return 0 end
	if SoftOf ~= nav.ShoreN then
		local wet = 0
		for _ in pairs(nav.ShoreN) do wet = wet + 1 end
		for _ in pairs(nav.Water or {}) do wet = wet + 1 end
		SoftOf, SoftShare = nav.ShoreN, math.max(0, math.min(1, (wet / nav.Count - Q.SOFT_FROM) / (Q.SOFT_FULL - Q.SOFT_FROM)))
	end
	return SoftShare
end

--- What Base's army must not spend: the price of the vehicle it has none of yet or of the one it is saving for,
--- whichever is more (sv_commander.lua), and the works' share while a build waits (sv_colony.lua C.Fund).
function Q.Held(base)
	local state = base and base.TWState
	return state and math.max(state.VehicleReserve or 0, state.SavingFor or 0, state.RivalHold or 0) + (state.WorksFund or 0) or 0
end
--- What Base may spend on anything but squads (posts, forts, guns, strikes). Every AI spender asks this, not the purse:
--- nothing while a squad its short standing army could field at once waits (the army first); else the purse less what
--- is held and less the price of the squad the army still waits for (Inf.Owed). A buy of Cost that adds Gain a second
--- to income (a forward post) is judged by payback instead: what is held is not kept from it while paying Cost still
--- reaches the held amount no later on income less upkeep (Q.Wait, as the commander saves), and at all.
function Q.Free(base, cost, gain)
	local owed, ready = 0, false
	if TW.Infantry and TW.Infantry.Owed then owed, ready = TW.Infantry.Owed(base) end
	if ready then return 0 end
	local points, held = base:GetPoints() - owed, Q.Held(base)
	if cost then
		local income, upkeep = TW.BaseIncome and TW.BaseIncome(base) or 0, TW.BaseUpkeep and TW.BaseUpkeep(base) or 0
		local after = Q.Wait(held, points - cost, income + (gain or 0), upkeep)
		if after < math.huge and after <= Q.Wait(held, points, income, upkeep) then return points end
	end
	return points - held
end
--- What Base may spend on fort cover: as Free, but the vehicle it saves for is not kept from it (under threat a side digs
--- in before it saves for vehicles, sv_fort.lua F.Want); the Rival's hold and the works' share still are.
function Q.ForCover(base)
	local owed, ready = 0, false
	if TW.Infantry and TW.Infantry.Owed then owed, ready = TW.Infantry.Owed(base) end
	if ready then return 0 end
	local state = base.TWState
	return base:GetPoints() - owed - (state and (state.RivalHold or 0) + (state.WorksFund or 0) or 0)
end
--- What Base may spend on a vehicle: the purse less the works' share and less what it is saving for a hunter (sv_rival.lua).
function Q.ForVehicles(base)
	local state = base.TWState
	-- the hunter is saved for only while the side has a vehicle out or on its way: savings that empty the field take
	-- all the pressure off the player they are meant for
	local fielded = (base.GetUnitCount and base:GetUnitCount() or 0) + (state.Pending or 0)
	return base:GetPoints() - (state.WorksFund or 0) - (fielded > 0 and state.RivalHold or 0)
end
--- The reserve for a side fielding Own vehicles under a ceiling of Cap: its cheapest purchase while it has none, else 0.
function Q.FirstReserve(own, cap, prices)
	if own > 0 or cap <= 0 then return 0 end
	local cheapest
	for _, price in ipairs(prices) do if not cheapest or price < cheapest then cheapest = price end end
	return cheapest or 0
end

Q.SAVE_WITHIN = 240 -- seconds: four minutes of AAS-scale income (25 to 50 points a minute) is a player's horizon for a better vehicle
--- Seconds until Points reach Price on what Income leaves after Upkeep; math.huge when nothing is left over.
function Q.Wait(price, points, income, upkeep)
	local rate = income - upkeep
	return rate > 0 and math.max(price - points, 0) / rate or math.huge
end
--- True when Points will reach Price within SAVE_WITHIN s.
function Q.SaveFor(price, points, income, upkeep) return Q.Wait(price, points, income, upkeep) < Q.SAVE_WITHIN end
--- What a vehicle of Score is worth when it is had Wait s from now: its score for the rest of the horizon. A commander
--- waits for one only when that beats the best it can buy today, whatever it fields (an empty side loses by waiting too).
function Q.Worth(score, wait) return score * math.max(Q.SAVE_WITHIN - wait, 0) end

--- How much the ground wants Role: 1 on dry ground, light vehicles over heavy ones on soft.
function Q.GroundMult(role, soft) return 1 + (soft or 0) * ((GROUND[role] or 1) - 1) end

--- The options a side may buy from: Fielded is the entries it has now, RoleOf(entry) its type, MixOf(type) its doctrine's
--- taste. A type at its share is not offered; when every type offered is at its share (a roster of one type), all are.
function Q.Fleet(options, fielded, roleOf, mixOf, soft)
	local roles, same, size = {}, {}, #fielded + 1
	for _, entry in ipairs(fielded) do
		local role = roleOf(entry)
		roles[role] = (roles[role] or 0) + 1
		if entry.ID then same[entry.ID] = (same[entry.ID] or 0) + 1 end
	end
	local open = {}
	for _, entry in ipairs(options) do
		local role = roleOf(entry)
		local heavy = Q.HEAVY[role]
		local limit = heavy and math.floor(heavy * mixOf(role) * (1 - Q.HEAVY_SOFT * (soft or 0)) * size + 0.5) or math.ceil(Q.ROLE_SHARE * size)
		if (roles[role] or 0) < limit then open[#open + 1] = entry end
	end
	if #open == 0 then open = options end
	local least, kept = {}, {}
	for _, entry in ipairs(open) do
		local role = roleOf(entry)
		least[role] = math.min(least[role] or math.huge, same[entry.ID] or 0)
	end
	for _, entry in ipairs(open) do if (same[entry.ID] or 0) == least[roleOf(entry)] then kept[#kept + 1] = entry end end
	return kept
end

-- The purse book (BUILD_PLAN "Count the pieces"): every change of a base's points, summed by the mod file that made it
-- (base.TWPurse, shown by tw_debug_base). No spender has to report itself, so none can be left out.
local function Spender()
	for level = 3, 12 do
		local info = debug.getinfo(level, "S")
		if not info then break end
		local file = info.source:match("lua/tw/([%w_]+)%.lua$") or info.source:match("lua/entities/(tw_[%w_]+)/")
		if file and file ~= "sv_quota" then return file end
	end
	return "other"
end

function TW.Quota.Watch(base)
	base.TWPurse = {}
	base:NetworkVarNotify("Points", function(ent, _, old, new)
		local by = Spender()
		ent.TWPurse[by] = (ent.TWPurse[by] or 0) + (new - old)
	end)
end
