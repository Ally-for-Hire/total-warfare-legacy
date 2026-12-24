-- What a current-generation tank adds, placed by kit.lua before the crew's comforts, since protection and sensors claim the surfaces first.
-- Sizes and places from a survey of current designs (Trophy: four ~0.5 m radar panels, front cheeks and bustle sides, two
-- launchers mid-rear on the turret sides; commander's thermal viewer forward of the loader's hatch; remote gun on the
-- commander's cupola). Every outside part names the box inside it serves.
local Geom = dofile("dev/tools/tank/sv_vehgen_geom.lua")
local Box, Bar = Geom.Box, Geom.Bar

local M = {}

-- the electronics join the sponsons' queues, after what keeps the engine and crew alive
function M.Sponsons(q)
	table.insert(q.left, { "protection computer", "engine", 0.4, 0.3 })
	table.insert(q.left, { "battle management system", "engine", 0.4, 0.3 })
	table.insert(q.right, { "jammer", "engine", 0.45, 0.3 })
end

-- a spall liner (an aramid sheet) on the crew's walls and the turret roof
function M.Inside(k)
	local F = k.F
	local function Liner(planes) local b = Geom.Body(planes) if b then k.v.parts[#k.v.parts + 1] = { name = "spall liner", kind = "liner", paint = "liner", body = b } end end
	local zc0, zc1 = F.zRing - F.ring, F.zTFi
	for _, s in ipairs({ -1, 1 }) do
		Liner(Box(s > 0 and F.tw - 0.015 or -F.tw, s > 0 and F.tw or -F.tw + 0.015, F.roofOut + 0.02, F.tRoofIn, zc0, zc1))
		Liner(Box(s > 0 and F.lowerIn - 0.015 or -F.lowerIn, s > 0 and F.lowerIn or -F.lowerIn + 0.015, F.fl, F.guardIn, zc0, -0.3))
	end
	Liner(Box(-F.tw, F.tw, F.tRoofIn - 0.015, F.tRoofIn, zc0, zc1))
end

-- the turret: protection radars and launchers, warning receivers, the commander's viewer, the remote gun, the
-- loader's shielded gun, cameras, datalink and jammer antennas, identification panels, the muzzle's reference sensor
function M.Turret(k)
	local F, Fit, Put = k.F, k.Fit, k.Put
	local xo, ty, zo = k.xo, F.tTop, F.zTB - F.tRear
	for _, s in ipairs({ k.tRight, k.tLeft }) do
		local out = s == k.tRight and 1 or -1
		-- radar panel at the front cheek and at the bustle side, a launcher just ahead of the rear panel
		Put({ s }, "protection radar", "glass", 0.5, 0.45, 0.12, "protection computer", 1, 1)
		Put({ s }, "protection radar", "glass", 0.5, 0.45, 0.12, "protection computer", -1, 1)
		-- the launcher: an armoured housing on an arm off the side, a turntable, the launcher head that turns to aim
		k.Shape({ s }, "protection launcher", 0.55, 0.6, 0.42, "protection computer", -1, 1, {
			{ 0, 1, 0.05, 0.12, 0, 0.42, "hull", "launcher arm" }, { 0.05, 0.95, 0.12, 0.5, 0.03, 0.4, "hull", "launcher housing" },
			{ 0.2, 0.8, 0.5, 0.58, 0.08, 0.34, "dark", "launcher turntable" }, { 0.08, 0.92, 0.58, 0.9, 0.05, 0.37, "dark", "launcher head" },
			{ 0.7, 0.92, 0.62, 0.86, 0.37, 0.41, "glass", "launcher window" } })
		Put({ s }, "identification panel", "hull", 0.3, 0.3, 0.03, "being recognised by friends", -1, -1)
	end
	-- laser warning receivers on the four roof corners
	for _, x in ipairs({ -xo + 0.3, xo - 0.3 }) do for _, z in ipairs({ zo + 0.4, F.zTFo - 0.3 }) do
		Fit("laser warning receiver", "glass", Bar({ x, ty, z }, { x, ty + 0.1, z }, 0.07, 10), "protection computer")
	end end
	-- the commander's panoramic thermal viewer, forward of the loader's hatch, high enough to see over everything
	local vx, vz = F.lx, F.lz + 0.6
	Fit("viewer pedestal", "dark", Bar({ vx, ty, vz }, { vx, ty + 0.35, vz }, 0.17, 12), "commander")
	Fit("panoramic viewer", "hull", Box(vx - 0.18, vx + 0.18, ty + 0.35, ty + 0.65, vz - 0.17, vz + 0.17), "commander")
	Fit("viewer window", "glass", Box(vx - 0.13, vx + 0.13, ty + 0.42, ty + 0.58, vz + 0.17, vz + 0.19), "commander")
	-- the remote gun station behind the commander's hatch, worked from inside
	local rx, rz = F.cx, F.cz - 0.7
	Fit("weapon station base", "dark", Bar({ rx, ty, rz }, { rx, ty + 0.12, rz }, 0.28, 14), "commander")
	Fit("weapon station", "hull", Box(rx - 0.22, rx + 0.22, ty + 0.12, ty + 0.5, rz - 0.25, rz + 0.25), "commander")
	Fit("weapon station sight", "glass", Box(rx + 0.22, rx + 0.36, ty + 0.25, ty + 0.45, rz - 0.05, rz + 0.2), "commander")
	Fit("heavy machine gun", "dark", Bar({ rx - 0.05, ty + 0.35, rz }, { rx - 0.05, ty + 0.35, rz + 1.55 }, 0.035, 8), "commander")
	-- the loader's gun behind a shield of three plates
	local gx, gz = F.lx, F.lz
	Fit("pintle", "dark", Bar({ gx + 0.38, ty, gz }, { gx + 0.38, ty + 0.4, gz }, 0.025, 8), "loader")
	Fit("machine gun", "dark", Bar({ gx + 0.38, ty + 0.42, gz - 0.3 }, { gx + 0.38, ty + 0.42, gz + 1.0 }, 0.03, 8), "loader")
	Fit("gun shield", "hull", Box(gx - 0.35, gx + 0.55, ty + 0.15, ty + 0.65, gz + 0.38, gz + 0.4), "loader")
	for _, x in ipairs({ gx - 0.35, gx + 0.53 }) do Fit("gun shield", "hull", Box(x, x + 0.02, ty + 0.15, ty + 0.65, gz, gz + 0.4), "loader") end
	-- cameras: two on the turret front, one on its back; datalink, satellite position and jammer antennas
	for _, x in ipairs({ -xo + 0.2, xo - 0.2 }) do Fit("camera", "glass", Box(x - 0.06, x + 0.06, ty, ty + 0.1, F.cheekZ - 0.14, F.cheekZ - 0.02), "battle management system") end
	Put({ k.tBack }, "camera", "glass", 0.12, 0.1, 0.1, "battle management system", 1, 1)
	Fit("satellite position antenna", "dark", Bar({ -0.35, ty, zo + 0.3 }, { -0.35, ty + 0.06, zo + 0.3 }, 0.08, 12), "battle management system")
	Fit("datalink antenna", "dark", Bar({ 0.35, ty, zo + 0.3 }, { 0.35, ty + 0.9, zo + 0.3 }, 0.012, 6), "battle management system")
	for _, x in ipairs({ -xo + 0.6, xo - 0.6 }) do
		Fit("jammer antenna", "dark", Bar({ x, ty, zo + 0.15 }, { x, ty + 0.5, zo + 0.15 }, 0.05, 8), "jammer")
	end
	-- the muzzle reference sensor on the barrel, near the muzzle: it tells the fire control how the barrel bends
	local c = F.bw / 2.4
	local tip = F.zTr - 0.4 + 44 * c
	Fit("muzzle reference sensor", "dark", Box(-0.04, 0.04, F.yTr + 0.7 * c, F.yTr + 0.7 * c + 0.06, tip - 0.35, tip - 0.2), "fire control computer")
end

-- the hull: reactive tiles over the skirts, mine-plough mounting lugs on the nose, cameras front and back
function M.Hull(k)
	local F, Fit, Put = k.F, k.Fit, k.Put
	local tile = F.skirt - 0.04
	for _, s in ipairs({ -1, 1 }) do
		local x0, x1 = s > 0 and F.half - tile or -F.half, s > 0 and F.half or -F.half + tile
		local z = F.zI
		while z - 0.4 > F.zS + 0.2 do
			Fit("reactive tile", "hull", Box(x0, x1, F.wheelY + 0.02, F.guardY - 0.02, z - 0.4, z - 0.02), "side protection against rockets")
			z = z - 0.42
		end
		local xl = s * (F.trackOut - F.trackW / 2) - s * 0.22
		Fit("camera", "glass", Box(xl - 0.05, xl + 0.05, F.guardY + 0.01, F.guardY + 0.11, 0.02, 0.12), "battle management system")
		Fit("plough lug", "dark", Box(s * 0.5 - 0.06, s * 0.5 + 0.06, F.floorIn + 0.05, F.floorIn + 0.2, -0.42, -0.05), "mounting a mine plough")
	end
	Put({ k.hBack }, "camera", "glass", 0.12, 0.1, 0.1, "driver", -1, 1)
end

return M
