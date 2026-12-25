-- The draw: what a thrown-in side is made of (War.Bring, sv_war_place.lua). Three parts, each drawn or picked by itself:
--   Come    how its men get to the war: a row of A.Ways (sv_arrive.lua)
--   Men     where more of them come from (D.Parts.Men):
--             brought  nowhere: it brought more to begin with
--             dead     whoever falls near its living men, on any side
--             wide     the ground its men are spread over: many far corners bring many, one crowd brings none
--             ground   the sectors it holds (sv_sectors.lua)
--   Nature  what it is like (D.Parts.Nature):
--             thieves   steals vehicles left unguarded (sv_steal.lua)
--             splits    once half its men are gone, a third of the rest walk out and fight for themselves
--             stubborn  no man of it falls back or runs
--             hoards    keeps a single rifle squad out until HOARD_S is up or its base is hit, then sends everybody at once
-- A side has so many men (tw_side_men, times what its parts and its kind cost) and every man raised is one less; supply
-- buys it only vehicles and works. A weak part brings more men, and that is all that evens the sides: nothing is touched
-- once they fight. How long its men can last is its Length: quick, long (more men, a source that gives back
-- more of them, and a base dug in), endless (long, and when its base falls somebody else moves in). With
-- nobody left, a base stands for EMPTY_S and then goes up. Bases without a draw (presets, placed by hand) have no count.

TW = TW or {}
TW.Draw = TW.Draw or {}
local D = TW.Draw

-- All three tables were set together on some thousands of offline wars (dev/tools/evenwar.py: the real placing, squads, guns,
-- claws and rising dead on real maps' ground, with no vehicles and with a few that hit seldom), until every faction, part and
-- pairing won about half. How often a vehicle's guns really hit is not known; the more, the better for the armies.
D.Parts = { -- [part] = { [id] = men it leaves of a plain side's }
	Come = { march = 0.9, raid = 1.2, canister = 1.1, burrow = 1.1, woodwork = 1.45 },
	Men = { brought = 1.35, dead = 0.95, wide = 0.93, ground = 1.1 },
	Nature = { thieves = 1, splits = 1.22, stubborn = 1.05, hoards = 0.94 },
}
-- Men a kind (sv_infantry.lua Inf.Kinds) brings of a plain side's, few good ones or many poor ones: to a quick war,
-- and to a longer one, where good men outlast many. A kind not here: its SquadMult.
D.Kinds = { combine = { 0.58, 0.32 }, rebels = { 1.04, 0.77 }, police = { 1.75, 3.1 }, zombies = { 2.35, 2.5 }, antlions = { 1.64, 2.1 } }
-- [kind][foe]: how many times as many it brings when that foe is here already; the foe, coming second, that many times fewer.
D.Against = {
	zombies = { combine = 1.85, rebels = 1.75, police = 2.6 }, rebels = {},
	combine = { rebels = 1.15, antlions = 1.2 }, antlions = { zombies = 1.35, police = 1.4, rebels = 1.1 },
}
-- [kind that fields no vehicles]: how many times as many it brings to a foe that does, to a quick war and to a longer one,
-- which sees more of them. Nothing of its own hurts a hull. Set by offline wars where a vehicle's guns bear 2 % of the time.
D.Bare = { zombies = { 1.8, 2.6 }, antlions = { 1.6, 3.4 } }
D.Lengths = { quick = true, long = true, endless = true }
-- What a kind (sv_infantry.lua Inf.Kinds; its Arrive is its usual Come) usually is; LEAN of the draws take it.
D.Usual = {
	zombies = { Men = "dead", Nature = "stubborn" }, antlions = { Men = "ground", Nature = "stubborn" },
	rebels = { Men = "wide", Nature = "thieves" }, combine = { Men = "brought", Nature = "hoards" },
	police = { Men = "ground", Nature = "splits" },
}
D.LEAN = 0.5
D.POOL = { quick = 0.5, long = 1 } -- how much of what it brought a source gives back at most; endless: no end
D.LONG_MEN, D.LONG_BASE = 3, 4 -- a side meant to last brings this many times the men, and its base takes this many times the beating
D.EVERY, D.HOARD_S, D.EMPTY_S, D.NEXT_S = 2, 75, 60, 20
D.DEAD_R, D.WIDE_R, D.WIDE_S, D.GROUND_S = 700, 1500, 20, 6 -- u; u between two corners; s a plain man's worth for one more corner; the same for the whole map
D.SPLIT = 1 / 3

--- A draw: each part Want names (a real id), else the kind's usual or any.
function D.Pick(kind, usualCome, want)
	local usual, draw = D.Usual[kind] or {}, {}
	for part, ids in pairs(D.Parts) do
		local lean = part == "Come" and usualCome or usual[part]
		if want and ids[want[part]] then draw[part] = want[part]
		elseif ids[lean] and math.random() < D.LEAN then draw[part] = lean
		else
			local all = {}
			for id in pairs(ids) do all[#all + 1] = id end
			table.sort(all)
			draw[part] = all[math.random(#all)]
		end
	end
	draw.Length = want and D.Lengths[want.Length] and want.Length or "quick"
	return draw
end

--- How many men a side with Draw brings, of a kind whose squads are Mult times a squad.
function D.Size(draw, mult, plain)
	local men = plain * mult
	for part, ids in pairs(D.Parts) do men = men * ids[draw[part]] end
	if draw.Length ~= "quick" then men = men * D.LONG_MEN end
	return math.max(1, math.floor(men + 0.5))
end

-- Slot: 1 for a quick war, 2 for a longer one, nil where no vehicle will be fielded.
local function Against(kind, foe, slot)
	return (D.Against[kind] and D.Against[kind][foe] or 1) * (slot and D.Bare[kind] and not D.Bare[foe] and D.Bare[kind][slot] or 1)
end

--- Men a side of Kind (SquadMult: its own) brings of a plain side's, against Foes: the bases here already, evenly weighed.
function D.Force(kind, squadMult, foes, length)
	local own, more, slot = D.Kinds[kind], 0, length == "quick" and 1 or 2
	local armed = TW.Vehicles and next(TW.Vehicles.Library) and not TW.Quota.NoVehicles() and slot or nil
	for _, base in ipairs(foes) do
		local foe = TW.Infantry.KindFor(base)
		more = more + math.log(Against(kind, foe, armed) / Against(foe, kind, armed))
	end
	return (own and own[slot] or squadMult or 1) * math.exp(more / math.max(1, #foes))
end

--- Living soldiers of Base and the first man of each of its squads.
function D.Alive(base)
	local count, leads = 0, {}
	for _, squad in ipairs(TW.Infantry.Squads) do
		if squad.Base == base and not squad.Captive and IsValid(squad.Members[1]) then
			count, leads[#leads + 1] = count + #squad.Members, squad.Members[1]
		end
	end
	return count, leads
end

--- Gives Base its Draw and Men still to come. Rate: how many of its men are worth one plain man (D.Force; none: 1).
function D.Begin(base, draw, men, now, rate)
	draw.Rate = rate or 1
	draw.Left, draw.Full = men, men + D.Alive(base)
	draw.Pool = D.POOL[draw.Length] and math.floor(men * D.POOL[draw.Length]) or math.huge
	draw.Carry, draw.Strike, draw.Spent = 0, draw.Nature == "hoards" and now + D.HOARD_S or nil, 0
	base.TW_Draw = draw
	if base.TW_Preset then base.TW_Preset.Thieves = draw.Nature == "thieves" end
end

local function Rate(base) return base and base.TW_Draw and base.TW_Draw.Rate or 1 end
function D.Is(base, part, id) local draw = base and base.TW_Draw return draw ~= nil and draw[part] == id end
--- Men Base has still to come, or nil: it has no count.
function D.Left(base) return base.TW_Draw and base.TW_Draw.Left end
--- How many times an ordinary base's beating Base takes (sv_siege.lua).
function D.Tough(base) return base.TW_Draw and base.TW_Draw.Length ~= "quick" and D.LONG_BASE or 1 end
--- N men of Base were raised (negative: sent back unhurt).
function D.Take(base, n)
	local draw = base.TW_Draw
	if draw then draw.Left = math.max(0, draw.Left - n) end
end
--- Base's source gives N men (a fraction adds up), as far as its pool goes.
function D.Give(base, n)
	local draw = base.TW_Draw
	draw.Carry = draw.Carry + n
	local whole = math.min(math.floor(draw.Carry), draw.Pool)
	draw.Carry = draw.Carry % 1
	draw.Left, draw.Pool = draw.Left + whole, draw.Pool - whole
end

--- Rifle squads Base may have out, of the Cap it would have: one while it hoards and twice as many in its strike; of a
--- side that goes in pairs, as many more as pairs are smaller than squads of Size.
function D.Cap(base, cap, size)
	local draw = base.TW_Draw
	if not draw or cap <= 0 then return cap end
	if draw.Strike then return 1 end
	if draw.Nature == "hoards" then cap = cap * 2 end
	return draw.Men == "wide" and math.ceil(cap * size / 2) or cap
end

--- How much of Base's men are gone, 0..1 (0 without a count): its enemies want a spent base more (sv_warplan.lua).
function D.Spent(base) return base.TW_Draw and base.TW_Draw.Spent or 0 end

--- How many of Spots (positions) lie WIDE_R or more from every one counted before them.
function D.Corners(spots)
	local kept = {}
	for _, at in ipairs(spots) do
		local apart = true
		for _, other in ipairs(kept) do if at:DistToSqr(other) < D.WIDE_R * D.WIDE_R then apart = false break end end
		if apart then kept[#kept + 1] = at end
	end
	return #kept
end

--- One pass for Base after Dt s: its source, its strike, its split. Returns whether nobody at all is left of it.
function D.Step(base, now, dt)
	local draw = base.TW_Draw
	local alive, leads = D.Alive(base)
	if draw.Men == "wide" then
		local spots = {}
		for i, man in ipairs(leads) do spots[i] = man:GetPos() end
		D.Give(base, math.max(0, D.Corners(spots) - 1) * Rate(base) * dt / D.WIDE_S)
	elseif draw.Men == "ground" and TW.Sectors then
		D.Give(base, TW.Sectors.Share(base) * Rate(base) * dt / D.GROUND_S)
	end
	if draw.Strike and (now >= draw.Strike or TW.Siege.Hold(base) < TW.Siege.HOLD_MAX) then
		draw.Strike = nil
		if base.TWState then base.TWState.Deployed = nil end -- the opening army's pace again (Inf.Produce)
	end
	local men = draw.Left + alive
	draw.Spent = 1 - math.min(1, men / math.max(draw.Full, 1))
	if draw.Nature == "splits" and not draw.Split and draw.Spent >= 0.5 then
		draw.Split = true
		D.Splinter(base)
	end
	if men > 0 then return false end
	for _, unit in ipairs(TW.Units.ForBase(base)) do if unit.Alive then return false end end
	for _, ply in ipairs(player.GetHumans()) do if TW.PlayerBase(ply) == base then return false end end
	return true
end

if not TW.Every then return end

-- Open ground of the map, at most N places drawn at random, the farthest from every base first.
local function Places(n)
	local spots, out = TW.WarNavCandidates(nil, nil) or {}, {}
	for _ = 1, math.min(n, #spots) do
		local at = spots[math.random(#spots)]
		local near = math.huge
		for _, base in ipairs(TW.ActiveBases()) do near = math.min(near, base:GetPos():DistToSqr(at)) end
		if not (TW.SoldierWatched and TW.SoldierWatched(at)) then out[#out + 1] = { At = Vector(at.x, at.y, at.z), Near = near } end
	end
	table.sort(out, function(a, b) return a.Near > b.Near end)
	return out
end
local function Settle(faction, opts)
	for _, place in ipairs(Places(24)) do
		local base = TW.War.Bring(place.At, faction, opts)
		if base then return base end
	end
end

--- Part of Base's men walk out and make a base of their own, somewhere away from the others. Returns it, or nil.
function D.Splinter(base) return Settle(TW.FactionData.OfBase(base), { Parent = base, Length = base.TW_Draw and base.TW_Draw.Length }) end

--- Somebody new moves in, for an endless war: a splinter of a side still standing, or one that is not here.
function D.Next()
	local standing, here = {}, {}
	for _, base in ipairs(TW.ActiveBases()) do
		if TW.Siege.Standing(base) then
			standing[#standing + 1] = base
			local faction = TW.FactionData.OfBase(base)
			if faction then here[faction.Id] = true end
		end
	end
	if #TW.ActiveBases() == 0 then return end -- the war was ended meanwhile; bases that all fell at once are still leaving
	local fresh = {}
	for _, faction in ipairs(TW.FactionData.List) do if not here[faction.Id] and TW.FactionData.Ready(faction) then fresh[#fresh + 1] = faction end end
	if #standing > 0 and (#fresh == 0 or math.random() < 1 / 3) then
		local from = standing[math.random(#standing)]
		return Settle(TW.FactionData.OfBase(from), { Parent = from, Length = "endless", Fresh = true })
	end
	return #fresh > 0 and Settle(fresh[math.random(#fresh)], { Length = "endless" })
end

TW.Every("TW_Draw", D.EVERY, function(now)
	local bases = TW.ActiveBases()
	if #bases == 0 then -- the last army is gone: the next war sets its own size, on whole ground
		TW.Battle = nil
		for i, hole in ipairs(TW.Arrive.Holes) do SafeRemoveEntity(hole) TW.Arrive.Holes[i] = nil end
	end
	for _, base in ipairs(bases) do
		local draw = base.TW_Draw
		if draw and not base.TW_FallAt then -- also where no base can be destroyed: the army is made of the same parts
			local foe = TW.NearestEnemyBase(base, base:GetPos())
			-- with no enemy its source gives nothing: peace is no head start on whoever comes next
			local empty = D.Step(base, now, foe and D.EVERY or 0) and foe and TW.Siege.Standing(foe)
			draw.Empty = empty and (draw.Empty or now) or nil
			if empty and now - draw.Empty >= D.EMPTY_S then TW.Siege.Set(base, 0, now) end -- of two empty sides the first to be empty: the other then has no enemy
		end
	end
end)

--- A war is over for Base: its ranks are full again, so that the last war does not decide the next.
function D.Rest(base, now)
	local draw = base.TW_Draw
	if not draw then return end
	draw.Split, draw.Empty = nil, nil
	D.Begin(base, draw, math.max(0, draw.Full - D.Alive(base)), now, draw.Rate)
end
hook.Add("TW_WarWon", "TW_Draw", function(winners) for _, base in ipairs(winners) do D.Rest(base, CurTime()) end end)

-- The dead: a body near living men of a side that takes them is one more man for the nearest of them. One that gets up
-- by itself (sv_infection.lua) is gone already.
hook.Add("TW_NPCKilled", "TW_Draw", function(npc, attacker)
	if IsValid(attacker) and attacker.TWArch and TW.Infection and TW.Infection.TURNS[attacker.TWArch] then return end
	local at, best, bestSqr = npc:GetPos(), nil, D.DEAD_R * D.DEAD_R
	for _, squad in ipairs(TW.Infantry.Squads) do
		if IsValid(squad.Base) and D.Is(squad.Base, "Men", "dead") and not squad.Captive then
			for _, man in ipairs(squad.Members) do
				local distSqr = man ~= npc and IsValid(man) and man:Health() > 0 and man:GetPos():DistToSqr(at)
				if distSqr and distSqr < bestSqr then best, bestSqr = squad.Base, distSqr end
			end
		end
	end
	if not best then return end
	D.Give(best, 0.5 * Rate(best) / Rate(npc.TW_Squad and npc.TW_Squad.Base)) -- half of what the dead man was worth
end)

hook.Add("TW_BaseFell", "TW_Draw", function(base)
	if D.Is(base, "Length", "endless") then timer.Simple(D.NEXT_S, D.Next) end
end)

-- An enemy base calls squads with nothing to do, louder the fewer men it has left.
if TW.Signal then
	TW.Signal.Kind("siege", { Reach = 4000, Half = 10, Slope = true, Call = 2, Every = 5, Find = function(emit)
		for _, base in ipairs(TW.ActiveBases()) do
			if base.TW_Draw and TW.Siege.Standing(base) then emit(base:GetPos(), 0.5 + D.Spent(base), base) end
		end
	end })
end
