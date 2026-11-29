-- Nobody fights under the map. A soldier pushed through a wall or a displacement (the stuck nudge moved it blindly) kept
-- fighting in the void below. Every CHECK_S s each soldier inside the world records where it stands; one outside goes
-- back there, and one that never stood inside is removed. A vehicle outside the world for two checks in a row is
-- recycled. The stuck nudge (Inf.SafeNudge) only moves to a spot inside the world, in reach, with ground under it.
-- util.IsInWorld is true in the open space under a displacement (terrain), so Inside also asks whether a displacement
-- lies over the point: a line up (it passes through a displacement from below, or stops on it), then down from where it
-- ended to the point.
PB = PB or {}
PB.Infantry = PB.Infantry or {}
local Inf = PB.Infantry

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

--- One pass over squads ({ Members = { soldier, ... } }).
function Inf.WorldCheck(squads)
	for _, squad in ipairs(squads) do
		for _, soldier in ipairs(squad.Members or {}) do
			if IsValid(soldier) then
				local pos = soldier:GetPos()
				if Inside(pos) then
					local lastGood = soldier.PB_LastGood
					if lastGood then lastGood:SetUnpacked(pos.x, pos.y, pos.z) else soldier.PB_LastGood = Vector(pos.x, pos.y, pos.z) end
				elseif soldier.PB_LastGood then
					Inf.Unvoided = (Inf.Unvoided or 0) + 1
					soldier:SetPos(soldier.PB_LastGood)
				else
					soldier:Remove()
				end
			end
		end
	end
end

--- Vehicles: two failed checks in a row (a hull clipping into terrain for a moment is not lost) and it is recycled. A
--- ghost is not judged: it has no physics, its straight legs may cut a corner, and Settle places it on clear ground.
function Inf.WorldCheckUnits(list)
	for _, unit in ipairs(list) do
		if unit.Alive and unit.Activated and unit.Pos and not unit.Inserted and not unit.Ghost then
			if Inside(unit.Pos, PLATE_UP) then
				unit.VoidChecks = 0
			else
				unit.VoidChecks = (unit.VoidChecks or 0) + 1
				if unit.VoidChecks >= 2 then
					MsgN(string.format("[PB-stall] RECYCLE unit %d %s why=out_of_world at %d,%d,%d", unit.Id or 0, tostring(unit.Entry and unit.Entry.Name), unit.Pos.x, unit.Pos.y, unit.Pos.z))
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

if SERVER and PB.Sched and PB.Sched.Every then
	PB.Sched.Every("world_guard", CHECK_S, function()
		if Inf.All then Inf.WorldCheck(Inf.All()) end
		if PB.Units and PB.Units.List then Inf.WorldCheckUnits(PB.Units.List) end
	end)
end
