-- Grows every brief and writes it for drawing. Run from the repo root:
--   luajit dev/tools/vehgrow/run.lua <out.json>
--   python dev/tools/vehsolve/draw.py <out.json> <out.png> board
local Design = dofile("dev/tools/vehgrow/design.lua")
local Dress = dofile("dev/tools/vehgrow/dress.lua")
local Geom = dofile("dev/tools/vehsolve/geom.lua")
local Check = dofile("dev/tools/vehsolve/check.lua")
local BRIEFS = dofile("dev/tools/vehsolve/briefs.lua")
local PAINT = { hull = "122,130,92", add = "108,116,84", dark = "42,44,40", glass = "90,130,160", rubber = "34,34,32" }
local IN = 39.3701

local function List(t, f) local out = {} for i, v in ipairs(t) do out[i] = f(v) end return "[" .. table.concat(out, ",") .. "]" end
local function Point(p) return string.format("[%.3f,%.3f,%.3f]", p[1] * IN, p[2] * IN, p[3] * IN) end

local out = {}
for _, brief in ipairs(BRIEFS) do
	-- the truck is a frame with open bodies, not a closed shell: not covered here yet
	if brief.mount ~= "truck" then
		local started = os.clock()
		brief.range, brief.heat = brief.range or 450, brief.heat or 0
		local one = Design(brief)
		local parts, faces = {}, {}
		Dress(function(name, paint, planes)
			local body = Geom.Body(planes)
			if not body then return end
			parts[#parts + 1] = { name = name, body = body, planes = planes }
			for _, f in ipairs(body.faces) do
				faces[#faces + 1] = '{"c":' .. List(f.loop, Point) .. ',"p":[' .. PAINT[paint] .. '],"q":' .. (#parts + 1) .. "}"
			end
		end, brief, one)
		local d, loose = one.d, Check.Floating(parts)
		print(string.format("%s: %s, engine %s %s, crew up %d%s, driver recline %.1f, %.0f t, hull faces %d, turret faces %d, %.0f s", brief.name,
			brief.builds and brief.builds[1] or "plate", d.engine.id, d.front and "front" or "back", d.up, d.carousel and " carousel" or "",
			d.lie, one.weight, #one.hull, one.turret and #one.turret or 0, os.clock() - started))
		print("  floating: " .. (#loose == 0 and "none" or table.concat(loose, ", ")))
		out[#out + 1] = string.format('{"name":"%s","fights":"%s","means":"%s","pack":"%s","faces":[%s]}', brief.name, brief.fights,
			brief.builds and brief.builds[1] or "welded plate", d.engine.id .. (d.front and " in front" or " at the back"),
			table.concat(faces, ","))
	end
end
local file = assert(io.open(arg[1], "w"))
file:write("[" .. table.concat(out, ",\n") .. "]")
file:close()
