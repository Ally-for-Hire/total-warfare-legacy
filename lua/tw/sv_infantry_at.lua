-- Anti-armour and anti-air infantry: soldiers marked TW_AT launch a TW-guided missile (a tw_missile body) at the
-- best hostile contraption in range: TW vehicles and players' vehicles or aircraft. Lone valuable targets come first and
-- squads focus fire until a target has the missiles it needs (sv_infantry_aim.lua). Two kinds (KINDS): a guided SMAW
-- against ground targets, command-to-line-of-sight (it rides the gunner's sight line, can loft for a top attack, flies
-- straight on when the gunner dies or loses sight, contact fuse), and a Stinger against aircraft, infrared homing by
-- proportional navigation (seeker cone, lock lost behind terrain, proximity fuse). Both turn at a limited rate, so a
-- crossing or dodging target can be missed. Warheads are ACF's own rounds (ACF.Missiles specs), with a plain ACF
-- explosion as fallback. With the ACF SWEP pack a soldier may fire the pack's own launcher instead
-- (sv_infantry_swep.lua). Weapon, launch range, attack profile and cadence are adaptive (TW.Adapt), scored by hit/kill;
-- after each launch the soldier scoots to cover (sv_infantry_cover.lua).
--
-- This file: launcher, weapon, range and cadence choice and the 1 Hz firing job. The missile body, warhead and guidance
-- are sv_infantry_missile.lua (one 10 Hz job for every live missile, capped).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf, Aim = TW.Infantry, TW.ATAim

Inf.ATCands = Inf.ATCands or {}


Inf.ATSelect = Inf.ATSelect or TW.Adapt.New({ Decay = 0.95, Floor = 0.15 })
local Select = Inf.ATSelect
local PROFILES = { armor = { { Key = "top", Prior = 0.6 }, { Key = "direct", Prior = 0.45 } },
	light = { { Key = "top", Prior = 0.45 }, { Key = "direct", Prior = 0.55 } },
	air = { { Key = "direct", Prior = 0.7 }, { Key = "top", Prior = 0.1 } } }
local RANGES = { { Key = "near", Prior = 0.55, F = 0.55 }, { Key = "mid", Prior = 0.55, F = 0.8 }, { Key = "far", Prior = 0.45, F = 1 } }
local RangeF = {}
for _, range in ipairs(RANGES) do RangeF[range.Key] = range.F end
-- Which weapon (with the pack: its ACF launcher or TW's guided missile) and how fast to fire again. Cadence is
-- cost-aware: the cooldown also scales with the target's value, and a shooter killed before the report halves the score.
local WEAPONS_FAST = { { Key = "guided", Prior = 0.7 }, { Key = "swep", Prior = 0.4 } } -- fast ground targets: guidance first
local WEAPONS = { armor = { { Key = "guided", Prior = 0.6 }, { Key = "swep", Prior = 0.45 } },
	light = { { Key = "swep", Prior = 0.55 }, { Key = "guided", Prior = 0.5 } }, air = { { Key = "guided", Prior = 0.7 } } }
local CADENCE = Aim.CADENCE
-- Which pack launcher (TW.Adapt context "l:<fast|slow>", target ground speed): the 208 m/s SMAW leads a fast vehicle
-- best; against slow ones the heavier panzerschreck jet competes. Only launchers the soldier holds are offered.
local LAUNCHERS = { fast = { weapon_acf3r_smaw = 0.65, weapon_acf_panzerschreck = 0.45, weapon_acf_bazooka = 0.3 },
	slow = { weapon_acf3r_smaw = 0.55, weapon_acf_panzerschreck = 0.55, weapon_acf_bazooka = 0.4 } }
local Held, LPool, LOpts = {}, {}, {}
local function ChooseLauncher(npc, speedCtx)
	Inf.HeldLaunchers(npc, Held)
	for i = #LOpts, 1, -1 do LOpts[i] = nil end
	local pri = LAUNCHERS[speedCtx]
	for i, launcher in ipairs(Held) do
		local option = LPool[i] or {}
		LPool[i], option.Key, option.Prior = option, launcher, pri[launcher] or 0.3
		LOpts[i] = option
	end
	return #LOpts > 0 and Select:Choose("l:" .. speedCtx, LOpts) or nil
end

-- Targets (sv_infantry_targets.lua) and the missile (sv_infantry_missile.lua).
local Hostile, Visible, Airborne = Inf.ATHostile, Inf.ATVisible, Inf.ATAirborne

-- Soldiers choose and fire ---------------------------------------------------------------------------------------
-- Weapon (pack launcher or guided), profile and cadence are adaptive; after each launch the soldier scoots to cover
-- and, when his next target is hidden, runs to a firing spot (sv_infantry_cover.lua).
local function Fire(npc, squad, target, now, cool)
	local ctx = Airborne(target.P) and "air" or ((target.Role == "MBT" or target.Role == "SPG") and "armor" or "light")
	local hasSwep = Inf.SwepOf(npc) ~= nil
	-- Learned per target speed too: an unguided rocket that kills a parked IFV misses one doing 60 km/h.
	local fast = ctx ~= "air" and Aim.SpeedCtx(target.V) == "fast"
	local far = target.P:Distance(npc:GetPos()) > Aim.LaunchRange(TW.CV.ATRange:GetFloat(), target.Role, RangeF[squad.ATRangeKey] or 0.8)
	local weapon = hasSwep and not far and Select:Choose("w:" .. ctx .. (fast and ":fast" or ""), fast and WEAPONS_FAST or WEAPONS[ctx]) or "guided"
	local missile
	local tube = ctx ~= "air" and Inf.TubeFor and Inf.TubeFor(npc, target) -- ACF vehicles: the SMAW (sv_infantry_tube.lua)
	if tube then
		missile = Inf.FireTube(npc, tube, target, ctx, squad.ATRangeKey)
		if not missile then Inf.SeekShot(npc, squad, target.P, now) return end -- too far, or cover in front of him
	elseif weapon == "swep" then
		local spd = Aim.SpeedCtx(target.V)
		missile = Inf.FireSwep(npc, target, target.P, target.V or vector_origin, ctx, squad.ATRangeKey, ChooseLauncher(npc, spd))
		if missile then missile.SpeedCtx = spd end
	end
	if not missile then missile = Inf.LaunchMissile(npc, target, Select:Choose(ctx, PROFILES[ctx]) or "direct", ctx, squad.ATRangeKey) end
	if not missile then return end
	local left = npc.TW_ATAmmo
	if left then
		npc.TW_ATAmmo = left - 1
		if left <= 1 then Inf.DisarmAT(npc) end -- out of missiles: a rifleman from now on
	end
	if missile.Weapon == "swep" then -- the pack's missile flies itself: report its outcome after flight and jet time
		missile.Done, missile.ReportAt = true, now + 6
		Inf.ATPending[#Inf.ATPending + 1] = missile
	end
	if not hasSwep or far then missile.Weapon = nil end -- no weapon choice was made: nothing to learn
	missile.CadKey = Select:Choose("cd:" .. ctx, CADENCE) or "normal"
	npc.TW_NextMissile = now + Aim.Cooldown(cool, missile.CadKey, target.Value) * math.Rand(0.85, 1.15)
	Inf.Scoot(npc, squad, target.P, now)
end

-- A launch is held while the shooter or a soldier of a side his is not at war with stands where the warhead lands.
local BLAST_HOLD = 250
local Friends = {}
local function BlastClear(npc, squad, landPos)
	local friendCount = 0
	for _, otherSquad in ipairs(Inf.Squads) do
		if not TW.BasesHostile(otherSquad.Base, squad.Base) then
			for _, friend in ipairs(otherSquad.Members) do
				if friend ~= npc and IsValid(friend) then
					friendCount = friendCount + 1
					Friends[friendCount] = friend:GetPos()
				end
			end
		end
	end
	for i = #Friends, friendCount + 1, -1 do Friends[i] = nil end
	return TW.NetCheck.BlastClear(landPos, npc:GetPos(), Friends, BLAST_HOLD)
end

local Buf, Q = {}, {}
timer.Create("TW_InfantryAt", 1, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local now = CurTime()
	local cands
	local cool, reach = TW.CV.ATCooldown:GetFloat(), Inf.ATReach()
	Inf.EachMember(function(npc, squad)
		if not (npc.TW_AT and IsValid(npc)) or now < (npc.TW_NextMissile or 0) or #Inf.Missiles >= Inf.ATMaxLive then return end
		if not cands then cands = Inf.ATTargets(now) end
		if now >= (squad.ATRangeUntil or 0) then
			squad.ATRangeKey, squad.ATRangeUntil = Select:Choose("range", RANGES) or "mid", now + 30
		end
		local eye = npc:GetPos() + Vector(0, 0, 60)
		local candCount = 0
		for _, target in ipairs(cands) do
			if Hostile(squad, target) then
				Q.Value, Q.Dist, Q.Range, Q.Escorts, Q.Incoming, Q.Need = target.Value, target.P:Distance(eye), reach, target.Escorts, Inf.ATIncoming[target.Key], Aim.Need(target.Role)
				local score = Aim.Score(Q)
				if score > 0 then
					candCount = candCount + 1
					local entry = Buf[candCount] or {}
					Buf[candCount], entry.S, entry.T = entry, score, target
				end
			end
		end
		local first
		for _ = 1, math.min(candCount, 3) do -- best first; at most three sight traces per soldier
			local best
			for i = 1, candCount do if Buf[i].S > 0 and (not best or Buf[i].S > best.S) then best = Buf[i] end end
			if not best then break end
			best.S = -1
			local target = best.T
			local seen = Visible(eye, target.P)
			if seen and BlastClear(npc, squad, target.P) then
				if not squad.Comp then Inf.ComposeAT(squad, Aim.IsLight(target.Role) and "light" or "armor") end -- no intel at spawn
				Fire(npc, squad, target, now, cool)
				return
			end
			if not seen then first = first or target.P end
		end
		if first then Inf.SeekShot(npc, squad, first, now) end
	end)
end)
