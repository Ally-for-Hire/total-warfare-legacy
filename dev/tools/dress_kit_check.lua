-- Fittings on dressed version 2 tanks, headless: for levels 0-2, seeds 4301-4310 and tiers 1-3, how many fittings the
-- kit places through Dress.KitShape and which it drops, and whether the kit gun ends at the ACF muzzle. Run from the addon
-- root: luajit dev/tools/dress_kit_check.lua
TW = { CV = {} }
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer", "sv_pack", "sv_dress", "sv_dress_skin" }) do
	dofile("lua/tw/" .. name .. ".lua")
end
local Dress, Chassis = TW.Dress, TW.Chassis
local totals = { placed = 0, dropped = 0, n = 0, refused = 0 }
local skinTris, skinPanels, skinN = { 0, 0, 0 }, { 0, 0, 0 }, 0 -- by tier: the drawn shells' and panels' triangles after the camouflage cut
local why = {}
for level = 0, 2 do
	for seed = 4301, 4310 do
		local choice = TW.Designer.Choose({ school = "protected", level = level, seed = seed, vary = 1, room = 0 })
		local d = choice and TW.Pack.Design(choice, { seed = seed })
		if d and d.hull.shell and d.turret.shell then
			local move = Chassis.FromPack(d).move
			local function moved(body, name)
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
			local hull, turret = moved(d.hull.shell, "hull"), moved(d.turret.shell, "turret")
			local gunPart = d.byName.gun
			local entry
			for _, e in ipairs(TW.Toolkit.guns) do if e.id == gunPart.acf.id then entry = e end end
			local reach = (entry.lo_in[1] + entry.size_in[1]) * gunPart.acf.caliber / entry.cal.Base
			local sign = gunPart.facing == "rear" and -1 or 1
			local at = move(gunPart.origin)
			skinN = skinN + 1
			for tier = 1, 3 do
				local skin = { Dress.Shell(hull, "hull"), Dress.Shell(turret, "turret") }
				Dress.Paint(skin, tier, seed)
				local panels = Dress.Panels(skin, tier)
				for _, panel in ipairs(panels) do skin[#skin + 1] = panel end
				skinPanels[tier] = skinPanels[tier] + #panels
				for _, b in ipairs(skin) do for _, f in ipairs(b.faces) do skinTris[tier] = skinTris[tier] + #f.corners - 2 end end
			end
			local dh, dt = Dress.Shell(hull, "hull"), Dress.Shell(turret, "turret")
			Dress.Paint({ dh, dt }, level + 1, seed)
			local lowW = 0
			for _, f in ipairs(hull.faces) do for _, p in ipairs(f.corners) do lowW = math.max(lowW, math.abs(p.x)) end end
			local gear = Chassis.RunningGear({ z0 = 0, z1 = 200, lowW = lowW, W = math.huge, bigWheels = false }, 6)
			local shape, design = Dress.KitShape({ drawnHull = dh, drawnTurret = dt, at = at, sign = sign, reach = reach,
				ringZ = move(d.turret.ring.pos).z, ringSize = d.turret.ring.size, class = "tank", driver = d.byName.driver and move(d.byName.driver.origin),
				trackOut = gear.trackX + gear.trackWidth / 2, wheelTop = Chassis.GROUND + 2 * Chassis.WHEEL_RADIUS })
			if not shape then
				totals.refused = totals.refused + 1
				print(string.format("level %d seed %d: no kit (%s)", level, seed, design))
			else
				for tier = 1, 3 do
					local bodies, placed, dropped = TW.Kit.Bodies(design, shape, tier, Dress.KitSurfaces(shape, dh, dt))
					if tier == 1 then assert(#Dress.Fenders(shape) == 2, "fenders") end
					totals.placed, totals.dropped, totals.n = totals.placed + placed, totals.dropped + #dropped, totals.n + 1
					for _, w in ipairs(dropped) do local k = w:gsub(" %(.*", "") why[k] = (why[k] or 0) + 1 end
					if seed == 4301 then
						local gunTip = -math.huge
						for _, b in ipairs(bodies) do if b.part == "gun" then for _, f in ipairs(b.faces) do for _, p in ipairs(f.corners) do gunTip = math.max(gunTip, p.z) end end end end
						print(string.format("level %d seed %d tier %d: %d bodies, %d placed, %d dropped; gun tip z %.1f (ACF muzzle %.1f); pivot y %.1f turret %.1f-%.1f",
							level, seed, tier, #bodies, placed, #dropped, gunTip, at.z + reach, at.y, shape.TurY, shape.TurY + shape.T.h))
						for _, w in ipairs(dropped) do print("   dropped " .. w) end
					end
				end
			end
		end
	end
end
print(string.format("kit over %d builds: placed %.1f, dropped %.1f per build; no kit %d", totals.n, totals.placed / totals.n, totals.dropped / totals.n, totals.refused))
for tier = 1, 3 do print(string.format("skin tier %d: %.1f panels, %.0f triangles (shells and panels) a build", tier, skinPanels[tier] / skinN, skinTris[tier] / skinN)) end
local list = {}
for k, n in pairs(why) do list[#list + 1] = { k, n } end
table.sort(list, function(a, b) return a[2] > b[2] end)
for _, e in ipairs(list) do print(string.format("  dropped %3d x %s", e[2], e[1])) end
