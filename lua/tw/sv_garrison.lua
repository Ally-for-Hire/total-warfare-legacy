-- Living in the map (after sv_infantry_posts.lua, sv_infantry_idle.lua and sv_ways_ladders.lua). The soldiers' floor
-- map (sv_ways.lua) is read once for the map's own places: raised floors a man has to climb to (a bunker's roof, a tower
-- deck, a balcony) and floors with something over them (a hall, a shed, a container). A squad that is holding ground
-- near one sends a few of its men up or in, each to watch outward from his own edge, and keeps them there while it holds.
-- A held building is a fort site too (sv_fort.lua): its builders raise a short wall toward the enemy.

TW = TW or {}
local G = TW.Garrison or {}
TW.Garrison = G
local IsValid, Vector, CurTime, math, ipairs, pairs = IsValid, Vector, CurTime, math, ipairs, pairs

G.HIGH = 96               -- a floor this far over the lowest ground round it is a raised place
G.ROUND = 4               -- columns looked round for that ground
G.WALLS = 4              -- of 8 compass points within 250 u that must be walled for a floor to be inside
G.CEIL = 220              -- something solid this close overhead makes a floor a sheltered one
G.REACH = 900             -- how far from its ground a holding squad sends men
G.MEN, G.APART, G.STAY = 4, 100, 120
G.FRESH = 3               -- s: how recent a hold must be for a squad to take a place
G.FORT_MIN, G.FORT_CAP, G.FORT_OUT = 6, 4, 220
G.PLACES_MAX = 64
local SIZE = { high = { 2, 200 }, inside = { 4, 120 } }

--- Walk-joined groups of the floors Mark names a kind for. Returns { { Kind, Nodes, Exits (walks out to other floors) } }.
function G.Cluster(pos, adj, count, mark, walk, yield)
	local seen, out = {}, {}
	for first = 1, count do
		local kind = mark[first]
		if kind and not seen[first] then
			seen[first] = true
			local nodes, exits, head = { first }, 0, 1
			while head <= #nodes do
				local n = nodes[head]
				local links = adj[n]
				for i = 1, #links, 2 do
					local m, how = links[i], links[i + 1]
					if how == walk then
						if mark[m] ~= kind or math.abs(pos[m].z - pos[n].z) >= 32 then exits = exits + 1
						elseif not seen[m] then seen[m] = true nodes[#nodes + 1] = m end
					end
				end
				head = head + 1
			end
			out[#out + 1] = { Kind = kind, Nodes = nodes, Exits = exits }
			if yield then yield() end
		end
	end
	return out
end

--- Whether a group is a place: of a fitting size, and a raised one is not just the side of a hill (few ways walk off it).
function G.IsPlace(group)
	local size, n = SIZE[group.Kind], #group.Nodes
	if (n < size[1] and not group.Ladder) or n > size[2] then return false end
	return group.Kind ~= "high" or group.Exits <= math.max(3, n * 0.2)
end

--- Up to Want floors of Points, the furthest from Center first, none within APART of another.
function G.Spots(points, center, want)
	local order = {}
	for i = 1, #points do order[i] = points[i] end
	table.sort(order, function(a, b)
		local da, db = (a.x - center.x) ^ 2 + (a.y - center.y) ^ 2, (b.x - center.x) ^ 2 + (b.y - center.y) ^ 2
		if da ~= db then return da > db end
		if a.x ~= b.x then return a.x < b.x end
		return a.y < b.y
	end)
	local out = {}
	for _, p in ipairs(order) do
		local clear = true
		for _, q in ipairs(out) do if (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 < G.APART * G.APART then clear = false break end end
		if clear then out[#out + 1] = p end
		if #out >= want then break end
	end
	return out
end

local See = { output = {} }
local function World(e) return false end
-- The way a man at P looks: out from the middle, or 45 degrees either side where that sees further.
local function LookOut(p, center)
	local out = math.atan2(p.y - center.y, p.x - center.x)
	local eye = p + Vector(0, 0, 64)
	local best, far = out, -1
	for _, turn in ipairs({ 0, 0.8, -0.8 }) do
		local a = out + turn
		See.start, See.endpos = eye, eye + Vector(math.cos(a) * 2000, math.sin(a) * 2000, 0)
		See.mask, See.filter = MASK_SOLID, World
		util.TraceLine(See)
		local d = See.output.Fraction * (turn == 0 and 1.2 or 1)
		if d > far then best, far = a, d end
	end
	return eye + Vector(math.cos(best) * 900, math.sin(best) * 900, -24)
end

local function Low(w, cache, gx, gy)
	local key = w.ColKey(gx, gy)
	local low = cache[key]
	if low then return low end
	low = math.huge
	for dx = -G.ROUND, G.ROUND do
		for dy = -G.ROUND, G.ROUND do
			local col = w.Cols[w.ColKey(gx + dx, gy + dy)]
			if col then
				for i = 1, #col do local z = w.Pos[col[i]].z if z < low then low = z end end
			end
		end
	end
	cache[key] = low
	return low
end

--- True when Hit(i) finds a wall in at least WALLS of the 8 compass points: a room has walls, the ground under a deck on stilts does not.
function G.Walled(hit)
	local n = 0
	for i = 1, 8 do if hit(i) then n = n + 1 end end
	return n >= G.WALLS
end

-- Reads the whole floor map once, in a job.
local function Find(w, gen)
	local size = {}
	for n = 1, w.Count do local p = w.Piece[n] size[p] = (size[p] or 0) + 1 end
	local main, most = nil, 0
	for p, n in pairs(size) do if n > most then main, most = p, n end end
	local mark, ground, lows = {}, {}, {}
	local up = { output = {}, mask = MASK_SOLID, filter = World }
	local s = w.Spacing
	for n = 1, w.Count do
		local p = w.Pos[n]
		if w.Piece[n] == main then
			local low = Low(w, lows, math.floor(p.x / s + 0.5), math.floor(p.y / s + 0.5))
			ground[n] = low
			if p.z - low >= G.HIGH then
				mark[n] = "high"
			else
				up.start, up.endpos = p + Vector(0, 0, 40), p + Vector(0, 0, G.CEIL)
				util.TraceLine(up)
				local t = up.output
				if t.Hit and not t.StartSolid and not t.HitSky and G.Walled(function(i)
					local a = i * math.pi / 4
					up.start = p + Vector(0, 0, 50)
					up.endpos = up.start + Vector(math.cos(a) * 250, math.sin(a) * 250, 0)
					util.TraceLine(up)
					return up.output.Hit
				end) then mark[n] = "inside" end
			end
		end
		if n % 16 == 0 and TW.Yield then TW.Yield() end
		if w.Gen ~= gen then return end
	end
	local groups = G.Cluster(w.Pos, w.Adj, w.Count, mark, w.WALK, TW.Yield)
	table.sort(groups, function(a, b) -- raised places first, then the roomiest
		if a.Kind ~= b.Kind then return a.Kind == "high" end
		return #a.Nodes > #b.Nodes
	end)
	local places = {}
	for _, group in ipairs(groups) do
		if #places >= G.PLACES_MAX then break end
		for _, n in ipairs(group.Kind == "high" and group.Nodes or {}) do -- a ladder landing here makes even one floor a post
			local links = w.Adj[n]
			for i = 1, #links, 2 do if links[i + 1] == w.LADDER and w.Pos[links[i]].z < w.Pos[n].z then group.Ladder = true end end
		end
		if G.IsPlace(group) then
			local points, sum, low = {}, Vector(), math.huge
			for i, n in ipairs(group.Nodes) do
				points[i] = w.Pos[n]
				sum:Add(w.Pos[n])
				low = math.min(low, ground[n])
			end
			local center = sum / #points
			local radius = 0
			for _, p in ipairs(points) do radius = math.max(radius, math.sqrt((p.x - center.x) ^ 2 + (p.y - center.y) ^ 2)) end
			local spots = {}
			for _, p in ipairs(G.Spots(points, center, G.MEN)) do if not (TW.Infantry and TW.Infantry.Wet and TW.Infantry.Wet(p)) then spots[#spots + 1] = { Pos = p, Look = LookOut(p, center) } end end
			if spots[1] then places[#places + 1] = { Kind = group.Kind, Pos = center, Ground = low, Radius = radius, Size = #points, Spots = spots } end
			if TW.Yield then TW.Yield() end
		end
	end
	if w.Gen == gen then G.Places, G.Gen = places, gen end
end

--- The order a squad is holding ground under now, or nil: Inf.HoldGround ran for it within FRESH s (a squad marching,
--- working or escorting does not run it).
function G.Holding(squad, now)
	if squad.Swarm or squad.Captive or squad.EscortPly or squad.Escort or not squad.Pos then return nil end
	local order = squad.TW_HoldOrder
	if squad.TW_HoldNow and now - squad.TW_HoldNow < G.FRESH and (order == squad.Order or order == squad.Standing) then return order end
end

--- Whether Squad still holds under Order: it is the order it has, or the one it stands on while it has none. A hold
--- is not refreshed while the squad is in contact (Inf.HoldGround is not run then), so how long ago it last ran says
--- nothing about whether the squad has left.
function G.Keeps(squad, order)
	local own = squad.Order
	return squad.TW_HoldOrder == order and (own == order or (own == nil and squad.Standing == order))
end

local RANK = { marksman = 3, gunner = 2, rifle = 1 }
--- The men of a squad who go up: the long guns first, never the close ones, at most half the squad.
function G.Pick(members, spots, roleOf, free)
	local able = {}
	for i, man in ipairs(members) do
		local rank = RANK[roleOf(man)]
		if rank and free(man) then able[#able + 1] = { man, rank * 100 - i } end
	end
	table.sort(able, function(a, b) return a[2] > b[2] end)
	local want = math.min(spots, G.MEN, math.max(1, math.floor(#members / 2)))
	local out = {}
	for i = 1, math.min(want, #able) do out[i] = able[i][1] end
	return out
end

local function Free(man)
	return IsValid(man) and man:Health() > 0 and not (man.Arch or man.TW_AT or man.TW_Ride or man.TW_Board or man.TW_Down
		or man.TW_Panic or man.TW_Manned or man.TW_Seat or man.TW_Scale) and man.WeaponClass ~= "tw_hmg"
end

local function Leave(place)
	local squad = place.By
	for _, man in ipairs(squad and squad.Members or {}) do
		if IsValid(man) and man.TW_Post and man.TW_Post.Perch == place then man.TW_Post = nil end
	end
	place.By, place.Order, place.Held = nil, nil, nil
end

local function Man(place, squad, order, now)
	local used, here = {}, 0
	for _, man in ipairs(squad.Members) do
		local post = IsValid(man) and man.TW_Post
		if post and post.Perch == place and post.Order == order then
			used[post.Spot] = true
			post.Until = now + G.STAY
			man.TW_ScootUntil = now + 5 -- a man in his window does not leave it to close in
			if man:GetPos():DistToSqr(post.Pos) < 100 * 100 then here = here + 1 end
		end
	end
	local have = 0
	for _ in pairs(used) do have = have + 1 end
	local men = G.Pick(squad.Members, #place.Spots, function(m) return TW.Infantry.PostRole(m.WeaponClass) end,
		function(m) return Free(m) and not (m.TW_Post and m.TW_Post.Perch) end)
	local want = math.min(#place.Spots, G.MEN, math.max(1, math.floor(#squad.Members / 2)))
	local nextMan = 1
	for i, spot in ipairs(place.Spots) do
		if have >= want or not men[nextMan] then break end
		if not used[i] then
			local man = men[nextMan]
			local look = spot.Look
			man.TW_Post = { Pos = spot.Pos, Order = order, Until = now + G.STAY, Perch = place, Spot = i, Covered = false, Look = look,
				Dir = TW.Infantry.Heading(look.x - spot.Pos.x, look.y - spot.Pos.y) }
			man.TW_ScootUntil = now + 5
			nextMan, have = nextMan + 1, have + 1
		end
	end
	place.Held = here > 0
end

--- One pass (every 2 s): places kept by squads still holding, free ones taken by the nearest holding squad.
function G.Think(now)
	local places, squads = G.Places, TW.Infantry and TW.Infantry.Squads
	if not (places and squads) then return end
	local live, busy = {}, {}
	for _, squad in ipairs(squads) do live[squad] = true end
	for _, place in ipairs(places) do
		local squad = place.By
		if squad then
			local order = live[squad] and place.Order
			local still = order and G.Keeps(squad, order)
			if still then busy[squad] = true Man(place, squad, order, now) else Leave(place) end
		end
	end
	for _, squad in ipairs(squads) do
		local order = not busy[squad] and G.Holding(squad, now)
		if order then
			local best, near
			for _, place in ipairs(places) do
				if not place.By then
					local d = squad.Pos:Distance(place.Pos) - place.Radius
					if d < G.REACH and (not near or d < near) then best, near = place, d end
				end
			end
			if best then
				best.By, best.Order = squad, order
				busy[squad] = true
				Man(best, squad, order, now)
			end
		end
	end
end

-- One fort site per place, kept by where it is so a new floor map does not orphan the wall already built there.
G.FortSites = G.FortSites or {}
--- The held buildings worth a wall, for sv_fort.lua: { Site, Owner, Pos (ground), Radius }.
function G.Sites()
	local out = {}
	for _, place in ipairs(G.Places or {}) do
		local squad = place.By
		if squad and place.Held and place.Size >= G.FORT_MIN and IsValid(squad.Base) then
			local key = math.floor(place.Pos.x / 256) .. ":" .. math.floor(place.Pos.y / 256)
			local site = G.FortSites[key]
			if not site then site = {} G.FortSites[key] = site end
			out[#out + 1] = { Site = site, Owner = squad.Base, Pos = Vector(place.Pos.x, place.Pos.y, place.Ground),
				Radius = math.Clamp(place.Radius + G.FORT_OUT, 300, 900) }
		end
	end
	return out
end

timer.Create("TW_Garrison", 2, 0, function()
	local w = TW.Ways
	if not (TW.CV and TW.CV.Enabled:GetBool() and w and w.Ready) then return end
	if w.Gen ~= G.Gen then
		if not TW.JobRunning("garrison_places") then
			local gen = w.Gen
			TW.Job("garrison_places", function() Find(w, gen) end)
		end
		return
	end
	G.Think(CurTime())
end)
