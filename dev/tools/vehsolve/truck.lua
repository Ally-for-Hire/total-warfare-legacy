-- A utility truck: a ladder frame on tyres, the engine ahead, a cab sat behind it and a bed for the load. Ground y = 0.
local Truck = {}
local Parts = dofile("dev/tools/vehsolve/parts.lua")
local Gear = dofile("dev/tools/vehsolve/gear.lua")
local Mounts = dofile("dev/tools/vehsolve/mounts.lua")

local ceil, max = math.ceil, math.max
local Box, Bar, Prism = Parts.Box, Parts.Bar, Parts.Prism

function Truck.Build(add, brief)
	local n = brief.carries or 0
	local bed = max(2.4, ceil(n / 2) * 0.55 + 0.4)
	local r, w = 0.55, 1.2
	local frame = r + 0.22
	local cab0, cab1 = -0.1, 1.5 -- the cab; the bed is behind it, the engine ahead
	local back, nose = cab0 - 0.1 - bed, cab1 + 1.25
	local axles = { nose - r - 0.15, back + r + 0.25 }
	if n > 6 or bed > 3.2 then axles[#axles + 1] = back + 3 * r + 0.4 end
	-- the cab's sides draw in above the window line: less roof to carry, and branches slide off
	local cab = Prism({ { cab0, frame + 0.1 }, { cab1, frame + 0.1 }, { cab1, frame + 0.75 }, { cab1 - 0.25, frame + 1.55 }, { cab0, frame + 1.55 } }, -w, w)
	local t = math.rad(10)
	for _, s in ipairs({ -1, 1 }) do cab[#cab + 1] = Parts.P(s * math.cos(t), math.sin(t), 0, math.cos(t) * w + math.sin(t) * (frame + 0.75)) end
	add("cab", "armour", cab)
	for _, s in ipairs({ -0.55, 0.55 }) do add("frame rail", "dark", Box(s - 0.07, s + 0.07, frame - 0.12, frame + 0.1, back, nose - 0.1)) end
	Gear.Tyres(add, { x = w + 0.05, wide = 0.34, axles = axles, ground = 0, r = r })
	for _, z in ipairs(axles) do add("axle spring", "dark", Box(-0.6, 0.6, r, frame - 0.1, z - 0.1, z + 0.1)) end
	-- the engine cover narrows to the radiator between the front wheels, so they have room to steer
	local hood = Prism({ { cab1, frame + 0.1 }, { nose, frame + 0.1 }, { nose, frame + 0.55 }, { cab1, frame + 0.75 } }, -w * 0.72, w * 0.72)
	local a = math.atan(w * 0.14 / (nose - cab1))
	for _, s in ipairs({ -1, 1 }) do hood[#hood + 1] = Parts.P(s * math.cos(a), 0, math.sin(a), math.cos(a) * w * 0.72 + math.sin(a) * cab1) end
	add("engine cover", "armour", hood)
	add("radiator grille", "dark", Box(-w * 0.55, w * 0.55, frame + 0.16, frame + 0.5, nose, nose + 0.03))
	add("bumper", "dark", Box(-w, w, frame - 0.18, frame + 0.08, nose - 0.1, nose + 0.08))
	for _, s in ipairs({ -1, 1 }) do
		for _, z in ipairs(axles) do Gear.Arch(add, z, r, r, s * (w - 0.19) - 0.24, s * (w - 0.19) + 0.24) end
		add("mudguard stay", "dark", Box(s * w * 0.6 - 0.14, s * w * 0.6 + 0.14, r * 2 + 0.04, frame + 0.4, axles[1] - 0.05, axles[1] + 0.05))
		add("headlamp", "glass", Box(s * (w * 0.62) - 0.1, s * (w * 0.62) + 0.1, frame + 0.2, frame + 0.38, nose + 0.02, nose + 0.05))
		add("door window", "glass", Box(s * w - 0.015, s * w + 0.015, frame + 0.9, frame + 1.38, cab0 + 0.2, cab1 - 0.35))
		-- the windscreen in two panes, lying on the cab front
		add("windscreen", "glass", Prism({ { cab1 - 0.02, frame + 0.85 }, { cab1 + 0.005, frame + 0.85 }, { cab1 - 0.205, frame + 1.45 }, { cab1 - 0.23, frame + 1.45 } },
			s < 0 and -w + 0.1 or 0.05, s < 0 and -0.05 or w - 0.1))
		add("bed side", "plate", Box(s * w - 0.04, s * w + 0.04, frame + 0.1, frame + 0.62, back, cab0 - 0.1))
		if n > 0 then
			add("bench", "fitting", Box(s * (w - 0.24) - 0.2, s * (w - 0.24) + 0.2, frame + 0.18, frame + 0.45, back + 0.15, cab0 - 0.25))
		end
	end
	add("bed floor", "fitting", Box(-w, w, frame + 0.1, frame + 0.18, back, cab0 - 0.1))
	add("tailgate", "plate", Box(-w + 0.04, w - 0.04, frame + 0.18, frame + 0.62, back, back + 0.08))
	add("headboard", "plate", Box(-w + 0.04, w - 0.04, frame + 0.18, frame + 0.9, cab0 - 0.18, cab0 - 0.1))
	add("spare wheel", "dark", Bar({ 0, frame + 0.62, cab0 - 0.18 }, { 0, frame + 0.62, cab0 - 0.46 }, r * 0.9, 16))
	-- the gun ring over the passenger's seat: the gunner stands on that seat
	local top = frame + 1.55
	add("gun ring", "dark", Bar({ 0.45, top, 0.65 }, { 0.45, top + 0.08, 0.65 }, 0.42, 14))
	Mounts.Pintle(add, 0.45, top + 0.06, 0.85)
end

return Truck
