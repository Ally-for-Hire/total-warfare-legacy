-- Distant war (sv_ambience.lua): a fixed event queue, only events beyond earshot and inside range go to a listener,
-- at most six (deaths first, then the biggest), coordinates packed to 16 bits.
return function(check, root)
	player.GetHumans = player.GetHumans or function() return {} end
	dofile(root .. "lua/tw/sv_ambience.lua")
	local a = TW.Amb
	check(a.SizeOf(30) == 0 and a.SizeOf(75) == 1 and a.SizeOf(105) == 2 and a.SizeOf(152) == 3, "ambience: calibre classes")
	check(a.Q16(1000) == 500 and a.Q16(-70000) == -32768 and a.Q16(70000) == 32767, "ambience: coordinates pack at 2 u, clamped")
	a.Flush()
	for i = 1, 30 do a.Event(Vector(i * 1000, 0, 0), 0, 1) end
	check(a.Pending() == 24, "ambience: the queue holds at most 24 events per send")
	local out = {}
	local n = a.Pick(Vector(0, 0, 0), out)
	check(n == 6, "ambience: at most six events per listener per send")
	a.Flush() -- no players: just empties
	check(a.Pending() == 0, "ambience: a send empties the queue")
	a.Event(Vector(2000, 0, 0), 0, 3)      -- inside earshot: the game's own sound covers it
	a.Event(Vector(90000, 0, 0), 0, 3)     -- beyond range
	a.Event(Vector(10000, 0, 0), 0, 1)
	a.Event(Vector(12000, 0, 0), 1, 3)
	n = a.Pick(Vector(0, 0, 0), out)
	check(n == 2 and out[1].X == 10000 and out[2].K == 1, "ambience: only events between earshot and range are sent")
	a.Flush()
	for i = 1, 8 do a.Event(Vector(10000 + i, 0, 0), 2, 0) end
	a.Event(Vector(20000, 0, 0), 0, 3)
	a.Event(Vector(30000, 0, 0), 1, 3)
	n = a.Pick(Vector(0, 0, 0), out)
	check(n == 6 and out[1].K == 1 and out[2].S == 3, "ambience: over six, deaths and the biggest guns go first")
	a.Flush()
	-- Capture stingers: what a region changing hands means to each player.
	local sent = {}
	local savedNet, savedHumans, savedPB, savedHostile, savedNames = net, player.GetHumans, TW.PlayerBase, TW.BasesHostile, TW.Net
	TW.Net = TW.Net or { Zone = "tw_zone" }
	local cur
	net = { Start = function() cur = {} end, WriteUInt = function(v) cur.K = v end, Send = function(p) sent[p] = cur.K end }
	local function Ply(base, x) return { Base = base, GetInfoNum = function(_, _, d) return d end, GetPos = function() return Vector(x, 0, 0) end } end
	local ba, bb = { Valid = true }, { Valid = true }
	local mine, theirs, nearN, farN = Ply(ba, 0), Ply(bb, 0), Ply(nil, 1000), Ply(nil, 20000)
	player.GetHumans = function() return { mine, theirs, nearN, farN } end
	TW.PlayerBase = function(p) return p.Base end
	TW.BasesHostile = function(x, y) return x ~= y end
	local zn = { Valid = true, GetPos = function() return Vector(0, 0, 0) end }
	a.Sting(zn, ba, false)
	check(sent[mine] == 1 and sent[theirs] == nil and sent[nearN] == 3 and sent[farN] == nil,
		"stinger: own side's capture is a gain, the other side hears nothing, a nearby neutral a soft blip, a far one nothing")
	sent = {}
	a.Sting(zn, ba, true)
	check(sent[mine] == 2 and sent[theirs] == nil and sent[nearN] == nil, "stinger: losing a region is a loss stinger for that side only")
	-- Radio barks: only the side's own players, at most one per side and kind every 20 s.
	TW.Net.Bark = TW.Net.Bark or "tw_bark"
	sent = {}
	check(a.Bark(ba, 1) == true and sent[mine] == 1 and sent[theirs] == nil and sent[nearN] == nil, "radio: a contact bark reaches only that side's players")
	sent = {}
	check(a.Bark(ba, 1) == false and sent[mine] == nil, "radio: the same bark is not repeated within 20 s")
	check(a.Bark(ba, 2) == true and sent[mine] == 2, "radio: a different kind still goes out")
	-- Battle cam: the war's action is the most valuable vehicle hit lately (fading over ACTION_LIFE s), else none.
	local cheap, dear, old = { Alive = true, LastHit = 99, Price = 60 }, { Alive = true, LastHit = 97, Price = 300 }, { Alive = true, LastHit = 50, Price = 900 }
	check(a.Action({ cheap, dear, old }, 100) == dear, "battle cam: the dearest vehicle under fire now is the action")
	check(a.Action({ old, { Alive = false, LastHit = 100, Price = 999 } }, 100) == nil, "battle cam: old hits and wrecks are not")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/tw/sv_ambience.lua"):find('SetGlobal2Entity("TW_Action"', 1, true) and Src("lua/tw/cl_ambience.lua"):find('hook.Add("CalcView"', 1, true)
		and Src("lua/tw/cl_ambience.lua"):find('"tw_battlecam"', 1, true), "battle cam: clients orbit the action on tw_battlecam (and while dead)")
	net, player.GetHumans, TW.PlayerBase, TW.BasesHostile, TW.Net = savedNet, savedHumans, savedPB, savedHostile, savedNames
end
