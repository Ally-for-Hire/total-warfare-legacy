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
	-- Deck rows: a turret roof (high) and a sloped glacis (not flat) are no seats; the rows farthest from the gun first.
	local deck = inf.DeckRows({ { X = -100, Z = 10, Flat = true }, { X = -50, Z = 12, Flat = true }, { X = -20, Z = 50, Flat = true },
		{ X = 20, Z = 52, Flat = true }, { X = 60, Z = 11, Flat = true }, { X = 100, Z = 5, Flat = false } }, 0)
	check(#deck == 3 and deck[1].X == -100 and deck[2].X == 60 and deck[3].X == -50,
		"ride: riders sit on the flat low deck, farthest from the gun first, never on the turret roof or the glacis")
	local rearTurret = inf.DeckRows({ { X = -100, Z = 48, Flat = true }, { X = -60, Z = 50, Flat = true }, { X = 20, Z = 10, Flat = true }, { X = 60, Z = 10, Flat = true } }, -80)
	check(#rearTurret == 2 and rearTurret[1].X == 60, "ride: with the turret at the rear they sit on the front deck")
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
	near.GetLocalPos = function(s) return s.LP or Vector(0, 0, 0) end
	near.SetLocalPos = function(s, p) s.LP = p end
	near.TW_RideAt, near.LP = Vector(-50, 20, 10), Vector(-98, 26, 10) -- slid 48 u off his seat
	far.P = Vector(200, 0, 0)
	inf.Mount(sq, u)
	check(near.LP == near.TW_RideAt, "ride: a rider that slid off his seat is put back on it")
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
	local soldier = io.open(root .. "lua/entities/tw_soldier.lua", "rb"):read("*a")
	check(soldier:find("moving = moving and not me.TW_Ride", 1, true) and soldier:find("self.TW_Moving and not self.TW_Ride then self:BodyMoveXY()", 1, true),
		"ride: a rider never runs or walks off his seat by animation")
	local src = io.open(root .. "lua/tw/sv_infantry_brain.lua", "rb"):read("*a")
	check(src:find("Inf.RideWant", 1, true) ~= nil, "ride: the escort brain decides riding")
	TW.Units.Threatened = savedThr
end
