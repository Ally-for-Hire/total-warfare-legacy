-- Sieges: a war's base falls when its enemies hold its yard. Every EVERY s each base a war placed (War.Tag) weighs who
-- stands within its yard (the larger of its safe radius and YARD_MIN): a vehicle counts UNIT, a soldier SOLDIER, a
-- player who has joined a side PLAYER. With enemies there and none of its own, its hold (0..HOLD_MAX, NW2 float
-- TW_Hold) drains DRAIN per s for each point of enemy weight, up to CAP; with no enemy there it mends REGEN per s; with
-- both, it holds. A hostile shot at the console takes HIT per point of damage, at most HIT_MAX a shot.
-- At 0 the base falls (NW2 bool TW_Fallen): it stops buying, every vehicle and squad it has withdraws to the open
-- ground farthest from its enemies (a vehicle that gets there leaves at once), and WITHDRAW_S s later the base leaves
-- the map with the rest (TW_BaseRemoved). When the war's bases left are no longer at war with each other, the war is
-- won: TW_WarWon runs with them, and the war the preset names for that winner (sh_presets.lua Next) is offered in the
-- menu (Global2 string TW_NextWar). Hand-placed bases never fall.

TW = TW or {}
TW.Siege = TW.Siege or {}
local S = TW.Siege

S.HOLD_MAX, S.DRAIN, S.CAP, S.REGEN = 100, 0.09, 12, 1 -- a full push (CAP) takes a base in about 90 s, a lone squad in minutes
S.UNIT, S.SOLDIER, S.PLAYER = 3, 1, 2
S.YARD_MIN, S.EVERY, S.WITHDRAW_S = 900, 2, 45
S.HIT, S.HIT_MAX = 0.01, 3
S.ALERTS = { 75, 50, 25 }

--- The hold after Dt s with Hostile and Friendly weight in the yard.
function S.Step(hold, hostile, friendly, dt)
	if hostile > 0 and friendly <= 0 then return math.max(0, hold - dt * S.DRAIN * math.min(hostile, S.CAP)) end
	if hostile <= 0 then return math.min(S.HOLD_MAX, hold + dt * S.REGEN) end
	return hold
end

--- The lowest alert mark (ALERTS, highest first) the hold fell through going from Before to After, or nil.
function S.Crossed(before, after)
	local crossed
	for _, mark in ipairs(S.ALERTS) do if before > mark and after <= mark then crossed = mark end end
	return crossed
end

--- Bases (a list) when none of them is at war with another (Hostile(a, b)); nil when two still are, or none are left.
function S.Winners(bases, hostile)
	if #bases == 0 then return nil end
	for i = 1, #bases do
		for j = i + 1, #bases do if hostile(bases[i], bases[j]) then return nil end end
	end
	return bases
end

--- The preset id offered once side Side has won preset PresetId's war, or nil.
function S.NextWar(presetId, side)
	local presets = TW.Presets
	local preset = presets and presets.Find(presetId)
	local nextId = preset and preset.Next and preset.Next[side]
	return nextId and presets.Find(nextId) and nextId or nil
end

--- The candidate ({x, y, z}) whose nearest point of Foes ({x, y}) is farthest away, or nil with no candidates.
function S.FarPoint(cands, foes)
	local best, bestNear
	for _, cand in ipairs(cands or {}) do
		local near = math.huge
		for _, foe in ipairs(foes) do near = math.min(near, (cand.x - foe.x) ^ 2 + (cand.y - foe.y) ^ 2) end
		if not bestNear or near > bestNear then best, bestNear = cand, near end
	end
	return best
end

--- Enemy and friendly weight within R of Base. Units, Squads and Players are the war's; Hostile(a, b) says two bases are
--- at war; PlayerBase(ply) is a player's side or nil (a player on no side weighs nothing).
function S.Weigh(base, radius, units, squads, players, hostile, playerBase)
	local at, rangeSqr = base:GetPos(), radius * radius
	local foe, friend = 0, 0
	local function Add(side, weight)
		if not IsValid(side) then return end
		if side == base or not hostile(base, side) then friend = friend + weight else foe = foe + weight end
	end
	for _, unit in ipairs(units) do
		if unit.Alive and unit.Pos and unit.Pos:DistToSqr(at) <= rangeSqr then Add(unit.Base, S.UNIT) end
	end
	for _, squad in ipairs(squads) do
		if squad.Pos and not squad.Captive and #squad.Members > 0 and squad.Pos:DistToSqr(at) <= rangeSqr then Add(squad.Base, S.SOLDIER * #squad.Members) end
	end
	for _, ply in ipairs(players) do
		if ply:Alive() and ply:GetPos():DistToSqr(at) <= rangeSqr then Add(playerBase(ply), S.PLAYER) end
	end
	return foe, friend
end

--- The base's hold: HOLD_MAX until a siege touches it.
function S.Hold(base) return base.TW_Hold or S.HOLD_MAX end

local function Yard(base) return math.max(base:GetExclusion(), S.YARD_MIN) end
local function Standing(base) return base.GetWarMade and base:GetWarMade() and not base.TW_FallAt end

--- Sends every vehicle and squad of a fallen Base toward its withdrawal point, again each pass (an order something
--- else gave meanwhile is taken back).
function S.Withdraw(base, now)
	local to = base.TW_Withdraw
	if not to then return end
	for _, unit in ipairs(TW.Units.ForBase(base)) do
		local order = unit.Order
		if not (order and order.Withdraw) then unit:SetOrder({ Type = "retreat", Pos = Vector(to.x, to.y, to.z), Withdraw = true }) end
		unit.Errand = true -- after the order: a retreat clears it, and generals leave a unit on an errand alone
	end
	local inf = TW.Infantry
	for _, squad in ipairs(inf and inf.Squads or {}) do
		if squad.Base == base then
			squad.Errand = now + S.WITHDRAW_S + S.EVERY
			local order = squad.Order
			if not (order and order.Withdraw) then
				squad.BrokenUntil, squad.StageUntil = nil, nil -- a broken or staged squad takes this order too
				inf.SetOrder(squad, { Type = "retreat", Pos = Vector(to.x, to.y, to.z), Withdraw = true }, now)
			end
		end
	end
end

--- The war is won when the war's standing bases are at peace with each other: says so, offers the next war, runs
--- TW_WarWon. Returns the winners or nil.
function S.CheckWon()
	local left = {}
	for _, base in ipairs(TW.ActiveBases()) do if Standing(base) then left[#left + 1] = base end end
	local winners = S.Winners(left, TW.BasesHostile)
	if not winners then return nil end
	local names = {}
	for i, base in ipairs(winners) do names[i] = base:GetFactionName() end
	if TW.Notify then TW.Notify(table.concat(names, " and ") .. " won the war.", Color(130, 230, 140)) end
	local preset = winners[1].TW_Preset
	local nextId = preset and S.NextWar(preset.Id, preset.Side)
	if SetGlobal2String then SetGlobal2String("TW_NextWar", nextId or "") end
	if nextId and TW.Notify then
		TW.Notify("The next war is ready in the Total Warfare Menu (Tools > Construction): " .. TW.Presets.Find(nextId).Name .. ".", Color(255, 220, 90))
	end
	hook.Run("TW_WarWon", winners)
	return winners
end

--- Base falls at Now: it stops buying, its army withdraws, and WITHDRAW_S s later it leaves.
function S.Fall(base, now)
	if base.TW_FallAt then return end
	base.TW_FallAt = now + S.WITHDRAW_S
	base:SetBaseActive(false)
	if base.SetNW2Bool then base:SetNW2Bool("TW_Fallen", true) end
	local foes = {}
	for _, other in ipairs(TW.ActiveBases()) do
		if other ~= base and TW.BasesHostile(base, other) then foes[#foes + 1] = other:GetPos() end
	end
	local out = S.FarPoint(TW.WarNavCandidates and TW.WarNavCandidates(nil, nil), foes)
	local home = base:GetPos()
	base.TW_Withdraw = out and Vector(out.x, out.y, out.z) or Vector(home.x, home.y, home.z)
	S.Withdraw(base, now)
	if TW.Notify then TW.Notify(base:GetFactionName() .. "'s base has fallen. They are withdrawing from the map.", Color(255, 200, 60)) end
	hook.Run("TW_BaseFell", base)
end

--- Sets Base's hold at Now: published, told to both sides at each ALERTS mark, and the base falls at 0.
function S.Set(base, hold, now)
	local before = S.Hold(base)
	base.TW_Hold = hold
	if base.SetNW2Float then base:SetNW2Float("TW_Hold", hold) end
	local mark = S.Crossed(before, hold)
	if mark and TW.NotifySide then
		TW.NotifySide(base, "Our base is under siege: " .. mark .. "% held. Get back there.", Color(255, 110, 90))
		for _, other in ipairs(TW.ActiveBases()) do
			if TW.BasesHostile(base, other) then TW.NotifySide(other, base:GetFactionName() .. "'s base is breaking: " .. mark .. "% held.", Color(255, 200, 60)) end
		end
	end
	if hold <= 0 then S.Fall(base, now) end
end

--- A shot at Base's console (ENT:OnTakeDamage): a hostile attacker's damage wears the hold down. A player on no side
--- who shoots it counts as hostile.
function S.Hit(base, dmg)
	if not Standing(base) then return end
	local attacker = dmg:GetAttacker()
	if not IsValid(attacker) then return end
	local side, hostile
	if attacker:IsPlayer() then
		side = TW.PlayerBase(attacker)
		hostile = not IsValid(side) or TW.BasesHostile(base, side)
	else
		local owner = attacker.TW_Squad or attacker.TW_Unit
		side = owner and owner.Base
		hostile = IsValid(side) and TW.BasesHostile(base, side)
	end
	if not hostile then return end
	S.Set(base, math.max(0, S.Hold(base) - math.min(S.HIT_MAX, dmg:GetDamage() * S.HIT)), CurTime())
end

--- One pass at Now: weighs every standing war base's yard, moves each fallen base's army along, and takes a fallen base
--- off the map once its time is up.
function S.Tick(now)
	local units, squads, players = TW.Units.All(), TW.Infantry and TW.Infantry.Squads or {}, player.GetHumans()
	for _, base in ipairs(TW.ActiveBases()) do
		if base.TW_FallAt then
			if now >= base.TW_FallAt then
				TW.UnregisterBase(base) -- gone from the war at once (the entity itself goes at the end of the frame)
				base:Remove()
				S.CheckWon()
			else
				S.Withdraw(base, now)
			end
		elseif Standing(base) then
			local foe, friend = S.Weigh(base, Yard(base), units, squads, players, TW.BasesHostile, TW.PlayerBase)
			S.Set(base, S.Step(S.Hold(base), foe, friend, S.EVERY), now)
		end
	end
end

if timer and timer.Create then
	timer.Create("TW_Siege", S.EVERY, 0, function()
		if TW.CV.Enabled:GetBool() then S.Tick(CurTime()) end
	end)
end
