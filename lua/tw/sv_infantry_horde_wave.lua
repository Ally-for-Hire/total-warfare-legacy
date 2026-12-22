-- The pack commits together (after sv_infantry_horde.lua). Far from its prey a pack first gathers where the prey cannot
-- see, then every member goes at once, each by one flank point fixed at the start and straight in from there. With
-- nowhere to hide it goes at once; prey that comes close, or fire reaching the gathering place, sets it off early. Allied
-- packs go together, the charge picks the enemy standing most alone, and flanks keep off ground their own just died on.
local IsValid, math = IsValid, math

TW.Horde = TW.Horde or {}
local H = TW.Horde

H.MASS = 900 -- u: farther than this from its prey a pack gathers before it goes in
H.SPRING = 650 -- u: prey this near any of them is jumped at once
H.MASS_S = 5 -- s a pack waits at most
H.CHARGE_S = 14 -- s a charge lasts before the pack may gather again
local GATHERED, NEAR, MOVED = 0.7, 250, 900 -- share of the pack that is enough; u at a spot; u the prey moved: plan again
local ALONE, REACH, DEADLY = 400, 2500, 2 -- u without a mate; u a straggler is worth going for; recent dead: a fire lane

local function Alive(member) return IsValid(member) and not member.TW_Ride end

--- The charge goes for whoever of the prey's squad has the fewest mates by him (the nearest of those).
function H.Straggler(squad)
	local theirs = IsValid(squad.Prey) and squad.Prey.TW_Squad
	local members, here = theirs and theirs.Members, squad.Pos
	if not (members and here) then return end
	local best, fewest, nearest
	for _, man in ipairs(members) do
		if IsValid(man) and man:Health() > 0 then
			local at, mates = man:GetPos(), 0
			for _, mate in ipairs(members) do
				if mate ~= man and IsValid(mate) and mate:GetPos():DistToSqr(at) < ALONE * ALONE then mates = mates + 1 end
			end
			local d = at:DistToSqr(here)
			if d < REACH * REACH and (not fewest or mates < fewest or mates == fewest and d < nearest) then
				best, fewest, nearest = man, mates, d
			end
		end
	end
	if best then squad.Prey, squad.PreyPos = best, best:GetPos() end
end

--- A creature's flank point: on its own side, or the other when its kind has just been dying there.
function H.Flank(squad, from, to, lane, now)
	local point = H.Point(from, to, lane)
	local field, base = TW.Field, squad.Base
	if not (field and IsValid(base)) then return point end
	local ch = "dead:" .. base:EntIndex() -- sv_infantry_nerve.lua marks them
	if field.At(ch, point.x, point.y, now) < DEADLY then return point end
	local other = H.Point(from, to, lane == 0 and 1 or -lane)
	return field.At(ch, other.x, other.y, now) < field.At(ch, point.x, point.y, now) and other or point
end

--- Sends the pack in, and every allied pack still waiting for the same prey with it.
function H.Release(squad, now)
	local pack = squad.Pack
	pack.Phase, pack.From, pack.Until = "go", squad.Pos, now + H.CHARGE_S
	H.Straggler(squad)
	for _, member in ipairs(squad.Members) do
		local sound = Alive(member) and member.Arch and member.Arch.Sound and member.Arch.Sound.attack
		if sound then (TW.Emit or member.EmitSound)(member, sound) break end
	end
	for _, other in ipairs(TW.Infantry.Squads) do
		local theirs = other.Pack
		if theirs and theirs.Phase == "mass" and not TW.BasesHostile(squad.Base, other.Base) and theirs.To:DistToSqr(pack.To) < MOVED * MOVED then
			H.Release(other, now)
		end
	end
end

--- Whether a waiting pack has reason to go now.
local function Due(squad, pack, now)
	if now - pack.Since >= H.MASS_S then return true end
	local alive, here = 0, 0
	for _, member in ipairs(squad.Members) do
		if Alive(member) then
			local at = member:GetPos()
			alive = alive + 1
			if at:DistToSqr(pack.To) < H.SPRING * H.SPRING then return true end
			if at:DistToSqr(pack.Rally) < NEAR * NEAR then
				here = here + 1
				if (member.TW_UnderFire or -1e9) > pack.Since + 1 then return true end -- no cover after all
			end
		end
	end
	return here >= alive * GATHERED
end

local function Plan(squad, to, now)
	local rally = squad.Pos and H.Conceal(squad.Pos, to, 1, now)
	squad.Pack = { Phase = "mass", Since = now, Until = now + H.MASS_S + H.CHARGE_S, To = to, Rally = rally }
	if not rally then H.Release(squad, now) end
	return squad.Pack
end

--- Where a creature of a pack at From runs for prey at To, or nil for a creature that belongs to no pack.
function H.WaveGoal(npc, from, to, now)
	local squad = npc.TW_Squad
	if not (squad and squad.Swarm and squad.Members and TW.Infantry) or H.Scattered(squad) then return end -- scattered: from all sides already
	local dist = from:Distance(to)
	local pack = squad.Pack
	if pack and (now >= pack.Until or pack.To:DistToSqr(to) > MOVED * MOVED) then pack, squad.Pack = nil, nil end
	if dist <= H.SURROUND then return H.Point(from, to, H.Lane(npc)) end
	if not pack then
		if dist <= H.MASS then return to end
		pack = Plan(squad, to, now)
	end
	if pack.Phase == "mass" then
		if not Due(squad, pack, now) then return pack.Rally end
		H.Release(squad, now)
	end
	if npc.TW_Pack ~= pack then
		npc.TW_Pack, npc.TW_Via = pack, H.Flank(squad, pack.From or from, to, H.Lane(npc), now)
		local nav = TW.Nav
		if nav and nav.Ready then
			local node = nav.Nearest(npc.TW_Via)
			local at = node and nav.Pos[node]
			npc.TW_Via = at and at:DistToSqr(npc.TW_Via) < 500 * 500 and at or nil
		end
	end
	local via = npc.TW_Via
	if via and dist > H.MASS and from:DistToSqr(via) > NEAR * NEAR then return via end
	npc.TW_Via = nil
	return to
end
