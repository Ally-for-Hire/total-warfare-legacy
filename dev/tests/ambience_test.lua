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
	local sent = {}
	local savedNet, savedHumans, savedPB, savedHostile, savedNames = net, player.GetHumans, TW.PlayerBase, TW.BasesHostile, TW.Net
	TW.Net = TW.Net or { Bark = "tw_bark" }
	local cur
	net = { Start = function() cur = {} end, WriteUInt = function(v) cur.K = v end, Send = function(p) sent[p] = cur.K end }
	local function Ply(base, x) return { Base = base, GetInfoNum = function(_, _, d) return d end, GetPos = function() return Vector(x, 0, 0) end } end
	local ba, bb = { Valid = true }, { Valid = true }
	local mine, theirs, nearN, farN = Ply(ba, 0), Ply(bb, 0), Ply(nil, 1000), Ply(nil, 20000)
	player.GetHumans = function() return { mine, theirs, nearN, farN } end
	TW.PlayerBase = function(p) return p.Base end
	TW.BasesHostile = function(x, y) return x ~= y end
	-- Radio barks: only the side's own players, at most one per side and kind every 20 s.
	TW.Net.Bark = TW.Net.Bark or "tw_bark"
	sent = {}
	check(a.Bark(ba, 1) == true and sent[mine] == 1 and sent[theirs] == nil and sent[nearN] == nil, "radio: a contact bark reaches only that side's players")
	sent = {}
	check(a.Bark(ba, 1) == false and sent[mine] == nil, "radio: the same bark is not repeated within 20 s")
	check(a.Bark(ba, 2) == true and sent[mine] == 2, "radio: a different kind still goes out")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	local cl = Src("lua/tw/cl_ambience.lua")
	check(not cl:find("render.", 1, true) and not cl:find("ParticleEmitter", 1, true) and cl:find("sound.Play", 1, true),
		"distant war: heard only, nothing is drawn that is not there")
	-- Up close, soldiers' bullets draw the same spark streak the distant war does: the tracer name is the registered effect.
	check(Src("lua/entities/tw_soldier.lua"):find('TracerName = "tw_tracer"', 1, true) and Src("lua/tw/cl_tracer.lua"):find('effects.Register(EFFECT, "tw_tracer")', 1, true)
		and Src("lua/autorun/tw_total_warfare.lua"):find('Client("cl_tracer.lua")', 1, true), "tracer: soldiers' bullets use TW's own tracer, registered and loaded")
	-- A shot whose start and end are one point (point-blank) ends at once, without error.
	local fx
	local vValue = { __sub = function(p, q) return setmetatable({ x = p.x - q.x, y = p.y - q.y, z = p.z - q.z }, getmetatable(p)) end }
	vValue.__index = { Length = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end }
	local env = setmetatable({ Material = function() return {} end, Color = function() return {} end, CurTime = function() return 5 end,
		Vector = function() return setmetatable({ x = 0, y = 0, z = 0 }, vValue) end, effects = { Register = function(t) fx = t end } }, { __index = _G })
	local chunk = loadfile(root .. "lua/tw/cl_tracer.lua")
	setfenv(chunk, env)
	chunk()
	local point = setmetatable({ x = 1, y = 2, z = 3 }, vValue)
	local self = setmetatable({}, { __index = fx })
	local ok, alive = pcall(function()
		fx.Init(self, { GetStart = function() return point end, GetOrigin = function() return point end })
		return fx.Think(self)
	end)
	check(ok and alive == false, "tracer: a zero-length shot ends at once without error (" .. tostring(alive) .. ")")
	-- A shot at the viewer ends on his body, a hand from the eye: drawn there, its beam and glow fill the screen (a flash).
	local function P(x, y, z) return { x = x, y = y, z = z } end
	local eye = P(0, 0, 64)
	check(fx.NearEye and fx.NearEye(eye, P(-2000, 0, 64), P(-6, 0, 60)) and fx.NearEye(eye, P(-500, 0, 64), P(500, 0, 64))
		and not fx.NearEye(eye, P(-500, 500, 64), P(500, 500, 64)) and not fx.NearEye(eye, P(-2000, 0, 64), P(-600, 0, 64)),
		"tracer: a bolt ending at or passing through the eye is not drawn there; one 500 u off is")
	net, player.GetHumans, TW.PlayerBase, TW.BasesHostile, TW.Net = savedNet, savedHumans, savedPB, savedHostile, savedNames
end
