-- Nobody fights under the map. A soldier pushed through a wall or a displacement (the stuck nudge moved it blindly) kept
-- fighting in the void below. Every CHECK_S s each soldier inside the world records where it stands; one outside goes
-- back there, and one that never stood inside is removed. A vehicle outside the world for two checks in a row is
-- recycled. The stuck nudge (Inf.SafeNudge) only moves to a spot inside the world, in reach, with ground under it.
-- util.IsInWorld is true in the open space under a displacement (terrain), so Inside also asks whether a displacement
-- lies over the point: a line up (it passes through a displacement from below, or stops on it), then down from where it
-- ended to the point.
TW = TW or {}
TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry

local CHECK_S, FEET_UP, GROUND_MAX = 2, 16, 80
local Probe = Vector()

local UP_REACH = 8000
local CoverTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local CoverFrom, CoverTo = Vector(), Vector()
--- Is a displacement over (X, Y, Z)? Two traces.
function Inf.UnderTerrain(x, y, z)
	if not util.TraceLine then return false end
	CoverFrom:SetUnpacked(x, y, z)
	CoverTo:SetUnpacked(x, y, z + UP_REACH)
	CoverTr.start, CoverTr.endpos = CoverFrom, CoverTo
	local up = util.TraceLine(CoverTr)
	if not up then return false end
	if up.Hit and (up.DispFlags or 0) ~= 0 then return true end
	local top = up.Hit and up.HitPos and up.HitPos.z - 2 or z + UP_REACH
	CoverTo:SetUnpacked(x, y, top)
	CoverTr.start, CoverTr.endpos = CoverTo, CoverFrom
	local down = util.TraceLine(CoverTr)
	return down and down.Hit and not down.StartSolid and (down.DispFlags or 0) ~= 0 or false
end

--- Inside the world and not under its terrain; Up: how far above Pos to look from (the feet stand on the floor).
local function Inside(pos, up)
	local z = pos.z + (up or FEET_UP)
	Probe:SetUnpacked(pos.x, pos.y, z)
	return util.IsInWorld(Probe) and not Inf.UnderTerrain(pos.x, pos.y, z)
end
local PLATE_UP = 48 -- a baseplate sits low in its hull and may dip into a crest for a moment

-- A soldier left standing where no route reaches (a plateau outside the playable map) goes to the nearest ground of its
-- base's connected piece of the map. Stationary for OFF_CHECKS checks in a row, and either farther than OFF_R from the
-- nearest navigation node or in another connected piece than its base.
local OFF_CHECKS, OFF_R, OFF_SPEED2 = 5, 900, 20 * 20
-- A man already within OFF_NEAR of the ground he would be put on is left where he is, and one man is moved at most once
-- in OFF_AGAIN s: without both, a few men hop again and again.
local OFF_NEAR, OFF_AGAIN = 300, 60

--- Where soldier (of a squad of base Base) should be put back, or nil: it is off the graph the base lives on.
function Inf.OffGraphSpot(nav, pos, base)
	if not (nav and nav.Ready and nav.Nearest and nav.Pos and nav.Comp and IsValid(base)) then return nil end
	local home = nav.Nearest(base:GetPos())
	if not home then return nil end
	local node, distSqr = nav.Nearest(pos)
	if node and distSqr <= OFF_R * OFF_R and (nav.Comp[node] == nav.Comp[home] or Inf.Bridged and Inf.Bridged(nav, node, home)) then return nil end
	local back = nav.Nearest(pos, nav.Comp[home]) or home -- off the map entirely: Nearest has nothing, so the base's own node
	if nav.Pos[back]:DistToSqr(pos) <= OFF_NEAR * OFF_NEAR then return nil end
	return nav.Pos[back]
end

--- He can walk neither home nor to where he is ordered: left on another level, he would run at it forever.
function Inf.Stranded(nav, pos, squad)
	local order, base = squad.Order, squad.Base
	if (squad.StageUntil or 0) > CurTime() or not (order and order.Pos and nav and nav.Ready and nav.Nearest and nav.Comp and IsValid(base)) then return false end
	local here, home = nav.Nearest(pos), nav.Nearest(base:GetPos())
	if not (here and home) or nav.Comp[here] == nav.Comp[home] or Inf.Bridged and Inf.Bridged(nav, here, home) then return false end
	local goal = nav.Nearest(order.Pos)
	return goal ~= nil and nav.Comp[here] ~= nav.Comp[goal] and not (Inf.Bridged and Inf.Bridged(nav, here, goal))
end

--- A person has the spot in sight now. TW.SoldierWatched asks who needs a body: with a player about, nearly everyone,
--- so a man stranded under the player's own level would never be fetched.
function Inf.InView(pos) return TW.HumanSees ~= nil and TW.HumanSees(pos.x, pos.y, pos.z + 40, 600 * 600, 30000 * 30000, 0.35, 0) == true end

-- The last UNVOID_LOG soldiers set back to where they last stood inside (the live report's Counters.UnvoidLog): where, where
-- they go back to, and what the two tests said, to tell terrain from a tunnel under it.
local UNVOID_LOG = 16
function Inf.NoteUnvoid(soldier, pos)
	local log = Inf.UnvoidLog or {}
	Inf.UnvoidLog = log
	local good = soldier.TW_LastGood
	Probe:SetUnpacked(pos.x, pos.y, pos.z + FEET_UP)
	local row = { Ent = soldier:EntIndex(), X = math.floor(pos.x), Y = math.floor(pos.y), Z = math.floor(pos.z), BackX = math.floor(good.x), BackY = math.floor(good.y),
		BackZ = math.floor(good.z), InWorld = util.IsInWorld(Probe), UnderTerrain = Inf.UnderTerrain(pos.x, pos.y, pos.z + FEET_UP), OnGround = soldier.loco and soldier.loco:IsOnGround() or false, At = math.floor(CurTime()) }
	Inf.UnvoidAt = (Inf.UnvoidAt or 0) % UNVOID_LOG + 1
	log[Inf.UnvoidAt] = row
end

-- Sunk SUNK_MIN to SUNK_MAX u into the ground he cannot walk out, and the engine still reads him as standing (live
-- gm_genesis: four men stood 10 to 20 u inside terrain or a brush, reported as floating).
local SUNK_MIN, SUNK_MAX = 4, 40
local SunkTr = { mask = MASK_NPCSOLID_BRUSHONLY }
local SunkFrom, SunkTo = Vector(), Vector()
--- Where Soldier at Pos stands once out of the floor or terrain he is sunk into, or nil.
function Inf.Sunk(pos, soldier)
	if not util.TraceLine then return nil end
	SunkFrom:SetUnpacked(pos.x, pos.y, pos.z + SUNK_MAX)
	SunkTo:SetUnpacked(pos.x, pos.y, pos.z + SUNK_MIN)
	SunkTr.start, SunkTr.endpos, SunkTr.filter = SunkFrom, SunkTo, soldier
	local hit = util.TraceLine(SunkTr)
	if not (hit and hit.Hit and hit.HitWorld and not hit.StartSolid and hit.HitNormal.z > 0.5) then return nil end
	return Vector(pos.x, pos.y, hit.HitPos.z + 1)
end

local RoomTr = { mask = MASK_NPCSOLID }
local ROOM_MINS, ROOM_MAXS = Vector(-13, -13, 0), Vector(13, 13, 72)
local function Room(at, soldier)
	if not util.TraceHull then return true end
	local mins, maxs = ROOM_MINS, ROOM_MAXS
	if soldier.GetCollisionBounds then mins, maxs = soldier:GetCollisionBounds() end
	RoomTr.start, RoomTr.endpos, RoomTr.filter, RoomTr.mins, RoomTr.maxs = at, at, soldier, mins, maxs
	local hit = util.TraceHull(RoomTr)
	return not (hit.Hit or hit.StartSolid)
end

-- A step aside is not noticed past MOVE_SEEN u, even in plain view (live: held for a player 20000 u off who could, in
-- principle, see the spot). NODE_REACH: how far off the walkable node may be.
local MOVE_SEEN, NODE_REACH = 6000, 300
local function Unseen(pos)
	return not (TW.HumanSees and TW.HumanSees(pos.x, pos.y, pos.z + 40, 600 * 600, MOVE_SEEN * MOVE_SEEN, 0.35, 0))
end

--- Where a sunk Soldier at Pos is put, or nil: straight up, or, with no room above (the engine sets a body lifted into
--- something straight back: live, a wall or a barricade over him), while nobody sees it, on clear ground beside him or
--- else at the nearest walkable node.
function Inf.Unsink(pos, soldier)
	local up = Inf.Sunk(pos, soldier)
	if not up or Room(up, soldier) then return up end
	local seed = (soldier.EntIndex and soldier:EntIndex() or 1) + math.floor(CurTime() / CHECK_S) -- another way each pass
	local spot = Inf.ClearSpot(pos, 0, seed, soldier)
	if not (spot and Room(spot, soldier)) then
		local nav, node, distSqr = TW.Nav
		if nav and nav.Ready and nav.Nearest then node, distSqr = nav.Nearest(pos) end
		spot = node and distSqr <= NODE_REACH * NODE_REACH and nav.Pos[node] + Vector(0, 0, 8) or nil
		if spot and not Room(spot, soldier) then spot = nil end
	end
	if spot and Unseen(pos) and Unseen(spot) then return spot end
end

-- Records Pos as the last good spot.
local function Good(soldier, pos)
	local lastGood = soldier.TW_LastGood
	if lastGood then lastGood:SetUnpacked(pos.x, pos.y, pos.z) else soldier.TW_LastGood = Vector(pos.x, pos.y, pos.z) end
end

-- On his own feet: not held by a vehicle or anything else, nor part way through a climb, a leap or a burrow.
local function Afoot(soldier)
	return not (IsValid(soldier:GetParent()) or soldier.TW_Scale or soldier.TW_LeapUntil or soldier.Burrowed
		or soldier.TW_Way and soldier.TW_Way.Climb)
end

--- One pass over squads ({ Members = { soldier, ... } }).
-- Every soldier in one tick was a stall in a big war: the check runs SLICES times in CHECK_S, each time on the soldiers
-- whose turn it is, so each man is still seen once per CHECK_S.
Inf.CHECK_SLICES = 20
local Turn = {}
local function Due(members, slice)
	for i = #Turn, 1, -1 do Turn[i] = nil end
	for _, soldier in ipairs(members) do
		if IsValid(soldier) and soldier:EntIndex() % Inf.CHECK_SLICES == slice then Turn[#Turn + 1] = soldier end
	end
	return Turn
end

--- Slice (0..CHECK_SLICES - 1) limits the check to the soldiers whose turn it is; nil checks everyone.
function Inf.WorldCheck(squads, slice)
	for _, squad in ipairs(squads) do
		for _, soldier in ipairs(slice and Due(squad.Members or {}, slice) or squad.Members or {}) do
			if IsValid(soldier) and soldier.TW_Ride then -- on a vehicle (sv_infantry_board.lua): never moved from here
				local pos = soldier:GetPos()
				if Inside(pos) then Good(soldier, pos) end
			elseif IsValid(soldier) then
				local pos = soldier:GetPos()
				local nav = TW.Nav
				if nav and nav.Ready and nav.InSkyRoom and nav.InSkyRoom(pos.x, pos.y, pos.z) then -- drawn as a giant on every horizon
					local down = Inf.OffGraphSpot(nav, pos, squad.Base)
					if down and not (Inf.InView(pos) or Inf.InView(down)) then
						pos = down + Vector(0, 0, 8)
						soldier:SetPos(pos)
						Inf.OffGraphMoved = (Inf.OffGraphMoved or 0) + 1
					end
				end
				local raised = Afoot(soldier) and Inf.Unsink(pos, soldier)
				if raised then
					if raised.x ~= pos.x or raised.y ~= pos.y then soldier.GoalChanged, soldier.TW_Way = true, nil end
					pos = raised
					soldier:SetPos(pos)
					if soldier.loco then soldier.loco:SetVelocity(Vector(0, 0, 0)) end
					Inf.Raised = (Inf.Raised or 0) + 1
				end
				-- Standing on ground inside the world is inside even where a displacement lies over him: a cave or tunnel under
				-- terrain (seen live on gm_genesis: 5 men on a floor set back every 2 s, a teleport of 100-300 u each).
				-- Only a soldier in the air under terrain is the void case this guard is for.
				if Inside(pos) or (soldier.loco and soldier.loco:IsOnGround() and util.IsInWorld(Probe)) then
					Good(soldier, pos)
					local stranded = not IsValid(soldier:GetParent()) and Inf.Stranded(TW.Nav, pos, squad)
					if stranded or (soldier:GetVelocity():LengthSqr() < OFF_SPEED2 and not IsValid(soldier:GetParent())) then
						-- (a squad in a staged scene, sv_stage.lua, fights where it was put until the scene ends; a man held at a post,
						-- a gun or a piece he works, ENT:Seat, was sent there and stands still on purpose)
						local spot = (squad.StageUntil or 0) <= CurTime() and not soldier.TW_Seat and Inf.OffGraphSpot(TW.Nav, pos, squad.Base)
						soldier.TW_OffChecks = spot and (soldier.TW_OffChecks or 0) + 1 or 0
						local near = not stranded and TW.SoldierWatched -- one who can still walk stays while anyone is about
						if spot and soldier.TW_OffChecks >= OFF_CHECKS and CurTime() >= (soldier.TW_OffNext or 0)
							and not (Inf.InView(pos) or Inf.InView(spot) or near and (near(pos) or near(spot))) then -- put back unseen only
							soldier.TW_OffChecks, soldier.TW_OffNext = 0, CurTime() + OFF_AGAIN
							Inf.OffGraphMoved = (Inf.OffGraphMoved or 0) + 1
							soldier:SetPos(spot + Vector(0, 0, 8))
						end
					else
						soldier.TW_OffChecks = 0
					end
				elseif soldier.TW_LastGood then
					Inf.Unvoided = (Inf.Unvoided or 0) + 1
					Inf.NoteUnvoid(soldier, pos)
					local back = soldier.TW_LastGood
					-- Already there: wedged (live: held in the air inside a barricade, set onto the same spot every 2 s).
					local node = back:DistToSqr(pos) < 24 * 24 and TW.Nav and TW.Nav.Ready and TW.Nav.Nearest(pos)
					if node then
						back = TW.Nav.Pos[node] + Vector(0, 0, 8)
						soldier.TW_LastGood = back
					end
					soldier:SetPos(back)
				elseif not Inf.InView(pos) then
					soldier:Remove()
				end
			end
		end
	end
end

--- Vehicles: two failed checks in a row (a hull clipping into terrain for a moment is not lost) and it is recycled.
function Inf.WorldCheckUnits(list)
	for _, unit in ipairs(list) do
		if unit.Alive and unit.Activated and unit.Pos and not unit.Inserted then
			if Inside(unit.Pos, PLATE_UP) then
				unit.VoidChecks = 0
			else
				unit.VoidChecks = (unit.VoidChecks or 0) + 1
				if unit.VoidChecks >= 2 then
					TW.MsgN(string.format("[TW-stall] RECYCLE unit %d %s why=out_of_world at %d,%d,%d", unit.Id or 0, tostring(unit.Entry and unit.Entry.Name), unit.Pos.x, unit.Pos.y, unit.Pos.z))
					unit:Recycle()
				end
			end
		end
	end
end

local NudgeTr = { mask = MASK_NPCSOLID_BRUSHONLY, output = {} }
local From, To = Vector(), Vector()
--- A spot for a soldier to stand beside a vehicle of footprint Reach around Center, or nil: on ground (a walkable
--- slope under it, near the vehicle's height and not under terrain), with a soldier's hull of free space, clear of the
--- vehicle. Rings outward from just past the footprint; Seed spreads soldiers of one squad over the ring.
local SOLDIER_MINS, SOLDIER_MAXS = Vector(-13, -13, 2), Vector(13, 13, 72)
local SpotDown = { mask = MASK_NPCSOLID, output = {} }
local SpotHull = { mask = MASK_NPCSOLID, mins = SOLDIER_MINS, maxs = SOLDIER_MAXS, output = {} }
function Inf.ClearSpot(center, reach, seed, filter)
	if not (util.TraceLine and util.TraceHull) then return nil end
	local first = (reach or 150) + 40
	local far = (reach or 150) * 0.75 + 120 -- the most a slope rises or falls out to the ring
	for ring = 0, 2 do
		for k = 0, 7 do
			local angle, r = seed * 2.39996 + k * 0.785, first + ring * 60
			local x, y = center.x + math.cos(angle) * r, center.y + math.sin(angle) * r
			SpotDown.start, SpotDown.endpos, SpotDown.filter = Vector(x, y, center.z + 200), Vector(x, y, center.z - 600), filter
			local down = util.TraceLine(SpotDown)
			if down.Hit and not down.StartSolid and down.HitNormal.z > 0.7 and math.abs(down.HitPos.z - center.z) < far then
				local feet = down.HitPos + Vector(0, 0, 2)
				SpotHull.start, SpotHull.endpos, SpotHull.filter = feet, feet, filter
				local room = util.TraceHull(SpotHull)
				if not (room.Hit or room.StartSolid) and Inside(feet) then return feet end
			end
		end
	end
end

--- Where a stuck soldier at Pos may be nudged by (dx, dy): that spot 16 u up when it is inside the world, reachable in a
--- straight line and has ground within GROUND_MAX u under it; nil otherwise (stay put).
function Inf.SafeNudge(pos, dx, dy)
	local x, y, z = pos.x + dx, pos.y + dy, pos.z + FEET_UP
	To:SetUnpacked(x, y, z)
	if not util.IsInWorld(To) or Inf.UnderTerrain(x, y, z) then return nil end
	From:SetUnpacked(pos.x, pos.y, pos.z + FEET_UP)
	NudgeTr.start, NudgeTr.endpos = From, To
	if util.TraceLine(NudgeTr).Hit then return nil end
	From:SetUnpacked(x, y, z)
	To:SetUnpacked(x, y, z - GROUND_MAX)
	NudgeTr.start, NudgeTr.endpos = From, To
	if not util.TraceLine(NudgeTr).Hit then return nil end
	return Vector(x, y, z)
end

if SERVER then
	local slice = 0
	timer.Create("TW_WorldGuard", CHECK_S / Inf.CHECK_SLICES, 0, function()
		slice = (slice + 1) % Inf.CHECK_SLICES
		if not TW.CV.Enabled:GetBool() then return end
		if Inf.All then Inf.WorldCheck(Inf.All(), slice) end
		if slice == 0 and TW.Units and TW.Units.List then Inf.WorldCheckUnits(TW.Units.List) end
	end)
end
