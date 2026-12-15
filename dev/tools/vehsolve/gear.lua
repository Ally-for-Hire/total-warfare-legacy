-- What a vehicle stands on. The load sets how many wheels and how wide a track; the belt is wrapped round the wheels.
local Gear = {}
local Parts = dofile("dev/tools/vehsolve/parts.lua")

local abs, atan2, ceil, cos, max, min, pi, sin, sqrt = math.abs, math.atan2, math.ceil, math.cos, math.max, math.min, math.pi, math.sin, math.sqrt
local Bar = Parts.Bar

-- the outline round a set of { z, y } points
local function Hull(points)
	table.sort(points, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
	local function Turn(o, a, b) return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1]) end
	local out = {}
	for pass = 1, 2 do
		local start = #out
		for i = pass == 1 and 1 or #points, pass == 1 and #points or 1, pass == 1 and 1 or -1 do
			while #out - start >= 2 and Turn(out[#out - 1], out[#out], points[i]) <= 0 do out[#out] = nil end
			out[#out + 1] = points[i]
		end
		out[#out] = nil
	end
	return out
end

--- Track width in metres for a vehicle of this many tonnes: the ground only carries so much per square metre.
function Gear.TrackWidth(mass) return max(0.36, min(0.66, 0.011 * mass)) end

--- Road wheels a side, and their diameter, for a contact run of this length.
function Gear.Wheels(mass, contact)
	local n = max(4, min(7, ceil(mass / 9)))
	return n, max(0.46, min(0.7, contact / n - 0.07))
end

--- Tracks both sides. spec: { x (outer edge), wide, back, front (contact), ground, n, d, driveFront }.
function Gear.Tracks(add, spec)
	local r, ground, wide = spec.d / 2, spec.ground, spec.wide
	for _, s in ipairs({ -1, 1 }) do
		local x1, x0 = s * spec.x, s * (spec.x - wide)
		local wheels = {}
		local pitch = (spec.front - spec.back - spec.d) / (spec.n - 1)
		for i = 0, spec.n - 1 do wheels[#wheels + 1] = { spec.back + r + i * pitch, ground + 0.06 + r, r } end
		-- the end wheels sit higher so the track can climb on to an obstacle; the driven one has teeth and is smaller
		local drive, idle = { r = r * 0.72 }, { r = r * 0.8 }
		local frontEnd, backEnd = spec.driveFront and drive or idle, spec.driveFront and idle or drive
		wheels[#wheels + 1] = { spec.front + r * 0.9, ground + r * 2 - frontEnd.r + 0.06, frontEnd.r }
		wheels[#wheels + 1] = { spec.back - r * 0.9, ground + r * 2 - backEnd.r + 0.06, backEnd.r }
		local points = {}
		for i, w in ipairs(wheels) do
			for k = 0, 15 do
				local a = 2 * pi * k / 16
				points[#points + 1] = { w[1] + (w[3] + 0.03) * cos(a), w[2] + (w[3] + 0.03) * sin(a) }
			end
			local hub = (x0 + x1) / 2
			add("road wheel", "fitting", Bar({ hub - s * wide * 0.32, w[2], w[1] }, { hub + s * wide * 0.32, w[2], w[1] }, w[3], 14))
			add("hub", "dark", Bar({ hub + s * wide * 0.32, w[2], w[1] }, { hub + s * wide * 0.42, w[2], w[1] }, w[3] * 0.35, 8))
			add("axle arm", "dark", Bar({ x0 - s * 0.12, w[2], w[1] }, { hub - s * wide * 0.3, w[2], w[1] }, 0.06, 6))
		end
		for i = 1, spec.rollers or 0 do
			local z = spec.back + (spec.front - spec.back) * i / (spec.rollers + 1)
			local y = ground + spec.d - 0.02
			add("return roller", "fitting", Bar({ x0 + s * wide * 0.2, y, z }, { x0 + s * wide * 0.7, y, z }, 0.11, 8))
			add("roller bracket", "dark", Bar({ x0 - s * 0.12, y, z }, { x0 + s * wide * 0.25, y, z }, 0.05, 6))
		end
		local loop = Hull(points)
		for i, a in ipairs(loop) do
			local b = loop[i % #loop + 1]
			local dz, dy = b[1] - a[1], b[2] - a[2]
			local long = sqrt(dz * dz + dy * dy)
			if long > 0.01 then
				local oz, oy = dy / long * 0.03, -dz / long * 0.03
				add("track", "dark", Parts.Prism({ { a[1] - oz, a[2] - oy }, { b[1] - oz, b[2] - oy }, { b[1] + oz, b[2] + oy }, { a[1] + oz, a[2] + oy } },
					min(x0, x1), max(x0, x1)))
			end
		end
	end
end

--- A guard bent round a wheel at { z, y }, clear of it by a hand's width.
function Gear.Arch(add, z, y, r, x0, x1)
	local out, thick = r + 0.09, 0.05
	for i = 0, 4 do
		local a, b = pi * (0.14 + i * 0.144), pi * (0.14 + (i + 1) * 0.144)
		add("wheel arch", "plate", Parts.Prism({ { z + out * cos(a), y + out * sin(a) }, { z + out * cos(b), y + out * sin(b) },
			{ z + (out + thick) * cos(b), y + (out + thick) * sin(b) }, { z + (out + thick) * cos(a), y + (out + thick) * sin(a) } }, x0, x1))
	end
end

--- Tyred axles. spec: { x (outer edge), wide, axles = { z, ... }, ground, r, inner (what the axle bolts to) }.
function Gear.Tyres(add, spec)
	local r, y = spec.r, spec.ground + spec.r
	for _, z in ipairs(spec.axles) do
		add("axle", "dark", Bar({ -spec.x + spec.wide * 0.5, y, z }, { spec.x - spec.wide * 0.5, y, z }, 0.08, 8))
		for _, s in ipairs({ -1, 1 }) do
			add("tyre", "dark", Bar({ s * (spec.x - spec.wide), y, z }, { s * spec.x, y, z }, r, 16))
			add("wheel hub", "fitting", Bar({ s * spec.x, y, z }, { s * (spec.x + 0.03), y, z }, r * 0.5, 10))
		end
	end
end

return Gear
