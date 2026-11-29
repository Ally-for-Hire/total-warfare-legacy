-- Offline look of generated vehicles (VEHICLE_GEN.md G8): each design built as the show probe builds it (fit, shape,
-- painted plates, kit) and written as JSON for dev/tools/render_tanks.py, which draws a contact sheet. No server.
-- Run from the addon root:  luajit dev/tools/render_tanks.lua <out.json> [class=tank] [tier=3] [seeds=1-12|4,21,60] [livery=woodland]
PB = PB or {}
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis" }) do
	dofile("lua/pb/dev/" .. name .. ".lua")
end
local Style, Layout, Plates, Look, Kit, Chassis = PB.Style, PB.Layout, PB.Plates, PB.Look, PB.Kit, PB.Chassis

local outPath, class = arg[1] or "tanks.json", arg[2] or "tank"
local tier, livery = tonumber(arg[3]) or 3, arg[5] or "woodland"
-- seeds: a range "1-12" or a list "4,21,60"
local seeds = {}
for item in (arg[4] or "1-12"):gmatch("[^,]+") do
	local first, last = item:match("^(%d+)-(%d+)$")
	for seed = tonumber(first or item), tonumber(last or item) do seeds[#seeds + 1] = seed end
end

local function Number(v) return string.format("%.2f", v) end
local function Point(p) return "[" .. Number(p.x) .. "," .. Number(p.y) .. "," .. Number(p.z) .. "]" end
local function Colour(c) return "[" .. c.r .. "," .. c.g .. "," .. c.b .. "]" end

local paints = Look.Paints(livery, tier)
local function PaintColour(name) return Colour((paints[name] or paints.paint).colour) end

local vehicles = {}
for _, seed in ipairs(seeds) do
	local design = Layout.Fit(Style.Vehicle(seed, { class = class }), 2)
	local shape = Style.Shape(design, tier)
	local bodies = Plates.Mesh(shape)
	Look.PaintPlates(bodies, shape, tier, seed)
	local faces = {}
	local function AddBodies(list)
		for _, body in ipairs(list) do
			for _, face in ipairs(body.faces) do
				local corners = {}
				for i, p in ipairs(face.corners) do corners[i] = Point(p) end
				faces[#faces + 1] = '{"c":[' .. table.concat(corners, ",") .. '],"p":' .. PaintColour(face.paint or body.paint or "paint") .. "}"
			end
		end
	end
	AddBodies(bodies)
	AddBodies((Kit.Bodies(design, shape, tier, bodies)))
	local gear = Chassis.RunningGear(shape, design.wheels)
	local road = {}
	for i, z in ipairs(gear.roadZ) do road[i] = Number(z) end
	vehicles[#vehicles + 1] = string.format('{"seed":%d,"ref":"%s","faces":[%s],"gear":{"sprocketZ":%s,"idlerZ":%s,"idlerY":%s,'
		.. '"roadZ":[%s],"roadR":%s,"ground":%s,"trackX":%s,"trackW":%s}}', seed, (design.ref or ""):gsub('"', "'"),
		table.concat(faces, ","), Number(gear.sprocketZ), Number(gear.idlerZ), Number(gear.idlerY), table.concat(road, ","),
		Number(gear.roadRadius), Number(gear.ground), Number(gear.trackX), Number(gear.trackWidth))
end
local out = assert(io.open(outPath, "w"))
out:write("[" .. table.concat(vehicles, ",\n") .. "]")
out:close()
print(string.format("%d %s designs at tier %d -> %s", #vehicles, class, tier, outPath))
