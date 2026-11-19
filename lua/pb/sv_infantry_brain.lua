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

-- Slots behind the escorted vehicle: a shallow wedge on the side away from the threat.
local function EscortSlots(Unit, Count, Squad)
	local Pos = Unit.Pos
	local Away
	if Unit.Target and Unit.Target.Point then
		Away = (Pos - Unit.Target.Point)
	elseif Unit.ThreatDir and CurTime() - (Unit.ThreatTime or 0) < 20 then
		Away = -Unit.ThreatDir
	else
		Away = -Unit.Baseplate:GetForward() -- trail behind when no threat is known
	end
	Away.z = 0
	Away:Normalize()
	local Right = Away:Cross(Vector(0, 0, 1))
	local Back = (Unit.Footprint or 150) + 120
	local Out = {}
	for I = 1, Count do
		local Side = (I % 2 == 0 and 1 or -1) * math.ceil(I / 2) * SLOT_SPACING * 0.8
		local Depth = Back + math.floor((I - 1) / 2) * 60
		Out[I] = Pos + Away * Depth + Right * Side
	end
	return Out
end

local function ATIndex(Members)
	for I, N in ipairs(Members) do if IsValid(N) and N.PB_AT then return I end end
end

local function ThinkSquad(Squad, Now)
	local Members = Squad.Members
	if #Members == 0 then return end

	-- Escort lost? Fall back to the escort's last order.
	local U = Squad.Escort
	if U and not U.Alive then
		Inf.Attach(Squad, nil)
		U = nil
	end

	local Fighting = false
	for _, N in ipairs(Members) do if IsValid(N) and Engaged(N) then Fighting = true break end end

	if U and U.Activated and U.Pos and IsValid(U.Baseplate) then -- baseplate can be gone before the unit notices it died
		local Slots = EscortSlots(U, #Members, Squad)
		local Moving = U.Vel and U.Vel:Length() > 60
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

	if Fighting then return end -- let the engine squad AI handle the contact
	-- A hostile vehicle inside launch range: hide the riflemen, let the AT job peek, fire and scoot (sv_infantry_cover).
	-- Armour inside half the range (every launch range); a light/fast vehicle as soon as it is inside the light reach,
	-- because its autocannon out-ranges the squad (scatter on contact).
	local Aim, R = PB.ATAim, PB.CV.ATRange:GetFloat()
	local Threat = Inf.VehicleThreat and Inf.VehicleThreat(Squad, Squad.Pos, Now, R * Aim.LIGHT_REACH)
	if Threat and (Aim.IsLight(Threat.Role) or Threat.P:DistToSqr(Squad.Pos) < R * R * 0.25) then
		Inf.TakeCover(Squad, Members, Squad.Pos, Threat.P, Now)
		return
	end
	local Dir = Goal - Squad.Pos
	Dir.z = 0
	Dir:Normalize()
	local Far = Squad.Pos:DistToSqr(Goal) > 900 * 900
	for I, N in ipairs(Members) do
		if IsValid(N) and Now >= (N.PB_ScootUntil or 0) then
			-- riflemen lead, ringed a little ahead of the goal; the AT soldier trails behind them
			local At = N.PB_AT and Goal - Dir * 220 or Goal + Dir * 60 + Angle(0, I * (360 / #Members), 0):Forward() * SLOT_SPACING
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
