-- Anti-armour and anti-air infantry: soldiers marked PB_AT launch a PB-guided missile (a pb_missile body) at the
-- best hostile contraption in range: PB vehicles and players' vehicles or aircraft. Lone valuable targets come first and
-- squads focus fire until a target has the missiles it needs (sv_infantry_aim.lua). Two kinds (KINDS): a guided SMAW
-- against ground targets, command-to-line-of-sight (it rides the gunner's sight line, can loft for a top attack, flies
-- straight on when the gunner dies or loses sight, contact fuse), and a Stinger against aircraft, infrared homing by
-- proportional navigation (seeker cone, lock lost behind terrain, proximity fuse). Both turn at a limited rate, so a
-- crossing or dodging target can be missed. Warheads are ACF's own rounds (ACF.Missiles specs), with a plain ACF
-- explosion as fallback. With the ACF SWEP pack a soldier may fire the pack's own launcher instead
-- (sv_infantry_swep.lua). Weapon, launch range, attack profile and cadence are adaptive (PB.Adapt), scored by hit/kill;
-- after each launch the soldier scoots to cover (sv_infantry_cover.lua).
--
-- Cost: one 1 Hz job for every AT soldier, one 10 Hz job for every live missile (capped at MAX_LIVE).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf, Aim = PB.Infantry, PB.ATAim

Inf.Missiles = Inf.Missiles or {}
Inf.ATPending = Inf.ATPending or {}   -- ended missiles waiting for their damage/kill outcome
Inf.ATIncoming = Inf.ATIncoming or {} -- [target key] = missiles in flight
Inf.ATCands = Inf.ATCands or {}

local SPEED, FUSE, LIFE, MAX_LIVE, STEP = 1900, 220, 32, 16, 0.1
-- Anti-armour and anti-air soldiers launch at anything they can see: the guided missile reaches pb_at_speed x
-- (LIFE - 2) s. Past the adaptive launch range (pb_at_range x near/mid/far) only the guided missile flies far enough,
-- so it is used there. Anti-tank missiles take speed, turn rate, aim error and penetration from the pb_at_* settings.
local function Reach() return PB.CV.ATSpeed:GetFloat() * (LIFE - 2) end
local UP = Vector(0, 0, 1)
local Trace = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local TraceOut = Trace.output
local Sweep = { mask = MASK_SHOT, output = {}, filter = {} }
local SweepOut = Sweep.output

Inf.ATSelect = Inf.ATSelect or PB.Adapt.New({ Decay = 0.95, Floor = 0.15 })
local Select = Inf.ATSelect
local PROFILES = { armor = { { Key = "top", Prior = 0.6 }, { Key = "direct", Prior = 0.45 } },
	light = { { Key = "top", Prior = 0.45 }, { Key = "direct", Prior = 0.55 } },
	air = { { Key = "direct", Prior = 0.7 }, { Key = "top", Prior = 0.1 } } }
local RANGES = { { Key = "near", Prior = 0.55, F = 0.55 }, { Key = "mid", Prior = 0.55, F = 0.8 }, { Key = "far", Prior = 0.45, F = 1 } }
local RangeF = {}
for _, R in ipairs(RANGES) do RangeF[R.Key] = R.F end
-- Which weapon (with the pack: its ACF launcher or PB's guided missile) and how fast to fire again. Cadence is
-- cost-aware: the cooldown also scales with the target's value, and a shooter killed before the report halves the score.
local WEAPONS_FAST = { { Key = "guided", Prior = 0.7 }, { Key = "swep", Prior = 0.4 } } -- fast ground targets: guidance first
local WEAPONS = { armor = { { Key = "guided", Prior = 0.6 }, { Key = "swep", Prior = 0.45 } },
	light = { { Key = "swep", Prior = 0.55 }, { Key = "guided", Prior = 0.5 } }, air = { { Key = "guided", Prior = 0.7 } } }
local CADENCE = Aim.CADENCE
-- Which pack launcher (PB.Adapt context "l:<fast|slow>", target ground speed): the 208 m/s SMAW leads a fast vehicle
-- best; against slow ones the heavier panzerschreck jet competes. Only launchers the soldier holds are offered.
local LAUNCHERS = { fast = { weapon_acf3r_smaw = 0.65, weapon_acf_panzerschreck = 0.45, weapon_acf_bazooka = 0.3 },
	slow = { weapon_acf3r_smaw = 0.55, weapon_acf_panzerschreck = 0.55, weapon_acf_bazooka = 0.4 } }
local Held, LPool, LOpts = {}, {}, {}
local function ChooseLauncher(npc, speedCtx)
	Inf.HeldLaunchers(npc, Held)
	for i = #LOpts, 1, -1 do LOpts[i] = nil end
	local pri = LAUNCHERS[speedCtx]
	for i, c in ipairs(Held) do
		local o = LPool[i] or {}
		LPool[i], o.Key, o.Prior = o, c, pri[c] or 0.3
		LOpts[i] = o
	end
	return #LOpts > 0 and Select:Choose("l:" .. speedCtx, LOpts) or nil
end

-- Targets: { Key, Unit? , Ent?, Ply?, Con?, Role, Value, Escorts } ----------------------------------------------------
local function TEnt(t) if t.Unit then return t.Unit.Baseplate end return t.Ent end
local function TAlive(t)
	if t.Unit then return t.Unit.Alive and IsValid(t.Unit.Baseplate) end
	return IsValid(t.Ent) and (not t.Ply or IsValid(t.Ply))
end
local function TState(t)
	local e = TEnt(t)
	local ph = e:GetPhysicsObject()
	return e:WorldSpaceCenter() + UP * 24, IsValid(ph) and ph:GetVelocity() or e:GetVelocity()
end
local function Hostile(squad, t)
	local base = squad.Base
	if not IsValid(base) then return false end
	if t.Unit then return PB.BasesHostile(base, t.Unit.Base) end
	return Inf.ConHostileTo(t, base)
end
local function Visible(from, to)
	Trace.start, Trace.endpos = from, to
	util.TraceLine(Trace)
	return not TraceOut.Hit
end
local function Airborne(pos)
	Trace.start, Trace.endpos = pos, pos - UP * 300
	util.TraceLine(Trace)
	return not TraceOut.Hit
end

-- Every hostile-able target this second, with loneliness counted once (shared by all soldiers and missiles).
local function BuildCands(now)
	local out, units = {}, PB.Units.All()
	for _, u in ipairs(units) do
		-- a unit in its own base safe zone takes no ACF damage (sv_factions.lua) and does not fire: no target, no threat
		if u.Alive and u.Activated and IsValid(u.Baseplate) and u.Pos and not (u.InSafe and PB.CV.SafeZone:GetBool()) then
			local t = u.PB_ATTarget or { Key = u, Unit = u, Role = u.Role, Value = u.Price or 150 }
			u.PB_ATTarget = t
			local e = 0
			for _, o in ipairs(units) do
				if o ~= u and o.Alive and o.Base == u.Base and o.Pos and o.Pos:DistToSqr(u.Pos) < 1500 * 1500 then e = e + 1 end
			end
			t.Escorts = e
			out[#out + 1] = t
		end
	end
	for _, t in ipairs(Inf.PlayerTargets(now)) do if TAlive(t) then out[#out + 1] = t end end
	for _, t in ipairs(out) do t.P, t.V = TState(t) end
	Inf.ATCands, Inf.ATCandsAt = out, now
	return out
end
--- Shared target list, rebuilt at most once a second. Inf.ATHostile(Squad, T) says whether a squad may shoot it.
function Inf.ATTargets(now) if now - (Inf.ATCandsAt or -1) < 1 then return Inf.ATCands end return BuildCands(now) end
Inf.ATHostile = Hostile

-- Warhead ------------------------------------------------------------------------------------------------------
-- Missile kinds: a guided anti-tank rocket against ground targets and a Stinger against aircraft (ACF's FIM-92
-- warhead, HE, faster). The anti-tank warhead is the HEAT round, among ACF's rocket and missile specs, whose ACF
-- penetration (its ammo class' GetPenetration at its standoff) is nearest TargetPen mm. Each warhead is ACF's own round,
-- cached on first use; without one the missile ends in a plain blast (pb_at_filler).
local KINDS = {
	-- Law: "clos" (command to line of sight) or "pn" (proportional navigation, Nav = gain, Cone = seeker half-angle in
	-- degrees). Turn: degrees per second the airframe can turn. Proximity: fuse on proximity (else contact only).
	at = { Speed = SPEED, Law = "clos", Turn = 35, Model = "models/missiles/rs82.mdl", TargetPen = 400,
		Warheads = { { "ACF.Missiles.UnguidedRocket.RS82", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.FoldingFinRocket.80mm", "ACF.Ammunition.HEAT" },
			{ "ACF.Missiles.UnguidedRocket.SPG-9", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.Artillery.Type63", "ACF.Ammunition.HEAT" },
			{ "ACF.Missiles.AntiTankGuided.AT-3", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.AntiTankGuided.Ataka", "ACF.Ammunition.HEAT" },
			{ "ACF.Missiles.AntiTankGuided.AT-2", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.AntiTankGuided.BGM-71E", "ACF.Ammunition.HEAT" } } },
	aa = { Speed = 4500, Law = "pn", Nav = 3.5, Cone = 35, Turn = 90, Proximity = true, Model = "models/missiles/fim_92.mdl",
		Warheads = { { "ACF.Missiles.SurfaceToAir.FIM-92", "ACF.Ammunition.HE" }, { "ACF.Missiles.SurfaceToAir.FIM-92", "ACF.Ammunition.HEAT" } } },
}
Inf.ATKinds = KINDS
local function KindKey(ctx) return ctx == "air" and "aa" or "at" end
local STANDOFFS, NO_TUNING = { 0, 0.1, 0.2, 0.3, 0.45 }, { false } -- HEAT StandoffRatio values tried for TargetPen
local function WarheadOf(kind)
	if kind == KINDS.at then -- chosen again when pb_at_pen changes
		local want = PB.CV.ATPen:GetFloat()
		if kind.TargetPen ~= want then kind.TargetPen, kind.Data, kind.Pen, kind.From, kind.Tried = want, nil, nil, nil, nil end
	end
	if kind.Data ~= nil then return kind.Data end
	kind.Data = false
	local m = ACF and ACF.Missiles
	if not (m and m.CreateSpec and ACF.Ballistics and ACF.Ballistics.CreateBullet) then return false end
	local bestErr
	for _, w in ipairs(kind.Warheads) do
		for _, so in ipairs(kind.TargetPen and STANDOFFS or NO_TUNING) do
			local ok, spec = pcall(m.CreateSpec, { Missile = w[1], AmmoType = w[2], Ammo = so and { StandoffRatio = so } or nil })
			if ok and istable(spec) and istable(spec.BulletData) and spec.BulletData.AmmoType then
				if not kind.TargetPen then kind.Data, kind.From = spec.BulletData, w[1] break end
				local a = spec.Ammo
				local okP, pen = pcall(a.GetPenetration, a, spec.BulletData, spec.BulletData.Standoff)
				pen = okP and tonumber(pen)
				kind.Tried = kind.Tried or {}
				kind.Tried[w[1] .. " standoff " .. tostring(so)] = pen or false
				if pen and (not bestErr or math.abs(pen - kind.TargetPen) < bestErr) then
					bestErr, kind.Data, kind.Pen, kind.From = math.abs(pen - kind.TargetPen), spec.BulletData, pen, w[1]
				end
			end
		end
		if kind.Data and not kind.TargetPen then break end
	end
	MsgN(string.format("[PB] infantry %s warhead: %s", kind == KINDS.aa and "Stinger" or "anti-tank",
		kind.Data and string.format("ACF %s %.0f mm from %s%s", tostring(kind.Data.Type or kind.Data.AmmoType), kind.Data.Caliber * 10,
			tostring(kind.From), kind.Pen and string.format(", %.0f mm penetration", kind.Pen) or "") or "plain blast"))
	return kind.Data
end
Inf.ATWarheadOf = WarheadOf

local function Blast(m, pos)
	local filler = PB.CV.ATFiller:GetFloat()
	local owner = IsValid(m.Owner) and m.Owner or game.GetWorld()
	local ok = ACF and ACF.Damage and ACF.Damage.createExplosion and ACF.Damage.Objects and pcall(function()
		ACF.Damage.createExplosion(pos, filler, filler * 1.2, {}, ACF.Damage.Objects.DamageInfo(owner, m.Ent))
	end)
	if not ok then util.BlastDamage(m.Ent, owner, pos, 400, 400) end
end

-- Ends a missile. Dir = jet direction for a HEAT shot (nil = no shot, just a blast where it is).
local function Finish(m, pos, dir, why)
	local ent = m.Ent
	local data = dir and WarheadOf(KINDS[m.KindKey] or KINDS.at)
	local shot = false
	if data then
		shot = pcall(function()
			local b = table.Copy(data)
			b.Owner = IsValid(m.Owner) and m.Owner or game.GetWorld()
			b.Gun, b.Crate = ent, ent:EntIndex()
			b.Pos, b.Flight = pos - dir * 8, dir * 20000
			b.Filter = IsValid(m.Owner) and { ent, m.Owner } or { ent }
			b.DetonatorAngle = 91 -- like an ACF missile: always fires the jet on impact
			ACF.Ballistics.CreateBullet(b)
		end)
	end
	if not shot then Blast(m, pos) end
	local fx = EffectData()
	fx:SetOrigin(pos)
	util.Effect("Explosion", fx, true, true)
	hook.Run("PB_ATDetonated", m, pos, why)
	-- The ACF round names the body as its gun: keep it (hidden, still) until the jet is done.
	ent:SetNoDraw(true)
	ent:SetMoveType(MOVETYPE_NONE)
	ent:SetLocalVelocity(vector_origin)
	SafeRemoveEntityDelayed(ent, 1)
	m.Done, m.ReportAt = true, CurTime() + 4
	Inf.ATPending[#Inf.ATPending + 1] = m
end

local function Release(m)
	local k = m.Target and m.Target.Key
	local n = k and Inf.ATIncoming[k]
	if n then Inf.ATIncoming[k] = n > 1 and n - 1 or nil end
end

local MISSILE_MODEL = "models/weapons/w_missile_launch.mdl"
util.PrecacheModel(MISSILE_MODEL)
util.PrecacheModel("models/weapons/w_missile.mdl")

--- Launches a guided missile from a soldier at a target (see BuildCands). Returns true when it left the tube.
function Inf.LaunchMissile(npc, t, profile, ctx, rangeKey)
	if not (IsValid(npc) and t and TAlive(t)) or #Inf.Missiles >= MAX_LIVE then return false end
	local start = npc:GetPos() + Vector(0, 0, 60) + npc:GetForward() * 20
	-- PB's own body (lua/entities/pb_missile.lua): a Lua-created rpg_missile showed the ERROR model in singleplayer.
	local ent = ents.Create(scripted_ents.Get("pb_missile") and "pb_missile" or "rpg_missile")
	if not IsValid(ent) then return false end
	local kindKey = KindKey(ctx)
	local kind = KINDS[kindKey]
	local isAT = kindKey == "at"
	local speed = isAT and PB.CV.ATSpeed:GetFloat() or kind.Speed
	local tp, tv = TState(t)
	local lead = kind.Law == "pn" and Aim.LeadPoint(start, tp, tv, speed, 4) or tp
	local dir = (Aim.Waypoint(start, lead, profile) - start):GetNormalized()
	if profile == "top" then dir = (dir + UP * 0.6):GetNormalized() end -- leave the tube climbing
	ent:SetPos(start)
	ent:SetAngles(dir:Angle())
	ent:SetOwner(npc)
	ent:Spawn()
	if util.IsValidModel(kind.Model) then ent:SetModel(kind.Model) end
	ent:SetSolid(SOLID_NONE) -- PB's own sweep is the contact fuse; the engine's touch explosion would waste the warhead
	ent:SetLocalVelocity(dir * speed)
	ent.PB_ATMissile, ent.PB_Squad = true, npc.PB_Squad
	npc:EmitSound("Weapon_RPG.NPC_Single")
	local m = { Ent = ent, Owner = npc, Squad = npc.PB_Squad, Target = t, Born = CurTime(), Profile = profile, Ctx = ctx, KindKey = kindKey, Speed = speed,
		RangeKey = rangeKey, Weapon = "guided", Dmg = 0, Value = t.Value or 100, Turn = isAT and PB.CV.ATTurn:GetFloat() or kind.Turn }
	-- The gunner's error: a fixed offset of his sight line, up to pb_at_aim_error degrees, so a miss grows with range.
	local err = isAT and PB.CV.ATAimError:GetFloat() or 0
	if err > 0 then
		local e = VectorRand()
		e:Normalize()
		e:Mul(math.tan(math.rad(err)) * math.random())
		m.Err = e
	end
	ent.PB_ATM = m
	Inf.Missiles[#Inf.Missiles + 1] = m
	Inf.ATIncoming[t.Key] = (Inf.ATIncoming[t.Key] or 0) + 1
	hook.Run("PB_ATLaunched", npc, t.Unit or t, profile)
	return m
end

-- Soldiers choose and fire ---------------------------------------------------------------------------------------
-- Weapon (pack launcher or guided), profile and cadence are adaptive; after each launch the soldier scoots to cover
-- and, when his next target is hidden, runs to a firing spot (sv_infantry_cover.lua).
local function Fire(npc, squad, t, now, cool)
	local ctx = Airborne(t.P) and "air" or ((t.Role == "MBT" or t.Role == "SPG") and "armor" or "light")
	local hasSwep = Inf.SwepOf(npc) ~= nil
	-- Learned per target speed too: an unguided rocket that kills a parked IFV misses one doing 60 km/h.
	local fast = ctx ~= "air" and Aim.SpeedCtx(t.V) == "fast"
	local far = t.P:Distance(npc:GetPos()) > Aim.LaunchRange(PB.CV.ATRange:GetFloat(), t.Role, RangeF[squad.ATRangeKey] or 0.8)
	local weapon = hasSwep and not far and Select:Choose("w:" .. ctx .. (fast and ":fast" or ""), fast and WEAPONS_FAST or WEAPONS[ctx]) or "guided"
	local m
	if weapon == "swep" then
		local spd = Aim.SpeedCtx(t.V)
		m = Inf.FireSwep(npc, t, t.P, t.V or vector_origin, ctx, squad.ATRangeKey, ChooseLauncher(npc, spd))
		if m then m.SpeedCtx = spd end
	end
	if not m then m = Inf.LaunchMissile(npc, t, Select:Choose(ctx, PROFILES[ctx]) or "direct", ctx, squad.ATRangeKey) end
	if not m then return end
	local left = npc.PB_ATAmmo
	if left then
		npc.PB_ATAmmo = left - 1
		if left <= 1 then Inf.DisarmAT(npc) end -- out of missiles: a rifleman from now on
	end
	if m.Weapon == "swep" then -- the pack's missile flies itself: report its outcome after flight and jet time
		m.Done, m.ReportAt = true, now + 6
		Inf.ATPending[#Inf.ATPending + 1] = m
	end
	if not hasSwep or far then m.Weapon = nil end -- no weapon choice was made: nothing to learn
	m.CadKey = Select:Choose("cd:" .. ctx, CADENCE) or "normal"
	npc.PB_NextMissile = now + Aim.Cooldown(cool, m.CadKey, t.Value) * math.Rand(0.85, 1.15)
	Inf.Scoot(npc, squad, t.P, now)
end

local Buf, Q = {}, {}
PB.Sched.Every("infantry_at", 1, function(now)
	local cands
	local cool, reach = PB.CV.ATCooldown:GetFloat(), Reach()
	Inf.EachMember(function(npc, squad)
		if not (npc.PB_AT and IsValid(npc)) or now < (npc.PB_NextMissile or 0) or #Inf.Missiles >= MAX_LIVE then return end
		cands = cands or Inf.ATTargets(now)
		if now >= (squad.ATRangeUntil or 0) then
			squad.ATRangeKey, squad.ATRangeUntil = Select:Choose("range", RANGES) or "mid", now + 30
		end
		local eye = npc:GetPos() + Vector(0, 0, 60)
		local n = 0
		for _, t in ipairs(cands) do
			if Hostile(squad, t) then
				Q.Value, Q.Dist, Q.Range, Q.Escorts, Q.Incoming, Q.Need = t.Value, t.P:Distance(eye), reach, t.Escorts, Inf.ATIncoming[t.Key], Aim.Need(t.Role)
				local s = Aim.Score(Q)
				if s > 0 then
					n = n + 1
					local e = Buf[n] or {}
					Buf[n], e.S, e.T = e, s, t
				end
			end
		end
		local first
		for _ = 1, math.min(n, 3) do -- best first; at most three sight traces per soldier
			local c
			for i = 1, n do if Buf[i].S > 0 and (not c or Buf[i].S > c.S) then c = Buf[i] end end
			if not c then break end
			c.S = -1
			local t = c.T
			if Visible(eye, t.P) then
				if not squad.Comp then Inf.ComposeAT(squad, Aim.IsLight(t.Role) and "light" or "armor") end -- no intel at spawn
				Fire(npc, squad, t, now, cool)
				return
			end
			first = first or t.P
		end
		if first then Inf.SeekShot(npc, squad, first, now) end
	end)
end)

-- Guidance: lead the target, climb/dive by profile, fuse on proximity or contact --------------------------------------
local function Retarget(m, pos)
	if not m.Squad then return end
	for _, t in ipairs(Inf.ATCands) do
		if TAlive(t) and Hostile(m.Squad, t) and TEnt(t):GetPos():DistToSqr(pos) < 3000 * 3000 then
			m.Target = t
			Inf.ATIncoming[t.Key] = (Inf.ATIncoming[t.Key] or 0) + 1
			return t
		end
	end
end

local function Report(m)
	-- partial credit grows with damage dealt, so a weak warhead that only scratches scores below one that guts the target
	local outcome = m.Killed and 1 or (m.Dmg > 0 and math.min(0.6, 0.15 + m.Dmg / 300) or 0)
	local weight = m.Killed and math.Clamp(m.Value / 150, 0.5, 2) or 1 -- a kill of an expensive unit is worth more missiles
	local src = "sq:" .. tostring(m.Squad and m.Squad.Id or 0)
	if m.Ctx and m.Profile then Select:Report(m.Ctx, m.Profile, outcome, src, weight) end
	if m.RangeKey then Select:Report("range", m.RangeKey, outcome, src, weight) end
	if m.Ctx and m.Weapon then Select:Report("w:" .. m.Ctx, m.Weapon, outcome, src, weight) end
	if m.Launcher and m.SpeedCtx then Select:Report("l:" .. m.SpeedCtx, m.Launcher, outcome, src, weight) end
	if m.Ctx and m.CadKey then -- cost-aware: a launch that got its shooter killed is worth half
		local alive = IsValid(m.Owner) and m.Owner:Health() > 0
		Select:Report("cd:" .. m.Ctx, m.CadKey, outcome * (alive and 1 or 0.5), src, weight)
	end
	hook.Run("PB_ATOutcome", m, outcome)
end

-- Guidance ----------------------------------------------------------------------------------------------------------
local RAD = math.pi / 180
--- F turned toward W (unit vectors) by at most MaxDeg degrees.
local function TurnToward(f, w, maxDeg)
	local a = math.acos(math.Clamp(f:Dot(w), -1, 1))
	local lim = maxDeg * RAD
	if a <= lim then return w end
	local k = lim / a
	return (f * (1 - k) + w * k):GetNormalized()
end
--- The heading a missile wants this step; F (its heading) when it has no guidance.
local function Guide(m, kind, pos, f, t, speed)
	if not t then return f end
	local tp = TState(t)
	if kind.Law == "pn" then
		-- Infrared seeker: the target must be inside the cone and not behind terrain; heading change = Nav x LOS change.
		local ld = (tp - pos):GetNormalized()
		local prev = m.PrevLos or ld
		m.PrevLos = ld
		if f:Dot(ld) < math.cos(kind.Cone * RAD) or not Visible(pos, tp) then m.Locked = false return f end
		m.Locked = true
		return (f + (ld - prev) * kind.Nav):GetNormalized()
	end
	-- Command to line of sight: the gunner's sight line from his eyes to the target, a little ahead of the missile; no
	-- living gunner with the target in sight, no command.
	local g = m.Owner
	if not (IsValid(g) and g:Health() > 0) then return f end
	local eye = g:GetPos() + UP * 60
	if not Visible(eye, tp) then return f end
	local los = tp - eye
	local len = los:Length()
	if len < 1 then return f end
	local along = math.min((pos - eye):Length() + speed * 0.6, len)
	local cmd = eye + los * (along / len)
	local e = m.Err
	if e then cmd.x, cmd.y, cmd.z = cmd.x + e.x * along, cmd.y + e.y * along, cmd.z + e.z * along end
	if m.Profile == "top" then
		local left = len - along
		if left > Aim.DIVE then cmd.z = cmd.z + math.min(800, left * 0.3) end -- lofted line, dives as it closes
	end
	return (cmd - pos):GetNormalized()
end

PB.Sched.Every("infantry_missiles", STEP, function(now)
	local p = Inf.ATPending
	for i = #p, 1, -1 do
		if now >= p[i].ReportAt then Report(p[i]) table.remove(p, i) end
	end
	local items = Inf.Missiles
	for i = #items, 1, -1 do
		local m = items[i]
		local ent = m.Ent
		if not IsValid(ent) then
			hook.Run("PB_ATEnded", m, "vanished")
			Release(m)
			table.remove(items, i)
		else
			local pos = ent:GetPos()
			local t = m.Target
			if not (t and TAlive(t)) then
				Release(m)
				m.Target = nil
				t = Retarget(m, pos)
			end
			local why, dir
			local kind = KINDS[m.KindKey] or KINDS.at -- by name: a Lua reload replaces KINDS
			local speed = m.Speed or SPEED
			if now - m.Born > LIFE then
				why = "life"
			elseif kind.Proximity and t and pos:DistToSqr((TState(t))) < FUSE * FUSE then
				why, dir = "fuse", ((TState(t)) - pos):GetNormalized()
			else
				-- No target (lost, dead) or no guidance: the missile flies on as it points until it hits or burns out.
				local f = ent:GetForward()
				dir = TurnToward(f, Guide(m, kind, pos, f, t, speed), (m.Turn or kind.Turn) * STEP)
				Sweep.start, Sweep.endpos = pos, pos + dir * (speed * STEP * 1.2)
				Sweep.filter[1], Sweep.filter[2] = ent, m.Owner
				util.TraceLine(Sweep)
				if SweepOut.Hit then
					local hitE = SweepOut.Entity
					why = (t and IsValid(hitE) and (hitE.PB_Unit and hitE.PB_Unit == t.Unit or t.Con and Inf.ConOf(hitE) == t.Con)) and "impact_target"
						or (SweepOut.HitWorld and "impact_world" or "impact_other")
					pos = SweepOut.HitPos - dir * 20
				else
					ent:SetAngles(dir:Angle())
					ent:SetLocalVelocity(dir * speed)
				end
			end
			if why then
				Release(m)
				Finish(m, pos, why ~= "life" and dir or nil, why)
				table.remove(items, i)
			end
		end
	end
end)
