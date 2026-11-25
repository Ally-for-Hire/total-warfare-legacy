-- Animation health for the live report: what a watcher would call broken animation, read from server state alone.
-- Judged only for infantry some human could see (PB.SoldierWatched), unless a probe asks for all of them. Speed is the
-- NextBot locomotion's own velocity; HL2 NPCs move by steps and report none, so theirs is the position change between
-- samples (an average: their start/stop moments read as one-sample flags). Persistent = flagged STREAK samples running.
PB = PB or {}
PB.LiveAnim = PB.LiveAnim or {}
local Anim = PB.LiveAnim

local MOVING, STILL, GROUND_MIN, DONE, FRESH, STREAK = 40, 5, 5, 0.99, 2.5, 3 -- u/s, u/s, u/s, cycle, s, samples
local REF = { ragdoll = true, reference = true, ref = true }

--- Horizontal speed between two positions dt seconds apart; nil when the older sample is not fresh.
function Anim.Speed(from, to, dt)
	if not (from and dt and dt > 0 and dt <= FRESH) then return nil end
	local dx, dy = to.x - from.x, to.y - from.y
	return math.sqrt(dx * dx + dy * dy) / dt
end

--- Sample S = { Speed (nil: unknown), Speed2 (the position change since the last sample, nil: unknown), Ground (the sequence's ground speed), Seq (name), Cycle, Prev (cycle at the last
--- sample), PrevSeq (sequence name at the last sample), Rate, Seen }. Returns "ref" (T-pose), "slide", "treadmill", "frozen", or nil when nothing looks wrong.
function Anim.Classify(sample)
	if not sample.Seen then return nil end
	if REF[string.lower(sample.Seq or "")] then return "ref" end
	-- Both readings must agree: a NextBot's locomotion speed only updates when it thinks (twice a second when idle).
	local speed, speed2 = sample.Speed, sample.Speed2
	local fast, slow = speed, speed
	if speed2 and speed then fast, slow = math.min(speed, speed2), math.max(speed, speed2) elseif speed2 then fast, slow = speed2, speed2 end
	-- Both readings cover the last second: a soldier that ran then (a new sequence since) has only just stopped.
	if fast and fast > MOVING and sample.Ground < GROUND_MIN and (sample.PrevSeq == nil or sample.PrevSeq == sample.Seq) then return "slide" end
	if slow and slow < STILL and sample.Ground > MOVING then return "treadmill" end
	if sample.Prev and sample.Rate > 0 and sample.Cycle < DONE and sample.Cycle == sample.Prev then return "frozen" end
	return nil
end

local Sample = {}

--- Counts by verdict over every infantry member (all = judge unseen ones too); Worst lists up to five offenders.
function Anim.Census(all)
	local out = { Judged = 0, ref = 0, slide = 0, treadmill = 0, frozen = 0, Persistent = 0, Worst = {} }
	if not (PB.Infantry and PB.Infantry.EachMember) then return out end
	local watched, now = PB.SoldierWatched, CurTime()
	PB.Infantry.EachMember(function(soldier)
		if not IsValid(soldier) then return end
		local seq, pos = soldier:GetSequence(), soldier:GetPos()
		local last = soldier.PB_AnimPos
		local loco = soldier.loco
		local moved = last and Anim.Speed(last, pos, now - (soldier.PB_AnimT or -99)) or nil
		if loco then Sample.Speed, Sample.Speed2 = loco:GetVelocity():Length2D(), moved
		else Sample.Speed, Sample.Speed2 = moved, nil end
		if last then last:Set(pos) else soldier.PB_AnimPos = Vector(pos) end
		soldier.PB_AnimT = now
		Sample.Ground = soldier:GetSequenceGroundSpeed(seq)
		Sample.Seq, Sample.Cycle, Sample.Prev, Sample.Rate = soldier:GetSequenceName(seq), soldier:GetCycle(), soldier.PB_AnimCycle, soldier:GetPlaybackRate()
		Sample.PrevSeq, soldier.PB_AnimSeq = soldier.PB_AnimSeq, Sample.Seq
		Sample.Seen = all or (soldier.PB_Far ~= true and (watched == nil or watched(pos)))
		soldier.PB_AnimCycle = Sample.Cycle
		if not Sample.Seen then return end
		out.Judged = out.Judged + 1
		local verdict = Anim.Classify(Sample)
		soldier.PB_AnimBad = verdict and (soldier.PB_AnimBad or 0) + 1 or 0
		if not verdict then return end
		out[verdict] = out[verdict] + 1
		if soldier.PB_AnimBad >= STREAK then out.Persistent = out.Persistent + 1 end
		if #out.Worst < 5 then
			out.Worst[#out.Worst + 1] = { Id = soldier:EntIndex(), Class = soldier:GetClass(), Seq = Sample.Seq, Verdict = verdict, Streak = soldier.PB_AnimBad,
				Speed = Sample.Speed and math.floor(Sample.Speed) or -1, Ground = math.floor(Sample.Ground), Act = soldier.GetActivity and soldier:GetActivity() or -1,
				-- why a soldier stands: its goal, enemy, path and role
				GoalD = soldier.Goal and math.floor(pos:Distance(soldier.Goal)) or -1, Enemy = IsValid(soldier.Enemy) and soldier.Enemy:GetClass() or nil, AT = soldier.PB_AT or nil,
				Path = soldier.PBPath and soldier.PBPath:IsValid() or false, Aim = soldier.PathAim ~= nil, Hold = soldier.HoldWhenEngaged or nil, Moving = soldier.PB_Moving or nil,
				OnGround = loco and loco:IsOnGround() or nil, Slope = loco and loco:IsOnGround() and math.floor(loco:GetGroundNormal().z * 100) or nil, Z = math.floor(pos.z), On = IsValid(soldier:GetGroundEntity()) and soldier:GetGroundEntity():GetClass() or nil }
		end
	end)
	return out
end

-- The live report reads Anim.Last: sampled every second while pb_live is on, so speeds and cycles are fresh.
if timer and timer.Create then
	timer.Create("PB_LiveAnim", 1, 0, function()
		local cv = GetConVar("pb_live")
		if cv and cv:GetBool() then Anim.Last = Anim.Census(false) end
	end)
end
