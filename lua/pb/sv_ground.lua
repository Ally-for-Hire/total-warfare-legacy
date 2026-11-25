-- World queries every vehicle file shares (no Unit state): ground height under a point, water at a point (cached per
-- cell: map water never moves), the nearest living human.

PB.Units = PB.Units or {}
local Units = PB.Units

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
	if PB.Nav and PB.Nav.HasWater == false or not (util.PointContents and CONTENTS_WATER) then return false end -- dry map: free
	local cellKey = (math.floor(x / 128) * 1024 + math.floor(y / 128)) * 64 + math.floor(z / 256)
	local wet = WetCache[cellKey]
	if wet ~= nil then return wet end
	local groundZ = ground and z or Units.GroundAt and Units.GroundAt(x, y, z) or z
	WetPoint:SetUnpacked(x, y, (groundZ or z) + 24)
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
