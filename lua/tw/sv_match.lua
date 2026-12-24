-- The match: keeps a war short and even. Two things, both read by others and drawn by none.
--   the clock  tw_war_minutes for every base in the war (two bases 10 minutes, three 15). The time left is shared out
--              between the bases that must still fall before the rest are at peace. From PRESS_FROM of a share on, the base
--              standing worst wears down by itself, just fast enough to fall when the share is up (M.Wear, asked by
--              sv_siege.lua). Which base that is can change until the last second.
--   the edge   one number a side, 1 when it needs no help. Every AI hit on a soldier or a base is scaled by the edges of
--              the two sides (M.Scale), and a side's income by its own. It moves until the sides stand level, so any two
--              armies are an even match. It judges the war as if no player had taken part (M.Credit): what players do is
--              never evened out, and so decides it. A faction starts from the lean its last war ended on (M.Known).
-- How a base stands (M.Stand): its hold, and its army's worth against the average army's.

TW = TW or {}
TW.Match = TW.Match or {}
local M = TW.Match
local min, max, exp = math.min, math.max, math.exp

M.EVERY = 2
M.PRESS_FROM = 0.5
M.ARMY = 0.5 -- what an average army is worth next to a whole base (a guess)
M.QUICK, M.SLOW, M.MOST = 3, 0.03, 0.7 -- the edge's answer to a gap now, to a gap lasting a second, and its limit (log); tuned in match_test.lua
M.FELT = 0.05 -- players' kills on the war, against an average army, from which nothing is learnt: what follows from them is theirs too
M.FORGET = 60 -- s until half of what players killed is forgotten: by then a side has bought it again
M.Known = M.Known or {} -- [faction name] = lean
M.Sides = M.Sides or setmetatable({}, { __mode = "k" }) -- [base] = { Lean, Edge, Hold, Army } (the last two: what players did)

--- Seconds the clock gives each base; 0: no clock.
function M.PerBase() return TW.CV.WarMinutes:GetFloat() * 60 end

local function Side(base, name)
	local side = M.Sides[base]
	if not side then side = { Lean = M.Known[name] or 0, Edge = 1, Hold = 0, Army = 0 } M.Sides[base] = side end
	return side
end

--- How many of Bases must fall before the rest are at peace: all but the largest group of friends.
function M.Falls(bases, hostile)
	local most = 0
	for _, base in ipairs(bases) do
		local friends = 0
		for _, other in ipairs(bases) do if other == base or not hostile(base, other) then friends = friends + 1 end end
		most = max(most, friends)
	end
	return #bases - most
end

--- The clock after a pass that found N standing bases of which Falls must fall: { N, End, From, Due }, or nil at peace.
--- A base that joins brings its time along; one that falls or leaves hands what is left to the others.
function M.Clock(clock, n, falls, now, perBase)
	if falls <= 0 or perBase <= 0 then return nil end
	if clock and clock.N == n and clock.Falls == falls then return clock end
	local last = clock and clock.End or now
	last = last + max(0, n - (clock and clock.N or 0)) * perBase
	last = max(last, now + 60)
	return { N = n, Falls = falls, End = last, From = now, Due = now + (last - now) / falls }
end

--- How a base stands: Hold 0..100, its Army's worth and the Mean of all armies.
function M.Stand(hold, army, mean)
	return hold / 100 + M.ARMY * (mean > 0 and min(army / mean, 2) or 1)
end

--- A side's lean after Dt s, and its edge. Gap: how far it stands below the average (negative: above); Hurt: the same of
--- its hold alone. Only the hold lasts: an army is bought again, so a side ahead in one and behind in the other is ahead.
function M.Lean(lean, gap, hurt, dt)
	lean = max(-M.MOST, min(M.MOST, lean + hurt * M.SLOW * dt))
	return lean, exp(max(-M.MOST, min(M.MOST, lean + gap * M.QUICK)))
end

--- One pass over Rows ({ Base, Name, Hold, Army }) at Now: the clock, each side's edge, and who wears down.
function M.Step(rows, hostile, now, dt)
	local bases, mean, bare = {}, 0, 0
	for i, row in ipairs(rows) do
		row.Side, bases[i] = Side(row.Base, row.Name), row.Base
		row.Side.Army = row.Side.Army * 0.5 ^ (dt / M.FORGET)
		row.Side.Hold = min(row.Side.Hold, 100 - row.Hold)
		mean, bare = mean + row.Army / #rows, bare + (row.Army + row.Side.Army) / #rows
	end
	M.Now = M.Clock(M.Now, #rows, M.Falls(bases, hostile), now, M.PerBase())
	M.Worst = nil
	if not M.Now then
		for _, row in ipairs(rows) do row.Side.Edge = 1 end
		return
	end
	local level, whole, worst, felt = 0, 0, nil, 0
	for _, row in ipairs(rows) do
		row.Even = M.Stand(row.Hold + row.Side.Hold, row.Army + row.Side.Army, bare)
		level, whole = level + row.Even / #rows, whole + (row.Hold + row.Side.Hold) / 100 / #rows
		felt = felt + row.Side.Army
		local stand = M.Stand(row.Hold, row.Army, mean)
		if not worst or stand < worst then worst, M.Worst = stand, row.Base end
	end
	local learn = felt < bare * M.FELT and dt or 0
	for _, row in ipairs(rows) do
		row.Side.Lean, row.Side.Edge = M.Lean(row.Side.Lean, level - row.Even, whole - (row.Hold + row.Side.Hold) / 100, learn)
		if row.Name then M.Known[row.Name] = row.Side.Lean end
	end
end

--- Whether the war is in the part of its clock where a base must fall.
function M.Pressing(now)
	local clock = M.Now
	return clock ~= nil and now >= clock.From + (clock.Due - clock.From) * M.PRESS_FROM
end

--- What Base, holding Hold, loses by itself over Dt s at Now.
function M.Wear(base, hold, now, dt)
	if M.Worst ~= base or not M.Pressing(now) then return 0 end
	return hold * min(1, dt / max(M.Now.Due - now, dt))
end

--- How far the war is through the time its next fall has, 0..1: what makes an enemy base worth more (sv_warplan.lua, and
--- the signal below).
function M.Heat(now)
	local clock = M.Now
	return clock and max(0, min(1, (now - clock.From) / max(clock.Due - clock.From, 1))) or 0
end

function M.Edge(base) return M.Sides[base] and M.Sides[base].Edge or 1 end

--- What a hit of side By on side On counts for.
function M.Scale(by, on)
	if by == on then return 1 end
	return M.Edge(by) / M.Edge(on)
end

--- The same for a hit on side On that Info tells of; a player's counts for what it is.
function M.ScaleHit(on, info)
	local by = TW.TWOwner(info:GetAttacker()) or TW.TWOwner(info:GetInflictor())
	return by and M.Scale(by, on) or 1
end

--- A player cost side Base this much Hold or Army worth.
function M.Credit(base, hold, army)
	local side = Side(base, base.GetFactionName and base:GetFactionName())
	side.Hold, side.Army = side.Hold + (hold or 0), side.Army + (army or 0)
end

if not (hook and TW.Every) then return end

-- What the sides are worth against each other outlives the map (data/tw_bases/match.json: { faction = lean }).
local FILE = "tw_bases/match.json"
if file and not M.Read then
	M.Read = true
	for name, lean in pairs(TW.LoadFile(FILE, 16384) or {}) do
		if type(name) == "string" and type(lean) == "number" and lean == lean then M.Known[name] = max(-M.MOST, min(M.MOST, lean)) end
	end
end
hook.Add("TW_WarWon", "TW_Match", function() TW.SaveFile(FILE, M.Known) end)

-- An enemy base calls squads with nothing to do, louder as the time runs out.
if TW.Signal then
	TW.Signal.Kind("siege", { Reach = 4000, Half = 10, Slope = true, Call = 2, Every = 5, Find = function(emit)
		if not M.Now then return end
		for _, base in ipairs(TW.ActiveBases()) do if TW.Siege.Standing(base) then emit(base:GetPos(), 0.5 + M.Heat(CurTime()), base) end end
	end })
end

--- What Base's living army is worth in supply.
function M.Army(base)
	local sum = 0
	for _, squad in ipairs(TW.Infantry.Squads) do
		if squad.Base == base and not squad.Captive then sum = sum + #squad.Members * TW.Infantry.SoldierCost(squad) end
	end
	for _, unit in ipairs(TW.Units.ForBase(base)) do
		if unit.Alive then sum = sum + (unit.Price or 0) * math.Clamp(unit.Health or 1, 0, 1) end
	end
	return sum
end

TW.Every("TW_Match", M.EVERY, function(now)
	local rows = {}
	for _, base in ipairs(TW.ActiveBases()) do
		if TW.Siege.Standing(base) then rows[#rows + 1] = { Base = base, Name = base:GetFactionName(), Hold = TW.Siege.Hold(base), Army = M.Army(base) } end
	end
	if #TW.ActiveBases() == 0 then TW.Battle = nil end -- the last army is gone: the next war sets its own size
	M.Step(rows, TW.BasesHostile, now, M.EVERY)
end)

hook.Add("TW_NPCKilled", "TW_Match", function(npc, attacker, inflictor)
	local squad = npc.TW_Squad
	if squad and IsValid(squad.Base) and TW.DamageCredit(attacker, inflictor) then M.Credit(squad.Base, 0, TW.Infantry.SoldierCost(squad)) end
end)
hook.Add("TW_UnitDied", "TW_Match", function(unit)
	local ply = unit.LastPly
	if IsValid(ply) and unit.LastBy == "p" .. ply:UserID() and IsValid(unit.Base) then M.Credit(unit.Base, 0, unit.Price or 0) end
end)
