-- Realism audit: a rare, deep pass that builds generated output the way the game does and judges it against real military
-- engineering (dev/tools/realism/bands.lua). It ranks the failures by how often and how badly they happen across seeds, so
-- fixes go to the most common real faults first. Offline and read-only: it changes no design and costs the game nothing.
-- Today it audits version 2 tanks (Foundry.Brief, Designer.Choose, Pack.Design: the path Foundry.DupeV2 takes).
-- Run from the addon root:
--   luajit dev/tools/realism_audit.lua [seeds=20] [from=<first seed, 1001>] [tiers=0,1,2,3] [json=<path>] [show=<seed>] [streets=<path>]
-- Prints a Markdown report; json= also writes every finding; show= prints one design's full findings; streets= adds the
-- map lens from a street probe (data/tw_live/streets.json, written in game by `tw_live_report streets`).

TW = {}
for _, name in ipairs({ "sv_style", "sv_layout", "sv_plates", "sv_slabs", "sv_kit", "sv_chassis",
	"sv_toolkit", "dev/sv_form", "dev/sv_designer", "dev/sv_pack", "sv_foundry", "dev/sv_foundry_v2" }) do
	dofile("lua/tw/" .. name .. ".lua")
end
local Bands = dofile("dev/tools/realism/bands.lua")
local Vehicle = dofile("dev/tools/realism/vehicle.lua")

local seedCount, firstSeed, tiers, jsonPath, showSeed, streetsPath = 20, 1001, { 0, 1, 2, 3 }, nil, nil, nil
for _, given in ipairs(arg) do
	local key, value = given:match("^(%w+)=(.*)$")
	if key == "from" then firstSeed = math.floor(assert(tonumber(value), "from= takes a number"))
	elseif key == "json" then jsonPath = value
	elseif key == "streets" then streetsPath = value
	elseif key == "show" then showSeed = math.floor(assert(tonumber(value), "show= takes a seed"))
	elseif key == "tiers" then
		tiers = {}
		for t in value:gmatch("%d+") do tiers[#tiers + 1] = tonumber(t) end
	elseif tonumber(given) then seedCount = math.floor(tonumber(given))
	else error("unknown argument " .. given) end
end
assert(seedCount >= 1 and seedCount <= 2000, "seeds must be 1-2000")

-- The street probe's file: two arrays of numbers and the map's name (util.TableToJSON output), read without a JSON library.
local streets
if streetsPath then
	local file = assert(io.open(streetsPath, "r"), "cannot read " .. streetsPath)
	local text = file:read("*a")
	file:close()
	local function Numbers(key)
		local list, body = {}, text:match('"' .. key .. '"%s*:%s*(%b[])')
		for value in (body or ""):gmatch("-?[%d%.]+") do list[#list + 1] = tonumber(value) end
		table.sort(list)
		return list
	end
	streets = { Map = text:match('"Map"%s*:%s*"([^"]*)"') or "?", Widths = Numbers("Widths"), Corners = Numbers("Corners") }
	assert(#streets.Widths > 0, streetsPath .. " holds no street widths")
end

local function Build(tier, seed)
	local choice, why = TW.Designer.Choose(TW.Foundry.Brief({ Class = "tank", Seed = seed, Tier = tier }))
	if not choice then return nil, "designer: " .. tostring(why) end
	local design, whyPack = TW.Pack.Design(choice, { seed = seed })
	if not design then return nil, "packer: " .. tostring(whyPack) end
	design.choice = design.choice or choice
	return design
end

local SEVERE, MAJOR = 0.5, 0.15
local function Grade(s) return s >= SEVERE and "critical" or s >= MAJOR and "major" or s > 0 and "minor" or "ok" end

local designs, refused, thrown, records = 0, {}, {}, {}
local byCheck, order = {}, {}
local began = os.clock()
for _, tier in ipairs(tiers) do
	for seed = firstSeed, firstSeed + seedCount - 1 do
		local ok, design, why = pcall(Build, tier, seed)
		if not ok then thrown[#thrown + 1] = string.format("tier %d seed %d: %s", tier, seed, tostring(design))
		elseif not design then refused[#refused + 1] = string.format("tier %d seed %d: %s", tier, seed, why)
		else
			designs = designs + 1
			local okAudit, findings = pcall(Vehicle.Audit, design, Bands)
			if not okAudit then thrown[#thrown + 1] = string.format("audit tier %d seed %d: %s", tier, seed, tostring(findings)) findings = {} end
			if streets then for _, f in ipairs(Vehicle.Streets(design, streets)) do findings[#findings + 1] = f end end
			for _, f in ipairs(findings) do
				local c = byCheck[f.id]
				if not c then
					c = { id = f.id, lens = f.lens, band = f.band, runs = 0, fails = 0, sum = 0, worst = 0, values = {}, sample = nil, school = {} }
					byCheck[f.id] = c
					order[#order + 1] = f.id
				end
				c.runs = c.runs + 1
				if type(f.value) == "number" then c.values[#c.values + 1] = f.value end
				if f.severity > 0 then
					c.fails, c.sum = c.fails + 1, c.sum + f.severity
					local school = design.choice.school or "?"
					c.school[school] = (c.school[school] or 0) + 1
					if f.severity > c.worst then c.worst, c.sample = f.severity, string.format("tier %d seed %d: %s", tier, seed, f.detail or "") end
				end
				records[#records + 1] = { tier = tier, seed = seed, school = design.choice.school, id = f.id, lens = f.lens, value = f.value, severity = f.severity, detail = f.detail }
			end
			if showSeed == seed then
				print(string.format("### tier %d seed %d (%s, %.1f t)", tier, seed, tostring(design.choice.school), design.mass.total / 1000))
				for _, f in ipairs(findings) do
					print(string.format("- [%s] %s/%s = %s %s %s", Grade(f.severity), f.lens, f.id, type(f.value) == "number" and string.format("%.2f", f.value) or tostring(f.value),
						f.band and string.format("(band %s..%s %s)", tostring(f.band.lo or ""), tostring(f.band.hi or ""), f.band.unit) or "", f.detail or ""))
				end
			end
		end
	end
end

-- Rank: how often (share of designs) times how bad (mean severity of the failures).
local ranked = {}
for _, id in ipairs(order) do
	local c = byCheck[id]
	c.share = c.runs > 0 and c.fails / c.runs or 0
	c.mean = c.fails > 0 and c.sum / c.fails or 0
	c.score = c.share * c.mean
	table.sort(c.values)
	ranked[#ranked + 1] = c
end
local function Breaks(c) return Bands.breaks[c.id] and 1 or 0 end
table.sort(ranked, function(a, b)
	if Breaks(a) ~= Breaks(b) then return Breaks(a) > Breaks(b) end
	if a.score ~= b.score then return a.score > b.score end
	return a.id < b.id
end)

local function Median(list) return #list > 0 and list[math.floor((#list + 1) / 2)] or nil end
local function Fmt(v) return v and (math.abs(v) >= 100 and string.format("%.0f", v) or string.format("%.2f", v)) or "-" end
print(string.format("# Realism audit: generated tanks\n\n%d designs (tiers %s, seeds %d-%d), %d refused, %d errors, %.1f s.\n",
	designs, table.concat(tiers, ","), firstSeed, firstSeed + seedCount - 1, #refused, #thrown, os.clock() - began))
print("| Rank | Check | Kind | Lens | Fails | Grade | Median (min-max) | Real band | Worst case | Lever |")
print("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
for i, c in ipairs(ranked) do
	local band = c.band and string.format("%s-%s %s", c.band.lo and Fmt(c.band.lo) or "", c.band.hi and Fmt(c.band.hi) or "", c.band.unit) or "threat"
	local spread = c.band and string.format("%s (%s-%s)", Fmt(Median(c.values)), Fmt(c.values[1]), Fmt(c.values[#c.values])) or "-"
	print(string.format("| %d | %s | %s | %s | %d/%d (%.0f%%) | %s | %s | %s | %s | %s |", i, c.id, Breaks(c) == 1 and "breaks" or "unusual", c.lens,
		c.fails, c.runs, c.share * 100, Breaks(c) == 1 and Grade(c.mean) or (c.fails > 0 and "guidance" or "ok"), spread, band, (c.sample or "-"):gsub("|", "/"), c.band and c.band.lever or Bands.levers[c.id] or "-"))
end
for _, line in ipairs(refused) do print("- refused " .. line) end
for _, line in ipairs(thrown) do print("- ERROR " .. line) end

if jsonPath then
	local function Encode(v)
		local t = type(v)
		if t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and "null" or string.format("%.6g", v) end
		if t == "string" then return '"' .. v:gsub('[%c"\\]', function(ch) return string.format("\\u%04x", ch:byte()) end) .. '"' end
		if t == "table" then
			local parts = {}
			if #v > 0 then for _, x in ipairs(v) do parts[#parts + 1] = Encode(x) end return "[" .. table.concat(parts, ",") .. "]" end
			for k, x in pairs(v) do parts[#parts + 1] = Encode(tostring(k)) .. ":" .. Encode(x) end
			return "{" .. table.concat(parts, ",") .. "}"
		end
		return t == "boolean" and tostring(v) or "null"
	end
	local file = assert(io.open(jsonPath, "w"))
	file:write(Encode({ designs = designs, refused = refused, errors = thrown, findings = records }))
	file:close()
end
