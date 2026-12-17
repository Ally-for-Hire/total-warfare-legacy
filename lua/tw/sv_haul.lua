-- Haul (dev/docs/BUILD_PLAN.md F2): a piece of a work is brought and fixed by a man, never raised out of the ground.
-- A job is one piece the caller has bought and spawned in the hands of a man who stands at it (the supply point). A piece
-- is in one place at a time:
--   carried in that man's arms: weightless and not solid, never frozen, moved only by the haul and never faster than
--           CARRY_SPEED, following him at a hand's length and then sliding to its slot; a man whose way ends short of
--           the slot sets it down where he stands and the job is lost with that cause (the piece stays in the world)
--   set     at its slot, held there; becomes fixed only after WORK_S seconds of a living man standing still within REACH
--   fixed   solid and frozen; the job ends and the caller's Fixed(ent) registers the work
--   loose   solid and falling free where a carrier fell; waits for a living man to walk to it (H.Take)
-- A man who dies, is removed or is taken off the job leaves the piece where it is; it moves again only when another living
-- man takes it up. A man on a job is held to it as a gunner is to his gun (ENT:Seat): his squad's orders send him back to
-- it, and he is let go when he leaves the job. Every piece is counted from purchase (H.Start) to fixed or lost with a cause in H.Log, so
-- Stats.Bought == live + Stats.Fixed + Stats.Lost always. Nothing here reads who is looking.
TW.Haul = TW.Haul or {}
local H = TW.Haul
H.TRANSIT_MAX = 6 -- pieces one side has bought and not yet fixed or lost
H.REACH, H.FLOOR = 150, 96 -- a man this near (soldiers stop 120 u from a goal) and on the same floor can lift, set or work a piece
H.WORK_S, H.SLIDE = 6, 160 -- working time at the slot before a piece is fixed; u/s a piece slides from his arms to its slot
H.CARRY_SPEED, H.STEP_MAX, H.STILL = 300, 36, 40 -- u/s a carried piece follows its man; the most it moves in one step; u/s a man works at or under
H.LIFETIME, H.EVERY, H.KNOCK_EVERY, H.ORDER_EVERY = 300, 0.1, 0.6, 1 -- s: a piece not fixed by then is lost; tick; hammer blow; re-order a walker
H.BODY_R, H.CARRY_FWD, H.CARRY_UP, H.LOG_MAX = 16, 20, 8, 256 -- a carried piece rides in front of him, its foot CARRY_UP off the ground
H.CV = H.CV or (TW.CV and TW.CV.Haul)
H.Jobs = H.Jobs or {}
H.ByMan = H.ByMan or setmetatable({}, { __mode = "k" })
H.Transit = H.Transit or setmetatable({}, { __mode = "k" }) -- side -> pieces in transit
H.Log = H.Log or {}
H.Stats = H.Stats or { Bought = 0, Fixed = 0, Lost = 0 }

--- Whether pieces are hauled (tw_haul); the haul runs for pieces already bought whatever it says now.
function H.On() return H.CV ~= nil and H.CV:GetBool() end

local function Note(job, event, why)
	local log = H.Log
	log[#log + 1] = { T = CurTime(), Id = job.Id, Owner = job.Owner, Event = event, Why = why }
	if #log > H.LOG_MAX then table.remove(log, 1) end
	if hook and hook.Run then hook.Run("TW_PieceEvent", job, event, why) end
end

--- Whether Man can work: alive, not down, not on a vehicle or in a launcher team's drill, not held at another post.
function H.Able(man)
	return IsValid(man) and man:Health() > 0 and not (man.Arch or man.TW_AT or man.TW_Ride or man.TW_Board or man.TW_Down
		or man.TW_Seat and not H.ByMan[man])
end

--- Whether A (a man's feet) is within REACH of B, in all three directions, and on its floor.
function H.Near(a, b)
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return math.abs(dz) <= H.FLOOR and dx * dx + dy * dy + dz * dz <= H.REACH * H.REACH
end

--- Where a piece's origin sits in a man's frame while he carries it: the middle of its box a hand's length in front of
--- him, its foot CARRY_UP off the ground (Mins and Maxs: the model's box).
function H.Pose(mins, maxs)
	local hx, hz = (maxs.x - mins.x) / 2, (maxs.z - mins.z) / 2
	return Vector(H.BODY_R + H.CARRY_FWD + hx - (mins.x + maxs.x) / 2, -(mins.y + maxs.y) / 2, H.CARRY_UP + hz - (mins.z + maxs.z) / 2)
end

--- How many pieces Owner has bought and not yet seen fixed or lost.
function H.Count(owner) return H.Transit[owner] or 0 end

--- Whether Owner may buy another piece for Man to bring: under TRANSIT_MAX and the man free and able. Returns true,
--- or false and why.
function H.Room(owner, man)
	if H.Count(owner) >= H.TRANSIT_MAX then return false, "side at its cap of pieces in transit" end
	if not H.Able(man) then return false, "no able man" end
	if H.ByMan[man] then return false, "man already has a piece" end
	return true
end

--- Takes a bought piece Ent into the haul, in the arms of Man, who must be standing at it (within REACH): he carries it
--- to To (its origin) at Ang and works it for WORK_S s; Fixed(ent, job) is called once when it is fixed. A piece appears
--- only in a living carrier's hands, so with no man at it nothing is bought. Returns the job, or nil and why.
function H.Start(ent, owner, site, man, to, ang, fixed)
	local ok, why = H.Room(owner, man)
	if not ok then return nil, why end
	if not (IsValid(ent) and IsValid(owner) and to and ang and ent.GetPhysicsObject) then return nil, "bad piece" end
	if not H.Near(man:GetPos(), ent:GetPos()) then return nil, "no man at the piece" end
	H.Stats.Bought = H.Stats.Bought + 1
	local job = { Id = H.Stats.Bought, Ent = ent, Owner = owner, Site = site, Man = man, To = to, Ang = ang, Fixed = fixed,
		State = "loose", Work = 0, Bought = CurTime(), Last = CurTime(), NextOrder = 0, NextKnock = 0 }
	H.Jobs[ent], H.ByMan[man], H.Transit[owner] = job, job, H.Count(owner) + 1
	ent.TW_Haul = job
	Note(job, "bought", site)
	H.Lift(job, man)
	return job
end

--- Gives a piece with no man (H.Idle) to Man, who must then walk to it. Returns whether he took it.
function H.Take(job, man)
	if job.Done or job.Man or not H.Able(man) or H.ByMan[man] then return false end
	job.Man, job.ManAt, H.ByMan[man] = man, nil, job
	Note(job, "taken", man:GetClass())
	return true
end

--- The pieces no man is bringing (a carrier fell, or the work was never staffed), oldest first.
function H.Idle()
	local out = {}
	for _, job in pairs(H.Jobs) do if not job.Man and not job.Done then out[#out + 1] = job end end
	table.sort(out, function(a, b) return a.Id < b.Id end)
	return out
end

-- The piece is held by the haul: not solid, weightless and out of the physics' reach, but still a free body (never frozen),
-- so it is moved only by the haul's own steps.
local function Hold(ent)
	ent:SetNotSolid(true)
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then
		ph:EnableMotion(true)
		ph:EnableGravity(false)
		ph:EnableCollisions(false)
		ph:SetVelocity(Vector(0, 0, 0))
	end
end

-- A piece let go from a man's arms rides CARRY_UP over his own feet, so at the foot of a step he cannot climb it sits
-- inside the step, and made solid there the physics throws it out. Lay sets it on what is under it first: its box is
-- swept down from one haul step (STEP_MAX) above to where it is, and stops on anything it meets on the way; a piece
-- clear where it is stays there. One inside something even that high (a wall or fence he stands against) is swept
-- instead from over Man's own feet, where he stands clear, out to where he held it, and stops at the first thing met.
local LayTr = { mask = MASK_SOLID, output = {} }
local function Lay(ent, man)
	if not (util and util.TraceHull and ent.WorldSpaceAABB) then return end
	local here = ent:GetPos()
	local lo, hi = ent:WorldSpaceAABB()
	LayTr.start, LayTr.endpos, LayTr.mins, LayTr.maxs, LayTr.filter = here + Vector(0, 0, H.STEP_MAX), here, lo - here, hi - here, ent
	util.TraceHull(LayTr)
	local tr = LayTr.output
	if tr.StartSolid and IsValid(man) then
		local at = man:GetPos()
		LayTr.start, LayTr.filter = Vector(at.x, at.y, here.z), { ent, man }
		util.TraceHull(LayTr)
	end
	if tr.Hit and not tr.StartSolid and tr.HitPos then ent:SetPos(tr.HitPos) end
end

-- The piece leaves Man's arms where it is (Lay: set on what is under it): solid again and falling free.
local function Unhand(ent, lay, man)
	if not IsValid(ent) then return end
	if lay then Lay(ent, man) end
	ent:SetNotSolid(false)
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableCollisions(true) ph:EnableGravity(true) ph:EnableMotion(true) ph:Wake() end
end

local function Free(job)
	local man = job.Man
	if man and H.ByMan[man] == job then H.ByMan[man] = nil end
	if IsValid(man) and job.Pin and man.TW_Seat == job.Pin then man:Seat(nil) end -- the job's hold on him ends with it
	job.Man, job.ManAt, job.Pin = nil, nil, nil
end

--- The man leaves the job (he fell, was removed or was given another): a carried piece drops where he stands and
--- stays there, loose, until another man takes it up.
function H.Drop(job, why)
	if job.Done or not job.Man then return end
	if job.State == "carried" then Unhand(job.Ent, true, job.Man) job.State, job.Placing = "loose", nil end
	Free(job)
	Note(job, "dropped", why)
end

-- A job over: a piece fixed or lost is no longer in transit.
local function Close(job)
	job.Done = true
	H.Jobs[job.Ent] = nil
	Free(job)
	H.Transit[job.Owner] = math.max(0, H.Count(job.Owner) - 1)
end

--- The piece is lost for Why: taken off the books, the entity freed (unless it is already gone, or Keep leaves it in
--- the world where it lies).
function H.Lose(job, why, keep)
	if not job or job.Done then return end
	if job.State == "carried" then Unhand(job.Ent, true, job.Man) end
	Close(job)
	H.Stats.Lost = H.Stats.Lost + 1
	local ent = job.Ent
	if IsValid(ent) then
		ent.TW_Haul = nil
		if why ~= "gone" and not keep then ent:Remove() end
	end
	Note(job, "lost", why)
end

--- Loses the piece Ent, if it is one in transit, for Why (its site or base is gone).
function H.Retire(ent, why) H.Lose(H.Jobs[ent], why) end

local function Fix(job)
	local ent = job.Ent
	ent:SetPos(job.To)
	ent:SetAngles(job.Ang)
	Unhand(ent)
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	ent.TW_Haul = nil
	Close(job)
	H.Stats.Fixed = H.Stats.Fixed + 1
	Note(job, "fixed", job.Site)
	if job.Fixed then job.Fixed(ent, job) end
end

--- Orders Man to run to Pos (he stops a few steps short, as a soldier does at any goal).
function H.Summon(man, pos)
	if not man.SetLastPosition then return end
	man:SetLastPosition(pos)
	man:SetSchedule(SCHED_FORCED_GO_RUN)
end

-- Holds Man to Pos for the job: every order he gets sends him there (a man with no Seat is only ordered there).
local function Pin(job, man, pos)
	if not man.Seat then return H.Summon(man, pos) end
	job.Pin = pos
	man:Seat(pos)
end

-- Walks Man to Pos; the order is renewed every ORDER_EVERY s (each order restarts his path).
local function Walk(job, man, pos, now)
	if now < job.NextOrder or not man.SetLastPosition then return end
	job.NextOrder = now + H.ORDER_EVERY
	Pin(job, man, pos)
end

-- Moves the piece toward Goal at Speed u/s, never more than STEP_MAX in one step, turning to Ang as it goes. True when it
-- is there.
local function Follow(ent, goal, ang, speed, dt)
	local here = ent:GetPos()
	local d = goal - here
	local len, step = d:Length(), math.min(speed * dt, H.STEP_MAX)
	if len <= step then ent:SetPos(goal) ent:SetAngles(ang) return true end
	ent:SetPos(here + d * (step / len))
	ent:SetAngles(LerpAngle(step / len, ent:GetAngles(), ang))
	return false
end

--- Takes the piece into Man's arms, where it lies: it then follows him at CARRY_SPEED.
function H.Lift(job, man)
	local ent = job.Ent
	Hold(ent)
	job.State, job.Pose, job.Best, job.Stood = "carried", H.Pose(ent:OBBMins(), ent:OBBMaxs()), nil, 0
	Note(job, "lifted", man:GetClass())
end

local function Step(job, now)
	local ent, dt = job.Ent, math.min(now - job.Last, 0.5)
	job.Last = now
	if not IsValid(ent) then return H.Lose(job, "gone") end
	if now - job.Bought > H.LIFETIME then return H.Lose(job, "timed out") end
	local man = job.Man
	if man and not H.Able(man) then H.Drop(job, "man down") man = nil end
	if not man then return end
	local here, there = man:GetPos(), ent:GetPos()
	local speed = job.ManAt and here:Distance(job.ManAt) / math.max(dt, 0.01) or math.huge -- how fast he moves, to tell work from a walk past
	job.ManAt = here
	if job.State == "loose" then
		if H.Near(here, there) then H.Lift(job, man) else Walk(job, man, there, now) end
	elseif job.State == "carried" then
		job.Placing = job.Placing or H.Near(here, job.To)
		if not job.Placing then
			-- His way ends short of the slot when he stands WORK_S without coming a body's width nearer than he has
			-- been: he cannot bring it there, so it leaves his arms where he stands and the slot is not sought again.
			local dist = here:Distance(job.To)
			if not job.Best or dist < job.Best - H.BODY_R then job.Best, job.Stood = dist, 0
			elseif speed <= H.STILL then job.Stood = job.Stood + dt end
			if job.Stood >= H.WORK_S then return H.Lose(job, "no way to its slot", true) end
			Walk(job, man, job.To, now)
		end
		local goal = job.Placing and job.To or man:LocalToWorld(job.Pose)
		local ang = job.Placing and job.Ang or Angle(0, man:GetAngles().y, 0)
		if Follow(ent, goal, ang, job.Placing and H.SLIDE or H.CARRY_SPEED, dt) and job.Placing then
			job.State = "set"
			if job.Pin ~= job.To then Pin(job, man, job.To) end
			Note(job, "set", job.Site)
		end
	else -- set: held at its slot; the work goes on only while he stands still at it
		if there:DistToSqr(job.To) > 1 then ent:SetPos(job.To) ent:SetAngles(job.Ang) end
		if not H.Near(here, job.To) then return Walk(job, man, job.To, now) end
		if speed > H.STILL then return end
		job.Work = job.Work + dt
		local knocks = TW.Fort and TW.Fort.KNOCKS
		if knocks and now >= job.NextKnock then
			job.NextKnock = now + H.KNOCK_EVERY
			ent:EmitSound(knocks[math.random(#knocks)], 75, math.random(90, 110), 0.8)
		end
		if job.Work >= H.WORK_S then Fix(job) end
	end
end

--- One step of every piece in transit at Now.
function H.Tick(now)
	for _, job in pairs(H.Jobs) do Step(job, now) end
end

if hook and hook.Add then
	-- A carrier killed or removed lets go first: a parent's removal would take the piece with it.
	hook.Add("TW_NPCKilled", "TW_Haul", function(man) local job = H.ByMan[man] if job then H.Drop(job, "carrier killed") end end)
	hook.Add("EntityRemoved", "TW_Haul", function(ent)
		local job = H.ByMan[ent]
		if job then H.Drop(job, "carrier gone") end
		if H.Jobs[ent] then H.Lose(H.Jobs[ent], "gone") end
	end)
end
timer.Create("TW_Haul", H.EVERY, 0, function()
	if not (TW.CV and TW.CV.Enabled) or TW.CV.Enabled:GetBool() then H.Tick(CurTime()) end
end)
