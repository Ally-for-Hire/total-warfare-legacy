-- A navmesh cut into pieces (gm_marsh: over 200) is not a map cut into islands: on foot a short, level gap with nothing
-- solid across it is walked over. Pieces joined that way count as one for soldiers; vehicles keep to nav.Comp.
local math, util, Vector = math, util, Vector
TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry

Inf.BRIDGE, Inf.BRIDGE_Z = 350, 64 -- u across and u of height a man crosses between two pieces
local CHEST, TRIES = Vector(0, 0, 48), 12 -- TRIES: blocked lines between two pieces before they are left apart
local Tr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local Joined = setmetatable({}, { __mode = "k" }) -- nav.Comp -> piece -> the piece it joins (a new graph, a new table)

local function Find(into, piece)
	while into[piece] do piece = into[piece] end
	return piece
end

local function Join(nav)
	local into, blocked, cells, cell = {}, {}, {}, Inf.BRIDGE
	local comp, at = nav.Comp, nav.Pos
	for i = 1, nav.Count do
		local p = at[i]
		if p then
			local cx, cy = math.floor(p.x / cell), math.floor(p.y / cell)
			for x = cx - 1, cx + 1 do -- the nodes already filed: each pair is met once
				for y = cy - 1, cy + 1 do
					for _, j in ipairs(cells[x * 65536 + y] or {}) do
						local q = at[j]
						if comp[i] ~= comp[j] and math.abs(p.z - q.z) <= Inf.BRIDGE_Z and (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 <= cell * cell then
							local a, b = Find(into, comp[i]), Find(into, comp[j])
							local pair = math.min(a, b) * 100000 + math.max(a, b)
							if a ~= b and (blocked[pair] or 0) < TRIES then
								Tr.start, Tr.endpos = p + CHEST, q + CHEST
								util.TraceLine(Tr)
								if Tr.output.Hit then blocked[pair] = (blocked[pair] or 0) + 1 else into[a] = b end
							end
						end
					end
				end
			end
			local key = cx * 65536 + cy
			cells[key] = cells[key] or {}
			table.insert(cells[key], i)
		end
	end
	return into
end

--- Whether a man can get between nav nodes A and B although the graph has them in two pieces. Worked out once a graph.
function Inf.Bridged(nav, a, b)
	if not (nav.Count and nav.Pos and nav.Comp) then return false end
	local into = Joined[nav.Comp]
	if not into then
		into = Join(nav)
		Joined[nav.Comp] = into
	end
	return Find(into, nav.Comp[a]) == Find(into, nav.Comp[b])
end
