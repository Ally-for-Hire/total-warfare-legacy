-- Distant war (docs/AMBIENCE.md): the war is heard and glimpsed from anywhere on the map. PB already knows when its
-- guns fire, vehicles die and squads trade fire; every SEND_DT it tells each player about the few that happened beyond
-- normal earshot (NEAR..FAR from them), and their client plays a directional rumble after the real sound delay plus a
-- flash on the horizon (cl_ambience.lua). Cost: a fixed queue (no allocation per event), one small message a second or
-- two per player while there is fighting, nothing when there is none. Players opt out with pb_ambience 0.

PB = PB or {}
PB.Amb = PB.Amb or {}
local A = PB.Amb

A.KIND = { Gun = 0, Death = 1, Rifles = 2 }
local MAX_Q, MAX_SEND, SEND_DT = 24, 6, 0.5
local NEAR2, FAR2 = 4500 * 4500, 80000 * 80000

local Q, QN = A.Q or {}, 0
A.Q = Q
A.Sent = A.Sent or 0

--- Size class 0-3 from an ACF calibre in mm (small arms / autocannon, medium, large, huge).
function A.SizeOf(Caliber)
	local C = tonumber(Caliber) or 0
	return C >= 130 and 3 or (C >= 90 and 2 or (C >= 50 and 1 or 0))
end

--- Queues one event at Pos (kind A.KIND.*, size 0-3). Over MAX_Q per send interval the rest are dropped.
function A.Event(Pos, Kind, Size)
	if QN >= MAX_Q or not Pos then return end
	QN = QN + 1
	local E = Q[QN]
	if not E then E = {} Q[QN] = E end
	E.X, E.Y, E.Z, E.K, E.S = Pos.x, Pos.y, Pos.z, Kind, Size or 1
end

--- Map coordinates to 16 bits at 2 u (covers +-65536 u, past the largest Source maps).
local function Q16(V) return math.Clamp(math.floor(V / 2 + 0.5), -32768, 32767) end
A.Q16 = Q16

local Sel = {}
-- Deaths first, then by size: one numeric score, so the order is total (a valid table.sort comparator).
local function Score(E) return (E.K == 1 and 8 or 0) + E.S end
local function Bigger(X, Y) return Score(X) > Score(Y) end
--- Events for one listener at Eye: beyond earshot, inside FAR, at most MAX_SEND (the largest first when over).
function A.Pick(Eye, Out)
	local N = 0
	for I = 1, QN do
		local E = Q[I]
		local Dx, Dy, Dz = E.X - Eye.x, E.Y - Eye.y, E.Z - Eye.z
		local D2 = Dx * Dx + Dy * Dy + Dz * Dz
		if D2 > NEAR2 and D2 < FAR2 then N = N + 1 Out[N] = E end
	end
	for I = N + 1, #Out do Out[I] = nil end
	if N > MAX_SEND then
		table.sort(Out, Bigger)
		for I = MAX_SEND + 1, N do Out[I] = nil end
		N = MAX_SEND
	end
	return N
end

function A.Flush()
	if QN == 0 then return end
	for _, P in ipairs(player.GetHumans()) do
		if P:GetInfoNum("pb_ambience", 1) ~= 0 then
			local N = A.Pick(P:EyePos(), Sel)
			if N > 0 then
				net.Start(PB.Net.Amb)
				net.WriteUInt(N, 3)
				for I = 1, N do
					local E = Sel[I]
					net.WriteInt(Q16(E.X), 16) net.WriteInt(Q16(E.Y), 16) net.WriteInt(Q16(E.Z), 16)
					net.WriteUInt(E.K, 2) net.WriteUInt(E.S, 2)
				end
				net.Send(P)
				A.Sent = A.Sent + N
			end
		end
	end
	QN = 0
end

function A.Pending() return QN end

if PB.Sched and PB.Sched.Every then PB.Sched.Every("ambience", SEND_DT, A.Flush) end

-- Capture stingers: each player hears what a zone changing hands means to them. Their side took it (1), their side lost
-- it (2), or, without a side, a zone changed hands within STING_NEAR of them (3). pb_stingers 0 on the client: none.
local STING_NEAR2 = 8000 * 8000
local function Sting(Z, Base, Lost)
	if not (IsValid(Z) and IsValid(Base)) then return end
	local ZPos = Z:GetPos()
	for _, P in ipairs(player.GetHumans()) do
		if P:GetInfoNum("pb_stingers", 1) ~= 0 then
			local Mine = PB.PlayerBase and PB.PlayerBase(P)
			local Kind
			if IsValid(Mine) then
				local Friendly = not PB.BasesHostile(Mine, Base)
				if Lost and Friendly then Kind = 2 elseif not Lost and Friendly then Kind = 1 end
			elseif not Lost and P:GetPos():DistToSqr(ZPos) < STING_NEAR2 then
				Kind = 3
			end
			if Kind then
				net.Start(PB.Net.Zone)
				net.WriteUInt(Kind, 2)
				net.Send(P)
			end
		end
	end
end
A.Sting = Sting

-- Radio barks: a side's players hear its radio when one of its vehicles spots an enemy (1), when it loses one (2) and
-- when one breaks contact and relocates (3). At most one per side and kind every BARK_GAP s, so the radio stays rare.
local BARK_GAP = 20
local BarkAt = setmetatable({}, { __mode = "k" })
function A.Bark(Base, Kind)
	if not IsValid(Base) or not (PB.Net and PB.Net.Bark) then return false end
	local Now = CurTime()
	local T = BarkAt[Base]
	if not T then T = {} BarkAt[Base] = T end
	if Now < (T[Kind] or 0) then return false end
	T[Kind] = Now + BARK_GAP
	local Sent = false
	for _, P in ipairs(player.GetHumans()) do
		local Mine = PB.PlayerBase and PB.PlayerBase(P)
		if IsValid(Mine) and not PB.BasesHostile(Mine, Base) and P:GetInfoNum("pb_radio", 1) ~= 0 then
			net.Start(PB.Net.Bark)
			net.WriteUInt(Kind, 2)
			net.Send(P)
			Sent = true
		end
	end
	return Sent
end

if hook then
	hook.Add("PB_ZoneCaptured", "PB_Stinger", function(Z, Base) Sting(Z, Base, false) end)
	hook.Add("PB_ZoneLost", "PB_Stinger", function(Z, Owner) Sting(Z, Owner, true) end)
	hook.Add("PB_UnitDied", "PB_Ambience", function(U)
		if U and U.Pos then A.Event(U.Pos, A.KIND.Death, 3) end
		if U and IsValid(U.Base) then A.Bark(U.Base, 2) end
	end)
end
