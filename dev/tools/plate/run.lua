-- Builds vehicles with dev/tools/plate/build.lua, checks that they are built and not mimicked, and writes the outside
-- and a cutaway for draw.py:
--   luajit dev/tools/plate/run.lua out.json     (from the repo root)
--   python dev/tools/vehsolve/draw.py out.json out.png board
-- Checks: every fitting names a content inside or an outside job; every content lies inside the steel; no two
-- contents overlap; every crew station has a way out above it or shares one.
local Build = dofile("dev/tools/plate/build.lua")
local Geom = dofile("dev/tools/tank/sv_vehgen_geom.lua")
local IN = 39.3701
local PAINT = { hull = "122,130,92", dark = "42,44,40", glass = "90,130,160", rubber = "34,34,32", crew = "214,170,130",
	ammo = "200,165,60", composite = "150,140,110", liner = "205,190,120", fuel = "170,70,55", engine = "95,95,105", cooling = "150,160,175", gun = "70,70,70" }
local Kit = dofile("dev/tools/plate/kit.lua")
local Armour = dofile("dev/tools/plate/armour.lua")
-- jobs a fitting may serve that are outside the vehicle
local OUTSIDE = { tracks = true, ["crew kit, no room inside"] = true, recovery = true, ["track repair"] = true, ["driving in convoy"] = true,
	["climbing aboard"] = true, ["being recognised by friends"] = true, ["side protection against rockets"] = true,
	["mounting a mine plough"] = true }
local SHARES = { gunner = "commander" } -- the gunner leaves by the commander's hatch, as in most turrets

local function In(planes, p) for _, q in ipairs(planes) do if q.n[1] * p[1] + q.n[2] * p[2] + q.n[3] * p[3] > q.h + 1e-3 then return false end end return true end

local function Check(v)
	local bad = {}
	for _, part in ipairs(v.parts) do
		if part.kind == "fitting" and not (OUTSIDE[part.why] or v.contents[part.why]) then bad[#bad + 1] = part.name .. " serves nothing inside (" .. tostring(part.why) .. ")" end
	end
	local ring = v.inside.ring
	for name, part in pairs(v.contents) do
		local b = part.box
		for _, x in ipairs({ b[1], b[2] }) do for _, y in ipairs({ b[3], b[4] }) do for _, z in ipairs({ b[5], b[6] }) do
			local p = { x, y, z }
			local basket = x * x + (z - ring[1]) ^ 2 <= ring[2] ^ 2 + 1e-3 and y >= ring[3] - 1e-3 and y <= ring[4] + 1e-3
			-- what turns with the turret is in the turret or the basket; what stays in the hull keeps out of the basket
			local ok = part.turns and (In(v.inside.turret, p) or basket) or not part.turns and (In(v.inside.tub, p) or In(v.inside.over, p))
			if part.turns == nil and name == "turret ring" then ok = true end
			if not part.turns and name ~= "turret ring" and x * x + (z - ring[1]) ^ 2 < ring[2] ^ 2 - 1e-3 and y > ring[3] + 1e-3 and y < ring[4] then ok = false end
			if not ok then bad[#bad + 1] = string.format("%s %s at (%.2f, %.2f, %.2f)", name, part.turns and "turns outside the turret and basket" or "is outside the hull or in the basket's sweep", x, y, z) end
		end end end
	end
	-- nothing wider than allowed; nothing ahead of the driver's periscopes rises into his sight of the ground 7 m ahead
	local F = v.frame
	for _, part in ipairs(v.parts) do
		for _, f in ipairs(part.body) do for _, p in ipairs(f.loop) do
			if math.abs(p[1]) > F.half + 1e-3 then bad[#bad + 1] = string.format("%s sticks out to %.2f m (half width %.2f)", part.name, math.abs(p[1]), F.half) break end
			if part.name ~= "barrel" and part.name ~= "fume extractor" and part.name ~= "muzzle reference sensor" and (part.kind == "fitting" or part.layer) and p[3] > F.zRF and p[2] > F.sightY - (F.sightY) * (p[3] - F.zRF) / (7 - F.zRF) + 1e-3 then
				bad[#bad + 1] = string.format("%s blocks the driver's view at z %.2f", part.name, p[3]) break
			end
		end end
	end
	local names = {}
	for name in pairs(v.contents) do if name ~= "turret ring" then names[#names + 1] = name end end
	table.sort(names)
	for i = 1, #names do for j = i + 1, #names do
		local a, b = v.contents[names[i]].box, v.contents[names[j]].box
		if a[1] < b[2] - 1e-3 and b[1] < a[2] - 1e-3 and a[3] < b[4] - 1e-3 and b[3] < a[4] - 1e-3 and a[5] < b[6] - 1e-3 and b[5] < a[6] - 1e-3 then
			bad[#bad + 1] = names[i] .. " and " .. names[j] .. " take the same space"
		end
	end end
	for name, part in pairs(v.contents) do
		if part.paint == "crew" and not name:find("legs") then
			local own = SHARES[name] or name
			local found = false
			for _, f in ipairs(v.parts) do if f.name == "hatch" and f.why == own then found = true end end
			if not found then bad[#bad + 1] = name .. " has no way out" end
		end
	end
	return bad
end

local REQS = {
	{ name = "Heavy tank, rich industry", fights = "tank armies in the open; 120 mm gun, composite front", gun = 0.12, front = 0.6, side = 0.08, top = 0.03,
		mine = 0.02, width = 3.7, power = 1100, fuel = 1200, depression = 9, crew = 4, money = 1, modern = true, skirt = 0.12, heat = 1.0, heatSide = 0.6, topAttack = 0.25 },
	{ name = "Medium tank, missile-heavy towns", fights = "infantry with missiles and rockets in towns; 105 mm gun", gun = 0.105, front = 0.4, side = 0.06,
		top = 0.025, mine = 0.02, width = 3.5, power = 900, fuel = 1000, depression = 10, crew = 4, money = 0.9, modern = true, skirt = 0.12,
		heat = 1.4, heatSide = 0.9, topAttack = 0.35 },
}

local RG = dofile("dev/tools/plate/sv_running_gear.lua")
-- what the hull's running gear carries, t: its road wheels' load (sv_running_gear.lua), both sides
local function Carries(v) return 2 * v.wheels * RG.WheelLoad(v.frame.d / 2, v.frame.trackW) / 9.81 end

local function Make(req)
	local v = Kit(Build.Tank(req), req)
	-- roof plates last, cut round everything the kit stood on the roof
	local F = v.frame
	v.armour.roof = Armour.Roof(v, { x0 = -F.tw - F.tTS, x1 = F.tw + F.tTS, z0 = F.zTB - F.tRear, z1 = F.zTFo, y = F.tTop,
		need = math.max(0, (req.topAttack or 0) - req.top), tonnePts = v.armour.tonnePts }, Build.Add, Build.Pieces)
	return v
end

-- run.lua out.json [seed] ladder: the heavy tank's hull under a rising threat, its add-ons growing until a face needs a
-- new hull
if arg[3] == "ladder" then
	local base = REQS[1]
	for step = 1, 10 do
		local k, req = step / 10, {}
		for key, value in pairs(base) do req[key] = value end
		for _, key in ipairs({ "front", "heat", "heatSide", "topAttack" }) do req[key] = base[key] * k end
		local v = Make(req)
		local tonnes, points, new = 0, 0, {}
		for _, face in ipairs({ "cheek", "side", "glacis", "roof" }) do
			local a = v.armour[face]
			tonnes, points = tonnes + (a.mass or 0), points + (a.points or 0)
			if a.missing then new[#new + 1] = face end
			if os.getenv("TW_LADDER_FACES") then print("    " .. face .. ": " .. a.name .. string.format(", %.1f t", a.mass or 0)) end
		end
		local steel, carries = v.mass.hull + v.mass.turret, Carries(v)
		if steel > carries then new[#new + 1] = string.format("weight (%.1f t of armour and hull, the running gear carries %.1f t)", steel, carries) end
		print(string.format("threat %3d%% (%.0f mm rods, %.0f mm shaped charges ahead): add-ons %.1f t, %.0f points, vehicle steel %.1f t%s", k * 100,
			req.front * 1000, req.heat * 1000, tonnes, points, steel, #new > 0 and "; NEW HULL NEEDED for " .. table.concat(new, ", ") or ""))
	end
	os.exit(0)
end

-- run.lua out.json [seed] [scale]: every threat scaled, to see a hull part way up the ladder
local scale = tonumber(arg[3])
if scale then for _, req in ipairs(REQS) do for _, key in ipairs({ "front", "heat", "heatSide", "topAttack" }) do req[key] = req[key] * scale end end end

local json = {}
for _, req in ipairs(REQS) do
	req.seed = tonumber(arg[2]) or req.seed -- run.lua out.json [seed]: which of the near-best armour shapes
	local v = Make(req)
	local F = v.frame
	local bad = Check(v)
	local hull, turret = v.mass.hull or 0, v.mass.turret or 0
	local said = string.format("steel: hull %.1f t, turret %.1f t; %.1f m long, %.2f m tall; %d rounds racked, %.0f L fuel, %d road wheels a side",
		hull, turret, v.long, v.height, v.rounds, v.litres, v.wheels)
	print(req.name .. ": " .. said)
	for _, b in ipairs(bad) do print("  FAIL " .. b) end
	for _, face in ipairs({ "cheek", "side", "glacis", "roof" }) do
		local a = v.armour[face]
		print(string.format("  %s armour: %s, %.1f t, %.0f points%s", face, a.name, a.mass or 0, a.points or 0, a.options and string.format(", out %.2f m (one of %d near-best)", a.reach, a.options) or ""))
	end
	for _, w in ipairs(v.armour.weak) do print("  weak spot: " .. w) end
	print(string.format("  armour and hull %.1f t; the running gear carries %.1f t (contents not counted yet)", v.mass.hull + v.mass.turret, Carries(v)))
	-- ACF cost in points: steel mass at RHA's points per tonne, the add-ons' own points on top (their steel share removed),
	-- and the engine at ACF's 25.5 kW a point plus 5 (sv_toolkit.lua); guns, ammunition and electronics not counted yet
	local rha = TW.AcfDriver.Armor("RHA")
	local addTonnes, addPoints = 0, 0
	for _, face in ipairs({ "cheek", "side", "glacis", "roof" }) do addTonnes, addPoints = addTonnes + (v.armour[face].mass or 0), addPoints + (v.armour[face].points or 0) end
	local steelPts = (v.mass.hull + v.mass.turret - addTonnes) * rha.cost / rha.rho
	local enginePts = 5 + req.power / 25.5
	print(string.format("  cost so far about %.0f points: shell steel %.0f, add-on armour %.0f, engine %.0f (a bank of 500 buys %.1f of these)",
		steelPts + addPoints + enginePts, steelPts, addPoints, enginePts, 500 / (steelPts + addPoints + enginePts)))
	local counts, kinds = {}, {}
	for _, part in ipairs(v.parts) do counts[part.kind] = (counts[part.kind] or 0) + 1 if part.kind == "fitting" then kinds[part.name] = true end end
	local nk = 0 for _ in pairs(kinds) do nk = nk + 1 end
	print(string.format("  %d contents inside, %d fittings outside of %d kinds", counts.content or 0, counts.fitting or 0, nk))
	if #v.missing > 0 then print("  no room for: " .. table.concat(v.missing, ", ")) end
	if #bad == 0 then print("  every fitting serves something inside; every content fits; every crew station has a way out") end
	for cut = 0, 1 do
		local faces = {}
		for q, part in ipairs(v.parts) do
			local body = part.body
			if cut == 1 and part.kind ~= "content" then
				local planes = {}
				for _, f in ipairs(body) do planes[#planes + 1] = { n = f.n, h = f.h } end
				planes[#planes + 1] = { n = { -1, 0, 0 }, h = 0 }
				body = Geom.Body(planes)
			end
			for _, f in ipairs(body or {}) do
				local pts = {}
				for i, p in ipairs(f.loop) do pts[i] = string.format("[%.2f,%.2f,%.2f]", p[1] * IN, p[2] * IN, p[3] * IN) end
				faces[#faces + 1] = '{"c":[' .. table.concat(pts, ",") .. '],"p":[' .. PAINT[part.paint or "hull"] .. '],"q":' .. q .. "}"
			end
		end
		json[#json + 1] = string.format('{"name":"%s","fights":"%s","means":"%s","pack":"","faces":[%s]}', req.name .. (cut == 1 and ", cut open" or ""), req.fights, said, table.concat(faces, ","))
	end
end
local f = assert(io.open(arg[1], "w"))
f:write("[" .. table.concat(json, ",\n") .. "]")
f:close()
