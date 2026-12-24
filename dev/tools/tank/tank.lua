-- The offline runner for dev/tools/tank/sv_vehgen.lua (the one generator): briefs or situations in, JSON for draw.py out.
--   luajit dev/tools/tank/tank.lua out.json [briefs]   (run from the repo root)
--   python dev/tools/vehsolve/draw.py out.json out.png board
local Core = dofile("dev/tools/tank/sv_vehgen.lua")
local Design, Needs, Body, Area, TopOf, Dot = Core.Design, Core.Needs, Core.Body, Core.Area, Core.TopOf, Core.Dot
local max, min = math.max, math.min

-- the briefs: requirements only. front/side/top: metres of steel-equivalent to stop; arc: degrees the gun must
-- cover; soil: kPa the ground carries; plate: what one more facet costs to make (tonnes); worth: what the buyer pays for
local BRIEFS = dofile(arg[2] or "dev/tools/tank/briefs.lua")
local PAINT = { hull = "122,130,92", dark = "42,44,40", glass = "90,130,160", rubber = "34,34,32" }
local IN = 39.3701
local json = {}
for _, req in ipairs(BRIEFS) do
	if req.enemy then req = Needs(req) end
	local t0 = os.clock()
	math.randomseed(req.seed or os.time())
	local o, why = Design(req, math.random)
	if not o then
		local list = {}
		for k, v in pairs(why) do list[#list + 1] = v .. " " .. k end
		print(req.name .. ": no sound design (" .. table.concat(list, "; ") .. ")")
		goto next
	end
	do
	local faces = {}
	for q, part in ipairs(o.parts) do
		for _, f in ipairs(part.body) do
			local pts = {}
			for i, p in ipairs(f.loop) do pts[i] = string.format("[%.2f,%.2f,%.2f]", p[1] * IN, p[2] * IN, p[3] * IN) end
			faces[#faces + 1] = '{"c":[' .. table.concat(pts, ",") .. '],"p":[' .. PAINT[part.paint] .. '],"q":' .. q .. "}"
		end
	end
	local c = o.ch
	local said = string.format("%.1f t, %.0f kW %s, %s, %s, ammunition %s, driver %s, %.1f m long, %.2f m tall", o.mass, o.power, c.motor,
		c.engine == "rear" and "engine at the back" or c.engine == "front" and "engine ahead of the crew" or c.engine == "under" and "engine under the crew" or "engine beside the driver",
		o.tracks and "tracks" or (o.run.axles .. " axles"), c.ammo, c.lie > 0 and "lying back" or "sitting up", o.long, o.height)
	local sp, zs = {}, {}
	for _, k in ipairs({ "hull", "turret", "gun", "engine", "fuel", "running", "systems" }) do sp[#sp + 1] = string.format("%s %.1f", k, o.split[k]) end
	for _, z in ipairs(o.zones) do zs[#zs + 1] = string.format("%s %.2f", z.name, z.len) end
	if o.req.traded then said = said .. string.format(", traded down %d rounds", o.req.traded) end
	print(req.name .. ": " .. said .. string.format(" (%.2f s)", os.clock() - t0) .. "\n  tonnes: " .. table.concat(sp, ", ") .. "\n  metres: " .. table.concat(zs, ", "))
	json[#json + 1] = string.format('{"name":"%s","fights":"%s","means":"%s","pack":"","faces":[%s]}', req.name, req.fights, said, table.concat(faces, ","))
	end
	::next::
end
local f = assert(io.open(arg[1], "w"))
f:write("[" .. table.concat(json, ",\n") .. "]")
f:close()
