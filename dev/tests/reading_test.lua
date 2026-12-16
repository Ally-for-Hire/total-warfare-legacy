-- Reading (lua/tw/sv_reading.lua): what a spot is good for, from its shape. Every case here is a made-up place: a
-- ground function (z, wet, wall), a line function (is something solid between two points) and a ceiling function.
return function(check, root)
	dofile(root .. "lua/tw/sv_reading.lua")
	local r = TW.Reading
	local calls = 0
	local function Place(ground, line, sky)
		return { Probe = function(x, y, z) calls = calls + 1 return ground(x, y, z) end, Line = line, Sky = sky }
	end
	local function Kind(ctx, x, y) return r.Spot(x or 0, y or 0, 0, ctx).Kind end
	local flat = function() return 0, false, false end

	check(Kind(Place(flat)) == "open", "reading: flat open ground under the sky is open")
	check(calls <= r.MAX_PROBES, "reading: one spot stays inside the probe bound (" .. calls .. ")")
	check(Kind(Place(function() return nil end)) == "void", "reading: no ground is void")
	check(Kind(Place(function() return 0, true end)) == "water", "reading: water underfoot is water")
	check(Kind({}) == "void" and Kind(nil) == "void", "reading: a missing probe reads void and does not throw")

	-- A room 400 across: walls stop every line that leaves it, the ceiling is 128 up.
	local function Leaves(half) return function(x, y, _, x2, y2) return math.abs(x2) > half or math.abs(y2) > half end end
	local room = Place(flat, Leaves(200), function() return 128 end)
	check(Kind(room) == "interior", "reading: a ceiling and walls all round is an interior")
	check(Kind(Place(flat, Leaves(200))) ~= "interior", "reading: the same walls with no ceiling are not an interior")

	-- An alley along x, 160 wide, open sky; a tunnel is the same with a ceiling.
	local alley = function(_, _, _, _, y2) return math.abs(y2) > 80 end
	check(Kind(Place(flat, alley)) == "choke", "reading: a narrow way between walls is a choke")
	check(Kind(Place(flat, alley, function() return 160 end)) == "choke", "reading: a tunnel is a choke, not a room")

	-- A street along x, 600 wide between buildings.
	local street = function(_, _, _, _, y2) return math.abs(y2) > 300 end
	check(Kind(Place(flat, street)) == "street", "reading: a wide way walled on both sides is a street")
	-- The same way under a ceiling is a hall, and a wide floor under a ceiling is a hangar: both are inside (live on
	-- rp_city17_build210: the station concourse, ceiling 400 u up, read "street").
	local ceiling = function() return 400 end
	check(Kind(Place(flat, street, ceiling)) == "interior", "reading: a wide way under a ceiling is a hall, not a street")
	check(Kind(Place(flat, nil, ceiling)) == "interior", "reading: open floor under a ceiling is inside, not open ground")

	-- A tower top 160 across, 600 above the ground around it.
	local tower = Place(function(x, y) if math.abs(x) <= 80 and math.abs(y) <= 80 then return 600 end return 0 end)
	local top = r.Spot(0, 0, 600, tower)
	check(top.Kind == "roof" and top.Z == 600 and top.Drops == r.DIRS, "reading: ground that falls away on every side is a roof")

	-- A shore: water east of x = 100. A ledge: a 300 drop north of y = 100.
	check(Kind(Place(function(x) return 0, x > 100 end)) == "edge", "reading: water on one side is an edge")
	check(Kind(Place(function(_, y) return y > 100 and -300 or 0 end)) == "edge", "reading: a drop on one side is an edge")
	-- A kerb or a gentle rise is neither a wall nor a drop.
	check(Kind(Place(function(x) return x > 100 and 40 or 0 end)) == "open", "reading: a step a man can take does not close a side")
	check(Kind(Place(function(x) return x > 80 and 200 or 0 end)) == "wall", "reading: a rise past the step limit on one side is a wall to lean on")
	check(Kind(Place(flat, function(_, _, _, x2) return x2 > 80 end)) == "wall", "reading: a building front on one side is a wall")
	-- A post or a tree trunk stops one direction only: that is not a wall.
	local post = r.Spot(0, 0, 0, Place(flat, function(_, _, _, x2, y2) return x2 > 100 and math.abs(y2) < 10, true end))
	check(post.Kind == "open" and post.Closed == 0 and post.Built == 0, "reading: a lone post is neither a wall nor something built to lean on")
	check(Kind(Place(flat, function(_, _, _, x2) return x2 > 300 end)) == "open", "reading: a wall farther than NEAR leaves the spot open")

	-- Built or grown: a hillside and a bunker wall both close a side; only the second is something people made.
	local hill = r.Spot(0, 0, 0, Place(function(x) return x > 80 and 200 or 0 end))
	local bunker = r.Spot(0, 0, 0, Place(function() return 0, false, false, true end, function(_, _, _, x2) return x2 > 80, true end))
	check(hill.Kind == "wall" and hill.Built == 0 and hill.Made == false, "reading: a hillside is a wall nobody built")
	check(bunker.Kind == "wall" and bunker.Built >= 1 and bunker.Made == true, "reading: a wall on a made floor is built (" .. bunker.Built .. ")")
	check(r.Spot(0, 0, 0, Place(flat, function(_, _, _, x2) return x2 > 80, "yes" end)).Built == 0, "reading: only a true answer counts as built")

	-- Probe answers are data from outside: junk reads as no ground.
	check(Kind(Place(function() return "up" end)) == "void", "reading: a ground that is not a number is void")
	check(r.Spot(0 / 0, 0, 0, Place(flat)).Kind == "void", "reading: a position that is not a number is void")

	-- A survey reads given points a few at a time, each call inside its query budget, and resumes where it stopped.
	local queries = 0
	local counting = { Probe = function() queries = queries + 1 return 0 end, Line = function() queries = queries + 1 return false end,
		Sky = function() queries = queries + 1 end }
	local pts = {}
	for i = 1, 10 do pts[i] = { i * 1000, 0, 0 } end
	pts[11], pts[12] = "junk", { 0 / 0, 1 }
	local survey = r.Survey(pts, counting)
	check(#survey.Points == 10, "reading: a survey keeps only points with finite coordinates")
	local calls, worst, done = 0, 0, false
	while not done and calls < 100 do
		local before = queries
		done = r.Step(survey, 2 * r.SPOT_COST)
		calls, worst = calls + 1, math.max(worst, queries - before)
	end
	check(done and calls == 5, "reading: ten spots at two per budget take five calls (" .. calls .. ")")
	check(worst <= 2 * r.SPOT_COST, "reading: no call goes past its query budget (" .. worst .. ")")
	check(worst == 2 * r.SPOT_COST, "reading: SPOT_COST is exact for open ground, the costliest spot (" .. worst .. ")")
	check(survey.Spots[10].Kind == "open" and survey.Spots[10].X == 10000, "reading: each surveyed spot is read and keeps its place")
	check(r.Step(r.Survey({ { 0, 0 } }, counting), 1) == true, "reading: a budget below one spot still reads one, so a survey always ends")
	-- A clock stops a call early: here every spot takes 3 ms, so a 5 ms call reads two spots, never more.
	local now = 0
	local slow = { Probe = function() return 0 end, Clock = function() return now end }
	local slowSurvey = r.Survey(pts, slow)
	local realProbe = slow.Probe
	slow.Probe = function(...) now = now + 0.003 / 17 return realProbe(...) end
	slowSurvey.Ctx = slow
	local before = slowSurvey.Next
	r.Step(slowSurvey, 100 * r.SPOT_COST, 5)
	check(slowSurvey.Next - before == 2, "reading: a time budget ends a call before the next spot (" .. (slowSurvey.Next - before) .. ")")
	check(r.Step(r.Survey({ { 0, 0 } }, slow), 100, 0) == true, "reading: a time budget of zero still reads one spot")
	check(r.Step(nil) == true and r.Step(r.Survey(nil, counting), 50) == true, "reading: no points is a finished survey")

	local counts, best = r.Tally({ { Kind = "open" }, { Kind = "interior" }, { Kind = "interior" }, { Kind = "water" }, { Kind = "nonsense" }, 7 })
	check(best == "interior" and counts.interior == 2 and counts.open == 1 and counts.water == 1 and counts.nonsense == nil, "reading: a tally counts known kinds and names the commonest")
	for kind in pairs(r.USES) do check(type(r.USES[kind]) == "table", "reading: kind " .. kind .. " lists its uses") end
end
