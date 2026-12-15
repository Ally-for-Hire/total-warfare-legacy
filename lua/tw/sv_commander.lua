-- Per-base strategic AI: income, the general's plan (sv_general.lua, dev/docs/GENERAL.md) turned into unit orders, and
-- vehicle selection from the general's composition request. Event-driven replans plus a slow periodic pass.

TW.Commander = TW.Commander or {}
local Cmd = TW.Commander
local SELF_DEATH_WINDOW = 10 -- s after activation
local Units, V = TW.Units, TW.Vehicles

local PLAN_EVERY = 4

-- How well a vehicle of type `Have` substitutes for a wanted type (rows = wanted).
Cmd.Buy = Cmd.Buy or TW.Adapt.New({ Name = "vehicle purchase" })
TW.Adapt.PersistSelector("Buy", function() return Cmd.Buy end)

local AFFINITY = {
	LT        = { LT = 1, Transport = 0.75, IFV = 0.7, AA = 0.4, MBT = 0.35, SPG = 0.15 },
	Transport = { Transport = 1, LT = 0.85, IFV = 0.7, AA = 0.3, MBT = 0.2, SPG = 0.1 },
	IFV       = { IFV = 1, LT = 0.7, MBT = 0.6, AA = 0.55, Transport = 0.4, SPG = 0.3 },
	MBT       = { MBT = 1, LT = 0.55, IFV = 0.5, SPG = 0.45, AA = 0.3, Transport = 0.1 },
	SPG       = { SPG = 1, MBT = 0.7, LT = 0.35, IFV = 0.35, AA = 0.25, Transport = 0.05 },
	AA        = { AA = 1, IFV = 0.7, LT = 0.5, MBT = 0.4, Transport = 0.3, SPG = 0.2 },
}

local function State(base)
	local state = base.TWState
	state.Pending = state.Pending or 0
	state.ReplanAt = state.ReplanAt or 0
	return state
end

function Cmd.Replan(base)
	if IsValid(base) and base.TWState then base.TWState.ReplanAt = 0 end
end

local function ReplanAll() for _, base in ipairs(TW.ActiveBases()) do Cmd.Replan(base) end end
hook.Add("TW_RegionTaken", "TW_Cmd", ReplanAll) -- sv_regions.lua
hook.Add("TW_UnitDied", "TW_Cmd", function(unit) Cmd.Replan(unit.Base) end)
hook.Add("TW_UnitReady", "TW_Cmd", function(unit) Cmd.Replan(unit.Base) end)

-- Production --------------------------------------------------------------------------------------

--- True when this vehicle type's own brain record (sv_brain.lua, saved per map) shows it almost never reaches its goals
--- here: at least 6 reach attempts and under 15 % success. Such a type is not bought while better ones exist.
local function PoorMover(entry)
	local rec = TW.Brain and TW.Brain.Store and TW.Brain.Store["veh:" .. tostring(entry.ID or entry.Name)]
	local reach = rec and rec.reach
	if not reach then return false end
	local tries, wins = 0, 0
	for _, record in pairs(reach) do tries, wins = tries + (record.Tries or 0), wins + (record.Wins or 0) end
	return tries >= 6 and wins / tries < 0.15
end

-- A base with no roster of its own fields its faction's vehicles, read live (cached FACTION_ROSTER_EVERY s): a base made or
-- loaded before the library was seeded (the foundry's works, the bundled packs) must not fall back to every vehicle.
local FACTION_ROSTER_EVERY = 30
local function FactionRoster(base)
	local state, now = base.TWState, CurTime()
	if state.FactionRosterAt and now - state.FactionRosterAt < FACTION_ROSTER_EVERY then return state.FactionRoster end
	local faction = TW.FactionData and TW.FactionData.OfBase(base)
	state.FactionRoster, state.FactionRosterAt = faction and TW.Providers and TW.Providers.Roster(faction) or nil, now
	return state.FactionRoster
end

local function Roster(base)
	local out = {}
	local allowed = base.TWState.Roster
	if hook and hook.Run and hook.Run("TW_StaleRoster", base, allowed) then
		allowed, base.TWState.Roster = {}, {} -- a saved list its faction no longer fields: the faction's own now
	end
	-- A faction that fields no vehicles (Vehicles = false: the creature hordes) buys none unless its base was given a
	-- roster of its own; starved, its slots go to squads (Inf.WarSlots).
	if next(allowed) == nil then
		local faction = TW.FactionData and TW.FactionData.OfBase(base)
		if faction and faction.Vehicles == false then return out, true end
		allowed = FactionRoster(base) or allowed
	end
	local restricted = next(allowed) ~= nil
	local general = base.TWState.General
	local doctrine = general and general.Doctrine
	for id, entry in pairs(V.Library) do
		-- A design (sv_arsenal.lua) is one doctrine's edit of a chassis: only that doctrine's general buys it, and only
		-- where the chassis itself may be bought.
		local key, chassis = id, entry
		if entry.Designed then key, chassis = entry.Chassis, entry.Doctrine == doctrine and V.Library[entry.Chassis] or nil end
		-- A faction's own vehicles (its roster) are bought even when switched off in the vehicle menu: naming them is the
		-- choice. Ones TW cannot drive (Unsupported) stay out.
		local chosen = chassis and restricted and allowed[key] and not chassis.Unsupported
		-- Generated works belong to their faction (its roster names them): a base without a roster never fields another
		-- side's (a horde fielding Civil Protection tanks); with nothing else to buy its slots become squads.
		if chassis and chassis.Generated and not restricted then chassis = nil end
		if chassis and (chassis.Enabled or chosen) and not entry.Error and not entry.Paper and not V.Immobile(entry) and not PoorMover(entry) and not Units.Struck(entry) and entry.Mobility ~= "Aircraft" and V.Role(entry) ~= "Logistics" and (not restricted or allowed[key]) then out[#out + 1] = entry end -- logistics vehicles carry supply, they are not bought to fight
	end
	-- The doctrine's design stands in for its chassis: the general fields its own edit, not the stock vehicle.
	local designed = {}
	for _, entry in ipairs(out) do if entry.Designed then designed[entry.Chassis] = true end end
	if next(designed) then
		for i = #out, 1, -1 do if not out[i].Designed and designed[out[i].ID] then table.remove(out, i) end end
	end
	-- Entries with an error from an earlier attempt get another chance only when nothing else exists; a struck type
	-- (never moved or wedged twice here) does not: its slots go to infantry (Inf.WarSlots). Second result: no usable type.
	local starved = #out == 0
	if starved then
		for id, entry in pairs(V.Library) do
			if not entry.Designed and (entry.Enabled or restricted and allowed[id] and not entry.Unsupported) and not V.Immobile(entry) and not Units.Struck(entry) and entry.Mobility ~= "Aircraft" and (not restricted or allowed[id]) then out[#out + 1] = entry end
		end
	end
	return out, starved
end
Cmd.Roster = Roster

-- A slot's most valuable use ---------------------------------------------------------------------------------------
-- The cap rules live in sv_quota.lua. A base holding every slot it may gives one back (Quota.Victim: asleep first, else
-- its cheapest calm vehicle, never one a player is near; recycled with the usual refund) when it holds more than its
-- share (one a plan, until it is back to its share), to squads while its general wants infantry (the last vehicle stays;
-- the freed slot becomes a war slot), or to a vehicle UPGRADE_GAIN times better while supply piles up (the next purchase
-- costs at least that much: s.UpgradeMin). A freed slot of its own gates the next: nothing goes again until it is
-- filled, so no timer is needed.
if not (TW.Quota and TW.Quota.SaveFor) and include then include("tw/sv_quota.lua") end -- hot reload: the cap rules load first
local Quota = TW.Quota
local FAR2 = 3000 * 3000
local STAT = { yield = "Yielded", trade = "Traded", upgrade = "Upgrades" }

-- What Base may buy now: its roster narrowed to what keeps the vehicles it has (units, from index From) mixed.
local function Mixed(base, units, from)
	local fielded, profile = {}, TW.Doctrine and TW.Doctrine.Of(base)
	for i = from or 1, #units do fielded[#fielded + 1] = units[i].Entry end
	return Quota.Fleet(Roster(base), fielded, V.Role, function(role) return TW.Doctrine.MixOf(profile, role) end, Quota.Soft())
end

local function Reassign(base, s, mine, now, r)
	if Quota.Excess() > 0 and #mine > 0 and Quota.MostHeld(base) then -- more vehicles than tw_max_units allows
		local victim = Quota.Victim(mine, now, V.Price, Units.NearestHuman2, FAR2, nil, true)
		if victim then
			TW.Print(string.format("[TW] %s: hands back %s (over the vehicle limit)", base:GetFactionName(), tostring(victim.Entry and victim.Entry.Name or "a vehicle")))
			victim:Recycle()
		end
		return
	end
	if s.Pending > 0 or not Quota.AtCap(base, #mine) then return end
	local over, share = Quota.OverShare(base, #mine)
	local why, maxP, keep, top
	if over then why = "yield" -- over its share: the slot is a rival's
	elseif r and Quota.HoldForSquads(r.Want, base:GetPoints()) and (s.FreeSlots or 0) == 0 then why, keep = "trade", true
	else
		local points = Quota.ForVehicles(base)
		if points < Quota.Rich() then return end
		top = 0
		for _, entry in ipairs(Mixed(base, mine, 2)) do local price = V.Price(entry) if price <= points and price > top then top = price end end
		why, maxP = "upgrade", top / Quota.UPGRADE_GAIN
	end
	local victim = Quota.Victim(mine, now, V.Price, Units.NearestHuman2, FAR2, maxP, keep)
	if not victim then return end
	s.Stats[STAT[why]] = (s.Stats[STAT[why]] or 0) + 1
	local name = tostring(victim.Entry and victim.Entry.Name or "a vehicle")
	if why == "upgrade" then
		s.UpgradeMin = V.Price(victim.Entry) * Quota.UPGRADE_GAIN
		TW.Print(string.format("[TW] %s: upgrades %s (%d) for one up to %d (supply %d at the cap)", base:GetFactionName(), name, V.Price(victim.Entry), top, base:GetPoints()))
	elseif why == "trade" then TW.Print(string.format("[TW] %s: trades %s for rifle squads", base:GetFactionName(), name))
	else print(string.format("[TW] %s: hands back a unit slot (%d over its share of %d)", base:GetFactionName(), #mine - share, share)) end
	victim:Recycle()
end
Cmd.Reassign = Reassign

--- How well a purchase did (0-1, ARSENAL.md A3): points it destroyed against its own price, blended with how long it
--- lived so a quiet survivor is not zero. Twice its price destroyed, or 3 minutes alive with no kills, are the two ends.
function Cmd.PurchaseOutcome(life, killedCost, price)
	return math.min(1, 0.4 * math.min(life / 180, 1) + 0.6 * math.min(1, killedCost / math.max(price, 1) / 2))
end

local function Produce(base, s, focus, live, now, r)
	-- s.ProduceWhy: why the last pass bought nothing (tw_debug_base), nil after a purchase.
	base.TWState.SavingFor = nil -- decided afresh every pass: what it saves for, held from other spenders (Quota.Held)
	if not TW.Nav.Ready then s.ProduceWhy = "no nav yet" return end
	if #player.GetHumans() < TW.CV.MinPlayers:GetInt() then s.ProduceWhy = "too few players" return end
	if Quota.AtCap(base, live + s.Pending) then s.ProduceWhy = "at its vehicle share" return end -- its share (own cap, global cap)
	if s.Pending > 0 then s.ProduceWhy = "one already queued" return end -- one in the pipe at a time per base

	-- The general spends this slot on squads (commander loop: s.FreeSlots), once the base fields a vehicle: an infantry want
	-- never leaves a side with no arsenal at all (two infantry sides would otherwise answer each other with infantry forever).
	if r and live >= 1 and Quota.HoldForSquads(r.Want, base:GetPoints()) then s.ProduceWhy = "general wants infantry" return end
	local options = Quota.UpgradeOptions(Mixed(base, Units.ForBase(base)), s.UpgradeMin, V.Price)
	if #options == 0 then
		local tally, allowed = {}, base.TWState.Roster
		local restricted = next(allowed) ~= nil
		for id, entry in pairs(V.Library) do
			local why = entry.Designed and "another doctrine's design" or restricted and not allowed[id] and "not its faction's"
				or not restricted and entry.Generated and "another faction's works" or entry.Unsupported and "unsupported" or not entry.Enabled and not restricted and "disabled" or entry.Error and "errored"
				or entry.Paper and "paper" or V.Immobile(entry) and "immobile" or PoorMover(entry) and "poor mover" or Units.Struck(entry) and "struck"
				or entry.Mobility == "Aircraft" and "aircraft" or s.UpgradeMin and "below the upgrade floor" or "?"
			tally[why] = (tally[why] or 0) + 1
		end
		local parts = {}
		for why, count in pairs(tally) do parts[#parts + 1] = why .. " " .. count end
		table.sort(parts)
		s.ProduceWhy = "nothing in its roster (" .. table.concat(parts, ", ") .. ")"
		return
	end

	local want = r and AFFINITY[r.Want] and r.Want or "IFV" -- the general asks for a counter (none without a roster)
	local works = base.TWState.WorksFund
	local points = Quota.ForVehicles(base)
	local profile = TW.Doctrine and TW.Doctrine.Of(base) -- its doctrine's army mix (sh_doctrine.lua)
	local soft = Quota.Soft()
	local function Fit(entry)
		local role = V.Role(entry)
		return (AFFINITY[want][role] or 0.3) * TW.Doctrine.MixOf(profile, role) * Quota.GroundMult(role, soft)
	end
	local income, upkeep = TW.BaseIncome(base), TW.BaseUpkeep and TW.BaseUpkeep(base) or 0
	if works then income = income / 2 end -- while a build waits, saving fills at half the pace
	local best, bestScore, dream, dreamWorth = nil, 0, nil, 0
	for _, entry in ipairs(options) do
		local score = Fit(entry) * math.sqrt(V.Power(entry))
		local price = V.Price(entry)
		if price <= points then
			if score > bestScore then best, bestScore = entry, score end
		else
			local worth = Quota.Worth(score, Quota.Wait(price, points, income, upkeep))
			if worth > dreamWorth then dream, dreamWorth = entry, worth end
		end
	end

	-- Save by judgement: wait for the one that is worth more than the best buy today, counting the wait (Quota.Worth).
	if dream and dreamWorth > Quota.Worth(bestScore, 0) then
		base.TWState.SavingFor = V.Price(dream)
		s.ProduceWhy = "saving for " .. tostring(dream.Name)
		return
	end
	if not best then s.ProduceWhy = "cannot afford any" return end
	s.ProduceWhy = nil

	-- Adaptive purchase: among everything affordable, pick by what has worked for this role (the Score is the prior).
	-- The general's doctrine adds its taste and learns in its own context (ARSENAL.md stage 0); standard keeps the shared one.
	local doctrine = s.General and s.General.Doctrine or "standard"
	local taste = TW.General and TW.General.Taste and TW.General.Taste[doctrine]
	local cands, feats, maxes = {}, {}, {}
	for _, entry in ipairs(options) do
		if V.Price(entry) <= points then
			local p = entry.Profile
			local f = { Cost = V.Price(entry), PW = p and p.Mass > 0 and p.Power / (p.Mass / 1000) or nil,
				Caliber = p and p.Caliber > 0 and p.Caliber or nil, MuzzleVel = p and p.MuzzleVel > 0 and p.MuzzleVel or nil }
			for name, value in pairs(f) do maxes[name] = math.max(maxes[name] or 0, value) end
			feats[#feats + 1] = f
			cands[#cands + 1] = { Key = entry.ID, Prior = 0.8 * Fit(entry) * math.sqrt(V.Power(entry)) / math.max(bestScore, 1e-6), Entry = entry }
		end
	end
	for i, cand in ipairs(cands) do
		local like = taste and TW.General.TasteScore(taste, feats[i], maxes) or 1
		cand.Prior = math.Clamp((0.15 + cand.Prior) * like, 0.15, 0.95)
	end
	local buyCtx = "role:" .. want .. (taste and ("|d:" .. doctrine) or "")
	local pick = Cmd.Buy:Choose(buyCtx, cands)
	if pick then
		for _, cand in ipairs(cands) do if cand.Key == pick then best = cand.Entry break end end
	end

	local price = V.Price(best)
	s.UpgradeMin = nil
	base:SetPoints(base:GetPoints() - price)
	s.Pending = s.Pending + 1

	-- Face the general's objective (else its rally zone).
	local yaw = base:GetAngles().y
	if IsValid(focus) then yaw = (focus:GetPos() - base:GetPos()):Angle().y end

	V.Enqueue({
		Base = base, Entry = best, Yaw = yaw,
		OnSpawned = function(items, controllers)
			s.Pending = math.max(0, s.Pending - 1)
			s.Stats.Spawned = s.Stats.Spawned + 1
			s.LastError = nil -- a success clears the last failure, so the base no longer reports a stale one
			local unit = Units.Create(base, best, items, controllers)
			if unit then unit.BuyCtx, unit.BuyPlan, unit.BuyCls = buyCtx, r and r.Plan, r and r.WantCls end
		end,
		OnFail = function(err)
			s.Pending = math.max(0, s.Pending - 1)
			if IsValid(base) then base:SetPoints(base:GetPoints() + price) end
			s.LastError = err
			s.BackoffUntil = CurTime() + 15
			if TW.Notify then TW.Notify("[" .. base:GetFactionName() .. "] spawn failed: " .. tostring(err), Color(255, 120, 80), true) end
		end,
	})
end

-- The general ------------------------------------------------------------------------------------

Cmd.Produce = Produce

local function RolesOf(base)
	local out, seen = {}, {}
	for _, entry in ipairs(Roster(base)) do
		local role = V.Role(entry)
		if not seen[role] then seen[role] = true out[#out + 1] = role end
	end
	-- Infantry competes with the vehicle roles on learned cost-efficiency (Gen.Counter); a "INF" want fills vehicle slots
	-- with squads (Inf.WarSlots) instead of buying a vehicle.
	if TW.Infantry and TW.CV.Infantry:GetBool() and TW.CV.SquadsPerBase:GetInt() > 0 then out[#out + 1] = "INF" end
	return out
end

-- The general decides (grouped orders: rally, then attack together); the commander only translates. Infos (zone
-- assessment) still feeds infantry and the production fallback, with the general's objective moved to the front.
-- Doctrines the other bases' generals already play (Gen.PickDoctrine skips them while another is left).
local function DoctrinesInUse(base)
	local taken = {}
	for _, other in ipairs(TW.ActiveBases()) do
		local general = other ~= base and other.TWState and other.TWState.General
		if general and general.Doctrine then taken[general.Doctrine] = true end
	end
	return taken
end

local function Strategize(base, state, mine)
	local g = state.General
	if not g then
		local name = base:GetFactionName()
		local faction = TW.FactionData and TW.FactionData.ByName(name)
		local own = faction and TW.Doctrine.NameOf(faction) -- "arsenal": read from its vehicles
		local profile = TW.Doctrine.Profiles[own]
		own = profile and profile.General or (own and TW.General.Doctrines[own] and own) or nil -- sh_doctrine.lua; none: the general draws
		g = TW.General.New({ Name = name, LossCh = TW.Field.LossOf(base), Doctrine = own or TW.General.PickDoctrine(nil, DoctrinesInUse(base)), Log = function(message) TW.MsgN("[TW] general " .. name .. ": " .. message) end })
		g.Log("doctrine " .. g.Doctrine)
		local line = TW.General.DoctrineText[g.Doctrine]
		if line and TW.Notify then TW.Notify(name .. "'s general " .. line .. ".", Color(220, 220, 160)) end
		state.General = g
	end
	if not rawget(g, "Intent") or g.IntentBase ~= base then -- also a g made before banter existed (Lua refresh)
		g.Intent, g.IntentBase = function(kind, zone) if TW.Banter then TW.Banter.Intent(base, kind, zone) end end, base
	end
	local now = CurTime()
	state.Army = TW.Army and TW.Army.Commands(#mine) or false
	if state.Army then TW.Army.Prepare(base, now) end
	local genResult = g:Think(TW.Intel.World(base, mine, RolesOf(base)))
	if genResult.Strike and TW.Strike then -- fire on a launched assault, and the wave waits for it (sv_combined.lua)
		local got = TW.Strike.Decide(base, genResult.Strike, now)
		if got and got.he and TW.Combined then TW.Combined.Prep(base, now) end
	end
	for _, order in ipairs(genResult.Orders) do
		local unit = order.Unit.Ref
		if unit and unit.Members then TW.Army.Give(unit, order)
		elseif unit and unit.Alive and TW.Units.Commandable(unit) then
			local give = { Type = order.Type, Zone = order.Zone and order.Zone.Ent or nil, Pos = Vector(order.X, order.Y, order.Z), Task = order.Task }
			if TW.Ripple then TW.Ripple.Order(unit, give, base:GetPos(), now, TW.Combined and TW.Combined.NotBefore(base, give, now)) -- sv_ripple.lua
			else unit:SetOrder(give) end
		end
	end
	if TW.Assault then TW.Assault.Note(base, genResult.Assault and genResult.Assault.Ent or nil, CurTime()) end -- announced, valued by all
	-- A hunt objective on a player contact is "hp<UserID>" (sv_intel keys players "p<UserID>"): tell the HUD who is hunted.
	local main = g.Main
	local huntId = main and main.Target and tostring(main.Target):match("^hp(%d+)$")
	local ply = huntId and Player(tonumber(huntId))
	state.HuntTarget = IsValid(ply) and ply or nil
	-- A hunt objective has a position but no zone entity: its position goes to the squads separately (Inf.AssignSpare).
	local hunt = genResult.Target and not genResult.Target.Ent and genResult.Target.Hunt and genResult.Target.Pos or nil
	return genResult, genResult.Target and genResult.Target.Ent or genResult.Rally and genResult.Rally.Ent, hunt
end

--- Per-base general summary for probes and the menu: plan, army, reserve, counters and the exchange in cost units.
function Cmd.GeneralStats()
	local out = {}
	for _, base in ipairs(TW.ActiveBases()) do
		local general = base.TWState and base.TWState.General
		if general then
			local stats = general.Stats
			out[base:GetFactionName()] = { plan = general.Plan, want = general.Want, vs = general.WantCls, army = general.Army, reserve = general.ResCost,
				assaults = stats.Assaults, fallbacks = stats.Fallbacks, scouts = stats.Scouts, refused = stats.Refused, letgo = stats.Abandons, switches = stats.Switches, groups = stats.Groups,
				orders = stats.Orders, evades = stats.Evades, killed = stats.KilledCost, lost = stats.LostCost,
				exchange = stats.LostCost > 0 and math.Round(stats.KilledCost / stats.LostCost, 2) or nil, plans = stats.Plans }
		end
	end
	return out
end

-- Main loop ---------------------------------------------------------------------------------------

-- Every side in one tick was a stall: each gets its own tenth of the second, and is still seen to once a second.
Cmd.SLICES = 10
local Turn = {}
local function Due(slice)
	for i = #Turn, 1, -1 do Turn[i] = nil end
	for i, base in ipairs(TW.ActiveBases()) do
		if (i - 1) % Cmd.SLICES == slice then Turn[#Turn + 1] = base end
	end
	return Turn
end

function Cmd.Tick(slice)
	if not TW.CV.Enabled:GetBool() then return end
	local now = CurTime()
	for _, base in ipairs(Due(slice)) do
		local s = State(base)
		local dt = math.min(now - (s.LastIncome or now), 5)
		s.LastIncome = now

		local mine = Units.ForBase(base)
		base:SetUnitCount(#mine + s.Pending)
		if base.SetCapNow then base:SetCapNow(Quota.CapNow(base)) end

		if base:GetBaseActive() then
			local prices, none = {}, Quota.NoVehicles()
			if not none and #mine + s.Pending == 0 then for _, entry in ipairs(Mixed(base, mine)) do prices[#prices + 1] = V.Price(entry) end end
			base.TWState.VehicleReserve = Quota.FirstReserve(#mine + s.Pending, Quota.CapNow(base), prices)
			-- income less the army's upkeep (sv_intel.lua TW.BaseUpkeep); never below zero, never above the cap
			local rate = TW.BaseIncome(base) - (TW.BaseUpkeep and TW.BaseUpkeep(base) or 0)
			local points = base:GetPoints()
			base:SetPoints(math.max(math.min(points, 0), math.min(TW.CV.SupplyCap:GetFloat(), points + rate * dt)))
			if TW.Colony and TW.Colony.Earn then TW.Colony.Earn(base, rate * dt) end

			if now >= s.ReplanAt then
				s.ReplanAt = now + PLAN_EVERY
				local r, focus, huntAt = Strategize(base, s, mine)
				if TW.Infantry then
					local _, starved = Roster(base)
					local wantInf = r and r.Want == "INF"
					s.FreeSlots = TW.Infantry.WarSlots(starved or wantInf or none, #mine + s.Pending, none and 0 or Quota.GlobalCap(), #TW.ActiveBases(), base:GetMaxUnits())
					s.WarAT = r and (r.WantCls == "armor" or r.WantCls == "heavy") or false
					TW.Infantry.Plan(base, mine, focus, huntAt)
				end
				if TW.Legion then TW.Legion.Plan(base, focus, huntAt) end -- units of other mods (sv_legion.lua)
				Reassign(base, s, mine, now, r)
				if not none and now >= (s.BackoffUntil or 0) then Produce(base, s, focus, #mine, now, r) end
			end
		end
	end
end

local Slice = 0
timer.Create("TW_Commander", 1 / Cmd.SLICES, 0, function()
	Slice = (Slice + 1) % Cmd.SLICES
	Cmd.Tick(Slice)
end)

-- What a purchase earned: how long the vehicle lasted and whether it killed anything (0..1).
hook.Add("TW_UnitDied", "TW_CmdLearn", function(unit, killer)
	-- Dead within seconds of driving off with no enemy involved: the vehicle breaks itself on this map (a dupe whose
	-- suspension or links fail). It counts as undrivable here, so after a few the roster stops offering it (V.Immobile).
	if not killer and unit.ActivatedAt and CurTime() - unit.ActivatedAt < SELF_DEATH_WINDOW and unit.Entry then
		TW.Vehicles.DriveReport(unit.Entry, 0, "unit:" .. tostring(unit.Id))
	end
	if not unit.BuyCtx or not unit.Entry or not unit.Entry.ID then return end
	local life = math.max(0, CurTime() - (unit.Spawned or CurTime()))
	Cmd.Buy:Report(unit.BuyCtx, unit.Entry.ID, Cmd.PurchaseOutcome(life, unit.KilledCost or 0, unit.Price or V.Price(unit.Entry)), "unit:" .. tostring(unit.Id))
end)

-- A unit the liveness watchdog recycled never got anywhere: that purchase failed outright.
hook.Add("TW_UnitRecycled", "TW_CmdLearn", function(unit)
	if unit.Stalled and unit.BuyCtx and unit.Entry and unit.Entry.ID then Cmd.Buy:Report(unit.BuyCtx, unit.Entry.ID, 0, "unit:" .. tostring(unit.Id)) end
end)
