-- Per-base strategic AI: income, zone priorities, force assignment and vehicle selection.
-- Event-driven replans (zone captured/lost, unit ready/died) plus a slow periodic pass.

PB.Commander = PB.Commander or {}
local Cmd = PB.Commander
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

local function OrderFor(Info, Base, U)
	local Z = Info.Zone
	local ZPos, R = Z:GetPos(), Z:GetRadius()
	if Info.Mine then
		-- Defend: take a firing position on the threatened side, inside the zone.
		local Dir = Info.ThreatPos and (Info.ThreatPos - ZPos) or (ZPos - Base:GetPos())
		Dir.z = 0
		Dir:Normalize()
		local Side = Angle(0, math.Rand(-35, 35), 0)
		Dir:Rotate(Side)
		return { Type = "defend", Zone = Z, Pos = ZPos + Dir * R * 0.55 }
	end
	local Off = VectorRand() * Vector(R * 0.35, R * 0.35, 0)
	return { Type = Info.Threat > 0 and "attack" or "capture", Zone = Z, Pos = ZPos + Off }
end

-- Force assignment --------------------------------------------------------------------------------

local function Plan(Base, MyUnits)
	local Infos = Assess(Base)
	local ByZone = {}
	for _, I in ipairs(Infos) do ByZone[I.Zone] = I end

	local Free = {}
	for _, U in ipairs(MyUnits) do
		if U.Activated and U.Alive and not (U.Order and U.Order.Type == "retreat") then
			local Cur = U.Order and U.Order.Zone
			local Info = Cur and ByZone[Cur]
			-- Stickiness: keep working the current zone while it still needs power.
			if Info and Info.Assigned < math.max(Info.Need, Info.Mine and 0 or 1) then
				Info.Assigned = Info.Assigned + U.Power
			else
				Free[#Free + 1] = U
			end
		end
	end

	local function TakeNearest(Pos, PreferRole)
		local Best, BestI, BestScore = nil, nil, math.huge
		for I, U in ipairs(Free) do
			local Score = U.Pos:Distance(Pos)
			if PreferRole == "LT" and not U.Traits.Capturer then Score = Score * 1.6
			elseif PreferRole and PreferRole ~= "LT" and U.Role ~= PreferRole then Score = Score * 1.6 end
			if Score < BestScore then Best, BestI, BestScore = U, I, Score end
		end
		if BestI then table.remove(Free, BestI) end
		return Best
	end

	for _, Info in ipairs(Infos) do
		local Prefer = (not Info.Mine and Info.Threat == 0) and "LT" or (Info.Threat > 1.5 and "MBT" or nil)
		while Info.Assigned < Info.Need and #Free > 0 do
			local U = TakeNearest(Info.Zone:GetPos(), Prefer)
			U:SetOrder(OrderFor(Info, Base, U))
			Info.Assigned = Info.Assigned + U.Power
		end
		if #Free == 0 then break end
	end

	-- Leftovers: reinforce the top priority zone, or push toward the nearest enemy base.
	for _, U in ipairs(Free) do
		local Top = Infos[1]
		if Top then
			if not (U.Order and U.Order.Zone == Top.Zone) then U:SetOrder(OrderFor(Top, Base, U)) end
		elseif not U.Order then
			local Enemy, BestD = nil, math.huge
			for _, B in ipairs(PB.ActiveBases()) do
				if PB.BasesHostile(B, Base) then
					local D = B:GetPos():Distance(U.Pos)
					if D < BestD then Enemy, BestD = B, D end
				end
			end
			if Enemy then
				local Dir = (U.Pos - Enemy:GetPos()):GetNormalized()
				U:SetOrder({ Type = "attack", Pos = Enemy:GetPos() + Dir * (Enemy:GetExclusion() + 900) })
			end
		end
	end

	return Infos
end

-- Production --------------------------------------------------------------------------------------

local function Roster(Base)
	local Out = {}
	local Allowed = Base.PBState.Roster
	local Restricted = next(Allowed) ~= nil
	for ID, E in pairs(V.Library) do
		if E.Enabled and not E.Error and not E.Immobile and E.Mobility ~= "Aircraft" and (not Restricted or Allowed[ID]) then Out[#Out + 1] = E end
	end
	-- Entries with an error from an earlier attempt get another chance only when nothing else exists.
	if #Out == 0 then
		for ID, E in pairs(V.Library) do
			if E.Enabled and not E.Immobile and E.Mobility ~= "Aircraft" and (not Restricted or Allowed[ID]) then Out[#Out + 1] = E end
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

local function Produce(Base, S, Infos, Live, Now)
	if not PB.Nav.Ready then return end
	if #player.GetHumans() < PB.CV.MinPlayers:GetInt() then return end
	if Live + S.Pending >= Base:GetMaxUnits() then return end
	if #Units.All() + #V.Queue >= PB.CV.MaxUnits:GetInt() then return end
	if S.Pending > 0 then return end -- one in the pipe at a time per base

	local Options = Roster(Base)
	if #Options == 0 then return end

	local Want = WantedRole(Infos, Base)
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
			if U then U.BuyCtx = BuyCtx end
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

-- Main loop ---------------------------------------------------------------------------------------

PB.Sched.Every("commander", 1, function(Now)
	for _, Base in ipairs(PB.ActiveBases()) do
		local S = State(Base)
		local Dt = math.min(Now - (S.LastIncome or Now), 5)
		S.LastIncome = Now

		local Mine = Units.ForBase(Base)
		Base:SetUnitCount(#Mine + S.Pending)

		if Base:GetBaseActive() then
			local Diff = PB.Difficulty[math.Clamp(Base:GetDifficulty(), 1, 4)]
			local Rate = (5 + 2.5 * Base:GetZonesHeld()) * Diff.Income * Base:GetIncomeMult()
			Base:SetPoints(math.min(MAX_POINTS, Base:GetPoints() + Rate * Dt))

			if Now >= S.ReplanAt then
				S.ReplanAt = Now + PLAN_EVERY
				local Done = PB.Sched.Span("commander.plan")
				local Infos = Plan(Base, Mine)
				Done()
				Done = PB.Sched.Span("commander.infantry")
				if PB.Infantry then PB.Infantry.Plan(Base, Mine, Infos) end
				Done()
				Done = PB.Sched.Span("commander.produce")
				if Now >= (S.BackoffUntil or 0) then Produce(Base, S, Infos, #Mine, Now) end
				Done()
			end
		end
	end
end)

function Cmd.OnBaseRemoved(Base)
	for _, U in ipairs(Units.ForBase(Base)) do U:Despawn(0) end
	for I = #V.Queue, 1, -1 do if V.Queue[I].Base == Base then table.remove(V.Queue, I) end end
	for _, Z in ipairs(PB.Zones.All()) do
		if Z:GetOwnerBase() == Base then Z:SetOwnerBase(NULL) Z:SetProgress(0) end
		if Z:GetCapBase() == Base then Z:SetCapBase(NULL) end
	end
end

-- What a purchase earned: how long the vehicle lasted and whether it killed anything (0..1).
hook.Add("PB_UnitDied", "PB_CmdLearn", function(U)
	if not U.BuyCtx or not U.Entry or not U.Entry.ID then return end
	local Life = math.max(0, CurTime() - (U.Spawned or CurTime()))
	Cmd.Buy:Report(U.BuyCtx, U.Entry.ID, math.min(1, Life / 180 * 0.6 + math.min(U.Kills or 0, 2) * 0.2), "unit:" .. tostring(U.Id))
end)

-- A unit the liveness watchdog recycled never got anywhere: that purchase failed outright.
hook.Add("PB_UnitRecycled", "PB_CmdLearn", function(U)
	if U.Stalled and U.BuyCtx and U.Entry and U.Entry.ID then Cmd.Buy:Report(U.BuyCtx, U.Entry.ID, 0, "unit:" .. tostring(U.Id)) end
end)
