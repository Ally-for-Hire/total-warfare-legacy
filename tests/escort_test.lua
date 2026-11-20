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
	PB.Infantry, PB.PlayerBase, PB.BasesHostile, PB.NotifyPlayer = Saved.Inf, Saved.PB, Saved.Hostile, Saved.Notify
end
