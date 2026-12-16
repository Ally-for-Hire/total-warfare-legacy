-- Self-preservation. Where a side has just been losing men is marked on the field ("dead:<base>", one per man, fading).
-- A squad about to walk onto such ground, or onto a vehicle it has nothing to hurt, goes round it; else gets down short
-- of it; and only after PATIENCE s crosses, half at a time. Defending its own base it stands and fights.
TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
local IsValid, Vector, math = IsValid, Vector, math

Inf.DREAD, Inf.PATIENCE, Inf.BOUND_S = 2.5, 20, 4 -- men lately lost on the spot; s down before crossing; s a bound
local FADE, SPREAD = 60, 200 -- s a death's mark takes to halve; u it reaches
local STEP, AHEAD, SIDE, HOME_R, ARMOR_R, PINNED_S, ROUND_S = 300, 1500, 800, 1500, 1200, 8, 30

local function Channel(base) return "dead:" .. base:EntIndex() end

--- A man of Squad fell at Pos.
function Inf.NoteFall(squad, pos, now)
	if not (squad and IsValid(squad.Base) and TW.Field) then return end
	TW.Field.Half.dead = FADE
	TW.Field.Deposit(Channel(squad.Base), pos.x, pos.y, 1, SPREAD, now)
	local fell = squad.Fell or {}
	squad.Fell = fell
	fell[#fell + 1] = now
	if #fell > 4 then table.remove(fell, 1) end
end

--- Two men lost within PINNED_S s: nobody walks forward into that.
function Inf.Pinned(squad, now)
	local fell = squad.Fell
	return fell ~= nil and #fell >= 2 and now - fell[#fell - 1] < PINNED_S
end

-- The first point within AHEAD u on the way From to To where DREAD men lately fell, or nil.
local function Worst(ch, from, to, now)
	local dx, dy = to.x - from.x, to.y - from.y
	local len = math.sqrt(dx * dx + dy * dy)
	for d = STEP, math.min(AHEAD, len), STEP do
		local x, y = from.x + dx / len * d, from.y + dy / len * d
		if TW.Field.At(ch, x, y, now) >= Inf.DREAD then return Vector(x, y, from.z) end
	end
end

local function Dread(squad, members, goal, now)
	local at = Worst(Channel(squad.Base), squad.Pos, goal, now)
	if at then return at end
	for _, man in ipairs(members) do if IsValid(man) and man.TW_AT then return nil end end
	local armor = Inf.VehicleThreat and Inf.VehicleThreat(squad, goal, now, ARMOR_R)
	if armor and squad.Pos:DistToSqr(armor.P) < 4 * AHEAD * AHEAD then return armor.P * 1 end
end

-- A point to one side from which both legs are clean, or nil.
local function Round(squad, goal, now)
	local ch = Channel(squad.Base)
	local dx, dy = goal.x - squad.Pos.x, goal.y - squad.Pos.y
	local len = math.max(1, math.sqrt(dx * dx + dy * dy))
	local half = math.min(len * 0.5, AHEAD * 0.6)
	for _, sign in ipairs({ 1, -1 }) do
		local via = Vector(squad.Pos.x + (dx * half - dy * SIDE * sign) / len, squad.Pos.y + (dy * half + dx * SIDE * sign) / len, squad.Pos.z)
		if (not Inf.Walkable or Inf.Walkable(squad.Pos, via)) and not Worst(ch, squad.Pos, via, now) and not Worst(ch, via, goal, now) then return via end
	end
end

local function GoVia(members, via, now, move)
	for i, man in ipairs(members) do
		if IsValid(man) and now >= (man.TW_ScootUntil or 0) then move(man, via + Vector(math.cos(i) * 80, math.sin(i) * 80, 0), true) end
	end
end

--- True when Squad, ordered to Goal, is being kept out of harm this think (Move(man, pos, run) sends a man).
function Inf.Nerve(squad, members, goal, now, move)
	local order = squad.Order
	if squad.Swarm or squad.Captive or squad.Bailed or (squad.StageUntil or 0) > now
		or (squad.StandUntil or 0) > now or (squad.RoutUntil or 0) > now -- a last stand or a rout is morale's (sv_morale.lua)
		or not (order and order.Type ~= "retreat" and IsValid(squad.Base) and TW.Field) then return false end
	if goal:DistToSqr(squad.Base:GetPos()) < HOME_R * HOME_R then squad.Caution = nil return false end -- home: they stand
	local state = squad.Caution
	if state and state.Order ~= order then state, squad.Caution = nil, nil end
	if state and state.Via then
		if squad.Pos:DistToSqr(state.Via) > 300 * 300 and now < state.Until then GoVia(members, state.Via, now, move) return true end
		state, squad.Caution = nil, nil
	end
	local at = Dread(squad, members, goal, now)
	local pinned = Inf.Pinned(squad, now)
	if not (at or pinned) then squad.Caution = nil return false end
	if not state then
		local via = at and Round(squad, goal, now)
		if via then
			squad.Caution = { Order = order, Via = via, Until = now + ROUND_S }
			GoVia(members, via, now, move)
			return true
		end
		state = { Order = order, Since = now }
		squad.Caution = state
	end
	at = at or goal
	if pinned or now - state.Since < Inf.PATIENCE then
		Inf.TakeCover(squad, members, squad.Pos, at, now)
		return true
	end
	-- They cross: one half runs while the other stays down, turn about.
	local turn = math.floor((now - state.Since) / Inf.BOUND_S) % 2
	for i, man in ipairs(members) do
		if IsValid(man) and not man.TW_Mind and now >= (man.TW_ScootUntil or 0) then -- a man the mind drives is not this order's
			if i % 2 == turn then move(man, goal, true) elseif man.StopGoal then man:StopGoal() end
		end
	end
	return true
end

if hook and hook.Add then
	hook.Add("TW_NPCKilled", "TW_Nerve", function(npc)
		if npc.TW_Squad then Inf.NoteFall(npc.TW_Squad, npc:GetPos(), CurTime()) end
	end)
end
