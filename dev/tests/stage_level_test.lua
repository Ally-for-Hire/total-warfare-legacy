-- The stage's helpers (sv_stage.lua): only soldiers already in the war are sent anywhere, with an ordinary order the
-- planners respect for a while; nobody is made or moved, and there are no hand-written scenes.
return function(check, root)
	local keep = { TW = TW, Vector = Vector, IsValid = IsValid, hook = hook, CurTime = CurTime, timer = timer,
		util = util, navmesh = navmesh, player = player, concommand = concommand, net = net, rad = math.Rand }
	local meta = {}
	local function V(x, y, z) return setmetatable({ x = x, y = y, z = z }, meta) end
	meta.__index = meta
	meta.__add = function(a, b) return V(a.x + b.x, a.y + b.y, a.z + b.z) end
	meta.__sub = function(a, b) return V(a.x - b.x, a.y - b.y, a.z - b.z) end
	meta.__mul = function(a, n) return V(a.x * n, a.y * n, a.z * n) end
	meta.__unm = function(a) return V(-a.x, -a.y, -a.z) end
	function meta:DistToSqr(o) return (self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2 end
	function meta:Distance(o) return math.sqrt(self:DistToSqr(o)) end
	function meta:Normalize()
		local l = math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2)
		if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end
	end
	local clock, spawned, moved, orders = 100, 0, 0, {}
	Vector, IsValid, CurTime = V, function(e) return e ~= nil and not e.gone end, function() return clock end
	hook, timer, concommand = { Add = function() end }, { Create = function() end, Simple = function() end, Remove = function() end }, { Add = function() end }
	math.Rand = function(a) return a end
	util = { TraceLine = function() return { Hit = false } end }
	player = { GetHumans = function() return { { Alive = function() return true end, EyePos = function() return V(0, 0, 60) end,
		GetAimVector = function() return V(1, 0, 0) end } } end }

	local function Base(x) return { GetPos = function() return V(x, 0, 0) end } end
	local red, blue = Base(4000), Base(-4000)
	local squads = {}
	local function Man(pos)
		local m = { pos = pos }
		function m:GetPos() return self.pos end
		function m:SetPos(p) self.pos, moved = p, moved + 1 end
		return m
	end
	local function Squad(base, x, n)
		local s = { Base = base, Members = {} }
		for i = 1, n do s.Members[i] = Man(V(x + i * 10, 0, 0)) end
		squads[#squads + 1] = s
		return s
	end
	TW = {
		Drama = { On = function() return true end, HumanDist2 = function() return 1e12 end, Seen = function() return true end,
			Send = function() end, Smoke = function() end, Cry = function() end, KIND = { Omen = 4 } },
		Infantry = {
			ForBase = function(b) local out = {} for _, s in ipairs(squads) do if s.Base == b then out[#out + 1] = s end end return out end,
			SetOrder = function(s, o) s.Order = o orders[#orders + 1] = { s, o } end,
			Attach = function() end,
			SpawnSquad = function() spawned = spawned + 1 end },
		ActiveBases = function() return { red, blue } end,
		BasesHostile = function(a, b) return a ~= b end,
		InSafeZone = function() return false end,
		MsgN = function() end,
	}
	dofile(root .. "lua/tw/sv_stage_pieces.lua")
	dofile(root .. "lua/tw/sv_stage.lua")
	local sValue = TW.Stage
	check(sValue.SCRIPT == nil and sValue.Begin == nil and sValue.Scenes == nil and sValue.Streams == nil, "stage: there are no hand-written scenes or streams of them")

	local now = 500
	local a, b = Squad(red, 1000, 4), Squad(blue, -1000, 4)
	check(sValue.Free(a, now) and sValue.Free(b, now), "stage: a squad in the war is free to be sent")
	local cases = { { "EscortPly", true }, { "Riding", true }, { "Captive", true }, { "Swarm", true }, { "StageUntil", now + 5 }, { "RoutUntil", now + 5 }, { "BrokenUntil", now + 5 } }
	local blocked = true
	for _, c in ipairs(cases) do
		local s = Squad(red, 1000, 3)
		s[c[1]] = c[2]
		blocked = blocked and not sValue.Free(s, now)
	end
	check(blocked, "stage: escorting, riding, captive, swarming, already sent, routed and broken squads are not free")
	local down = Squad(red, 1000, 3)
	down.Members[2].TW_Down = true
	check(not sValue.Free(down, now) and not sValue.Free({ Members = {} }, now), "stage: a squad with a man down, or nobody, is not free")

	local role = { Squads = { a, b } }
	sValue.Order({ Until = now + 45 }, role, "assault", V(0, 0, 0), now)
	local sent = #orders == 2 and orders[1][2].Type == "assault" and orders[1][2].Stage == true and a.StageUntil == now + 45 and not sValue.Free(a, now + 1)
	check(sent, "stage: an order is an ordinary one, and the squad is left to it while it lasts")
	check(sValue.Free(a, now + 46), "stage: and is free again afterwards")
	b.RoutUntil = now + 10
	orders = {}
	sValue.Order({ Until = now + 45 }, { Squads = { b } }, "assault", V(0, 0, 0), now)
	check(#orders == 0, "stage: a routed squad is not sent")
	check(spawned == 0 and moved == 0, "stage: nobody was made or moved")

	TW, Vector, IsValid, hook, CurTime, timer, util, navmesh, player, concommand, net, math.Rand = keep.TW, keep.Vector,
		keep.IsValid, keep.hook, keep.CurTime, keep.timer, keep.util, keep.navmesh, keep.player, keep.concommand, keep.net, keep.rad
end
