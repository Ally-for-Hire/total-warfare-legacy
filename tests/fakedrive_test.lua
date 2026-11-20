-- Faked drive model (sv_fakedrive.lua): limits from the parts, and one drive step that hugs the ground.
return function(Check, Root)
	dofile(Root .. "lua/pb/sv_fakedrive.lua")
	local FD = PB.FakeDrive
	local KMH = 3.6 / 39.37
	local Tank = FD.Model(450, 30000, true, 150, 70)
	Check(Tank.Vmax * KMH > 45 and Tank.Vmax * KMH < 70, "fake drive: a 450 kW 30 t tank tops out at a tank's speed (got " .. math.floor(Tank.Vmax * KMH) .. " km/h)")
	Check(FD.Model(450, 60000, true).Vmax < Tank.Vmax, "fake drive: twice the mass, slower")
	Check(FD.Model(900, 30000, true).Vmax > Tank.Vmax, "fake drive: twice the power, faster")
	Check(FD.Model(5, 30000, true).Vmax * KMH >= 9 - 1e-6, "fake drive: never slower than the floor (a crawler still moves)")
	Check(FD.Accel(Tank, 50, 0) > FD.Accel(Tank, 500, 0), "fake drive: acceleration fades with speed")
	Check(FD.Accel(Tank, 100, math.rad(15)) < FD.Accel(Tank, 100, 0), "fake drive: less acceleration uphill")
	Check(Tank.ClimbDeg > 15 and Tank.ClimbDeg < 40, "fake drive: climbs a hill a tank could (got " .. math.floor(Tank.ClimbDeg) .. " deg)")
	-- Flat ground, full throttle for 20 s: near top speed, on the ground, level.
	local Flat = function() return 0 end
	local S = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	for _ = 1, 300 do FD.Step(Tank, S, { Throttle = 1, Steer = 0 }, 1 / 15, Flat) end
	Check(S.V > 0.75 * Tank.Vmax and S.V < Tank.Vmax and S.Z == 0 and math.abs(S.P) < 0.5, "fake drive: 20 s of full throttle on flat ground nears top speed like a heavy tank (power fades near it), level")
	Check(S.X > 0 and math.abs(S.Y) < 1, "fake drive: drives where it points")
	-- A 10 degree hill: pitch follows it (nose up), speed lower than on the flat.
	local Hill = function(X) return math.max(0, X) * math.tan(math.rad(10)) end
	local H = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	for _ = 1, 300 do FD.Step(Tank, H, { Throttle = 1, Steer = 0 }, 1 / 15, Hill) end
	Check(H.P > 7 and H.P < 14 and H.V < S.V, "fake drive: the hull pitches up a hill and climbs it slower (pitch " .. math.floor(H.P) .. ")")
	-- A wall of slope: steeper than it can climb, it stops.
	local Cliff = function(X) return math.max(0, X) * math.tan(math.rad(60)) end
	local K = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 200 }
	for _ = 1, 60 do FD.Step(Tank, K, { Throttle = 1, Steer = 0 }, 1 / 15, Cliff) end
	Check(K.V < 1, "fake drive: a slope steeper than its climb limit stops it")
	-- Turning: tracks pivot standing still; wheels cannot turn without moving.
	local P = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	FD.Step(Tank, P, { Throttle = 0, Steer = 1 }, 1, Flat)
	Check(P.Yaw > 10 and P.Yaw < 50 and math.abs(P.X) < 1, "fake drive: a tracked hull pivots in place")
	local Car = FD.Model(200, 8000, false, 120, 60)
	local Q = { X = 0, Y = 0, Z = 0, Yaw = 0, V = 0 }
	FD.Step(Car, Q, { Throttle = 0, Steer = 1 }, 1, Flat)
	Check(Q.Yaw == 0, "fake drive: wheels do not turn standing still")
	-- Learned driving pulls the prior toward what the dupe really did.
	local L = FD.Model(450, 30000, true, 150, 70, { Vmax = 300, Yaw = 20 })
	Check(math.abs(L.Vmax - (0.3 * Tank.Vmax + 0.7 * 300)) < 1e-6, "fake drive: a measured top speed outweighs the prior")
end
