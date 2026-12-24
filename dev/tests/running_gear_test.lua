-- Running gear by the selector (dev/tools/plate/sv_running_gear.lua): physics, not favourites, decides the pick.
return function(check, root)
	local rg = dofile(root .. "dev/tools/plate/sv_running_gear.lua")
	local function Need(mass, run, extra)
		local n = { mass = mass, run = run, endRoom = 0.45, height = 0.95, sideRoom = 0.75, seed = 1,
			trackCentre = function(w) return 1.2 + w / 2 end }
		for k, v in pairs(extra or {}) do n[k] = v end
		return n
	end
	local heavy = rg.Choose(Need(62000, 5.0))
	local light = rg.Choose(Need(18000, 3.6))
	check(heavy and light, "running gear: a heavy and a light tank both get running gear")
	check(heavy.mmp < 400 and light.mmp < 400, "running gear: both picks keep the soft-ground pressure in a tank's range (" .. math.floor(heavy.mmp) .. ", " .. math.floor(light.mmp) .. " kPa)")
	check(heavy.count * heavy.width >= light.count * light.width, "running gear: the heavier tank spreads its weight over more wheel and track")
	local mobile = rg.Choose(Need(45000, 4.6, { doctrine = { mobility = 3, cost = 1 } }))
	local cheap = rg.Choose(Need(45000, 4.6, { doctrine = { mobility = 1, cost = 3 } }))
	check(mobile.mmp < cheap.mmp and mobile.mass > cheap.mass, "running gear: a mobility doctrine buys lower pressure with more gear mass than a cost doctrine")
	local none = rg.Choose(Need(45000, 1.0))
	check(none == nil, "running gear: a run too short for any wheels gets none, not a forced fit")
	local kinds = {}
	for seed = 1, 40 do
		local p = rg.Choose(Need(30000 + seed * 900, 3.8 + (seed % 7) * 0.2, { seed = seed, doctrine = { mobility = 0.5 + (seed % 5) * 0.5, cost = 1 } }))
		kinds[p.count .. "x" .. p.radius .. "x" .. p.width .. p.sus.id] = true
	end
	local n = 0 for _ in pairs(kinds) do n = n + 1 end
	check(n >= 6, "running gear: different weights, lengths and doctrines give different running gear (" .. n .. " kinds in 40)")
	local tool = rg.Tool(heavy)
	check(tool.trackWidth > 10 and tool.wheelRadius > 8 and tool.roadWheels == heavy.count, "running gear: the pick becomes the track tool's fields in inches")
end
