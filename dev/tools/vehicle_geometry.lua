-- Offline geometry gate over the concept generator (dev/docs/RELEASE_CHECKLIST.md, L1 and L3-L6): what an engineer would
-- reject on sight, measured on the generated shapes. Reads only; nothing here runs in the game.
--   luajit dev/tools/vehicle_geometry.lua [seeds=1-6] [missions=all|a,b] [show]
-- Exits 1 when any check fails. The limits are judgement calls from real vehicles, stated beside each check.
if not bit then bit = require("bit") end
TW = {}
-- the file list dev/tools/concept.lua loads, so a new generator file is picked up from one place
local source = assert(io.open("dev/tools/concept.lua")):read("*a")
for name in assert(source:match("in ipairs%((%b{})%)"), "no file list in concept.lua"):gmatch('"([%w_]+)"') do
	dofile("lua/tw/" .. name .. ".lua")
end
local first, last, wanted, show = 1, 6, TW.Mission.ORDER, false
for _, value in ipairs(arg) do
	local key, rest = value:match("^(%w+)=(.*)$")
	if key == "seeds" then local a, b = rest:match("^(%d+)-(%d+)$") first, last = tonumber(a or rest), tonumber(b or rest)
	elseif key == "missions" and rest ~= "all" then wanted = {} for n in rest:gmatch("[%w_]+") do wanted[#wanted + 1] = n end
	elseif value == "show" then show = true end
end

local function Bounds(body)
	local lo, hi = { x = math.huge, y = math.huge, z = math.huge }, { x = -math.huge, y = -math.huge, z = -math.huge }
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do
			for _, k in ipairs({ "x", "y", "z" }) do lo[k], hi[k] = math.min(lo[k], p[k]), math.max(hi[k], p[k]) end
		end
	end
	return lo, hi
end

-- Each check returns true (passes), false and a note, or nil when it does not apply.
local CHECKS = {
	{ "L4 turret sits on the hull", function(c, hull, turret)
		if not turret or (c.mission.mount ~= "turret" and c.mission.mount ~= "unmanned") then return nil end
		local lo, hi = Bounds(turret)
		local hlo, hhi = Bounds(hull)
		local air, n, worst = 0, 0, 0
		for i = 1, 9 do
			local z = lo.z + (hi.z - lo.z) * i / 10
			if z > hlo.z and z < hhi.z then
				local top = TW.Views.At(hull, z)
				local _, bottom = TW.Views.At(turret, z)
				n, worst = n + 1, math.max(worst, bottom - top)
				if bottom - top > 4 then air = air + 1 end -- 10 cm of daylight under the turret
			end
		end
		return n == 0 or air * 2 <= n, string.format("daylight under %d of %d stations, up to %.0f in", air, n, worst)
	end },
	{ "L5 turret wide enough for its hull", function(c, hull, turret)
		if not turret or c.mission.mount ~= "turret" then return nil end
		local lo, hi = Bounds(turret)
		local hlo, hhi = Bounds(hull)
		local share = (hi.x - lo.x) / (hhi.x - hlo.x)
		return share >= 0.5, string.format("%.0f%% of hull width, 50%% wanted", share * 100) -- crewed turrets: about 60% and up
	end },
	{ "L3 hull stays over the running gear", function(c, hull)
		local s = c.support
		if s.kind ~= "tracks" and s.kind ~= "wheels" then return nil end
		local lo, hi = Bounds(hull)
		local glo, ghi = math.huge, -math.huge
		for _, body in ipairs(s.bodies) do
			local a, b = Bounds(body)
			glo, ghi = math.min(glo, a.z), math.max(ghi, b.z)
		end
		local over = math.max(glo - lo.z, hi.z - ghi, 0) / (hi.z - lo.z)
		local most = s.kind == "tracks" and 0.10 or 0.22
		return over <= most, string.format("%.0f%% of the length past the %s", over * 100, s.kind)
	end },
	{ "L1 antennae at the rear", function(c, hull, turret)
		local lo, hi = Bounds(hull)
		local forward, rods = 0, 0
		for _, body in ipairs(c.bodies) do
			local a, b = Bounds(body)
			if b.x - a.x < 1.5 and b.z - a.z < 1.5 and b.y - a.y > 25 then
				rods = rods + 1
				local z, limit = (a.z + b.z) / 2, (lo.z + hi.z) / 2 + (hi.z - lo.z) * 0.1
				if turret then
					local tlo, thi = Bounds(turret)
					if z >= tlo.z and z <= thi.z then limit = (tlo.z + thi.z) / 2 end
				end
				if z > limit then forward = forward + 1 end
			end
		end
		if rods == 0 then return nil end
		return forward == 0, forward .. " of " .. rods .. " in the front half"
	end },
	{ "L6 level gun misses the hull", function(c, hull, turret)
		if not turret or c.mission.mount == "casemate" or c.mission.mount == "chin" then return nil end
		local _, thi = Bounds(turret)
		local hlo, hhi = Bounds(hull)
		for _, body in ipairs(c.bodies) do
			if body.paint == "gun" then
				local a, b = Bounds(body)
				local x, y = (a.x + b.x) / 2, (a.y + b.y) / 2
				for z = math.max(a.z, thi.z, hlo.z), math.min(b.z, hhi.z), 4 do
					local top, bottom, half = TW.Views.At(hull, z)
					if y > bottom and y < top and math.abs(x) < half then return false, string.format("barrel inside the hull at z %.0f", z) end
				end
			end
		end
		return true
	end },
	{ "L6 no two internal parts overlap", function(c)
		local worst, pair = 0, nil
		for i = 1, #c.placed do
			for j = i + 1, #c.placed do
				local a, b, depth = c.placed[i].box, c.placed[j].box, math.huge
				for _, k in ipairs({ "x", "y", "z" }) do depth = math.min(depth, math.min(a.max[k], b.max[k]) - math.max(a.min[k], b.min[k])) end
				if depth > worst then
					worst, pair = depth, (c.placed[i].item.role or c.placed[i].item.name) .. " and " .. (c.placed[j].item.role or c.placed[j].item.name)
				end
			end
		end
		return worst <= 2, pair and string.format("%s by %.0f in", pair, worst) or nil
	end },
}

local tally, built = {}, 0
for _, name in ipairs(wanted) do
	for seed = first, last do
		local c = TW.Concept.Design(name, seed)
		if c and c.mission.medium == "land" and name ~= "truck" and c.shells[1].outer.stations then
			built = built + 1
			local hull, turret = c.shells[1].outer, nil
			for _, shell in ipairs(c.shells) do
				if shell.name == "turret" then turret = shell.outer end
			end
			for _, check in ipairs(CHECKS) do
				local ok, note = check[2](c, hull, turret)
				if ok ~= nil then
					local t = tally[check[1]] or { 0, 0, kinds = {} }
					tally[check[1]] = t
					t[2] = t[2] + 1
					if not ok then
						t[1] = t[1] + 1
						t.kinds[name] = (t.kinds[name] or 0) + 1
						t.example = t.example or string.format("%s seed %d: %s", name, seed, note or "")
						if show then print(string.format("  %s | %s seed %d | %s", check[1], name, seed, note or "")) end
					end
				end
			end
		end
	end
end

local failed = 0
print(built .. " land vehicles, seeds " .. first .. "-" .. last)
for _, check in ipairs(CHECKS) do
	local t = tally[check[1]]
	if t then
		local kinds = {}
		for kind, n in pairs(t.kinds) do kinds[#kinds + 1] = kind .. " " .. n end
		table.sort(kinds)
		failed = failed + (t[1] > 0 and 1 or 0)
		print(string.format("%s  %-36s %3d of %3d fail  %s", t[1] > 0 and "FAIL" or "pass", check[1], t[1], t[2], table.concat(kinds, ", ")))
		if t.example then print("        e.g. " .. t.example) end
	end
end
os.exit(failed > 0 and 1 or 0)
