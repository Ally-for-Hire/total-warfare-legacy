-- Feeling under fire: rounds that pass close or hit (sv_infantry_hear.lua) send a "fire" signal onto the ground
-- (sv_signal.lua), where it fades. It raises fear, 1 calm to 4, which spoils aim. What a squad's ground holds against it puts the squad into one of three states (calm, "fire", "pinned"); every change is shouted and gestured. Under fire they take cover
-- (Inf.Alarm), shoot worse (TW_ShakeMul, tw_soldier.lua), a man or two fire back at where it comes from (TW_SupAt) and,
-- if it goes on, one moves round to the side (a "flank" post, as errands are, sv_infantry_occupy.lua). It runs as a
-- chain on sv_cascade.lua: "signal" -> "heat" (lasts while a squad is hot) -> "heat.state" (pin, shout) and
-- "heat.under" (cover, return fire, flank). Cost: one pass over the squads per shot fired, plain arithmetic; nothing
-- while nobody is shot at.
if not SERVER then return end

TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
local H = {}
Inf.Heat = H
local C, S = TW.Cascade, TW.Signal
local IsValid, Vector, ipairs, math = IsValid, Vector, ipairs, math

H.HALF = S.Kinds.fire.Half -- s for the feeling to halve
H.FIRE, H.PIN, H.EASE, H.CALM = 1.5, 7, 3, 0.5
H.FEAR, H.SPREAD = 4, 2.2 -- fear and the spread multiplier at a felt strength of PIN (proposed)
local SUPPRESS_R, FLANK_AFTER, FLANK_EVERY, FLANK_SIDE = 3000, 3, 30, 550
local GESTURE = { fire = { "ACT_SIGNAL_TAKECOVER", "ACT_SIGNAL_GROUP" }, pinned = { "ACT_SIGNAL_HALT", "ACT_SIGNAL_TAKECOVER" },
	recover = { "ACT_SIGNAL_FORWARD", "ACT_SIGNAL_ADVANCE" } }

local function Feels(squad) return squad.Pos and not (squad.Swarm or squad.Captive) end

function H.Level(squad, now)
	if not Feels(squad) then return 0 end
	return math.min(S.At("fire", squad.Pos, squad.Base, now), 2 * H.PIN)
end

function H.Add(squad, amount, from, now, by)
	if Feels(squad) then S.Send("fire", squad.Pos, amount, by, from, now) end
end

--- A man was shot: far stronger than a round going past.
function H.Hurt(squad, from, now, by) H.Add(squad, 2, from, now, by) end

function H.Fear(level) return 1 + (H.FEAR - 1) * math.min(level / H.PIN, 1) end
function H.Spread(level) return 1 + (H.SPREAD - 1) * (H.Fear(level) - 1) / (H.FEAR - 1) end

local function Gesture(man, names)
	if not (man.RestartGesture and man.SelectWeightedSequence) then return end
	for _, name in ipairs(names) do
		local act = _G[name]
		if act and (man:SelectWeightedSequence(act) or -1) >= 0 then man:RestartGesture(act) return end
	end
end

local function Able(man)
	return IsValid(man) and man:Health() > 0 and not (man.Arch or man.TW_Down or man.TW_Panic or man.TW_Ride or man.TW_Board or man.TW_Scale)
end

-- A squad nobody is near keeps the number and nothing else to look at or hear.
local function Watched(squad)
	for _, man in ipairs(squad.Members) do if IsValid(man) and not man.TW_Far then return true end end
	return false
end

local function Shout(squad, what)
	if not Watched(squad) then return end
	local caller
	for _, man in ipairs(squad.Members) do
		if Able(man) then
			caller = caller or man
			if man ~= squad.Officer then caller = man break end
		end
	end
	if not caller then return end
	if Inf.Occupy and Inf.Occupy.Say then Inf.Occupy.Say(caller, what) end
	Gesture(caller, GESTURE[what])
end

local function Steady(squad)
	squad.CascadeBelief = nil
	for _, man in ipairs(squad.Members) do
		if IsValid(man) then man.TW_ShakeMul, man.TW_SupAt, man.TW_SupUntil = nil, nil, nil end
	end
end

local function Change(squad, state, now)
	local was = squad.TW_HeatState
	if state == was then return end
	squad.TW_HeatState = state
	squad.TW_HeatSince = state and (squad.TW_HeatSince or now) or nil
	C.Raise("heat.state", { Key = squad, Pos = squad.Pos, State = state, Was = was })
end

local function Pin(ev, now)
	if ev.State ~= "pinned" then return end
	for i, man in ipairs(ev.Key.Members) do
		if Able(man) then
			man.NextShot = math.max(man.NextShot or 0, now + 0.4 + (i % 4) * 0.2) -- heads down, not all up again at once
			if man.TW_Post then man.TW_Post.Low = true end
		end
	end
	return true
end

local function Call(ev)
	if not ev.State then
		Steady(ev.Key)
		Shout(ev.Key, "recover")
		return true
	end
	if ev.State == "pinned" or not ev.Was then
		Shout(ev.Key, ev.State)
		return true
	end
end

-- One man, two when not pinned, with nobody in sight fires where the rounds come from, to keep heads down there.
local function Suppress(squad, now)
	local from, want = squad.TW_HeatFrom, squad.TW_HeatState == "pinned" and 1 or 2
	if not from then return end
	for _, man in ipairs(squad.Members) do
		if want == 0 then return end
		if Able(man) and man ~= squad.Officer and not man.TW_AT and not IsValid(man:GetEnemy()) and man:GetPos():DistToSqr(from) < SUPPRESS_R * SUPPRESS_R then
			man.TW_SupAt, man.TW_SupUntil = from, now + 1.5
			want = want - 1
		end
	end
	return want < (squad.TW_HeatState == "pinned" and 1 or 2)
end

local function Flank(squad, now)
	if now - squad.TW_HeatSince < FLANK_AFTER or now < (squad.TW_FlankAt or 0) or #squad.Members < 4 then return end
	local from, at = squad.TW_HeatFrom, squad.Pos
	if not from then return end
	local x, y = from.x - at.x, from.y - at.y
	local len = math.sqrt(x * x + y * y)
	if len < 300 then return end
	x, y = x / len, y / len
	for _, side in ipairs(math.random() < 0.5 and { 1, -1 } or { -1, 1 }) do
		local ahead = math.min(len * 0.4, 500)
		local spot = Inf.SpotAt and Inf.SpotAt(at.x + x * ahead - y * FLANK_SIDE * side, at.y + y * ahead + x * FLANK_SIDE * side, at.z, now)
		if spot and not spot.Bad then
			for i = #squad.Members, 1, -1 do
				local man = squad.Members[i]
				if Able(man) and man ~= squad.Officer and not (man.TW_AT or man.TW_SupAt or man.WeaponClass == "tw_hmg") then
					man.TW_Post = { Pos = spot.Pos, Order = squad.TW_HoldOrder, Alarm = squad.Alarm, Until = now + 20, Keep = "flank",
						Covered = false, Low = false, Dir = 1, Look = from }
					man.TW_ScootUntil = now + 12 -- the close-in and the reposting leave him be
					man:SetLastPosition(spot.Pos)
					man:SetSchedule(SCHED_FORCED_GO_RUN)
					squad.TW_FlankAt = now + FLANK_EVERY
					if Watched(squad) and Inf.Occupy and Inf.Occupy.Say then Inf.Occupy.Say(man, "flank") end
					return true
				end
			end
			return
		end
	end
end

--- One squad's pass: what the number says it is now.
function H.Update(squad, now)
	local level, state = H.Level(squad, now), squad.TW_HeatState
	if level < H.CALM and not state then return end
	if level >= H.PIN then state = "pinned"
	elseif state == "pinned" then if level < H.EASE then state = "fire" end
	elseif level >= H.FIRE then state = "fire"
	end
	if level < H.CALM then state = nil end
	Change(squad, state, now)
	if not state then return end
	C.Raise("heat.under", { Key = squad, Pos = squad.Pos })
end

local function Cover(ev, now)
	local squad = ev.Key
	local state = squad.TW_HeatState
	if not state then return end
	if squad.TW_HeatFrom and Inf.Alarm then Inf.Alarm(squad, squad.TW_HeatFrom, now) end
	for _, man in ipairs(squad.Members) do
		if IsValid(man) then man.TW_ShakeMul = H.Spread(H.Level(squad, now)) end
	end
end

-- Fire landed somewhere: whoever stands on that ground starts feeling it, and learns where it came from.
C.On("signal", "heat", function(ev, now)
	if ev.Kind ~= "fire" then return end
	local woke = false
	for _, squad in ipairs(Inf.Squads or {}) do
		if Feels(squad) and S.Covers("fire", ev.Pos, squad.Pos) and H.Level(squad, now) > 0 then
			if ev.From then squad.TW_HeatFrom = H.Believe(squad, ev.By, ev.From) end
			-- One "heat" step per hot squad; asked for again only if that one was lost.
			local due = squad.CascadeHeatDue
			if not due or now - due > C.LIFE then
				squad.CascadeHeatDue, woke = now, true
				C.Raise("heat", { Key = squad, Pos = squad.Pos })
			end
		end
	end
	return woke
end)

C.On("heat", "feel", function(ev, now)
	local squad = ev.Key
	H.Update(squad, now)
	if squad.TW_HeatState or H.Level(squad, now) >= H.CALM then
		squad.CascadeHeatDue = now + 0.25
		C.Again(0.25)
	else
		squad.CascadeHeatDue = nil
	end
end)
C.On("heat.state", "pin", Pin)
C.On("heat.state", "shout", Call)
C.On("heat.under", "cover", Cover)
C.On("heat.under", "coverfire", function(ev, now) return ev.Key.TW_HeatState and Suppress(ev.Key, now) end)
C.On("heat.under", "flank", function(ev, now) return ev.Key.TW_HeatState and Flank(ev.Key, now) end)

timer.Remove("TW_Heat") -- the 4 Hz pass of before, on a game that reloads this file
