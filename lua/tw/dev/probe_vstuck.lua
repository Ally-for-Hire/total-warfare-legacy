-- `tw_live_report vstuck`: every TW vehicle with an order, read only: where it is, its water level, its route (kind,
-- why, next waypoints and their heights), the lattice floors of its column and the next waypoint's, a deck overhead
-- (a world trace up), and whether it made headway in 6 s. -> data/tw_live/vstuck.json
local VN = TW.VNav
local function Floors(pos)
	if not (VN and VN.Ready and VN.NodeAt and pos) then return "none" end
	local node = VN.NodeAt(pos.x, pos.y, pos.z)
	if not node then return "off" end
	return { Z = math.floor(VN.Z[node]), Class = string.byte(VN.Cl, node) }
end
local function Overhead(pos)
	local tr = util.TraceLine({ start = pos + Vector(0, 0, 40), endpos = pos + Vector(0, 0, 1200), mask = MASK_SOLID_BRUSHONLY })
	return tr.Hit and math.floor(tr.HitPos.z - pos.z) or nil
end
local first = {}
for _, unit in ipairs(TW.Units.All()) do
	if IsValid(unit.Baseplate) and unit.Order and unit.Order.Pos then first[unit] = unit.Baseplate:GetPos() end
end
timer.Simple(6, function()
	local out = {}
	for unit, was in pairs(first) do
		if IsValid(unit.Baseplate) and unit.Order and unit.Order.Pos then
			local pos = unit.Baseplate:GetPos()
			local path, ahead = unit.Path or {}, {}
			for i = unit.PathIdx or 1, math.min(#path, (unit.PathIdx or 1) + 3) do
				local p = path[i]
				ahead[#ahead + 1] = { X = math.floor(p.x), Y = math.floor(p.y), Z = math.floor(p.z), Floor = Floors(p), Over = Overhead(p) }
			end
			out[#out + 1] = { Id = unit.Id, Name = unit.Entry and unit.Entry.Name, Pos = { math.floor(pos.x), math.floor(pos.y), math.floor(pos.z) },
				Moved6s = math.floor(pos:Distance(was)), Water = unit.Baseplate:WaterLevel(), Why = unit.Why, PathWhy = unit.PathWhy,
				Fallback = unit.PathFallback, Route = unit.RouteKey, Idx = unit.PathIdx, Len = #path, Floor = Floors(pos), Over = Overhead(pos),
				Goal = { math.floor(unit.Order.Pos.x), math.floor(unit.Order.Pos.y), math.floor(unit.Order.Pos.z) },
				GoalDist = math.floor(pos:Distance(unit.Order.Pos)), Stuck = unit.StuckTotal, Ahead = ahead }
		end
	end
	file.Write("tw_live/vstuck.json", util.TableToJSON(out, true))
	MsgN("[TW-live] vstuck: " .. #out .. " vehicles with orders written")
end)
