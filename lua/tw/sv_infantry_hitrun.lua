-- Hit and run: a raiding squad fires for a few seconds, breaks off into brush to one side, lies quiet, and takes the
-- next contact from there. Guerrilla sides do it with every squad; standard sides' raiders and ambushers do it on maps
-- thick with brush. Everyone else stands and fights (sv_infantry_brain.lua CloseIn).
local IsValid, Vector = IsValid, Vector
local Inf = TW.Infantry

local FIRE_MIN, FIRE_MAX, BREAK, LIE, BACK, SIDE, SEARCH = 5, 8, 7, 6, 800, 500, 450
local RING = 90

function Inf.HitRuns(squad)
	local order, doctrine = squad.Order, TW.Doctrine
	if not (order and doctrine and doctrine.Of) or squad.Swarm or squad.Captive or squad.EscortPly then return false end
	local label = doctrine.Of(squad.Base).Label
	if label == doctrine.Profiles.guerrilla.Label then return true end
	if label ~= doctrine.Profiles.standard.Label or not (TW.Brush and TW.Brush.Dense()) then return false end
	return order.Type == "ambush" or squad.Guerrilla == "raid"
end

local Down = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local WetAt = Vector()
-- Dry-enough ground at a spot (wading is fine, swimming is not), or nil.
local function Footing(at)
	Down.start, Down.endpos = Vector(at.x, at.y, at.z + 200), Vector(at.x, at.y, at.z - 400)
	util.TraceLine(Down)
	local o = Down.output
	if not o.Hit or o.StartSolid then return nil end
	WetAt:SetUnpacked(o.HitPos.x, o.HitPos.y, o.HitPos.z + 40)
	if util.PointContents and bit.band(util.PointContents(WetAt) or 0, CONTENTS_WATER) ~= 0 then return nil end
	return o.HitPos
end

--- Where to break off to: back from the threat and to one side (brush there for choice), nil when it is all deep water.
function Inf.BreakSpot(from, threat, side)
	local away = from - threat
	away.z = 0
	away:Normalize()
	local right = Vector(away.y, -away.x, 0)
	for _, reach in ipairs({ { BACK, SIDE * side }, { BACK, -SIDE * side }, { BACK * 0.5, 0 } }) do
		local aim = from + away * reach[1] + right * reach[2]
		local brush = TW.Brush and TW.Brush.Spot(aim, SEARCH)
		local spot = brush and Footing(brush) or Footing(aim)
		if spot then return spot end
	end
end

local function Send(members, spot, now, till)
	for i, man in ipairs(members) do
		if IsValid(man) and not (man.TW_Ride or man.TW_Board) then
			local goal = spot + Angle(0, i * (360 / #members), 0):Forward() * RING
			man.TW_ScootUntil, man.TW_Goal = till, goal
			man:SetLastPosition(goal)
			man:SetSchedule(SCHED_FORCED_GO_RUN)
		end
	end
end

local function Threat(members)
	for _, man in ipairs(members) do
		local enemy = IsValid(man) and man:GetEnemy()
		if IsValid(enemy) then return enemy:GetPos() end
	end
end

--- The squad's hit-and-run beat (1 Hz); true while it has the squad.
function Inf.HitRun(squad, members, fighting, now)
	local state = squad.Hit
	if not Inf.HitRuns(squad) then squad.Hit = nil return false end
	if state and state.Phase == "break" then
		if now < state.Until then return true end
		state.Phase, state.Until = "lie", now + LIE
	end
	if state and state.Phase == "lie" then
		if not fighting and now < state.Until then return true end
		squad.Hit, state = nil, nil
	end
	if not fighting then
		squad.Hit = nil
		return false
	end
	local at = Threat(members)
	if not at then return state ~= nil end
	if not state then
		state = { Phase = "fire", Start = now, Until = now + math.random(FIRE_MIN, FIRE_MAX) }
		squad.Hit = state
	end
	if now < state.Until and (squad.LastLoss or -1e9) <= state.Start then
		if Inf.Positions then Inf.Positions(squad, members, now) end -- shoot from good spots, no closing in
		return true
	end
	squad.HitSide = -(squad.HitSide or 1)
	local spot = Inf.BreakSpot(squad.Pos, at, squad.HitSide)
	if not spot then squad.Hit = nil return false end -- nowhere to go: stand and fight
	state.Phase, state.Until, state.Spot = "break", now + BREAK, spot
	Send(members, spot, now, now + BREAK)
	return true
end
