-- Haul (dev/docs/BUILD_PLAN.md F2): a piece of a work is brought and fixed by a man, never raised out of the ground.
-- A job is one piece the caller has bought and spawned at its side's depot. A piece is in one place at a time:
--   loose   lying where it was made or where its carrier fell; waits for a living man to walk to it
--   carried parented to that man, slid into his arms, moving with him to its slot
--   set     at its slot, unfrozen; becomes fixed only after WORK_S seconds of a living man within REACH of it
--   fixed   frozen; the job ends and the caller's Fixed(ent) registers the work
-- A man who dies, is removed or is taken off the job leaves the piece where it is, loose; it moves again only when
-- another living man (H.Take) walks to it. Every piece is counted from purchase (H.Start) to fixed or lost with a cause
-- in H.Log, so Stats.Bought == live + Stats.Fixed + Stats.Lost always. Nothing here reads who is looking.
TW.Haul = TW.Haul or {}
local H = TW.Haul
H.TRANSIT_MAX = 6 -- pieces one side has bought and not yet fixed or lost
H.REACH, H.FLOOR = 150, 96 -- a man this near (soldiers stop 120 u from a goal) and on the same floor can lift, set or work a piece
H.WORK_S, H.SLIDE = 6, 160 -- working time at the slot before a piece is fixed; u/s a piece moves into or out of a man's arms
H.LIFETIME, H.EVERY, H.KNOCK_EVERY, H.ORDER_EVERY = 300, 0.1, 0.6, 1 -- s: a piece not fixed by then is lost; tick; hammer blow; re-order a walker
H.BODY_R, H.CARRY_FWD, H.CARRY_UP, H.LOG_MAX = 16, 20, 8, 256 -- a carried piece rides in front of him, its foot CARRY_UP off the ground
H.CV = H.CV or (CreateConVar and CreateConVar("tw_haul", "0", FCVAR_ARCHIVE, "1 = a fort's cover is carried to its place and fixed by the crew (unproven in play). 0 = pieces rise out of the ground as before. Applies to pieces bought next.", 0, 1))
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

--- Whether Man can work: alive, not down, not on a vehicle or in a launcher team's drill.
function H.Able(man)
	return IsValid(man) and man:Health() > 0 and not (man.Arch or man.TW_AT or man.TW_Ride or man.TW_Board or man.TW_Down)
end

--- Whether A (a man's feet) is within REACH of B on its floor.
function H.Near(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return dx * dx + dy * dy <= H.REACH * H.REACH and math.abs(a.z - b.z) <= H.FLOOR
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

--- Takes a bought piece Ent (spawned at the depot, loose) into the haul: Man fetches it, carries it to To (its origin)
--- at Ang and works it for WORK_S s; Fixed(ent, job) is called once when it is fixed. Returns the job, or nil and why.
function H.Start(ent, owner, site, man, to, ang, fixed)
	local ok, why = H.Room(owner, man)
	if not ok then return nil, why end
	if not (IsValid(ent) and IsValid(owner) and to and ang and ent.GetPhysicsObject) then return nil, "bad piece" end
	H.Stats.Bought = H.Stats.Bought + 1
	local job = { Id = H.Stats.Bought, Ent = ent, Owner = owner, Site = site, Man = man, To = to, Ang = ang, Fixed = fixed,
		State = "loose", Work = 0, Bought = CurTime(), Last = CurTime(), NextOrder = 0, NextKnock = 0 }
	H.Jobs[ent], H.ByMan[man], H.Transit[owner] = job, job, H.Count(owner) + 1
	ent.TW_Haul = job
	Note(job, "bought", site)
	return job
end

--- Gives a piece with no man (H.Idle) to Man, who must then walk to it. Returns whether he took it.
function H.Take(job, man)
	if job.Done or job.Man or not H.Able(man) or H.ByMan[man] then return false end
	job.Man, H.ByMan[man] = man, job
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

-- The piece leaves a man's arms where it is: its own world place and angles kept, solid and moving again.
local function Unhand(ent)
	if not IsValid(ent) then return end
	local at, ang = ent:GetPos(), ent:GetAngles()
	ent:SetParent(nil)
	ent:SetPos(at)
	ent:SetAngles(ang)
	ent:SetNotSolid(false)
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(true) ph:Wake() end
end

local function Free(job)
	if job.Man and H.ByMan[job.Man] == job then H.ByMan[job.Man] = nil end
	job.Man = nil
end

--- The man leaves the job (he fell, was removed or was given another): a carried piece drops where he stands and
--- stays there, loose, until another man takes it up.
function H.Drop(job, why)
	if job.Done or not job.Man then return end
	if job.State == "carried" then Unhand(job.Ent) job.State, job.Placing = "loose", nil end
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

--- The piece is lost for Why: taken off the books, the entity freed (unless it is already gone).
function H.Lose(job, why)
	if not job or job.Done then return end
	if job.State == "carried" then Unhand(job.Ent) end
	Close(job)
	H.Stats.Lost = H.Stats.Lost + 1
	local ent = job.Ent
	if IsValid(ent) then
		ent.TW_Haul = nil
		if why ~= "gone" then ent:Remove() end
	end
	Note(job, "lost", why)
end

--- Loses the piece Ent, if it is one in transit, for Why (its site or base is gone).
function H.Retire(ent, why) H.Lose(H.Jobs[ent], why) end

local function Fix(job)
	local ent = job.Ent
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	ent.TW_Haul = nil
	Close(job)
	H.Stats.Fixed = H.Stats.Fixed + 1
	Note(job, "fixed", job.Site)
	if job.Fixed then job.Fixed(ent, job) end
end

-- Walks Man to Pos; the order is renewed every ORDER_EVERY s (each order restarts his path).
local function Walk(job, man, pos, now)
	if now < job.NextOrder or not man.SetLastPosition then return end
	job.NextOrder = now + H.ORDER_EVERY
	man:SetLastPosition(pos)
	man:SetSchedule(SCHED_FORCED_GO_RUN)
end

-- Moves the carried piece toward Target (its place in the man's frame) at SLIDE u/s, turning to Ang as it goes.
-- True when it is there.
local function Slide(ent, target, ang, dt)
	local here = ent:GetLocalPos()
	local d = target - here
	local len, step = d:Length(), H.SLIDE * dt
	if len <= step then ent:SetLocalPos(target) ent:SetLocalAngles(ang) return true end
	ent:SetLocalPos(here + d * (step / len))
	ent:SetLocalAngles(LerpAngle(step / len, ent:GetLocalAngles(), ang))
	return false
end

local function Lift(job, man)
	local ent = job.Ent
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	local at, ang = ent:GetPos(), ent:GetAngles()
	ent:SetNotSolid(true)
	ent:SetParent(man)
	ent:SetLocalPos(man:WorldToLocal(at)) -- stays where it lay; the slide brings it to his arms
	ent:SetLocalAngles(man:WorldToLocalAngles(ang))
	job.State, job.Pose = "carried", H.Pose(ent:OBBMins(), ent:OBBMaxs())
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
	if job.State == "loose" then
		if H.Near(here, there) then Lift(job, man) else Walk(job, man, there, now) end
	elseif job.State == "carried" then
		job.Placing = job.Placing or H.Near(here, job.To)
		if not job.Placing then Walk(job, man, job.To, now) end
		local target = job.Placing and man:WorldToLocal(job.To) or job.Pose
		local ang = job.Placing and man:WorldToLocalAngles(job.Ang) or Angle(0, 0, 0)
		if Slide(ent, target, ang, dt) and job.Placing then
			Unhand(ent)
			ent:SetPos(job.To)
			ent:SetAngles(job.Ang)
			job.State = "set"
			Note(job, "set", job.Site)
		end
	elseif H.Near(here, there) then -- set: the work goes on only while he stands at it
		job.Work = job.Work + dt
		local knocks = TW.Fort and TW.Fort.KNOCKS
		if knocks and now >= job.NextKnock then
			job.NextKnock = now + H.KNOCK_EVERY
			ent:EmitSound(knocks[math.random(#knocks)], 75, math.random(90, 110), 0.8)
		end
		if job.Work >= H.WORK_S then Fix(job) end
	else
		Walk(job, man, there, now)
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
