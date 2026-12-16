-- The skin solved around the contents. A shot may arrive from anywhere inside the protected arc, so a face needs
-- thickness only in proportion to how squarely such a shot can strike it. Cheek angle and slope are searched; the
-- lightest skin that keeps to the limits wins.
local Armour = {}
local Geom = dofile("dev/tools/vehsolve/geom.lua")

local abs, cos, max, min, rad, sin = math.abs, math.cos, math.max, math.min, math.rad, math.sin

-- thick: metres of this material per metre of steel protection; heavy: tonnes per m3; slope: steepest it can be made;
-- deflect: how much more it stops when struck at an angle than its path length alone. A shot is turned aside and layered
-- armour only works its layers when crossed obliquely, so a face square to the threat is the dearest armour there is.
-- Making it costs, in tonnes of armour a designer would trade for it: plate per face, joint per metre where two faces
-- meet at a right angle, and bevel the share more for every 45 degrees away from square. Nothing is free.
Armour.MEANS = {
	{ id = "cast steel", thick = 1.18, heavy = 7.8, slope = 40, deflect = 0.5, round = true, cost = 0, plate = 0.2, joint = 0.05, bevel = 0.2,
		cheeks = { 25, 35 }, slopes = { 30, 40 }, only = true },
	{ id = "welded steel plate", thick = 1.0, heavy = 7.8, slope = 55, deflect = 0.45, cost = 0.15, plate = 0.12, joint = 0.08, bevel = 0.6 },
	{ id = "layered composite", thick = 1.45, heavy = 3.1, slope = 30, deflect = 0.35, cost = 0.7, plate = 0.2, joint = 0.12, bevel = 1.2 },
	-- what a factory that has them can build. cheeks, slopes: the only angles its method makes
	{ id = "angled composite array", thick = 1.45, heavy = 3.1, slope = 15, deflect = 0.35, cost = 0.8, plate = 0.2, joint = 0.12, bevel = 0.5,
		cheeks = { 50, 60 }, slopes = { 0, 10 }, only = true },
	{ id = "flat composite modules", thick = 1.45, heavy = 3.1, slope = 0, deflect = 0.35, cost = 0.7, plate = 0.15, joint = 0.08, bevel = 1.5,
		cheeks = { 0, 20 }, slopes = { 0 }, only = true },
	{ id = "shallow wedge modules", thick = 1.45, heavy = 3.1, slope = 60, deflect = 0.45, cost = 0.8, plate = 0.2, joint = 0.12, bevel = 0.8,
		cheeks = { 40, 50 }, slopes = { 55, 60 }, only = true },
}

local function Face(boxes, az, up, thick, kind)
	local a, u = rad(az), rad(up)
	local n = { sin(a) * cos(u), sin(u), cos(a) * cos(u) }
	return { n = n, h = Geom.Reach(boxes, n) + thick, t = thick, az = az, up = up, kind = kind }
end

-- plate thickness a face at azimuth az and slope up needs against horizontal shots within the arc
local function Needed(req, means, az, up)
	local off = max(0, abs(az) - req.arc / 2)
	local square = off >= 90 and 0 or cos(rad(off)) * cos(rad(up))
	return max(req.skin, req.front * means.thick * square / (1 + means.deflect * math.sqrt(max(0, 1 - square * square))))
end

local function Planes(boxes, req, means, cheek, slope, lean)
	local planes = {}
	local function Add(az, up, thick, kind)
		planes[#planes + 1] = Face(boxes, az, up, thick or Needed(req, means, az, up), kind)
	end
	Add(0, slope, nil, "front")
	for _, s in ipairs({ 1, -1 }) do
		if cheek > 0 then Add(s * cheek, slope, nil, "front") end
		if means.round and cheek > 0 then
			Add(s * (cheek + 22), slope * 0.7, nil, "front")
			Add(s * (cheek + 44), slope * 0.5, nil, "side")
		end
		Add(s * 90, lean, nil, "side")
		if not req.back then Add(s * 150, 0, nil, "rear") end
	end
	-- a core with something built on behind ends in one flat wall where that begins
	if req.back then planes[#planes + 1] = { n = { 0, 0, -1 }, h = -req.back, t = req.skin, kind = "rear" }
	else Add(180, 0, nil, "rear") end
	-- a casting has no edge between side and roof: the crown rounds over all the way about
	if means.round then
		for az = -150, 150, 30 do Add(az, 62, req.skin * 2, "side") end
	end
	planes[#planes + 1] = Face(boxes, 0, 90, req.skin, "roof")
	planes[#planes + 1] = { n = { 0, -1, 0 }, h = 0, t = 0, kind = "ring" }
	return planes
end

-- what a body weighs and what it takes to make: { mass, fab }
local function Price(body, req, means)
	local mass, fab = 0, 0
	local faces = body.faces
	for i, f in ipairs(faces) do
		local t = f.plane.t
		mass = mass + f.area * t * (t > req.skin and means.heavy or 7.8)
		if f.plane.kind ~= "ring" then fab = fab + means.plate end
		for j = i + 1, #faces do
			local g = faces[j]
			local shared = {}
			for _, p in ipairs(f.loop) do
				for _, q in ipairs(g.loop) do
					if p == q then shared[#shared + 1] = p end
				end
			end
			if #shared == 2 and f.plane.kind ~= "ring" and g.plane.kind ~= "ring" then
				local a, b = shared[1], shared[2]
				local long = math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
				local turn = math.deg(math.acos(max(-1, min(1, Geom.Dot(f.plane.n, g.plane.n)))))
				fab = fab + long * means.joint * (1 + means.bevel * abs(turn - 90) / 45)
			end
		end
	end
	-- a rich country minds the workshop hours less than a poor one
	return mass, fab * (1.4 - 0.8 * req.money)
end
Armour.Price = Price

-- does something still close the front: a face looking straight ahead, or one angled to each side?
local function Closed(planes)
	local ahead, left, right = false, false, false
	for _, p in ipairs(planes) do
		if p.n[3] > 0.05 then
			if abs(p.n[1]) < 0.01 then ahead = true elseif p.n[1] > 0 then right = true else left = true end
		end
	end
	return ahead or (left and right)
end

--- Takes away every sloped face that costs more to make than the weight it saves. The body only grows, so the contents
--- still fit. Returns the planes, their mass and their making.
function Armour.Simplify(planes, req, means)
	local body = Geom.Body(planes)
	if not body then return nil end
	local mass, fab = Price(body, req, means)
	-- a factory's method keeps its own angles: they are why the factory is set up that way
	local again = not means.only
	while again do
		again = false
		for i, p in ipairs(planes) do
			if p.kind == "front" then
				local rest = {}
				for j, q in ipairs(planes) do if j ~= i then rest[#rest + 1] = q end end
				local grown = Closed(rest) and Geom.Body(rest)
				if grown then
					local m, f = Price(grown, req, means)
					local long = -9
					for _, v in ipairs(grown.v) do long = max(long, v[3]) end
					if long <= req.nose and m + f < mass + fab then
						planes, body, mass, fab, again = rest, grown, m, f, true
						break
					end
				end
			end
		end
	end
	return planes, mass, fab, body
end

--- The cheapest skin (weight plus making) round the boxes that stand above the ring:
--- { planes, body, mass, fab, frontal, cheek, slope }. box is what a plain right-angled shell would have cost.
function Armour.Solve(boxes, req, means)
	local up = {}
	for _, b in ipairs(boxes) do
		if b[4] > 0.02 then up[#up + 1] = { b[1], b[2], max(0, b[3]), b[4], b[5], b[6] } end
	end
	local best, square
	local function Try(cheek, slope, lean)
		local planes, mass, fab, body = Armour.Simplify(Planes(up, req, means, cheek, slope, lean), req, means)
		if not planes then return end
		local long, wide, high = -9, 0, 0
		for _, p in ipairs(body.v) do long, wide, high = max(long, p[3]), max(wide, abs(p[1])), max(high, p[2]) end
		-- the nose may not reach over the driver, nor the turret hang past the tracks
		if long > req.nose or wide > req.half then return end
		local found = { planes = planes, body = body, mass = mass, fab = fab, cheek = cheek, slope = slope, lean = lean,
			long = long, wide = wide, high = high, frontal = 2 * wide * high * 0.85 }
		if cheek == 0 and slope == 0 and lean == 0 then square = found end
		if not best or mass + fab < best.mass + best.fab then best = found end
	end
	Try(0, 0, 0)
	if means.only then best = nil end -- its method cannot make the plain box; the box is only the yardstick
	local slopes = means.slopes
	if not slopes then
		slopes = { 0 }
		-- a lean of a few degrees buys nothing and only muddies the lines: upright, or properly leaned
		for slope = 20, means.slope, 5 do slopes[#slopes + 1] = slope end
	end
	for _, cheek in ipairs(means.cheeks or { 0, 20, 30, 40, 50, 60 }) do
		for _, slope in ipairs(slopes) do
			for _, lean in ipairs(req.lean and { req.lean } or { 0, 20 }) do Try(cheek, slope, lean) end
		end
	end
	if best then best.box = square and square.mass + square.fab end
	return best
end

return Armour
