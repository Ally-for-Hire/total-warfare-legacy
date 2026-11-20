-- Per-base strategic AI: income, the general's plan (sv_general.lua, docs/GENERAL.md) turned into unit orders, and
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

local function State(Base)
	local S = Base.PBState
	S.Pending = S.Pending or 0
	S.ReplanAt = S.ReplanAt or 0
	return S
end

function Cmd.Replan(Base)
	if IsValid(Base) and Base.PBState then Base.PBState.ReplanAt = 0 end
end

local function ReplanAll() for _, B in ipairs(PB.ActiveBases()) do Cmd.Replan(B) end end
hook.Add("PB_ZoneCaptured", "PB_Cmd", ReplanAll)
hook.Add("PB_ZoneLost", "PB_Cmd", ReplanAll)
hook.Add("PB_UnitDied", "PB_Cmd", function(U) Cmd.Replan(U.Base) end)
hook.Add("PB_UnitReady", "PB_Cmd", function(U) Cmd.Replan(U.Base) end)

-- Situation assessment ---------------------------------------------------------------------------

local function Assess(Base)
	local Zones = PB.Zones.All()
	local Out = {}
	local BasePos = Base:GetPos()
	local All = Units.All()

	for _, Z in ipairs(Zones) do
		local ZPos, R = Z:GetPos(), Z:GetRadius() * 2.2
		local R2 = R * R
		local Threat, Friendly = 0, 0
		local ThreatPos = Vector()
		for _, U in ipairs(All) do
			if U.Alive and U.Pos and U.Pos:DistToSqr(ZPos) < R2 then
				if PB.BasesHostile(U.Base, Base) then
					Threat = Threat + U.Power
					ThreatPos:Add(U.Pos * U.Power)
				else
					Friendly = Friendly + U.Power
				end
			end
		end
		if PB.Infantry then
			PB.Infantry.EachMember(function(N, Sq)
				if IsValid(N) and N:GetPos():DistToSqr(ZPos) < R2 then
					if PB.BasesHostile(Sq.Base, Base) then
						Threat = Threat + 0.2
						ThreatPos:Add(N:GetPos() * 0.2)
					else
						Friendly = Friendly + 0.2
					end
				end
			end)
		end
		for _, P in ipairs(player.GetAll()) do
			if PB.PlayerHostileTo(P, Base) and P:GetPos():DistToSqr(ZPos) < R2 then
				local W = IsValid(P:GetVehicle()) and 1.2 or 0.3
				Threat = Threat + W
				ThreatPos:Add(P:GetPos() * W)
			end
		end

		local Owner = Z:GetOwnerBase()
		local Mine = IsValid(Owner) and not PB.BasesHostile(Owner, Base)
		local Dist = ZPos:Distance(BasePos)
		local Prio, Need
		if Mine then
			Prio = Threat > 0 and (2 + Threat) or 0.25
			Need = Threat > 0 and Threat * 1.25 or 0
		else
			Prio = IsValid(Owner) and 1.6 or 1.3
			Need = math.max(1, Threat * 1.3)
		end
		Prio = Prio / (1 + Dist / 9000)

		Out[#Out + 1] = {
			Zone = Z, Mine = Mine, Threat = Threat, Friendly = Friendly, Prio = Prio, Need = Need,
			ThreatPos = Threat > 0 and ThreatPos / Threat or nil, Assigned = 0, Dist = Dist,
		}
	end

	table.sort(Out, function(A, B) return A.Prio > B.Prio end)
	return Out
end

-- Production --------------------------------------------------------------------------------------

--- True when this vehicle type's own brain record (sv_brain.lua, saved per map) shows it almost never reaches its goals
--- here: at least 6 reach attempts and under 15 % success. Such a type is not bought while better ones exist.
local function PoorMover(E)
	local Rec = PB.Brain and PB.Brain.Store and PB.Brain.Store["veh:" .. tostring(E.ID or E.Name)]
	local R = Rec and Rec.reach
	if not R then return false end
	local Tries, Wins = 0, 0
	for _, T in pairs(R) do Tries, Wins = Tries + (T.Tries or 0), Wins + (T.Wins or 0) end
	return Tries >= 6 and Wins / Tries < 0.15
end

local function Roster(Base)
	local Out = {}
	local Allowed = Base.PBState.Roster
	local Restricted = next(Allowed) ~= nil
	for ID, E in pairs(V.Library) do
		if E.Enabled and not E.Error and not E.Paper and not V.Immobile(E) and not PoorMover(E) and (E.NeverMoved or 0) < 2 and E.Mobility ~= "Aircraft" and (not Restricted or Allowed[ID]) then Out[#Out + 1] = E end
	end
	-- Entries with an error from an earlier attempt get another chance only when nothing else exists.
	if #Out == 0 then
		for ID, E in pairs(V.Library) do
			if E.Enabled and not V.Immobile(E) and E.Mobility ~= "Aircraft" and (not Restricted or Allowed[ID]) then Out[#Out + 1] = E end
		end
	end
	return Out
end

local function EnemyHeaviness(Base)
	local Sum, N = 0, 0
	for _, U in ipairs(Units.All()) do
		if U.Alive and PB.BasesHostile(U.Base, Base) then Sum, N = Sum + U.Power, N + 1 end
	end
	return N > 0 and Sum / N or 1
end

-- Picks the ACF type the most urgent unmet job calls for.
local function WantedRole(Infos, Base)
	local Heavy = EnemyHeaviness(Base)
	for _, Info in ipairs(Infos) do
		if Info.Assigned < Info.Need then
			-- Holding ground against armor: standoff guns; taking it: MBTs.
			if Info.Threat >= 1.5 or Heavy >= 2 then return Info.Mine and "SPG" or "MBT" end
			if not Info.Mine and Info.Threat == 0 then return Info.Dist > 3500 and "LT" or "Transport" end
			return Info.Threat > 0 and "MBT" or "IFV"
		end
	end
	return Heavy >= 2 and "MBT" or "IFV"
end

-- Fair share of the global cap -------------------------------------------------------------------
-- The global cap is shared: a base at or over its share, ceil(cap / active bases), takes no slot while another active
-- base is below its share (and below its own cap). An over-share base whose rival is starved at a full cap hands back
-- one dormant vehicle no player is near every YIELD_EVERY s (recycled with the usual refund). Without this the first
-- base to fill the cap held every slot for good (live, gm_construct: four dormant vehicles on one side, none on the
-- other, for 27+ minutes).
local YIELD_EVERY, YIELD_FAR2 = 30, 3000 * 3000
local function GlobalCap() return PB.Gov and PB.Gov.MaxUnits() or PB.CV.MaxUnits:GetInt() end
function Cmd.Share(Global, NB) return math.max(1, math.ceil(Global / math.max(NB or 1, 1))) end
--- Another active base below min(Share, its own cap), or nil.
function Cmd.Starved(Base, Share)
	for _, B in ipairs(PB.ActiveBases()) do
		if B ~= Base and B:GetBaseActive() and B:GetUnitCount() < math.min(Share, B:GetMaxUnits()) then return B end
	end
end
--- Is Base held back by the fair share (at or over it while a rival is starved)?
function Cmd.OverShare(Base, Own)
	local NB = #PB.ActiveBases()
	if NB < 2 then return false end
	local Share = Cmd.Share(GlobalCap(), NB)
	return Own >= Share and Cmd.Starved(Base, Share) ~= nil, Share
end

local function Yield(Base, S, Mine, Now)
	if Now < (S.YieldAt or 0) or #Units.All() + #V.Queue < GlobalCap() then return end
	local Over, Share = Cmd.OverShare(Base, #Mine)
	if not Over or #Mine <= Share then return end
	for _, U in ipairs(Mine) do
		if U.Alive and U.Dormant and not U.Inserted and Units.NearestHuman2(U.Pos) > YIELD_FAR2 then
			S.YieldAt = Now + YIELD_EVERY
			S.Stats.Yielded = (S.Stats.Yielded or 0) + 1
			print(string.format("[PB] %s: hands back a unit slot (%d over a fair share of %d)", Base:GetFactionName(), #Mine - Share, Share))
			U:Recycle()
			return
		end
	end
end
Cmd.Yield = Yield

--- How many vehicles Base may field now (what the HUD shows, not the base's paper cap): its own cap, what the global
--- governor-scaled cap leaves after the other bases' vehicles, held to its fair share while a rival is short of its own.
function Cmd.CapNow(Base, Own)
	local Global = GlobalCap()
	local Eff = math.min(Base:GetMaxUnits(), math.max(Own, Global - (#Units.All() + #V.Queue - Own)))
	local NB = #PB.ActiveBases()
	if NB > 1 then
		local Share = Cmd.Share(Global, NB)
		if Own < Share then Eff = math.max(Eff, math.min(Base:GetMaxUnits(), Share)) -- owed its share: rivals hand slots back
		elseif Cmd.Starved(Base, Share) then Eff = math.min(Eff, math.max(Own, Share)) end
	end
	return math.max(0, Eff)
end

local function Produce(Base, S, Infos, Live, Now, R)
	if not PB.Nav.Ready then return end
	if #player.GetHumans() < PB.CV.MinPlayers:GetInt() then return end
	if Live + S.Pending >= Base:GetMaxUnits() then return end
	if #Units.All() + #V.Queue >= GlobalCap() then return end -- governor-scaled cap
	if Cmd.OverShare(Base, Live + S.Pending) then return end -- leave the rest of the cap to a starved rival
	if S.Pending > 0 then return end -- one in the pipe at a time per base

	local Options = Roster(Base)
	if #Options == 0 then return end

	local Want = R and AFFINITY[R.Want] and R.Want or WantedRole(Infos, Base) -- the general asks for a counter
	local Points = Base:GetPoints()
	local Best, BestScore, Dream, DreamScore = nil, 0, nil, 0
	for _, E in ipairs(Options) do
		local Role = V.Role(E)
		local Score = (AFFINITY[Want][Role] or 0.3) * math.sqrt(V.Power(E))
		local Price = V.Price(E)
		if Price <= Points then
			if Score > BestScore then Best, BestScore = E, Score end
		elseif Score > DreamScore then
			Dream, DreamScore = E, Score
		end
	end

	-- Save up for a much better fit if it is affordable soon.
	-- (A base with fewer than two units never saves: an empty base is helpless, see run m16 flatgrass Red.)
	if Dream and Live >= 2 and DreamScore > BestScore * 1.4 then
		local Rate = (5 + 2.5 * Base:GetZonesHeld()) * PB.Difficulty[Base:GetDifficulty()].Income * Base:GetIncomeMult()
		if Rate > 0 and (V.Price(Dream) - Points) / Rate < 40 then return end
	end
	if not Best then return end

	-- Adaptive purchase: among everything affordable, pick by what has worked for this role (the Score is the prior).
	local Cands = {}
	for _, E in ipairs(Options) do
		if V.Price(E) <= Points then
			Cands[#Cands + 1] = { Key = E.ID, Prior = math.min(0.95, 0.15 + 0.8 * (AFFINITY[Want][V.Role(E)] or 0.3) * math.sqrt(V.Power(E)) / math.max(BestScore, 1e-6)), Entry = E }
		end
	end
	local BuyCtx = "role:" .. Want
	local Pick = Cmd.Buy:Choose(BuyCtx, Cands)
	if Pick then
		for _, C in ipairs(Cands) do if C.Key == Pick then Best = C.Entry break end end
	end

	local Price = V.Price(Best)
	Base:SetPoints(Points - Price)
	S.Pending = S.Pending + 1

	-- Face the first objective.
	local Yaw = Base:GetAngles().y
	if Infos[1] then Yaw = (Infos[1].Zone:GetPos() - Base:GetPos()):Angle().y end

	V.Enqueue({
		Base = Base, Entry = Best, Yaw = Yaw,
		OnSpawned = function(List, Controllers)
			S.Pending = math.max(0, S.Pending - 1)
			S.Stats.Spawned = S.Stats.Spawned + 1
			S.LastError = nil -- a success clears the last failure, so the base no longer reports a stale one
			local U = Units.Create(Base, Best, List, Controllers)
			if U then U.BuyCtx, U.BuyPlan, U.BuyCls = BuyCtx, R and R.Plan, R and R.WantCls end
		end,
		OnFail = function(Err)
			S.Pending = math.max(0, S.Pending - 1)
			if IsValid(Base) then Base:SetPoints(Base:GetPoints() + Price) end
			S.LastError = Err
			S.BackoffUntil = CurTime() + 15
			if PB.Notify then PB.Notify("[" .. Base:GetFactionName() .. "] spawn failed: " .. tostring(Err), Color(255, 120, 80), true) end
		end,
	})
end

-- The general ------------------------------------------------------------------------------------

local function RolesOf(Base)
	local Out, Seen = {}, {}
	for _, E in ipairs(Roster(Base)) do
		local Role = V.Role(E)
		if not Seen[Role] then Seen[Role] = true Out[#Out + 1] = Role end
	end
	return Out
end

-- The general decides (grouped orders: rally, then attack together); the commander only translates. Infos (zone
-- assessment) still feeds infantry and the production fallback, with the general's objective moved to the front.
local function Strategize(Base, S, Mine)
	local G = S.General
	if not G then
		local Name = Base:GetFactionName()
		G = PB.General.New({ Name = Name, Log = function(M) MsgN("[PB] general " .. Name .. ": " .. M) end })
		S.General = G
	end
	local R = G:Think(PB.Intel.World(Base, Mine, RolesOf(Base)))
	for _, O in ipairs(R.Orders) do
		local U = O.Unit.Ref
		if U and U.Alive then U:SetOrder({ Type = O.Type, Zone = O.Zone and O.Zone.Ent or nil, Pos = Vector(O.X, O.Y, O.Z), Task = O.Task }) end
	end
	-- A hunt objective on a player contact is "hp<UserID>" (sv_intel keys players "p<UserID>"): tell the HUD who is hunted.
	local Main = G.Main
	local HuntId = Main and Main.Target and tostring(Main.Target):match("^hp(%d+)$")
	local Ply = HuntId and Player(tonumber(HuntId))
	S.HuntTarget = IsValid(Ply) and Ply or nil
	local Infos = Assess(Base)
	local Focus = R.Target and R.Target.Ent or R.Rally and R.Rally.Ent
	for I, Info in ipairs(Infos) do
		if Info.Zone == Focus then table.remove(Infos, I) table.insert(Infos, 1, Info) break end
	end
	return R, Infos
end

--- Per-base general summary for probes and the menu: plan, army, reserve, counters and the exchange in cost units.
function Cmd.GeneralStats()
	local Out = {}
	for _, B in ipairs(PB.ActiveBases()) do
		local G = B.PBState and B.PBState.General
		if G then
			local St = G.Stats
			Out[B:GetFactionName()] = { plan = G.Plan, want = G.Want, vs = G.WantCls, army = G.Army, reserve = G.ResCost,
				assaults = St.Assaults, fallbacks = St.Fallbacks, letgo = St.Abandons, switches = St.Switches, groups = St.Groups,
				orders = St.Orders, evades = St.Evades, killed = St.KilledCost, lost = St.LostCost,
				exchange = St.LostCost > 0 and math.Round(St.KilledCost / St.LostCost, 2) or nil, plans = St.Plans }
		end
	end
	return Out
end

-- Main loop ---------------------------------------------------------------------------------------

PB.Sched.Every("commander", 1, function(Now)
	for _, Base in ipairs(PB.ActiveBases()) do
		local S = State(Base)
		local Dt = math.min(Now - (S.LastIncome or Now), 5)
		S.LastIncome = Now

		local Mine = Units.ForBase(Base)
		Base:SetUnitCount(#Mine + S.Pending)
		if Base.SetCapNow then Base:SetCapNow(Cmd.CapNow(Base, #Mine + S.Pending)) end

		if Base:GetBaseActive() then
			local Diff = PB.Difficulty[math.Clamp(Base:GetDifficulty(), 1, 4)]
			local Rate = (5 + 2.5 * Base:GetZonesHeld()) * Diff.Income * Base:GetIncomeMult()
			Base:SetPoints(math.min(MAX_POINTS, Base:GetPoints() + Rate * Dt))

			if Now >= S.ReplanAt then
				S.ReplanAt = Now + PLAN_EVERY
				local Done = PB.Sched.Span("commander.plan")
				local R, Infos = Strategize(Base, S, Mine)
				Done()
				Done = PB.Sched.Span("commander.infantry")
				if PB.Infantry then PB.Infantry.Plan(Base, Mine, Infos) end
				Done()
				Done = PB.Sched.Span("commander.produce")
				Yield(Base, S, Mine, Now)
				if Now >= (S.BackoffUntil or 0) then Produce(Base, S, Infos, #Mine, Now, R) end
				Done()
			end
		end
	end
end)

function Cmd.OnBaseRemoved(Base)
	-- Base-keyed state goes with the base: weak keys do not free a removed entity that other tables still name, and a
	-- dead base's infantry pinner table held whole dead vehicles (pb_debug_mem: 2 MB, 953 dead-entity keys after wars).
	if PB.Infantry and PB.Infantry.Pinners then PB.Infantry.Pinners[Base] = nil end
	if PB.Intel and PB.Intel.ByBase then PB.Intel.ByBase[Base] = nil end
	if V.LastByBase then V.LastByBase[Base] = nil end
	if Units.LastRelease then Units.LastRelease[Base] = nil end
	for _, U in ipairs(Units.ForBase(Base)) do U:Despawn(0) end
	for I = #V.Queue, 1, -1 do if V.Queue[I].Base == Base then table.remove(V.Queue, I) end end
	for _, Z in ipairs(PB.Zones.All()) do
		if Z:GetOwnerBase() == Base then Z:SetOwnerBase(NULL) Z:SetProgress(0) end
		if Z:GetCapBase() == Base then Z:SetCapBase(NULL) end
	end
end

-- What a purchase earned: how long the vehicle lasted and whether it killed anything (0..1).
hook.Add("PB_UnitDied", "PB_CmdLearn", function(U, Killer)
	-- Dead within seconds of driving off with no enemy involved: the vehicle breaks itself on this map (a dupe whose
	-- suspension or links fail). It counts as undrivable here, so after a few the roster stops offering it (V.Immobile).
	if not Killer and U.ActivatedAt and CurTime() - U.ActivatedAt < SELF_DEATH_WINDOW and U.Entry then
		PB.Vehicles.DriveReport(U.Entry, 0, "unit:" .. tostring(U.Id))
	end
	if not U.BuyCtx or not U.Entry or not U.Entry.ID then return end
	local Life = math.max(0, CurTime() - (U.Spawned or CurTime()))
	Cmd.Buy:Report(U.BuyCtx, U.Entry.ID, math.min(1, Life / 180 * 0.6 + math.min(U.Kills or 0, 2) * 0.2), "unit:" .. tostring(U.Id))
end)

-- A unit the liveness watchdog recycled never got anywhere: that purchase failed outright.
hook.Add("PB_UnitRecycled", "PB_CmdLearn", function(U)
	if U.Stalled and U.BuyCtx and U.Entry and U.Entry.ID then Cmd.Buy:Report(U.BuyCtx, U.Entry.ID, 0, "unit:" .. tostring(U.Id)) end
end)
