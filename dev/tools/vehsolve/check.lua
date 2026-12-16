-- Nothing may hang in the air: every part must reach the armoured core through parts that touch it (within 1.5 cm).
local Check = {}

local max, min = math.max, math.min
local TOUCH = 0.015

local function Span(points, n)
	local lo, hi = math.huge, -math.huge
	for _, p in ipairs(points) do
		local s = p[1] * n[1] + p[2] * n[2] + p[3] * n[3]
		lo, hi = min(lo, s), max(hi, s)
	end
	return lo, hi
end

-- apart when some face of either body, or an axis, separates them by more than the tolerance
local function Touch(a, b)
	local axes = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
	for _, f in ipairs(a.faces) do axes[#axes + 1] = f.plane.n end
	for _, f in ipairs(b.faces) do axes[#axes + 1] = f.plane.n end
	for _, n in ipairs(axes) do
		local a0, a1 = Span(a.v, n)
		local b0, b1 = Span(b.v, n)
		if min(a1, b1) - max(a0, b0) < -TOUCH then return false end
	end
	return true
end

function Check.Floating(parts)
	local held, queue = { true }, { 1 } -- parts[1] is the core
	local head = 1
	while head <= #queue do
		local a = parts[queue[head]]
		head = head + 1
		for i, b in ipairs(parts) do
			if not held[i] and Touch(a.body, b.body) then held[i] = true queue[#queue + 1] = i end
		end
	end
	local out = {}
	for i, part in ipairs(parts) do
		if not held[i] then out[#out + 1] = part.name end
	end
	return out
end

return Check
