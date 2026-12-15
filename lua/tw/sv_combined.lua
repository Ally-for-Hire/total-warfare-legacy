-- Combined arms: what one arm does for another, on top of each one's own orders.
--   Barrage then assault: when a side's guns are tasked on its objective, the wave waits PREP s (H-hour).
--   Screening: a tank moving toward ground where enemy infantry is known has its escort walk ahead of it.
--   Anti-tank cover: AT teams lie in wait between the side's ground and the enemy armour that threatens it.
--   Armour for the infantry: a squad in a firefight gets an idle tank up behind it for a while.
-- All of it reads the side's own intel (sv_intel.lua): nothing knows what its side has not seen.
TW = TW or {}
local C = TW.Combined or {}
TW.Combined = C

C.PREP = 14          -- s the wave waits for the barrage
C.AHEAD_R = 3000     -- u: known enemy infantry this near a moving tank puts its escort in front
C.COVER_R = 7000     -- u: enemy armour this near our ground draws an AT team
C.STAND = 2200       -- u from the armour an AT team waits
C.SUPPORT_R = 5000   -- u an idle tank comes from to back a squad
C.SUPPORT_BACK = 550 -- u behind the squad it stands
C.SUPPORT_FOR = 30   -- s
C.SUPPORT_REST = 90  -- s before the same tank is called again, so it gets on with its own orders
C.SUPPORT_MAX = 2    -- tanks per side on infantry support at once
C.HHour = C.HHour or setmetatable({}, { __mode = "k" })
C.Helping = C.Helping or setmetatable({}, { __mode = "k" }) -- unit -> { Squad, Until }
C.Seen = C.Seen or setmetatable({}, { __mode = "k" })       -- base -> { At, List }

local sqrt, max, min = math.sqrt, math.max, math.min
local function D2(a, b) local x, y = a.x - b.x, a.y - b.y return x * x + y * y end
local ARMOUR = { armor = true, heavy = true, light = true, arty = true }
local TANK = { MBT = true, LT = true, IFV = true }
local IDLE_TASK = { reserve = true, pressure = true }

--- The barrage on Base's objective was tasked at Now: its wave goes at H-hour.
function C.Prep(base, now) C.HHour[base] = now + C.PREP end

--- When an order of Base may start at the earliest, or nil.
function C.NotBefore(base, order, now)
	local hour = C.HHour[base]
	if hour and hour > now and order.Task == "assault" then return hour end
end

--- The side's known contacts, read at most every 3 s.
function C.Threats(base, now)
	local seen = C.Seen[base]
	if not seen then seen = { At = -1e9 } C.Seen[base] = seen end
	if now - seen.At >= 3 then
		seen.At, seen.List = now, TW.Intel and TW.Intel.For and TW.Intel.For(base):Threats(now) or {}
	end
	return seen.List
end

--- True when enemy infantry is known near Unit on the side it is heading to: its riflemen should go first.
function C.ATGround(unit, now)
	local order, pos = unit.Order, unit.Pos
	if not (unit.Base and pos and order and order.Pos) then return false end
	local hx, hy = order.Pos.x - pos.x, order.Pos.y - pos.y
	for _, threat in ipairs(C.Threats(unit.Base, now)) do
		local p = threat.Pos
		if threat.Cls == "inf" and D2(p, pos) < C.AHEAD_R * C.AHEAD_R and (p.x - pos.x) * hx + (p.y - pos.y) * hy > 0 then return true end
	end
	return false
end

--- The enemy armour that most nearly reaches ground we hold: its position and that ground's.
function C.Pressing(threats, ground)
	local best, guard, near = nil, nil, C.COVER_R * C.COVER_R
	for _, threat in ipairs(threats) do
		if ARMOUR[threat.Cls] then
			for _, spot in ipairs(ground) do
				local d = D2(threat.Pos, spot)
				if d < near then best, guard, near = threat.Pos, spot, d end
			end
		end
	end
	return best, guard
end

--- Where AT team number N waits for armour at Foe coming for Guard: on the line between them, spread to either side.
function C.AmbushSpot(foe, guard, n)
	local dx, dy = guard.x - foe.x, guard.y - foe.y
	local len = max(sqrt(dx * dx + dy * dy), 1)
	local back = min(C.STAND, len * 0.8)
	local side = ((n % 3) - 1) * 500
	return foe.x + dx / len * back - dy / len * side, foe.y + dy / len * back + dx / len * side, guard.z or 0
end

local function Ground(base)
	local out = { base:GetPos() }
	for _, zone in ipairs(TW.Regions and TW.Regions.All() or {}) do
		if zone:GetOwnerBase() == base then out[#out + 1] = zone:GetPos() end
	end
	return out
end

--- Gives an anti-tank team its cover post. False: no armour threatens, so the planner gives it another job.
function C.Cover(squad, now)
	local base = squad.Base
	if squad.Role ~= "at" or not (IsValid(base) and squad.Pos and TW.Infantry) then return false end
	local foe, guard = C.Pressing(C.Threats(base, now), Ground(base))
	if not foe then return false end
	local x, y, z = C.AmbushSpot(foe, guard, squad.Id or 0)
	local order = squad.Order
	if not (order and order.Cover and D2(order.Pos, { x = x, y = y }) < 900 * 900) then
		TW.Infantry.SetOrder(squad, { Type = "ambush", Cover = true, Pos = Vector(x, y, z) })
	end
	return true
end

--- The enemy one of Squad's men is fighting, or nil.
function C.Contact(squad)
	for _, man in ipairs(squad.Members) do
		local enemy = IsValid(man) and man.GetEnemy and man:GetEnemy()
		if enemy and IsValid(enemy) then return enemy end
	end
end

local function Idle(unit)
	local order = unit.Order
	return unit.Alive and unit.Activated and unit.Pos and TANK[unit.Role] and TW.Units.Commandable(unit) and not unit.Target
		and not unit.Squad and order and order.Type ~= "retreat" and (IDLE_TASK[order.Task] or unit.Arrived and order.Task ~= "stage")
end

local function Release(unit, now)
	C.Helping[unit] = nil
	unit.NoSupportUntil = now + C.SUPPORT_REST
	if unit.Errand ~= "support" then return end -- a retreat took it already (Unit:SetOrder)
	unit.Errand = nil
	if unit.Alive then unit:SetOrder(nil) end -- back to its general
end

--- Sends idle tanks to squads in a firefight and hands them back when the fight is over.
function C.Support(squads, units, now)
	local busy, backed = {}, {}
	for unit, help in pairs(C.Helping) do
		if not unit.Alive or unit.Errand ~= "support" or now >= help.Until or #help.Squad.Members == 0 then Release(unit, now)
		else
			busy[unit.Base] = (busy[unit.Base] or 0) + 1
			backed[help.Squad] = true
		end
	end
	for _, squad in ipairs(squads) do
		local base = squad.Base
		if not (backed[squad] or squad.Escort or squad.Riding or squad.Swarm) and squad.Pos and (busy[base] or 0) < C.SUPPORT_MAX then
			local enemy = C.Contact(squad)
			if enemy then
				local best, near = nil, C.SUPPORT_R * C.SUPPORT_R
				for _, unit in ipairs(units) do
					if unit.Base == base and now >= (unit.NoSupportUntil or 0) and Idle(unit) then
						local d = D2(unit.Pos, squad.Pos)
						if d < near then best, near = unit, d end
					end
				end
				if best then
					local e = enemy:GetPos()
					local dx, dy = squad.Pos.x - e.x, squad.Pos.y - e.y
					local len = max(sqrt(dx * dx + dy * dy), 1)
					local spot = Vector(squad.Pos.x + dx / len * C.SUPPORT_BACK, squad.Pos.y + dy / len * C.SUPPORT_BACK, squad.Pos.z)
					local give = { Type = "hold", Pos = spot, Task = "support_inf" }
					best:SetOrder(give)
					if best.Order == give then -- a vehicle keeping a protected order (sv_unit_route.lua) is left alone
						best.Errand = "support"
						C.Helping[best] = { Squad = squad, Until = now + C.SUPPORT_FOR }
						busy[base] = (busy[base] or 0) + 1
					end
				end
			end
		end
	end
end

if timer and timer.Create then
	timer.Create("TW_Combined", 2, 0, function()
		if not (TW.CV.Enabled:GetBool() and TW.Infantry and TW.Units) then return end
		C.Support(TW.Infantry.Squads, TW.Units.List, CurTime())
	end)
end
