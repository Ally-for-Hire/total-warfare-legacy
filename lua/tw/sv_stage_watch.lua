-- The camera directs the war: the battle cam's shot (TW.Cam.Eyes), else the ground the first living player looks at, is
-- its centre of gravity. Every side's attacks weigh ground near it higher (W.Weight), and waves roll out from it, each
-- place they reach judged in turn. Held DWELL_S, the commanders take turns judging that fight, each from only what its side has seen (TW.Intel) and by
-- its general's own ratios: bring enough to win, all at once, or nothing. Nobody is helped for being behind. Only orders,
-- only to free squads and vehicles nobody sees, nothing spawned or moved; guns are bought with the side's own supply
-- (TW.Strike.Decide). All handed back. tw_drama 0: none.

TW = TW or {}
TW.Attention = TW.Attention or {}
local W = TW.Attention
local S, D = TW.Stage, TW.Drama
local IsValid, CurTime, Vector, math, ipairs, pairs = IsValid, CurTime, Vector, math, ipairs, pairs

W.DWELL_S, W.EVERY_S, W.ROLL_S, W.SQUADS = 6, 20, 60, 3
local SAME2, THERE2, REACH2, DRIVE2 = 1500 * 1500, 2000 * 2000, 6000 * 6000, 10000 * 10000
local HOLD_S, FLANK, GUN_REST, SAFE2, OWN2 = 45, 800, 60, 1500 * 1500, 900 * 900
local WAVE_SPEED, WAVE_S, PULL = 250, 60, 5000 -- u/s the wave's front moves; s before the next; u the pull halves over
local REST_S = 60 -- handed back, a squad or vehicle is left to the war this long
local MEET2, MEET_EVERY, MEET_S = 4000 * 4000, 40, 120 -- u within which two hostile squads are a fight; s between looks; s a march is held
W.Sent, W.Rolling, W.Rested = W.Sent or {}, W.Rolling or {}, W.Rested or setmetatable({}, { __mode = "k" })
W.GunsAt = type(W.GunsAt) == "table" and W.GunsAt or setmetatable({}, { __mode = "k" })

--- Where attention rests now, or nil.
function W.Look()
	local eyes = TW.Cam and TW.Cam.Eyes
	if eyes and eyes[1] then return eyes[1] end
	for _, ply in ipairs(player.GetHumans()) do
		if ply:Alive() then
			local eye = ply:EyePos()
			local tr = util.TraceLine({ start = eye, endpos = eye + ply:GetAimVector() * 8000, mask = MASK_SOLID_BRUSHONLY })
			if tr.Hit and not tr.HitSky and eye:DistToSqr(tr.HitPos) > 900 * 900 then return tr.HitPos end
			return nil
		end
	end
end

local function Worth(squad, n) return TW.Infantry.Price() * n / math.max(TW.CV.SquadSize:GetInt(), 1) end

--- What Base knows of the enemy near At, in cost: the total, whether armour is among it, and its centre.
local function Known(base, at, now)
	local cost, armour, sum = 0, false, Vector(0, 0, 0)
	for _, t in ipairs(TW.Intel.For(base):Threats(now)) do
		local p = Vector(t.Pos.x, t.Pos.y, t.Pos.z)
		if p:DistToSqr(at) < THERE2 then
			cost, sum = cost + t.Cost, sum + p * t.Cost
			armour = armour or (t.Cls ~= "inf" and t.Cls ~= "at")
		end
	end
	return cost, armour, cost > 0 and sum * (1 / cost) or nil
end

--- What Base already has near At, in the same cost.
local function Own(base, at)
	local cost, men = 0, 0
	for _, squad in ipairs(TW.Infantry.ForBase(base)) do
		local n = 0
		for _, m in ipairs(squad.Members) do if IsValid(m) and m:GetPos():DistToSqr(at) < THERE2 then n = n + 1 end end
		cost, men = cost + Worth(squad, n), men + n
	end
	for _, u in ipairs(TW.Units.All()) do
		if u.Base == base and u.Alive and u.Pos and u.Pos:DistToSqr(at) < THERE2 then cost = cost + (u.Price or 100) end
	end
	return cost, men
end

--- A squad its commander can spare: free, no post to hold, no errand, not falling back, not fighting, and nobody sees it.
local function Spare(squad, now)
	if not S.Free(squad, now) or squad.Garrison or (squad.Errand or 0) > now or (W.Rested[squad] or 0) > now
		or (squad.Order and squad.Order.Type == "retreat") then return false end
	for _, m in ipairs(squad.Members) do
		if D.Seen(m:GetPos()) or (m.GetEnemy and IsValid(m:GetEnemy())) then return false end
	end
	return true
end

--- Base's spare squads that can walk to At, nearest first; anti-tank teams first against armour, last otherwise.
local function Squads(base, at, armour, now)
	local busy, out = 0, {}
	for _, squad in ipairs(TW.Infantry.ForBase(base)) do
		if (W.Sent[squad] or 0) > now then busy = busy + 1
		elseif Spare(squad, now) then
			local p = squad.Members[1]:GetPos()
			local d = p:DistToSqr(at)
			if d > THERE2 and d < REACH2 and S.Level(p, at) then
				out[#out + 1] = { squad, d, p, (squad.Role == "at") == armour and 0 or 1 }
			end
		end
	end
	table.sort(out, function(a, b) if a[4] ~= b[4] then return a[4] < b[4] end return a[2] < b[2] end)
	for i = #out, math.max(W.SQUADS - busy, 0) + 1, -1 do out[i] = nil end
	return out
end

--- Base's nearest unseen vehicle with nothing better to do, or nil.
local function Vehicle(base, at, now)
	for unit in pairs(W.Rolling) do if unit.Base == base then return nil end end
	local best, bestD
	for _, u in ipairs(TW.Units.All()) do
		if u.Base == base and u.Alive and u.Activated and u.Pos and u.Role ~= "SPG" and not u.Errand and not u.Target
			and (W.Rested[u] or 0) <= now and not (u.Order and u.Order.Type == "retreat") and math.abs(u.Pos.z - at.z) < 600 then
			local d = u.Pos:DistToSqr(at)
			if d > THERE2 and d < DRIVE2 and (not bestD or d < bestD) and not D.Seen(u.Pos) then best, bestD = u, d end
		end
	end
	return best
end

--- Sends a squad to At; Side ~= 0 brings it in from that flank.
local function March(c, at, side, now)
	local goal = at
	if side ~= 0 then
		local dx, dy = at.x - c[3].x, at.y - c[3].y
		local len = math.max(math.sqrt(dx * dx + dy * dy), 1)
		goal = at + Vector(-dy / len * FLANK * side, dx / len * FLANK * side, 0)
	end
	W.Sent[c[1]] = now + HOLD_S
	S.Order({ Until = now + HOLD_S }, { Squads = { c[1] } }, "assault", goal, now)
end

--- Enough force for the fight, sent together, or none: as its general would (Gen.Cfg DefendRatio, FallbackRatio).
local function Commit(base, at, known, armour, own, now)
	local gen = base.TWState and base.TWState.General
	local cfg = gen and gen.Cfg or TW.General.Cfg
	local need = known * cfg.DefendRatio - own
	local going, got = {}, 0
	for _, c in ipairs(Squads(base, at, armour, now)) do
		if got >= need then break end
		going[#going + 1], got = c, got + Worth(c[1], #c[1].Members)
	end
	local unit = got < need and Vehicle(base, at, now) or nil
	if unit then got = got + (unit.Price or 100) end
	if (#going == 0 and not unit) or own + got < known * cfg.FallbackRatio then return false end
	for i, c in ipairs(going) do March(c, at, i == 1 and 0 or (i % 2 == 0 and 1 or -1), now) end
	if unit then
		unit.Errand, W.Rolling[unit] = "watch", now + W.ROLL_S
		unit:SetOrder({ Type = "attack", Pos = Vector(at.x, at.y, at.z) })
	end
	return true
end

--- The side's own barrage rule (worth the supply), when its soldiers are there to call it and nobody it must spare is close.
local function Guns(base, mark, known, now)
	if not TW.Strike or now < (W.GunsAt[base] or 0) or D.HumanDist2(mark) < SAFE2 then return false end
	for _, squad in ipairs(TW.Infantry.ForBase(base)) do
		for _, m in ipairs(squad.Members) do if IsValid(m) and m:GetPos():DistToSqr(mark) < OWN2 then return false end end
	end
	local got = TW.Strike.Decide(base, { X = mark.x, Y = mark.y, Z = mark.z, Value = known }, now)
	if not got.he then return false end
	W.GunsAt[base] = now + GUN_REST
	return true
end

--- How much more the ground at Pos counts for every side while watched: 2 on the spot, falling off, 1 with nobody looking.
function W.Weight(pos)
	local at = W.At
	if not at then return 1 end
	return 1 + 1 / (1 + math.sqrt(at:DistToSqr(pos)) / PULL)
end

--- A wave rolls out from the watched spot; the next place its front reaches is judged by the commanders there.
local function Ripple(now)
	local wave = W.Wave
	if not wave or now - wave.Born > WAVE_S then
		wave = { At = Vector(W.At.x, W.At.y, W.At.z), Born = now, Done = {} }
		W.Wave = wave
	end
	local front = (now - wave.Born) * WAVE_SPEED
	local nextZone, nextD
	for _, zone in ipairs(TW.Regions and TW.Regions.All() or {}) do
		if not wave.Done[zone] then
			local d = wave.At:DistToSqr(zone:GetPos())
			if d > THERE2 and d <= front * front and (not nextD or d < nextD) then nextZone, nextD = zone, d end
		end
	end
	if not nextZone then return end
	wave.Done[nextZone] = true
	local pos = nextZone:GetPos()
	for _, base in ipairs(TW.ActiveBases()) do
		if W.Judge(base, pos, now) then return end
	end
end

--- One commander's judgement of the fight at At. True when it did something.
function W.Judge(base, at, now)
	local known, armour, mark = Known(base, at, now)
	if known <= 0 then return false end
	local own, men = Own(base, at)
	local sent = Commit(base, at, known, armour, own, now)
	local fired = men > 0 and Guns(base, mark, known, now)
	return sent or fired
end

--- A war on a big map can go quiet: no two hostile squads anywhere within MEET2 of each other. Then the two nearest hostile
--- squads that nobody sees and nobody needs march to one place between them (each on the other where there is no way to
--- one), so the war meets. Distance decides, never strength or who is behind. Orders only; nothing is moved or made.
function W.Meet(now)
	if now < (W.MeetAt or 0) then return false end
	W.MeetAt = now + MEET_EVERY
	local all = {}
	for _, base in ipairs(TW.ActiveBases()) do
		for _, squad in ipairs(TW.Infantry.ForBase(base)) do
			local m = squad.Members[1]
			if IsValid(m) then all[#all + 1] = { squad, base, m:GetPos(), Spare(squad, now) } end
		end
	end
	local best, bestD
	for i = 1, #all do
		for j = i + 1, #all do
			local a, b = all[i], all[j]
			if a[2] ~= b[2] and TW.BasesHostile(a[2], b[2]) then
				local d = a[3]:DistToSqr(b[3])
				if d < MEET2 then return false end
				if a[4] and b[4] and (not bestD or d < bestD) and S.Level(a[3], b[3]) then best, bestD = { a, b }, d end
			end
		end
	end
	if not best then return false end
	W.Meets = (W.Meets or 0) + 1
	local a, b, walk = best[1], best[2], TW.Infantry.Walkable
	local mid = S.Node((a[3] + b[3]) * 0.5)
	if mid and walk and not (walk(a[3], mid) and walk(b[3], mid)) then mid = nil end
	for k = 1, 2 do
		local mine, other = best[k], best[3 - k]
		W.Sent[mine[1]] = now + MEET_S
		S.Order({ Until = now + MEET_S }, { Squads = { mine[1] } }, "assault", mid or other[3], now)
	end
	return true
end

function W.Think(now)
	for unit, untilAt in pairs(W.Rolling) do
		if now >= untilAt or not unit.Alive or unit.Errand ~= "watch" then
			W.Rolling[unit], W.Rested[unit] = nil, now + REST_S
			if unit.Alive and unit.Errand == "watch" then unit.Errand = nil unit:SetOrder(nil) end
		end
	end
	for squad, untilAt in pairs(W.Sent) do if now >= untilAt then W.Sent[squad], W.Rested[squad] = nil, now + REST_S end end
	if D.On() then W.Meet(now) end
	local look = D.On() and W.Look()
	if not look then W.Focus, W.At, W.Wave = nil, nil, nil return end
	W.At = Vector(look.x, look.y, look.z)
	Ripple(now)
	local focus = W.Focus
	if not focus or focus.At:DistToSqr(look) > SAME2 then
		W.Focus = { At = Vector(look.x, look.y, look.z), Next = now + W.DWELL_S, Turn = 0 }
		return
	end
	if now < focus.Next then return end
	local bases = TW.ActiveBases()
	for i = 1, #bases do -- turns go round the list; the first commander with something worth doing takes this one
		local k = (focus.Turn + i - 1) % #bases + 1
		if W.Judge(bases[k], focus.At, now) then
			focus.Turn, focus.Next = k, now + W.EVERY_S
			return
		end
	end
	focus.Next = now + 5
end

timer.Create("TW_Attention", 1, 0, function() W.Think(CurTime()) end)
