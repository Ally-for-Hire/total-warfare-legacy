-- Road ribbons (dev/docs/CLIENT.md section 1): a settlement's road points, as the server sends them, turned into flat
-- quads the client draws as one mesh. Pure Lua, no engine calls (the suite runs it headless). Every point is hostile:
-- one that is not a finite point inside the map is dropped and the road breaks there, so no quad bridges the gap.
TW = TW or {}
TW.Ribbon = TW.Ribbon or {}
local R = TW.Ribbon

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

local function Inside(p, mins, maxs)
	return p.x >= mins.x and p.x <= maxs.x and p.y >= mins.y and p.y <= maxs.y and p.z >= mins.z and p.z <= maxs.z
end

--- The usable points of List (at most Max read), each { x, y, z, Break }: Break on the first point of every road,
--- including the first kept after a dropped one. Mins and Maxs bound the map. Not a list gives none.
function R.Points(list, mins, maxs, max)
	local out = {}
	if type(list) ~= "table" then return out end
	local broken = true
	for i = 1, math.min(#list, max) do
		local p = list[i]
		if type(p) == "table" and Finite(p.x) and Finite(p.y) and Finite(p.z) and Inside(p, mins, maxs) then
			out[#out + 1] = { x = p.x, y = p.y, z = p.z, Break = (broken or p.Break == true) or nil }
			broken = false
		else
			broken = true
		end
	end
	return out
end

--- One quad per segment of Points (from R.Points), Width across and Lift above the points: each quad is four corners
--- { x, y, z }, counter-clockwise seen from above. No quad across a break; a zero-length segment gives none.
function R.Quads(points, width, lift)
	local quads, half = {}, width / 2
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		local dx, dy = b.x - a.x, b.y - a.y
		local len = math.sqrt(dx * dx + dy * dy)
		if not b.Break and len > 0 then
			local nx, ny = -dy / len * half, dx / len * half -- the left side, on the ground plane
			quads[#quads + 1] = {
				{ x = a.x - nx, y = a.y - ny, z = a.z + lift },
				{ x = b.x - nx, y = b.y - ny, z = b.z + lift },
				{ x = b.x + nx, y = b.y + ny, z = b.z + lift },
				{ x = a.x + nx, y = a.y + ny, z = a.z + lift },
			}
		end
	end
	return quads
end
