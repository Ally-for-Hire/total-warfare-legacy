-- Offline look of version 2 tanks (Foundry.DupeV2 dressed, as the war prebuilds them): the drawn skin and kit of each
-- recipe written as JSON for dev/tools/render_tanks.py, which draws a contact sheet. No server.
-- Run from the addon root:  luajit dev/tools/render_v2.lua <out.json> [tier=2] [seeds=5037,5074,5111] [school=] [mode] [class]
-- A class other than tank (ifv, apc, spg, aa, supply) draws the version 1 design dressed (Foundry.DressV1), as the war builds it.
-- A fifth argument "parts" draws the design's internal parts (crew, gun breech, ammo) as boxes instead of the kit; "plain"
-- draws the plain standoff shell (the look before TW.Dress.Form), for a before and after.
TW = TW or {}
local VMeta = {}
VMeta.__index = VMeta
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VMeta) end
VMeta.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VMeta.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
VMeta.__mul = function(a, b)
	if type(a) == "number" then a, b = b, a end
	return Vector(a.x * b, a.y * b, a.z * b)
end
function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
util = util or {}
file = file or {}
util.CRC = function(text) return tostring(#text) end
util.Compress = function(text) return text end
util.TableToJSON = function() return "{}" end
file.Read = function() return nil end
table.Count = table.Count or function(tbl)
	local count = 0
	for _ in pairs(tbl) do count = count + 1 end
	return count
end
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_toolkit",
	"sv_form", "sv_designer", "sv_pack", "sv_foundry", "sv_dress", "sv_dress_skin", "sv_dress_form", "sv_dress_wear" }) do
	dofile("lua/tw/" .. name .. ".lua")
end
local Chassis = TW.Chassis
local savedPrint = print
TW.Print = TW.Print or function() end

local outPath, tier, school, mode, class = arg[1] or "v2.json", tonumber(arg[2]) or 2, arg[4] ~= "" and arg[4] or nil, arg[5], arg[6] or "tank"
local seeds = {}
for item in (arg[3] or "5037,5074,5111,5148,5185,5222"):gmatch("[^,]+") do seeds[#seeds + 1] = tonumber(item) end

local function Number(v) return string.format("%.2f", v) end
local function Point(p) return "[" .. Number(p.x) .. "," .. Number(p.y) .. "," .. Number(p.z) .. "]" end
local function Colour(c) return "[" .. c.r .. "," .. c.g .. "," .. c.b .. "]" end

-- the internal parts' colours, by kind, for the "parts" mode
local PART_COLOUR = { crew = { r = 230, g = 60, b = 60 }, gun = { r = 40, g = 40, b = 40 }, ammo = { r = 240, g = 200, b = 40 },
	engine = { r = 60, g = 120, b = 230 }, autoloader = { r = 200, g = 80, b = 220 } }

if mode == "plain" then TW.Dress.Form = nil end
if mode == "bounds" then -- each body's extent beside its armour's, to see what the form adds
	local form = TW.Dress.Form
	TW.Dress.Form = function(v)
		local hull, turret, style = form(v)
		local function Ext(name, body)
			local lo, hi = { x = 1e9, y = 1e9, z = 1e9 }, { x = -1e9, y = -1e9, z = -1e9 }
			for _, f in ipairs(body.faces) do for _, p in ipairs(f.corners) do
				for _, k in ipairs({ "x", "y", "z" }) do lo[k], hi[k] = math.min(lo[k], p[k]), math.max(hi[k], p[k]) end
			end end
			savedPrint(string.format("%-14s x %6.1f..%6.1f  y %6.1f..%6.1f  z %6.1f..%6.1f", name, lo.x, hi.x, lo.y, hi.y, lo.z, hi.z))
		end
		Ext("hull armour", v.hull) Ext("hull drawn", hull) Ext("turret armour", v.turret) Ext("turret drawn", turret)
		savedPrint("family " .. style.family .. string.format(" ring z %.1f size %.1f", v.ringZ, v.ringSize))
		return hull, turret, style
	end
end
local vehicles = {}
for _, seed in ipairs(seeds) do
	local recipe = { Class = class, Seed = seed, Tier = tier, Schools = school and { school } or nil, Livery = "woodland" }
	local got, dupe, why
	print = function() end
	if class == "tank" then
		dupe, why = TW.Foundry.DupeV2(recipe, { dress = true, collect = function(drawn) got = drawn end })
		if got then got.hullShell = got.design.hull.shell end
	else
		local design = TW.Foundry.Design(recipe)
		local shape = TW.Style.Shape(design, tier)
		local bodies = TW.Plates.Mesh(shape)
		local looks, paints, drawn = TW.Foundry.DressV1(recipe, design, shape, bodies)
		dupe, why = looks, paints
		if looks then
			local hullBody
			for _, body in ipairs(bodies) do if body.name == "hull" then hullBody = body end end
			got = { skin = drawn.skin, kit = drawn.kit, paints = paints, hullShell = hullBody, move = function(p) return p end }
		end
	end
	print = savedPrint
	if not (dupe and got) then
		print(string.format("seed %d: not built (%s)", seed, tostring(why)))
	else
		local faces = {}
		local function Add(list, colourOf)
			for _, body in ipairs(list) do
				for _, face in ipairs(body.faces) do
					local corners = {}
					for i, p in ipairs(face.corners) do corners[i] = Point(p) end
					faces[#faces + 1] = '{"c":[' .. table.concat(corners, ",") .. '],"p":' .. Colour(colourOf(face, body)) .. "}"
				end
			end
		end
		local paints = got.paints
		local function Paint(face, body) return (paints[face.paint or body.paint or "paint"] or paints.paint).colour end
		Add(got.skin, Paint)
		if mode == "parts" then
			local boxes = {}
			for _, part in ipairs(got.design.parts) do
				local colour = PART_COLOUR[part.kind]
				if colour and part.box then
					local lo, hi = got.move(part.box.min), got.move(part.box.max)
					local body = TW.Plates.Convex(part.kind, {}, { x0 = lo.x, x1 = hi.x, y0 = lo.y, y1 = hi.y, z0 = lo.z, z1 = hi.z })
					if body then body.colour, boxes[#boxes + 1] = colour, body end
				end
			end
			Add(boxes, function(_, body) return body.colour end)
		else
			Add(got.kit, Paint)
		end
		-- the running gear as Chassis.SpecOf draws it: six road wheels under the hull shell
		local lo, hi = { x = math.huge, z = math.huge }, { x = -math.huge, z = -math.huge }
		for _, face in ipairs(got.hullShell.faces) do
			for _, p in ipairs(face.corners) do
				local m = got.move(p)
				lo.x, lo.z, hi.x, hi.z = math.min(lo.x, m.x), math.min(lo.z, m.z), math.max(hi.x, m.x), math.max(hi.z, m.z)
			end
		end
		local gear = Chassis.RunningGear({ z0 = lo.z, z1 = hi.z, lowW = math.max(-lo.x, hi.x), W = math.huge, bigWheels = false }, 6)
		local road = {}
		for i, z in ipairs(gear.roadZ) do road[i] = Number(z) end
		vehicles[#vehicles + 1] = string.format('{"seed":%d,"ref":"%s","faces":[%s],"gear":{"sprocketZ":%s,"idlerZ":%s,"idlerY":%s,'
			.. '"roadZ":[%s],"roadR":%s,"ground":%s,"trackX":%s,"trackW":%s}}', seed, "v2 t" .. tier,
			table.concat(faces, ","), Number(gear.sprocketZ), Number(gear.idlerZ), Number(gear.idlerY), table.concat(road, ","),
			Number(gear.roadRadius), Number(gear.ground), Number(gear.trackX), Number(gear.trackWidth))
	end
end
local out = assert(io.open(outPath, "w"))
out:write("[" .. table.concat(vehicles, ",\n") .. "]")
out:close()
print(string.format("%d v2 tanks at tier %d -> %s", #vehicles, tier, outPath))
