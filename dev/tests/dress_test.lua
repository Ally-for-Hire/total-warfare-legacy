-- Dress (lua/tw/sv_dress.lua): the drawn shell a version 2 vehicle shows and the fittings placed on it. On real designs:
-- every drawn shell is sealed and holds its armour at least CLEAR inside, every hard edge of the armour is chamfered, and
-- the kit (sv_kit.lua) placed through Dress.KitShape draws its gun along the ACF gun and seats fittings on the shells
-- and fenders (Dress.KitSurfaces), with no fitting dropped on every design and the periscopes ahead of the driver.
-- Plain shapes keep Style.GunPivot as it was.
return function(check, root)
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer", "sv_pack", "sv_dress", "sv_dress_skin" }) do
		local module = name:gsub("^sv_", "")
		module = module:sub(1, 1):upper() .. module:sub(2)
		if not TW[module] or (module == "Toolkit" and not TW.Toolkit.engines) then dofile(root .. "lua/tw/" .. name .. ".lua") end
	end
	local dress, plates, chassis, kit = TW.Dress, TW.Plates, TW.Chassis, TW.Kit
	local abs, max = math.abs, math.max

	local plain = { T = { h = 20, zf = 50 }, TurY = -10 }
	local pivot = TW.Style.GunPivot(plain)
	check(abs(pivot.y - (-10 + 20 * 0.46)) < 1e-9 and pivot.z == 53, "dress: a shape without its own pivot keeps the mantlet centre")

	local function Moved(body, name, move)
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

	local sealed, inside, chamfered, kits, gunAligned, fenders, carries, total = 0, 0, 0, 0, 0, 0, 0, 0
	local leastPlaced, worstInside = math.huge, -math.huge
	local droppedIn = {} -- fitting name: how many designs dropped it
	local skinned = { sealed = 0, panels = 0, panelsOut = 0 }
	for level = 0, 2 do
		local choice = TW.Designer.Choose({ school = "protected", level = level, seed = 4301, vary = 1, room = 0 })
		local design = choice and TW.Pack.Design(choice, { seed = 4301 })
		if design and design.hull.shell and design.turret.shell then
			total = total + 1
			local move = chassis.FromPack(design).move
			local hull, turret = Moved(design.hull.shell, "hull", move), Moved(design.turret.shell, "turret", move)
			local drawn, ok = {}, { sealed = true, inside = true, chamfered = true }
			for _, shell in ipairs({ hull, turret }) do
				local body = dress.Shell(shell, shell.name)
				drawn[#drawn + 1] = body
				if not body or plates.OpenEdges(body) ~= 0 then ok.sealed = false end
				if body then
					local planes = plates.FacePlanes(body)
					for _, face in ipairs(shell.faces) do
						for _, p in ipairs(face.corners) do
							for _, plane in ipairs(planes) do
								local out = plane.n.x * p.x + plane.n.y * p.y + plane.n.z * p.z - plane.d
								worstInside = max(worstInside, out)
								if out > -dress.CLEAR + 1e-6 then ok.inside = false end
							end
						end
					end
					local _, hard = dress.ChamferPlanes(shell, dress.CLEAR)
					local faces = 0
					for _, face in ipairs(body.faces) do if face.chamfer then faces = faces + 1 end end
					if hard == 0 or faces < hard then ok.chamfered = false end
				end
			end
			if ok.sealed then
				-- raised panels (tier 2): shells and panels still sealed
				dress.Paint(drawn, 2, 4301)
				local planes = {}
				for _, body in ipairs(drawn) do planes[body] = plates.FacePlanes(body) end
				local panels = dress.Panels(drawn, 2)
				skinned.panels = skinned.panels + #panels
				for _, panel in ipairs(panels) do
					for _, face in ipairs(panel.faces) do
						for _, p in ipairs(face.corners) do
							for _, plane in ipairs(planes[panel.on]) do
								if plane.n.x * p.x + plane.n.y * p.y + plane.n.z * p.z - plane.d > dress.PANEL_RAISE + 1e-6 then skinned.panelsOut = skinned.panelsOut + 1 end
							end
						end
					end
				end
				local all = { drawn[1], drawn[2] }
				for _, panel in ipairs(panels) do all[#all + 1] = panel end
				local open = 0
				for _, body in ipairs(all) do open = open + plates.OpenEdges(body) end
				if open == 0 then skinned.sealed = skinned.sealed + 1 end
				drawn = { dress.Shell(hull, "hull"), dress.Shell(turret, "turret") } -- the kit below reads plain shells
			end
			sealed = sealed + (ok.sealed and 1 or 0)
			inside = inside + (ok.inside and 1 or 0)
			chamfered = chamfered + (ok.chamfered and 1 or 0)
			local gun = design.byName.gun
			local entry
			for _, e in ipairs(TW.Toolkit.guns) do if e.id == gun.acf.id then entry = e end end
			local reach = (entry.lo_in[1] + entry.size_in[1]) * gun.acf.caliber / entry.cal.Base
			local at = move(gun.origin)
			local lowW = 0
			for _, face in ipairs(hull.faces) do for _, p in ipairs(face.corners) do lowW = max(lowW, abs(p.x)) end end
			local gear = chassis.RunningGear({ z0 = 0, z1 = 200, lowW = lowW, W = math.huge, bigWheels = false }, 6)
			local shape, kitDesign = dress.KitShape({ drawnHull = drawn[1], drawnTurret = drawn[2], at = at,
				sign = gun.facing == "rear" and -1 or 1, reach = reach, ringZ = move(design.turret.ring.pos).z,
				ringSize = design.turret.ring.size, class = "tank", driver = move(design.byName.driver.origin), trackOut = gear.trackX + gear.trackWidth / 2,
				wheelTop = chassis.GROUND + 2 * chassis.WHEEL_RADIUS })
			if shape then
				local bodies, placed, dropped = kit.Bodies(kitDesign, shape, 2, dress.KitSurfaces(shape, drawn[1], drawn[2]))
				for _, why in ipairs(dropped) do local name = why:gsub(" %(.*", "") droppedIn[name] = (droppedIn[name] or 0) + 1 end
				kits = kits + 1
				leastPlaced = math.min(leastPlaced, placed)
				-- the kit's gun runs along the ACF gun: the gun's height inside the drawn muzzle end, which ends within a muzzle ring of its reach
				local tip, low, high = -math.huge, math.huge, -math.huge
				for _, body in ipairs(bodies) do
					if body.part == "gun" then
						for _, face in ipairs(body.faces) do
							for _, p in ipairs(face.corners) do
								if p.z > at.z + reach - 20 then tip, low, high = max(tip, p.z), math.min(low, p.y), max(high, p.y) end
							end
						end
					end
				end
				if abs(tip - (at.z + reach)) <= 8 and low < at.y and at.y < high then gunAligned = gunAligned + 1 end
				-- what the design carries shows on it: ammunition in the bustle has blow-off panels over it, a school that
				-- hangs lower-side plates over the track draws heavy front skirts on them, armour with ERA wears the bricks; a plain design shows none
				local function Named(list, word)
					for _, body in ipairs(list) do if tostring(body.name):find(word, 1, true) then return true end end
					return false
				end
				local carried = { drawnHull = drawn[1], drawnTurret = drawn[2], at = at, sign = gun.facing == "rear" and -1 or 1, reach = reach,
					ringZ = move(design.turret.ring.pos).z, ringSize = design.turret.ring.size, class = "tank", driver = move(design.byName.driver.origin),
					trackOut = gear.trackX + gear.trackWidth / 2, wheelTop = chassis.GROUND + 2 * chassis.WHEEL_RADIUS,
					ammoPlan = "bustle", skirtPlates = true, era = true }
				local shape2, design2 = dress.KitShape(carried)
				local loaded = shape2 and kit.Bodies(design2, shape2, 2, dress.KitSurfaces(shape2, drawn[1], drawn[2])) or {}
				if design2 and design2.bustle and design2.skirt == "heavyfront" and design2.addon == "era" and Named(loaded, "brick") and Named(loaded, "blow-off panel")
					and not kitDesign.bustle and kitDesign.addon == "none" and kitDesign.skirt ~= "heavyfront" and not Named(bodies, "blow-off panel") then
					carries = carries + 1
				end
				local two = dress.Fenders(shape)
				if #two == 2 then
					local lo, hi = math.huge, -math.huge
					for _, face in ipairs(two[2].faces) do for _, p in ipairs(face.corners) do lo, hi = math.min(lo, p.x), max(hi, p.x) end end
					if lo < shape.W and hi > shape.skirtW and two[2].part == "hull" then fenders = fenders + 1 end
				end
			end
		end
	end
	check(total == 3, "dress: three designs (levels 0 to 2) to dress, got " .. total)
	check(sealed == total, "dress: every drawn shell is sealed")
	check(inside == total, string.format("dress: the armour sits at least CLEAR inside its drawn shell (worst %.4f)", worstInside))
	check(chamfered == total, "dress: every hard edge of the armour has its chamfer face")
	check(kits == total, "dress: every forward-gun design takes the kit")
	check(gunAligned == kits, "dress: the kit's gun ends at the ACF gun's muzzle (within its muzzle ring) around the gun's axis")
	check(leastPlaced >= 15, "dress: the kit seats at least 15 fittings at tier 2, got " .. tostring(leastPlaced))
	check(skinned.sealed == total, "dress: shells and panels stay sealed")
	check(skinned.panels >= total and skinned.panelsOut == 0, string.format("dress: panels stand on large faces within their raise of the shell (%d panels, %d corners out)", skinned.panels, skinned.panelsOut))
	local always = {}
	for name, n in pairs(droppedIn) do if n == kits then always[#always + 1] = name end end
	table.sort(always)
	check(not droppedIn["driver's periscopes"], "dress: the driver's periscopes stand on the hull roof ahead of the driver on every design")
	check(#always == 0, "dress: no fitting is dropped on every design (the fenders carry the fender kit): " .. table.concat(always, ", "))
	check(fenders == kits, "dress: two fenders reach from under the hull's side past the track's outer edge")
	check(carries == kits, string.format("dress: a design's bustle ammunition, side armour and ERA show as blow-off panels, heavy front skirts and bricks, and a plain one shows none (%d of %d)", carries, kits))
end
