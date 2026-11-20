-- Squad brains: escort slots, movement and the 4 Hz think task (split from sv_infantry.lua).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf = PB.Infantry

local SLOT_SPACING = Inf.SlotSpacing

local function Engaged(NPC)
	local E = NPC:GetEnemy()
	return IsValid(E) and E:GetPos():DistToSqr(NPC:GetPos()) < 3500 * 3500
end

local function MoveTo(NPC, Pos, Run)
	if NPC:GetPos():DistToSqr(Pos) < 200 * 200 then return end
	if NPC:IsCurrentSchedule(Run and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO) and NPC.PB_Goal and NPC.PB_Goal:DistToSqr(Pos) < 150 * 150 then return end
	NPC.PB_Goal = Pos
	NPC:SetLastPosition(Pos)
	NPC:SetSchedule(Run and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO)
end

-- Pinners: what our infantry is fighting right now, per base (a vehicle's unit, else the NPC or player). Friendly
-- vehicles weigh these up as targets (Unit:Sense): armour suppresses what pins the infantry. Marked by the 1 Hz squad
-- think, fresh for PIN_FRESH s; entries older than that are dropped whenever the base marks again, so each table holds
-- only the last few seconds' enemies.
local PIN_FRESH = 5
Inf.Pinners = Inf.Pinners or setmetatable({}, { __mode = "k" })
function Inf.MarkPinner(Base, E, Now)
	if not (Base and IsValid(E)) then return end
	local P = Inf.Pinners[Base]
	if not P then P = {} Inf.Pinners[Base] = P end
	for K, T in pairs(P) do if Now - T >= PIN_FRESH then P[K] = nil end end
	P[E.PB_Unit or E] = Now
end
function Inf.Pinning(Base, Key, Now)
	local P = Key and Inf.Pinners[Base]
	local T = P and P[Key]
	return T ~= nil and Now - T < PIN_FRESH
end

-- Close terrain around a vehicle (streets, woods): 3 or more of 4 world lines CLOSE_LEN long at hull height, diagonal
-- to its heading, hit brushes. Cached CLOSE_DT s per vehicle: at most 4 traces per escorted vehicle per 2 s.
local CLOSE_LEN, CLOSE_DT, SCREEN_LEAD = 900, 2, 300
local CloseTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local CFrom, CTo = Vector(), Vector()
local CLOSE_DIRS = { { 0.7071, 0.7071 }, { 0.7071, -0.7071 }, { -0.7071, 0.7071 }, { -0.7071, -0.7071 } }
function Inf.CloseTerrain(U, Now)
	if Now < (U.CloseAt or 0) then return U.Close end
	U.CloseAt = Now + CLOSE_DT
	local P = U.Pos
	local Hits = 0
	for I = 1, 4 do
		local D = CLOSE_DIRS[I]
		CFrom:SetUnpacked(P.x, P.y, P.z + 60)
		CTo:SetUnpacked(P.x + D[1] * CLOSE_LEN, P.y + D[2] * CLOSE_LEN, P.z + 60)
		CloseTr.start, CloseTr.endpos = CFrom, CTo
		util.TraceLine(CloseTr)
		if CloseTr.output.Hit then Hits = Hits + 1 end
		if Hits >= 3 or Hits + (4 - I) < 3 then break end -- decided
	end
	U.Close = Hits >= 3
	return U.Close
end

--- Screening: in close terrain, a vehicle advancing out of contact sends its squad ahead (the riflemen find the AT
--- ambush before the tank drives into it); in contact, they drop back behind the hull.
function Inf.Screening(U, Now, Moving)
	return Moving and not U.Target and Now - (U.ThreatTime or -99) > 10 and Inf.CloseTerrain(U, Now)
end

-- Slots behind the escorted vehicle: a shallow wedge on the side away from the threat; screening, a wedge ahead.
local function EscortSlots(Unit, Count, Squad, Screen)
	local Pos = Unit.Pos
	local Away
	if Screen then
		Away = Unit.Baseplate:GetForward()
	elseif Unit.Target and Unit.Target.Point then
		Away = (Pos - Unit.Target.Point)
	elseif Unit.ThreatDir and CurTime() - (Unit.ThreatTime or 0) < 20 then
		Away = -Unit.ThreatDir
	else
		Away = -Unit.Baseplate:GetForward() -- trail behind when no threat is known
	end
	Away.z = 0
	Away:Normalize()
	local Right = Away:Cross(Vector(0, 0, 1))
	local Back = (Unit.Footprint or 150) + 120 + (Screen and SCREEN_LEAD or 0)
	local Out = {}
	for I = 1, Count do
		local Side = (I % 2 == 0 and 1 or -1) * math.ceil(I / 2) * SLOT_SPACING * 0.8
		local Depth = Back + math.floor((I - 1) / 2) * 60
		Out[I] = Pos + Away * Depth + Right * Side
	end
	return Out
end

Inf.EscortSlots = EscortSlots

-- The squad "reach" outcome (sv_brain.lua, docs/BRAIN.md): one record per squad kind, shared and saved per map.
Inf.SQUAD_TOOLS = {
	direct      = { Prior = 0.6,  Min = 15, Max = 120 },
	flank_left  = { Prior = 0.4,  Min = 20, Max = 150 },
	flank_right = { Prior = 0.4,  Min = 20, Max = 150 },
	walk        = { Prior = 0.35, Min = 20, Max = 180 },
}
local FLANK_OFFSET, SQUAD_DONE2 = 800, 400 * 400

--- Keeps one reach attempt per squad order; returns the point to move to now and whether to run.
local function SquadReach(Squad, Goal, Now, Busy)
	if not PB.Brain then return Goal, true end
	Squad.Brain = Squad.Brain or PB.Brain.New("squad:" .. tostring(Squad.Kind), Inf.SQUAD_TOOLS)
	if Squad.ReachGoal ~= Goal then
		if Squad.Reach then Squad.Reach:Abort() end
		Squad.ReachGoal, Squad.ReachExclude, Squad.Reach, Squad.FlankDone = Goal, {}, nil, false
	end
	local function Left() return Squad.Pos:Distance(Goal) end
	if not Squad.Reach then
		local Outcome = string.format("sreach:%d:%d:%d:%d", math.floor(Squad.Pos.x / 4096), math.floor(Squad.Pos.y / 4096), math.floor(Goal.x / 4096), math.floor(Goal.y / 4096))
		Squad.Reach = Squad.Brain:Begin(Outcome, { Progress = Left, Done = function() return Squad.Pos:DistToSqr(Goal) < SQUAD_DONE2 end,
			Gain = 150, Stall = 15, Expected = Left() / 150 + 10 }, Now, Squad.ReachExclude)
		Squad.FlankDone = false
	end
	local Try = Squad.Reach
	if Busy then Try:Hold(1) end
	local St = Try:Step(Now)
	if St == "done" then Squad.Reach = nil return Goal, false end
	if St ~= "running" then
		Squad.ReachExclude[Try.Key] = true
		Squad.Reach = nil
		return SquadReach(Squad, Goal, Now, false)
	end
	local K = Try.Key
	if (K == "flank_left" or K == "flank_right") and not Squad.FlankDone then
		local Dir = Goal - Squad.Pos
		Dir.z = 0
		Dir:Normalize()
		local Side = Vector(-Dir.y, Dir.x, 0) * (K == "flank_left" and FLANK_OFFSET or -FLANK_OFFSET)
		local Mid = (Squad.Pos + Goal) * 0.5 + Side
		if Squad.Pos:DistToSqr(Mid) < 400 * 400 then Squad.FlankDone = true else return Mid, true end
	end
	return Goal, K ~= "walk"
end

local function ATIndex(Members)
	for I, N in ipairs(Members) do if IsValid(N) and N.PB_AT then return I end end
end

local function ThinkSquad(Squad, Now)
	local Members = Squad.Members
	if #Members == 0 then return end
	if PB.Escort and Squad.EscortPly then PB.Escort.Think(Squad) end -- a player's escort: the goal follows the player

	-- Escort lost? Fall back to the escort's last order.
	local U = Squad.Escort
	if U and not U.Alive then
		Inf.Attach(Squad, nil)
		U = nil
	end

	local Fighting = false
	for _, N in ipairs(Members) do if IsValid(N) and Engaged(N) then Fighting = true Inf.MarkPinner(Squad.Base, N:GetEnemy(), Now) break end end

	if U and U.Activated and U.Pos and IsValid(U.Baseplate) then -- baseplate can be gone before the unit notices it died
		local Moving = U.Vel and U.Vel:Length() > 60
		local Screen = Inf.Screening(U, Now, Moving)
		Squad.Screening = Screen or nil
		local Slots = EscortSlots(U, #Members, Squad, Screen)
		local Deep = #Members -- the AT soldier takes the deepest slot, the riflemen screen him
		for I, N in ipairs(Members) do
			if IsValid(N) and Now >= (N.PB_ScootUntil or 0) then
				local S = I
				if N.PB_AT then S = Deep elseif I == Deep then S = ATIndex(Members) or I end
				-- Engaged soldiers fight on unless the tank is pulling away from them.
				local Gap = N:GetPos():DistToSqr(U.Pos)
				if not Engaged(N) or (Moving and Gap > 1200 * 1200) then MoveTo(N, Slots[S], Moving or Gap > 600 * 600) end
			end
		end
		Squad.Pos = U.Pos
		return
	end

	local Order = Squad.Order
	if not Order then return end
	local Goal = Order.Pos
	local SumPos, Count = Vector(), 0
	for _, N in ipairs(Members) do
		if IsValid(N) then SumPos:Add(N:GetPos()) Count = Count + 1 end
	end
	if Count == 0 then return end
	Squad.Pos = SumPos / Count

	if Fighting then SquadReach(Squad, Goal, Now, true) return end -- let the engine squad AI handle the contact
	-- A hostile vehicle inside launch range: hide the riflemen, let the AT job peek, fire and scoot (sv_infantry_cover).
	-- Armour inside half the range (every launch range); a light/fast vehicle as soon as it is inside the light reach,
	-- because its autocannon out-ranges the squad (scatter on contact).
	local Aim, R = PB.ATAim, PB.CV.ATRange:GetFloat()
	local Threat = Inf.VehicleThreat and Inf.VehicleThreat(Squad, Squad.Pos, Now, R * Aim.LIGHT_REACH)
	-- Cover is bounded: 25 s against one threat, then 30 s of carrying on with the order (the AT soldier keeps
	-- engaging). A vehicle parked in range used to pin the squad in cover forever.
	if Threat and Now < (Squad.CoverBreakUntil or 0) then Threat = nil end
	if Threat and (Aim.IsLight(Threat.Role) or Threat.P:DistToSqr(Squad.Pos) < R * R * 0.25) then
		Squad.CoverSince = Squad.CoverSince or Now
		if Now - Squad.CoverSince > 25 then
			Squad.CoverSince, Squad.CoverBreakUntil = nil, Now + 30
			Inf.CoverBreaks = (Inf.CoverBreaks or 0) + 1
		else
			Inf.TakeCover(Squad, Members, Squad.Pos, Threat.P, Now)
			SquadReach(Squad, Goal, Now, true)
			return
		end
	else
		Squad.CoverSince = nil
	end
	local Target, Run = SquadReach(Squad, Goal, Now, false)
	local Dir = Target - Squad.Pos
	Dir.z = 0
	Dir:Normalize()
	local Far = Run and Squad.Pos:DistToSqr(Target) > 900 * 900
	for I, N in ipairs(Members) do
		if IsValid(N) and Now >= (N.PB_ScootUntil or 0) then
			-- riflemen lead, ringed a little ahead of the goal; the AT soldier trails behind them
			local At = N.PB_AT and Target - Dir * 220 or Target + Dir * 60 + Angle(0, I * (360 / #Members), 0):Forward() * SLOT_SPACING
			MoveTo(N, At, Far)
		end
	end
end

PB.Sched.Every("infantry_think", 0.25, function(Now)
	-- Spread squads across ticks: each squad thinks once a second.
	for _, S in ipairs(Inf.Squads) do
		if Now >= S.NextThink then
			S.NextThink = Now + 1
			local Ok, Err = pcall(ThinkSquad, S, Now)
			if not Ok then ErrorNoHaltWithStack("[PB] squad " .. S.Id .. ": " .. tostring(Err) .. "\n") end
			if not PB.Sched.HasBudget() then break end
		end
	end
end)
