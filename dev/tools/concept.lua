-- Offline: solve missions and report them, optionally writing a JSON the renderer draws (dev/tools/concept.py).
--   luajit dev/tools/concept.lua [json=<out>] [missions=all|a,b] [seeds=1-1] [quiet] [audit]
-- audit: how many of the seeds fall outside the real size ranges (dev/tools/realism/concept_bands.lua).
package.path = "./?.lua;" .. package.path
if not bit then bit = require("bit") end
TW = {}
for _, name in ipairs({ "sv_style", "sv_plates", "sv_slabs", "sv_form", "sv_toolkit", "sv_designer", "sv_pack", "sv_loft", "sv_views", "sv_arrange", "sv_rounds_table", "sv_rounds", "sv_mission", "sv_support", "sv_support_air", "sv_concept_parts", "sv_concept_form", "sv_concept", "sv_detail", "sv_detail_kinds", "sv_detail_air" }) do
	dofile("lua/tw/" .. name .. ".lua")
end
local json, wanted, first, last, quiet = nil, TW.Mission.ORDER, 1, 1, false
local audit, sizes, planes = false, {}, false
for _, value in ipairs(arg) do
	local key, rest = value:match("^(%w+)=(.*)$")
	if key == "json" then json = rest
	elseif key == "missions" and rest ~= "all" then wanted = {} for n in rest:gmatch("[%w_]+") do wanted[#wanted + 1] = n end
	elseif key == "seeds" then local a, b = rest:match("^(%d+)-(%d+)$") first, last = tonumber(a or rest), tonumber(b or rest)
	elseif value == "quiet" then quiet = true
	elseif value == "planes" then planes = true
	elseif value == "audit" then audit, quiet = true, true end
end
local PAINT = { paint = "96,104,72", turret = "106,114,80", gun = "50,52,50", rubber = "40,40,38", wheel = "82,86,66", blade = "60,62,60", canvas = "128,116,84",
	hatch = "84,92,62", metal = "52,54,50", glass = "70,104,124", light = "214,204,150", red = "140,50,40", wood = "128,96,58", dark = "26,26,24" }
local out, built, refused, failed, worst = {}, 0, 0, {}, 0
for _, name in ipairs(wanted) do
	for seed = first, last do
		local began = os.clock()
		local c, why = TW.Concept.Design(name, seed, nil, { planes = planes })
		local ms = (os.clock() - began) * 1000
		worst = math.max(worst, ms)
		if not c then
			refused = refused + 1
			print(string.format("%-22s seed %-4d REFUSED %s", name, seed, tostring(why)))
		else
			built = built + 1
			local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
			for _, body in ipairs(c.bodies) do
				-- barrels, rotor discs and wheels are not the body; wings are what a plane's width is
				if body.paint ~= "gun" and body.paint ~= "blade" and not body.detail then
					for _, face in ipairs(body.faces) do
						for _, p in ipairs(face.corners) do
							for i, v in ipairs({ p.x, p.y, p.z }) do lo[i], hi[i] = math.min(lo[i], v), math.max(hi[i], v) end
						end
					end
				end
			end
			sizes[name] = sizes[name] or {}
			table.insert(sizes[name], { t = c.mass / 1000, L = (hi[3] - lo[3]) * 0.0254, W = (hi[1] - lo[1]) * 0.0254,
				H = (hi[2] - math.min(lo[2], c.support.ground)) * 0.0254 })
			local bad = {}
			for _, check in ipairs(c.checks) do
				if not check.ok then
					bad[#bad + 1] = string.format("%s=%.2f", check.check, check.value)
					failed[check.check] = (failed[check.check] or 0) + 1
				end
			end
			if not quiet then
				print(string.format("%-22s seed %-4d %5.1f t  L %.1f W %.1f H %.1f m  %-6s %3.0f hp/t %4.0f ms %s", name, seed, c.mass / 1000,
					c.measure.length * 0.0254, c.measure.width * 0.0254, c.measure.height * 0.0254, c.support.kind, c.hpPerTonne, ms, table.concat(bad, "; ")))
			end
			if json then
				local faces = {}
				for _, body in ipairs(c.bodies) do
					for _, face in ipairs(body.faces) do
						local corners = {}
						for _, p in ipairs(face.corners) do corners[#corners + 1] = string.format("[%.2f,%.2f,%.2f]", p.x, p.y, p.z) end
						faces[#faces + 1] = '{"c":[' .. table.concat(corners, ",") .. '],"p":[' .. (PAINT[body.paint or "paint"] or PAINT.paint) .. "]}"
					end
				end
				out[#out + 1] = string.format('{"name":"%s","seed":%d,"label":"%s #%d  %.1f t  %.1f m","ground":%.2f,"faces":[%s]}',
					name, seed, (name:gsub("_", " ")), seed, c.mass / 1000, c.measure.length * 0.0254, c.support.ground, table.concat(faces, ","))
			end
		end
	end
end
if audit then
	local bands = dofile("dev/tools/realism/concept_bands.lua")
	print(string.format("%-22s %-26s %-26s %-26s %-26s", "mission", "tonnes", "length m", "width m", "height m"))
	for _, name in ipairs(wanted) do
		local band, row = bands[name], { string.format("%-22s", name) }
		for _, key in ipairs({ "t", "L", "W", "H" }) do
			local low, high, out_ = math.huge, -math.huge, 0
			for _, size in ipairs(sizes[name] or {}) do
				low, high = math.min(low, size[key]), math.max(high, size[key])
				if size[key] < band[key][1] or size[key] > band[key][2] then out_ = out_ + 1 end
			end
			row[#row + 1] = string.format("%-26s", string.format("%.1f-%.1f (%d%% out)", low, high, math.floor(100 * out_ / math.max(1, #(sizes[name] or {})) + 0.5)))
		end
		print(table.concat(row, " "))
	end
end
local list = {}
for check, count in pairs(failed) do list[#list + 1] = check .. " x" .. count end
print(string.format("%d built, %d refused, slowest %.0f ms. Physics failures: %s", built, refused, worst, #list > 0 and table.concat(list, "; ") or "none"))
if json then
	local file = assert(io.open(json, "w"))
	file:write("[" .. table.concat(out, ",\n") .. "]")
	file:close()
end
