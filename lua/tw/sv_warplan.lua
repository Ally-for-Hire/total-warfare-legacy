-- War plans: when and where a side attacks. Allied bases (TW.SideKey) share one plan: one target, a way of going at it,
-- and departures timed so squads from far and near arrive together; then a short rest and the next one. The way is
-- learned (TW.Adapt) against what the enemy fields, so a way that keeps failing is dropped. Only squads with nothing
-- more pressing follow it (sv_events.lua Ev.Directive); how they fight on arrival is theirs (sv_infantry_horde*.lua).
TW = TW or {}
local W = TW.Warplan or {}
TW.Warplan = W

W.EVERY, W.SPEED, W.MAX_LAG = 4, 200, 40 -- s between looks; u/s used to time departures; s a near squad waits at most
W.REST, W.REST_MELEE, W.BROKEN = 30, 10, 0.4 -- s between attacks; a plan ends once its force is down to this share
W.JUMP = 1400 -- u from the target a flanking squad turns in
W.SOLDIER = 8 -- a soldier's supply worth: threat cost in men (W.GuardAt)
W.Plans, W.Memo = W.Plans or {}, W.Memo or {} -- by pact key: the live plan; { RestUntil, Failed, Said }

-- Commit: share of its free squads; Wings: bearings (degrees off the straight way in); Time: s before it is given up;
-- Past: goes by free ground (the others take what lies nearer than the target first: ground is what wins).
W.STYLES = {
	rush = { Commit = 0.8, Wings = { 0 }, Time = 100, Past = true },
	pincer = { Commit = 0.8, Wings = { -65, 65 }, Time = 150 },
	split = { Commit = 0.7, Wings = { 0 }, Time = 130, Targets = 2 },
	mass = { Commit = 0.95, Wings = { -30, 30 }, Time = 170 },
}
local ORDER = { "rush", "pincer", "split", "mass" }

if TW.Adapt then
	W.Pick = W.Pick or TW.Adapt.New({ Name = "war plan", Decay = 0.9 })
	TW.Adapt.PersistSelector("WarPlan", function() return W.Pick end)
end

--- Share of its free squads a side sends: creatures hold almost nothing back.
function W.Commit(style, melee) return melee and 1 or W.STYLES[style].Commit end

--- The best of Cands ({ Key, X, Y, Value, Guard }) for a force of Own men at X, Y: near and weakly held first, the
--- one that just beat us last, a warlord's chosen enemy (Wanted) first. Returns it and the runner-up.
function W.Targets(cands, x, y, own, failed)
	local best, bestS, second, secondS
	for _, c in ipairs(cands) do
		local dist = math.sqrt((c.X - x) ^ 2 + (c.Y - y) ^ 2)
		local score = c.Value / (1 + dist / 6000) / (1 + 2 * c.Guard / math.max(own, 1))
		local reach = c.Reach or 1 -- the share of the alliance that can walk there
		score = score * reach * reach
		if c.Wanted then score = score * 2 end
		if c.Key == failed then score = score * 0.25 end
		if not bestS or score > bestS then best, bestS, second, secondS = c, score, best, bestS
		elseif not secondS or score > secondS then second, secondS = c, score end
	end
	return best, second
end

--- Where a squad coming from FX, FY on a Wing (degrees) turns in toward TX, TY.
function W.Jump(tx, ty, fx, fy, wing)
	local dx, dy = fx - tx, fy - ty
	local len = math.max(math.sqrt(dx * dx + dy * dy), 1)
	local a = math.rad(wing)
	local ux, uy = dx / len, dy / len
	local reach = math.min(W.JUMP, len)
	return tx + (ux * math.cos(a) - uy * math.sin(a)) * reach, ty + (ux * math.sin(a) + uy * math.cos(a)) * reach
end

--- Seconds a squad Dist from the target waits so that it arrives with one Far from it.
function W.Lag(dist, far) return math.min(W.MAX_LAG, math.max(0, far - dist) / W.SPEED) end

--- When the plan's squads arrive together: the farthest one leaves at once (W.Lag is 0 for it) and the nearer ones wait
--- so that they land with it. A squad whose wait is capped by MAX_LAG lands earlier; this is the common time.
function W.Arrival(plan) return plan.Start + plan.Far / W.SPEED end

--- Seconds a plan lasts: the farthest squad's walk to the target, then the style's own time to do its work there.
function W.Duration(style, far) return far / W.SPEED + W.STYLES[style].Time end

--- Why a plan is over now ("won", "broke", "late"), or nil.
function W.Over(plan, held, men, now)
	if not held then return "won" end
	if men < plan.Men * W.BROKEN then return "broke" end
	if now >= plan.Until then return "late" end
end

--- What a finished plan teaches (0..1): the attack (taking the target is everything; otherwise getting there with men
--- left) and, when Swing is given, as much again the ground won or lost on the enemy meanwhile (a tenth of the map decides).
function W.Outcome(why, reached, share, swing)
	local attack = why == "won" and 1 or (reached and 0.25 or 0) + 0.25 * math.max(0, math.min(1, share))
	if not swing then return attack end
	return (attack + math.max(0, math.min(1, 0.5 + swing * 5))) / 2
end

--- What the sides of an alliance have seen between them (their own intel memory, sv_intel.lua), each enemy once.
function W.Known(sides, now)
	local out, had = {}, {}
	for _, base in ipairs(sides) do
		for _, threat in ipairs(TW.Intel and TW.Intel.For(base):Threats(now) or {}) do
			if not had[threat.Key] then had[threat.Key], out[#out + 1] = true, threat end
		end
	end
	return out
end

--- Men's worth of known enemies within 1500 u of X, Y.
function W.GuardAt(known, x, y)
	local cost = 0
	for _, threat in ipairs(known) do
		if (threat.Pos.x - x) ^ 2 + (threat.Pos.y - y) ^ 2 < 1500 * 1500 then cost = cost + threat.Cost end
	end
	return cost / W.SOLDIER
end

function W.Armoured(known)
	for _, threat in ipairs(known) do if threat.Cls ~= "inf" then return true end end
	return false
end

-- The game -------------------------------------------------------------------------------------------------------

local function Melee(base)
	local faction = TW.FactionData and TW.FactionData.OfBase(base)
	return faction ~= nil and (faction.Look == "zombies" or faction.Look == "antlions")
end

local function Squads(base) return TW.Infantry and TW.Infantry.ForBase(base) or {} end

local function Men(squads)
	local n = 0
	for _, squad in ipairs(squads) do n = n + #squad.Members end
	return n
end

--- The squads of a plan's sides that are in it.
local function Force(plan)
	local out = {}
	for _, base in ipairs(plan.Sides) do
		if IsValid(base) then
			local commit = W.Commit(plan.Style, Melee(base))
			for _, squad in ipairs(Squads(base)) do
				squad.PactRoll = squad.PactRoll or math.random()
				if squad.PactRoll < commit and squad.Pos then out[#out + 1] = squad end
			end
		end
	end
	return out
end

--- The alliance's share of the map less its enemies'.
local function Lead(sides)
	local share = TW.Sectors and TW.Sectors.Share
	if not share then return 0 end
	local lead = 0
	for _, base in ipairs(TW.ActiveBases()) do
		lead = lead + (TW.BasesHostile(sides[1], base) and -share(base) or share(base))
	end
	return lead
end

--- True when ground nobody holds lies nearer Squad than Dist and it can walk there.
local function FreeNearer(squad, dist)
	for _, region in ipairs(TW.Regions and TW.Regions.All() or {}) do
		if not IsValid(region:GetOwnerBase()) then
			local at = region:GetPos()
			if squad.Pos:DistToSqr(at) < dist * dist and (not TW.Infantry.Walkable or TW.Infantry.Walkable(squad.Pos, at)) then return true end
		end
	end
	return false
end

local function Held(target)
	if target.Post then
		local owner = target.Post.Owner
		for _, post in ipairs(TW.Expand and TW.Expand.Posts or {}) do
			if post == target.Post then return IsValid(owner) and TW.BasesHostile(target.By, owner) end
		end
		return false
	end
	return IsValid(target.Base) and target.Base:GetBaseActive()
end

local function Candidates(sides, known)
	local side, out = sides[1], {}
	local wanted = {}
	for _, base in ipairs(sides) do
		local aim = TW.Nemesis and TW.Nemesis.Objective and TW.Nemesis.Objective(base)
		if aim then wanted[aim] = true end
	end
	-- The share of the allied bases that can walk to Pos, each from its base or from any of its first few squads (a base
	-- may stand on ground the path map joins to nothing).
	local function Reach(pos)
		local walkable = TW.Infantry and TW.Infantry.Walkable
		if not walkable then return 1 end
		local n = 0
		for _, base in ipairs(sides) do
			local can = walkable(base:GetPos(), pos)
			for i, squad in ipairs(Squads(base)) do
				if can or i > 3 then break end
				can = squad.Pos ~= nil and walkable(squad.Pos, pos)
			end
			if can then n = n + 1 end
		end
		return n / #sides
	end
	local function Add(key, pos, value, owner, extra)
		extra.Reach = Reach(pos)
		if extra.Reach == 0 then return end
		extra.Key, extra.Pos, extra.X, extra.Y, extra.Value, extra.By = key, pos, pos.x, pos.y, value * (TW.Attention and TW.Attention.Weight and TW.Attention.Weight(pos) or 1), side
		extra.Guard, extra.Wanted, extra.Owner = W.GuardAt(known, pos.x, pos.y), wanted[owner], owner
		out[#out + 1] = extra
	end
	for _, post in ipairs(TW.Expand and TW.Expand.Posts or {}) do
		if IsValid(post.Owner) and TW.BasesHostile(side, post.Owner) then Add(post, post.Pos, 1, post.Owner, { Post = post }) end
	end
	for _, base in ipairs(TW.ActiveBases()) do
		if TW.BasesHostile(side, base) and base:GetBaseActive() then Add(base, base:GetPos(), 0.8, base, { Base = base }) end
	end
	return out
end

local function Context(sides, target, known)
	local foe = target.Owner
	local kind = W.Armoured(known) and "armour" or IsValid(foe) and Melee(foe) and "melee" or "foot"
	return (Melee(sides[1]) and "melee" or "gun") .. "|vs " .. kind
end

local function Aim(base, pos)
	local general = base.TWState and base.TWState.General
	if general then general.PactAim = pos and { x = pos.x, y = pos.y, z = pos.z } or nil end
end

local function Launch(key, sides, now)
	local memo = W.Memo[key]
	local x, y, own = 0, 0, 0
	for _, base in ipairs(sides) do
		local at = base:GetPos()
		x, y, own = x + at.x / #sides, y + at.y / #sides, own + Men(Squads(base))
	end
	if own == 0 then return end
	local known = W.Known(sides, now)
	local first, second = W.Targets(Candidates(sides, known), x, y, own, memo.Failed)
	if not first then return end
	local ctx = Context(sides, first, known)
	local options = {}
	for _, name in ipairs(ORDER) do
		if name ~= "split" or second then options[#options + 1] = { Key = name, Prior = 0.5 } end
	end
	local style = W.Pick and W.Pick:Choose(ctx, options) or "rush"
	local plan = { Style = style, Ctx = ctx, Sides = sides, Target = first, Second = style == "split" and second or nil, Other = second,
		Start = now, Until = now, Far = 0, Lead = Lead(sides) }
	local force = Force(plan)
	plan.Men = Men(force)
	for _, squad in ipairs(force) do plan.Far = math.max(plan.Far, math.sqrt(squad.Pos:DistToSqr(first.Pos))) end
	if plan.Men == 0 then return end
	plan.Until = now + W.Duration(style, plan.Far)
	W.Plans[key] = plan
	for _, base in ipairs(sides) do Aim(base, first.Pos) end
	if #sides > 1 and TW.Notify and now >= (memo.Said or 0) then
		memo.Said = now + 180
		local names = {}
		for i, base in ipairs(sides) do names[i] = base:GetFactionName() end
		TW.Notify(table.concat(names, " and ") .. " are attacking together.", sides[1]:GetFactionColor():ToColor())
	end
end

-- Heaven's wish for a plan, as place value by time (TW.General.Wish, sv_place.lua): the target, and the second target of
-- a split, are wanted by every allied side from the common arrival time until the plan ends, each worth its stake in
-- cost units (TW.General.Stake: the target's weight). The old orders (W.Directive) are unchanged.
local function WriterOf(key) return "warplan:" .. tostring(key) end

--- The faction names of the plan's valid bases, each once (the side name place value is written under).
local function SideNames(plan)
	local names, seen = {}, {}
	for _, base in ipairs(plan.Sides) do
		local name = IsValid(base) and base:GetFactionName()
		if type(name) == "string" and name ~= "" and not seen[name] then seen[name], names[#names + 1] = true, name end
	end
	return names
end

local function Wish(key, plan, now)
	local general = TW.General
	local wish = general and general.Wish
	if not wish then return end
	local rows, from = {}, W.Arrival(plan)
	for _, place in ipairs({ plan.Target, plan.Second }) do
		local stake = general.Stake(general.Cfg, { Value = place.Value, Owner = -1 })
		wish.Row(rows, place.Pos, stake, from, plan.Until)
	end
	local names = SideNames(plan)
	for _, name in ipairs(plan.Wrote or {}) do wish.Set(name, WriterOf(key), nil, now) end -- a side that left the alliance
	for _, name in ipairs(names) do wish.Set(name, WriterOf(key), rows, now) end
	plan.Wrote = names
end

--- The plan ended: its place value goes with it.
local function Unwish(key, plan, now)
	local wish = TW.General and TW.General.Wish
	if not wish then return end
	for _, name in ipairs(plan.Wrote or {}) do wish.Set(name, WriterOf(key), nil, now) end
	plan.Wrote = nil
end

local function Finish(key, plan, why, men, now)
	local memo = W.Memo[key]
	if W.Pick then W.Pick:Report(plan.Ctx, plan.Style, W.Outcome(why, plan.Reached, men / plan.Men, Lead(plan.Sides) - plan.Lead), "plan:" .. key .. ":" .. math.floor(plan.Start)) end
	memo.Failed = why ~= "won" and plan.Target.Key or nil
	memo.RestUntil = now + (Melee(plan.Sides[1]) and W.REST_MELEE or W.REST)
	W.Plans[key] = nil
	Unwish(key, plan, now)
	for _, base in ipairs(plan.Sides) do if IsValid(base) then Aim(base, nil) end end
end

function W.Think(now)
	local pacts = {}
	for _, base in ipairs(TW.ActiveBases()) do
		if base:GetBaseActive() and not base.TW_Previous then -- TW_Previous: the ladder's yardstick side (dev/tools/ladder.py)
			local key = TW.SideKey(base)
			pacts[key] = pacts[key] or {}
			pacts[key][#pacts[key] + 1] = base
		end
	end
	for key, plan in pairs(W.Plans) do
		if not pacts[key] then Unwish(key, plan, now) W.Plans[key] = nil end
	end
	for key, sides in pairs(pacts) do
		table.sort(sides, function(a, b) return a:GetPersistID() < b:GetPersistID() end)
		W.Memo[key] = W.Memo[key] or {}
		local plan = W.Plans[key]
		if plan then
			plan.Sides = sides
			local force = Force(plan)
			local men = Men(force)
			for _, squad in ipairs(force) do
				if squad.Pos:DistToSqr(plan.Target.Pos) < 600 * 600 then plan.Reached = true break end
			end
			local why = W.Over(plan, Held(plan.Target), men, now)
			if why then Finish(key, plan, why, men, now) end
		elseif now >= (W.Memo[key].RestUntil or 0) then
			Launch(key, sides, now)
		end
		if W.Plans[key] then Wish(key, W.Plans[key], now) end
	end
	if TW.Place then TW.Place.Prune(now) end -- rows that ended are of no use to anyone
end

--- Where Squad of Base goes under its pact's plan now, or nil (not in it, not its time to leave yet, or no plan).
function W.Directive(base, squad, now)
	local plan = squad and squad.Pos and IsValid(base) and W.Plans[TW.SideKey(base)]
	if not plan then return end
	squad.PactRoll = squad.PactRoll or math.random()
	if squad.PactRoll >= W.Commit(plan.Style, Melee(base)) then return end
	local roll = math.floor(squad.PactRoll * 9973)
	local target = plan.Second and roll % 2 == 1 and plan.Second or plan.Target
	local dist = math.sqrt(squad.Pos:DistToSqr(target.Pos))
	if now < plan.Start + W.Lag(dist, plan.Far) then return end
	if not W.STYLES[plan.Style].Past and FreeNearer(squad, dist) then return end -- its general sends it for that
	if TW.Infantry.Walkable and not TW.Infantry.Walkable(squad.Pos, target.Pos) then
		target = plan.Other -- cut off from that one: the plan's other place, if it can walk there
		if not (target and TW.Infantry.Walkable(squad.Pos, target.Pos)) then return end
	end
	-- Allies come in on different bearings; a lone side splits its own squads across them.
	local wings = W.STYLES[plan.Style].Wings
	local index = roll
	if #plan.Sides > 1 then
		for i, side in ipairs(plan.Sides) do if side == base then index = i - 1 end end
	end
	local wing = wings[index % #wings + 1]
	if wing ~= 0 and squad.PactIn ~= plan then
		local home = base:GetPos()
		local jx, jy = W.Jump(target.X, target.Y, home.x, home.y, wing)
		local z = TW.Units and TW.Units.GroundAt and TW.Units.GroundAt(jx, jy, target.Pos.z) or target.Pos.z
		local jump = Vector(jx, jy, z)
		local there = squad.Pos:DistToSqr(jump) < 500 * 500 or squad.Pos:DistToSqr(target.Pos) < W.JUMP * W.JUMP * 0.5
		if not there and (not TW.Infantry.Walkable or TW.Infantry.Walkable(squad.Pos, jump)) then return jump, "offensive" end
		squad.PactIn = plan
	end
	return target.Pos, "offensive"
end

if timer and timer.Create then
	timer.Create("TW_Warplan", W.EVERY, 0, function() if TW.CV.Enabled:GetBool() then W.Think(CurTime()) end end)
end
