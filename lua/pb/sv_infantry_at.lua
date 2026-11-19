-- Anti-armour and anti-air infantry: soldiers marked PB_AT launch a PB-guided missile (a pb_missile body) at the
-- best hostile contraption in range: PB vehicles and players' vehicles or aircraft. Lone valuable targets come first and
-- squads focus fire until a target has the missiles it needs (sv_infantry_aim.lua). Guidance leads the target and can
-- dive onto the roof; the warhead is ACF's own HEAT round of a real ATGM (ACF.Missiles spec, shaped-charge jet), with a
-- plain ACF explosion as fallback. With the ACF SWEP pack a soldier may fire the pack's own launcher instead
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

local SPEED, TURN, FUSE, LIFE, MAX_LIVE, STEP = 1900, 0.4, 260, 9, 16, 0.1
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
local function ChooseLauncher(NPC, SpeedCtx)
	Inf.HeldLaunchers(NPC, Held)
	for I = #LOpts, 1, -1 do LOpts[I] = nil end
	local Pri = LAUNCHERS[SpeedCtx]
	for I, C in ipairs(Held) do
		local O = LPool[I] or {}
		LPool[I], O.Key, O.Prior = O, C, Pri[C] or 0.3
		LOpts[I] = O
	end
	return #LOpts > 0 and Select:Choose("l:" .. SpeedCtx, LOpts) or nil
end

-- Targets: { Key, Unit? , Ent?, Ply?, Con?, Role, Value, Escorts } ----------------------------------------------------
local function TEnt(T) if T.Unit then return T.Unit.Baseplate end return T.Ent end
local function TAlive(T)
	if T.Unit then return T.Unit.Alive and IsValid(T.Unit.Baseplate) end
	return IsValid(T.Ent) and (not T.Ply or IsValid(T.Ply))
end
local function TState(T)
	local E = TEnt(T)
	local Ph = E:GetPhysicsObject()
	return E:WorldSpaceCenter() + UP * 24, IsValid(Ph) and Ph:GetVelocity() or E:GetVelocity()
end
local function Hostile(Squad, T)
	local Base = Squad.Base
	if not IsValid(Base) then return false end
	if T.Unit then return PB.BasesHostile(Base, T.Unit.Base) end
	return PB.PlayerHostileTo(T.Ply, Base)
end
local function Visible(From, To)
	Trace.start, Trace.endpos = From, To
	util.TraceLine(Trace)
	return not TraceOut.Hit
end
local function Airborne(Pos)
	Trace.start, Trace.endpos = Pos, Pos - UP * 300
	util.TraceLine(Trace)
	return not TraceOut.Hit
end

-- Every hostile-able target this second, with loneliness counted once (shared by all soldiers and missiles).
local function BuildCands(Now)
	local Out, Units = {}, PB.Units.All()
	for _, U in ipairs(Units) do
		-- a unit in its own base safe zone takes no ACF damage (sv_factions.lua) and does not fire: no target, no threat
		if U.Alive and U.Activated and IsValid(U.Baseplate) and U.Pos and not (U.InSafe and PB.CV.SafeZone:GetBool()) then
			local T = U.PB_ATTarget or { Key = U, Unit = U, Role = U.Role, Value = U.Price or 150 }
			U.PB_ATTarget = T
			local E = 0
			for _, O in ipairs(Units) do
				if O ~= U and O.Alive and O.Base == U.Base and O.Pos and O.Pos:DistToSqr(U.Pos) < 1500 * 1500 then E = E + 1 end
			end
			T.Escorts = E
			Out[#Out + 1] = T
		end
	end
	for _, T in ipairs(Inf.PlayerTargets(Now)) do if TAlive(T) then Out[#Out + 1] = T end end
	for _, T in ipairs(Out) do T.P, T.V = TState(T) end
	Inf.ATCands, Inf.ATCandsAt = Out, Now
	return Out
end
--- Shared target list, rebuilt at most once a second. Inf.ATHostile(Squad, T) says whether a squad may shoot it.
function Inf.ATTargets(Now) if Now - (Inf.ATCandsAt or -1) < 1 then return Inf.ATCands end return BuildCands(Now) end
Inf.ATHostile = Hostile

-- Warhead ------------------------------------------------------------------------------------------------------
local WARHEADS = { "ACF.Missiles.AntiTankGuided.9M133", "ACF.Missiles.AntiTankGuided.AGM-114", "ACF.Missiles.AntiTankGuided.BGM-71E" }
local HEAT -- cached BulletData of a real ATGM's HEAT round, false when ACF cannot build one
local function HeatData()
	if HEAT ~= nil then return HEAT end
	HEAT = false
	local M = ACF and ACF.Missiles
	if not (M and M.CreateSpec and ACF.Ballistics and ACF.Ballistics.CreateBullet) then return HEAT end
	for _, Id in ipairs(WARHEADS) do
		local Ok, Spec = pcall(M.CreateSpec, { Missile = Id, AmmoType = "ACF.Ammunition.HEAT" })
		if Ok and istable(Spec) and istable(Spec.BulletData) and Spec.BulletData.AmmoType then HEAT = Spec.BulletData break end
	end
	MsgN("[PB] infantry missile warhead: " .. (HEAT and string.format("ACF HEAT %.0f mm", HEAT.Caliber * 10) or "plain ACF explosion (no ACF missile spec)"))
	return HEAT
end

local function Blast(M, Pos)
	local Filler = PB.CV.ATFiller:GetFloat()
	local Owner = IsValid(M.Owner) and M.Owner or game.GetWorld()
	local Ok = ACF and ACF.Damage and ACF.Damage.createExplosion and ACF.Damage.Objects and pcall(function()
		ACF.Damage.createExplosion(Pos, Filler, Filler * 1.2, {}, ACF.Damage.Objects.DamageInfo(Owner, M.Ent))
	end)
	if not Ok then util.BlastDamage(M.Ent, Owner, Pos, 400, 400) end
end

-- Ends a missile. Dir = jet direction for a HEAT shot (nil = no shot, just a blast where it is).
local function Finish(M, Pos, Dir, Why)
	local Ent = M.Ent
	local Data = Dir and HeatData()
	local Shot = false
	if Data then
		Shot = pcall(function()
			local B = table.Copy(Data)
			B.Owner = IsValid(M.Owner) and M.Owner or game.GetWorld()
			B.Gun, B.Crate = Ent, Ent:EntIndex()
			B.Pos, B.Flight = Pos - Dir * 8, Dir * 20000
			B.Filter = IsValid(M.Owner) and { Ent, M.Owner } or { Ent }
			B.DetonatorAngle = 91 -- like an ACF missile: always fires the jet on impact
			ACF.Ballistics.CreateBullet(B)
		end)
	end
	if not Shot then Blast(M, Pos) end
	local Fx = EffectData()
	Fx:SetOrigin(Pos)
	util.Effect("Explosion", Fx, true, true)
	hook.Run("PB_ATDetonated", M, Pos, Why)
	-- The ACF round names the body as its gun: keep it (hidden, still) until the jet is done.
	Ent:SetNoDraw(true)
	Ent:SetMoveType(MOVETYPE_NONE)
	Ent:SetLocalVelocity(vector_origin)
	SafeRemoveEntityDelayed(Ent, 1)
	M.Done, M.ReportAt = true, CurTime() + 4
	Inf.ATPending[#Inf.ATPending + 1] = M
end

local function Release(M)
	local K = M.Target and M.Target.Key
	local N = K and Inf.ATIncoming[K]
	if N then Inf.ATIncoming[K] = N > 1 and N - 1 or nil end
end

local MISSILE_MODEL = "models/weapons/w_missile_launch.mdl"
util.PrecacheModel(MISSILE_MODEL)
util.PrecacheModel("models/weapons/w_missile.mdl")

--- Launches a guided missile from a soldier at a target (see BuildCands). Returns true when it left the tube.
function Inf.LaunchMissile(NPC, T, Profile, Ctx, RangeKey)
	if not (IsValid(NPC) and T and TAlive(T)) or #Inf.Missiles >= MAX_LIVE then return false end
	local Start = NPC:GetPos() + Vector(0, 0, 60) + NPC:GetForward() * 20
	-- PB's own body (lua/entities/pb_missile.lua): a Lua-created rpg_missile showed the ERROR model in singleplayer.
	local Ent = ents.Create(scripted_ents.Get("pb_missile") and "pb_missile" or "rpg_missile")
	if not IsValid(Ent) then return false end
	local TP, TV = TState(T)
	local Lead = Aim.LeadPoint(Start, TP, TV, SPEED, 4)
	local Dir = (Aim.Waypoint(Start, Lead, Profile) - Start):GetNormalized()
	if Profile == "top" then Dir = (Dir + UP * 0.6):GetNormalized() end -- leave the tube climbing
	Ent:SetPos(Start)
	Ent:SetAngles(Dir:Angle())
	Ent:SetOwner(NPC)
	Ent:Spawn()
	Ent:SetSolid(SOLID_NONE) -- PB's own sweep is the contact fuse; the engine's touch explosion would waste the warhead
	Ent:SetLocalVelocity(Dir * SPEED)
	Ent.PB_ATMissile, Ent.PB_Squad = true, NPC.PB_Squad
	NPC:EmitSound("Weapon_RPG.NPC_Single")
	local M = { Ent = Ent, Owner = NPC, Squad = NPC.PB_Squad, Target = T, Born = CurTime(), Profile = Profile, Ctx = Ctx,
		RangeKey = RangeKey, Weapon = "guided", Dmg = 0, Value = T.Value or 100 }
	Ent.PB_ATM = M
	Inf.Missiles[#Inf.Missiles + 1] = M
	Inf.ATIncoming[T.Key] = (Inf.ATIncoming[T.Key] or 0) + 1
	hook.Run("PB_ATLaunched", NPC, T.Unit or T, Profile)
	return M
end

-- Soldiers choose and fire ---------------------------------------------------------------------------------------
-- Weapon (pack launcher or guided), profile and cadence are adaptive; after each launch the soldier scoots to cover
-- and, when his next target is hidden, runs to a firing spot (sv_infantry_cover.lua).
local function Fire(NPC, Squad, T, Now, Cool)
	local Ctx = Airborne(T.P) and "air" or ((T.Role == "MBT" or T.Role == "SPG") and "armor" or "light")
	local HasSwep = Inf.SwepOf(NPC) ~= nil
	-- Learned per target speed too: an unguided rocket that kills a parked IFV misses one doing 60 km/h.
	local Fast = Ctx ~= "air" and Aim.SpeedCtx(T.V) == "fast"
	local Weapon = HasSwep and Select:Choose("w:" .. Ctx .. (Fast and ":fast" or ""), Fast and WEAPONS_FAST or WEAPONS[Ctx]) or "guided"
	local M
	if Weapon == "swep" then
		local Spd = Aim.SpeedCtx(T.V)
		M = Inf.FireSwep(NPC, T, T.P, T.V or vector_origin, Ctx, Squad.ATRangeKey, ChooseLauncher(NPC, Spd))
		if M then M.SpeedCtx = Spd end
	end
	if not M then M = Inf.LaunchMissile(NPC, T, Select:Choose(Ctx, PROFILES[Ctx]) or "direct", Ctx, Squad.ATRangeKey) end
	if not M then return end
	if M.Weapon == "swep" then -- the pack's missile flies itself: report its outcome after flight and jet time
		M.Done, M.ReportAt = true, Now + 6
		Inf.ATPending[#Inf.ATPending + 1] = M
	end
	if not HasSwep then M.Weapon = nil end -- no weapon choice was made: nothing to learn
	M.CadKey = Select:Choose("cd:" .. Ctx, CADENCE) or "normal"
	NPC.PB_NextMissile = Now + Aim.Cooldown(Cool, M.CadKey, T.Value) * math.Rand(0.85, 1.15)
	Inf.Scoot(NPC, Squad, T.P, Now)
end

local Buf, Q = {}, {}
PB.Sched.Every("infantry_at", 1, function(Now)
	local Cands
	local MaxRange = PB.CV.ATRange:GetFloat()
	local Cool = PB.CV.ATCooldown:GetFloat()
	Inf.EachMember(function(NPC, Squad)
		if not (NPC.PB_AT and IsValid(NPC)) or Now < (NPC.PB_NextMissile or 0) or #Inf.Missiles >= MAX_LIVE then return end
		Cands = Cands or Inf.ATTargets(Now)
		if Now >= (Squad.ATRangeUntil or 0) then
			Squad.ATRangeKey, Squad.ATRangeUntil = Select:Choose("range", RANGES) or "mid", Now + 30
		end
		local RF = RangeF[Squad.ATRangeKey] or 0.8
		local Eye = NPC:GetPos() + Vector(0, 0, 60)
		local N = 0
		for _, T in ipairs(Cands) do
			if Hostile(Squad, T) then
				Q.Value, Q.Dist, Q.Range, Q.Escorts, Q.Incoming, Q.Need = T.Value, T.P:Distance(Eye), Aim.LaunchRange(MaxRange, T.Role, RF), T.Escorts, Inf.ATIncoming[T.Key], Aim.Need(T.Role)
				local S = Aim.Score(Q)
				if S > 0 then
					N = N + 1
					local E = Buf[N] or {}
					Buf[N], E.S, E.T = E, S, T
				end
			end
		end
		local First
		for _ = 1, math.min(N, 3) do -- best first; at most three sight traces per soldier
			local C
			for I = 1, N do if Buf[I].S > 0 and (not C or Buf[I].S > C.S) then C = Buf[I] end end
			if not C then break end
			C.S = -1
			local T = C.T
			if Visible(Eye, T.P) then
				if not Squad.Comp then Inf.ComposeAT(Squad, Aim.IsLight(T.Role) and "light" or "armor") end -- no intel at spawn
				Fire(NPC, Squad, T, Now, Cool)
				return
			end
			First = First or T.P
		end
		if First then Inf.SeekShot(NPC, Squad, First, Now) end
	end)
end)

-- Guidance: lead the target, climb/dive by profile, fuse on proximity or contact --------------------------------------
local function Retarget(M, Pos)
	if not M.Squad then return end
	for _, T in ipairs(Inf.ATCands) do
		if TAlive(T) and Hostile(M.Squad, T) and TEnt(T):GetPos():DistToSqr(Pos) < 3000 * 3000 then
			M.Target = T
			Inf.ATIncoming[T.Key] = (Inf.ATIncoming[T.Key] or 0) + 1
			return T
		end
	end
end

local function Report(M)
	-- partial credit grows with damage dealt, so a weak warhead that only scratches scores below one that guts the target
	local Outcome = M.Killed and 1 or (M.Dmg > 0 and math.min(0.6, 0.15 + M.Dmg / 300) or 0)
	local Weight = M.Killed and math.Clamp(M.Value / 150, 0.5, 2) or 1 -- a kill of an expensive unit is worth more missiles
	local Src = "sq:" .. tostring(M.Squad and M.Squad.Id or 0)
	if M.Ctx and M.Profile then Select:Report(M.Ctx, M.Profile, Outcome, Src, Weight) end
	if M.RangeKey then Select:Report("range", M.RangeKey, Outcome, Src, Weight) end
	if M.Ctx and M.Weapon then Select:Report("w:" .. M.Ctx, M.Weapon, Outcome, Src, Weight) end
	if M.Launcher and M.SpeedCtx then Select:Report("l:" .. M.SpeedCtx, M.Launcher, Outcome, Src, Weight) end
	if M.Ctx and M.CadKey then -- cost-aware: a launch that got its shooter killed is worth half
		local Alive = IsValid(M.Owner) and M.Owner:Health() > 0
		Select:Report("cd:" .. M.Ctx, M.CadKey, Outcome * (Alive and 1 or 0.5), Src, Weight)
	end
	hook.Run("PB_ATOutcome", M, Outcome)
end

PB.Sched.Every("infantry_missiles", STEP, function(Now)
	local P = Inf.ATPending
	for I = #P, 1, -1 do
		if Now >= P[I].ReportAt then Report(P[I]) table.remove(P, I) end
	end
	local List = Inf.Missiles
	for I = #List, 1, -1 do
		local M = List[I]
		local Ent = M.Ent
		if not IsValid(Ent) then
			hook.Run("PB_ATEnded", M, "vanished")
			Release(M)
			table.remove(List, I)
		else
			local Pos = Ent:GetPos()
			local T = M.Target
			if not (T and TAlive(T)) then
				Release(M)
				M.Target = nil
				T = Retarget(M, Pos)
			end
			local Why, Dir
			if not T then
				Why = "lost"
			elseif Now - M.Born > LIFE then
				Why = "life"
			else
				local TP, TV = TState(T)
				local Lead = Aim.LeadPoint(Pos, TP, TV, SPEED, 4)
				if Pos:DistToSqr(TP) < FUSE * FUSE then
					Why, Dir = "fuse", (TP - UP * 24 - Pos):GetNormalized() -- the jet is near-instant: aim it at the hull centre, not the lead point
				else
					local Want = (Aim.Waypoint(Pos, Lead, M.Profile) - Pos):GetNormalized()
					Dir = (Ent:GetForward() * (1 - TURN) + Want * TURN):GetNormalized()
					Sweep.start, Sweep.endpos = Pos, Pos + Dir * (SPEED * STEP * 1.2)
					Sweep.filter[1], Sweep.filter[2] = Ent, M.Owner
					util.TraceLine(Sweep)
					if SweepOut.Hit then
						local HitE = SweepOut.Entity
						Why = (IsValid(HitE) and (HitE.PB_Unit and HitE.PB_Unit == T.Unit or T.Con and Inf.ConOf(HitE) == T.Con)) and "impact_target"
							or (SweepOut.HitWorld and "impact_world" or "impact_other")
						Pos = SweepOut.HitPos - Dir * 20
					else
						Ent:SetAngles(Dir:Angle())
						Ent:SetLocalVelocity(Dir * SPEED)
					end
				end
			end
			if Why then
				Release(M)
				Finish(M, Pos, (Why ~= "lost" and Why ~= "life") and Dir or nil, Why)
				table.remove(List, I)
			end
		end
	end
end)
