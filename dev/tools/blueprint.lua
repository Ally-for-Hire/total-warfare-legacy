-- Offline: search for the best blueprint of one mission and write it for the drawing (dev/tools/blueprint.py).
--   luajit dev/tools/blueprint.lua <mission> <out.json> [seed=1] [tries=60]
if not bit then bit = require("bit") end
TW = {}
for _, name in ipairs({ "sv_style", "sv_plates", "sv_slabs", "sv_form", "sv_toolkit", "sv_designer", "sv_pack", "sv_loft", "sv_views", "sv_arrange",
	"sv_rounds_table", "sv_rounds", "sv_mission", "sv_support", "sv_support_air", "sv_concept_parts", "sv_concept_form", "sv_concept", "sv_score", "sv_detail", "sv_detail_kinds", "sv_detail_air" }) do
	dofile("lua/tw/" .. name .. ".lua")
end
local name, path = assert(arg[1], "mission"), assert(arg[2], "out.json")
local seed, tries, want = 1, 60, {}
for i = 3, #arg do
	local key, value = arg[i]:match("^(%w+)=([%d.]+)$")
	if key == "seed" then seed = tonumber(value) elseif key == "tries" then tries = tonumber(value) elseif key then want[key] = tonumber(value) end
end
local best, history, spec = TW.Concept.Optimise(name, seed, tries, nil, nil, want)
assert(best, "nothing could be built")

local function List(items, format)
	local out = {}
	for i, item in ipairs(items) do out[i] = format(item) end
	return "[" .. table.concat(out, ",") .. "]"
end
local function Point(p) return string.format("[%.2f,%.2f,%.2f]", p.x, p.y, p.z) end
local faces = {}
for _, body in ipairs(best.bodies) do
	for _, face in ipairs(body.faces) do faces[#faces + 1] = { face = face, detail = body.detail } end
end
local file = assert(io.open(path, "w"))
file:write(string.format('{"name":"%s","seed":%d,"tries":%d,"score":%.4f,"first":%.4f,"mass":%.2f,"ground":%.2f,', name, seed, #history, best.score,
	history[1], best.mass / 1000, best.support.ground))
file:write(string.format('"gear":"%s","engine":"%s","gun":"%s",', best.support.kind, best.pick.entry.id .. (best.pick.count > 1 and " x" .. best.pick.count or ""),
	spec.gun and (spec.gun.round and TW.Rounds.Line(spec.gun.caliber, spec.gun.round) .. string.format(" (%s, %d rounds)", spec.gun.id, spec.gun.rounds)
		or string.format("%.0f mm %s, %d rounds", spec.gun.caliber, spec.gun.id, spec.gun.rounds)) or "unarmed"))
file:write('"why":' .. List(TW.Concept.Why(best), function(v) return string.format("%q", v) end) .. ",")
file:write('"history":' .. List(history, function(v) return string.format("%.4f", v) end) .. ",")
file:write('"scores":' .. List(best.scorecard, function(r)
	return string.format('{"problem":"%s","asked":"%s","got":"%s","score":%.3f}', r.problem, r.asked, r.got, r.score)
end) .. ",")
file:write('"parts":' .. List(best.placed, function(r)
	return string.format('{"name":"%s","turret":%s,"min":%s,"max":%s}', (r.item.role or r.item.name):gsub("%d+$", ""), tostring(r.turret == true),
		Point(r.box.min), Point(r.box.max))
end) .. ",")
file:write('"faces":' .. List(faces, function(f)
	return string.format('{"c":%s,"d":%d}', List(f.face.corners, Point), f.detail and 1 or 0)
end) .. "}")
file:close()
print(string.format("%s: best of %d is %.0f%% (first try %.0f%%)", name, #history, best.score * 100, history[1] * 100))
for _, r in ipairs(best.scorecard) do print(string.format("  %3.0f%%  %-32s asked %-28s got %s", r.score * 100, r.problem, r.asked, r.got)) end
