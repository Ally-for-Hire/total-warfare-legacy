-- Why a side fortifies a cell (Score mechanism over the Influence field and the general's intel). Sectors.FortCells
-- ranks a side's frontier cells by worth times exposure; this adds the reasons a real commander digs in for, each a
-- weight on that score and a short line the player reads (on the fort itself, cl_fort.lua, and in the side's voice):
--   seen      the enemy was seen near it lately (Intel threats within SEEN_R, each halved every SEEN_HALF s of age)
--   loss      our men died here (the side's loss channel of TW.Field)
--   narrow    a neck: the passable cells around it fall into two or more separate arcs (ground funnels through it)
--   approach  it lies on the line from our HQ to the nearest hostile HQ (the enemy's way in)
--   supply    one of our forward posts or caches stands near it
--   dug       cover already stands there (a commander keeps a position he has dug, not one a step ahead)
-- What the cell's worth already counts (an objective, buildings, a hill) is named but adds no weight a second time.
-- Pure: W.Judge and W.Neck take plain numbers (dev/tests/fort_why_test.lua); W.Facts reads the engine.

TW = TW or {}
TW.FortWhy = TW.FortWhy or {}
local W = TW.FortWhy

W.SEEN_R, W.SEEN_HALF, W.SEEN_K, W.SEEN_MAX = 1600, 120, 0.5, 1.5
W.LOSS_K, W.LOSS_MAX = 0.3, 1.5
W.NARROW_W, W.APPROACH_W, W.SUPPLY_W, W.DUG_W = 1.0, 0.8, 0.6, 0.5
W.APPROACH_T0, W.APPROACH_T1 = 0.1, 0.9 -- the part of the HQ-to-HQ line that counts (not the HQs themselves)
W.SUPPLY_R = 1.5 -- cell sizes
W.FACE_MAX = 100 -- degrees: the enemy's way in may turn a wall this far off "outward", never back into our ground

-- Each reason's words (TW.L literals, so l10n.py finds them).
local function Text(key)
	local l = TW.L or function(_, s) return s end
	if key == "seen" then return l("fort.why_seen", "the enemy comes this way") end
	if key == "loss" then return l("fort.why_loss", "we lost men here") end
	if key == "narrow" then return l("fort.why_narrow", "a narrow pass") end
	if key == "approach" then return l("fort.why_approach", "on the enemy's way to our HQ") end
	if key == "supply" then return l("fort.why_supply", "covers our forward post") end
	if key == "objective" then return l("fort.why_objective", "holds an objective") end
	if key == "hill" then return l("fort.why_hill", "holds the high ground") end
	if key == "building" then return l("fort.why_building", "covers the buildings") end
	if key == "dug" then return l("fort.why_dug", "already dug in") end
	if key == "hq" then return l("fort.why_hq", "guards our HQ") end
	if key == "post" then return l("fort.why_post", "guards our forward post") end
	return l("fort.why_frontier", "holds our frontier")
end
W.Text = Text

--- Whether the passable cells around a cell (Ring: 8 booleans in order round it) fall into two or more separate arcs.
function W.Neck(ring)
	local arcs, any = 0, false
	for k = 1, 8 do
		if ring[k] then any = true if not ring[(k - 2) % 8 + 1] then arcs = arcs + 1 end end
	end
	if any and arcs == 0 then arcs = 1 end -- all eight: one closed ring, open ground
	return arcs >= 2
end

--- A cell's fort score and its reasons, best first ({ Key, W, Text }). Facts: Base (worth times exposure, as FortCells),
--- Seen (summed fresh sightings), Loss (loss weight), Neck, Approach, Supply, Dug (booleans), Objective, Hill, Building.
function W.Judge(facts)
	local reasons, sum = {}, 0
	local function Add(key, weight, counted)
		if weight <= 0 then return end
		reasons[#reasons + 1] = { Key = key, W = weight, Text = Text(key) }
		if not counted then sum = sum + weight end
	end
	Add("seen", math.min(W.SEEN_MAX, (facts.Seen or 0) * W.SEEN_K))
	Add("loss", math.min(W.LOSS_MAX, (facts.Loss or 0) * W.LOSS_K))
	Add("narrow", facts.Neck and W.NARROW_W or 0)
	Add("approach", facts.Approach and W.APPROACH_W or 0)
	Add("supply", facts.Supply and W.SUPPLY_W or 0)
	Add("objective", (facts.Objective or 0) > 0 and 0.4 or 0, true)
	Add("hill", facts.Hill and 0.3 or 0, true)
	Add("building", facts.Building and 0.2 or 0, true)
	if facts.Dug then sum = sum + W.DUG_W end -- keeps a dug position; said only when nothing else is
	table.sort(reasons, function(a, b) if a.W ~= b.W then return a.W > b.W end return a.Key < b.Key end)
	if #reasons == 0 then reasons[1] = { Key = facts.Dug and "dug" or "frontier", W = 0, Text = Text(facts.Dug and "dug" or "frontier") } end
	return (facts.Base or 1) * (1 + sum), reasons
end

--- The reasons as one line: the best two.
function W.Line(reasons)
	local first, second = reasons[1], reasons[2]
	if not first then return Text("frontier") end
	return second and (first.Text .. ", " .. second.Text) or first.Text
end

--- Whether (X, Y) lies along the segment A-B, within Width of it and between APPROACH_T0 and _T1 of its length.
function W.Along(x, y, ax, ay, bx, by, width)
	local dx, dy = bx - ax, by - ay
	local len2 = dx * dx + dy * dy
	if len2 <= 0 then return false end
	local t = ((x - ax) * dx + (y - ay) * dy) / len2
	if t < W.APPROACH_T0 or t > W.APPROACH_T1 then return false end
	local px, py = ax + dx * t - x, ay + dy * t - y
	return px * px + py * py <= width * width
end

--- Summed freshness of the threats ({ Pos = {x, y}, Age }) within SEEN_R of (X, Y), and their weighted centre.
function W.Sightings(threats, x, y)
	local sum, cx, cy, r2 = 0, 0, 0, W.SEEN_R * W.SEEN_R
	for _, t in ipairs(threats) do
		local p = t.Pos
		local dx, dy = p.x - x, p.y - y
		if dx * dx + dy * dy <= r2 then
			local w = 0.5 ^ ((t.Age or 0) / W.SEEN_HALF)
			sum, cx, cy = sum + w, cx + p.x * w, cy + p.y * w
		end
	end
	if sum <= 0 then return 0 end
	return sum, cx / sum, cy / sum
end

--- The wall's facing: Outward (degrees), turned toward where the enemy was seen (Sx, Sy from X, Y) when that is
--- within FACE_MAX of it.
function W.Facing(outward, x, y, sx, sy)
	if not outward or not sx then return outward end
	local toward = math.deg(math.atan2(sy - y, sx - x))
	local off = (toward - outward + 180) % 360 - 180
	if math.abs(off) > W.FACE_MAX or (sx - x) ^ 2 + (sy - y) ^ 2 < 1 then return outward end
	return toward
end

W.HOLD_HOT, W.HOLD_REACH = 2, 6000 -- a hot fort counts as HOLD_HOT near ones; distance halves a fort every HOLD_REACH u

--- The fort Base's squad at From should hold: of Forts ({ Owner, Pos, Done, Hot }) its side's finished ones not in
--- Claimed, the hot first, then the nearest; nil when there is none.
function W.PickHold(forts, base, from, claimed)
	local best, bestScore
	for _, fort in ipairs(forts) do
		if fort.Owner == base and fort.Done and not claimed[fort] then
			local dist = math.sqrt((fort.Pos.x - from.x) ^ 2 + (fort.Pos.y - from.y) ^ 2)
			local score = (fort.Hot and W.HOLD_HOT or 1) / (1 + dist / W.HOLD_REACH)
			if not best or score > bestScore then best, bestScore = fort, score end
		end
	end
	return best
end

-- Engine side ------------------------------------------------------------------------------------------------------

--- The facts for Base's cell I (sectors S, its worth-times-exposure Score, Hostile neighbours) and the sighting centre.
--- Ctx (one per side per pass): Threats, LossCh, Now, Home and Enemy (HQ positions), Posts ({ Vector }), Dug (site test).
function W.Facts(sValue, i, score, ctx)
	local spot = sValue.Spot[i]
	local field = TW.Field
	local seen, sx, sy = W.Sightings(ctx.Threats, spot.x, spot.y)
	local supply = false
	local reach = sValue.Size * W.SUPPLY_R
	for _, p in ipairs(ctx.Posts) do if (p.x - spot.x) ^ 2 + (p.y - spot.y) ^ 2 <= reach * reach then supply = true break end end
	local parts = sValue.Parts and sValue.Parts[i] or {}
	return {
		Base = score, Seen = seen,
		Loss = ctx.LossCh and field and field.At(ctx.LossCh, spot.x, spot.y, ctx.Now) or 0,
		Neck = sValue.Ring and W.Neck(sValue.Ring(i)) or false,
		Approach = ctx.Home and ctx.Enemy and W.Along(spot.x, spot.y, ctx.Home.x, ctx.Home.y, ctx.Enemy.x, ctx.Enemy.y, sValue.Size) or false,
		Supply = supply, Dug = ctx.Dug and ctx.Dug(i) or false,
		Objective = parts.Objective, Hill = parts.Hill, Building = parts.Building,
	}, sx, sy
end

--- One side's context for a pass: its intel threats, loss channel, HQ and the nearest hostile HQ, its posts.
function W.Context(base, now, dug)
	local threats = {}
	if TW.Intel and TW.Intel.For then
		for _, t in ipairs(TW.Intel.For(base):Threats(now)) do if t.Pos and t.Pos.x then threats[#threats + 1] = t end end
	end
	local home, enemy, best = base:GetPos(), nil, math.huge
	for _, other in ipairs(TW.ActiveBases()) do
		if TW.BasesHostile(base, other) then
			local d = other:GetPos():DistToSqr(home)
			if d < best then enemy, best = other:GetPos(), d end
		end
	end
	local posts = {}
	for _, post in ipairs(TW.Expand and TW.Expand.Posts or {}) do if post.Owner == base and post.Pos then posts[#posts + 1] = post.Pos end end
	return { Threats = threats, LossCh = TW.Field and TW.Field.LossOf(base), Now = now, Home = home, Enemy = enemy, Posts = posts, Dug = dug }
end
