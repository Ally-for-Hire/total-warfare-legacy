-- Sieges: a war is won by destroying the enemy's bases. A base has a hold of 0..HOLD_MAX (NW2 float TW_Hold; its flag
-- sinks and it smokes and burns as this falls, cl_flags.lua), and two things wear it down:
--   damage   whatever its enemies hit it with, tw_base_health points in all: bullets, blasts, satchel charges, a vehicle
--            mod's shells (tw_base init.lua). Vehicles with nobody left to fight shell a base they see
--            (S.InSight, sv_unit_sense.lua) and squads carry charges to it (sv_infantry_cover.lua).
--   the yard every EVERY s, enemies in its yard (the larger of its safe radius and YARD_MIN) with none of its own there
--            take it apart: DRAIN per s for each point of enemy weight (a vehicle UNIT, a soldier SOLDIER, a player on a
--            side PLAYER), up to CAP.
-- A side with nobody left loses its base too (sv_draw.lua).
-- With no enemy in the yard and no damage for MEND_AFTER s it mends REGEN per s. At 0 it is destroyed (NW2 bool
-- TW_Fallen): it stops buying, every vehicle and squad it has withdraws to the open ground farthest from its enemies (a
-- vehicle that gets there leaves at once), and WITHDRAW_S s later it leaves the map with the rest (TW_BaseRemoved). When
-- the bases left are no longer at war with each other, the war is won: TW_WarWon runs with them, and the war the preset
-- names for that winner (sh_presets.lua Next) is offered in the menu (Global2 string TW_NextWar). tw_base_health 0: no
-- base can be destroyed. A hand-placed base that was destroyed stands again when the map next loads (sv_persist.lua).

TW = TW or {}
TW.Siege = TW.Siege or {}
local S = TW.Siege

S.HOLD_MAX, S.DRAIN, S.CAP, S.REGEN = 100, 0.09, 12, 1 -- a full push (CAP) takes a base in about 90 s, a lone squad in minutes
S.UNIT, S.SOLDIER, S.PLAYER = 3, 1, 2
S.YARD_MIN, S.EVERY, S.WITHDRAW_S = 900, 2, 45
S.MEND_AFTER = 60
S.ALERTS = { 75, 50, 25 }

--- The hold after Dt s with Hostile and Friendly weight in the yard.
function S.Step(hold, hostile, friendly, dt)
	if hostile > 0 and friendly <= 0 then return math.max(0, hold - dt * S.DRAIN * math.min(hostile, S.CAP)) end
	if hostile <= 0 then return math.min(S.HOLD_MAX, hold + dt * S.REGEN) end
	return hold
end

--- The lowest alert mark (ALERTS, highest first) the hold fell through going from Before to After, or nil.
function S.Crossed(before, after)
	local crossed
	for _, mark in ipairs(S.ALERTS) do if before > mark and after <= mark then crossed = mark end end
	return crossed
end

--- Bases (a list) when none of them is at war with another (Hostile(a, b)); nil when two still are, or none are left.
function S.Winners(bases, hostile)
	if #bases == 0 then return nil end
	for i = 1, #bases do
		for j = i + 1, #bases do if hostile(bases[i], bases[j]) then return nil end end
	end
	return bases
end

--- The preset id offered once side Side has won preset PresetId's war, or nil.
function S.NextWar(presetId, side)
	local presets = TW.Presets
	local preset = presets and presets.Find(presetId)
	local nextId = preset and preset.Next and preset.Next[side]
	return nextId and presets.Find(nextId) and nextId or nil
end

--- The candidate ({x, y, z}) whose nearest point of Foes ({x, y}) is farthest away, or nil with no candidates.
function S.FarPoint(cands, foes)
	return (TW.Least(cands or {}, function(cand)
		local near = math.huge
		for _, foe in ipairs(foes) do near = math.min(near, (cand.x - foe.x) ^ 2 + (cand.y - foe.y) ^ 2) end
		return -near
	end))
end

--- Enemy and friendly weight within R of Base. Units, Squads and Players are the war's; Hostile(a, b) says two bases are
--- at war; PlayerBase(ply) is a player's side or nil (a player on no side weighs nothing).
function S.Weigh(base, radius, units, squads, players, hostile, playerBase)
	local at, rangeSqr = base:GetPos(), radius * radius
	local foe, friend = 0, 0
	local function Add(side, weight)
		if not IsValid(side) then return end
		if side == base or not hostile(base, side) then friend = friend + weight else foe = foe + weight end
	end
	for _, unit in ipairs(units) do
		if unit.Alive and unit.Pos and unit.Pos:DistToSqr(at) <= rangeSqr then Add(unit.Base, S.UNIT) end
	end
	for _, squad in ipairs(squads) do
		if squad.Pos and not squad.Captive and #squad.Members > 0 and squad.Pos:DistToSqr(at) <= rangeSqr then Add(squad.Base, S.SOLDIER * #squad.Members) end
	end
	for _, ply in ipairs(players) do
		if ply:Alive() and ply:GetPos():DistToSqr(at) <= rangeSqr then Add(playerBase(ply), S.PLAYER) end
	end
	return foe, friend
end

--- The base's hold: HOLD_MAX until a siege touches it.
function S.Hold(base) return base.TW_Hold or S.HOLD_MAX end

-- A side meant to last has dug in (sv_draw.lua).
local function Tough(base) return TW.Draw and TW.Draw.Tough(base) or 1 end
local function Yard(base) return math.max(base:GetExclusion(), S.YARD_MIN) end

--- Whether Base can still be destroyed.
function S.Standing(base) return not base.TW_FallAt and TW.CV.BaseHealth:GetFloat() > 0 end

--- Whether Base's side is here. Until its first soldiers have loaded nobody could defend it, so nothing wears it down.
function S.Landed(base)
	local inf = TW.Infantry
	base.TW_Landed = base.TW_Landed or not (inf and inf.Preparing and inf.Preparing())
	return base.TW_Landed
end

--- The part of Base a gun aims at.
function S.AimAt(base) return base:LocalToWorld(Vector(0, 0, 30)) end

local function IsBase(hit, base) return hit == base end
--- The nearest enemy base Unit's guns reach (within Range) and see, or nil.
function S.InSight(unit, range)
	return (TW.Least(TW.ActiveBases(), function(base)
		return S.Standing(base) and S.Landed(base) and TW.BasesHostile(unit.Base, base) and base:GetPos():DistToSqr(unit.Pos)
	end, range * range, function(base) return (unit:CanSee(S.AimAt(base), IsBase, base)) end))
end

--- Sends every vehicle and squad of a fallen Base toward its withdrawal point, again each pass (an order something
--- else gave meanwhile is taken back).
function S.Withdraw(base, now)
	local to = base.TW_Withdraw
	if not to then return end
	for _, unit in ipairs(TW.Units.ForBase(base)) do
		local order = unit.Order
		if not (order and order.Withdraw) then unit:SetOrder({ Type = "retreat", Pos = Vector(to.x, to.y, to.z), Withdraw = true }) end
		unit.Errand = true -- after the order: a retreat clears it, and generals leave a unit on an errand alone
	end
	local inf = TW.Infantry
	for _, squad in ipairs(inf and inf.Squads or {}) do
		if squad.Base == base then
			squad.Errand = now + S.WITHDRAW_S + S.EVERY
			local order = squad.Order
			if not (order and order.Withdraw) then
				squad.BrokenUntil, squad.StageUntil = nil, nil -- a broken or staged squad takes this order too
				inf.SetOrder(squad, { Type = "retreat", Pos = Vector(to.x, to.y, to.z), Withdraw = true }, now)
			end
		end
	end
end

--- The war is won when the standing bases are at peace with each other: offers the next war, runs
--- TW_WarWon. Returns the winners or nil.
function S.CheckWon()
	local left = {}
	for _, base in ipairs(TW.ActiveBases()) do if not base.TW_FallAt then left[#left + 1] = base end end
	local winners = S.Winners(left, TW.BasesHostile)
	if not winners then return nil end
	local preset = winners[1].TW_Preset
	local nextId = preset and S.NextWar(preset.Id, preset.Side)
	if SetGlobal2String then SetGlobal2String("TW_NextWar", nextId or "") end
	if nextId and TW.Notify then
		TW.Notify("The next war is ready in the Total Warfare tool (Tools > Construction): " .. TW.Presets.Find(nextId).Name .. ".", Color(255, 220, 90))
	end
	hook.Run("TW_WarWon", winners)
	return winners
end

--- What a base going up looks and sounds like (no damage).
local function Blow(base)
	if not (EffectData and base.SetColor) then return end
	local at = base:GetPos()
	for i = 1, 5 do
		timer.Simple((i - 1) * 0.35, function()
			local fx = EffectData()
			fx:SetOrigin(at + Vector(math.Rand(-90, 90), math.Rand(-90, 90), math.Rand(10, 70)))
			util.Effect(i == 1 and "HelicopterMegaBomb" or "Explosion", fx, true, true)
		end)
	end
	base:EmitSound("ambient/explosions/explode_4.wav", 140)
	util.ScreenShake(at, 12, 5, 2.5, 3500)
	base:SetColor(Color(45, 42, 40))
end

--- Base is destroyed at Now: it stops buying, its army withdraws, and WITHDRAW_S s later it leaves.
function S.Fall(base, now)
	if base.TW_FallAt then return end
	base.TW_FallAt = now + S.WITHDRAW_S
	base:SetBaseActive(false)
	if base.SetNW2Bool then base:SetNW2Bool("TW_Fallen", true) end
	local foes = {}
	for _, other in ipairs(TW.ActiveBases()) do
		if other ~= base and TW.BasesHostile(base, other) then foes[#foes + 1] = other:GetPos() end
	end
	local out = S.FarPoint(TW.WarNavCandidates and TW.WarNavCandidates(nil, nil), foes)
	local home = base:GetPos()
	base.TW_Withdraw = out and Vector(out.x, out.y, out.z) or Vector(home.x, home.y, home.z)
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		if squad.Base == base and squad.EscortPly then TW.Escort.Release(squad, "your base has fallen") end
	end
	S.Withdraw(base, now)
	Blow(base)
	hook.Run("TW_BaseFell", base)
end

--- Sets Base's hold at Now: published, told to both sides at each ALERTS mark, and the base falls at 0.
function S.Set(base, hold, now)
	local before = S.Hold(base)
	base.TW_Hold = hold
	if base.SetNW2Float then base:SetNW2Float("TW_Hold", hold) end
	local mark = S.Crossed(before, hold)
	if mark and TW.NotifySide then
		TW.NotifySide(base, "Our base is under attack: " .. mark .. "% left. Get back there.", Color(255, 110, 90))
		for _, other in ipairs(TW.ActiveBases()) do
			if TW.BasesHostile(base, other) then TW.NotifySide(other, base:GetFactionName() .. "'s base is breaking: " .. mark .. "% left.", Color(255, 200, 60)) end
		end
	end
	if hold <= 0 then S.Fall(base, now) end
end

--- Amount of damage lands on Base. Info names who did it (GetAttacker, GetInflictor): a side at war with it, or a player
--- of such a side or of none. Anything else does nothing.
function S.Hit(base, amount, info)
	if not (S.Standing(base) and S.Landed(base) and info and amount > 0) then return end
	local attacker, inflictor = info:GetAttacker(), info.GetInflictor and info:GetInflictor()
	local side = TW.TWOwner(attacker) or TW.TWOwner(inflictor)
	if not side then
		local ply = TW.DamageCredit(attacker, inflictor)
		if not ply then return end
		side = TW.PlayerBase(ply)
		if side == nil or TW.BasesHostile(base, side) then TW.Provoke(ply, base, false) end
	end
	if IsValid(side) and not TW.BasesHostile(base, side) then return end
	base.TW_HitAt = CurTime()
	S.Set(base, math.max(0, S.Hold(base) - amount / (TW.CV.BaseHealth:GetFloat() * Tough(base)) * S.HOLD_MAX), CurTime())
end

--- One pass at Now: weighs every standing base's yard, moves each fallen base's army along, and takes a fallen base
--- off the map once its time is up.
function S.Tick(now)
	local units, squads, players = TW.Units.All(), TW.Infantry and TW.Infantry.Squads or {}, player.GetHumans()
	for _, base in ipairs(TW.ActiveBases()) do
		if base.TW_FallAt then
			if now >= base.TW_FallAt then
				TW.UnregisterBase(base) -- gone from the war at once (the entity itself goes at the end of the frame)
				base:Remove()
				S.CheckWon()
			else
				S.Withdraw(base, now)
			end
		elseif S.Standing(base) and S.Landed(base) then
			local foe, friend = S.Weigh(base, Yard(base), units, squads, players, TW.BasesHostile, TW.PlayerBase)
			local hold = S.Hold(base)
			local after = S.Step(hold, foe, friend, foe > 0 and S.EVERY / Tough(base) or S.EVERY)
			if after < hold or now - (base.TW_HitAt or -S.MEND_AFTER) >= S.MEND_AFTER then S.Set(base, after, now) end
		end
	end
end

TW.Every("TW_Siege", S.EVERY, S.Tick)
