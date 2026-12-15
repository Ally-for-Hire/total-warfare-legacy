-- The gun has to move through a hole in the most important armour on the vehicle. The further the pivot sits behind
-- that hole, the taller the hole. The mantlet closes it: a block carried on the gun, rectangular from the front because
-- it tips about a level axle, so only straight parallel sides stay shut against the cheeks. Its side profile is where
-- designers differ: corners that would strike the hull roof or turret roof as it tips have to come off, a long sloped
-- top turns shot from above, and a cast one can be a round drum.
local Mantlet = {}

local abs, cos, max, min, rad, sin, sqrt = math.abs, math.cos, math.max, math.min, math.rad, math.sin, math.sqrt

Mantlet.ELEVATION = 18
local BARREL = 0.115 -- radius of the sleeve that passes the opening
local OVERLAP = 0.06
local BURIED = 0.3 -- how far it reaches back behind the wall it closes
local WIDER = 1.5 -- owner: at least 1.5 times as wide as the gun it carries

-- two real widths: just covering the gun, or wide enough to carry the coaxial gun too. soft: m2 left weaker than the front
local WIDTHS = {
	{ wide = function(gun) return WIDER * 2 * gun.half end, soft = 0.015 },
	{ coax = true, wide = function(gun) return 2 * (gun.half + 0.25) end, soft = 0 },
}

-- The side profiles, as points (z, y) running along the bottom, up the face and back along the top. g holds the block's
-- limits: back, wall, face, bottom, top, ty (axle), and the clearance the corners must keep (low, high, lowZ, highZ).
-- proud: how far each kind stands ahead of the wall, which is most of what tells them apart. turns: how much of the shot
-- coming from above its top sheds instead of taking square.
local PROFILES = {
	-- the plain slab, cut short where a corner would strike: cheapest, as long as it still reaches across the opening
	{ id = "flat slab", proud = 0.18, turns = 0, points = function(g)
		local low, high = max(g.bottom, g.low), min(g.top, g.high)
		return { { g.back, low }, { g.face, low }, { g.face, high }, { g.back, high } }
	end },
	-- only the corners that would strike are taken off
	{ id = "block with clearance chamfers", proud = 0.36, turns = 0.3, points = function(g)
		local p = { { g.back, g.bottom } }
		local function Add(z, y) p[#p + 1] = { z, y } end
		if g.low > g.bottom then Add(g.lowZ, g.bottom) Add(g.face, min(g.low, g.ty - 0.17)) else Add(g.face, g.bottom) end
		if g.high < g.top then Add(g.face, max(g.high, g.ty + 0.17)) Add(g.highZ, g.top) else Add(g.face, g.top) end
		Add(g.back, g.top)
		return p
	end },
	-- a long sloped top down to a short nose round the barrel, and a deep cut underneath
	{ id = "long wedge", proud = 0.68, turns = 1, points = function(g)
		return { { g.back, g.bottom }, { g.wall, g.bottom }, { g.face, max(g.bottom + 0.05, g.ty - 0.17) },
			{ g.face, min(g.top - 0.05, g.ty + 0.17) }, { g.back + 0.12, g.top }, { g.back, g.top } }
	end },
	-- a drum over the barrel, which sheds shot from above, with a flat chin below so shot is not turned into the hull roof
	{ id = "cast round, with a chin", proud = 0.45, turns = 0.6, cast = true, points = function(g)
		local p = { { g.back, g.bottom }, { min(g.lowZ, g.face - 0.1), g.bottom }, { g.face, max(g.bottom + 0.05, g.low) }, { g.face, g.ty } }
		local high = g.top - g.ty
		local deep = min(high, g.face - g.wall)
		for _, a in ipairs({ 30, 60, 90 }) do
			p[#p + 1] = { g.face - deep + deep * cos(rad(a)), g.ty + high * sin(rad(a)) }
		end
		p[#p + 1] = { g.back, g.top }
		return p
	end },
}

-- area and fore-and-aft centre of a side profile
local function Area(p)
	local a, cz = 0, 0
	for i = 1, #p do
		local q, r = p[i], p[i % #p + 1]
		local c = q[1] * r[2] - r[1] * q[2]
		a, cz = a + c, cz + (q[1] + r[1]) * c
	end
	return a / 2, cz / (3 * a)
end

-- how far forward the profile reaches at height y
local function Reach(p, y)
	local z = -9
	for i = 1, #p do
		local q, r = p[i], p[i % #p + 1]
		if abs(r[2] - q[2]) > 1e-6 and (y - q[2]) * (y - r[2]) <= 0 then z = max(z, q[1] + (r[1] - q[1]) * (y - q[2]) / (r[2] - q[2])) end
	end
	return z
end

--- front: where the solved face stands at gun height. Returns the mantlet this designer would choose:
--- { id, shape, wide, coax, wall, reach (pivot to nose), lo, hi (opening), high, top, bottom, thick, mass, cost }
function Mantlet.Design(problem, means, skin, front, roof, ty, zt)
	local gun = problem.gunData
	local e, d = rad(Mantlet.ELEVATION), rad(problem.depression)
	local wall = front - 0.1
	local setback = wall - zt
	local lo, hi = ty - setback * math.tan(d) - BARREL, ty + setback * math.tan(e) + BARREL
	local function Limits(proud)
		local g = { zt = zt, ty = ty, wall = wall, face = wall + proud, back = wall - BURIED }
		g.bottom, g.top = max(0.03, lo - OVERLAP), min(roof - 0.02, hi + OVERLAP)
		-- where the corners would strike: the hull roof when the gun is down, the sights on the roof when it is up
		local reach = g.face - zt
		g.low = ty + (0.04 - ty + reach * sin(d)) / cos(d)
		g.high = ty + (roof + 0.12 - ty - reach * sin(e)) / cos(e)
		g.lowZ = max(wall, min(g.face, zt + (ty + (g.bottom - ty) * cos(d) - 0.04) / sin(d)))
		g.highZ = max(wall, min(g.face, zt + (roof + 0.12 - ty - (g.top - ty) * cos(e)) / sin(e)))
		return g
	end
	local thick = problem.front * means.thick * 0.8
	local best
	for _, width in ipairs(WIDTHS) do
		for _, profile in ipairs(PROFILES) do
			local g = Limits(profile.proud)
			do
				local shape = profile.points(g)
				local area, centre = Area(shape)
				local wide = width.wide(gun)
				-- a cast one is solid steel whatever the turret is made of, but comes out of one mould
				local mass = area * wide * (profile.cast and 7.8 * 1.18 or means.heavy) -- cast steel needs 18% more of itself
				-- every face past the plain slab's three is cut, bevelled and welded
				local making = profile.cast and 0.4 or (#shape - 1) * means.plate * 2 + (#shape - 4) * wide * means.joint * means.bevel * 4
				-- a profile thinned over the opening leaves it weaker there
				local soft = width.soft
				for i = 0, 8 do
					local y = lo + (hi - lo) * i / 8
					soft = soft + wide * (hi - lo) / 9 * max(0, 1 - (Reach(shape, y) - g.back) / thick)
				end
				-- weight ahead of the axle is held by the elevating drive, and a cheap drive minds it most
				local cost = mass * (1 + (0.3 + 1 - problem.money) * max(0, centre - zt)) + making * (1.4 - 0.8 * problem.money)
					+ soft / skin.frontal * skin.mass * (0.5 + 2 * problem.people)
					+ 4 * problem.above * (1 - profile.turns) -- shot from above taken square
				if not best or cost < best.cost then
					best = { id = profile.id .. (width.coax and ", coaxial gun in it" or ""), shape = shape, coax = width.coax,
						wide = wide, wall = wall, reach = g.face - zt, lo = lo, hi = hi, high = hi - lo, top = g.top, bottom = g.bottom,
						thick = thick, mass = mass, cost = cost }
				end
			end
		end
	end
	return best
end

--- The block's planes: its side profile carried straight across.
function Mantlet.Shield(m)
	local function P(nx, ny, nz, h) return { n = { nx, ny, nz }, h = h } end
	local planes = { P(1, 0, 0, m.wide / 2), P(-1, 0, 0, m.wide / 2) }
	for i, q in ipairs(m.shape) do
		local r = m.shape[i % #m.shape + 1]
		local dz, dy = r[1] - q[1], r[2] - q[2]
		local long = sqrt(dz * dz + dy * dy)
		if long > 1e-4 then planes[#planes + 1] = P(0, -dz / long, dy / long, (-dz * q[2] + dy * q[1]) / long) end
	end
	return planes
end

--- The side cut through the gun, as outlines in (z, y) for the drawing. face(y) is where the turret face stands.
function Mantlet.Section(m, face, ty, zt, roof, gun)
	local out = {}
	local function Poly(kind, pts) out[#out + 1] = { kind = kind, pts = pts } end
	local inner = m.wall - m.thick / 0.8
	Poly("shell", { { zt - gun.back - 0.4, 0 }, { face(0), 0 }, { face(roof), roof }, { zt - gun.back - 0.4, roof } })
	local function Wall(y0, y1)
		if y1 - y0 > 0.01 then
			Poly("armour", { { inner, y0 }, { min(m.wall, face(y0)), y0 }, { min(m.wall, face(y1)), y1 }, { inner, y1 } })
		end
	end
	Wall(0, max(0, m.lo))
	Wall(min(roof, m.hi), roof)
	Poly("mantlet", m.shape)
	for _, pose in ipairs({ { "level", 0 }, { "up", Mantlet.ELEVATION }, { "down", -m.down } }) do
		local s, c = sin(rad(pose[2])), cos(rad(pose[2]))
		local function At(along, off) return { zt + along * c - off * s, ty + along * s + off * c } end
		Poly(pose[1], { At(-gun.back, -0.23), At(0.1, -0.23), At(0.1, -BARREL), At(m.reach + 0.5, -BARREL), At(m.reach + 0.5, BARREL),
			At(0.1, BARREL), At(0.1, 0.23), At(-gun.back, 0.23) })
	end
	Poly("pivot", { { zt, ty } })
	return out
end

return Mantlet
