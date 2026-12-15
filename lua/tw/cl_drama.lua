-- What a staged war leaves on screen and in the ears (sv_drama.lua sends it): the bodies that stay where men fell,
-- flying wreckage and sounds from beyond sight. No fire or smoke is drawn here: those come from real entities. Every list is capped and nothing here draws text.

local NET = "tw_drama"
local MAX_BODIES, BODY_S, MAX_GIBS = 20, 240, 20
local IsValid, CurTime, Vector, math = IsValid, CurTime, Vector, math

TW = TW or {}
TW.DramaFx = TW.DramaFx or { Bodies = {}, Gibs = {} }
local F = TW.DramaFx

local function Remove(ent) if IsValid(ent) then ent:Remove() end end
local function Trim(list, max, drop) while #list > max do drop(table.remove(list, 1)) end end

-- Nothing vanishes on screen. EyePos / EyeVector are the last drawn view, so this covers the battle cam too; the cone
-- is wider than any lens, and only the world hides a thing (a prop in the way still counts as seen).
local CONE, Sight = 0.35, { mask = MASK_SOLID_BRUSHONLY }
function F.Seen(pos)
	local eye = EyePos()
	local dir = pos - eye
	local dist = math.sqrt(dir:LengthSqr())
	if dist < 200 then return true end
	if dir:Dot(EyeVector()) < dist * CONE then return false end
	Sight.start, Sight.endpos = eye, pos + Vector(0, 0, 12)
	return not util.TraceLine(Sight).Hit
end
local function Unseen(ent) return not IsValid(ent) or not F.Seen(ent:GetPos()) end
-- Over Max the oldest unseen go. Only past twice Max, with everything in view, does the farthest one go anyway.
local function Spare(list, max)
	local i = 1
	while #list > max and i <= #list do
		if Unseen(list[i].Ent) then Remove(table.remove(list, i).Ent) else i = i + 1 end
	end
	while #list > max * 2 do
		local eye, far, worst = EyePos(), 1, -1
		for k, item in ipairs(list) do
			local d = IsValid(item.Ent) and eye:DistToSqr(item.Ent:GetPos()) or math.huge
			if d > worst then far, worst = k, d end
		end
		Remove(table.remove(list, far).Ent)
	end
end

-- The dead are the engine's own ragdolls (tw_soldier.lua hands them over): they fall with physics, and once down are
-- frozen where they lie, so they stay and cost next to nothing. No stand-in pose: it hangs limbs in air. A body on the
-- ground is damped so it does not skate, and after GIVE_UP s is frozen even if it still creeps or twitches.
local SETTLE_MIN, GIVE_UP, SETTLE_MAX, STILL2, DRIFT2, CALM, UP = 3, 6, 20, 10 * 10, 2 * 2, 3, 26
local ABOVE, DRAG, PUSHES = 40, 6, 2 -- the ground is looked for from ABOVE a part, so one sunk into terrain finds it too
local Under = { mask = MASK_SOLID_BRUSHONLY }
--- How far Pos is under the ground below it (negative above it), nil with no ground within reach, true inside the world.
local function Below(pos)
	Under.start, Under.endpos = pos + Vector(0, 0, ABOVE), pos - Vector(0, 0, UP)
	local tr = util.TraceLine(Under)
	if not tr.Hit then return nil end
	if tr.StartSolid or not tr.HitPos then return true end
	return tr.HitPos.z - pos.z
end
--- True when Body is to be frozen, and how far it has sunk into the ground. A part with nothing under it is never pushed
--- unless some other part is down, and only PUSHES times: after that it is resting on something.
local function Resting(body, age)
	local rag, still, high, sunk = body.Ent, true, {}, 0
	local count = rag:GetPhysicsObjectCount()
	body.Last = body.Last or {}
	for i = 0, count - 1 do
		local part = rag:GetPhysicsObjectNum(i)
		local pos, last = part:GetPos(), body.Last[i]
		if part:GetVelocity():LengthSqr() > STILL2 or not last or pos:DistToSqr(last) > DRIFT2 then still = false end
		body.Last[i] = pos
		local below = Below(pos)
		if not below then high[#high + 1] = part
		elseif below ~= true then sunk = math.max(sunk, below) end
	end
	body.Calm = still and (body.Calm or 0) + 1 or 0
	if #high == count then return false end
	if not body.Damped then
		for i = 0, count - 1 do rag:GetPhysicsObjectNum(i):SetDamping(DRAG, DRAG) end
		body.Damped = true
	end
	if age > SETTLE_MAX then return true, sunk end
	if #high == 0 then return body.Calm >= CALM or age >= GIVE_UP, sunk end
	if body.Calm < CALM then return false end
	if (body.Pushes or 0) >= PUSHES then return true, sunk end
	for _, part in ipairs(high) do
		part:Wake()
		part:SetVelocity(Vector(0, 0, -150))
	end
	body.Calm, body.Pushes = 0, (body.Pushes or 0) + 1
	return false
end

--- Stops Body where it is, first raised by what it had sunk into the ground.
local function Freeze(body, sunk)
	for i = 0, body.Ent:GetPhysicsObjectCount() - 1 do
		local part = body.Ent:GetPhysicsObjectNum(i)
		if sunk > 2 then part:SetPos(part:GetPos() + Vector(0, 0, sunk), true) end
		part:EnableMotion(false)
	end
	body.Frozen = true
end

-- The dead weather where they lie: darker in SHADES small steps over their time. They are never thinned out in view.
local DARK, SHADES = 0.55, 12
local function Wear(body, now)
	local shade = math.floor(math.min(1, (now - body.Born) / BODY_S) * SHADES)
	if shade == body.Shade or not IsValid(body.Ent) then return end
	body.Shade = shade
	local lit = 255 * (1 - (1 - DARK) * shade / SHADES)
	body.Ent:SetColor(Color(lit, lit * 0.95, lit * 0.9, 255))
end

-- A body is born calm. The engine builds a death ragdoll from the pose: it can start with a huge speed (men flung away at
-- the end of a death) or with parts under the ground, which physics then pushes out slowly (bodies creeping, rising out of
-- the earth). Both are put right in the frame it appears, before anyone sees it.
local FLING, SPIN = 300, 400 -- u/s and degrees/s: the most a body may start with, about a man falling over
local function Born(rag)
	local count, sunk = rag:GetPhysicsObjectCount(), 0
	for i = 0, count - 1 do
		local below = Below(rag:GetPhysicsObjectNum(i):GetPos())
		if below and below ~= true then sunk = math.max(sunk, below) end
	end
	for i = 0, count - 1 do
		local part = rag:GetPhysicsObjectNum(i)
		if sunk > 1 then part:SetPos(part:GetPos() + Vector(0, 0, sunk), true) end
		local v, spin = part:GetVelocity(), part:GetAngleVelocity()
		local fast, turning = v:LengthSqr(), spin:LengthSqr()
		if fast > FLING * FLING then
			local k = FLING / math.sqrt(fast)
			part:SetVelocity(Vector(v.x * k, v.y * k, v.z * k))
		end
		if turning > SPIN * SPIN then
			local k = SPIN / math.sqrt(turning)
			part:SetAngleVelocity(Vector(spin.x * k, spin.y * k, spin.z * k))
		end
	end
end

--- Takes charge of a dead soldier's ragdoll; false when the drama is off (the usual corpse rule then applies).
function F.Keep(rag)
	local cv = GetConVar("tw_drama")
	if not (cv and cv:GetBool()) then return false end
	Born(rag)
	F.Bodies[#F.Bodies + 1] = { Ent = rag, Born = CurTime(), Until = CurTime() + BODY_S }
	Spare(F.Bodies, MAX_BODIES)
	return true
end

--- Freezes the ragdolls that have come to rest; takes away, once out of sight, any that never do or have had their time.
function F.Settle(now)
	for i = #F.Bodies, 1, -1 do
		local body = F.Bodies[i]
		local drop = now >= body.Until or not IsValid(body.Ent)
		if not drop and not body.Frozen then
			local age = now - body.Born
			local rest, sunk = false, 0
			if age >= SETTLE_MIN then rest, sunk = Resting(body, age) end
			if rest then Freeze(body, sunk) else drop = age > SETTLE_MAX end
		end
		Wear(body, now)
		if drop and Unseen(body.Ent) then Remove(table.remove(F.Bodies, i).Ent) end
	end
	Spare(F.Bodies, MAX_BODIES)
end

-- A hot reload from the version with fires pinned to map positions: stop them.
timer.Remove("TW_DramaFx")
for _, src in ipairs(F.Sources or {}) do
	if src.Sound then src.Sound:Stop() end
	Remove(src.Holder)
end
F.Sources = nil

local function Jitter(r) return Vector(math.Rand(-r, r), math.Rand(-r, r), 0) end
timer.Create("TW_DramaBodies", 0.5, 0, function()
	local now, eye = CurTime(), EyePos()
	F.Settle(now)
	for _, body in ipairs(F.Bodies) do
		if body.Frozen then
			local far = eye:DistToSqr(body.Ent:GetPos()) > 6000 * 6000
			if not far or Unseen(body.Ent) then body.Ent:SetNoDraw(far) end
		end
	end
	for i = #F.Gibs, 1, -1 do
		if now >= F.Gibs[i].Until and Unseen(F.Gibs[i].Ent) then Remove(table.remove(F.Gibs, i).Ent) end
	end
end)

local function Debris(pos)
	for _ = 1, 5 do
		local ent = ents.CreateClientProp("models/gibs/metal_gib" .. math.random(1, 5) .. ".mdl")
		if IsValid(ent) then
			ent:SetPos(pos + Jitter(40) + Vector(0, 0, 60))
			ent:Spawn()
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then
				phys:SetVelocity(Jitter(420) + Vector(0, 0, math.Rand(350, 800)))
				phys:AddAngleVelocity(VectorRand() * 500)
			end
			F.Gibs[#F.Gibs + 1] = { Ent = ent, Until = CurTime() + 18 }
		end
	end
	Spare(F.Gibs, MAX_GIBS)
end

-- Heard before seen: quiet, from the direction of the fight, never from nowhere.
local OMENS = {
	{ "ambient/levels/streetwar/city_battle%d.wav", 1, 19 },
	{ "ambient/levels/streetwar/city_scream3.wav" },
	{ "ambient/levels/streetwar/marching_distant%d.wav", 1, 2 },
	{ "ambient/atmosphere/cave_hit%d.wav", 1, 6 },
	{ "ambient/levels/prison/inside_battle%d.wav", 1, 9 },
}
local function Omen(pos, what)
	local o = OMENS[what]
	if not o then return end
	local eye = EyePos()
	local dir = pos - eye
	local dist = dir:Length()
	dir:Normalize()
	local path = o[2] and string.format(o[1], math.random(o[2], o[3])) or o[1]
	sound.Play(path, eye + dir * math.min(dist, 400), 75, math.random(88, 102), math.Clamp(1 - dist / 9000, 0.25, 0.65))
end

net.Receive(NET, function()
	local kind, pos = net.ReadUInt(3), net.ReadVector()
	if kind == 4 then
		Omen(pos, net.ReadUInt(3))
	elseif kind == 5 then
		Debris(pos)
	end
end)

hook.Add("PostCleanupMap", "TW_DramaFx", function()
	for _, b in ipairs(F.Bodies) do Remove(b.Ent) end
	for _, g in ipairs(F.Gibs) do Remove(g.Ent) end
	F.Bodies, F.Gibs = {}, {}
end)
