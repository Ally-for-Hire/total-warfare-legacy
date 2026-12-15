-- Street probe for the realism audit (dev/docs/REALISM.md): what the loaded map's streets really leave a vehicle.
-- Walks the vehicle nav graph (TW.Nav) and, at the middle of each sampled link, traces left and right across it at hull
-- and turret height: the clear width a vehicle crossing that link has. At nodes where the road turns it measures the same
-- clear width across each of the two legs and the angle between them: what a hull needs to get round that corner. Writes data/tw_live/streets.json; the audit
-- (dev/tools/realism_audit.lua streets=<file>) judges each generated design against it. Read-only; spread over ticks.
-- Everything solid counts (brushes, static props, props, forts) except people and vehicles passing through (parented props
-- and ACF entities), as sv_placer.lua P.EngineClear.

local Nav = TW.Nav
if not (Nav and Nav.Ready and Nav.Pos and Nav.Adj) then
	file.Write("tw_live/streets.json", util.TableToJSON({ Error = "nav not ready" }, true))
	return
end

local MAX_LINKS, MAX_CORNERS = 900, 300 -- samples: enough for a distribution, small enough for one probe run
local REACH = 1200 -- how far a trace looks either side (inches; 30 m)
local HEIGHTS = { 36, 84 } -- above the nav floor: hull sides and turret
local TURN_DEG = 35 -- a node whose links turn this much is a corner
local PER_TICK = 40 -- samples per server tick

local function Solid(ent)
	if ent:IsNPC() or ent:IsPlayer() or ent:IsNextBot() then return false end
	if IsValid(ent:GetParent()) then return false end
	return not string.StartsWith(ent:GetClass(), "acf_")
end
local Tr = { mask = MASK_SOLID, filter = Solid, output = {} }

-- Clear distance from a point along a horizontal direction, or nil when the point itself is inside something solid.
local function Reach(at, dir)
	Tr.start, Tr.endpos = at, at + dir * REACH
	util.TraceLine(Tr)
	if Tr.output.StartSolid then return nil end
	return Tr.output.Fraction * REACH
end

local function Flat(v) return Vector(v.x, v.y, 0):GetNormalized() end

-- Sample links and corners spread over the whole graph (a fixed stride, so a run is repeatable on the same nav).
local links, corners = {}, {}
local stride = math.max(1, math.floor(Nav.Count / MAX_LINKS))
for n = 1, Nav.Count, stride do
	local pos, adj = Nav.Pos[n], Nav.Adj[n]
	if pos and adj and #adj > 0 then
		local m = adj[(n % #adj) + 1]
		if Nav.Pos[m] then links[#links + 1] = { n, m } end
		if #corners < MAX_CORNERS and #adj >= 2 then
			local a, b = Flat(Nav.Pos[adj[1]] - pos), Flat(Nav.Pos[adj[2]] - pos)
			local turn = 180 - math.deg(math.acos(math.Clamp(a:Dot(b), -1, 1)))
			if turn >= TURN_DEG then corners[#corners + 1] = { n = n, a = adj[1], b = adj[2], turn = turn } end
		end
	end
end

local result = { Map = game.GetMap(), Source = tostring(Nav.Source), Nodes = Nav.Count, Reach = REACH, Heights = HEIGHTS, Widths = {}, Turns = {}, Solid = 0 }
local jobs = {}
for _, link in ipairs(links) do jobs[#jobs + 1] = { kind = "link", link = link } end
for _, c in ipairs(corners) do jobs[#jobs + 1] = { kind = "corner", corner = c } end

-- The clear width across the link from node n to node m at its middle (least over the trace heights), or nil when that
-- point is inside something solid.
local function Width(n, m)
	local a, b = Nav.Pos[n], Nav.Pos[m]
	local mid, along = (a + b) / 2, Flat(b - a)
	local across = Vector(-along.y, along.x, 0)
	local width
	for _, h in ipairs(HEIGHTS) do
		local at = mid + Vector(0, 0, h)
		local left, right = Reach(at, across), Reach(at, -across)
		if not (left and right) then return nil end
		width = math.min(width or math.huge, left + right)
	end
	return width
end

local function Run(job)
	if job.kind == "link" then
		local width = Width(job.link[1], job.link[2])
		if not width then result.Solid = result.Solid + 1 return end
		result.Widths[#result.Widths + 1] = math.Round(width)
	else
		local c = job.corner
		local a, b = Width(c.n, c.a), Width(c.n, c.b)
		if not (a and b) then result.Solid = result.Solid + 1 return end
		result.Turns[#result.Turns + 1] = { a = math.Round(a), b = math.Round(b), turn = math.Round(c.turn) }
	end
end

local index, began = 1, SysTime()
timer.Create("TW_ProbeStreets", 0, 0, function()
	for _ = 1, PER_TICK do
		local job = jobs[index]
		if not job then
			timer.Remove("TW_ProbeStreets")
			result.Seconds = math.Round(SysTime() - began, 2)
			table.sort(result.Widths)
			file.CreateDir("tw_live")
			file.Write("tw_live/streets.json", util.TableToJSON(result, true))
			print(string.format("[TW-live] streets: %d widths, %d corners, %d inside solid, %s", #result.Widths, #result.Turns, result.Solid, result.Map))
			return
		end
		Run(job)
		index = index + 1
	end
end)
