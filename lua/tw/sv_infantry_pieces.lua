-- The squads' nav graph can be cut into pieces a man walks between (Graph.Bridges, sv_graph.lua: the soldiers' own map,
-- sv_ways_path.lua, is joined by the same rule, so a place the planners call walkable has a way to it). Vehicles keep to
-- nav.Comp.
TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
if not TW.Graph then include("tw/sv_graph.lua") end
local Graph = TW.Graph
local Joined = setmetatable({}, { __mode = "k" }) -- nav.Comp -> piece -> the piece it joins (a new graph, a new table)

--- Whether a man can get between nav nodes A and B although the graph has them in two pieces. Worked out once a graph.
function Inf.Bridged(nav, a, b)
	if not (nav.Count and nav.Pos and nav.Comp) then return false end
	local into = Joined[nav.Comp]
	if not into then
		local _
		_, into = Graph.Bridges(nav.Count, nav.Pos, nav.Comp)
		Joined[nav.Comp] = into
	end
	return Graph.PieceOf(into, nav.Comp[a]) == Graph.PieceOf(into, nav.Comp[b])
end
