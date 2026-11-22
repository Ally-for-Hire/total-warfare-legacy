-- Per-base strategic AI: income, the general's plan (sv_general.lua, dev/docs/GENERAL.md) turned into unit orders, and
-- vehicle selection from the general's composition request. Event-driven replans plus a slow periodic pass.

PB.Commander = PB.Commander or {}
local Cmd = PB.Commander
local SELF_DEATH_WINDOW = 10 -- s after activation
local Units, V = PB.Units, PB.Vehicles

local PLAN_EVERY, MAX_POINTS = 4, 2500

-- How well a vehicle of ACF type `Have` substitutes for a wanted type (rows = wanted).
Cmd.Buy = Cmd.Buy or PB.Adapt.New({ Name = "vehicle purchase" })
PB.Adapt.PersistSelector("Buy", function() return Cmd.Buy end)

local AFFINITY = {
	LT        = { LT = 1, Transport = 0.75, IFV = 0.7, AA = 0.4, MBT = 0.35, SPG = 0.15 },
	Transport = { Transport = 1, LT = 0.85, IFV = 0.7, AA = 0.3, MBT = 0.2, SPG = 0.1 },
	IFV       = { IFV = 1, LT = 0.7, MBT = 0.6, AA = 0.55, Transport = 0.4, SPG = 0.3 },
	MBT       = { MBT = 1, LT = 0.55, IFV = 0.5, SPG = 0.45, AA = 0.3, Transport = 0.1 },
	SPG       = { SPG = 1, MBT = 0.7, LT = 0.35, IFV = 0.35, AA = 0.25, Transport = 0.05 },
	AA        = { AA = 1, IFV = 0.7, LT = 0.5, MBT = 0.4, Transport = 0.3, SPG = 0.2 },
}

local function State(base)
	local s = base.PBState
	s.Pending = s.Pending or 0
	s.ReplanAt = s.ReplanAt or 0
	return s
end

function Cmd.Replan(base)
	if IsValid(base) and base.PBState then base.PBState.ReplanAt = 0 end
end

local function ReplanAll() for _, b in ipairs(PB.ActiveBases()) do Cmd.Replan(b) end end
hook.Add("PB_ZoneCaptured", "PB_Cmd", ReplanAll)
hook.Add("PB_ZoneLost", "PB_Cmd", ReplanAll)
hook.Add("PB_UnitDied", "PB_Cmd", function(u) Cmd.Replan(u.Base) end)
hook.Add("PB_UnitReady", "PB_Cmd", function(u) Cmd.Replan(u.Base) end)

-- Production --------------------------------------------------------------------------------------

--- True when this vehicle type's own brain record (sv_brain.lua, saved per map) shows it almost never reaches its goals
--- here: at least 6 reach attempts and under 15 % success. Such a type is not bought while better ones exist.
local function PoorMover(e)
	local rec = PB.Brain and PB.Brain.Store and PB.Brain.Store["veh:" .. tostring(e.ID or e.Name)]
	local r = rec and rec.reach
	if not r then return false end
	local tries, wins = 0, 0
	for _, t in pairs(r) do tries, wins = tries + (t.Tries or 0), wins + (t.Wins or 0) end
	return tries >= 6 and wins / tries < 0.15
end

local function Roster(base)
	local out = {}
	local allowed = base.PBState.Roster
	local restricted = next(allowed) ~= nil
	for id, e in pairs(V.Library) do
		if e.Enabled and not e.Error and not e.Paper and not V.Immobile(e) and not PoorMover(e) and not Units.Struck(e) and e.Mobility ~= "Aircraft" and (not restricted or allowed[id]) then out[#out + 1] = e end
	end
	-- Entries with an error from an earlier attempt get another chance only when nothing else exists; a struck type
	-- (never moved or wedged twice here) does not: its slots go to infantry (Inf.WarSlots). Second result: no usable type.
	local starved = #out == 0
	if starved then
		for id, e in pairs(V.Library) do
			if e.Enabled and not V.Immobile(e) and not Units.Struck(e) and e.Mobility ~= "Aircraft" and (not restricted or allowed[id]) then out[#out + 1] = e end
		end
	end
	return out, starved
end

-- Handing slots back ------------------------------------------------------------------------------------------------
-- The cap rules live in sv_quota.lua. An over-share base whose rival is starved at a full cap hands back one dormant
-- vehicle no player is near every YIELD_EVERY s (recycled with the usual refund).
if not (PB.Quota and PB.Quota.AtCap) and include then include("pb/sv_quota.lua") end -- hot reload: the cap rules load first
local Quota = PB.Quota
local YIELD_EVERY, YIELD_FAR2 = 30, 3000 * 3000

local function Yield(base, s, mine, now)
	if now < (s.YieldAt or 0) or Quota.Used() < Quota.GlobalCap() then return end
	local over, share = Quota.OverShare(base, #mine)
	if not over or #mine <= share then return end
	-- A dormant vehicle first, else the cheapest calm one (Quota.Calm): war vehicles are rarely asleep, and live ws71
	-- gm_construct yielded twice in 900 s while the starved rival sat on 1646 supply with two vehicles.
	local pick, pickP
	for _, u in ipairs(mine) do
		if u.Alive and not u.Inserted and (u.Dormant or Quota.Calm(u, now)) and Units.NearestHuman2(u.Pos) > YIELD_FAR2 then
			local p = u.Dormant and -1 or (u.Entry and V.Price(u.Entry) or 0)
			if not pickP or p < pickP then pick, pickP = u, p end
		end
	end
	if not pick then return end
	s.YieldAt = now + YIELD_EVERY
	s.Stats.Yielded = (s.Stats.Yielded or 0) + 1
	print(string.format("[PB] %s: hands back a unit slot (%d over a fair share of %d)", base:GetFactionName(), #mine - share, share))
	pick:Recycle()
end
Cmd.Yield = Yield

-- At the cap with supply to spare: trade the cheapest calm vehicle for the best affordable one (Quota.UpgradeVictim).
local function Upgrade(base, s, mine, now)
	if now < (s.UpgradeAt or 0) or s.Pending > 0 or not Quota.AtCap(base, #mine) then return end
	if not Quota.OwnSlot(#mine, Quota.GlobalCap(), #PB.ActiveBases(), Quota.HotBonus(base)) then return end
	local points = base:GetPoints()
	if points < Quota.UPGRADE_RICH then return end
	local top = 0
	for _, e in ipairs(Roster(base)) do local p = V.Price(e) if p <= points and p > top then top = p end end
	local u = Quota.UpgradeVictim(mine, top, V.Price, Units.NearestHuman2, YIELD_FAR2, now)
	if not u then return end
	s.UpgradeAt, s.UpgradeMin = now + Quota.UPGRADE_EVERY, V.Price(u.Entry) * Quota.UPGRADE_GAIN
	s.Stats.Upgrades = (s.Stats.Upgrades or 0) + 1
	print(string.format("[PB] %s: upgrades %s (%d) for one up to %d (supply %d at the cap)", base:GetFactionName(), tostring(u.Entry.Name), V.Price(u.Entry), top, points))
	u:Recycle()
end
Cmd.Upgrade = Upgrade

-- The general wants infantry but every vehicle slot this base may hold is filled: free one for squads (Quota.TradeVictim).
local function Trade(base, s, mine, now, r)
	if not (r and r.Want == "INF") then s.InfSince = nil return end
	s.InfSince = s.InfSince or now
	if now < (s.TradeAt or 0) or (s.FreeSlots or 0) > 0 or not Quota.AtCap(base, #mine + s.Pending) then return end
	local u = Quota.TradeVictim(mine, s.InfSince, now, V.Price, Units.NearestHuman2, YIELD_FAR2)
	if not u then return end
	s.TradeAt = now + Quota.TRADE_EVERY
	s.Stats.Traded = (s.Stats.Traded or 0) + 1
	print(string.format("[PB] %s: trades %s for rifle squads", base:GetFactionName(), tostring(u.Entry.Name)))
	u:Recycle()
end
Cmd.Trade = Trade

local function Produce(base, s, focus, live, now, r)
	if not PB.Nav.Ready then return end
	if #player.GetHumans() < PB.CV.MinPlayers:GetInt() then return end
	if Quota.AtCap(base, live + s.Pending) then return end -- own cap, global cap, or a starved rival's fair share
	if s.Pending > 0 then return end -- one in the pipe at a time per base

	if r and r.Want == "INF" then return end -- the general spends this slot on squads (commander loop: s.FreeSlots)
	local options = Quota.UpgradeOptions(Roster(base), s.UpgradeMin, V.Price)
	if #options == 0 then return end

	local want = r and AFFINITY[r.Want] and r.Want or "IFV" -- the general asks for a counter (none without a roster)
	local points = base:GetPoints()
	local best, bestScore, dream, dreamScore = nil, 0, nil, 0
	for _, e in ipairs(options) do
		local role = V.Role(e)
		local score = (AFFINITY[want][role] or 0.3) * math.sqrt(V.Power(e))
		local price = V.Price(e)
		if price <= points then
			if score > bestScore then best, bestScore = e, score end
		elseif score > dreamScore then
			dream, dreamScore = e, score
		end
	end

	-- Save up for a much better fit if it is affordable soon.
	-- (A base with fewer than two units never saves: an empty base is helpless, see run m16 flatgrass Red.)
	if dream and live >= 2 and dreamScore > bestScore * 1.4 then
		local rate = PB.BaseIncome(base)
		if rate > 0 and (V.Price(dream) - points) / rate < 40 then return end
	end
	if not best then return end

	-- Adaptive purchase: among everything affordable, pick by what has worked for this role (the Score is the prior).
	local cands = {}
	for _, e in ipairs(options) do
		if V.Price(e) <= points then
			cands[#cands + 1] = { Key = e.ID, Prior = math.min(0.95, 0.15 + 0.8 * (AFFINITY[want][V.Role(e)] or 0.3) * math.sqrt(V.Power(e)) / math.max(bestScore, 1e-6)), Entry = e }
		end
	end
	local buyCtx = "role:" .. want
	local pick = Cmd.Buy:Choose(buyCtx, cands)
	if pick then
		for _, c in ipairs(cands) do if c.Key == pick then best = c.Entry break end end
	end

	local price = V.Price(best)
	s.UpgradeMin = nil
	base:SetPoints(points - price)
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
			local u = Units.Create(base, best, items, controllers)
			if u then u.BuyCtx, u.BuyPlan, u.BuyCls = buyCtx, r and r.Plan, r and r.WantCls end
		end,
		OnFail = function(err)
			s.Pending = math.max(0, s.Pending - 1)
			if IsValid(base) then base:SetPoints(base:GetPoints() + price) end
			s.LastError = err
			s.BackoffUntil = CurTime() + 15
			if PB.Notify then PB.Notify("[" .. base:GetFactionName() .. "] spawn failed: " .. tostring(err), Color(255, 120, 80), true) end
		end,
	})
end

-- The general ------------------------------------------------------------------------------------

local function RolesOf(base)
	local out, seen = {}, {}
	for _, e in ipairs(Roster(base)) do
		local role = V.Role(e)
		if not seen[role] then seen[role] = true out[#out + 1] = role end
	end
	-- Infantry competes with the vehicle roles on learned cost-efficiency (Gen.Counter); a "INF" want fills vehicle slots
	-- with squads (Inf.WarSlots) instead of buying a vehicle.
	if PB.Infantry and PB.CV.Infantry:GetBool() and PB.CV.SquadsPerBase:GetInt() > 0 then out[#out + 1] = "INF" end
	return out
end

-- The general decides (grouped orders: rally, then attack together); the commander only translates. Infos (zone
-- assessment) still feeds infantry and the production fallback, with the general's objective moved to the front.
-- Doctrines the other bases' generals already play (Gen.PickDoctrine skips them while another is left).
local function DoctrinesInUse(base)
	local taken = {}
	for _, b in ipairs(PB.ActiveBases()) do
		local g = b ~= base and b.PBState and b.PBState.General
		if g and g.Doctrine then taken[g.Doctrine] = true end
	end
	return taken
end

local function Strategize(base, s, mine)
	local g = s.General
	if not g then
		local name = base:GetFactionName()
		g = PB.General.New({ Name = name, LossCh = PB.Field.LossOf(base), Doctrine = PB.General.PickDoctrine(nil, DoctrinesInUse(base)), Log = function(m) MsgN("[PB] general " .. name .. ": " .. m) end })
		g.Log("doctrine " .. g.Doctrine)
		local line = PB.General.DoctrineText[g.Doctrine]
		if line and PB.Notify then PB.Notify(name .. "'s general " .. line .. ".", Color(220, 220, 160)) end
		s.General = g
	end
	if not rawget(g, "Intent") or g.IntentBase ~= base then -- also a general made before banter existed (Lua refresh)
		g.Intent, g.IntentBase = function(kind, zone) if PB.Banter then PB.Banter.Intent(base, kind, zone) end end, base
	end
	local r = g:Think(PB.Intel.World(base, mine, RolesOf(base)))
	for _, o in ipairs(r.Orders) do
		local u = o.Unit.Ref
		if u and u.Alive then u:SetOrder({ Type = o.Type, Zone = o.Zone and o.Zone.Ent or nil, Pos = Vector(o.X, o.Y, o.Z), Task = o.Task }) end
	end
	-- A hunt objective on a player contact is "hp<UserID>" (sv_intel keys players "p<UserID>"): tell the HUD who is hunted.
	local main = g.Main
	local huntId = main and main.Target and tostring(main.Target):match("^hp(%d+)$")
	local ply = huntId and Player(tonumber(huntId))
	s.HuntTarget = IsValid(ply) and ply or nil
	-- A hunt objective has a position but no zone entity: its position goes to the squads separately (Inf.AssignSpare).
	local hunt = r.Target and not r.Target.Ent and r.Target.Hunt and r.Target.Pos or nil
	return r, r.Target and r.Target.Ent or r.Rally and r.Rally.Ent, hunt
end

--- Per-base general summary for probes and the menu: plan, army, reserve, counters and the exchange in cost units.
function Cmd.GeneralStats()
	local out = {}
	for _, b in ipairs(PB.ActiveBases()) do
		local g = b.PBState and b.PBState.General
		if g then
			local st = g.Stats
			out[b:GetFactionName()] = { plan = g.Plan, want = g.Want, vs = g.WantCls, army = g.Army, reserve = g.ResCost,
				assaults = st.Assaults, fallbacks = st.Fallbacks, letgo = st.Abandons, switches = st.Switches, groups = st.Groups,
				orders = st.Orders, evades = st.Evades, killed = st.KilledCost, lost = st.LostCost,
				exchange = st.LostCost > 0 and math.Round(st.KilledCost / st.LostCost, 2) or nil, plans = st.Plans }
		end
	end
	return out
end

-- Main loop ---------------------------------------------------------------------------------------

PB.Sched.Every("commander", 1, function(now)
	for _, base in ipairs(PB.ActiveBases()) do
		local s = State(base)
		local dt = math.min(now - (s.LastIncome or now), 5)
		s.LastIncome = now

		local mine = Units.ForBase(base)
		base:SetUnitCount(#mine + s.Pending)
		if base.SetCapNow then base:SetCapNow(Quota.CapNow(base, #mine + s.Pending)) end

		if base:GetBaseActive() then
			local rate = PB.BaseIncome(base)
			base:SetPoints(math.min(MAX_POINTS, base:GetPoints() + rate * dt))

			if now >= s.ReplanAt then
				s.ReplanAt = now + PLAN_EVERY
				local done = PB.Sched.Span("commander.plan")
				local r, focus, huntAt = Strategize(base, s, mine)
				done()
				done = PB.Sched.Span("commander.infantry")
				if PB.Infantry then
					local _, starved = Roster(base)
					local wantInf = r and r.Want == "INF"
					s.FreeSlots = PB.Infantry.WarSlots(starved or wantInf or Quota.GlobalCap() <= 0, #mine + s.Pending, Quota.GlobalCap(), #PB.ActiveBases(), base:GetMaxUnits())
					s.WarAT = r and (r.WantCls == "armor" or r.WantCls == "heavy") or false
					PB.Infantry.Plan(base, mine, focus, huntAt)
				end
				done()
				done = PB.Sched.Span("commander.produce")
				Yield(base, s, mine, now)
				Upgrade(base, s, mine, now)
				Trade(base, s, mine, now, r)
				if now >= (s.BackoffUntil or 0) then Produce(base, s, focus, #mine, now, r) end
				done()
			end
		end
	end
end)

-- What a purchase earned: how long the vehicle lasted and whether it killed anything (0..1).
hook.Add("PB_UnitDied", "PB_CmdLearn", function(u, killer)
	-- Dead within seconds of driving off with no enemy involved: the vehicle breaks itself on this map (a dupe whose
	-- suspension or links fail). It counts as undrivable here, so after a few the roster stops offering it (V.Immobile).
	if not killer and u.ActivatedAt and CurTime() - u.ActivatedAt < SELF_DEATH_WINDOW and u.Entry then
		PB.Vehicles.DriveReport(u.Entry, 0, "unit:" .. tostring(u.Id))
	end
	if not u.BuyCtx or not u.Entry or not u.Entry.ID then return end
	local life = math.max(0, CurTime() - (u.Spawned or CurTime()))
	Cmd.Buy:Report(u.BuyCtx, u.Entry.ID, math.min(1, life / 180 * 0.6 + math.min(u.Kills or 0, 2) * 0.2), "unit:" .. tostring(u.Id))
end)

-- A unit the liveness watchdog recycled never got anywhere: that purchase failed outright.
hook.Add("PB_UnitRecycled", "PB_CmdLearn", function(u)
	if u.Stalled and u.BuyCtx and u.Entry and u.Entry.ID then Cmd.Buy:Report(u.BuyCtx, u.Entry.ID, 0, "unit:" .. tostring(u.Id)) end
end)
