-- Builds a map's Ways graph with no game: the mod's own flood (lua/tw/sv_ways.lua) over the map's real geometry (solid.lua).
--   python dev/tools/bench/solid.py <map.bsp> <map.solid>
--   luajit dev/tools/bench/ways_build.lua <map.solid> <out.txt | -> [saved graph] [cap]
-- The saved graph (data/tw_bases/ways/<map>.txt) gives the spread of seeds the squads' nav gives in game, and is compared
-- with the new one: how many of its floors the new graph also holds. Static props are missing here, so a few floors differ.
local solidPath, outPath, savedPath, cap = arg[1], arg[2], arg[3], tonumber(arg[4])
local here = arg[0]:gsub("\\", "/"):gsub("ways_build%.lua$", "")
local root = here:gsub("dev/tools/bench/$", "")
if root == "" then root = "./" end
assert(solidPath and outPath, "usage: ways_build.lua <map.solid> <out.txt | -> [saved graph] [cap]")
assert(loadfile(here .. "mock.lua"))()
local function Say(text) io.write(text, "\n") end -- mock.lua silences print
local solid = assert(loadfile(here .. "solid.lua"))().Load(solidPath)
solid.Install(util) -- before the files below: they keep the trace functions they find
TW = TW or {}
for _, f in ipairs({ "sv_graph", "sv_nav", "sv_ways", "sv_ways_block", "sv_ways_far", "sv_ways_path" }) do dofile(root .. "lua/tw/" .. f .. ".lua") end
local W, Nav = TW.Ways, TW.Nav
Nav.InSkyRoom = function() return false end

local saved, stamp
if savedPath then
	local fh = assert(io.open(savedPath, "rb"))
	local text = fh:read("*a")
	fh:close()
	stamp = text:match("^TWWAYS %d+ (%d+)")
	local was = W.NODES_MAX
	W.NODES_MAX = 1e6
	saved = assert(W.Decode(text, stamp))
	W.NODES_MAX = was
end
if cap then W.NODES_MAX = cap end
local seeds = {}
for _, p in ipairs(solid.Spawns) do seeds[#seeds + 1] = Vector(p[1], p[2], p[3]) end
if saved then -- a spread of its floors, and one of each of its pieces (a base on a ledge of its own)
	local piece, met = W.Pieces(saved.Count, saved.Adj), {}
	for n = 1, saved.Count do
		if not met[piece[n]] or n % math.max(1, math.floor(saved.Count / 96)) == 0 then met[piece[n]], seeds[#seeds + 1] = true, saved.Pos[n] + Vector(0, 0, 8) end
	end
end
local spacing = saved and saved.Spacing or 112
W.Spacing = spacing
collectgarbage()
local mem, t0 = collectgarbage("count"), os.clock()
local g = W.Flood(W.EngineWorld(), seeds, spacing, function() end)
local took = os.clock() - t0
collectgarbage() collectgarbage()
local piece, sizes = W.Pieces(g.Count, g.Adj), {}
for n = 1, g.Count do sizes[piece[n]] = (sizes[piece[n]] or 0) + 1 end
local n, big, same = 0, 0, 0
for _, k in pairs(sizes) do n, big, same = n + 1, math.max(big, k), same + (k / g.Count) ^ 2 end
Say(string.format("%s: %d floors at %d u in %.1f s, %.0f MB; %d pieces, largest %.1f%%, two floors on one piece %.1f%%; walk %d drop %d mantle %d gap %d ladder %d",
	solidPath:match("([^/\\]+)%.%w+$"), g.Count, spacing, took, (collectgarbage("count") - mem) / 1024, n, 100 * big / g.Count, 100 * same, unpack(g.Kinds)))
if saved then
	local both, links, kept = 0, 0, 0
	local at = {}
	for i = 1, saved.Count do
		local p = saved.Pos[i]
		at[i] = W.NodeAt(g, math.floor(p.x / spacing + 0.5), math.floor(p.y / spacing + 0.5), p.z)
		if at[i] then both = both + 1 end
	end
	for i = 1, saved.Count do
		for k = 1, #saved.Adj[i], 2 do
			local a, b = at[i], at[saved.Adj[i][k]]
			if a and b then links = links + 1 if W.Linked(g, a, b) then kept = kept + 1 end end
		end
	end
	Say(string.format("  the saved graph has %d floors: %.1f%% are here too, with %.1f%% of the links between them", saved.Count, 100 * both / saved.Count, 100 * kept / math.max(1, links)))
end
if outPath ~= "-" then
	local fh = assert(io.open(outPath, "wb"))
	fh:write(W.Encode(g, stamp or "0"))
	fh:close()
end
