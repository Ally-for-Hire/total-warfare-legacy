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
-- This file: launcher, weapon, range and cadence choice and the 1 Hz firing job. The missile body, warhead and guidance
-- are sv_infantry_missile.lua (one 10 Hz job for every live missile, capped).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf, Aim = PB.Infantry, PB.ATAim

Inf.ATCands = Inf.ATCands or {}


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

-- Targets (sv_infantry_targets.lua) and the missile (sv_infantry_missile.lua).
local Hostile, Visible, Airborne = Inf.ATHostile, Inf.ATVisible, Inf.ATAirborne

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
		local done = PB.Sched.Span("at.swep")
		m = Inf.FireSwep(npc, t, t.P, t.V or vector_origin, ctx, squad.ATRangeKey, ChooseLauncher(npc, spd))
		done()
		if m then m.SpeedCtx = spd end
	end
	if not m then local done = PB.Sched.Span("at.missile") m = Inf.LaunchMissile(npc, t, Select:Choose(ctx, PROFILES[ctx]) or "direct", ctx, squad.ATRangeKey) done() end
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
	local done = PB.Sched.Span("at.scoot")
	Inf.Scoot(npc, squad, t.P, now)
	done()
end

-- A launch is held while the shooter or a soldier of a side his is not at war with stands where the warhead lands.
local BLAST_HOLD = 250
local Friends = {}
local function BlastClear(npc, squad, at)
	local n = 0
	for _, s in ipairs(Inf.Squads) do
		if not PB.BasesHostile(s.Base, squad.Base) then
			for _, o in ipairs(s.Members) do
				if o ~= npc and IsValid(o) then
					n = n + 1
					Friends[n] = o:GetPos()
				end
			end
		end
	end
	for i = #Friends, n + 1, -1 do Friends[i] = nil end
	return PB.NetCheck.BlastClear(at, npc:GetPos(), Friends, BLAST_HOLD)
end

local Buf, Q = {}, {}
PB.Sched.Every("infantry_at", 1, function(now)
	local cands
	local cool, reach = PB.CV.ATCooldown:GetFloat(), Inf.ATReach()
	Inf.EachMember(function(npc, squad)
		if not (npc.PB_AT and IsValid(npc)) or now < (npc.PB_NextMissile or 0) or #Inf.Missiles >= Inf.ATMaxLive then return end
		if not cands then local done = PB.Sched.Span("at.targets") cands = Inf.ATTargets(now) done() end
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
			local seen = Visible(eye, t.P)
			if seen and BlastClear(npc, squad, t.P) then
				if not squad.Comp then Inf.ComposeAT(squad, Aim.IsLight(t.Role) and "light" or "armor") end -- no intel at spawn
				local done = PB.Sched.Span("at.fire") -- spans: slow-tick records name the costly step (rare events only)
				Fire(npc, squad, t, now, cool)
				done()
				return
			end
			if not seen then first = first or t.P end
		end
		if first then local done = PB.Sched.Span("at.seek") Inf.SeekShot(npc, squad, first, now) done() end
	end)
end)
