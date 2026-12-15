-- The stage's helpers: what the watch director (sv_stage_watch.lua) uses to send soldiers already in the war somewhere.
-- Nobody is made or moved: a squad is only given an ordinary order, the war's planners leave it alone while it lasts, and it
-- goes back to the war afterwards. There are no hand-written scenes: what happens is what the forces really do.

TW = TW or {}
TW.Stage = TW.Stage or {}
local S = TW.Stage
local IsValid, Vector, math, ipairs = IsValid, Vector, math, ipairs

timer.Remove("TW_Stage") -- an older load ran a scene clock every second

--- The walkable point at Ground (navmesh, else the soldiers' own floor graph), or nil.
function S.Node(ground)
	local area = navmesh.IsLoaded() and navmesh.GetNearestNavArea(ground, false, 300)
	if area and IsValid(area) then
		local p = area:GetClosestPointOnArea(ground)
		if p and math.abs(p.z - ground.z) < 80 and p:DistToSqr(ground) < 300 * 300 then return p end
	end
	local ways = TW.Ways
	local n = ways and ways.Ready and ways.Nearest(ground, 4, true)
	return n and ways.Pos[n] or nil
end

--- Whether Squad may be sent somewhere now: not escorting, riding, captive, in a swarm, already on an errand of the stage,
--- routed or broken, and every living man up and on foot.
function S.Free(squad, now)
	if squad.EscortPly or squad.Riding or squad.Captive or squad.Swarm or (squad.StageUntil or 0) > now
		or (squad.RoutUntil or 0) > now or (squad.BrokenUntil or 0) > now or #squad.Members == 0 then return false end
	for _, m in ipairs(squad.Members) do
		if not IsValid(m) or m.TW_Down or m.TW_Ride or m.TW_Board then return false end
	end
	return true
end

--- Sends a role's squads (Role.Squads) to Pos with an order of Kind; the war's planners leave them alone until Scene.Until.
function S.Order(scene, role, kind, pos, now)
	for _, squad in ipairs(role.Squads) do
		if #squad.Members > 0 and (squad.RoutUntil or 0) <= now then
			TW.Infantry.Attach(squad, nil)
			squad.StageUntil = nil
			TW.Infantry.SetOrder(squad, { Type = kind, Pos = pos, Stage = true }, now)
			squad.StageUntil = scene.Until
		end
	end
end
