-- Hull contact (lua/tw/sv_contact.lua): boxes that overlap are pushed apart by momentum, boxes apart are left alone.
return function(check, root)
	TW = TW or {}
	local add = hook.Add
	hook.Add = function() end
	dofile(root .. "lua/tw/sv_contact.lua")
	hook.Add = add
	local c = TW.Contact
	local function Check(name, ok) check(ok, "contact: " .. name) end
	local function Tank(x, y, yaw, vx, vy, mass)
		local m = mass or 30000
		return { x = x, y = y, z = 0, fx = math.cos(math.rad(yaw)), fy = math.sin(math.rad(yaw)), hl = 130, hw = 65, hz = 40,
			vx = vx or 0, vy = vy or 0, w = 0, im = 1 / m, ii = 12 / (m * 4 * (130 * 130 + 65 * 65)) }
	end
	Check("side by side with a gap: nothing", c.Solve(Tank(0, 0, 0), Tank(0, 131, 0)) == nil)
	Check("nose to tail with a gap: nothing", c.Solve(Tank(0, 0, 0), Tank(261, 0, 0)) == nil)
	local over = Tank(0, 0, 0); over.z = 200
	Check("one on a bridge above: nothing", c.Solve(over, Tank(0, 0, 0)) == nil)
	local a, b = Tank(0, 0, 0, 200, 0), Tank(250, 0, 180, -200, 0)
	local ax, ay, aw, bx, by, bw = c.Solve(a, b)
	Check("head on: both stopped and pushed apart", ax and a.vx + ax <= 0 and b.vx + bx >= 0)
	Check("head on: momentum conserved", ax and math.abs(ax + bx) < 1e-6 and math.abs(ay + by) < 1e-6)
	Check("head on, centred: no spin", ax and math.abs(aw) < 1e-9 and math.abs(bw) < 1e-9)
	ax, ay, aw, bx = c.Solve(Tank(0, 0, 0, 200, 0), Tank(250, 0, 0, 0, 0, 10000))
	Check("heavy into light: the light one moves more", ax and bx > -ax * 2.9)
	ax, ay, aw, bx, by, bw = c.Solve(Tank(0, 0, 0, 200, 0), Tank(250, 100, 0))
	Check("off centre hit spins both", ax and aw ~= 0 and bw ~= 0)
	Check("already parting fast: nothing", c.Solve(Tank(0, 0, 0, -300, 0), Tank(250, 0, 0, 300, 0)) == nil)
	local wall = Tank(250, 0, 0); wall.im, wall.ii = 0, 0
	ax, ay, aw, bx, by, bw = c.Solve(Tank(0, 0, 0, 200, 0), wall)
	Check("a frozen hull does not move, the mover stops", ax and bx == 0 and by == 0 and bw == 0 and 200 + ax <= 0)
	ax = c.Solve(Tank(0, 0, 0), Tank(0, 0, 90))
	Check("crossed hulls still part", ax ~= nil)
	-- run on: a driver pushing at 150 u/s into a parked hull never ends up through it
	local p, q = Tank(0, 0, 0), Tank(300, 0, 0)
	local deepest = 0
	for _ = 1, 400 do
		p.vx = p.vx + (150 - p.vx) * 0.05
		local nx, ny, depth = c.Overlap(p, q)
		if nx then deepest = math.max(deepest, depth) end
		local dax, day, daw, dbx, dby, dbw = c.Solve(p, q)
		if dax then
			p.vx, p.vy, p.w = p.vx + dax, p.vy + day, p.w + daw
			q.vx, q.vy, q.w = q.vx + dbx, q.vy + dby, q.w + dbw
		end
		for _, t in ipairs({ p, q }) do t.x, t.y = t.x + t.vx / 66, t.y + t.vy / 66 end
	end
	Check("a pushing driver shoves the parked hull, never through it", deepest < 15 and p.x < q.x - 240)

	-- Nothing the physics solver cannot digest reaches it: a NaN or infinite impulse is dropped, a runaway one is bounded
	check(c.Bounded and c.Bounded(0 / 0, 0, 0) == nil and c.Bounded(0, math.huge, 0) == nil and c.Bounded(0, 0, -math.huge) == nil,
		"contact: a NaN or infinite impulse is dropped")
	local bx, by, bw
	if c.Bounded then bx, by, bw = c.Bounded(90000, 0, 99) end
	check(bx and by == 0 and math.abs(bx) <= c.DV_MAX + 1e-6 and bw == c.DW_MAX, "contact: a runaway impulse is bounded, keeping its direction")
	local sx, sy, sw
	if c.Bounded then sx, sy, sw = c.Bounded(30, -40, 0.5) end
	check(sx == 30 and sy == -40 and sw == 0.5, "contact: a sane impulse passes unchanged")
	-- Entity:GetChildren need not start at 1: a hull whose armour sits at other keys is still measured whole
	local vector = Vector
	local function Part(class, lo, hi, x, kids)
		return { GetClass = function() return class end, OBBMins = function() return lo end, OBBMaxs = function() return hi end,
			GetChildren = function() return kids or {} end, LocalToWorld = function(_, v) return { x = v.x + x, y = v.y, z = v.z } end,
			WorldToLocal = function(_, v) return v end }
	end
	Vector = function(x, y, z) return { x = x, y = y, z = z } end
	local slab = Part("starfall_prop", Vector(-20, -60, 0), Vector(20, 60, 40), 100)
	local turret = Part("starfall_prop", Vector(-20, -60, 0), Vector(20, 60, 40), 300)
	local plate = Part("acf_baseplate", Vector(-90, -40, -1), Vector(90, 40, 1), 0,
		{ [0] = slab, [5] = Part("acf_turret", Vector(0, 0, 0), Vector(0, 0, 0), 0, { turret }) })
	local hull = c.Measure and c.Measure(plate)
	check(hull and hull.hl == 105 and hull.hw == 60, "contact: armour under any child key is measured, the turret's is not")
	Vector = vector
end
