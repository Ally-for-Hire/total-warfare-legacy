-- Order timing: nobody obeys at once. The word spreads out from where it starts (a side's HQ for the general's orders,
-- a squad's first man for his mates), each unit and soldier taking his own time on top, so seen from above a move
-- rolls through an army like a ripple instead of everyone stepping off together. A retreat, and anyone already
-- fighting, reacts at once. Soldiers also keep their own small place off the exact slot, so ranks are never ruled.
-- Pure timing: what an order says is unchanged, only when it lands.
TW = TW or {}
local R = TW.Ripple or {}
TW.Ripple = R

R.WAVE = 1800      -- u/s the word travels from the HQ
R.LAG_MAX = 4      -- s, the most distance alone delays
R.MAN_SPEED = 260  -- u/s the word travels man to man
R.MAN_MAX = 6      -- s, the longest a soldier waits
R.SAME_UNIT, R.SAME_SQUAD = 600, 600 -- u: a goal this near the old one is the same move
R.SPREAD = 70      -- u each way a soldier stands off his slot
R.Units = R.Units or setmetatable({}, { __mode = "k" })
R.Men = R.Men or setmetatable({}, { __mode = "k" })
R.Rand = math.random

local sqrt, min, max = math.sqrt, math.min, math.max
local function Flat(a, b) local x, y = a.x - b.x, a.y - b.y return sqrt(x * x + y * y) end

--- How slow this one is by nature (0.6 quick .. 1.4 slow), kept for life.
function R.Temper(who)
	who.TW_Temper = who.TW_Temper or 0.6 + R.Rand() * 0.8
	return who.TW_Temper
end

--- Seconds before `who` at `pos` acts on word from `origin`.
function R.Lag(who, pos, origin)
	local travel = origin and pos and min(R.LAG_MAX, Flat(pos, origin) / R.WAVE) or 0
	return travel + (0.2 + R.Rand() * 1.2) * R.Temper(who)
end

--- A general's order for a vehicle: applied after its lag, never before `notBefore` (an assault's H-hour). A newer
--- order replaces a waiting one but keeps its place in the queue, so replanning never postpones a unit for ever.
function R.Order(unit, order, origin, now, notBefore)
	local held = unit.Order
	local minor = order.Type == "retreat" or held and held.Type == order.Type and held.Task == order.Task and held.Pos and order.Pos
		and Flat(held.Pos, order.Pos) < R.SAME_UNIT
	if minor then
		R.Units[unit] = nil
		unit:SetOrder(order)
		return
	end
	local waiting = R.Units[unit]
	local lag = R.Lag(unit, unit.Pos, origin)
	local at = waiting and waiting.At or now + lag
	if notBefore then at = max(at, notBefore + lag * 0.5) end
	R.Units[unit] = { Order = order, At = at }
end

--- A squad was given `order`: when its first man hears it.
function R.Ordered(squad, order, now)
	local pos = order and order.Pos
	if not pos or order.Type == "retreat" or order.Type == "escort_player" or order.Stage then squad.ReactAt = nil return end
	if squad.RippleTo and Flat(squad.RippleTo, pos) < R.SAME_SQUAD then return end
	squad.RippleTo = pos
	squad.RippleN = (squad.RippleN or 0) + 1 -- each man reacts to this once; later steps of the same move are instant
	local base = squad.Base
	squad.ReactAt = now + R.Lag(squad, squad.Pos, base and base.GetPos and base:GetPos() or nil)
end

local function Fighting(man)
	local enemy = man.GetEnemy and man:GetEnemy()
	return enemy ~= nil and IsValid(enemy)
end

--- Called before a soldier is sent to `pos`: true when he has not reacted yet (move(man, pos, run) runs later).
function R.Hold(man, pos, run, move, now)
	if man.TW_Released then man.TW_Released = nil return false end
	if Fighting(man) then R.Men[man] = nil return false end
	local waiting = R.Men[man]
	if waiting then waiting.Pos, waiting.Run = pos, run return true end
	local squad = man.TW_Squad
	local news = squad and squad.RippleN
	if not news or man.TW_Heard == news then return false end
	man.TW_Heard = news
	local lead = squad and squad.Members and squad.Members[1]
	local passed = lead and lead ~= man and IsValid(lead) and Flat(man:GetPos(), lead:GetPos()) / R.MAN_SPEED or 0
	local delay = min(R.MAN_MAX, max(0, (squad and squad.ReactAt or now) - now) + passed + R.Rand() * 0.8 * R.Temper(man))
	if delay < 0.15 then return false end
	R.Men[man] = { Pos = pos, Run = run, Move = move, At = now + delay, Was = man.TW_Goal }
	return true
end

--- `pos` moved to this soldier's own place beside it.
function R.Spread(man, pos)
	local off = man.TW_Off
	if not off then
		off = Vector((R.Rand() * 2 - 1) * R.SPREAD, (R.Rand() * 2 - 1) * R.SPREAD, 0)
		man.TW_Off = off
	end
	return pos + off
end

--- Lets everyone whose moment has come act.
function R.Think(now)
	for unit, waiting in pairs(R.Units) do
		if now >= waiting.At then
			R.Units[unit] = nil
			local held = unit.Order
			if unit.Alive and TW.Units.Commandable(unit) and not (held and held.Type == "retreat") then unit:SetOrder(waiting.Order) end
		end
	end
	for man, waiting in pairs(R.Men) do
		if now >= waiting.At then
			R.Men[man] = nil
			-- sent somewhere else meanwhile (cover, a scoot): that move stands
			if IsValid(man) and man.TW_Goal == waiting.Was and not (man.TW_Ride or man.TW_Board or man.TW_Down or man.TW_Panic or Fighting(man)) and now >= (man.TW_ScootUntil or 0) then
				man.TW_Released = true
				waiting.Move(man, waiting.Pos, waiting.Run)
				man.TW_Released = nil
			end
		end
	end
end

if timer and timer.Create then timer.Create("TW_Ripple", 0.1, 0, function() R.Think(CurTime()) end) end
