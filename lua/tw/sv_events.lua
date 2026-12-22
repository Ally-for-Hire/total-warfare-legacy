-- War events (the living war, TOTAL_WARFARE.md section 0 stroke A): the moments a watcher remembers, decided from what
-- the war already measures and carried out by the side's own squads. Each side has at most one event at a time; it
-- starts when its condition turns true, is announced, holds until the condition changes, and its end is announced too.
--   counter     a forward post fell (sv_expand.lua): spare squads go back for it, COUNTER_FOR s
--   offensive   the side holds PUSH_SHARE of the map, PUSH_LEAD of what it and its strongest enemy hold together, and
--               is still gaining: spare squads march on the enemy's nearest post, else its HQ, until the lead drops
--               below PUSH_END or PUSH_FOR s pass (then PUSH_REST s of rest)
--   last_stand  the enemy holds LAST_ENEMY of the map, the side only LAST_LEAD of the two's ground, and enemies are at its
--               HQ: every spare squad falls back there until its lead is LAST_END again, or no enemy has been near for
--               LAST_QUIET s. (With every squad at home a side wins no ground back, so waiting for the lead alone never ends.)
-- Leads, not raw shares: at the start of a war every side holds a sliver of the map, and that is not a last stand.
-- Each side's doctrine (sh_doctrine.lua) moves the offensive's thresholds, the counter-attack's length and whether it ever
-- makes a last stand. A last stand overrides everything, a counter-attack overrides an offensive. Squads read the event through
-- TW.Events.Directive (sv_infantry.lua Inf.AssignSpare); garrisons and salvage come first.
TW = TW or {}
local Ev = TW.Events or {}
TW.Events = Ev
Ev.EVERY = 15
Ev.COUNTER_FOR = 90
Ev.PUSH_SHARE, Ev.PUSH_LEAD, Ev.PUSH_END, Ev.PUSH_FOR, Ev.PUSH_REST = 0.25, 0.65, 0.55, 180, 120
Ev.LAST_ENEMY, Ev.LAST_LEAD, Ev.LAST_END, Ev.LAST_QUIET = 0.25, 0.2, 0.3, 60
Ev.TREND = 0.3 -- weight of the newest share in the side's running share (gaining: share above it)
Ev.Live = Ev.Live or setmetatable({}, { __mode = "k" })  -- side -> { Kind, Pos, Until }
Ev.Memo = Ev.Memo or setmetatable({}, { __mode = "k" })  -- side -> { Running, RestUntil, Pressed }

--- The event a side should have now. Current: its event or nil; Share and Enemy: its and its strongest enemy's share
--- of the map's worth; Running: its running share before this one; RestUntil: no offensive before it; Profile: its
--- doctrine (sh_doctrine.lua; nil: these defaults); Quiet: no enemy at its HQ. A kind or nil.
function Ev.Decide(current, share, enemy, running, now, restUntil, profile, quiet)
	local kind = current and current.Kind
	local lead = share + enemy > 0 and share / (share + enemy) or 0.5
	local pushShare, pushLead = profile and profile.PushShare or Ev.PUSH_SHARE, profile and profile.PushLead or Ev.PUSH_LEAD
	local pushEnd = pushLead - (Ev.PUSH_LEAD - Ev.PUSH_END)
	local stands = not (quiet or profile and profile.LastStand == false)
	if stands and enemy >= Ev.LAST_ENEMY and (lead <= Ev.LAST_LEAD or (kind == "last_stand" and lead < Ev.LAST_END)) then return "last_stand" end
	if kind == "counter" and now < current.Until then return "counter" end
	if kind == "offensive" and lead >= pushEnd and now < current.Until then return "offensive" end
	if kind ~= "offensive" and share >= pushShare and lead >= pushLead and share > running and now >= (restUntil or 0) then return "offensive" end
	return nil
end

-- Every start and end is told through the one voice (sv_voice.lua: the words live there as kind and kind_end).
local function Tell(kind, side, pos) if TW.Tell then TW.Tell(kind, { Side = side, Pos = pos }) end end

-- The enemy post nearest the side's HQ, else the nearest hostile HQ.
local function OffensiveTarget(side)
	local home, best, bestDist = side:GetPos(), nil, math.huge
	for _, post in ipairs(TW.Expand and TW.Expand.Posts or {}) do
		if IsValid(post.Owner) and TW.BasesHostile(side, post.Owner) then
			local dist = post.Pos:DistToSqr(home)
			if dist < bestDist then best, bestDist = post.Pos, dist end
		end
	end
	if best then return best end
	for _, other in ipairs(TW.ActiveBases()) do
		if TW.BasesHostile(side, other) then
			local dist = other:GetPos():DistToSqr(home)
			if dist < bestDist then best, bestDist = other:GetPos(), dist end
		end
	end
	return best
end

local function Set(side, kind, pos, untilTime)
	local current = Ev.Live[side]
	if current and current.Kind == kind then return end
	if current then Tell(current.Kind .. "_end", side, current.Pos) end
	Ev.Live[side] = kind and { Kind = kind, Pos = pos, Until = untilTime } or nil
	if kind then Tell(kind, side, pos) end
end
Ev.Set = Set

--- Whether no enemy of Side has been in the cells at its HQ for LAST_QUIET s.
function Ev.QuietHome(side, memo, now)
	local sectors, pos = TW.Sectors, side:GetPos()
	local cell = sectors.At(pos.x, pos.y)
	if cell and sectors.EnemyAround(cell, side) > 0 then memo.Pressed = now end
	return now - (memo.Pressed or -math.huge) >= Ev.LAST_QUIET
end

function Ev.Think(now)
	local sectors = TW.Sectors
	if not (sectors and sectors.Total and sectors.Total > 0) then return end
	local sides = TW.ActiveBases()
	if #sides < 2 then return end
	for _, side in ipairs(sides) do
		local share, current, enemy = sectors.Share(side), Ev.Live[side], 0
		for _, other in ipairs(sides) do
			if TW.BasesHostile(side, other) then enemy = math.max(enemy, sectors.Share(other)) end
		end
		local memo = Ev.Memo[side] or { Running = share }
		Ev.Memo[side] = memo
		local kind = Ev.Decide(current, share, enemy, memo.Running, now, memo.RestUntil, TW.Doctrine and TW.Doctrine.Of(side),
			Ev.QuietHome(side, memo, now))
		memo.Running = memo.Running + (share - memo.Running) * Ev.TREND
		if kind == "last_stand" then
			Set(side, kind, side:GetPos(), math.huge)
		elseif kind == "offensive" and not (current and current.Kind == "offensive") then
			local target = OffensiveTarget(side)
			if target then Set(side, kind, target, now + Ev.PUSH_FOR) end
		elseif kind == nil and current then
			if current.Kind == "offensive" then memo.RestUntil = now + Ev.PUSH_REST end
			Set(side, nil)
		end
	end
end

--- Where the side's spare squads go now and the order type, or nil.
function Ev.Directive(side, squad)
	local event = side and Ev.Live[side]
	-- Holding on or taking a post back comes first; otherwise the pact's attack (sv_warplan.lua) is the squad's job.
	if not (event and event.Kind ~= "offensive") and TW.Warplan and squad then
		local pos, kind = TW.Warplan.Directive(side, squad, CurTime())
		if pos then return pos, kind end
	end
	if not event then return nil end
	return event.Pos, event.Kind
end

if hook and hook.Add then
	hook.Add("TW_PostFell", "TW_Events", function(post, taker)
		local side = post.Owner
		if not (IsValid(side) and taker) then return end
		local current = Ev.Live[side]
		if current and current.Kind == "last_stand" then return end
		local profile = TW.Doctrine and TW.Doctrine.Of(side)
		Set(side, "counter", post.Pos, CurTime() + (profile and profile.CounterFor or Ev.COUNTER_FOR))
	end)
	hook.Add("TW_BaseRemoved", "TW_Events", function(side) Ev.Live[side], Ev.Memo[side] = nil, nil end)
end
if timer and timer.Create then
	timer.Create("TW_Events", Ev.EVERY, 0, function() if TW.CV.Enabled:GetBool() then Ev.Think(CurTime()) end end)
end
