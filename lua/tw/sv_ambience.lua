-- Distant war (dev/docs/AMBIENCE.md): the war is heard and glimpsed from anywhere on the map. TW already knows when its
-- guns fire, vehicles die and squads trade fire; every SEND_DT it tells each player about the few that happened beyond
-- normal earshot (NEAR..FAR from them), and their client plays a directional rumble after the real sound delay plus a
-- flash on the horizon (cl_ambience.lua). Cost: a fixed queue (no allocation per event), one small message a second or
-- two per player while there is fighting, nothing when there is none. Players opt out with tw_ambience 0.

TW = TW or {}
TW.Amb = TW.Amb or {}
local A = TW.Amb

A.KIND = { Gun = 0, Death = 1, Rifles = 2 }
local MAX_Q, MAX_SEND, SEND_DT = 24, 6, 0.5
local NEAR2, FAR2 = 4500 * 4500, 80000 * 80000

local queue, queueN = A.Q or {}, 0
A.Q = queue
A.Sent = A.Sent or 0

--- Size class 0-3 from a calibre in mm (small arms / autocannon, medium, large, huge).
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
		if listener:GetInfoNum("tw_ambience", 1) ~= 0 then
			local count = A.Pick(listener:EyePos(), selected)
			if count > 0 then
				net.Start(TW.Net.Amb)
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

timer.Create("TW_Ambience", SEND_DT, 0, function() if TW.CV.Enabled:GetBool() then A.Flush(CurTime()) end end)

-- Radio barks: a side's players hear its radio when one of its vehicles spots an enemy (1), when it loses one (2) and
-- when one breaks contact and relocates (3). At most one per side and kind every BARK_GAP s, so the radio stays rare.
local BARK_GAP = 20
local lastBarkByBase = setmetatable({}, { __mode = "k" })
function A.Bark(base, kind)
	if not IsValid(base) or not (TW.Net and TW.Net.Bark) then return false end
	local now = CurTime()
	local lastByKind = lastBarkByBase[base]
	if not lastByKind then lastByKind = {} lastBarkByBase[base] = lastByKind end
	if now < (lastByKind[kind] or 0) then return false end
	lastByKind[kind] = now + BARK_GAP
	local sent = false
	for _, listener in ipairs(player.GetHumans()) do
		local mine = TW.PlayerBase and TW.PlayerBase(listener)
		if IsValid(mine) and not TW.BasesHostile(mine, base) and listener:GetInfoNum("tw_radio", 1) ~= 0 then
			net.Start(TW.Net.Bark)
			net.WriteUInt(kind, 2)
			net.Send(listener)
			sent = true
		end
	end
	return sent
end

if hook then
	hook.Add("TW_UnitDied", "TW_Ambience", function(u)
		if u and u.Pos then A.Event(u.Pos, A.KIND.Death, 3) end
		if u and IsValid(u.Base) then A.Bark(u.Base, 2) end
	end)
end
