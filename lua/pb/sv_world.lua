-- Nobody fights under the map. A soldier pushed through a wall or a displacement (the stuck nudge moved it blindly) kept
-- fighting in the void below. Every CHECK_S s each soldier inside the world records where it stands; one outside goes
-- back there, and one that never stood inside is removed. A vehicle outside the world for two checks in a row is
-- recycled. The stuck nudge (Inf.SafeNudge) only moves to a spot inside the world, in reach, with ground under it.
PB = PB or {}
PB.Infantry = PB.Infantry or {}
local Inf = PB.Infantry

local CHECK_S, FEET_UP, GROUND_MAX = 2, 16, 80
local Probe = Vector()

local function Inside(p)
	Probe:SetUnpacked(p.x, p.y, p.z + FEET_UP) -- feet stand on the floor's surface
	return util.IsInWorld(Probe)
end

--- One pass over squads ({ Members = { soldier, ... } }).
function Inf.WorldCheck(squads)
	for _, sq in ipairs(squads) do
		for _, m in ipairs(sq.Members or {}) do
			if IsValid(m) then
				local p = m:GetPos()
				if Inside(p) then
					local g = m.PB_LastGood
					if g then g:SetUnpacked(p.x, p.y, p.z) else m.PB_LastGood = Vector(p.x, p.y, p.z) end
				elseif m.PB_LastGood then
					Inf.Unvoided = (Inf.Unvoided or 0) + 1
					m:SetPos(m.PB_LastGood)
				else
					m:Remove()
				end
			end
		end
	end
end

--- Vehicles: two failed checks in a row (a hull clipping into terrain for a moment is not lost) and it is recycled. A
--- ghost is not judged: it has no physics, its straight legs may cut a corner, and Settle places it on clear ground.
function Inf.WorldCheckUnits(list)
	for _, u in ipairs(list) do
		if u.Alive and u.Activated and u.Pos and not u.Inserted and not u.Ghost then
			if Inside(u.Pos) then
				u.VoidChecks = 0
			else
				u.VoidChecks = (u.VoidChecks or 0) + 1
				if u.VoidChecks >= 2 then
					MsgN(string.format("[PB-stall] RECYCLE unit %d %s why=out_of_world at %d,%d,%d", u.Id or 0, tostring(u.Entry and u.Entry.Name), u.Pos.x, u.Pos.y, u.Pos.z))
					u:Recycle()
				end
			end
		end
	end
end

local NudgeTr = { mask = MASK_NPCSOLID_BRUSHONLY, output = {} }
local From, To = Vector(), Vector()
--- Where a stuck soldier at Pos may be nudged by (dx, dy): that spot 16 u up when it is inside the world, reachable in a
--- straight line and has ground within GROUND_MAX u under it; nil otherwise (stay put).
function Inf.SafeNudge(pos, dx, dy)
	local x, y, z = pos.x + dx, pos.y + dy, pos.z + FEET_UP
	To:SetUnpacked(x, y, z)
	if not util.IsInWorld(To) then return nil end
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
