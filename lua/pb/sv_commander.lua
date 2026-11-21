-- Per-base strategic AI: income, the general's plan (sv_general.lua, dev/docs/GENERAL.md) turned into unit orders, and
-- vehicle selection from the general's composition request. Event-driven replans plus a slow periodic pass.

PB.Commander = PB.Commander or {}
local Cmd = PB.Commander
local SELF_DEATH_WINDOW = 10 -- s after activation
local Units, V = PB.Units, PB.Vehicles

local PLAN_EVERY, MAX_POINTS = 4, 2500

-- How well a vehicle of ACF type `Have` substitutes for a wanted type (rows = wanted).
Cmd.Buy = Cmd.Buy or PB.Adapt.New({ Name = "vehicle purchase" })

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

-- Situation assessment ---------------------------------------------------------------------------

local function Assess(base)
	local zones = PB.Zones.All()
	local out = {}
	local basePos = base:GetPos()
	local all = Units.All()

	for _, z in ipairs(zones) do
		local zPos, r = z:GetPos(), z:GetRadius() * 2.2
		local r2 = r * r
		local threat, friendly = 0, 0
		local threatPos = Vector()
		for _, u in ipairs(all) do
			if u.Alive and u.Pos and u.Pos:DistToSqr(zPos) < r2 then
				if PB.BasesHostile(u.Base, base) then
					threat = threat + u.Power
					threatPos:Add(u.Pos * u.Power)
				else
					friendly = friendly + u.Power
				end
			end
		end
		if PB.Infantry then
			PB.Infantry.EachMember(function(n, sq)
				if IsValid(n) and n:GetPos():DistToSqr(zPos) < r2 then
					if PB.BasesHostile(sq.Base, base) then
						threat = threat + 0.2
						threatPos:Add(n:GetPos() * 0.2)
					else
						friendly = friendly + 0.2
					end
				end
			end)
		end
		for _, p in ipairs(player.GetAll()) do
			if PB.PlayerHostileTo(p, base) and p:GetPos():DistToSqr(zPos) < r2 then
				local w = IsValid(p:GetVehicle()) and 1.2 or 0.3
				threat = threat + w
				threatPos:Add(p:GetPos() * w)
			end
		end

		local owner = z:GetOwnerBase()
		local mine = IsValid(owner) and not PB.BasesHostile(owner, base)
		local dist = zPos:Distance(basePos)
		local prio, need
		if mine then
			prio = threat > 0 and (2 + threat) or 0.25
			need = threat > 0 and threat * 1.25 or 0
		else
			prio = IsValid(owner) and 1.6 or 1.3
			need = math.max(1, threat * 1.3)
		end
		prio = prio / (1 + dist / 9000)

		out[#out + 1] = {
			Zone = z, Mine = mine, Threat = threat, Friendly = friendly, Prio = prio, Need = need,
			ThreatPos = threat > 0 and threatPos / threat or nil, Assigned = 0, Dist = dist,
		}
	end

	table.sort(out, function(a, b) return a.Prio > b.Prio end)
	return out
end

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
		if e.Enabled and not e.Error and not e.Paper and not V.Immobile(e) and not PoorMover(e) and (e.NeverMoved or 0) < 2 and e.Mobility ~= "Aircraft" and (not restricted or allowed[id]) then out[#out + 1] = e end
	end
	-- Entries with an error from an earlier attempt get another chance only when nothing else exists.
	if #out == 0 then
		for id, e in pairs(V.Library) do
			if e.Enabled and not V.Immobile(e) and e.Mobility ~= "Aircraft" and (not restricted or allowed[id]) then out[#out + 1] = e end
		end
	end
	return out
end

local function EnemyHeaviness(base)
	local sum, n = 0, 0
	for _, u in ipairs(Units.All()) do
		if u.Alive and PB.BasesHostile(u.Base, base) then sum, n = sum + u.Power, n + 1 end
	end
	return n > 0 and sum / n or 1
end

-- Picks the ACF type the most urgent unmet job calls for.
local function WantedRole(infos, base)
	local heavy = EnemyHeaviness(base)
	for _, info in ipairs(infos) do
		if info.Assigned < info.Need then
			-- Holding ground against armor: standoff guns; taking it: MBTs.
			if info.Threat >= 1.5 or heavy >= 2 then return info.Mine and "SPG" or "MBT" end
			if not info.Mine and info.Threat == 0 then return info.Dist > 3500 and "LT" or "Transport" end
			return info.Threat > 0 and "MBT" or "IFV"
		end
	end
	return heavy >= 2 and "MBT" or "IFV"
end

-- Fair share of the global cap -------------------------------------------------------------------
-- The global cap is shared: a base at or over its share, ceil(cap / active bases), takes no slot while another active
-- base is below its share (and below its own cap). An over-share base whose rival is starved at a full cap hands back
-- one dormant vehicle no player is near every YIELD_EVERY s (recycled with the usual refund). Without this the first
-- base to fill the cap held every slot for good (live, gm_construct: four dormant vehicles on one side, none on the
-- other, for 27+ minutes).
local YIELD_EVERY, YIELD_FAR2 = 30, 3000 * 3000
local function GlobalCap() return PB.Gov and PB.Gov.MaxUnits() or PB.CV.MaxUnits:GetInt() end
function Cmd.Share(global, nb) return math.max(1, math.ceil(global / math.max(nb or 1, 1))) end
--- Another active base below min(Share, its own cap), or nil.
function Cmd.Starved(base, share)
	for _, b in ipairs(PB.ActiveBases()) do
		if b ~= base and b:GetBaseActive() and b:GetUnitCount() < math.min(share, b:GetMaxUnits()) then return b end
	end
end
--- Is Base held back by the fair share (at or over it while a rival is starved)?
function Cmd.OverShare(base, own)
	local nb = #PB.ActiveBases()
	if nb < 2 then return false end
	local share = Cmd.Share(GlobalCap(), nb)
	return own >= share and Cmd.Starved(base, share) ~= nil, share
end

local function Yield(base, s, mine, now)
	if now < (s.YieldAt or 0) or #Units.All() + #V.Queue < GlobalCap() then return end
	local over, share = Cmd.OverShare(base, #mine)
	if not over or #mine <= share then return end
	for _, u in ipairs(mine) do
		if u.Alive and u.Dormant and not u.Inserted and Units.NearestHuman2(u.Pos) > YIELD_FAR2 then
			s.YieldAt = now + YIELD_EVERY
			s.Stats.Yielded = (s.Stats.Yielded or 0) + 1
			print(string.format("[PB] %s: hands back a unit slot (%d over a fair share of %d)", base:GetFactionName(), #mine - share, share))
			u:Recycle()
			return
		end
	end
end
Cmd.Yield = Yield

--- How many vehicles Base may field now (what the HUD shows, not the base's paper cap): its own cap, what the global
--- governor-scaled cap leaves after the other bases' vehicles, held to its fair share while a rival is short of its own.
function Cmd.CapNow(base, own)
	local global = GlobalCap()
	if global <= 0 then return 0 end -- no vehicles at all: the fair share's floor of 1 must not hand one out
	local eff = math.min(base:GetMaxUnits(), math.max(own, global - (#Units.All() + #V.Queue - own)))
	local nb = #PB.ActiveBases()
	if nb > 1 then
		local share = Cmd.Share(global, nb)
		if own < share then eff = math.max(eff, math.min(base:GetMaxUnits(), share)) -- owed its share: rivals hand slots back
		elseif Cmd.Starved(base, share) then eff = math.min(eff, math.max(own, share)) end
	end
	return math.max(0, eff)
end

local function Produce(base, s, infos, live, now, r)
	if not PB.Nav.Ready then return end
	if #player.GetHumans() < PB.CV.MinPlayers:GetInt() then return end
	if live + s.Pending >= base:GetMaxUnits() then return end
	if #Units.All() + #V.Queue >= GlobalCap() then return end -- governor-scaled cap
	if Cmd.OverShare(base, live + s.Pending) then return end -- leave the rest of the cap to a starved rival
	if s.Pending > 0 then return end -- one in the pipe at a time per base

	local options = Roster(base)
	if #options == 0 then return end

	local want = r and AFFINITY[r.Want] and r.Want or WantedRole(infos, base) -- the general asks for a counter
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
		local rate = (5 + 2.5 * base:GetZonesHeld()) * PB.Difficulty[base:GetDifficulty()].Income * base:GetIncomeMult()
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
	base:SetPoints(points - price)
	s.Pending = s.Pending + 1

	-- Face the first objective.
	local yaw = base:GetAngles().y
	if infos[1] then yaw = (infos[1].Zone:GetPos() - base:GetPos()):Angle().y end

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
	return out
end

-- The general decides (grouped orders: rally, then attack together); the commander only translates. Infos (zone
-- assessment) still feeds infantry and the production fallback, with the general's objective moved to the front.
local function Strategize(base, s, mine)
	local g = s.General
	if not g then
		local name = base:GetFactionName()
		g = PB.General.New({ Name = name, Log = function(m) MsgN("[PB] general " .. name .. ": " .. m) end })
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
	local infos = Assess(base)
	local focus = r.Target and r.Target.Ent or r.Rally and r.Rally.Ent
	for i, info in ipairs(infos) do
		if info.Zone == focus then table.remove(infos, i) table.insert(infos, 1, info) break end
	end
	return r, infos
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
		if base.SetCapNow then base:SetCapNow(Cmd.CapNow(base, #mine + s.Pending)) end

		if base:GetBaseActive() then
			local diff = PB.Difficulty[math.Clamp(base:GetDifficulty(), 1, 4)]
			local rate = (5 + 2.5 * base:GetZonesHeld()) * diff.Income * base:GetIncomeMult()
			base:SetPoints(math.min(MAX_POINTS, base:GetPoints() + rate * dt))

			if now >= s.ReplanAt then
				s.ReplanAt = now + PLAN_EVERY
				local done = PB.Sched.Span("commander.plan")
				local r, infos = Strategize(base, s, mine)
				done()
				done = PB.Sched.Span("commander.infantry")
				if PB.Infantry then PB.Infantry.Plan(base, mine, infos) end
				done()
				done = PB.Sched.Span("commander.produce")
				Yield(base, s, mine, now)
				if now >= (s.BackoffUntil or 0) then Produce(base, s, infos, #mine, now, r) end
				done()
			end
		end
	end
end)

function Cmd.OnBaseRemoved(base)
	-- Base-keyed state goes with the base: weak keys do not free a removed entity that other tables still name, and a
	-- dead base's infantry pinner table held whole dead vehicles (pb_debug_mem: 2 MB, 953 dead-entity keys after wars).
	if PB.Infantry and PB.Infantry.Pinners then PB.Infantry.Pinners[base] = nil end
	if PB.Intel and PB.Intel.ByBase then PB.Intel.ByBase[base] = nil end
	if V.LastByBase then V.LastByBase[base] = nil end
	if Units.LastRelease then Units.LastRelease[base] = nil end
	for _, u in ipairs(Units.ForBase(base)) do u:Despawn(0) end
	for i = #V.Queue, 1, -1 do if V.Queue[i].Base == base then table.remove(V.Queue, i) end end
	for _, z in ipairs(PB.Zones.All()) do
		if z:GetOwnerBase() == base then z:SetOwnerBase(NULL) z:SetProgress(0) end
		if z:GetCapBase() == base then z:SetCapBase(NULL) end
	end
end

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
