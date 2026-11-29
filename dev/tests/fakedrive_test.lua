-- Faked drive model (sv_fakedrive.lua): limits from the parts, and one drive step that hugs the ground.
return function(check, root)
	dofile(root .. "lua/pb/sv_fakedrive.lua")
	local fd = PB.FakeDrive
	local KMH = 3.6 / 39.37
	local tank = fd.Model(450, 30000, true, 150, 70)
	check(tank.Vmax * KMH > 45 and tank.Vmax * KMH < 70, "fake drive: a 450 kW 30 t tank tops out at a tank's speed (got " .. math.floor(tank.Vmax * KMH) .. " km/h)")
	check(fd.Model(450, 60000, true).Vmax < tank.Vmax, "fake drive: twice the mass, slower")
	check(fd.Model(900, 30000, true).Vmax > tank.Vmax, "fake drive: twice the power, faster")
	check(fd.Model(5, 30000, true).Vmax * KMH >= 9 - 1e-6, "fake drive: never slower than the floor (a crawler still moves)")
	check(fd.Accel(tank, 50, 0) > fd.Accel(tank, 500, 0), "fake drive: acceleration fades with speed")
	check(fd.Accel(tank, 100, math.rad(15)) < fd.Accel(tank, 100, 0), "fake drive: less acceleration uphill")
	check(tank.ClimbDeg > 15 and tank.ClimbDeg < 40, "fake drive: climbs a hill a tank could (got " .. math.floor(tank.ClimbDeg) .. " deg)")
	-- Flat ground, full throttle for 20 s: near top speed, on the ground, level.
	local flat = function() return 0 end
	local s = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	for _ = 1, 300 do fd.Step(tank, s, { Throttle = 1, Steer = 0 }, 1 / 15, flat) end
	check(s.V > 0.75 * tank.Vmax and s.V < tank.Vmax and s.Z == 0 and math.abs(s.P) < 0.5, "fake drive: 20 s of full throttle on flat ground nears top speed like a heavy tank (power fades near it), level")
	check(s.X > 0 and math.abs(s.Y) < 1, "fake drive: drives where it points")
	-- A 10 degree hill: pitch follows it (nose up), speed lower than on the flat.
	local hill = function(x) return math.max(0, x) * math.tan(math.rad(10)) end
	local h = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	for _ = 1, 300 do fd.Step(tank, h, { Throttle = 1, Steer = 0 }, 1 / 15, hill) end
	check(h.P > 7 and h.P < 14 and h.V < s.V, "fake drive: the hull pitches up a hill and climbs it slower (pitch " .. math.floor(h.P) .. ")")
	-- A wall of slope: steeper than it can climb, it stops.
	local cliff = function(x) return math.max(0, x) * math.tan(math.rad(60)) end
	local k = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 200 }
	for _ = 1, 60 do fd.Step(tank, k, { Throttle = 1, Steer = 0 }, 1 / 15, cliff) end
	check(k.V < 1, "fake drive: a slope steeper than its climb limit stops it")
	-- No ground found ahead (the trace started inside a hill and went through its displacement), or a floor far below
	-- the map's surface: the move is refused, the hull stops where it stood instead of driving under the map.
	local lost = function(x) if x > 100 then return nil end return 0 end
	local m = { X = 90, Y = 0, Z = 0, Yaw = 0, V = 300 }
	local _, _, _, blocked = fd.Step(tank, m, { Throttle = 1, Steer = 0 }, 1 / 15, lost)
	check(blocked and m.X == 90 and m.Z == 0 and m.V == 0, "fake drive: no ground where it would go, it stops (does not drive on at its old height)")
	local pit = function(x) if x > 100 then return -2000 end return 0 end
	m.V = 300
	_, _, _, blocked = fd.Step(tank, m, { Throttle = 1, Steer = 0 }, 1 / 15, pit)
	check(blocked and m.Z == 0, "fake drive: a floor far below (under the terrain) is not driven onto")
	-- Turning: tracks pivot standing still; wheels cannot turn without moving.
	local p = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	fd.Step(tank, p, { Throttle = 0, Steer = 1 }, 1, flat)
	check(p.Yaw > 10 and p.Yaw < 50 and math.abs(p.X) < 1, "fake drive: a tracked hull pivots in place")
	local car = fd.Model(200, 8000, false, 120, 60)
	local q = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	fd.Step(car, q, { Throttle = 0, Steer = 1 }, 1, flat)
	check(q.Yaw == 0, "fake drive: wheels do not turn standing still")
	-- Learned driving pulls the prior toward what the dupe really did.
	local l = fd.Model(450, 30000, true, 150, 70, { Vmax = 300, Yaw = 20 })
	check(math.abs(l.Vmax - (0.3 * tank.Vmax + 0.7 * 300)) < 1e-6, "fake drive: a measured top speed outweighs the prior")

	-- Physics LOD (pb_fake_drive 2): a vehicle no human can see is moved by PB; one somebody can see is on physics.
	check(fd.WantFake(0, nil, 100) == false and fd.WantFake(1, 99.9, 100) == true, "fake drive LOD: mode 0 never, mode 1 always")
	check(fd.WantFake(2, 99, 100) == false and fd.WantFake(2, 90, 100) == true and fd.WantFake(2, nil, 100) == false,
		"fake drive LOD: mode 2 fakes only after a few seconds unseen (never before the first look)")
	local function V3(x, y, z) return { x = x, y = y, z = z } end
	local wall = false
	local savedPlayer, savedUtil = player, util
	local eye, aim = V3(0, 0, 64), V3(1, 0, 0)
	local alive = true
	local human = { Alive = function() return alive end, EyePos = function() return eye end, GetAimVector = function() return aim end }
	player = { GetHumans = function() return { human } end }
	util = { TraceLine = function(d) d.output.Hit = wall return d.output end }
	check(fd.Seen(V3(2000, 2000, 0)) == true, "fake drive LOD: a vehicle near a human is seen wherever they look")
	check(fd.Seen(V3(-12000, 0, 0)) == false, "fake drive LOD: a far vehicle behind the human is not seen")
	check(fd.Seen(V3(12000, 500, 0)) == true, "fake drive LOD: a far vehicle in front with nothing in between is seen")
	wall = true
	check(fd.Seen(V3(12000, 500, 0)) == false, "fake drive LOD: a far vehicle behind a building is not seen")
	wall, alive = false, false
	check(fd.Seen(V3(2000, 2000, 0)) == false, "fake drive LOD: a dead human sees nothing (one PB.HumanSees with the soldier LOD)")
	alive = true
	player = { GetHumans = function() return {} end }
	check(fd.Seen(V3(0, 0, 0)) == false, "fake drive LOD: with no humans nothing is seen")
	player, util = savedPlayer, savedUtil

	-- The ground probe starts a climbable step above the hull's ground, never on a bridge or roof overhead (it started
	-- 360 u up: under bigcity overpasses a faked vehicle was put on the deck). A road at 0 with a deck at 250 over x > 0,
	-- and a 20 degree ramp for x < 0; the stub trace returns the highest surface below its start.
	util = { TraceLine = function(d)
		local x, top = d.start.x, d.start.z
		local road = x < 0 and -x * math.tan(math.rad(20)) or 0
		local z = (x > 0 and top >= 250) and 250 or road
		d.output.Hit, d.output.HitPos = z <= top and z >= d.endpos.z, { z = z }
		return d.output
	end }
	check(fd.Ground(100, 0, 0, 0) == 0 and fd.Ground(100, 0, 0, 150) == 0, "fake drive ground: under a bridge it stays on the road")
	check(math.abs(fd.Ground(-150, 0, 0, 150) - 150 * math.tan(math.rad(20))) < 1e-6, "fake drive ground: a hull-length ahead on a ramp is still found")
	local b = { X = -400, Y = 0, Z = 400 * math.tan(math.rad(20)), Yaw = 0, V = 300 }
	local probe = function(x, y) return fd.Ground(x, y, b.Z, math.sqrt((x - b.X) ^ 2 + (y - b.Y) ^ 2)) end
	for _ = 1, 150 do fd.Step(tank, b, { Throttle = 1, Steer = 0 }, 1 / 15, probe) end
	check(b.X > 200 and b.Z == 0, "fake drive ground: driving down a ramp and under a bridge ends on the road (z " .. math.floor(b.Z) .. ")")
	util = savedUtil
	-- Handover: a hull placed by the ground under its centre sits in the ground of a dip; FD.Buried says how deep.
	local level = { X = 0, Y = 0, Z = 0, Yaw = 0, P = 0, R = 0 }
	check(fd.Buried(level, 150, 70, function() return 0 end) == 0, "fake drive handover: a hull on flat ground is not buried")
	local dip = function(x, y) return math.abs(x) * 0.3 end -- rises 45 u at either end of a 150 u half length
	check(math.abs(fd.Buried(level, 150, 70, dip) - 45) < 1e-6, "fake drive handover: a hull in a dip is lifted by how deep its ends sit")
	check(fd.Buried(level, 150, 70, function() return 5000 end) <= 200, "fake drive handover: the lift is bounded")
end
