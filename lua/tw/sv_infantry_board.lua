-- Getting on and off a vehicle in plain sight, never by teleport. Inf.Mount(squad, unit), called
-- every squad think while the squad should ride, walks each soldier near by to his seat's door, climbs him up (or in
-- at the rear, out of sight under a roof) once the vehicle stands, and holds him on the seat, parented to the
-- baseplate. The vehicle waits for those walking to it (unit.BoardUntil, read by Unit:Drive), HOLD_MAX s at most.
-- Inf.Dismount climbs them down the same way. Seats: sv_seats.lua. A soldier walking to a seat has TW_Board, one on
-- the vehicle (climbing, seated or getting down) has TW_Ride.

TW.Infantry = TW.Infantry or {}
local Inf, Seats = TW.Infantry, TW.Seats
Inf.BOARD_R, Inf.BOARD_SPEED, Inf.DOOR_REACH, Inf.WALK_MAX = 600, 80, 100, 10
Inf.CLIMB_S, Inf.HOP_S, Inf.BAIL_S, Inf.STAGGER = 1, 0.8, 0.4, 0.3
Inf.HOLD_MAX, Inf.RETRY_S, Inf.BAIL_DAMAGE = 12, 20, 35
Inf.REBOARD_S = 8 -- after getting off, so a squad whose reason to ride flickers does not climb up and down
Inf.CALM_S = 4 -- a halt and start flickered riding on and off, a soldier down 0.2 s after sitting
local SLIP_SQR = 0.5 * 0.5
local Climbers = Inf.Climbers or {} -- soldiers on their way up or down
local Seated = Inf.Seated or {} -- soldiers on their seats, held there every tick
Inf.Climbers, Inf.Seated = Climbers, Seated

-- A parented NextBot's legs still work: unchecked, it steps up 18 u off its seat and sinks again, so riders jump
-- between the top and the inside of the hull. Riding, it neither steps nor falls.
local function Grip(member)
	local loco = member.loco
	if member.TW_Grip or not (loco and loco.SetStepHeight) then return end
	member.TW_Grip = { loco:GetStepHeight(), loco:GetGravity() }
	loco:SetStepHeight(0)
	loco:SetGravity(0)
end
local function Release(member)
	local grip = member.TW_Grip
	if not grip then return end
	member.TW_Grip = nil
	member.loco:SetStepHeight(grip[1])
	member.loco:SetGravity(grip[2])
end
-- The engine's legs still run for a parented NextBot and give him speeds in the hundreds of thousands (world positions
-- read against his seat): zeroed every tick, or a rider shot on his seat is flung across the map.
local function Still(member) if member.loco then member.loco:SetVelocity(vector_origin) end end
local function Hold(member)
	Still(member)
	local at = member.TW_RideAt
	if not (at and member.GetLocalPos) or member:GetLocalPos():DistToSqr(at) <= SLIP_SQR then return end
	member:SetLocalPos(at)
end

-- The first of these a model has: how a seated man looks, and how a climbing one does.
local SIT = { "ACT_HL2MP_SIT_AR2", "ACT_HL2MP_SIT", "ACT_CROUCHIDLE", "ACT_COVER_LOW", "ACT_RANGE_AIM_SMG1_LOW" }
-- a crouching scramble: a jump animation made every boarding look like a leap
local CLIMB = { "ACT_HL2MP_WALK_CROUCH_AR2", "ACT_WALK_CROUCH_RIFLE", "ACT_WALK_CROUCH", "ACT_RUN_CROUCH", "ACT_CROUCHIDLE", "ACT_COVER_LOW" }
local function Pose(member, names)
	if not (member.StartActivity and member.SelectWeightedSequence) then return end
	for _, name in ipairs(names) do
		local act = _G[name]
		if act and (member:SelectWeightedSequence(act) or -1) >= 0 then
			member:StartActivity(act)
			member.TW_PoseSeq = member:GetSequence()
			return
		end
	end
end

local function Lerp3(a, b, t) return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t) end
local function Span(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
-- The point Share (0..1) along the polyline Path, by length.
local function Along(path, share)
	local total = 0
	for i = 2, #path do total = total + Span(path[i - 1], path[i]) end
	local left = total * math.Clamp(share, 0, 1)
	for i = 2, #path do
		local leg = Span(path[i - 1], path[i])
		if left <= leg and leg > 0 then return Lerp3(path[i - 1], path[i], left / leg) end
		left = left - leg
	end
	return path[#path]
end

-- Whether Ent is Base or hangs from it.
local function PartOf(ent, base)
	for _ = 1, 8 do
		if ent == base then return true end
		local parent = ent.GetParent and ent:GetParent()
		if not IsValid(parent) then return false end
		ent = parent
	end
	return false
end

-- The ground under World, never a part of the vehicle Base, or World when there is none to be found.
local function Ground(world, base)
	if not (util and util.TraceLine) then return world end
	local trace = util.TraceLine({ start = Vector(world.x, world.y, world.z + 60), endpos = Vector(world.x, world.y, world.z - 300),
		mask = MASK_PLAYERSOLID, filter = function(ent) return not (ent.TW_Squad or ent:IsPlayer() or PartOf(ent, base)) end })
	local hit = trace and trace.Hit and not trace.StartSolid and trace.HitPos or world
	return TW.Infantry.Dry and IsValid(base) and TW.Infantry.Dry(hit, base:GetPos()) or hit -- set down on dry ground
end

local function Forget(member)
	local seat = member.TW_RideSeat
	if seat and seat.Pod and IsValid(seat.Pod) then seat.Pod.TW_Sitter = nil end
	member.TW_Board, member.TW_RideSeat, member.TW_RideAt, member.TW_Climb = nil, nil, nil, nil
	Climbers[member], Seated[member] = nil, nil
	Release(member)
end

-- A supply carrier's crate (sv_supply.lua) hangs where a standing back is and a seated or hidden man leaves it in the
-- air, so it is not drawn while he is on a vehicle.
local function Pack(member, hidden)
	local crate = member.TW_Crate
	if crate and IsValid(crate) then crate:SetNoDraw(hidden) end
end

--- Sets Member down on Spot (world), on foot again. Hurt: the credit entity of a dead carrier's damage, or nil.
local function Stand(member, spot, hurt)
	Forget(member)
	member.TW_Ride = nil
	member:SetParent(nil)
	member:SetPos(spot)
	Still(member)
	member:SetAngles(Angle(0, member:GetAngles().y, 0))
	if member.SetNoDraw then member:SetNoDraw(false) end
	Pack(member, false)
	member:SetMoveType(member.TW_RideMT or MOVETYPE_STEP or 3)
	member.TW_RideMT = nil
	-- back to his own stance now, not whenever his next idle check comes
	member.CurAct, member.TW_PoseSeq = nil, nil
	if member.SetPoseParameter then member:SetPoseParameter("move_x", 0) end
	if member.StopGoal then member:StopGoal() end
	-- The damage is the carrier's killer's (with no attacker named, the engine credits the soldier himself, and a rider
	-- it kills reads as a suicide or a team kill).
	if hurt ~= nil then member:TakeDamage(Inf.BAIL_DAMAGE, hurt or nil, hurt or nil) end
end

local function Credit(unit)
	local by = unit and unit.LastAttacker
	return by and (IsValid(by.Gun1) and by.Gun1 or IsValid(by.Baseplate) and by.Baseplate)
		or (game and game.GetWorld and game.GetWorld()) or false
end

--- Moves every climbing soldier along his way and holds every seated one on his seat; called each tick.
function Inf.Climbing(now)
	for member in pairs(Seated) do
		if IsValid(member) and member.TW_Ride then Hold(member) else Seated[member] = nil end
	end
	for member, climb in pairs(Climbers) do
		if not IsValid(member) or not IsValid(climb.Base) then
			Climbers[member] = nil
		elseif now >= climb.From then
			if not climb.Posed then -- when he starts to move: one waiting his turn stays seated
				climb.Posed = true
				Pose(member, CLIMB)
				if member.SetPoseParameter then member:SetPoseParameter("move_x", 1) end
			end
			local share = (now - climb.From) / climb.Long
			member:SetLocalPos(Along(climb.Path, share))
			Still(member)
			if climb.Inside and member.SetNoDraw then member:SetNoDraw(climb.Up and share > 0.5 or not climb.Up and share < 0.5) end
			if share >= 1 then
				Climbers[member] = nil
				member.TW_Climb = nil
				if climb.Up then
					member.TW_RideAt, member.TW_RideYaw = climb.Path[#climb.Path], climb.Seat.Yaw
					member:SetLocalPos(member.TW_RideAt)
					member:SetLocalAngles(Angle(0, member.TW_RideYaw, 0))
					if member.SetPoseParameter then member:SetPoseParameter("move_x", 0) end
					Pose(member, SIT)
					Seated[member] = true
				else
					-- looked for again: the hull may have driven or tipped since the way down was laid, and buried him
					local base = climb.Base
					local spot = Ground(base:LocalToWorld(climb.Path[#climb.Path]), base)
					if Inf.UnderTerrain and Inf.UnderTerrain(spot.x, spot.y, spot.z + 16) then
						spot = Inf.ClearSpot and Inf.ClearSpot(base:GetPos(), 150, 1, member) or spot
					end
					Stand(member, spot, climb.Hurt)
				end
			end
		end
	end
end

local function Climb(member, climb)
	Climbers[member], member.TW_Climb = climb, climb
end

-- From the ground at the door, up the hull (or in through the rear) to the seat.
local function Up(member, unit, seat, now)
	local base = unit.Baseplate
	if member.StopGoal then member:StopGoal() end
	if member.loco then member.loco:SetVelocity(Vector(0, 0, 0)) end -- no run speed carried onto the vehicle
	local from = base:WorldToLocal(member:GetPos())
	member.TW_RideMT = member:GetMoveType()
	member:SetMoveType(MOVETYPE_NONE or 0)
	Grip(member)
	member:SetParent(base)
	member:SetLocalPos(from)
	local face, over = seat.Face, seat.At.z + 14
	local path = seat.Inside and { from, Vector(face.x, face.y, from.z), Vector(face.x + 12, face.y, seat.At.z), seat.At }
		or { from, Vector(face.x, face.y, over), seat.At }
	local toward = seat.At - from
	member:SetLocalAngles(Angle(0, math.deg(math.atan2(toward.y, toward.x)), 0))
	member.TW_Board, member.TW_Ride, member.TW_RideSeat = nil, unit, seat
	if seat.Pod then seat.Pod.TW_Sitter = member end
	Pack(member, true)
	Climb(member, { Base = base, Path = path, From = now, Long = Inf.CLIMB_S, Up = true, Seat = seat, Inside = seat.Inside })
end

-- A man fits a seat; a Hunter (100 tall) walks alongside.
local function Fits(member) return not member.OBBMaxs or member:OBBMaxs().z <= 80 end

-- The first of Unit's seats nobody is on or walking to.
local function Claim(unit, member)
	unit.TW_Taken = unit.TW_Taken or {}
	for i, seat in ipairs(Seats.Of(unit)) do
		local by = unit.TW_Taken[i]
		local mine = IsValid(by) and by ~= member and (by.TW_Ride == unit or by.TW_Board and by.TW_Board.Unit == unit) and by.TW_SeatI == i
		if not mine then
			unit.TW_Taken[i], member.TW_SeatI = member, i
			return seat
		end
	end
end

local function Walk(member, unit, board, now)
	local base = unit.Baseplate
	local door = base:LocalToWorld(board.Seat.Door)
	local pos = member:GetPos()
	local dx, dy = pos.x - door.x, pos.y - door.y
	local standing = not unit.Vel or unit.Vel:Length() <= Inf.BOARD_SPEED
	if standing and dx * dx + dy * dy <= Inf.DOOR_REACH * Inf.DOOR_REACH and math.abs(pos.z - door.z) < 120 then
		if now >= (unit.NextClimbAt or 0) then
			unit.NextClimbAt = now + Inf.STAGGER
			Up(member, unit, board.Seat, now)
		end
	elseif now > board.Until then -- cannot get there (a wall, a vehicle that left): on foot, ask again later
		member.TW_Board, member.TW_NoBoardUntil = nil, now + Inf.RETRY_S
	elseif member.SetLastPosition then
		member:SetLastPosition(Ground(door, base))
		member:SetSchedule(SCHED_FORCED_GO_RUN)
	end
end

--- Squad gets on Unit: soldiers within BOARD_R are given a seat and walk to it; those there climb on. A rider more than
--- 4 u off his seat is put back on it.
function Inf.Mount(squad, unit)
	local now, reach = CurTime(), Inf.BOARD_R * Inf.BOARD_R
	-- wanted without a break (the brain thinks about once a second) for CALM_S before anyone new sets off
	if not squad.MountSeen or now - squad.MountSeen > 2.5 then squad.MountFrom = now end
	squad.MountSeen = now
	local calm = now - squad.MountFrom >= Inf.CALM_S
	local waiting = false
	for _, member in ipairs(squad.Members) do
		if not IsValid(member) then
		elseif member.TW_Ride then
			Pack(member, true) -- also a crate handed to him on the way
			if not (member.TW_RideSeat and member.TW_RideSeat.Inside) then unit.DeckUntil = now + 2.5 end
			local at = member.TW_RideAt
			if at and not member.TW_Climb then
				Seated[member] = true -- also a rider from before a hot reload
				Grip(member)
				if member.TW_PoseSeq and member:GetSequence() ~= member.TW_PoseSeq then Pose(member, SIT) end
			elseif member.TW_Climb and member.TW_Climb.Up then
				waiting = true
			end
		else
			local board = member.TW_Board
			if board and board.Unit ~= unit then member.TW_Board, board = nil, nil end
			if not board and calm and not (member.TW_Down or member.TW_Panic) and now >= (member.TW_NoBoardUntil or 0) and Fits(member) and member:GetPos():DistToSqr(unit.Pos) < reach then
				local seat = Claim(unit, member)
				if seat then
					board = { Unit = unit, Seat = seat, Until = now + Inf.WALK_MAX }
					member.TW_Board, squad.Riding = board, true
				end
			end
			if board then
				Walk(member, unit, board, now)
				waiting = waiting or member.TW_Board ~= nil or member.TW_Climb ~= nil
			end
		end
	end
	if not waiting then
		unit.BoardFrom = nil
		return
	end
	unit.BoardFrom = unit.BoardFrom or now
	if now - unit.BoardFrom < Inf.HOLD_MAX then unit.BoardUntil = now + 0.6 end
end

--- Squad gets off Unit: riders climb down one after another and stand beside the hull (at the rear, from inside); off a
--- dead vehicle they jump, hurt. With the hull gone they are on foot at once. Walkers are let go.
function Inf.Dismount(squad, unit)
	local now, order = CurTime(), 0
	local dead = not (unit and unit.Alive)
	local base = unit and unit.Baseplate
	for i, member in ipairs(squad.Members) do
		if not IsValid(member) then
		elseif member.TW_Board then
			member.TW_Board = nil
			if member.StopGoal then member:StopGoal() end
		elseif member.TW_Ride and not (member.TW_Climb and not member.TW_Climb.Up) then
			local seat = member.TW_RideSeat
			Seated[member], member.TW_NoBoardUntil = nil, now + Inf.REBOARD_S
			local hurt = nil
			if dead then hurt = Credit(unit) end
			if not (seat and IsValid(base)) then
				local center = unit and unit.Pos or member:GetPos()
				Stand(member, Inf.ClearSpot and Inf.ClearSpot(center, unit and unit.Footprint or 200, i, member) or member:GetPos(), hurt)
			else
				local from = member:GetLocalPos()
				local land = base:WorldToLocal(Ground(base:LocalToWorld(seat.Door), base))
				local face = seat.Face
				local path = seat.Inside and { from, Vector(face.x + 12, face.y, from.z), Vector(face.x, face.y, land.z + 20), land }
					or { from, Vector(face.x, face.y, from.z + 10), land }
				if seat.Pod and IsValid(seat.Pod) then seat.Pod.TW_Sitter = nil end
				member.TW_RideAt = nil
				Climb(member, { Base = base, Path = path, From = now + (dead and 0 or order * Inf.STAGGER),
					Long = dead and Inf.BAIL_S or Inf.HOP_S, Hurt = hurt, Inside = seat.Inside })
				order = order + 1
			end
		end
	end
	if unit then
		unit.BoardFrom = nil
		-- the carrier stands while they get down, unless it is being shot at
		if order > 0 and not dead and not (TW.Units and TW.Units.Threatened and TW.Units.Threatened(unit, now)) then
			unit.BoardUntil = now + order * Inf.STAGGER + Inf.HOP_S
		end
	end
	squad.Riding = nil
end

--- Puts a soldier the physgun let go of back the way he belongs: a rider on his seat facing as he boarded, anyone else
--- upright on his own yaw (the physgun turns a body any way and nothing else ever levels it).
function Inf.Settle(member)
	if member.TW_Ride and member.TW_RideAt then
		member:SetLocalPos(member.TW_RideAt)
		member:SetLocalAngles(Angle(0, member.TW_RideYaw or 0, 0))
		return
	end
	local ang = member:GetAngles()
	member:SetAngles(Angle(0, ang.y, 0))
end

if hook and hook.Add then
	hook.Add("Think", "TW_Climbing", function()
		if next(Climbers) or next(Seated) then Inf.Climbing(CurTime()) end
	end)
end
