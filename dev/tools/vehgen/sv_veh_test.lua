-- General vehicle design, step 4: the tests an engineer would run. Geometry (nothing clips, floats or hangs over; the
-- turret turns; the gun depresses) and physics (ground pressure, steering, balance, power, width). Pure Lua.
TW = TW or {}
local Test = TW.VehTest or {}
TW.VehTest = Test

local abs, cos, max, min, pi, rad, sin, sqrt, tan = math.abs, math.cos, math.max, math.min, math.pi, math.rad, math.sin,
	math.sqrt, math.tan

local TOL = 0.015
-- parts that are built into each other on purpose
local MOUNTED = { ["barrel root|mantlet"] = true, ["barrel|mantlet"] = true, ["coaxial gun|mantlet"] = true, ["coaxial gun|turret"] = true, ["radiator grille|sponson"] = true }

local function Clips(g, out)
	for _, name in ipairs(g.broken) do out[#out + 1] = "views: " .. name .. " has no solid that fits its slices" end
	for _, name in ipairs(g.disagree) do out[#out + 1] = "views disagree: " .. name end
	local seen = {}
	for i = 1, #g.solids do
		local a = g.solids[i]
		for j = i + 1, #g.solids do
			local b = g.solids[j]
			local pa, pb = a.part.name, b.part.name
			if pa ~= pb and a.part.kind ~= "belt" and b.part.kind ~= "belt" then
				local key = pa < pb and pa .. "|" .. pb or pb .. "|" .. pa
				if not seen[key] and not MOUNTED[key] then
					local depth = TW.VehSolid.Depth(a, b, TOL)
					if depth > TOL then
						seen[key] = true
						out[#out + 1] = string.format("clip: %s into %s by %.0f cm", pa, pb, depth * 100)
					end
				end
			end
		end
	end
end

-- every single solid must be joined to the hull through solids that touch it (within 2 cm)
local TOUCH = 0.02
local function Floating(g, out)
	local held, queue = {}, {}
	for i, s in ipairs(g.solids) do
		if s.part.name == "lower hull" then held[i] = true queue[#queue + 1] = i end
	end
	local head = 1
	while head <= #queue do
		local a = g.solids[queue[head]]
		head = head + 1
		for j, b in ipairs(g.solids) do
			if not held[j] and TW.VehSolid.Depth(a, b, -TOUCH) > -TOUCH then held[j] = true queue[#queue + 1] = j end
		end
	end
	local loose, order = {}, {}
	for i, s in ipairs(g.solids) do
		local name = s.part.name
		if not held[i] then
			if not loose[name] then order[#order + 1] = name end
			loose[name] = (loose[name] or 0) + 1
		end
	end
	for _, name in ipairs(order) do out[#out + 1] = string.format("floating: %s (%d pieces)", name, loose[name]) end
end

--- Every failure as a line of text; empty means it passed.
function Test.Run(d, g)
	local out, req, t = {}, d.req, g.turret
	Clips(g, out)
	Floating(g, out)
	-- nothing on the deck may stand in the turret's swing
	local floorY = d.manned and t.base or t.trunnionY - 0.06
	for _, p in ipairs(g.parts) do
		if p.on == "sponson" and p.name ~= "turret ring" and p.name ~= "radio antenna" then
			local z0, z1, y1 = math.huge, -math.huge, -math.huge
			for _, q in ipairs(p.side) do z0, z1, y1 = min(z0, q[1]), max(z1, q[1]), max(y1, q[2]) end
			local near = max(0, z0 - t.ringZ, t.ringZ - z1)
			if y1 > floorY + TOL and near < g.sweep then out[#out + 1] = "swing: " .. p.name .. " is hit by the turret" end
			if z0 < -0.08 or z1 > g.length + 0.08 then out[#out + 1] = "overhang: " .. p.name end
		end
	end
	-- the gun at full depression over the nose
	local dep = rad(req.depression)
	local function Barrel(z) return t.trunnionY - (z - t.trunnionZ) * tan(dep) - d.gun.cal * 0.72 end
	local roofAt = { { g.glacisZ, g.roof }, { g.length, g.noseY } }
	for _, p in ipairs(roofAt) do
		if p[1] > t.front and Barrel(p[1]) < p[2] - TOL then out[#out + 1] = string.format("depression: the barrel strikes the hull before -%d degrees", req.depression) break end
	end
	-- balance: the weight over the running gear
	local wheels, n = 0, 0
	for _, p in ipairs(g.parts) do
		if p.name:match("wheel %d") then wheels, n = wheels + p.round[1], n + 1 end
	end
	local cg = TW.VehSide.CG(g)
	g.cg = cg
	if abs(cg - wheels / n) > 0.14 * g.contact then out[#out + 1] = string.format("balance: centre of gravity %.2f m off the middle of the wheels", cg - wheels / n) end
	if g.tracked then
		g.pressure = g.mass * 9.81 / (2 * g.contact * g.trackWidth)
		if g.pressure > (req.groundPressure or 90) * 1.05 then out[#out + 1] = string.format("ground pressure %.0f kPa", g.pressure) end
		if g.contact / g.tread > 1.9 then out[#out + 1] = string.format("steering: track length %.2f times the tread", g.contact / g.tread) end
	else
		g.load = g.mass / (2 * g.axles)
		if g.load > 4.8 then out[#out + 1] = string.format("tyres: %.1f t on each", g.load) end
	end
	if g.width > req.maxWidth + TOL then out[#out + 1] = "too wide to transport" end
	if req.maxMass and g.mass > req.maxMass then out[#out + 1] = string.format("over weight: %.0f t of %d", g.mass, req.maxMass) end
	return out
end

--- The whole design, drawn and tested until its parts agree: a failure changes a requirement the others can feel, and
--- everything is sized, drawn and tested again. Returns d, g, remaining faults and what was traded on the way.
function Test.Converge(req)
	local now, trades = {}, {}
	for k, v in pairs(req) do now[k] = v end
	local d, g, faults
	for _ = 1, 8 do
		d = TW.VehNeed.Decide(now)
		g = TW.VehForm.Widen(d, TW.VehSide.Draw(d))
		faults = Test.Run(d, g)
		local changed = false
		if now.maxMass and g.mass > now.maxMass then
			now.armourScale = (now.armourScale or 1) * max(0.85, now.maxMass / g.mass)
			trades[#trades + 1] = string.format("armour down to %.0f%% to come under %d t", now.armourScale * 100, now.maxMass)
			changed = true
		end
		if g.tracked and g.pressure > (now.groundPressure or 90) * 1.05 and g.trackWidth >= 0.65 then
			now.armourScale = (now.armourScale or 1) * 0.93
			trades[#trades + 1] = string.format("armour down to %.0f%%: the widest track still gave %.0f kPa", now.armourScale * 100, g.pressure)
			changed = true
		end
		if not changed then break end
	end
	return d, g, faults, trades
end
