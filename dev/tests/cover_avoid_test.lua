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
end
