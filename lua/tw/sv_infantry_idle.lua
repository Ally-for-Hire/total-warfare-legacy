-- Idle life. A man with nothing to do does not stand staring where his whole squad stares: he watches his own sector and
-- scans it, kneels or sits a while, talks with a mate, checks his weapon, or strolls a few steps. Each on his own clock.
-- Anything happening (an order to move, an enemy, a shot at the squad) ends it at once. tw_soldier.lua draws it:
-- TW_Idle { Kind, Seq (a resting pose) }, TW_IdleLook (where he faces).

TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
local CurTime, IsValid, Vector, math, ipairs = CurTime, IsValid, Vector, math, ipairs

-- Seated or kneeling, the first the model has (measured: citizens sit, player models and Combine kneel with the rifle).
local REST = { "Sit_Ground", "cidle_ar2", "CrouchIdle" }
local TALK = { "ACT_GMOD_GESTURE_AGREE", "ACT_GMOD_GESTURE_BECON", "ACT_GMOD_GESTURE_DISAGREE", "ACT_SIGNAL_GROUP", "ACT_SIGNAL_FORWARD", "ACT_SIGNAL_HALT" }
local CHECK = { "ACT_GESTURE_RELOAD", "ACT_GESTURE_RELOAD_SMG1", "ACT_HL2MP_GESTURE_RELOAD_AR2" }
-- Kind, share of the draw, shortest and longest stay (s)
local KINDS = { { "watch", 0.4, 5, 12 }, { "rest", 0.22, 18, 45 }, { "chat", 0.2, 8, 20 }, { "check", 0.1, 4, 7 }, { "stroll", 0.04, 15, 30 } }
local CHAT_R2, STROLL = 180 * 180, 160

local function Quiet(man)
	return IsValid(man) and man:Health() > 0 and not (man.Arch or man.Goal or man.Enemy or man.TW_Ride or man.TW_Board or man.TW_Down
		or man.TW_Panic or man.TW_Manned or man.TW_Seat or man.TW_Scale)
end

-- Head turns, apart from the body: the models that have the pose (as aim_yaw is set, tw_soldier.lua).
local function Head(man, yaw, pitch)
	if not (man.LookupPoseParameter and man:LookupPoseParameter("head_yaw") >= 0) then return end
	man:SetPoseParameter("head_yaw", yaw)
	man:SetPoseParameter("head_pitch", pitch)
	man.TW_HeadOff = yaw ~= 0 or nil
end

local function End(man)
	man.TW_Idle, man.TW_IdleLook = nil, nil
	if man.TW_HeadOff then Head(man, 0, 0) end
end
local POINT = { "ACT_SIGNAL_FORWARD", "ACT_SIGNAL_GROUP" }

local function Gesture(man, names) TW.Gesture(man, names, math.random(#names)) end

-- An enemy base goes up: whoever has nobody to shoot at shouts, and every other man fires a burst into the sky.
hook.Add("TW_BaseFell", "TW_Cheer", function(fallen)
	for _, squad in ipairs(Inf.Squads) do
		if not squad.Captive and IsValid(squad.Base) and TW.BasesHostile(squad.Base, fallen) then
			for i, man in ipairs(squad.Members) do
				timer.Simple(math.Rand(1, 6), function()
					if not IsValid(man) or man:Health() <= 0 or man.TW_Down or IsValid(man.Enemy) then return end
					End(man)
					if i <= 2 then Inf.Occupy.Say(man, "win") end
					if i % 2 == 1 then
						man.TW_SupAt, man.TW_SupUntil = man:GetPos() + man:GetForward() * 600 + Vector(0, 0, 600), CurTime() + math.Rand(1, 2.5)
						man:NextThink(CurTime())
					end
				end)
			end
		end
	end
end)

-- Outward from the middle of the squad, so no two watch the same way; each look a fresh angle inside his arc.
local function Sector(man, squad, index)
	local pos = man:GetPos()
	local perch = man.TW_Post and man.TW_Post.Perch -- up on a roof he looks out from it
	local from = perch and perch.Pos or squad.Pos
	local dx, dy = pos.x - from.x, pos.y - from.y
	local base = (dx * dx + dy * dy > 900) and math.atan2(dy, dx) or index * 2.4
	local way = base + math.rad(math.Rand(-55, 55))
	return Vector(pos.x + math.cos(way) * 600, pos.y + math.sin(way) * 600, pos.z + 60)
end

local function Draw()
	local roll = math.random()
	for _, kind in ipairs(KINDS) do
		roll = roll - kind[2]
		if roll <= 0 then return kind end
	end
	return KINDS[1]
end

local function Begin(man, squad, index, now)
	local kind = Draw()
	local name = kind[1]
	if index == 1 and name == "rest" then name, kind = "watch", KINDS[1] end -- somebody always keeps watch
	if name == "stroll" and man.TW_Post and man.TW_Post.Perch then name = "watch" end -- no wandering off a roof
	local idle = { Kind = name }
	man.TW_IdleLook = Sector(man, squad, index)
	if name == "rest" then
		for _, pose in ipairs(REST) do
			local seq = man:LookupSequence(pose)
			if seq >= 0 then idle.Seq = seq break end
		end
	elseif name == "chat" then
		for _, mate in ipairs(squad.Members) do
			if mate ~= man and Quiet(mate) and mate:GetPos():DistToSqr(man:GetPos()) < CHAT_R2 then
				man.TW_IdleLook = mate:GetPos() + Vector(0, 0, 60)
				mate.TW_Idle, mate.TW_IdleLook, mate.TW_IdleAt = { Kind = "chat" }, man:GetPos() + Vector(0, 0, 60), now + math.Rand(kind[3], kind[4])
				break
			end
		end
		Gesture(man, TALK)
	elseif name == "check" then
		Gesture(man, CHECK)
	elseif name == "stroll" and man.TW_Post and Inf.SpotAt then
		-- a few steps along his post; the squad's hold walks him there
		local post, way = man.TW_Post, math.Rand(0, 6.28)
		local from = post.Home or post.Pos
		local spot = Inf.SpotAt(from.x + math.cos(way) * STROLL, from.y + math.sin(way) * STROLL, from.z, now)
		if spot and not spot.Bad then post.Home, post.Pos, post.Covered, post.Low = from, spot.Pos, false, false end
	end
	local stay = math.Rand(kind[3], kind[4])
	if name == "watch" and man.TW_Post and man.TW_Post.Perch then stay = stay * 0.5 end -- a lookout sweeps his ground
	man.TW_Idle, man.TW_IdleAt = idle, now + stay
end

--- One pass over every squad (1 Hz); a man only changes what he does when his own time is up.
function Inf.IdleLife(now)
	for _, squad in ipairs(Inf.Squads or {}) do
		if Inf.Occupy then Inf.Occupy.Think(squad, now) end -- errands for a holding squad (sv_infantry_occupy.lua)
		local alarmed =squad.Alarm and now < squad.Alarm.Until or squad.Swarm or squad.Captive or not squad.Pos
		for index, man in ipairs(squad.Members) do
			if alarmed or not Quiet(man) then
				-- shot at, a lookout points it out to the others
				if alarmed and IsValid(man) and man.TW_Idle and man.TW_Post and man.TW_Post.Perch then Gesture(man, POINT) end
				if IsValid(man) and (man.TW_Idle or man.TW_IdleAt) then End(man) man.TW_IdleAt = nil end
			elseif not man.TW_IdleAt then
				man.TW_IdleAt = now + math.Rand(1, 6) -- first a moment as he arrived
			elseif now >= man.TW_IdleAt then
				if man.TW_Far then man.TW_IdleAt = now + 4 else Begin(man, squad, index, now) end
			elseif man.TW_Idle and man.TW_Idle.Kind == "chat" and math.random() < 0.08 then
				Gesture(man, TALK)
			elseif man.TW_Idle and man.TW_Post and man.TW_Post.Perch and math.random() < 0.03 then
				Gesture(man, TALK) -- a lookout signals to the ones below
			elseif man.TW_Idle and not man.TW_Far and math.random() < 0.3 then
				Head(man, math.Rand(-55, 55), math.Rand(-10, 10))
			end
		end
	end
end

if timer and timer.Create then timer.Create("TW_IdleLife", 1, 0, function() Inf.IdleLife(CurTime()) end) end
