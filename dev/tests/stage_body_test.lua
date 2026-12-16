-- The dead are the engine's own ragdolls (cl_drama.lua): they fall, and only once at rest on the world are they frozen
-- and kept. No stand-in pose: on Combine models the "death poses" are a standing figure with its limbs out (live: arms
-- and legs in the air), so the wounded never lie down in one either.
return function(check, root)
	local keep = { TW = TW, Vector = Vector, timer = timer, net = net, hook = hook, util = util, GetConVar = GetConVar, CurTime = CurTime, EyePos = EyePos, EyeVector = EyeVector }
	local function V(x, y, z)
		local v = { x = x, y = y, z = z }
		function v:LengthSqr() return self.x ^ 2 + self.y ^ 2 + self.z ^ 2 end
		function v:DistToSqr(o) return (self - o):LengthSqr() end
		function v:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
		return setmetatable(v, { __sub = function(a, b) return V(a.x - b.x, a.y - b.y, a.z - b.z) end,
			__add = function(a, b) return V(a.x + b.x, a.y + b.y, a.z + b.z) end })
	end
	local now, drama = 0, true
	Vector, TW, CurTime = V, {}, function() return now end
	timer, net, hook = { Create = function() end, Simple = function() end, Remove = function() end }, { Receive = function() end }, { Add = function() end }
	local looking, wall = -1, false -- the camera stands at x -1000; looking 1 is at the bodies, -1 away from them
	EyePos, EyeVector = function() return V(-1000, 0, 50) end, function() return V(looking, 0, 0) end
	util = { TraceLine = function(t) -- the floor is at 0
		if t.start.x == -1000 then return { Hit = wall } end
		return { Hit = t.endpos.z <= 0, HitPos = V(t.start.x, t.start.y, 0) }
	end }
	GetConVar = function() return { GetBool = function() return drama end } end
	dofile(root .. "lua/tw/cl_drama.lua")
	local fx = TW.DramaFx
	fx.Bodies = {}

	local function Doll(z, speed, spin)
		local doll = { parts = {} }
		for i = 0, 1 do
			local part = { z = z + i * 10, speed = speed, spin = spin, motion = true }
			function part:GetVelocity() return V(self.speed, 0, 0) end
			function part:GetAngleVelocity() return V(0, 0, self.spin or 0) end
			function part:SetAngleVelocity(v) self.spun = v.z end
			function part:GetPos() return V(0, 0, self.z) end
			function part:EnableMotion(on) self.motion = on end
			function part:SetVelocity(v) self.pushed = v.z self.sent = v.x end
			function part:Wake() end
			function part:SetDamping(d) self.damped = d end
			function part:SetPos(p) self.z = p.z end
			doll.parts[i] = part
		end
		function doll:GetPhysicsObjectCount() return 2 end
		function doll:GetPhysicsObjectNum(i) return self.parts[i] end
		function doll:Remove() self.Valid = false end
		function doll:SetNoDraw() end
		function doll:SetColor(c) self.color = c end
		function doll:GetPos() return self.parts[0]:GetPos() end
		return doll
	end
	local flying, apex, lying, limb, creep = Doll(300, 400), Doll(300, 0), Doll(5, 0), Doll(5, 0), Doll(5, 0)
	limb.parts[1].z = 60 -- an arm held up over a body that is on the ground
	check(fx.Keep(flying) and fx.Keep(apex) and fx.Keep(lying) and fx.Keep(limb) and fx.Keep(creep), "bodies: a soldier's ragdoll is kept")
	local function Run(from, to)
		for t = from, to, 0.5 do
			now = t
			creep.parts[1].z = creep.parts[1].z == 5 and 11 or 5 -- still turning over
			fx.Settle(now)
		end
	end
	Run(4, 4)
	check(lying.parts[0].motion, "bodies: one still moment is not rest")
	Run(4.5, 7)
	check(lying.parts[0].motion == false and lying.parts[1].motion == false, "bodies: still for a while with all of it down, it is frozen where it lies")
	check(flying.parts[0].motion and apex.parts[0].motion, "bodies: one flying or hanging is left to fall")
	check(creep.parts[0].motion == false and (creep.parts[0].damped or 0) > 0, "bodies: one that goes on creeping or twitching on the ground is damped, then stopped")
	check(limb.parts[0].motion and (limb.parts[1].pushed or 0) < 0, "bodies: a limb held up is pushed down, not frozen there")
	limb.parts[1].z = 12
	Run(7.5, 10)
	check(limb.parts[1].motion == false, "bodies: and frozen once it is down")
	Run(10.5, 24)
	check(flying.Valid == false and apex.Valid == false and lying.Valid ~= false, "bodies: one that never comes to rest is taken away")

	-- Nothing vanishes in front of the player or the battle cam.
	looking, fx.Bodies = 1, {}
	local restless, old = Doll(300, 400), Doll(5, 0)
	fx.Keep(restless)
	fx.Keep(old)
	now = 100
	fx.Settle(now)
	check(restless.Valid ~= false, "bodies: one that never rests stays while it is in view")
	restless.parts[0].pushed, restless.parts[0].speed = nil, 0
	for t = 101, 104, 0.5 do fx.Settle(t) end
	check(restless.parts[0].pushed == nil, "bodies: and is no longer shoved about once its time to settle is over")
	fx.Settle(1000)
	check(old.Valid ~= false, "bodies: one whose time is up stays while it is in view")
	wall = true
	fx.Settle(1000)
	check(restless.Valid == false and old.Valid == false, "bodies: behind a wall they are taken away")
	wall, fx.Bodies, now = false, {}, 2000
	local many = {}
	for i = 1, 25 do many[i] = Doll(5, 0) fx.Keep(many[i]) end
	fx.Settle(now)
	check(#fx.Bodies == 25, "bodies: over the cap none goes while all are in view")
	looking = -1
	fx.Settle(now)
	check(#fx.Bodies == 20 and many[1].Valid == false and many[25].Valid ~= false, "bodies: looked away, the oldest go")
	looking = 1
	for _ = 1, 40 do fx.Keep(Doll(5, 0)) end
	check(#fx.Bodies <= 40, "bodies: the list is still bounded when everything is in view")

	looking, fx.Bodies = 1, {}
	now = 3000
	local sunk = Doll(-8, 0)
	fx.Keep(sunk)
	for t = 3000, 3008, 0.5 do now = t fx.Settle(t) end
	check(sunk.parts[0].motion == false and sunk.parts[0].z >= 0 and sunk.parts[0].pushed == nil, "bodies: one sunk into the ground is raised out and frozen, never pushed deeper")

	looking, fx.Bodies, now = 1, {}, 5000
	local aging = Doll(5, 0)
	fx.Keep(aging)
	fx.Settle(5000)
	local fresh = aging.color and aging.color.r or 0
	fx.Settle(5120)
	check(aging.color and aging.color.r < fresh, "bodies: one darkens as it lies")
	fx.Settle(9000)
	check(aging.Valid ~= false and aging.color and aging.color.a == 255 and aging.color.r > 100,
		"bodies: long past its time in view it is still solid, and no darker than weathered")

	-- Dramatic deaths end in a ragdoll built from the death pose, and the engine can hand it a huge speed: men were flung
	-- away at the end. Whatever it starts with, a body starts no faster than a man falls over.
	local flung, tumbling, gentle = Doll(5, 4000, 9000), Doll(5, 100, 100), Doll(5, 0)
	fx.Keep(flung) fx.Keep(tumbling) fx.Keep(gentle)
	check(flung.parts[0].sent and flung.parts[0].sent > 0 and flung.parts[0].sent <= 300 and flung.parts[1].sent <= 300,
		"bodies: a ragdoll handed a huge speed starts slow, in the same direction")
	check(flung.parts[0].spun and flung.parts[0].spun > 0 and flung.parts[0].spun <= 400, "bodies: and does not spin wildly")
	check(tumbling.parts[0].sent == nil and tumbling.parts[0].spun == nil and gentle.parts[0].sent == nil, "bodies: a body falling at a natural speed is left alone")

	-- Born below the ground, the engine's physics pushes a body out slowly: it creeps and seems to rise out of the earth.
	local buried = Doll(-20, 0)
	fx.Keep(buried)
	check(buried.parts[0].z >= 0 and buried.parts[1].z - buried.parts[0].z == 10, "bodies: one born under the ground is lifted out at once, in one piece")
	local fine = Doll(5, 0)
	fx.Keep(fine)
	check(fine.parts[0].z == 5, "bodies: one on the ground is not moved")

	drama = false
	check(fx.Keep(Doll(5, 0)) == false, "bodies: with the drama off the usual corpse rule applies")

	local file = io.open(root .. "lua/tw/sv_wounded.lua", "rb")
	local poses = file:read("*a"):match("local LIE = (%b{})")
	file:close()
	check(poses and not poses:find("deathpose"), "bodies: the wounded lie down only in poses that lie")

	TW, Vector, timer, net, hook, util, GetConVar, CurTime, EyePos, EyeVector = keep.TW, keep.Vector, keep.timer, keep.net, keep.hook, keep.util, keep.GetConVar, keep.CurTime, keep.EyePos, keep.EyeVector
end
