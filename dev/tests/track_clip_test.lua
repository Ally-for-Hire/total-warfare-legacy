-- The drawn shell against the running gear: no face of a drawn hull, turret, panel, fender, skirt or fitting may enter
-- the space the track belt, its wheels and return rollers take. On the dressed version 2 tanks dress_test.lua covers and on
-- one dressed version 1 design of each class. The track is tanktracktool's (sent_tanktracks_auto): the belt's outer face
-- stands TRACK_HEIGHT past each wheel's radius; the end wheels, road wheels and rollers are centred on the belt.
return function(check, root)
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_toolkit",
		"sv_form", "sv_designer", "sv_pack", "sv_foundry", "sv_dress", "sv_dress_skin", "sv_dress_form", "sv_dress_wear" }) do
		local module = name:gsub("^sv_", ""):gsub("^dress_.*", "dress")
		module = module:sub(1, 1):upper() .. module:sub(2)
		if not TW[module] or (module == "Toolkit" and not TW.Toolkit.engines) or (module == "Dress" and not TW.Dress.Wear) then dofile(root .. "lua/tw/" .. name .. ".lua") end
	end
	local chassis, dress, style, plates, foundry = TW.Chassis, TW.Dress, TW.Style, TW.Plates, TW.Foundry
	local max, min, cos, sin, pi, sqrt, abs = math.max, math.min, math.cos, math.sin, math.pi, math.sqrt, math.abs

	-- the track template's values (ACF-3 data_static/acf_public_dupes/bathroom_pass/to_let_bol.txt)
	local TRACK_HEIGHT, END_RADIUS, ROAD_WIDTH, ROLLER_RADIUS = 3, 10, 10, 7.5
	local END_WIDTH = chassis.END_WHEEL_WIDTH or 20
	local tolerance = 0.05 -- faces may touch

	-- The convex prism over x0..x1 of the convex hull of circles { z, y, r }, as half-spaces n.p <= d.
	local function Prism(x0, x1, circles)
		local points = {}
		for _, c in ipairs(circles) do
			for i = 0, 31 do points[#points + 1] = { z = c[1] + c[3] * cos(i * pi / 16), y = c[2] + c[3] * sin(i * pi / 16) } end
		end
		table.sort(points, function(a, b) if a.z ~= b.z then return a.z < b.z end return a.y < b.y end)
		local function Turn(o, a, b) return (a.z - o.z) * (b.y - o.y) - (a.y - o.y) * (b.z - o.z) end
		local ring = {}
		for pass = 1, 2 do
			local start = #ring
			for i = 1, #points do
				local p = points[pass == 1 and i or #points + 1 - i]
				while #ring >= start + 2 and Turn(ring[#ring - 1], ring[#ring], p) <= 0 do ring[#ring] = nil end
				ring[#ring + 1] = p
			end
			ring[#ring] = nil
		end
		local planes = { { 1, 0, 0, x1 }, { -1, 0, 0, -x0 } }
		for i, a in ipairs(ring) do -- the ring runs counter-clockwise in (z, y): outward is (dy, -dz)
			local b = ring[i % #ring + 1]
			local nz, ny = b.y - a.y, a.z - b.z
			local len = sqrt(nz * nz + ny * ny)
			if len > 1e-9 then planes[#planes + 1] = { 0, ny / len, nz / len, (ny * a.y + nz * a.z) / len } end
		end
		return planes
	end

	-- The running gear's volumes of a gear (Chassis.RunningGear), both sides.
	local function Volumes(gear)
		local y, road = gear.idlerY, gear.roadRadius
		local ends = { { gear.sprocketZ, y, END_RADIUS }, { gear.idlerZ, y, END_RADIUS } }
		local belt = {}
		for _, c in ipairs(ends) do belt[#belt + 1] = { c[1], c[2], c[3] + TRACK_HEIGHT } end
		for _, z in ipairs(gear.roadZ) do belt[#belt + 1] = { z, gear.ground + road + TRACK_HEIGHT, road + TRACK_HEIGHT } end
		if gear.rollers then -- the upper run rides the return rollers, whose tops stand a road radius over the end wheels' axles
			local count = max(2, min(4, #gear.roadZ - 3))
			for i = 1, count do
				local z = gear.idlerZ + (gear.sprocketZ - gear.idlerZ) * (i - 0.5) / count
				belt[#belt + 1] = { z, y + road - ROLLER_RADIUS, ROLLER_RADIUS + TRACK_HEIGHT }
			end
		end
		local volumes = {}
		for _, side in ipairs({ -1, 1 }) do
			local x, half = side * gear.trackX, gear.trackWidth / 2
			volumes[#volumes + 1] = { name = "belt", planes = Prism(x - half, x + half, belt) }
			for _, c in ipairs(ends) do volumes[#volumes + 1] = { name = "end wheel", planes = Prism(x - END_WIDTH / 2, x + END_WIDTH / 2, { c }) } end
			for _, z in ipairs(gear.roadZ) do
				volumes[#volumes + 1] = { name = "road wheel", planes = Prism(x - ROAD_WIDTH / 2, x + ROAD_WIDTH / 2, { { z, gear.ground + road + TRACK_HEIGHT, road } }) }
			end
		end
		return volumes
	end

	-- Whether any of a convex polygon lies at least `deep` inside every plane.
	local function Enters(corners, planes, deep)
		local poly = corners
		for _, plane in ipairs(planes) do
			local kept = {}
			for i, a in ipairs(poly) do
				local b = poly[i % #poly + 1]
				local da = plane[1] * a.x + plane[2] * a.y + plane[3] * a.z - plane[4] + deep
				local db = plane[1] * b.x + plane[2] * b.y + plane[3] * b.z - plane[4] + deep
				if da <= 0 then kept[#kept + 1] = a end
				if (da <= 0) ~= (db <= 0) then
					local t = da / (da - db)
					kept[#kept + 1] = { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t, z = a.z + (b.z - a.z) * t }
				end
			end
			if #kept == 0 then return false end
			poly = kept
		end
		return true
	end

	-- Every body's deepest entry into the gear, by body name: worst[name] = inches.
	local function Clips(bodies, gear)
		local volumes, worst, total = Volumes(gear), {}, 0
		for _, body in ipairs(bodies) do
			local name = tostring(body.name)
			for _, face in ipairs(body.faces) do
				for _, volume in ipairs(volumes) do
					if Enters(face.corners, volume.planes, tolerance) then
						local lo, hi = tolerance, 40
						for _ = 1, 12 do
							local mid = (lo + hi) / 2
							if Enters(face.corners, volume.planes, mid) then lo = mid else hi = mid end
						end
						local key = name .. " / " .. volume.name
						worst[key] = max(worst[key] or 0, lo)
						total = max(total, lo)
					end
				end
			end
		end
		return worst, total
	end

	local function Report(label, bodies, gear)
		local worst, total = Clips(bodies, gear)
		local list = {}
		for key, depth in pairs(worst) do list[#list + 1] = string.format("%s %.2f", key, depth) end
		table.sort(list)
		check(total == 0, string.format("track clip: %s enters the running gear (inches): %s", label, table.concat(list, ", ")))
	end

	-- the bodies Dress.Wear draws, taken from its own collected lists
	local function All(collected)
		local out = {}
		for _, list in ipairs({ collected.skin, collected.kit }) do for _, body in ipairs(list) do out[#out + 1] = body end end
		return out
	end

	local savedPrint, dressed = TW.Print, 0
	TW.Print = function() end

	-- version 2: dress_test.lua's three designs, worn as Foundry.DupeV2 wears them
	for level = 0, 2 do
		local choice = TW.Designer.Choose({ school = "protected", level = level, seed = 4301, vary = 1, room = 0 })
		local design = choice and TW.Pack.Design(choice, { seed = 4301 })
		if design and design.hull.shell and design.turret.shell then
			local move = chassis.FromPack(design).move
			local function Moved(body, name)
				local faces = {}
				for i, face in ipairs(body.faces) do
					local copy, corners = {}, {}
					for k, v in pairs(face) do copy[k] = v end
					for j, c in ipairs(face.corners) do corners[j] = move(c) end
					copy.corners = corners
					faces[i] = copy
				end
				return { name = name, faces = faces }
			end
			local hull, turret = Moved(design.hull.shell, "hull"), Moved(design.turret.shell, "turret")
			local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
			for _, face in ipairs(hull.faces) do
				for _, p in ipairs(face.corners) do x0, x1, z0, z1 = min(x0, p.x), max(x1, p.x), min(z0, p.z), max(z1, p.z) end
			end
			local lowW = max(-x0, x1)
			local gear = chassis.RunningGear({ z0 = z0, z1 = z1, lowW = lowW, W = math.huge, bigWheels = false }, 6) -- as Chassis.SpecOf
			local gun = design.byName.gun
			local entry
			for _, e in ipairs(TW.Toolkit.guns) do if e.id == gun.acf.id then entry = e end end
			local _, _, collected = dress.Wear({ hull = hull, turret = turret, seed = 4301, tier = level + 1, class = "tank",
				trackOut = gear.trackX + gear.trackWidth / 2, wheelTop = chassis.GROUND + 2 * chassis.WHEEL_RADIUS,
				ringZ = move(design.turret.ring.pos).z, ringSize = design.turret.ring.size, at = move(gun.origin), sign = gun.facing == "rear" and -1 or 1,
				reach = (entry.lo_in[1] + entry.size_in[1]) * gun.acf.caliber / entry.cal.Base, half = gun.acf.caliber / 25.4 * 0.75,
				driver = move(design.byName.driver.origin), paints = TW.Look.Paints("woodland", level + 1), skirtPlates = true, era = level == 2 })
			if collected then
				dressed = dressed + 1
				Report("v2 level " .. level, All(collected), gear)
			end
		end
	end
	check(dressed == 3, "track clip: three version 2 tanks dressed, got " .. dressed)

	-- version 1: one design a class, worn as Foundry.DressV1 wears it, on the running gear Chassis.Spec gives its shape
	local classes = 0
	for _, class in ipairs({ "tank", "ifv", "apc", "spg", "aa", "supply" }) do
		local recipe = { Class = class, Seed = 5037, Tier = 2, Livery = "woodland" }
		local design = foundry.Design(recipe)
		local shape = style.Shape(design, 2)
		local _, _, collected = foundry.DressV1(recipe, design, shape, plates.Mesh(shape))
		if collected then
			classes = classes + 1
			Report("v1 " .. class, All(collected), chassis.RunningGear(shape, design.wheels))
		end
	end
	check(classes == 6, "track clip: six version 1 classes dressed, got " .. classes)
	TW.Print = savedPrint
end
