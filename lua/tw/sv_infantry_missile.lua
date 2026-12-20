-- The infantry's guided missile (fired by sv_infantry_at.lua): a tw_missile body with an ACF warhead, guided at 10 Hz
-- until it fuses, hits or burns out, then scored for the launch choices (Inf.ATSelect). Kinds, guidance laws and
-- warheads are described at KINDS below.
--
-- Cost: one 10 Hz job for every live missile (capped at MAX_LIVE).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf, Aim = TW.Infantry, TW.ATAim

Inf.Missiles = Inf.Missiles or {}
Inf.ATPending = Inf.ATPending or {}   -- ended missiles waiting for their damage/kill outcome
Inf.ATIncoming = Inf.ATIncoming or {} -- [target key] = missiles in flight

local FUSE, LIFE, MAX_LIVE, STEP = 220, 32, 16, 0.1
-- Arming distance: a warhead that meets something closer than this to the tube is a dud, as real rockets are (a gunner
-- whose rocket struck the cover in front of him killed himself).
local ARM = 160
Inf.ATMaxLive = MAX_LIVE
-- Anti-armour and anti-air soldiers launch at anything they can see: the guided missile reaches tw_at_speed x
-- (LIFE - 2) s. Past the adaptive launch range (tw_at_range x near/mid/far) only the guided missile flies far enough,
-- so it is used there. Anti-tank missiles take speed, turn rate, aim error and penetration from the tw_at_* settings.
function Inf.ATReach() return Inf.ATSpec(Inf.ATKinds.at, "Speed") * (LIFE - 2) end
local UP = Vector(0, 0, 1)
local Sweep = { mask = MASK_SHOT, output = {}, filter = {} }
local SweepOut = Sweep.output
local TEnt, TAlive, TState, TPos, Hostile, Visible = Inf.ATEnt, Inf.ATAlive, Inf.ATState, Inf.ATPos, Inf.ATHostile, Inf.ATVisible

-- Warhead ------------------------------------------------------------------------------------------------------
-- Missile kinds: a guided anti-tank rocket against ground targets and a Stinger against aircraft (ACF's FIM-92
-- warhead, HE, faster). The anti-tank warhead is the HEAT round, among ACF's rocket and missile specs, whose ACF
-- penetration (its ammo class' GetPenetration at its standoff) is nearest TargetPen mm. Each warhead is ACF's own round,
-- cached on first use; without one the missile ends in a plain blast (tw_at_filler).
local KINDS = {
	-- Law: "clos" (command to line of sight) or "pn" (proportional navigation, Nav = gain, Cone = seeker half-angle in
	-- degrees). Turn: degrees per second the airframe can turn. AimError: the gunner's sight-line error in degrees.
	-- Proximity: fuse on proximity (else contact only). CV: numbers read from a server setting at launch (Inf.ATSpec).
	at = { CV = { Speed = "ATSpeed", Turn = "ATTurn", AimError = "ATAimError" }, Law = "clos", Model = "models/missiles/rs82.mdl", TargetPen = 400,
		Warheads = { { "ACF.Missiles.UnguidedRocket.RS82", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.FoldingFinRocket.80mm", "ACF.Ammunition.HEAT" },
			{ "ACF.Missiles.UnguidedRocket.SPG-9", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.Artillery.Type63", "ACF.Ammunition.HEAT" },
			{ "ACF.Missiles.AntiTankGuided.AT-3", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.AntiTankGuided.Ataka", "ACF.Ammunition.HEAT" },
			{ "ACF.Missiles.AntiTankGuided.AT-2", "ACF.Ammunition.HEAT" }, { "ACF.Missiles.AntiTankGuided.BGM-71E", "ACF.Ammunition.HEAT" } } },
	aa = { Speed = 4500, AimError = 0, Law = "pn", Nav = 3.5, Cone = 35, Turn = 90, Proximity = true, Model = "models/missiles/fim_92.mdl",
		Warheads = { { "ACF.Missiles.SurfaceToAir.FIM-92", "ACF.Ammunition.HE" }, { "ACF.Missiles.SurfaceToAir.FIM-92", "ACF.Ammunition.HEAT" } } },
}
-- What the infantry warm-up pays at map start (sv_infantry_warmup.lua): live, the first guided launch cost 82 ms.
Inf.LAUNCH_SOUND = "Weapon_RPG.NPC_Single"
function Inf.MissileModels()
	local out = {}
	for _, kind in SortedPairs(KINDS) do out[#out + 1] = kind.Model end
	return out
end
Inf.ATKinds = KINDS
--- A kind's number Key: its server setting when the kind names one (KINDS.at.CV), else its own.
function Inf.ATSpec(kind, key)
	local cv = kind.CV and kind.CV[key]
	return cv and TW.CV[cv]:GetFloat() or kind[key]
end
local function KindKey(ctx) return ctx == "air" and "aa" or "at" end
local STANDOFFS, NO_TUNING = { 0, 0.1, 0.2, 0.3, 0.45 }, { false } -- HEAT StandoffRatio values tried for TargetPen
--- How far a warhead's penetration is from the target (lower is better): every round that reaches it beats every round
--- short of it, then the nearest. The nearest alone took a 382 mm round for a 400 mm target (live: tw_at_pen asks for
--- at least that much).
function Inf.PenScore(pen, target)
	if pen >= target then return pen - target end
	return 1e6 + target - pen
end
local PenScore = Inf.PenScore
local function WarheadOf(kind)
	if kind == KINDS.at then -- chosen again when tw_at_pen changes
		local want = TW.CV.ATPen:GetFloat()
		if kind.TargetPen ~= want then kind.TargetPen, kind.Data, kind.Pen, kind.From, kind.Tried = want, nil, nil, nil, nil end
	end
	if kind.Data ~= nil then return kind.Data end
	kind.Data = false
	local missiles = ACF and ACF.Missiles
	if not (missiles and missiles.CreateSpec and ACF.Ballistics and ACF.Ballistics.CreateBullet) then return false end
	local bestErr
	for _, warhead in ipairs(kind.Warheads) do
		for _, standoff in ipairs(kind.TargetPen and STANDOFFS or NO_TUNING) do
			local ok, spec = pcall(missiles.CreateSpec, { Missile = warhead[1], AmmoType = warhead[2], Ammo = standoff and { StandoffRatio = standoff } or nil })
			if ok and istable(spec) and istable(spec.BulletData) and spec.BulletData.AmmoType then
				if not kind.TargetPen then kind.Data, kind.From = spec.BulletData, warhead[1] break end
				local ammo = spec.Ammo
				local okP, pen = pcall(ammo.GetPenetration, ammo, spec.BulletData, spec.BulletData.Standoff)
				pen = okP and tonumber(pen)
				kind.Tried = kind.Tried or {}
				kind.Tried[warhead[1] .. " standoff " .. tostring(standoff)] = pen or false
				if pen and (not bestErr or PenScore(pen, kind.TargetPen) < bestErr) then
					bestErr, kind.Data, kind.Pen, kind.From = PenScore(pen, kind.TargetPen), spec.BulletData, pen, warhead[1]
				end
			end
		end
		if kind.Data and not kind.TargetPen then break end
	end
	TW.MsgN(string.format("[TW] infantry %s warhead: %s", kind == KINDS.aa and "Stinger" or "anti-tank",
		kind.Data and string.format("ACF %s %.0f mm from %s%s", tostring(kind.Data.Type or kind.Data.AmmoType), kind.Data.Caliber * 10,
			tostring(kind.From), kind.Pen and string.format(", %.0f mm penetration", kind.Pen) or "") or "plain blast"))
	return kind.Data
end
Inf.ATWarheadOf = WarheadOf

local function Blast(missile, pos) TW.Blast(pos, TW.CV.ATFiller:GetFloat(), missile.Owner, missile.Ent) end

-- Ends a missile. Dir = jet direction for a HEAT shot (nil = no shot, just a blast where it is).
local function Finish(missile, pos, dir, why)
	local ent = missile.Ent
	local armed = not missile.From or pos:DistToSqr(missile.From) >= ARM * ARM
	local data = armed and dir and WarheadOf(KINDS[missile.KindKey] or KINDS.at)
	local shot = false
	if data then
		shot = pcall(function()
			local bullet = table.Copy(data)
			bullet.Owner = IsValid(missile.Owner) and missile.Owner or game.GetWorld()
			bullet.Gun, bullet.Crate = ent, ent:EntIndex()
			bullet.Pos, bullet.Flight = pos - dir * 8, dir * 20000
			bullet.Filter = IsValid(missile.Owner) and { ent, missile.Owner } or { ent }
			bullet.DetonatorAngle = 91 -- like an ACF missile: always fires the jet on impact
			ACF.Ballistics.CreateBullet(bullet)
		end)
	end
	if not shot and armed then Blast(missile, pos) end
	if armed then
		local fx = EffectData()
		fx:SetOrigin(pos)
		util.Effect("Explosion", fx, true, true)
	end
	hook.Run("TW_ATDetonated", missile, pos, why)
	-- The ACF round names the body as its gun: keep it (hidden, still) until the jet is done.
	ent:SetNoDraw(true)
	ent:SetMoveType(MOVETYPE_NONE)
	ent:SetLocalVelocity(vector_origin)
	SafeRemoveEntityDelayed(ent, 1)
	missile.Done, missile.ReportAt = true, CurTime() + 4
	Inf.ATPending[#Inf.ATPending + 1] = missile
end

local function Release(missile)
	local key = missile.Target and missile.Target.Key
	local count = key and Inf.ATIncoming[key]
	if count then Inf.ATIncoming[key] = count > 1 and count - 1 or nil end
end

local MISSILE_MODEL = "models/weapons/w_missile_launch.mdl"
util.PrecacheModel(MISSILE_MODEL)
util.PrecacheModel("models/weapons/w_missile.mdl")

--- Launches a guided missile from a soldier at a target (see BuildCands). Returns true when it left the tube.
function Inf.LaunchMissile(npc, t, profile, ctx, rangeKey)
	if not (IsValid(npc) and t and TAlive(t)) or #Inf.Missiles >= MAX_LIVE then return false end
	local start = npc:GetPos() + Vector(0, 0, 60) + npc:GetForward() * 20
	-- TW's own body (lua/entities/tw_missile.lua): a Lua-created rpg_missile showed the ERROR model in singleplayer.
	local ent = ents.Create(scripted_ents.Get("tw_missile") and "tw_missile" or "rpg_missile")
	if not IsValid(ent) then return false end
	local kindKey = KindKey(ctx)
	local kind = KINDS[kindKey]
	local speed = Inf.ATSpec(kind, "Speed")
	local tp, tv = TState(t)
	local lead = kind.Law == "pn" and Aim.LeadPoint(start, tp, tv, speed, 4) or tp
	local dir = (Aim.Waypoint(start, lead, profile) - start):GetNormalized()
	if profile == "top" then dir = (dir + UP * 0.6):GetNormalized() end -- leave the tube climbing
	ent:SetPos(start)
	ent:SetAngles(dir:Angle())
	ent:SetOwner(npc)
	ent:Spawn()
	if util.IsValidModel(kind.Model) then ent:SetModel(kind.Model) end
	ent:SetSolid(SOLID_NONE) -- TW's own sweep is the contact fuse; the engine's touch explosion would waste the warhead
	ent:SetLocalVelocity(dir * speed)
	ent.TW_ATMissile, ent.TW_Squad = true, npc.TW_Squad
	local emit = TW.Emit or npc.EmitSound
	emit(npc, Inf.LAUNCH_SOUND)
	local missile = { Ent = ent, Owner = npc, Squad = npc.TW_Squad, Target = t, Born = CurTime(), From = start, Profile = profile, Ctx = ctx, KindKey = kindKey, Speed = speed,
		RangeKey = rangeKey, Weapon = "guided", Dmg = 0, Value = t.Value or 100, Turn = Inf.ATSpec(kind, "Turn") }
	-- The gunner's error: a fixed offset of his sight line, up to tw_at_aim_error degrees, so a miss grows with range.
	local err = Inf.ATSpec(kind, "AimError") * (TW.SkillScale and TW.SkillScale.Aim() or 1) -- tw_skill_aim widens it
	if err > 0 then
		local errVec = VectorRand()
		errVec:Normalize()
		errVec:Mul(math.tan(math.rad(err)) * math.random())
		missile.Err = errVec
	end
	ent.TW_ATM = missile
	Inf.Missiles[#Inf.Missiles + 1] = missile
	Inf.ATIncoming[t.Key] = (Inf.ATIncoming[t.Key] or 0) + 1
	hook.Run("TW_ATLaunched", npc, t.Unit or t, profile)
	return missile
end

-- Guidance: lead the target, climb/dive by profile, fuse on proximity or contact --------------------------------------
local function Retarget(missile, pos)
	if not missile.Squad then return end
	for _, target in ipairs(Inf.ATCands) do
		if TAlive(target) and Hostile(missile.Squad, target) and TEnt(target):GetPos():DistToSqr(pos) < 3000 * 3000 then
			missile.Target = target
			Inf.ATIncoming[target.Key] = (Inf.ATIncoming[target.Key] or 0) + 1
			return target
		end
	end
end

local function Report(missile)
	-- partial credit grows with damage dealt, so a weak warhead that only scratches scores below one that guts the target
	local outcome = missile.Killed and 1 or (missile.Dmg > 0 and math.min(0.6, 0.15 + missile.Dmg / 300) or 0)
	local weight = missile.Killed and math.Clamp(missile.Value / 150, 0.5, 2) or 1 -- a kill of an expensive unit is worth more missiles
	local src = "sq:" .. tostring(missile.Squad and missile.Squad.Id or 0)
	if missile.Ctx and missile.Profile then Inf.ATSelect:Report(missile.Ctx, missile.Profile, outcome, src, weight) end
	if missile.RangeKey then Inf.ATSelect:Report("range", missile.RangeKey, outcome, src, weight) end
	if missile.Ctx and missile.Weapon then Inf.ATSelect:Report("w:" .. missile.Ctx, missile.Weapon, outcome, src, weight) end
	if missile.Launcher and missile.SpeedCtx then Inf.ATSelect:Report("l:" .. missile.SpeedCtx, missile.Launcher, outcome, src, weight) end
	if missile.Ctx and missile.CadKey then -- cost-aware: a launch that got its shooter killed is worth half
		local alive = IsValid(missile.Owner) and missile.Owner:Health() > 0
		Inf.ATSelect:Report("cd:" .. missile.Ctx, missile.CadKey, outcome * (alive and 1 or 0.5), src, weight)
	end
	hook.Run("TW_ATOutcome", missile, outcome)
end

-- Guidance ----------------------------------------------------------------------------------------------------------
local RAD = math.pi / 180
--- F turned toward W (unit vectors) by at most MaxDeg degrees.
local function TurnToward(heading, wanted, maxDeg)
	local turnAngle = math.acos(math.Clamp(heading:Dot(wanted), -1, 1))
	local lim = maxDeg * RAD
	if turnAngle <= lim then return wanted end
	local frac = lim / turnAngle
	return (heading * (1 - frac) + wanted * frac):GetNormalized()
end
--- The heading a missile wants this step toward target position Tp; F (its heading) when it has no guidance.
local function Guide(m, kind, pos, f, tp, speed)
	if not tp then return f end
	if kind.Law == "pn" then
		-- Infrared seeker: the target must be inside the cone and not behind terrain; heading change = Nav x LOS change.
		local losDir = (tp - pos):GetNormalized()
		local prev = m.PrevLos or losDir
		m.PrevLos = losDir
		if f:Dot(losDir) < math.cos(kind.Cone * RAD) or not Visible(pos, tp) then m.Locked = false return f end
		m.Locked = true
		return (f + (losDir - prev) * kind.Nav):GetNormalized()
	end
	-- Command to line of sight: the gunner's sight line from his eyes to the target, a little ahead of the missile; no
	-- living gunner with the target in sight, no command.
	local gunner = m.Owner
	if not (IsValid(gunner) and gunner:Health() > 0) then return f end
	local eye = gunner:GetPos() + UP * 60
	if not Visible(eye, tp) then return f end
	local los = tp - eye
	local len = los:Length()
	if len < 1 then return f end
	local along = math.min((pos - eye):Length() + speed * 0.6, len)
	local cmd = eye + los * (along / len)
	local errVec = m.Err
	if errVec then cmd.x, cmd.y, cmd.z = cmd.x + errVec.x * along, cmd.y + errVec.y * along, cmd.z + errVec.z * along end
	if m.Profile == "top" then
		local left = len - along
		if left > Aim.DIVE then cmd.z = cmd.z + math.min(800, left * 0.3) end -- lofted line, dives as it closes
	end
	return (cmd - pos):GetNormalized()
end

timer.Create("TW_InfantryMissiles", STEP, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local now = CurTime()
	local pending = Inf.ATPending
	for i = #pending, 1, -1 do
		if now >= pending[i].ReportAt then Report(pending[i]) table.remove(pending, i) end
	end
	local items = Inf.Missiles
	for i = #items, 1, -1 do
		local m = items[i]
		local ent = m.Ent
		if not IsValid(ent) then
			hook.Run("TW_ATEnded", m, "vanished")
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
			local speed, tp = m.Speed, t and TPos(t)
			if now - m.Born > LIFE then
				why = "life"
			elseif kind.Proximity and tp and pos:DistToSqr(tp) < FUSE * FUSE then
				why, dir = "fuse", (tp - pos):GetNormalized()
			else
				-- No target (lost, dead) or no guidance: the missile flies on as it points until it hits or burns out.
				local f = ent:GetForward()
				dir = TurnToward(f, Guide(m, kind, pos, f, tp, speed), m.Turn * STEP)
				Sweep.start, Sweep.endpos = pos, pos + dir * (speed * STEP * 1.2)
				Sweep.filter[1], Sweep.filter[2] = ent, m.Owner
				util.TraceLine(Sweep)
				if SweepOut.Hit then
					local hitE = SweepOut.Entity
					why = (t and IsValid(hitE) and (hitE.TW_Unit and hitE.TW_Unit == t.Unit or t.Con and Inf.ConOf(hitE) == t.Con)) and "impact_target"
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
