-- Animation health (lua/tw/dev/sv_live_anim.lua): what a watcher would call broken, from server state alone.
return function(check, root)
	dofile(root .. "lua/tw/dev/sv_live_anim.lua")
	local c = TW.LiveAnim.Classify
	local function S(speed, ground, seq, cycle, prev, rate, seen)
		return { Speed = speed, Ground = ground, Seq = seq, Cycle = cycle, Prev = prev, Rate = rate or 1, Seen = seen ~= false }
	end
	check(c(S(110, 108, "walk_all", 0.4, 0.1)) == nil, "anim health: walking with a walk sequence is fine")
	check(c(S(0, 0, "idle_angry", 0.7, 0.2)) == nil, "anim health: standing idle is fine")
	check(c(S(200, 0, "idle_angry", 0.7, 0.2)) == "slide", "anim health: moving while an idle plays is a slide")
	check(c(S(2, 150, "run_all", 0.7, 0.2)) == "treadmill", "anim health: a run played on the spot is a treadmill")
	check(c(S(0, 0, "idle1", 0.35, 0.35)) == "frozen", "anim health: a cycle that did not move between samples is frozen")
	check(c(S(0, 0, "idle1", 1, 1)) == nil, "anim health: a finished one-shot sequence holding its last frame is not frozen")
	check(c(S(0, 0, "idle1", 0.35, 0.35, 0)) == nil, "anim health: a sequence paused on purpose (rate 0) is not frozen")
	check(c(S(0, 0, "idle1", 0.35, nil)) == nil, "anim health: the first sample cannot be frozen")
	check(c(S(0, 0, "ragdoll", 0, 0)) == "ref", "anim health: the ragdoll / reference sequence is a T-pose")
	check(c(S(200, 0, "idle_angry", 0.7, 0.7, 1, false)) == nil, "anim health: nobody watching, nothing to judge")
	check(c(S(nil, 214, "RunALL", 0.7, 0.2)) == nil, "anim health: without a fresh position sample, motion is not judged (HL2 NPCs report no velocity)")
	local stale = S(217, 0, "Idle1_SMG1", 0.7, 0.2) stale.Speed2 = 0
	check(c(stale) == nil, "anim health: a NextBot's stale locomotion speed (it did not move since the last sample) is no slide")
	local moved = S(0, 214, "RunALL", 0.7, 0.2) moved.Speed2 = 150
	check(c(moved) == nil, "anim health: a soldier that did move since the last sample is no treadmill")
	local both = S(217, 0, "Idle1_SMG1", 0.7, 0.2) both.Speed2 = 200
	check(c(both) == "slide", "anim health: both readings moving on an idle sequence is a slide")
	local arrived = S(110, 0, "Idle1_SMG1", 0.7, 0.2) arrived.Speed2, arrived.PrevSeq = 109, "RunALL"
	check(c(arrived) == nil, "anim health: a soldier that was running at the last sample (it just arrived) is no slide")
	local still = S(110, 0, "Idle1_SMG1", 0.7, 0.2) still.Speed2, still.PrevSeq = 109, "Idle1_SMG1"
	check(c(still) == "slide", "anim health: moving with the same idle sequence as the last sample is a slide")
	check(TW.LiveAnim.Speed(Vector(0, 0, 0), Vector(30, 40, 99), 0.5) == 100, "anim health: speed is the horizontal distance between samples over the time")
	check(TW.LiveAnim.Speed(Vector(0, 0, 0), Vector(30, 40, 0), 3) == nil, "anim health: a sample older than 2.5 s gives no speed")
end
