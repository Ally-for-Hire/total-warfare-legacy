-- World queries every vehicle file shares (no Unit state): ground height under a point, water at a point (cached per
-- cell: map water never moves), the nearest living human.

PB.Units = PB.Units or {}
local Units = PB.Units

local GTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local GOut = GTr.output
local GFrom, GTo = Vector(), Vector()

--- World ground height under (X, Y) near Z, or nil.
local function GroundAt(x, y, z)
	GFrom:SetUnpacked(x, y, z + 300)
	GTo:SetUnpacked(x, y, z - 900)
	GTr.start, GTr.endpos = GFrom, GTo
	util.TraceLine(GTr)
	return GOut.Hit and GOut.HitPos.z or nil
end
Units.GroundAt = GroundAt
--- Up component of the ground's normal at the last GroundAt hit (1 = flat; 1 when the trace gave none).
function Units.GroundNz() local n = GOut.HitNormal return n and n.z or 1 end

--- Is there water at (X, Y) near height Z (the ground there, or Z when the ground is not found)? Point contents 24 u up.
--- Ground: Z already is the ground height (no ground trace).
-- Map water never moves, so answers are kept per 128 u cell and 256 u layer (bounded: the table is dropped at 4096).
local WetP, WetCache, WetN = Vector(), {}, 0
function Units.Wet(x, y, z, ground)
	if PB.Nav and PB.Nav.HasWater == false or not (util.PointContents and CONTENTS_WATER) then return false end -- dry map: free
	local k = (math.floor(x / 128) * 1024 + math.floor(y / 128)) * 64 + math.floor(z / 256)
	local c = WetCache[k]
	if c ~= nil then return c end
	local g = ground and z or Units.GroundAt and Units.GroundAt(x, y, z) or z
	WetP:SetUnpacked(x, y, (g or z) + 24)
	c = bit.band(util.PointContents(WetP) or 0, CONTENTS_WATER) ~= 0
	if WetN >= 4096 then WetCache, WetN = {}, 0 end
	WetCache[k], WetN = c, WetN + 1
	return c
end
function Units.WetReset() WetCache, WetN = {}, 0 end

--- Squared distance to the nearest living human (math.huge with none).
function Units.NearestHuman2(pos)
	local best = math.huge
	for _, p in ipairs(player.GetHumans()) do
		if p:Alive() then
			local d = p:GetPos():DistToSqr(pos)
			if d < best then best = d end
		end
	end
	return best
end
