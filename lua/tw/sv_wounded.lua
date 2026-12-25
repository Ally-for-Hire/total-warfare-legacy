-- How a man dies when someone is there to see it. A killing hit becomes one of: dead on the spot (blast throws him),
-- death throes (he staggers through a death animation first), or down wounded: he drags himself toward home leaving
-- blood, calls out, and is reached by a squadmate (a medic first) or bleeds out. Downed men do not fight and are not
-- targets (tw_soldier.lua asks TW_Down). Bounded: MAX_DOWN at once; far from every human a death is just a death.

TW = TW or {}
TW.Wounded = TW.Wounded or {}
local W = TW.Wounded
local D = TW.Drama
local IsValid, CurTime, Vector, math = IsValid, CurTime, Vector, math

W.MAX_DOWN, W.WOUND, W.THROES = 10, 0.35, 0.35
W.NEAR2 = 6000 * 6000
local CRAWL, STEP_S, HP = 14, 0.1, 30
W.List = W.List or {}

-- Only poses measured by bone heights: "deathpose_*" is a standing figure on Combine models, and "zombie_slump_idle_02"
-- sits a player model bolt upright. A model with no way to lie, away from cover, falls as a ragdoll.
local LIE = { "d1_town05_Wounded_Idle_1", "d1_town05_Wounded_Idle_2", "Lying_Down", "zombie_slump_idle_01" }
-- With cover beside him, his back to it: a citizen sits slumped, a player model or a Combine crouches with his rifle.
local REST = { "Sit_Ground", "cidle_ar2", "CrouchIdle" }
local COVER_R = 48
local DIE = { "death_04", "death_01", "death_02", "death_03", "sniper_victim_die" }
local function Sequences(npc, names)
	local out = {}
	for _, name in ipairs(names) do
		local seq = npc:LookupSequence(name)
		if seq and seq >= 0 then out[#out + 1] = seq end
	end
	return out
end

local function Pose(npc, seq, rate)
	npc:ResetSequence(seq)
	npc:SetCycle(0)
	npc:SetPlaybackRate(rate or 1)
end

local function Drop(npc, now)
	npc.TW_Post, npc.TW_Panic, npc.TW_Board, npc.Enemy = nil, nil, nil, nil
	npc.Goal, npc.Detour, npc.TWPath = nil, nil, nil
	npc.loco:SetVelocity(Vector(0, 0, 0))
	npc:SetCollisionGroup(COLLISION_GROUP_WEAPON) -- shot at still, walked over
	npc:NextThink(now)
end

local function Finish(npc)
	local down = npc.TW_Down
	if not down then return end
	local hit = DamageInfo()
	hit:SetDamage(1000)
	hit:SetDamageType(DMG_SLASH)
	hit:SetAttacker(IsValid(down.By) and down.By or game.GetWorld())
	hit:SetInflictor(IsValid(down.With) and down.With or game.GetWorld())
	npc:TakeDamageInfo(hit)
end

local Wall = { mask = MASK_SOLID, output = {}, filter = function(e) return not (e.TW_Squad or e:IsPlayer()) end }
-- The yaw that puts his back to cover right beside him, or nil in the open.
local function CoverYaw(npc)
	local from = npc:GetPos() + Vector(0, 0, 20)
	for i = 0, 7 do
		local way = math.rad(i * 45)
		Wall.start, Wall.endpos = from, from + Vector(math.cos(way) * COVER_R, math.sin(way) * COVER_R, 0)
		util.TraceLine(Wall)
		if Wall.output.Hit and not Wall.output.StartSolid then return math.NormalizeAngle(i * 45 + 180) end
	end
end

--- A hit about to kill Npc. True when he is kept alive for now (the caller then ignores the damage).
function W.Catch(npc, dmg)
	if npc.TW_Down or npc.Arch or npc.TW_Ride or npc.TW_Seat or npc.TW_Scale or not (D and D.On()) then return false end
	if D.HumanDist2(npc:GetPos()) > W.NEAR2 then return false end
	local blast = dmg:IsExplosionDamage()
	if blast then
		local from = dmg:GetDamagePosition()
		if from:IsZero() then from = npc:GetPos() end
		local away = npc:WorldSpaceCenter() - from
		away:Normalize()
		dmg:SetDamageForce(away * 14000 + Vector(0, 0, 11000)) -- thrown, not folded
	end
	if #W.List >= W.MAX_DOWN then return false end
	local roll, now = math.random(), CurTime()
	local wound = roll < (blast and W.WOUND * 0.6 or W.WOUND)
	local throes = not wound and not blast and roll < W.WOUND + W.THROES
	if not (wound or throes) then return false end
	local yaw = wound and not blast and CoverYaw(npc) or nil
	local seqs = yaw and Sequences(npc, REST) or {}
	local rest = #seqs > 0
	if not rest then seqs = Sequences(npc, wound and LIE or DIE) end
	if #seqs == 0 then return false end
	local seq = seqs[math.random(#seqs)]
	npc.TW_Down = { By = dmg:GetAttacker(), With = dmg:GetInflictor(), Wounded = wound, Rest = rest or nil, Since = now,
		Until = now + (wound and math.Rand(22, 45) or math.min(npc:SequenceDuration(seq), 3)), CryAt = now + math.Rand(0.4, 2), BleedAt = now }
	npc:SetHealth(HP)
	Drop(npc, now)
	if rest then npc:SetAngles(Angle(0, yaw, 0)) end
	Pose(npc, seq)
	W.List[#W.List + 1] = npc
	hook.Run("TW_ManDown", npc, dmg:GetAttacker(), dmg.GetDamage and dmg:GetDamage() or 0) -- the squad saw who did it (sv_mind.lua)
	D.Cry(npc)
	if TW.Morale then TW.Morale.Hurt(npc, wound and 0.5 or 0) end
	return true
end

local Ground = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local function Crawl(npc, down)
	if down.Rest then return end -- sat against cover, he stays there
	local home = npc.TW_Squad and IsValid(npc.TW_Squad.Base) and npc.TW_Squad.Base:GetPos()
	if not home then return end
	local pos = npc:GetPos()
	local dir = home - pos
	dir.z = 0
	if dir:LengthSqr() < 100 * 100 then return end
	dir:Normalize()
	local to = pos + dir * (CRAWL * STEP_S)
	Ground.start, Ground.endpos = to + Vector(0, 0, 20), to - Vector(0, 0, 30)
	util.TraceLine(Ground)
	local o = Ground.output
	if o.StartSolid or not o.Hit then return end
	npc:SetPos(o.HitPos)
	npc:SetAngles(Angle(0, dir:Angle().y, 0))
end

local function Revive(npc)
	npc.TW_Down = nil
	npc:SetHealth(math.max(1, math.floor(npc:GetMaxHealth() * 0.45)))
	npc:SetCollisionGroup(COLLISION_GROUP_NPC)
	npc:SelectWeapon(npc.WeaponClass)
	npc.CurAct = nil
	npc:NextThink(CurTime())
end

-- A squadmate comes: a medic if one is up, else any man with nothing to shoot at (not one the squad mind decides for: it names its own helper, sv_mind.lua). He kneels by him, then both rise.
local function Aid(npc, down, now)
	local squad = npc.TW_Squad
	if not squad then return end
	local helper = down.Helper
	if not (IsValid(helper) and helper:Health() > 0 and not helper.TW_Down) then
		down.Helper, down.Kneel = nil, nil
		if now < (down.LookAt or down.Since + 4) then return end
		down.LookAt = now + 2
		for _, m in ipairs(squad.Members) do
			if IsValid(m) and m ~= npc and not (m.TW_Down or m.TW_Ride or m.TW_Panic or m.Arch or m.TW_Mind) and (m.TW_Medic or not IsValid(m.Enemy))
				and m:GetPos():DistToSqr(npc:GetPos()) < 700 * 700 and (not helper or m.TW_Medic) then helper = m end
		end
		down.Helper = IsValid(helper) and helper or nil
		return
	end
	if helper:GetPos():DistToSqr(npc:GetPos()) > 70 * 70 then
		down.Kneel = nil
		helper.TW_ScootUntil = now + 1.5 -- the squad's orders leave him be (sv_infantry_brain.lua)
		helper:SetLastPosition(npc:GetPos())
		helper:SetSchedule(SCHED_FORCED_GO_RUN)
		return
	end
	if not down.Kneel then
		down.Kneel, down.Until = now + 5, math.max(down.Until, now + 6)
		helper:StopGoal()
		local seqs = Sequences(helper, { "crouchidlehide", "CrouchIdle", "seq_cower", "cover_crouch_low" })
		if seqs[1] then Pose(helper, seqs[1]) end
	end
	helper.TW_ScootUntil = now + 1.5
	if now >= down.Kneel then helper.CurAct = nil Revive(npc) hook.Run("TW_Rescued", npc, helper) end
end

timer.Create("TW_Wounded", STEP_S, 0, function()
	local list = W.List
	if #list == 0 then return end
	local now = CurTime()
	for i = #list, 1, -1 do
		local npc = list[i]
		local down = IsValid(npc) and npc:Health() > 0 and npc.TW_Down
		if not down then
			table.remove(list, i)
		elseif now >= down.Until then
			table.remove(list, i)
			Finish(npc)
		elseif down.Wounded then
			if now - down.Since > 1.2 and not down.Kneel then Crawl(npc, down) end
			if now >= down.CryAt then down.CryAt = now + math.Rand(3.5, 8) D.Cry(npc) end
			if now >= down.BleedAt then
				down.BleedAt = now + math.Rand(2.8, 4.5) -- an uneven trail, not a dotted line
				local p = npc:GetPos()
				util.Decal("Blood", p + Vector(0, 0, 12), p - Vector(0, 0, 24), npc)
			end
			Aid(npc, down, now)
		end
	end
end)

--- Gets a wounded man up at once; false for one who is dying. A player's hand does what a squadmate's does.
function W.Help(npc)
	if not (npc.TW_Down and npc.TW_Down.Wounded) then return false end
	Revive(npc)
	return true
end

--- The panicked run of Npc's model, or nil (tw_soldier.lua Act, while he routs).
function W.PanicSeq(npc)
	if npc.TW_PanicSeq == nil then
		npc.TW_PanicSeq = Sequences(npc, { "run_all_panicked", "run_all_panicked_01", "run_panicked__all", "Crouch_RunALL" })[1] or false
	end
	return npc.TW_PanicSeq or nil
end

-- Blood where a man fell (his body is the ragdoll, kept by cl_drama.lua).
hook.Add("TW_NPCKilled", "TW_Bodies", function(npc)
	if npc.Arch or not D.On() or D.HumanDist2(npc:GetPos()) > W.NEAR2 then return end
	Ground.start, Ground.endpos = npc:GetPos() + Vector(0, 0, 24), npc:GetPos() - Vector(0, 0, 96)
	util.TraceLine(Ground)
	if not Ground.output.Hit then return end
	local at = Ground.output.HitPos
	util.Decal("Blood", at + Vector(0, 0, 8), at - Vector(0, 0, 8), npc)
end)
