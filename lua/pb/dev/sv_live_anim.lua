-- Animation health for the live report: what a watcher would call broken animation, read from server state alone.
-- Judged only for infantry some human could see (PB.SoldierWatched), unless a probe asks for all of them. Speed is the
-- NextBot locomotion's own velocity; HL2 NPCs move by steps and report none, so theirs is the position change between
-- samples (an average: their start/stop moments read as one-sample flags). Persistent = flagged STREAK samples running.
PB = PB or {}
PB.LiveAnim = PB.LiveAnim or {}
local A = PB.LiveAnim

local MOVING, STILL, GROUND_MIN, DONE, FRESH, STREAK = 40, 5, 5, 0.99, 2.5, 3 -- u/s, u/s, u/s, cycle, s, samples
local REF = { ragdoll = true, reference = true, ref = true }

--- Horizontal speed between two positions dt seconds apart; nil when the older sample is not fresh.
function A.Speed(from, to, dt)
	if not (from and dt and dt > 0 and dt <= FRESH) then return nil end
	local dx, dy = to.x - from.x, to.y - from.y
	return math.sqrt(dx * dx + dy * dy) / dt
end

--- Sample S = { Speed (nil: unknown), Speed2 (the position change since the last sample, nil: unknown), Ground (the sequence's ground speed), Seq (name), Cycle, Prev (cycle at the last
--- sample), PrevSeq (sequence name at the last sample), Rate, Seen }. Returns "ref" (T-pose), "slide", "treadmill", "frozen", or nil when nothing looks wrong.
function A.Classify(s)
	if not s.Seen then return nil end
	if REF[string.lower(s.Seq or "")] then return "ref" end
	-- Both readings must agree: a NextBot's locomotion speed only updates when it thinks (twice a second when idle).
	local v, p = s.Speed, s.Speed2
	local fast, slow = v, v
	if p and v then fast, slow = math.min(v, p), math.max(v, p) elseif p then fast, slow = p, p end
	-- Both readings cover the last second: a soldier that ran then (a new sequence since) has only just stopped.
	if fast and fast > MOVING and s.Ground < GROUND_MIN and (s.PrevSeq == nil or s.PrevSeq == s.Seq) then return "slide" end
	if slow and slow < STILL and s.Ground > MOVING then return "treadmill" end
	if s.Prev and s.Rate > 0 and s.Cycle < DONE and s.Cycle == s.Prev then return "frozen" end
	return nil
end

local Sample = {}

--- Counts by verdict over every infantry member (all = judge unseen ones too); Worst lists up to five offenders.
function A.Census(all)
	local out = { Judged = 0, ref = 0, slide = 0, treadmill = 0, frozen = 0, Persistent = 0, Worst = {} }
	if not (PB.Infantry and PB.Infantry.EachMember) then return out end
	local watched, now = PB.SoldierWatched, CurTime()
	PB.Infantry.EachMember(function(n)
		if not IsValid(n) then return end
		local seq, pos = n:GetSequence(), n:GetPos()
		local last = n.PB_AnimPos
		local loco = n.loco
		local moved = last and A.Speed(last, pos, now - (n.PB_AnimT or -99)) or nil
		if loco then Sample.Speed, Sample.Speed2 = loco:GetVelocity():Length2D(), moved
		else Sample.Speed, Sample.Speed2 = moved, nil end
		if last then last:Set(pos) else n.PB_AnimPos = Vector(pos) end
		n.PB_AnimT = now
		Sample.Ground = n:GetSequenceGroundSpeed(seq)
		Sample.Seq, Sample.Cycle, Sample.Prev, Sample.Rate = n:GetSequenceName(seq), n:GetCycle(), n.PB_AnimCycle, n:GetPlaybackRate()
		Sample.PrevSeq, n.PB_AnimSeq = n.PB_AnimSeq, Sample.Seq
		Sample.Seen = all or (n.PB_Far ~= true and (watched == nil or watched(pos)))
		n.PB_AnimCycle = Sample.Cycle
		if not Sample.Seen then return end
		out.Judged = out.Judged + 1
		local v = A.Classify(Sample)
		n.PB_AnimBad = v and (n.PB_AnimBad or 0) + 1 or 0
		if not v then return end
		out[v] = out[v] + 1
		if n.PB_AnimBad >= STREAK then out.Persistent = out.Persistent + 1 end
		if #out.Worst < 5 then
			out.Worst[#out.Worst + 1] = { Id = n:EntIndex(), Class = n:GetClass(), Seq = Sample.Seq, Verdict = v, Streak = n.PB_AnimBad,
				Speed = Sample.Speed and math.floor(Sample.Speed) or -1, Ground = math.floor(Sample.Ground), Act = n.GetActivity and n:GetActivity() or -1,
				-- why a soldier stands: its goal, enemy, path and role
				GoalD = n.Goal and math.floor(pos:Distance(n.Goal)) or -1, Enemy = IsValid(n.Enemy) and n.Enemy:GetClass() or nil, AT = n.PB_AT or nil,
				Path = n.PBPath and n.PBPath:IsValid() or false, Aim = n.PathAim ~= nil, Hold = n.HoldWhenEngaged or nil, Moving = n.PB_Moving or nil,
				OnGround = loco and loco:IsOnGround() or nil, Slope = loco and loco:IsOnGround() and math.floor(loco:GetGroundNormal().z * 100) or nil, Z = math.floor(pos.z), On = IsValid(n:GetGroundEntity()) and n:GetGroundEntity():GetClass() or nil }
		end
	end)
	return out
end

-- The live report reads A.Last: sampled every second while pb_live is on, so speeds and cycles are fresh.
if timer and timer.Create then
	timer.Create("PB_LiveAnim", 1, 0, function()
		local cv = GetConVar("pb_live")
		if cv and cv:GetBool() then A.Last = A.Census(false) end
	end)
end
