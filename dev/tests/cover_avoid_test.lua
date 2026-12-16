-- Cover avoidance (sv_fort.lua F.CoverAvoid): a vehicle's route keeps off the standing fort pieces, which the nav graph
-- built before them does not know: one flat circle per piece, wide enough for the hull, the nearest ones first.
return function(check)
	local f = TW.Fort
	local function Piece(x, y) return { GetPos = function() return Vector(x, y, 0) end } end
	local gone = { Valid = false }
	local pieces = { siteA = { Piece(100, 0), Piece(200, 0), gone }, siteB = { Piece(5000, 0) } }
	local avoid = {}
	f.CoverAvoid(pieces, Vector(0, 0, 0), 200, avoid)
	local r = f.LEN / 2 + 120
	check(#avoid == 3 and avoid[1][1].x == 100 and avoid[1][2] == r * r and avoid[1][4] == true,
		"cover avoid: a flat circle per standing piece, nearest first, half its length plus most of the hull across")
	local many = { site = {} }
	for i = 1, 50 do many.site[i] = Piece(i * 100, 0) end
	avoid = {}
	f.CoverAvoid(many, Vector(0, 0, 0), 150, avoid)
	check(#avoid == f.COVER_AVOID_MAX and avoid[#avoid][1].x == f.COVER_AVOID_MAX * 100, "cover avoid: at most the nearest few, so a route solve stays cheap")
	-- gm_genesis: a howitzer stood nose-first in its own camp's shelter. Camp buildings are walls to a route too.
	local function House(x, z, solid) return { Valid = true, IsSolid = function() return solid end, BoundingRadius = function() return 120 end,
		WorldSpaceCenter = function() return Vector(x, 0, z) end } end
	local saved = ents.FindByClass
	ents.FindByClass = function(class) return class == "tw_structure" and { House(300, 0, true), House(500, 0, false), House(700, 6000, true), House(90000, 0, true) } or {} end
	avoid = {}
	TW.Units.BuildingAvoid(Vector(0, 0, 0), 200, avoid)
	ents.FindByClass = saved
	check(#avoid == 1 and avoid[1][1].x == 300 and avoid[1][2] == 240 * 240 and avoid[1][4] == true and avoid[1][3] >= 40,
		"building avoid: a solid building near and on this floor is a wall; a frame, another floor or far away is not (" .. #avoid .. ")")
end
