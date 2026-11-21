-- Animation health for the live report: what a watcher would call broken animation, read from server state alone.
-- Judged only for infantry some human could see (PB.SoldierWatched), unless a probe asks for all of them. Speed comes
-- from the position change between samples: HL2 NPCs move by steps and report no velocity.
PB = PB or {}
PB.LiveAnim = PB.LiveAnim or {}
local A = PB.LiveAnim

local MOVING, STILL, GROUND_MIN, DONE, FRESH = 40, 5, 5, 0.99, 2.5 -- u/s, u/s, u/s, cycle, s
local REF = { ragdoll = true, reference = true, ref = true }

--- Horizontal speed between two positions dt seconds apart; nil when the older sample is not fresh.
function A.Speed(from, to, dt)
	if not (from and dt and dt > 0 and dt <= FRESH) then return nil end
	local dx, dy = to.x - from.x, to.y - from.y
	return math.sqrt(dx * dx + dy * dy) / dt
end

--- Sample S = { Speed (nil: unknown), Ground (the sequence's ground speed), Seq (name), Cycle, Prev (cycle at the last
--- sample), Rate, Seen }. Returns "ref" (T-pose), "slide", "treadmill", "frozen", or nil when nothing looks wrong.
function A.Classify(s)
	if not s.Seen then return nil end
	if REF[string.lower(s.Seq or "")] then return "ref" end
	local v = s.Speed
	if v and v > MOVING and s.Ground < GROUND_MIN then return "slide" end
	if v and v < STILL and s.Ground > MOVING then return "treadmill" end
	if s.Prev and s.Rate > 0 and s.Cycle < DONE and s.Cycle == s.Prev then return "frozen" end
	return nil
end

local Sample = {}

--- Counts by verdict over every infantry member (all = judge unseen ones too); Worst lists up to five offenders.
function A.Census(all)
	local out = { Judged = 0, ref = 0, slide = 0, treadmill = 0, frozen = 0, Worst = {} }
	if not (PB.Infantry and PB.Infantry.EachMember) then return out end
	local watched, now = PB.SoldierWatched, CurTime()
	PB.Infantry.EachMember(function(n)
		if not IsValid(n) then return end
		local seq, pos = n:GetSequence(), n:GetPos()
		local last = n.PB_AnimPos
		Sample.Speed = last and A.Speed(last, pos, now - (n.PB_AnimT or -99)) or nil
		if last then last:Set(pos) else n.PB_AnimPos = Vector(pos) end
		n.PB_AnimT = now
		Sample.Ground = n:GetSequenceGroundSpeed(seq)
		Sample.Seq, Sample.Cycle, Sample.Prev, Sample.Rate = n:GetSequenceName(seq), n:GetCycle(), n.PB_AnimCycle, n:GetPlaybackRate()
		Sample.Seen = all or (n.PB_Far ~= true and (watched == nil or watched(pos)))
		n.PB_AnimCycle = Sample.Cycle
		if not Sample.Seen then return end
		out.Judged = out.Judged + 1
		local v = A.Classify(Sample)
		if not v then return end
		out[v] = out[v] + 1
		if #out.Worst < 5 then
			out.Worst[#out.Worst + 1] = { Id = n:EntIndex(), Class = n:GetClass(), Seq = Sample.Seq, Verdict = v,
				Speed = Sample.Speed and math.floor(Sample.Speed) or -1, Ground = math.floor(Sample.Ground), Act = n.GetActivity and n:GetActivity() or -1 }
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
