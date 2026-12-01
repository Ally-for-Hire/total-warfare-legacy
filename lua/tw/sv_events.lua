-- War events (the living war, TOTAL_WARFARE.md section 0 stroke A): the moments a watcher remembers, decided from what
-- the war already measures and carried out by the side's own squads. Each side has at most one event at a time; it
-- starts when its condition turns true, is announced, holds until the condition changes, and its end is announced too.
--   counter     a forward post fell (sv_expand.lua): spare squads go back for it, COUNTER_FOR s
--   offensive   the side holds PUSH_SHARE of the map, PUSH_LEAD of what it and its strongest enemy hold together, and
--               is still gaining: spare squads march on the enemy's nearest post, else its HQ, until the lead drops
--               below PUSH_END or PUSH_FOR s pass (then PUSH_REST s of rest)
--   last_stand  the enemy holds LAST_ENEMY of the map and the side only LAST_LEAD of the two's ground: every spare squad
--               falls back to the HQ until its lead is LAST_END again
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
Ev.LAST_ENEMY, Ev.LAST_LEAD, Ev.LAST_END = 0.25, 0.2, 0.3
Ev.TREND = 0.3 -- weight of the newest share in the side's running share (gaining: share above it)
Ev.Live = Ev.Live or setmetatable({}, { __mode = "k" })  -- side -> { Kind, Pos, Until }
Ev.Memo = Ev.Memo or setmetatable({}, { __mode = "k" })  -- side -> { Running, RestUntil }

--- The event a side should have now. Current: its event or nil; Share and Enemy: its and its strongest enemy's share
--- of the map's worth; Running: its running share before this one; RestUntil: no offensive before it; Profile: its
--- doctrine (sh_doctrine.lua; nil: these defaults). A kind or nil.
function Ev.Decide(current, share, enemy, running, now, restUntil, profile)
	local kind = current and current.Kind
	local lead = share + enemy > 0 and share / (share + enemy) or 0.5
	local pushShare, pushLead = profile and profile.PushShare or Ev.PUSH_SHARE, profile and profile.PushLead or Ev.PUSH_LEAD
	local pushEnd = pushLead - (Ev.PUSH_LEAD - Ev.PUSH_END)
	local stands = not (profile and profile.LastStand == false)
	if stands and enemy >= Ev.LAST_ENEMY and (lead <= Ev.LAST_LEAD or (kind == "last_stand" and lead < Ev.LAST_END)) then return "last_stand" end
	if kind == "counter" and now < current.Until then return "counter" end
	if kind == "offensive" and lead >= pushEnd and now < current.Until then return "offensive" end
	if kind ~= "offensive" and share >= pushShare and lead >= pushLead and share > running and now >= (restUntil or 0) then return "offensive" end
	return nil
end

local function Say(side, text)
	if TW.Notify then TW.Notify(text, side.GetColorObj and side:GetColorObj() or nil) end
end
local function Name(side) return side:GetFactionName() end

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

local ENDS = { counter = "%s calls off the counter-attack.", offensive = "%s ends its offensive.", last_stand = "%s holds: the last stand is over." }
local function Set(side, kind, pos, untilTime, text)
	local current = Ev.Live[side]
	if current and current.Kind == kind then return end
	if current and ENDS[current.Kind] then Say(side, ENDS[current.Kind]:format(Name(side))) end
	Ev.Live[side] = kind and { Kind = kind, Pos = pos, Until = untilTime } or nil
	if text then Say(side, text) end
end
Ev.Set = Set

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
		local kind = Ev.Decide(current, share, enemy, memo.Running, now, memo.RestUntil, TW.Doctrine and TW.Doctrine.Of(side))
		memo.Running = memo.Running + (share - memo.Running) * Ev.TREND
		if kind == "last_stand" then
			Set(side, kind, side:GetPos(), math.huge, string.format("%s falls back to its HQ for a last stand.", Name(side)))
		elseif kind == "offensive" and not (current and current.Kind == "offensive") then
			local target = OffensiveTarget(side)
			if target then Set(side, kind, target, now + Ev.PUSH_FOR, string.format("%s launches a general offensive.", Name(side))) end
		elseif kind == nil and current then
			if current.Kind == "offensive" then memo.RestUntil = now + Ev.PUSH_REST end
			Set(side, nil)
		end
	end
end

--- Where the side's spare squads go now and the order type, or nil.
function Ev.Directive(side)
	local event = side and Ev.Live[side]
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
		Set(side, "counter", post.Pos, CurTime() + (profile and profile.CounterFor or Ev.COUNTER_FOR), string.format("%s counter-attacks to retake its post.", Name(side)))
	end)
	hook.Add("TW_BaseRemoved", "TW_Events", function(side) Ev.Live[side], Ev.Memo[side] = nil, nil end)
end
if timer and timer.Create then
	timer.Create("TW_Events", Ev.EVERY, 0, function() if TW.CV.Enabled:GetBool() then Ev.Think(CurTime()) end end)
end
