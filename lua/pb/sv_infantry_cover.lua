-- Infantry cover against vehicles (docs/R7_FINDINGS.md (b), the TPG-bot pattern), shoot-and-scoot and firing spots.
--
-- Around a squad, 15 candidate spots (3 distances x 5 yaws, centred on "away from the threat") get two brush-only
-- traces each: ground, and "hidden from the threat at crouch height". The 6 best are kept; each hidden one gets one more
-- trace: "a standing man sees the threat" (a hull-down firing spot = Peek). The set is cached 15 s, or until the squad or the
-- threat has moved far. Riflemen hide in it, the AT soldier fires from a Peek spot and runs to a hidden one after each
-- launch. On open ground (nothing hidden) riflemen screen forward and the AT soldier keeps the far side.
--
-- Cost: at most 15 * 2 + 6 = 36 traces per squad per 15 s, inside the 1 Hz squad think (PB.Sched budget).

local IsValid, Vector = IsValid, Vector
local Inf = PB.Infantry

local DISTS, YAWS, KEEP, TTL = { 170, 340, 540 }, { 0, -50, 50, -100, 100 }, 6, 15
local UP = Vector(0, 0, 1)
local Tr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local Out = Tr.output
local Cands = {}
for I = 1, #DISTS * #YAWS do Cands[I] = {} end

local function Blocked(A, B)
	Tr.start, Tr.endpos = A, B
	util.TraceLine(Tr)
	return Out.Hit
end

--- Up to 6 spots { Pos, Hidden, Peek } near From against a threat at Threat, best first (cached per squad).
function Inf.CoverSpots(Squad, From, Threat, Now)
	local C = Squad.Cover
	if C and Now < C.Until and C.From:DistToSqr(From) < 300 * 300 and C.Threat:DistToSqr(Threat) < 600 * 600 then return C.Spots end
	C = C or { Spots = {} }
	Squad.Cover = C
	C.From, C.Threat, C.Until = From * 1, Threat * 1, Now + TTL
	local Yaw = (From - Threat):Angle().y
	local Far = From:Distance(Threat)
	local N = 0
	for _, D in ipairs(DISTS) do
		for _, Y in ipairs(YAWS) do
			local P = From + Angle(0, Yaw + Y, 0):Forward() * D
			Tr.start, Tr.endpos = P + UP * 80, P - UP * 260
			util.TraceLine(Tr)
			if Out.Hit and not Out.StartSolid and Out.HitNormal.z > 0.7 then
				local G = Out.HitPos
				local Hidden = Blocked(Threat, G + UP * 36)
				N = N + 1
				local E = Cands[N]
				E.Pos, E.Hidden, E.Peek = G, Hidden, false
				-- hidden first, then farther from the threat, then shorter run
				E.S = (Hidden and 2 or 0) + math.Clamp((G:Distance(Threat) - Far) / 600, -0.5, 0.5) - D / 1500
			end
		end
	end
	table.sort(Cands, function(A, B) return (A.S or -9) > (B.S or -9) end)
	local Spots = C.Spots
	for I = 1, KEEP do
		local E = Cands[I]
		if I <= N and E.Pos then
			local S = Spots[I] or {}
			Spots[I] = S
			S.Pos, S.Hidden = E.Pos, E.Hidden
			S.Peek = E.Hidden and not Blocked(Threat, E.Pos + UP * 64)
		else
			Spots[I] = nil
		end
	end
	for I = 1, #Cands do Cands[I].S = nil end
	return Spots
end

local function Run(NPC, Pos)
	NPC.PB_Goal = Pos
	NPC:SetLastPosition(Pos)
	NPC:SetSchedule(SCHED_FORCED_GO_RUN)
end

--- After a launch: run to a hidden spot (else sideways), and keep the squad brain off him for a few seconds.
function Inf.Scoot(NPC, Squad, Threat, Now)
	local P = NPC:GetPos()
	local Best
	for _, S in ipairs(Inf.CoverSpots(Squad, P, Threat, Now)) do
		if S.Hidden and S.Pos:DistToSqr(P) > 90 * 90 then Best = S.Pos break end
	end
	if not Best then
		local Side = (Threat - P):Cross(UP)
		Side.z = 0
		Side:Normalize()
		Best = P + Side * (math.random() < 0.5 and -260 or 260)
	end
	NPC.PB_ScootUntil = Now + 3.5
	Run(NPC, Best)
end

--- The best target is hidden: go to a cached Peek spot, else one of six ring spots that can see it (TPG ring).
function Inf.SeekShot(NPC, Squad, TP, Now)
	if Now < (NPC.PB_ATSeek or 0) then return end
	NPC.PB_ATSeek = Now + 5
	local C = Squad.Cover
	if C and Now < C.Until and C.Threat:DistToSqr(TP) < 600 * 600 then
		for _, S in ipairs(C.Spots) do if S.Peek then Run(NPC, S.Pos) return end end
	end
	local Base = NPC:GetPos()
	local Yaw = (TP - Base):Angle().y
	for _, Dist in ipairs({ 220, 420 }) do
		for _, Off in ipairs({ 0, -60, 60 }) do
			local Spot = Base + Angle(0, Yaw + Off, 0):Forward() * Dist
			Tr.start, Tr.endpos = Spot + UP * 64, Spot - UP * 200
			util.TraceLine(Tr)
			if Out.Hit and not Out.StartSolid then
				local Ground = Out.HitPos
				if not Blocked(Ground + UP * 60, TP) then Run(NPC, Ground) return end
			end
		end
	end
end

--- Nearest hostile vehicle within Radius of the squad (shared AT target list), or nil.
function Inf.VehicleThreat(Squad, From, Now, Radius)
	if not Inf.ATTargets then return end
	local Best, BestD = nil, Radius * Radius
	for _, T in ipairs(Inf.ATTargets(Now)) do
		if T.P then
			local D = T.P:DistToSqr(From)
			if D < BestD and Inf.ATHostile(Squad, T) then Best, BestD = T, D end
		end
	end
	return Best
end

--- Squad posture against a hostile vehicle: riflemen to hidden spots (or screening forward on open ground), the AT
--- soldier left to the AT job (it peeks, fires and scoots). Returns true when it moved the squad.
function Inf.TakeCover(Squad, Members, Center, Threat, Now)
	local Spots = Inf.CoverSpots(Squad, Center, Threat, Now)
	local Hid = 0
	for _, S in ipairs(Spots) do if S.Hidden then Hid = Hid + 1 end end
	local Fwd = Threat - Center
	Fwd.z = 0
	Fwd:Normalize()
	local Side = Fwd:Cross(UP)
	local K, R = 0, 0
	for _, N in ipairs(Members) do
		if IsValid(N) and not N.PB_AT and Now >= (N.PB_ScootUntil or 0) then
			local Goal
			if Hid > 0 then
				K = K % Hid + 1
				local I = 0
				for _, S in ipairs(Spots) do if S.Hidden then I = I + 1 if I == K then Goal = S.Pos end end end
			else
				R = R + 1 -- open ground: a loose screen between the vehicle and the launcher, spread so one burst hits one man
				Goal = Center + Fwd * 260 + Side * ((R % 2 == 0 and 1 or -1) * math.ceil(R / 2) * 220)
			end
			if not (N.PB_Goal and N.PB_Goal:DistToSqr(Goal) < 120 * 120) and N:GetPos():DistToSqr(Goal) > 100 * 100 then Run(N, Goal) end
		end
	end
	return true
end
