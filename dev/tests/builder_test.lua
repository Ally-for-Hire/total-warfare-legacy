-- The new builder (sv_builder*.lua), offline: every design builds, no part meets another with the turret at any angle,
-- the front is at least what its threat asks, the crew and ammo are there, and every vital part is inside the armour.
-- Run from the addon root: luajit dev/tests/builder_test.lua
TW = {}
function Vector(x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end
function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
file = { Read = function() return nil end } -- no game track template offline
for _, f in ipairs({ "sv_toolkit", "sv_rounds_table", "sv_rounds", "sv_slabs", "sv_chassis", "sv_fit_table", "sv_fit",
	"sv_builder_need", "sv_builder_pack", "sv_builder_shell", "sv_builder" }) do
	dofile("lua/tw/" .. f .. ".lua")
end
local Settle = TW.Fit.Settle
TW.Fit.Settle = function() return {} end -- the design must be clear by itself, not after the settler has moved parts

local checks, failed = 0, 0
local function Check(ok, what)
	checks = checks + 1
	if not ok then
		failed = failed + 1
		if failed <= 12 then print("FAIL " .. what) end
	end
end

local D = TW.Slabs.ToDupe
-- The first pair that meets with everything riding the turret swung round, or nil.
local function Meets(dupe, design)
	local found = TW.Fit.Overlaps(dupe)
	if found[1] then return found[1], 0 end
	local centre = D({ x = 0, y = design.top, z = 0 })
	local seats = {}
	for _, p in ipairs(design.turret) do
		if p.role then seats[#seats + 1] = D({ x = p.seat.x, y = p.seat.y + design.top, z = p.seat.z }) end
	end
	local riders = {}
	for id, e in pairs(dupe.Entities) do
		local at = e.PhysicsObjects and e.PhysicsObjects[0]
		if at then
			local rides = e.Class == "acf_gun" or e.Class == "acf_turret_gyro" or e.Class == "acf_turret_motor"
				or (e.Class == "acf_ammo" and at.Pos.z > centre.z - 2)
			for _, q in ipairs(seats) do
				if math.abs(at.Pos.x - q.x) + math.abs(at.Pos.y - q.y) + math.abs(at.Pos.z - q.z) < 0.5 then rides = true end
			end
			if rides then riders[id] = { x = at.Pos.x, y = at.Pos.y, z = at.Pos.z, yaw = at.Angle.y or 0, at = at } end
		end
	end
	for turn = 30, 330, 30 do
		local c, s = math.cos(math.rad(turn)), math.sin(math.rad(turn))
		for _, r in pairs(riders) do
			local x, y = r.x - centre.x, r.y - centre.y
			r.at.Pos = { x = centre.x + x * c - y * s, y = centre.y + x * s + y * c, z = r.z }
			r.at.Angle = { p = 0, y = r.yaw + turn, r = 0 }
		end
		for _, pair in ipairs(TW.Fit.Overlaps(dupe)) do
			if (riders[pair.ia] == nil) ~= (riders[pair.ib] == nil) then return pair, turn end
		end
	end
end

-- Containment offline: rays from points on each vital part, 400 ways, must all cross an armour plate. A gun counts
-- behind its trunnion only (the barrel sticks out); a missile launcher fires from outside and is not counted.
local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end

-- the faces of a small convex point set as planes { n, d }: inside is dot(n, p) <= d
local function Planes(points)
	local planes = {}
	for i = 1, #points - 2 do
		for j = i + 1, #points - 1 do
			for k = j + 1, #points do
				local n = cross(sub(points[j], points[i]), sub(points[k], points[i]))
				local len = math.sqrt(dot(n, n))
				if len > 1e-6 then
					n = { n[1] / len, n[2] / len, n[3] / len }
					local d, above, below = dot(n, points[i]), false, false
					for _, p in ipairs(points) do
						local s = dot(n, p) - d
						if s > 0.01 then above = true elseif s < -0.01 then below = true end
					end
					if not (above and below) then
						if above then n, d = { -n[1], -n[2], -n[3] }, -d end
						local same = false
						for _, q in ipairs(planes) do
							if dot(q.n, n) > 0.9999 and math.abs(q.d - d) < 0.01 then same = true break end
						end
						if not same then planes[#planes + 1] = { n = n, d = d } end
					end
				end
			end
		end
	end
	return planes
end

local function Hits(planes, from, dir)
	local near, far = 0, 1e9
	for _, p in ipairs(planes) do
		local denom, dist = dot(p.n, dir), p.d - dot(p.n, from)
		if math.abs(denom) < 1e-9 then
			if dist < 0 then return false end
		else
			local t = dist / denom
			if denom < 0 then near = math.max(near, t) else far = math.min(far, t) end
			if near > far then return false end
		end
	end
	return far > near
end

local DIRS = {}
for i = 0, 399 do
	local z = 1 - (2 * i + 1) / 400
	local r, a = math.sqrt(1 - z * z), i * math.pi * (3 - math.sqrt(5))
	DIRS[#DIRS + 1] = { r * math.cos(a), r * math.sin(a), z }
end

local VITAL = { acf_ammo = true, acf_crew = true, acf_engine = true, acf_fueltank = true, acf_gearbox = true, acf_gun = true, acf_rack = true }

local function Measure(dupe)
	local armour = {}
	for _, e in pairs(dupe.Entities) do
		if e.Class == "starfall_prop" then
			local at = e.PhysicsObjects[0].Pos
			for _, convex in ipairs(e.sfmeshdata) do
				local pts = {}
				for i, q in ipairs(convex) do pts[i] = { q.x + at.x, q.y + at.y, q.z + at.z } end
				armour[#armour + 1] = Planes(pts)
			end
		end
	end
	local out = {}
	for _, e in pairs(dupe.Entities) do
		if VITAL[e.Class] then
			local at = e.PhysicsObjects[0].Pos
			-- sample points: the part's own hull corners where its shape is known, else its origin
			local samples = {}
			local convexes = TW.Fit.Convexes(e)
			if convexes then
				for _, c in ipairs(convexes) do for i = 1, #c.points, math.max(1, math.floor(#c.points / 12)) do if e.Class ~= "acf_gun" or c.points[i][2] <= at.y then samples[#samples + 1] = c.points[i] end end end
			else
				samples[1] = { at.x, at.y, at.z }
			end
			local open, total, worst = 0, 0, nil
			for _, from in ipairs(samples) do
				for _, dir in ipairs(DIRS) do
					total = total + 1
					local covered = false
					for _, planes in ipairs(armour) do
						if Hits(planes, from, dir) then covered = true break end
					end
					if not covered then open = open + 1 worst = dir end
				end
			end
			out[#out + 1] = { class = e.Class:sub(5), share = open / total, at = at, worst = worst, shaped = convexes ~= nil }
		end
	end
	return out
end

local cases = { { Class = "tank" }, { Class = "ifv" }, { Class = "apc" }, { Class = "tank", Threat = 300 },
	{ Class = "ifv", Missile = "hellfire", Threat = 600 } }
for _, recipe in ipairs(cases) do
	for tier = 0, 3 do
		for seed = 1, 6 do
			recipe.Tier, recipe.Seed = tier, seed * 977
			local label = string.format("%s t%d s%d%s", recipe.Class, tier, seed, recipe.Missile and " missile" or recipe.Threat and " hunter" or "")
			local dupe, why, design = TW.Builder.Dupe(recipe)
			Check(dupe ~= nil, label .. ": " .. tostring(why))
			if dupe then
				Check(design.mm.front > design.need.threat, label .. ": front " .. design.mm.front .. " for threat " .. tostring(design.need.threat))
				-- starfall_prop refuses a whole prop over two vertices within 0.2 of each other
				local crowded = 0
				for _, e in pairs(dupe.Entities) do
					for _, convex in ipairs(e.sfmeshdata or {}) do
						for k = 1, #convex do
							for i = 1, k - 1 do
								local a, b = convex[i], convex[k]
								if (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2 < 0.21 ^ 2 then crowded = crowded + 1 end
							end
						end
					end
				end
				Check(crowded == 0, label .. ": " .. crowded .. " armour vertex pairs closer than starfall_prop allows")
				local carried = 0 -- the main gun's rounds in every crate of its calibre
				for _, e in pairs(dupe.Entities) do
					local data = e.ACF_UserData
					if e.Class == "acf_ammo" and data.Weapon.Data.Caliber == design.need.gun.caliber then
						carried = carried + data.CrateProjectilesX * data.CrateProjectilesY * data.CrateProjectilesZ
					end
				end
				Check(carried >= design.need.spec.rounds, label .. ": carries " .. carried .. " rounds of " .. design.need.spec.rounds)
				local crew, ammo, missiles = 0, 0, 0
				for _, e in pairs(dupe.Entities) do
					if e.Class == "acf_crew" then crew = crew + 1 end
					if e.Class == "acf_ammo" then ammo = ammo + 1 end
					if e.Class == "acf_rack" then missiles = missiles + 1 end
				end
				Check(crew == #design.need.spec.crew, label .. ": crew " .. crew)
				Check(ammo > 0, label .. ": no ammo")
				Check(not recipe.Missile or missiles > 0, label .. ": no missile rack")
				-- spare budget is spent, never overspent: a design past the budget carries exactly what was asked
				if design.over then
					local asked = TW.Builder.Gun(design.need.role, design.need.kill)
					Check(design.need.gun.caliber == asked.caliber and design.mm.front <= design.need.threat * TW.Builder.MARGIN + 0.1, label .. ": bought past the budget")
				end
				for _, p in ipairs(design.turret) do
					if p.name == "missiles" then -- four Hellfire bodies as ACF draws them: 64 long, 40 wide together, 10 tall
						Check(p.z1 - p.z0 >= 64 and p.x1 - p.x0 >= 40 and p.y1 - p.y0 >= 10, label .. ": the missile crate's box is smaller than the crate")
					end
				end
				if seed <= 2 then
					for _, m in ipairs(Measure(dupe)) do
						Check(m.class == "rack" or m.share == 0, string.format("%s: %s at (%.0f,%.0f,%.0f) open on %.1f%% of rays", label, m.class, m.at.x, m.at.y, m.at.z, m.share * 100))
					end
				end
				local pair, turn = Meets(dupe, design)
				Check(not pair, pair and string.format("%s: %s meets %s by %.1f at %d deg", label, pair.a, pair.b, pair.depth, turn) or label)
			end
		end
	end
end
TW.Fit.Settle = Settle
print(string.format("builder: %d checks, %d FAIL", checks, failed))
os.exit(failed == 0 and 0 or 1)
