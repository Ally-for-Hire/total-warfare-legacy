-- Mounted infantry: an escort squad (Inf.Attach) rides its vehicle while it travels out of contact to a goal more than
-- DISMOUNT_R away, so soldiers keep up with armour instead of falling past the escort leash, and do not path across
-- the map on foot. Riders sit on the hull, parented to the baseplate (tank riders players can see). They get off on
-- contact (a visible target, the vehicle under fire, a rider fighting), near the goal, when the vehicle stops,
-- retreats or dies: off a dead vehicle they bail out hurt. Soldiers board only within BOARD_R; the rest keep running
-- to their escort slots and board when they catch up.

PB.Infantry = PB.Infantry or {}
local Inf = PB.Infantry
local DISMOUNT_R, BOARD_R, SEAT_R, BAIL_DAMAGE = 1500, 600, 45, 35

--- Whether Squad should be riding Unit now.
function Inf.RideWant(squad, u, now)
	if not (u and u.Alive and u.Activated and u.Pos and IsValid(u.Baseplate)) then return false end
	local o = u.Order
	if not (o and o.Pos) or o.Type == "retreat" or u.Arrived or u.InHold then return false end
	if (u.Target and u.Target.Visible) or PB.Units.Threatened(u, now) then return false end
	for _, n in ipairs(squad.Members) do
		if IsValid(n) and n.GetEnemy and IsValid(n:GetEnemy()) then return false end
	end
	return u.Pos:DistToSqr(o.Pos) > DISMOUNT_R * DISMOUNT_R
end

local function HullTop(u, x, y)
	local z = u.Pos.z + 60
	local tr = util and util.TraceLine and util.TraceLine({ start = Vector(x, y, u.Pos.z + 400), endpos = Vector(x, y, u.Pos.z - 50) })
	if tr and tr.Hit and tr.HitPos then z = tr.HitPos.z end
	return z + 2
end

--- Puts every soldier of Squad within BOARD_R of Unit onto its hull.
function Inf.Mount(squad, u)
	local bp, r2 = u.Baseplate, BOARD_R * BOARD_R
	for i, n in ipairs(squad.Members) do
		if IsValid(n) and not n.PB_Ride and n:GetPos():DistToSqr(u.Pos) < r2 then
			local a = i * 2.39996 -- golden angle: seats spread over the hull
			local x, y = u.Pos.x + math.cos(a) * SEAT_R, u.Pos.y + math.sin(a) * SEAT_R
			n:SetMoveType(MOVETYPE_NONE or 0)
			n:SetParent(bp)
			n:SetLocalPos(bp:WorldToLocal(Vector(x, y, HullTop(u, x, y))))
			n.PB_Ride = u
			squad.Riding = true
		end
	end
end

--- Puts every rider of Squad back on its feet beside Unit (hurt when the vehicle is dead).
function Inf.Dismount(squad, u)
	local side = (u and u.Footprint or 150) * 0.6 + 80
	local c = u and u.Pos or squad.Pos
	for i, n in ipairs(squad.Members) do
		if IsValid(n) and n.PB_Ride then
			n.PB_Ride = nil
			n:SetParent(nil)
			local a = i * 2.39996
			n:SetPos(Vector(c.x + math.cos(a) * side, c.y + math.sin(a) * side, c.z + 20))
			n:SetMoveType(MOVETYPE_STEP or 3)
			if not (u and u.Alive) then n:TakeDamage(BAIL_DAMAGE) end
		end
	end
	squad.Riding = nil
end
