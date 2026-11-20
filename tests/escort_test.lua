-- Player escort (sv_escort.lua): the nearest free friendly squad comes and follows; toggle, death and leaving end it.
return function(Check, Root)
	local Saved = { Inf = PB.Infantry, PB = PB.PlayerBase, Hostile = PB.BasesHostile, Notify = PB.NotifyPlayer }
	dofile(Root .. "lua/pb/sv_escort.lua")
	local E = PB.Escort
	local Mine, Theirs = { Valid = true }, { Valid = true }
	local Alive = true
	local Pos = Vector(0, 0, 0)
	local Ply = { Valid = true, IsPlayer = function() return true end, Alive = function() return Alive end, GetPos = function() return Pos end }
	local Near, Far, Enemy = { Base = Mine, Pos = Vector(1000, 0, 0), Members = { 1 } }, { Base = Mine, Pos = Vector(5000, 0, 0), Members = { 1 } },
		{ Base = Theirs, Pos = Vector(100, 0, 0), Members = { 1 } }
	PB.Infantry = { Squads = { Far, Enemy, Near }, Attach = function() end, SetOrder = function(S, O) S.Order = O end }
	PB.BasesHostile = function(A, B) return A ~= B end
	PB.NotifyPlayer = function() end
	PB.PlayerBase = function() return nil end
	Check(E.Request(Ply) == false, "escort: needs a side")
	PB.PlayerBase = function() return Mine end
	local Ok, S = E.Request(Ply)
	Check(Ok and S == Near and Near.EscortPly == Ply and Near.Order.Type == "escort_player", "escort: the nearest friendly squad comes (never an enemy one)")
	Pos = Vector(300, 300, 0)
	Check(E.Think(Near) == true and Near.Order.Pos.x == 300, "escort: its goal follows the player")
	Check(E.Request(Ply) == false and Near.EscortPly == nil, "escort: asking again dismisses it")
	E.Request(Ply)
	Alive = false
	Check(E.Think(Near) == false and Near.EscortPly == nil, "escort: ends when the player falls")
	-- Ping: the zone nearest the crosshair becomes the side's objective for a while.
	local SavedZones, SavedIntel = PB.Zones, PB.Intel
	local ZA = { Valid = true, GetPos = function() return Vector(500, 0, 0) end, GetZoneName = function() return "A" end }
	local ZB = { Valid = true, GetPos = function() return Vector(9000, 0, 0) end }
	PB.Zones = { All = function() return { ZB, ZA } end }
	dofile(Root .. "lua/pb/sv_intel.lua")
	Ply.GetEyeTrace = function() return { Hit = true, HitPos = Vector(400, 0, 0) } end
	Alive = true
	local Okp, Z = E.Ping(Ply)
	Check(Okp and Z == ZA and PB.Intel.PingedZone(Mine, CurTime()) == ZA, "ping: the zone nearest the crosshair is the side's objective")
	Check(PB.Intel.PingedZone(Mine, CurTime() + 200) == nil and PB.Intel.PingedZone(Theirs, CurTime()) == nil, "ping: it lapses after 2 minutes and only counts for that side")
	Ply.GetEyeTrace = function() return { Hit = true, HitPos = Vector(5000, 5000, 0) } end
	Check(E.Ping(Ply) == false, "ping: nothing within 3000 u of the crosshair, nothing pinged")
	PB.Zones = SavedZones
	PB.Infantry, PB.PlayerBase, PB.BasesHostile, PB.NotifyPlayer = Saved.Inf, Saved.PB, Saved.Hostile, Saved.Notify
end
