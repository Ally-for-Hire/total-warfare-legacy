-- Nerve. Every squad of men has it: losses take it away, quiet gives it back. When it runs out the squad either breaks
-- and runs for home, shouting, not shooting (rout), or closes round its officer and fights where it is until the end
-- (last stand). Creatures, prisoners and player escorts are never affected. Orders go through Inf.SetOrder.

TW = TW or {}
TW.Morale = TW.Morale or {}
local M = TW.Morale
local D = TW.Drama
local IsValid, CurTime, Vector, math = IsValid, CurTime, Vector, math

M.LOW, M.STAND_CHANCE = 0.4, 0.4
local ROUT_S, STAND_S, RECOVER, QUIET_S = 14, 45, 0.03, 8

local function Home(squad) return IsValid(squad.Base) and squad.Base:GetPos() end
local function Steady(squad) return not (squad.Swarm or squad.Captive or squad.EscortPly or squad.Riding) end

--- Squad routs away from From (a position, or nil).
function M.Rout(squad, from, now)
	if TW.Draw and TW.Draw.Is(squad.Base, "Nature", "stubborn") then return M.Stand(squad, now) end
	local home = Home(squad)
	if not home then return end
	squad.RoutUntil, squad.StageUntil, squad.Nerve = now + ROUT_S, nil, 0.55
	TW.Infantry.Break(squad, now)
	for i, m in ipairs(squad.Members) do
		if IsValid(m) and not (m.TW_Down or m.TW_Ride or m.Arch) then
			m.TW_Panic, m.TW_Post, m.Enemy, m.CurAct = true, nil, nil, nil
			m.TW_ScootUntil = now + 4
			if not (from and m:Flee(from, 700, 4)) then m:SetLastPosition(home) m:SetSchedule(SCHED_FORCED_GO_RUN) end
			if i <= 2 and D then D.Cry(m, true) end
		end
	end
	M.Running = M.Running or {}
	M.Running[squad] = true
end

--- Squad closes round its officer and holds to the end.
function M.Stand(squad, now)
	local lead = IsValid(squad.Officer) and not squad.Officer.TW_Down and squad.Officer or nil
	for _, m in ipairs(squad.Members) do if not lead and IsValid(m) and not m.TW_Down then lead = m end end
	if not lead then return end
	local at = lead:GetPos()
	TW.Infantry.Attach(squad, nil)
	squad.BrokenUntil, squad.StageUntil = nil, nil
	TW.Infantry.SetOrder(squad, { Type = "stand", Pos = at, Stage = true }, now)
	squad.StandUntil, squad.StageUntil, squad.Nerve = now + STAND_S, now + STAND_S, 1
	local n = #squad.Members
	for i, m in ipairs(squad.Members) do
		if IsValid(m) and not (m.TW_Down or m.TW_Ride) then
			m:SetCurrentWeaponProficiency(4)
			local a = i / n * 6.283
			if m ~= lead then m:SetLastPosition(at + Vector(math.cos(a) * 90, math.sin(a) * 90, 0)) m:SetSchedule(SCHED_FORCED_GO_RUN) end
		end
	end
	if D then D.Cry(lead) end
end

--- Npc was killed or dropped: his squad's nerve takes it. Weight: 1 a death, less for a wound.
function M.Hurt(npc, weight)
	local squad = npc.TW_Squad
	if not (squad and D and D.On() and Steady(squad)) then return end
	local now = CurTime()
	weight = weight or 1
	squad.HurtAt = now
	local size = math.max(squad.Size or #squad.Members, 3)
	squad.Nerve = (squad.Nerve or 1) - weight * (0.9 / size + (npc.TW_Officer and 0.2 or 0))
	if squad.Nerve > M.LOW or #squad.Members < 2 or (squad.RoutUntil or 0) > now or (squad.StandUntil or 0) > now then return end
	local from = IsValid(npc.Enemy) and npc.Enemy:GetPos() or npc:GetPos()
	-- next tick: the dying man has left the squad by then (Inf.OnMemberGone)
	timer.Simple(0, function()
		if #squad.Members < 2 then return end
		if math.random() < M.STAND_CHANCE then M.Stand(squad, CurTime()) else M.Rout(squad, from, CurTime()) end
	end)
end

hook.Add("TW_NPCKilled", "TW_Morale", function(npc)
	if not (npc.TW_Down and npc.TW_Down.Wounded) then M.Hurt(npc, 1) else M.Hurt(npc, 0.5) end
end)

timer.Create("TW_Morale", 1, 0, function()
	local inf = TW.Infantry
	if not (inf and inf.Squads) then return end
	local now = CurTime()
	for _, squad in ipairs(inf.Squads) do
		if squad.Nerve and squad.Nerve < 1 and now - (squad.HurtAt or 0) > QUIET_S then squad.Nerve = math.min(1, squad.Nerve + RECOVER) end
	end
	for squad in pairs(M.Running or {}) do
		if now >= (squad.RoutUntil or 0) then
			M.Running[squad] = nil
			for _, m in ipairs(squad.Members) do if IsValid(m) then m.TW_Panic, m.CurAct = nil, nil end end
		end
	end
end)
