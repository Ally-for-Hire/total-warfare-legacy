-- A fighting hull from what it carries. Along it, back to front: where the engine goes decides the rest. Anyone who
-- must get out under fire needs a door at the back, so the engine goes in front of them. Frame: roof at y = 0.
local Hull = {}
local Parts = dofile("dev/tools/vehsolve/parts.lua")
local Gear = dofile("dev/tools/vehsolve/gear.lua")
local Mounts = dofile("dev/tools/vehsolve/mounts.lua")
local Deck = dofile("dev/tools/vehsolve/deck.lua")
local Shell = dofile("dev/tools/vehsolve/shell.lua")

local abs, ceil, cos, max, min, rad, sin, sqrt, tan = math.abs, math.ceil, math.cos, math.max, math.min, math.rad, math.sin, math.sqrt, math.tan
local Box, Bar, Prism, P = Parts.Box, Parts.Bar, Parts.Prism, Parts.P

--- Builds it: returns the ground height.
function Hull.Build(add, brief, plan, pack)
	local H, w, back, zr = plan.depth, plan.wide / 2, plan.back, plan.roofFront
	local ground = -H - 0.45
	local contact = zr - back - 0.35
	local sill, angle = plan.sill, plan.angle
	local nose = zr + (-sill) * tan(rad(angle))
	local tip, tub, chin = Shell.Build(add, brief, plan, nose)
	local rw = w - tan(rad(brief.lean or 0)) * -sill -- half width of the roof, inside the leaning sides
	local fall = plan.fall
	local function OnGlacis(share) return zr + (nose - zr) * share, -fall + (sill + fall) * share end
	-- whatever stands on the front deck stands on its slope
	local flat = add
	local function add(name, paint, planes, q)
		local z0, z1 = nil, nil
		for _, p in ipairs(planes) do
			if p.n[3] > 0.999 then z1 = p.h elseif p.n[3] < -0.999 then z0 = -p.h end
		end
		local bottom
		for _, p in ipairs(planes) do if p.n[2] < -0.999 then bottom = p.h end end
		if z0 and z1 and bottom and abs(bottom) < 0.06 and z0 >= plan.crest - 0.1 then
			local drop = -fall * math.min(1, math.max(0, ((z0 + z1) / 2 - plan.crest) / (zr - plan.crest)))
			local moved = {}
			for i, p in ipairs(planes) do moved[i] = { n = p.n, h = p.h + p.n[2] * drop } end
			planes = moved
		end
		flat(name, paint, planes, q)
	end

	if brief.roads then
		local r = 0.55
		local axles, count = {}, plan.mass > 14 and 4 or 3
		for i = 0, count - 1 do axles[#axles + 1] = back + r + 0.15 + i * (chin - back - r - 0.2) / (count - 1) end
		Gear.Tyres(add, { x = w + 0.06, wide = 0.38, axles = axles, ground = ground, r = r })
		for _, z in ipairs(axles) do
			for _, s in ipairs({ -1, 1 }) do Gear.Arch(add, z, ground + r, r, min(s * tub, s * (w + 0.08)), max(s * tub, s * (w + 0.08))) end
		end
	else
		Gear.Tracks(add, { x = w - 0.03, wide = plan.track, back = back + 0.18, front = back + 0.18 + contact, ground = ground,
			n = plan.wheels, d = plan.d, rollers = plan.rollers, driveFront = plan.front })
	end
	Deck.Engine(add, brief, plan)
	Deck.Enemy(flat, brief, plan, pack, nose)

	-- the driver: a hatch and three vision blocks, beside the engine if it is in front
	local dx, dz = plan.front and -w * 0.45 or 0, zr - 0.5
	local dy = -fall * (dz - plan.crest) / (zr - plan.crest)
	flat("driver hatch", "fitting", Bar({ dx, dy - 0.03, dz }, { dx, dy + 0.05, dz }, 0.28, 14))
	for i = -1, 1 do add("driver periscope", "glass", Box(dx + i * 0.2 - 0.07, dx + i * 0.2 + 0.07, 0, 0.1, dz + 0.3, dz + 0.38)) end
	-- lamps to drive by, on the upper front
	for _, s in ipairs({ -1, 1 }) do
		-- on the front plate, short of the beak
		local z, y = OnGlacis((1 - min(0.16, -sill * 0.3) / (-sill - fall)) * 0.6)
		flat("headlamp", "dark", Box(s * (rw - 0.34) - 0.1, s * (rw - 0.34) + 0.1, y - 0.07, y + 0.09, z - 0.06, z + 0.1))
		flat("headlamp glass", "glass", Box(s * (rw - 0.34) - 0.07, s * (rw - 0.34) + 0.07, y - 0.05, y + 0.06, z + 0.1, z + 0.115))
	end
	if brief.swims then
		local z, y = OnGlacis((1 - min(0.16, -sill * 0.3) / (-sill - fall)) * 0.9)
		flat("trim vane", "plate", Box(-rw + 0.25, rw - 0.25, y - 0.03, y + 0.09, z - 0.12, z + 0.16))
	end

	if plan.front and plan.troops > 0 then
		-- the way out: a ramp the width of the troop bay, with a door in it for when the ramp cannot drop
		local rw = min(tub - 0.08, 0.95)
		add("ramp", "plate", Box(-rw, rw, -H + 0.08, -0.14, back - 0.07, back + 0.01))
		add("ramp door", "fitting", Box(-0.32, 0.32, -H + 0.16, -0.28, back - 0.1, back - 0.07))
		for _, s in ipairs({ -1, 1 }) do add("ramp hinge", "dark", Bar({ s * rw - s * 0.2, -H + 0.08, back - 0.06 }, { s * rw - s * 0.4, -H + 0.08, back - 0.06 }, 0.05, 8)) end
		-- roof hatches over the squad, and vision blocks so they know what they are stepping into
		local z0, z1 = plan.bay[1], plan.bay[2]
		for _, s in ipairs({ -1, 1 }) do
			add("troop hatch", "fitting", Box(s * 0.5 - 0.3, s * 0.5 + 0.3, 0, 0.045, z0 + 0.2, min(z0 + 1.2, z1)))
			for z = z0 + 0.25, z1 - 0.2, 0.55 do add("troop periscope", "glass", Box(s * (rw - 0.12) - 0.05, s * (rw - 0.12) + 0.05, 0, 0.09, z, z + 0.16)) end
		end
	elseif plan.front then
		add("rear hatch", "fitting", Box(-0.45, 0.45, -H + 0.2, -0.2, back - 0.07, back + 0.01))
	end
	if plan.ring == 0 then
		-- no turret: the commander still needs to see all round, and the gun is worked from under the roof
		local z = 0.15
		add("commander cupola", "fitting", Bar({ -0.6, 0, z }, { -0.6, 0.14, z }, 0.34, 14))
		add("vision band", "glass", Bar({ -0.6, 0.05, z }, { -0.6, 0.1, z }, 0.35, 14))
		add("commander hatch", "armour", Bar({ -0.6, 0.14, z }, { -0.6, 0.19, z }, 0.26, 14))
		Mounts.Station(add, 0.55, 0, z)
		for _, s in ipairs({ -1, 1 }) do
			add("smoke launcher", "dark", Box(s * (rw - 0.3) - 0.2, s * (rw - 0.3) + 0.2, 0, 0.14, zr - 0.2, zr - 0.04))
		end
	end
	return ground
end

return Hull
