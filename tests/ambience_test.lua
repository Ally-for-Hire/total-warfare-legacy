-- Distant war (sv_ambience.lua): a fixed event queue, only events beyond earshot and inside range go to a listener,
-- at most six (deaths first, then the biggest), coordinates packed to 16 bits.
return function(Check, Root)
	player.GetHumans = player.GetHumans or function() return {} end
	dofile(Root .. "lua/pb/sv_ambience.lua")
	local A = PB.Amb
	Check(A.SizeOf(30) == 0 and A.SizeOf(75) == 1 and A.SizeOf(105) == 2 and A.SizeOf(152) == 3, "ambience: calibre classes")
	Check(A.Q16(1000) == 500 and A.Q16(-70000) == -32768 and A.Q16(70000) == 32767, "ambience: coordinates pack at 2 u, clamped")
	A.Flush()
	for I = 1, 30 do A.Event(Vector(I * 1000, 0, 0), 0, 1) end
	Check(A.Pending() == 24, "ambience: the queue holds at most 24 events per send")
	local Out = {}
	local N = A.Pick(Vector(0, 0, 0), Out)
	Check(N == 6, "ambience: at most six events per listener per send")
	A.Flush() -- no players: just empties
	Check(A.Pending() == 0, "ambience: a send empties the queue")
	A.Event(Vector(2000, 0, 0), 0, 3)      -- inside earshot: the game's own sound covers it
	A.Event(Vector(90000, 0, 0), 0, 3)     -- beyond range
	A.Event(Vector(10000, 0, 0), 0, 1)
	A.Event(Vector(12000, 0, 0), 1, 3)
	N = A.Pick(Vector(0, 0, 0), Out)
	Check(N == 2 and Out[1].X == 10000 and Out[2].K == 1, "ambience: only events between earshot and range are sent")
	A.Flush()
	for I = 1, 8 do A.Event(Vector(10000 + I, 0, 0), 2, 0) end
	A.Event(Vector(20000, 0, 0), 0, 3)
	A.Event(Vector(30000, 0, 0), 1, 3)
	N = A.Pick(Vector(0, 0, 0), Out)
	Check(N == 6 and Out[1].K == 1 and Out[2].S == 3, "ambience: over six, deaths and the biggest guns go first")
	A.Flush()
	-- Capture stingers: what a zone changing hands means to each player.
	local Sent = {}
	local SavedNet, SavedHumans, SavedPB, SavedHostile, SavedNames = net, player.GetHumans, PB.PlayerBase, PB.BasesHostile, PB.Net
	PB.Net = PB.Net or { Zone = "pb_zone" }
	local Cur
	net = { Start = function() Cur = {} end, WriteUInt = function(V) Cur.K = V end, Send = function(P) Sent[P] = Cur.K end }
	local function Ply(Base, X) return { Base = Base, GetInfoNum = function(_, _, D) return D end, GetPos = function() return Vector(X, 0, 0) end } end
	local BA, BB = { Valid = true }, { Valid = true }
	local Mine, Theirs, NearN, FarN = Ply(BA, 0), Ply(BB, 0), Ply(nil, 1000), Ply(nil, 20000)
	player.GetHumans = function() return { Mine, Theirs, NearN, FarN } end
	PB.PlayerBase = function(P) return P.Base end
	PB.BasesHostile = function(X, Y) return X ~= Y end
	local Zn = { Valid = true, GetPos = function() return Vector(0, 0, 0) end }
	A.Sting(Zn, BA, false)
	Check(Sent[Mine] == 1 and Sent[Theirs] == nil and Sent[NearN] == 3 and Sent[FarN] == nil,
		"stinger: own side's capture is a gain, the other side hears nothing, a nearby neutral a soft blip, a far one nothing")
	Sent = {}
	A.Sting(Zn, BA, true)
	Check(Sent[Mine] == 2 and Sent[Theirs] == nil and Sent[NearN] == nil, "stinger: losing a zone is a loss stinger for that side only")
	-- Radio barks: only the side's own players, at most one per side and kind every 20 s.
	PB.Net.Bark = PB.Net.Bark or "pb_bark"
	Sent = {}
	Check(A.Bark(BA, 1) == true and Sent[Mine] == 1 and Sent[Theirs] == nil and Sent[NearN] == nil, "radio: a contact bark reaches only that side's players")
	Sent = {}
	Check(A.Bark(BA, 1) == false and Sent[Mine] == nil, "radio: the same bark is not repeated within 20 s")
	Check(A.Bark(BA, 2) == true and Sent[Mine] == 2, "radio: a different kind still goes out")
	net, player.GetHumans, PB.PlayerBase, PB.BasesHostile, PB.Net = SavedNet, SavedHumans, SavedPB, SavedHostile, SavedNames
end
