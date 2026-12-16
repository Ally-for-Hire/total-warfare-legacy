-- Arrange: places any list of component boxes by their spacing rules, the way a packer does: each next part is tried flush
-- against the parts already placed, and the spot that grows the least armoured, least frontal envelope wins. Layouts are
-- not written down: a troop bay that must reach the rear ramp is what pushes an engine into the nose.
-- Pure Lua, no engine calls. Frame as sv_form.lua: x across (centreline 0), y up (floor 0), z forward, inches.
--
-- An item: { name, size = { x, y, z }, mass, gap = clearance round it (default 1), turn = may swap x and z, and the rules:
--   mid    on the centreline (shift = that far off it)   pair   two of it, mirrored each side
--   at     0 rear .. 1 front, the wanted place along the vehicle (weighted by `pull`, default 1)
--   near   name it should sit close to   ahead / behind  name it must be ahead of / behind
--   access "rear" | "front" | "top": nothing may stand between it and that face
--   low    keep it near the floor         floor  it stands on the floor (nothing stacks it)
--   raise  its underside is at least that high (a hull gun's mount) }
TW = TW or {}
local Arrange = TW.Arrange or {}
TW.Arrange = Arrange

local abs, huge, max, min, sqrt = math.abs, math.huge, math.max, math.min, math.sqrt
local EPS = 1e-6
local NEAR_SLACK = 1.04 -- spots within this of the best are equals the seed chooses among

local function Box(x, y, z, size)
	return { min = { x = x, y = y, z = z }, max = { x = x + size.x, y = y + size.y, z = z + size.z } }
end

local function Overlap(a, b, gap, axis)
	return min(a.max[axis], b.max[axis]) - max(a.min[axis], b.min[axis]) > EPS - gap
end

local function Hits(a, b, gap)
	return Overlap(a, b, gap, "x") and Overlap(a, b, gap, "y") and Overlap(a, b, gap, "z")
end

-- Whether `other` stands in `box`'s way out through `face`.
local function Blocks(other, box, face)
	if face == "rear" then return other.min.z < box.min.z - EPS and Overlap(other, box, 0, "x") and Overlap(other, box, 0, "y") end
	if face == "front" then return other.max.z > box.max.z + EPS and Overlap(other, box, 0, "x") and Overlap(other, box, 0, "y") end
	return other.max.y > box.max.y + EPS and Overlap(other, box, 0, "x") and Overlap(other, box, 0, "z")
end

local function Allowed(state, item, boxes)
	for _, box in ipairs(boxes) do
		if box.min.y < (item.raise or 0) - EPS then return false end
		for _, placed in ipairs(state.placed) do
			if Hits(box, placed.box, max(item.gap or 1, placed.item.gap or 1)) then return false end
			if item.access and Blocks(placed.box, box, item.access) then return false end
			if placed.item.access and Blocks(box, placed.box, placed.item.access) then return false end
			local name = placed.item.name
			if item.ahead == name and box.min.z < placed.box.max.z - EPS then return false end
			if item.behind == name and box.max.z > placed.box.min.z + EPS then return false end
			if placed.item.ahead == item.name and placed.box.min.z < box.max.z - EPS then return false end
			if placed.item.behind == item.name and placed.box.max.z > box.min.z + EPS then return false end
		end
	end
	return true
end

local function Grow(b, box)
	local half = max(abs(box.min.x), abs(box.max.x))
	if not b then return { half = half, y1 = box.max.y, z0 = box.min.z, z1 = box.max.z } end
	return { half = max(b.half, half), y1 = max(b.y1, box.max.y), z0 = min(b.z0, box.min.z), z1 = max(b.z1, box.max.z) }
end

-- The envelope's cost: its faces, each weighted by what that face costs (armour asked there, and drag at the front).
local function Envelope(b, weights)
	local w, h, l = 2 * b.half, b.y1, b.z1 - b.z0
	return (weights.front + weights.rear) * w * h + 2 * weights.side * h * l + (weights.top + weights.belly) * w * l
end

local function Score(state, item, boxes)
	local b = state.bounds
	for _, box in ipairs(boxes) do b = Grow(b, box) end
	if state.maxHalf and b.half > state.maxHalf + EPS then return nil end
	if state.maxHeight and b.y1 > state.maxHeight + EPS then return nil end
	local score = Envelope(b, state.weights)
	-- past this length over width it steers, rolls or flexes badly
	if state.aspect then score = score * (1 + max(0, (b.z1 - b.z0) / (2 * b.half) - state.aspect)) end
	-- length past what the mission asks is armour and weight for nothing
	if state.long then score = score * (1 + 4 * max(0, (b.z1 - b.z0) / state.long - 1)) end
	local box = boxes[1]
	local zc, length = (box.min.z + box.max.z) / 2, max(b.z1 - b.z0, 1)
	local unit = state.unit
	if item.at then score = score + unit * (item.pull or 1) * abs((zc - b.z0) / length - item.at) end
	if item.low then score = score + unit * box.min.y / 20 end
	if item.near then
		local other = state.byName[item.near]
		if other then
			local o = other.box
			local dx, dy, dz = (box.min.x + box.max.x - o.min.x - o.max.x) / 2, (box.min.y + box.max.y - o.min.y - o.max.y) / 2, zc - (o.min.z + o.max.z) / 2
			score = score + unit * sqrt(dx * dx + dy * dy + dz * dz) / 100
		end
	end
	-- weight off the centreline rolls the vehicle
	if #boxes == 1 then score = score + unit * (item.mass or 0) * abs((box.min.x + box.max.x) / 2) / 200000 end
	return score, b
end

-- Every spot flush with a placed part (or the origin for the first), for this size.
local function Spots(state, item, size)
	local gap = item.gap or 1
	if #state.placed == 0 then
		local x = item.pair and gap / 2 or -size.x / 2 + (item.shift or 0)
		return { { x, item.raise or 0, 0 } }
	end
	local spots, seen = {}, {}
	for _, placed in ipairs(state.placed) do
		local b = placed.box
		local g = max(gap, placed.item.gap or 1)
		local xs = (item.mid and not item.pair) and { -size.x / 2 + (item.shift or 0) }
			or { -size.x / 2, b.max.x + g, b.min.x - g - size.x, b.min.x, b.max.x - size.x, gap / 2 }
		local ys = item.floor and { 0 } or item.low and { 0, b.max.y + g } or { 0, b.max.y + g, b.min.y }
		if item.raise then ys = { item.raise, max(item.raise, b.max.y + g), max(item.raise, b.min.y) } end
		local zs = { b.max.z + g, b.min.z - g - size.z, b.min.z, b.max.z - size.z }
		for _, x in ipairs(xs) do
			if not item.pair or x >= gap / 2 - EPS then
				for _, y in ipairs(ys) do
					for _, z in ipairs(zs) do
						local key = string.format("%.2f,%.2f,%.2f", x, y, z)
						if not seen[key] then seen[key], spots[#spots + 1] = true, { x, y, z } end
					end
				end
			end
		end
	end
	return spots
end

-- One packing, part by part. variant = { across, weights = steer by these instead }.
local function Greedy(items, opts, variant)
	local weights = opts.weights or { front = 1, rear = 1, side = 1, top = 1, belly = 1 }
	local state = { placed = {}, byName = {}, weights = weights, maxHalf = opts.maxHalf, maxHeight = opts.maxHeight, aspect = opts.aspect, long = opts.long, unit = 1 }
	local steer = variant.weights or weights
	for _, entry in ipairs(opts.fixed or {}) do
		local record = { item = entry.item or { name = entry.name }, box = entry.box }
		state.placed[#state.placed + 1], state.byName[record.item.name] = record, record
		state.bounds = Grow(state.bounds, entry.box)
	end
	local rand = opts.rand or function() return 0 end
	for _, item in ipairs(items) do
		if opts.yield then opts.yield() end
		-- the soft terms are worth about a tenth of the envelope, so they steer without outweighing the armour
		state.weights, state.unit = steer, state.bounds and Envelope(state.bounds, steer) / 10 or 1
		local sizes = { item.size }
		if item.turn and abs(item.size.x - item.size.z) > 1 then
			sizes[2] = { x = item.size.z, y = item.size.y, z = item.size.x }
			-- a variant that lays every turnable part crosswise, which one-at-a-time choosing would not start
			if variant.across then sizes = { item.size.z > item.size.x and sizes[2] or sizes[1] } end
		end
		local found, best = {}, huge
		for _, size in ipairs(sizes) do
			for _, spot in ipairs(Spots(state, item, size)) do
				local boxes = { Box(spot[1], spot[2], spot[3], size) }
				if item.pair then boxes[2] = Box(-spot[1] - size.x, spot[2], spot[3], size) end
				if Allowed(state, item, boxes) then
					local score = Score(state, item, boxes)
					if score then
						found[#found + 1] = { score = score, boxes = boxes }
						best = min(best, score)
					end
				end
			end
		end
		if #found == 0 then return nil, "no room for " .. item.name end
		local equals = {}
		for _, option in ipairs(found) do
			if option.score <= best * NEAR_SLACK then equals[#equals + 1] = option end
		end
		local pick = equals[math.floor(rand() * #equals) % #equals + 1]
		for index, box in ipairs(pick.boxes) do
			local record = { item = item, box = box, mirror = index == 2 }
			state.placed[#state.placed + 1] = record
			if index == 1 then state.byName[item.name] = record end
			state.bounds = Grow(state.bounds, box)
		end
	end
	local cost = Envelope(state.bounds, weights)
	if opts.long then cost = cost * (1 + 4 * max(0, (state.bounds.z1 - state.bounds.z0) / opts.long - 1)) end
	return { placed = state.placed, byName = state.byName, bounds = state.bounds, cost = cost }
end

local EVEN = { front = 1, rear = 1, side = 1, top = 1, belly = 1 }

--- Places items in order. opts = { weights = { front, rear, side, top, belly } (relative cost of each face; default 1),
--- maxHalf = widest half width allowed, maxHeight = tallest stack allowed, aspect = longest length over width before it
--- costs, long = length asked for, rand = a 0..1 source for choosing among equal spots, fixed = boxes already there
--- ({ name, box }), yield }. A few ways of packing are tried and the cheapest envelope wins.
--- Returns { placed = { { item, box, mirror } }, byName, bounds, cost } or nil and why.
function Arrange.Place(items, opts)
	opts = opts or {}
	local best, why
	for _, variant in ipairs({ {}, { across = true }, { weights = EVEN }, { across = true, weights = EVEN } }) do
		local result, reason = Greedy(items, opts, variant)
		if result and (not best or result.cost < best.cost) then best = result end
		why = why or reason
	end
	if best then return best end
	return nil, why
end
