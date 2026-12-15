-- Why a side fortifies (sv_fort_why.lua): each reason weighs the cell's score and is named; the walls face the way the
-- enemy comes; a neck is ground that funnels through the cell; a cell already dug keeps its place.
return function(check, root)
	dofile(root .. "lua/tw/sv_fort_why.lua")
	local w = TW.FortWhy
	check(w and w.Judge and w.Neck and w.Along and w.Facing, "fort why: the judge exists")
	if not (w and w.Judge) then return end

	local plain, plainWhy = w.Judge({ Base = 2 })
	check(plain == 2 and plainWhy[1].Key == "frontier", "fort why: a cell with no reason is plain frontier, its score unchanged")
	local seen, seenWhy = w.Judge({ Base = 2, Seen = 2 })
	check(seen > plain and seenWhy[1].Key == "seen", "fort why: where the enemy was seen weighs more and says so")
	local hill, hillWhy = w.Judge({ Base = 2, Hill = true })
	check(hill == plain and hillWhy[1].Key == "hill", "fort why: a hill is named but not counted twice (the worth has it)")
	local _, mixWhy = w.Judge({ Base = 1, Neck = true, Loss = 5, Supply = true })
	check(mixWhy[1].Key == "loss" and mixWhy[2].Key == "narrow" and w.Line(mixWhy) == mixWhy[1].Text .. ", " .. mixWhy[2].Text,
		"fort why: the reasons come best first and the line says the best two")
	local dug, dugWhy = w.Judge({ Base = 2, Dug = true })
	check(dug > plain and dugWhy[1].Key == "dug", "fort why: a dug position is kept over an equal fresh one")
	local capped = w.Judge({ Base = 1, Seen = 1000, Loss = 1000 })
	check(capped <= 1 + w.SEEN_MAX + w.LOSS_MAX + 1e-9, "fort why: sightings and losses are bounded")

	-- A neck: the passable cells round it fall in two arcs (a pass between cliffs); open ground or a map edge is one arc.
	local ring = function(s) local t = {} for k = 1, 8 do t[k] = s:sub(k, k) == "1" end return t end
	check(w.Neck(ring("10001000")), "fort why: a pass between two walls is a neck")
	check(not w.Neck(ring("11111111")) and not w.Neck(ring("11100000")) and not w.Neck(ring("00000000")), "fort why: open ground, a map edge or nothing is no neck")
	check(not w.Neck(ring("11000001")), "fort why: one arc across the ring's start is still one arc")

	-- The enemy's way in: along the line between the HQs, not at either end, within the width.
	check(w.Along(500, 50, 0, 0, 1000, 0, 100) and not w.Along(500, 300, 0, 0, 1000, 0, 100), "fort why: on the line between the HQs, within its width")
	check(not w.Along(20, 0, 0, 0, 1000, 0, 100) and not w.Along(990, 0, 0, 0, 1000, 0, 100), "fort why: not at an HQ itself")

	-- Sightings fade with age; the wall turns toward them, never back into our own ground.
	local fresh = w.Sightings({ { Pos = { x = 100, y = 0 }, Age = 0 } }, 0, 0)
	local old = w.Sightings({ { Pos = { x = 100, y = 0 }, Age = w.SEEN_HALF } }, 0, 0)
	local far = w.Sightings({ { Pos = { x = w.SEEN_R * 2, y = 0 }, Age = 0 } }, 0, 0)
	check(fresh == 1 and math.abs(old - 0.5) < 1e-9 and far == 0, "fort why: a sighting halves with age and counts only near")
	check(math.abs(w.Facing(0, 0, 0, 100, 100) - 45) < 1e-6, "fort why: the wall turns toward where the enemy was seen")
	check(w.Facing(0, 0, 0, -100, 0) == 0, "fort why: a sighting behind the line does not turn the wall inward")
	check(w.Facing(30, 0, 0, nil, nil) == 30, "fort why: no sighting keeps the outward facing")

	-- Manning: a squad holds the nearest finished fort of its side, a hot one (the enemy seen, men lost) first, one
	-- squad a fort; an unfinished fort or another side's is nobody's post.
	check(w.PickHold, "fort why: the hold picker exists")
	if not w.PickHold then return end
	local a, b = {}, {}
	local near = { Owner = a, Pos = { x = 1000, y = 0 }, Done = true }
	local hot = { Owner = a, Pos = { x = 3000, y = 0 }, Done = true, Hot = true }
	local raw = { Owner = a, Pos = { x = 100, y = 0 }, Done = false }
	local theirs = { Owner = b, Pos = { x = 50, y = 0 }, Done = true }
	local forts = { near, hot, raw, theirs }
	local from = { x = 0, y = 0 }
	check(w.PickHold(forts, a, from, {}) == hot, "fort why: a fort where the enemy comes is manned first")
	check(w.PickHold(forts, a, from, { [hot] = true }) == near, "fort why: a manned fort is left to its squad")
	check(w.PickHold(forts, a, from, { [hot] = true, [near] = true }) == nil, "fort why: an unfinished fort or the enemy's is no post")
end
