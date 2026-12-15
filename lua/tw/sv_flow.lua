-- Flow: the war's tempo, read from what the war already does and published for the camera (dev/docs/FLOW.md).
-- Skirmish (always), Buildup (a war plan's squads are on their way), Strike (an assault is live, or a plan's squads have
-- reached its target), Lull (a plan's rest). Read only: it orders nothing, so no side is helped or held back.
-- TW.Flow.Phase / At / Since are what the battle cam reads; tw_drama 0 stops nothing here (it only reads).

TW = TW or {}
TW.Flow = TW.Flow or {}
local F = TW.Flow
local IsValid, CurTime, Vector, pairs, math = IsValid, CurTime, Vector, pairs, math

F.EVERY_S = 2
F.PHASES = { "skirmish", "buildup", "strike", "lull" }
F.Phase, F.At, F.Since = F.Phase or "skirmish", F.At, F.Since or 0
F.Changes = F.Changes or {} -- the last few { T, Phase }, for the live report

--- The phase now and where it centres (a Vector, or nil), from Plans (pact key -> { Target = { Pos }, Reached }), Active
--- (base -> { Target = region }) and Memo (pact key -> { RestUntil }). Pure.
function F.Read(plans, active, memo, now)
	local buildAt
	for _, plan in pairs(plans or {}) do
		local pos = plan.Target and plan.Target.Pos
		if plan.Reached then return "strike", pos end
		buildAt = buildAt or pos or false
	end
	for _, live in pairs(active or {}) do
		if IsValid(live.Target) then return "strike", live.Target:GetPos() end
	end
	if buildAt ~= nil then return "buildup", buildAt or nil end
	for _, m in pairs(memo or {}) do
		if (m.RestUntil or 0) > now then return "lull", nil end
	end
	return "skirmish", nil
end

F.BIAS, F.PULL = 0.25, 6000 -- the most a place can weigh more (a share), and the u over which that halves
F.FADE_S, F.CALM_S, F.LOG_GAP_S, F.LOG_MAX = 180, 120, 5, 40 -- s a phase's pull lasts; s after a strike before it pulls again
F.Strength, F.LastStrike, F.Used, F.Nudges = F.Strength or 0, F.LastStrike or -1e9, F.Used or {}, F.Nudges or {}

--- How hard the flow pulls now, 0..1, from readiness and not from a clock: nothing to build to is 0; it fades to 0 over
--- FADE_S of one phase, so it never pushes for long; for CALM_S after a strike it does not pull at all (the war has had its
--- climax); and half as hard when nobody is watching (watched: the camera or a player looks somewhere). Pure.
function F.Pull(phase, at, since, lastStrike, watched, now)
	if not at or (phase ~= "buildup" and phase ~= "strike") then return 0 end
	local fade = math.max(0, 1 - (now - since) / F.FADE_S)
	local calm = math.min(1, math.max(0, (now - lastStrike) / F.CALM_S))
	return fade * calm * (watched and 1 or 0.5)
end

--- A small weight for the commanders' choice of where to go (zone value, hunt worth, assault threshold): 1 with no pull,
--- up to 1 + BIAS on the place buildup or strike centres on, falling away with distance. The same for every side, never
--- below 1, never a cheat: it only tips which fight is chosen when the choices are close. Who is the caller, noted for
--- dev (F.Nudges, at most one entry per caller every LOG_GAP_S).
function F.Bias(pos, who)
	local at = F.At
	if not (at and pos) or F.Strength <= 0 then return 1 end
	local dx, dy = (tonumber(pos.x) or at.x) - at.x, (tonumber(pos.y) or at.y) - at.y -- a position may be a plain table
	local factor = 1 + F.BIAS * F.Strength / (1 + math.sqrt(dx * dx + dy * dy) / F.PULL)
	if who then
		local now = CurTime()
		F.Used[who] = (F.Used[who] or 0) + 1
		if now - (F.Used[who .. ":at"] or -1e9) >= F.LOG_GAP_S then
			F.Used[who .. ":at"] = now
			F.Nudges[#F.Nudges + 1] = { T = math.floor(now), Who = who, Phase = F.Phase, Factor = math.floor(factor * 1000) / 1000 }
			if #F.Nudges > F.LOG_MAX then table.remove(F.Nudges, 1) end
		end
	end
	return factor
end

local function Think(now)
	local w, a = TW.Warplan, TW.Assault
	local phase, at = F.Read(w and w.Plans, a and a.Active, w and w.Memo, now)
	if phase ~= F.Phase then
		if F.Phase == "strike" then F.LastStrike = now end
		F.Phase, F.Since = phase, now
		F.Changes[#F.Changes + 1] = { T = math.floor(now), Phase = phase }
		if #F.Changes > 20 then table.remove(F.Changes, 1) end
	end
	F.At = at
	local att = TW.Attention
	F.Strength = F.Pull(F.Phase, F.At, F.Since, F.LastStrike, att and att.At ~= nil, now)
end

timer.Create("TW_Flow", F.EVERY_S, 0, function() Think(CurTime()) end)
