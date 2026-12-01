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

local queue, queueN = A.Q or {}, 0
A.Q = queue
A.Sent = A.Sent or 0

--- Size class 0-3 from an ACF calibre in mm (small arms / autocannon, medium, large, huge).
function A.SizeOf(caliber)
	local mm = tonumber(caliber) or 0
	return mm >= 130 and 3 or (mm >= 90 and 2 or (mm >= 50 and 1 or 0))
end

--- Queues one event at Pos (kind A.KIND.*, size 0-3). Over MAX_Q per send interval the rest are dropped.
function A.Event(pos, kind, size)
	if queueN >= MAX_Q or not pos then return end
	queueN = queueN + 1
	local slot = queue[queueN]
	if not slot then slot = {} queue[queueN] = slot end
	slot.X, slot.Y, slot.Z, slot.K, slot.S = pos.x, pos.y, pos.z, kind, size or 1
end

--- Map coordinates to 16 bits at 2 u (covers +-65536 u, past the largest Source maps).
local function Q16(value) return math.Clamp(math.floor(value / 2 + 0.5), -32768, 32767) end
A.Q16 = Q16

local selected = {}
-- Deaths first, then by size: one numeric score, so the order is total (a valid table.sort comparator).
local function Score(ev) return (ev.K == 1 and 8 or 0) + ev.S end
local function Bigger(a, b) return Score(a) > Score(b) end
--- Events for one listener at Eye: beyond earshot, inside FAR, at most MAX_SEND (the largest first when over).
function A.Pick(eye, out)
	local count = 0
	for i = 1, queueN do
		local ev = queue[i]
		local dx, dy, dz = ev.X - eye.x, ev.Y - eye.y, ev.Z - eye.z
		local distSqr = dx * dx + dy * dy + dz * dz
		if distSqr > NEAR2 and distSqr < FAR2 then count = count + 1 out[count] = ev end
	end
	for i = count + 1, #out do out[i] = nil end
	if count > MAX_SEND then
		table.sort(out, Bigger)
		for i = MAX_SEND + 1, count do out[i] = nil end
		count = MAX_SEND
	end
	return count
end

function A.Flush()
	if queueN == 0 then return end
	for _, listener in ipairs(player.GetHumans()) do
		if listener:GetInfoNum("pb_ambience", 1) ~= 0 then
			local count = A.Pick(listener:EyePos(), selected)
			if count > 0 then
				net.Start(PB.Net.Amb)
				net.WriteUInt(count, 3)
				for i = 1, count do
					local ev = selected[i]
					net.WriteInt(Q16(ev.X), 16) net.WriteInt(Q16(ev.Y), 16) net.WriteInt(Q16(ev.Z), 16)
					net.WriteUInt(ev.K, 2) net.WriteUInt(ev.S, 2)
				end
				net.Send(listener)
				A.Sent = A.Sent + count
			end
		end
	end
	queueN = 0
end

function A.Pending() return queueN end

timer.Create("PB_Ambience", SEND_DT, 0, function() if PB.CV.Enabled:GetBool() then A.Flush(CurTime()) end end)

-- Capture stingers: each player hears what a zone changing hands means to them. Their side took it (1), their side lost
-- it (2), or, without a side, a zone changed hands within STING_NEAR of them (3). pb_stingers 0 on the client: none.
local STING_NEAR2 = 8000 * 8000
local function Sting(zone, base, lost)
	if not (IsValid(zone) and IsValid(base)) then return end
	local zonePos = zone:GetPos()
	for _, listener in ipairs(player.GetHumans()) do
		if listener:GetInfoNum("pb_stingers", 1) ~= 0 then
			local mine = PB.PlayerBase and PB.PlayerBase(listener)
			local kind
			if IsValid(mine) then
				local friendly = not PB.BasesHostile(mine, base)
				if lost and friendly then kind = 2 elseif not lost and friendly then kind = 1 end
			elseif not lost and listener:GetPos():DistToSqr(zonePos) < STING_NEAR2 then
				kind = 3
			end
			if kind then
				net.Start(PB.Net.Zone)
				net.WriteUInt(kind, 2)
				net.Send(listener)
			end
		end
	end
end
A.Sting = Sting

-- Radio barks: a side's players hear its radio when one of its vehicles spots an enemy (1), when it loses one (2) and
-- when one breaks contact and relocates (3). At most one per side and kind every BARK_GAP s, so the radio stays rare.
local BARK_GAP = 20
local lastBarkByBase = setmetatable({}, { __mode = "k" })
function A.Bark(base, kind)
	if not IsValid(base) or not (PB.Net and PB.Net.Bark) then return false end
	local now = CurTime()
	local lastByKind = lastBarkByBase[base]
	if not lastByKind then lastByKind = {} lastBarkByBase[base] = lastByKind end
	if now < (lastByKind[kind] or 0) then return false end
	lastByKind[kind] = now + BARK_GAP
	local sent = false
	for _, listener in ipairs(player.GetHumans()) do
		local mine = PB.PlayerBase and PB.PlayerBase(listener)
		if IsValid(mine) and not PB.BasesHostile(mine, base) and listener:GetInfoNum("pb_radio", 1) ~= 0 then
			net.Start(PB.Net.Bark)
			net.WriteUInt(kind, 2)
			net.Send(listener)
			sent = true
		end
	end
	return sent
end

-- Battle cam (cl_ambience.lua): every 2 s the war's action, the dearest vehicle hit within ACTION_LIFE s (its value
-- fading with the hit's age), else the latest assault (sv_assault.lua), goes to every client as Global2 PB_Action (its
-- baseplate; none for an assault, whose region PB_AssaultPos shows)
-- with a label. A pick is kept ACTION_KEEP s unless it is over, so the camera does not flick between fights.
A.ACTION_LIFE, A.ACTION_KEEP = 8, 5

--- The unit in Units worth watching at Now, or nil.
function A.Action(units, now)
	local best, bestScore = nil, 0
	for _, unit in ipairs(units) do
		local age = now - (unit.LastHit or 0)
		if unit.Alive and (unit.LastHit or 0) > 0 and age < A.ACTION_LIFE then
			local score = (unit.Price or 100) * (1 - age / A.ACTION_LIFE)
			if score > bestScore then best, bestScore = unit, score end
		end
	end
	return best
end

local Watch, WatchAt = nil, 0
local function ActionTick(now)
	if not SetGlobal2Entity then return end
	local live = Watch and Watch.Alive and now - (Watch.LastHit or 0) < A.ACTION_LIFE
	if not live or now - WatchAt >= A.ACTION_KEEP then
		local unit = A.Action(PB.Units.All(), now)
		if unit ~= Watch then Watch, WatchAt = unit, now end
	end
	local unit, ent, what = Watch, NULL, ""
	if unit and unit.Alive and IsValid(unit.Baseplate) then
		ent = unit.Baseplate
		what = tostring(unit.Entry and unit.Entry.Name or "vehicle") .. (IsValid(unit.Base) and (" (" .. unit.Base:GetFactionName() .. ")") or "") .. " under fire"
	else
		local name = GetGlobal2String and GetGlobal2String("PB_AssaultName", "") or ""
		if name ~= "" then what = "Assault on " .. name end
	end
	SetGlobal2Entity("PB_Action", ent)
	SetGlobal2String("PB_ActionWhat", what)
end
timer.Create("PB_BattleAction", 2, 0, function() if PB.CV.Enabled:GetBool() then ActionTick(CurTime()) end end)

if hook then
	hook.Add("PB_RegionTaken", "PB_Stinger", function(region, base) Sting(region, base, false) end)
	hook.Add("PB_RegionLost", "PB_Stinger", function(region, owner) Sting(region, owner, true) end)
	hook.Add("PB_UnitDied", "PB_Ambience", function(u)
		if u and u.Pos then A.Event(u.Pos, A.KIND.Death, 3) end
		if u and IsValid(u.Base) then A.Bark(u.Base, 2) end
	end)
end
