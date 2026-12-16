-- Structures (lua/tw/sv_structure.lua): pieces rise through the stages as work is paid in, damage runs the stages
-- backwards to a ruin, a hostile definition is refused or bounded, and footprints overlap only when they touch.
return function(check, root)
	dofile(root .. "lua/tw/sv_structure.lua")
	local s = TW.Structure

	local function Hut(x, y, yaw)
		return s.New({ Kind = "hut", Cost = 100, X = x, Y = y, Z = 0, Yaw = yaw or 0, Pieces = {
			{ X = 0, Y = 0, Z = 4, HX = 100, HY = 80, HZ = 4, Stage = 2 },     -- foundation slab
			{ X = 0, Y = 0, Z = 60, HX = 100, HY = 80, HZ = 52, Stage = 3 },   -- frame
			{ X = 0, Y = 80, Z = 60, HX = 100, HY = 4, HZ = 52, Stage = 4 },   -- a wall
			{ X = 0, Y = 0, Z = 116, HX = 104, HY = 84, HZ = 4, Stage = 5 },   -- roof
		} })
	end

	local hut = Hut(0, 0)
	check(hut ~= nil and hut.Stage == 1 and s.StageName(hut) == "plan", "structure: a new structure is a plan")
	check(s.Standing(hut) == 0, "structure: a plan has no standing piece")
	local stages = {}
	for _ = 1, 40 do
		local before = hut.Stage
		s.Work(hut, 5)
		if hut.Stage ~= before then stages[#stages + 1] = hut.Stage end
	end
	check(table.concat(stages, ",") == "2,3,4,5", "structure: work raises it one stage at a time (" .. table.concat(stages, ",") .. ")")
	check(s.Done(hut) and s.Standing(hut) == 4, "structure: paid in full it is done with every piece standing")
	check(s.Work(hut, 50) == 0, "structure: a done structure takes no more work")

	-- Damage: a broken roof drops it to walls; breaking the foundation leaves a ruin.
	local event = s.Damage(hut, 4, 1e9)
	check(event == "stage" and hut.Stage == 4, "structure: losing the roof drops it to its walls (" .. tostring(event) .. ")")
	s.Damage(hut, 3, 1e9) s.Damage(hut, 2, 1e9)
	event = s.Damage(hut, 1, 1e9)
	check(event == "ruined" and hut.Stage == 0 and s.StageName(hut) == "ruin", "structure: a broken foundation leaves a ruin")
	check(s.Damage(hut, 1, 10) == nil, "structure: a ruin takes no damage")
	local small = Hut(0, 0)
	s.Work(small, 1e6)
	check(s.Damage(small, 3, 1) == "damaged" and small.Stage == 5, "structure: a scratch leaves the stage alone")

	-- Hostile definitions: refused or bounded, never trusted.
	check(s.New(nil) == nil and s.New({ Pieces = {} }) == nil, "structure: no pieces, no structure")
	check(s.New({ X = 0 / 0, Y = 0, Z = 0, Pieces = { { HX = 1, HY = 1, HZ = 1 } } }) == nil, "structure: a NaN position is refused")
	local many = {}
	for i = 1, 500 do many[i] = { X = i, HX = 1e9, HY = -5, HZ = 1, Stage = 99 } end
	local big = s.New({ X = 0, Y = 0, Z = 0, Pieces = many })
	check(big ~= nil and #big.Pieces == s.MAX_PIECES, "structure: piece count is capped at " .. s.MAX_PIECES)
	local piece = big.Pieces[1]
	check(piece.HX == s.MAX_HALF and piece.HY == s.MIN_HALF and piece.Stage == #s.STAGES, "structure: sizes and stages are clamped")

	-- Footprints: two huts side by side do not overlap; nudged together they do; a rotated hut is tested by its corners.
	local a, b = Hut(0, 0), Hut(230, 0)
	check(not s.Overlaps(a, b), "structure: huts 230 apart do not overlap")
	check(s.Overlaps(a, b, 40), "structure: within the asked gap they count as touching")
	check(s.Overlaps(a, Hut(150, 0)), "structure: huts 150 apart overlap")
	check(not s.Overlaps(a, Hut(0, 0 + 400, 45)), "structure: a rotated hut far off does not overlap")
	check(s.Overlaps(a, Hut(190, 0, 45)), "structure: a rotated hut's corner reaching in overlaps")
	local fx, fy, hx, hy = s.Footprint(a)
	check(fx == 0 and fy == 0 and hx == 104 and hy == 84, "structure: the footprint covers every piece (" .. hx .. " x " .. hy .. ")")
	local wx, wy = s.PieceAt(Hut(10, 20, 90), 3)
	check(math.abs(wx - (10 - 80)) < 1e-6 and math.abs(wy - 20) < 1e-6, "structure: a piece's world centre turns with the yaw")

	-- Hulls: one box of 8 corners per standing piece, in the structure's own frame, with the piece it stands for.
	local built = Hut(0, 0)
	check(#s.Hulls(built) == 0, "structure: a plan has no hull")
	s.Work(built, 50) -- foundation and frame
	local hulls, owners = s.Hulls(built)
	check(#hulls == 2 and owners[1] == 1 and owners[2] == 2 and #hulls[1] == 8, "structure: one 8-corner hull per standing piece")
	local top = -math.huge
	for _, v in ipairs(hulls[2]) do top = math.max(top, v.z) end
	check(top == 112, "structure: hull corners are local to the origin (" .. top .. ")")
	s.Work(built, 1e6)
	s.Damage(built, 3, 1e9) -- the wall breaks: the roof falls with it
	hulls, owners = s.Hulls(built)
	check(#hulls == 2 and owners[2] == 2, "structure: broken and unreached pieces have no hull")

	-- PieceAtPoint: a world point inside a standing piece names it; the yaw turns the frame; air and broken pieces do not.
	local turned = Hut(1000, 0, 90)
	s.Work(turned, 1e6)
	check(s.PieceAtPoint(turned, 1000, 0, 4) == 1, "structure: a point in the slab is the slab")
	check(s.PieceAtPoint(turned, 1000 - 80, 0, 60) == 3, "structure: a point in the turned wall is the wall")
	check(s.PieceAtPoint(turned, 1000, 110, 60) == nil, "structure: a point past the turned footprint is no piece")
	check(s.PieceAtPoint(turned, 1000, 0, 300) == nil, "structure: a point above the roof is no piece")
	check(s.PieceAtPoint(turned, 1000 - 86, 0, 60, 3) == 3, "structure: a point on a face, within the slack, is that piece")
	check(s.PieceAtPoint(turned, 0 / 0, 0, 0) == nil, "structure: a point that is not a number is no piece")
	-- A blast centre outside every piece: the nearest piece within reach takes it.
	check(s.PieceAtPoint(turned, 1000, 140, 4, 64) == 1, "structure: a blast 40 u past the slab's end is the slab's")
	check(s.PieceAtPoint(turned, 1000, 140, 4, 3) == nil, "structure: out of reach it is no piece")
	check(s.PieceAtPoint(turned, 1000, 0, 400, 64) == nil, "structure: a blast far above the roof reaches no piece")
	check(s.PieceAtPoint(turned, 870, 150, 4, 64) == nil, "structure: reach is a distance: 50 u out past a corner on two sides is 71 u away")
	s.Damage(turned, 1, 1e9)
	check(s.PieceAtPoint(turned, 1000, 0, 4) == nil, "structure: a ruin has no piece to hit")

	-- The client's snapshot: which pieces are broken, as two 32-piece masks, read back onto a fresh copy.
	local wide = { Kind = "wall", X = 0, Y = 0, Z = 0, Pieces = {} }
	for i = 1, 40 do wide.Pieces[i] = { X = i * 10, HX = 4, HY = 4, HZ = 4, Stage = 2 } end
	local sent = s.New(wide)
	sent.Pieces[3].HP, sent.Pieces[40].HP = 0, 0
	local lo, hi = s.Broken(sent)
	check(lo == 4 and hi == 128, "structure: broken pieces 3 and 40 are bit 2 of the low mask and bit 7 of the high (" .. tostring(lo) .. ", " .. tostring(hi) .. ")")
	local got = s.New(wide)
	s.SetBroken(got, lo, hi)
	local broken = {}
	for i, p in ipairs(got.Pieces) do if p.HP <= 0 then broken[#broken + 1] = i end end
	check(table.concat(broken, ",") == "3,40", "structure: the masks read back break exactly pieces 3 and 40 (" .. table.concat(broken, ",") .. ")")
	-- Bit 31 is the sign bit: pieces 32 and 64 must still read back.
	local full = { Kind = "wall", X = 0, Y = 0, Z = 0, Pieces = {} }
	for i = 1, 64 do full.Pieces[i] = { X = i * 10, HX = 4, HY = 4, HZ = 4, Stage = 2 } end
	local edge = s.New(full)
	edge.Pieces[32].HP, edge.Pieces[64].HP = 0, 0
	local back = s.New(full)
	s.SetBroken(back, s.Broken(edge))
	local edges = {}
	for i, p in ipairs(back.Pieces) do if p.HP <= 0 then edges[#edges + 1] = i end end
	check(table.concat(edges, ",") == "32,64", "structure: pieces 32 and 64 (the sign bit) read back (" .. table.concat(edges, ",") .. ")")
	local whole = s.New(wide)
	s.SetBroken(whole, "x", 0 / 0)
	check(s.Broken(whole) == 0, "structure: masks that are not numbers break nothing")

	-- Faces (no z-fighting): faces 1..6 are top, bottom, +x, -x, +y, -y. A face inside another piece is
	-- not drawn; a face sharing a plane and direction with an earlier piece's overlapping face is pushed out past it.
	local slab = { X = 0, Y = 0, Z = 4, HX = 100, HY = 80, HZ = 4 }
	local block = { X = 0, Y = 0, Z = 58, HX = 100, HY = 80, HZ = 50 }       -- stands on the slab, same sides
	local post = { X = 90, Y = 0, Z = 58, HX = 10, HY = 10, HZ = 50 }         -- inside the block, flush with its +x side
	local hidden, push = s.Faces({ slab, block, post })
	check(hidden[1][1] and hidden[2][2], "faces: where the block stands on the slab neither face is drawn")
	check(not hidden[1][2] and not hidden[2][1], "faces: the slab's underside and the block's top are drawn")
	check(hidden[3][4] and hidden[3][5] and hidden[3][6], "faces: a post inside the block hides its buried faces")
	check(not hidden[3][1] and (push[3][1] or 0) > 0, "faces: the post's top, flush with the block's top, is pushed out")
	check(not hidden[3][3] and (push[3][3] or 0) > 0, "faces: the post's face flush with the block's side is pushed out, not fighting it")
	check(not hidden[1][3] and not hidden[2][3] and (push[1][3] or 0) == 0, "faces: sides that only touch at an edge are drawn and stay put")
	local twin = { X = 0, Y = 0, Z = 0, HX = 10, HY = 10, HZ = 10 }
	local th = s.Faces({ twin, { X = 0, Y = 0, Z = 0, HX = 10, HY = 10, HZ = 10 } })
	local first, second = 0, 0
	for f = 1, 6 do if not th[1][f] then first = first + 1 end if not th[2][f] then second = second + 1 end end
	check(first == 6 and second == 0, "faces: of two identical pieces the first is drawn whole, the second not at all")
	check(#select(1, s.Faces({})) == 0 and s.Faces({ { X = 0 / 0, Y = 0, Z = 0, HX = 1, HY = 1, HZ = 1 } }) ~= nil, "faces: no pieces and NaN pieces are safe")
	-- Ground: Seat fits a plane through the ground under four corners, tilts at
	-- most MaxTilt, and digs in so no corner floats; SeatPieces moves each group as one, level; a ghost piece is neither
	-- solid nor hit.
	local function Near(a, b) return math.abs(a - b) < 1e-6 end
	local dz, pitch, roll = s.Seat(5, 5, 5, 5, 10, 10, 10)
	check(Near(dz, 5) and Near(pitch, 0) and Near(roll, 0), "seat: flat ground seats at its height, level")
	dz, pitch, roll = s.Seat(0, 10, 10, 0, 50, 20, 0)
	check(Near(dz, 0) and Near(pitch, 0) and Near(roll, 0), "seat: a level item on a slope digs in to its lowest corner")
	dz, pitch, roll = s.Seat(0, 10, 10, 0, 50, 20, 45)
	check(Near(dz, 5) and Near(pitch, -math.deg(math.atan(0.1))) and Near(roll, 0), "seat: a tilting item lies along the slope (+x up is a negative pitch)")
	dz, pitch, roll = s.Seat(0, 0, 10, 10, 20, 50, 45)
	check(Near(roll, math.deg(math.atan(0.1))) and Near(pitch, 0), "seat: ground rising to +y rolls it positive")
	dz, pitch = s.Seat(0, 100, 100, 0, 50, 50, 5)
	local tip = 50 * math.tan(math.rad(5))
	check(Near(pitch, -5) and Near(dz, 50 - (50 - tip)), "seat: the tilt is clamped and the low corner still touches")
	local missing = s.Seat(0 / 0, nil, 4, 4, 1, 1, 0)
	check(Near(missing, 0), "seat: a missing ground reads as the origin height")
	local g = s.New({ X = 0, Y = 0, Z = 0, Pieces = {
		{ X = 0, Y = 0, Z = 4, HX = 100, HY = 100, HZ = 4, Stage = 2, Ghost = true },
		{ X = -40, Y = 0, Z = 58, HX = 4, HY = 4, HZ = 50, Stage = 3, Group = 1 }, { X = 40, Y = 0, Z = 58, HX = 4, HY = 4, HZ = 50, Stage = 3, Group = 1 },
		{ X = 0, Y = 0, Z = 110, HX = 44, HY = 10, HZ = 2, Stage = 5, Group = 1 }, { X = 60, Y = 60, Z = 18, HX = 10, HY = 10, HZ = 10, Stage = 4, Group = 2 },
		{ X = 90, Y = 90, Z = 18, HX = 5, HY = 5, HZ = 10, Stage = 4, Group = 999 } } })
	check(g.Pieces[1].Ghost and g.Pieces[2].Group == 1 and g.Pieces[6].Group == 255 and s.New({ X = 0, Y = 0, Z = 0, Pieces = { { Group = "x", Ghost = 1 } } }).Pieces[1].Group == nil,
		"seat: New keeps groups (bounded) and ghosts")
	local seats = s.SeatPieces(g, function(x) return -x / 10 end, 8) -- the ground falls toward +x
	check(Near(seats[1], -4.4 - 8) and Near(g.Pieces[2].Z, 58 - 12.4) and Near(g.Pieces[4].Z - g.Pieces[4].HZ, g.Pieces[2].Z + g.Pieces[2].HZ)
		and Near(g.Pieces[1].Z, 4), "seat: a group moves as one to its lowest ground, the roof stays on its posts, the ghost stays")
	check(s.SeatPieces(g, function() return -1000 end, 8) == seats and Near(g.Pieces[2].Z, 58 - 12.4), "seat: a structure is seated once")
	g.Stage = 5
	local solid = 0
	for _, owner in ipairs(select(2, s.Hulls(g))) do if owner == 1 then solid = solid + 1 end end
	check(solid == 0 and s.PieceAtPoint(g, 0, -80, 6) == nil, "seat: the ghost slab is neither solid nor hit")
	-- A dip under a piece inside a group's outline, lower than the outline's corners: the group still sits on the lowest
	-- ground under any of its pieces, so no piece's bottom is left above the ground.
	local dip = s.New({ X = 0, Y = 0, Z = 0, Pieces = {
		{ X = 0, Y = 0, Z = 4, HX = 100, HY = 100, HZ = 4, Stage = 2, Ghost = true },
		{ X = -80, Y = 0, Z = 18, HX = 10, HY = 10, HZ = 10, Stage = 3, Group = 1 }, { X = 80, Y = 0, Z = 18, HX = 10, HY = 10, HZ = 10, Stage = 3, Group = 1 },
		{ X = 0, Y = 0, Z = 18, HX = 10, HY = 10, HZ = 10, Stage = 4, Group = 1 } } })
	local ground = function(x, y) return math.abs(x) < 12 and math.abs(y) < 12 and -30 or 0 end
	s.SeatPieces(dip, ground, 8)
	local hanging = 0
	for i = 2, 4 do
		local p = dip.Pieces[i]
		local bottom, under = p.Z - p.HZ, math.min(ground(p.X, p.Y), ground(p.X - p.HX, p.Y - p.HY), ground(p.X + p.HX, p.Y + p.HY))
		if bottom > under + 1e-6 then hanging = hanging + 1 end
	end
	check(hanging == 0, "seat: a dip under a piece inside the group's outline leaves no piece hanging (" .. hanging .. ")")
end
