-- Builds every brief and writes it out for drawing.
--   luajit dev/tools/vehsolve/solve.lua <out.json>
local Build = dofile("dev/tools/vehsolve/build.lua")
--   a second argument names another file of briefs
local PROBLEMS = dofile(arg[2] or "dev/tools/vehsolve/briefs.lua")
local IN = 39.3701

local function List(t, f) local out = {} for i, v in ipairs(t) do out[i] = f(v) end return "[" .. table.concat(out, ",") .. "]" end
local function Nums(p) return List(p, function(v) return string.format("%.3f", v) end) end

local function Json(parts)
	local faces = {}
	for i, part in ipairs(parts) do
		for _, f in ipairs(part.body.faces) do
			if not f.plane.cut then faces[#faces + 1] = '{"c":' .. List(f.loop, function(p) return Nums({ p[1] * IN, p[2] * IN, p[3] * IN }) end) .. ',"p":[' .. part.paint .. '],"q":' .. (part.q or i + 1) .. "}" end
		end
	end
	return "[" .. table.concat(faces, ",") .. "]"
end

-- the gun-cut drawing's data, for the turrets-only sheet
local function Sheet(problem, built)
	local made, win = built.made, built.win
	if not made then return nil end
	local m = made.mantlet
	local cut = List(made.section, function(p)
		return '{"kind":"' .. p.kind .. '","pts":' .. List(p.pts, Nums) .. "}"
	end)
	local note = string.format("%s: opening %.2f m high for +%d/-%d deg, %.0f mm thick, %.1f t", m.id, m.high, 18, problem.depression,
		m.thick * 1000, m.mass)
	return string.format('"arc":%d,"choice":"%s","mass":%.1f,"fab":%.1f,"box":%.1f,"roof":%.2f,"mantlet":"%s","section":%s,"turret":%s',
		problem.arc, win.arr.id, made.skin.mass, made.skin.fab, made.skin.box or 0, made.roof, note, cut, Json(made.parts))
end

local out = {}
for _, problem in ipairs(PROBLEMS) do
	local built = Build(problem)
	local f, keys = built.facts, {}
	for key in pairs(f) do keys[#keys + 1] = key end
	table.sort(keys)
	local said = {}
	for _, key in ipairs(keys) do
		said[#said + 1] = key .. " " .. (type(f[key]) == "number" and string.format("%.2f", f[key]) or f[key])
	end
	print(problem.name .. ": " .. table.concat(said, "; "))
	print("  floating: " .. (#built.loose == 0 and "none" or table.concat(built.loose, ", ")))
	local sheet = Sheet(problem, built)
	out[#out + 1] = string.format('{"name":"%s","fights":"%s","means":"%s","pack":"%s","faces":%s%s}', problem.name, problem.fights, built.means,
		built.pack, Json(built.parts), sheet and "," .. sheet or "")
end
local file = assert(io.open(arg[1], "w"))
file:write("[" .. table.concat(out, ",\n") .. "]")
file:close()
