-- Offline: designs the requirement sets below and writes them for dev/tools/drawing.py, printing the engineering report.
--   luajit dev/tools/vehgen/veh.lua <out.json> [grid] [names=a,b]
-- "grid" designs every maker with every job (grid.lua) in place of the hand-written briefs (briefs.lua).
if not bit then bit = require("bit") end
TW = {}
for _, name in ipairs({ "sv_veh_need", "sv_veh_side", "sv_veh_draw", "sv_veh_fit", "sv_veh_solid", "sv_veh_armour", "sv_veh_form", "sv_veh_skin", "sv_veh_test", "sv_veh_maker" }) do dofile("dev/tools/vehgen/" .. name .. ".lua") end

local REQS, ORDER = dofile("dev/tools/vehgen/" .. (arg[2] == "grid" and "grid.lua" or "briefs.lua"))
local PAINT = { paint = "104,110,82", turret = "112,118,88", rubber = "38,38,36", wheel = "90,96,72", metal = "56,58,54",
	dark = "30,30,28", hatch = "92,98,72", glass = "70,104,124" }

local out, names = arg[1], ORDER
for i = 2, #arg do
	local rest = arg[i]:match("^names=(.*)$")
	if rest then names = {} for n in rest:gmatch("[%w_]+") do names[#names + 1] = n end end
end
local list = {}
for _, name in ipairs(names) do
	local req = assert(REQS[name], name)
	local d, g, faults, trades = TW.VehTest.Converge(req)
	local roof = g.turret.roof
	print(string.format("%s: %.1f t, hull %.2f x %.2f m, roof %.2f m, muzzle %.2f m, %s%s, %d parts", name, g.mass, g.length,
		g.width, roof, g.muzzle, g.tracked and ("tracks " .. g.wheels .. " wheels a side") or (g.axles .. " axles"),
		g.tracked and string.format(", %.0f kPa", g.pressure) or "", #g.parts))
	for _, line in ipairs(req.why or {}) do print("   " .. line) end
	for _, line in ipairs(d.why) do print("   " .. line) end
	if arg.parts or os.getenv("PARTS") then for _, part in ipairs(g.parts) do print("     " .. part.name .. ": " .. part.job) end end
	print("   " .. g.gearWhy)
	for _, line in ipairs(trades) do print("   traded: " .. line) end
	for _, line in ipairs(faults) do print("   FAIL " .. line) end
	local faces = {}
	local ids, n = {}, 0
	for _, body in ipairs(TW.VehForm.Bodies(g)) do
		if not ids[body.part] then n = n + 1 ids[body.part] = n end
		for _, face in ipairs(body.faces) do
			local corners = {}
			for _, p in ipairs(face.corners) do corners[#corners + 1] = string.format("[%.2f,%.2f,%.2f]", p.x, p.y, p.z) end
			faces[#faces + 1] = '{"c":[' .. table.concat(corners, ",") .. '],"p":[' .. PAINT[body.paint] .. '],"q":' .. ids[body.part] .. "}"
		end
	end
	list[#list + 1] = string.format('{"name":"%s","label":"%s","note":"%.0f t. %s","ground":0,"hull":%.3f,"roof":%.3f,"faces":[%s]}',
		name, name, g.mass, req.goal:gsub("'", ""), g.length, roof, table.concat(faces, ","))
end
local file = assert(io.open(out, "w"))
file:write("[" .. table.concat(list, ",\n") .. "]")
file:close()
