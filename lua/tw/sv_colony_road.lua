-- The seed colony's roads (dev/docs/COLONY.md section 4), part of the ledger in sv_colony.lua: a road runs from a point
-- just outside a building's door to the nearest road point; the first building is the root. Requests carry a deadline
-- and a token, so a lost or late answer never leaves a building falsely connected. Pure Lua: Ways answers come in.
TW = TW or {}
local C = TW.Colony or {}
TW.Colony = C

C.SPACING, C.MAX_ROADS = 64, 512 -- default floor spacing, road points in all
C.ROAD_TOL, C.ROAD_STEPS = 16, 1024 -- how far a thinned road may stray from its route, route steps read
C.ROAD_WAIT, C.ROAD_TRIES = 30, 3 -- seconds a road request may take, requests before a building counts unconnected

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

--- The point a road starts from: St's door pushed out along its facing by ROUTE_MARGIN + Spacing (one floor spacing),
--- outside the building's own block. Returns x, y, z.
function C.DoorFront(st, spacing)
	local x, y, z = TW.Kits.Door(st)
	local reach, a = TW.Structure.ROUTE_MARGIN + (Finite(spacing) and spacing or C.SPACING), math.rad(st.Yaw)
	return x + reach * math.cos(a), y + reach * math.sin(a), z
end

-- Distance from P to the segment A-B on the ground plane.
local function Off(p, a, b)
	local dx, dy = b.x - a.x, b.y - a.y
	local len = dx * dx + dy * dy
	local t = len > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len)) or 0
	return math.sqrt((a.x + t * dx - p.x) ^ 2 + (a.y + t * dy - p.y) ^ 2)
end

--- Appends one road (Steps: points with x, y, z; at most ROAD_STEPS read) to S.Roads, thinned: a step is dropped only
--- while the shortened road stays within ROAD_TOL of every step it skips, so a chord never cuts a building that the
--- route went round. Its first point carries Break (a new road). At most MAX_ROADS points in all. Returns how many
--- points were stored.
function C.AddRoad(s, steps)
	local pts = {}
	for i = 1, math.min(#steps, C.ROAD_STEPS) do
		local p = steps[i]
		if type(p) == "table" and Finite(p.x) and Finite(p.y) and Finite(p.z) then pts[#pts + 1] = p end
	end
	local keep, anchor = { pts[1] }, 1
	for k = 3, #pts do
		for j = anchor + 1, k - 1 do
			if Off(pts[j], pts[anchor], pts[k]) > C.ROAD_TOL then keep[#keep + 1], anchor = pts[k - 1], k - 1 break end
		end
	end
	if #pts > 1 then keep[#keep + 1] = pts[#pts] end
	local added = 0
	for i, p in ipairs(keep) do
		if #s.Roads >= C.MAX_ROADS then break end
		s.Roads[#s.Roads + 1] = { x = p.x, y = p.y, z = p.z, Break = i == 1 or nil }
		added = added + 1
	end
	return added
end

--- Where a road from (X, Y) should end: the nearest road point, or the first building's door front. Returns x, y, z.
function C.RoadGoal(s, x, y, spacing)
	local best, bestD
	for _, r in ipairs(s.Roads) do
		local d = (r.x - x) ^ 2 + (r.y - y) ^ 2
		if not bestD or d < bestD then best, bestD = r, d end
	end
	if best then return best.x, best.y, best.z end
	local root = s.Works[1] or s.Build
	if root then return C.DoorFront(root, spacing) end
	return s.X, s.Y, s.Z
end

-- Stores a road for a link: done when a point was stored; else (all MAX_ROADS used, or no usable step: the same graph
-- answers the same) unconnected until a new graph.
local function Store(s, link, steps)
	if C.AddRoad(s, steps) > 0 then link.Done, link.Unconnected = true, nil return end
	link.Unconnected, link.Tries = true, C.ROAD_TRIES
	link.Why = #s.Roads >= C.MAX_ROADS and "roads full" or "no road points"
end

--- The road requests due at time Now: one per building whose foundation stands and that has no road yet, each
--- { St, Token, From, Goal } (points as { x, y, z }). The first building (no road yet) is the root: it connects at once.
--- A request has a deadline (ROAD_WAIT); past it the building counts unconnected and is asked again, ROAD_TRIES times.
function C.RoadAsks(s, now, spacing)
	local out, list = {}, {}
	for _, st in ipairs(s.Works) do list[#list + 1] = st end
	if s.Build and s.Build.Stage >= 2 then list[#list + 1] = s.Build end
	for _, st in ipairs(list) do
		local link = s.Links[st] or { Tries = 0 }
		s.Links[st] = link
		if not link.Done and (not link.Due or now >= link.Due) then
			if link.Due then link.Unconnected = true end
			if link.Tries < C.ROAD_TRIES then
				local fx, fy, fz = C.DoorFront(st, spacing)
				local gx, gy, gz = C.RoadGoal(s, fx, fy, spacing)
				if #s.Roads == 0 then
					Store(s, link, { { x = fx, y = fy, z = fz } })
				else
					C.NextId = C.NextId + 1
					link.Tries, link.Due, link.Token = link.Tries + 1, now + C.ROAD_WAIT, C.NextId
					out[#out + 1] = { St = st, Token = link.Token, From = { x = fx, y = fy, z = fz }, Goal = { x = gx, y = gy, z = gz } }
				end
			end
		end
	end
	return out
end

--- The answer to request Token for St: Steps becomes a road; nil (no route, or Ways busy) asks again after ROAD_WAIT.
--- An answer to an older request is ignored.
function C.RoadAnswer(s, st, token, steps, now)
	local link = s.Links[st]
	if not link or link.Done or link.Token ~= token then return end
	if type(steps) ~= "table" or #steps == 0 then link.Due, link.Unconnected = now + C.ROAD_WAIT, true return end
	Store(s, link, steps)
end

--- A new Ways graph: every building still waiting for a road gets its tries back (old requests are dropped by Ways).
function C.RoadReset(s)
	for _, link in pairs(s.Links) do if not link.Done then link.Tries, link.Due = 0, nil end end
end

--- How many of S's buildings have no road after their deadline.
function C.Unconnected(s)
	local n = 0
	for _, link in pairs(s.Links) do if link.Unconnected then n = n + 1 end end
	return n
end
