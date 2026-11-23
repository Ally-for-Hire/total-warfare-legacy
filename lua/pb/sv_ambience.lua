-- Distant war (dev/docs/AMBIENCE.md): the war is heard and glimpsed from anywhere on the map. PB already knows when its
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
function A.SizeOf(caliber)
	local c = tonumber(caliber) or 0
	return c >= 130 and 3 or (c >= 90 and 2 or (c >= 50 and 1 or 0))
end

--- Queues one event at Pos (kind A.KIND.*, size 0-3). Over MAX_Q per send interval the rest are dropped.
function A.Event(pos, kind, size)
	if QN >= MAX_Q or not pos then return end
	QN = QN + 1
	local e = Q[QN]
	if not e then e = {} Q[QN] = e end
	e.X, e.Y, e.Z, e.K, e.S = pos.x, pos.y, pos.z, kind, size or 1
end

--- Map coordinates to 16 bits at 2 u (covers +-65536 u, past the largest Source maps).
local function Q16(v) return math.Clamp(math.floor(v / 2 + 0.5), -32768, 32767) end
A.Q16 = Q16

local Sel = {}
-- Deaths first, then by size: one numeric score, so the order is total (a valid table.sort comparator).
local function Score(e) return (e.K == 1 and 8 or 0) + e.S end
local function Bigger(x, y) return Score(x) > Score(y) end
--- Events for one listener at Eye: beyond earshot, inside FAR, at most MAX_SEND (the largest first when over).
function A.Pick(eye, out)
	local n = 0
	for i = 1, QN do
		local e = Q[i]
		local dx, dy, dz = e.X - eye.x, e.Y - eye.y, e.Z - eye.z
		local d2 = dx * dx + dy * dy + dz * dz
		if d2 > NEAR2 and d2 < FAR2 then n = n + 1 out[n] = e end
	end
	for i = n + 1, #out do out[i] = nil end
	if n > MAX_SEND then
		table.sort(out, Bigger)
		for i = MAX_SEND + 1, n do out[i] = nil end
		n = MAX_SEND
	end
	return n
end

function A.Flush()
	if QN == 0 then return end
	for _, p in ipairs(player.GetHumans()) do
		if p:GetInfoNum("pb_ambience", 1) ~= 0 then
			local n = A.Pick(p:EyePos(), Sel)
			if n > 0 then
				net.Start(PB.Net.Amb)
				net.WriteUInt(n, 3)
				for i = 1, n do
					local e = Sel[i]
					net.WriteInt(Q16(e.X), 16) net.WriteInt(Q16(e.Y), 16) net.WriteInt(Q16(e.Z), 16)
					net.WriteUInt(e.K, 2) net.WriteUInt(e.S, 2)
				end
				net.Send(p)
				A.Sent = A.Sent + n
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
local function Sting(z, base, lost)
	if not (IsValid(z) and IsValid(base)) then return end
	local zPos = z:GetPos()
	for _, p in ipairs(player.GetHumans()) do
		if p:GetInfoNum("pb_stingers", 1) ~= 0 then
			local mine = PB.PlayerBase and PB.PlayerBase(p)
			local kind
			if IsValid(mine) then
				local friendly = not PB.BasesHostile(mine, base)
				if lost and friendly then kind = 2 elseif not lost and friendly then kind = 1 end
			elseif not lost and p:GetPos():DistToSqr(zPos) < STING_NEAR2 then
				kind = 3
			end
			if kind then
				net.Start(PB.Net.Zone)
				net.WriteUInt(kind, 2)
				net.Send(p)
			end
		end
	end
end
A.Sting = Sting

-- Radio barks: a side's players hear its radio when one of its vehicles spots an enemy (1), when it loses one (2) and
-- when one breaks contact and relocates (3). At most one per side and kind every BARK_GAP s, so the radio stays rare.
local BARK_GAP = 20
local BarkAt = setmetatable({}, { __mode = "k" })
function A.Bark(base, kind)
	if not IsValid(base) or not (PB.Net and PB.Net.Bark) then return false end
	local now = CurTime()
	local t = BarkAt[base]
	if not t then t = {} BarkAt[base] = t end
	if now < (t[kind] or 0) then return false end
	t[kind] = now + BARK_GAP
	local sent = false
	for _, p in ipairs(player.GetHumans()) do
		local mine = PB.PlayerBase and PB.PlayerBase(p)
		if IsValid(mine) and not PB.BasesHostile(mine, base) and p:GetInfoNum("pb_radio", 1) ~= 0 then
			net.Start(PB.Net.Bark)
			net.WriteUInt(kind, 2)
			net.Send(p)
			sent = true
		end
	end
	return sent
end

-- Battle cam (cl_ambience.lua): every 2 s the war's action, the dearest vehicle hit within ACTION_LIFE s (its value
-- fading with the hit's age), else the hot zone, goes to every client as Global2 PB_Action (its baseplate or the zone)
-- with a label. A pick is kept ACTION_KEEP s unless it is over, so the camera does not flick between fights.
A.ACTION_LIFE, A.ACTION_KEEP = 8, 5

--- The unit in Units worth watching at Now, or nil.
function A.Action(units, now)
	local best, bs = nil, 0
	for _, u in ipairs(units) do
		local age = now - (u.LastHit or 0)
		if u.Alive and (u.LastHit or 0) > 0 and age < A.ACTION_LIFE then
			local sc = (u.Price or 100) * (1 - age / A.ACTION_LIFE)
			if sc > bs then best, bs = u, sc end
		end
	end
	return best
end

local Watch, WatchAt = nil, 0
local function ActionTick(now)
	if not SetGlobal2Entity then return end
	local live = Watch and Watch.Alive and now - (Watch.LastHit or 0) < A.ACTION_LIFE
	if not live or now - WatchAt >= A.ACTION_KEEP then
		local u = A.Action(PB.Units.All(), now)
		if u ~= Watch then Watch, WatchAt = u, now end
	end
	local u, ent, what = Watch, NULL, ""
	if u and u.Alive and IsValid(u.Baseplate) then
		ent = u.Baseplate
		what = tostring(u.Entry and u.Entry.Name or "vehicle") .. (IsValid(u.Base) and (" (" .. u.Base:GetFactionName() .. ")") or "") .. " under fire"
	else
		local z = PB.War and PB.War.Hot
		if IsValid(z) then ent, what = z, (z.GetZoneName and z:GetZoneName() or "Hot zone") .. ": the hot zone" end
	end
	SetGlobal2Entity("PB_Action", ent)
	SetGlobal2String("PB_ActionWhat", what)
end
if PB.Sched and PB.Sched.Every then PB.Sched.Every("battle_action", 2, ActionTick) end

if hook then
	hook.Add("PB_ZoneCaptured", "PB_Stinger", function(z, base) Sting(z, base, false) end)
	hook.Add("PB_ZoneLost", "PB_Stinger", function(z, owner) Sting(z, owner, true) end)
	hook.Add("PB_UnitDied", "PB_Ambience", function(u)
		if u and u.Pos then A.Event(u.Pos, A.KIND.Death, 3) end
		if u and IsValid(u.Base) then A.Bark(u.Base, 2) end
	end)
end
