-- Shot prediction (sv_predict.lua) against a sampled simulation of the same spread, cover, pellets; and the choice log
-- (tw/dev/sv_choice_log.lua): a row per shot, a hit only for its own shooter, nothing hooked while off.
return function(check, root)
	local keep = { TW = TW, Vector = Vector, util = util, hook = hook, timer = timer, cvars = cvars, file = file,
		ents = ents, game = game, CurTime = CurTime, IsValid = IsValid, CreateConVar = CreateConVar, MASK_SHOT = MASK_SHOT }
	local v = {}
	v.__index = v
	function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, v) end
	v.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
	v.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
	v.__unm = function(a) return Vector(-a.x, -a.y, -a.z) end
	v.__mul = function(a, k) return Vector(a.x * k, a.y * k, a.z * k) end
	function v:Dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
	function v:Cross(b) return Vector(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
	function v:LengthSqr() return self:Dot(self) end
	function v:Length() return math.sqrt(self:Dot(self)) end
	function v:Distance(b) return (self - b):Length() end
	function v:Normalize() local l = self:Length() if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
	function v:GetNormalized() local c = Vector(self.x, self.y, self.z) c:Normalize() return c end
	function v:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end

	local aimed -- the body the next prediction is about
	local cover = -1e9 -- a wall between muzzle and body stops every ray that would reach it below this height
	TW, MASK_SHOT = {}, 0
	-- the engine's part: does the ray from muzzle to endpos pass through one of the body's boxes?
	local function Through(from, to, mins, maxs)
		local enter, leave = 0, 1
		for _, k in ipairs({ "x", "y", "z" }) do
			local d = to[k] - from[k]
			if math.abs(d) < 1e-9 then
				if from[k] < mins[k] or from[k] > maxs[k] then return false end
			else
				local a, b = (mins[k] - from[k]) / d, (maxs[k] - from[k]) / d
				if a > b then a, b = b, a end
				enter, leave = math.max(enter, a), math.min(leave, b)
			end
		end
		return enter <= leave, enter
	end
	util = { TraceLine = function(t)
		t.output.Hit, t.output.Entity = false, nil
		for _, box in ipairs(aimed.Solids()) do
			local through, at = Through(t.start, t.endpos, box[1], box[2])
			if through and t.start.z + (t.endpos.z - t.start.z) * at >= cover then t.output.Hit, t.output.Entity = true, aimed end
		end
	end }
	dofile(root .. "lua/tw/sv_predict.lua")
	local p = TW.Predict

	local function Body(x, y)
		local mins, maxs = Vector(x - 16, y - 16, 0), Vector(x + 16, y + 16, 72)
		return { WorldSpaceAABB = function() return mins, maxs end, Solids = function() return { { mins, maxs } } end }
	end
	local src = Vector(0, 0, 36)
	local function Shot(range, aimY, spread, num)
		local dir = Vector(range, aimY, 0):GetNormalized()
		aimed = Body(range, 0)
		return p.Hit(src, dir, spread, spread, num or 1, aimed)
	end

	check(p.Below(0) == 0.5 and p.Below(-1) == 0 and p.Below(1) == 1, "predict: half the spread falls each side of the aim")
	local open, seen = Shot(500, 0, 0.001)
	check(open > 0.999 and seen == 1, "predict: a tight gun on an open body in front cannot miss")

	-- the same shot sampled: spread = average of two uniforms per axis, against the body's face
	local state = 12345
	local function Random() state = (state * 16807) % 2147483647 return state / 2147483647 end
	local worst = 0
	for _, case in ipairs({ { 1000, 0, 0.035 }, { 2500, 0, 0.035 }, { 1200, 30, 0.05 }, { 600, -40, 0.09 } }) do
		local range, aimY, spread = case[1], case[2], case[3]
		local dir = Vector(range, aimY, 0):GetNormalized()
		local right = dir:Cross(Vector(0, 0, 1)):GetNormalized()
		local up = right:Cross(dir)
		local hits, n = 0, 40000
		aimed = Body(range, 0)
		for _ = 1, n do
			local x, y = Random() - Random(), Random() - Random()
			local d = dir + right * (x * spread) + up * (y * spread)
			if Through(src, src + d * (range * 2), aimed.WorldSpaceAABB()) then hits = hits + 1 end
		end
		worst = math.max(worst, math.abs(hits / n - Shot(range, aimY, spread)))
	end
	check(worst < 0.02, "predict: within 0.02 of 40000 sampled bullets at every range and aim (worst " .. worst .. ")")

	local near, far = Shot(800, 0, 0.035), Shot(3000, 0, 0.035)
	check(near > far and far > 0, "predict: farther is harder")
	check(Shot(1500, 60, 0.035) < Shot(1500, 0, 0.035), "predict: aiming off the body is worse")
	local one = Shot(1500, 0, 0.09)
	check(math.abs(Shot(1500, 0, 0.09, 7) - (1 - (1 - one) ^ 7)) < 1e-9, "predict: seven pellets are seven chances")
	cover = 36
	local low, half = Shot(800, 0, 0.035)
	check(half > 0.3 and half < 0.7 and low < near * 0.7 and low > 0, "predict: a wall to the waist hides about half")
	cover = 1000
	local none, zero = Shot(800, 0, 0.035)
	check(none == 0 and zero == 0, "predict: wholly hidden cannot be hit")
	cover = -1e9

	-- hitboxes: the model's own boxes are used, and where they overlap they count once
	local hadClamp = math.Clamp
	math.Clamp = math.Clamp or function(v, lo, hi) return math.max(lo, math.min(v, hi)) end
	local function Boxed(places, range)
		local man = Body(range, 0)
		local ang = { Forward = function() return Vector(1, 0, 0) end, Right = function() return Vector(0, -1, 0) end, Up = function() return Vector(0, 0, 1) end }
		man.GetHitboxSet = function() return 0 end
		man.GetHitBoxCount = function() return #places end
		man.GetHitBoxBone = function(_, box) return box end
		man.GetBonePosition = function(_, bone) return Vector(range, places[bone + 1], 36), ang end
		man.GetHitBoxBounds = function() return Vector(-4, -4, -12), Vector(4, 4, 12) end
		man.Solids = function()
			local solids = {}
			for i, y in ipairs(places) do solids[i] = { Vector(range - 4, y - 4, 24), Vector(range + 4, y + 4, 48) } end
			return solids
		end
		aimed = man
		return (p.Hit(src, Vector(1, 0, 0), 0.05, 0.05, 1, man, {}))
	end
	local lone, twice, apart = Boxed({ 0 }, 600), Boxed({ 0, 0 }, 600), Boxed({ -5, 5 }, 600)
	check(lone > 0 and lone < Shot(600, 0, 0.05), "predict: a small hitbox is harder to hit than the body's bounding box")
	check(math.abs(twice - lone) < 1e-9, "predict: two hitboxes in one place count once")
	check(apart > lone * 1.5 and apart < lone * 2 + 1e-9, "predict: two hitboxes apart are two targets")
	math.Clamp = hadClamp

	-- the log
	local hooks, timers, written, on, change = {}, {}, {}, false, nil
	hook = { Add = function(n, _, fn) hooks[n] = fn end, Remove = function(n) hooks[n] = nil end }
	timer = { Simple = function(_, fn) timers[#timers + 1] = fn end }
	cvars = { AddChangeCallback = function(_, fn) change = fn end }
	CreateConVar = function() return { GetBool = function() return on end } end
	file = { CreateDir = function() end, Append = function(_, text) written[#written + 1] = text end }
	game = { GetMap = function() return "test_map" end }
	CurTime = function() return 5 end
	IsValid = function(e) return e ~= nil end
	TW.Cascade = { Try = function(_, fn, ...) fn(...) return true end }
	local function Man(x, class)
		local body = Body(x, 0)
		body.IsPlayer = function() return false end
		body.IsNPC = function() return false end
		body.IsNextBot = function() return true end
		body.Health = function() return 100 end
		body.GetClass = function() return class end
		body.WorldSpaceCenter = function() return Vector(x, 0, 36) end
		return body
	end
	local me, foe, other = Man(0, "tw_soldier"), Man(900, "npc_test"), Man(2000, "npc_far")
	ents = { FindAlongRay = function() return { me, other, foe } end }
	dofile(root .. "lua/tw/dev/sv_choice_log.lua")
	check(not hooks.EntityFireBullets and not hooks.EntityTakeDamage, "choice log: off, nothing is hooked")
	on = true
	change()
	local function Run() while #timers > 0 do table.remove(timers, 1)() end end
	local function Bullet(dmg) return { Src = src, Dir = Vector(1, 0, 0), Spread = Vector(0.035, 0.035, 0), Num = 1, Damage = dmg, Attacker = me } end
	local function Hurt(target, by) return { IsBulletDamage = function() return true end, GetAttacker = function() return by end }, target end
	check(hooks.EntityFireBullets(me, Bullet(8)) == nil, "choice log: the bullet passes untouched")
	local dmg, target = Hurt(foe, me)
	check(hooks.EntityTakeDamage(target, dmg) == nil, "choice log: the damage passes untouched")
	Run()
	check(#written == 1 and written[1]:find("\t1\tnpc_test\n$") ~= nil and written[1]:find("tw_soldier\tdmg8\t1\t0.0350\t900", 1, true) ~= nil,
		"choice log: one row, on the body aimed at, marked hit: " .. tostring(written[1]))
	hooks.EntityFireBullets(me, Bullet(8))
	dmg, target = Hurt(foe, other)
	hooks.EntityTakeDamage(target, dmg)
	Run()
	check(#written == 2 and written[2]:find("\t0\tnpc_test\n$") ~= nil, "choice log: another man's hit is not this shot's")
	on = false
	change()
	check(not hooks.EntityFireBullets, "choice log: off again, unhooked")

	TW, Vector, util, hook, timer, cvars, file = keep.TW, keep.Vector, keep.util, keep.hook, keep.timer, keep.cvars, keep.file
	ents, game, CurTime, IsValid, CreateConVar, MASK_SHOT = keep.ents, keep.game, keep.CurTime, keep.IsValid, keep.CreateConVar, keep.MASK_SHOT
end
