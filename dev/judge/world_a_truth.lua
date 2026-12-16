-- World A engine truth: every answer here comes from the engine (traces, bullets, ACF rounds, physics, blasts), never from
-- the module under test. world_a_probe.lua includes this in its server clone. Builders do not edit dev/judge.
local T = {}
local Errors = {}
T.Errors = Errors
function T.Err(msg) msg = tostring(msg) Errors[msg] = (Errors[msg] or 0) + 1 end
hook.Add("OnLuaError", "TWJudgeWA", function(err) T.Err(err) end)

-- The judge's own dice (math.randomseed would reach into the engine being measured). Everything is replayable from the seed.
local state = 1
function T.Seed(s) state = (tonumber(s) or 1) % 2147483646 + 1 end
function T.Rand(n) state = state * 48271 % 2147483647 return state % n + 1 end
function T.RandF() state = state * 48271 % 2147483647 return state / 2147483647 end
function T.Pick(list) return list[T.Rand(#list)] end

function T.Wait(secs)
	local till = CurTime() + secs
	while CurTime() < till do coroutine.yield() end
end
function T.V(v) return { math.Round(v.x, 1), math.Round(v.y, 1), math.Round(v.z, 1) } end

-- Ground ---------------------------------------------------------------------------------------------------------------
local Mins, Maxs
function T.Bounds()
	if Mins then return Mins, Maxs end
	local ok, a, b = pcall(function() return game.GetWorld():GetModelBounds() end)
	if ok and isvector(a) and isvector(b) and (b - a):Length() > 500 then Mins, Maxs = a, b
	else Mins, Maxs = Vector(-16000, -16000, -16000), Vector(16000, 16000, 16000) end
	return Mins, Maxs
end

local function Open(p) return util.IsInWorld(p) and bit.band(util.PointContents(p), CONTENTS_SOLID) == 0 end
T.Open = Open

--- Flat standing ground at a random place on the map, or nil. Needs a hull of room (rooms for a prop to be set down).
function T.Ground(room)
	local mn, mx = T.Bounds()
	for i = 1, 3000 do
		local p = Vector(mn.x + (mx.x - mn.x) * T.RandF(), mn.y + (mx.y - mn.y) * T.RandF(), mn.z + (mx.z - mn.z) * T.RandF())
		if Open(p) then
			local tr = util.TraceLine({ start = p, endpos = p - Vector(0, 0, 1500), mask = MASK_SOLID })
			if tr.Hit and not tr.HitSky and not tr.StartSolid and tr.HitNormal.z > 0.9 and tr.Entity:IsWorld() then
				local g = tr.HitPos
				local r = room or 48
				local hull = util.TraceHull({ start = g + Vector(0, 0, 4), endpos = g + Vector(0, 0, 4), mins = Vector(-r, -r, 0), maxs = Vector(r, r, 96), mask = MASK_SOLID })
				if not hull.Hit and not hull.StartSolid and bit.band(util.PointContents(g + Vector(0, 0, 6)), CONTENTS_WATER) == 0 then return g end
			end
		end
		if i % 150 == 0 then coroutine.yield() end
	end
end

--- What the engine says the trace hit.
function T.Info(tr)
	local e = tr.Entity
	local info = { world = tr.HitWorld or not IsValid(e) or e:IsWorld(), surf = util.GetSurfacePropName(tr.SurfaceProps), mat = tr.MatType, tex = tr.HitTexture }
	if not info.world then
		info.class, info.model, info.health = e:GetClass(), e:GetModel(), e:Health()
		local ph = e:GetPhysicsObject()
		if IsValid(ph) then info.mass = ph:GetMass() end
	end
	return info
end

-- Lines ----------------------------------------------------------------------------------------------------------------
--- One line drawn at run time: kind "clear" (nothing on it) or "stop" (exactly one solid region on it, found by trace).
function T.DrawLine(wantClear)
	for _ = 1, 300 do
		local g = T.Ground(8)
		if not g then return end
		local a = g + Vector(0, 0, 8 + T.Rand(60))
		local dir = Angle(T.RandF() * 24 - 12, T.RandF() * 360, 0):Forward()
		local tr = util.TraceLine({ start = a, endpos = a + dir * 1700, mask = MASK_SHOT })
		if wantClear then
			if not tr.Hit then
				local b = a + dir * (300 + T.Rand(1100))
				if Open(b) then return { kind = "clear", a = a, b = b, dir = dir, len = (b - a):Length() } end
			end
		elseif tr.Hit and not tr.HitSky and not tr.StartSolid and (tr.HitPos - a):Length() > 60 then
			local e = tr.HitPos
			for _, depth in ipairs({ 6, 12, 24, 48, 96, 192, 384, 768 }) do
				local far = e + dir * depth
				if Open(far) then
					local back = util.TraceLine({ start = far, endpos = e - dir * 2, mask = MASK_SHOT })
					if back.Hit and not back.StartSolid then
						local x = back.HitPos
						local b = x + dir * (40 + T.Rand(300))
						if Open(b) and not util.TraceLine({ start = x + dir * 2, endpos = b, mask = MASK_SHOT }).Hit then
							return { kind = "stop", a = a, b = b, dir = dir, len = (b - a):Length(), thick = (x - e):Length(), front = T.Info(tr), enter = e, exit = x }
						end
					end
					break
				end
			end
		end
	end
end

-- Real bullets ---------------------------------------------------------------------------------------------------------
local Att
local function Attacker()
	if not IsValid(Att) then Att = ents.Create("info_target") Att:Spawn() end
	return Att
end
function T.RemoveAttacker() if IsValid(Att) then Att:Remove() end end

--- Fires n real bullets of the given damage along a..b, one per tick. Returns whether the first one reached b, and the
--- fraction of the n that did (props that break let later rounds through). A round "reaches" when nothing stopped it
--- before b; this is the engine's own answer (FireBullets and its impact callback).
function T.Burst(a, dir, len, dmg, n)
	local first, reached = false, 0
	for i = 1, n do
		local blocked = false
		Attacker():FireBullets({ Num = 1, Src = a, Dir = dir, Spread = Vector(0, 0, 0), Tracer = 0, Force = 0, Damage = dmg,
			Distance = len, IgnoreEntity = Attacker(),
			Callback = function(_, tr) if tr.Hit and (tr.HitPos - a):Length() < len - 6 then blocked = true end end })
		if i == 1 then first = not blocked end
		if not blocked then reached = reached + 1 end
		coroutine.yield()
	end
	return first, reached / n
end

-- ACF rounds -----------------------------------------------------------------------------------------------------------
--- A bullet template per weapon class and caliber that converts, found at run time (pcall everywhere: ACF's classes move).
function T.ACFRounds(want)
	local out, why = {}, nil
	if not (ACF and ACF.Classes and ACF.Ballistics and ACF.Ballistics.CreateBullet and ACF.Classes.Serialization) then return out, "ACF not loaded" end
	local C = ACF.Classes
	local ammo = C.GetSubtypeByName("ACF.Ammunition.BaseAmmo", "ACF.Ammunition.AP")
	if not ammo then return out, "no ACF.Ammunition.AP" end
	local list = C.GetSubtypesAsList("ACF.Weapons.BaseWeapon") or {}
	if #list == 0 then return out, "no weapon classes" end
	for _ = 1, 60 do
		if #out >= want then break end
		local wc = T.Pick(list)
		local cal = T.Pick({ 12.7, 20, 30, 40, 57, 75, 90, 105, 120 })
		local ok, bullet = pcall(function()
			local w = C.Serialization.DeserializePartial(wc, { Caliber = cal })
			if w.VerifyData then w:VerifyData() end
			local am = C.Serialization.DeserializePartial(ammo, {})
			am.Weapon = w
			am:ServerConvert() -- first pass fills the round's limits; ammo fields start at 0 (no length, no propellant)
			local gui = am.GUIData or {}
			am.RoundLength = tonumber(gui.MaxRoundLength) or 0
			am.PropRatio = 0.25 + 0.2 * T.RandF()
			return am:ServerConvert()
		end)
		if ok and istable(bullet) and (tonumber(bullet.MuzzleVel) or 0) > 0 and tonumber(bullet.Diameter) and tonumber(bullet.ProjMass) then
			local okPen, pen = pcall(ACF.Penetration, bullet.MuzzleVel, bullet.ProjMass, bullet.Diameter * 10)
			out[#out + 1] = { tpl = bullet, kind = "acf", ammo = "AP", caliber_mm = bullet.Diameter * 10, speed_ms = bullet.MuzzleVel, mass_kg = bullet.ProjMass,
				pen_mm = okPen and tonumber(pen) or nil }
		else why = tostring(bullet) end
	end
	return out, why
end

--- One real ACF round along a..b. Returns the fraction of its energy left at b (0 when it stopped before), and whether it got there.
function T.ACFShot(round, a, dir, len)
	local d = table.Copy(round.tpl)
	d.Pos, d.Flight, d.Filter = a, dir * d.MuzzleVel * ACF.MeterToInch, {}
	local rec = { maxp = 0, v0 = d.Flight:Length() }
	local prior = d.PostCalcFlight
	d.PostCalcFlight = function(b)
		if prior then prior(b) end
		local p = (b.NextPos - a):Dot(dir)
		if p > rec.maxp then rec.maxp = p end
		if p >= len and not rec.vb then rec.vb = b.Flight:Length() end
	end
	d.OnRemoved = function() rec.gone = true end
	local ok, b = pcall(ACF.Ballistics.CreateBullet, d)
	if not ok or not b then T.Err("ACF CreateBullet: " .. tostring(b)) return nil end
	local till = CurTime() + 3
	while not rec.gone and not rec.vb and CurTime() < till do coroutine.yield() end
	if not rec.gone then pcall(ACF.Ballistics.RemoveBullet, b) end
	return rec.vb and math.min(1, (rec.vb / rec.v0) ^ 2) or 0, rec.vb ~= nil
end

return T
