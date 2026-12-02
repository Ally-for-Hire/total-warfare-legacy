-- Mounted infantry (sv_infantry_ride.lua): an escort squad rides its vehicle while it travels out of contact to a far
-- goal and gets off on contact, near the goal, when the vehicle stops, retreats or dies. Riders sit on the hull
-- (parented), board only when close, and are back on their feet beside it when they dismount.
return function(check, root)
	dofile(root .. "lua/tw/sv_infantry_ride.lua")
	local inf = TW.Infantry
	local savedThr = TW.Units.Threatened
	TW.Units.Threatened = function(u) return u.Hit == true end
	local bp = { Valid = true, IsValid = function() return true end, WorldToLocal = function(_, p) return p end,
		LocalToWorld = function(_, p) return p end, OBBMins = function() return Vector(-110, -40, -5) end, OBBMaxs = function() return Vector(110, 40, 5) end }
	-- Deck seats: pairs on the rear deck, left then right, facing out, never past the middle (the turret).
	local mins, maxs = bp.OBBMins(), bp.OBBMaxs()
	local x1, y1, yaw1 = inf.DeckSeat(mins, maxs, 1)
	local x2, y2, yaw2 = inf.DeckSeat(mins, maxs, 2)
	check(x1 < -50 and x1 == x2 and y1 > 20 and y2 < -20 and yaw1 == 90 and yaw2 == -90, "ride: the first pair sits on the rear deck, one each side, facing out")
	local x3 = inf.DeckSeat(mins, maxs, 3)
	local x12 = inf.DeckSeat(mins, maxs, 12)
	check(x3 > x1 and x12 < -10, "ride: later riders fill forward, never onto the turret in the middle")
	local u = { Alive = true, Activated = true, Pos = Vector(0, 0, 0), Baseplate = bp, Order = { Type = "capture", Pos = Vector(9000, 0, 0) } }
	local sq = { Members = {} }
	check(inf.RideWant(sq, u, 10) == true, "ride: travelling out of contact to a far goal, the squad rides")
	u.Target = { Visible = true }
	check(inf.RideWant(sq, u, 10) == false, "ride: a visible target puts them on their feet")
	u.Target, u.Hit = nil, true
	check(inf.RideWant(sq, u, 10) == false, "ride: a vehicle under fire unloads")
	u.Hit = nil
	u.Pos = Vector(8000, 0, 0)
	check(inf.RideWant(sq, u, 10) == false, "ride: near the goal they get off")
	u.Pos, u.InHold = Vector(0, 0, 0), true
	check(inf.RideWant(sq, u, 10) == false, "ride: a vehicle that stopped unloads")
	u.InHold, u.Order.Type = nil, "retreat"
	check(inf.RideWant(sq, u, 10) == false, "ride: a retreating vehicle unloads")
	u.Order.Type, u.Alive = "capture", false
	check(inf.RideWant(sq, u, 10) == false, "ride: a dead vehicle unloads")
	u.Alive = true

	local function Npc(x)
		local n = { Valid = true, P = Vector(x, 0, 0), Hurt = 0 }
		n.IsValid = function() return true end
		n.GetPos = function(s) return s.P end
		n.SetPos = function(s, p) s.P = p end
		n.SetParent = function(s, p) s.Parent = p end
		n.SetLocalPos = function() end
		n.SetMoveType = function(s, m) s.Move = m end
		n.GetMoveType = function(s) return s.Move or 10 end
		n.Ang = Angle(15, 40, -20)
		n.GetAngles = function(s) return s.Ang end
		n.SetAngles = function(s, a) s.Ang = a end
		n.GetLocalAngles = function(s) return s.Ang end
		n.SetLocalAngles = function(s, a) s.Ang = a end
		n.TakeDamage = function(s, d) s.Hurt = s.Hurt + d end
		return n
	end
	local near, far = Npc(300), Npc(2000)
	sq.Members = { near, far }
	inf.Mount(sq, u)
	check(near.TW_Ride and near.Parent == bp and not far.TW_Ride and sq.Riding, "ride: only soldiers near the vehicle climb on")
	far.P = Vector(200, 0, 0)
	inf.Mount(sq, u)
	check(far.TW_Ride and far.Parent == bp, "ride: a straggler boards once it catches up")
	u.Alive = false
	local savedSpot = inf.ClearSpot
	inf.ClearSpot = function(c, reach) return Vector(c.x + reach + 40, c.y, c.z) end -- clear ground beside the hull
	inf.Dismount(sq, u)
	inf.ClearSpot = savedSpot
	check(not near.TW_Ride and near.Parent == nil and not sq.Riding and near.Hurt > 0, "ride: off a dead vehicle they bail out hurt")
	check(near.P:Distance(u.Pos) > 50, "ride: dismounted soldiers stand beside the vehicle, not inside it")
	inf.Mount(sq, u)
	u.Alive = true
	inf.ClearSpot = function() return nil end
	inf.Dismount(sq, u)
	inf.ClearSpot = savedSpot
	check(not near.TW_Ride and near.P.x == u.Pos.x and near.P.y == u.Pos.y and near.P.z > u.Pos.z,
		"ride: with no clear ground beside it they step off the hull's top (a spot beside it could be inside a hill)")
	check(near.Move == 10 and near.Ang.p == 0 and near.Ang.r == 0, "ride: off the hull they stand upright with the movetype they boarded with")
	local src = io.open(root .. "lua/tw/sv_infantry_brain.lua", "rb"):read("*a")
	check(src:find("Inf.RideWant", 1, true) ~= nil, "ride: the escort brain decides riding")
	TW.Units.Threatened = savedThr
end
