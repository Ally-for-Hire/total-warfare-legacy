-- World queries every vehicle file shares (no Unit state): ground height under a point, water at a point (cached per
-- cell: map water never moves), the nearest living human, whether a human could see a point.

TW.Units = TW.Units or {}
local Units = TW.Units

local GroundTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local GroundOut = GroundTr.output
local GroundFrom, GroundTo = Vector(), Vector()

--- World ground height under (X, Y) near Z, or nil.
local function GroundAt(x, y, z)
	GroundFrom:SetUnpacked(x, y, z + 300)
	GroundTo:SetUnpacked(x, y, z - 900)
	GroundTr.start, GroundTr.endpos = GroundFrom, GroundTo
	util.TraceLine(GroundTr)
	return GroundOut.Hit and GroundOut.HitPos.z or nil
end
Units.GroundAt = GroundAt
--- Up component of the ground's normal at the last GroundAt hit (1 = flat; 1 when the trace gave none).
function Units.GroundNz() local normal = GroundOut.HitNormal return normal and normal.z or 1 end

--- Is there water at (X, Y) near height Z (the ground there, or Z when the ground is not found)? Point contents 24 u up.
--- ground: Z already is the ground height (no ground trace).
-- Map water never moves, so answers are kept per 128 u cell and 256 u layer (bounded: the table is dropped at 4096).
local WetPoint, WetCache, WetCount = Vector(), {}, 0
function Units.Wet(x, y, z, ground)
	if TW.Nav and TW.Nav.HasWater == false or not (util.PointContents and CONTENTS_WATER) then return false end -- dry map: free
	local cellKey = (math.floor(x / 128) * 1024 + math.floor(y / 128)) * 64 + math.floor(z / 256)
	local wet = WetCache[cellKey]
	if wet ~= nil then return wet end
	local groundZ = ground and z or Units.GroundAt and Units.GroundAt(x, y, z) or z
	WetPoint:SetUnpacked(x, y, (groundZ or z) + TW.FORD_DEPTH) -- deeper than a ford
	wet = bit.band(util.PointContents(WetPoint) or 0, CONTENTS_WATER) ~= 0
	if WetCount >= 4096 then WetCache, WetCount = {}, 0 end
	WetCache[cellKey], WetCount = wet, WetCount + 1
	return wet
end
function Units.WetReset() WetCache, WetCount = {}, 0 end

--- Squared distance to the nearest living human (math.huge with none).
function Units.NearestHuman2(pos)
	local nearest = math.huge
	for _, ply in ipairs(player.GetHumans()) do
		if ply:Alive() then
			local distSqr = ply:GetPos():DistToSqr(pos)
			if distSqr < nearest then nearest = distSqr end
		end
	end
	return nearest
end

local SeenData = { output = {}, mask = MASK_SOLID_BRUSHONLY }
local SeenEnd, SeenEye = Vector(), Vector()
local CAM_REACH2 = 3500 * 3500 -- u around the story on a battle-cam screen (the camera stands up to 2000 u from it)
--- True when the point is near what a battle-cam watcher is shown: the camera is not where their body is.
function TW.CamSees(x, y, z)
	local cam = TW.Cam
	if not (cam and cam.Watchers) then return false end
	for _, watch in pairs(cam.Watchers) do
		local at, after = cam.Where[watch.Cur], cam.Where[watch.Next]
		if at and (x - at.x) ^ 2 + (y - at.y) ^ 2 + (z - at.z) ^ 2 < CAM_REACH2 then return true end
		if after and (x - after.x) ^ 2 + (y - after.y) ^ 2 + (z - after.z) ^ 2 < CAM_REACH2 then return true end
	end
	return false
end
TW.SEAT_VIEW_RISE = 150 -- a driver looks through a vehicle camera above the hull, not from the seat inside it
--- True when a living human could see the point (px, py, pz): within near2 of their eye always; within far2 when closer
--- than open2 or inside their view cone (cosHalf: of its half-angle), with no world brush in between (one trace). In a
--- vehicle the eye is SEAT_VIEW_RISE above the seat and every direction counts (the camera's is not the seat's aim).
--- Used by the unseen rescue (Unit:Rescue) and soldier animation (tw_soldier.lua).
function TW.HumanSees(px, py, pz, near2, far2, cosHalf, open2)
	if TW.CamSees(px, py, pz) then return true end
	for _, human in ipairs(player.GetHumans()) do
		if human:Alive() then
			local eye = human:EyePos()
			local seated = human:InVehicle()
			if seated then
				SeenEye:SetUnpacked(eye.x, eye.y, eye.z + TW.SEAT_VIEW_RISE)
				eye = SeenEye
			end
			local dx, dy, dz = px - eye.x, py - eye.y, pz - eye.z
			local distSqr = dx * dx + dy * dy + dz * dz
			if distSqr < near2 then return true end
			if distSqr < far2 then
				local aim = human:GetAimVector()
				if seated or distSqr < open2 or (aim.x * dx + aim.y * dy + aim.z * dz) > cosHalf * math.sqrt(distSqr) then
					SeenEnd:SetUnpacked(px, py, pz)
					SeenData.start, SeenData.endpos = eye, SeenEnd
					if not util.TraceLine(SeenData).Hit then return true end
				end
			end
		end
	end
	return false
end
