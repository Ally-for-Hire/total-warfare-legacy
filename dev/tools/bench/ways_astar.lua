-- Offline A* bench over a cached Ways graph (data/tw_bases/ways/<map>.txt): random floor pairs searched at each
-- heuristic weight given, with routes found, time per search and route length against the plain (weight 1) search.
--
-- Usage (from the addon root):
--   luajit dev/tools/bench/ways_astar.lua <graph.txt> [pairs=400] [seed=1] [weights=1,1.25]
-- A route that hits W.EXPAND_MAX counts as not found, as it does live (NoPath).

local root = "./"
local file, pairs_n, seed, weights = arg[1], tonumber(arg[2] or 400), tonumber(arg[3] or 1), arg[4] or "1,1.25"
if not file then print("usage: luajit dev/tools/bench/ways_astar.lua <graph.txt> [pairs] [seed] [weights]") os.exit(1) end

Vector = Vector or function(x, y, z) return { x = x, y = y, z = z } end
include = include or function(p) dofile(root .. "lua/" .. p) end
Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
local noop = function() end
hook = hook or { Add = noop, Remove = noop, Run = noop }
timer = timer or { Simple = noop, Create = noop, Remove = noop }
concommand = concommand or { Add = noop }
TW = TW or {}
dofile(root .. "lua/tw/sv_ways.lua")
dofile(root .. "lua/tw/sv_ways_block.lua")
dofile(root .. "lua/tw/sv_ways_far.lua")
dofile(root .. "lua/tw/sv_ways_path.lua")
local W = TW.Ways

local fh = assert(io.open(file, "rb"))
local text = fh:read("*a")
fh:close()
local stamp = string.match(text, "^TWWAYS %d+ (%d+)")
W.NODES_MAX = math.max(W.NODES_MAX, tonumber(string.match(text, "^TWWAYS %d+ %d+ %d+ (%d+)")) or 0)
local g, why = W.Decode(text, stamp)
if not g then print("decode failed: " .. tostring(why)) os.exit(1) end
W.Adopt(g, "bench")
print(string.format("%s: %d floors at %d u, expand cap %d", file, g.Count, g.Spacing, W.EXPAND_MAX))

math.randomseed(seed)
local pairs_list = {}
for i = 1, pairs_n do pairs_list[i] = { math.random(g.Count), math.random(g.Count) } end

local function Length(steps)
	local d = 0
	for i = 2, #steps do
		local a, b = steps[i - 1], steps[i]
		d = d + math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2 + (b.z - a.z) ^ 2)
	end
	return d
end

local base = {}
for w in string.gmatch(weights, "[^,]+") do
	W.HEURISTIC_W = tonumber(w)
	local found, longer, worst, t0 = 0, 0, 1, os.clock()
	for i, p in ipairs(pairs_list) do
		local steps = W.Find(p[1], p[2])
		if steps then
			found = found + 1
			local len = Length(steps)
			if base[i] == nil and W.HEURISTIC_W == 1 then base[i] = len end
			if base[i] and base[i] > 0 then
				local r = len / base[i]
				longer, worst = longer + r, math.max(worst, r)
			end
		end
	end
	local ms = (os.clock() - t0) * 1000 / #pairs_list
	local compared = 0
	for i in ipairs(pairs_list) do if base[i] then compared = compared + 1 end end
	print(string.format("weight %.2f: found %d of %d, %.1f ms a search, length vs weight 1: mean x%.3f worst x%.3f",
		W.HEURISTIC_W, found, #pairs_list, ms, compared > 0 and longer / math.max(1, found) or 1, worst))
end
