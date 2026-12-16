-- Infantry and vehicles. Without a launcher a squad does not fight armour: it gets behind something or pulls back
-- (Inf.ArmorDanger, from the squad think). And nobody stands in a vehicle's way: men in the path of a moving one, and
-- men without a launcher close in view of a hostile one, get out (Inf.Dodge, 2 Hz). Capped a pass: every man set running
-- costs a hull trace now and a path search when he stops.

TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
local CurTime, IsValid, Vector, math = CurTime, IsValid, Vector, math

Inf.FEAR_R, Inf.FEAR_KEEP = 3000, 6 -- u a launcher-less squad gives armour; s it stays down after losing sight of it
local MOVING, AHEAD_S, SIDE, NEAR_R = 60, 2.5, 90, 700 -- u/s, s of driving, u of room beside the hull, u
local RUN, RUN_S, AGAIN_S = 320, 1.5, 1.2
local EYE = Vector(0, 0, 50)
local RUNS, LOOKS, LOOK_AGAIN = 4, 4, 3 -- a pass: men set running, sight traces; s before one man is traced again
local Slots = {}
local Ran, Looked = 0, 0

--- True when Squad, with no launcher left, has been sent into cover from a vehicle (the rest of its think is skipped).
function Inf.ArmorDanger(squad, members, now)
	if squad.Swarm or squad.Riding then return false end
	for _, man in ipairs(members) do if IsValid(man) and man.TW_AT then squad.Armor = nil return false end end
	local threat = Inf.VehicleThreat and Inf.VehicleThreat(squad, squad.Pos, now, Inf.FEAR_R)
	if threat and (Inf.ATVisible(squad.Pos + EYE, threat.P) or Inf.Hunted(squad, threat, now)) then
		squad.Armor = { At = threat.P * 1, Until = now + Inf.FEAR_KEEP }
	end
	local armor = squad.Armor
	if not armor or now >= armor.Until then squad.Armor = nil return false end
	Inf.TakeCover(squad, members, squad.Pos, armor.At, now)
	return true
end

-- Man runs from the point From; with a wall that way, to the other side of where he stands.
local function Away(man, from, now)
	if Ran >= RUNS or now < (man.TW_DodgeUntil or 0) or not man.Flee then return end
	Ran = Ran + 1
	man.TW_DodgeUntil = now + AGAIN_S -- also when there is a wall both ways: not tried again at once
	local ran = man:Flee(from, RUN, RUN_S) or man:Flee(man:GetPos() * 2 - from, RUN, RUN_S)
	if ran then man.TW_ScootUntil, man.TW_Post = now + RUN_S, nil end
end

-- The men near one vehicle. Base: its side (nil for a player's, whose hostility Hostile answers).
local function Clear(plate, hostile, now)
	local grid = TW.Grid
	local at = plate:GetPos()
	local phys = plate:GetPhysicsObject()
	local vel = IsValid(phys) and phys:GetVelocity() or plate:GetVelocity()
	local speed = math.sqrt(vel.x * vel.x + vel.y * vel.y)
	local mins, maxs = plate:OBBMins(), plate:OBBMaxs()
	local x, y = maxs.x - mins.x, maxs.y - mins.y
	local half, nose = math.min(x, y) * 0.5 + SIDE, math.max(x, y) * 0.5 + SIDE
	local moving = speed > MOVING
	local ahead = moving and speed * AHEAD_S + nose or 0
	for i = 1, grid.Near(at.x, at.y, math.max(ahead, NEAR_R), Slots) do
		local slot = Slots[i]
		local man = grid.Kind[slot] == 2 and grid.Ref[slot]
		if man and IsValid(man) and man:Health() > 0 then
			local pos = man:GetPos()
			local dx, dy = pos.x - at.x, pos.y - at.y
			local along = moving and (dx * vel.x + dy * vel.y) / speed or 0
			local off = moving and (dx * vel.y - dy * vel.x) / speed or 0
			if moving and along > -nose * 0.5 and along < ahead and math.abs(off) < half and math.abs(pos.z - at.z) < 160 then
				-- from the point on its track beside him: running from there is the shortest way out
				local from = Vector(at.x + vel.x / speed * along, at.y + vel.y / speed * along, pos.z)
				if math.abs(off) < 1 then from = from + Vector(-vel.y / speed, vel.x / speed, 0) end
				Away(man, from, now)
			elseif not man.TW_AT and Looked < LOOKS and now >= (man.TW_SeenAt or 0) and dx * dx + dy * dy < NEAR_R * NEAR_R
				and hostile(grid.Aux[slot]) then
				man.TW_SeenAt, Looked = now + LOOK_AGAIN, Looked + 1
				if Inf.ATVisible(pos + EYE, at + EYE) then Away(man, at, now) end
			end
		end
	end
end

--- One pass over every vehicle on the field: TW's own and the players'.
function Inf.Dodge(now)
	local units, grid = TW.Units and TW.Units.List, TW.Grid
	if not (units and grid) then return end
	grid.Build(now)
	Ran, Looked = 0, 0
	for _, unit in ipairs(units) do
		if unit.Alive and IsValid(unit.Baseplate) then
			Clear(unit.Baseplate, function(squad) return TW.BasesHostile(squad.Base, unit.Base) end, now)
		end
	end
	for _, target in ipairs(Inf.ATTargets and Inf.ATTargets(now) or {}) do
		if not target.Unit and IsValid(target.Ent) then
			Clear(target.Ent, function(squad) return Inf.ATHostile(squad, target) end, now)
		end
	end
end

if timer and timer.Create then timer.Create("TW_Dodge", 0.5, 0, function() Inf.Dodge(CurTime()) end) end
