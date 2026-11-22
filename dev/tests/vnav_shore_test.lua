-- Lanes at the waterline (STATE 232): live ws28 gm_construct, lane paths ran along the lake's edge (y ~6340) and 5
-- vehicles entered the water within ~120 u of a waypoint: a lane cell only checked its center. VN.RingDry makes a
-- clearance class count only when the ground its hull covers is dry, so wide hulls keep off the waterline.
return function(check, root)
	local vn = PB.VNav
	check(type(vn.RingDry) == "function", "vnav shore: VNav.RingDry exists")
	if type(vn.RingDry) ~= "function" then return end
	local spc, scw, hw = util.PointContents, CONTENTS_WATER, PB.Nav.HasWater
	CONTENTS_WATER, PB.Nav.HasWater = 32, true
	util.PointContents = function(p) return p.y > 100 and 32 or 0 end
	check(vn.RingDry(0, 0, 0, 72) == true, "vnav shore: water 100 u off is outside a 72 u hull")
	check(vn.RingDry(0, 0, 0, 120) == false, "vnav shore: and inside a 120 u hull")
	-- STATE 235: the top of a flooded ramp (gm_construct ws33: two vehicles slid ~500 u down it): the water surface is
	-- below the cell floor, so a sample at floor + 24 alone reads dry.
	util.PointContents = function(p) return (p.y > 50 and p.z < -30) and 32 or 0 end
	check(vn.RingDry(0, 0, 0, 72) == false, "vnav shore: water below the floor on a sloping shore is not dry")
	PB.Nav.HasWater = false
	check(vn.RingDry(0, 0, 0, 216) == true, "vnav shore: a dry map skips the samples")
	util.PointContents, CONTENTS_WATER, PB.Nav.HasWater = spc, scw, hw
	local f = io.open(root .. "lua/pb/sv_vnav.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("VN.RingDry(x, y, g, RADII[k + 1])", 1, true) ~= nil, "vnav shore: the clearance class needs a dry ring")
end
