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
end
